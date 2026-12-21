import Foundation

public struct MotionRequest: Hashable {
    public var preset: String
    public var targetBone: UUID?
    public var targetLayer: UUID?
    public var side: String
    public var start: Double
    public var duration: Double
    public var repeatCount: Int
    public var intensity: Double
    /// Extra hint, e.g. "look left" / "enter right".
    public var hint: String

    public init(preset: String, targetBone: UUID? = nil, targetLayer: UUID? = nil, side: String = "", start: Double,
                duration: Double = 1, repeatCount: Int = 1, intensity: Double = 1, hint: String = "") {
        self.preset = preset; self.targetBone = targetBone; self.targetLayer = targetLayer; self.side = side
        self.start = start; self.duration = max(0.1, duration); self.repeatCount = max(1, repeatCount)
        self.intensity = max(0.1, min(2.5, intensity)); self.hint = hint
    }
}

/// Hand-tuned motion presets. The AI planner only picks presets + parameters, so the result
/// always has proper anticipation / follow-through instead of raw, floaty keyframes.
public enum MotionLibrary {

    public struct PresetInfo: Hashable, Identifiable {
        public var id: String { name }
        public var name: String
        public var target: String     // "bone" | "layer" | "any"
        public var description: String
    }

    public static let catalog: [PresetInfo] = [
        .init(name: "wave", target: "bone", description: "挥手：抬起前臂并左右摆动（默认左臂）"),
        .init(name: "nod", target: "bone", description: "点头：头部向下再回弹"),
        .init(name: "shake", target: "bone", description: "摇头：头部左右摆动"),
        .init(name: "tilt", target: "bone", description: "歪头：头部倾斜保持"),
        .init(name: "jump", target: "bone", description: "跳跃：下蹲蓄力、腾起、落地缓冲（作用于 hips）"),
        .init(name: "walk", target: "bone", description: "走路：双腿交替摆动、手臂反向摆动（作用于 legs/arms）"),
        .init(name: "run", target: "bone", description: "跑步：更快的步伐与更大的摆动"),
        .init(name: "dance", target: "bone", description: "跳舞：扭动身体、双臂上下交替"),
        .init(name: "bounce", target: "bone", description: "弹跳：原地上下弹动"),
        .init(name: "spin", target: "bone", description: "转圈：整体旋转 360°"),
        .init(name: "point", target: "bone", description: "指向前方：手臂伸直抬起"),
        .init(name: "clap", target: "bone", description: "拍手：双手快速合拢"),
        .init(name: "breathe", target: "bone", description: "呼吸：身体轻微起伏"),
        .init(name: "squash", target: "bone", description: "挤压拉伸：弹性缩放"),
        .init(name: "surprise", target: "bone", description: "惊讶：头部上抬放大、嘴巴张大"),
        .init(name: "think", target: "bone", description: "思考：歪头、眼睛看向一侧"),
        .init(name: "tailwag", target: "bone", description: "尾巴摆动（猫）"),
        .init(name: "enter", target: "bone", description: "入场：从画面一侧走出"),
        .init(name: "exit", target: "bone", description: "出场：走出画面"),
        .init(name: "talk", target: "layer", description: "说话：嘴巴随节奏开合"),
        .init(name: "blink", target: "layer", description: "眨眼"),
        .init(name: "look", target: "layer", description: "眼神：看向左/右/上/下"),
        .init(name: "pop", target: "layer", description: "弹入：图层从 0 缩放弹出并淡入（hint 含 out 则结尾弹出消失）"),
        .init(name: "float", target: "layer", description: "漂浮：图层上下轻微浮动"),
        .init(name: "noise", target: "bone", description: "随机抖动：尾巴/头发等随机颤动"),
        .init(name: "camera_push", target: "camera", description: "推镜：镜头缓慢推近（hint 含 out 则拉远）"),
        .init(name: "camera_shake", target: "camera", description: "镜头晃动"),
        .init(name: "camera_follow", target: "camera", description: "镜头跟随角色（hips）"),
        .init(name: "gesture", target: "layer", description: "手型：hint 写 point（指）/fist（握拳）/hold（托住）/open（张开），可持续 side"),
        .init(name: "expression", target: "layer", description: "表情：hint 写 happy/sad/surprised/angry/neutral（眼睛+嘴）"),
        .init(name: "shrug", target: "bone", description: "耸肩：双肩抬起、双手外翻"),
        .init(name: "kick", target: "bone", description: "踢腿"),
        .init(name: "punch", target: "bone", description: "出拳"),
        .init(name: "sit", target: "bone", description: "蹲下/坐下"),
        .init(name: "stand", target: "bone", description: "站起来"),
        .init(name: "look_around", target: "bone", description: "左右张望"),
        .init(name: "sneeze", target: "bone", description: "打喷嚏"),
        .init(name: "bow", target: "bone", description: "鞠躬"),
    ]

    public static let names: [String] = catalog.map { $0.name }
    public static let bonePresets: [String] = catalog.filter { $0.target == "bone" }.map { $0.name }
    public static let layerPresets: [String] = catalog.filter { $0.target == "layer" }.map { $0.name }
    public static let cameraPresets: [String] = catalog.filter { $0.target == "camera" }.map { $0.name }

    // MARK: Helpers

    struct KF { var time: Double; var value: Double; var ease: Easing = .easeInOut; var cp1: Vec2? = nil; var cp2: Vec2? = nil
        init(_ t: Double, _ v: Double, _ e: Easing = .easeInOut) { time = t; value = v; ease = e }
        init(_ t: Double, _ v: Double, _ e: Easing, cp1: Vec2?, cp2: Vec2?) { time = t; value = v; ease = e; self.cp1 = cp1; self.cp2 = cp2 }
    }
    static func set(_ track: inout Track, _ kfs: [KF]) {
        for k in kfs { track.setKey(time: k.time, value: k.value, easing: k.ease, cp1: k.cp1, cp2: k.cp2) }
    }

