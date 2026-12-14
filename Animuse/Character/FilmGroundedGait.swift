import Foundation

/// Bakes the factory rig to ordinary editor keys. Film space is y-down. During a step the
/// skeleton follows *world* footfalls, never the other way round; the camera is not read.
enum FilmGroundedGait {
    /// Bind the shoes separately from the shins so a heel can roll onto a flat sole.
    static func ensureFootBones(in p: inout Project) {
        for id in ["l", "r"] {
            guard !p.bones.contains(where: { $0.name == "foot_\(id)" }),
                  let shin = p.bones.first(where: { $0.name == "leg_\(id)_lower" }) else { continue }
            p.bones.append(Bone(name: "foot_\(id)", parentID: shin.id, head: Vec2(shin.length, 0),
                                length: shin.length * 30 / 72, restAngle: -90, colorHex: shin.colorHex,
                                tags: ["shoe", id == "l" ? "left" : "right"]))
        }
    }

    /// Endpoints are root offsets in project pixels, inclusive of the last exported frame.
    static func apply(to p: inout Project, start: Double, last: Double,
                      fromX: Double, toX: Double, running: Bool) {
        guard fromX.isFinite, toX.isFinite, last > start, let hips = p.bones.first(where: { $0.name == "hips" }),
              hips.length > 0 else { return }
        let stride = Stride(length: abs(toX - fromX) * 70 / hips.length, duration: last - start, run: running)
        bake(&p, start: start, last: last, direction: toX < fromX ? -1 : 1, fromX: fromX, stride: stride)
    }

    /// Keep the same profile through a reaction cut. Don't replace the directed head, gaze,
    /// hand switch, voice, or the existing gesture's timing with a new walk cycle.
    static func stageProfile(in p: inout Project, start: Double, last: Double, direction: Int, motion: String) {
        bake(&p, start: start, last: last, direction: direction < 0 ? -1 : 1, fromX: 0, stride: nil, motion: motion)
    }

    private static func smooth(_ value: Double) -> Double {
        let u = min(1, max(0, value))
        return u * u * (3 - 2 * u)
    }

    // Work in the factory's unscaled, forward-facing coordinates, then reflect the entire
    // solution (including which way BOTH knees bend) when crossing to screen left.
    private static let ground = 166.0
    private struct Shoe {
        var ankle: Vec2
        var pitch: Double

        /// Pin one end of the sole as the ankle rotates around it. The contact points
        /// match the flat segment of the profile shoe, not its rounded outer silhouette.
        init(mark: Double, pitch: Double = 0) {
            let edge = pitch < 0 ? -14.0 : 30.0
            ankle = Vec2(mark + edge, ground) - Vec2(edge, 18).rotated(by: pitch * Angle.deg2rad)
            self.pitch = pitch
        }

        var contact: Vec2 {
            let edge = pitch < 0 ? -14.0 : 30.0
            return ankle + Vec2(edge, 18).rotated(by: pitch * Angle.deg2rad)
        }
    }

    private struct Stride {
        let length: Double
        let run: Bool
        let count: Int
        let step: Double
        let lead: Double
        let interval: Double
        let width: Double
        let effort: Double
        var end: Double { Double(count + 1) }

        init(length: Double, duration: Double, run: Bool) {
            self.run = run
            self.length = length
            let target = run ? 89.0 : 76.0
            // A short move gets fewer, smaller steps; never spin fixed-period feet in place.
            count = max(1, Int((length / target).rounded()), Int(ceil(length / (run ? 106 : 91))))
            step = length / Double(count)
            width = min(10, step * 0.19)
            effort = min(1, step / (target * 0.81))
            let room = max(duration * 0.86, duration - (run ? 0.23 : 0.32))
            interval = min(room / Double(count + 1), run ? 0.48 : 0.74)
            lead = min(0.40, (duration - interval * Double(count + 1)) * 0.34)
        }

        /// q counts alternating weight transfers. One foot pushes off, the other lands.
        /// The final transfer brings the trailing foot in, rather than snapping to rest.
        func phase(_ t: Double) -> Double {
            let q = min(end, max(0, (t - lead) / interval))
            return q + 0.021 * sin(.pi * q)  // slight long/short tempo; contacts stay on beat
        }

        func root(_ phase: Double) -> Double {
            // The pelvis moves over the supporting foot before toe-off. Shift phase, not
            // distance: smooth starts and stops stay monotonic even in the last half step.
            let q = phase + (run ? 0.30 : 0.14) * smooth(phase / 1.15) * smooth((end - phase) / 1.15)
            if q < 1 { return step * 0.5 * q * q }
            if q > end - 1 { return length - step * 0.5 * (end - q) * (end - q) }
            return step * (q - 0.5)
        }

        func envelope(_ q: Double) -> Double {
            effort * smooth(q / 0.87) * smooth((end - q) / 1.03)
        }

