import Foundation

public enum Easing: String, Codable, CaseIterable, Hashable {
    case linear, easeIn, easeOut, easeInOut
    case easeInBack, easeOutBack, easeInOutBack
    case easeOutElastic, easeInElastic
    case easeOutBounce, easeInBounce
    /// Custom cubic-bezier defined per keyframe (cp1 / cp2); falls back to easeInOut when absent.
    case bezier

    public var displayName: String {
        switch self {
        case .linear: return "Linear"
        case .easeIn: return "Ease In"
        case .easeOut: return "Ease Out"
        case .easeInOut: return "Ease In-Out"
        case .easeInBack: return "Back In"
        case .easeOutBack: return "Back Out"
        case .easeInOutBack: return "Back In-Out"
        case .easeOutElastic: return "Elastic Out"
        case .easeInElastic: return "Elastic In"
        case .easeOutBounce: return "Bounce Out"
        case .easeInBounce: return "Bounce In"
        case .bezier: return "Custom"
        }
    }

    public func apply(_ t: Double) -> Double {
        let t = max(0, min(1, t))
        switch self {
        case .linear: return t
        case .easeIn: return t * t * t
        case .easeOut: return 1 - pow(1 - t, 3)
        case .easeInOut: return t < 0.5 ? 4 * t * t * t : 1 - pow(-2 * t + 2, 3) / 2
        case .easeInBack:
            let c1 = 1.70158, c3 = c1 + 1
            return c3 * t * t * t - c1 * t * t
        case .easeOutBack:
            let c1 = 1.70158, c3 = c1 + 1
            return 1 + c3 * pow(t - 1, 3) + c1 * pow(t - 1, 2)
        case .easeInOutBack:
            let c2 = 1.70158 * 1.525
            return t < 0.5
                ? (pow(2 * t, 2) * ((c2 + 1) * 2 * t - c2)) / 2
                : (pow(2 * t - 2, 2) * ((c2 + 1) * (t * 2 - 2) + c2) + 2) / 2
        case .easeOutElastic:
            if t == 0 || t == 1 { return t }
            return pow(2, -10 * t) * sin((t * 10 - 0.75) * (2 * Double.pi / 3)) + 1
        case .easeInElastic:
            if t == 0 || t == 1 { return t }
            return -pow(2, 10 * t - 10) * sin((t * 10 - 10.75) * (2 * Double.pi / 3))
        case .easeOutBounce: return bounceOut(t)
        case .easeInBounce: return 1 - bounceOut(1 - t)
        case .bezier: return t
        }
    }

    private func bounceOut(_ t: Double) -> Double {
        let n1 = 7.5625, d1 = 2.75
        if t < 1 / d1 { return n1 * t * t }
        if t < 2 / d1 { let u = t - 1.5 / d1; return n1 * u * u + 0.75 }
        if t < 2.5 / d1 { let u = t - 2.25 / d1; return n1 * u * u + 0.9375 }
        let u = t - 2.625 / d1
        return n1 * u * u + 0.984375
    }

    public static func from(_ name: String) -> Easing {
        Easing(rawValue: name) ?? .easeInOut
    }
}

// MARK: - Keyframes

public struct Keyframe: Codable, Hashable, Identifiable {
    public var id: UUID
    public var time: Double
    public var value: Double
    /// Easing used when leaving this key towards the next one.
    public var easing: Easing
    /// Control points for `.bezier` easing (x, y in 0…1, y may overshoot).
    public var cp1: Vec2?
    public var cp2: Vec2?

    public init(id: UUID = UUID(), time: Double, value: Double, easing: Easing = .easeInOut, cp1: Vec2? = nil, cp2: Vec2? = nil) {
        self.id = id; self.time = time; self.value = value; self.easing = easing; self.cp1 = cp1; self.cp2 = cp2
    }

    public func curveValue(_ u: Double) -> Double {
        if easing == .bezier, let a = cp1, let b = cp2 { return CubicBezier(cp1: a, cp2: b).value(x: u) }
        return easing.apply(u)
    }
}

public struct Track: Codable, Hashable {
    public var defaultValue: Double
    public var isDiscrete: Bool
    public var keys: [Keyframe]
    public var modifier: TrackModifier?

    public init(defaultValue: Double = 0, isDiscrete: Bool = false, keys: [Keyframe] = []) {
        self.defaultValue = defaultValue; self.isDiscrete = isDiscrete; self.keys = keys
    }

    public var isEmpty: Bool { keys.isEmpty }
    public var lastTime: Double { keys.last?.time ?? 0 }

    public func value(at t: Double) -> Double {
        guard !keys.isEmpty else { return defaultValue }
        let base = sample(at: t)
        guard let mod = modifier else { return base }
        return applyModifier(mod, base: base, t: t)
    }

