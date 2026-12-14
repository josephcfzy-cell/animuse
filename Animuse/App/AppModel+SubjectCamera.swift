import Foundation

extension AppModel {
    @discardableResult func editSubjectCamera(_ operation:SubjectCameraEdit.Edit) throws -> UUID {
        var draft = project
        let id=try SubjectCameraEdit.apply(operation,in:&draft)
        if draft != project { pause(); mutate(label:"镜头跟随主体",coalesce:0) { $0=draft } }
        return id
    }
}
