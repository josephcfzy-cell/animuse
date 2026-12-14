import Foundation

/// Always emits non-interlaced RGBA8/16 with straight alpha. No platform encoder
/// can silently attach a device-dependent profile or swap RGBA and BGRA here.
enum SequencePNG {
    static func encode(bgra: [UInt8], width: Int, height: Int, color: SequenceColor, sixteen: Bool = false) throws -> Data {
        try SequencePixels.validate(width: width, height: height, bytes: bgra.count)
        guard SequenceColor.pngChoices.contains(color) else {
            throw ExportError.unsupportedFormat("PNG 请选择 sRGB、Display P3 或不嵌入配置。")
        }
        if sixteen {
            // Calculate straight channels before quantization. For example,
            // premultiplied 1/2 is 32768, not 128 × 257. Alpha stays exact.
            var pixels = [UInt8](repeating: 0, count: bgra.count * 2)
            for y in 0..<height {
                try Task.checkCancellation()
                for i in stride(from: y * width * 4, to: (y + 1) * width * 4, by: 4) {
                    let a = Int(bgra[i + 3])
                    if a == 0 { continue }
                    let rgb = color == .linearP3 ? color.fromLinearSRGB(SequencePixels.straightLinear(bgra, i)) : .zero
                    for channel in 0..<3 {
                        let code: Int
                        if color == .linearP3 {
                            code = Int((max(0, min(1, SequencePixels.display(rgb[channel]))) * 65535).rounded())
                        } else {
                            code = (min(Int(bgra[i + 2 - channel]), a) * 65535 + a / 2) / a
                        }
                        let offset = 2 * (i + channel)
                        pixels[offset] = UInt8(code >> 8)
                        pixels[offset + 1] = UInt8(truncatingIfNeeded: code)
                    }
                    pixels[i * 2 + 6] = UInt8(a)
                    pixels[i * 2 + 7] = UInt8(a)
                }
            }
            return try write(pixels, width: width, height: height, color: color, depth: 16)
        }
        var pixels = [UInt8](repeating: 0, count: bgra.count)
        for y in 0..<height {
            try Task.checkCancellation()
            let line = y * width * 4
            for i in stride(from: line, to: line + width * 4, by: 4) {
                let alpha = bgra[i + 3]
                if alpha == 0 { continue }
                if color == .linearP3 {
                    let c = color.fromLinearSRGB(SequencePixels.straightLinear(bgra, i))
                    pixels[i] = SequencePixels.byte(SequencePixels.display(c.x))
                    pixels[i + 1] = SequencePixels.byte(SequencePixels.display(c.y))
                    pixels[i + 2] = SequencePixels.byte(SequencePixels.display(c.z))
                } else {
                    pixels[i] = SequencePixels.unpremultiply(bgra[i + 2], alpha)
                    pixels[i + 1] = SequencePixels.unpremultiply(bgra[i + 1], alpha)
                    pixels[i + 2] = SequencePixels.unpremultiply(bgra[i], alpha)
                }
                pixels[i + 3] = alpha
            }
        }
        return try encodeStraight(pixels, width: width, height: height, color: color)
    }

    /// Pixel samples supplied here must already have the chosen transfer
    /// function and primaries. Also used by EXR → embedded sRGB image layers.
    static func encodeStraight(_ pixels: [UInt8], width: Int, height: Int, color: SequenceColor) throws -> Data {
        try SequencePixels.validate(width: width, height: height, bytes: pixels.count)
        return try write(pixels, width: width, height: height, color: color, depth: 8)
    }

