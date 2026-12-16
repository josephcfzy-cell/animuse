import Foundation

/// All of these actions run the same native operations as the editor. No
/// submitted script, file, sensor or external resource enters this pipeline.
enum StudioProfessional {
    static let edits = StudioSuite.edits + ["guide_line", "camera3d", "ik_chain", "ik_key", "ik_remove", "ik_retarget", "point_group", "point_perspective", "point_restore", "face_key", "face_demo", "brush_stroke"]
    static let instructions = """
    \(StudioSuite.instructions)
    Additional preview edits (1–8 per request, clearFirst=false, repeatCount=1, start=seconds relative to the edit origin, inside clip; static start=0). Only precise existing names, never guess indexes.
    - guide_line: static new vector line, text unique new layer name, shape straight|angle15|angle45|grid16|grid32|gridAngle45. Required from/to=start x/y, moveX/moveY=end x/y (absolute canvas pixels), color #RRGGBB, value width 1..120.
    - camera3d: shape key, switchTo yaw (±65°)|pitch (±60°)|roll (±720°)|orbitYaw (±70°)|orbitPitch (±55°)|dolly (-80..1.75 metres)|fov (15..125°), value required; ease applies to outgoing segment. shape easing with switchTo and ease changes an exact existing key. First key extends backwards, so supply a start key for animation. shape remove with switchTo removes just that key; static shape on|off keeps keys; reset deletes 3D channels only on explicit request.
    - ik_chain: static, target tip bone, value 2..16 integer links toward root; optional switchTo independent IK handle, else reuse/create. shape clear disconnects; standalone shape bake samples and REPLACES joint rotations across the clip, then disconnects. Both only on explicit request. ik_key: target configured tip, shape position (x,y required world pixels), influence (value 0..1 FK→IK) or both (x,y,value). For position and both, switchTo names an exact contributing handle and is required if mixed. ik_retarget: target tip, switchTo an existing independent IK handle at start or shape new to create a fresh handle. For realtime weighted targets set shape=mix, text="HandA:1,HandB:3" (1–\(IKChain.targetLimit) existing independent handles, positive relative weights .001..1000), value=0 hard cut or .001..60 fade seconds beginning at start, ease linear|easeInOut (smooth), switchTo empty. FK/IK influence and original motion are unchanged. ik_remove: target tip, shape position|influence|target, remove only an exact existing key on explicit request; for position switchTo names a contributing handle if mixed.
    - point_group: target vector layer, from=shape index (0-based required), or -1 for affine across complete shapes around one common pivot (switchTo comma-separated shape indices, empty=all shapes, no rectangle); from=-2 selects individual anchors across shapes, switchTo="0:1,2:4" (shape:command, nonempty, explicit). Welded junctions and closing endpoints follow together. For a single shape switchTo comma-separated unique anchor command indices (empty=all) OR "rect:12,24 40,80" (inclusive anchor marquee in local coordinates; empty hit fails), shape key or base (static unkeyed source only); optional scaleX/Y, rotate degrees, x/y shear, moveX/Y local pixel offset; text="pivot:12,34" for an explicit pivot. point_perspective: same selection including from=-1 or -2 sharing one source rectangle and homography; only curves with both endpoints selected get rational subdivision, text="0,0 32,0 40,24 0,24" four absolute local corners TL TR BR BL, clockwise and convex. May subdivide fully selected curves across all shape keys (0.02 local px); do not reuse stale indices. point_restore: same selection, shape key only, x,y local brush center, size radius, value strength (0..1), requires existing point keys.
    - brush_stroke: 矢量压感落笔. shape=blob|freehand|chisel|chalk|bristle|leaf|star|stamp; text="20,30,0.5 50,60,1" (1..128 world-pixel x,y,pressure triples, pressure 0..1); size width 1..256, color #RRGGBB, value spacing 0.25..4, rotate degrees ±360, from integer seed 0..1000000. target empty creates a local vector layer, else exact existing vector/cel layer. For stamp, hint=64 digits 0..3 (8x8 manual texture); other tips hint empty. No external files. start relative seconds; preview and undo.
    - face_key: 表情关键帧. Single key at start seconds. Exact existing generated eye layer (e.g. 小兔 · 眼神): shape openness value 0.05..1.5 (0.08 closed, 1 normal), lookX or lookY value -12..12 pixels, positive right/down. Generated brow (e.g. 小兔 · 眉毛): shape lift value -18..18 pixels positive up, or tilt value -35..35 degrees clockwise. No other fields. Use inspect_track to verify layer scaleY, x, y or rotation.
    - face_demo: ONLY for explicit synthetic facial calibration, target new clip name, no capture. For actual camera, Lua templates, Moho file exchange ask user to send respectively 打开实时面捕, 打开 Lua 脚本工作台, 打开 Moho 工程交换. Never submit code, paths, recordings or a studio_tool action. Use inspect_stage shape camera3d or ik for local read-only status.
    """
    static let cameraLabels: [String:String] = ["yaw":"偏航", "pitch":"俯仰", "roll":"滚转",
                                                "orbitYaw":"水平环绕", "orbitPitch":"垂直环绕", "dolly":"轴向位移", "fov":"视场角"]

