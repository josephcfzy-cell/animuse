import Foundation
#if canImport(zlib)
import zlib
#endif

/// Quantize frame boundaries rather than rounding the same duration repeatedly.
/// At 15 fps this yields 7, 6, 7 centiseconds, not a 5% slow GIF.
enum AnimationTiming {
    static func delay(frame: Int, fps: Int, units: Int) -> Int {
        let a = (frame * units + fps / 2) / fps
        let b = ((frame + 1) * units + fps / 2) / fps
        return b - a
    }
}

// MARK: - GIF (LZW, fixed palette: 6×6×6 cube + greys, one transparent slot)

public enum GIFEncoder {
    public struct Frame {
        public var rgba: [UInt8]; public var width: Int; public var height: Int; public var delayCs: Int
        public init(rgba: [UInt8], width: Int, height: Int, delayCs: Int) { self.rgba = rgba; self.width = width; self.height = height; self.delayCs = delayCs }
    }

    /// Encodes straight RGBA as a looping GIF. The app streams these same parts
    /// into its output file instead of keeping an entire movie's raw frames.
    public static func encode(frames: [Frame], loopCount: Int = 0) -> Data {
        guard let first = frames.first else { return Data() }
        var out = header(width: first.width, height: first.height, loopCount: loopCount)
        for f in frames {
            guard f.width == first.width, f.height == first.height,
                  let block = frameData(f) else { return Data() }
            out.append(block)
        }
        out.append(0x3B)
        return out
    }

    static func header(width: Int, height: Int, loopCount: Int = 0) -> Data {
        var out = Array("GIF89a".utf8)
        out += le16(width)
        out += le16(height)
        // A single global palette. Slot 255 is also the disposal background.
        out += [0xF7, 255, 0]
        for (r, g, b) in cachedPalette { out += [r, g, b] }
        out += [0x21, 0xFF, 0x0B]
        out += Array("NETSCAPE2.0".utf8)
        out += [3, 1]
        out += le16(loopCount)
        out += [0]
        return Data(out)
    }

    static func frameData(_ f: Frame) -> Data? {
        guard (1...65535).contains(f.width), (1...65535).contains(f.height),
              f.rgba.count == f.width * f.height * 4 else { return nil }
        // Clear a full-canvas frame before drawing the next one. Otherwise a
        // moving subject leaves old pixels in the new transparent background.
        var out: [UInt8] = [0x21, 0xF9, 4, 0x09]
        out += le16(max(2, min(65535, f.delayCs)))
        out += [255, 0, 0x2C, 0, 0, 0, 0]
        out += le16(f.width)
        out += le16(f.height)
        out += [0, 8]
        var indices = [UInt8](repeating: 0, count: f.width * f.height)
        for i in indices.indices {
            indices[i] = f.rgba[i * 4 + 3] < 24 ? 255 : nearest(f.rgba[i * 4], f.rgba[i * 4 + 1], f.rgba[i * 4 + 2])
        }
        out += lzw(indices, minCodeSize: 8)
        return Data(out)
    }

    static func cube() -> [(UInt8, UInt8, UInt8)] {
        var p: [(UInt8, UInt8, UInt8)] = []
        let levels: [UInt8] = [0, 51, 102, 153, 204, 255]
        for r in levels { for g in levels { for b in levels { p.append((r, g, b)) } } }
        for i in 0..<39 { let v = UInt8(8 + i * 6); p.append((v, v, v)) }
        p.append((0, 0, 0))
        return p
    }

    static let cachedPalette = cube()
    static let cachedNearest: [UInt16] = {
        var table = [UInt16](repeating: 0, count: 32768)
        let pal = cube()
        for i in 0..<32768 {
            let rr = Double((i >> 10) & 31) * 255 / 31, gg = Double((i >> 5) & 31) * 255 / 31, bb = Double(i & 31) * 255 / 31
            var best = 0
            var bestD = Double.infinity
            for k in 0..<(pal.count - 1) {
                let c = pal[k]
                let d = (rr - Double(c.0)) * (rr - Double(c.0)) + (gg - Double(c.1)) * (gg - Double(c.1)) + (bb - Double(c.2)) * (bb - Double(c.2))
                if d < bestD { bestD = d; best = k }
            }
            table[i] = UInt16(best)
        }
        return table
    }()

