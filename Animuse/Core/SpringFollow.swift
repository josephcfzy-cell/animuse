import Foundation

/// Delayed FK offsets and secondary motion. This is a deterministic offline
/// bake, not a live constraint: retiming the driver does not retime the result.
/// We sample the driver's *authored* curves, not a previously solved Pose.
enum SpringFollow {
    enum Mode: String, CaseIterable {
        case position, rotation, scale, all
        var title:String {
            switch self {
            case .position: return "平移"
            case .rotation: return "旋转"
            case .scale: return "缩放"
            case .all: return "全部"
            }
        }
        var channels:[BoneProperty] {
            switch self {
            case .position: return [.x,.y]
            case .rotation: return [.rotation]
            case .scale: return [.scaleX,.scaleY]
            case .all: return [.x,.y,.rotation,.scaleX,.scaleY]
            }
        }
        var translates: Bool { self == .position || self == .all }
    }
    /// A force step on the project clock, separate from any delayed source
    /// motion. The start sample is continuous; the first affected interval
    /// begins there. At stop only the added acceleration disappears, not v.
    struct Gust: Equatable {
        var start: Int
        var stop: Int
        var extra: Double

        static func valid(_ gusts: [Self], first: Int, last: Int, mode: Mode,
                          stiffness: Double, wind: Double) -> Bool {
            if gusts.isEmpty { return true }
            guard gusts.count <= 8, mode.translates, stiffness > 0 else { return false }
            var previous = first
            for gust in gusts {
                guard previous <= gust.start, gust.start < gust.stop, gust.stop <= last,
                      gust.extra != 0, abs(gust.extra) <= 4096, abs(wind + gust.extra) <= 4096
                else { return false }
                previous = gust.stop
            }
            return true
        }
    }

    struct Settings: Equatable {
        var source: UUID
        var follower: UUID
        var mode: Mode = .all
        var first = 0
        var last = 47
        var delay = 2
        var gain = 1.0
        var mass = 1.0
        var stiffness = 144.0
        var damping = 0.7
        var wind = 0.0
        var gravity = 0.0
        var gusts: [Gust] = []

        func effectiveWind(atIntervalStarting frame: Int) -> Double {
            guard let active = gusts.first(where:{ $0.start <= frame && frame < $0.stop }) else { return wind }
            return wind + active.extra
        }
        var valid: Bool {
            source != follower && first >= 0 && last > first && last-first <= 600 &&
            Self.valid(mode:mode,delay:delay,gain:gain,mass:mass,stiffness:stiffness,
                       damping:damping,wind:wind,gravity:gravity) &&
            Gust.valid(gusts,first:first,last:last,mode:mode,stiffness:stiffness,wind:wind)
        }
        static func valid(mode: Mode, delay: Int, gain: Double, mass: Double, stiffness: Double,
                          damping: Double, wind: Double, gravity: Double) -> Bool {
            guard (-48...96).contains(delay), (0.01...3).contains(gain),
                  (0.1...100).contains(mass), (0...2).contains(damping), abs(wind) <= 4096,
                  abs(gravity) <= 4096, mode.translates || (wind == 0 && gravity == 0) else { return false }
            if stiffness == 0 { return damping == 1 && mass == 1 && wind == 0 && gravity == 0 }
            return (1...1600).contains(stiffness)
        }
    }
    enum Problem: LocalizedError {
        case settings, channel, scale, driver
        var errorDescription: String? {
            switch self {
            case .settings: return "选择不同的源骨与跟随骨，并检查延迟、弹性和重力范围。"
            case .channel: return "不能叠写 IK、实时约束、动态父级、切换骨架、智能骨驱动、已静音或引用中的通道。"
            case .scale: return "缩放必须为正，且输出应在 0.01…100 之间。请减小增益或增加阻尼。"
            case .driver: return "源骨动画信号无效。请检查关键帧、数值和时序。"
            }
        }
    }

    /// Exact homogeneous transition for x'' + 2ζωx' + ω²(x-u)=a.
    /// Hold the moving goal u at the midpoint of each ≤1/240 s interval.
    /// The critical and overdamped branches avoid unstable Euler updates.
    private struct Transition {
        let k:Double, decay:Double, c:Double, s:Double
        init(_ input: Settings, dt:Double) {
            let k = input.stiffness/input.mass
            let decay = input.damping*sqrt(k)
            self.k = k; self.decay = decay
            let discriminant = k-decay*decay, w = sqrt(abs(discriminant))
            let attenuation = exp(-dt*decay)
            if w < 1e-6 {
                c = attenuation; s = dt*attenuation
            } else if discriminant > 0 {
                c = attenuation*cos(w*dt); s = attenuation*sin(w*dt)/w
            } else {
                c = attenuation*cosh(w*dt); s = attenuation*sinh(w*dt)/w
            }
        }
        func step(goal:Double, force:Double, x:inout Double, v:inout Double) {
            let target = goal + force/k
            let d = x-target, old = v
            x = target+c*d+s*(old+decay*d)
            v = c*old-s*(decay*old+k*d)
        }
    }
    static func candidate(_ b: Bone) -> Bool {
        !b.isIKTarget && b.ikTargetID == nil && b.ikChain == nil && b.fkFollow == nil &&
        b.dynamics == nil && b.smartChannels == nil && b.parentCuts == nil &&
        !b.tags.contains("local-rig:anchor") && !b.tags.contains("local-rig:pin")
    }
    private static func check(_ b: Bone, in p: Project) throws {
        let id = b.id
        guard candidate(b), !p.chainOwnsRotation(id),
              !p.bones.contains(where:{ $0.parentID == id && $0.ikTargetID != nil && $0.ikChain == nil }),
              !p.linkedSceneList.contains(where:{ $0.bones.values.contains(id) }),
              !p.smartBoneList.contains(where: { $0.enabled && $0.targets.contains(where: { $0.targetID == id }) }),
              !p.actionInstanceList.contains(where: { entry in
                  p.actionList.contains { $0.id == entry.clipID && $0.bones[id] != nil }
              }) else { throw Problem.channel }
        if !p.rigSetList.isEmpty {
            let roots = Set(p.rigSetList.flatMap(\.rootIDs))
            var current:UUID? = id, seen = Set<UUID>()
            while let item = current {
                guard seen.insert(item).inserted, !roots.contains(item) else { throw Problem.channel }
                current = p.bone(item)?.parentID
            }
        }
    }

