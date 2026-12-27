import Foundation

/// Analytic two-bone IK (law of cosines). Angles are world angles in radians (y-down coordinate system).
public enum IK {
    /// Solves a chain rooted at `root` (bone A of length l1, then bone B of length l2 attached at A's tail)
    /// so that B's tail reaches `target`. `bend` = +1 / -1 picks the elbow/knee side.
    public static func solve(root: Vec2, l1: Double, l2: Double, target: Vec2, bend: Double) -> (a: Double, b: Double) {
        var d = target.distance(to: root)
        if d < 1e-6 { d = 1e-6 }
        let maxD = l1 + l2
        let minD = abs(l1 - l2) + 1e-6
        d = max(minD, min(maxD, d))
        let phi = (target - root).angle
        let cosA = max(-1, min(1, (l1 * l1 + d * d - l2 * l2) / (2 * l1 * d)))
        let alpha = acos(cosA)
        let cosB = max(-1, min(1, (l1 * l1 + l2 * l2 - d * d) / (2 * l1 * l2)))
        let beta = acos(cosB)
        let s: Double = bend >= 0 ? 1 : -1
        let a = phi + s * alpha
        let b = a - s * (.pi - beta)
        return (a, b)
    }

    /// Orthographic projection of a two-link chain with a specified plane
    /// of flexion. A circle in the plane normal to root→target contains all
    /// possible hinges. Preserve the artist's rest offset and project the
    /// additional radius into screen space. The other component is depth,
    /// so no link ever grows, even for a nearly head-on view.
    struct Projection {
        let a,b:Double
        let upper,lower:Double
    }

    static func project(root:Vec2,l1:Double,l2:Double,restBend:Double,
                        target:Vec2,lateral:Int) -> Projection? {
        let direct=target-root,d=direct.length
        guard (-100...100).contains(lateral),l1>0,l2>0,d>1e-5,
              d<=l1+l2+1e-6,d>=abs(l1-l2)-1e-6 else { return nil }
        let distance=sqrt(max(0,l1*l1+l2*l2+2*l1*l2*cos(restBend)))
        guard distance>1e-5 else { return nil }
        let axis=direct/d,normal=Vec2(axis.y,-axis.x)
        let along=(d*d+(l1-l2)*(l1+l2))/(2*d)
        let radius=sqrt(max(0,(l1-along)*(l1+along)))
        let rest=l1*l2*sin(restBend)/distance
        let base=max(-radius,min(radius,rest))
        let visible=base+(radius-abs(base))*Double(lateral)/100
        let hinge=axis*along+normal*visible
        let distal=direct-hinge
        let upper=hinge.length/l1,lower=distal.length/l2
        // A fully end-on joint has no stable axis for a painted segment.
        guard upper>=0.12,lower>=0.12,upper<=1.000001,lower<=1.000001 else { return nil }
        return Projection(a:hinge.angle,b:distal.angle,upper:min(1,upper),lower:min(1,lower))
    }

}

// MARK: - Editable multi-joint controllers

/// Optional on the driven tip. Ordinary two-bone rigs keep the analytic
/// solver. A cut chooses live world-space handles; IK/FK is a separate track.
struct IKChain: Codable, Hashable {
    static let targetLimit = 16
    struct Target: Codable, Hashable, Identifiable {
        var id: UUID
        var weight: Double = 1
        static let range = 0.001...1000.0
    }

    struct Fade: Codable, Hashable {
        enum Curve: String, Codable, Hashable {
            case linear, smooth
            var title: String { self == .linear ? "线性" : "平滑" }
            func sample(_ x:Double) -> Double { self == .linear ? x : x*x*(3 - 2*x) }
        }
        var duration: Double
        var curve: Curve
    }

    struct Cut: Codable, Hashable {
        var time: Double
        var targets: [Target]
        var fade: Fade? = nil
        // Display only. Never retarget an ambiguous mixed edit to this ID.
        var targetID: UUID { targets[0].id }
        var end: Double { time + (fade?.duration ?? 0) }
        var live: Bool { targets.count != 1 || targets.first?.weight != 1 || fade != nil }

        init(time: Double,targetID: UUID) {
            self.time = time
            targets = [Target(id:targetID)]
        }

        init(time: Double,targets: [Target],fade: Fade?) {
            self.time = time; self.targets = targets; self.fade = fade
        }

        private enum Fields: String,CodingKey { case time,targetID,targets,fade }
        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy:Fields.self)
            time = try c.decode(Double.self,forKey:.time)
            if c.contains(.targets) || c.contains(.fade) {
                guard !c.contains(.targetID) else { throw IKChainError.target }
                targets = try c.decode([Target].self,forKey:.targets)
                fade = c.contains(.fade) ? try c.decode(Fade.self,forKey:.fade) : nil
                guard Self.valid(targets), live else { throw IKChainError.target }
            } else { targets = [Target(id:try c.decode(UUID.self,forKey:.targetID))] }
        }

        func encode(to encoder: Encoder) throws {
            var c = encoder.container(keyedBy:Fields.self)
            try c.encode(time,forKey:.time)
            guard Self.valid(targets) else { throw IKChainError.target }
            if live {
                // Older readers must reject instead of making an immediate
                // cut to only the first of these weighted targets.
                try c.encode(targets,forKey:.targets)
                try c.encodeIfPresent(fade,forKey:.fade)
            } else { try c.encode(targetID,forKey:.targetID) }
        }

        static func valid(_ targets:[Target]) -> Bool {
            (1...IKChain.targetLimit).contains(targets.count) && Set(targets.map(\.id)).count == targets.count
                && targets.allSatisfy { Target.range.contains($0.weight) }
        }

        var normalized: [Target] {
            let total = targets.reduce(0.0) { $0+$1.weight }
            guard total.isFinite, total > 0 else { return [] }
            return targets.map { Target(id:$0.id,weight:$0.weight/total) }
        }
    }

    var count: Int
    var influence = Track(defaultValue: 1)
    var cuts: [Cut] = []

    private func activeCut(at time:Double) -> Int? {
        var low = 0, high = cuts.count
        while low < high {
            let m = (low + high) / 2
            if cuts[m].time <= time.nextUp { low = m + 1 } else { high = m }
        }
        return low > 0 ? low-1 : nil
    }

    func targets(at time:Double, fallback:UUID?) -> [Target] {
        let base = fallback.map { [Target(id:$0)] } ?? []
        guard let i = activeCut(at:time) else { return base }
        let c = cuts[i], next = c.normalized
        guard let fade = c.fade, time.nextUp < c.end else { return next }
        let previous = i > 0 ? cuts[i-1].normalized : base
        guard !previous.isEmpty else { return next }
        let u = fade.curve.sample(max(0,min(1,(time-c.time)/fade.duration)))
        if u <= 0 { return previous }
        if u >= 1 { return next }
        // Two whole live mixes, sampled at the SAME playhead time; first
        // appearances retain authored order, common handles merge.
        var mix = previous.map { Target(id:$0.id,weight:$0.weight*(1-u)) }
        for item in next {
            if let j = mix.firstIndex(where:{ $0.id == item.id }) { mix[j].weight += item.weight*u }
            else { mix.append(Target(id:item.id,weight:item.weight*u)) }
        }
        return mix.filter { $0.weight > 0 }
    }

    mutating func remap(_ ids: [UUID: UUID], renewKeys: Bool) {
        for i in cuts.indices {
            for j in cuts[i].targets.indices {
                let old = cuts[i].targets[j].id
                cuts[i].targets[j].id = ids[old] ?? old
            }
        }
        if renewKeys {
            for i in influence.keys.indices { influence.keys[i].id = UUID() }
        }
    }
}

