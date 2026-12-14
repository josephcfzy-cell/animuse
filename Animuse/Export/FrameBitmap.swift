import Foundation

/// No platform-specific encoders or implicit channel conversions. All four
/// formats are shared by the phone and the independent command-line worker.
enum FrameBitmap {
    private static let tiffTagCount = 14
    static let tiffHeaderSize = 8 + 2 + tiffTagCount * 12 + 4 + 8 + 2 * 8

    /// Called after frame dimensions and format/profile have been checked.
    /// JPEG and SVG remain variable-sized; ZipWriter checks every entry.
    static func maximumSize(format: FrameFormat, profile: FrameProfile, width w: Int, height h: Int) -> Int {
        switch format {
        case .bmp:
            return profile == .bmp32 ? 122 + 4*w*h : 54 + ((w*3 + 3) & ~3) * h
        case .tga:
            return 18 + (w*4 + (profile == .tgaRLE ? (w + 127) / 128 : 0)) * h
        case .tiff:
            let row = w * (profile.isDeep ? 8 : 4)
            return tiffHeaderSize + (row + (profile.usesPackBits ? (row + 127) / 128 : 0)) * h
        case .svg, .jpg: return 0
        }
    }

    static func encode(bgra: [UInt8], width: Int, height: Int,
                       format: FrameFormat, quality: Int = 92, profile: FrameProfile = .standard) throws -> Data {
        guard (1...16_384).contains(width), (1...16_384).contains(height),
              width * height <= 9_437_184, bgra.count == width * height * 4 else {
            throw FrameDeliveryProblem.pixels
        }
        guard profile.supports(format), (1...100).contains(quality) else { throw FrameDeliveryProblem.format }
        try Task.checkCancellation()
        switch format {
        case .jpg:
            return try FrameJPEG.encode(bgra, width, height, quality)
        case .bmp where profile == .standard:
            let stride = (width * 3 + 3) & ~3, n = stride * height
            var header = Data([0x42, 0x4D])
            for v in [54 + n, 0, 54, 40, width, height] { header.appendLE(UInt32(v)) }
            header.appendLE(UInt16(1)); header.appendLE(UInt16(24))
            for v in [0, n, 2835, 2835, 0, 0] { header.appendLE(UInt32(v)) }
            var bytes = [UInt8](repeating: 0, count: n)
            for row in 0..<height {
                try Task.checkCancellation()
                var j = (height - 1 - row) * stride
                var i = row * width * 4
                for _ in 0..<width {
                    let white = 255 - Int(bgra[i+3])
                    for k in 0..<3 { bytes[j+k] = UInt8(clamping: Int(bgra[i+k]) + white) }
                    j += 3; i += 4
                }
            }
            header.append(contentsOf: bytes)
            return header
        case .bmp, .tga, .tiff:
            return try straightAlpha(bgra, width, height, format, profile)
        case .svg: throw FrameDeliveryProblem.format
        }
    }

    /// Only one raw row and at most one packed row besides the destination.
    /// 16-bit TIFF divides *before* rounding; there is no intermediate 8-bit
    /// straight-alpha image, nor any claim of HDR from an 8-bit texture.
    private static func straightAlpha(_ bgra: [UInt8], _ w: Int, _ h: Int,
                                      _ format: FrameFormat, _ profile: FrameProfile) throws -> Data {
        let tiff = format == .tiff, deep = profile.isDeep
        let packed = profile.usesPackBits || profile == .tgaRLE
        let maximum = maximumSize(format: format, profile: profile, width: w, height: h)
        var data = Data()
        data.reserveCapacity(packed ? min(maximum, 2*1024*1024) : maximum)
        if tiff {
            data.append(Data(count: tiffHeaderSize))
        } else if format == .bmp {
            // BITMAPV4HEADER, positive height (bottom-up), BI_BITFIELDS.
            data.append(contentsOf: [0x42, 0x4D])
            for v in [maximum, 0, 122, 108, w, h] { data.appendLE(UInt32(v)) }
            data.appendLE(UInt16(1)); data.appendLE(UInt16(32))
            for v in [3, w*h*4, 2835, 2835, 0, 0] { data.appendLE(UInt32(v)) }
            for mask: UInt32 in [0x00FF0000, 0x0000FF00, 0x000000FF, 0xFF000000, 0x73524742] { data.appendLE(mask) }
            data.append(Data(count: 48)) // sRGB: endpoints and gamma unused.
        } else {
            data.append(contentsOf: [0,0,packed ? 10 : 2, 0,0,0,0,0, 0,0,0,0])
            data.appendLE(UInt16(w)); data.appendLE(UInt16(h))
            data.append(contentsOf: [32, 0x28]) // Top-left origin, 8 alpha bits.
        }
        let red = tiff ? 0 : 2, blue = 2 - red
        var row = [UInt8](repeating: 0, count: w * (deep ? 8 : 4))
        var packets = [UInt8]()
        if packed { packets.reserveCapacity(row.count + (row.count + 127) / 128) }
        for y in 0..<h {
            try Task.checkCancellation()
            var i = (format == .bmp ? h-1-y : y) * w * 4
            var j = 0
            for _ in 0..<w {
                let a = Int(bgra[i+3])
                if deep {
                    for k in 0..<3 {
                        let v = a == 0 ? 0 : min(65535, (Int(bgra[i+2-k]) * 65535 + a / 2) / a)
                        row[j+2*k] = UInt8(truncatingIfNeeded: v)
                        row[j+2*k+1] = UInt8(v >> 8)
                    }
                    row[j+6] = UInt8(a); row[j+7] = UInt8(a)
                    j += 8
                } else {
                    row[j+3] = UInt8(a)
                    if a > 0 {
                        row[j+red] = UInt8(clamping: (Int(bgra[i+2]) * 255 + a / 2) / a)
                        row[j+1] = UInt8(clamping: (Int(bgra[i+1]) * 255 + a / 2) / a)
                        row[j+blue] = UInt8(clamping: (Int(bgra[i]) * 255 + a / 2) / a)
                    } else {
                        row[j] = 0; row[j+1] = 0; row[j+2] = 0
                    }
                    j += 4
                }
                i += 4
            }
            if packed {
                packetize(row, tiff: tiff, into: &packets)
                data.append(contentsOf: packets)
            } else { data.append(contentsOf: row) }
        }
        if tiff {
            let header = tiffHeader(w, h, profile, data.count - tiffHeaderSize)
            data.replaceSubrange(0..<tiffHeaderSize, with: header)
        }
        guard data.count <= maximum else { throw FrameDeliveryProblem.pixels }
        return data
    }

