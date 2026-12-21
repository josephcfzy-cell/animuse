import AVFoundation

/// «Say something»: the system voice becomes the clip's voice track, and its loudness drives the mouth.
extension AppModel {

    func speak(_ text: String, at start: Double, style: String = "") async {
        let words = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !words.isEmpty, start.isFinite, !Task.isCancelled else { return }
        let epoch = documentEpoch, requestID = audioRequestID
        let existing = project.audio, clock = project.frameClock, at = max(0, start)
        // Never rewrite a file that another document, a saved revision or undo can still reference.
        let url = ProjectStore.audioDirectory.appendingPathComponent("voice-\(UUID().uuidString).wav")
        var committed = false
        defer { if !committed { try? FileManager.default.removeItem(at: url) } }
        do {
            let (duration, levels) = try await Self.prepareSpeech(words, style: style, at: at,
                                                                 fps: clock.rate, existing: existing, output: url)
            guard !Task.isCancelled, epoch == documentEpoch, requestID == audioRequestID,
                  project.audio == existing, project.frameClock == clock else { return }
            audioRequestID = UUID()
            mutate(label: "让角色说话") { p in
                p.audio = AudioTrack(fileName: url.lastPathComponent, displayName: "voice", duration: duration)
                p.duration = max(p.duration, duration + 0.3)
                LipSync.apply(levels: levels, clock: clock, to: &p, offset: at, overlay: existing != nil)
            }
            committed = true
            DiagLog.note("语音", "语音合成完成 · \(String(format: "%.1f", duration)) s")
            waveform = nil
            if isPlaying { attachAudioPlayer() }
            scrub(to: max(0, at - 0.2))
            play()
        } catch is CancellationError {
            return
        } catch {
            guard !Task.isCancelled, epoch == documentEpoch, requestID == audioRequestID else { return }
            DiagLog.error("语音", "语音合成失败，已保留原音轨")
            showToast("配音失败：\(error.localizedDescription)。原音轨未修改。", error: true)
        }
    }

    private nonisolated static func prepareSpeech(_ words: String, style: String, at start: Double, fps: Double,
                                                   existing: AudioTrack?, output: URL) async throws -> (Double, [Int]) {
        let rate = 22050.0
        let speech = try await renderSpeech(words, style: style, sampleRate: rate)
        try Task.checkCancellation()
        guard speech.count > Int(rate * 0.15),
              var envelope = AudioEnvelope(sampleCount: speech.count, sampleRate: rate, fps: fps) else {
            throw LipSyncError.synthesisUnavailable
        }
        var track: [Float] = []
        if let existing {
            guard let source = ProjectStore.audioURL(fileName: existing.fileName) else { throw LipSyncError.cannotOpen }
            if source.pathExtension.lowercased() == "wav",
               let samples = VoiceSamples.readWAV(source, sampleRate: rate) {
                track = samples
            } else {
                track = try loadAudio(source, sampleRate: rate)
            }
        }
        try Task.checkCancellation()
        guard VoiceSamples.mix(speech, into: &track, at: start, rate: rate) else { throw LipSyncError.mixTooLarge }
        for (i, sample) in speech.enumerated() {
            let value = Double(sample)
            envelope.add(power: value * value, at: i)
        }
        try Task.checkCancellation()
        try VoiceSamples.writeWAV(output, samples: track, sampleRate: rate)
        return (Double(track.count) / rate, AudioEnvelope.levels(envelope.rms(smoothing: false)))
    }

