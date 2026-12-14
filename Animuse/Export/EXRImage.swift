import Foundation

/// OpenEXR v2, single part, increasing-y scanline images, with one independent
/// compressed (or raw) block per compression-specific group of rows.
enum EXRImage {
    typealias RGB = SIMD3<Float>
    struct Frame {
        let width: Int
        let height: Int
        let color: SequenceColor
        let rgba: [UInt8]     // Imported *straight* sRGB proxy for the SDR editor.
        let clipped: Bool
    }
    enum Problem: LocalizedError {
        case structure, layout, size, color, samples, unavailable, dimensions, halfOverflow
        var errorDescription: String? {
            switch self {
            case .structure: return "EXR 文件损坏、不完整或标头无效。"
            case .layout: return "只支持单部分 RGB(A) 扫描线 EXR、半浮点/全浮点、无压缩、ZIP(S)、PIZ、PXR24 或 B44。"
            case .size: return "EXR 限 160 MiB、单帧约 940 万像素，请缩小后再导入。"
            case .color: return "EXR 色彩空间不支持或元数据相互矛盾。"
            case .samples: return "EXR 存在无效的浮点样本或 Alpha。"
            case .unavailable: return "无法读取所选 EXR 文件。"
            case .dimensions: return "浮点底片像素尺寸必须与导出的单帧完全一致，不会自动缩放或裁切。"
            case .halfOverflow: return "底片合成值超出 HALF 范围，请改用 FLOAT。"
            }
        }
    }
    static let maxBytes = 160 * 1024 * 1024

    static func encode(bgra: [UInt8], width: Int, height: Int, options: ExportOptions, clock: FrameClock? = nil,
                       plate: Backplate? = nil) throws -> Data {
        try options.validateSequence()
        guard options.format == .exrSequence else { throw Problem.layout }
        try SequencePixels.validate(width: width, height: height, bytes: bgra.count)
        let color = options.sequenceColor
        guard options.requiresEXRBackplate == (plate != nil) else { throw Problem.unavailable }
        if let plate {
            guard plate.width == width, plate.height == height, plate.color == color,
                  plate.pixels.count == width * height else { throw Problem.dimensions }
        }
        let codec = options.exrCompression
        let byteCount = options.exrFloat32 ? 4 : 2
        let stride = codec.rows
        let blockCount = (height + stride - 1) / stride
        var out = header(width: width, height: height, clock: clock ?? FrameClock(nominal:options.fps), color: color,
                         float32: options.exrFloat32, compression: codec, plate: plate)
        let table = out.count
        out.append(Data(count: blockCount * 8))
        let rowBytes = width * 4 * byteCount
        if options.uncompressedEXR { out.reserveCapacity(out.count + height * (8 + rowBytes)) }

        for block in 0..<blockCount {
            try Task.checkCancellation()
            let start = block * stride
            let lines = min(stride, height - start)
            var data = [UInt8](repeating: 0, count: rowBytes * lines)
            for line in 0..<lines {
                let rowStart = line * rowBytes
                for x in 0..<width {
                    let pos = ((start + line) * width + x) * 4
                    var a = Float(bgra[pos + 3]) / 255
                    if a == 0 && plate == nil { continue }
                    var c = color.fromLinearSRGB(SequencePixels.straightLinear(bgra, pos)) * a
                    if let plate {
                        // Source-over in *linear* light. Do not clamp color to
                        // [0, alpha] or divide out a light-emitting zero alpha.
                        let bg = plate.pixels[pos / 4]
                        let weight = 1 - a
                        c += RGB(bg.x, bg.y, bg.z) * weight
                        a += bg.w * weight
                        guard c.x.isFinite, c.y.isFinite, c.z.isFinite else { throw Problem.samples }
                        if byteCount == 2, c.max() > 65504 || c.min() < -65504 { throw Problem.halfOverflow }
                    }
                    let offset = rowStart + x * byteCount
                    let step = width * byteCount
                    // The chlist and scanline planes are in alphabetic order A,B,G,R.
                    put(a, width: byteCount, in: &data, at: offset)
                    put(c.z, width: byteCount, in: &data, at: offset + step)
                    put(c.y, width: byteCount, in: &data, at: offset + step * 2)
                    put(c.x, width: byteCount, in: &data, at: offset + step * 3)
                }
            }
            data = try EXRScanline.pack(data, codec: codec, width: width, lines: lines, sampleBytes: byteCount)
            let address = UInt64(out.count)
            for b in 0..<8 { out[table + block * 8 + b] = UInt8(truncatingIfNeeded: address >> (8 * b)) }
            out.appendLE(UInt32(start))
            out.appendLE(UInt32(data.count))
            out.append(contentsOf: data)
        }
        return out
    }