    /// TGA encodes runs of BGRA pixels; PackBits encodes runs of bytes.
    /// Neither packet type crosses a scanline. If literal fragments would
    /// expand a row excessively, fall back to consecutive 128-unit literals.
    private static func packetize(_ row: [UInt8], tiff: Bool, into out: inout [UInt8]) {
        let unit = tiff ? 1 : 4
        let n = row.count / unit
        func repeats(_ i: Int) -> Bool {
            if i+1 >= n { return false }
            let j = i*unit
            if tiff { return row[j] == row[j+1] }
            return row[j] == row[j+4] && row[j+1] == row[j+5] &&
                   row[j+2] == row[j+6] && row[j+3] == row[j+7]
        }
        func startsRun(_ i: Int) -> Bool { repeats(i) && (!tiff || repeats(i+1)) }
        out.removeAll(keepingCapacity: true)
        var i = 0
        while i < n {
            let start = i, end = min(n, start + 128)
            if startsRun(i) {
                i += 2
                while i < end && repeats(i-1) { i += 1 }
                let length = i - start
                out.append(UInt8(tiff ? 257 - length : 127 + length))
                out.append(contentsOf: row[start*unit..<(start+1)*unit])
            } else {
                i += 1
                while i < end && !startsRun(i) { i += 1 }
                out.append(UInt8(i - start - 1))
                out.append(contentsOf: row[start*unit..<i*unit])
            }
        }
        if out.count > row.count + (n+127)/128 {
            out.removeAll(keepingCapacity: true)
            for start in stride(from: 0, to: n, by: 128) {
                let end = min(start+128, n)
                out.append(UInt8(end-start-1))
                out.append(contentsOf: row[start*unit..<end*unit])
            }
        }
    }

    /// Classic little-endian TIFF. Alpha is explicitly marked unassociated
    /// (ExtraSamples=2), so clients do not unpremultiply twice.
    private static func tiffHeader(_ w: Int, _ h: Int, _ profile: FrameProfile, _ bytes: Int) -> Data {
        var d = Data([0x49,0x49,42,0,8,0,0,0])
        let extras = tiffHeaderSize - 24
        d.appendLE(UInt16(tiffTagCount))
        func tag(_ id: UInt16, _ kind: UInt16, _ value: Int, count: UInt32 = 1) {
            d.appendLE(id); d.appendLE(kind); d.appendLE(count); d.appendLE(UInt32(value))
        }
        tag(256,4,w); tag(257,4,h); tag(258,3,extras,count: 4)
        tag(259,3,profile.usesPackBits ? 32773 : 1); tag(262,3,2); tag(273,4,tiffHeaderSize)
        tag(277,3,4); tag(278,4,h); tag(279,4,bytes)
        tag(282,5,extras+8); tag(283,5,extras+16)
        tag(284,3,1); tag(296,3,2); tag(338,3,2)
        d.appendLE(UInt32(0))
        for _ in 0..<4 { d.appendLE(UInt16(profile.isDeep ? 16 : 8)) }
        for _ in 0..<2 { d.appendLE(UInt32(72)); d.appendLE(UInt32(1)) }
        return d
    }
}
