import Foundation

/// A small, offline cue composer. Its inputs are the same normalized shots that
/// drive the editor, never instructions or audio URLs supplied by a model.
/// All music, weather, transitions and reflections are synthesized here.
enum ShortFilmScore {
    private enum Style: String { case auto, ambient, tension, warm }
    private static let rate = ShortFilmAudio.sampleRate
    private static let tau = Double.pi * 2

    /// Interleaved 48 kHz L,R. Narration, when present, is the dry mono stem;
    /// never feed the stereo mix to the character's lip-sync analysis.
    static func render(timeline: ShortFilmDraft, narration: [Float]?) throws -> [Float] {
        try Task.checkCancellation()
        guard let style = Style(rawValue: timeline.scoreStyle ?? "auto"),
              timeline.duration.isFinite, (10...30).contains(timeline.duration),
              (3...6).contains(timeline.shots.count),
              timeline.shots.allSatisfy({ $0.duration.isFinite && (1.5...30).contains($0.duration) }),
              abs(timeline.shots.reduce(0.0) { $0 + $1.duration } - timeline.duration) < 0.5 / rate
        else { throw ShortFilmAudio.Failure.invalidTimeline }
        let frames = Int((timeline.duration * rate).rounded())
        if let narration {
            guard narration.count == frames, narration.allSatisfy(\.isFinite) else {
                throw ShortFilmAudio.Failure.invalidTimeline
            }
        }
        // Linked scenes may override the look while leaving the editable draft intact.
        // Never let a hidden location put a storm over an otherwise quiet interior.
        let film = timeline.continuity == "linked" ? try ShortFilmDirector.staged(timeline) : timeline
        var stage = Stage(frames: frames)
        let fps = Double(ShortFilmDirector.frameRate(for: film.format))
        var start = 0.0
        for (index, shot) in film.shots.enumerated() {
            try Task.checkCancellation()
            if style == .auto {
                try stage.cue(shot, at: start, index: index, count: film.shots.count)
            } else {
                let peak = ShortFilmDirector.actingPeak(for: shot.actingTiming)
                let at = start + (((shot.duration * fps).rounded() - 1) * peak).rounded() / fps
                try stage.arrange(style, shot: shot, at: start, accent: at, index: index, count: film.shots.count)
            }
            start += shot.duration
        }
        try stage.room()
        try stage.mix(voice: narration, targetRMS: style == .ambient ? 0.066 : 0.104)
        try Task.checkCancellation()
        return stage.pcm
    }

    // The rising third and answered fifth return with the last shot. Intermediate
    // voicings keep common tones, ending on an open G(add9) rather than a loop.
    private struct Chord {
        let bass: Int
        let strings: [Int]
        let theme: [Int]
    }
    private static let harmony = [
        Chord(bass: 40, strings: [52, 59, 64, 67], theme: [71, 74, 78, 76, 71]),
        Chord(bass: 36, strings: [48, 55, 64, 71], theme: [72, 76, 79, 83, 79]),
        Chord(bass: 35, strings: [50, 55, 62, 67], theme: [71, 74, 79, 83, 86]),
        Chord(bass: 33, strings: [52, 57, 60, 67], theme: [69, 72, 76, 79, 84]),
        Chord(bass: 38, strings: [50, 57, 62, 67], theme: [69, 76, 81, 78, 74]),
        Chord(bass: 43, strings: [50, 59, 62, 69], theme: [71, 74, 79, 86, 91])
    ]

    private struct Stage {
        let frames: Int
        var pcm: [Float]
        private var seed: UInt64 = 0xAC085CCA413A6F59

        init(frames: Int) {
            self.frames = frames
            pcm = [Float](repeating: 0, count: frames * 2)
        }

        private mutating func noise() -> Double {
            seed = seed &* 6364136223846793005 &+ 1442695040888963407
            return Double(seed >> 40) / 8388608.0 - 1
        }

