import Foundation

/// Hardware adapters cross this boundary with *numbers*, never camera frames,
/// a face mesh, an audio buffer, a face identifier, or a filesystem reference.
enum FacePerformance {
    enum Source: String, CaseIterable, Identifiable {
        case face, microphone, pad, touch
        var id: String { rawValue }
        var title: String {
            switch self {
            case .face: return "面捕"
            case .microphone: return "音量"
            case .pad: return "手柄"
            case .touch: return "触控"
            }
        }
    }

    enum Issue: LocalizedError {
        case bounds, duplicate, binding, noSignal, interrupted, stale, budget, timeline
        var errorDescription: String? {
            switch self {
            case .bounds: return "采样值、片长、名称或时间超出范围。"
            case .duplicate: return "已有同名动作或引用。请换个名称，原有表演未被覆盖。"
            case .binding: return "请检查绑定。不要使用同名歧义、换稿轨、已静音、IK 求解、受控换图或引用中的目标。"
            case .noSignal: return "没有足够的连续有效采样。请保持信号稳定并重新录制。"
            case .interrupted: return "追踪中断或时钟跳变。未写入，重新校准后再试。"
            case .stale: return "工程或时间线已改变。没有写入，请重新开始。"
            case .budget: return "已达到采样、动作或引用数量上限。"
            case .timeline: return "不支持此工程帧率、位置或片长。"
            }
        }
    }

    /// Roll is expressed in degrees. Look coordinates are signed and normalized;
    /// eye closure, jaw and smile are 0...1. A pad button can trigger a real action.
    struct Signal: Equatable {
        var roll = 0.0, horizontal = 0.0, vertical = 0.0
        var blink = 0.0, jaw = 0.0, smile = 0.0
        var trigger = false
        var padDial: Double?
        var valid: Bool {
            (padDial.map { (-1...1).contains($0) } ?? true) && (-180.0...180.0).contains(roll) && (-1.0...1.0).contains(horizontal) &&
            (-1.0...1.0).contains(vertical) && (0.0...1.0).contains(blink) &&
            (0.0...1.0).contains(jaw) && (0.0...1.0).contains(smile)
        }

        /// Measures only the envelope. Do not pass a buffer to a task or retain
        /// the microphone samples. 0 dBFS maps to 1 and the gate maps to zero.
        static func envelope(rms: Double, gateDB: Double = -48) -> Signal {
            guard rms.isFinite, rms > 0, (-90.0 ... -15.0).contains(gateDB) else { return .init() }
            let db = 20 * log10(rms)
            return Signal(jaw: min(1, max(0, (db - gateDB) / (-8 - gateDB))))
        }

        static func pad(horizontal: Double, vertical: Double, rotation: Double,
                        jaw: Double, blink: Bool, smile: Bool, trigger: Bool) -> Signal {
            func axis(_ x: Double) -> Double {
                guard x.isFinite else { return 0 }
                let f = max(0, min(1, (abs(x) - 0.12) / 0.88))
                return x < 0 ? -f : f
            }
            return Signal(roll: 40 * axis(rotation), horizontal: axis(horizontal), vertical: -axis(vertical),
                          blink: blink ? 1 : 0, jaw: jaw.isFinite ? max(0, min(1, jaw)) : 0,
                          smile: smile ? 1 : 0, trigger: trigger)
        }

        func relative(to neutral: Signal, gain: Double, mirror: Bool) throws -> Signal {
            guard valid, neutral.valid, (0.25...3.0).contains(gain) else { throw Issue.bounds }
            func positive(_ x: Double, _ base: Double) -> Double {
                min(1, max(0, (x-base) / max(0.2, 1-base) * gain))
            }
            let sign = mirror ? -1.0 : 1.0
            let angle = (roll - neutral.roll + 540).truncatingRemainder(dividingBy: 360) - 180
            return Signal(roll: sign * max(-65, min(65, angle * gain)),
                          horizontal: sign * max(-1, min(1, (horizontal-neutral.horizontal) * gain)),
                          vertical: max(-1, min(1, (vertical-neutral.vertical) * gain)),
                          blink: positive(blink, neutral.blink), jaw: positive(jaw, neutral.jaw),
                          smile: positive(smile, neutral.smile), trigger: trigger,
                          padDial:padDial.map { max(-1,min(1,$0 * gain)) })
        }

