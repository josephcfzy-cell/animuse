import Foundation

extension AppModel {
    /// Commit endpoint edits and optional dial keying as one undoable change.
    /// A stale editor sheet may never replace a newly opened project.
    func commitSmartDial(_ label: String, epoch: UUID, revision: Int,
                         _ update: (inout Project) throws -> Void) throws {
        guard documentEpoch == epoch, self.revision == revision else { throw SmartDialSessionError.stale }
        var draft = project
        try update(&draft)
        guard draft != project else { return }
        try ProjectFile.validate(draft)
        pause()
        mutate(label: label, coalesce: 0) { $0 = draft }
    }
}

enum SmartDialSessionError: LocalizedError {
    case stale
    var errorDescription: String? { "工程已经改变，请关闭面板后重新打开。" }
}