        private func frame(_ time: Double) -> Int { Int((time * rate).rounded()) }
        private func hz(_ note: Int) -> Double { 440 * pow(2, Double(note - 69) / 12) }

        mutating func cue(_ shot: ShortFilmShot, at start: Double, index: Int, count: Int) throws {
            let end = start + shot.duration
            let final = index == count - 1
            let chordIndex = final ? 5 : (index == count - 2 ? 4 : index)
            let chord = harmony[chordIndex]
            let active = ["run", "dance", "clap", "bounce", "jump"].contains(shot.motion)
            let close = shot.camera == "close" || shot.framing == "detail"
            let side = shot.blocking == "left" ? -0.39 : (shot.blocking == "right" ? 0.39 : 0)
            let pan = shot.camera == "pan_left" ? -0.62 : (shot.camera == "pan_right" ? 0.62 : 0)
            let level = close ? 0.55 : (active ? 1.14 : (final ? 1.18 : 0.95))
            let span = shot.duration
            let bars = max(1, Int((span / 4).rounded()))
            let bar = span / Double(bars)

            // Staggered attacks, detuned pairs and overlapping releases allow
            // voices to carry through a picture cut instead of restarting a loop.
            try partial(hz(chord.bass), at: start, length: span + 0.46, amplitude: 0.097 * level,
                        pan: 0, attack: 0.18, release: 0.67)
            try partial(hz(chord.bass + 12), at: start, length: span + 0.32, amplitude: 0.050 * level,
                        pan: 0.04, attack: 0.21, release: 0.64)
            for (i, note) in chord.strings.enumerated() {
                let direction = i.isMultiple(of: 2) ? -1.0 : 1.0
                let begin = start + 0.038 * Double(i)
                let weight = (0.054 - 0.005 * Double(i)) * level
                let frequency = hz(note)
                try partial(frequency * 0.9991, at: begin, length: span + 0.49, amplitude: weight,
                            pan: 0.52 * direction, attack: 0.43, release: 0.82)
                try partial(frequency * 1.0015, at: begin + 0.025, length: span + 0.64, amplitude: weight * 0.7,
                            pan: -0.62 * direction, attack: 0.62, release: 1.02)
                try partial(frequency * 2.001, at: begin, length: span + 0.24, amplitude: weight * 0.29,
                            pan: 0.39 * direction, attack: 0.5, release: 0.7)
                try partial(frequency * 2.997, at: begin + 0.013, length: span + 0.18, amplitude: weight * 0.18,
                            pan: -0.43 * direction, attack: 0.73, release: 0.8)
                if !close {
                    try partial(frequency * 4.011, at: begin + 0.051, length: span, amplitude: weight * 0.09,
                                pan: -0.28 * direction, attack: 0.93, release: 0.74)
                }
            }

            for b in 0..<bars {
                let offset = start + Double(b) * bar
                let times: [Double]
                if final { times = [0.025, 0.14, 0.24, 0.37, 0.54] }
                else if close { times = [0.087, 0.268, 0.51] }
                else if active { times = [0.015, 0.195, 0.38, 0.505, 0.81] }
                else if index.isMultiple(of: 2) { times = [0.065, 0.18, 0.38, 0.565, 0.74] }
                else { times = [0.07, 0.2, 0.32, 0.57, 0.69] }
                for (step, time) in times.enumerated() {
                    let pitch = chord.theme[(step + b) % chord.theme.count]
                    let space = Double(step) / Double(times.count - 1) - 0.5
                    let gain = [0.135, 0.093, 0.124, 0.084, 0.093][step] * (close ? 0.81 : 1)
                    let onset = offset + time * bar + noise() * 0.011
                    try chime(pitch, at: onset, gain: gain, pan: space * 0.78 + pan * 0.4 + side * 0.45)
                }
                if active {
                    for i in 0..<8 {
                        let time = offset + (Double(i) + 0.056) * bar / 8
                        let note = chord.strings[[0, 1, 2, 1, 0, 2, 3, 1][i]]
                        try partial(hz(note), at: time, length: 0.54, amplitude: 0.096,
                                    pan: pan * 0.4, attack: 0.009, release: 0.15, decay: 6.2)
                        if i.isMultiple(of: 2) { try pulse(at: time, gain: i == 0 ? 0.16 : 0.085) }
                        let stepPan = (i.isMultiple(of: 2) ? -0.27 : 0.27) + side * 0.56
                        try tap(at: time, pan: stepPan, gain: i.isMultiple(of: 2) ? 0.14 : 0.093)
                    }
                }
            }

            try atmosphere(shot.look, start: start, end: end)
            if index > 0 {
                try sweep(at: start, direction: pan, strength: close ? 0.052 : (final ? 0.19 : 0.11))
                if final || shot.motion == "jump" { try pulse(at: start, gain: 0.20) }
            }
            if shot.motion == "point" || shot.motion == "surprise" {
                try chime(chord.theme[0] + 12, at: start + min(0.48, span * 0.22), gain: 0.069, pan: side == 0 ? 0.55 : side)
            }
        }