        func mix(_ other: Signal, _ u: Double) -> Signal {
            let f = min(1, max(0, u))
            func blend(_ a: Double, _ b: Double) -> Double { a + f * (b-a) }
            return Signal(roll: blend(roll,other.roll), horizontal: blend(horizontal,other.horizontal),
                          vertical: blend(vertical,other.vertical), blink: blend(blink, other.blink),
                          jaw: blend(jaw,other.jaw), smile: blend(smile,other.smile),
                          trigger: f >= 1 ? other.trigger : trigger,
                          padDial:other.padDial.map { blend(padDial ?? $0,$0) })
        }
    }

    /// One ephemeral assignment per camera session. Initial horizontal order
    /// is used exactly once; frame order and crossing actors never reassign a
    /// track. These tokens and positions are not Codable or stored in clips.
    struct FaceRoster {
        private var ids: [UUID] = []
        mutating func assign(_ faces: [(id: UUID, x: Double, signal: Signal?)], count: Int) throws -> [Signal?] {
            guard (1...4).contains(count), faces.count <= count,
                  Set(faces.map { $0.id }).count == faces.count,
                  faces.allSatisfy({ $0.x.isFinite }) else { throw Issue.interrupted }
            if ids.isEmpty {
                guard faces.count == count else { return Array(repeating: nil, count: count) }
                ids = faces.sorted {
                    $0.x == $1.x ? $0.id.uuidString < $1.id.uuidString : $0.x < $1.x
                }.map { $0.id }
            }
            guard ids.count == count, faces.allSatisfy({ ids.contains($0.id) }) else { throw Issue.interrupted }
            return ids.map { id in faces.first(where: { $0.id == id })?.signal }
        }
    }

    struct Sample { let time: Double; let value: Signal }
    struct Route: Equatable {
        var source: Source = .face
        var head, eyes, mouth, dial, button: UUID?
        var eyeOpen = 0, eyeClosed = 1
        var mouthClosed = 0, mouthSmall = 1, mouthOpen = 2, mouthWide = 3, mouthSmile = 4
        var gaze = true
        var dialMin = 0.0, dialMax = 45.0
        var gain = 1.0, smoothing = 0.05, mirror = false
        var dialInput: AudioArrangement.Dial.Input?
        var threshold = 0.0
        var buttonSource: AudioArrangement.Dial.Button = .X
        var microphoneGate: Double { dialInput == .level ? threshold : -48 }
        func drive(_ value: Signal) -> Double {
            guard source == .pad, let input = dialInput, let v = value.padDial else { return value.jaw }
            switch input {
            case .level: return value.jaw
            case .leftTrigger,.rightTrigger: return min(1,max(0,v))
            default:
                let sign = mirror && (input == .leftX || input == .rightX) ? -1.0 : 1.0
                return 0.5 + sign * 0.5 * v
            }
        }
        var hasControl: Bool { head != nil || eyes != nil || mouth != nil || dial != nil }

