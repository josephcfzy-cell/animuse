import Foundation

extension SwatchBook {
    enum Edit {
        case save(String,[String],replace:Bool)
        case select(String)
        case delete(String)
        case collect(String,UUID)
        case paint(String,Int,UUID,[Int],stroke:Bool)
    }

    /// Bounded sRGB thumbnail in premultiplied RGBA. Each 4-bit RGB
    /// cell votes by visible coverage. Return opaque, unpremultiplied
    /// averages in deterministic order, even for tied populations.
    static func dominant(_ surface:MeshStage.Surface) throws -> [String] {
        guard (1...512).contains(surface.width), (1...512).contains(surface.height),
              surface.rgba.count == surface.width * surface.height * 4 else { throw Problem.image }
        struct Cell {
            var red = 0, green = 0, blue = 0, weight = 0
            func channel(_ value:Int) -> Int { min(255,(value*255+weight/2)/weight) }
            var hex:String { String(format:"#%02X%02X%02X",channel(red),channel(green),channel(blue)) }
        }
        var cells = [Cell](repeating:Cell(),count:4096)
        let rgba = [UInt8](surface.rgba)
        for i in stride(from:0,to:rgba.count,by:4) {
            let a = Int(rgba[i+3])
            if a < 16 { continue }
            let r = Int(rgba[i]), g = Int(rgba[i+1]), b = Int(rgba[i+2])
            func bin(_ v:Int) -> Int { min(15,(v*255+a/2)/a/16) }
            let index = bin(r)*256 + bin(g)*16 + bin(b)
            cells[index].red += r; cells[index].green += g
            cells[index].blue += b; cells[index].weight += a
        }
        let order = cells.indices.filter { cells[$0].weight > 0 }.sorted { lhs,rhs in
            let l = cells[lhs].weight, r = cells[rhs].weight
            return l == r ? lhs < rhs : l > r
        }
        var colors = [String]()
        for index in order {
            let hex = cells[index].hex
            if !colors.contains(hex) { colors.append(hex) }
            if colors.count == 24 { break }
        }
        guard validColors(colors) else { throw Problem.image }
        return colors
    }
    /// Capture only concrete artwork colors, in first-use order. Leave
    /// gradients, animation and the source style library completely intact.
    static func colors(in layer:Layer) throws -> [String] {
        guard layer.kind == .vector, let art = layer.art else { throw Problem.locked }
        var result = [String](), seen = Set<String>()
        func add(_ hex:String?) {
            guard let hex, StyleValues.validColor(hex) else { return }
            let code = hex.uppercased()
            if seen.insert(code + (code.count == 7 ? "FF" : "")).inserted { result.append(code) }
        }
        for shape in art.shapes {
            if let gradient = shape.gradient {
                add(gradient.fromHex)
                for stop in gradient.stops ?? [] { add(stop.hex) }
                add(gradient.toHex)
            } else { add(shape.fillHex) }
            if shape.strokeWidth > 0 { add(shape.strokeHex) }
            if result.count > 64 { throw Problem.invalid }
        }
        guard validColors(result) else { throw Problem.invalid }
        return result
    }

    @discardableResult
    static func apply(_ change:Edit, in p:inout Project) throws -> String {
        var book = p.swatchBook ?? SwatchBook(palettes:[],selected:"")
        let message:String
        switch change {
        case let .collect(name,id):
            guard let layer = p.layer(id) else { throw Problem.locked }
            let palette:[String]
            if layer.kind == .image {
                guard let raster = try? MeshStage.Surface.snapshot(id,in:p) else { throw Problem.image }
                palette = try dominant(raster)
            } else { palette = try colors(in:layer) }
            return try apply(.save(name,palette,replace:false),in:&p)
        case let .save(name,colors,replace):
            guard nameOK(name), validColors(colors) else { throw Problem.invalid }
            let entry = Palette(name:name,colors:colors.map { $0.uppercased() })
            if let i = book.palettes.firstIndex(where:{ $0.name == name }) {
                guard replace else { throw Problem.exists }
                book.palettes[i] = entry
            } else {
                guard !replace else { throw Problem.missing }
                book.palettes.append(entry)
            }
            book.selected = name
            message = "\(name) · \(colors.count) 色 · \(entry.colors.joined(separator:" "))"
        case let .select(name):
            guard book.palettes.contains(where:{ $0.name == name }) else { throw Problem.missing }
            book.selected = name
            message = "当前色板 · \(name)"
        case let .delete(name):
            guard let i = book.palettes.firstIndex(where:{ $0.name == name }) else { throw Problem.missing }
            book.palettes.remove(at:i)
            if name == book.selected { book.selected = book.palettes.first?.name ?? "" }
            message = "删除色板 \(name)，保留已经上色的画稿"
        case let .paint(name,slot,id,indices,stroke):
            guard let palette = book.palettes.first(where:{ $0.name == name }),
                  palette.colors.indices.contains(slot) else { throw Problem.missing }
            guard let li = p.layerIndex(id), p.layers[li].kind == .vector,
                  p.layers[li].jointPatch == nil, !p.paintReadOnlyLayers.contains(id),
                  !p.layers[li].tags.contains(where:{ $0.hasPrefix("animuse:linked:") }),
                  var art = p.layers[li].art, (1...256).contains(indices.count),
                  Set(indices).count == indices.count, indices.allSatisfy(art.shapes.indices.contains)
            else { throw Problem.locked }
            let hex = palette.colors[slot]
            var changed = 0
            for i in indices {
                var s = art.shapes[i]
                if stroke {
                    guard s.styleLinks?.stroke == nil, s.strokeHex != nil, s.strokeWidth > 0,
                          s.ink?.stops.isEmpty != false else { throw Problem.color }
                    s.strokeHex = hex
                } else {
                    guard s.styleLinks?.fill == nil, s.gradient == nil, s.paintStyle == nil else { throw Problem.color }
                    s.fillHex = hex
                }
                if s != art.shapes[i] { changed += 1 }
                art.shapes[i] = s
            }
            guard changed > 0 else { throw Problem.same }
            try art.validateLiquidShapes()
            p.layers[li].art = art
            return "\(p.layers[li].name) · \(stroke ? "描边" : "填充") \(changed) 个形状 · \(name)[\(slot)] \(hex)"
        }
        if !book.palettes.isEmpty { try book.validate() }
        let result: SwatchBook? = book.palettes.isEmpty ? nil : book
        guard result != p.swatchBook else { throw Problem.same }
        p.swatchBook = result
        return message
    }
}
