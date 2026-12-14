import Foundation

/// PIZ as defined by the OpenEXR reference file format: rank the 16-bit
/// words that actually occur, transform each independent word plane, then
/// transmit one canonical codebook plus run-length coded symbols. Limits are
/// taken from the validated, uncompressed scanline geometry, not the file.
enum EXRPiz {
    typealias Problem = EXRImage.Problem

    private struct Plane {
        let offset: Int     // Start in the channel-contiguous word array
        let byteOffset: Int // Start of this channel in a single scanline
        let step: Int       // One word for HALF, two interleaved for FLOAT
    }

    private static func planes(_ widths: [Int], _ width: Int, _ lines: Int) -> [Plane] {
        var bytes = 0
        return widths.map { size in
            defer { bytes += size * width }
            return Plane(offset: bytes / 2 * lines, byteOffset: bytes, step: size / 2)
        }
    }

    /// The two lifting bases are selected by rank count. Wide arithmetic
    /// wraps modulo 2^16; the compact basis uses signed high frequencies.
    @inline(__always) private static func lift(_ v: inout [UInt16], _ i: Int, _ j: Int, wide: Bool, inverse: Bool) {
        let a = Int(v[i]), b = Int(v[j])
        let x: Int, y: Int
        if wide {
            if inverse {
                y = a - (b >> 1)
                x = y + b - 32768
            } else {
                let biased = a ^ 32768
                x = ((biased + b) >> 1) + (biased < b ? 32768 : 0)
                y = biased - b
            }
        } else {
            let s = Int(Int16(bitPattern: v[i])), t = Int(Int16(bitPattern: v[j]))
            if inverse {
                x = s + ((t + 1) >> 1)
                y = x - t
            } else {
                x = (s + t) >> 1
                y = s - t
            }
        }
        v[i] = UInt16(truncatingIfNeeded: x)
        v[j] = UInt16(truncatingIfNeeded: y)
    }

