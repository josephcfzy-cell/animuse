import Foundation

extension AppModel {
    @discardableResult func editLocalRig(_ edit: LocalRigTools.Edit) throws -> [UUID] {
        var copy = project
        let changed = try LocalRigTools.apply(edit, in: &copy)
        if copy != project {
            pause()
            mutate(label:"针骨与描点骨链",coalesce:0) { $0 = copy }
            if let id = changed.first { selection = .bone(id) }
            else if let id = selection.boneID, copy.bone(id) == nil { selection = .none }
        }
        return changed
    }
}
