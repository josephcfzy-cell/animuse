import Foundation

public enum Easing: String, Codable, CaseIterable, Hashable {
    case linear, easeIn, easeOut, easeInOut
    case easeInBack, easeOutBack, easeInOutBack
    case easeOutElastic, easeInElastic
    case easeOutBounce, easeInBounce
    /// Bounded curves for an outgoing segment; independent of whole-track modifiers.
    case segmentNoise, segmentOscillate, segmentSmooth, segmentStep
    /// Custom cubic-bezier defined per keyframe (cp1 / cp2); falls back to easeInOut when absent.
    case bezier
    /// Cubic Hermite with zero endpoint velocities. Kept distinct from
    /// the quintic segmentSmooth used by existing animation projects.
    case smoothStep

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
        case .segmentNoise: return "段内抖动"
        case .segmentOscillate: return "段内往复"
        case .segmentSmooth: return "段内平滑"
        case .segmentStep: return "段内留格"
        case .bezier: return "Custom"
        case .smoothStep: return "三次平滑"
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
        case .segmentNoise:
            guard t > 0 && t < 1 else { return t }
            // Fixed lattice values, quintic interpolation, zero at the keys.
            // No global RNG, clock, FPS, or project order enters this curve.
            let p = t * 8
            let cell = min(7, Int(p))
            let a = Self.segmentLattice[cell], b = Self.segmentLattice[cell + 1]
            let n = a + (b - a) * Self.smoother(p - Double(cell))
            return t + 0.9 * t * (1 - t) * n
        case .segmentOscillate:
            if t < 1.0 / 3 { return Self.smoother(3 * t) }
            if t < 2.0 / 3 { return 1 - Self.smoother(3 * t - 1) }
            return Self.smoother(3 * t - 2)
        case .segmentSmooth: return Self.smoother(t)
        case .segmentStep: return t >= 1 ? 1 : 0
        case .bezier: return t
        case .smoothStep: return t*t*(3-2*t)
        }
    }

    private static let segmentLattice = [0.0, 0.78, -0.66, 0.42, -0.91, 0.84, -0.35, 0.48, 0.0]

    private static func smoother(_ x: Double) -> Double {
        x * x * x * (x * (6 * x - 15) + 10)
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

/// Non-default outgoing interpolation. Cycle stores distances to the original
/// interval, not document coordinates: moving a take and its source together
/// (or capturing it in an action) preserves the cycle's phase.
struct SegmentMotion: Codable, Hashable {
    enum Mode: String, Codable { case neighborSmooth, rangeCycle, customNoise, stagger, customBounce, customElastic }
    let mode: Mode
    let a: Double, b: Double
    let seed: Int

    static let smooth = SegmentMotion(.neighborSmooth)
    /// The count is per segment, not seconds or frames. One is the edit
    /// command to remove the overlay and is never a saved mode.
    static let staggerSteps = 2...128
    static func stagger(steps:Int) -> Self { .init(.stagger,Double(steps)) }
    var staggerCount:Int? {
        guard mode == .stagger, let count = Int(exactly:a), Self.staggerSteps.contains(count),
              b == 0, seed == 0 else { return nil }
        return count
    }
    // Bounce: a = integer rebound count, b = successive height ratio.
    // Elastic: a = first overshoot as a fraction of the authored delta,
    // b = time reversal flag (0/1). These never use the noise seed.
    static let bounceCounts = 1...12
    static func bounce(count:Int, height:Double) -> Self { .init(.customBounce,Double(count),height) }
    static func elastic(amplitude:Double, reverse:Bool) -> Self { .init(.customElastic,amplitude,reverse ? 1 : 0) }
    var isRebound:Bool { mode == .customBounce || mode == .customElastic }

    /// A normalized free fall followed by n parabolic flights. At constant
    /// acceleration the duration of a full flight is twice the drop time
    /// times sqrt(relative height). Accumulate rather than divide by 1-r:
    /// scale 1 is valid, including near-unity values.
    private func bounceValue(_ u:Double) -> Double {
        guard let count = Int(exactly:a), Self.bounceCounts.contains(count) else { return u }
        let ratio = sqrt(b)
        var total = 1.0, width = 2.0
        for _ in 0..<count { width *= ratio; total += width }
        let time = u*total
        if time <= 1 { return time*time }
        var start = 1.0, height = 1.0
        width = 2.0
        for _ in 0..<count {
            width *= ratio; height *= b
            if time <= start+width {
                let f = min(1,max(0,(time-start)/width))
                return 1-4*height*f*(1-f)
            }
            start += width
        }
        return 1
    }

    /// C1 damped lobes. Successive extrema alternate across the target
    /// with half the previous amplitude. The first peak is exact at 1/5;
    /// reversal mirrors both axes, including the overshoot.
    func reboundValue(_ u:Double) -> Double {
        guard valid, isRebound, u > 0, u < 1 else { return u }
        if mode == .customBounce { return bounceValue(u) }
        let phase = (b == 1 ? 1-u : u)*5
        let i = min(4,Int(phase))
        let f = phase-Double(i), smooth = f*f*(3-2*f)
        func extremum(_ n:Int) -> Double {
            switch n {
            case 0: return 0
            case 1: return 1+a
            case 2: return 1-0.5*a
            case 3: return 1+0.25*a
            case 4: return 1-0.125*a
            default: return 1
            }
        }
        let result = extremum(i)*(1-smooth)+extremum(i+1)*smooth
        return b == 1 ? 1-result : result
    }

    static func noise(amplitude:Double, frequency:Double, seed:Int) -> Self {
        .init(.customNoise,amplitude,frequency,seed)
    }
    static func cycle(back:Double, gap:Double) -> Self { .init(.rangeCycle,back,gap) }

    private init(_ mode:Mode, _ a:Double = 0, _ b:Double = 0, _ seed:Int = 0) {
        self.mode = mode; self.a = a; self.b = b; self.seed = seed
    }
    var valid: Bool {
        switch mode {
        case .neighborSmooth: return a == 0 && b == 0 && seed == 0
        case .stagger: return staggerCount != nil
        case .customBounce:
            guard let count = Int(exactly:a) else { return false }
            return Self.bounceCounts.contains(count) && (0.1...1).contains(b) && seed == 0
        case .customElastic: return (0.01...1).contains(a) && (b == 0 || b == 1) && seed == 0
        case .rangeCycle: return (0...86_400).contains(a) && b >= 0 && a-b >= 0.000001 && seed == 0
        case .customNoise: return (0.000001...100_000).contains(a) && (0.01...240).contains(b)
                                      && (0...2_147_483_647).contains(seed)
        }
    }
    enum CodingKeys:String,CodingKey { case mode,a,b,seed }
    init(from decoder:Decoder) throws {
        let c = try decoder.container(keyedBy:CodingKeys.self)
        self.init(try c.decode(Mode.self,forKey:.mode),try c.decode(Double.self,forKey:.a),
                  try c.decode(Double.self,forKey:.b),try c.decode(Int.self,forKey:.seed))
        guard valid else { throw DecodingError.dataCorruptedError(forKey:.mode,in:c,debugDescription:"Invalid segment motion") }
    }
    func label(at t:Double) -> String {
        switch mode {
        case .neighborSmooth: return "邻键平滑"
        case .stagger: return "阶梯错动 \(staggerCount ?? 0) 级"
        case .customBounce: return "自定义弹跳 \(Int(exactly:a) ?? 0)次 高度比\(b)"
        case .customElastic: return "自定义弹性 幅度\(a) " + (b == 1 ? "反向" : "正向")
        case .rangeCycle: return "回指循环 \(t-a)–\(t-b)秒"
        case .customNoise: return "自定义噪声 幅度\(a) 频率\(b)Hz 种子\(seed)"
        }
    }

    /// Evaluate a stationary noise field in the local *seconds* clock. Absolute
    /// channel units, rather than a percentage of the two key values, make
    /// flat holds animate as well. End caps smoothly pin both authored keys.
    func noiseValue(elapsed:Double, remaining:Double?) -> Double {
        let position = elapsed*b
        guard position > 0, let i = Int(exactly:floor(position)) else { return 0 }
        func tap(_ index:Int) -> Double {
            var rng = SeededRandom(seed:seed &+ index)
            return rng.range(-1,1)
        }
        func fade(_ v:Double) -> Double {
            let x = min(1,max(0,v))
            return x*x*x*(x*(x*6-15)+10)
        }
        let f = fade(position-Double(i))
        let field = tap(i)*(1-f)+tap(i &+ 1)*f
        let width = min(1,(elapsed+(remaining ?? 1/b))*b*0.25)
        let head = fade(position/max(1e-12,width))
        let tail = remaining.map { fade($0*b/max(1e-12,width)) } ?? 1
        return a*field*head*tail
    }

    /// Source is [start,end); no recursive evaluation and no dependence on
    /// current frame rate. Snap only floating-point drift at exact wraps.
    func sourceTime(trigger:Double, at time:Double) -> Double? {
        let width = a-b, start = max(0,trigger-a)
        guard valid, trigger+1e-9 >= a, time.isFinite, time >= trigger else { return nil }
        var phase = (time-trigger).truncatingRemainder(dividingBy:width)
        let tolerance = min(width*1e-6,8*max(trigger.ulp,time.ulp,width.ulp))
        if phase < tolerance || width-phase < tolerance { phase = 0 }
        let result = start+phase
        guard result.isFinite else { return nil }
        return min(result,(trigger-b).nextDown)
    }
}

public struct Keyframe: Codable, Hashable, Identifiable {
    public enum EditorialLabel: String, Codable, CaseIterable {
        case red, orange, green, blue, violet, cadetBlue, coral, pink, tan, turquoise, yellow
        var title: String {
            switch self {
            case .red: return "红"
            case .orange: return "橙"
            case .green: return "绿"
            case .blue: return "蓝"
            case .violet: return "紫"
            case .cadetBlue: return "军蓝"
            case .coral: return "珊瑚"
            case .pink: return "粉"
            case .tan: return "棕褐"
            case .turquoise: return "青绿"
            case .yellow: return "黄"
            }
        }
    }
    /// Visual metadata only; never participates in interpolation or visibility.
    public var editorialLabel: EditorialLabel?
    public var id: UUID
    public var time: Double
    public var value: Double
    /// Easing used when leaving this key towards the next one.
    public var easing: Easing {
        didSet { motion = nil }
    }
    /// Nil on all legacy keys. Replacing an ordinary ease explicitly exits this mode.
    var motion: SegmentMotion?
    /// Control points for `.bezier` easing (x, y in 0…1, y may overshoot).
    public var cp1: Vec2?
    public var cp2: Vec2?
    /// A slice of the original outgoing curve, for pose keys inserted without
    /// re-easing an existing move. Absent on old files and unsplit segments.
    var curveWindow: Vec2?

    public init(id: UUID = UUID(), time: Double, value: Double, easing: Easing = .easeInOut, cp1: Vec2? = nil, cp2: Vec2? = nil) {
        self.id = id; self.time = time; self.value = value; self.easing = easing; self.cp1 = cp1; self.cp2 = cp2
    }

    func baseCurve(_ u: Double) -> Double {
        if easing == .bezier, let a = cp1, let b = cp2 { return CubicBezier(cp1: a, cp2: b).value(x: u) }
        return easing.apply(u)
    }

    public func curveValue(_ u: Double) -> Double {
        guard let w = curveWindow, w.x >= 0, w.y <= 1, w.x < w.y else { return baseCurve(u) }
        if u <= 0 { return 0 }
        if u >= 1 { return 1 }
        let lo = baseCurve(w.x), span = baseCurve(w.y) - lo
        guard abs(span) > 1e-9 else { return baseCurve(u) }
        return (baseCurve(w.x + u * (w.y - w.x)) - lo) / span
    }
}

public struct Track: Codable, Hashable {
    public var defaultValue: Double
    public var isDiscrete: Bool
    public var keys: [Keyframe]
    public var modifier: TrackModifier? {
        didSet { if modifier != oldValue { noiseClockOffset = nil } }
    }
    /// A saved action samples seeded noise in the source clock, even when the
    /// first frame isn't 1/12s aligned. Nil keeps the pre-action wire format.
    var noiseClockOffset: Double?
    var muted: Bool?
    var isMuted: Bool { muted == true }

    public init(defaultValue: Double = 0, isDiscrete: Bool = false, keys: [Keyframe] = []) {
        self.defaultValue = defaultValue; self.isDiscrete = isDiscrete; self.keys = keys
    }

    public var isEmpty: Bool { keys.isEmpty }
    public var lastTime: Double { keys.last?.time ?? 0 }

    public func value(at t: Double) -> Double {
        isMuted ? defaultValue : authoredValue(at: t)
    }

    // Editorial reads (e.g. capturing a held cel into a reusable action)
    // must never replace the dormant exposure with the current mute preview.
    func authoredValue(at t: Double) -> Double {
        guard !keys.isEmpty else { return defaultValue }
        let base = sample(at: t)
        guard let mod = modifier else { return base }
        return applyModifier(mod, base: base, t: t)
    }

    private func sample(at requested: Double) -> Double {
        let last = keys.count-1
        var t = requested
        // Every cycle redirects to a strictly earlier segment. The decreasing
        // index guard also bounds malformed or recursively authored input.
        var ceiling = keys.count
        while true {
            if t < keys[0].time { return isDiscrete ? defaultValue : keys[0].value }
            guard t.isFinite else { return isDiscrete ? defaultValue : keys[last].value }
            if isDiscrete && t == keys[0].time { return keys[0].value }
            var index:Int
            if t >= keys[last].time { index = last }
            else if t == keys[0].time { index = 0 }
            else {
                // Lower bound for continuous channels, upper bound for holds:
                // retain the legacy exact-time behavior for coincident keys.
                var lo = 1, hi = last
                while lo < hi {
                    let mid = lo+(hi-lo)/2
                    if isDiscrete ? keys[mid].time <= t : keys[mid].time < t { lo = mid+1 }
                    else { hi = mid }
                }
                index = !isDiscrete && t == keys[lo].time ? lo : lo-1
            }
            let k = keys[index]
            if isDiscrete { return k.value }
            let motion = k.motion
            if let motion, motion.mode == .rangeCycle, index < ceiling,
               let source = motion.sourceTime(trigger:k.time,at:t), source < k.time {
                ceiling = index; t = source; continue
            }
            if t == k.time { return k.value }
            if index == last {
                guard let motion, motion.mode == .customNoise, motion.valid else { return k.value }
                return k.value + motion.noiseValue(elapsed:t-k.time,remaining:nil)
            }
            let next = keys[index+1], duration = next.time-k.time
            guard duration > 1e-9 else { return next.value }
            let phase = (t-k.time)/duration
            if let motion, motion.valid {
                switch motion.mode {
                case .neighborSmooth: return neighborValue(index,phase:phase)
                case .customBounce, .customElastic:
                    return k.value+(next.value-k.value)*motion.reboundValue(phase)
                case .stagger:
                    // Quantize *time*, not the value: the existing ease,
                    // handles and split window still shape each plateau.
                    // Exact rational frame boundaries can arrive a few ULP
                    // early. Never round onto the next key until its time.
                    let count = motion.a
                    let tolerance = min(1e-8, 8 * max(t.ulp,k.time.ulp,next.time.ulp) * count / duration)
                    let step = min(count-1, floor(phase*count + tolerance))
                    guard step > 0 else { return k.value }
                    return k.value + (next.value-k.value)*k.curveValue(step/count)
                case .customNoise:
                    let center = k.value+(next.value-k.value)*phase
                    return center + motion.noiseValue(elapsed:t-k.time,remaining:next.time-t)
                case .rangeCycle: break // inactive if edited before its source
                }
            }
            return k.value+(next.value-k.value)*k.curveValue(phase)
        }
    }

    /// Weighted harmonic slopes on a nonuniform clock (monotone cubic
    /// Hermite). A local extremum has zero tangent, adjoining smooth segments
    /// share the same derivative and neither can ring outside its endpoints.
    private func neighborValue(_ i:Int, phase u:Double) -> Double {
        let left = keys[i], right = keys[i+1]
        let h = right.time-left.time
        func slope(_ j:Int) -> Double {
            guard j > 0, j+1 < keys.count else { return (right.value-left.value)/h }
            let p = keys[j-1], k = keys[j], n = keys[j+1]
            let a = k.time-p.time, b = n.time-k.time
            guard a > 1e-9, b > 1e-9 else { return 0 }
            let first = (k.value-p.value)/a, last = (n.value-k.value)/b
            guard first != 0, last != 0, first.sign == last.sign else { return 0 }
            let w1 = 2*b+a, w2 = b+2*a
            let m = (w1+w2)/(w1/first+w2/last)
            return m.isFinite ? m : 0
        }
        let smooth = u*u*(3-2*u)
        let tangent = h*u*(1-u)*((1-u)*slope(i)-u*slope(i+1))
        let value = left.value+(right.value-left.value)*smooth+tangent
        return min(max(left.value,right.value),max(min(left.value,right.value),value))
    }

    private func applyModifier(_ mod: TrackModifier, base: Double, t: Double) -> Double {
        guard t.isFinite, let first = keys.first, let last = keys.last,
              last.time > first.time else { return base }
        switch mod {
        case .oscillate:
            let span = last.time - first.time
            let phase = ((t - first.time) / span).truncatingRemainder(dividingBy: 2)
            guard phase.isFinite else { return base }
            let wrapped = phase < 0 ? phase + 2 : phase
            return sample(at:first.time + (wrapped >= 1 ? 2 - wrapped : wrapped) * span)
        case .bounce(let decay):
            // Replay the key span back and forth, shrinking by `decay` every cycle.
            let span = last.time - first.time
            guard span > 0 else { return base }
            let cycle = max(0, (t - first.time)) / span
            guard cycle.isFinite else { return base }
            let whole = floor(cycle)
            let frac = cycle - whole
            // Never convert an externally sampled or down-scaled clock to
            // Int here: finite values above Int.max are valid Doubles.
            let mirrored = whole.truncatingRemainder(dividingBy:2) == 1
            let tt = first.time + (mirrored ? 1 - frac : frac) * span
            let start = sample(at: first.time)
            let v = sample(at: tt)
            // The first pass plays the keys untouched; every further pass shrinks by `decay` (continuous at cycle ends).
            let env = cycle <= 1 ? 1 : pow(max(0.05, 1 - decay), cycle - 1)
            return start + (v - start) * env
        case .noise(let amplitude, let seed):
            let offset = noiseClockOffset ?? 0
            let phase = (t + offset) * 12
            // An exact tick can land a few ULPs below the integer after
            // subtracting and restoring a placement's late start time.
            let epsilon = min(1e-8,48 * max(t.ulp, offset.ulp, phase.ulp))
            let tick = abs(phase - phase.rounded()) <= epsilon ? phase.rounded() : phase.rounded(.towardZero)
            guard let cell = Int(exactly: tick) else { return base }
            var rng = SeededRandom(seed: seed &+ cell)
            return base + rng.range(-1, 1) * amplitude
        case .smooth:
            let dt = 1.0 / 60.0
            return (sample(at: t - dt) + base * 2 + sample(at: t + dt)) / 4
        }
    }

    public func key(at t: Double, tolerance: Double = 1e-8) -> Keyframe? {
        keys.min(by: { abs($0.time - t) < abs($1.time - t) }).flatMap { abs($0.time - t) <= tolerance ? $0 : nil }
    }

    /// Authoring is timestamp-exact, not display-refresh dependent. A 1/60 s
    /// radius silently deleted adjacent frames at 60–120 Hz. Pointer hit
    /// testing can still request a larger explicit tolerance via key(at:).
    public mutating func setKey(time: Double, value: Double, easing: Easing = .easeInOut, cp1: Vec2? = nil, cp2: Vec2? = nil) {
        guard time.isFinite, value.isFinite, time >= 0, time < 1_000_000 else { return }
        if let i = keys.firstIndex(where: { abs($0.time - time) <= 1e-8 }) {
            keys[i].value = value
            keys[i].easing = easing
            keys[i].curveWindow = nil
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
        if let i = keys.firstIndex(where: { $0.id == id }) { keys[i].easing = easing; keys[i].curveWindow = nil }
    }

    /// Moves a key to a new time, dropping another key that already sits there.
    public mutating func retime(id: UUID, to time: Double) {
        guard time.isFinite else { return }
        guard let i = keys.firstIndex(where: { $0.id == id }) else { return }
        var k = keys[i]
        keys.remove(at: i)
        k.time = max(0, time)
        keys.removeAll { abs($0.time - k.time) <= 1e-8 }
        keys.append(k)
        keys.sort { $0.time < $1.time }
    }

    public mutating func update(id: UUID, cp1: Vec2?, cp2: Vec2?) {
        if let i = keys.firstIndex(where: { $0.id == id }) {
            if cp1 != nil || cp2 != nil { keys[i].curveWindow = nil; keys[i].motion = nil }
            if let cp1 { keys[i].cp1 = Vec2(max(0, min(1, cp1.x)), max(-1, min(2, cp1.y))) }
            if let cp2 { keys[i].cp2 = Vec2(max(0, min(1, cp2.x)), max(-1, min(2, cp2.y))) }
        }
    }

    @discardableResult
    public mutating func remove(id: UUID) -> Bool {
        if let i = keys.firstIndex(where: { $0.id == id }) {
            // Undo a split locally when adjacent windows belong to the same curve.
            if i > 0, let left = keys[i - 1].curveWindow, let right = keys[i].curveWindow,
               left.y == right.x, keys[i - 1].easing == keys[i].easing,
               keys[i - 1].cp1 == keys[i].cp1, keys[i - 1].cp2 == keys[i].cp2 {
                keys[i - 1].curveWindow = left.x == 0 && right.y == 1 ? nil : Vec2(left.x, right.y)
            }
            keys.remove(at: i)
            return true
        }
        return false
    }

    public mutating func clear() { keys.removeAll() }

    /// Shift keys in [from, to] by delta (used for trimming/retiming).
    public mutating func shift(after time: Double, by delta: Double) {
        for i in keys.indices where keys[i].time >= time { keys[i].time += delta }
        keys.sort { $0.time < $1.time }
    }
}
