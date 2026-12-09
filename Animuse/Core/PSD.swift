import Foundation

/// Minimal Adobe PSD reader: 8-bit RGB, raw or RLE channel data, layer names (pascal + 'luni'),
/// layer rects, opacity and visibility. Enough to turn a layered PSD into Animuse image layers.
public enum PSDParser {
    public struct Layer: Hashable {
        public var name: String
        public var width: Int
        public var height: Int
        public var left: Int
        public var top: Int
        public var opacity: UInt8
        public var visible: Bool
        /// RGBA, row 0 = top.
        public var rgba: [UInt8]
        /// Group this layer sits in (from 'lsct' section dividers), nil at the root.
        public var groupName: String?
        /// Adjustment layer key ("curv", "levl", "hue2", …) – no pixels, imported as a placeholder.
        public var adjustment: String?
        /// Embedded smart object (SoLd / PlLd): pixels are the rasterised proxy.
        public var isSmartObject: Bool = false
    }

    public enum PSDError: Error, LocalizedError {
        case badSignature, truncated, unsupported(String), badCompression(Int)
        public var errorDescription: String? {
            switch self {
            case .badSignature: return "不是 PSD 文件"
            case .truncated: return "PSD 文件不完整"
            case .unsupported(let s): return "不支持的 PSD：\(s)（仅支持 8 位 RGB）"
            case .badCompression(let c): return "未知的 PSD 压缩方式 \(c)"
            }
        }
    }

    struct Reader {
        let data: Data
        var offset = 0
        init(_ d: Data) { data = d }
        mutating func bytes(_ n: Int) throws -> [UInt8] {
            guard n >= 0, offset + n <= data.count else { throw PSDError.truncated }
            defer { offset += n }
            return [UInt8](data[offset..<offset + n])
        }
        mutating func u8() throws -> UInt8 { try bytes(1)[0] }
        mutating func u16() throws -> UInt16 { let b = try bytes(2); return UInt16(b[0]) << 8 | UInt16(b[1]) }
        mutating func u32() throws -> UInt32 { let b = try bytes(4); return UInt32(b[0]) << 24 | UInt32(b[1]) << 16 | UInt32(b[2]) << 8 | UInt32(b[3]) }
        mutating func i16() throws -> Int16 { Int16(bitPattern: try u16()) }
        mutating func i32() throws -> Int32 { Int32(bitPattern: try u32()) }
    }