        /// Alternate arrangements change the instruments, phrasing and dynamics,
        /// not just the level of the original score. Every event has a bounded tail.
        mutating func arrange(_ style: Style, shot: ShortFilmShot, at start: Double,
                              accent: Double, index: Int, count: Int) throws {
            let span = shot.duration, final = index == count - 1
            let harmonyIndex = final ? 5 : (index == count - 2 ? 4 : index)
            let chord = harmony[harmonyIndex]
            let close = shot.framing == "detail" || shot.camera == "close"
            let brisk = ["run", "dance", "clap", "bounce", "jump"].contains(shot.motion)
            let level = close ? 0.64 : (brisk ? 1.10 : 1.0)
            let pan = shot.camera == "pan_left" ? -0.45 : (shot.camera == "pan_right" ? 0.45 : 0)
            try atmosphere(shot.look, start: start, end: start + span)
            switch style {
            case .warm:
                // A soft low attack, a moving inner voice, then the right hand.
                // Keep the close-up spare: the actor rather than the piano is in focus.
                try cushion(chord, at: start, span: span, gain: level * 0.48)
                // An answering bowed voice sounds through the gaps in the keys.
                let answer = [59, 55, 62, 60, 57, 59][harmonyIndex]
                let bow = (close ? 0.030 : 0.054) * (final ? 1.22 : 1)
                try bowed(answer, at: start + span * 0.17, length: span * 0.83 + 0.4, gain: bow, pan: -0.38)
                if final || brisk {
                    try bowed(chord.strings[2] + 12, at: start + span * 0.32, length: span * 0.68,
                              gain: 0.026, pan: 0.42)
                }
                let bars = max(1, Int((span / 4.8).rounded()))
                let bar = span / Double(bars)
                for b in 0..<bars {
                    let t = start + Double(b) * bar
                    try feltKey(chord.bass + 12, at: t + 0.032, gain: 0.12 * level, pan: -0.23)
                    if !close {
                        try feltKey(chord.strings[1], at: t + 0.121 * bar, gain: 0.061, pan: -0.11)
                        try feltKey(chord.strings[2], at: t + 0.47 * bar, gain: 0.068, pan: -0.09)
                    }
                    let melody = [[67, 71, 74, 71], [67, 64, 62, 64], [71, 74, 79, 78],
                                  [72, 76, 79, 81], [69, 74, 76, 78], [71, 74, 79, 74]]
                    let phrase = melody[harmonyIndex]
                    let offsets = close ? [0.15, 0.54] : (brisk ? [0.10, 0.32, 0.49, 0.72] : [0.069, 0.257, 0.43, 0.693])
                    for (note, offset) in offsets.enumerated() {
                        let pitch = phrase[(note + b) % phrase.count]
                        let gain = [0.144, 0.095, 0.135, 0.086][note] * level
                        let place = min(0.55, max(-0.18, Double(pitch - 67) * 0.024 + 0.09))
                        try feltKey(pitch, at: t + offset * bar + 0.009 * noise(), gain: gain, pan: place)
                    }
                }
                // Timed to the actor's performance markers, including after a trim.
                switch shot.acting {
                case "notice": try chime(chord.theme[0] + 12, at: accent, gain: 0.041, pan: 0.28)
                case "resolve": try pulse(at: accent, gain: 0.089)
                case "relief": try feltKey(chord.theme[1], at: accent, gain: 0.083, pan: -0.16)
                case "doubt": try feltKey(chord.strings[2], at: accent, gain: 0.064, pan: -0.19)
                default: break
                }
                if shot.look == "lighthouse_bay", !close,
                   (final && shot.motion == "wave") || (!didSoundHorn && index > 0 && shot.acting == "notice") {
                    // Distant signal can lead a reveal across a cut; the answer
                    // leaves a natural tail under the final fade.
                    let onset = final ? min(start + span - 1.5, accent - 0.32) : max(start - 0.4, accent - 1.12)
                    try harborHorn(at: onset, distant: !final)
                    didSoundHorn = true
                }
            case .tension:
                // Keep one clock against *absolute* time, even when cuts are off beat.
                // The final shot resolves the pedal and lets the clock fall silent.
                let pedal = final ? 43 : 40
                try partial(hz(pedal), at: start, length: span + 0.48, amplitude: 0.113 * level,
                            pan: 0, attack: 0.16, release: 0.65)
                let voices: [Int] = final ? [55, 62, 71] : [52, 59, index.isMultiple(of: 2) ? 65 : 66]
                for (n, pitch) in voices.enumerated() {
                    let p: Double = n.isMultiple(of: 2) ? -0.46 : 0.46
                    try partial(hz(pitch), at: start + 0.12 * Double(n), length: span + 0.51,
                                amplitude: 0.052 * level, pan: p, attack: 0.51, release: 0.68)
                    try partial(hz(pitch) * 1.003, at: start + 0.13 * Double(n), length: span + 0.42,
                                amplitude: 0.032 * level, pan: -p, attack: 0.57, release: 0.58)
                }
                if final {
                    try pulse(at: start, gain: 0.16)
                    try chime(74, at: start + 0.14, gain: 0.105, pan: 0.22)
                } else {
                    let step = 0.30
                    let end = frame(start + span)
                    for beat in 0..<Int(ceil((start + span) / step)) {
                        let t = 0.085 + Double(beat) * step
                        guard frame(t) >= frame(start), frame(t) < end, brisk || beat.isMultiple(of: 2) else { continue }
                        let strong = beat.isMultiple(of: 4)
                        let position = (strong ? -0.28 : 0.28) + pan * 0.42
                        try tap(at: t, pan: position, gain: strong ? 0.155 : 0.082)
                        try partial(hz(strong ? 64 : 71), at: t, length: 0.28, amplitude: strong ? 0.11 : 0.065,
                                    pan: position, attack: 0.003, release: 0.12, decay: 12.2)
                        if strong { try pulse(at: t, gain: 0.17 * level) }
                    }
                }
                if index > 0 { try sweep(at: start, direction: pan, strength: final ? 0.16 : 0.082) }
            case .ambient:
                try cushion(chord, at: start, span: span, gain: 0.64 * level)
                // Overlapping, staggered harmonics, with no hammer or percussion.
                let note = hz(chord.theme[0] + 12)
                try partial(note, at: start + span * 0.22, length: span * 0.76 + 0.55,
                            amplitude: 0.016, pan: -0.62, attack: 0.61, release: 0.72)
                try partial(note * 1.003, at: start + span * 0.29, length: span * 0.69 + 0.72,
                            amplitude: 0.012, pan: 0.64, attack: 0.73, release: 0.87)
            case .auto: return // handled by the original arrangement above
            }
        }

