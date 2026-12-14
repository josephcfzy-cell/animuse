import Foundation

// Run at repository root (Bash):
// bash FilmAudioTests/run-film-audio-tests.sh
//
// Compile the real director, workflow and audio math. The app host, speech renderer
// and file location are local doubles. No Apple SDK, voice download or network.

enum ProjectStore {
    static let audioDirectory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    static func audioURL(fileName: String) -> URL? {
        let url = audioDirectory.appendingPathComponent(fileName)
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }
}

@MainActor
final class AppModel {
    var documentEpoch = UUID()
    var revision = 0
    var exportTask: Task<Void, Never>?
    var speechTask: Task<Void, Never>?
    var speechTicket = UUID()
    var chatBusy = false
    var isPlanning = false
    var recorder: Bool?
    var isRecording = false
    var miMoAPIKey = ""
    var miMoVoice = "冰糖"
    var filmInstallationInProgress = false
    var allowSave = true
    var installed: [Project] = []
    var plays = 0
    static var synthesize: @MainActor (String, String) throws -> [Float] = { _, _ in
        preconditionFailure("Unexpected voice request")
    }

    nonisolated static func renderSpeech(_ text: String, style: String, sampleRate: Double) async throws -> [Float] {
        precondition(sampleRate == ShortFilmAudio.sampleRate)
        return try await MainActor.run { try synthesize(text, style) }
    }

    func createDocument(_ candidate: Project) -> Bool {
        if let audio = candidate.audio {
            precondition(ProjectStore.audioURL(fileName: audio.fileName) != nil)
        }
        guard allowSave else { return false }
        installed.append(candidate)
        documentEpoch = UUID()
        return true
    }

    func play() { plays += 1 }
}

@main
struct FilmAudioRegression {
    typealias Audio = ShortFilmAudio

    static func checkTiming() async throws {
        let rate = Int(Audio.sampleRate)
        let lines: [Audio.Line] = [
            .init(duration: 1, text: "first"),
            .init(duration: 1, text: "  "),
            .init(duration: 1, text: "last")
        ]
        let pcm = try await Audio.track(duration: 3, lines: lines) { text, style in
            if text == "first" {
                // Every sample must survive the fast retry, including the last one.
                return [Float](repeating: 0.5, count: style == "fast" ? rate : rate + 1)
            }
            precondition(text == "last" && style.isEmpty)
            return [-0.25, -0.75]
        }
        precondition(pcm.count == 3 * rate)
        precondition(pcm.prefix(rate).allSatisfy { $0 == 0.5 })
        precondition(pcm[rate..<(2 * rate)].allSatisfy { $0 == 0 })
        precondition(pcm.suffix(rate).filter { $0 != 0 } == [-0.25, -0.75])
        let long = try await Audio.track(duration: 30, lines: [
            .init(duration: 10.0 / 3, text: "one"), .init(duration: 20.0 / 3, text: ""),
            .init(duration: 20, text: "two")
        ]) { _, _ in [0.7] }
        precondition(long.count == 30 * rate && long.filter { $0 != 0 }.count == 2)
        for bad in [31.0, .infinity, .nan, -1, 0, 2.99] {
            do {
                _ = try await Audio.track(duration: bad, lines: lines) { _, _ in preconditionFailure() }
                preconditionFailure("Accepted an invalid timeline")
            } catch Audio.Failure.invalidTimeline {}
        }
        do {
            _ = try await Audio.track(duration: 3, lines: lines) { _, _ in
                [Float](repeating: 0.5, count: rate + 1)
            }
            preconditionFailure("An overlong line must not be cropped")
        } catch Audio.Failure.tooLong(1, 1) {}
        do {
            _ = try await Audio.track(duration: 3, lines: [.init(duration: 3, text: " ")]) { _, _ in preconditionFailure() }
            preconditionFailure("All-empty narration must not write a silent file")
        } catch Audio.Failure.emptyNarration {}
        for bad in [[Float](), [0], [.nan], [.infinity], [0.9, .nan]] {
            do {
                _ = try await Audio.track(duration: 3, lines: lines) { _, _ in bad }
                preconditionFailure("Invalid speech samples")
            } catch Audio.Failure.unusableVoice(1) {}
        }
        do {
            _ = try await Audio.track(duration: 3, lines: lines) { _, _ in throw CancellationError() }
            preconditionFailure("Cancelled synthesis must not retry")
        } catch is CancellationError {}
    }