    public static func parse(_ data: Data) throws -> [Layer] {
        var r = Reader(data)
        guard try r.bytes(4) == Array("8BPS".utf8) else { throw PSDError.badSignature }
        let version = try r.u16()
        guard version == 1 else { throw PSDError.unsupported("PSB 大型文档") }
        _ = try r.bytes(6)
        let headerChannels = Int(try r.u16())
        let docHeight = Int(try r.u32())
        let docWidth = Int(try r.u32())
        let depth = try r.u16()
        let mode = try r.u16()
        guard depth == 8 || depth == 16, mode == 1 || mode == 3 else {
            throw PSDError.unsupported("深度 \(depth)，颜色模式 \(mode)（支持 8/16 位 RGB 与灰度）")
        }
        let bps = depth == 16 ? 2 : 1
        let colorLen = Int(try r.u32()); _ = try r.bytes(colorLen)
        let resLen = Int(try r.u32()); _ = try r.bytes(resLen)
        let sectionLen = Int(try r.u32())
        let sectionStart = r.offset
        var layerInfoLen = 0
        if sectionLen > 0 {
            layerInfoLen = Int(try r.u32())
        }
        guard layerInfoLen > 0 else {
            // Flattened file: fall back to the composite image.
            r.offset = sectionStart + sectionLen
            let comp = try readComposite(reader: &r, width: docWidth, height: docHeight, channels: headerChannels, bps: bps)
            return [PSDParser.Layer(name: "Background", width: docWidth, height: docHeight, left: 0, top: 0, opacity: 255, visible: true, rgba: comp)]
        }
        var count = Int(try r.i16())
        if count < 0 { count = -count }

        struct Meta { var top: Int; var left: Int; var bottom: Int; var right: Int; var channels: [(id: Int, len: Int)]; var name: String; var opacity: UInt8; var hidden: Bool; var section: Int?; var group: String?; var adjustment: String?; var smart: Bool }
        var metas: [Meta] = []
        var folderStack: [String] = []
        for _ in 0..<count {
            let top = Int(try r.i32()), left = Int(try r.i32()), bottom = Int(try r.i32()), right = Int(try r.i32())
            let n = Int(try r.u16())
            var chans: [(Int, Int)] = []
            for _ in 0..<n {
                let id = Int(try r.i16()), len = Int(try r.u32())
                chans.append((id, len))
            }
            _ = try r.bytes(4)  // "8BIM"
            _ = try r.bytes(4)  // blend mode key
            let opacity = try r.u8()
            _ = try r.u8()      // clipping
            let flags = try r.u8()
            _ = try r.u8()      // filler
            let extraLen = Int(try r.u32())
            let extra = Data(try r.bytes(extraLen))
            let name = extraName(extra) ?? "layer"
            let section = sectionType(extra)
            let keys = additionalKeys(extra)
            let adjustmentKeys: Set<String> = ["curv", "levl", "brit", "blnc", "hue2", "satr", "colr", "expA", "vibA", "grdm", "mixr", "phsl", "selc", "nvsn", "thrs", "invr", "post", "clrL"]
            let adjustment = keys.first { adjustmentKeys.contains($0) }
            let smart = keys.contains("SoLd") || keys.contains("PlLd")
            var group: String? = nil
            if let st = section {
                if st == 3 { if !folderStack.isEmpty { folderStack.removeLast() } }
                else { folderStack.append(name) }
            } else {
                group = folderStack.last
            }
            metas.append(Meta(top: top, left: left, bottom: bottom, right: right, channels: chans, name: name, opacity: opacity, hidden: flags & 0x02 != 0, section: section, group: group, adjustment: adjustment, smart: smart))
        }

        var layers: [Layer] = []
        for m in metas {
            let w = m.right - m.left, h = m.bottom - m.top
            var plane: [Int: [UInt8]] = [:]
            for ch in m.channels {
                let compression = Int(try r.u16())
                var bytes: [UInt8]
                switch compression {
                case 0:
                    bytes = try r.bytes(max(0, w) * max(0, h) * bps)
                case 1:
                    var rows: [Int] = []
                    for _ in 0..<max(0, h) { rows.append(Int(try r.u32())) }
                    bytes = try decodeRLE(rows: rows, width: w * bps, reader: &r)
                default:
                    throw PSDError.badCompression(compression)
                }
                plane[ch.id] = to8(bytes, bps)
            }
            if let adj = m.adjustment {
                layers.append(Layer(name: m.name, width: 0, height: 0, left: m.left, top: m.top, opacity: m.opacity, visible: !m.hidden, rgba: [], groupName: m.group, adjustment: adj))
                continue
            }
            guard m.section == nil, w > 0, h > 0 else { continue }   // skip group markers
            let rgba: [UInt8]
            if mode == 1 {
                rgba = compose(width: w, height: h, r: plane[0], g: plane[0], b: plane[0], a: plane[-1])
            } else {
                rgba = compose(width: w, height: h, r: plane[0], g: plane[1], b: plane[2], a: plane[-1])
            }
            layers.append(Layer(name: m.name, width: w, height: h, left: m.left, top: m.top, opacity: m.opacity, visible: !m.hidden, rgba: rgba, groupName: m.group, isSmartObject: m.smart))
        }
        return layers
    }

    /// 16-bit samples → 8-bit by keeping the high byte.
    static func to8(_ bytes: [UInt8], _ bps: Int) -> [UInt8] {
        guard bps == 2 else { return bytes }
        var out = [UInt8](repeating: 0, count: bytes.count / 2)
        for i in 0..<out.count { out[i] = bytes[i * 2] }
        return out
    }

    /// Reads the flattened composite image (raw or RLE, 8/16-bit, RGB or gray).
    static func readComposite(reader: inout Reader, width: Int, height: Int, channels: Int, bps: Int) throws -> [UInt8] {
        guard width > 0, height > 0, channels > 0 else { return [] }
        let compression = Int(try reader.u16())
        var planes: [Int: [UInt8]] = [:]
        let n = width * height
        for c in 0..<channels {
            var bytes: [UInt8]
            switch compression {
            case 0: bytes = try reader.bytes(n * bps)
            case 1:
                var rows: [Int] = []
                for _ in 0..<height { rows.append(Int(try reader.u32())) }
                bytes = try decodeRLE(rows: rows, width: width * bps, reader: &reader)
            default: throw PSDError.badCompression(compression)
            }
            planes[c] = to8(bytes, bps)
        }
        let hasAlpha = channels >= 2 && (channels == 2 || channels == 4)
        let gray = channels <= 2
        return compose(width: width, height: height, r: planes[0], g: gray ? planes[0] : planes[1], b: gray ? planes[0] : planes[2], a: hasAlpha ? planes[channels - 1] : nil)
    }

