import Foundation

/// Real install workflow and adapter, fake provider. Failing closed makes any
/// unexpected network-shaped request on an offline path an immediate test failure.
enum MiMoTTS {
    static let voices = ["冰糖", "苏打", "Mia"]
    enum Failure: LocalizedError {
        case denied
        var errorDescription: String? { "模拟鉴权失败" }
    }
    @MainActor static var reply: (String, String, String) async throws -> [Float] = { _, _, _ in
        preconditionFailure("Unexpected MiMo request")
    }
    @MainActor static func synthesize(text: String, apiKey: String, voice: String,
                                      sampleRate: Double) async throws -> [Float] {
        precondition(sampleRate == 48_000)
        return try await reply(text, apiKey, voice)
    }
}

extension FilmAudioRegression {
    @MainActor static func checkMiMo(in root: URL) async throws {
        let model = AppModel()
        let fm = FileManager.default
        let rate = Int(Audio.sampleRate)
        let key = "fixture-credential-never-in-project"
        let voice = "苏打"
        let line = "送我回家。"
        let tone = [Float](repeating: 0.45, count: rate / 3)
        var film = ShortFilmDirector.offline(brief: "机器人找到一颗星星。", seconds: 12, format: "cinema")
        precondition(film.shots.count == 3)
        film.shots[0].narration = "  " + line
        film.shots[1].narration = " \n "
        film.shots[2].narration = line + " "
        func files() -> Set<String> { Set(try! fm.contentsOfDirectory(atPath: root.path)) }
        func voiceTrack(_ item: Project) -> Track {
            item.layers.first { $0.kind == .switchLayer && $0.tags.contains("mouth") }!.anim.switchIndex
        }
        func ready() {
            precondition(!model.filmInstallationInProgress && model.plays == model.installed.count)
        }

        // No renderer should run for no speech, including a stale MiMo selection.
        AppModel.synthesize = { _, _ in preconditionFailure("Unexpected system synthesis") }
        try await model.installShortFilm(film, narrate: false, score: true, useMiMo: true)
        ready()
        precondition(model.installed.last!.audio!.displayName == "短片配乐与环境声")
        do {
            try await model.installShortFilm(film, narrate: true, useMiMo: true)
            preconditionFailure("Missing key accepted")
        } catch { precondition(error.localizedDescription.contains("API Key")) }
        model.miMoAPIKey = key
        model.miMoVoice = "invalid"
        do {
            try await model.installShortFilm(film, narrate: true, useMiMo: true)
            preconditionFailure("Unknown preset accepted")
        } catch { precondition(error.localizedDescription.contains("音色")) }
        model.miMoVoice = voice
        var empty = film
        for i in empty.shots.indices { empty.shots[i].narration = " " }
        do {
            try await model.installShortFilm(empty, narrate: true, useMiMo: true)
            preconditionFailure("Empty narration must not request speech")
        } catch Audio.Failure.emptyNarration {}
        ready()

        // A saved key does not imply consent. Local requests keep the existing
        // system renderer and its own per-shot timing behavior.
        var localCount = 0
        AppModel.synthesize = { text, style in
            precondition(text == line && style.isEmpty)
            localCount += 1
            return tone
        }
        try await model.installShortFilm(film, narrate: true)
        precondition(localCount == 2)
        AppModel.synthesize = { _, _ in preconditionFailure("Silent system fallback used") }
        let local = model.installed.last!
        var calls: [String] = []
        MiMoTTS.reply = { text, token, preset in
            precondition(token == key && preset == voice)
            calls.append(text)
            return tone
        }
        try await model.installShortFilm(film, narrate: true, useMiMo: true)
        ready()
        precondition(calls == [line])
        let dry = model.installed.last!
        precondition(dry.audio!.displayName.contains("MiMo") && dry.fps == 24)
        let dryURL = root.appendingPathComponent(dry.audio!.fileName)
        let pcm = VoiceSamples.readWAV(dryURL, sampleRate: Audio.sampleRate)!
        precondition(pcm.count == 12 * rate && pcm.filter { $0 != 0 }.count == 2 * tone.count)
        precondition(voiceTrack(dry).keys.map(\.time) == voiceTrack(local).keys.map(\.time))
        precondition(voiceTrack(dry).keys.map(\.value) == voiceTrack(local).keys.map(\.value))
        let normalized = try ShortFilmDirector.normalize(film, requestedSeconds: film.duration)
        let middle = Int((normalized.shots[0].duration * Audio.sampleRate).rounded())
        let end = middle + Int((normalized.shots[1].duration * Audio.sampleRate).rounded())
        precondition(pcm[middle..<end].allSatisfy { $0 == 0 })
        film.scoreStyle = "ambient"
        try await model.installShortFilm(film, narrate: true, score: true, useMiMo: true)
        ready()
        precondition(calls == [line, line]) // no cross-install cache
        let wet = model.installed.last!
        precondition(wet.audio!.displayName.contains("MiMo") && wet.audio!.displayName.contains("环境氛围"))
        let wetURL = root.appendingPathComponent(wet.audio!.fileName)
        let scored = VoiceSamples.readWAV(wetURL, sampleRate: Audio.sampleRate, channels: 2)!
        precondition(scored.count == 24 * rate)
        precondition(voiceTrack(dry).keys.map(\.value) == voiceTrack(wet).keys.map(\.value))
        let pack = root.appendingPathComponent("with-voice.animuse-pack")
        try ProjectPack.save(wet, audioURL: wetURL, to: pack)
        let archived = try Data(contentsOf: pack)
        let unpacked = try ProjectPack.load(archived)
        let wetBytes = try Data(contentsOf: wetURL)
        precondition(unpacked.0 == wet && unpacked.1 == wetBytes)
        precondition(archived.range(of: Data(key.utf8)) == nil)
        try fm.removeItem(at: pack)

        let kept = files(), installed = model.installed.count
        func unchanged() {
            ready()
            precondition(files() == kept && model.installed.count == installed)
        }
        // First and third use the same line. The repeated slot is too short,
        // so reject immediately, before any request for the unrelated middle line.
        var tight = film
        tight.shots[0].duration = 6
        tight.shots[1].duration = 4
        tight.shots[2].duration = 2
        tight.shots[1].narration = "第二句。"
        calls = []
        MiMoTTS.reply = { text, _, _ in
            calls.append(text)
            return [Float](repeating: 0.5, count: 2 * rate + 1)
        }
        do {
            try await model.installShortFilm(tight, narrate: true, useMiMo: true)
            preconditionFailure("Paid retry, truncation or fallback")
        } catch Audio.Failure.remoteTooLong(3, 2) {}
        precondition(calls == [line])
        unchanged()

        // Credentials, document state and cancellations can change mid-request.
        // None may cause the next line to be transmitted or replace the current film.
        for scenario in 0...6 {
            calls = []
            MiMoTTS.reply = { text, _, _ in
                calls.append(text)
                switch scenario {
                case 0: model.miMoAPIKey = "another-fixture"
                case 1: model.miMoVoice = "Mia"
                case 2: model.documentEpoch = UUID()
                case 3: model.revision += 1
                case 4: throw MiMoTTS.Failure.denied
                case 5: throw NSError(domain: "fixture", code: 1, userInfo: [NSLocalizedDescriptionKey: key])
                default: throw CancellationError()
                }
                return tone
            }
            do {
                try await model.installShortFilm(tight, narrate: true, useMiMo: true)
                preconditionFailure("Failed or stale voice was committed")
            } catch {
                let description = error.localizedDescription
                if scenario < 2 { precondition(description.contains("配音设置已改变")) }
                if scenario == 2 || scenario == 6 { precondition(error is CancellationError) }
                if scenario == 4 { precondition(description.contains("第 1 镜") && description.contains("模拟鉴权失败")) }
                precondition(!description.contains(key))
            }
            precondition(calls == [line])
            unchanged()
            model.miMoAPIKey = key
            model.miMoVoice = voice
        }

        // One operation owns the installation right. Even an actor re-entry
        // during a network suspension cannot initiate a duplicate paid pass.
        calls = []
        let other = film
        MiMoTTS.reply = { text, _, _ in
            calls.append(text)
            do {
                try await model.installShortFilm(other, narrate: true, useMiMo: true)
                preconditionFailure("Second concurrent install accepted")
            } catch { precondition(error.localizedDescription.contains("任务")) }
            return tone
        }
        model.allowSave = false
        do {
            try await model.installShortFilm(film, narrate: true, useMiMo: true)
            preconditionFailure("Save failure not surfaced")
        } catch { precondition(error.localizedDescription.contains("保存")) }
        precondition(calls == [line])
        unchanged()
        print("MiMo workflow OK: explicit opt-in, dedup, stale settings, concurrency, silence, 48 kHz mix, mouth, safe errors, pack and rollback.")
    }
}
