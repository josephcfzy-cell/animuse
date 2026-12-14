import Foundation

extension AppModel {
    @discardableResult func editFKFollow(_ edit:FKFollowEdit.Edit) throws -> UUID {
        var draft = project
        let id = try FKFollowEdit.apply(edit,in:&draft)
        if draft != project { pause(); mutate(label:"实时错帧跟随",coalesce:0) { $0 = draft } }
        return id
    }
}
