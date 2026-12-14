import Foundation

/// Layered PSD writer (8/16-bit RGB, raw channel data, pascal + 'luni' names, layer groups via
/// section dividers). A supplied merged preview is premultiplied BGRA from the renderer; the
/// legacy no-preview entry point retains its original three-channel byte layout.
public enum PSDWriter {
    public enum Section { case folderOpen, folderClosed, sectionEnd }

    public struct Layer {
        public var name: String
        public var width: Int
        public var height: Int
        public var left: Int
        public var top: Int
        public var opacity: UInt8
        public var visible: Bool
        /// Straight (non-premultiplied) RGBA, row 0 = top.
        public var rgba: [UInt8]
        /// Non-nil for group folder / section-end markers (no pixels).
        public var section: Section?
        /// Optional stable identity and four-byte Photoshop blend key for frame delivery.
        public var layerID: UInt32?
        var blendKey = "norm"
        /// Adjustment layer key (curv/levl/hue2…) – written as a pixel-less record.
        public var adjustment: String?
        public init(name: String, width: Int, height: Int, left: Int, top: Int, opacity: UInt8 = 255, visible: Bool = true, rgba: [UInt8], section: Section? = nil, adjustment: String? = nil) {
            self.name = name; self.width = width; self.height = height; self.left = left; self.top = top
            self.opacity = opacity; self.visible = visible; self.rgba = rgba; self.section = section; self.adjustment = adjustment
        }
    }

    static func be16(_ v: Int) -> [UInt8] { [UInt8((v >> 8) & 0xFF), UInt8(v & 0xFF)] }
    static func be32(_ v: Int) -> [UInt8] { [UInt8((v >> 24) & 0xFF), UInt8((v >> 16) & 0xFF), UInt8((v >> 8) & 0xFF), UInt8(v & 0xFF)] }
    static func i32be(_ v: Int32) -> [UInt8] { be32(Int(v)) }

    static func sample(_ v: UInt8, depth: Int) -> [UInt8] { depth == 16 ? [v, v] : [v] }

    static func plane(_ bytes: [UInt8], depth: Int) -> [UInt8] {
        guard depth == 16 else { return bytes }
        var out = [UInt8]()
        out.reserveCapacity(bytes.count * 2)
        for b in bytes { out.append(b); out.append(b) }
        return out
    }

    public static func write(layers: [Layer], canvas: (width: Int, height: Int), depth: Int = 8) -> Data {
        write(layers: layers, canvas: canvas, depth: depth, mergedBGRA: nil)
    }

