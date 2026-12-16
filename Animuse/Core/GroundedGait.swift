import Foundation

/// User-authored profile rigs. Unlike FilmGroundedGait there are no required
/// factory names, fixed bone lengths, shoe dimensions or generated artwork.
/// Positive overlap gives walking double support, negative gives run flight.
struct GroundedGaitSpec: Equatable {
    var root: UUID
    var nearShin: UUID
    var farShin: UUID
    var nearFoot: UUID? = nil
    var farFoot: UUID? = nil
    var first: Int
    var last: Int
    var distance: Double
    var ankleY: Double
    var steps: Int
    var lift: Double
    var bounce: Double = 0
    var overlap: Double = 0.1
    var nearArm: UUID? = nil
    var farArm: UUID? = nil
    var swing: Double = 0
    // Defaults preserve existing clips and literal commands.
    var farLeads: Bool = false
    var easedTravel: Bool = false
    // Explicit opt-in: keep the shared foot targets and adjust only root Y
    // within a bounded reach envelope. No change to legacy gait clips.
    var autoReach: Bool = false
    // Explicit opt-in; only insert keys inside sustained planted intervals.
    var repairContact: Bool = false
    var balanceAssist: Bool = false

    /// Reparameterize the entire performance, never the root alone.
    /// Cubic easing is monotonic with zero endpoint velocity; the peak
    /// derivative is 1.5, so reserve six rather than four frames per step.
    var minimumFramesPerStep:Int { easedTravel ? 6 : 4 }
    func phase(at frame:Int) -> Double {
        let u = min(1,max(0,Double(frame-first)/Double(last-first)))
        let progress = easedTravel ? u*u*(3-2*u) : u
        return Double(steps)*progress
    }
    func leads(near:Bool) -> Bool { near != farLeads }
}

/// Read-only side-view balance proxy. Constant authored-length weights
/// approximate equal linear density; this is not an anatomical mass model.
enum GroundedBalance {
    static let referenceGravity = 600.0 // stage px/s²; not calibrated SI gravity
    struct Segment {
        let head: Vec2
        let tail: Vec2
        let weight: Double
    }
    struct Frame {
        let frame: Int
        let time: Double
        let center: Vec2?
        let hasSupport: Bool
        let support: ClosedRange<Double>?
    }
    struct Margin {
        let frame: Int
        let value: Double // positive inside, negative outside
    }
    struct Report {
        var segmentCount = 0
        var missingCenters = 0
        var supportedFrames = 0
        var staticChecks = 0
        var dynamicChecks = 0
        var staticOutside = 0
        var dynamicOutside = 0
        // Sum of out-of-support distances in px per sampled frame.
        var staticDeficit = 0.0
        var dynamicDeficit = 0.0
        var worstStatic: Margin?
        var worstDynamic: Margin?
        var summary: String {
            func detail(_ margin: Margin?) -> String {
                guard let margin else { return "未评估" }
                return String(format:"%+.3f px",margin.value)+" @F\(margin.frame)"
            }
            return "骨段重心代理 \(segmentCount) 段 · 缺失重心 \(missingCenters) 帧 · 支撑 \(supportedFrames) 帧" +
                " · 静态越界 \(staticOutside)/\(staticChecks) · 最小余量 \(detail(worstStatic))" +
                " · 外推越界 \(dynamicOutside)/\(dynamicChecks) · 最小余量 \(detail(worstDynamic))" +
                " · 参考重力 600 px/s²（非动力学验收）"
        }
    }
    static func center(_ segments:[Segment]) -> Vec2? {
        var sum = Vec2.zero, total = 0.0
        for segment in segments {
            guard segment.weight.isFinite, segment.weight > 0,
                  segment.head.x.isFinite, segment.head.y.isFinite,
                  segment.tail.x.isFinite, segment.tail.y.isFinite else { return nil }
            sum += (segment.head*0.5+segment.tail*0.5)*segment.weight
            total += segment.weight
        }
        guard total.isFinite, total > 0 else { return nil }
        let value = sum/total
        return value.x.isFinite && value.y.isFinite ? value : nil
    }
    static func support(_ xs:[Double]) -> ClosedRange<Double>? {
        guard xs.allSatisfy(\.isFinite),let low = xs.min(),let high = xs.max() else { return nil }
        return low...high
    }
    static func signedMargin(_ x:Double,in range:ClosedRange<Double>) -> Double {
        min(x-range.lowerBound,range.upperBound-x)
    }
    /// Suggest bounded, smooth horizontal corrections. No motion at the
    /// endpoints or in flight. The proposal is not a solved pose.
    static func proposedOffsets(_ frames:[Frame],ankleY:Double,limit:Double) -> [Double] {
        guard frames.count > 2,limit.isFinite,limit > 0 else { return frames.map { _ in 0 } }
        func clamp(_ x:Double,_ lo:Double,_ hi:Double) -> Double { max(lo,min(hi,x)) }
        var raw = frames.map { _ in 0.0 }
        for i in 1..<(frames.count-1) {
            let f = frames[i], a = frames[i-1], b = frames[i+1]
            guard f.hasSupport, let center = f.center,let range = f.support else { continue }
            let staticShift = clamp(center.x,range.lowerBound,range.upperBound)-center.x
            var dynamicShift = staticShift
            let dt = b.time-a.time, height = ankleY-center.y
            if let ca = a.center,let cb = b.center,dt.isFinite,dt > 0,height.isFinite,height > 1e-6 {
                let xc = center.x+(cb.x-ca.x)/dt*sqrt(height/referenceGravity)
                if xc.isFinite { dynamicShift = clamp(xc,range.lowerBound,range.upperBound)-xc }
            }
            raw[i] = clamp((staticShift+dynamicShift)*0.5,-limit,limit)
        }
        var values = raw
        for i in 1..<(raw.count-1) {
            values[i] = frames[i].hasSupport ? (raw[i-1]+2*raw[i]+raw[i+1])*0.25 : 0
        }
        // Bound the change in correction per sample and keep zero anchors.
        // A backward pass also tapers into the end and flight boundaries.
        let rate = limit*0.25
        for i in 1..<values.count {
            values[i] = frames[i].hasSupport && i < values.count-1
                ? clamp(values[i],values[i-1]-rate,values[i-1]+rate) : 0
        }
        for i in (0..<(values.count-1)).reversed() {
            values[i] = frames[i].hasSupport && i > 0
                ? clamp(values[i],values[i+1]-rate,values[i+1]+rate) : 0
        }
        return values
    }
    /// Require unchanged diagnostic coverage and no increase in either
    /// aggregate deficit, with a measurable improvement in at least one.
    static func improves(_ candidate:Report,over baseline:Report) -> Bool {
        let eps = 1e-6
        return candidate.segmentCount == baseline.segmentCount &&
            candidate.missingCenters == baseline.missingCenters &&
            candidate.supportedFrames == baseline.supportedFrames &&
            candidate.staticChecks == baseline.staticChecks &&
            candidate.dynamicChecks == baseline.dynamicChecks &&
            candidate.staticDeficit.isFinite && candidate.dynamicDeficit.isFinite &&
            candidate.staticDeficit <= baseline.staticDeficit+eps &&
            candidate.dynamicDeficit <= baseline.dynamicDeficit+eps &&
            (candidate.staticDeficit < baseline.staticDeficit-eps ||
             candidate.dynamicDeficit < baseline.dynamicDeficit-eps)
    }
    /// Linear inverted pendulum extrapolation, only when above the
    /// supplied ankle plane. No heel shape, friction or acceleration model.
    static func report(_ frames:[Frame], ankleY:Double, segmentCount:Int) -> Report {
        var result = Report(segmentCount:segmentCount)
        for i in frames.indices {
            let f = frames[i]
            if f.center == nil { result.missingCenters += 1 }
            guard f.hasSupport else { continue } // flight is not a failed support test
            result.supportedFrames += 1
            guard let center = f.center,let range = f.support else { continue }
            let margin = signedMargin(center.x,in:range)
            guard margin.isFinite else { continue }
            result.staticChecks += 1
            if margin < -1e-6 { result.staticOutside += 1 }
            result.staticDeficit += max(0,-margin)
            if margin < (result.worstStatic?.value ?? .infinity) {
                result.worstStatic = Margin(frame:f.frame,value:margin)
            }
            let a = frames[max(0,i-1)], b = frames[min(frames.count-1,i+1)]
            let dt = b.time-a.time, height = ankleY-center.y
            guard let ca = a.center,let cb = b.center, dt.isFinite,dt > 0,
                  height.isFinite,height > 1e-6 else { continue }
            let velocity = (cb.x-ca.x)/dt
            let extrapolated = center.x+velocity*sqrt(height/referenceGravity)
            let dynamic = signedMargin(extrapolated,in:range)
            guard dynamic.isFinite else { continue }
            result.dynamicChecks += 1
            if dynamic < -1e-6 { result.dynamicOutside += 1 }
            result.dynamicDeficit += max(0,-dynamic)
            if dynamic < (result.worstDynamic?.value ?? .infinity) {
                result.worstDynamic = Margin(frame:f.frame,value:dynamic)
            }
        }
        return result
    }
}