    @MainActor static func main() async throws {
        try await checkTiming()
        let fm = FileManager.default, root = ProjectStore.audioDirectory
        try fm.createDirectory(at: root, withIntermediateDirectories: false)
        defer { try? fm.removeItem(at: root) }
        func files() -> [String] { try! fm.contentsOfDirectory(atPath: root.path) }

        let model = AppModel()
        var draft = ShortFilmDirector.offline(brief: "小机器人找回了星星。", seconds: 12)
        for i in draft.shots.indices { draft.shots[i].narration = i == 0 ? "" : "星星" }
        for kind in 0..<3 {
            model.isPlanning = kind == 0
            model.chatBusy = kind == 1
            model.exportTask = kind == 2 ? Task {} : nil
            do {
                try await model.installShortFilm(draft, narrate: true)
                preconditionFailure("An existing job should block installation")
            } catch { precondition(error.localizedDescription.contains("任务")) }
        }
        model.exportTask = nil
        model.speechTask = Task { @MainActor in model.revision += 1 }
        do {
            try await model.installShortFilm(draft, narrate: false)
            preconditionFailure("Did not preserve pending edits from earlier speech")
        } catch { precondition(error.localizedDescription.contains("改动")) }
        precondition(model.installed.isEmpty)
        try await model.installShortFilm(draft, narrate: false)
        precondition(model.installed.count == 1 && model.installed[0].audio == nil && files().isEmpty)
        var long = draft
        long.shots[0].narration = String(repeating: "长", count: 49)
        do {
            try await model.installShortFilm(long, narrate: true)
            preconditionFailure("Narration must not be silently shortened before synthesis")
        } catch { precondition(error.localizedDescription.contains("48")) }

        AppModel.synthesize = { _, _ in model.exportTask = Task {}; return [0.4] }
        do {
            try await model.installShortFilm(draft, narrate: true)
            preconditionFailure("Interrupted a new export")
        } catch { precondition(error.localizedDescription.contains("任务")) }
        precondition(model.exportTask != nil && model.installed.count == 1 && files().isEmpty)
        model.exportTask = nil
        AppModel.synthesize = { _, _ in model.speechTask = Task {}; return [0.4] }
        do {
            try await model.installShortFilm(draft, narrate: true)
            preconditionFailure("Cancelled newly queued speech")
        } catch { precondition(error.localizedDescription.contains("任务")) }
        precondition(model.installed.count == 1 && files().isEmpty)
        AppModel.synthesize = { _, _ in model.documentEpoch = UUID(); return [0.4] }
        do {
            try await model.installShortFilm(draft, narrate: true)
            preconditionFailure("Stale generation created a document")
        } catch is CancellationError {}
        let cancelled = Task { @MainActor in
            withUnsafeCurrentTask { $0?.cancel() }
            try await model.installShortFilm(draft, narrate: true)
        }
        do { try await cancelled.value; preconditionFailure("Cancelled task was installed") }
        catch is CancellationError {}
        precondition(model.installed.count == 1 && files().isEmpty)

        AppModel.synthesize = { _, _ in [Float](repeating: 0.4, count: Int(Audio.sampleRate / 5)) }
        model.allowSave = false
        do {
            try await model.installShortFilm(draft, narrate: true)
            preconditionFailure("Save failure not surfaced")
        } catch { precondition(error.localizedDescription.contains("保存")) }
        precondition(model.installed.count == 1 && files().isEmpty)
        model.allowSave = true
        for _ in 0..<2 { try await model.installShortFilm(draft, narrate: true) }
        precondition(model.installed.count == 3 && files().count == 2 && model.plays == 3)
        let a = model.installed[1].audio!, b = model.installed[2].audio!
        precondition(a.fileName != b.fileName && a.duration == 12 && b.duration == 12)
        let mouth = model.installed[1].layers.first { $0.kind == .switchLayer && $0.tags.contains("mouth") }!.anim.switchIndex
        let original = model.installed[0].layers.first { $0.kind == .switchLayer && $0.tags.contains("mouth") }!.anim.switchIndex
        let boundary = draft.shots[0].duration
        let silent = original.keys.filter { $0.time < boundary }
        precondition(silent.contains { $0.value == 3 })
        let retained = mouth.keys.filter { $0.time < boundary }
        precondition(silent.map(\.time) == retained.map(\.time) && silent.map(\.value) == retained.map(\.value))
        precondition(mouth.value(at: boundary + 0.15) > 0 && mouth.value(at: boundary + 0.8) == 0)
        let wav = VoiceSamples.readWAV(root.appendingPathComponent(a.fileName), sampleRate: Audio.sampleRate)!
        precondition(wav.count == 12 * Int(Audio.sampleRate) && wav.filter { $0 != 0 }.count == 2 * Int(Audio.sampleRate / 5))
        try await checkScore(in: root)
        try await checkScoreStyles(in: root)
        try await checkMiMo(in: root)
        print("Film audio OK: 30s limit, retry, silence, invalid PCM, cancellation, stale edit session, save rollback, two unique WAV files.")
    }

