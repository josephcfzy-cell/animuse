import Foundation

/// All comp edits are validated on a value copy. A rejected or idempotent
/// command must not dirty the project, consume an undo or clear redo history.
enum LayerCompEdit {
    case capture(String, [UUID])
    case rename(UUID, String)
    case update(UUID)
    case remove(UUID)
    case apply(UUID)
    case restore
    case commit

    var label: String {
        switch self {
        case .capture: return "保存图层组合"
        case .rename: return "重命名图层组合"
        case .update: return "更新图层组合"
        case .remove: return "删除图层组合"
        case .apply: return "应用图层组合"
        case .restore: return "还原图层显隐"
        case .commit: return "保留当前显隐"
        }
    }
}

extension AppModel {
    func editLayerComp(_ edit: LayerCompEdit) throws {
        var candidate = project
        switch edit {
        case .capture(let name, let ids): try candidate.addLayerComp(name: name, isolating: ids)
        case .rename(let id, let name): try candidate.renameLayerComp(id: id, name: name)
        case .update(let id): try candidate.updateLayerComp(id: id)
        case .remove(let id): try candidate.removeLayerComp(id: id)
        case .apply(let id): try candidate.applyLayerComp(id: id)
        case .restore: try candidate.restoreLayerComp()
        case .commit: try candidate.commitLayerComp()
        }
        guard candidate != project else { return }
        mutate(label: edit.label, coalesce: 0) { $0 = candidate }
    }
}