        mutating func mapMouth(_ layer: Layer?, project: Project) {
            mouth = layer?.id
            let last = max(0, (layer?.childIDs.count ?? 1) - 1)
            func child(_ token: String, _ fallback: Int) -> Int {
                layer?.childIDs.firstIndex(where: { project.layer($0)?.name.lowercased() == "mouth_" + token }) ?? min(last, fallback)
            }
            mouthClosed = child("closed", 0)
            mouthSmall = child("small", 1)
            mouthOpen = child("open", 2)
            mouthWide = child("wide", 3)
            mouthSmile = child("smile", 4)
        }
        mutating func mapEyes(_ layer: Layer?, project: Project) {
            eyes = layer?.id
            eyeOpen = layer?.childIDs.firstIndex(where: { project.layer($0)?.name.lowercased() == "eyes_open" }) ?? 0
            eyeClosed = layer?.childIDs.firstIndex(where: { project.layer($0)?.name.lowercased() == "eyes_closed" }) ?? 1
        }
        static func suggested(_ p: Project, source: Source = .face) -> Route {
            var route = Route(source: source)
            let picker: (String) -> Layer? = { token in
                let candidates = p.layers.filter {
                    $0.kind == .switchLayer && ($0.tags.contains(token) || $0.name.lowercased() == token) &&
                    $0.childIDs.count >= 2 && !CelExposure.isTrack($0)
                }
                return candidates.count == 1 ? candidates[0] : nil
            }
            if source != .microphone {
                let heads = p.bones.filter { $0.tags.contains("head") || $0.name.lowercased() == "head" }
                route.head = heads.count == 1 ? heads[0].id : nil
                route.mapEyes(picker("eyes"), project: p)
            }
            route.mapMouth(picker("mouth"), project: p)
            return route
        }

        func validate(in p: Project) throws {
            if let input = dialInput {
                guard input == .level ? (source == .microphone && (-90 ... -15).contains(threshold)) :
                         (source == .pad && (0...0.5).contains(threshold)) else { throw Issue.binding }
            }
            guard hasControl, head == nil || head != dial, eyes == nil || eyes != mouth,
                  source != .microphone || (eyes == nil && head == nil),
                  source == .pad || source == .touch || button == nil,
                  (0.25...3.0).contains(gain), (0.0...0.3).contains(smoothing),
                  (-360.0...360.0).contains(dialMin), (-360.0...360.0).contains(dialMax),
                  dial == nil || dialMin != dialMax else { throw Issue.binding }
            for id in [head,dial].compactMap({ $0 }) {
                guard let b = p.bone(id), !b.anim.rotation.isMuted,
                      !b.isIKTarget, b.ikTargetID == nil, !p.chainOwnsRotation(id),
                      !p.bones.contains(where: { $0.parentID == id && $0.ikTargetID != nil }),
                      !p.linkedSceneList.contains(where: { $0.bones.values.contains(id) }),
                      p.bones.filter({ $0.id == id }).count == 1 else { throw Issue.binding }
            }
            for id in [eyes,mouth].compactMap({ $0 }) {
                guard let layer = p.layer(id), layer.kind == .switchLayer, !CelExposure.isTrack(layer),
                      layer.childIDs.count >= 2, layer.childIDs.count <= 256,
                      Set(layer.childIDs).count == layer.childIDs.count,
                      layer.childIDs.allSatisfy({ p.layer($0)?.parentID == id }),
                      !p.linkedSceneList.contains(where: { $0.layers.values.contains(id) }),
                      !p.smartBoneList.contains(where: { smart in
                          smart.enabled && smart.targets.contains { $0.kind == .layerSwitch && $0.targetID == id }
                      }) else { throw Issue.binding }
                let indices = id == eyes ? [eyeOpen, eyeClosed] : [mouthClosed,mouthSmall,mouthOpen,mouthWide,mouthSmile]
                guard indices.allSatisfy({ layer.childIDs.indices.contains($0) }),
                      id != eyes || (eyeOpen != eyeClosed && (!gaze || (!layer.anim.x.isMuted && !layer.anim.y.isMuted))),
                      id != mouth || mouthClosed != mouthWide else { throw Issue.binding }
            }
            if let button {
                guard let action = p.actionList.first(where: { $0.id == button }),
                      action.hasTargets(in: p), action.duration.isFinite, action.duration > 0, action.duration <= 120
                else { throw Issue.binding }
            }
        }
    }

