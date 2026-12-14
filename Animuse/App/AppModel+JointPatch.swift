import Foundation

extension AppModel {
    @discardableResult func editJointPatch(_ edit: JointPatch.Edit) throws -> UUID {
        var copy = project
        let id = try JointPatch.apply(edit, in: &copy)
        if copy != project {
            pause()
            mutate(label: "关节缝补", coalesce: 0) { $0 = copy }
        }
        return id
    }
}
