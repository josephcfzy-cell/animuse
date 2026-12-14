import Foundation

extension EXRImage {
    /// Accept only flat RGB(A), unit sampling and a matching display window.
    /// A color mismatch, a cropped data window, NaN, a deep image or a layered
    /// file must never silently turn into a normal-looking but incorrect plate.
    static func decode(_ data: Data) throws -> Frame {
        guard case .proxy(let frame) = try read(data, target: nil) else { throw Problem.structure }
        return frame
    }

    /// A separate scene-linear path. These are associated FLOAT samples in
    /// the requested linear primaries, never restored from an SDR proxy.
    struct Backplate {
        let width: Int
        let height: Int
        let color: SequenceColor
        let pixels: [SIMD4<Float>]
        let sceneReferred: Bool
    }

    private enum Decoded { case proxy(Frame), plate(Backplate) }
    private typealias Target = (width: Int, height: Int, color: SequenceColor)

    static func backplate(_ data: Data, width: Int, height: Int, color: SequenceColor) throws -> Backplate {
        guard color != .gammaSRGB && color != .untagged else { throw Problem.color }
        guard case .plate(let plate) = try read(data, target: (width, height, color)) else { throw Problem.structure }
        return plate
    }

    private static func read(_ data: Data, target: Target?) throws -> Decoded {
        guard !data.isEmpty, data.count <= maxBytes else { throw Problem.size }
        try Task.checkCancellation()
        return try data.withUnsafeBytes { raw in
            var parser = Parser(bytes: raw.bindMemory(to: UInt8.self))
            return try parser.read(target: target)
        }
    }

    private struct Parser {
        let bytes: UnsafeBufferPointer<UInt8>
        var cursor = 0
        var fields: [String: (String, Range<Int>)] = [:]

        mutating func take(_ n: Int) throws -> Range<Int> {
            guard n >= 0, n <= bytes.count - cursor else { throw Problem.structure }
            defer { cursor += n }
            return cursor..<(cursor + n)
        }

        mutating func name(end: Int) throws -> String {
            let start = cursor
            while cursor < end, bytes[cursor] != 0 {
                guard cursor - start < 255 else { throw Problem.structure }
                cursor += 1
            }
            guard cursor < end, let text = String(bytes: bytes[start..<cursor], encoding: .utf8) else {
                throw Problem.structure
            }
            cursor += 1
            return text
        }

        func field(_ key: String, _ type: String, _ count: Int? = nil) throws -> Range<Int> {
            guard let (found, range) = fields[key], found == type,
                  count == nil || count == range.count else { throw Problem.structure }
            return range
        }

        func u32(_ offset: Int) -> UInt32 {
            UInt32(bytes[offset]) | (UInt32(bytes[offset + 1]) << 8)
              | (UInt32(bytes[offset + 2]) << 16) | (UInt32(bytes[offset + 3]) << 24)
        }

        mutating func readHeader() throws {
            _ = try take(8)
            guard u32(0) == 20_000_630 else { throw Problem.structure }
            // Long names are okay; reject multipart, tiled, deep and unknown flags.
            guard u32(4) & ~UInt32(0x400) == 2 else { throw Problem.layout }
            while true {
                guard cursor < 1_048_576, fields.count < 1024 else { throw Problem.structure }
                let key = try name(end: bytes.count)
                if key.isEmpty { break }
                guard fields[key] == nil else { throw Problem.structure }
                let type = try name(end: bytes.count)
                let size = Int(u32(try take(4).lowerBound))
                let range = try take(size)
                fields[key] = (type, range)
            }
        }

        mutating func channels(compression: EXRCompression) throws -> [(index: Int, width: Int)] {
            let range = try field("channels", "chlist")
            let saved = cursor
            cursor = range.lowerBound
            defer { cursor = saved }
            let names = ["R", "G", "B", "A"]
            var list: [(index: Int, width: Int)] = []
            while true {
                let id = try name(end: range.upperBound)
                if id.isEmpty { break }
                guard let index = names.firstIndex(of: id), !list.contains(where: { $0.index == index }),
                      range.upperBound - cursor >= 16 else { throw Problem.layout }
                let kind = u32(cursor)
                guard kind == 1 || kind == 2, u32(cursor + 8) == 1, u32(cursor + 12) == 1 else {
                    throw Problem.layout
                }
                // Non-default B44 pLinear requires a perceptual log LUT.
                // Refuse it rather than decoding values in the wrong transfer.
                if compression == .b44, kind == 1, bytes[cursor + 4] != 0 { throw Problem.layout }
                list.append((index, kind == 1 ? 2 : 4))
                cursor += 16
            }
            guard cursor == range.upperBound, list.count >= 3, (0...2).allSatisfy({ i in
                list.contains { $0.index == i }
            }) else { throw Problem.layout }
            // Channel planes are always alphabetical regardless of chlist order.
            return list.sorted { names[$0.index] < names[$1.index] }
        }

