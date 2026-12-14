import Foundation

extension FilmAudioRegression {
    @MainActor static func checkScoreStyles(in root: URL) async throws {
        let model = AppModel(), frames = 10 * Int(Audio.sampleRate)
        var film = ShortFilmDirector.offline(brief: "海边的机器人等到了归船。", seconds: 10, format: "cinema")
        film.continuity = "linked"
        for i in film.shots.indices {
            film.shots[i].look = "lighthouse_bay"
            film.shots[i].narration = ""
        }
        film.shots[0].motion = "walk"
        film.shots[1].motion = "run"
        film.shots[1].camera = "wide"
        film.shots[1].framing = "establish"
        film.shots[1].acting = "notice"
        film.shots[1].actingTiming = "early"
        film.shots[2].motion = "wave"
        film.shots[2].camera = "pull"
        film.shots[2].framing = "establish"
        film.shots[2].acting = "relief"
        film = try ShortFilmDirector.normalize(film, requestedSeconds: 10)
        let original = try ShortFilmScore.render(timeline: film, narration: nil)
        var variants: [[Float]] = []
        for style in ShortFilmDirector.scoreStyles {
            film.scoreStyle = style
            let json = try JSONEncoder().encode(film)
            let decoded = try ShortFilmPrompt.parse(String(decoding: json, as: UTF8.self), requestedSeconds: 10)
            precondition(decoded == film)
            let result = try ShortFilmScore.render(timeline: decoded, narration: nil)
            precondition(result.count == frames * 2 && result.allSatisfy { $0.isFinite && abs($0) < 0.60 })
            precondition(result.prefix(2).allSatisfy { $0 == 0 } && result.suffix(2).allSatisfy { $0 == 0 })
            precondition((style == "auto") == (result == original))
            var energy = 0.0, width = 0.0
            for i in 0..<frames {
                let l = Double(result[i * 2]), r = Double(result[i * 2 + 1])
                energy += (l * l + r * r) * 0.5
                width += (l - r) * (l - r)
            }
            let rms = sqrt(energy / Double(frames))
            precondition(rms > 0.025 && width > 1.0)
            // Reject a preset that is merely a gain change to another arrangement.
            for other in variants {
                var dot = 0.0, aa = 0.0, bb = 0.0
                for i in stride(from: 0, to: result.count, by: 61) {
                    let a = Double(result[i]), b = Double(other[i])
                    aa += a * a; bb += b * b; dot += a * b
                }
                precondition(abs(dot) < 0.94 * sqrt(aa * bb))
            }
            variants.append(result)
            if style == "warm" {
                // The underlying location edit must survive, even though the linked
                // render uses the bay's waves rather than the discarded rain.
                var linked = decoded
                linked.shots[1].look = "rain_night"
                AppModel.synthesize = { _, _ in preconditionFailure("Score choices cannot enable speech") }
                try await model.installShortFilm(linked, narrate: false, score: false, useMiMo: true)
                precondition(model.installed.last!.audio == nil)
                try await model.installShortFilm(linked, narrate: false, score: true, useMiMo: true)
                let track = model.installed.last!.audio!
                precondition(track.displayName.contains("温暖琴声"))
                let bytes = try Data(contentsOf: root.appendingPathComponent(track.fileName))
                let local = root.appendingPathComponent("headless-warm.wav")
                try VoiceSamples.writeWAV(local, samples: result, sampleRate: Audio.sampleRate, channels: 2)
                let snapshot = try Data(contentsOf: local)
                precondition(bytes == snapshot && linked.shots[1].look == "rain_night")
                try FileManager.default.removeItem(at: local)
                try await checkMonitor(linked, fullWAV: bytes)
                linked.shots[1].actingTiming = "late"
                let late = try ShortFilmScore.render(timeline: linked, narration: nil)
                precondition(late != result)
            }
        }
        film.scoreStyle = "https://invalid.example/score"
        do {
            _ = try ShortFilmScore.render(timeline: film, narration: nil)
            preconditionFailure("Accepted an unknown score style")
        } catch Audio.Failure.invalidTimeline {}
        do {
            let data = try JSONEncoder().encode(film)
            _ = try ShortFilmPrompt.parse(String(decoding: data, as: UTF8.self), requestedSeconds: 10)
            preconditionFailure("Accepted an external scene score")
        } catch ShortFilmPrompt.Problem.invalidDraft {}
        print("Studio scores OK: \(variants.count) distinct stereo arrangements, linked sound continuity, frame-timed cues, explicit opt-in, app/headless WAV identity.")
    }

    static func checkMonitor(_ film: ShortFilmDraft, fullWAV: Data) async throws {
        let rate = Int(Audio.sampleRate)
        let window = try FilmScoreClip.window(in: film, shotIndex: 1)
        var withSpeech = film
        withSpeech.shots[1].narration = "这句试听时不会朗读。"
        let preview = try await FilmScoreClip.render(draft: withSpeech, shotIndex: 1)
        precondition(preview.count == 44 + 4 * window.count && window.count <= 4 * rate)
        precondition(preview.prefix(4).elementsEqual("RIFF".utf8))
        precondition(preview[44..<48].allSatisfy { $0 == 0 } && preview.suffix(4).allSatisfy { $0 == 0 })
        // Only the monitor edges have a taper. Interior samples must match a
        // score-only export exactly, despite the line on the selected shot.
        let margin = 4 * (rate / 10)
        let head = 44 + margin, tail = preview.count - margin
        let offset = 4 * window.lowerBound
        precondition(preview[head..<tail].elementsEqual(fullWAV[(head + offset)..<(tail + offset)]))
        for format in ShortFilmDirector.formats {
            var long = film
            long.format = format
            long.shots[0].duration = 1.5; long.shots[1].duration = 7; long.shots[2].duration = 1.5
            for timing in ShortFilmDirector.actingTimings {
                long.shots[1].actingTiming = timing
                let checked = try ShortFilmDirector.normalize(long, requestedSeconds: 10)
                let first = try FilmScoreClip.window(in: checked, shotIndex: 0)
                let middle = try FilmScoreClip.window(in: checked, shotIndex: 1)
                let last = try FilmScoreClip.window(in: checked, shotIndex: 2)
                precondition(first == 0..<(3 * rate / 2) && last == (17 * rate / 2)..<(10 * rate))
                precondition(middle.count == rate * 4)
                precondition(first.upperBound <= middle.lowerBound && middle.upperBound <= last.lowerBound)
            }
        }
        do {
            _ = try await FilmScoreClip.render(draft: film, shotIndex: -1)
            preconditionFailure("Invalid shot index reached the player")
        } catch Audio.Failure.invalidTimeline {}
        let cancelled = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            return try await FilmScoreClip.render(draft: film, shotIndex: 1)
        }
        do { _ = try await cancelled.value; preconditionFailure("Cancelled preview") }
        catch is CancellationError {}
        print("Score monitor OK: bounded 24/30 fps windows, no speech, PCM16 match, edge tapers, cancellation.")
    }
}