    @discardableResult
    static func bake(_ input: Settings, in p: inout Project) throws -> String {
        guard input.valid, let source = p.bone(input.source), let i = p.boneIndex(input.follower) else {
            throw Problem.settings
        }
        let frames = try PhysicsKeys.window(input.first,input.last,in:p)
        let follower = p.bones[i], clock = p.frameClock
        try check(source,in:p); try check(follower,in:p)
        var animation = follower.anim, changed = false
        let start = clock.seconds(input.first), delay = clock.seconds(input.delay)
        let steps = max(1,Int(ceil(240*clock.seconds(1))))
        let dt = clock.seconds(1)/Double(steps)
        let spring = Transition(input,dt:dt)

        for key in input.mode.channels {
            let driver = source.anim[key]
            guard !driver.isMuted, !driver.isDiscrete, driver.modifier == nil,
                  driver.keys.allSatisfy({ $0.time.isFinite && $0.value.isFinite }),
                  zip(driver.keys,driver.keys.dropFirst()).allSatisfy({ $0.time < $1.time }) else { throw Problem.driver }
            try PhysicsKeys.writable(animation[key],at:start)
            let scale = key == .scaleX || key == .scaleY
            let anchor = animation[key].value(at:start)
            if scale && !(0.01...100).contains(anchor) { throw Problem.scale }
            if key == .rotation, let constraint = follower.constraints, constraint.clamp(anchor) != anchor {
                throw Problem.channel
            }
            func sampled(_ time:Double) throws -> Double {
                let raw = driver.value(at:max(0,min(p.duration,time)))
                guard raw.isFinite else { throw Problem.driver }
                if key == .rotation { return source.constraints?.clamp(raw) ?? raw }
                if scale {
                    guard (0.01...100).contains(raw) else { throw Problem.scale }
                    return log(raw)
                }
                return raw
            }
            // Keep the follower's authored starting pose, including scale.
            // Shift the driver's *change* and not the follower's world rest.
            let base = try sampled(clock.seconds(input.first-input.delay))
            var values = [anchor], x = 0.0, v = 0.0
            for f in frames.dropFirst() {
                guard !Task.isCancelled else { throw CancellationError() }
                if input.stiffness == 0 {
                    let raw = try sampled(clock.seconds(f-input.delay))
                    x = (raw-base)*input.gain
                } else {
                    // The displacement at frame f integrates [f-1, f). Gust
                    // times are integer boundaries, even at fractional fps.
                    let force = key == .x ? input.effectiveWind(atIntervalStarting:f-1) : (key == .y ? input.gravity : 0)
                    for j in 0..<steps {
                        let t = clock.seconds(f-1) + (Double(j)+0.5)*dt-delay
                        let goal = (try sampled(t)-base)*input.gain
                        spring.step(goal:goal,force:force,x:&x,v:&v)
                        if key == .rotation, let constraint = follower.constraints {
                            let limited = constraint.clamp(anchor+x)
                            if limited != anchor+x { x = limited-anchor; v = 0 }
                        }
                    }
                }
                var value = scale ? anchor*exp(x) : anchor+x
                if key == .rotation { value = follower.constraints?.clamp(value) ?? value }
                if scale && !(0.01...100).contains(value) { throw Problem.scale }
                guard abs(value) <= 1e6 else { throw PhysicsKeys.Problem.unstable }
                if abs(value-anchor) > 1e-7 { changed = true }
                values.append(value)
            }
            PhysicsKeys.append(values,to:&animation[key],first:input.first,clock:clock)
        }
        guard changed else { throw PhysicsKeys.Problem.unchanged }
        var draft = p
        draft.bones[i].anim = animation
        try ProjectFile.validate(draft)
        p = draft
        var summary = "\(input.mode.title) · \(input.mode.channels.count) 通道 × \(frames.count) 帧 · " +
            (input.stiffness == 0 ? "精确错帧" : "弹性跟随")
        if !input.gusts.isEmpty {
            let rows = input.gusts.map { "\($0.start) 帧起，\($0.stop) 帧停：\($0.extra)" }
            summary += "\n阵风 · 局部 X 叠加加速度（px/s²），基础风 \(input.wind)\n" + rows.joined(separator:"；")
        }
        return summary
    }
}