        func profile() throws -> SequenceColor {
            var named: SequenceColor?
            if fields["colorInteropID"] != nil {
                let range = try field("colorInteropID", "string")
                guard range.count < 128 else { throw Problem.color }
                switch String(decoding: bytes[range], as: UTF8.self) {
                case "lin_rec709_display", "lin_rec709_scene": named = .linearSRGB
                case "lin_p3d65_display", "lin_p3d65_scene": named = .linearP3
                case "lin_rec2020_display", "lin_rec2020_scene": named = .linearRec2020
                case "lin_ap1_scene": named = .linearACEScg
                case "srgb_rec709_display": named = .gammaSRGB
                case "unknown": break
                default: throw Problem.color
                }
            }
            if fields["chromaticities"] != nil {
                let start = try field("chromaticities", "chromaticities", 32).lowerBound
                let xy = (0..<8).map { Float(bitPattern: u32(start + $0 * 4)) }
                let candidates = named.map { [$0] } ?? SequenceColor.exrChoices
                guard let match = candidates.first(where: { profile in
                    zip(profile.chromaticities, xy).allSatisfy { abs($0.0 - $0.1) < 0.001 }
                }) else { throw Problem.color }
                return match
            }
            if fields["acesImageContainerFlag"] != nil { throw Problem.color }
            return named ?? .linearSRGB
        }

