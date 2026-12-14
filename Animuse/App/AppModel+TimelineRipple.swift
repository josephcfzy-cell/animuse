import Foundation

/// The proposal is the exact candidate reviewed in the sheet. A renderer
/// result cannot land on a second document or on top of a newer edit.
struct TimelineRippleProposal {
    fileprivate let epoch: UUID
    fileprivate let revision: Int
    fileprivate let audioRequestID: UUID
    fileprivate let baseline: Project
    let output: Project
    let report: TimelineRipple.Report
}

extension AppModel {
    func previewRipple(atFrame: Int, frames: Int) throws -> TimelineRippleProposal {
        guard !portableMediaBusy else { throw PortableMedia.Problem.busy }
        var draft = project
        let report = try TimelineRipple.apply(atFrame: atFrame, frames: frames, in: &draft)
        return .init(epoch: documentEpoch, revision: revision, audioRequestID: audioRequestID,
                     baseline: project, output: draft, report: report)
    }

    /// Installation, optionally including an explicitly requested, already
    /// rendered local stereo file, is exactly one editor history operation.
    func commitRipple(_ plan: TimelineRippleProposal, publishedMaster: AudioTrack?) throws {
        guard !Task.isCancelled, !portableMediaBusy,
              plan.epoch == documentEpoch, plan.revision == revision, plan.audioRequestID == audioRequestID,
              project == plan.baseline else { throw TimelineRipple.Problem.stale }
        var draft = plan.output
        if let master = publishedMaster {
            guard plan.report.remix, let mix = draft.audioArrangement else { throw AudioArrangement.Problem.changed }
            try AudioMixEngine.publish(master, mix: mix, to: &draft)
        }
        try ProjectFile.validate(draft)
        pause()
        endMediaWatch()
        audioRequestID = UUID()
        mutate(label: plan.report.frames > 0 ? "全片波纹插入" : "全片波纹删除", coalesce: 0) { $0 = draft }
        scrub(to: Double(plan.report.atFrame) / draft.frameRate)
        selectedKeys = []
        if let id = selectedMarker, !draft.markersList.contains(where: { $0.id == id }) { selectedMarker = nil }
        if publishedMaster != nil { attachAudioPlayer() }
    }
}