struct GroundedGaitReport {
    var frames = 0
    var keys = 0
    var doubleSupport = 0
    var airborne = 0
    var maxError = 0.0
    var adjustedFrames = 0
    var maxRootAdjustment = 0.0
    // Midpoints of intervals with the same planted mark at both ends.
    // Separate from exact integer-frame acceptance and never a claim
    // of continuous zero sliding between all samples.
    var midpointChecks = 0
    var midpointMissing = 0
    var maxMidpointDrift = 0.0
    var maxMidpointFootAngle = 0.0
    var worstMidpointAfterFrame: Int?
    var repairedMidpoints = 0
    var repairKeys = 0
    var driftBeforeRepair: Double?
    var balance = GroundedBalance.Report()
    var balanceBeforeAssist: GroundedBalance.Report?
    var balanceAdjustedFrames = 0
    var maxBalanceAdjustment = 0.0
    var balanceAssistSummary: String? {
        guard let before = balanceBeforeAssist else { return nil }
        let status = balanceAdjustedFrames > 0 ? "已采用" : "保留原步态（无合格改善）"
        return "平衡辅助 \(status) · \(balanceAdjustedFrames) 帧 · 最大横移 \(String(format:"%.3f",maxBalanceAdjustment)) px" +
            " · 静态累计越界距离 \(String(format:"%.3f",before.staticDeficit)) → \(String(format:"%.3f",balance.staticDeficit))" +
            " · 外推累计越界距离 \(String(format:"%.3f",before.dynamicDeficit)) → \(String(format:"%.3f",balance.dynamicDeficit))（px·帧）"
    }
    struct Contact {
        let near: Bool
        let position: Vec2
        let first: Int
        var last: Int
    }
    var contacts: [Contact] = []
}

enum GroundedGaitError: LocalizedError {
    case selection, timing, settings, flight, occupied(String), driven(String), direction, geometry(String)
    case inactive(Int), unreachable(String, Int), mismatch(Int), contactRepair(Int), stale
    var errorDescription: String? {
        switch self {
        case .selection: return "请选择同一根骨下两条独立的大腿和小腿链。脚骨应从小腿末端发出，臂骨需与腿链独立。"
        case .timing: return "帧率 1–240；片长内选 1–128 步，匀速每步至少 4 帧、缓起缓停至少 6 帧，总计最多 2400 帧。复杂骨架请分段处理。"
        case .settings: return "需要非零水平位移和正抬脚高度。交接比例 −35%…35%，摆臂 0°…60°；摆臂时选臂骨。"
        case .flight: return "跑步需要至少两步，且帧率和交接比例能捕捉腾空。请增加帧数或调高腾空比例。"
        case .occupied(let name): return "「\(name)」在区间内已有动画，或不能无损分割相邻曲线。请改选空段，或保留手势而不选臂骨。"
        case .driven(let name): return "「\(name)」受引用、约束、控制器或动作驱动。请先解除冲突，未覆盖原动画。"
        case .direction: return "所选造型的朝向标记与走位不符。请先切换到同方向侧稿，不会将正稿横移。"
        case .geometry(let name): return "「\(name)」骨段或比例不适合此步态。请检查关节位置、均匀缩放和脚骨连接。"
        case .inactive(let frame): return "第 \(frame) 帧骨链未启用。请先选择对应侧稿，或缩短区间。"
        case .unreachable(let name, let frame): return "第 \(frame) 帧「\(name)」够不到脚印。请缩小步距或起伏，或调整踝线与抬脚高度。"
        case .mismatch(let frame): return "重算第 \(frame) 帧后未达到预定姿态，可能存在角限或驱动冲突。未写入。"
        case .contactRepair(let frame): return "第 \(frame) 帧后的支撑中点无法在现有根骨轨迹、缩放与角限内修复。未写入；请调整步距、起伏或关闭帧间修复。"
        case .stale: return "工程或参数已变化，请重新预演。"
        }
    }
}

