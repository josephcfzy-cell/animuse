import Foundation

private enum FilmInstallationError: LocalizedError {
    case recording, busy, documentChanged, audioVerification, saveProject
    case missingVoiceSettings, voiceSettingsChanged, remoteSpeech
    case longLine(Int)

    var errorDescription: String? {
        switch self {
        case .busy: return "正在生成、配音或导出其他内容，请等任务结束后再创建短片。"
        case .recording: return "请先结束录音，再创建短片。"
        case .documentChanged: return "当前工程刚刚有改动。请确认改动后重新创建短片。"
        case .longLine(let shot): return "第 \(shot) 镜旁白超过 \(ShortFilmDirector.narrationLimit) 个字符。请缩短旁白后再试。"
        case .audioVerification: return "短片音轨写入或校验失败。请检查可用空间，或关闭配乐和旁白后重试。"
        case .saveProject: return "新短片保存失败，请检查当前工程的保存状态和可用空间。"
        case .missingVoiceSettings: return "请先在配音设置中保存有效的小米 MiMo API Key 并选择音色，或改用系统旁白。"
        case .voiceSettingsChanged: return "小米配音设置已改变。已停止后续请求，请重新确认后创建。"
        case .remoteSpeech: return "小米配音未完成，未自动重试"
        }
    }
}

/// This short-lived snapshot belongs to one install only. It is deliberately
/// not Codable, nor stored on a project, a storyboard, or the history stack.
private struct FilmInstallContext: Sendable {
    let epoch: UUID
    let revision: Int
    let speech: Task<Void, Never>?
    let speechTicket: UUID
    let remote: (key: String, voice: String)?
}

extension AppModel {
    /// Prepare a **new** document, without borrowing the old project's audio, playhead,
    /// or speech queue. A cancelled or superseded attempt never switches the editor.
    @MainActor
    func installShortFilm(_ draft: ShortFilmDraft, narrate: Bool, score: Bool = false,
                          useMiMo: Bool = false) async throws {
        try Task.checkCancellation()
        guard !filmInstallationInProgress else { throw FilmInstallationError.busy }
        filmInstallationInProgress = true
        defer { filmInstallationInProgress = false }
        // Never infer a cloud opt-in from a saved key or from model-generated text.
        let context = FilmInstallContext(epoch: documentEpoch, revision: revision, speech: speechTask, speechTicket: speechTicket,
                                         remote: narrate && useMiMo ? (miMoAPIKey, miMoVoice) : nil)
        try checkFilmContext(context)
        // Let the existing queue drain, but reject any speech added after the snapshot.
        if let previousSpeech = context.speech {
            await previousSpeech.value
            try checkFilmContext(context)
        }
        guard ShortFilmDirector.shotRange.contains(draft.shots.count) else {
            throw ShortFilmAudio.Failure.invalidTimeline
        }
        // Validate edited narration before the director's defensive text limits.
        if narrate {
            let limit = ShortFilmDirector.narrationLimit
            for (index, shot) in draft.shots.enumerated() {
                let raw = shot.narration
                guard raw.unicodeScalars.prefix(limit * 12 + 1).count <= limit * 12,
                      raw.split(whereSeparator: \.isWhitespace).joined(separator: " ").count <= limit else {
                    throw FilmInstallationError.longLine(index + 1)
                }
            }
        }
        let timeline = try ShortFilmDirector.normalize(draft, requestedSeconds: draft.duration)
        // Reject the removed legacy renderer before starting any speech synthesis.
        var candidate = try ShortFilmDirector.project(from: timeline)
        let rendered: [Float]?
        if narrate {
            let lines = timeline.shots.map { ShortFilmAudio.Line(duration: $0.duration, text: $0.narration) }
            guard lines.contains(where: { !$0.text.isEmpty }) else { throw ShortFilmAudio.Failure.emptyNarration }
            if let remote = context.remote {
                guard !remote.key.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                      MiMoTTS.voices.contains(remote.voice) else { throw FilmInstallationError.missingVoiceSettings }
            }
            let policy: ShortFilmAudio.Policy = context.remote == nil ? .system : .remote
            rendered = try await ShortFilmAudio.track(duration: timeline.duration, lines: lines,
                                                       policy: policy) { text, style in
                try await self.checkFilmContext(context)
                guard let remote = context.remote else {
                    return try await Self.renderSpeech(text, style: style, sampleRate: ShortFilmAudio.sampleRate)
                }
                let samples: [Float]
                do {
                    samples = try await Self.renderMiMoSpeech(text: text, apiKey: remote.key,
                                                             voice: remote.voice, sampleRate: ShortFilmAudio.sampleRate)
                } catch {
                    try await self.checkFilmContext(context)
                    if error is CancellationError { throw CancellationError() }
                    if let safe = error as? MiMoTTS.Failure { throw safe }
                    // The wire adapter normally supplies a localized, typed error.
                    // Never display arbitrary HTTP bodies or transport diagnostics.
                    throw FilmInstallationError.remoteSpeech
                }
                try await self.checkFilmContext(context)
                return samples
            }
        } else {
            rendered = nil
        }

        try checkFilmContext(context)
        var pendingAudio: URL?
        defer {
            if let pendingAudio { try? FileManager.default.removeItem(at: pendingAudio) }
        }
        if score || rendered != nil {
            let output = ProjectStore.audioDirectory.appendingPathComponent("film-\(UUID().uuidString).wav")
            pendingAudio = output
            let levels = try await Self.writeFilmAudio(rendered, score: score, timeline: timeline,
                                                        to: output, fps: candidate.frameRate)
            try checkFilmContext(context)
            let narrationName = context.remote == nil ? "短片旁白" : "小米 MiMo 旁白"
            var name = score ? (narrate ? narrationName + "与配乐" : "短片配乐与环境声") : narrationName
            if score, let style = timeline.scoreStyle, style != "auto" {
                name += " · " + ShortFilmDirector.label(for: style)
            }
            candidate.audio = AudioTrack(fileName: output.lastPathComponent, displayName: name,
                                         duration: timeline.duration)
            if let levels { Self.applyFilmMouth(levels, timeline: timeline, to: &candidate) }
        }

        // No suspension point between the last guard and the one document commit.
        try checkFilmContext(context)
        guard createDocument(candidate) else { throw FilmInstallationError.saveProject }
        pendingAudio = nil
        play()
    }