        private mutating func cushion(_ chord: Chord, at start: Double, span: Double, gain: Double) throws {
            try partial(hz(chord.bass), at: start, length: span + 0.53, amplitude: 0.129 * gain,
                        pan: 0, attack: 0.41, release: 0.72)
            for (i, pitch) in chord.strings.enumerated() {
                let p = i.isMultiple(of: 2) ? -0.59 : 0.59
                let t = start + Double(i) * 0.045
                let f = hz(pitch)
                let strength = gain * (0.076 - Double(i) * 0.009)
                try partial(f * 0.999, at: t, length: span + 0.77, amplitude: strength, pan: p,
                            attack: 0.64, release: 1.12)
                try partial(f * 1.0016, at: t + 0.029, length: span + 0.74, amplitude: strength * 0.79,
                            pan: -p, attack: 0.78, release: 1.04)
                try partial(f * 1.999, at: t + 0.06, length: span + 0.37, amplitude: strength * 0.19,
                            pan: -p, attack: 0.81, release: 0.83)
            }
        }

        // Original additive instrument: a felt-like attack and two near-unison strings.
        // The upper partials die sooner and are gently stretched, unlike a pure bell.
        private mutating func feltKey(_ note: Int, at t: Double, gain: Double, pan: Double) throws {
            let f = hz(note)
            let pace = pow(2, Double(note - 69) / 44)
            let tones: [(ratio: Double, level: Double, decay: Double)] = [
                (1.0, 0.67, 1.46), (1.0012, 0.39, 1.24), (2.001, 0.47, 2.0),
                (3.007, 0.19, 2.53), (4.016, 0.08, 3.71), (5.033, 0.06, 5.42),
                (6.056, 0.033, 8.15), (8.129, 0.022, 15.7)
            ]
            for tone in tones {
                let side = tone.ratio == 1.0012 ? pan - 0.17 : pan
                try partial(f * tone.ratio, at: t, length: min(3.6, 6.2 / (pace * tone.decay)),
                            amplitude: gain * tone.level, pan: side, attack: 0.008,
                            release: 0.16, decay: pace * tone.decay)
            }
            try tap(at: t, pan: pan, gain: gain * 0.077)
        }