    /// Loads the bundled example so "导入示例 SVG" has something to show.
    func importSampleSVG() {
        guard let url = Bundle.main.url(forResource: "Sample-animated", withExtension: "svg"), let svg = try? String(contentsOf: url, encoding: .utf8) else {
            showToast("示例文件不在包里", error: true)
            return
        }
        // The example is a whole scene: it gets an empty stage of its own.
        if !project.bones.isEmpty || project.layers.contains(where: { $0.isRenderable }) {
            guard newDocument("blank") else { return }
        }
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

    /// Restrict automatic casting to regular Apple system voices. Do not
    /// request Personal Voice access or pass local dialogue to an extension.
    private nonisolated static func filmVoice(_ voice:AVSpeechSynthesisVoice) -> FilmVoiceCasting.Voice? {
        guard voice.identifier.hasPrefix("com.apple."),
              !voice.voiceTraits.contains(.isPersonalVoice), !voice.voiceTraits.contains(.isNoveltyVoice),
              let language = FilmVoiceCasting.Language(locale:voice.language) else { return nil }
        return .init(id:voice.identifier,name:voice.name,language:language,quality:voice.quality.rawValue)
    }

    nonisolated static func availableFilmVoices() -> [FilmVoiceCasting.Voice] {
        AVSpeechSynthesisVoice.speechVoices().compactMap { voice in
            guard let candidate = filmVoice(voice), let resolved = AVSpeechSynthesisVoice(identifier:candidate.id),
                  filmVoice(resolved) == candidate else { return nil }
            return candidate
        }
    }

    /// Renders speech to mono float samples with the system voice. An empty buffer ends the stream;
    /// a synthesizer that never reports the end is cut off after 25 s instead of hanging.
    nonisolated static func renderSpeech(_ text: String, style: String, sampleRate: Double,
                                         timing: FilmSpeechTiming.Capture? = nil) async throws -> [Float] {
        let synthesizer = AVSpeechSynthesizer()
        let s = style.lowercased()
        let take = FilmVoiceCasting.current.get()
        let utterance = AVSpeechUtterance(string: text)
        if let take {
            guard let voice = AVSpeechSynthesisVoice(identifier:take.voice.id), filmVoice(voice) == take.voice else {
                throw LipSyncError.synthesisUnavailable
            }
            utterance.voice = voice
        } else {
            let lang = (s.contains("english") || s.contains("英文")) ? "en-US" : (Visemes.isCJK(text) ? "zh-CN" : "en-US")
            guard let voice = AVSpeechSynthesisVoice(language:lang) ?? AVSpeechSynthesisVoice(language:"en-US")
                ?? AVSpeechSynthesisVoice(language:Locale.current.identifier) else { throw LipSyncError.synthesisUnavailable }
            utterance.voice = voice
        }
        let base = AVSpeechUtteranceDefaultSpeechRate
        // Preserve the normal fast-fit retry; only the first pass varies its
        // tempo with the direction. Never compress/crop a completed waveform.
        let pace = take?.pace ?? 1
        utterance.rate = s.contains("slow") || s.contains("慢") ? base * 0.62 :
            s.contains("fast") || s.contains("快") ? base * 1.3 : base * 0.96 * pace
        let pitch: Float = (s.contains("high") ? 1.35 : s.contains("low") ? 0.72 : 1.0) * (s.contains("shout") ? 1.1 : 1.0)
        utterance.pitchMultiplier = pitch * (take?.pitch ?? 1)
        utterance.volume = take?.volume ?? (s.contains("soft") ? 0.5 : 0.9)
        utterance.preUtteranceDelay = 0.05
        let operation = VoiceOperation<[Float]>()
        let samples = SpeechBuffer()
        return try await operation.run(timeout: 25, timeoutError: LipSyncError.synthesisTimedOut) { resolve in
            let receive: AVSpeechSynthesizer.BufferCallback = { buffer in
                guard let pcm = buffer as? AVAudioPCMBuffer else {
                    resolve(.failure(LipSyncError.synthesisUnavailable))
                    return
                }
                if pcm.frameLength <= 1 {
                    resolve(.success(samples.take()))
                    return
                }
                let chunk = Self.resample(pcm, to: sampleRate)
                timing?.pcm(frames:Int(pcm.frameLength),channels:Int(pcm.format.channelCount),
                            bytesPerFrame:Int(pcm.format.streamDescription.pointee.mBytesPerFrame),
                            rate:pcm.format.sampleRate,converted:chunk.count)
                if chunk.isEmpty { resolve(.failure(LipSyncError.synthesisUnavailable)) }
                else if !samples.append(chunk) { resolve(.failure(LipSyncError.mixTooLarge)) }
            }
            if let timing {
                synthesizer.write(utterance,toBufferCallback:receive,toMarkerCallback:{ markers in
                    for marker in markers {
                        switch marker.mark {
                        case .phoneme: timing.add(.sound(marker.phoneme),atByte:marker.byteSampleOffset)
                        case .word: timing.add(.word(marker.textRange),atByte:marker.byteSampleOffset)
                        default: continue
                        }
                    }
                })
            } else {
                synthesizer.write(utterance,toBufferCallback:receive)
            }
            // Retain the synthesizer until a terminal callback; a timeout must not commit a partial line.
            return { _ = synthesizer.stopSpeaking(at: .immediate) }
        }
    }

    private nonisolated static func resample(_ buffer: AVAudioPCMBuffer, to rate: Double) -> [Float] {
        let n = Int(buffer.frameLength), stride = buffer.stride
        let samples: [Float]
        if let channel = buffer.floatChannelData?[0] {
            samples = (0..<n).map { channel[$0 * stride] }
        } else if let channel = buffer.int16ChannelData?[0] {
            samples = (0..<n).map { Float(channel[$0 * stride]) / 32768 }
        } else { return [] }
        return VoiceSamples.resample(samples, from: buffer.format.sampleRate, to: rate)
    }

    /// Stream decoded input instead of allocating an AVAudioPCMBuffer for the entire
    /// source file. The converter handles stereo downmix and non-native sample rates.
    private nonisolated static func loadAudio(_ url: URL, sampleRate: Double) throws -> [Float] {
        let file = try AVAudioFile(forReading: url)
        let format = file.processingFormat
        guard file.length > 0, format.sampleRate.isFinite, format.sampleRate > 0,
              let mono = AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: 1),
              let converter = AVAudioConverter(from: format, to: mono),
              let input = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 8192),
              let output = AVAudioPCMBuffer(pcmFormat: mono, frameCapacity: 8192) else {
            throw LipSyncError.cannotOpen
        }
        guard Double(file.length) * sampleRate / format.sampleRate <= Double(VoiceSamples.maximumCount) else {
            throw LipSyncError.mixTooLarge
        }
        var samples: [Float] = []
        while true {
            try Task.checkCancellation()
            output.frameLength = 0
            var conversionError: NSError?
            var readError: Error?
            let result = converter.convert(to: output, error: &conversionError) { requested, status in
                do {
                    try file.read(into: input, frameCount: min(requested, input.frameCapacity))
                    if input.frameLength > 0 {
                        status.pointee = .haveData
                        return input
                    }
                } catch { readError = error }
                status.pointee = .endOfStream
                return nil
            }
            if let readError { throw readError }
            if let conversionError { throw conversionError }
            guard result != .error, let channel = output.floatChannelData?[0] else { throw LipSyncError.cannotOpen }
            let n = Int(output.frameLength)
            guard n <= VoiceSamples.maximumCount - samples.count else { throw LipSyncError.mixTooLarge }
            samples.append(contentsOf: UnsafeBufferPointer(start: channel, count: n))
            if result == .endOfStream { break }
            guard n > 0 else { throw LipSyncError.noAudio }
        }
        guard !samples.isEmpty else { throw LipSyncError.noAudio }
        return samples
    }

    // MARK: Open export

    /// Appends a line to Documents/animuse-export-log.txt (diagnostics for automated runs).
    nonisolated static func exportNote(_ line: String) {
        let log = ProjectStore.documents.appendingPathComponent("animuse-export-log.txt")
        let prev = (try? String(contentsOf: log, encoding: .utf8)) ?? ""
        try? (prev + "\n" + line).write(to: log, atomically: true, encoding: .utf8)
    }

    /// The whole clip as one HTML file (vector picture, sampled motion, voice), for sharing as a link or a file.
    func exportHTML(includeAudio: Bool = true, fps: Int? = nil, everySourceFrame: Bool = false) {
        guard exportTask == nil else { return }
        let snapshot = project
        do {
            if everySourceFrame { _ = try HTMExport.exactFrameCount(for:snapshot) }
            else { try HTMExport.checkMatteOutput(for:snapshot) }
        } catch {
            exportMessage = error.localizedDescription; showToast(error.localizedDescription,error:true); return
        }
        let options = HTMExport.Options(fps: fps ?? (snapshot.isIntegerFrameRate ? min(30, snapshot.fps) : snapshot.fps),
                                        loops: snapshot.loop, everySourceFrame:everySourceFrame)
        let epoch = UUID(), document = documentEpoch
        exportEpoch = epoch
        exportProgress = 0
        exportResult = nil
        exportMessage = "正在生成网页动画…"
        let output = ProjectStore.exportsDirectory.appendingPathComponent("Animuse-\(epoch.uuidString).html")
        let staging = ProjectStore.documents.appendingPathComponent(".animuse-export-\(epoch.uuidString).html")
        exportTask = Task { @MainActor [weak self] in
            var published = false
            defer {
                try? FileManager.default.removeItem(at: staging)
                if !published { try? FileManager.default.removeItem(at: output) }
                if let self, self.exportEpoch == epoch {
                    self.exportTask = nil
                    self.exportProgress = nil
                }
            }
            do {
                let size = try await Self.writeHTML(snapshot: snapshot, includeAudio: includeAudio,
                                                    options: options, output: output, staging: staging)
                guard let self, self.exportEpoch == epoch, self.documentEpoch == document,
                      !Task.isCancelled else { return }
                // Keep the fixed-name preview used by CI, but publish only the winning request.
                let preview = ProjectStore.documents.appendingPathComponent("animuse-export.html")
                let fm = FileManager.default
                if fm.fileExists(atPath: preview.path) {
                    _ = try? fm.replaceItemAt(preview, withItemAt: staging)
                } else {
                    try? fm.moveItem(at: staging, to: preview)
                }
                published = true
                self.exportResult = output
                let display = ByteCountFormatter.string(fromByteCount: Int64(size), countStyle: .file)
                self.exportMessage = "已导出网页动画 · \(display)"
                DiagLog.note("导出", "网页动画 \(display) · \(output.lastPathComponent)")
            } catch {
                guard let self, self.exportEpoch == epoch, self.documentEpoch == document,
                      !Task.isCancelled else { return }
                self.exportMessage = error.localizedDescription
                self.showToast(error.localizedDescription, error: true)
                DiagLog.error("导出", "网页动画: \(error.localizedDescription)")
            }
        }
    }

    private nonisolated static func writeHTML(snapshot: Project, includeAudio: Bool, options: HTMExport.Options,
                                               output: URL, staging: URL) async throws -> Int {
        try Task.checkCancellation()
        var audio: Data?
        var mime = "audio/mp4"
        if includeAudio, let track = snapshot.audio {
            guard let source = ProjectStore.audioURL(fileName: track.fileName) else { throw LipSyncError.cannotOpen }
            let data = try Data(contentsOf: source, options: .mappedIfSafe)
            guard !data.isEmpty else { throw LipSyncError.noAudio }
            audio = data
            let types = ["wav": "audio/wav", "m4a": "audio/mp4", "mp3": "audio/mpeg",
                         "aac": "audio/aac", "aiff": "audio/aiff", "aif": "audio/aiff",
                         "flac": "audio/flac", "caf": "audio/x-caf"]
            mime = types[source.pathExtension.lowercased()] ?? "audio/mp4"
        }
        try Task.checkCancellation()
        exportNote("start layers=\(snapshot.layers.count) bones=\(snapshot.bones.count) audio=\(audio?.count ?? 0)")
        let html = HTMExport.encode(project: snapshot, audio: audio, audioMime: mime, options: options)
        try Task.checkCancellation()
        guard !html.isEmpty else {
            if options.everySourceFrame { throw HTMExport.ExactProblem.size }
            throw CocoaError(.fileWriteUnknown)
        }
        if options.everySourceFrame && html.utf8.count > 96 * 1_024 * 1_024 { throw HTMExport.ExactProblem.size }
        try html.write(to: output, atomically: true, encoding: .utf8)
        try Task.checkCancellation()
        try? FileManager.default.copyItem(at: output, to: staging)
        try Task.checkCancellation()
        let size = html.utf8.count
        exportNote("written \(size) bytes")
        return size
    }
}

private final class SpeechBuffer: @unchecked Sendable {
    private var samples: [Float] = []
    private let lock = NSLock()

    func append(_ chunk: [Float]) -> Bool {
        lock.lock(); defer { lock.unlock() }
        guard chunk.count <= VoiceSamples.maximumCount - samples.count else { return false }
        samples.append(contentsOf: chunk)
        return true
    }

    func take() -> [Float] {
        lock.lock(); defer { lock.unlock() }
        defer { samples = [] }
        return samples
    }
}