extension Bone {
    var ikHandles: Set<UUID> {
        var ids = Set(ikChain?.cuts.flatMap { $0.targets.map(\.id) } ?? [])
        if let id = ikTargetID { ids.insert(id) }
        return ids
    }

    func ikTargets(at time: Double) -> [IKChain.Target] {
        ikChain?.targets(at:time,fallback:ikTargetID) ?? ikTargetID.map { [IKChain.Target(id:$0)] } ?? []
    }

    /// Preserve source selection for legacy one-handle controls.
    func ikHandle(at time: Double) -> UUID? {
        let handles = ikTargets(at:time)
        return handles.count == 1 ? handles.first?.id : nil
    }

    func ikGoal(at time:Double,resolve:(UUID)->Vec2?) -> Vec2? {
        let handles = ikTargets(at:time)
        guard !handles.isEmpty else { return nil }
        var result = Vec2.zero
        for item in handles {
            // Do not redistribute missing/hidden sources to the rest. This
            // would silently produce a different pose on an inactive rig.
            guard let point = resolve(item.id) else { return nil }
            result = result + point*item.weight
        }
        return result.x.isFinite && result.y.isFinite ? result : nil
    }

    func ikEditingHandle(at time:Double,named:UUID?) throws -> UUID {
        let ids = ikTargets(at:time).map(\.id)
        if let named {
            guard ids.contains(named) else { throw IKChainError.target }
            return named
        }
        guard ids.count <= 1 else { throw IKChainError.chooseHandle }
        guard let id = ids.first else { throw IKChainError.target }
        return id
    }
}

enum IKChainKey: String { case position, influence, target }

enum IKChainError: LocalizedError {
    case invalidChain, length, target, conflict, keys, limits, protected, procedural, inactive, bakeBusy, bakeRange, bakePose
    case chooseHandle, fadeOverlap
    var errorDescription: String? {
        switch self {
        case .invalidChain: return "请选择连续、无循环的 2–16 根骨骼，末端先选。"
        case .length: return "骨段必须有有限的长度与静止姿势，链内每个关节必须与上级有间距。"
        case .chooseHandle: return "多目标牵引时请选择一个有权重的手柄。合成目标不是可移动的骨骼。"
        case .fadeOverlap: return "目标过渡需在下一次切换之前结束，且不能超过片长。请缩短过渡。"
        case .target: return "IK 目标必须是独立的根手柄，不能是被求解的骨段。"
        case .conflict: return "此链与其他 IK 关节重叠。请先移除重叠控制。"
        case .keys: return "请检查动画时间、目标坐标、权重与切换关键帧。"
        case .limits: return "已达到当前工程的 IK 控制上限。"
        case .protected: return "引用工程中的控制器为只读。请在源工程修改，或先解除引用。"
        case .procedural: return "当前手柄受到动作引用、修饰器或静音影响。请先解除控制，再修改位置。"
        case .bakeBusy: return "这条链含有驱动、动作、动力学、修饰器或静音旋转，请先解除相关控制再烘焙。"
        case .bakeRange: return "请缩短片段后再烘焙。一次最多 3600 个采样点、32768 个旋转键，复杂工程上限更低。"
        case .bakePose: return "此链在部分帧不可见或变换不可逆，未替换原动画。"
        case .inactive: return "当前角度未启用此骨链或目标手柄。"
        }
    }
}

extension Project {
    /// Tip first. Generic editor operations must never turn a driven parent
    /// into a second IK owner or silently freeze solved rotations as FK keys.
    func ikJoints(for tip: Bone, length: Int) -> [Bone] {
        guard (1...16).contains(length) else { return [] }
        var joints = [tip], seen: Set<UUID> = [tip.id]
        while joints.count < length {
            guard let parent = bone(joints.last?.parentID), seen.insert(parent.id).inserted else { return [] }
            joints.append(parent)
        }
        return joints
    }

    func chainOwnsRotation(_ id: UUID) -> Bool {
        bones.contains { tip in
            guard let chain = tip.ikChain else { return false }
            return ikJoints(for: tip, length: chain.count).contains { $0.id == id }
        }
    }

    func validateIKChains() throws {
        try validateParentCuts()
        guard bones.contains(where: { $0.ikChain != nil }) else { return }
        // Validate the bounded, versioned extension, not legacy two-bone
        // controllers, whose formerly missing references still fall back to FK.
        let controlled = bones.filter { $0.ikChain != nil }
        guard controlled.count <= 128 else { throw IKChainError.limits }
        var used = Set<UUID>(), legacy = Set<UUID>()
        for b in bones where b.ikTargetID != nil && b.ikChain == nil {
            legacy.insert(b.id)
            if let parent = b.parentID { legacy.insert(parent) }
        }
        var index = [UUID: Bone]()
        for b in bones { guard index.updateValue(b, forKey: b.id) == nil else { throw IKChainError.invalidChain } }
        var keyCount = 0
        for tip in controlled {
            guard let chain = tip.ikChain, (2...16).contains(chain.count), tip.ikTargetID != nil else {
                throw IKChainError.invalidChain
            }
            var current: Bone? = tip
            for j in 0..<chain.count {
                guard let b = current, !b.isIKTarget else { throw IKChainError.invalidChain }
                guard used.insert(b.id).inserted, !legacy.contains(b.id) else { throw IKChainError.conflict }
                guard (1e-6...1e7).contains(b.length), abs(b.head.x) <= 1e7, abs(b.head.y) <= 1e7,
                      (j + 1 == chain.count || b.head.length > 1e-6),
                      b.restAngle.isFinite, b.bendSign.isFinite,
                      b.constraints.map({ $0.minDeg.isFinite && $0.maxDeg.isFinite }) ?? true else { throw IKChainError.length }
                current = b.parentID.flatMap { index[$0] }
                if let id = b.parentID, index[id] == nil { throw IKChainError.invalidChain }
            }
            var seen = Set<UUID>(ikJoints(for: tip, length: chain.count).map(\.id))
            while let b = current {
                guard seen.insert(b.id).inserted, !b.isIKTarget else { throw IKChainError.invalidChain }
                if let parent = b.parentID, index[parent] == nil { throw IKChainError.invalidChain }
                current = b.parentID.flatMap { index[$0] }
            }
            keyCount += chain.cuts.reduce(0) { $0+$1.targets.count } + chain.influence.keys.count
            guard chain.cuts.count <= 4096, chain.influence.keys.count <= 4096, keyCount <= 65_536 else {
                throw IKChainError.limits
            }
            guard !chain.influence.isDiscrete, chain.influence.muted != true, chain.influence.modifier == nil,
                  (0...1).contains(chain.influence.defaultValue) else { throw IKChainError.keys }
            var previous = -1.0
            var keyIDs = Set<UUID>()
            for key in chain.influence.keys {
                guard key.time >= 0, key.time < 1_000_000, key.time - previous > 1e-8,
                      (0...1).contains(key.value), keyIDs.insert(key.id).inserted,
                      key.easing == .linear, key.cp1 == nil, key.cp2 == nil, key.curveWindow == nil else { throw IKChainError.keys }
                previous = key.time
            }
            previous = -1
            var until = -1.0
            for cut in chain.cuts {
                guard cut.time >= 0, cut.time < 1_000_000, cut.time - previous > 1e-8,
                      IKChain.Cut.valid(cut.targets) else { throw IKChainError.keys }
                guard cut.time.nextUp >= until else { throw IKChainError.fadeOverlap }
                previous = cut.time
                until = cut.end
                if let fade = cut.fade {
                    guard (0.001...60.0).contains(fade.duration), until < 1_000_000 else { throw IKChainError.keys }
                }
            }
            for id in tip.ikHandles {
                guard let h = index[id], h.isIKTarget, h.parentID == nil, h.parentCuts == nil, h.ikTargetID == nil,
                      abs(h.head.x) <= 1_000_000, abs(h.head.y) <= 1_000_000 else { throw IKChainError.target }
            }
        }
    }
}