    static func write(layers: [Layer], canvas: (width: Int, height: Int), depth: Int,
                      mergedBGRA: [UInt8]?) -> Data {
        let preview = mergedBGRA != nil
        func identity(_ layer: Layer) -> [UInt8] {
            guard let id = layer.layerID else { return [] }
            return Array("8BIMlyid".utf8) + be32(4) + be32(Int(id))
        }
        let bps = depth == 16 ? 2 : 1
        var out: [UInt8] = []
        // header
        out += Array("8BPS".utf8)
        out += be16(1)
        out += [0, 0, 0, 0, 0, 0]
        out += be16(preview ? 4 : 3)
        out += be32(canvas.height)
        out += be32(canvas.width)
        out += be16(depth)
        out += be16(3)
        out += be32(0)  // colour mode data
        out += be32(0)  // image resources
        // layer & mask section
        var records: [UInt8] = be16(preview ? -layers.count : layers.count)
        var channelData: [UInt8] = []
        for l in layers {
            if let adj = l.adjustment {
                records += i32be(0) + i32be(0) + i32be(0) + i32be(0) + be16(0)
                records += Array("8BIM".utf8)
                records += Array("norm".utf8)
                records += [l.opacity, 0, l.visible ? 0 : 2, 0]
                let nb = Array(l.name.utf8.prefix(255))
                var pascal = [UInt8(nb.count)] + nb
                while pascal.count % 4 != 0 { pascal.append(0) }
                let units = Array(l.name.utf16)
                var luni = be32(units.count)
                for u in units { luni += be16(Int(u)) }
                if luni.count % 2 == 1 { luni.append(0) }
                var extra: [UInt8] = []
                extra += be32(0)
                extra += be32(0)
                extra += pascal
                extra += Array("8BIM".utf8)
                extra += Array(adj.utf8)
                extra += be32(0)
                extra += Array("8BIM".utf8)
                extra += Array("luni".utf8)
                extra += be32(luni.count)
                extra += luni + identity(l)
                records += be32(extra.count) + extra
                continue
            }
            if let section = l.section {
                // Section divider: empty rect, four channels with compression only.
                records += i32be(0) + i32be(0) + i32be(0) + i32be(0) + be16(4)
                for id in [0, 1, 2, -1] {
                    records += be16(id < 0 ? 0xFFFF : id) + be32(2)
                    channelData += be16(0)
                }
                records += Array("8BIM".utf8)
                records += Array((section == .sectionEnd ? "norm" : "pass").utf8)
                records += [l.opacity, 0, l.visible ? 0 : 2, 0]
                let title = section == .sectionEnd ? "" : l.name
                let nb = Array(title.utf8.prefix(255))
                var pascal = [UInt8(nb.count)] + nb
                while pascal.count % 4 != 0 { pascal.append(0) }
                var lsct: [UInt8] = []
                lsct += be32(section == .folderOpen ? 1 : (section == .folderClosed ? 2 : 3))
                if section != .sectionEnd { lsct += Array("8BIM".utf8) + Array(l.blendKey.utf8) }
                let units = Array(title.utf16)
                var luni = be32(units.count)
                for u in units { luni += be16(Int(u)) }
                if luni.count % 2 == 1 { luni.append(0) }
                var extra: [UInt8] = []
                extra += be32(0)
                extra += be32(0)
                extra += pascal
                extra += Array("8BIM".utf8)
                extra += Array("lsct".utf8)
                extra += be32(lsct.count)
                extra += lsct
                extra += Array("8BIM".utf8)
                extra += Array("luni".utf8)
                extra += be32(luni.count)
                extra += luni + identity(l)
                records += be32(extra.count) + extra
                continue
            }
            let n = max(0, l.width) * max(0, l.height)
            let planes = (0..<4).map { k -> [UInt8] in
                var p = [UInt8](repeating: k == 3 ? 255 : 0, count: n)
                if l.rgba.count >= n * 4 { for i in 0..<n { p[i] = l.rgba[i * 4 + k] } }
                return plane(p, depth: depth)
            }
            records += i32be(Int32(l.top)) + i32be(Int32(l.left)) + i32be(Int32(l.top + l.height)) + i32be(Int32(l.left + l.width))
            records += be16(4)
            for (id, p) in [(0, planes[0]), (1, planes[1]), (2, planes[2]), (-1, planes[3])] {
                records += be16(id < 0 ? 0xFFFF : id) + be32(p.count + 2)
                channelData += be16(0) + p
            }
            records += Array("8BIM".utf8)
            records += Array(l.blendKey.utf8)
            records += [l.opacity, 0, l.visible ? 0 : 2, 0]
            let nb = Array(l.name.utf8.prefix(255))
            var pascal = [UInt8(nb.count)] + nb
            while pascal.count % 4 != 0 { pascal.append(0) }
            let units = Array(l.name.utf16)
            var luni = be32(units.count)
            for u in units { luni += be16(Int(u)) }
            if luni.count % 2 == 1 { luni.append(0) }
            var extra: [UInt8] = []
            extra += be32(0)
            extra += be32(0)
            extra += pascal
            extra += Array("8BIM".utf8)
            extra += Array("luni".utf8)
            extra += be32(luni.count)
            extra += luni + identity(l)
            records += be32(extra.count) + extra
        }
        let infoLength = records.count + channelData.count
        // Photoshop's 16-bit table belongs in global tagged layer information.
        // Do not emit a second, conflicting 8-bit layer list.
        if depth == 16 && preview {
            let pad = (4 - infoLength % 4) % 4
            out += be32(20 + infoLength + pad)
            out += be32(0) + be32(0) + Array("8BIMLr16".utf8) + be32(infoLength)
            out += records
            out += channelData
            out += [UInt8](repeating: 0, count: pad)
        } else {
            out += be32(8 + infoLength) + be32(infoLength)
            out += records
            out += channelData
            out += be32(0)
        }
        out += be16(0)
        let n = canvas.width * canvas.height
        if let mergedBGRA {
            // PSD merged RGB has a white matte. Keep the fourth channel
            // unmodified; layer planes above carry *straight* RGB instead.
            out.reserveCapacity(out.count + n * 4 * bps)
            for k in [2, 1, 0, 3] {
                for j in 0..<n {
                    let i = j * 4, alpha = mergedBGRA[i+3]
                    let v = k == 3 ? alpha : min(mergedBGRA[i+k], alpha) + (255-alpha)
                    out.append(v)
                    if bps == 2 { out.append(v) }
                }
            }
        } else {
            out += [UInt8](repeating: 0, count: n * 3 * bps)
        }
        return Data(out)
    }

    /// Converts premultiplied RGBA (what the renderer produces) to straight alpha for PSD.
    public static func unpremultiply(_ rgba: inout [UInt8]) {
        var i = 0
        while i + 3 < rgba.count {
            let a = Int(rgba[i + 3])
            if a > 0, a < 255 {
                rgba[i] = UInt8(min(255, Int(rgba[i]) * 255 / a))
                rgba[i + 1] = UInt8(min(255, Int(rgba[i + 1]) * 255 / a))
                rgba[i + 2] = UInt8(min(255, Int(rgba[i + 2]) * 255 / a))
            }
            i += 4
        }
    }
}