    static func timed(_ a: ActionSpec) -> Bool {
        if StudioSuite.edits.contains(a.preset) { return StudioSuite.timed(a) }
        switch a.preset {
        case "camera3d": return ["key", "remove", "easing"].contains(a.shape)
        case "ik_key", "ik_remove", "ik_retarget", "face_key", "face_demo", "brush_stroke": return true
        case "point_group", "point_perspective", "point_restore": return a.shape == "key"
        default: return false
        }
    }

    /// Never drop a bad token: an empty selection means *every* anchor.
    static func selection(_ list: String) -> [Int]? {
        if list.isEmpty { return [] }
        guard list.utf8.count <= 4096 else { return nil }
        let parts = list.components(separatedBy: CharacterSet(charactersIn: ",，、"))
        guard (1...512).contains(parts.count) else { return nil }
        var result = [Int](), seen = Set<Int>()
        for token in parts {
            let s = token.trimmingCharacters(in: .whitespaces)
            guard let i = Int(s), String(i) == s, (0...65535).contains(i), seen.insert(i).inserted else { return nil }
            result.append(i)
        }
        return result
    }

    private static func coordinates(_ text: String, count:Int) -> [Vec2]? {
        guard text.utf8.count <= 512 else { return nil }
        let pairs = text.split { $0 == " " || $0 == "\t" }
        guard pairs.count == count else { return nil }
        var result = [Vec2]()
        for pair in pairs {
            let xy = pair.split(omittingEmptySubsequences: false) { $0 == "," || $0 == "，" }
            guard xy.count == 2, let x = Double(xy[0]), let y = Double(xy[1]),
                  abs(x) <= 1e6, abs(y) <= 1e6 else { return nil }
            result.append(Vec2(x,y))
        }
        return Set(result).count == count ? result : nil
    }

    private static func marquee(_ text:String) -> [Vec2]? {
        guard text.hasPrefix("rect:"), let pair = coordinates(String(text.dropFirst(5)),count:2),
              abs(pair[0].x-pair[1].x) >= 1e-6, abs(pair[0].y-pair[1].y) >= 1e-6 else { return nil }
        return pair
    }

    private static func crossAnchorSelection(_ text:String) -> [Int]? {
        guard !text.isEmpty,text.utf8.count <= 4096 else { return nil }
        let parts = text.split(separator:",",omittingEmptySubsequences:false)
        guard (1...512).contains(parts.count) else { return nil }
        var ids = [Int](),seen = Set<Int>()
        for part in parts {
            let pair = part.split(separator:":",omittingEmptySubsequences:false)
            guard pair.count == 2,let shape = Int(pair[0]),let command = Int(pair[1]),
                  let id = PointGroupEdit.anchorCode(shape:shape,command:command),seen.insert(id).inserted else { return nil }
            ids.append(id)
        }
        return ids
    }

