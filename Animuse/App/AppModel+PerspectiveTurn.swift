import Foundation

struct PerspectiveTurnRequest: Equatable {
    let from: UUID
    let to: UUID
    let start: Double
    let end: Double
    let degrees: Double
    let crossing: Double
    let allowOcclusion: Bool
    let followMotion: Bool
}

/// Whole-document pose sampling runs off the UI actor. Commit only against
/// the exact original project and parameters, never against a later edit.
struct PerspectiveTurnReview {
    let source: Project
    let result: Project
    let request: PerspectiveTurnRequest
    let root: UUID
    let preview: Double

    init(project: Project, request: PerspectiveTurnRequest) throws {
        source = project
        self.request = request
        var draft = project
        root = try draft.bakePerspectiveTurn(fromRoot: request.from, toRoot: request.to,
            start: request.start, end: request.end, degrees: request.degrees, crossing: request.crossing,
            allowOcclusion: request.allowOcclusion, followMotion: request.followMotion)
        preview = try draft.rigTime((request.start + request.end) / 2)
        result = draft
    }

    struct Stale: LocalizedError {
        var errorDescription: String? { "工程或转身参数已变化。请重新生成。" }
    }
}

extension AppModel {
    /// Errors never pause playback, move selection or create an empty undo
    /// entry. On success show the in-between pose rather than the cut.
    func commitPerspectiveTurn(_ review: PerspectiveTurnReview, matching request: PerspectiveTurnRequest) throws {
        try Task.checkCancellation()
        guard project == review.source, request == review.request else { throw PerspectiveTurnReview.Stale() }
        pause()
        mutate(label: "生成透视转身", coalesce: 0) { $0 = review.result }
        scrub(to: review.preview)
        selectBone(review.root)
    }

    func createPerspectiveTurn(from: UUID, to: UUID, start: Double, end: Double,
                               degrees: Double, crossing: Double, allowOcclusion: Bool = false,
                               followMotion: Bool = false) throws {
        let request = PerspectiveTurnRequest(from: from, to: to, start: start, end: end,
            degrees: degrees, crossing: crossing, allowOcclusion: allowOcclusion, followMotion: followMotion)
        try commitPerspectiveTurn(PerspectiveTurnReview(project: project, request: request), matching: request)
    }
}
