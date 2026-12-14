import Foundation

/// Edit the actual stored shape, not the preview's mesh or the global brush.
enum VectorOutlineEdit {
    enum Failure: LocalizedError {
        case target, settings, noChange, stale
        var errorDescription: String? {
            switch self {
            case .target: return "请选择本机可编辑的矢量形状。"
            case .settings: return "使用 #RRGGBB 或 #RRGGBBAA；宽度须为 0–512 像素。打开描边时须有颜色。"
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

    static func apply(layer: UUID, shape: Int, colorHex: String?, strokeWidth: Double?, in project: inout Project) throws {
        guard let i = project.layerIndex(layer), project.layers[i].kind == .vector,
              !project.linkedSceneList.contains(where: { $0.layers.values.contains(layer) || $0.groupID == layer }),
              var art = project.layers[i].art, art.shapes.indices.contains(shape) else { throw Failure.target }
        guard colorHex != nil || strokeWidth != nil,
              strokeWidth.map({ (0...512).contains($0) }) ?? true,
              colorHex.map({ rgba($0) != nil }) ?? true else { throw Failure.settings }
        let old = art.shapes[shape]
        if let colorHex { art.shapes[shape].strokeHex = colorHex.uppercased() }
        if let strokeWidth { art.shapes[shape].strokeWidth = strokeWidth }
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