    private static func operation(_ a: ActionSpec) -> PointGroupEdit.Operation? {
        guard (a.shape == "key" || a.shape == "base"), Int(exactly: a.from) != nil,
              (0...16383).contains(a.from) || (["point_group","point_perspective"].contains(a.preset) && [-1.0,-2.0].contains(a.from)),
              a.to == 0,
              a.from == -2 ? crossAnchorSelection(a.switchTo) != nil :
                (selection(a.switchTo) != nil || (a.from >= 0 && marquee(a.switchTo) != nil)) else { return nil }
        // Do not let a provider smuggle ignored options, raw payloads, or
        // animation parameters which this native operation cannot honour.
        var exact = ActionSpec()
        exact.preset = a.preset; exact.shape = a.shape; exact.target = a.target; exact.start = a.start
        exact.from = a.from; exact.switchTo = a.switchTo; exact.text = a.text; exact.x = a.x; exact.y = a.y
        exact.size = a.size; exact.value = a.value; exact.scaleX = a.scaleX; exact.scaleY = a.scaleY
        exact.moveX = a.moveX; exact.moveY = a.moveY; exact.rotate = a.rotate
        guard a == exact else { return nil }
        if a.preset == "point_group" {
            let pivot: Vec2?
            if a.text.isEmpty { pivot = nil }
            else if a.text.hasPrefix("pivot:"), let p = coordinates(String(a.text.dropFirst(6)),count:1)?.first { pivot = p }
            else { return nil }
            guard a.size == 0, a.value == 0,
                  (0.01...20).contains(abs(a.scaleX)), (0.01...20).contains(abs(a.scaleY)),
                  abs(a.x) <= 10, abs(a.y) <= 10, abs(1 - a.x * a.y) >= 1e-6,
                  abs(a.rotate) <= 3600, abs(a.moveX) <= 1e6, abs(a.moveY) <= 1e6,
                  a.scaleX != 1 || a.scaleY != 1 || a.rotate != 0 || a.x != 0 || a.y != 0 || a.moveX != 0 || a.moveY != 0
            else { return nil }
            return .affine(scale: Vec2(a.scaleX,a.scaleY), rotation: a.rotate, shear: Vec2(a.x,a.y), offset: Vec2(a.moveX,a.moveY), pivot:pivot)
        }
        guard a.scaleX == 1, a.scaleY == 1, a.rotate == 0, a.moveX == 0, a.moveY == 0 else { return nil }
        if a.preset == "point_perspective", a.x == 0, a.y == 0, a.size == 0, a.value == 0, let q = coordinates(a.text,count:4) {
            return .perspective(corners: q)
        }
        if a.preset == "point_restore", a.shape == "key", a.text.isEmpty, abs(a.x) <= 1e6, abs(a.y) <= 1e6,
           (0.1...100000).contains(a.size), a.value > 0 && a.value <= 1 {
            return .restore(center: Vec2(a.x,a.y), radius: a.size, strength: a.value)
        }
        return nil
    }

    private static func cameraEdit(_ a: ActionSpec) -> Camera3DEdit? {
        guard a.target.isEmpty || a.target == "camera" else { return nil }
        if ["key", "remove", "easing"].contains(a.shape) {
            guard let c = Camera3DEdit.Channel(rawValue: a.switchTo) else { return nil }
            guard let ease = Easing(rawValue: a.ease), ease != .bezier else { return nil }
            if a.shape == "key" { return c.range.contains(a.value) ? .key(c,a.value) : nil }
            if a.shape == "easing" { return a.value == 0 ? .easing(c,ease) : nil }
            return a.value == 0 ? .remove(c) : nil
        }
        guard a.value == 0, a.switchTo.isEmpty else { return nil }
        switch a.shape {
        case "on": return .enable(true)
        case "off": return .enable(false)
        case "reset": return .reset
        default: return nil
        }
    }

