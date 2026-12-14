import Foundation

/// OpenEXR scanline chunks, always in canonical little-endian file order.
/// Pixel geometry is checked by EXRImage before allocating a single chunk.
/// No vendor code or dynamic libraries are required in the iOS target.
enum EXRScanline {
    typealias Problem = EXRImage.Problem

    static func pack(_ raw: [UInt8], codec: EXRCompression, width: Int, lines: Int, sampleBytes: Int) throws -> [UInt8] {
        let packed: [UInt8]
        switch codec {
        case .none: return raw
        case .zip, .zips: packed = try SequenceDeflate.pack(EXRImage.predicted(raw))
        case .pxr24: packed = try packPXR24(raw, width: width, sampleBytes: sampleBytes)
        case .piz: packed = try EXRPiz.pack(raw, width: width, lines: lines, widths: Array(repeating: sampleBytes, count: 4))
        case .b44:
            // FLOAT channels pass through B44, so this file's all-FLOAT
            // blocks are always stored using the standard raw fallback.
            guard sampleBytes == 2 else { return raw }
            packed = try packB44(raw, width: width, lines: lines)
        }
        // A chunk whose encoded size equals its original size is interpreted
        // as *raw*, even when the compression header names a codec.
        return packed.count < raw.count ? packed : raw
    }

    static func unpack(_ packed: [UInt8], codec: EXRCompression, width: Int, lines: Int,
                       widths: [Int]) throws -> [UInt8] {
        switch codec {
        case .none: throw Problem.structure
        case .zip, .zips:
            return try EXRImage.restore(SequenceDeflate.unpack(packed, expected: lines * width * widths.reduce(0,+)))
        case .pxr24: return try unpackPXR24(packed, width: width, lines: lines, widths: widths)
        case .piz: return try EXRPiz.unpack(packed, width: width, lines: lines, widths: widths)
        case .b44: return try unpackB44(packed, width: width, lines: lines, widths: widths)
        }
    }

    // MARK: - PXR24: left difference, then byte planes, then deflate

    private static func packPXR24(_ raw: [UInt8], width: Int, sampleBytes: Int) throws -> [UInt8] {
        let digits = sampleBytes == 4 ? 3 : 2
        var result = [UInt8](repeating: 0, count: raw.count / sampleBytes * digits)
        var lineStart = 0
        for start in stride(from: 0, to: raw.count, by: width * sampleBytes) {
            var last: UInt32 = 0
            for x in 0..<width {
                let i = start + sampleBytes * x
                var value = UInt32(raw[i]) | UInt32(raw[i+1]) << 8
                if digits == 3 {
                    value |= UInt32(raw[i+2]) << 16
                    value |= UInt32(raw[i+3]) << 24
                    // The writer accepts finite samples only. Keep both sign
                    // and exponent; clamp a rounding carry at the largest float.
                    let magnitude = value & 0x7fffffff
                    let rounded = min((magnitude + 128) >> 8, 0x7f7fff)
                    value = ((value >> 8) & 0x800000) | rounded
                }
                let delta = value &- last
                last = value
                for d in 0..<digits {
                    result[lineStart + d * width + x] = UInt8(truncatingIfNeeded: delta >> (8 * (digits - 1 - d)))
                }
            }
            lineStart += digits * width
        }
        return try SequenceDeflate.pack(result)
    }

    private static func unpackPXR24(_ packed: [UInt8], width: Int, lines: Int, widths: [Int]) throws -> [UInt8] {
        let shorter = widths.reduce(0) { $0 + min(3, $1) }
        let bytes = try SequenceDeflate.unpack(packed, expected: width * lines * shorter)
        var raw = [UInt8](repeating: 0, count: lines * width * widths.reduce(0,+))
        var start = 0, cursor = 0
        for _ in 0..<lines {
            for size in widths {
                let digits = min(size, 3)
                var value: UInt32 = 0
                for x in 0..<width {
                    var delta: UInt32 = 0
                    for d in 0..<digits { delta = (delta << 8) | UInt32(bytes[start + width * d + x]) }
                    value &+= delta
                    if size == 4 { cursor += 1 } // low byte is always zero
                    for d in 0..<digits {
                        raw[cursor] = UInt8(truncatingIfNeeded: value >> (8 * d))
                        cursor += 1
                    }
                }
                start += width * digits
            }
        }
        return raw
    }

    // MARK: - B44: one 4×4 HALF block per 14 bytes, big-endian bit stream