extension IK {
    private static func editable(_ id: UUID, in p: Project) throws {
        guard !p.linkedSceneList.contains(where: { $0.bones.values.contains(id) }) else { throw IKChainError.protected }
    }

    private static func requireTime(_ t: Double, in p: Project) throws {
        guard t.isFinite, t >= 0, t <= p.duration, t < 1_000_000 else { throw IKChainError.keys }
    }

    private static func newHandle(for tip: Bone, pose: Pose, in p: inout Project) throws -> UUID {
        guard p.bones.count < 8192 else { throw IKChainError.limits }
        guard !pose.inactiveBoneIDs.contains(tip.id), pose.boneWorld[tip.id] != nil else { throw IKChainError.inactive }
        let head = pose.boneTail(tip)
        let base = String(tip.name.prefix(48)) + "_ik"
        var name = base, serial = 2
        let names = Set(p.bones.map { $0.name.lowercased() })
        while names.contains(name.lowercased()) { name = base + "_\(serial)"; serial += 1 }
        let handle = Bone(name: name, head: head, length: 18, restAngle: -90, colorHex: "#FF2D55",
                          tags: ["ik", "target"], isIKTarget: true)
        p.bones.append(handle)
        return handle.id
    }

    @discardableResult
    static func configureChain(tipID: UUID, count: Int, targetID: UUID? = nil,
                               at time: Double = 0, in p: inout Project) throws -> UUID {
        try requireTime(time, in: p)
        guard (2...16).contains(count), let i = p.boneIndex(tipID) else { throw IKChainError.invalidChain }
        let tip = p.bones[i]
        let joints = p.ikJoints(for: tip, length: count)
        guard joints.count == count, !joints.contains(where: \.isIKTarget) else { throw IKChainError.invalidChain }
        for b in joints { try editable(b.id, in: p) }
        let activation = RigActivation(p, at: time)
        guard joints.allSatisfy({ !activation.inactive.contains($0.id) }) else { throw IKChainError.inactive }
        var draft = p
        let id: UUID
        if let existing = targetID ?? tip.ikTargetID {
            try editable(existing, in: p)
            id = existing
        } else {
            id = try newHandle(for: tip, pose: Pose(project: p, time: time), in: &draft)
        }
        draft.bones[i].ikTargetID = id
        var solved = tip.ikChain ?? IKChain(count: count)
        solved.count = count
        draft.bones[i].ikChain = solved
        try draft.validateIKChains()
        p = draft
        return id
    }

    /// Unlike Track.setKey, this must not replace a nearby 120/240 Hz sample.
    static func setChainKey(_ value: Double, at t: Double, on track: inout Track) {
        // Track samples its first key before that key's time. Protect the
        // original frame zero if the first authored motion starts later.
        if track.isEmpty && t > 1e-8 {
            track.keys = [Keyframe(time: 0, value: track.defaultValue, easing: .linear)]
        }
        if let i = track.keys.firstIndex(where: { abs($0.time - t) <= 1e-8 }) {
            track.keys[i].value = value
        } else {
            let i = track.keys.firstIndex(where: { $0.time > t }) ?? track.keys.count
            track.keys.insert(Keyframe(time: t, value: value, easing: .linear), at: i)
        }
    }

    private static func checkPosition(_ handle: Bone, at time: Double, in p: Project) throws {
        let a = handle.anim
        guard !a.x.isMuted, !a.y.isMuted, a.x.modifier == nil, a.y.modifier == nil, !a.x.isDiscrete, !a.y.isDiscrete,
              handle.fkFollow?[.position] == nil,
              handle.smartChannels?.contains(where:{ $0.property == .boneX || $0.property == .boneY }) != true,
              !p.actionInstanceList.contains(where: { item in
                  guard !item.muted, item.weight > 0, time >= item.start, time <= item.end,
                        let src = p.actionList.first(where: { $0.id == item.clipID })?.bones[handle.id] else { return false }
                  return !src.x.isEmpty || !src.y.isEmpty
              }) else { throw IKChainError.procedural }
    }

    static func keyChain(tipID: UUID, at time: Double, position: Vec2?, influence: Double?,
                         handleID: UUID? = nil, in p: inout Project) throws {
        try requireTime(time, in: p)
        try editable(tipID, in: p)
        guard position != nil || influence != nil, handleID == nil || position != nil,
              let i = p.boneIndex(tipID), var cfg = p.bones[i].ikChain else { throw IKChainError.target }
        let tip = p.bones[i], activation = RigActivation(p, at: time)
        guard !activation.inactive.contains(tipID),
              tip.ikTargets(at:time).allSatisfy({ !activation.inactive.contains($0.id) }) else { throw IKChainError.inactive }
        var draft = p
        if let position {
            let id = try tip.ikEditingHandle(at:time,named:handleID)
            guard let j = p.boneIndex(id), p.bones[j].isIKTarget else { throw IKChainError.target }
            let handle = p.bones[j]
            try editable(id, in:p)
            guard abs(position.x) <= 1_000_000, abs(position.y) <= 1_000_000 else { throw IKChainError.keys }
            try checkPosition(handle, at: time, in: p)
            let a = handle.anim
            var x = a.x, y = a.y
            setChainKey(position.x - handle.head.x, at: time, on: &x)
            setChainKey(position.y - handle.head.y, at: time, on: &y)
            guard max(x.keys.count, y.keys.count) <= 65_536 else { throw IKChainError.limits }
            draft.bones[j].anim.x = x
            draft.bones[j].anim.y = y
        }
        if let influence {
            guard (0...1).contains(influence) else { throw IKChainError.keys }
            setChainKey(influence, at: time, on: &cfg.influence)
            draft.bones[i].ikChain = cfg
        }
        try draft.validateIKChains()
        p = draft
    }

