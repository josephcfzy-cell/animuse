import AVFoundation

/// «Say something»: the system voice becomes the clip's voice track, and its loudness drives the mouth.
extension AppModel {

    var voiceTrackURL: URL { ProjectStore.audioDirectory.appendingPathComponent("voice-track.wav") }

    private static let voiceRate = 22050.0

    func speak(_ text: String, at start: Double, style: String = "") async {
        let words = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !words.isEmpty else { return }
        let rate = Self.voiceRate
        let rendered: [Float]? = await Self.renderSpeech(words, style: style, sampleRate: rate)
        guard let speech = rendered, speech.count > Int(rate * 0.15) else {
            DiagLog.error("语音", "系统语音不可用")
            showToast("这台设备暂时发不出声音（系统语音不可用）", error: true)
            return
        }
        let at = max(0, start)
        // Start from whatever the clip already sounds like: earlier speech, or a track the user imported.
        var track: [Float]
        if FileManager.default.fileExists(atPath: voiceTrackURL.path), project.audio?.fileName == voiceTrackURL.lastPathComponent {
            track = Self.readWAV(voiceTrackURL, sampleRate: rate) ?? []
        } else if let a = project.audio, let existing = a.fileName.isEmpty ? nil : ProjectStore.audioDirectory.appendingPathComponent(a.fileName),
                  FileManager.default.fileExists(atPath: existing.path) {
            track = Self.loadAudio(existing, sampleRate: rate) ?? []
            if track.isEmpty { track = Self.readWAV(existing, sampleRate: rate) ?? [] }
        } else {
            track = []
        }
        let offset = Int((at * rate).rounded())
        if track.count < offset + speech.count { track.append(contentsOf: [Float](repeating: 0, count: offset + speech.count - track.count)) }
        for (i, s) in speech.enumerated() { track[offset + i] = max(-1, min(1, track[offset + i] + s)) }
        let duration = Double(track.count) / rate
        guard Self.writeWAV(voiceTrackURL, samples: track, sampleRate: rate) else {
            DiagLog.error("语音", "声轨写不进文件")
            showToast("声音没能写进文件", error: true)
            return
        }
        mutate(label: "让角色说话") { p in
            if p.audio?.fileName != voiceTrackURL.lastPathComponent {
                p.audio = AudioTrack(fileName: voiceTrackURL.lastPathComponent, displayName: "voice", duration: duration)
            } else {
                p.audio?.duration = duration
            }
            p.duration = max(p.duration, duration + 0.3)
        }
        // Mouth shapes come from this utterance alone, shifted to where it starts.
        let levels = Self.levels(from: speech, sampleRate: rate, fps: project.fps)
        var p = project
        if LipSync.apply(levels: levels, fps: project.fps, to: &p, offset: at) {
            project = p
            changed()
        }
        DiagLog.note("语音", "合成「\(words.prefix(24))」\(words.count > 24 ? "…" : "") · \(String(format: "%.1f", duration)) s")
        waveform = nil
        attachAudioPlayer()
        scrub(to: max(0, at - 0.2))
        play()
    }

    /// Loads the bundled example so "导入示例 SVG" has something to show.
    func importSampleSVG() {
        guard let url = Bundle.main.url(forResource: "Sample-animated", withExtension: "svg"), let svg = try? String(contentsOf: url, encoding: .utf8) else {
            showToast("示例文件不在包里", error: true)
            return
        }
        // The example is a whole scene: it gets an empty stage of its own.
        if !project.bones.isEmpty || project.layers.contains(where: { $0.isRenderable }) { newDocument("blank") }
        importSVGText(svg, name: "示例：挥手的机器人")
    }

    func importSVG(from url: URL) {
        let accessed = url.startAccessingSecurityScopedResource()
        defer { if accessed { url.stopAccessingSecurityScopedResource() } }
        guard let svg = try? String(contentsOf: url, encoding: .utf8) else { showToast("读不了这个 SVG 文件", error: true); return }
        importSVGText(svg, name: url.deletingPathExtension().lastPathComponent)
    }