        /// A soft string section with a slow attack and delayed vibrato. The partials
        /// share one phase so even a long held chord does not drift out of tune.
        private mutating func bowed(_ note: Int, at t: Double, length: Double,
                                    gain: Double, pan: Double) throws {
            let first = frame(t), count = frame(length)
            guard first >= 0, first < frames, count > 0 else { return }
            let omega = tau * hz(note) / rate
            var phase = 0.0
            for i in 0..<min(count, frames - first) {
                if i & 8191 == 0 { try Task.checkCancellation() }
                let elapsed = Double(i) / rate, u = Double(i) / Double(count)
                let vibrato = min(1, max(0, (elapsed - 0.18) * 2))
                phase += omega * (1 + vibrato * 0.0039 * sin(31.3 * elapsed) - 0.004 * exp(-8 * elapsed))
                let env = min(1, 3.4 * u, 3.0 * (1 - u))
                let breath = gain * env * env * (3 - 2 * env) * (0.86 + 0.14 * sin(4.8 * elapsed))
                let body = sin(phase) + 0.55 * sin(2 * phase) + 0.33 * sin(3 * phase)
                let bow = 0.16 * sin(4 * phase) + 0.10 * sin(5 * phase) + 0.069 * sin(7 * phase)
                let out = (body + bow) * breath
                pcm[(first + i) * 2] += Float(out * (0.7 - pan * 0.35))
                pcm[(first + i) * 2 + 1] += Float(out * (0.7 + pan * 0.35))
            }
        }

        private var didSoundHorn = false
        private var didSoundBirds = false