    /// Physical measurements are ephemeral. This buffer/draft can only live in
    /// memory. Projects contain the ordinary editable actions below instead.
    struct Recorder {
        let route: Route
        let neutral: Signal
        private(set) var samples: [Sample] = []
        static let maximum = 30.0
        init(route: Route, neutral: Signal = Signal()) {
            self.route = route; self.neutral = neutral
        }
        @discardableResult
        mutating func append(_ raw: Signal, at t: Double) throws -> Signal {
            guard t.isFinite, (0.0...Self.maximum).contains(t), samples.count < 7201 else { throw Issue.budget }
            let adjusted = try raw.relative(to: neutral, gain: route.gain, mirror: route.mirror)
            guard let previous = samples.last else {
                guard t == 0 else { throw Issue.interrupted }
                samples.append(Sample(time: 0, value: adjusted))
                return adjusted
            }
            guard t > previous.time, t-previous.time <= 0.25 else { throw Issue.interrupted }
            let alpha = route.smoothing > 0 ? 1 - exp(-(t-previous.time) / route.smoothing) : 1
            var filtered = previous.value.mix(adjusted, alpha)
            // Don't turn a short blink or button edge into a missing event.
            filtered.blink = adjusted.blink
            filtered.trigger = adjusted.trigger
            samples.append(Sample(time: t, value: filtered))
            return filtered
        }

        fileprivate mutating func truncate(through end: Double) throws {
            guard let first = samples.firstIndex(where: { $0.time >= end }), first > 0 else { throw Issue.noSignal }
            let before = samples[first - 1], after = samples[first]
            samples.removeSubrange(first...)
            let fraction = (end - before.time) / (after.time - before.time)
            samples.append(Sample(time: end, value: before.value.mix(after.value, fraction)))
        }
    }

    /// The last common instant of several independently polled sources. Never
    /// extrapolate a missing end sample or run the input filter a second time.
    static func prefix(_ original: Recorder, through end: Double) throws -> Recorder {
        guard let last = original.samples.last, end.isFinite, end >= 0.1, end <= last.time else { throw Issue.noSignal }
        var result = original
        try result.truncate(through: end)
        return result
    }

    /// One live rehearsal, without any dependency on camera or UI frameworks.
    /// Times must be monotonic boot-clock seconds. A long gap invalidates a
    /// recording; a gap during rehearsal instead invalidates face calibration.
    struct Rehearsal {
        let route: Route
        private var neutral = Signal()
        private var raw: Signal?
        private var lastTime: Double
        private var lastTick: Double
        private var filtered: Signal?
        private var started: Double?
        private var buttonHeld = false
        private(set) var lastButton: Double?
        private(set) var recording: Recorder?
        private(set) var calibrated = false
        var ready: Bool { raw != nil }
        var canRecord: Bool { ready && (calibrated || route.source != .face) && recording == nil }
        var elapsed: Double { recording?.samples.last?.time ?? 0 }
        var value: Signal { filtered ?? .init() }

        init(route: Route, now: Double) {
            self.route = route
            lastTime = now
            lastTick = now
        }

        mutating func calibrate(at now: Double) throws {
            guard recording == nil, let raw, now >= lastTime, now-lastTime <= 0.15 else { throw Issue.noSignal }
            neutral = raw
            calibrated = true
            filtered = Signal()
        }

        mutating func begin(at now: Double) throws {
            guard canRecord, let raw, now >= lastTime, now-lastTime <= 0.15 else { throw Issue.noSignal }
            var take = Recorder(route: route, neutral: neutral)
            filtered = try take.append(raw, at: 0)
            recording = take
            started = now
            lastButton = raw.trigger ? now : nil
            buttonHeld = raw.trigger
        }

        func complete(at now: Double) throws -> Recorder {
            guard let recording, now >= lastTime, now-lastTime <= 0.25 else { throw Issue.interrupted }
            return recording
        }