    /// Each scale visits only the low-low samples of the preceding scale.
    /// Strip off incomplete tails; an odd final row/column is transformed
    /// on its one available axis. Reverse axis order on reconstruction.
    private static func wavelet(_ words: inout [UInt16], planes: [Plane], width: Int, lines: Int,
                                wide: Bool, inverse: Bool) throws {
        var scales = [Int]()
        var scale = 1
        while scale * 2 <= min(width, lines) { scales.append(scale); scale *= 2 }
        if inverse { scales.reverse() }
        for p in planes {
            for lane in 0..<p.step {
                let start = p.offset + lane
                for s in scales {
                    try Task.checkCancellation()
                    let nx = width / s, ny = lines / s
                    let dx = p.step * s, dy = width * dx
                    for pass in 0..<2 {
                        if (pass == 0) != inverse {
                            for y in 0..<ny {
                                let base = start + y * dy
                                for x in 0..<(nx / 2) {
                                    let i = base + (2 * x) * dx
                                    lift(&words, i, i + dx, wide: wide, inverse: inverse)
                                }
                            }
                        } else {
                            for y in 0..<(ny / 2) {
                                let base = start + (2 * y) * dy
                                for x in 0..<nx {
                                    let i = base + x * dx
                                    lift(&words, i, i + dy, wide: wide, inverse: inverse)
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    static func pack(_ raw: [UInt8], width: Int, lines: Int, widths: [Int]) throws -> [UInt8] {
        guard raw.count > 32 else { return raw }
        let channels = planes(widths, width, lines)
        let rowBytes = raw.count / lines
        var words = [UInt16](repeating: 0, count: raw.count / 2)
        var bitmap = [UInt8](repeating: 0, count: 8192)
        for p in channels {
            for y in 0..<lines {
                let byteBase = p.byteOffset + y * rowBytes
                let wordBase = p.offset + y * width * p.step
                for n in 0..<(width * p.step) {
                    let i = byteBase + n * 2
                    let value = UInt16(raw[i]) | UInt16(raw[i+1]) << 8
                    words[wordBase + n] = value
                    bitmap[Int(value >> 3)] |= 1 << Int(value & 7)
                }
            }
        }
        bitmap[0] &= 254 // The zero rank is implicit.
        let lo = bitmap.firstIndex { $0 != 0 } ?? 8191
        let hi = bitmap.lastIndex { $0 != 0 } ?? 0
        if hi - lo + 29 >= raw.count { return raw }
        var lut = [UInt16](repeating: 0, count: 65536)
        var rank = 0
        if lo <= hi {
            for i in lo...hi where bitmap[i] != 0 {
                for b in 0..<8 where bitmap[i] & (1 << b) != 0 {
                    rank += 1
                    lut[i * 8 + b] = UInt16(rank)
                }
            }
        }
        for i in words.indices { words[i] = lut[Int(words[i])] }
        try wavelet(&words, planes: channels, width: width, lines: lines, wide: rank >= 16384, inverse: false)
        let encoded = try encodeSymbols(words)
        var out = [UInt8(lo & 255), UInt8(lo >> 8), UInt8(hi & 255), UInt8(hi >> 8)]
        if lo <= hi { out.append(contentsOf: bitmap[lo...hi]) }
        out.append(contentsOf: le(encoded.count))
        out.append(contentsOf: encoded)
        return out
    }

    static func unpack(_ bytes: [UInt8], width: Int, lines: Int, widths: [Int]) throws -> [UInt8] {
        guard bytes.count >= 28 else { throw Problem.structure }
        let lo = Int(bytes[0]) + Int(bytes[1]) * 256
        let hi = Int(bytes[2]) + Int(bytes[3]) * 256
        let end = 4 + max(0, hi - lo + 1)
        guard lo < 8192, hi < 8192, end + 24 <= bytes.count,
              u32(bytes, end) == bytes.count - end - 4 else { throw Problem.structure }
        var reverse: [UInt16] = [0]
        for i in 4..<end where bytes[i] != 0 {
            for bit in 0..<8 where bytes[i] & (1 << bit) != 0 {
                let value = (lo + i - 4) * 8 + bit
                guard value > 0 else { throw Problem.structure }
                reverse.append(UInt16(value))
            }
        }
        let rowBytes = width * widths.reduce(0,+)
        let channels = planes(widths, width, lines)
        var words = try decodeSymbols(bytes, offset: end + 4, expected: lines * rowBytes / 2)
        try wavelet(&words, planes: channels, width: width, lines: lines, wide: reverse.count > 16384, inverse: true)
        var out = [UInt8](repeating: 0, count: rowBytes * lines)
        for p in channels {
            for y in 0..<lines {
                let byteBase = p.byteOffset + y * rowBytes
                let wordBase = p.offset + y * width * p.step
                for n in 0..<(width * p.step) {
                    let k = Int(words[wordBase + n])
                    guard k < reverse.count else { throw Problem.structure }
                    let v = reverse[k]
                    out[byteBase + 2 * n] = UInt8(truncatingIfNeeded: v)
                    out[byteBase + 2 * n + 1] = UInt8(v >> 8)
                }
            }
        }
        return out
    }

    // MARK: - Canonical, MSB-first Huffman stream

    private static func le(_ n: Int) -> [UInt8] {
        [0,8,16,24].map { UInt8(truncatingIfNeeded: n >> $0) }
    }
    private static func u32(_ bytes: [UInt8], _ i: Int) -> Int {
        Int(bytes[i]) | Int(bytes[i+1]) << 8 | Int(bytes[i+2]) << 16 | Int(bytes[i+3]) << 24
    }

    private struct Writer {
        var bytes: [UInt8] = []
        var bits = 0
        private var pending: UInt64 = 0
        mutating func push(_ v: Int, _ n: Int) {
            // This encoder's maximum tree depth is much smaller than 56
            // for a bounded block. The reader accepts up to 58 by spec.
            pending = (pending << n) | UInt64(v)
            var occupied = (bits & 7) + n
            bits += n
            while occupied >= 8 {
                occupied -= 8
                bytes.append(UInt8(truncatingIfNeeded: pending >> occupied))
            }
        }
        mutating func finish() {
            if bits & 7 != 0 { bytes.append(UInt8(truncatingIfNeeded: pending << (8 - (bits & 7)))) }
        }
    }

    private struct Reader {
        let bytes: [UInt8]
        var bit: Int
        let end: Int
        mutating func get(_ n: Int) throws -> Int {
            guard n <= end - bit else { throw Problem.structure }
            let i = bit >> 3, shift = bit & 7
            bit += n
            var v = Int(bytes[i]) << 8
            if shift + n > 8 { v |= Int(bytes[i + 1]) }
            return (v >> (16 - shift - n)) & ((1 << n) - 1)
        }
    }

    /// Lengths define a reverse canonical code: longer codewords sort first.
    /// Reject under/over-subscribed codebooks before reading symbol data.
    private static func starts(_ counts: [Int]) throws -> [Int] {
        var table = [Int](repeating: 0, count: 59)
        var slots = 0
        for n in (1...58).reversed() {
            table[n] = slots
            slots += counts[n]
            guard slots & 1 == 0 else { throw Problem.structure }
            slots >>= 1
        }
        guard slots == 1 else { throw Problem.structure }
        return table
    }

    /// Merge the smallest pair from two sorted queues (leaves and branches).
    /// The parent array avoids recursion, even on a deliberately skewed image.
    private static func lengths(_ words: [UInt16]) -> (lo: Int, hi: Int, lengths: [Int]) {
        var frequencies = [Int](repeating: 0, count: 65537)
        for word in words { frequencies[Int(word)] += 1 }
        let lo = frequencies.firstIndex(where: { $0 > 0 }) ?? 0
        let hi = (frequencies.lastIndex(where: { $0 > 0 }) ?? 0) + 1
        frequencies[hi] = 1 // pseudo-symbol for a following 8-bit repeat count
        let leaves = (lo...hi).filter { frequencies[$0] > 0 }.sorted {
            frequencies[$0] == frequencies[$1] ? $0 < $1 : frequencies[$0] < frequencies[$1]
        }
        let n = leaves.count
        var weights = leaves.map { frequencies[$0] }
        var parent = [Int](repeating: 0, count: 2 * n - 1)
        var a = 0, b = n
        func next() -> Int {
            if a < n && (b == weights.count || weights[a] <= weights[b]) {
                defer { a += 1 }; return a
            }
            defer { b += 1 }; return b
        }
        for _ in 1..<n {
            let i = next(), j = next()
            parent[i] = weights.count; parent[j] = weights.count
            weights.append(weights[i] + weights[j])
        }
        var lengths = [Int](repeating: 0, count: hi + 1)
        for i in (0..<(2*n - 2)).reversed() {
            parent[i] = parent[parent[i]] + 1
            if i < n { lengths[leaves[i]] = parent[i] }
        }
        return (lo, hi, lengths)
    }

    private static func encodeSymbols(_ words: [UInt16]) throws -> [UInt8] {
        let (lo, hi, sizes) = lengths(words)
        var counts = [Int](repeating: 0, count: 59)
        var table = Writer()
        var i = lo
        while i <= hi {
            let n = sizes[i]
            guard n <= 56 else { throw Problem.structure }
            if n > 0 {
                counts[n] += 1
                table.push(n, 6)
                i += 1
            } else {
                let start = i
                while i <= hi && i - start < 261 && sizes[i] == 0 { i += 1 }
                let count = i - start
                if count >= 6 { table.push(63, 6); table.push(count - 6, 8) }
                else { table.push(count == 1 ? 0 : 57 + count, 6) }
            }
        }
        table.finish()
        var codes = [Int](repeating: 0, count: hi + 1)
        var next = try starts(counts)
        for id in lo...hi where sizes[id] != 0 {
            codes[id] = next[sizes[id]]
            next[sizes[id]] += 1
        }
        var payload = Writer()
        i = 0
        while i < words.count {
            let id = Int(words[i])
            var j = i + 1
            while j < min(i + 256, words.count) && words[i] == words[j] { j += 1 }
            payload.push(codes[id], sizes[id])
            if (j - i - 1) * sizes[id] > sizes[hi] + 8 {
                payload.push(codes[hi], sizes[hi])
                payload.push(j - i - 1, 8)
            } else {
                for _ in (i+1)..<j { payload.push(codes[id], sizes[id]) }
            }
            i = j
        }
        payload.finish()
        var encoded = le(lo) + le(hi) + le(table.bytes.count) + le(payload.bits) + le(0)
        encoded.append(contentsOf: table.bytes)
        encoded.append(contentsOf: payload.bytes)
        return encoded
    }

    private static func decodeSymbols(_ bytes: [UInt8], offset: Int, expected: Int) throws -> [UInt16] {
        let lo = u32(bytes, offset), hi = u32(bytes, offset + 4)
        let tableBytes = u32(bytes, offset + 8), bitCount = u32(bytes, offset + 12)
        let start = offset + 20 + tableBytes
        guard lo < hi, hi <= 65536, tableBytes > 0, tableBytes <= 65537,
              bitCount > 0, start + (bitCount + 7) / 8 == bytes.count else { throw Problem.structure }
        var table = Reader(bytes: bytes, bit: (offset + 20) * 8, end: start * 8)
        var symbols = [[Int]](repeating: [], count: 59)
        var cursor = lo
        while cursor <= hi {
            let size = try table.get(6)
            if size == 63 { cursor += 6 + (try table.get(8)) }
            else if size >= 59 { cursor += size - 57 }
            else {
                if size > 0 { symbols[size].append(cursor) }
                cursor += 1
            }
        }
        guard cursor == hi + 1, table.end - table.bit < 8,
              symbols.contains(where: { $0.last == hi }) else { throw Problem.structure }
        let first = try starts(symbols.map { $0.count })
        var payload = Reader(bytes: bytes, bit: start * 8, end: start * 8 + bitCount)
        var out: [UInt16] = []
        out.reserveCapacity(expected)
        while payload.bit < payload.end {
            guard out.count < expected else { throw Problem.structure }
            var code = 0, depth = 0
            repeat {
                guard depth < 58 else { throw Problem.structure }
                code = code * 2 + (try payload.get(1))
                depth += 1
            } while code < first[depth] || code - first[depth] >= symbols[depth].count
            let id = symbols[depth][code - first[depth]]
            if id == hi {
                let n = try payload.get(8)
                guard n > 0, n <= expected - out.count, let value = out.last else { throw Problem.structure }
                out.append(contentsOf: repeatElement(value, count: n))
            } else {
                out.append(UInt16(id))
            }
        }
        guard out.count == expected else { throw Problem.structure }
        return out
    }
}