    /// User-supplied names and positive relative weights are data only.
    static func liveTargets(_ text:String) -> [(String,Double)]? {
        guard (3...1536).contains(text.utf8.count) else { return nil }
        let values = text.split(separator:",",omittingEmptySubsequences:false)
        guard (1...IKChain.targetLimit).contains(values.count) else { return nil }
        var inputs = [(String,Double)](), used = Set<String>()
        for value in values {
            let parts = value.split(separator:":",omittingEmptySubsequences:false)
            guard parts.count == 2 else { return nil }
            let name = String(parts[0]).trimmingCharacters(in:.whitespaces)
            guard (1...160).contains(name.utf8.count), name.rangeOfCharacter(
                from:.controlCharacters.union(CharacterSet(charactersIn:"/\\;；，："))
            ) == nil, used.insert(TargetResolver.normalize(name)).inserted,
                parts[1].count <= 12, parts[1].utf8.allSatisfy({ (48...57).contains($0) || $0 == 46 }),
                let weight = Double(parts[1]), IKChain.Target.range.contains(weight)
            else { return nil }
            inputs.append((name,weight))
        }
        return inputs
    }

    static func liveChainRequest(_ a:ActionSpec) -> Bool {
        (a.preset == "ik_retarget" && a.shape == "mix") ||
        (["ik_key","ik_remove"].contains(a.preset) && !a.switchTo.isEmpty)
    }

    private static func brushSamples(_ text:String) -> (points:[Vec2],pressure:[Double])? {
        guard text.utf8.count <= 1600 else { return nil }
        let parts = text.split(whereSeparator: { $0.isWhitespace })
        guard (1...128).contains(parts.count) else { return nil }
        var points = [Vec2](), pressure = [Double]()
        for part in parts {
            let fields = part.split(separator:",",omittingEmptySubsequences:false)
            guard fields.count == 3, let x = Double(fields[0]), let y = Double(fields[1]),
                  let p = Double(fields[2]),VectorPointAnimation.valid(Vec2(x,y)),(0...1).contains(p) else { return nil }
            points.append(Vec2(x,y)); pressure.append(p)
        }
        return (points,pressure)
    }

    private static func brushValid(_ a:ActionSpec) -> Bool {
        guard let tip = VectorBrush.Tip(rawValue:a.shape),tip != .eraser,
              (0...600).contains(a.start),(1...256).contains(a.size),
              (0.25...4).contains(a.value),(-360...360).contains(a.rotate),
              let seed = Int(exactly:a.from),(0...1_000_000).contains(seed),
              VectorBrush.colorIsValid(a.color),brushSamples(a.text) != nil,
              a.target.utf8.count <= 256,
              a.target == a.target.trimmingCharacters(in:.whitespacesAndNewlines),
              a.target.rangeOfCharacter(from:.controlCharacters.union(CharacterSet(charactersIn:"/\\;；"))) == nil,
              tip == .stamp ? VectorBrush.validTexture(a.hint) : a.hint.isEmpty else { return false }
        var only = ActionSpec()
        only.preset = a.preset; only.shape = a.shape; only.start = a.start
        only.target = a.target; only.text = a.text; only.size = a.size; only.color = a.color
        only.value = a.value; only.rotate = a.rotate; only.from = a.from; only.hint = a.hint
        return only == a
    }