    static func nearest(_ r: UInt8, _ g: UInt8, _ b: UInt8) -> UInt8 {
        UInt8(cachedNearest[(Int(r >> 3) << 10) | (Int(g >> 3) << 5) | Int(b >> 3)])
    }

    static func le16(_ v: Int) -> [UInt8] { [UInt8(v & 0xFF), UInt8((v >> 8) & 0xFF)] }

    /// GIF LZW: codes are emitted LSB-first with dynamic code size; dictionary keyed by (prefix code, next byte).
    static func lzw(_ bytes: [UInt8], minCodeSize: Int) -> [UInt8] {
        let clear = 1 << minCodeSize
        var dict: [Int: Int] = [:]
        var codeSize = minCodeSize + 1
        var next = clear + 2
        var out: [UInt8] = []
        var bitBuf = 0, bitCnt = 0
        func emit(_ code: Int) {
            bitBuf |= code << bitCnt
            bitCnt += codeSize
            while bitCnt >= 8 { out.append(UInt8(bitBuf & 0xFF)); bitBuf >>= 8; bitCnt -= 8 }
        }
        emit(clear)
        if let first = bytes.first {
            var prefix = Int(first)
            for b in bytes.dropFirst() {
                let key = (prefix << 8) | Int(b)
                if let match = dict[key] { prefix = match; continue }
                emit(prefix)
                if next < 4096 { dict[key] = next; next += 1 }
                // The decoder builds each entry one emitted code later.
                if next == (1 << codeSize) + 1 && codeSize < 12 { codeSize += 1 }
                prefix = Int(b)
            }
            emit(prefix)
            if next == (1 << codeSize) && codeSize < 12 { codeSize += 1 }
        }
        emit(clear + 1)
        if bitCnt > 0 { out.append(UInt8(bitBuf & 0xFF)) }
        var blocks: [UInt8] = []
        var i = 0
        while i < out.count { let n = min(255, out.count - i); blocks.append(UInt8(n)); blocks += out[i..<(i + n)]; i += n }
        blocks.append(0)
        return blocks
    }
}

// MARK: - APNG (RGBA8, filter Up, zlib stored blocks when no deflate hook is installed)

public enum APNGEncoder {
    public struct Frame {
        public var rgba: [UInt8]; public var width: Int; public var height: Int; public var delayNum: Int; public var delayDen: Int
        public init(rgba: [UInt8], width: Int, height: Int, delayNum: Int, delayDen: Int) { self.rgba = rgba; self.width = width; self.height = height; self.delayNum = delayNum; self.delayDen = delayDen }
    }

    public static var deflate: (([UInt8]) -> [UInt8])?

    public static func encode(frames: [Frame], loopCount: Int = 0) -> Data {
        guard let first = frames.first else { return Data() }
        var out = header(width: first.width, height: first.height, frameCount: frames.count, loopCount: loopCount)
        for (i, f) in frames.enumerated() {
            guard f.width == first.width, f.height == first.height,
                  let block = frameData(f, index: i) else { return Data() }
            out.append(block)
        }
        out.append(trailer)
        return out
    }

    private static func chunk(_ type: String, _ body: [UInt8]) -> Data {
        var checked = Data(type.utf8)
        checked.append(contentsOf: body)
        var out = Data(be32(body.count))
        out.append(checked)
        out.append(contentsOf: be32(Int(ZipCRC32.checksum(checked))))
        return out
    }

    static func header(width: Int, height: Int, frameCount: Int, loopCount: Int = 0) -> Data {
        var out = Data([0x89, 0x50, 0x4E, 0x47, 13, 10, 26, 10])
        out.append(chunk("IHDR", be32(width) + be32(height) + [8, 6, 0, 0, 0]))
        out.append(chunk("acTL", be32(frameCount) + be32(loopCount)))
        return out
    }