    /// A switch references a real independent controller, not the sampled
    /// coordinates of that controller. Its subsequent motion stays live.
    static func retargetChain(tipID: UUID, at time: Double, targetID: UUID, in p: inout Project) throws {
        try retargetChain(tipID:tipID,at:time,targets:[.init(id:targetID)],fade:nil,in:&p)
    }

    static func retargetChain(tipID:UUID,at time:Double,targets:[IKChain.Target],fade:IKChain.Fade?,
                              in p:inout Project) throws {
        try requireTime(time, in:p)
        try editable(tipID,in:p)
        guard let i = p.boneIndex(tipID), var cfg = p.bones[i].ikChain else { throw IKChainError.invalidChain }
        guard IKChain.Cut.valid(targets) else { throw IKChainError.target }
        let active = RigActivation(p,at:time)
        guard !active.inactive.contains(tipID) else { throw IKChainError.inactive }
        for t in targets {
            try editable(t.id,in:p)
            guard !active.inactive.contains(t.id) else { throw IKChainError.inactive }
        }
        let existing = cfg.cuts.firstIndex(where:{ abs($0.time-time) <= 1e-8 })
        let at = existing.map { cfg.cuts[$0].time } ?? time
        // A lone non-unit weight has no effect. Keep the old cut encoding
        // unless there is a real transition or another hand.
        let assigned = targets.count == 1 ? [IKChain.Target(id:targets[0].id)] : targets
        let cut = IKChain.Cut(time:at,targets:assigned,fade:fade)
        if fade != nil, cut.end > p.duration.nextUp { throw IKChainError.fadeOverlap }
        if let existing { cfg.cuts[existing] = cut }
        else {
            let index = cfg.cuts.firstIndex(where:{ $0.time > time }) ?? cfg.cuts.count
            cfg.cuts.insert(cut,at:index)
        }
        var draft = p
        draft.bones[i].ikChain = cfg
        try draft.validateIKChains()
        p = draft
    }

    @discardableResult
    static func addChainHandle(tipID: UUID, at time: Double, in p: inout Project) throws -> UUID {
        try requireTime(time, in: p)
        try editable(tipID, in: p)
        guard let tip = p.bone(tipID), tip.ikChain != nil else { throw IKChainError.invalidChain }
        var draft = p
        let handle = try newHandle(for: tip, pose: Pose(project: p, time: time), in: &draft)
        try retargetChain(tipID: tipID, at: time, targetID: handle, in: &draft)
        p = draft
        return handle
    }

    static func removeChainKey(tipID: UUID, at time: Double, kind: IKChainKey,
                               handleID: UUID? = nil, in p: inout Project) throws {
        try requireTime(time, in: p)
        try editable(tipID, in: p)
        guard let i = p.boneIndex(tipID), var cfg = p.bones[i].ikChain,
              kind == .position || handleID == nil else { throw IKChainError.invalidChain }
        var draft = p
        func matches(_ t: Double) -> Bool { abs(t - time) <= 1e-8 }
        switch kind {
        case .position:
            let id = try p.bones[i].ikEditingHandle(at:time,named:handleID)
            guard let j = p.boneIndex(id) else { throw IKChainError.target }
            try editable(id, in: p)
            try checkPosition(p.bones[j], at: time, in: p)
            draft.bones[j].anim.x.keys.removeAll { matches($0.time) }
            draft.bones[j].anim.y.keys.removeAll { matches($0.time) }
        case .influence:
            cfg.influence.keys.removeAll { matches($0.time) }
        case .target:
            cfg.cuts.removeAll { matches($0.time) }
        }
        draft.bones[i].ikChain = cfg
        guard draft != p else { throw IKChainError.keys }
        try draft.validateIKChains()
        p = draft
    }

    static func clearChain(tipID: UUID, in p: inout Project) throws {
        try editable(tipID, in: p)
        guard let i = p.boneIndex(tipID), p.bones[i].ikChain != nil else { throw IKChainError.invalidChain }
        p.bones[i].ikChain = nil
        p.bones[i].ikTargetID = nil
    }
}

// MARK: - Length-preserving reach and constrained refinement