    static func valid(_ a: ActionSpec) -> Bool {
        if StudioSuite.edits.contains(a.preset) { return StudioSuite.valid(a) }
        if a.preset == "brush_stroke" { return brushValid(a) }
        if a.preset == "guide_line" {
            return a.start == 0 && a.repeatCount == 1 && a.svg.isEmpty && a.target.isEmpty && a.hint.isEmpty && a.switchTo.isEmpty &&
                !a.text.isEmpty && a.text.count <= 64 && a.text.utf8.count <= 256 && a.text == a.text.trimmingCharacters(in: .whitespacesAndNewlines) &&
                a.text.rangeOfCharacter(from: CharacterSet.controlCharacters.union(CharacterSet(charactersIn: "/\\;；"))) == nil &&
                DrawingGuide(rawValue: a.shape) != nil && a.shape != "freehand" && a.color.utf8.count == 7 && a.color.first == "#" && a.color.dropFirst().allSatisfy(\.isHexDigit) &&
                abs(a.from) <= 1e6 && abs(a.to) <= 1e6 && abs(a.moveX) <= 1e6 && abs(a.moveY) <= 1e6 &&
                (1...120).contains(a.value) && a.color2.isEmpty && a.x == 0 && a.y == 0
        }
        guard (timed(a) ? (0...600).contains(a.start) : a.start == 0), a.repeatCount == 1,
              a.svg.isEmpty, a.hint.isEmpty, a.side.isEmpty, a.color.isEmpty, a.color2.isEmpty,
              a.target.utf8.count <= 512, a.switchTo.utf8.count <= 4096,
              a.target == a.target.trimmingCharacters(in: .whitespacesAndNewlines),
              !a.target.isEmpty || a.preset == "camera3d" else { return false }
        let forbidden = CharacterSet.controlCharacters.union(CharacterSet(charactersIn: "/\\;；"))
        guard a.target.rangeOfCharacter(from: forbidden) == nil, a.switchTo.rangeOfCharacter(from: forbidden) == nil else { return false }
        if ["point_group","point_perspective","point_restore"].contains(a.preset) { return operation(a) != nil }
        let realtime = a.preset == "ik_retarget" && a.shape == "mix"
        guard a.text.isEmpty || realtime else { return false }
        guard a.switchTo.utf8.count <= 512, a.from == 0, a.to == 0, a.size == 0,
              a.scaleX == 1, a.scaleY == 1, a.moveX == 0, a.moveY == 0, a.rotate == 0,
              a.preset == "ik_key" || (a.x == 0 && a.y == 0) else { return false }
        switch a.preset {
        case "face_key":
            guard a.switchTo.isEmpty else { return false }
            switch a.shape {
            case "openness": return (0.05...1.5).contains(a.value)
            case "lookX","lookY": return (-12...12).contains(a.value)
            case "lift": return (-18...18).contains(a.value)
            case "tilt": return (-35...35).contains(a.value)
            default: return false
            }
        case "camera3d": return cameraEdit(a) != nil
        case "ik_chain":
            if a.shape == "clear" || a.shape == "bake" { return a.value == 0 && a.switchTo.isEmpty }
            return a.shape.isEmpty && Int(exactly: a.value) != nil && (2...16).contains(a.value)
        case "ik_key":
            return (a.switchTo.isEmpty || a.shape != "influence") && ["position","influence","both"].contains(a.shape)
                && abs(a.x) <= 1e6 && abs(a.y) <= 1e6 && (0...1).contains(a.value)
                && (a.shape != "influence" || (a.x == 0 && a.y == 0)) && (a.shape != "position" || a.value == 0)
        case "ik_remove": return a.value == 0 && (a.switchTo.isEmpty || a.shape == "position") && IKChainKey(rawValue: a.shape) != nil
        case "ik_retarget":
            if realtime {
                var only = ActionSpec()
                only.preset = a.preset; only.target = a.target; only.start = a.start
                only.shape = a.shape; only.text = a.text; only.value = a.value; only.ease = a.ease
                return a == only && (a.value == 0 || (0.001...60).contains(a.value))
                    && ["linear","easeInOut"].contains(a.ease) && liveTargets(a.text) != nil
            }
            return a.value == 0 && (a.shape == "new" ? a.switchTo.isEmpty : (a.shape.isEmpty && !a.switchTo.isEmpty))
        case "face_demo": return a.shape.isEmpty && a.switchTo.isEmpty && a.value == 0 && a.target.count <= 48
        default: return false
        }
    }

    /// Shared with the Agent's authored-track verification.
    static func faceKeyChannel(_ shape: String) -> LayerProperty? {
        switch shape {
        case "openness": return .scaleY
        case "lookX": return .x
        case "lookY", "lift": return .y
        case "tilt": return .rotation
        default: return nil
        }
    }