extension Project {
    @discardableResult
    mutating func bakeGroundedGait(root: UUID, nearShin: UUID, farShin: UUID,
                                   nearFoot: UUID? = nil, farFoot: UUID? = nil,
                                   first: Int, last: Int, distance: Double, ankleY: Double,
                                   steps: Int, lift: Double, bounce: Double = 0, overlap: Double = 0.1,
                                   nearArm: UUID? = nil, farArm: UUID? = nil, swing: Double = 0,
                                   farLeads:Bool = false,easedTravel:Bool = false,autoReach:Bool = false,repairContact:Bool = false,balanceAssist:Bool = false) throws -> GroundedGaitReport {
        try bakeGroundedGait(GroundedGaitSpec(root: root, nearShin: nearShin, farShin: farShin,
            nearFoot: nearFoot, farFoot: farFoot, first: first, last: last, distance: distance,
            ankleY: ankleY, steps: steps, lift: lift, bounce: bounce, overlap: overlap,
            nearArm: nearArm, farArm: farArm, swing: swing,farLeads:farLeads,easedTravel:easedTravel,autoReach:autoReach,repairContact:repairContact,balanceAssist:balanceAssist))
    }

    @discardableResult
    mutating func bakeGroundedGait(_ spec: GroundedGaitSpec) throws -> GroundedGaitReport {
        let solver = try ProfileStride(self, spec)
        return try solver.bake(into: &self)
    }
}

private struct ProfileStride {
    typealias Problem = GroundedGaitError
    struct Leg {
        let near: Bool
        let thigh: Bone
        let shin: Bone
        let foot: Bone?
    }
    struct Goal {
        var ankle: Vec2
        var planted: Bool
        var pitch: Double
    }

    let spec: GroundedGaitSpec
    let root: Bone
    let legs: [Leg]
    let arms: [Bone]
    let clock: FrameClock
    let controlled: Set<UUID>
    var direction: Double { spec.distance > 0 ? 1 : -1 }

    init(_ p: Project, _ s: GroundedGaitSpec) throws {
        spec = s
        clock = p.frameClock
        guard (1...240).contains(p.fps), p.duration.isFinite, s.first >= 0, s.last > s.first,
              clock.seconds(s.last) <= p.duration.nextUp, clock.seconds(s.last) < 999_999,
              (1...128).contains(s.steps), (s.minimumFramesPerStep * s.steps ... 2400).contains(s.last - s.first),
              p.bones.count <= (s.balanceAssist ? 125_000 : (s.repairContact ? 500_000 : 1_000_000)) / (s.last - s.first + 1) else { throw Problem.timing }
        guard (0.01...1_000_000).contains(abs(s.distance)), abs(s.ankleY) <= 1_000_000,
              (0.01...1_000_000).contains(s.lift), (0...1_000_000).contains(s.bounce),
              (-0.35...0.35).contains(s.overlap), (0...60).contains(s.swing),
              (s.swing > 0) == (s.nearArm != nil || s.farArm != nil) else { throw Problem.settings }
        try ProjectFile.validate(p)
        guard let root = p.bone(s.root) else { throw Problem.selection }
        self.root = root
        func find(_ id: UUID) throws -> Bone {
            guard let b = p.bone(id) else { throw Problem.selection }
            return b
        }
        func leg(_ near: Bool, _ id: UUID, _ footID: UUID?) throws -> Leg {
            let shin = try find(id)
            guard let thigh = p.bone(shin.parentID) else { throw Problem.selection }
            let foot = try footID.map(find)
            if let foot {
                guard foot.parentID == id, foot.head.distance(to: Vec2(shin.length, 0)) < 1e-6 else {
                    throw Problem.selection
                }
            }
            guard shin.head.length > 1e-4, shin.length > 1e-4 else { throw Problem.geometry(shin.name) }
            return Leg(near: near, thigh: thigh, shin: shin, foot: foot)
        }
        let chains = try [leg(true, s.nearShin, s.nearFoot), leg(false, s.farShin, s.farFoot)]
        legs = chains
        let shoulders = try [s.nearArm, s.farArm].compactMap { $0 }.map(find)
        arms = shoulders
        let edits = [root] + shoulders + chains.flatMap { [$0.thigh, $0.shin] + [$0.foot].compactMap { $0 } }
        let ids = Set(edits.map(\.id))
        guard edits.count == ids.count else { throw Problem.selection }
        controlled = ids
        // Torso and pelvis spacers are allowed. No selected arm can drag
        // either leg, or vice versa. Never mistake arbitrary parent cycles for
        // descendants of the requested root.
        var hierarchy = edits
        for b in shoulders + chains.map(\.thigh) {
            var current = b
            var seen: Set<UUID> = [b.id]
            while current.parentID != root.id {
                guard let parent = p.bone(current.parentID), !ids.contains(parent.id),
                      seen.insert(parent.id).inserted else { throw Problem.selection }
                hierarchy.append(parent)
                current = parent
            }
        }
        let direction: RigFacing = s.distance > 0 ? .right : .left
        var ancestor: Bone? = root
        var visited = Set<UUID>()
        while let b = ancestor {
            guard visited.insert(b.id).inserted, b.id == root.id || !ids.contains(b.id) else { throw Problem.selection }
            if let facing = b.rigFacing, facing != direction { throw Problem.direction }
            ancestor = p.bone(b.parentID)
        }
        for b in hierarchy where b.isIKTarget || b.parentCuts != nil || b.tags.contains("turn:bridge") ||
            b.tags.contains("local-rig:anchor") || b.tags.contains("local-rig:pin") {
            throw Problem.driven(b.name)
        }
        for leg in chains {
            var b: Bone? = leg.thigh
            while let current = b, current.id != root.id {
                if let facing = current.rigFacing, facing != direction { throw Problem.direction }
                b = p.bone(current.parentID)
            }
        }
        let remote = Set(p.linkedSceneList.flatMap { $0.bones.values })
        var locked = remote
        for tip in p.bones where tip.ikTargetID != nil {
            locked.insert(tip.id)
            locked.formUnion(p.ikJoints(for: tip, length: tip.ikChain?.count ?? 2).map(\.id))
        }
        for sb in p.smartBoneList where sb.enabled {
            locked.formUnion(sb.targets.filter { $0.kind == .boneRotation }.map(\.targetID))
        }
        let clips = Set(p.actionInstanceList.filter { !$0.muted && $0.weight > 0 }.map(\.clipID))
        for clip in p.actionList where clips.contains(clip.id) {
            for (id, channels) in clip.bones where ids.contains(id) {
                if id == root.id ? (!channels.x.isEmpty || !channels.y.isEmpty) : !channels.rotation.isEmpty {
                    locked.insert(id)
                }
            }
        }
        for b in edits {
            guard !locked.contains(b.id), b.dynamics == nil, b.fkFollow == nil, b.smartChannels == nil,
                  b.ikLocked != true else { throw Problem.driven(b.name) }
            let tracks = b.id == root.id ? [b.anim.x, b.anim.y] : [b.anim.rotation]
            for track in tracks {
                guard !track.isMuted, !track.isDiscrete, track.modifier == nil else { throw Problem.driven(b.name) }
                guard !track.keys.contains(where: { $0.time >= p.frameClock.seconds(s.first) - 1e-8 &&
                    $0.time <= p.frameClock.seconds(s.last) + 1e-8 }) else { throw Problem.occupied(b.name) }
            }
        }
    }