        /// Return false at the length cap so the presenter can open review.
        /// Missing hardware frames do not become duplicate samples.
        mutating func receive(_ input: Signal?, at now: Double) throws -> Bool {
            guard now.isFinite, now >= lastTick else { throw Issue.interrupted }
            lastTick = now
            let dt = now-lastTime
            if dt > 0.25 {
                guard recording == nil else { throw Issue.interrupted }
                raw = nil; filtered = nil; calibrated = false; neutral = Signal()
                lastButton = nil; buttonHeld = false
            }
            guard dt < 12 else { throw Issue.noSignal }
            if let started, now - started > Recorder.maximum { return false }
            guard let input, dt > 0 else { return true }
            if route.source == .face && raw == nil { neutral = input }
            if let started {
                if now <= started { return true }
                filtered = try recording?.append(input, at: now-started)
            } else {
                let adjusted = try input.relative(to: neutral, gain: route.gain, mirror: route.mirror)
                let alpha = route.smoothing > 0 ? 1 - exp(-dt/route.smoothing) : 1
                filtered = filtered?.mix(adjusted, alpha) ?? adjusted
                filtered?.blink = adjusted.blink
                filtered?.trigger = adjusted.trigger
            }
            if input.trigger && !buttonHeld { lastButton = now }
            buttonHeld = input.trigger
            raw = input
            lastTime = now
            return true
        }
    }

    struct Draft {
        let project: Project
        let base: Project
        let clipID: UUID
        let start: Double
        let duration: Double
        let frames: Int
        let keyCount: Int
        let triggers: Int
    }

    static func eyeRadius(_ p: Project, _ r: Route) -> Double {
        guard r.gaze, let id = r.eyes else { return 0 }
        let width = max(0, min(300, p.layer(id)?.childIDs.compactMap({ p.layer($0)?.bounds.width }).max() ?? 80))
        return max(1, min(20, width * 0.065))
    }

    private static func headed(_ radius: Double, _ s: Signal, _ r: Route, _ t: Double,
                               _ clip: inout ActionClip) {
        func key(_ value: Double, _ track: inout Track) {
            if track.isDiscrete {
                if track.keys.isEmpty { track.defaultValue = value }
                if track.keys.last?.value == value { return }
            }
            track.keys.append(Keyframe(time: t, value: value, easing: .linear))
        }
        if let id = r.head {
            var bone = clip.bones.removeValue(forKey: id) ?? BoneAnimation()
            key(s.roll, &bone.rotation)
            clip.bones[id] = bone
        }
        if let id = r.dial {
            var bone = clip.bones.removeValue(forKey: id) ?? BoneAnimation()
            key(r.dialMin + (r.dialMax-r.dialMin) * r.drive(s), &bone.rotation)
            clip.bones[id] = bone
        }
        if let id = r.eyes {
            var eyes = clip.layers.removeValue(forKey: id) ?? LayerAnimation()
            if r.gaze {
                key(s.horizontal * radius, &eyes.x)
                key(s.vertical * radius * 0.75, &eyes.y)
            }
            key(Double(s.blink >= 0.48 ? r.eyeClosed : r.eyeOpen), &eyes.switchIndex)
            clip.layers[id] = eyes
        }
        if let id = r.mouth {
            var mouth = clip.layers.removeValue(forKey: id) ?? LayerAnimation()
            let index: Int
            if s.smile > 0.5 && s.jaw < 0.42 { index = r.mouthSmile }
            else if s.jaw > 0.65 { index = r.mouthWide }
            else if s.jaw > 0.32 { index = r.mouthOpen }
            else if s.jaw > 0.105 { index = r.mouthSmall }
            else { index = r.mouthClosed }
            key(Double(index), &mouth.switchIndex)
            clip.layers[id] = mouth
        }
    }

