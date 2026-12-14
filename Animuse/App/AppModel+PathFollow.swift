import Foundation

extension AppModel {
    /// Do not create an undo entry for a failed, stale or unchanged draft.
    func editPathFollow(_ body: (inout Project) throws -> Void) throws {
        var candidate = project
        try body(&candidate)
        if candidate != project {
            pause()
            mutate(label: "沿路径运动", coalesce: 0) { $0 = candidate }
        }
    }
}