    /// Alternate fixed world marks. The foot spends [k-o/2, k+1+o/2]
    /// parked at the centre of stride k. Ease both ends of the lift; even
    /// with a flight phase, start and end the clip with both feet down.
    private func goal(leg: Leg, phase q: Double, x: Double) -> Goal {
        let offset: Double = spec.leads(near:leg.near) ? 0 : 1
        let half = spec.overlap / 2
        let k = offset + 2 * floor((q + half - offset) / 2)
        let start = max(0, k + 1 + half)
        let end = min(Double(spec.steps), k + 2 - half)
        let u: Double
        if k < -1 { u = 1 }
        else if k + 1 >= Double(spec.steps) { u = 0 }
        else { u = max(0, min(1, (q - start) / (end - start))) }
        let t = u * u * (3 - 2 * u)
        let arc = 16 * u * u * (1 - u) * (1 - u)
        let step = spec.distance / Double(spec.steps)
        let mark = x + step * (k + 0.5 + 2 * t)
        let pitch = direction * arc * sin(2 * .pi * u) * min(0.38, 0.25 * spec.lift / max(1, leg.foot?.length ?? 1))
        return Goal(ankle: Vec2(mark, spec.ankleY - spec.lift * arc), planted: u == 0 || u == 1, pitch: pitch)
    }

    /// Intersect both legs' vertical reach intervals at the requested X.
    /// For each leg, ankle must remain below its hip, outside the folded
    /// singularity and inside the extended singularity. Coordinates are
    /// world pixels; uniform parent bases are required as in solve().
    /// A nil interval cannot be repaired by changing root Y alone.
    static func verticalInterval(hip:Vec2,ankle:Vec2,upper:Double,lower:Double,
                                 scale:Double) -> ClosedRange<Double>? {
        let margin = 1e-5*scale
        let outer = upper+lower-margin
        let inner = abs(upper-lower)+margin
        let dx = abs(ankle.x-hip.x)
        guard scale > 0, outer > inner, dx < outer else { return nil }
        let highGap = sqrt(max(0,(outer-dx)*(outer+dx)))
        let lowGap = max(margin,sqrt(max(0,(inner-dx)*(inner+dx))))
        guard highGap >= lowGap else { return nil }
        let gap = ankle.y-hip.y
        let lo = gap-highGap, hi = gap-lowGap
        guard lo.isFinite, hi.isFinite else { return nil }
        return lo...hi
    }

    private func correctedDelta(_ delta:Vec2,goals:[Goal],pose:Pose,frame:Int) throws -> Vec2 {
        var lo = -Double.infinity, hi = Double.infinity, limit = Double.infinity
        for (leg,goal) in zip(legs,goals) {
            let parent = pose.parentBasis(of:leg.thigh)
            let determinant = parent.a*parent.d-parent.b*parent.c
            guard abs(determinant) > 1e-8, abs(parent.scaleX-parent.scaleY) < 1e-7,
                  abs(parent.a*parent.c+parent.b*parent.d) < 1e-7 else { throw Problem.geometry(leg.thigh.name) }
            let hip = pose.boneHead(leg.thigh)
            let upper = pose.boneHead(leg.shin).distance(to:hip)
            let lower = pose.boneTail(leg.shin).distance(to:pose.boneHead(leg.shin))
            guard let interval = Self.verticalInterval(hip:hip+delta,ankle:goal.ankle,
                upper:upper,lower:lower,scale:parent.scaleX) else { throw Problem.unreachable(leg.shin.name,frame) }
            lo = max(lo,interval.lowerBound); hi = min(hi,interval.upperBound)
            // Cap the correction relative to the shorter available leg.
            limit = min(limit,0.25*(upper+lower))
        }
        lo = max(lo,-limit); hi = min(hi,limit)
        guard lo <= hi else { throw Problem.unreachable(root.name,frame) }
        // Closest feasible value to zero. Both legs share exactly this
        // root correction; foot marks and horizontal timing never change.
        let correction = max(lo,min(hi,0))
        return delta+Vec2(0,correction)
    }