        private mutating func harborHorn(at t: Double, distant: Bool) throws {
            let gain = distant ? 0.048 : 0.067
            for (i, ratio) in [1.0, 1.502, 2.005, 2.998].enumerated() {
                let level = gain * [0.69, 0.48, 0.94, 0.23][i]
                try partial(97.999 * ratio, at: t, length: 1.44, amplitude: level,
                            pan: 0.32, attack: 0.32, release: 0.53)
                try partial(97.75 * ratio, at: t + 0.19, length: 1.69, amplitude: level * 0.36,
                            pan: -0.21, attack: 0.4, release: 0.61)
            }
        }

        /// Individual sine partial with a raised-cosine-like cubic taper. The
        /// oscillator recurrence keeps long strings cheap in offline rendering.
        private mutating func partial(_ frequency: Double, at time: Double, length: Double,
                                      amplitude: Double, pan: Double, attack: Double, release: Double,
                                      decay: Double = 0) throws {
            let start = frame(time), count = frame(length)
            guard start >= 0, start < frames, count > 0 else { return }
            let angle = tau * frequency / rate
            let step = 2 * cos(angle), damping = exp(-decay / rate)
            let a = max(1, frame(attack)), r = max(1, frame(release))
            let left = (0.5 - 0.5 * pan).squareRoot(), right = (0.5 + 0.5 * pan).squareRoot()
            var previous = -sin(angle), current = 0.0, volume = amplitude
            for i in 0..<min(count, frames - start) {
                if i & 16383 == 0 { try Task.checkCancellation() }
                let x = min(1.0, Double(i) / Double(a), Double(count - 1 - i) / Double(r))
                let value = current * volume * x * x * (3 - 2 * x)
                let out = (start + i) * 2
                pcm[out] += Float(value * left)
                pcm[out + 1] += Float(value * right)
                let next = step * current - previous
                previous = current
                current = next
                volume *= damping
            }
        }

        private mutating func chime(_ note: Int, at time: Double, gain: Double, pan: Double) throws {
            let f = hz(note)
            try partial(f, at: time, length: 2.35, amplitude: gain, pan: pan,
                        attack: 0.011, release: 0.36, decay: 1.49)
            try partial(f * 2.003, at: time, length: 1.26, amplitude: gain * 0.37, pan: pan * 0.65,
                        attack: 0.006, release: 0.24, decay: 3.34)
            try partial(f * 3.992, at: time, length: 0.72, amplitude: gain * 0.13, pan: -pan * 0.54,
                        attack: 0.003, release: 0.12, decay: 7.82)
            try partial(f * 6.12, at: time, length: 0.19, amplitude: gain * 0.038, pan: pan,
                        attack: 0.002, release: 0.04, decay: 17)
        }

        /// Short muted transient, panned alternately for quick footfalls.
        private mutating func tap(at time: Double, pan: Double, gain: Double) throws {
            let start = frame(time)
            guard start >= 0, start < frames else { return }
            var low = 0.0, body = 0.0
            for i in 0..<min(frame(0.112), frames - start) {
                let t = Double(i) / rate
                low += 0.32 * (noise() - low)
                body += 0.033 * (low - body)
                let x = (low - body) * gain * min(1, t * 980) * exp(-61 * t)
                pcm[(start + i) * 2] += Float(x * (1 - pan))
                pcm[(start + i) * 2 + 1] += Float(x * (1 + pan))
            }
        }

        private mutating func pulse(at time: Double, gain: Double) throws {
            let start = frame(time)
            guard start >= 0, start < frames else { return }
            var phase = 0.0
            for i in 0..<min(frame(0.48), frames - start) {
                if i & 16383 == 0 { try Task.checkCancellation() }
                let t = Double(i) / rate
                phase += tau * (51 + 111 * exp(-31 * t)) / rate
                let env = min(1, t * 190) * exp(-10 * t) * min(1, (0.48 - t) * 12)
                let value = Float(gain * env * (sin(phase) + 0.19 * sin(2 * phase)))
                pcm[(start + i) * 2] += value
                pcm[(start + i) * 2 + 1] += value
            }
        }