    static var trailer: Data { chunk("IEND", []) }

    /// A single opaque RGB proof with no animation or metadata.
    /// Bound even a stored (uncompressed) deflate stream before allocation.
    static func previewRGB(_ rgb:[UInt8],width:Int,height:Int) -> Data? {
        guard (1...480).contains(width),(1...480).contains(height),rgb.count==3*width*height else { return nil }
        let stride=3*width
        var rows=[UInt8]()
        rows.reserveCapacity((stride+1)*height)
        for y in 0..<height {
            rows.append(0)
            rows.append(contentsOf:rgb[(y*stride)..<((y+1)*stride)])
        }
        var out=Data([137,80,78,71,13,10,26,10])
        out.append(chunk("IHDR",be32(width)+be32(height)+[8,2,0,0,0]))
        // Flat cel artwork compresses well. Keep this independent of
        // the application's optional streaming APNG encoder hook.
        #if canImport(zlib)
        var length=compressBound(uLong(rows.count))
        var bytes=[UInt8](repeating:0,count:Int(length))
        guard compress2(&bytes,&length,rows,uLong(rows.count),5)==Z_OK,length>0,length<=bytes.count else { return nil }
        bytes.removeLast(bytes.count-Int(length))
        out.append(chunk("IDAT",bytes))
        #else
        out.append(chunk("IDAT",zlib(rows)))
        #endif
        out.append(trailer)
        return out.count<=768*1024 ? out : nil
    }

    static func frameData(_ f: Frame, index i: Int) -> Data? {
        let w = f.width, h = f.height
        guard w > 0, h > 0, w <= Int.max / 4 / h, f.rgba.count == w * h * 4 else { return nil }
        var body = be32(i == 0 ? 0 : 2 * i - 1)
        body += be32(w)
        body += be32(h)
        body += be32(0)
        body += be32(0)
        body += be16(f.delayNum)
        body += be16(max(1, f.delayDen))
        body += [0, 0]
        var out = chunk("fcTL", body)
        let stride = w * 4
        var raw: [UInt8] = []
        raw.reserveCapacity((stride + 1) * h)
        for y in 0..<h {
            raw.append(2) // filter: Up
            let row = y * stride
            if y == 0 { raw += f.rgba[0..<stride] }
            else {
                for x in row..<(row + stride) { raw.append(f.rgba[x] &- f.rgba[x - stride]) }
            }
        }
        let z = zlib(raw)
        if i == 0 { out.append(chunk("IDAT", z)) }
        else { out.append(chunk("fdAT", be32(2 * i) + z)) }
        return out
    }

    static func zlib(_ raw: [UInt8]) -> [UInt8] {
        if let d = deflate { return d(raw) }
        var out: [UInt8] = [0x78, 0x01]
        var i = 0
        while i < raw.count {
            let n = min(65535, raw.count - i)
            out.append(i + n >= raw.count ? 1 : 0)
            out.append(UInt8(n & 0xFF))
            out.append(UInt8((n >> 8) & 0xFF))
            out.append(UInt8(~n & 0xFF))
            out.append(UInt8((~n >> 8) & 0xFF))
            out += raw[i..<(i + n)]
            i += n
        }
        out += be32(adler32(raw))
        return out
    }

    static func adler32(_ bytes: [UInt8]) -> Int {
        var a = 1, b = 0
        for byte in bytes {
            a = (a + Int(byte)) % 65521
            b = (b + a) % 65521
        }
        return (b << 16) | a
    }

    static func be16(_ v: Int) -> [UInt8] { [UInt8((v >> 8) & 0xFF), UInt8(v & 0xFF)] }
    static func be32(_ v: Int) -> [UInt8] { [UInt8((v >> 24) & 0xFF), UInt8((v >> 16) & 0xFF), UInt8((v >> 8) & 0xFF), UInt8(v & 0xFF)] }
}