    private func solve(_ leg: Leg, goal: Goal, at pose: Pose, delta: Vec2, frame: Int) throws -> [UUID: Double] {
        let thigh = leg.thigh, shin = leg.shin
        let parent = pose.parentBasis(of: thigh)
        let det = parent.a * parent.d - parent.b * parent.c
        guard abs(det) > 1e-8, abs(parent.scaleX - parent.scaleY) < 1e-7,
              abs(parent.a * parent.c + parent.b * parent.d) < 1e-7 else { throw Problem.geometry(thigh.name) }
        // Work in the actual parent frame, including rotations and mirror.
        // Measure hip→knee using the artist's pivot, not the nominal length
        // of an editor handle. Animated upper-body acting can continue.
        let hip = parent.inverted.apply(pose.boneHead(thigh))
        let target = parent.inverted.apply(goal.ankle - delta)
        let knee = pose.boneHead(shin).distance(to: pose.boneHead(thigh)) / parent.scaleX
        let lower = pose.boneTail(shin).distance(to: pose.boneHead(shin)) / parent.scaleX
        let reach = target.distance(to: hip)
        guard knee > 1e-4, lower > 1e-4, reach > abs(knee - lower) + 1e-6, reach <= knee + lower + 1e-7,
              goal.ankle.y > pose.boneHead(thigh).y + delta.y else { throw Problem.unreachable(shin.name, frame) }
        let solution = IK.solve(root: hip, l1: knee, l2: lower, target: target,
                                bend: det < 0 ? direction : -direction)
        let upper = solution.a - shin.head.angle
        var result = [thigh.id: upper * Angle.rad2deg - thigh.restAngle,
                      shin.id: (solution.b - upper) * Angle.rad2deg - shin.restAngle]
        if let foot = leg.foot {
            guard let bind = pose.boneRest[foot.id] else { throw Problem.geometry(foot.name) }
            let yaw = (det < 0 ? .pi - bind.rotation : bind.rotation) + goal.pitch
            let axis = parent.inverted.applyVector(Vec2(cos(yaw), sin(yaw)))
            result[foot.id] = (axis.angle - solution.b) * Angle.rad2deg - foot.restAngle
        }
        return result
    }

