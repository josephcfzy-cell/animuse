import Foundation

extension AppModel {
    func editPointRig(_ edit: PointRigEdit.Edit, layer id: UUID, epoch: UUID, revision expected: Int) throws {
        guard documentEpoch == epoch, revision == expected else { throw PointRigEdit.Failure.stale }
        var next = project
        try PointRigEdit.apply(edit,layer:id,in:&next)
        pause()
        mutate(label:"逐点骨骼绑定",coalesce:0) { $0 = next }
    }
}