        /// Odd numbered strikes belong to the near limb. Both feet start and finish
        /// at separate marks. For a walk support overlaps; in a run it gives way to flight.
        func shoe(_ q: Double, near: Bool) -> Shoe {
            let first = near ? 1 : 2
            let strike = first + 2 * Int(floor((q - Double(first)) / 2))
            let next = strike + 2
            let initial = strike <= 0
            let mark = initial ? (near ? -width : width) :
                (strike == count ? length + width : (strike > count ? length - width : step * Double(strike)))
            let phase = q - Double(strike)
            let heel = (run ? -5.0 : -11.5) * effort
            let toe = (run ? 28.0 : 24.0) * effort
            let touchdown = strike > count ? 0 : heel
            if !initial && phase < 0.20 {
                return Shoe(mark: mark, pitch: touchdown * (1 - smooth(phase / 0.20)))
            }
            if strike >= count { return Shoe(mark: mark) }
            let takeoff = strike < 0 ? 1.19 : (run ? 0.74 : 1.18)
            let peel = strike < 0 ? 1.01 : (run ? 0.51 : 0.938)
            let roll = toe * (strike < 0 ? 0.64 : 1)
            if phase <= takeoff {
                return Shoe(mark: mark, pitch: roll * smooth((phase - peel) / (takeoff - peel)))
            }
            let u = (phase - takeoff) / (2 - takeoff)
            let closing = next > count
            let nextMark = closing ? length - width : (next == count ? length + width : step * Double(next))
            let origin = Shoe(mark: mark, pitch: roll)
            let target = Shoe(mark: nextMark, pitch: closing ? 0 : heel)
            // Fold the knee early; then bring the heel forward and present it for contact.
            let pitch = roll + (target.pitch - roll) * smooth((u - 0.22) / 0.68)
                + effort * (run ? 26 : 8) * sin(.pi * min(1, u / 0.56))
            let arc = sin(.pi * u)
            let advance = smooth(u - (run ? 0.125 : 0.074) * arc)
            var foot = origin
            foot.pitch = pitch
            foot.ankle = origin.ankle.lerp(target.ankle, advance)
            let height = (run ? 43.0 : 16.0) * effort * (initial || closing ? 0.71 : 1.0)
            foot.ankle.y -= height * arc * (1 + 0.35 * cos(.pi * u))
            // Respect the sole even on a tiny, heavily foreshortened step.
            foot.ankle.y = min(foot.ankle.y, Shoe(mark: 0, pitch: pitch).ankle.y - 2 * arc * effort)
            return foot
        }
    }

    /// A track extrapolates its first and last keys. Preserve the sample on each
    /// neighbouring frame so inserting a profile in the middle can't pose another shot.
    private struct Window {
        let start, last, duration, dt: Double
        var times: [Double] {
            let frames = max(1, Int(((last - start) / dt).rounded()))
            return (0...frames).map { $0 == frames ? last : start + Double($0) * dt }
        }

        func replace(_ track: inout Track, _ values: [Double]) {
            let eps = 1e-7
            var keys = track.keys.filter { $0.time < start - eps }
            let after = track.keys.filter { $0.time > last + eps }
            if start >= dt - eps && (keys.last?.time ?? -1) < start - dt - eps {
                let t = max(0, start - dt)
                keys.append(Keyframe(time: t, value: track.value(at: t), easing: .linear))
            }
            for i in values.indices {
                // Collapse holds and straight segments but never approximate an IK sample.
                if i > 0 && i < values.count - 1 &&
                    abs(values[i - 1] + values[i + 1] - 2 * values[i]) < 1e-10 { continue }
                let t = i == values.count - 1 ? last : start + Double(i) * dt
                keys.append(Keyframe(time: t, value: values[i], easing: .linear))
            }
            if last + dt < duration - eps && (after.first?.time ?? .infinity) > last + dt + eps {
                let t = last + dt
                keys.append(Keyframe(time: t, value: track.value(at: t), easing: .linear))
            }
            track.keys = keys + after
        }
    }

    private struct Frame {
        var x, y, pelvis, chest, gaze: Double
        var effort, swing, lag: Double
        var shoes: [Shoe]
    }

