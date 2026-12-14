import Foundation

extension AppModel {
    func installPortableAction(_ stage: PortableAction.Draft, name: String) throws {
        var candidate = project
        try PortableAction.install(stage, name: name, in: &candidate)
        pause()
        mutate(label: "导入动作包", coalesce: 0) { $0 = candidate }
    }
}