    private func sample(at t: Double) -> Double {
        if t <= keys[0].time { return isDiscrete ? defaultValue : keys[0].value }
        if t >= keys[keys.count - 1].time { return keys[keys.count - 1].value }
        if isDiscrete {
            var v = keys[0].value
            for k in keys where k.time <= t { v = k.value }
            return v
        }
        for i in 0..<(keys.count - 1) {
            let k0 = keys[i], k1 = keys[i + 1]
            if t >= k0.time && t <= k1.time {
                let span = k1.time - k0.time
                if span <= 1e-9 { return k1.value }
                let u = k0.curveValue((t - k0.time) / span)
                return k0.value + (k1.value - k0.value) * u
            }
        }
        return keys[keys.count - 1].value
    }

    private func applyModifier(_ mod: TrackModifier, base: Double, t: Double) -> Double {
        guard let first = keys.first, let last = keys.last, last.time > first.time else { return base }
        switch mod {
        case .oscillate:
            let span = last.time - first.time
            let phase = ((t - first.time) / span).truncatingRemainder(dividingBy: 2)
            let tt = first.time + (phase < 0 ? phase + 2 : phase) * (phase < 1 ? 1 : 1) * span
            let mirrored = phase >= 1
            let sampled = sample(at: mirrored ? first.time + (2 - phase) * span : tt)
            return sampled
        case .bounce(let decay):
            // Replay the key span back and forth, shrinking by `decay` every cycle.
            let span = last.time - first.time
            guard span > 0 else { return base }
            let cycle = max(0, (t - first.time)) / span
            let whole = floor(cycle)
            let frac = cycle - whole
            let mirrored = Int(whole) % 2 == 1
            let tt = first.time + (mirrored ? 1 - frac : frac) * span
            let start = sample(at: first.time)
            let v = sample(at: tt)
            // The first pass plays the keys untouched; every further pass shrinks by `decay` (continuous at cycle ends).
            let env = cycle <= 1 ? 1 : pow(max(0.05, 1 - decay), cycle - 1)
            return start + (v - start) * env
        case .noise(let amplitude, let seed):
            var rng = SeededRandom(seed: seed &+ Int(t * 12))
            return base + rng.range(-1, 1) * amplitude
        case .smooth:
            let dt = 1.0 / 60.0
            return (sample(at: t - dt) + base * 2 + sample(at: t + dt)) / 4
        }
    }

    public func key(at t: Double, tolerance: Double = 0.02) -> Keyframe? {
        keys.min(by: { abs($0.time - t) < abs($1.time - t) }).flatMap { abs($0.time - t) <= tolerance ? $0 : nil }
    }

    /// Insert or replace (within 1/60 s). Non-finite input is ignored so a bad plan cannot poison the track.
    public mutating func setKey(time: Double, value: Double, easing: Easing = .easeInOut, cp1: Vec2? = nil, cp2: Vec2? = nil) {
        guard time.isFinite, value.isFinite, time >= 0, time < 1_000_000 else { return }
        if let i = keys.firstIndex(where: { abs($0.time - time) < 1.0 / 60.0 }) {
            keys[i].value = value
            keys[i].easing = easing
            if easing == .bezier { keys[i].cp1 = cp1 ?? keys[i].cp1; keys[i].cp2 = cp2 ?? keys[i].cp2 }
            return
        }
        let k = Keyframe(time: time, value: value, easing: easing, cp1: cp1, cp2: cp2)
        if let i = keys.firstIndex(where: { $0.time > time }) {
            keys.insert(k, at: i)
        } else {
            keys.append(k)
        }
    }

    public mutating func update(id: UUID, value: Double) {
        if let i = keys.firstIndex(where: { $0.id == id }) { keys[i].value = value }
    }

    public mutating func update(id: UUID, easing: Easing) {
        if let i = keys.firstIndex(where: { $0.id == id }) { keys[i].easing = easing }
    }

    /// Moves a key to a new time, dropping another key that already sits there.
    public mutating func retime(id: UUID, to time: Double) {
        guard time.isFinite else { return }
        guard let i = keys.firstIndex(where: { $0.id == id }) else { return }
        let k = keys[i]
        keys.remove(at: i)
        keys.removeAll { abs($0.time - time) < 1.0 / 120.0 }
        keys.append(Keyframe(id: k.id, time: max(0, time), value: k.value, easing: k.easing, cp1: k.cp1, cp2: k.cp2))
        keys.sort { $0.time < $1.time }
    }

    public mutating func update(id: UUID, cp1: Vec2?, cp2: Vec2?) {
        if let i = keys.firstIndex(where: { $0.id == id }) {
            if let cp1 { keys[i].cp1 = Vec2(max(0, min(1, cp1.x)), max(-1, min(2, cp1.y))) }
            if let cp2 { keys[i].cp2 = Vec2(max(0, min(1, cp2.x)), max(-1, min(2, cp2.y))) }
        }
    }

    @discardableResult
    public mutating func remove(id: UUID) -> Bool {
        if let i = keys.firstIndex(where: { $0.id == id }) { keys.remove(at: i); return true }
        return false
    }

    public mutating func clear() { keys.removeAll() }

    /// Shift keys in [from, to] by delta (used for trimming/retiming).
    public mutating func shift(after time: Double, by delta: Double) {
        for i in keys.indices where keys[i].time >= time { keys[i].time += delta }
        keys.sort { $0.time < $1.time }
    }
}
