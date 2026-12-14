import Foundation

/// A secondary performance pass on a *newly staged* factory rig. All channels are ordinary
/// editable keys: there is no second actor, no renderer-only pose, and no runtime prompt.
enum FilmActing {
    enum Intention: String, CaseIterable {
        case none, notice, resolve, relief, doubt
    }

    struct Cue {
        let shot: ShortFilmShot
        let view: FilmProfileRig.Shot
        let facing: Double       // retains the line of action even in a frontal cutaway
    }

    /// World-space arcs for the upper body. The eye line and blink lead a change in
    /// intention; the neck reacts next and the chest settles last. Feet stay on the solve.
    private struct Accent {
        var chest = 0.0, head = 0.0, lift = 0.0, eyeX = 0.0, eyeY = 0.0
        var blink: Double?
        var fist = false
    }

    private static func smooth(_ progress: Double) -> Double {
        let t = max(0, min(1, progress))
        return t * t * (3 - 2 * t)
    }

    /// Negative phase is anticipation; 0 is the exact frame shared with the composer.
    /// The recoil and recovery are intentionally slower than the initial recognition.
    private static func sample(_ beat: Intention, phase t: Double, d: Double,
                               scale: Double, travelling: Bool) -> Accent {
        func arc(_ a: Double, _ b: Double, _ c: Double, _ e: Double) -> Double {
            smooth((t - a) / (b - a)) * smooth((e - t) / (e - c))
        }
        var v = Accent()
        switch beat {
        case .none: return v
        case .notice:
            let recoil = arc(-0.96, -0.63, -0.54, -0.24)
            let dart = arc(-0.60, -0.35, 0.36, 0.88)
            let focus = arc(-0.48, 0, 0.06, 0.92)
            v.chest = -2.6 * arc(-0.27, 0.06, 0.17, 0.76) + 1.5 * arc(0.24, 0.52, 0.67, 1)
            v.head = 2.7 * recoil - 11.5 * focus + 1.6 * arc(0.04, 0.19, 0.25, 0.46)
            v.lift = -4.4 * focus
            v.eyeX = 5.7 * dart
            v.eyeY = 1.6 * recoil - 4.6 * dart
            v.blink = (-0.87 ..< -0.63).contains(t) ? 1 : 0
        case .resolve:
            let gather = arc(-1, -0.57, -0.46, -0.02)
            let set = arc(-0.41, 0, 0.25, 0.92)
            let look = arc(-0.48, -0.21, 0.46, 0.96)
            v.chest = -1.8 * gather + 4 * arc(-0.25, 0.09, 0.38, 1)
            v.head = 10 * gather - 6.1 * set + 2.1 * arc(0.01, 0.19, 0.23, 0.35)
            v.lift = 4 * gather - 1.3 * set
            v.eyeX = 6.1 * look
            v.eyeY = 5.8 * gather - 1.9 * look
            v.blink = (-0.79 ..< -0.46).contains(t) ? 1 : 0
            // Never replace the main action's pointing, clapping or waving pose.
            v.fist = travelling && (-0.38 ..< 0.62).contains(t)
        case .relief:
            let inhale = arc(-1, -0.59, -0.46, -0.04)
            let exhale = arc(-0.47, 0, 0.08, 0.87)
            let settle = arc(0.30, 0.68, 0.70, 1)
            v.chest = -1.6 * inhale + 2.8 * arc(-0.26, 0.16, 0.27, 0.88) - 0.65 * settle
            v.head = -5 * inhale + 8.2 * exhale - 3.8 * settle
            v.lift = -2.2 * inhale + 5 * exhale
            v.eyeX = -1.8 * exhale + 2.3 * settle
            v.eyeY = -2 * inhale + 4 * exhale - 3 * settle
            v.blink = (-0.28 ..< 0.20).contains(t) ? 1 : 0
        case .doubt:
            let avert = arc(-0.92, -0.64, 0.07, 0.29)
            let check = arc(0.19, 0.30, 0.57, 0.94)
            let hold = arc(-0.74, 0, 0.09, 0.65)
            v.chest = -3.1 * arc(-0.49, 0.05, 0.21, 0.83)
            v.head = 11.8 * hold - 4.7 * arc(0.24, 0.56, 0.63, 1)
            v.lift = 3.3 * hold
            v.eyeX = -6.2 * avert + 4 * check
            v.eyeY = 4 * avert - 2.6 * check
            v.blink = (0.10 ..< 0.22).contains(t) ? 1 : 0
        }
        v.chest *= d
        v.head *= d
        v.eyeX *= d * scale
        v.eyeY *= scale
        v.lift *= scale
        return v
    }

