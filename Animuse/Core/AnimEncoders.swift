import Foundation

// MARK: - GIF (LZW, fixed palette: 6×6×6 cube + greys, one transparent slot)

public enum GIFEncoder {
    public struct Frame {
        public var rgba: [UInt8]; public var width: Int; public var height: Int; public var delayCs: Int
        public init(rgba: [UInt8], width: Int, height: Int, delayCs: Int) { self.rgba = rgba; self.width = width; self.height = height; self.delayCs = delayCs }
    }

    /// Encodes frames as a looping GIF. Alpha < 24 → transparent.
    public static func encode(frames: [Frame], loopCount: Int = 0) -> Data {
        guard let first = frames.first else { return Data() }
        let w = first.width, h = first.height
        let palette = cube()
        let transparentIndex: UInt8 = 255
        var out: [UInt8] = []
        out += Array("GIF89a".utf8)
        out += le16(w)
        out += le16(h)
        out += [0x70, 0, 0]
        out += [0x21, 0xFF, 0x0B]
        out += Array("NETSCAPE2.0".utf8)
        out += [3, 1]
        out += le16(loopCount)
        out += [0]
        for f in frames {
            out += [0x21, 0xF9, 4, 0b00000001]
            out += le16(max(2, f.delayCs))
            out += [transparentIndex, 0]
            out += [0x2C]
            out += le16(0)
            out += le16(0)
            out += le16(w)
            out += le16(h)
            out += [0x87]
            for (r, g, b) in palette { out += [r, g, b] }
            out += [8]
            var indices = [UInt8](repeating: 0, count: w * h)
            for i in 0..<(w * h) {
                indices[i] = f.rgba[i * 4 + 3] < 24 ? transparentIndex : nearest(f.rgba[i * 4], f.rgba[i * 4 + 1], f.rgba[i * 4 + 2])
            }
            out += lzw(indices, minCodeSize: 8)
        }
        out += [0x3B]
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

    /// GIF LZW: codes are emitted LSB-first with dynamic code size; dictionary keyed by the byte string.
    static func lzw(_ bytes: [UInt8], minCodeSize: Int) -> [UInt8] {
        let clear = 1 << minCodeSize
        var dict: [String: Int] = [:]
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
        var current = ""
        func key(_ b: UInt8) -> String { current + String(format: "%02x", b) }
        for b in bytes {
            let candidate = key(b)
            if candidate.count <= 2 || dict[candidate] != nil { current = candidate; continue }
            emit(current.count <= 2 ? Int(current, radix: 16)! : dict[current]!)
            if next < 4096 { dict[candidate] = next; next += 1 }
            if next == (1 << codeSize) + 1 && codeSize < 12 { codeSize += 1 }
            current = String(format: "%02x", b)
        }
        if !current.isEmpty { emit(current.count <= 2 ? Int(current, radix: 16)! : dict[current]!) }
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
        let w = first.width, h = first.height
        var out = Data([0x89]) + Data(Array("PNG\r\n\u{1A}\n".utf8))
        func chunk(_ type: String, _ body: [UInt8]) -> Data {
            var d = Data(be32(body.count))
            d += Data(Array(type.utf8))
            d += Data(body)
            var checked: [UInt8] = Array(type.utf8)
            checked += body
            let crc = Int(ZipCRC32.checksum(Data(checked)))
            d += Data(be32(crc))
            return d
        }
        var ihdr: [UInt8] = []
        ihdr += be32(w)
        ihdr += be32(h)
        ihdr += [8, 6, 0, 0, 0]
        out += chunk("IHDR", ihdr)
        out += chunk("acTL", be32(frames.count) + be32(loopCount))
        for (i, f) in frames.enumerated() {
            // fcTL: sequence, width, height, x, y, delay num/den, dispose, blend
            var body: [UInt8] = []
            body += be32(2 * i - (i > 0 ? 1 : 0))
            body += be32(w)
            body += be32(h)
            body += be32(0)
            body += be32(0)
            body += be16(f.delayNum)
            body += be16(max(1, f.delayDen))
            body += [0, 0]
            out += chunk("fcTL", body)
            var raw: [UInt8] = []
            raw.reserveCapacity((w * 4 + 1) * h)
            var prev = [UInt8](repeating: 0, count: w * 4)
            for y in 0..<h {
                let base = y * w * 4
                raw.append(2)   // filter: Up
                for x in 0..<(w * 4) { raw.append(f.rgba[base + x] &- prev[x]) }
                for x in 0..<(w * 4) { prev[x] = f.rgba[base + x] }
            }
            let z = zlib(raw)
            if i == 0 {
                out += chunk("IDAT", z)
            } else {
                var fd: [UInt8] = be32(2 * i)
                fd += z
                out += chunk("fdAT", fd)
            }
        }
        out += chunk("IEND", [])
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

// MARK: - Animated WebP (extended format; frames are VP8L bitstreams encoded by ImageIO on iOS 14+)

public enum WebPEncoder {
    /// Wraps VP8L (lossless) bitstreams into an animated WebP (VP8X + ANIM + ANMF).
    public static func wrap(frames: [Data], width: Int, height: Int, delayMs: Int, loopCount: Int = 0) -> Data {
        guard !frames.isEmpty, width > 0, height > 0 else { return Data() }
        func u24(_ v: Int) -> [UInt8] { [UInt8(v & 0xFF), UInt8((v >> 8) & 0xFF), UInt8((v >> 16) & 0xFF)] }
        var vp8x: [UInt8] = [0, 0, 0, 0x02]
        vp8x += u24(width - 1)
        vp8x += u24(height - 1)
        var anim: [UInt8] = [0, 0, 0, 0]
        anim += [UInt8(loopCount & 0xFF), UInt8((loopCount >> 8) & 0xFF)]
        var body: [UInt8] = Array("VP8X".utf8)
        body += APNGEncoder.be32(vp8x.count)
        body += vp8x
        body += Array("ANIM".utf8)
        body += APNGEncoder.be32(anim.count)
        body += anim
        for f in frames {
            var payload: [UInt8] = []
            payload += u24(0) + u24(0)
            payload += u24(width - 1) + u24(height - 1)
            payload += u24(delayMs)
            payload += [0]
            payload += Array("VP8L".utf8)
            payload += APNGEncoder.be32(f.count)
            payload += Array(f)
            body += Array("ANMF".utf8)
            body += APNGEncoder.be32(payload.count)
            body += payload
        }
        var out = Array("RIFF".utf8)
        out += APNGEncoder.be32(body.count + 4)
        out += Array("WEBP".utf8)
        out += body
        return Data(out)
    }
}