    @MainActor static func checkScore(in root: URL) async throws {
        let rate = Int(Audio.sampleRate)
        precondition(rate == 48_000 && rate % 24 == 0 && rate % 30 == 0)
        let model = AppModel()
        var film = ShortFilmDirector.offline(brief: "雨夜，机器人帮小星星回家。", seconds: 12)
        film.format = "cinema"
        film.shots[0].duration = 85.0 / 24
        film.shots[1].duration = 98.0 / 24
        film.shots[2].duration = 105.0 / 24
        film.shots[0].narration = ""
        film.shots[1].narration = "试音"
        film.shots[2].narration = ""
        film = try ShortFilmDirector.normalize(film, requestedSeconds: film.duration)

        for corrupt in [Double.nan, .infinity, -1, 0, 1.0, 31.0] {
            var bad = film
            bad.shots[0].duration = corrupt
            do {
                _ = try ShortFilmScore.render(timeline: bad, narration: nil)
                preconditionFailure("Accepted an invalid score timeline")
            } catch Audio.Failure.invalidTimeline {}
        }
        do {
            _ = try ShortFilmScore.render(timeline: film, narration: [0.5])
            preconditionFailure("Accepted the wrong mono stem length")
        } catch Audio.Failure.invalidTimeline {}
        var invalid = [Float](repeating: 0, count: 12 * rate)
        invalid[5900] = .nan
        do {
            _ = try ShortFilmScore.render(timeline: film, narration: invalid)
            preconditionFailure("Accepted non-finite dialogue")
        } catch Audio.Failure.invalidTimeline {}
        let cancelled = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            return try ShortFilmScore.render(timeline: film, narration: nil)
        }
        do { _ = try await cancelled.value; preconditionFailure("Cancelled score") }
        catch is CancellationError {}

