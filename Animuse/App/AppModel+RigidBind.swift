import Foundation

extension AppModel {
    @discardableResult func editRigidBind(_ operation:RigidBindEdit.Edit) throws -> UUID {
        var draft = project
        let id = try RigidBindEdit.apply(operation,in:&draft)
        if draft != project { pause(); mutate(label:"姿态偏移绑定",coalesce:0) { $0 = draft } }
        return id
    }
}
