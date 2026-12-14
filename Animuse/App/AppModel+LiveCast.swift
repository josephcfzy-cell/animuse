import Foundation

extension AppModel {
    /// Single publication, independent of how many participants or retakes.
    func commitCast(_ draft: LiveCast.Draft, epoch: UUID, revision expected: Int) throws {
        guard documentEpoch == epoch, revision == expected, project == draft.base else {
            throw FacePerformance.Issue.stale
        }
        try draft.project.validateActionInstances()
        pause()
        mutate(label: "写入多人合演", coalesce: 0) { $0 = draft.project }
        scrub(to: draft.start)
    }
}