        let fm = FileManager.default
        func count() -> Int { try! fm.contentsOfDirectory(atPath: root.path).count }
        let before = count()
        AppModel.synthesize = { _, _ in preconditionFailure("Score alone must not request speech") }
        try await model.installShortFilm(film, narrate: false)
        try await model.installShortFilm(film, narrate: false, score: true)
        precondition(model.installed.count == 2 && model.plays == 2 && count() == before + 1)
        let scored = model.installed[1]
        func mouth(_ project: Project) -> Track {
            project.layers.first { $0.kind == .switchLayer && $0.tags.contains("mouth") }!.anim.switchIndex
        }
        precondition(scored.fps == 24 && scored.duration == 12)
        precondition(mouth(scored).keys.map(\.value) == mouth(model.installed[0]).keys.map(\.value))
        precondition(mouth(scored).keys.map(\.time) == mouth(model.installed[0]).keys.map(\.time))
        let scoreURL = root.appendingPathComponent(scored.audio!.fileName)
        let pcm = VoiceSamples.readWAV(scoreURL, sampleRate: Audio.sampleRate, channels: 2)!
        precondition(pcm.count == 12 * rate * 2)
        precondition(pcm[0] == 0 && pcm[1] == 0 && pcm.suffix(2).allSatisfy { $0 == 0 })
        precondition(pcm.allSatisfy { $0.isFinite && abs($0) < 0.90 })
        precondition(VoiceSamples.readWAV(scoreURL, sampleRate: Audio.sampleRate) == nil)
        precondition(VoiceSamples.readWAV(scoreURL, sampleRate: Audio.sampleRate, channels: 0) == nil)
        do {
            try VoiceSamples.writeWAV(scoreURL, samples: [0.5], sampleRate: Audio.sampleRate, channels: 2)
            preconditionFailure("Accepted incomplete stereo frame")
        } catch {}
        let raw = try Data(contentsOf: scoreURL)
        precondition(raw.count == 44 + 2 * pcm.count)
        let pack = root.appendingPathComponent("stereo.pack")
        try ProjectPack.save(scored, audioURL: scoreURL, to: pack)
        let (doc, audio, name) = try ProjectPack.load(Data(contentsOf: pack))
        precondition(doc == scored && name == scored.audio!.fileName && audio == raw)
        try fm.removeItem(at: pack)

        // Every file is independently rendered. Compare the actual PCM before
        // speech, verify ducking during the line and full recovery afterward.
        AppModel.synthesize = { _, _ in [Float](repeating: 0.4, count: rate / 2) }
        try await model.installShortFilm(film, narrate: true)
        try await model.installShortFilm(film, narrate: true, score: true)
        let dialogue = model.installed[2], mixed = model.installed[3]
        precondition(mouth(dialogue).keys.map(\.value) == mouth(mixed).keys.map(\.value))
        precondition(mouth(dialogue).keys.map(\.time) == mouth(mixed).keys.map(\.time))
        precondition(mouth(mixed).value(at: film.shots[0].duration + 0.2) > 0)
        precondition(mouth(mixed).value(at: film.shots[0].duration + 1.2) == 0)
        let mixedURL = root.appendingPathComponent(mixed.audio!.fileName)
        let wet = VoiceSamples.readWAV(mixedURL, sampleRate: Audio.sampleRate, channels: 2)!
        precondition(wet.count == pcm.count && wet.allSatisfy { abs($0) <= 0.891 })
        precondition(wet.prefix(rate * 2).elementsEqual(pcm.prefix(rate * 2)))
        precondition(wet.suffix(rate * 2).elementsEqual(pcm.suffix(rate * 2)))
        let first = 85 * (rate / 24) + rate / 5
        // Mid-side difference removes the dead-centre voice, isolating the bed.
        func sidePower(_ samples: [Float]) -> Double {
            var power = 0.0
            for i in first..<(first + rate / 5) {
                let difference = Double(samples[i * 2] - samples[i * 2 + 1])
                power += difference * difference
            }
            return power
        }
        let dryPower = sidePower(pcm)
        precondition(dryPower > 0.002)
        let attenuation = (sidePower(wet) / dryPower).squareRoot()
        precondition((0.239...0.251).contains(attenuation))
        let preFailure = count()
        model.allowSave = false
        do {
            try await model.installShortFilm(film, narrate: false, score: true)
            preconditionFailure("Score file survived a failed save")
        } catch { precondition(error.localizedDescription.contains("保存")) }
        precondition(count() == preFailure && model.installed.count == 4)
        print("Score OK: stereo 48 kHz, timed 24 fps cues, voice-only mouth, duck/release, pack round-trip, rollback.")
    }

}
