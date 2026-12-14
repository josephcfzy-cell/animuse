import Foundation

extension AppModel {
    var currentPictureReport: PictureQC.Report? {
        guard let receipt = lastPictureResult, receipt.matches(documentEpoch, revision) else { return nil }
        return receipt.report
    }

    private func pictureNotesReceipt(from ticket:StudioHandoff?) throws -> StudioPictureQC.Receipt {
        guard pictureRunID == nil, !renderQueue.isRunning, exportTask == nil, !isRecording, !baking else {
            throw PictureQC.Problem.busy
        }
        guard let result=lastPictureResult, result.matches(documentEpoch,revision) else {
            throw PictureQCNotes.Problem.missing
        }
        if let ticket {
            guard (try? checkPictureTicket(ticket)) != nil, result.id == ticket.id else { throw PictureQCNotes.Problem.stale }
        }
        return result
    }

    func preparePictureNotes(from ticket:StudioHandoff? = nil) throws -> PictureQCNotes.Draft {
        try PictureQCNotes.prepare(pictureNotesReceipt(from:ticket),in:project)
    }

    func applyPictureNotes(_ draft: PictureQCNotes.Draft, from ticket:StudioHandoff? = nil) throws {
        let source=try pictureNotesReceipt(from:ticket)
        let updated=try PictureQCNotes.accepted(draft,source:source,in:project)
        mutate(label:"添加画面复核标记",coalesce:0) { $0.markers=updated }
        if ticket != nil { pendingStudioHandoff=nil }
    }

    func addPictureHints(to context:inout PlannerContext, followUp:String?) {
        if let followUp, !followUp.isEmpty, let report = currentPictureReport {
            context.studioHints.insert(contentsOf:report.plannerHints,at:0)
        }
    }

    private func checkPictureTicket(_ ticket: StudioHandoff) throws -> PictureQC.Window {
        guard pendingStudioHandoff?.id == ticket.id, ticket.matches(epoch:documentEpoch,revision:revision),
              case .picture(let request) = ticket.kind else { throw PictureQC.Problem.stale }
        guard !renderQueue.isRunning, exportTask == nil, !isRecording, !baking else { throw PictureQC.Problem.busy }
        return try request.window(project)
    }

    // Only the local confirmation button calls this path, never the model
    // dispatcher. In the host target the render boundary reads pixels from
    // Animuse's exported HTML, not a fabricated success flag or shot list.
    func measurePicture(_ ticket: StudioHandoff,
                        using render: (Project,PictureQC.Window) async throws -> PictureQC.Report) async throws -> PictureQC.Report {
        try Task.checkCancellation()
        let window = try checkPictureTicket(ticket)
        guard pictureRunID == nil else { throw PictureQC.Problem.busy }
        pictureRunID = ticket.id
        defer { if pictureRunID == ticket.id { pictureRunID = nil } }
        lastPictureResult = nil
        let snapshot = project
        let report = try await render(snapshot,window)
        try Task.checkCancellation()
        guard report.window == window, try checkPictureTicket(ticket) == window, project == snapshot else {
            throw PictureQC.Problem.stale
        }
        lastPictureResult = StudioPictureQC.Receipt(id:ticket.id,epoch:documentEpoch,revision:revision,report:report)
        return report
    }

    /// A jump is explicit. Only an actual finding in this report may move
    /// the editor; do not resume playback across the selected frame.
    @discardableResult
    func locatePicture(_ finding: PictureQC.Finding, ticket: StudioHandoff) -> Bool {
        guard (try? checkPictureTicket(ticket)) != nil, let result = lastPictureResult, result.id == ticket.id,
              result.matches(documentEpoch,revision), result.report.findings.contains(finding) else { return false }
        pause()
        pendingStudioHandoff = nil
        scrub(to:project.frameClock.seconds(finding.first))
        return true
    }

#if !ANIMUSE_CONTROLLER_HOST
    func confirmPicture(_ ticket: StudioHandoff) async throws -> PictureQC.Report {
        try await measurePicture(ticket) { snapshot, window in
            let worker = Task.detached(priority:.userInitiated) {
                try Task.checkCancellation()
                guard let renderer = Renderer.make(), renderer.setupError == nil else { throw PictureQC.Problem.renderer }
                renderer.prepare(project:snapshot,streamingShotAssets:true)
                return try PictureQC.measure(window) { frame in
                    autoreleasepool {
                        renderer.renderBGRA(project:snapshot,time:snapshot.frameClock.seconds(frame),
                                            width:window.width,height:window.height)
                    }
                }
            }
            return try await withTaskCancellationHandler(operation:{ try await worker.value }, onCancel:{ worker.cancel() })
        }
    }
#endif
}