    static func findBone(_ project: Project, target: String?, tags: [String], side: String) -> Bone? {
        if let t = target, !t.isEmpty, let b = TargetResolver.bone(t, in: project) { return b }
        var cands = project.bones.filter { b in tags.allSatisfy { b.tags.contains($0) } }
        if cands.isEmpty { cands = project.bones.filter { b in tags.contains(where: { b.tags.contains($0) }) } }
        let wantSide = side.isEmpty ? (target?.lowercased() ?? "") : side
        if wantSide.contains("left") || wantSide.contains("左") { cands = cands.filter { $0.tags.contains("left") } }
        else if wantSide.contains("right") || wantSide.contains("右") { cands = cands.filter { $0.tags.contains("right") } }
        if let t = target?.lowercased(), !t.isEmpty {
            if let m = cands.first(where: { $0.name.lowercased().contains(t) || $0.tags.contains(where: { $0 == t }) }) { return m }
        }
        return cands.first
    }

    static func findLayer(_ project: Project, target: String?, tags: [String]) -> Layer? {
        if let t = target, !t.isEmpty, let l = TargetResolver.layer(t, in: project) { return l }
        var cands = project.layers.filter { l in l.isContainer && tags.allSatisfy { l.tags.contains($0) } }
        if cands.isEmpty { cands = project.layers.filter { l in tags.contains(where: { l.tags.contains($0) }) } }
        return cands.first
    }

    static func mirror(_ b: Bone) -> Double { b.tags.contains("right") ? -1 : 1 }

    static func setBone(_ project: inout Project, _ id: UUID, _ edit: (inout BoneAnimation) -> Void) {
        guard let i = project.boneIndex(id) else { return }
        edit(&project.bones[i].anim)
    }
    static func setLayer(_ project: inout Project, _ id: UUID, _ edit: (inout LayerAnimation) -> Void) {
        guard let i = project.layerIndex(id) else { return }
        edit(&project.layers[i].anim)
    }

    // MARK: Entry point