        /// Air bridge starts before the cut. Direction follows the camera pan.
        private mutating func sweep(at cut: Double, direction: Double, strength: Double) throws {
            let center = frame(cut)
            var low = 0.0, band = 0.0
            for i in max(0, center - frame(0.79))..<min(frames, center + frame(0.36)) {
                if i & 16383 == 0 { try Task.checkCancellation() }
                let t = Double(i - center) / rate
                let u = max(0, 1 - abs(t) / (t < 0 ? 0.79 : 0.36))
                low += (0.014 + u * 0.114) * (noise() - low)
                band += 0.008 * (low - band)
                let pan = (2 * (t + 0.79) / 1.15 - 1) * direction
                let v = (low - band) * strength * u * u
                pcm[2 * i] += Float(v * (1 - pan))
                pcm[2 * i + 1] += Float(v * (1 + pan))
            }
        }

        private mutating func atmosphere(_ look: String, start: Double, end: Double) throws {
            let rainy = look == "rain_night" || look == "cyberpunk"
            let sea = look == "sunset_beach" || look == "lighthouse_bay"
            if look == "lighthouse_bay", !didSoundBirds {
                // A distant answering pair on arrival. Do not retrigger on each cut.
                for (offset, pitch) in [(0.49, 1005.0), (0.99, 894.0)] {
                    let first = frame(start + offset)
                    let count = frame(0.39)
                    var phase = 0.0
                    for i in 0..<min(count, max(0, frames - first)) {
                        if i & 8191 == 0 { try Task.checkCancellation() }
                        let u = Double(i) / Double(count)
                        let hz = pitch * (0.81 + 0.35 * sin(3.91 * u) + 0.012 * sin(43 * u))
                        phase += tau * hz / rate
                        let env = sin(Double.pi * u)
                        let call = Float(0.017 * env * env * (sin(phase) + 0.32 * sin(2 * phase)))
                        pcm[(first + i) * 2] += call
                        pcm[(first + i) * 2 + 1] += call * 0.61
                    }
                }
                didSoundBirds = true
            }
            let wind = ["forest", "night_roof", "snow_scape", "city_day"].contains(look)
            guard rainy || sea || wind else { return }
            let lowPass = rainy ? 0.42 : (sea ? 0.10 : 0.029)
            let gain = rainy ? 0.039 : (sea ? 0.096 : 0.075)
            let first = max(0, frame(start - 0.24)), last = min(frames, frame(end + 0.42))
            var left = 0.0, right = 0.0, rumble = 0.0
            for i in first..<last {
                if i & 16383 == 0 { try Task.checkCancellation() }
                let t = Double(i) / rate
                left += lowPass * (noise() - left)
                right += lowPass * (noise() - right)
                rumble += 0.008 * (left + right - rumble)
                let fade = min(1, Double(i - first) / (rate * 0.41), Double(last - i) / (rate * 0.58))
                let breath = sea ? 0.6 + 0.4 * sin(t * 1.94) : 0.82 + 0.18 * sin(t * 2.8)
                let value = gain * fade * breath
                pcm[i * 2] += Float(value * (left + rumble))
                pcm[i * 2 + 1] += Float(value * (right + rumble))
            }
            if rainy {
                for _ in 0..<Int(7 * (end - start)) {
                    let at = start + (noise() + 1) * 0.5 * (end - start)
                    let f = 1350 + 960 * noise()
                    let pan = 0.89 * noise()
                    try partial(f, at: at, length: 0.062, amplitude: 0.014, pan: pan,
                                attack: 0.001, release: 0.012, decay: 86)
                }
            }
        }

