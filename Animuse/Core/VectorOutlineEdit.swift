import Foundation

/// Edit the actual stored shape, not the preview's mesh or the global brush.
enum VectorOutlineEdit {
    enum Failure: LocalizedError {
        case target, settings, relativeWidth, noChange, stale
        var errorDescription: String? {
            switch self {
            case .target: return "请选择本机可编辑的矢量形状。"
            case .settings: return "使用 #RRGGBB 或 #RRGGBBAA；宽度须为 0–512 像素。打开描边时须有颜色。"
            case .relativeWidth: return "保持压力比例要求原线宽大于 0，新线宽为 0.01–512 像素，且缩放后的压力不超出 512 像素。未更改工程。"
            case .noChange: return "描边没有变化。"
            case .stale: return "工程已改动，请重新打开描边面板。"
            }
        }
    }

    static func rgba(_ value: String) -> HexColor.RGBA? {
        let bytes = value.utf8
        guard (bytes.count == 7 || bytes.count == 9), bytes.first == 35,
              bytes.dropFirst().allSatisfy({ (48...57).contains($0) || (65...70).contains($0) || (97...102).contains($0) })
        else { return nil }
        return HexColor.parse(value)
    }

    static func inheritsMohoWidth(_ shape: VectorShape, in project: Project) -> Bool {
        guard let id = shape.styleLinks?.width else { return false }
        return project.sharedStyles.contains { $0.id == id && $0.mohoLineWidth == true }
    }

    /// Moho pressure knots carry one uniform base color but may have
    /// independently authored widths. Do not repaint separately colored
    /// Animuse stops when the base swatch changes.
    static func recoloredPressure(_ ink: InkProfile?, from oldColor: String?, to color: String) -> InkProfile? {
        guard var value = ink, let oldColor, let base = rgba(oldColor), let replacement = rgba(color), base != replacement
        else { return ink }
        for i in value.stops.indices where rgba(value.stops[i].hex) == base {
            if base.a != replacement.a { value.stops[i].pressure = nil }
            else { value.stops[i].pressure?.pigment = nil }
            value.stops[i].hex = color
        }
        return value
    }

    static func apply(layer: UUID, shape: Int, colorHex: String?, strokeWidth: Double?, in project: inout Project) throws {
        try apply(layer:layer,shape:shape,colorHex:colorHex,strokeWidth:strokeWidth,preservingPressureRatio:false,in:&project)
    }

    static func apply(layer: UUID, shape: Int, colorHex: String?, strokeWidth: Double?,
                      preservingPressureRatio: Bool, in project: inout Project) throws {
        guard let i = project.layerIndex(layer), project.layers[i].kind == .vector,
              !project.linkedSceneList.contains(where: { $0.layers.values.contains(layer) || $0.groupID == layer }),
              var art = project.layers[i].art, art.shapes.indices.contains(shape) else { throw Failure.target }
        guard colorHex != nil || strokeWidth != nil,
              strokeWidth.map({ (0...512).contains($0) }) ?? true,
              colorHex.map({ rgba($0) != nil }) ?? true else { throw Failure.settings }
        let old = art.shapes[shape]
        let inheritsWidth = inheritsMohoWidth(old,in:project)
        if let strokeWidth, strokeWidth != old.strokeWidth {
            // Imported Moho knots are percentages of the base pen. Apply
            // the new base to every saved knot before the width observer
            // creates the selected shape's override. An already-local shape
            // needs explicit opt-in; ordinary ink otherwise keeps absolute widths.
            if preservingPressureRatio || inheritsWidth {
                guard old.strokeWidth > 0, (0.01...512).contains(strokeWidth) else { throw Failure.relativeWidth }
                if var ink = old.ink, !ink.stops.isEmpty {
                    let scale = strokeWidth / old.strokeWidth
                    for j in ink.stops.indices {
                        let width = ink.stops[j].width * scale
                        guard (0...512).contains(width) else { throw Failure.relativeWidth }
                        ink.stops[j].width = width
                        if let samples = ink.stops[j].segmentWidths {
                            let adjusted = samples.map { $0 * scale }
                            guard adjusted.allSatisfy({ (0...512).contains($0) }) else { throw Failure.relativeWidth }
                            ink.stops[j].segmentWidths = adjusted
                        }
                    }
                    art.shapes[shape].ink = ink
                }
            }
            art.shapes[shape].strokeWidth = strokeWidth
        }
        if let color = colorHex?.uppercased() {
            // An explicit pressure-preserving edit of a local imported pen
            // also carries a uniform swatch through its existing knots.
            // Ordinary native ink may have intentionally authored colours.
            let uniformMohoPen = preservingPressureRatio && project.mohoOrigin != nil &&
                old.strokeHex.flatMap(rgba).map { base in
                    (old.ink?.stops ?? []).allSatisfy { rgba($0.hex) == base }
                } == true
            if inheritsWidth || uniformMohoPen {
                if old.strokeHex.flatMap(rgba) != rgba(color) {
                    art.shapes[shape].ink = recoloredPressure(art.shapes[shape].ink,from:old.strokeHex,to:color)
                    art.shapes[shape].strokeHex = color
                }
            } else {
                art.shapes[shape].strokeHex = color
            }
        }
        let value = art.shapes[shape]
        guard value.strokeWidth == 0 || value.strokeHex != nil else { throw Failure.settings }
        guard value != old else { throw Failure.noChange }
        if value.strokeWidth != old.strokeWidth {
            let bounds = VectorArt.computeBounds(art.shapes)
            art.bounds = bounds
            project.layers[i].bounds = bounds
        }
        project.layers[i].art = art
    }
}