extension IK {
    /// Solves in the frame of the first animated parent. For proportional limbs,
    /// the reachability-interval construction hits every reachable point,
    /// including a fully straight chain beginning on the target axis. Nonuniform
    /// scales and joint limits use a bounded, deterministic damped Jacobian pass.
    /// No frame-to-frame state: reverse scrubbing and exports give identical poses.
    static func solveChain(_ joints: [Bone], time: Double, parent: AffineTransform,
                           target: Vec2, fk: [Double], blend: Double) -> [Double]? {
        let count = joints.count
        guard (1...16).contains(count), fk.count == count, fk.allSatisfy(\.isFinite),
              blend.isFinite, blend > 0, target.x.isFinite, target.y.isFinite,
              abs(parent.a * parent.d - parent.b * parent.c) > 1e-12 else { return nil }
        let rest = joints.map { $0.restAngle * Angle.deg2rad }
        let base = fk.map { $0 * Angle.deg2rad }
        let locked = joints.map { $0.ikLocked == true }
        if locked.allSatisfy({ $0 }) { return fk }
        let anchor = parent.apply(joints[0].head)
        var translations = Vec2.zero, offsets = [Vec2](), scales = [Vec2]()
        var grossScale = 1.0, lengths = [Double](), localAngles = [Double]()
        for i in joints.indices {
            let b = joints[i]
            translations += Vec2(b.anim.x.value(at: time), b.anim.y.value(at: time))
            let scale = b.sampledScale(at:time), sx = scale.x, sy = scale.y
            guard sx.isFinite, sy.isFinite, abs(sx) >= 1e-8, abs(sy) >= 1e-8 else { return nil }
            let offset = i + 1 < count ? joints[i+1].head : Vec2(b.length, 0)
            let effective = Vec2(sx * offset.x, sy * offset.y)
            let length = effective.length * grossScale
            guard length.isFinite, length > 1e-10, length < 1e10 else { return nil }
            lengths.append(length)
            localAngles.append(effective.angle)
            scales.append(Vec2(sx, sy))
            grossScale *= abs(sx)
            offsets.append(offset)
        }
        // Translation tracks in Pose are added in world space (not rotated
        // with the parent). Factor them out of the endpoint exactly once.
        let goal = parent.inverted.applyVector(target - anchor - translations)
        guard goal.x.isFinite, goal.y.isFinite else { return nil }
        let eps = 1e-7
        func limit(_ radians: Double, at i: Int) -> Double {
            if locked[i] { return base[i] }
            let near = base[i] + Angle.difference(radians, base[i])
            guard let constraint = joints[i].constraints else { return near }
            // Choose an equivalent angle inside the permitted interval when one
            // exists, not necessarily the representative closest to zero.
            let lo = min(constraint.minDeg, constraint.maxDeg) * Angle.deg2rad
            let hi = max(constraint.minDeg, constraint.maxDeg) * Angle.deg2rad
            let twoPi = 2 * Double.pi
            if near < lo {
                let wrapped = near + ceil((lo - near) / twoPi) * twoPi
                if wrapped <= hi { return wrapped }
                return abs(Angle.difference(near, lo)) <= abs(Angle.difference(near, hi)) ? lo : hi
            }
            if near > hi {
                let wrapped = near - ceil((near - hi) / twoPi) * twoPi
                if wrapped >= lo { return wrapped }
                return abs(Angle.difference(near, hi)) <= abs(Angle.difference(near, lo)) ? hi : lo
            }
            return near
        }

        func sample(_ angles: [Double], derivatives: Bool) -> (end: Vec2, jacobian: [Vec2]) {
            var world = AffineTransform.identity, endpoint = Vec2.zero
            var pivots = [Vec2](), bases = [AffineTransform]()
            if derivatives { pivots.reserveCapacity(count); bases.reserveCapacity(count) }
            for i in angles.indices {
                if derivatives { pivots.append(endpoint); bases.append(world) }
                world = world * AffineTransform.rotation(radians: rest[i] + angles[i])
                    * AffineTransform.scale(scales[i].x, scales[i].y)
                endpoint += world.applyVector(offsets[i])
            }
            guard derivatives else { return (endpoint, []) }
            // ∂tip/∂θi = parentLinear * perpendicular(parentLinear^{-1}
            // * (tip - pivot)). This remains correct under reflected and
            // anisotropic parent transformations, unlike a world-space CCD turn.
            let jacobian = angles.indices.map { i -> Vec2 in
                let v = bases[i].inverted.applyVector(endpoint - pivots[i])
                return bases[i].applyVector(v.perpendicular)
            }
            return (endpoint, jacobian)
        }

        let original = sample(base, derivatives: false).end
        if original.distance(to: goal) < eps { return fk }
        let total = lengths.reduce(0, +)
        guard total.isFinite, total > 1e-9 else { return nil }
        var remaining = Array(repeating: 0.0, count: count + 1)
        var minimum = remaining
        var largest = 0.0
        for i in joints.indices.reversed() {
            remaining[i] = remaining[i + 1] + lengths[i]
            largest = max(largest, lengths[i])
            minimum[i] = max(0, 2 * largest - remaining[i])
        }
        let rawDistance = goal.length
        let distance = min(total, max(minimum[0], rawDistance))
        let direction = rawDistance > eps ? goal.angle : (original.length > eps ? original.angle : 0)
        let desired = Vec2.unitX.rotated(by: direction) * distance
        // Pick smooth internal chords by fitting one circular arc to the
        // total chord. Actual per-joint chord lengths are then clamped to
        // what the *remaining polygon* can reach (including a dominant link).
        func sinc(_ u: Double) -> Double { abs(u) < 1e-9 ? 1 : sin(u) / u }
        var low = 0.0, high = Double.pi
        for _ in 0..<35 {
            let u = (low + high) * 0.5
            if sinc(u) > distance / total { low = u } else { high = u }
        }
        let curvature = (low + high) / 2
        func arcSeed(_ sign: Double) -> [Double] {
            var pivot = Vec2.zero, accumulated = 0.0, values = [Double]()
            for i in joints.indices {
                let span = desired - pivot, d = span.length, length = lengths[i]
                let allowedLow = max(minimum[i+1], abs(d - length))
                let allowedHigh = min(remaining[i+1], d + length)
                let preferred = remaining[i+1] * sinc(curvature * remaining[i+1] / total)
                let chord = min(allowedHigh, max(allowedLow, preferred))
                let worldAngle: Double
                if d <= 1e-10 {
                    worldAngle = direction + sign * .pi * 0.5
                } else if i == count - 1 {
                    worldAngle = span.angle
                } else {
                    let cosAngle = (length * length + d * d - chord * chord) / (2 * d * length)
                    worldAngle = span.angle + sign * acos(min(1, max(-1, cosAngle)))
                }
                pivot += Vec2.unitX.rotated(by: worldAngle) * length
                let delta = worldAngle - accumulated - rest[i] - localAngles[i]
                values.append(limit(delta, at: i))
                accumulated = worldAngle - localAngles[i]
            }
            return values
        }

        func refine(_ seed: [Double]) -> (angles: [Double], residual: Double) {
            var values = seed
            var error = sample(values, derivatives: false).end.distance(to: goal)
            guard error.isFinite else { return (values, .infinity) }
            if error <= eps { return (values, error) }
            var damping = max(1e-8, total * total * 1e-7)
            for _ in 0..<48 {
                let state = sample(values, derivatives: true)
                let r = goal - state.end
                var aa = damping, ab = 0.0, bb = damping
                var columns = state.jacobian
                // Joint at a hard stop? Remove only the blocked contribution;
                // other bones can still absorb a reachable part of the motion.
                for i in columns.indices {
                    if locked[i] { columns[i] = .zero; continue }
                    let c = columns[i], tendency = c.dot(r)
                    if let rule = joints[i].constraints {
                        let deg = values[i] * Angle.rad2deg
                        if (tendency > 0 && deg >= max(rule.maxDeg, rule.minDeg) - 1e-9) ||
                           (tendency < 0 && deg <= min(rule.maxDeg, rule.minDeg) + 1e-9) {
                            columns[i] = .zero
                            continue
                        }
                    }
                    aa += c.x * c.x; ab += c.x * c.y; bb += c.y * c.y
                }
                let determinant = aa * bb - ab * ab
                guard determinant.isFinite, determinant > 1e-24 else { break }
                let v = Vec2((bb * r.x - ab * r.y) / determinant, (aa * r.y - ab * r.x) / determinant)
                let step = columns.map { $0.dot(v) }
                let biggest = step.reduce(0.0) { max($0, abs($1)) }
                guard biggest.isFinite, biggest > 1e-12 else { break }
                var factor = min(1, 0.55 / biggest)
                var improved = false
                for _ in 0..<8 {
                    let next = values.indices.map { i -> Double in
                        let angle = values[i] + factor * step[i]
                        if let constraint = joints[i].constraints {
                            return constraint.clamp(angle * Angle.rad2deg) * Angle.deg2rad
                        }
                        return angle
                    }
                    let distance = sample(next, derivatives: false).end.distance(to: goal)
                    if distance < error - 1e-12 {
                        values = next; error = distance
                        improved = true
                        break
                    }
                    factor *= 0.5
                }
                if error <= eps { break }
                if improved { damping = max(1e-12, damping * 0.6) }
                else {
                    damping *= 8
                    if damping > total * total { break }
                }
            }
            return (values, error)
        }
        // Fuse locked spans into single lever arms for a geometric seed.
        // An ordinary Jacobian cannot leave a collinear pose when the only
        // free hinge must rotate by 180 degrees. This seed is exact for
        // uniform scales; refine always measures the original full skeleton.
        func fusedSeed() -> [Double]? {
            guard locked.contains(true) else { return nil }
            var free = [Int](), pivots = [Vec2]()
            var m = AffineTransform.identity, pivot = Vec2.zero
            for i in joints.indices {
                if !locked[i] { free.append(i); pivots.append(pivot) }
                let angle = rest[i] + (locked[i] ? base[i] : 0)
                m = m * AffineTransform.rotation(radians: angle) * AffineTransform.scale(scales[i].x, scales[i].y)
                pivot += m.applyVector(offsets[i])
            }
            guard let start = pivots.first else { return nil }
            pivots.append(pivot)
            var compact = [Bone](), previous = 0.0
            for (k, i) in free.enumerated() {
                let span = pivots[k + 1] - pivots[k]
                guard span.length > 1e-9 else { return nil }
                var b = joints[i]
                b.anim = BoneAnimation()
                b.head = Vec2(compact.last?.length ?? 0, 0)
                b.length = span.length
                b.restAngle = Angle.difference(span.angle, previous) * Angle.rad2deg
                b.bendSign = joints.last?.bendSign ?? 1
                compact.append(b)
                previous = span.angle
            }
            guard let answer = solveChain(compact, time: time, parent: .identity, target: goal - start,
                                          fk: free.map { fk[$0] }, blend: 1) else { return nil }
            var result = base
            for (i, value) in zip(free, answer) { result[i] = value * Angle.deg2rad }
            return result
        }
        let sign: Double = (joints.last?.bendSign ?? 1) >= 0 ? 1 : -1
        var best = refine(fusedSeed() ?? arcSeed(sign))
        if best.residual > eps {
            // Constrained poses can have only one legal elbow. Keep the
            // preferred branch on ties, but do not leave reachable gaps.
            for seed in [base, arcSeed(-sign)] {
                let candidate = refine(seed)
                if candidate.residual + eps < best.residual { best = candidate }
                if best.residual <= eps { break }
            }
        }
        guard best.residual.isFinite, best.angles.allSatisfy(\.isFinite) else { return nil }
        let w = min(blend, 1)
        return joints.indices.map { i in
            if locked[i] { return fk[i] }
            let a = base[i]
            let change = joints[i].constraints == nil ? Angle.difference(best.angles[i], a) : best.angles[i] - a
            let blended = (a + change * w) * Angle.rad2deg
            return joints[i].constraints?.clamp(blended) ?? blended
        }
    }
}