// MARK: - Animated WebP (RIFF, full-canvas frames)

/// WebP's chunk lengths, unlike PNG's, are little-endian and exclude padding.
/// ImageIO returns a complete still WebP, not just a raw VP8L payload.
public enum WebPEncoder {
    public static func wrap(frames: [Data], width: Int, height: Int, delayMs: Int, loopCount: Int = 0) -> Data {
        guard !frames.isEmpty else { return Data() }
        var out = Data(count: headerSize)
        var alpha = false
        for frame in frames {
            guard let block = frameData(frame, width: width, height: height, delayMs: delayMs) else { return Data() }
            alpha = alpha || block.alpha
            out.append(block.data)
        }
        guard let start = header(fileSize: out.count, width: width, height: height, hasAlpha: alpha, loopCount: loopCount) else { return Data() }
        out.replaceSubrange(0..<headerSize, with: start)
        return out
    }

    static let headerSize = 44 // RIFF + VP8X + ANIM

    private static func le24(_ v: Int) -> [UInt8] {
        [UInt8(v & 255), UInt8((v >> 8) & 255), UInt8((v >> 16) & 255)]
    }

    private static func le32(_ v: Int) -> [UInt8] { le24(v) + [UInt8((v >> 24) & 255)] }

    private static func chunk(_ tag: String, _ payload: Data) -> Data {
        var out = Data(tag.utf8)
        out.append(contentsOf: le32(payload.count))
        out.append(payload)
        if !payload.count.isMultiple(of: 2) { out.append(0) }
        return out
    }

    static func header(fileSize: Int, width: Int, height: Int, hasAlpha: Bool, loopCount: Int = 0) -> Data? {
        guard (1...0x1000000).contains(width), (1...0x1000000).contains(height),
              width * height <= Int(UInt32.max), fileSize >= headerSize,
              fileSize - 8 <= Int(UInt32.max) else { return nil }
        var out = Data("RIFF".utf8)
        out.append(contentsOf: le32(fileSize - 8))
        out.append(contentsOf: "WEBP".utf8)
        var vp8x = Data([hasAlpha ? 0x12 : 0x02, 0, 0, 0])
        vp8x.append(contentsOf: le24(width - 1))
        vp8x.append(contentsOf: le24(height - 1))
        out.append(chunk("VP8X", vp8x))
        out.append(chunk("ANIM", Data([0, 0, 0, 0] + GIFEncoder.le16(loopCount))))
        return out
    }

