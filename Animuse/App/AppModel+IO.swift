import SwiftUI
import AVFoundation
import UniformTypeIdentifiers

extension AppModel {

    // MARK: - Projects

    func newProject(_ kind: String) {
        newDocument(kind)
    }

    func openProject(from url: URL) {
        switch url.pathExtension.lowercased() {
        case "animuse-pack", "zip": importPack(from: url)
        default: importDocument(from: url)
        }
    }

    func saveProjectCopy() {
        do {
            let url = try ProjectStore.saveCopy(project, suggestedName: documentName)
            exportResult = url
            let hint = project.audio == nil && project.audioArrangement == nil ? "可通过分享存到「文件」" : "单文件不含音频，跨设备请用工程包"
            showToast("已生成 \(url.lastPathComponent)，\(hint)。")
        } catch {
            showToast("保存失败: \(error.localizedDescription)", error: true)
        }
    }

    // MARK: - Audio / lip sync

    func importAudio(from url: URL, lipsync: Bool) async {
        guard recorder == nil else { showToast("请先结束录音", error: true); return }
        await adoptAudio(from: url, recording: false, lipsync: lipsync)
    }

    /// Copy and validate outside the main actor. Grant access only while copying, never
    /// through an authorization prompt or the subsequent recognition operation.
    private nonisolated static func stageAudio(from url: URL, to dest: URL, recording: Bool) async throws -> Double {
        try Task.checkCancellation()
        if recording {
            try FileManager.default.moveItem(at: url, to: dest)
        } else {
            let accessed = url.startAccessingSecurityScopedResource()
            defer { if accessed { url.stopAccessingSecurityScopedResource() } }
            let attributes = try url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey])
            guard attributes.isRegularFile == true, attributes.isSymbolicLink != true else { throw LipSyncError.cannotOpen }
            try FileManager.default.copyItem(at: url, to: dest)
        }
        try Task.checkCancellation()
        guard let file = ProjectStore.audioURL(fileName: dest.lastPathComponent) else { throw LipSyncError.cannotOpen }
        let player = try AVAudioPlayer(contentsOf: file)
        guard player.duration.isFinite, player.duration > 0 else { throw LipSyncError.noAudio }
        return player.duration
    }

    /// Commit a playable track independently of any optional mouth animation. A failed
    /// recognition (or a character with no mouth) must not leave the old player attached.
    private func adoptAudio(from url: URL, recording: Bool, lipsync: Bool, interrupted: Bool = false) async {
        let epoch = documentEpoch, requestID = UUID(), previous = project.audio
        audioRequestID = requestID
        let ext = url.pathExtension.isEmpty ? "m4a" : url.pathExtension
        let name = (recording ? "rec-" : "") + UUID().uuidString + "." + ext
        let dest = ProjectStore.audioDirectory.appendingPathComponent(name)
        let display = recording ? "录音" : url.deletingPathExtension().lastPathComponent
        var committed = false
        defer {
            if !committed { try? FileManager.default.removeItem(at: dest) }
            if recording { try? FileManager.default.removeItem(at: url) }
        }
        do {
            let duration = try await Self.stageAudio(from: url, to: dest, recording: recording)
            let identity = await Task.detached(priority: .utility) { recording ? nil : PortableMediaFiles.imported(dest) }.value
            guard !Task.isCancelled, documentEpoch == epoch, audioRequestID == requestID,
                  project.audio == previous else { return }
            mutate(label: recording ? "录音" : "导入音频") { p in
                p.audio = AudioTrack(fileName: name, displayName: display, duration: duration)
                p.audio?.externalMedia = identity
                if p.duration < duration { p.duration = max(p.duration, min(120, ceil(duration))) }
            }
            committed = true
            waveform = nil
            attachAudioPlayer()
            if isPlaying { startAudioPlayback() }
            else if recording { scrub(to: 0) }
            DiagLog.note("音频", recording ? "已保存录音" : "已导入音频")
            guard !interrupted else { showToast("录音已中断，已保存可播放部分"); return }
            guard lipsync else { showToast("已导入音频 \(display)"); return }
            try await applyLipsyncAuto(url: dest, epoch: epoch, requestID: requestID)
        } catch is CancellationError {
            return
        } catch {
            guard documentEpoch == epoch, audioRequestID == requestID, !Task.isCancelled else { return }
            let action = committed ? "音频已保留，未生成口型" : (recording ? "录音保存失败" : "音频导入失败")
            showToast("\(action)：\(error.localizedDescription)", error: true)
        }
    }

    /// Only recognition failures fall back to energy. Cancellation must not start
    /// a second job or overwrite a new track, a replacement project or manual edits.
    private func applyLipsyncAuto(url: URL, epoch: UUID, requestID: UUID) async throws {
        guard let mouth = project.layers.first(where: { $0.kind == .switchLayer && $0.tags.contains("mouth") }) else {
            throw LipSyncError.noMouthLayer
        }
        let clock = project.frameClock, duration = project.duration
        @MainActor func stillCurrent() -> Bool {
            guard let target = project.layers.first(where: { $0.kind == .switchLayer && $0.tags.contains("mouth") }) else { return false }
            return !Task.isCancelled && documentEpoch == epoch && audioRequestID == requestID &&
                project.audio?.fileName == url.lastPathComponent && project.frameClock == clock && project.duration == duration &&
                target.id == mouth.id && target.anim.switchIndex == mouth.anim.switchIndex && target.childIDs == mouth.childIDs
        }
        var fallback: String?
        if lipSyncMode == "phoneme" {
            do {
                try await applyLipsyncPhonemes(url: url)
                return
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                guard stillCurrent() else { throw CancellationError() }
                fallback = error.localizedDescription
            }
        }
        let task = Task.detached(priority: .userInitiated) {
            try LipSync.levels(url: url, fps: clock.rate, duration: duration)
        }
        let levels = try await withTaskCancellationHandler {
            try await task.value
        } onCancel: { task.cancel() }
        guard stillCurrent() else { throw CancellationError() }
        var p = project
        guard LipSync.apply(levels: levels, clock: clock, to: &p) else { throw LipSyncError.noMouthLayer }
        project = p
        changed()
        if let fallback { showToast("音素识别失败（\(fallback)），已改用能量口型") }
        else { showToast("已生成口型 (\(levels.count) 帧)") }
    }

    func toggleRecording() async {
        if isRecording { await finishRecording(); return }
        guard recorder == nil else { return } // permission request already in flight
        guard !AudioCaptureSession.isActive else { showToast(LipSyncError.microphoneBusy.localizedDescription, error: true); return }
        let epoch = documentEpoch, candidate = AudioRecorder()
        recorder = candidate
        let granted = await AVAudioApplication.requestRecordPermission()
        guard recorder === candidate else { return }
        guard !Task.isCancelled, documentEpoch == epoch else { recorder = nil; return }
        guard granted else {
            recorder = nil
            showToast("请在系统设置中允许麦克风访问后再录音", error: true)
            return
        }
        do {
            try candidate.start { [weak self, weak candidate] in
                Task { @MainActor in
                    guard let self, let candidate, self.recorder === candidate, self.isRecording else { return }
                    await self.finishRecording(interrupted: true)
                }
            }
            audioRequestID = UUID()
            isRecording = true
            showToast("录音中… 再点一次停止并生成口型")
        } catch {
            recorder = nil
            if !(error is CancellationError) { showToast("录音启动失败: \(error.localizedDescription)", error: true) }
        }
    }

    private func finishRecording(interrupted: Bool = false) async {
        let url = recorder?.stop()
        recorder = nil
        isRecording = false
        guard let url else { return }
        await adoptAudio(from: url, recording: true, lipsync: true, interrupted: interrupted)
    }

    // MARK: - Export

    func startExport(options: ExportOptions, layerCompID: UUID? = nil) {
        guard !renderQueue.isRunning else {
            showToast("渲染队列正在运行，请稍后再导出。", error: true)
            return
        }
        guard exportTask == nil else { return }
        if options.format == .proRes, options.includeProResAudio {
            do { _ = try ProResSoundtrack.source(in:project) }
            catch { showToast(error.localizedDescription,error:true); return }
        }
        if options.format.isSequence {
            do { try options.validateSequence(readyToRender: true) }
            catch { showToast(error.localizedDescription, error: true); return }
        }
        if options.splitLayerComps && (!options.format.isSequence || layerCompID != nil || project.layerCompList.isEmpty) {
            showToast("请选择 PNG / EXR 序列及至少一个已保存的图层组合。", error: true)
            return
        }
        if layerCompID != nil && (options.format == .html || options.format == .psd) {
            showToast("按组合单独输出请选视频或逐帧格式。", error: true)
            return
        }
        if options.format == .html {
            exportHTML(includeAudio: options.includeAudio, fps: options.fps, everySourceFrame: options.htmlEverySourceFrame)
            return
        }
        let snapshot: Project
        do { snapshot = try project.layerCompSnapshot(id: layerCompID) }
        catch { showToast(error.localizedDescription, error: true); return }
        var configured = options
        configured.layerCompLabel = snapshot.layerCompList.first { $0.id == layerCompID }?.name
        configured.psdTime = currentTime
        let config = configured
        let epoch = UUID()
        exportEpoch = epoch
        DiagLog.note("导出", "\(config.format.title) · \(config.fps) fps · 缩放 \(Int(config.scale * 100))%")
        exportProgress = 0
        exportResult = nil
        exportMessage = nil
        let progress: @Sendable (Double) -> Void = { [weak self] fraction in
            Task { @MainActor [weak self] in
                guard let self, self.exportEpoch == epoch, self.exportTask != nil, fraction.isFinite else { return }
                self.exportProgress = max(self.exportProgress ?? 0, min(1, fraction))
            }
        }
        let finish: @MainActor @Sendable (Result<Exporter.Output, Error>) -> Void = { [weak self] result in
            guard let self, self.exportEpoch == epoch else {
                // Exporter returns a unique app-owned file. A cancellation
                // racing its successful return must reclaim only that file,
                // never publish it to the next job or remove unrelated data.
                if case .success(let out) = result, out.url.isFileURL,
                   out.url.lastPathComponent.hasPrefix("Animuse-"),
                   out.url.deletingLastPathComponent().standardizedFileURL.path == ProjectStore.exportsDirectory.standardizedFileURL.path,
                   let values = try? out.url.resourceValues(forKeys:[.isRegularFileKey,.isSymbolicLinkKey]),
                   values.isRegularFile == true, values.isSymbolicLink != true {
                    try? FileManager.default.removeItem(at:out.url)
                }
                return
            }
            self.exportProgress = nil
            self.exportTask = nil
            switch result {
            case .success(let out):
                self.exportResult = out.url
                let unit = config.format == .psd && config.psdFrames == nil ? "个图层" : "帧"
                self.exportMessage = "已导出 \(out.frameCount) \(unit) · \(out.url.lastPathComponent)"
                DiagLog.note("导出", "完成 \(out.frameCount) \(unit) · \(out.url.lastPathComponent)")
            case .failure(let error):
                if error is CancellationError { return }
                if let problem = error as? ExportError, case .cancelled = problem { return }
                self.exportMessage = error.localizedDescription
                DiagLog.error("导出", error.localizedDescription)
                self.showToast(error.localizedDescription, error: true)
            }
        }
        exportTask = Task.detached(priority: .userInitiated) {
            do {
                try Task.checkCancellation()
                let out = try await Exporter().export(project: snapshot, options: config, progress: progress)
                // Always hand a successful URL back for publication or cleanup.
                await finish(.success(out))
            } catch { await finish(.failure(error)) }
        }
    }

    func cancelExport() {
        exportEpoch = UUID()
        exportTask?.cancel()
        exportTask = nil
        exportProgress = nil
        exportMessage = nil
    }

    func saveExportToPhotos() async {
        guard let url = exportResult else { return }
        let epoch = documentEpoch
        do {
            try await Exporter.saveVideoToPhotos(url)
            if documentEpoch == epoch { showToast("已保存到相册") }
        } catch {
            if documentEpoch == epoch { showToast(error.localizedDescription, error: true) }
        }
    }
}