    /// First walk down the leftmost column, then all four horizontal
    /// differences in each successive column. Every parent precedes its child.
    private static let children = [4,8,12, 1,5,9,13, 2,6,10,14, 3,7,11,15]
    private static func parent(_ child: Int) -> Int { child - (child % 4 == 0 ? 4 : 1) }

    private static func packB44(_ raw: [UInt8], width: Int, lines: Int) throws -> [UInt8] {
        let size = ((width + 3) / 4) * ((lines + 3) / 4) * 14 * 4
        if size >= raw.count { return raw }
        var out = [UInt8]()
        out.reserveCapacity(size)
        var t = [Int](repeating: 0, count: 16)
        var q = t
        var codes = t
        for channel in 0..<4 {
            try Task.checkCancellation()
            for y in stride(from: 0, to: lines, by: 4) {
                for x in stride(from: 0, to: width, by: 4) {
                    var maximum = 0
                    for n in 0..<16 {
                        let row = min(lines - 1, y + n / 4)
                        let col = min(width - 1, x + n % 4)
                        let i = 2 * ((row * 4 + channel) * width + col)
                        let bits = Int(raw[i]) | Int(raw[i+1]) << 8
                        t[n] = bits < 32768 ? bits + 32768 : 65535 - bits
                        maximum = max(maximum, t[n])
                    }
                    // Quantize offsets with ties to even. Select the finest
                    // shift such that each signed residual fits in 6 bits.
                    for shift in 0...12 {
                        for n in 0..<16 {
                            let v = maximum - t[n]
                            let bias = shift == 0 ? 0 : (1 << (shift - 1)) - 1 + ((v >> shift) & 1)
                            q[n] = (v + bias) >> shift
                        }
                        codes[0] = shift
                        var good = true
                        for (j, child) in children.enumerated() {
                            let residual = 32 + q[parent(child)] - q[child]
                            if !(0..<64).contains(residual) { good = false; break }
                            codes[j + 1] = residual
                        }
                        if good { break }
                    }
                    let first = maximum - (q[0] << codes[0])
                    out.append(UInt8(truncatingIfNeeded: first >> 8))
                    out.append(UInt8(truncatingIfNeeded: first))
                    for i in stride(from: 0, to: 16, by: 4) {
                        let word = (codes[i] << 18) | (codes[i+1] << 12) | (codes[i+2] << 6) | codes[i+3]
                        for shift in [16,8,0] { out.append(UInt8(truncatingIfNeeded: word >> shift)) }
                    }
                }
            }
        }
        return out
    }

    private static func unpackB44(_ packed: [UInt8], width: Int, lines: Int, widths: [Int]) throws -> [UInt8] {
        let rowBytes = width * widths.reduce(0,+)
        var raw = [UInt8](repeating: 0, count: rowBytes * lines)
        var base = 0, cursor = 0
        var t = [Int](repeating: 0, count: 16)
        for channel in widths {
            try Task.checkCancellation()
            defer { base += channel * width }
            if channel == 4 {
                guard packed.count - cursor >= lines * width * 4 else { throw Problem.structure }
                for row in 0..<lines {
                    let dest = base + row * rowBytes
                    raw.replaceSubrange(dest..<(dest + width * 4), with: packed[cursor..<(cursor + width * 4)])
                    cursor += width * 4
                }
                continue
            }
            for y in stride(from: 0, to: lines, by: 4) {
                for x in stride(from: 0, to: width, by: 4) {
                    guard packed.count - cursor >= 14 else { throw Problem.structure }
                    t[0] = Int(packed[cursor]) * 256 + Int(packed[cursor+1])
                    let shift = Int(packed[cursor + 2]) >> 2
                    guard shift <= 12 else { throw Problem.structure }
                    cursor += 2
                    for group in 0..<4 {
                        let word = Int(packed[cursor]) << 16 | Int(packed[cursor+1]) << 8 | Int(packed[cursor+2])
                        cursor += 3
                        for n in (group == 0 ? 1 : 0)..<4 {
                            let child = children[group * 4 + n - 1]
                            let delta = ((word >> (18 - 6 * n)) & 63) - 32
                            t[child] = (t[parent(child)] + (delta << shift)) & 65535
                        }
                    }
                    for n in 0..<16 where y + n / 4 < lines && x + n % 4 < width {
                        let i = base + (y + n / 4) * rowBytes + (x + n % 4) * 2
                        let bits = t[n] >= 32768 ? t[n] - 32768 : 65535 - t[n]
                        raw[i] = UInt8(truncatingIfNeeded: bits)
                        raw[i + 1] = UInt8(bits >> 8)
                    }
                }
            }
        }
        guard cursor == packed.count else { throw Problem.structure }
        return raw
    }
}