    func bake(into p: inout Project) throws -> GroundedGaitReport {
        var report = GroundedGaitReport()
        // No renderer, audio or camera dependency. Re-evaluate the resulting
        // tracks below; no clipped two-bone solution may silently slide.
        var stage = p
        stage.layers = []
        stage.camera = CameraAnimation()
        let start = clock.seconds(spec.first)
        let initial = Pose(project: stage, time: start)
        let origin = initial.boneHead(root)
        var x: [Keyframe] = [], y: [Keyframe] = [], rotations = [UUID: [Keyframe]]()
        var samples: [(Vec2, [Goal])] = []
        let bones = Dictionary(uniqueKeysWithValues: p.bones.map { ($0.id, $0) })
        for f in spec.first...spec.last {
            try Task.checkCancellation()
            let time = clock.seconds(f)
            let pose = Pose(project: stage, time: time)
            guard controlled.allSatisfy({ pose.boneWorld[$0] != nil }) else { throw Problem.inactive(f) }
            // Preserve the legacy arithmetic for the default cadence.
            let q = spec.easedTravel ? spec.phase(at:f) : Double(f - spec.first) * Double(spec.steps) / Double(spec.last - spec.first)
            let progress = q / Double(spec.steps)
            // Walk: vault over the planted leg. Run: compression in
            // stance, apex at the flight beat. Enter and exit on the ground.
            let envelope = min(1, 2 * q, 2 * (Double(spec.steps) - q))
            let rise = spec.overlap < 0 ? cos(.pi * q) * sin(envelope * .pi / 2) : sin(.pi * q)
            let requested = origin + Vec2(progress * spec.distance, -spec.bounce * rise * rise)
            let goals = legs.map { goal(leg: $0, phase: q, x: origin.x) }
            let rawDelta = requested-pose.boneHead(root)
            let delta = spec.autoReach ? try correctedDelta(rawDelta,goals:goals,pose:pose,frame:f) : rawDelta
            let adjustment = abs(delta.y-rawDelta.y)
            if adjustment > 1e-7 {
                report.adjustedFrames += 1
                report.maxRootAdjustment = max(report.maxRootAdjustment,adjustment)
            }
            let position = spec.autoReach ? requested+Vec2(0,delta.y-rawDelta.y) : requested
            let tx = root.anim.x.value(at: time) + delta.x, ty = root.anim.y.value(at: time) + delta.y
            guard abs(tx) <= 1e7, abs(ty) <= 1e7 else { throw Problem.geometry(root.name) }
            x.append(Keyframe(time: time, value: tx, easing: .linear))
            y.append(Keyframe(time: time, value: ty, easing: .linear))
            samples.append((position, goals))
            var local: [UUID: Double] = [:]
            for (leg, target) in zip(legs, goals) {
                for b in [leg.thigh, leg.shin, leg.foot].compactMap({ $0 }) {
                    // This analytic gait assumes uniform joint bases. A
                    // compensated scale can be anisotropic even with equal authored keys.
                    let scale = b.sampledScale(at:time), sx = scale.x, sy = scale.y
                    guard sx > 1e-5, abs(sx - sy) < 1e-7,
                          b.id == leg.thigh.id || (abs(b.anim.x.value(at: time)) < 1e-7 &&
                              abs(b.anim.y.value(at: time)) < 1e-7) else { throw Problem.geometry(b.name) }
                }
                let values = try solve(leg, goal: target, at: pose, delta: delta, frame: f)
                local.merge(values) { _, b in b }
            }
            for arm in arms {
                let angle = direction * spec.swing * cos(.pi * q) * (spec.leads(near:arm.id == spec.nearArm) ? 1 : -1)
                let basis = pose.parentBasis(of: arm)
                let sign = basis.a * basis.d - basis.b * basis.c < 0 ? -1.0 : 1.0
                local[arm.id] = arm.anim.rotation.value(at: start) + sign * angle
            }
            for (id, value) in local {
                guard let b = bones[id], value.isFinite else { throw Problem.mismatch(f) }
                let prior = rotations[id]?.last?.value ?? b.anim.rotation.value(at: start)
                let v = prior + Angle.difference(value * Angle.deg2rad, prior * Angle.deg2rad) * Angle.rad2deg
                guard abs(v) <= 1e7, abs((b.constraints?.clamp(v) ?? v) - v) < 1e-6 else { throw Problem.mismatch(f) }
                rotations[id, default: []].append(Keyframe(time: time, value: v, easing: .linear))
            }
        }
        for i in stage.bones.indices where controlled.contains(stage.bones[i].id) {
            let b = stage.bones[i]
            if b.id == root.id {
                report.keys += try splice(x, into: &stage.bones[i].anim.x, name: b.name)
                report.keys += try splice(y, into: &stage.bones[i].anim.y, name: b.name)
            } else {
                guard let keys = rotations[b.id] else { throw Problem.selection }
                report.keys += try splice(keys, into: &stage.bones[i].anim.rotation, name: b.name)
            }
        }
        // The original bind subtree determines the mass proxy, not other
        // actors or the moving carrier. Freeze active segment membership at
        // entry; a switch or unreadable member invalidates that sample.
        let children = Dictionary(grouping:p.bones,by:\.parentID)
        var members: Set<UUID> = [root.id], frontier = [root.id]
        while let parent = frontier.popLast() {
            for child in children[parent] ?? [] where members.insert(child.id).inserted {
                frontier.append(child.id)
            }
        }
        let massCandidates = p.bones.filter {
            members.contains($0.id) && !$0.isIKTarget && $0.length.isFinite && $0.length > 0 &&
            !$0.tags.contains("local-rig:anchor") && !$0.tags.contains("local-rig:pin") &&
            !$0.tags.contains("turn:bridge")
        }
        let initialMass = Set(massCandidates.filter {
            !initial.inactiveBoneIDs.contains($0.id) && initial.boneWorld[$0.id] != nil
        }.map(\.id))
        func massCenter(_ pose:Pose) -> Vec2? {
            var segments: [GroundedBalance.Segment] = []
            for bone in massCandidates {
                let active = !pose.inactiveBoneIDs.contains(bone.id) && pose.boneWorld[bone.id] != nil
                guard active == initialMass.contains(bone.id) else { return nil }
                if active {
                    segments.append(.init(head:pose.boneHead(bone),tail:pose.boneTail(bone),weight:bone.length))
                }
            }
            return GroundedBalance.center(segments)
        }
        var balanceFrames: [GroundedBalance.Frame] = []
        var contacts: [UUID: Int] = [:]
        for (index, sample) in samples.enumerated() {
            try Task.checkCancellation()
            let frame = index + spec.first
            let pose = Pose(project: stage, time: clock.seconds(frame))
            guard controlled.allSatisfy({ pose.boneWorld[$0] != nil }),
                  pose.boneHead(root).distance(to: sample.0) < 1e-5 else { throw Problem.mismatch(frame) }
            var supported = 0
            var supportXs: [Double] = []
            for (leg, target) in zip(legs, sample.1) {
                let error = pose.boneTail(leg.shin).distance(to: target.ankle)
                guard error < 1e-5 else { throw Problem.mismatch(frame) }
                report.maxError = max(report.maxError, error)
                if let foot = leg.foot {
                    guard let rest = pose.boneRest[foot.id], let world = pose.boneWorld[foot.id],
                          let base = initial.boneWorld[foot.id],
                          abs(world.scaleX - base.scaleX) < 1e-7, abs(world.scaleY - base.scaleY) < 1e-7,
                          pose.boneHead(foot).distance(to: target.ankle) < 1e-5 else {
                        throw Problem.mismatch(frame)
                    }
                    let mirror = base.a * base.d - base.b * base.c < 0
                    let yaw = (mirror ? .pi - rest.rotation : rest.rotation) + target.pitch
                    guard mirror == (world.a * world.d - world.b * world.c < 0),
                          abs(Angle.difference(world.rotation, yaw)) < 1e-6 else {
                        throw Problem.mismatch(frame)
                    }
                }
                if target.planted {
                    supported += 1
                    supportXs.append(pose.boneTail(leg.shin).x)
                    if let foot = leg.foot { supportXs.append(pose.boneTail(foot).x) }
                    if let i = contacts[leg.shin.id], report.contacts[i].last == frame - 1,
                       report.contacts[i].position.distance(to: target.ankle) < 1e-6 {
                        report.contacts[i].last = frame
                    } else {
                        contacts[leg.shin.id] = report.contacts.count
                        report.contacts.append(.init(near: leg.near, position: target.ankle, first: frame, last: frame))
                    }
                }
            }
            balanceFrames.append(.init(frame:frame,time:clock.seconds(frame),center:massCenter(pose),
                                       hasSupport:supported>0,support:GroundedBalance.support(supportXs)))
            if supported == 2 { report.doubleSupport += 1 }
            if supported == 0 { report.airborne += 1 }
            report.frames += 1
        }
        if spec.overlap < 0 && report.airborne == 0 { throw Problem.flight }
        report.balance = GroundedBalance.report(balanceFrames,ankleY:spec.ankleY,segmentCount:initialMass.count)
        if spec.balanceAssist {
            let baseline = report.balance
            report.balanceBeforeAssist = baseline
            // The short leg sets the maximum horizontal correction (10%).
            // Recheck the actual per-frame limit and reachability in each trial.
            func limit(_ pose:Pose) -> Double {
                (legs.map { leg in
                    pose.boneHead(leg.shin).distance(to:pose.boneHead(leg.thigh)) +
                        pose.boneTail(leg.shin).distance(to:pose.boneHead(leg.shin))
                }.min() ?? 0)*0.10
            }
            let offsets = GroundedBalance.proposedOffsets(balanceFrames,ankleY:spec.ankleY,limit:limit(initial))
            let staged = Dictionary(uniqueKeysWithValues:stage.bones.map { ($0.id,$0) })
            func trial(_ factor:Double) throws -> (Project,[GroundedBalance.Frame])? {
                var changes: [UUID:[Double:Double]] = [:]
                var rootChanges: [Double:Double] = [:]
                var previousX: Double?
                for index in samples.indices {
                    try Task.checkCancellation()
                    let frame = spec.first+index, time = clock.seconds(frame)
                    let dx = offsets[index]*factor
                    let expectedX = samples[index].0.x+dx
                    if let prior = previousX, direction*(expectedX-prior) < -1e-7 { return nil }
                    previousX = expectedX
                    guard abs(dx) > 1e-7 else { continue }
                    let pose = Pose(project:stage,time:time)
                    guard abs(dx) <= limit(pose)+1e-7, let rootTrack = staged[root.id]?.anim.x else { return nil }
                    let tx = rootTrack.value(at:time)+dx
                    guard abs(tx) <= 1e7 else { return nil }
                    rootChanges[time] = tx
                    for (leg,target) in zip(legs,samples[index].1) {
                        guard let values = try? solve(leg,goal:target,at:pose,delta:Vec2(dx,0),frame:frame) else { return nil }
                        for (id,value) in values {
                            guard let bone = staged[id],value.isFinite else { return nil }
                            let prior = bone.anim.rotation.value(at:time)
                            let v = prior+Angle.difference(value*Angle.deg2rad,prior*Angle.deg2rad)*Angle.rad2deg
                            guard abs(v) <= 1e7,abs((bone.constraints?.clamp(v) ?? v)-v)<1e-6 else { return nil }
                            changes[id,default:[:]][time] = v
                        }
                    }
                }
                guard !rootChanges.isEmpty else { return nil }
                var candidate = stage
                // Replace values only on newly generated integer keys;
                // preserve key IDs, guard curves and every other channel.
                func replace(_ track:inout Track,_ values:[Double:Double]) -> Bool {
                    var count = 0
                    for i in track.keys.indices {
                        if let value = values[track.keys[i].time] {
                            track.keys[i].value = value; count += 1
                        }
                    }
                    return count == values.count
                }
                for i in candidate.bones.indices {
                    let id = candidate.bones[i].id
                    if id == root.id {
                        guard replace(&candidate.bones[i].anim.x,rootChanges) else { return nil }
                    } else if let values = changes[id] {
                        guard replace(&candidate.bones[i].anim.rotation,values) else { return nil }
                        let track = candidate.bones[i].anim.rotation
                        for index in 1..<samples.count {
                            let a = track.value(at:clock.seconds(spec.first+index-1))
                            let b = track.value(at:clock.seconds(spec.first+index))
                            guard abs(b-a)<180 else { return nil }
                        }
                    }
                }
                var measured: [GroundedBalance.Frame] = []
                for index in samples.indices {
                    try Task.checkCancellation()
                    let frame = spec.first+index,time = clock.seconds(frame)
                    let pose = Pose(project:candidate,time:time)
                    let dx = abs(offsets[index]*factor)>1e-7 ? offsets[index]*factor : 0
                    guard controlled.allSatisfy({ pose.boneWorld[$0] != nil }),
                          pose.boneHead(root).distance(to:samples[index].0+Vec2(dx,0))<1e-5 else { return nil }
                    var xs: [Double] = []
                    for (leg,target) in zip(legs,samples[index].1) {
                        let ankle = pose.boneTail(leg.shin)
                        guard ankle.distance(to:target.ankle)<1e-5 else { return nil }
                        if target.planted { xs.append(ankle.x) }
                        if let foot = leg.foot {
                            guard let world = pose.boneWorld[foot.id],let rest = pose.boneRest[foot.id],
                                  let base = initial.boneWorld[foot.id],
                                  abs(world.scaleX-base.scaleX)<1e-7,abs(world.scaleY-base.scaleY)<1e-7,
                                  pose.boneHead(foot).distance(to:target.ankle)<1e-5 else { return nil }
                            let mirror = base.a*base.d-base.b*base.c < 0
                            let yaw = (mirror ? .pi-rest.rotation : rest.rotation)+target.pitch
                            guard mirror == (world.a*world.d-world.b*world.c<0),
                                  abs(Angle.difference(world.rotation,yaw))<1e-6 else { return nil }
                            if target.planted { xs.append(pose.boneTail(foot).x) }
                        }
                    }
                    measured.append(.init(frame:frame,time:time,center:massCenter(pose),
                        hasSupport:balanceFrames[index].hasSupport,support:GroundedBalance.support(xs)))
                }
                return (candidate,measured)
            }
            // A second, smaller trial can avoid an over-aggressive first
            // correction. Keep the valid baseline if neither improves.
            if baseline.missingCenters == 0 && baseline.staticChecks == baseline.supportedFrames &&
                baseline.dynamicChecks == baseline.supportedFrames && offsets.contains(where:{ abs($0)>1e-7 }) {
                for factor in [1.0,0.5] {
                    guard let (candidate,measured) = try trial(factor) else { continue }
                    let quality = GroundedBalance.report(measured,ankleY:spec.ankleY,segmentCount:initialMass.count)
                    guard GroundedBalance.improves(quality,over:baseline) else { continue }
                    stage = candidate
                    report.balance = quality
                    // Preserve the integer-frame error guarantee; the
                    // existing half-frame audit below now reads this trial.
                    for index in samples.indices {
                        let dx = offsets[index]*factor
                        if abs(dx)>1e-7 {
                            samples[index].0.x += dx
                            report.balanceAdjustedFrames += 1
                            report.maxBalanceAdjustment = max(report.maxBalanceAdjustment,abs(dx))
                        }
                        let pose = Pose(project:stage,time:clock.seconds(spec.first+index))
                        for (leg,target) in zip(legs,samples[index].1) {
                            report.maxError = max(report.maxError,pose.boneTail(leg.shin).distance(to:target.ankle))
                        }
                    }
                    break
                }
            }
        }
        // Read the actual baked pose, not an analytic goal. A repair is
        // staged in ordinary rotation keys, then independently re-evaluated.
        // Root motion, arms, swing intervals and integer-frame keys stay put.
        struct MidpointAudit {
            var checks = 0
            var missing = 0
            var drift = 0.0
            var angle = 0.0
            var worst: Int?
            var firstBad: Int?
        }
        let tolerance = 1e-5
        var inserted: [UUID:[Keyframe]] = [:]
        let stagedBones = Dictionary(uniqueKeysWithValues:stage.bones.map { ($0.id,$0) })
        func audit(_ document:Project,collect:Bool) throws -> MidpointAudit {
            var result = MidpointAudit()
            for index in 0..<(samples.count-1) {
                try Task.checkCancellation()
                let frame = spec.first+index
                let candidates = legs.indices.filter { j in
                    let a = samples[index].1[j], b = samples[index+1].1[j]
                    return a.planted && b.planted && a.ankle.distance(to:b.ankle)<1e-6
                }
                guard !candidates.isEmpty else { continue }
                let t = (clock.seconds(frame)+clock.seconds(frame+1))/2
                let pose = Pose(project:document,time:t)
                for j in candidates {
                    let leg = legs[j], target = samples[index].1[j]
                    func missing() {
                        result.missing += 1
                        if result.firstBad == nil { result.firstBad = frame }
                    }
                    guard pose.boneWorld[leg.thigh.id] != nil, pose.boneWorld[leg.shin.id] != nil else {
                        missing(); continue
                    }
                    let ankle = pose.boneTail(leg.shin).distance(to:target.ankle)
                    var drift = ankle, yawError = 0.0
                    if let foot = leg.foot {
                        guard let world = pose.boneWorld[foot.id], let rest = pose.boneRest[foot.id],
                              let base = initial.boneWorld[foot.id] else {
                            missing(); continue
                        }
                        let mirror = base.a*base.d-base.b*base.c < 0
                        guard mirror == (world.a*world.d-world.b*world.c < 0) else {
                            missing(); continue
                        }
                        let yaw = mirror ? .pi-rest.rotation : rest.rotation
                        yawError = abs(Angle.difference(world.rotation,yaw))*Angle.rad2deg
                        let expectedToe = target.ankle+Vec2(cos(yaw),sin(yaw))*(foot.length*base.scaleX)
                        drift = max(drift,pose.boneHead(foot).distance(to:target.ankle),
                                    pose.boneTail(foot).distance(to:expectedToe))
                    }
                    guard drift.isFinite, yawError.isFinite else { missing(); continue }
                    result.checks += 1
                    if drift > result.drift { result.drift = drift; result.worst = frame }
                    result.angle = max(result.angle,yawError)
                    guard drift > tolerance || yawError > tolerance else { continue }
                    if result.firstBad == nil { result.firstBad = frame }
                    guard collect else { continue }
                    let values: [UUID:Double]
                    do { values = try solve(leg,goal:target,at:pose,delta:.zero,frame:frame) }
                    catch { throw Problem.contactRepair(frame) }
                    // Unwrap against the interpolated authored angle, and
                    // reject a branch flip relative to either adjacent key.
                    for (id,value) in values {
                        guard let bone = stagedBones[id],value.isFinite else { throw Problem.contactRepair(frame) }
                        let track = bone.anim.rotation
                        let prior = track.value(at:t)
                        let v = prior+Angle.difference(value*Angle.deg2rad,prior*Angle.deg2rad)*Angle.rad2deg
                        guard abs(v) <= 1e7, abs((bone.constraints?.clamp(v) ?? v)-v)<1e-6,
                              abs(v-track.value(at:clock.seconds(frame)))<180,
                              abs(v-track.value(at:clock.seconds(frame+1)))<180
                        else { throw Problem.contactRepair(frame) }
                        inserted[id,default:[]].append(Keyframe(time:t,value:v,easing:.linear))
                    }
                    report.repairedMidpoints += 1
                }
            }
            return result
        }
        var checked = try audit(stage,collect:spec.repairContact)
        if spec.repairContact {
            report.driftBeforeRepair = checked.drift
            guard checked.missing == 0 else { throw Problem.contactRepair(checked.firstBad ?? spec.first) }
            for i in stage.bones.indices {
                guard let extra = inserted[stage.bones[i].id] else { continue }
                // setKey has a UI touch tolerance and can collapse subframe
                // keys. The generated times are unique and strictly inside
                // the new linear segments; preserve every original key ID.
                stage.bones[i].anim.rotation.keys += extra
                stage.bones[i].anim.rotation.keys.sort { $0.time < $1.time }
                report.repairKeys += extra.count
            }
            report.keys += report.repairKeys
            if report.repairKeys > 0 {
                checked = try audit(stage,collect:false)
            }
            guard checked.firstBad == nil else { throw Problem.contactRepair(checked.firstBad ?? spec.first) }
        }
        report.midpointChecks = checked.checks
        report.midpointMissing = checked.missing
        report.maxMidpointDrift = checked.drift
        report.maxMidpointFootAngle = checked.angle
        report.worstMidpointAfterFrame = checked.worst
        var result = p
        result.bones = stage.bones
        try ProjectFile.validate(result)
        try Task.checkCancellation()
        p = result
        return report
    }

