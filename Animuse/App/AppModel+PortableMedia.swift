import Foundation

/// Only a matching local revision can receive a staged change. This boundary
/// is exercised on the host with the same mutate() and History as the editor.
struct MediaRevision: Equatable {
    let epoch: UUID
    let revision: Int
}

extension AppModel {
    var mediaRevision: MediaRevision { .init(epoch: documentEpoch, revision: revision) }
    /// Other media owners that must prevent an edit, even when the editor
    /// already owns its chat/planning lock.
    var portableMediaConflict: Bool {
        isRecording || speechTask != nil || filmInstallationInProgress || renderQueue.isRunning ||
        exportTask != nil || pendingStudioReview != nil
    }

    var portableMediaBusy: Bool {
        portableMediaConflict || isPlanning || chatBusy
    }

    @discardableResult
    func commitMedia(_ stage: PortableMediaFiles.Stage, at original: MediaRevision, live: Bool = false) throws -> Bool {
        defer { stage.discard() }
        guard !Task.isCancelled, mediaRevision == original else { throw PortableMedia.Problem.changed }
        guard !portableMediaBusy else { throw PortableMedia.Problem.busy }
        guard stage.project != project else { return false }
        let previous = project.audio
        pause()
        if !live { endMediaWatch() }
        mutate(label: live ? "自动刷新外部媒体" : "重连外部媒体", coalesce: 0) { $0 = stage.project }
        stage.adopt()
        if previous != project.audio {
            audioRequestID = UUID()
            waveform = nil
            attachAudioPlayer()
        }
        return true
    }

    func detachMedia(_ item: PortableMedia.Entry, at original: MediaRevision) throws {
        guard original == mediaRevision else { throw PortableMedia.Problem.changed }
        guard !portableMediaBusy else { throw PortableMedia.Problem.busy }
        var next = project
        try PortableMedia.detach(in: &next, target: item.id)
        pause()
        endMediaWatch()
        mutate(label: "解除媒体关联", coalesce: 0) { $0 = next }
    }
}
