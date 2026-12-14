import Foundation

/// Baseline sequential JFIF, full 4:4:4 to avoid chroma bleeding on thin
/// colored lines. One quantizer and explicitly declared canonical Huffman
/// tables; no system JPEG capability, platform framework or temp file needed.
enum FrameJPEG {
    private typealias Row = SIMD8<Float>
    private static let basis: [Row] = (0..<8).map { u in
        var row = Row()
        for x in 0..<8 {
            let angle = Double((2 * x + 1) * u) * Double.pi / 16
            row[x] = Float(cos(angle) * (u == 0 ? sqrt(0.125) : 0.5))
        }
        return row
    }
    private static let zigzag = [
        0,1,8,16,9,2,3,10, 17,24,32,25,18,11,4,5,
        12,19,26,33,40,48,41,34, 27,20,13,6,7,14,21,28,
        35,42,49,56,57,50,43,36, 29,22,15,23,30,37,44,51,
        58,59,52,45,38,31,39,46, 53,60,61,54,47,55,62,63
    ]
    private struct Bits {
        var bytes: [UInt8] = []
        var pending = 0
        var count = 0
        mutating func put(_ bits: Int, _ length: Int) {
            pending = (pending << length) | bits
            count += length
            while count >= 8 {
                count -= 8
                let b = UInt8(truncatingIfNeeded: pending >> count)
                bytes.append(b)
                if b == 255 { bytes.append(0) }
            }
            pending &= (1 << count) - 1
        }
        mutating func flush() {
            if count > 0 { put((1 << (8-count))-1, 8-count) }
        }
        mutating func signed(_ v: Int, _ length: Int) {
            put(v >= 0 ? v : (1 << length) - 1 + v, length)
        }
    }

    private struct ACTable {
        var segment: [UInt8] = []
        var codes = [(Int, Int)](repeating: (0,0), count: 256)
        init() {
            // Short EOB and low frequencies first. Remaining symbols fit at
            // length 9, leaving the all-ones code reserved for byte stuffing.
            var symbols: [UInt8] = [0,1,2,3,4,0x11]
            for run in 0..<16 {
                for size in 1...10 {
                    let symbol = UInt8(run * 16 + size)
                    if !symbols.contains(symbol) { symbols.append(symbol) }
                }
            }
            symbols.append(0xf0)
            let counts: [UInt8] = [0,1,2,3,0,0,0,0,156,0,0,0,0,0,0,0]
            segment = [0x10] + counts + symbols
            var index = 0, code = 0
            for (i, n) in counts.enumerated() {
                for _ in 0..<n {
                    codes[Int(symbols[index])] = (code, i+1)
                    index += 1; code += 1
                }
                code <<= 1
            }
        }
    }
    private static let ac = ACTable()

    private static func block(_ values: [Row], _ inverse: [Row], _ previous: inout Int,
                              _ bits: inout Bits) {
        let matrix = basis
        var horizontal = [Row](repeating: Row(), count: 8)
        for y in 0..<8 {
            for u in 0..<8 { horizontal[y][u] = (values[y] * matrix[u]).sum() }
        }
        var output = [Row](repeating: Row(), count: 8)
        for v in 0..<8 {
            var row = Row()
            for y in 0..<8 { row += horizontal[y] * matrix[v][y] }
            output[v] = (row * inverse[v]).rounded(.toNearestOrAwayFromZero)
        }
        let dc = Int(output[0][0]), delta = dc - previous
        previous = dc
        let n = Int.bitWidth - abs(delta).leadingZeroBitCount
        bits.put(n, 4)
        bits.signed(delta, n)
        var zeros = 0
        for j in zigzag.dropFirst() {
            let value = Int(output[j >> 3][j & 7])
            if value == 0 { zeros += 1; continue }
            while zeros >= 16 {
                let zrl = ac.codes[0xf0]; bits.put(zrl.0, zrl.1)
                zeros -= 16
            }
            let size = Int.bitWidth - abs(value).leadingZeroBitCount
            let code = ac.codes[zeros * 16 + size]
            bits.put(code.0, code.1)
            bits.signed(value, size)
            zeros = 0
        }
        if zeros > 0 { bits.put(0, 2) }
    }

    static func encode(_ pixels: [UInt8], _ width: Int, _ height: Int, _ quality: Int) throws -> Data {
        var data = Data([255,216])
        func word(_ n: Int) -> [UInt8] { [UInt8(n >> 8), UInt8(n & 255)] }
        func part(_ tag: UInt8, _ body: [UInt8]) {
            data.append(contentsOf: [255,tag])
            data.append(contentsOf: word(body.count + 2))
            data.append(contentsOf: body)
        }
        part(0xe0, [74,70,73,70,0,1,1,0,0,1,0,1,0,0])
        let scale = quality < 50 ? 5000 / quality : 200 - quality * 2
        var q = [UInt8](repeating: 1, count: 64), inverse = [Row](repeating: Row(), count: 8)
        for i in 0..<64 {
            let x = i & 7, y = i >> 3
            let frequency = 8 + 2*(x + y) + x*x + y*y
            q[i] = UInt8(clamping: max(1, (frequency * scale + 50) / 100))
            inverse[y][x] = 1 / Float(q[i])
        }
        part(0xdb, [0] + zigzag.map { q[$0] })
        let dimensions = word(height) + word(width)
        part(0xc0, [8] + dimensions + [3, 1,0x11,0, 2,0x11,0, 3,0x11,0])
        let dcLengths: [UInt8] = [0,0,0,12,0,0,0,0,0,0,0,0,0,0,0,0]
        let dcCodes: [UInt8] = (0...11).map { UInt8($0) }
        let dcSegment: [UInt8] = [0] + dcLengths + dcCodes
        part(0xc4, dcSegment + ac.segment)
        part(0xda, [3,1,0,2,0,3,0,0,63,0])

        var bits = Bits()
        bits.bytes.reserveCapacity(width * height / 2)
        var lastY = 0, lastU = 0, lastV = 0
        var luminance = [Row](repeating: Row(), count: 8), u = luminance, v = luminance
        for top in stride(from: 0, to: height, by: 8) {
            try Task.checkCancellation()
            for left in stride(from: 0, to: width, by: 8) {
                for y in 0..<8 {
                    let base = min(top + y, height - 1) * width
                    for x in 0..<8 {
                        let pos = 4 * (base + min(left + x, width - 1))
                        let w = 255 - Int(pixels[pos + 3])
                        let r = Float(min(255, Int(pixels[pos+2]) + w))
                        let g = Float(min(255, Int(pixels[pos+1]) + w))
                        let b = Float(min(255, Int(pixels[pos]) + w))
                        luminance[y][x] = 0.299*r + 0.587*g + 0.114*b - 128
                        u[y][x] = -0.168736*r - 0.331264*g + 0.5*b
                        v[y][x] = 0.5*r - 0.418688*g - 0.081312*b
                    }
                }
                block(luminance, inverse, &lastY, &bits)
                block(u, inverse, &lastU, &bits)
                block(v, inverse, &lastV, &bits)
            }
        }
        bits.flush()
        data.append(contentsOf: bits.bytes)
        data.append(contentsOf: [255,217])
        return data
    }
}