    static func frameData(_ frame: Data, width: Int, height: Int, delayMs: Int) -> (data: Data, alpha: Bool)? {
        guard width > 0, height > 0, (0...0xffffff).contains(delayMs),
              frame.count >= 5, frame.count <= Int(UInt32.max) - 32 else { return nil }
        let b = Array(frame)
        var image = Data()
        var alpha = false
        var found = false
        func addImage(_ name: String, _ start: Int, _ size: Int) -> Bool {
            guard !found, size > 0 else { return false }
            if name == "ALPH" {
                guard !alpha else { return false }
                alpha = true
            } else if name == "VP8L" {
                guard !alpha, size >= 5, b[start] == 0x2f, b[start + 4] & 0xe0 == 0 else { return false }
                let w = Int(b[start + 1]) | (Int(b[start + 2] & 63) << 8)
                let h = Int(b[start + 2] >> 6) | (Int(b[start + 3]) << 2) | (Int(b[start + 4] & 15) << 10)
                guard w + 1 == width, h + 1 == height else { return false }
                alpha = (b[start + 4] & 0x10) != 0
                found = true
            } else {
                guard name == "VP8 ", size >= 10, b[start] & 1 == 0,
                      b[start + 3] == 0x9d, b[start + 4] == 1, b[start + 5] == 0x2a else { return false }
                let w = Int(b[start + 6]) | (Int(b[start + 7] & 63) << 8)
                let h = Int(b[start + 8]) | (Int(b[start + 9] & 63) << 8)
                guard w == width, h == height else { return false }
                found = true
            }
            image.append(chunk(name, Data(b[start..<(start + size)])))
            return true
        }
        if b[0] == 0x2f {
            // Accept the original public API's bare lossless frame as well.
            guard addImage("VP8L", 0, b.count) else { return nil }
        } else {
            func u32(_ p: Int) -> Int {
                Int(b[p]) | (Int(b[p + 1]) << 8) | (Int(b[p + 2]) << 16) | (Int(b[p + 3]) << 24)
            }
            guard b.count >= 12, b[0..<4].elementsEqual("RIFF".utf8),
                  b[8..<12].elementsEqual("WEBP".utf8), u32(4) == b.count - 8 else { return nil }
            var p = 12
            while p < b.count {
                guard p + 8 <= b.count else { return nil }
                let tag = String(decoding: b[p..<(p + 4)], as: UTF8.self)
                let size = u32(p + 4)
                p += 8
                let end = p + size + (size & 1)
                guard end <= b.count else { return nil }
                switch tag {
                case "VP8L", "VP8 ", "ALPH": guard addImage(tag, p, size) else { return nil }
                case "ANIM", "ANMF": return nil
                default: break // do not nest a second RIFF header or still-image metadata
                }
                p = end
            }
        }
        guard found else { return nil }
        var payload = Data(count: 6) // x = y = 0
        payload.append(contentsOf: le24(width - 1))
        payload.append(contentsOf: le24(height - 1))
        payload.append(contentsOf: le24(delayMs))
        payload.append(0x02) // full replacement, including transparent pixels
        payload.append(image)
        return (chunk("ANMF", payload), alpha)
    }
}

// MARK: - Standalone VP8L encoder for RGBA snapshots

extension WebPEncoder {
    /// WebP lossless, sections 5–6 (https://developers.google.com/speed/webp/docs/webp_lossless_bitstream_specification).
    /// Canonical codes are supplied reversed because the stream itself is little-bit-first.
    private struct BitWriter {
        var bytes: [UInt8] = []
        private var pending: UInt64 = 0
        private var used = 0

        @inline(__always) mutating func put(_ value: Int, _ width: Int) {
            pending |= UInt64(value) << used
            used += width
            while used >= 8 {
                bytes.append(UInt8(truncatingIfNeeded: pending))
                pending >>= 8
                used -= 8
            }
        }

        mutating func finish() {
            if used != 0 { put(0, 8 - used) }
        }

        /// For R/B/A use 256 codes of length 8; for G/length use 232 codes
        /// of length 8 and 48 of length 9. Both are complete binary trees.
        /// Encode these lengths with the two-symbol {8,9} code-length tree.
        mutating func tree(green: Bool = false) {
            put(0, 1)
            put(13 - 4, 4)
            for symbol in [17,18,0,1,2,3,4,5,16,6,7,8,9] {
                put(symbol == 8 || symbol == 9 ? 1 : 0, 3)
            }
            put(0, 1) // use all symbols
            for _ in 0..<(green ? 232 : 256) { put(0, 1) }
            if green { for _ in 0..<48 { put(1, 1) } }
        }
    }

    private static let reversedBytes: [Int] = (0..<256).map { x in
        var v = x, y = 0
        for _ in 0..<8 { y = (y << 1) | (v & 1); v >>= 1 }
        return y
    }