extension IK {
    /// Convert an active controller to ordinary editable FK rotations at
    /// project cadence. Includes the exact endpoint for nonintegral durations.
    /// Retains all handle curves and other channels, and never partially writes.
    @discardableResult
    static func bakeChain(tipID: UUID, in p: inout Project) throws -> Int {
        try p.validateIKChains()
        guard let tip = p.bone(tipID), let cfg = tip.ikChain else { throw IKChainError.invalidChain }
        let joints = p.ikJoints(for: tip, length: cfg.count)
        for b in joints { try editable(b.id, in: p) }
        let fps = p.frameRate
        guard (1...240).contains(p.fps), p.duration > 0, p.duration * fps <= 3599 else { throw IKChainError.bakeRange }
        let last = Int(ceil(p.duration * fps))
        guard (last + 1) * cfg.count <= 32_768,
              p.bones.count <= 1_000_000 / (last + 1) else { throw IKChainError.bakeRange }
        let ids = Set(joints.map(\.id))
        let active = Set(p.actionInstanceList.filter { !$0.muted && $0.weight > 0 && $0.start <= p.duration }.map(\.clipID))
        guard !p.smartBoneList.contains(where: { driver in
            driver.enabled && (ids.contains(driver.boneID) || driver.targets.contains {
                $0.kind == .boneRotation && ids.contains($0.targetID)
            })
        }), !p.actionList.contains(where: { clip in
            active.contains(clip.id) && clip.bones.contains { ids.contains($0.key) && !$0.value.rotation.isEmpty }
        }), !joints.contains(where: {
            $0.anim.rotation.isMuted || $0.anim.rotation.isDiscrete || $0.anim.rotation.modifier != nil || $0.dynamics != nil
        }) else { throw IKChainError.bakeBusy }

        // Stage artwork, particles and camera never feed skeletal evaluation.
        // Skip them so a large bitmap or emitter cannot inflate a gesture bake.
        var sample = p
        sample.layers = []
        sample.camera = CameraAnimation()
        var curves = Array(repeating: [Keyframe](), count: cfg.count)
        for frame in 0...last {
            if Task.isCancelled { throw CancellationError() }
            let t = frame == last ? p.duration : Double(frame) / fps
            if frame != last && p.duration - t <= 1e-9 && frame > 0 { continue }
            let pose = Pose(project: sample, time: t)
            for (i, bone) in joints.enumerated() {
                guard var value = pose.chainRotations[bone.id], value.isFinite else { throw IKChainError.bakePose }
                if let previous = curves[i].last?.value, bone.constraints == nil {
                    value = previous + Angle.difference(value * Angle.deg2rad, previous * Angle.deg2rad) * Angle.rad2deg
                }
                curves[i].append(Keyframe(time: t, value: value, easing: .linear))
            }
        }
        var draft = p
        for (i, bone) in joints.enumerated() {
            // Authored keys on an ignored joint are already the FK result.
            if bone.ikLocked == true { continue }
            guard let j = draft.boneIndex(bone.id) else { throw IKChainError.invalidChain }
            // A temporarily shortened project may still have off-range keys.
            curves[i].append(contentsOf: bone.anim.rotation.keys.filter { $0.time > p.duration })
            draft.bones[j].anim.rotation.keys = curves[i]
        }
        try clearChain(tipID: tipID, in: &draft)
        try draft.validateIKChains()
        p = draft
        return curves[0].prefix { $0.time <= p.duration }.count
    }
}

// MARK: - Animated parent spaces and FK-preserving joint locks

/// parentID == nil is an explicit release to world, not "use the rest parent".
/// Keep the full affine basis: forcing a rotation/scale decomposition would
/// jump when passing an object between differently stretched or mirrored arms.
struct BoneParentCut: Codable, Hashable {
    var time: Double
    var parentID: UUID?
    var offset: AffineTransform = .identity
    /// Used only to safely release a prop when its target is deleted.
    var worldBasis: AffineTransform = .identity

    static func stable(_ m: AffineTransform) -> Bool {
        [m.a, m.b, m.c, m.d].allSatisfy { abs($0) <= 1e8 } &&
        abs(m.tx) <= 1e10 && abs(m.ty) <= 1e10 && abs(m.a * m.d - m.b * m.c) > 1e-12
    }
}

enum ParentCutError: LocalizedError {
    case cyclic, reference, times, inactive, controlled, space, protected, limit, missing
    var errorDescription: String? {
        switch self {
        case .cyclic: return "切换会在当前或后续帧形成骨骼循环。请先解除反向父级。"
        case .reference: return "请选择有效的骨骼；独立 IK 手柄不参与换父或跳过 IK。"
        case .times: return "父级键的时间无效或重复。"
        case .inactive: return "当前角度不包含这根骨骼，或目标骨骼可能在另一角度隐藏。"
        case .controlled: return "不能拆开实时 IK 链。请切换整条链的根骨父级，或先烘焙或解除 IK。"
        case .space: return "切换处的父级变换不可逆或超出安全范围。请检查缩放。"
        case .protected: return "请先解除工程引用，或在源工程中编辑这组骨骼。"
        case .limit: return "父级动画超出安全上限。请分段编辑或减少切换键。"
        case .missing: return "这个时刻没有父级键。"
        }
    }
}