    /// Replace only voiced intervals. Append keys directly: Track.setKey's
    /// half-frame merge tolerance could otherwise change a neighbouring silent take.
    private static func applyFilmMouth(_ levels: [Int], timeline: ShortFilmDraft, to film: inout Project) {
        guard let index = film.layers.firstIndex(where: { $0.kind == .switchLayer && $0.tags.contains("mouth") }),
              film.layers[index].childIDs.count >= 2, film.fps > 0 else { return }
        let original = film.layers[index].anim.switchIndex
        var keys = original.keys
        let last = film.layers[index].childIDs.count - 1, fps = film.frameRate
        var frame = 0
        for shot in timeline.shots {
            let first = frame
            frame += Int((shot.duration * fps).rounded())
            guard !shot.narration.isEmpty, frame <= levels.count else { continue }
            let start = film.frameClock.seconds(first), end = film.frameClock.seconds(frame)
            keys.removeAll { $0.time >= start && $0.time < end }
            var prior = -1
            for i in first..<frame {
                let shape = min(last, max(0, levels[i]))
                if shape != prior {
                    keys.append(Keyframe(time: film.frameClock.seconds(i), value: Double(shape), easing: .linear))
                    prior = shape
                }
            }
            if !keys.contains(where: { $0.time == end }) {
                keys.append(Keyframe(time: end, value: original.value(at: end), easing: .linear))
            }
        }
        film.layers[index].anim.switchIndex.keys = keys.sorted { $0.time < $1.time }
    }

    private func checkFilmContext(_ context: FilmInstallContext) throws {
        try Task.checkCancellation()
        guard documentEpoch == context.epoch else { throw CancellationError() }
        guard exportTask == nil, !chatBusy, !isPlanning, speechTicket == context.speechTicket,
              speechTask == nil || speechTask == context.speech else {
            throw FilmInstallationError.busy
        }
        guard revision == context.revision else { throw FilmInstallationError.documentChanged }
        guard !isRecording, recorder == nil else { throw FilmInstallationError.recording }
        if let remote = context.remote {
            guard miMoAPIKey == remote.key, miMoVoice == remote.voice else {
                throw FilmInstallationError.voiceSettingsChanged
            }
        }
    }

    /// Offline scoring, file I/O and dry voice analysis stay off the UI actor.
    /// A score is one stereo file in the existing audio slot, so preview, MP4
    /// export and transferable project packs all use the same final mix.
    private nonisolated static func writeFilmAudio(_ voice: [Float]?, score: Bool,
                                                    timeline: ShortFilmDraft, to output: URL,
                                                    fps: Double) async throws -> [Int]? {
        try Task.checkCancellation()
        let rate = ShortFilmAudio.sampleRate
        let channels = score ? 2 : 1
        let samples = score ? try ShortFilmScore.render(timeline: timeline, narration: voice) : (voice ?? [])
        let frames = Int((timeline.duration * rate).rounded())
        guard samples.count == frames * channels else { throw ShortFilmAudio.Failure.invalidTimeline }
        try Task.checkCancellation()
        do { try VoiceSamples.writeWAV(output, samples: samples, sampleRate: rate, channels: channels) }
        catch { throw FilmInstallationError.audioVerification }
        try Task.checkCancellation()
        guard let saved = ProjectStore.audioURL(fileName: output.lastPathComponent),
              let decoded = VoiceSamples.readWAV(saved, sampleRate: rate, channels: channels),
              decoded.count == samples.count, decoded.contains(where: { $0 != 0 }) else {
            throw FilmInstallationError.audioVerification
        }
        // Never infer dialogue from the full mix: music must not open mouths,
        // even in a shot that has a line followed by several seconds of silence.
        guard let voice else { return nil }
        guard var envelope = AudioEnvelope(sampleCount: voice.count, sampleRate: rate, fps: fps) else {
            throw ShortFilmAudio.Failure.invalidTimeline
        }
        for (i, sample) in voice.enumerated() {
            if i.isMultiple(of: 8192) { try Task.checkCancellation() }
            let v = Double(sample)
            envelope.add(power: v * v, at: i)
        }
        return AudioEnvelope.levels(envelope.rms(smoothing: true))
    }
}