    /// Encode a single, straight RGBA8 frame directly into an ANMF chunk.
    /// Uses literal pixels and overlapping LZ77 runs from the left or above.
    /// Full canvas + no blending prevents previous pixels showing through.
    /// No ImageIO writer, dynamic libraries, temporary stills or network.
    static func losslessFrameData(rgba: [UInt8], width: Int, height: Int,
                                  delayMs: Int) throws -> (data: Data, alpha: Bool)? {
        guard (1...16384).contains(width), (1...16384).contains(height),
              width * height <= 67_108_864, rgba.count == 4 * width * height,
              (1...0xffffff).contains(delayMs) else { return nil }
        try Task.checkCancellation()
        var bits = BitWriter()
        // Reserve both chunk headers in this same frame buffer; backfill their
        // different sizes (inner VP8L excludes its own padding) after encoding.
        bits.bytes.reserveCapacity(min(rgba.count + 256, 131_072))
        bits.bytes.append(contentsOf: "ANMF".utf8)
        bits.bytes += [UInt8](repeating: 0, count: 10)
        bits.bytes += le24(width - 1)
        bits.bytes += le24(height - 1)
        bits.bytes += le24(delayMs)
        bits.bytes.append(2)
        bits.bytes.append(contentsOf: "VP8L".utf8)
        bits.bytes += [0,0,0,0,0x2f]
        var alpha = false
        let count = width * height
        let codes = reversedBytes
        try rgba.withUnsafeBytes { raw in
            @inline(__always) func pixel(_ i: Int) -> UInt32 {
                raw.loadUnaligned(fromByteOffset: i * 4, as: UInt32.self)
            }
            for p in 0..<count {
                if raw[p * 4 + 3] != 255 { alpha = true; break }
            }
            bits.put(width - 1, 14); bits.put(height - 1, 14)
            bits.put(alpha ? 1 : 0, 1); bits.put(0, 3)
            bits.put(0, 3) // no transforms, no color cache, one prefix-code group
            bits.tree(green: true)
            bits.tree(); bits.tree()
            if alpha { bits.tree() }
            else { bits.put(5, 3); bits.put(255, 8) } // single-symbol A = 255
            bits.put(3, 3); bits.put(0, 1); bits.put(1, 8) // distances 1 (above), 2 (left)
            var i = 0, nextCheck = 0
            while i < count {
                if i >= nextCheck {
                    try Task.checkCancellation()
                    nextCheck = i + 65536
                }
                let color = pixel(i)
                let left = i > 0 && pixel(i - 1) == color
                if left || (i >= width && pixel(i - width) == color) {
                    let distance = left ? 1 : width
                    let limit = min(count, i + 4096)
                    var end = i + 1
                    while end < limit && pixel(end) == pixel(end - distance) { end += 1 }
                    if end - i >= 2 {
                        let n = end - i - 1
                        let extra = max(0, Int.bitWidth - n.leadingZeroBitCount - 2)
                        let prefix = (extra << 1) + (n >> extra)
                        let code = 232 + 256 + prefix
                        bits.put((codes[code >> 1] | ((code & 1) << 8)), 9)
                        bits.put(n & ((1 << extra) - 1), extra)
                        bits.put(left ? 1 : 0, 1)
                        i = end
                        continue
                    }
                }
                let k = i * 4
                let g = Int(raw[k + 1])
                if g < 232 { bits.put(codes[g], 8) }
                else {
                    let code = 232 + g
                    bits.put(codes[code >> 1] | ((code & 1) << 8), 9)
                }
                bits.put(codes[Int(raw[k])], 8)
                bits.put(codes[Int(raw[k + 2])], 8)
                if alpha { bits.put(codes[Int(raw[k + 3])], 8) }
                i += 1
            }
        }
        bits.finish()
        bits.bytes.replaceSubrange(28..<32, with: le32(bits.bytes.count - 32))
        if bits.bytes.count & 1 != 0 { bits.bytes.append(0) }
        bits.bytes.replaceSubrange(4..<8, with: le32(bits.bytes.count - 8))
        return (Data(bits.bytes), alpha)
    }
}

// MARK: - The app and the portable acceptance harness use the same stream.

enum AnimatedFileWriter {
    enum Format: String, CaseIterable { case gif, apng, webp }
    enum Problem: LocalizedError {
        case dimensions, invalidFrame, cannotCreate, fileTooLarge
        var errorDescription: String? {
            switch self {
            case .dimensions: return "动图尺寸、时长或帧率超出支持范围"
            case .invalidFrame: return "无法读取完整的动图帧"
            case .cannotCreate: return "无法创建动图文件，请检查可用空间"
            case .fileTooLarge: return "WebP 文件过大，请缩小画布或缩短动画"
            }
        }
    }