    /// Preserve prior values through the previous frame. A later authored
    /// key gets an incoming guard one frame after the gait. With no such key,
    /// hold the exit position instead of teleporting back to the starting mark.
    /// Never use Track.setKey's touch tolerance here (would merge 120 Hz keys).
    private func splice(_ keys: [Keyframe], into track: inout Track, name: String) throws -> Int {
        guard let first = keys.first, let last = keys.last else { throw Problem.timing }
        let old = track.keys.count
        var left = track.keys.filter { $0.time < first.time }
        var right = track.keys.filter { $0.time > last.time }
        let a = left.last, b = right.first
        func guardKey(_ t: Double, before: Bool) throws -> Keyframe {
            let val = track.value(at: t)
            guard val.isFinite else { throw Problem.occupied(name) }
            var guardKey = Keyframe(time: t, value: val, easing: .linear)
            if let a, let b, a.easing != .linear {
                let w = a.curveWindow ?? Vec2(0, 1)
                let point = w.x + (w.y - w.x) * (t - a.time) / (b.time - a.time)
                let window = before ? Vec2(w.x, point) : Vec2(point, w.y)
                guard w.x >= 0, w.y <= 1, point > w.x, point < w.y,
                      abs(a.baseCurve(window.y) - a.baseCurve(window.x)) > 1e-9 else { throw Problem.occupied(name) }
                if before { left[left.count - 1].curveWindow = window }
                else {
                    guardKey.easing = a.easing; guardKey.cp1 = a.cp1; guardKey.cp2 = a.cp2
                    guardKey.curveWindow = window
                }
            }
            return guardKey
        }
        let previous = clock.seconds(spec.first - 1)
        if spec.first > 0 && (a?.time ?? -1) < previous - 1e-8 {
            let guardKey = try guardKey(previous, before: true)
            left.append(guardKey)
        }
        let next = clock.seconds(spec.last + 1)
        if let b, b.time > next + 1e-8 {
            let guardKey = try guardKey(next, before: false)
            right.insert(guardKey, at: 0)
        }
        track.keys = left + keys + right
        return track.keys.count - old
    }
}