    static func faceKeyValue(_ action: ActionSpec) -> Double {
        action.shape == "lift" ? -action.value : action.value
    }

    static func apply(_ a: ActionSpec, at t: Double, in p: inout Project) -> (end: Double, status: String) {
        if StudioSuite.edits.contains(a.preset) { return StudioSuite.apply(a, at:t, in:&p) }
        guard valid(a), t.isFinite, t >= 0, t <= p.duration else { return (t,"bad studio range") }
        var staged = p
        var status = "ok", end = t
        do {
            switch a.preset {
            case "brush_stroke":
                guard let tip = VectorBrush.Tip(rawValue:a.shape),let samples = brushSamples(a.text),
                      let seed = Int(exactly:a.from) else { return (t,"bad brush parameters") }
                let target:UUID?
                if a.target.isEmpty { target = nil }
                else {
                    guard let layer = StudioActions.exactLayer(a.target,in:staged) else { return (t,"no unique brush target") }
                    target = layer.id
                }
                let id = try VectorBrush.apply(layerID:target,tip:tip,points:samples.points,pressure:samples.pressure,
                    width:a.size,color:a.color,spacing:a.value,angle:a.rotate,seed:seed,
                    texture:tip == .stamp ? a.hint : nil,time:t,in:&staged)
                try ProjectFile.validate(staged)
                guard let result = staged.layer(id) else { return (t,"bad brush result") }
                status = "ok \(result.art?.shapes.count ?? 0) shapes"
            case "guide_line":
                guard let guide = DrawingGuide(rawValue: a.shape) else { return (t,"bad guide line") }
                _ = try DrawingGuide.addLine(from: Vec2(a.from,a.to), to: Vec2(a.moveX,a.moveY), guide: guide,
                                             name: a.text, color: a.color, width: a.value, in: &staged)
            case "camera3d":
                guard let edit = cameraEdit(a) else { return (t, "bad camera3d") }
                try edit.apply(to: &staged, at: t)
                if case .key(let channel, _) = edit, let ease = Easing(rawValue: a.ease) {
                    try Camera3DEdit.easing(channel, ease).apply(to: &staged, at: t)
                }
            case "ik_chain", "ik_key", "ik_remove", "ik_retarget":
                let named = liveChainRequest(a)
                let resolver = named ? StudioActions.exactBone : StudioActions.bone
                guard let tip = resolver(a.target,p) else { return (t,"no unique bone") }
                let handle = resolver(a.switchTo,p)
                guard a.switchTo.isEmpty || handle != nil else { return (t,"no unique bone") }
                if a.preset == "ik_remove", let kind = IKChainKey(rawValue: a.shape) {
                    try IK.removeChainKey(tipID: tip.id, at: t, kind: kind, handleID:handle?.id, in: &staged)
                } else if a.preset == "ik_chain" && a.shape == "bake" {
                    status = String(try IK.bakeChain(tipID: tip.id, in: &staged))
                } else if a.preset == "ik_chain" && a.shape == "clear" {
                    try IK.clearChain(tipID: tip.id, in: &staged)
                } else if a.preset == "ik_retarget" && a.shape == "new" {
                    let id = try IK.addChainHandle(tipID: tip.id, at: t, in: &staged)
                    status = "手柄 " + StudioDiscovery.label(staged.bone(id)?.name ?? "IK")
                } else if a.preset == "ik_chain", let count = Int(exactly: a.value) {
                    let id = try IK.configureChain(tipID: tip.id, count: count, targetID: handle?.id, at: t, in: &staged)
                    status = "手柄 " + StudioDiscovery.label(staged.bone(id)?.name ?? "IK")
                } else if a.preset == "ik_retarget", a.shape == "mix", let weights = liveTargets(a.text) {
                    let targets = try weights.map { entry -> IKChain.Target in
                        guard let b = StudioActions.exactBone(entry.0,in:p) else { throw IKChainError.target }
                        return .init(id:b.id,weight:entry.1)
                    }
                    let fade:IKChain.Fade? = a.value > 0 ? .init(duration:a.value,curve:a.ease == "linear" ? .linear : .smooth) : nil
                    try IK.retargetChain(tipID:tip.id,at:t,targets:targets,fade:fade,in:&staged)
                } else if a.preset == "ik_retarget", let id = handle?.id {
                    try IK.retargetChain(tipID: tip.id, at: t, targetID: id, in: &staged)
                } else {
                    try PoseKeys.prepareChain(tip.id,position:a.shape != "influence",at:t,handleID:handle?.id,in:&staged)
                    try IK.keyChain(tipID: tip.id, at: t, position: a.shape == "influence" ? nil : Vec2(a.x,a.y),
                                    influence: a.shape == "position" ? nil : a.value, handleID:handle?.id, in: &staged)
                }
                try staged.validateIKChains()
            case "point_group", "point_perspective", "point_restore":
                guard let layer = StudioActions.exactLayer(a.target, in: p) else { return (t,"no unique layer") }
                guard let op = operation(a), let shape = Int(exactly:a.from) else { return (t,"bad point group") }
                let anchors:[Int]
                if shape == -2 {
                    guard let ids = crossAnchorSelection(a.switchTo) else { return (t,"bad cross-shape anchor selection") }
                    anchors = ids
                } else if let pair = marquee(a.switchTo), let art = layer.vectorArt(at:t,samplingPaint:false) {
                    anchors = try PointGroupEdit.marquee(art,shape:shape,from:pair[0],to:pair[1])
                } else if let ids = selection(a.switchTo) { anchors = ids }
                else { return (t,"bad point group") }
                let count = try PointGroupEdit.apply(layerID: layer.id, shape: shape, anchors: anchors, operation: op,
                                                      time: t, keyed: a.shape == "key", in: &staged)
                guard count > 0 else { return (t,"bad unchanged edit") }
                status = "\(count)"
                if staged.layer(layer.id)?.art?.pointTopology != layer.art?.pointTopology {
                    status += "（曲线已细分，历史形状帧同步分割，请重查编号）"
                }
            case "face_key":
                let brow = a.shape == "lift" || a.shape == "tilt"
                guard let l = StudioActions.exactLayer(a.target,in:staged),
                      !staged.linkedSceneList.contains(where:{ $0.layers.values.contains(l.id) }),
                      l.kind == .vector, l.tags.contains(brow ? "film-brow" : "film-eyes"),
                      let index = staged.layers.firstIndex(where:{ $0.id == l.id }) else { return (t,"bad face target") }
                guard let channel = faceKeyChannel(a.shape) else { return (t,"bad face channel") }
                var track = l.anim[channel]
                guard !track.isMuted, track.modifier == nil, !track.isDiscrete else { return (t,"bad face channel") }
                let ease = track.keys.first(where:{ abs($0.time-t) < 1e-8 })?.easing ?? .easeInOut
                track.setKey(time:t,value:faceKeyValue(a),easing:ease)
                staged.layers[index].anim[channel] = track
            case "face_demo":
                let n = try FacePerformance.demo(in: &staged, start: t, name: a.target)
                guard n > 0 else { return (t, "bad face demo") }
                guard let instance = staged.actionInstanceList.first(where: { $0.name == a.target }) else { return (t,"bad face demo") }
                end = instance.end
            default: return (t,"bad studio arguments")
            }
        } catch {
            switch a.preset {
            case "guide_line": return (t,"bad guide line")
            case "camera3d": return (t,"bad camera3d")
            case "brush_stroke": return (t,"bad brush stroke")
            case "face_demo": return (t,"bad face demo")
            case "ik_chain","ik_key","ik_remove","ik_retarget": return (t,"bad ik chain")
            default: return (t,"bad point group")
            }
        }
        guard staged != p else { return (t,"bad unchanged edit") }
        p = staged
        return (end,status)
    }