    /// Preview uses the exact same asset/pose route as a committed action but
    /// never mutates the document or its history. Call validate before starting.
    static func live(in p: Project, route: Route, signal: Signal, at t: Double,
                     activeButtonAt time: Double? = nil) throws -> Project {
        guard signal.valid, t.isFinite, t >= 0, t < 86_400 else { throw Issue.bounds }
        var project = p
        var clip = ActionClip(name: "本机排练", duration: 1, bones: [:], layers: [:])
        headed(eyeRadius(p, route), signal, route, 0, &clip)
        project.actions = project.actionList + [clip]
        var additions = [ActionInstance(clipID: clip.id, name: clip.name, start: t, duration: 1, weight: 1, repeats: 1)]
        if let time, let trigger = p.actionList.first(where: { $0.id == route.button }),
           time <= t && t <= time + trigger.duration {
            additions.append(ActionInstance(clipID: trigger.id, name: "试演动作", start: time, duration: trigger.duration, weight: 1, repeats: 1))
        }
        project.actionInstances = p.actionInstanceList + additions
        return project
    }

    @discardableResult
    static func preflight(in source: Project, route: Route, start: Double, name input: String) throws -> String {
        try route.validate(in: source)
        let name = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, name.count <= 48, name.utf8.count <= 192,
              name.rangeOfCharacter(from: .controlCharacters) == nil else { throw Issue.bounds }
        guard !source.actionList.contains(where: { $0.name.caseInsensitiveCompare(name) == .orderedSame }),
              !source.actionInstanceList.contains(where: { $0.name.caseInsensitiveCompare(name) == .orderedSame })
        else { throw Issue.duplicate }
        guard source.actionList.count < 256, source.actionInstanceList.count < 256 else { throw Issue.budget }
        guard (1...240).contains(source.fps), start.isFinite, (0.0...600.0).contains(start), start <= source.duration,
              source.duration.isFinite && source.duration > 0 else { throw Issue.timeline }
        try source.validateActionInstances()
        return name
    }

    static func prepare(in source: Project, recording: Recorder, start: Double, name input: String) throws -> Draft {
        let route = recording.route
        let name = try preflight(in: source, route: route, start: start, name: input)
        let fps = source.frameRate
        let placementFrame = Int((start * fps).rounded())
        let placement = source.frameClock.seconds(placementFrame)
        let samples = recording.samples
        guard let last = samples.last, last.time >= 0.1, samples.count >= 3 else { throw Issue.noSignal }
        let steps = max(1, Int((last.time * fps).rounded()))
        let duration = source.frameClock.seconds(steps)
        guard placement + duration <= max(source.duration, 600) else { throw Issue.timeline }
        var clip = ActionClip(name: name, duration: duration, bones: [:], layers: [:])
        let radius = eyeRadius(source, route)
        var slot = 0
        for i in 0...steps {
            let t = source.frameClock.seconds(i)
            while slot+1 < samples.count && samples[slot+1].time <= t.nextUp { slot += 1 }
            var value = samples[slot].value
            if slot+1 < samples.count {
                let next = samples[slot+1]
                value = value.mix(next.value, (t-samples[slot].time)/(next.time-samples[slot].time))
            }
            headed(radius, value, route, t, &clip)
        }
        var p = source
        try p.storeAction(clip)
        try p.linkAction(clipID: clip.id, name: name, start: placement, duration: duration)
        p.duration = max(p.duration, placement + duration)
        var triggered = 0
        if let button = route.button, let action = p.actionList.first(where: { $0.id == button }) {
            var held = false
            for sample in samples {
                if sample.value.trigger && !held {
                    guard triggered < 32 else { throw Issue.budget }
                    let buttonStart = source.frameClock.seconds(placementFrame + Int((sample.time * fps).rounded()))
                    guard buttonStart + action.duration <= max(p.duration, 600) else { throw Issue.timeline }
                    triggered += 1
                    try p.linkAction(clipID: button, name: name + " · 触发" + String(triggered),
                                     start: buttonStart, duration: action.duration)
                    p.duration = max(p.duration, buttonStart + action.duration)
                }
                held = sample.value.trigger
            }
        }
        let boneKeys = clip.bones.values.reduce(0) { $0 + $1.rotation.keys.count }
        let layerKeys = clip.layers.values.reduce(0) { $0 + $1.x.keys.count + $1.y.keys.count + $1.switchIndex.keys.count }
        return Draft(project: p, base: source, clipID: clip.id, start: placement, duration: duration,
                     frames: steps, keyCount: boneKeys + layerKeys, triggers: triggered)
    }