extension Bone {
    var switchedParentIDs: Set<UUID> { Set(parentCuts?.compactMap(\.parentID) ?? []) }

    func parentCut(at time: Double) -> BoneParentCut? {
        guard let cuts = parentCuts else { return nil }
        var low = 0, high = cuts.count
        while low < high {
            let mid = (low + high) / 2
            if cuts[mid].time <= time.nextUp { low = mid + 1 } else { high = mid }
        }
        return low == 0 ? nil : cuts[low - 1]
    }

    func activeParentID(at time: Double) -> UUID? {
        if let cut = parentCut(at: time) { return cut.parentID }
        return parentID
    }

    mutating func releaseMissingParents(_ removed: Set<UUID>) {
        guard var cuts = parentCuts else { return }
        for i in cuts.indices {
            if let id = cuts[i].parentID, removed.contains(id) {
                cuts[i].parentID = nil
                cuts[i].offset = cuts[i].worldBasis
            }
        }
        parentCuts = cuts
    }

    mutating func remapParents(_ ids: [UUID: UUID], shift: Vec2 = .zero, localShift: Vec2 = .zero) {
        guard var cuts = parentCuts else { return }
        let move = AffineTransform.translation(shift)
        let undoHead = AffineTransform.translation(-localShift)
        for i in cuts.indices {
            if let source = cuts[i].parentID {
                cuts[i].parentID = ids[source] ?? source
            } else {
                cuts[i].offset = move * cuts[i].offset
            }
            cuts[i].offset = cuts[i].offset * undoHead
            cuts[i].worldBasis = move * cuts[i].worldBasis * undoHead
        }
        parentCuts = cuts
    }
}

extension Project {
    /// Rest coordinates never follow these edges. Only a transient FK/IK
    /// evaluation uses their actual topology (including post-IK descendants).
    func parented(at t: Double) -> Project {
        guard bones.contains(where: { $0.parentCuts != nil }) else { return self }
        var sample = self
        for i in bones.indices {
            if let cut = bones[i].parentCut(at: t) { sample.bones[i].parentID = cut.parentID }
        }
        return sample
    }

    /// Sweep *all* event boundaries, including keys outside a temporarily
    /// shortened timeline. Apply simultaneous edits together before testing.
    func validateParentCuts() throws {
        guard bones.contains(where: { $0.parentCuts != nil || $0.ikLocked == true }) else { return }
        guard bones.count <= 8192 else { throw ParentCutError.limit }
        var index = [UUID: Int](), linked = [UUID: UUID]()
        for (i, b) in bones.enumerated() {
            guard index.updateValue(i, forKey: b.id) == nil else { throw ParentCutError.reference }
            if b.isIKTarget && (b.ikLocked == true || b.parentCuts != nil) { throw ParentCutError.reference }
        }
        guard bones.contains(where: { $0.parentCuts != nil }) else { return }
        for link in linkedSceneList { for id in link.bones.values { linked[id] = link.id } }
        // A nested variant may borrow its always-visible outer controller,
        // never a sibling's or a descendant's intermittently missing control.
        let rigMap = rigSetList.isEmpty ? nil : try RigPartition(self)
        // The first solve pivot can move between spaces; internal IK links
        // cannot change span under a controller with a fixed joint count.
        for tip in bones where tip.ikTargetID != nil {
            let depth = tip.ikChain?.count ?? 2
            guard (2...16).contains(depth) else { throw ParentCutError.controlled }
            var joint: Bone? = tip
            for _ in 1..<depth {
                guard joint?.parentCuts == nil else { throw ParentCutError.controlled }
                joint = joint?.parentID.flatMap { index[$0] }.map { bones[$0] }
            }
        }
        var parents = [Int](), events = [(time: Double, child: Int, parent: Int)]()
        for (i, b) in bones.enumerated() {
            if let parent = b.parentID, index[parent] == nil { throw ParentCutError.reference }
            parents.append(b.parentID.flatMap { index[$0] } ?? -1)
            guard let cuts = b.parentCuts else { continue }
            guard !cuts.isEmpty, cuts.count <= 4096, events.count + cuts.count <= 65_536 else { throw ParentCutError.limit }
            var previous = -1.0
            for cut in cuts {
                guard cut.time >= 0, cut.time < 1_000_000, cut.time - previous > 1e-8 else { throw ParentCutError.times }
                previous = cut.time
                guard BoneParentCut.stable(cut.offset), BoneParentCut.stable(cut.worldBasis) else { throw ParentCutError.space }
                var parent = -1
                if cut.parentID == nil && cut.offset != cut.worldBasis { throw ParentCutError.space }
                if let id = cut.parentID {
                    guard let j = index[id], !bones[j].isIKTarget else { throw ParentCutError.reference }
                    guard linked[b.id] == linked[id] else { throw ParentCutError.protected }
                    if rigMap?.allowsParent(of: b.id, to: id) == false { throw ParentCutError.inactive }
                    parent = j
                }
                events.append((cut.time, i, parent))
            }
        }
        var visit = Array(repeating: 0, count: bones.count)
        var generation = 0
        var budget = 8_000_000
        // Paths already traced at one boundary are shared by all changes
        // at that time. Iterative to handle deep, untrusted files safely.
        func verify(_ start: Int) throws {
            var j = start
            while j >= 0, visit[j] != generation {
                guard visit[j] != -generation else { throw ParentCutError.cyclic }
                budget -= 1
                guard budget >= 0 else { throw ParentCutError.limit }
                visit[j] = -generation
                j = parents[j]
            }
            j = start
            while j >= 0, visit[j] == -generation { visit[j] = generation; j = parents[j] }
        }
        generation += 1
        for i in bones.indices { try verify(i) }
        events.sort { $0.time < $1.time }
        var k = 0
        while k < events.count {
            let from = k
            while k < events.count, events[k].time == events[from].time {
                parents[events[k].child] = events[k].parent
                k += 1
            }
            generation += 1
            for i in from..<k { try verify(events[i].child) }
        }
    }
}

extension IK {
    /// Add or replace a hand-off. Bind against the exact pre-cut world pose
    /// (including smart drivers, actions and solved joints), never the last
    /// playback frame. This makes arbitrary scrubs and off-frame edits stable.
    static func parentCut(boneID: UUID, parentID: UUID?, at time: Double, in p: inout Project) throws {
        try parentCuts([.init(boneID:boneID,parentID:parentID)],at:time,in:&p)
    }

    struct ParentChange: Hashable {
        let boneID: UUID
        let parentID: UUID?
    }