    private static func write(_ pixels: [UInt8], width: Int, height: Int, color: SequenceColor, depth: UInt8) throws -> Data {
        var png = Data([137, 80, 78, 71, 13, 10, 26, 10])
        func chunk(_ name: String, _ value: [UInt8]) {
            var content = Data(name.utf8)
            content.append(contentsOf: value)
            png.append(contentsOf: be32(value.count))
            png.append(content)
            png.append(contentsOf: be32(Int(ZipCRC32.checksum(content))))
        }
        chunk("IHDR", be32(width) + be32(height) + [depth, 6, 0, 0, 0])
        switch color {
        case .linearSRGB:
            // Perceptual intent. gAMA and cHRM are an sRGB fallback for
            // legacy readers; never put sRGB and iCCP in the same PNG.
            chunk("sRGB", [0])
            chunk("gAMA", be32(45_455))
            chunk("cHRM", [31_270,32_900,64_000,33_000,30_000,60_000,15_000,6_000].flatMap(be32))
        case .linearP3:
            chunk("iCCP", Array("Display P3".utf8) + [0, 0] + (try SequenceDeflate.pack(displayP3Profile)))
        case .untagged: break
        default: throw ExportError.unsupportedFormat("无效的 PNG 配置。")
        }
        let stride = width * 4 * (Int(depth) / 8)
        var rows = [UInt8](repeating: 0, count: (stride + 1) * height)
        for y in 0..<height {
            try Task.checkCancellation()
            let base = y * stride, offset = base + y
            rows[offset] = 2 // Up
            for x in 0..<stride {
                rows[offset + x + 1] = pixels[base + x] &- (y == 0 ? 0 : pixels[base + x - stride])
            }
        }
        let compressed = try SequenceDeflate.pack(rows)
        try Task.checkCancellation()
        chunk("IDAT", compressed)
        chunk("IEND", [])
        return png
    }

    private static func be32(_ x: Int) -> [UInt8] {
        [UInt8(truncatingIfNeeded: x >> 24), UInt8(truncatingIfNeeded: x >> 16),
         UInt8(truncatingIfNeeded: x >> 8), UInt8(truncatingIfNeeded: x)]
    }

    /// An original ICC v4 matrix/TRC display profile. Build from colorimetry,
    /// not an extracted vendor profile. D65 → ICC D50 Bradford adaptation
    /// is present both in the RGB PCS columns and in the chad tag.
    static let displayP3Profile: [UInt8] = {
        func tag(_ text: String) -> [UInt8] { Array(text.utf8) }
        func fixed(_ numbers: [Double]) -> [UInt8] {
            numbers.flatMap { be32(Int(($0 * 65536).rounded())) }
        }
        func xyz(_ x: Double, _ y: Double, _ z: Double) -> [UInt8] {
            tag("XYZ ") + be32(0) + fixed([x, y, z])
        }
        func local(_ s: String) -> [UInt8] {
            let bytes = s.utf8.flatMap { [UInt8(0), $0] }
            var value = tag("mluc") + be32(0) + be32(1) + be32(12)
            value += tag("enUS") + be32(bytes.count) + be32(28)
            return value + bytes
        }
        var curve = tag("para") + be32(0) + [0, 3, 0, 0]
        curve += fixed([2.4, 1 / 1.055, 0.055 / 1.055, 1 / 12.92, 0.04045])
        let adaptation = [
            1.0478860032, 0.0229187652, -0.0502160953,
            0.0295817825, 0.9904835185, -0.0170787077,
            -0.0092518808, 0.0150726075, 0.7516781336
        ]
        let items: [(String, [UInt8])] = [
            ("desc", local("Animuse Display P3")),
            ("cprt", local("Animuse; generated from Display P3 primaries")),
            ("wtpt", xyz(0.9642, 1.0, 0.8249)),
            ("chad", tag("sf32") + be32(0) + fixed(adaptation)),
            ("rXYZ", xyz(0.5151187009, 0.2411891678, -0.0010504527)),
            ("gXYZ", xyz(0.2919778320, 0.6922440506, 0.0418791201)),
            ("bXYZ", xyz(0.1571034670, 0.0665667815, 0.7840713326)),
            ("rTRC", curve), ("gTRC", curve), ("bTRC", curve)
        ]
        var out = [UInt8](repeating: 0, count: 128)
        out.replaceSubrange(8..<12, with: [4, 0x30, 0, 0])
        out.replaceSubrange(12..<24, with: tag("mntrRGB XYZ "))
        out.replaceSubrange(24..<36, with: [7, 234, 0, 1, 0, 1, 0, 0, 0, 0, 0, 0])
        out.replaceSubrange(36..<40, with: tag("acsp"))
        out.replaceSubrange(68..<80, with: fixed([0.9642, 1, 0.8249]))
        out += be32(items.count)
        var body = [UInt8]()
        for (name, bytes) in items {
            out += tag(name)
            out += be32(132 + items.count * 12 + body.count)
            out += be32(bytes.count)
            body += bytes
            while body.count % 4 != 0 { body.append(0) }
        }
        out += body
        out.replaceSubrange(0..<4, with: be32(out.count))
        return out
    }()
}