    /// Applies a preset. Returns the time at which the motion ends (0 when nothing matched).
    @discardableResult
    public static func apply(_ req: MotionRequest, to project: inout Project) -> Double {
        let t0 = max(0, req.start), k = req.intensity, n = req.repeatCount
        let hint = req.hint.lowercased()
        let sideText = (req.side + " " + hint).lowercased()

        switch req.preset {
        case "gesture":
            // hint / side say which pose: point | fist | hold | open
            let want = hint.lowercased()
            let kind: Int = want.contains("point") || want.contains("指") ? 2 : want.contains("fist") || want.contains("拳") ? 1 : want.contains("hold") || want.contains("托") || want.contains("捧") || want.contains("拿") ? 3 : 0
            let left = sideText.contains("left") || sideText.contains("左")
            let right = sideText.contains("right") || sideText.contains("右")
            let hands = project.layers.filter { l in
                l.kind == .switchLayer && l.tags.contains("hand") && (!left && !right || (left && l.tags.contains("left")) || (right && l.tags.contains("right")))
            }
            guard !hands.isEmpty else { return 0 }
            let end = t0 + req.duration
            for hand in hands {
                let back = hand.anim.switchIndex.value(at: end)
                setLayer(&project, hand.id) { a in
                    set(&a.switchIndex, [KF(t0, a.switchIndex.value(at: t0), .linear), KF(t0 + 0.08, Double(kind), .linear), KF(end - 0.05, Double(kind), .linear), KF(end, back, .linear)])
                }
            }
            // Pointing reads best with the forearm lifted in front of the body.
            if kind == 2 {
                let fore = findBone(project, target: req.targetBone.flatMap { project.bone($0)?.name }, tags: ["arm", "forearm"], side: sideText)
                if let f = fore, let u = f.parentID.flatMap({ project.bone($0) }) {
                    let m = mirror(f)
                    for b in [u, f] {
                        // Arm out to the side, forearm straight: the index finger (drawn along the forearm) points outward.
                        let lift = b.id == u.id ? -75 * k * m : -15 * k * m
                        setBone(&project, b.id) { a in set(&a.rotation, [KF(t0, a.rotation.value(at: t0)), KF(t0 + 0.25, lift, .easeOutBack), KF(end - 0.2, lift), KF(end, 0)]) }
                    }
                }
            }
            return end

        case "wave":
            guard let fore = findBone(project, target: req.targetBone.flatMap { project.bone($0)?.name }, tags: ["arm", "forearm"], side: sideText),
                  let upper = fore.parentID.flatMap({ project.bone($0) }) else { return 0 }
            let m = mirror(fore), base = -100 * k * m
            let lift = 0.3, cyc = 0.4
            let end = t0 + lift + cyc * Double(n) + 0.3
            setBone(&project, upper.id) { a in
                set(&a.rotation, [KF(t0, 0, .easeOut), KF(t0 + lift, -60 * k * m, .easeOutBack), KF(end - 0.3, -60 * k * m), KF(end, 0)])
            }
            setBone(&project, fore.id) { a in
                var kfs = [KF(t0, 0, .easeOut), KF(t0 + lift, base, .easeOutBack)]
                for i in 0..<n {
                    let dir = i % 2 == 0 ? 1.0 : -1.0
                    kfs.append(KF(t0 + lift + cyc * (Double(i) + 0.5), base + dir * 28 * k * m))
                }
                kfs.append(KF(end - 0.3, base))
                kfs.append(KF(end, 0))
                set(&a.rotation, kfs)
            }
            return end

        case "nod":
            guard let head = findBone(project, target: req.targetBone.flatMap { project.bone($0)?.name }, tags: ["head"], side: "") else { return 0 }
            var kfsY: [KF] = [], kfsS: [KF] = []
            let p = 0.55 / max(0.6, k)
            for i in 0..<n {
                let s = t0 + p * Double(i)
                kfsY += [KF(s, 0, .easeOut), KF(s + 0.2, 14 * k, .easeOut), KF(s + 0.35, 3 * k), KF(s + p, 0)]
                kfsS += [KF(s, 1, .easeOut), KF(s + 0.2, 0.94), KF(s + 0.35, 0.99), KF(s + p, 1)]
            }
            let end = t0 + p * Double(n)
            setBone(&project, head.id) { a in set(&a.y, kfsY); set(&a.scaleX, kfsS) }
            return end

        case "shake":
            guard let head = findBone(project, target: req.targetBone.flatMap { project.bone($0)?.name }, tags: ["head"], side: "") else { return 0 }
            var kfs: [KF] = [], kfsX: [KF] = []
            let p = 0.45 / max(0.6, k)
            for i in 0..<n {
                let s = t0 + p * Double(i)
                kfs += [KF(s, 0, .easeOut), KF(s + 0.11, 13 * k, .easeInOut), KF(s + 0.24, -11 * k), KF(s + p, 0)]
                kfsX += [KF(s, 0, .easeOut), KF(s + 0.11, 6 * k), KF(s + 0.24, -5 * k), KF(s + p, 0)]
            }
            let end = t0 + p * Double(n)
            setBone(&project, head.id) { a in set(&a.rotation, kfs); set(&a.x, kfsX) }
            return end

        case "tilt":
            guard let head = findBone(project, target: req.targetBone.flatMap { project.bone($0)?.name }, tags: ["head"], side: "") else { return 0 }
            let d = req.duration, sgn: Double = (sideText.contains("right") || sideText.contains("右")) ? -1 : 1
            let end = t0 + d
            setBone(&project, head.id) { a in set(&a.rotation, [KF(t0, 0), KF(t0 + 0.25, 14 * k * sgn, .easeOutBack), KF(end - 0.25, 14 * k * sgn), KF(end, 0)]) }
            return end

        case "jump", "hop":
            guard let hips = findBone(project, target: req.targetBone.flatMap { project.bone($0)?.name }, tags: ["root"], side: "") else { return 0 }
            // sx = across the bone (horizontal for an upright root), sy = along the bone (vertical)
            var y: [KF] = [], sx: [KF] = [], sy: [KF] = []
            var armL: [KF] = [], armR: [KF] = [], legL: [KF] = [], legR: [KF] = []
            let arms = project.bones.filter { $0.tags.contains("arm") && $0.tags.contains("upper") }
            let shins = project.bones.filter { $0.tags.contains("leg") && $0.tags.contains("shin") }
            let p = 1.05 / max(0.7, min(1.5, k))
            let height = 150 * k
            for i in 0..<n {
                let s = t0 + p * Double(i)
                y += [KF(s, 0, .easeOut), KF(s + 0.12, 10 * k, .easeOut), KF(s + 0.2, 10 * k), KF(s + 0.52, -height, .easeOut), KF(s + 0.84, 0, .easeIn), KF(s + 0.9, 6 * k, .easeOut), KF(s + p, 0)]
                sx += [KF(s, 1, .easeOut), KF(s + 0.12, 1.1), KF(s + 0.52, 0.96), KF(s + 0.84, 1), KF(s + 0.9, 1.12, .easeOut), KF(s + p, 1)]
                sy += [KF(s, 1, .easeOut), KF(s + 0.12, 0.86), KF(s + 0.52, 1.08), KF(s + 0.84, 1), KF(s + 0.9, 0.88, .easeOut), KF(s + p, 1)]
                armL += [KF(s, 0, .easeOut), KF(s + 0.45, -75 * k, .easeOutBack), KF(s + 0.84, -40 * k), KF(s + p, 0)]
                armR += [KF(s, 0, .easeOut), KF(s + 0.45, 75 * k, .easeOutBack), KF(s + 0.84, 40 * k), KF(s + p, 0)]
                legL += [KF(s, 0, .easeOut), KF(s + 0.5, 45 * k, .easeOut), KF(s + 0.84, 0)]
                legR += [KF(s, 0, .easeOut), KF(s + 0.5, -45 * k, .easeOut), KF(s + 0.84, 0)]
            }
            let end = t0 + p * Double(n)
            setBone(&project, hips.id) { a in set(&a.y, y); set(&a.scaleX, sy); set(&a.scaleY, sx) }
            for a in arms { let m = mirror(a); setBone(&project, a.id) { anim in set(&anim.rotation, m > 0 ? armL : armR) } }
            for l in shins { let m = mirror(l); setBone(&project, l.id) { anim in set(&anim.rotation, m > 0 ? legL : legR) } }
            return end

        case "walk", "run":
            let run = req.preset == "run"
            let period = (run ? 0.42 : 0.62) / max(0.6, k)
            let amp = (run ? 38.0 : 26.0) * k
            let end = t0 + req.duration
            let steps = max(2, Int(req.duration / (period / 4)))
            let thighs = project.bones.filter { $0.tags.contains("leg") && $0.tags.contains("thigh") }
            let shins = project.bones.filter { $0.tags.contains("leg") && $0.tags.contains("shin") }
            let uppers = project.bones.filter { $0.tags.contains("arm") && $0.tags.contains("upper") }
            var hipsY: [KF] = [], hipsR: [KF] = []
            var thighK: [UUID: [KF]] = [:], shinK: [UUID: [KF]] = [:], armK: [UUID: [KF]] = [:]
            for i in 0...steps {
                let t = t0 + Double(i) * period / 4
                let phi = Double(i) * .pi / 2
                // Keep each bone in one channel: a knee sample keyed by a thigh ID
                // would overwrite the opposite-signed hip swing at every stride.
                for b in thighs {
                    let m = mirror(b)
                    thighK[b.id, default: []].append(KF(t, amp * sin(phi) * m, .easeInOut))
                }
                for b in shins {
                    let m = mirror(b)
                    shinK[b.id, default: []].append(KF(t, (run ? 30.0 : 14.0) * k * m * max(0, -sin(phi)), .easeInOut))
                }
                for b in uppers {
                    let m = mirror(b)
                    armK[b.id, default: []].append(KF(t, -(run ? 22.0 : 14.0) * k * sin(phi) * m, .easeInOut))
                }
                hipsY.append(KF(t, -((run ? 9.0 : 5.0) * k) * abs(sin(phi)), .easeInOut))
                hipsR.append(KF(t, 2.5 * k * sin(phi), .easeInOut))
            }
            if let hips = findBone(project, target: nil, tags: ["root"], side: "") {
                setBone(&project, hips.id) { a in set(&a.y, hipsY); set(&a.rotation, hipsR) }
            }
            for (id, kfs) in thighK { setBone(&project, id) { a in set(&a.rotation, kfs) } }
            for (id, kfs) in shinK { setBone(&project, id) { a in set(&a.rotation, kfs) } }
            for (id, kfs) in armK { setBone(&project, id) { a in set(&a.rotation, kfs) } }
            return end

        case "dance":
            guard let hips = findBone(project, target: nil, tags: ["root"], side: "") else { return 0 }
            let end = t0 + req.duration
            let beat = 0.42 / max(0.7, k)
            let beats = max(2, Int(req.duration / beat))
            var hx: [KF] = [], hr: [KF] = [], hy: [KF] = [], headR: [KF] = []
            var armK: [UUID: [KF]] = [:]
            let uppers = project.bones.filter { $0.tags.contains("arm") && $0.tags.contains("upper") }
            for i in 0...beats {
                let t = t0 + Double(i) * beat
                let s = sin(Double(i) * .pi / 2)
                hx.append(KF(t, 22 * k * s, .easeInOut))
                hr.append(KF(t, 6 * k * s, .easeInOut))
                hy.append(KF(t, -6 * k * abs(s), .easeInOut))
                headR.append(KF(t, -10 * k * s, .easeInOut))
                for b in uppers {
                    let m = mirror(b)
                    let up = (i % 2 == 0) ? -70.0 : 15.0
                    armK[b.id, default: []].append(KF(t, (m > 0 ? up : -up) * k, .easeInOut))
                }
            }
            setBone(&project, hips.id) { a in set(&a.x, hx); set(&a.rotation, hr); set(&a.y, hy) }
            if let head = findBone(project, target: nil, tags: ["head"], side: "") {
                setBone(&project, head.id) { a in set(&a.rotation, headR) }
            }
            for (id, kfs) in armK { setBone(&project, id) { a in set(&a.rotation, kfs) } }
            return end

        case "bounce":
            guard let hips = findBone(project, target: nil, tags: ["root"], side: "") else { return 0 }
            let p = 0.5 / max(0.6, k), end = t0 + p * Double(n)
            var y: [KF] = [], sy: [KF] = []
            for i in 0..<n {
                let s = t0 + p * Double(i)
                y += [KF(s, 0, .easeIn), KF(s + p / 2, -26 * k, .easeOut), KF(s + p, 0)]
                sy += [KF(s, 1.0, .easeOut), KF(s + p / 2, 1.04), KF(s + p, 1.0)]
            }
            setBone(&project, hips.id) { a in set(&a.y, y); set(&a.scaleX, sy) }
            return end

        case "spin":
            guard let hips = findBone(project, target: nil, tags: ["root"], side: "") else { return 0 }
            let end = t0 + req.duration
            let dir: Double = (sideText.contains("counter") || sideText.contains("逆")) ? -1 : 1
            setBone(&project, hips.id) { a in set(&a.rotation, [KF(t0, 0, .easeInOut), KF(end, 360 * dir)]) }
            return end

        case "point":
            guard let fore = findBone(project, target: req.targetBone.flatMap { project.bone($0)?.name }, tags: ["arm", "forearm"], side: sideText),
                  let upper = fore.parentID.flatMap({ project.bone($0) }) else { return 0 }
            let m = mirror(fore), end = t0 + req.duration
            setBone(&project, upper.id) { a in set(&a.rotation, [KF(t0, 0, .easeOutBack), KF(t0 + 0.3, -55 * k * m), KF(end - 0.25, -55 * k * m), KF(end, 0)]) }
            setBone(&project, fore.id) { a in set(&a.rotation, [KF(t0, 0, .easeOutBack), KF(t0 + 0.3, -70 * k * m), KF(end - 0.25, -70 * k * m), KF(end, 0)]) }
            if let head = findBone(project, target: nil, tags: ["head"], side: "") {
                setBone(&project, head.id) { a in set(&a.rotation, [KF(t0, 0), KF(t0 + 0.3, 8 * k * m), KF(end - 0.25, 8 * k * m), KF(end, 0)]) }
            }
            return end

        case "clap":
            let fores = project.bones.filter { $0.tags.contains("arm") && $0.tags.contains("forearm") }
            guard fores.count >= 2 else { return 0 }
            let p = 0.4 / max(0.6, k), end = t0 + p * Double(n)
            for fore in fores {
                let m = mirror(fore)
                var kfs: [KF] = []
                for i in 0..<n {
                    let s = t0 + p * Double(i)
                    // bring hands together in front of the chest: rotate both forearms inward
                    let inward = 95 * k * m
                    kfs += [KF(s, 0, .easeOut), KF(s + 0.12, inward, .easeOut), KF(s + 0.2, inward - 15 * k * m), KF(s + p, 0)]
                }
                setBone(&project, fore.id) { a in set(&a.rotation, kfs) }
            }
            return end

        case "breathe":
            guard let spine = findBone(project, target: req.targetBone.flatMap { project.bone($0)?.name }, tags: ["spine"], side: "") ?? findBone(project, target: nil, tags: ["root"], side: "") else { return 0 }
            let p = 1.8 / max(0.6, k), end = t0 + p * Double(n)
            var kfs: [KF] = []
            for i in 0..<n {
                let s = t0 + p * Double(i)
                kfs += [KF(s, 1), KF(s + p / 2, 1.035 * k), KF(s + p, 1)]
            }
            setBone(&project, spine.id) { a in set(&a.scaleX, kfs) }
            return end

        case "squash":
            guard let hips = findBone(project, target: nil, tags: ["root"], side: "") else { return 0 }
            let end = t0 + 0.6 * Double(n)
            var sx: [KF] = [], sy: [KF] = []
            for i in 0..<n {
                let s = t0 + 0.6 * Double(i)
                sx += [KF(s, 1, .easeOut), KF(s + 0.12, 1 + 0.18 * k, .easeOut), KF(s + 0.3, 1 - 0.08 * k), KF(s + 0.6, 1)]
                sy += [KF(s, 1, .easeOut), KF(s + 0.12, 1 - 0.18 * k, .easeOut), KF(s + 0.3, 1 + 0.08 * k), KF(s + 0.6, 1)]
            }
            setBone(&project, hips.id) { a in set(&a.scaleX, sy); set(&a.scaleY, sx) }
            return end

        case "surprise":
            guard let head = findBone(project, target: nil, tags: ["head"], side: "") else { return 0 }
            let end = t0 + req.duration
            setBone(&project, head.id) { a in
                set(&a.y, [KF(t0, 0, .easeOutBack), KF(t0 + 0.15, -14 * k), KF(end - 0.2, -14 * k), KF(end, 0)])
                set(&a.scaleX, [KF(t0, 1, .easeOutBack), KF(t0 + 0.15, 1 + 0.1 * k), KF(end - 0.2, 1 + 0.1 * k), KF(end, 1)])
                set(&a.scaleY, [KF(t0, 1, .easeOutBack), KF(t0 + 0.15, 1 + 0.1 * k), KF(end - 0.2, 1 + 0.1 * k), KF(end, 1)])
            }
            if let mouth = findLayer(project, target: nil, tags: ["mouth"]) {
                setLayer(&project, mouth.id) { a in set(&a.switchIndex, [KF(t0, 0), KF(t0 + 0.1, 3), KF(end, 0)]) }
            }
            return end

        case "think":
            guard let head = findBone(project, target: nil, tags: ["head"], side: "") else { return 0 }
            let end = t0 + req.duration
            setBone(&project, head.id) { a in set(&a.rotation, [KF(t0, 0), KF(t0 + 0.3, 10 * k, .easeOutBack), KF(end - 0.3, 10 * k), KF(end, 0)]) }
            if let eyes = findLayer(project, target: nil, tags: ["eyes"]) {
                setLayer(&project, eyes.id) { a in
                    set(&a.x, [KF(t0, 0), KF(t0 + 0.3, 6 * k), KF(end - 0.3, 6 * k), KF(end, 0)])
                    set(&a.y, [KF(t0, 0), KF(t0 + 0.3, -5 * k), KF(end - 0.3, -5 * k), KF(end, 0)])
                }
            }
            return end

        case "tailwag":
            let tails = project.bones.filter { $0.tags.contains("tail") }.sorted { $0.name < $1.name }
            guard !tails.isEmpty else { return 0 }
            let end = t0 + req.duration
            let p = 0.5 / max(0.6, k)
            let steps = max(2, Int(req.duration / (p / 4)))
            for (i, t) in tails.enumerated() {
                var kfs: [KF] = []
                for j in 0...steps {
                    let time = t0 + Double(j) * p / 4
                    kfs.append(KF(time, 16 * k * sin(Double(j) * .pi / 2 - Double(i) * 0.9), .easeInOut))
                }
                setBone(&project, t.id) { a in set(&a.rotation, kfs) }
            }
            return end

        case "enter", "exit":
            guard let hips = findBone(project, target: nil, tags: ["root"], side: "") else { return 0 }
            let fromRight = sideText.contains("right") || sideText.contains("右") || sideText.contains("从右")
            let dir: Double = fromRight ? 1 : -1
            let off = project.canvasWidth / 2 + 320
            let end = t0 + req.duration
            if req.preset == "enter" {
                setBone(&project, hips.id) { a in set(&a.x, [KF(t0, off * dir), KF(end, 0, .easeOut)]) }
            } else {
                setBone(&project, hips.id) { a in set(&a.x, [KF(t0, 0), KF(end, off * dir, .easeIn)]) }
            }
            _ = apply(MotionRequest(preset: "walk", start: t0, duration: req.duration, intensity: k), to: &project)
            return end

        case "talk":
            guard let mouth = findLayer(project, target: req.targetLayer.flatMap { project.layer($0)?.name }, tags: ["mouth"]) else { return 0 }
            let end = t0 + req.duration
            let pattern = [2, 1, 3, 1, 0, 2, 3, 1, 2, 0, 3, 2, 1, 3, 2, 1]
            var kfs: [KF] = []
            var t = t0
            var i = 0
            let step = 0.13 / max(0.6, min(1.6, k))
            while t < end {
                kfs.append(KF(t, Double(pattern[i % pattern.count]), .linear))
                t += step * (i % 3 == 0 ? 1.6 : 1.0)
                i += 1
            }
            kfs.append(KF(end, 0))
            setLayer(&project, mouth.id) { a in set(&a.switchIndex, kfs) }
            return end

        case "blink":
            guard let eyes = findLayer(project, target: req.targetLayer.flatMap { project.layer($0)?.name }, tags: ["eyes"]) else { return 0 }
            let gaps: [Double] = [2.6, 3.4, 2.1, 4.0, 2.8]
            var t = t0
            var kfs: [KF] = []
            for i in 0..<n {
                guard t + 0.14 <= t0 + req.duration || i == 0 else { break }
                kfs += [KF(t, 0), KF(t + 0.07, 1), KF(t + 0.14, 0)]
                t += gaps[i % gaps.count] / max(0.6, k)
            }
            guard !kfs.isEmpty else { return 0 }
            setLayer(&project, eyes.id) { a in set(&a.switchIndex, kfs) }
            return min(t0 + req.duration, kfs.last!.time)

        case "look":
            guard let eyes = findLayer(project, target: req.targetLayer.flatMap { project.layer($0)?.name }, tags: ["eyes"]) else { return 0 }
            var dx = 0.0, dy = 0.0
            if hint.contains("left") || hint.contains("左") { dx = -7 } else if hint.contains("right") || hint.contains("右") { dx = 7 }
            if hint.contains("up") || hint.contains("上") { dy = -5 } else if hint.contains("down") || hint.contains("下") { dy = 5 }
            if dx == 0 && dy == 0 { dx = 7 }
            let end = t0 + req.duration
            setLayer(&project, eyes.id) { a in
                set(&a.x, [KF(t0, 0), KF(t0 + 0.2, dx * k, .easeOut), KF(end - 0.2, dx * k), KF(end, 0)])
                set(&a.y, [KF(t0, 0), KF(t0 + 0.2, dy * k, .easeOut), KF(end - 0.2, dy * k), KF(end, 0)])
            }
            return end

        case "pop":
            guard let layer = req.targetLayer.flatMap({ project.layer($0) }) ?? findLayer(project, target: req.hint, tags: ["prop"]) ?? project.sortedLayers.last(where: { $0.isRenderable }) else { return 0 }
            let end = t0 + req.duration
            let out = hint.contains("out") || hint.contains("退") || hint.contains("消失")
            setLayer(&project, layer.id) { a in
                set(&a.scaleX, [KF(t0, 0, .linear), KF(t0 + 0.4, 1, .easeOutBack)] + (out ? [KF(end - 0.25, 1), KF(end, 0, .easeInBack)] : []))
                set(&a.scaleY, [KF(t0, 0, .linear), KF(t0 + 0.4, 1, .easeOutBack)] + (out ? [KF(end - 0.25, 1), KF(end, 0, .easeInBack)] : []))
                set(&a.opacity, [KF(t0, 0, .linear), KF(t0 + 0.15, 1, .linear)] + (out ? [KF(end - 0.2, 1, .linear), KF(end, 0, .linear)] : []))
            }
            return end

        case "float":
            guard let layer = req.targetLayer.flatMap({ project.layer($0) }) ?? findLayer(project, target: req.hint, tags: ["prop"]) ?? project.sortedLayers.last(where: { $0.isRenderable }) else { return 0 }
            let end = t0 + req.duration, period = 1.4 / max(0.5, k)
            var y: [KF] = [], r: [KF] = []
            var tt = t0
            var i = 0
            while tt < end + 1e-9 {
                y.append(KF(tt, i % 2 == 0 ? 0 : -14 * k, .easeInOut))
                r.append(KF(tt, i % 2 == 0 ? -2.5 * k : 2.5 * k, .easeInOut))
                tt += period / 2
                i += 1
            }
            setLayer(&project, layer.id) { a in set(&a.y, y); set(&a.rotation, r) }
            return end

        case "noise", "jitter":
            guard let bone = findBone(project, target: req.targetBone.flatMap { project.bone($0)?.name }, tags: ["tail"], side: sideText) else { return 0 }
            let end = t0 + req.duration
            var rng = SeededRandom(seed: Int(t0 * 1000) + 13)
            var kfs: [KF] = []
            var tt = t0
            let base = bone.anim.rotation.value(at: t0)
            while tt < end + 1e-9 {
                kfs.append(KF(tt, base + rng.range(-1, 1) * 7 * k, .linear))
                tt += 1.0 / 12.0
            }
            setBone(&project, bone.id) { a in set(&a.rotation, kfs) }
            return end

        case "expression":
            var status = 0
            let mood = hint.lowercased()
            let happy = mood.contains("happy") || mood.contains("开心") || mood.contains("笑")
            let sad = mood.contains("sad") || mood.contains("难过") || mood.contains("伤心")
            let surprised = mood.contains("surprise") || mood.contains("惊讶") || mood.contains("吃惊")
            let angry = mood.contains("angry") || mood.contains("生气")
            let end = t0 + req.duration
            if let mouth = findLayer(project, target: req.targetLayer.flatMap { project.layer($0)?.name }, tags: ["mouth"]) {
                let idx = happy ? 4 : ((sad || angry) ? 5 : (surprised ? 3 : 0))
                setLayer(&project, mouth.id) { a in set(&a.switchIndex, [KF(t0, a.switchIndex.value(at: t0), .linear), KF(t0 + 0.15, Double(idx), .linear), KF(end, Double(idx), .linear), KF(end + 0.2, 0, .linear)]) }
                status += 1
            }
            if let eyes = findLayer(project, target: nil, tags: ["eyes"]) {
                let closed = happy ? 1 : 0
                setLayer(&project, eyes.id) { a in set(&a.switchIndex, [KF(t0, a.switchIndex.value(at: t0), .linear), KF(t0 + 0.15, Double(closed), .linear), KF(end, Double(closed), .linear), KF(end + 0.2, 0, .linear)]) }
                status += 1
            }
            if let head = findBone(project, target: req.targetBone.flatMap { project.bone($0)?.name }, tags: ["head"], side: "") {
                let tilt: Double = happy ? 8 : (sad ? -6 : 0)
                setBone(&project, head.id) { a in
                    set(&a.rotation, [KF(t0, a.rotation.value(at: t0)), KF(t0 + 0.25, tilt, .easeOutBack), KF(end, tilt), KF(end + 0.3, 0)])
                    if surprised { set(&a.y, [KF(t0, a.y.value(at: t0)), KF(t0 + 0.2, -8), KF(end, -8), KF(end + 0.3, 0)]) }
                }
                status += 1
            }
            return status > 0 ? end + 0.3 : 0

        case "shrug":
            let arms = project.bones.filter { $0.tags.contains("arm") && $0.tags.contains("upper") }
            let fore = project.bones.filter { $0.tags.contains("arm") && $0.tags.contains("forearm") }
            let end = t0 + req.duration
            for a in arms { let m = mirror(a); setBone(&project, a.id) { an in set(&an.rotation, [KF(t0, an.rotation.value(at: t0)), KF(t0 + 0.25, -35 * k * m, .easeOutBack), KF(end - 0.25, -35 * k * m), KF(end, 0)]) } }
            for f in fore { let m = mirror(f); setBone(&project, f.id) { an in set(&an.rotation, [KF(t0, an.rotation.value(at: t0)), KF(t0 + 0.3, -60 * k * m, .easeOutBack), KF(end - 0.25, -60 * k * m), KF(end, 0)]) } }
            return end


        case "kick":
            guard let thigh = findBone(project, target: req.targetBone.flatMap { project.bone($0)?.name }, tags: ["leg", "thigh"], side: sideText.isEmpty ? "right" : sideText) else { return 0 }
            let end = t0 + req.duration
            let m = mirror(thigh)
            // A drawn character gets one bone per leg, so the whole leg swings
            // from the hip. Requiring a shin here made kick impossible on every
            // character the app draws itself.
            setBone(&project, thigh.id) { a in set(&a.rotation, [KF(t0, a.rotation.value(at: t0)), KF(t0 + 0.2, 10 * k * m, .easeOut), KF(t0 + 0.4, -70 * k * m, .easeOutBack), KF(t0 + 0.7, -70 * k * m), KF(end, 0)]) }
            // A rig that carries a shin bends it as well.
            if let shin = project.children(of: thigh.id).first {
                setBone(&project, shin.id) { a in set(&a.rotation, [KF(t0, a.rotation.value(at: t0)), KF(t0 + 0.2, 60 * k * m, .easeOut), KF(t0 + 0.4, 5 * k * m, .easeOutBack), KF(t0 + 0.7, 5 * k * m), KF(end, 0)]) }
            }
            return end


        case "punch":
            guard let fore = findBone(project, target: req.targetBone.flatMap { project.bone($0)?.name }, tags: ["arm", "forearm"], side: sideText.isEmpty ? "left" : sideText),
                  let upper = fore.parentID.flatMap({ project.bone($0) }) else { return 0 }
            let end = t0 + req.duration
            let m = mirror(fore)
            setBone(&project, upper.id) { a in set(&a.rotation, [KF(t0, a.rotation.value(at: t0)), KF(t0 + 0.15, 20 * k * m, .easeOut), KF(t0 + 0.35, -45 * k * m, .easeOut), KF(t0 + 0.6, -45 * k * m), KF(end, 0)]) }
            setBone(&project, fore.id) { a in set(&a.rotation, [KF(t0, a.rotation.value(at: t0)), KF(t0 + 0.15, 70 * k * m, .easeOut), KF(t0 + 0.35, -20 * k * m, .easeOutBack), KF(t0 + 0.6, -20 * k * m), KF(end, 0)]) }
            return end


        case "sit":
            guard let hips = findBone(project, target: nil, tags: ["root"], side: "") else { return 0 }
            let thighs = project.bones.filter { $0.tags.contains("thigh") }, shins = project.bones.filter { $0.tags.contains("shin") }
            let end = t0 + req.duration
            setBone(&project, hips.id) { a in set(&a.y, [KF(t0, a.y.value(at: t0)), KF(t0 + 0.4, 40 * k, .easeOut), KF(end - 0.2, 40 * k), KF(end, 0)]) }
            for t in thighs { let m = mirror(t); setBone(&project, t.id) { a in set(&a.rotation, [KF(t0, a.rotation.value(at: t0)), KF(t0 + 0.4, -45 * k * m, .easeOut), KF(end - 0.2, -45 * k * m), KF(end, 0)]) } }
            for sh in shins { let m = mirror(sh); setBone(&project, sh.id) { a in set(&a.rotation, [KF(t0, a.rotation.value(at: t0)), KF(t0 + 0.4, 80 * k * m, .easeOut), KF(end - 0.2, 80 * k * m), KF(end, 0)]) } }
            return end


        case "stand":
            guard let hips = findBone(project, target: nil, tags: ["root"], side: "") else { return 0 }
            let end = t0 + req.duration
            setBone(&project, hips.id) { a in set(&a.y, [KF(t0, a.y.value(at: t0)), KF(t0 + 0.35, 0, .easeOutBack), KF(end, 0)]) }
            return end

        case "look_around":
            guard let head = findBone(project, target: req.targetBone.flatMap { project.bone($0)?.name }, tags: ["head"], side: "") else { return 0 }
            let end = t0 + req.duration
            setBone(&project, head.id) { a in set(&a.rotation, [KF(t0, a.rotation.value(at: t0)), KF(t0 + 0.3, 14 * k, .easeInOut), KF(t0 + 0.8, 14 * k), KF(t0 + 1.1, -14 * k, .easeInOut), KF(t0 + 1.6, -14 * k), KF(end, 0)]) }
            if let eyes = findLayer(project, target: nil, tags: ["eyes"]) {
                setLayer(&project, eyes.id) { a in set(&a.x, [KF(t0, a.x.value(at: t0)), KF(t0 + 0.3, 6 * k), KF(t0 + 0.8, 6 * k), KF(t0 + 1.1, -6 * k), KF(t0 + 1.6, -6 * k), KF(end, 0)]) }
            }
            return end

        case "sneeze":
            guard let head = findBone(project, target: req.targetBone.flatMap { project.bone($0)?.name }, tags: ["head"], side: "") else { return 0 }
            let end = t0 + req.duration
            setBone(&project, head.id) { a in
                set(&a.y, [KF(t0, a.y.value(at: t0)), KF(t0 + 0.25, -10 * k, .easeOut), KF(t0 + 0.35, 16 * k, .easeIn), KF(t0 + 0.6, 16 * k), KF(end, 0)])
                set(&a.scaleX, [KF(t0, a.scaleX.value(at: t0)), KF(t0 + 0.35, 1.08 * k, .easeOut), KF(end, 1)])
            }
            if let eyes = findLayer(project, target: nil, tags: ["eyes"]) { setLayer(&project, eyes.id) { a in set(&a.switchIndex, [KF(t0, 0, .linear), KF(t0 + 0.3, 1, .linear), KF(t0 + 0.8, 0, .linear)]) } }
            if let mouth = findLayer(project, target: nil, tags: ["mouth"]) { setLayer(&project, mouth.id) { a in set(&a.switchIndex, [KF(t0, 0, .linear), KF(t0 + 0.35, 3, .linear), KF(t0 + 0.7, 0, .linear)]) } }
            return end

        case "bow":
            guard let spine = findBone(project, target: req.targetBone.flatMap { project.bone($0)?.name }, tags: ["spine"], side: ""),
                  let head = findBone(project, target: nil, tags: ["head"], side: "") else { return 0 }
            let end = t0 + req.duration
            setBone(&project, spine.id) { a in set(&a.rotation, [KF(t0, a.rotation.value(at: t0)), KF(t0 + 0.4, 25 * k, .easeInOut), KF(end - 0.35, 25 * k), KF(end, 0)]) }
            setBone(&project, head.id) { a in set(&a.rotation, [KF(t0, a.rotation.value(at: t0)), KF(t0 + 0.4, 10 * k, .easeInOut), KF(end - 0.35, 10 * k), KF(end, 0)]) }
            return end

        case "camera_push":
            let end = t0 + req.duration
            let out = hint.contains("out") || hint.contains("拉远")
            let z0 = project.camera.zoom.value(at: t0)
            project.camera.zoom.setKey(time: t0, value: out ? 1 : z0, easing: .easeInOut)
            project.camera.zoom.setKey(time: end, value: out ? 0.86 : (1 + 0.18 * k), easing: .easeInOut)
            return end

        case "camera_shake":
            let end = t0 + req.duration
            var rng = SeededRandom(seed: 99)
            var kx: [KF] = [], ky: [KF] = []
            var tt = t0
            project.camera.useTrackCenter = true
            while tt < end + 1e-9 {
                kx.append(KF(tt, project.canvasWidth / 2 + rng.range(-1, 1) * 14 * k, .linear))
                ky.append(KF(tt, project.canvasHeight / 2 + rng.range(-1, 1) * 10 * k, .linear))
                tt += 1.0 / 24.0
            }
            kx.append(KF(end, project.canvasWidth / 2, .easeInOut))
            ky.append(KF(end, project.canvasHeight / 2, .easeInOut))
            set(&project.camera.x, kx)
            set(&project.camera.y, ky)
            return end

        case "camera_follow":
            guard let hips = findBone(project, target: nil, tags: ["root"], side: ""), !hips.anim.x.isEmpty || !hips.anim.y.isEmpty else { return 0 }
            let end = t0 + req.duration
            project.camera.useTrackCenter = true
            var kx: [KF] = [], ky: [KF] = []
            for kk in hips.anim.x.keys { kx.append(KF(kk.time, project.canvasWidth / 2 + kk.value, kk.easing)) }
            for kk in hips.anim.y.keys { ky.append(KF(kk.time, project.canvasHeight / 2 + kk.value * 0.6, kk.easing)) }
            if kx.isEmpty { kx = [KF(t0, project.canvasWidth / 2, .linear), KF(end, project.canvasWidth / 2, .linear)] }
            if ky.isEmpty { ky = [KF(t0, project.canvasHeight / 2, .linear), KF(end, project.canvasHeight / 2, .linear)] }
            set(&project.camera.x, kx)
            set(&project.camera.y, ky)
            return end

        default:
            return 0
        }
    }
}