    static func apply(to p: inout Project, cues: [Cue]) {
        guard cues.contains(where: { ($0.shot.acting ?? "none") != "none" }),
              let head = p.bones.firstIndex(where: { $0.name == "head" }),
              let spine = p.bones.firstIndex(where: { $0.name == "spine" }),
              let root = p.bones.first(where: { $0.name == "hips" }),
              let eyes = p.layers.firstIndex(where: { $0.kind == .switchLayer && $0.tags.contains("eyes") }),
              [24, 30].contains(p.fps), p.duration.isFinite, (1...30).contains(p.duration) else { return }
        let rate = p.frameRate, scale = root.length / 70
        let count = Int((p.duration * rate).rounded())
        var accents = Array(repeating: Accent(), count: count)
        var streams: [Int: [Double]] = [:]
        for cue in cues {
            guard let kind = Intention(rawValue: cue.shot.acting ?? "none"), kind != .none else { continue }
            let first = Int((cue.view.start * rate).rounded()), last = Int((cue.view.last * rate).rounded())
            guard first >= 0, last < count, last - first >= 12 else { continue }
            let mark = ShortFilmDirector.actingPeak(for: cue.shot.actingTiming)
            let peak = first + Int((Double(last - first) * mark).rounded())
            let travel = cue.shot.motion == "walk" || cue.shot.motion == "run"
            let lead = min(peak - first, Int((rate * (kind == .notice ? 0.44 : 0.64)).rounded()))
            let tail = min(last - peak, Int((rate * (kind == .relief ? 1.23 : 0.96)).rounded()))
            // Leave both cut samples, including the state of a pre-existing blink, untouched.
            for f in (peak - lead + 1)..<(peak + tail) {
                let phase = Double(f - peak) / Double(f < peak ? lead : tail)
                accents[f] = sample(kind, phase: phase, d: cue.facing, scale: scale, travelling: travel)
            }
            if cue.view.direction != 0 {
                let direction = cue.view.direction
                streamer(&streams[direction, default: Array(repeating: 0, count: count)], first: first, last: last, d: Double(direction),
                         root: root.anim, accents: accents, rate: rate, scale: scale)
            }
        }

        // A fresh film has at most 900 samples. Only touched channels are baked; preserving each
        // frame of the underlying animation avoids a new ease curve bleeding past a cut or a
        // scale change into the gait solve. Keep holds and straight sections sparse for editing.
        func merge(_ track: inout Track, _ transform: (Double, Accent) -> Double) {
            var changed = false
            let values = accents.indices.map { f -> Double in
                let base = track.value(at: Double(f) / rate)
                let value = transform(base, accents[f])
                changed = changed || abs(base - value) > 1e-9
                return value
            }
            if changed { track.keys = keys(values, rate: rate, discrete: track.isDiscrete) }
        }
        merge(&p.bones[spine].anim.rotation) { $0 + $1.chest }
        merge(&p.bones[head].anim.rotation) { $0 + $1.head - $1.chest }
        merge(&p.bones[head].anim.y) { $0 + $1.lift }
        // Existing eye lines (a star partner or the think action) must stay inside the visor.
        let reach = 7.5 * scale
        func gaze(_ base: Double, _ delta: Double) -> Double {
            guard delta != 0 else { return base }
            // Never pull an existing look back just to satisfy a new offset's limit.
            let limit = max(reach, abs(base))
            return max(-limit, min(limit, base + delta))
        }
        merge(&p.layers[eyes].anim.x) { gaze($0, $1.eyeX) }
        merge(&p.layers[eyes].anim.y) { gaze($0, $1.eyeY) }
        // Replace the automatic blink only in a reaction's own interval: a random
        // background blink during a directed double-take can obscure its actual look.
        merge(&p.layers[eyes].anim.switchIndex) { $1.blink ?? $0 }
        if let hand = p.layers.firstIndex(where: { $0.kind == .switchLayer && $0.name == "hand_left" }),
           let fist = p.layers[hand].childIDs.firstIndex(where: { p.layer($0)?.name == "hand_fist" }) {
            merge(&p.layers[hand].anim.switchIndex) { $1.fist && $0 == 0 ? Double(fist) : $0 }
        }
        for d in [-1, 1] {
            guard let angles = streams[d] else { continue }
            // The spine's local +x is up. The knot is (-33,-150) in the hip-centred hero art,
            // 80 units up and 33 units behind the spine pivot. A reflected view uses its own pin.
            var pin = Bone(name: scarfName(d), parentID: p.bones[spine].id,
                           head: Vec2(80, -33 * Double(d)) * scale,
                           length: 82 * scale, restAngle: d > 0 ? -90 : 90,
                           colorHex: "#DE6145", tags: ["scarf", "secondary"])
            pin.anim.rotation.keys = keys(angles, rate: rate, discrete: false)
            p.bones.append(pin)
        }
    }

    private static func keys(_ values: [Double], rate: Double, discrete: Bool) -> [Keyframe] {
        var result: [Keyframe] = []
        for i in values.indices {
            if i > 0 {
                if discrete && values[i] == values[i - 1] { continue }
                if !discrete && i + 1 < values.count &&
                    abs(values[i - 1] + values[i + 1] - 2 * values[i]) < 1e-10 { continue }
            }
            result.append(Keyframe(time: Double(i) / rate, value: values[i], easing: .linear))
        }
        return result
    }

    static func scarfName(_ direction: Int) -> String { direction > 0 ? "scarf_right" : "scarf_left" }

    /// A damped pin driven by the *actual* root travel, body weight transfer and a delayed
    /// shoulder response. No playback state: reversing or scrubbing evaluates identical keys.
    private static func streamer(_ angles: inout [Double], first: Int, last: Int, d: Double,
                                 root: BoneAnimation, accents: [Accent], rate: Double, scale: Double) {
        var angle = 0.0, velocity = 0.0
        let dt = 1 / rate
        for f in first...last {
            let t = Double(f) / rate
            let from = max(Double(first) / rate, t - 0.12)
            let dx = abs(root.x.value(at: t) - root.x.value(at: from)) / scale
            let dy = (root.y.value(at: t) - root.y.value(at: from)) / scale
            let wind = 2.2 * sin(t * 6.4) + 1.7 * sin(t * 10.9 + 0.6)
            let lag = accents[max(first, f - 3)].chest - accents[f].chest
            let target = d * (wind + min(10, dx * 0.39) + max(-8, min(8, dy * 0.92))) + 1.3 * lag
            velocity += (150 * (target - angle) - 13 * velocity) * dt
            angle += velocity * dt
            let fade = smooth(Double(min(f - first, last - f)) / (rate * 0.22))
            angles[f] = max(-16, min(16, angle)) * fade
        }
    }
}