    /// 'lsct' section divider type: 1 open folder, 2 closed folder, 3 section end; nil for a normal layer.
    static func sectionType(_ extra: Data) -> Int? {
        var r = Reader(extra)
        do {
            let maskLen = Int(try r.u32()); _ = try r.bytes(maskLen)
            let blendLen = Int(try r.u32()); _ = try r.bytes(blendLen)
            let nameLen = Int(try r.u8()); _ = try r.bytes(nameLen)
            let padded = ((nameLen + 1 + 3) / 4) * 4
            if padded > nameLen + 1 { _ = try r.bytes(padded - nameLen - 1) }
            while r.offset + 12 <= extra.count {
                let sig = try r.bytes(4)
                guard sig == Array("8BIM".utf8) || sig == Array("8B64".utf8) else { break }
                let key = String(decoding: try r.bytes(4), as: UTF8.self)
                let len = Int(try r.u32())
                let payload = try r.bytes(len)
                if key == "lsct", payload.count >= 8 {
                    return Int(UInt32(payload[4]) << 24 | UInt32(payload[5]) << 16 | UInt32(payload[6]) << 8 | UInt32(payload[7]))
                }
                if len % 2 == 1 { _ = try r.u8() }
            }
        } catch {}
        return nil
    }

    /// All additional-info keys found in a layer's extra data.
    static func additionalKeys(_ extra: Data) -> [String] {
        var r = Reader(extra)
        var keys: [String] = []
        do {
            let maskLen = Int(try r.u32()); _ = try r.bytes(maskLen)
            let blendLen = Int(try r.u32()); _ = try r.bytes(blendLen)
            let nameLen = Int(try r.u8()); _ = try r.bytes(nameLen)
            let padded = ((nameLen + 1 + 3) / 4) * 4
            if padded > nameLen + 1 { _ = try r.bytes(padded - nameLen - 1) }
            while r.offset + 12 <= extra.count {
                let sig = try r.bytes(4)
                guard sig == Array("8BIM".utf8) || sig == Array("8B64".utf8) else { break }
                let key = String(decoding: try r.bytes(4), as: UTF8.self)
                let len = Int(try r.u32())
                _ = try r.bytes(len)
                keys.append(key)
                if len % 2 == 1 { _ = try r.u8() }
            }
        } catch {}
        return keys
    }

    /// Layer extra data: mask, blending ranges, pascal name, then 'luni' unicode name blocks.
    static func extraName(_ extra: Data) -> String? {
        var r = Reader(extra)
        var unicode: String?
        var pascal: String?
        do {
            let maskLen = Int(try r.u32()); _ = try r.bytes(maskLen)
            let blendLen = Int(try r.u32()); _ = try r.bytes(blendLen)
            let nameLen = Int(try r.u8())
            let nameBytes = try r.bytes(nameLen)
            pascal = String(decoding: nameBytes, as: UTF8.self)
            let padded = ((nameLen + 1 + 3) / 4) * 4
            if padded > nameLen + 1 { _ = try r.bytes(padded - nameLen - 1) }
            while r.offset + 12 <= extra.count {
                let sig = try r.bytes(4)
                guard sig == Array("8BIM".utf8) || sig == Array("8B64".utf8) else { break }
                let key = String(decoding: try r.bytes(4), as: UTF8.self)
                let len = Int(try r.u32())
                let payload = try r.bytes(len)
                if key == "luni", payload.count >= 4 {
                    let n = Int(UInt32(payload[0]) << 24 | UInt32(payload[1]) << 16 | UInt32(payload[2]) << 8 | UInt32(payload[3]))
                    var units: [UInt16] = []
                    var i = 4
                    while i + 1 < min(payload.count, 4 + n * 2) { units.append(UInt16(payload[i]) << 8 | UInt16(payload[i + 1])); i += 2 }
                    unicode = String(decoding: units, as: UTF16.self)
                }
                if len % 2 == 1 { _ = try r.u8() }
            }
        } catch {
            // fall through to whatever name was read
        }
        return (unicode?.isEmpty == false ? unicode : nil) ?? pascal
    }

    static func decodeRLE(rows: [Int], width: Int, reader: inout Reader) throws -> [UInt8] {
        var out = [UInt8]()
        out.reserveCapacity(rows.count * max(1, width))
        for rowCount in rows {
            let src = try reader.bytes(rowCount)
            var i = 0
            var written = 0
            while i < src.count, written < width {
                let n = Int8(bitPattern: src[i]); i += 1
                if n >= 0 {
                    let count = Int(n) + 1
                    guard i + count <= src.count else { break }
                    out.append(contentsOf: src[i..<i + count]); i += count; written += count
                } else if n != -128 {
                    guard i < src.count else { break }
                    let count = 1 - Int(n)
                    out.append(contentsOf: [UInt8](repeating: src[i], count: count)); i += 1; written += count
                }
            }
            while written < width { out.append(0); written += 1 }
        }
        return out
    }

    static func compose(width: Int, height: Int, r: [UInt8]?, g: [UInt8]?, b: [UInt8]?, a: [UInt8]?) -> [UInt8] {
        let n = max(0, width) * max(0, height)
        var out = [UInt8](repeating: 0, count: n * 4)
        for i in 0..<n {
            out[i * 4] = r?[i] ?? 0
            out[i * 4 + 1] = g?[i] ?? 0
            out[i * 4 + 2] = b?[i] ?? 0
            out[i * 4 + 3] = (a?[i] ?? 255)
        }
        return out
    }
}