    static func detail(_ a: ActionSpec, fallback: String) -> String {
        if StudioSuite.edits.contains(a.preset) { return StudioSuite.detail(a, fallback:fallback) }
        switch a.preset {
        case "brush_stroke":
            return "\(a.shape) · \(brushSamples(a.text)?.points.count ?? 0) 个压感点 · \(a.size) px · \(a.color) · \(fallback)"
        case "guide_line":
            return "\(a.text) · \(a.shape) · (\(a.from), \(a.to)) → (\(a.moveX), \(a.moveY)) · \(a.color) · \(a.value) px"
        case "camera3d":
            let channel = cameraLabels[a.switchTo] ?? ""
            switch a.shape {
            case "key": return "\(channel) \(a.value)\(a.switchTo == "dolly" ? " m" : "°") · \(a.ease) · 写入并启用 3D 镜头"
            case "easing": return "\(channel)关键帧缓动 · \(a.ease)"
            case "remove": return "删除此时刻的\(channel)关键帧"
            case "reset": return "重置 3D 镜头并删除全部七个通道的关键帧"
            default: return a.shape == "on" ? "启用三维镜头" : "关闭三维镜头，保留关键帧"
            }
        case "ik_chain":
            if a.shape == "bake" { return "全片烘焙：每节 \(fallback) 个采样，替换旋转键并解绑定，保留手柄" }
            return a.shape == "clear" ? "解除长链与全部切换，保留独立手柄" : "从末骨向上 \(Int(exactly: a.value) ?? 0) 节 · \(fallback)"
        case "ik_key":
            let who = a.switchTo.isEmpty ? "" : "手柄 \(a.switchTo) · "
            let pos = who + "世界坐标 (\(a.x), \(a.y)) px", mix = "IK 权重 \(a.value)"
            return a.shape == "both" ? pos + " · " + mix : a.shape == "position" ? pos : mix
        case "ik_remove":
            let kind = ["position":"手柄位置", "influence":"权重", "target":"手柄切换"][a.shape] ?? "IK"
            return "删除" + kind + "关键帧" + (a.switchTo.isEmpty ? "" : " · " + a.switchTo)
        case "ik_retarget":
            if a.shape == "mix" {
                let fade = a.value == 0 ? "硬切" : "\(a.value)s " + (a.ease == "linear" ? "线性过渡" : "平滑过渡")
                let rows = liveTargets(a.text) ?? []
                let sum = rows.reduce(0.0) { $0+$1.1 }
                let mix = rows.map { $0.0 + String(format:" %.2f%%",100*$0.1/sum) }.joined(separator:"、")
                return fade + " · 实时牵引 " + mix + " · 保留原手柄运动和 FK/IK 强度"
            }
            return a.shape == "new" ? "创建并切到新\(fallback)" : "切到手柄 \(a.switchTo)"
        case "face_key": return "\(a.target) · \(a.shape) = \(a.value) · \(fallback)"
        case "face_demo": return "合成校准片段 · 2 秒 · 新建动作源与引用，不采集人脸"
        default:
            let whereTo = a.shape == "key" ? "形状关键帧" : "基准稿"
            let sel = a.switchTo.isEmpty ? "全部锚点" : (a.switchTo.hasPrefix("rect:") ? "局部框选 " + String(a.switchTo.dropFirst(5)) : "锚点 \(a.switchTo)")
            let base = "形状 \(Int(exactly: a.from) ?? 0) · \(whereTo) · \(sel) · 改变 \(fallback) 点\n"
            if a.preset == "point_restore" { return base + "还原中心 (\(a.x), \(a.y)) · 半径 \(a.size) · 强度 \(a.value)" }
            if a.preset == "point_perspective" { return base + "四角（左上顺时针）：\(a.text) · 完整曲段误差 ≤0.02 局部像素" }
            return base + (a.text.hasPrefix("pivot:") ? "支点 " + String(a.text.dropFirst(6)) + " · " : "") + "位移 (\(a.moveX), \(a.moveY)) · 缩放 (\(a.scaleX), \(a.scaleY)) · 旋转 \(a.rotate)° · 错切 (\(a.x), \(a.y))"
        }
    }
}
