import Foundation

/// The form's film settings can be auditioned without writing a single
/// property. Saving changes is one undo step. Rendering never mutates history.
extension AppModel {
    func saveStereo(_ edit: StereoEdit) throws {
        guard !renderQueue.isRunning, exportTask == nil, !isRecording, !filmInstallationInProgress else {
            throw ExportError.setupFailed("请先完成当前任务。")
        }
        var copy = project
        try edit.apply(to: &copy)
        guard copy.camera != project.camera else { return }
        if isPlaying { pause() }
        mutate(label: "设置立体摄影机", coalesce: 0) { $0.camera = copy.camera }
    }

    @discardableResult
    func startStereoDelivery(_ job: StereoDelivery) throws -> UUID {
        guard !renderQueue.isRunning, exportTask == nil, !isRecording, !filmInstallationInProgress else {
            throw ExportError.setupFailed("已有导出、录音或装片任务，请完成后再试。")
        }
        let snapshot = project
        let plan = try job.plan(snapshot)
        let audioURL: URL?
        if job.includeAudio {
            guard let track = snapshot.audio, let source = ProjectStore.audioURL(fileName:track.fileName)
            else { throw StereoDelivery.Problem.soundtrack }
            audioURL = source
        } else { audioURL = nil }
        let epoch = UUID()
        let stem = "Animuse-\(job.settings.layout.rawValue)-\(plan.range.lowerBound)-\(epoch.uuidString.prefix(10))"
        let url = ProjectStore.exportsDirectory.appendingPathComponent(stem + "." + job.output.suffix)
        exportEpoch = epoch
        exportResult = nil; exportMessage = nil; exportProgress = 0
        let progress: @Sendable (Double) -> Void = { [weak self] value in
            Task { @MainActor [weak self] in
                guard let self, self.exportEpoch == epoch, self.exportTask != nil else { return }
                self.exportProgress = max(value, self.exportProgress ?? 0)
            }
        }
        let done: @MainActor @Sendable (Result<Int, Error>) -> Void = { [weak self] result in
            guard let self, self.exportEpoch == epoch else {
                if case .success = result { try? FileManager.default.removeItem(at: url) }
                return
            }
            self.exportProgress = nil
            self.exportTask = nil
            switch result {
            case .success(let n):
                self.exportResult = url
                let label = job.output == .mov ? "\(n) 帧 MOV" : "\(n) 张 TIFF"
                self.exportMessage = "已导出\(job.settings.layout.title) · " + label + (job.includeAudio ? " · 含双声道混音" : "")
            case .failure(let problem):
                if problem is CancellationError { return }
                self.exportMessage = problem.localizedDescription
                self.showToast(problem.localizedDescription, error: true)
            }
        }
        exportTask = Task.detached(priority: .userInitiated) {
            do {
                try Task.checkCancellation()
                guard let renderer = Renderer.make() else { throw ExportError.noRenderer }
                var lastPercent = -1
                let n = try job.write(snapshot, to: url, audioURL:audioURL, prepare: { pass in
                    renderer.prepare(project: pass, streamingShotAssets: true)
                }, render: { pass, t, width, height in
                    try autoreleasepool {
                        guard let pixels = renderer.renderBGRA(project: pass, time: t, width: width, height: height) else {
                            throw ExportError.renderFailed
                        }
                        return pixels
                    }
                }, progress: { fraction in
                    let percent = Int(fraction * 100)
                    if percent > lastPercent { lastPercent = percent; progress(fraction) }
                })
                await done(.success(n))
            } catch { await done(.failure(error)) }
        }
        return epoch
    }
}
