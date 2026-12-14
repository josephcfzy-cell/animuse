import Foundation

extension AppModel {
    @discardableResult
    func editLayerProduction(_ command: LayerMetadataEdit.Command, epoch: UUID? = nil, revision expected: Int? = nil) throws -> Int {
        guard (epoch == nil || documentEpoch == epoch), (expected == nil || revision == expected) else {
            throw LayerMetadataEdit.Problem.stale
        }
        var candidate = project
        let changed = try LayerMetadataEdit.apply(command, in: &candidate)
        if changed > 0 { mutate(label: "编辑图层制作信息", coalesce: 0) { $0 = candidate } }
        return changed
    }
}