    @inline(__always)
    private static func put(_ value: Float, width: Int, in data: inout [UInt8], at i: Int) {
        let v = width == 4 ? value.bitPattern : UInt32(halfBits(value))
        data[i] = UInt8(truncatingIfNeeded: v)
        data[i + 1] = UInt8(truncatingIfNeeded: v >> 8)
        if width == 4 {
            data[i + 2] = UInt8(truncatingIfNeeded: v >> 16)
            data[i + 3] = UInt8(truncatingIfNeeded: v >> 24)
        }
    }

    /// IEEE 754 binary16 round-to-nearest-even. The fallback also works on
    /// Intel Mac build hosts where Swift's native Float16 may not be available.
    @inline(__always)
    static func halfBits(_ value: Float) -> UInt16 {
        let bits = value.bitPattern
        let sign = UInt16((bits >> 16) & 0x8000)
        let exponent = Int((bits >> 23) & 255)
        let fraction = bits & 0x007fffff
        if exponent >= 143 { return sign | (exponent == 255 && fraction != 0 ? 0x7e00 : 0x7c00) }
        if exponent < 102 { return sign }
        let shift = exponent >= 113 ? 13 : (126 - exponent)
        let significand = exponent >= 113 ? fraction : fraction | 0x00800000
        let rounded = significand + (UInt32(1) << (shift - 1)) - 1 + ((significand >> shift) & 1)
        let exp = UInt16(max(0, exponent - 112)) << 10
        return sign | (exp + UInt16(rounded >> shift))
    }

    static func predicted(_ input: [UInt8]) -> [UInt8] {
        var ordered = [UInt8](repeating: 0, count: input.count)
        let half = (input.count + 1) / 2
        for i in 0..<input.count {
            ordered[(i >> 1) + ((i & 1) == 0 ? 0 : half)] = input[i]
        }
        for i in stride(from: ordered.count - 1, through: 1, by: -1) {
            ordered[i] = ordered[i] &- ordered[i - 1] &+ 128
        }
        return ordered
    }

    private static func header(width: Int, height: Int, clock: FrameClock, color: SequenceColor,
                               float32: Bool, compression: EXRCompression, plate: Backplate?) -> Data {
        var out = Data()
        out.appendLE(UInt32(20_000_630))
        out.appendLE(UInt32(2))
        func field(_ name: String, _ type: String, _ value: Data) {
            out.append(contentsOf: name.utf8); out.append(0)
            out.append(contentsOf: type.utf8); out.append(0)
            out.appendLE(UInt32(value.count)); out.append(value)
        }
        func floats(_ xs: [Float]) -> Data {
            var bytes = Data()
            for x in xs { bytes.appendLE(x.bitPattern) }
            return bytes
        }
        var channels = Data()
        for name in "ABGR".utf8 {
            channels.append(contentsOf: [name, 0])
            channels.appendLE(UInt32(float32 ? 2 : 1))
            channels.appendLE(UInt32(0)) // pLinear and reserved bytes
            channels.appendLE(UInt32(1)); channels.appendLE(UInt32(1))
        }
        channels.append(0)
        field("channels", "chlist", channels)
        field("compression", "compression", Data([compression.code]))
        var box = Data(count: 8)
        box.appendLE(UInt32(width - 1)); box.appendLE(UInt32(height - 1))
        field("dataWindow", "box2i", box); field("displayWindow", "box2i", box)
        field("lineOrder", "lineOrder", Data([0]))
        field("pixelAspectRatio", "float", floats([1]))
        field("screenWindowCenter", "v2f", floats([0, 0]))
        field("screenWindowWidth", "float", floats([1]))
        field("chromaticities", "chromaticities", floats(color.chromaticities))
        let tag = plate?.sceneReferred == true
            ? color.interopID.replacingOccurrences(of: "_display", with: "_scene") : color.interopID
        field("colorInteropID", "string", Data(tag.utf8))
        var rate = Data()
        rate.appendLE(UInt32(clock.numerator)); rate.appendLE(UInt32(clock.denominator))
        field("framesPerSecond", "rational", rate)
        let source = plate == nil ? "converted from sRGB-assumed BGRA8 SDR" : "sRGB-assumed BGRA8 foreground over linear EXR plate"
        field("comments", "string", Data("Animuse: \(source), associated alpha.".utf8))
        out.append(0)
        return out
    }
}

extension SequenceColor {
    var interopID: String {
        switch self {
        case .linearSRGB: return "lin_rec709_display"
        case .linearP3: return "lin_p3d65_display"
        case .linearRec2020: return "lin_rec2020_display"
        case .linearACEScg: return "lin_ap1_scene"
        case .gammaSRGB: return "srgb_rec709_display"
        case .untagged: return "unknown"
        }
    }
}
