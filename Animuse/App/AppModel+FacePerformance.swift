import Foundation

extension AppModel {
    /// Single publication of the already previewed project. Monitor IDs as well
    /// as equality: an open→undo or a document replacement must invalidate a take.
    func commitPerformance(_ draft: FacePerformance.Draft, epoch: UUID, revision expected: Int) throws {
        guard documentEpoch == epoch, revision == expected, project == draft.base else {
            throw FacePerformance.Issue.stale
        }
        try draft.project.validateActionInstances()
        pause()
        mutate(label: "写入表演动作", coalesce: 0) { $0 = draft.project }
        scrub(to: draft.start)
    }
}