        /// Four decorrelated, damped delay lines. Orthogonal feedback diffuses
        /// chime tails over cuts without delaying dry attacks or dialogue.
        mutating func room() throws {
            var a = Delay(length: 1559), b = Delay(length: 1867)
            var c = Delay(length: 2081), d = Delay(length: 2399)
            for i in 0..<frames {
                if i & 16383 == 0 { try Task.checkCancellation() }
                let x = a.tap, y = b.tap, z = c.tap, w = d.tap
                let left = pcm[i * 2], right = pcm[i * 2 + 1]
                a.push(left + 0.365 * (x + y + z + w))
                b.push(right + 0.365 * (x - y + z - w))
                c.push(right + 0.365 * (x + y - z - w))
                d.push(-left + 0.365 * (x - y - z + w))
                pcm[i * 2] += 0.145 * (x - z)
                pcm[i * 2 + 1] += 0.145 * (y + w)
            }
        }

        private struct Delay {
            var samples: [Float]
            var index = 0
            var tap: Float { samples[index] }
            private var low: Float = 0
            init(length: Int) { samples = [Float](repeating: 0, count: length) }
            mutating func push(_ input: Float) {
                low += 0.38 * (input - low)
                samples[index] = low
                index += 1
                if index == samples.count { index = 0 }
            }
        }

        /// Music is normalized before ducking. The sidechain looks 70 ms ahead,
        /// then releases over 370 ms. It never attenuates or truncates the words.
        mutating func mix(voice: [Float]?, targetRMS: Double) throws {
            var sum = 0.0, peak: Float = 0
            for i in pcm.indices {
                if i & 32767 == 0 { try Task.checkCancellation() }
                let v = pcm[i]
                sum += Double(v) * Double(v)
                peak = max(peak, abs(v))
            }
            let rms = (sum / Double(pcm.count)).squareRoot()
            let gain = min(targetRMS / max(0.00001, rms), 0.59 / max(0.00001, Double(peak)))
            let block = Int(rate / 100)
            let blocks = (frames + block - 1) / block
            var activity = [Double](repeating: 0, count: blocks + 1)
            var voiceGain = 1.0
            if let voice {
                let voicePeak = voice.reduce(0.0) { max($0, abs(Double($1))) }
                voiceGain = min(2.4, 0.72 / max(voicePeak, 0.00001))
                for b in 0..<blocks {
                    if b & 31 == 0 { try Task.checkCancellation() }
                    let range = b * block..<min((b + 1) * block, frames)
                    var power = 0.0, loudest = 0.0
                    for i in range {
                        let v = Double(voice[i]) * voiceGain
                        power += v * v
                        loudest = max(loudest, abs(v))
                    }
                    let level = (power / Double(range.count)).squareRoot()
                    let amount = min(1, max(0, (level - 0.003) * 40, (loudest - 0.075) * 4))
                    guard amount > 0 else { continue }
                    for j in max(0, b - 7)...min(blocks, b + 38) {
                        let strength = j < b ? 1 - Double(b - j) / 8 : 1 - Double(max(0, j - b - 1)) / 37
                        activity[j] = max(activity[j], strength * amount)
                    }
                }
            }
            var masterPeak: Float = 0
            for i in 0..<frames {
                if i & 16383 == 0 { try Task.checkCancellation() }
                let b = i / block, fraction = Double(i % block) / Double(block)
                let duck = activity[b] + fraction * (activity[b + 1] - activity[b])
                let fade = min(1, Double(i) / (rate * 0.086), Double(frames - 1 - i) / (rate * 0.72))
                let bed = gain * (1 - 0.755 * duck) * fade * fade * (3 - 2 * fade)
                let dialogue = Double(voice?[i] ?? 0) * voiceGain
                pcm[i * 2] = Float(Double(pcm[i * 2]) * bed + dialogue)
                pcm[i * 2 + 1] = Float(Double(pcm[i * 2 + 1]) * bed + dialogue)
                masterPeak = max(masterPeak, abs(pcm[i * 2]), abs(pcm[i * 2 + 1]))
            }
            // Static safety trim, not hard clipping, for anomalously loud input.
            if masterPeak > 0.89 {
                let trim: Float = 0.89 / masterPeak
                for i in pcm.indices { pcm[i] *= trim }
            }
        }
    }
}