    static func calibrationTake() -> [Sample] {
        (0...120).map { i in
            let t = Double(i)/60
            let head = 22 * sin(t * .pi)
            let look = 0.8 * sin(t * 2 * .pi)
            let smile = (90...108).contains(i) ? 0.9 : 0
            let jaw = (30...82).contains(i) ? 0.88 * pow(sin((t-0.5) * 1.15 * .pi), 2) : 0
            return Sample(time: t, value: Signal(roll: head, horizontal: look, vertical: look * 0.3,
                                                  blink: (14...22).contains(i) ? 1 : 0, jaw: jaw, smile: smile))
        }
    }

    /// Explicit synthetic rehearsal only; no sensor permissions or live claim.
    @discardableResult
    static func demo(in p: inout Project, start: Double, name: String) throws -> Int {
        let route = Route.suggested(p, source: .touch)
        var recording = Recorder(route: route)
        for sample in calibrationTake() { try recording.append(sample.value, at: sample.time) }
        let result = try prepare(in: p, recording: recording, start: start, name: name.isEmpty ? "面捕校准" : name)
        p = result.project
        return result.keyCount
    }
}

extension FacePerformance {
    /// Validate IDs against the *current* graph each time the user opens the
    /// tool. Deleted/replaced targets never fall back to a similarly named rig.
    static func boundRoute(_ profile: AudioArrangement.Dial, in p: Project) throws -> Route {
        guard profile.valid else { throw Issue.binding }
        var route = Route(source: profile.input == .level ? .microphone : .pad)
        route.dial = profile.bone
        route.dialMin = profile.minimum; route.dialMax = profile.maximum
        route.gain = profile.gain; route.smoothing = profile.smoothing
        route.dialInput = profile.input; route.threshold = profile.threshold
        route.button = profile.action; route.buttonSource = profile.button ?? .X
        try route.validate(in:p)
        return route
    }

    /// Numeric snapshot taken by GameController. Stick zero is the midpoint of
    /// a signed dial. Analog triggers are unipolar. The mouth retains its own
    /// independent right-trigger channel even if the dial uses a thumbstick.
    struct Controller {
        typealias Button = AudioArrangement.Dial.Button
        var leftX, leftY, rightX, rightY, leftTrigger, rightTrigger: Double
        var pressed: Set<Button>

        func signal(_ route: Route?) throws -> Signal {
            let axes = [leftX,leftY,rightX,rightY]
            guard axes.allSatisfy({ (-1...1).contains($0) }), (0...1).contains(leftTrigger),
                  (0...1).contains(rightTrigger) else { throw Issue.bounds }
            let button = route?.buttonSource ?? .X
            var out = Signal.pad(horizontal:leftX,vertical:leftY,rotation:rightX,jaw:rightTrigger,
                                 blink:pressed.contains(.A),smile:pressed.contains(.B),trigger:pressed.contains(button))
            guard let route, route.source == .pad, let input = route.dialInput, input != .level else { return out }
            let gate = route.threshold
            guard (0...0.5).contains(gate) else { throw Issue.bounds }
            func scalar(_ x:Double) -> Double { max(0,(x-gate)/(1-gate)) }
            func stick(_ x:Double) -> Double { (x < 0 ? -1 : 1) * scalar(abs(x)) }
            switch input {
            case .level: throw Issue.binding
            case .leftX: out.padDial = stick(leftX)
            case .leftY: out.padDial = stick(leftY)
            case .rightX: out.padDial = stick(rightX)
            case .rightY: out.padDial = stick(rightY)
            case .leftTrigger: out.padDial = scalar(leftTrigger)
            case .rightTrigger: out.padDial = scalar(rightTrigger)
            }
            return out
        }
    }
}