    private static func frame(at time: Double, stride: Stride?, root: BoneAnimation, spine: BoneAnimation,
                              start: Double, fromX: Double, d: Double, scale: Double) -> Frame {
        guard let stride else {
            let hips = root.rotation.value(at: time)
            return Frame(x: root.x.value(at: time), y: root.y.value(at: time), pelvis: hips,
                         chest: hips + spine.rotation.value(at: time), gaze: 0, effort: 0, swing: 0,
                         lag: 0, shoes: [Shoe(mark: -10), Shoe(mark: 10)])
        }
        let q = stride.phase(time - start)
        let effort = stride.envelope(q)
        let run = stride.run
        let position = stride.root(q)
        let swing = -cos(.pi * (q - 0.062)) * effort
        let lag = -cos(.pi * (q - 0.17)) * effort
        let compression = cos(2 * .pi * (q - (run ? 0.264 : 0.145)))
        let shoes = [stride.shoe(q, near: true), stride.shoe(q, near: false)]
        var drop = effort * (run ? 5 + 17 * compression : 4 + 4 * compression)
        for i in shoes.indices {
            let ankle = shoes[i].ankle
            let dx = ankle.x - position - hipOffset(i, swing)
            // A soft reach limit yields to the furthest foot instead of stretching the leg
            // or pulling a planted toe off its mark. Leave a little flex at full extension.
            let lowerBound = ankle.y - sqrt(max(0, 149.35 * 149.35 - dx * dx))
            let delta = max(0, 1.4 - abs(drop - lowerBound))
            drop = max(drop, lowerBound) + delta * delta / 5.6
        }
        let pelvis = d * ((run ? 4.2 : 1.7) * effort + 1.55 * swing)
        let chest = d * ((run ? 10 : 3.8) * effort - 1.36 * lag + 0.58 * compression * effort)
        let gaze = d * (effort * (0.92 * sin(2 * .pi * (q - 0.09)) - 1.65) - 0.61 * lag)
        return Frame(x: fromX + d * position * scale, y: drop * scale,
                     pelvis: pelvis, chest: chest, gaze: gaze, effort: effort,
                     swing: swing, lag: lag, shoes: shoes)
    }

    private static func hipOffset(_ i: Int, _ swing: Double) -> Double {
        (i == 0 ? 1 : -1) * (1.6 + 2.4 * swing)
    }

    private struct Limb {
        let hip, shoulder: Vec2
        let thigh, shin, foot, upper, fore: Double
        let shadowX, shadowWidth, shadowStrength: Double
    }

    private static func solve(_ frame: Frame, index: Int, time: Double, d: Double, scale: Double,
                              fromX: Double, stride: Stride?, motion: String, bones: [Bone],
                              upper: Int, fore: Int, shin: Int) -> Limb {
        let side = index == 0 ? 1.0 : -1.0
        let run = stride?.run == true
        let offset = hipOffset(index, frame.swing)
        let hip = Vec2(d * offset, 0) - Vec2(side * 16, 0).rotated(by: frame.pelvis * Angle.deg2rad)
        let shoulder = Vec2(d * side * (2.8 - 3.3 * frame.swing) - side * 52, 0)
            .rotated(by: frame.chest * Angle.deg2rad)
        let shoe = frame.shoes[index]
        let planted = stride != nil || !["jump", "bounce", "dance"].contains(motion)
        let thigh, knee, foot: Double
        if planted {
            let position = stride == nil ? 0 : (frame.x - fromX) * d / scale
            let pivot = Vec2(position + offset, frame.y / scale)
            let angles = IK.solve(root: pivot, l1: 78, l2: 72, target: shoe.ankle, bend: -1)
            thigh = d * (angles.a * Angle.rad2deg - 90) - frame.pelvis
            knee = d * (angles.b - angles.a) * Angle.rad2deg
            foot = d * (shoe.pitch + 90 - angles.b * Angle.rad2deg)
        } else {
            // Preserve the jump/bounce/dance's own root animation and airborne timing.
            let fold = abs(bones[shin].anim.rotation.value(at: time))
            thigh = -d * (9 + fold * (index == 0 ? 0.72 : 0.37))
            knee = d * (18 + fold)
            foot = -0.78 * (thigh + knee)
        }
        let upperAngle, elbow: Double
        if stride != nil {
            let action = side * frame.swing * (index == 0 ? 1.0 : 0.94)
            upperAngle = 6 + 5 * side + (run ? 14 : 1.6) * frame.effort + (run ? 41 : 22) * action
            elbow = -17 - 3 * side - (run ? 63 : 7) * frame.effort
                + (run ? 12 : 6) * side * frame.lag
        } else {
            let lift = side * bones[upper].anim.rotation.value(at: time)
            let flex = side * bones[fore].anim.rotation.value(at: time)
            if motion == "clap" {
                let meet = smooth(flex / 95)
                upperAngle = -46 + side * 17 * (1 - meet)
                elbow = -76 - side * 15 * (1 - meet)
            } else {
                upperAngle = 6 + 5 * side + (motion == "wave" ? 1.43 : 1.18) * lift
                elbow = -17 - 3 * side + (motion == "wave" ? 0.82 : 1) * flex
            }
        }
        let restUpper = index == 0 ? 50.0 : 130.0
        let armTurn = 90 + d * upperAngle - restUpper - frame.chest
        let elbowTurn = d * elbow - bones[fore].restAngle
        let contact = shoe.contact
        let press = smooth(abs(shoe.pitch) / 24)
        let middle = shoe.ankle.x + 8
        let anchor = stride == nil ? frame.x : fromX
        let shadowX = anchor + d * scale * (middle + press * (contact.x - middle))
        let occlusion = planted ? 1 - smooth((ground - contact.y) / 22) : 0
        return Limb(hip: hip * scale, shoulder: shoulder * scale,
                    thigh: thigh, shin: knee, foot: foot, upper: armTurn, fore: elbowTurn,
                    shadowX: shadowX, shadowWidth: 1 - 0.54 * press, shadowStrength: occlusion)
    }

