import Foundation

extension AppModel {
    @discardableResult
    func insertGeometry(_ spec: GeometryPreset.Spec, epoch: UUID, revision: Int) throws -> UUID {
        guard documentEpoch == epoch, self.revision == revision else { throw GeometryDraftError.outdated }
        var candidate = project
        let id = try GeometryPreset.insert(spec, into: &candidate)
        mutate(label: "插入\(spec.kind.title)", coalesce: 0) { $0 = candidate }
        selectLayer(id)
        return id
    }
}

enum GeometryDraftError: LocalizedError {
    case outdated
    var errorDescription: String? { "工程已变化。请关闭后重新打开形状工具。" }
}