    /// Each callback supplies one full frame of straight RGBA8. The temporary
    /// sibling is never shared. A failed render, write or cancellation leaves
    /// the destination absent and never overwrites an existing file.
    static func write(to url: URL, format: Format, width: Int, height: Int, frames: Int,
                      numerator: Int, denominator: Int,
                      render: (Int) throws -> [UInt8], progress: (Double) -> Void) throws {
        guard (1...16384).contains(width), (1...16384).contains(height),
              width * height <= 67_108_864, (1...Int(Int32.max)).contains(frames),
              (1...65535).contains(numerator), (1...65535).contains(denominator),
              numerator >= denominator, numerator <= denominator * (format == .gif ? 50 : 120)
        else { throw Problem.dimensions }
        try Task.checkCancellation()
        let start: Data
        switch format {
        case .gif: start = GIFEncoder.header(width: width, height: height)
        case .apng: start = APNGEncoder.header(width: width, height: height, frameCount: frames)
        case .webp: start = Data(count: WebPEncoder.headerSize)
        }
        let fm = FileManager.default
        let part = url.deletingLastPathComponent().appendingPathComponent(UUID().uuidString + ".part")
        guard url.isFileURL, !fm.fileExists(atPath: url.path),
              fm.createFile(atPath: part.path, contents: start) else { throw Problem.cannotCreate }
        defer { try? fm.removeItem(at: part) }
        let file = try FileHandle(forWritingTo: part)
        var closed = false
        defer { if !closed { try? file.close() } }
        try file.seekToEnd()
        var hasAlpha = false
        var fileSize = start.count

        func append(_ i: Int) throws {
            let px = try render(i)
            guard px.count == width * height * 4 else { throw Problem.invalidFrame }
            let block: Data
            switch format {
            case .gif:
                let delay = AnimationTiming.delay(frame: i, fps: numerator, units: 100 * denominator)
                let frame = GIFEncoder.Frame(rgba: px, width: width, height: height, delayCs: delay)
                guard let body = GIFEncoder.frameData(frame) else { throw Problem.invalidFrame }
                block = body
            case .apng:
                let frame = APNGEncoder.Frame(rgba: px, width: width, height: height,
                                              delayNum: denominator, delayDen: numerator)
                guard let body = APNGEncoder.frameData(frame, index: i) else { throw Problem.invalidFrame }
                block = body
            case .webp:
                let delay = AnimationTiming.delay(frame: i, fps: numerator, units: 1000 * denominator)
                guard let frame = try WebPEncoder.losslessFrameData(rgba: px, width: width,
                                                                    height: height, delayMs: delay)
                else { throw Problem.invalidFrame }
                hasAlpha = hasAlpha || frame.alpha
                block = frame.data
                guard fileSize + block.count - 8 <= Int(UInt32.max) else { throw Problem.fileTooLarge }
            }
            try Task.checkCancellation()
            try file.write(contentsOf: block)
            fileSize += block.count
        }

        for i in 0..<frames {
            try Task.checkCancellation()
            #if canImport(ObjectiveC)
            try autoreleasepool { try append(i) }
            #else
            try append(i)
            #endif
            if i + 1 < frames { progress(Double(i + 1) / Double(frames)) }
        }
        switch format {
        case .gif: try file.write(contentsOf: Data([0x3B]))
        case .apng: try file.write(contentsOf: APNGEncoder.trailer)
        case .webp:
            guard let header = WebPEncoder.header(fileSize: fileSize, width: width, height: height,
                                                 hasAlpha: hasAlpha) else { throw Problem.fileTooLarge }
            try file.seek(toOffset: 0)
            try file.write(contentsOf: header)
        }
        try file.close()
        closed = true
        try Task.checkCancellation()
        try fm.moveItem(at: part, to: url)
        progress(1)
    }
}