    func importSVGText(_ svg: String, name: String) {
        guard svg.contains("<svg") else { showToast("这不是 SVG 文件", error: true); return }
        var options = SVGScene.Options()
        options.rootName = name
        options.start = currentTime
        let emptyStage = project.bones.isEmpty && !project.layers.contains { $0.isRenderable }
        options.center = Vec2(project.canvasWidth / 2, project.canvasHeight * (emptyStage ? 0.5 : 0.62))
        options.size = emptyStage ? 0 : min(project.canvasWidth, project.canvasHeight) * 0.6
        var summary = SVGScene.Summary()
        mutate(label: "导入 SVG") { p in
            summary = SVGScene.load(svg, into: &p, options: options)
        }
        guard summary.layers > 0 else {
            DiagLog.error("导入", "SVG 里没有可识别的图形")
            showToast("SVG 里没有可识别的图形", error: true)
            return
        }
        DiagLog.note("导入", "SVG \(name): \(summary.layers) 层 · \(summary.tracks) 条轨道 · \(summary.switches) 个开关 · 骨架 \(summary.rigBones.count) 根")
        pause()
        scrub(to: options.start)
        play()
        if let root = summary.rootID { selection = .layer(root) }
    }

    // MARK: Synthesis

    /// Renders speech to mono float samples with the system voice. An empty buffer ends the stream;
    /// a synthesizer that never reports the end is cut off after 25 s instead of hanging.
    nonisolated static func renderSpeech(_ text: String, style: String, sampleRate: Double) async -> [Float]? {
        let synthesizer = AVSpeechSynthesizer()
        let s = style.lowercased()
        let lang = (s.contains("english") || s.contains("英文")) ? "en-US" : (Visemes.isCJK(text) ? "zh-CN" : "en-US")
        guard let voice = AVSpeechSynthesisVoice(language: lang) ?? AVSpeechSynthesisVoice(language: "en-US")
            ?? AVSpeechSynthesisVoice(language: Locale.current.identifier) else { return nil }
        let utterance = AVSpeechUtterance(string: text)
        utterance.voice = voice
        let base = AVSpeechUtteranceDefaultSpeechRate
        utterance.rate = s.contains("slow") || s.contains("慢") ? base * 0.62 : s.contains("fast") || s.contains("快") ? base * 1.3 : base * 0.96
        utterance.pitchMultiplier = (s.contains("high") ? 1.35 : s.contains("low") ? 0.72 : 1.0) * (s.contains("shout") ? 1.1 : 1.0)
        utterance.volume = s.contains("soft") ? 0.5 : 0.9
        utterance.preUtteranceDelay = 0.05
        return await withCheckedContinuation { continuation in
            var out: [Float] = []
            var finished = false
            let lock = NSLock()
            synthesizer.write(utterance) { buffer in
                lock.lock()
                if finished { lock.unlock(); return }
                guard let pcm = buffer as? AVAudioPCMBuffer, pcm.frameLength > 0 else {
                    finished = true
                    lock.unlock()
                    continuation.resume(returning: out)
                    return
                }
                out.append(contentsOf: Self.resample(pcm, to: sampleRate))
                lock.unlock()
            }
            DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 25) {
                lock.lock()
                let was = finished
                finished = true
                lock.unlock()
                if !was { continuation.resume(returning: out) }
            }
        }
    }

    nonisolated static func resample(_ buffer: AVAudioPCMBuffer, to rate: Double) -> [Float] {
        guard let channel = buffer.floatChannelData?[0] else { return [] }
        let n = Int(buffer.frameLength)
        let samples = (0..<n).map { channel[$0] }
        return resample(samples, from: buffer.format.sampleRate, to: rate)
    }

    nonisolated static func resample(_ samples: [Float], from src: Double, to dst: Double) -> [Float] {
        guard !samples.isEmpty, src > 0, dst > 0 else { return [] }
        if abs(src - dst) < 1 { return samples }
        let ratio = src / dst
        let count = max(1, Int(Double(samples.count) / ratio))
        var out = [Float](repeating: 0, count: count)
        for i in 0..<count {
            let pos = Double(i) * ratio
            let j = min(samples.count - 1, Int(pos))
            let k = min(samples.count - 1, j + 1)
            let frac = Float(pos - Double(j))
            out[i] = samples[j] * (1 - frac) + samples[k] * frac
        }
        return out
    }

    nonisolated static func loadAudio(_ url: URL, sampleRate: Double) -> [Float]? {
        guard let file = try? AVAudioFile(forReading: url) else { return nil }
        let src = file.processingFormat
        let frames = AVAudioFrameCount(file.length)
        guard frames > 0, let buffer = AVAudioPCMBuffer(pcmFormat: src, frameCapacity: frames) else { return nil }
        do { try file.read(into: buffer) } catch { return nil }
        let mono = AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: 1)!
        guard let converter = AVAudioConverter(from: src, to: mono) else { return [] }
        let ratio = src.sampleRate / sampleRate
        let capacity = AVAudioFrameCount(Double(buffer.frameLength) / ratio) + 1024
        guard let out = AVAudioPCMBuffer(pcmFormat: mono, frameCapacity: capacity) else { return [] }
        var consumed = false
        var error: NSError?
        converter.convert(to: out, error: &error) { _, status in
            if consumed { status.pointee = .endOfStream; return nil }
            consumed = true
            status.pointee = .haveData
            return buffer
        }
        if let error { _ = error; return [] }
        let n = Int(out.frameLength)
        return (0..<n).map { out.floatChannelData?[0][$0] ?? 0 }
    }

    /// Loudness of an utterance per video frame, 0 (closed) … 3 (wide), on the same scale as imported audio.
    nonisolated static func levels(from samples: [Float], sampleRate: Double, fps: Int) -> [Int] {
        let bucket = max(1, Int(sampleRate / Double(max(1, fps))))
        var rms: [Float] = []
        var i = 0
        while i < samples.count {
            let end = min(samples.count, i + bucket)
            var sum: Float = 0
            for k in i..<end { sum += samples[k] * samples[k] }
            rms.append((sum / Float(max(1, end - i))).squareRoot())
            i = end
        }
        guard let peak = rms.max(), peak > 0.004 else { return [Int](repeating: 0, count: rms.count) }
        return rms.map { v in
            let r = v / peak
            return r < 0.12 ? 0 : r < 0.34 ? 1 : r < 0.62 ? 2 : 3
        }
    }

    // MARK: 16-bit mono WAV

    nonisolated static func writeWAV(_ url: URL, samples: [Float], sampleRate: Double) -> Bool {
        var data = Data()
        func le32(_ v: Int) { data.append(contentsOf: [UInt8(v & 0xFF), UInt8((v >> 8) & 0xFF), UInt8((v >> 16) & 0xFF), UInt8((v >> 24) & 0xFF)]) }
        func le16(_ v: Int) { data.append(contentsOf: [UInt8(v & 0xFF), UInt8((v >> 8) & 0xFF)]) }
        let rate = Int(sampleRate)
        data.append(contentsOf: Array("RIFF".utf8))
        le32(36 + samples.count * 2)
        data.append(contentsOf: Array("WAVE".utf8))
        data.append(contentsOf: Array("fmt ".utf8))
        le32(16); le16(1); le16(1); le32(rate); le32(rate * 2); le16(2); le16(16)
        data.append(contentsOf: Array("data".utf8))
        le32(samples.count * 2)
        var ints = [Int16](repeating: 0, count: samples.count)
        for (i, s) in samples.enumerated() { ints[i] = Int16(max(-32767, min(32767, s * 32767))) }
        ints.withUnsafeBufferPointer { data.append(Data(buffer: $0)) }
        do { try data.write(to: url, options: .atomic); return true } catch { return false }
    }

    nonisolated static func readWAV(_ url: URL, sampleRate: Double) -> [Float]? {
        guard let data = try? Data(contentsOf: url), data.count > 44 else { return nil }
        let b = [UInt8](data)
        func u32(_ i: Int) -> Int { Int(b[i]) | Int(b[i + 1]) << 8 | Int(b[i + 2]) << 16 | Int(b[i + 3]) << 24 }
        func u16(_ i: Int) -> Int { Int(b[i]) | Int(b[i + 1]) << 8 }
        guard String(bytes: b[0..<4], encoding: .ascii) == "RIFF", String(bytes: b[8..<12], encoding: .ascii) == "WAVE" else { return nil }
        var i = 12
        while i + 8 <= b.count {
            let id = String(bytes: b[i..<i + 4], encoding: .ascii) ?? ""
            let size = u32(i + 4)
            if id == "data" {
                guard u16(20) == 1, u16(22) == 1, u16(34) == 16 else { return nil }
                let src = Double(u32(24))
                let n = min(size, b.count - i - 8) / 2
                var out = [Float](repeating: 0, count: n)
                for k in 0..<n { out[k] = Float(Int16(bitPattern: UInt16(b[i + 8 + k * 2]) | UInt16(b[i + 9 + k * 2]) << 8)) / 32767 }
                return resample(out, from: src, to: sampleRate)
            }
            i += 8 + size + (size % 2)
        }
        return nil
    }

    // MARK: Open export

    /// Appends a line to Documents/animuse-export-log.txt (diagnostics for automated runs).
    nonisolated static func exportNote(_ line: String) {
        let log = ProjectStore.documents.appendingPathComponent("animuse-export-log.txt")
        let prev = (try? String(contentsOf: log, encoding: .utf8)) ?? ""
        try? (prev + "\n" + line).write(to: log, atomically: true, encoding: .utf8)
    }

    /// The whole clip as one HTML file (vector picture, sampled motion, voice), for sharing as a link or a file.
    func exportHTML() {
        let snapshot = project
        let audio = audioURL.flatMap { try? Data(contentsOf: $0) }
        let mime = ["wav": "audio/wav", "m4a": "audio/mp4", "mp3": "audio/mpeg", "aac": "audio/aac"][audioURL?.pathExtension.lowercased() ?? ""] ?? "audio/mp4"
        let fps = project.fps
        let loops = project.loop
        exportMessage = "正在生成网页动画…"
        Self.exportNote("start layers=\(snapshot.layers.count) bones=\(snapshot.bones.count) audio=\(audio?.count ?? 0)")
        exportTask = Task.detached(priority: .userInitiated) { [weak self] in
            let began = Date()
            let html = HTMExport.encode(project: snapshot, audio: audio, audioMime: mime, options: HTMExport.Options(fps: min(30, fps), loops: loops))
            Self.exportNote(String(format: "encoded %d chars in %.1f s", html.count, Date().timeIntervalSince(began)))
            let stamp = Int(Date().timeIntervalSince1970)
            let url = ProjectStore.exportsDirectory.appendingPathComponent("Animuse-\(stamp).html")
            do {
                try html.write(to: url, atomically: true, encoding: .utf8)
                // A fixed-name copy next to the documents, so the file is easy to find outside the app as well.
                try? html.write(to: ProjectStore.documents.appendingPathComponent("animuse-export.html"), atomically: true, encoding: .utf8)
                Self.exportNote("written \(html.count) chars -> \(url.path)")
                DiagLog.note("导出", "网页动画 \(html.count / 1000) KB · \(url.lastPathComponent)")
                await MainActor.run {
                    self?.exportResult = url
                    self?.exportMessage = "已导出网页动画 · \(ByteCountFormatter.string(fromByteCount: Int64(html.count), countStyle: .file))"
                    self?.exportTask = nil
                }
            } catch {
                Self.exportNote("failed: \(error.localizedDescription)")
                DiagLog.error("导出", "网页动画: \(error.localizedDescription)")
                await MainActor.run {
                    self?.exportMessage = error.localizedDescription
                    self?.showToast(error.localizedDescription, error: true)
                    self?.exportTask = nil
                }
            }
        }
    }
}