    private static func bake(_ p: inout Project, start: Double, last: Double, direction d: Double,
                             fromX: Double, stride: Stride?, motion: String = "") {
        guard p.fps > 0, start >= 0, last > start, last <= p.duration else { return }
        ensureFootBones(in: &p)
        func id(_ name: String) -> Int? { p.bones.firstIndex { $0.name == name } }
        guard let hips = id("hips"), let spine = id("spine"), let head = id("head") else { return }
        let scale = p.bones[hips].length / 70
        let window = Window(start: start, last: last, duration: p.duration, dt: 1 / p.frameRate)
        let times = window.times
        let samples = times.map {
            frame(at: $0, stride: stride, root: p.bones[hips].anim, spine: p.bones[spine].anim,
                  start: start, fromX: fromX, d: d, scale: scale)
        }
        if stride != nil {
            window.replace(&p.bones[hips].anim.x, samples.map(\.x))
            window.replace(&p.bones[hips].anim.y, samples.map(\.y))
            window.replace(&p.bones[hips].anim.rotation, samples.map(\.pelvis))
            window.replace(&p.bones[spine].anim.rotation, samples.map { $0.chest - $0.pelvis })
            window.replace(&p.bones[head].anim.rotation, samples.map { $0.gaze - $0.chest })
        }
        for (i, name) in ["l", "r"].enumerated() {
            guard let thigh = id("leg_\(name)_upper"), let shin = id("leg_\(name)_lower"),
                  let foot = id("foot_\(name)"), let upper = id("arm_\(name)_upper"),
                  let fore = id("arm_\(name)_fore") else { continue }
            let limb = samples.indices.map { k in
                solve(samples[k], index: i, time: times[k], d: d, scale: scale, fromX: fromX,
                      stride: stride, motion: motion, bones: p.bones, upper: upper, fore: fore, shin: shin)
            }
            window.replace(&p.bones[thigh].anim.x, limb.map(\.hip.x))
            window.replace(&p.bones[thigh].anim.y, limb.map(\.hip.y))
            window.replace(&p.bones[thigh].anim.rotation, limb.map(\.thigh))
            window.replace(&p.bones[shin].anim.rotation, limb.map(\.shin))
            window.replace(&p.bones[foot].anim.rotation, limb.map(\.foot))
            window.replace(&p.bones[upper].anim.x, limb.map(\.shoulder.x))
            window.replace(&p.bones[upper].anim.y, limb.map(\.shoulder.y))
            window.replace(&p.bones[upper].anim.rotation, limb.map(\.upper))
            window.replace(&p.bones[fore].anim.rotation, limb.map(\.fore))
            let center = p.bones[hips].head + Vec2(0, ground * scale)
            shade(&p, near: i == 0, center: center, scale: scale, limb: limb, window: window)
        }
    }

    /// One small reusable contact per shoe. The broader ambient shadow belongs to the director.
    private static func shade(_ p: inout Project, near: Bool, center: Vec2, scale: Double,
                              limb: [Limb], window: Window) {
        let side = near ? "left" : "right"
        let index: Int
        if let existing = p.layers.firstIndex(where: { $0.tags.contains("film-contact") && $0.tags.contains(side) }) {
            index = existing
        } else {
            let art = VectorArt(shapes: [1.0, 0.75, 0.55].map { f in
                let shape = Shapes.ellipse(center: center, rx: 34 * scale * f, ry: 5 * scale * f)
                return VectorShape(fillHex: "#050A1B", commands: shape, opacity: 0.20)
            })
            var shadow = Layer(name: near ? "近脚 · 接触影" : "远脚 · 接触影", kind: .vector,
                               order: near ? -18 : -19, art: art, pivot: center, bounds: art.bounds,
                               bindingMode: .rigid, tags: ["film-contact", side])
            shadow.anim.opacity.defaultValue = 0
            index = p.layers.count
            p.layers.append(shadow)
        }
        window.replace(&p.layers[index].anim.x, limb.map(\.shadowX))
        window.replace(&p.layers[index].anim.scaleX, limb.map(\.shadowWidth))
        window.replace(&p.layers[index].anim.opacity, limb.map(\.shadowStrength))
    }
}