    /// Apply one final graph, never a sequence of temporarily cyclic graphs.
    /// All changed bones share one canonical event and one pre-cut pose.
    static func parentCuts(_ changes:[ParentChange],at time:Double,in p:inout Project) throws {
        try requireTime(time,in:p)
        guard (1...16).contains(changes.count),
              Set(changes.map(\.boneID)).count == changes.count else { throw ParentCutError.reference }
        let rig = RigActivation(p,at:time)
        var canonical = Set<Double>()
        for change in changes {
            try editable(change.boneID,in:p)
            if let parent = change.parentID {
                try editable(parent,in:p)
                guard let b = p.bone(parent), !b.isIKTarget,parent != change.boneID else { throw ParentCutError.reference }
            }
            guard let bone = p.bone(change.boneID), !bone.isIKTarget else { throw ParentCutError.reference }
            guard !rig.inactive.contains(change.boneID),
                  !rig.inactive.contains(change.parentID ?? change.boneID) else { throw ParentCutError.inactive }
            if let key = bone.parentCuts?.first(where:{ abs($0.time-time) <= 1e-8 }) { canonical.insert(key.time) }
        }
        // Do not collapse two distinct existing times into one implicitly.
        guard canonical.count <= 1 else { throw ParentCutError.times }
        let event = canonical.first ?? time
        try requireTime(event,in:p)
        var draft = p
        for change in changes {
            guard let i = draft.boneIndex(change.boneID) else { throw ParentCutError.reference }
            var cuts = draft.bones[i].parentCuts ?? []
            let key = BoneParentCut(time:event,parentID:change.parentID)
            if let j = cuts.firstIndex(where:{ $0.time == event }) { cuts[j] = key }
            else { cuts.insert(key,at:cuts.firstIndex(where:{ $0.time > event }) ?? cuts.count) }
            draft.bones[i].parentCuts = cuts
        }
        try draft.validateIKChains()
        try rebindParentCuts(from:event,changed:Set(changes.map(\.boneID)),in:&draft)
        try draft.validateParentCuts()
        p = draft
    }

    static func removeParentCut(boneID: UUID, at time: Double, in p: inout Project) throws {
        try editable(boneID, in: p)
        guard time.isFinite, let i = p.boneIndex(boneID), var cuts = p.bones[i].parentCuts,
              let key = cuts.firstIndex(where: { abs($0.time - time) <= 1e-8 }) else { throw ParentCutError.missing }
        let deleted = cuts.remove(at: key)
        var draft = p
        draft.bones[i].parentCuts = cuts.isEmpty ? nil : cuts
        try draft.validateIKChains()
        try rebindParentCuts(from: deleted.time, changed: [boneID], in: &draft)
        try draft.validateParentCuts()
        p = draft
    }

    static func lockJoint(boneID: UUID, locked: Bool, in p: inout Project) throws {
        try editable(boneID, in: p)
        guard let i = p.boneIndex(boneID), !p.bones[i].isIKTarget else { throw ParentCutError.reference }
        var draft = p
        draft.bones[i].ikLocked = locked ? true : nil
        try draft.validateIKChains()
        try rebindParentCuts(from: 0, changed: [boneID], in: &draft)
        try draft.validateParentCuts()
        p = draft
    }

    /// Rebind later keys in the changed subtree so inserting or removing a
    /// cut before a later hand-off cannot leave a stale inverse there. Only
    /// touches the affected dependency closure, never another linked shot.
    private static func rebindParentCuts(from start: Double, changed ids: Set<UUID>, in p: inout Project) throws {
        guard p.bones.contains(where: { ($0.parentCuts?.last?.time ?? -1) >= start }) else { return }
        var dependent = [UUID: Set<UUID>]()
        for b in p.bones {
            if let parent = b.parentID { dependent[parent, default: []].insert(b.id) }
            for key in b.parentCuts ?? [] where key.parentID != nil {
                if let parent = key.parentID { dependent[parent, default: []].insert(b.id) }
            }
            if b.ikTargetID != nil {
                let joints = p.ikJoints(for: b, length: b.ikChain?.count ?? 2)
                if let root = joints.last {
                    for joint in joints { dependent[joint.id, default: []].insert(root.id) }
                }
            }
        }
        var affected = ids, queue = Array(ids)
        while let parent = queue.popLast() {
            for child in dependent[parent] ?? [] where affected.insert(child).inserted { queue.append(child) }
        }
        let remote = Set(p.linkedSceneList.flatMap { $0.bones.values })
        var events = [Double: [(Int, Int)]]()
        for (i, b) in p.bones.enumerated() where affected.contains(b.id) && !remote.contains(b.id) {
            for (j, cut) in (b.parentCuts ?? []).enumerated() where cut.time >= start {
                events[cut.time, default: []].append((i, j))
            }
        }
        guard !events.isEmpty else { return }
        guard p.bones.count <= 1_000_000 / events.count else { throw ParentCutError.limit }
        var stage = p
        stage.layers = []
        stage.camera = CameraAnimation()
        for time in events.keys.sorted() {
            if Task.isCancelled { throw CancellationError() }
            // All simultaneous swaps see the same pre-cut graph, even when
            // their final graph would be cyclic if applied one by one.
            var before = stage
            for i in stage.bones.indices where stage.bones[i].parentCuts != nil {
                if let cuts = stage.bones[i].parentCuts, let last = cuts.lastIndex(where: { $0.time <= time.nextUp }),
                   cuts[last].time >= time {
                    before.bones[i].parentCuts = last == 0 ? nil : Array(cuts[..<last])
                }
            }
            let pose = Pose(project: before, time: time)
            for (i, j) in events[time] ?? [] {
                guard var cut = stage.bones[i].parentCuts?[j] else { throw ParentCutError.missing }
                let child = before.bones[i]
                guard pose.boneWorld[child.id] != nil else { throw ParentCutError.inactive }
                let old = pose.parentBasis(of: child)
                let next: AffineTransform
                if let id = cut.parentID {
                    guard let m = pose.boneWorld[id] else { throw ParentCutError.inactive }
                    next = m
                } else { next = .identity }
                guard BoneParentCut.stable(old), BoneParentCut.stable(next) else { throw ParentCutError.space }
                cut.offset = next.inverted * old
                cut.worldBasis = old
                guard BoneParentCut.stable(cut.offset) else { throw ParentCutError.space }
                stage.bones[i].parentCuts?[j] = cut
            }
        }
        p.bones = stage.bones
    }
}


extension IK {
    /// Canvas FK writes must obey the same locks as live playback. A handed
    /// off prop pivots in its new space, never rotating the other character.
    static func gestureAngles(tip: Bone, at target: Vec2, pose: Pose) -> [UUID: Double] {
        let source = pose.project
        var joints = [tip]
        if tip.parentCut(at: pose.time) == nil, let parent = source.bone(tip.parentID) { joints.insert(parent, at: 0) }
        guard !joints.contains(where: { source.chainOwnsRotation($0.id) || pose.inactiveBoneIDs.contains($0.id) }),
              !source.linkedSceneList.contains(where: { link in joints.contains { link.bones.values.contains($0.id) } }),
              let root = joints.first else { return [:] }
        let fk = joints.map { b -> Double in
            let value = b.anim.rotation.value(at: pose.time)
            return b.constraints?.clamp(value) ?? value
        }
        guard let resolved = solveChain(joints, time: pose.time, parent: pose.parentBasis(of: root),
                                        target: target, fk: fk, blend: 1) else { return [:] }
        var keys = [UUID: Double]()
        for (bone, value) in zip(joints, resolved) where bone.ikLocked != true { keys[bone.id] = value }
        return keys
    }
}
