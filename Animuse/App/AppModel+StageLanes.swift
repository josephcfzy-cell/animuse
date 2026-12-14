import Foundation

extension AppModel {
    @discardableResult
    func editStageLane(_ edit: StageLanes.Edit) throws -> UUID {
        var copy = project
        let id = try StageLanes.apply(edit, in: &copy)
        if copy != project {
            pause()
            mutate(label: "编辑专用图层", coalesce: 0) { $0 = copy }
        }
        return id
    }
}