        mutating func read(target: Target?) throws -> Decoded {
            try readHeader()
            let code = bytes[try field("compression", "compression", 1).lowerBound]
            guard let codec = EXRCompression.allCases.first(where: { $0.code == code }) else { throw Problem.layout }
            let channels = try channels(compression: codec)
            let dataWindow = try field("dataWindow", "box2i", 16)
            let display = try field("displayWindow", "box2i", 16)
            guard bytes[dataWindow].elementsEqual(bytes[display]) else { throw Problem.layout }
            let origin = dataWindow.lowerBound
            func coordinate(_ offset: Int) -> Int { Int(Int32(bitPattern: u32(origin + offset))) }
            let y0 = coordinate(4)
            let width = coordinate(8) - coordinate(0) + 1, height = coordinate(12) - y0 + 1
            do { try SequencePixels.validate(width: width, height: height) } catch { throw Problem.size }
            let pixelAspect = try field("pixelAspectRatio", "float", 4).lowerBound
            guard abs(Float(bitPattern: u32(pixelAspect)) - 1) < 0.00001 else { throw Problem.layout }
            _ = try field("lineOrder", "lineOrder", 1)
            _ = try field("screenWindowCenter", "v2f", 8)
            _ = try field("screenWindowWidth", "float", 4)
            let color = try profile()
            if let target {
                guard width == target.width, height == target.height else { throw Problem.dimensions }
                guard color != .gammaSRGB else { throw Problem.color }
            }
            let group = codec.rows
            let rowSize = width * channels.reduce(0) { $0 + $1.width }
            let chunkCount = (height + group - 1) / group
            let table = try take(8 * chunkCount)
            let dataStart = cursor
            var ranges: [Range<Int>] = []
            for index in 0..<chunkCount {
                let offset = table.lowerBound + index * 8
                guard u32(offset + 4) == 0 else { throw Problem.structure }
                let address = Int(u32(offset))
                guard address >= dataStart, address + 8 <= bytes.count,
                      Int(Int32(bitPattern: u32(address))) == y0 + index * group else { throw Problem.structure }
                let count = Int(u32(address + 4))
                let expanded = rowSize * min(group, height - index * group)
                guard count > 0, count <= expanded, count == expanded || codec != .none,
                      address + 8 + count <= bytes.count else { throw Problem.structure }
                ranges.append(address..<(address + 8 + count))
            }
            var previous = dataStart
            for range in ranges.sorted(by: { $0.lowerBound < $1.lowerBound }) {
                guard range.lowerBound >= previous else { throw Problem.structure }
                previous = range.upperBound
            }
            var result = [UInt8](repeating: 0, count: target == nil ? width * height * 4 : 0)
            var floating = [SIMD4<Float>](repeating: .zero, count: target == nil ? 0 : width * height)
            var clipped = false
            var row = [SIMD4<Float>](repeating: SIMD4<Float>(0, 0, 0, 1), count: width)
            for (index, range) in ranges.enumerated() {
                try Task.checkCancellation()
                let lines = min(group, height - index * group)
                var data = Array(bytes[(range.lowerBound + 8)..<range.upperBound])
                if data.count < rowSize * lines {
                    data = try EXRScanline.unpack(data, codec: codec, width: width, lines: lines, widths: channels.map { $0.width })
                    guard data.count == rowSize * lines else { throw Problem.structure }
                }
                var offset = 0
                for line in 0..<lines {
                    for channel in channels {
                        for x in 0..<width {
                            let value = EXRImage.sample(data, at: offset, width: channel.width)
                            guard value.isFinite else { throw Problem.samples }
                            row[x][channel.index] = value
                            offset += channel.width
                        }
                    }
                    let rowBase = (index * group + line) * width * 4
                    for x in 0..<width {
                        let pixel = row[x]
                        // B44 HALF block quantization can undershoot zero by a
                        // small amount (including for originally zero alpha).
                        var a = pixel.w
                        if codec == .b44, a < 0, a >= -0.0001 { a = 0; clipped = true }
                        guard (0...1).contains(a) else { throw Problem.samples }
                        let i = rowBase + x * 4
                        if let target {
                            let stored = RGB(pixel.x, pixel.y, pixel.z)
                            // Linear matrices commute with association. Keep
                            // light at zero alpha and negative/gamut excursions.
                            let c = color == target.color ? stored : target.color.fromLinearSRGB(color.toLinearSRGB(stored))
                            guard c.x.isFinite, c.y.isFinite, c.z.isFinite else { throw Problem.samples }
                            floating[i / 4] = SIMD4<Float>(c.x, c.y, c.z, a)
                            continue
                        }
                        if a == 0 {
                            if pixel.x != 0 || pixel.y != 0 || pixel.z != 0 { clipped = true }
                            continue
                        }
                        let c = color.toLinearSRGB(RGB(pixel.x, pixel.y, pixel.z) / a)
                        guard c.x.isFinite, c.y.isFinite, c.z.isFinite else { throw Problem.samples }
                        if c.min() < -0.001 || c.max() > 1.001 { clipped = true }
                        result[i] = SequencePixels.byte(SequencePixels.display(max(0, min(1, c.x))))
                        result[i + 1] = SequencePixels.byte(SequencePixels.display(max(0, min(1, c.y))))
                        result[i + 2] = SequencePixels.byte(SequencePixels.display(max(0, min(1, c.z))))
                        result[i + 3] = SequencePixels.byte(a)
                    }
                }
            }
            if let target {
                let scene: Bool
                if let id = fields["colorInteropID"] {
                    scene = String(decoding: bytes[id.1], as: UTF8.self).hasSuffix("_scene")
                } else { scene = false }
                return .plate(Backplate(width: width, height: height, color: target.color,
                                        pixels: floating, sceneReferred: scene))
            }
            return .proxy(Frame(width: width, height: height, color: color, rgba: result, clipped: clipped))
        }
    }

    static func restore(_ predicted: [UInt8]) -> [UInt8] {
        var result = [UInt8](repeating: 0, count: predicted.count)
        let half = (predicted.count + 1) / 2
        var previous: UInt8 = 0
        for (i, byte) in predicted.enumerated() {
            previous = i == 0 ? byte : (previous &+ byte &- 128)
            result[i < half ? i * 2 : (i - half) * 2 + 1] = previous
        }
        return result
    }

    @inline(__always)
    private static func sample(_ data: [UInt8], at i: Int, width: Int) -> Float {
        let lo = UInt16(data[i]) | UInt16(data[i + 1]) << 8
        if width == 2 { return halfValue(lo) }
        let hi = UInt16(data[i + 2]) | UInt16(data[i + 3]) << 8
        return Float(bitPattern: UInt32(lo) | UInt32(hi) << 16)
    }

    @inline(__always)
    static func halfValue(_ bits: UInt16) -> Float {
        let exp = (bits >> 10) & 31, mantissa = UInt32(bits & 1023)
        let sign = UInt32(bits & 0x8000) << 16
        if exp == 0 {
            let x = Float(mantissa) * (1 / 16_777_216)
            return sign == 0 ? x : -x
        }
        let exponent = exp == 31 ? UInt32(255) : UInt32(exp) + 112
        return Float(bitPattern: sign | (exponent << 23) | (mantissa << 13))
    }
}
