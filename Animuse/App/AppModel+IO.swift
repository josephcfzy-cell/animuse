import SwiftUI
import AVFoundation
import UniformTypeIdentifiers

extension AppModel {

    // MARK: - Projects

    func newProject(_ kind: String) {
        newDocument(kind)
    }

    func openProject(from url: URL) {
        importDocument(from: url)
    }

    func saveProjectCopy() {
        do {
            let url = try ProjectStore.saveCopy(project, suggestedName: documentName)
            exportResult = url
            showToast("已保存到「文件」App: \(url.lastPathComponent)")
        } catch {
            showToast("保存失败: \(error.localizedDescription)", error: true)
        }
    }

    // MARK: - Audio / lip sync

    func importAudio(from url: URL, lipsync: Bool) async {
        DiagLog.note("导入", "音频 \(url.lastPathComponent)" + (lipsync ? " · 生成口型" : ""))
        let ext = url.pathExtension.isEmpty ? "m4a" : url.pathExtension
        let name = "\(UUID().uuidString).\(ext)"
        let dest = ProjectStore.audioDirectory.appendingPathComponent(name)
        let accessed = url.startAccessingSecurityScopedResource()
        defer { if accessed { url.stopAccessingSecurityScopedResource() } }
        do {
            if FileManager.default.fileExists(atPath: dest.path) { try FileManager.default.removeItem(at: dest) }
            try FileManager.default.copyItem(at: url, to: dest)
            let duration = try await audioDuration(url: dest)
            let display = url.deletingPathExtension().lastPathComponent
            mutate { p in
                p.audio = AudioTrack(fileName: name, displayName: display, duration: duration)
                if p.duration < duration { p.duration = min(120, (duration + 0.5).rounded()) }
            }
            if lipsync { try await applyLipsyncAuto(url: dest) }
            attachAudioPlayer()
            showToast("已导入音频 \(display)")
        } catch {
            showToast("音频导入失败: \(error.localizedDescription)", error: true)
        }
    }

    private func audioDuration(url: URL) async throws -> Double {
        let asset = AVURLAsset(url: url)
        let d = try await asset.load(.duration)
        return d.seconds
    }

    /// Energy mouth shapes by default; phoneme mode (Speech → pinyin) when selected, falling back on failure.
    private func applyLipsyncAuto(url: URL) async throws {
        if lipSyncMode == "phoneme" {
            do {
                let duration = try await audioDuration(url: url)
                if project.duration < duration { mutate { $0.duration = min(120, (duration + 0.5).rounded()) } }
                try await applyLipsyncPhonemes(url: url)
                return
            } catch {
                showToast("音素识别失败（\(error.localizedDescription)），改用能量口型", error: true)
            }
        }
        try await applyLipsync(url: url)
    }

    private func applyLipsync(url: URL) async throws {
        let fps = project.fps, duration = project.duration
        let levels = try await Task.detached(priority: .userInitiated) { try LipSync.levels(url: url, fps: fps, duration: duration) }.value
        var p = project
        guard LipSync.apply(levels: levels, fps: p.fps, to: &p) else { throw LipSyncError.noMouthLayer }
        project = p
        changed()
        showToast("已生成口型 (\(levels.count) 帧)")
    }

    func toggleRecording() async {
        if isRecording {
            let url = recorder?.stop()
            recorder = nil
            isRecording = false
            try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .default)
            guard let url else { return }
            let name = "rec-\(UUID().uuidString).m4a"
            let dest = ProjectStore.audioDirectory.appendingPathComponent(name)
            try? FileManager.default.removeItem(at: dest)
            do {
                try FileManager.default.moveItem(at: url, to: dest)
                let duration = try await audioDuration(url: dest)
                mutate { p in
                    p.audio = AudioTrack(fileName: name, displayName: "录音", duration: duration)
                    if p.duration < duration { p.duration = min(120, (duration + 0.5).rounded()) }
                }
                try await applyLipsyncAuto(url: dest)
                attachAudioPlayer()
                if !isPlaying { scrub(to: 0) }
            } catch {
                showToast("口型生成失败: \(error.localizedDescription)", error: true)
            }
            return
        }
        let session = AVAudioSession.sharedInstance()
        let granted = await AVAudioApplication.requestRecordPermission()
        guard granted else { showToast("需要麦克风权限才能录音", error: true); return }
        do {
            let r = AudioRecorder()
            try r.start()
            recorder = r
            isRecording = true
            showToast("录音中… 再点一次停止并生成口型")
        } catch {
            showToast("录音启动失败: \(error.localizedDescription)", error: true)
        }
    }

    // MARK: - Export

    func startExport(options: ExportOptions) {
        guard exportTask == nil else { return }
        if options.format == .html { exportHTML(); return }
        let snapshot = project
        DiagLog.note("导出", "\(options.format.title) · \(options.fps) fps · 缩放 \(Int(options.scale * 100))%")
        exportProgress = 0
        exportResult = nil
        exportMessage = nil
        let task = Task.detached(priority: .userInitiated) { [weak self] in
            let exporter = Exporter()
            do {
                let out = try await exporter.export(project: snapshot, options: options) { p in
                    Task { @MainActor [weak self] in self?.exportProgress = p }
                }
                await MainActor.run {
                    self?.exportProgress = nil
                    self?.exportResult = out.url
                    self?.exportMessage = "已导出 \(out.frameCount) 帧 · \(out.url.lastPathComponent)"
                    DiagLog.note("导出", "完成 \(out.frameCount) 帧 · \(out.url.lastPathComponent)")
                    self?.exportTask = nil
                }
            } catch {
                await MainActor.run {
                    self?.exportProgress = nil
                    if let e = error as? ExportError, case .cancelled = e {
                        self?.exportMessage = nil
                    } else {
                        self?.exportMessage = error.localizedDescription
                        DiagLog.error("导出", error.localizedDescription)
                        self?.showToast(error.localizedDescription, error: true)
                    }
                    self?.exportTask = nil
                }
            }
        }
        exportTask = task
    }

    func cancelExport() {
        exportTask?.cancel()
        exportTask = nil
        exportProgress = nil
    }

    func saveExportToPhotos() async {
        guard let url = exportResult else { return }
        do {
            try await Exporter.saveVideoToPhotos(url)
            showToast("已保存到相册")
        } catch {
            showToast(error.localizedDescription, error: true)
        }
    }
}
