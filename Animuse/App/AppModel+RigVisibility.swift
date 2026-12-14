import Foundation

extension AppModel {
    func setRigLabel(bone:UUID,label:String,color:String,branch:Bool) throws {
        var draft = project
        let ids = try branch ? RigVisibility.branch(bone,in:draft) : [bone]
        let title = label.trimmingCharacters(in:.whitespacesAndNewlines)
        let changed = try RigVisibility.annotate(bones:ids,label:title.isEmpty ? nil : title,color:color,in:&draft)
        if changed > 0 { mutate(label:"控制骨标牌与颜色",coalesce:0) { $0 = draft } }
    }

    @discardableResult func setRigVisibility(bones:[UUID],hidden:Bool) throws -> Int {
        var draft = project
        let changed = try RigVisibility.apply(bones:bones,hidden:hidden,in:&draft)
        if changed > 0 {
            mutate(label:hidden ? "隐藏控制骨" : "显示控制骨",coalesce:0) { $0 = draft }
            if hidden, let selectionID = selection.boneID, bones.contains(selectionID) { selection = .none }
        }
        return changed
    }
}
