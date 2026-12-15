import Foundation

/// Preview-only bridge to the document engines. The same contract is used by
/// offline phrases and every model adapter. No path, device or script argument.
enum StudioSuite {
    static let edits = StudioRegistry.operations.map(\.rawValue) + ["ink_stop", "ink_key", "ink_brush", "ink_edge", "ink_delete", "ink_clear",
                        "bone_parent", "ik_lock", "layer_transform_group", "layer_visible_group",
                        "mesh_create", "mesh_adjust", "cast_demo", "vector_bucket", "vector_trim", "shape_stack", "local_pin", "cage_topology"]
    static let instructions = """
    Exact native edits, previewed before commit. Use target=exact document name (or explicit #ordinal), switchTo=other exact names; no aliases. All static unless marked timed; never assume a missing shape/anchor is zero. Unused fields stay at their defaults.
    \(StudioRegistry.instructions)
    - ink_stop: target vector layer, from=shape index and to=anchor command index, both 0-based, value width 0..512, color #RRGGBB or #RRGGBBAA. shape base (static) or key (timed). ink_key: timed reveal, from=shape, x,y visible fractions (0<=x<=y<=1), scaleX width 0..8. Two keys animate. Optional shape serial (连续正写, default)|reverse (连续反写)|parallel (分笔正写)|parallelReverse (分笔反写)|alternate (分笔交替); last 3 require value=stagger 0..0.95 (0 sync). Mode & stagger hold per key. Exact commands only, e.g. 第1秒描边进度 星 0 0到1 线宽 1 分笔交替 错峰 0.4.
    - ink_brush: from=shape, size jitter 0..64 px, x width noise, y color noise both 0..1, to=integer seed 0..1000000, value fps 0..60 (0 freezes); give all six numbers. For timed intensity only set shape key, from,size,x,y,start only; e.g. 第1秒笔刷噪声键 星 0 抖动 3 粗细 0.4 色差 0.2. Do not modify base seed/fps. For clock only: shape clock, from, to integer 0 movement, 1..240 project frames, -1 base rate, e.g. 笔刷噪声节拍 星 0 随动 or 每4帧 or 按秒. ink_edge: from=shape, to=segment command, hint hide|show. Only on explicit deletion: ink_delete: from=shape, shape base or key (timed) and to=anchor, or shape reveal|brush (timed) without to, e.g. 第1秒删除笔刷噪声键 星 0. ink_clear: from=shape, remove entire ink profile.
    - shape_stack: target vector layer, switchTo comma-separated distinct zero-based shape indices OR a comma list of distinct shapeIndex:anchorCommandIndex pairs covering every logical anchor of each chosen shape (closing seam repeats first; no handles). Never mix forms or infer partial paths. shape forward|backward (one step)|front|back|neighbors (stable grouping at rear selected slot). Include entire liquid clusters, never partial. Static changes source indices. hint key with start seconds creates a held painter-order key without changing source indices. shape removeKey with start and no selection only deletes that exact depth key.
    - vector_bucket: target vector layer, x,y explicitly given target-local seed, color #RRGGBB, value gap 0..16 px. shape omitted = local trace, vector = snapshot exact curves, linked = live fill on one side of a directed straight divider (including consecutive collinear segments) crossing a stroked unfilled convex curve or simple straight-sided concave contour exactly twice (联动填色 线稿 40,70 #FBAA32), bake = explicitly freeze the selected linked fill on unanimated art (固定填色 线稿 40,70, omit color). linked and bake require value=0. Never substitute static trace for linked. visible = trace all visible vector outlines, canvas = trace the current rendered frame on device, recolor = top solid fill only, swatch = all matching solids IN THIS LAYER; recolor/swatch require value 0. Always match requested scope, seed and color; only use canvas when explicitly asked.
    - vector_trim: target vector line layer, shape tail (remove a dangling end), cut (remove span between two junctions), weld (join an open end or split a crossing). Only at explicit local x,y and value tolerance 0.5..16 px. Static, changes topology. Never guess or retry a different position.
    - cage_topology: create a new custom triangle cage on exact vector/static PNG layer with no existing cage. shape=create, text="0.5,0.5 | 0,2,4 2,3,4 3,1,4 1,0,4" (normalized interior u,v pairs strictly inside (0,1); then oriented triangle indices; 0 top-left,1 top-right,2 bottom-left,3 bottom-right, added points from 4). Complete rectangular disc, no holes, no external files. Static. Existing cage must not be replaced. Inspect before editing. 
    - local_pin: target exact vector/static bitmap layer, shape create|move|radius|center. switchTo new unique pin name for create, exact existing pin name/UUID otherwise. create uses x,y rest-space design pixels and value radius 8..2048, hint overlay optional to preserve ordinary skin (recommended). move uses x,y absolute world position at relative start seconds. radius uses value only. center uses x,y rest-space design pixels and value radius; keeps original displacement keys, shifts absolute pin trajectory. All except move static. No deletion. Inspect target and pin before editing.
    - bone_parent: timed, target bone, shape switch with switchTo=new parent bone, world to detach or remove to delete an exact switch. shape batch for atomic simultaneous switches: target=first child UUID, switchTo=comma-separated childUUID=parentUUID or childUUID=world pairs (2..16 distinct children; first child must equal target). All use the same time, final graph must be acyclic, no internal IK chain split. ik_lock: target bone, shape lock|unlock rotation in IK (not FK).
    - layer_transform_group: timed, target primary pivot layer, switchTo comma-separated 1..63 OTHER distinct layers. moveX,moveY world px, rotate ±360 degrees, scaleX uniform 0.05..20. Do not repeat primary. For an explicitly requested marquee instead: shape crossing (相交框选图层) or inside (全含框选图层), required x,y and from,to as opposite design-stage corners in px, target must be hit, omit switchTo. Use only the user’s rectangle and transformation; no guessed coordinates. layer_visible_group: same selection, static hint show|hide.
    - mesh_create: target NEW layer name, shape cube|prism|quad|extrude|lathe|inflate (quad for texture: prefer yaw,pitch 0 and white tint; last three require switchTo closed vector layer; inflate needs a star-shaped outline). Give from=depth 0.01..3, to=integer frames 1..48 from clip start, value Y spin ±1440 degrees (if nonzero require 2+ frames), x=yaw,y=pitch,rotate=roll each ±360, size=distance 1.5..10,color #RRGGBB. Example: {"preset":"mesh_create","target":"盒","shape":"cube","from":1,"to":12,"value":90,"x":30,"y":-20,"rotate":0,"size":3,"color":"#42BEEB"}.
    - mesh_adjust: target existing projection, shape yaw|pitch|roll|spin|frames|distance|light|depth (depth not for OBJ), value in ranges above (light ±180). Regenerates projections, never opens a model file. Also shape projectcamera ONLY for explicit 三维投影 NAME 工程镜头 VALUE: value 0.01..0.48 is world radius/track width, or 0 restores independent lens. Enable camera3d and set keys and mesh frames first, then resample the track (frame 0 through frames-1; repeat after camera edits for the ordinary canvas). Stereo output reprojects linked full geometry for each eye. Shape projectdof ONLY for explicit 三维投影 NAME 网格景深 开启|关闭. 1 integrates finite iris and mesh depth, 0 restores whole-sheet blur. Requires projectcamera and depth_lens. Set rack_focus/camera keys first, then resample.
    - cast_demo: timed synthetic rehearsal ONLY on explicit request, target NEW take prefix (1..40), switchTo comma-separated 2..4 distinct named head bones. No device input. Never synthesize a recording or guess actors.
    For read-only inspections use inspect_stage alone: shape source_audit|workflow|sampling|mouth_tracks|gait_pose|outlines|layer_effects|isolation|iris|references|metadata|segments|moho|canvas|rig_directions|animated_layers|layer_order, or point_rig (target exact vector layer, from zero-based shape, to first command), moho_overlay (target optional exact layer), master (target optional zero-based first cut as decimal string), master_frame (target required zero-based master frame as decimal string). No external reads/refresh. For advanced filtering ask user to run 筛选制作层 locally.
    Inspect with inspect_stage shape vectors|parenting|meshes|cast. To request device or file access, ask the user to send 打开多人表演, 打开 OBJ 导入, or 导出 TIFF 序列 0 到 23 帧 separately. Do not propose a studio_tool action or output paths.
    """

    private static func selectedAnchors(_ text: String) -> [PointRef]? {
        guard text.utf8.count <= 4096 else { return nil }
        let list = text.components(separatedBy: CharacterSet(charactersIn:",，、"))
        guard (1...512).contains(list.count) else { return nil }
        var refs: [PointRef] = [], seen = Set<PointRef>()
        for item in list {
            let pair = item.trimmingCharacters(in:.whitespaces).split(separator:":",omittingEmptySubsequences:false)
            guard pair.count == 2, let i = Int(pair[0]), let k = Int(pair[1]),
                  String(i) == pair[0], String(k) == pair[1],
                  (0...2047).contains(i), (0...65535).contains(k) else { return nil }
            let ref = PointRef(shape:i, command:k, role:.anchor)
            guard seen.insert(ref).inserted else { return nil }
            refs.append(ref)
        }
        return refs
    }

    static func timed(_ a: ActionSpec) -> Bool {
        if let op = StudioRegistry.byID[a.preset] { return op.timed(a.shape) }
        switch a.preset {
        case "local_pin": return a.shape == "move"
        case "shape_stack": return a.hint == "key" || a.shape == "removeKey"
        case "ink_key", "bone_parent", "layer_transform_group", "cast_demo": return true
        case "ink_stop", "ink_brush", "ink_delete": return ["key","reveal","brush"].contains(a.shape)
        default: return false
        }
    }

    static func requiredNumbers(_ kind: String, mode: String) -> [ActionSpec.CodingKeys] {
        if kind == StudioDirector.shutter.rawValue && mode == "layer" { return [.value] }
        if let op = StudioRegistry.byID[kind] { return op.requiredNumbers }
        switch kind {
        case "layer_transform_group" where LayerMarquee.Rule(rawValue:mode) != nil: return [.x,.y,.from,.to]
        case "ink_stop": return [.from, .to, .value]
        case "ink_key":
            return InkFlow(rawValue:mode)?.perPath == true ? [.from, .x, .y, .scaleX, .value] : [.from, .x, .y, .scaleX]
        case "ink_brush" where mode == "clock": return [.from,.to]
        case "ink_brush": return mode == "key" ? [.from,.size,.x,.y] : [.from, .size, .x, .y, .to, .value]
        case "ink_edge": return [.from, .to]
        case "ink_delete": return ["reveal","brush"].contains(mode) ? [.from] : [.from, .to]
        case "ink_clear": return [.from]
        case "mesh_create": return [.from, .to, .x, .y, .rotate, .size, .value]
        case "mesh_adjust": return [.value]
        case "cage_topology": return []
        case "local_pin":
            return mode == "move" ? [.x,.y] : mode == "radius" ? [.value] : [.x,.y,.value]
        case "vector_bucket", "vector_trim": return [.x, .y, .value]
        default: return []
        }
    }

    private static let delimiters = CharacterSet(charactersIn: ",，、")
    static func validName(_ raw: String) -> Bool {
        !raw.isEmpty && raw.utf8.count <= 512 && raw == raw.trimmingCharacters(in: .whitespacesAndNewlines)
        && raw.rangeOfCharacter(from: CharacterSet.controlCharacters.union(CharacterSet(charactersIn: "/\\;；"))) == nil
    }
    static func names(_ raw: String) -> [String] {
        raw.components(separatedBy: delimiters).map { $0.trimmingCharacters(in: .whitespaces) }
    }
    static func color(_ s: String, alpha: Bool = false) -> Bool {
        (s.utf8.count == 7 || (alpha && s.utf8.count == 9)) && s.first == "#" &&
            s.dropFirst().allSatisfy { $0.isASCII && $0.isHexDigit }
    }
    static func integer(_ x: Double, _ range: ClosedRange<Int>) -> Bool {
        guard let n = Int(exactly: x) else { return false }
        return range.contains(n)
    }

    /// Canonical projection: reject any unrelated non-default fields, including
    /// conflicting transforms and attempts to sneak a payload into an edit.
    static func parentBatch(_ text:String) -> [IK.ParentChange]? {
        let items = text.split(separator:",",omittingEmptySubsequences:false)
        guard (2...16).contains(items.count) else { return nil }
        var changes = [IK.ParentChange](), seen = Set<UUID>()
        for item in items {
            let pair = item.split(separator:"=",omittingEmptySubsequences:false)
            guard pair.count == 2,let child = UUID(uuidString:String(pair[0])),
                  seen.insert(child).inserted else { return nil }
            let parent = UUID(uuidString:String(pair[1]))
            guard pair[1] == "world" || (parent != nil && parent != child) else { return nil }
            changes.append(.init(boneID:child,parentID:parent))
        }
        return changes
    }

    static func valid(_ a: ActionSpec) -> Bool {
        if let op = StudioRegistry.byID[a.preset] { return op.valid(a) }
        guard validName(a.target), a.switchTo.utf8.count <= 4096,
              timed(a) ? (0...600).contains(a.start) : a.start == 0 else { return false }
        var c = ActionSpec()
        c.preset = a.preset; c.target = a.target; c.start = a.start
        if a.preset.hasPrefix("ink_") {
            guard integer(a.from, 0...16383) else { return false }
            c.from = a.from
        }
        switch a.preset {
        case "ink_stop":
            guard ["base","key"].contains(a.shape), integer(a.to, 0...2047),
                  (0...512).contains(a.value), color(a.color, alpha:true) else { return false }
            c.to = a.to; c.value = a.value; c.color = a.color; c.shape = a.shape
        case "ink_key":
            guard (0...1).contains(a.x), (0...1).contains(a.y), a.x <= a.y,
                  (0...8).contains(a.scaleX) else { return false }
            guard a.shape.isEmpty || InkFlow(rawValue:a.shape) != nil, (0...0.95).contains(a.value),
                  a.value == 0 || InkFlow(rawValue:a.shape)?.perPath == true else { return false }
            c.x = a.x; c.y = a.y; c.scaleX = a.scaleX; c.shape = a.shape; c.value = a.value
        case "ink_brush" where a.shape == "clock":
            guard integer(a.to,-1...240) else { return false }
            c.shape = a.shape; c.to = a.to
        case "ink_brush":
            guard (0...64).contains(a.size), (0...1).contains(a.x), (0...1).contains(a.y) else { return false }
            if a.shape == "key" {
                c.shape = a.shape
            } else {
                guard integer(a.to,0...1_000_000), (0...60).contains(a.value) else { return false }
                c.to = a.to; c.value = a.value
            }
            c.size = a.size; c.x = a.x; c.y = a.y
        case "ink_edge":
            guard integer(a.to,0...2047), ["show","hide"].contains(a.hint) else { return false }
            c.to = a.to; c.hint = a.hint
        case "ink_delete":
            guard ["base","key","reveal","brush"].contains(a.shape), integer(a.to,0...2047) else { return false }
            if a.shape == "base" || a.shape == "key" { c.to = a.to }
            c.shape = a.shape
        case "ink_clear": break
        case "shape_stack":
            if a.shape == "removeKey" {
                c.shape = a.shape
                return c == a
            }
            let count: Int
            if a.switchTo.contains(":") {
                guard let anchors = selectedAnchors(a.switchTo) else { return false }
                count = Set(anchors.map(\.shape)).count
            } else {
                guard let selected = StudioProfessional.selection(a.switchTo) else { return false }
                count = selected.count
            }
            guard count > 0, ShapeStackEdit.Move(rawValue:a.shape) != nil,
                  a.shape != "neighbors" || count > 1,
                  a.hint.isEmpty || a.hint == "key" else { return false }
            c.shape = a.shape; c.switchTo = a.switchTo; c.hint = a.hint
        case "vector_bucket":
            guard let mode = VectorBucket.Mode(rawValue:a.shape), abs(a.x) <= 1e6, abs(a.y) <= 1e6,
                  (0...16).contains(a.value), mode.takesGap || a.value == 0,
                  mode == .bake ? a.color.isEmpty : color(a.color) else { return false }
            c.x = a.x; c.y = a.y; c.value = a.value; c.color = a.color; c.shape = a.shape
        case "vector_trim":
            guard VectorTrim.Mode(rawValue:a.shape) != nil, abs(a.x) <= 1e6, abs(a.y) <= 1e6,
                  (0.5...16).contains(a.value) else { return false }
            c.x = a.x; c.y = a.y; c.value = a.value; c.shape = a.shape
        case "cage_topology":
            guard a.shape == "create",a.text.utf8.count <= 1600,
                  (try? WarpCage.custom(bounds:Rect(minX:0,minY:0,maxX:1000,maxY:1000),text:a.text)) != nil else { return false }
            c.shape = a.shape; c.text = a.text
        case "local_pin":
            guard ["create","move","radius","center"].contains(a.shape),validName(a.switchTo) else { return false }
            c.shape = a.shape; c.switchTo = a.switchTo
            if a.shape != "radius" {
                guard abs(a.x) <= 100_000,abs(a.y) <= 100_000 else { return false }
                c.x = a.x; c.y = a.y
            }
            if a.shape != "move" {
                guard (8...2048).contains(a.value) else { return false }
                c.value = a.value
            }
            if a.shape == "create" {
                guard a.hint.isEmpty || a.hint == "overlay" else { return false }
                c.hint = a.hint
            }
        case "bone_parent":
            guard ["switch","world","remove","batch"].contains(a.shape) else { return false }
            if a.shape == "batch" {
                guard let changes = parentBatch(a.switchTo),changes.first?.boneID == UUID(uuidString:a.target) else { return false }
                c.switchTo = a.switchTo
            } else if a.shape == "switch" {
                guard validName(a.switchTo), a.switchTo != a.target else { return false }
                c.switchTo = a.switchTo
            }
            c.shape = a.shape
        case "ik_lock":
            guard ["lock","unlock"].contains(a.shape) else { return false }
            c.shape = a.shape
        case "layer_transform_group", "layer_visible_group", "cast_demo":
            var list = names(a.switchTo)
            if a.preset == "layer_transform_group", let mode = LayerMarquee.Rule(rawValue:a.shape) {
                guard a.switchTo.isEmpty, a.x != a.from, a.y != a.to,
                      VectorPointAnimation.valid(Vec2(a.x,a.y)), VectorPointAnimation.valid(Vec2(a.from,a.to))
                else { return false }
                list = [a.target]
                c.shape = mode.rawValue; c.x = a.x; c.y = a.y; c.from = a.from; c.to = a.to
            } else if a.preset == "cast_demo" {
                guard a.target.count <= 40, (2...4).contains(list.count) else { return false }
            } else {
                list.insert(a.target, at:0)
                guard (2...64).contains(list.count) else { return false }
            }
            guard list.allSatisfy(validName), Set(list.map(TargetResolver.normalize)).count == list.count else { return false }
            c.switchTo = a.switchTo
            if a.preset == "layer_visible_group" {
                guard a.hint == "hide" || a.hint == "show" else { return false }
                c.hint = a.hint
            } else if a.preset == "layer_transform_group" {
                guard abs(a.moveX) <= 100_000, abs(a.moveY) <= 100_000, abs(a.rotate) <= 360,
                      (0.05...20).contains(a.scaleX), a.moveX != 0 || a.moveY != 0 || a.rotate != 0 || a.scaleX != 1 else { return false }
                c.rotate = a.rotate; c.scaleX = a.scaleX; c.moveX = a.moveX; c.moveY = a.moveY
            }
        case "mesh_create":
            guard a.target.count <= 48, ["cube","prism","quad","extrude","lathe","inflate"].contains(a.shape),
                  (0.01...3).contains(a.from), integer(a.to,1...48), abs(a.value) <= 1440,
                  a.value == 0 || a.to >= 2, abs(a.x) <= 360, abs(a.y) <= 360, abs(a.rotate) <= 360,
                  (1.5...10).contains(a.size), color(a.color) else { return false }
            if ["extrude","lathe","inflate"].contains(a.shape) {
                guard validName(a.switchTo) else { return false }
                c.switchTo = a.switchTo
            }
            c.from = a.from; c.to = a.to; c.shape = a.shape; c.size = a.size; c.color = a.color
            c.value = a.value; c.x = a.x; c.y = a.y; c.rotate = a.rotate
        case "mesh_adjust":
            let ok: Bool
            switch a.shape {
            case "yaw","pitch","roll": ok = abs(a.value) <= 360
            case "spin": ok = abs(a.value) <= 1440
            case "frames": ok = integer(a.value,1...48)
            case "distance": ok = (1.5...10).contains(a.value)
            case "depth": ok = (0.01...3).contains(a.value)
            case "light": ok = abs(a.value) <= 180
            case "projectdof": ok = a.value == 0 || a.value == 1
            case "projectcamera": ok = a.value == 0 || (0.01...0.48).contains(a.value)
            default: return false
            }
            guard ok else { return false }
            c.shape = a.shape; c.value = a.value
        default: return false
        }
        return c == a
    }

    static func apply(_ a: ActionSpec, at t: Double, in p: inout Project) -> (end: Double, status: String) {
        if let op = StudioRegistry.byID[a.preset] { return op.apply(a,at:t,in:&p) }
        guard valid(a), t.isFinite, t >= 0, t <= p.duration else { return (t,"bad studio range") }
        var draft = p
        var end = t, detail = "ok", failure = "bad studio arguments"
        do {
            switch a.preset {
            case "ink_stop","ink_key","ink_brush","ink_edge","ink_delete","ink_clear":
                failure = "bad ink"
                guard let l = StudioActions.exactLayer(a.target,in:p), let i = p.layerIndex(l.id) else { return (t,"no unique layer") }
                guard !l.tags.contains(where: { $0.hasPrefix("animuse:linked:") }),
                      !p.linkedSceneList.contains(where: { $0.groupID == l.id || $0.layers.values.contains(l.id) }),
                      p.layer(l.parentID)?.meshStage == nil else { return (t,failure) }
                // Safe after scalar bounds and integer checks above.
                let index = Int(a.from), command = Int(a.to)
                switch a.preset {
                case "ink_stop":
                    try draft.layers[i].setInkStop(shape:index, command:command, width:a.value, hex:a.color,
                                                   time:a.shape == "key" ? t : nil)
                case "ink_key":
                    try draft.layers[i].setInkKey(shape:index, time:t, start:a.x, end:a.y, widthScale:a.scaleX,
                                                  flow:InkFlow(rawValue:a.shape) ?? .serial, stagger:a.value)
                case "ink_brush" where a.shape == "clock":
                    try draft.layers[i].setInkRedraw(shape:index,everyFrames:command < 0 ? nil : command)
                case "ink_brush" where a.shape == "key":
                    try draft.layers[i].setInkBrushKey(shape:index,time:t,jitter:a.size,widthNoise:a.x,colorNoise:a.y)
                case "ink_brush":
                    try draft.layers[i].setInkBrush(shape:index, jitter:a.size, widthNoise:a.x, colorNoise:a.y, seed:command, fps:a.value)
                case "ink_edge":
                    try draft.layers[i].setInkEdge(shape:index, command:command, hidden:a.hint == "hide")
                case "ink_delete":
                    if a.shape == "brush" { try draft.layers[i].removeInkBrushKey(shape:index, time:t) }
                    else if a.shape == "reveal" { try draft.layers[i].removeInkKey(shape:index, time:t) }
                    else { try draft.layers[i].removeInkStop(shape:index, command:command, time:a.shape == "key" ? t : nil) }
                default: try draft.layers[i].clearInk(shape:index)
                }
            case "shape_stack":
                failure = "bad stack"
                guard let l = StudioActions.exactLayer(a.target,in:p) else { return (t,failure) }
                if a.shape == "removeKey" {
                    try ShapeStackEdit.removeKey(layerID:l.id, at:t, in:&draft)
                    detail = "removed"
                } else {
                    guard let move = ShapeStackEdit.Move(rawValue:a.shape) else { return (t,failure) }
                    let selected: [Int]
                    if let refs = selectedAnchors(a.switchTo), let art = l.art {
                        selected = try ShapePathSelection(art).exactShapes(refs)
                    } else if let ids = StudioProfessional.selection(a.switchTo) {
                        selected = ids
                    } else { return (t,failure) }
                    let result = try ShapeStackEdit.apply(layerID:l.id, selection:selected, move:move,
                                                          time: a.hint == "key" ? t : nil, in:&draft)
                    detail = result.map(String.init).joined(separator:",")
                }
            case "vector_bucket":
                failure = ["linked","bake"].contains(a.shape) ? "bad linked bucket" : "bad bucket"
                guard let l = StudioActions.exactLayer(a.target,in:p) else { return (t,"no unique layer") }
                guard let mode = VectorBucket.Mode(rawValue:a.shape) else { return (t,failure) }
                detail = String(try VectorBucket.apply(layerID:l.id,seed:Vec2(a.x,a.y),gap:a.value,color:a.color,mode:mode,time:t,in:&draft))
            case "vector_trim":
                failure = "bad vector trim"
                guard let l = StudioActions.exactLayer(a.target,in:p), let mode = VectorTrim.Mode(rawValue:a.shape)
                else { return (t,failure) }
                detail = String(try VectorTrim.apply(layerID:l.id,seed:Vec2(a.x,a.y),tolerance:a.value,mode:mode,in:&draft))
            case "cage_topology":
                failure = "bad custom cage"
                guard let layer = StudioActions.exactLayer(a.target,in:p) else { return (t,"no unique layer") }
                try draft.createCustomWarpCage(layerID:layer.id,text:a.text,time:t)
                detail = String(draft.layer(layer.id)?.warpCage?.rest.count ?? 0)
            case "local_pin":
                failure = "bad local pin"
                guard let layer = StudioActions.exactLayer(a.target,in:p) else { return (t,"no unique layer") }
                let edit:LocalRigTools.Edit
                if a.shape == "create" {
                    edit = .pin(layer:layer.id,name:a.switchTo,center:Vec2(a.x,a.y),radius:a.value)
                } else {
                    guard let pin = StudioActions.exactBone(a.switchTo,in:p),layer.boundBoneIDs.contains(pin.id) else { return (t,"no unique pin on target") }
                    switch a.shape {
                    case "move": edit = .movePin(id:pin.id,time:t,position:Vec2(a.x,a.y))
                    case "radius": edit = .resizePin(layer:layer.id,id:pin.id,radius:a.value)
                    case "center": edit = .recenterPin(layer:layer.id,id:pin.id,center:Vec2(a.x,a.y),radius:a.value)
                    default: return (t,failure)
                    }
                }
                let changed = try LocalRigTools.apply(edit,in:&draft,overlay:a.hint == "overlay")
                try ProjectFile.validate(draft)
                detail = String(changed.count)
            case "bone_parent", "ik_lock":
                failure = "bad parenting"
                guard let b = StudioActions.exactBone(a.target,in:p) else { return (t,"no unique bone") }
                if a.preset == "bone_parent",a.shape == "batch" {
                    guard let changes = parentBatch(a.switchTo) else { return (t,"bad parenting") }
                    try IK.parentCuts(changes,at:t,in:&draft)
                    detail = String(changes.count)
                } else if a.preset == "ik_lock" {
                    try IK.lockJoint(boneID:b.id, locked:a.shape == "lock", in:&draft)
                } else if a.shape == "remove" {
                    try IK.removeParentCut(boneID:b.id, at:t, in:&draft)
                } else {
                    let parent = StudioActions.exactBone(a.switchTo,in:p)
                    guard a.shape == "world" || parent != nil else { return (t,"no unique bone") }
                    try IK.parentCut(boneID:b.id, parentID:parent?.id, at:t, in:&draft)
                }
            case "layer_transform_group", "layer_visible_group":
                failure = "bad batch layers"
                if let mode = LayerMarquee.Rule(rawValue:a.shape) {
                    guard let primary = StudioActions.exactLayer(a.target,in:p)?.id else { return (t,"no unique layer") }
                    let stage = try LayerMarquee.Stage(p,time:t)
                    let ids = try stage.hits(from:Vec2(a.x,a.y),to:Vec2(a.from,a.to),rule:mode)
                    let pick = try LayerMarquee.Pick(ids,main:primary)
                    let n = try LayerBatch.apply(ids:pick.ids,primary:primary,delta:Vec2(a.moveX,a.moveY),
                                                 rotation:a.rotate,scale:a.scaleX,time:stage.time,in:&draft)
                    guard n > 0 else { return (t,"bad unchanged edit") }
                    let labels = ids.compactMap { p.layer($0) }.map { layer in
                        String(layer.name.prefix(60).filter { !$0.isNewline }) + " [" + String(layer.id.uuidString.prefix(8)) + "]"
                    }
                    detail = "命中 \(ids.count) 层：\(labels.joined(separator:"、"))；写入 \(n) 个根层"
                    end = stage.time
                    break
                }
                let selection = [a.target] + names(a.switchTo)
                let ids = selection.compactMap { StudioActions.exactLayer($0, in:p)?.id }
                guard ids.count == selection.count, let primary = ids.first, Set(ids).count == ids.count else { return (t,"no unique layer") }
                let n: Int
                if a.preset == "layer_transform_group" {
                    n = try LayerBatch.apply(ids:ids, primary:primary, delta:Vec2(a.moveX,a.moveY), rotation:a.rotate, scale:a.scaleX, time:t, in:&draft)
                } else { n = try LayerBatch.setVisible(ids:ids, visible:a.hint == "show", in:&draft) }
                guard n > 0 else { return (t,"bad unchanged edit") }
                detail = String(n)
            case "mesh_create","mesh_adjust":
                failure = "bad mesh"
                if a.preset == "mesh_create" {
                    let layer = StudioActions.exactLayer(a.switchTo,in:p)
                    guard a.switchTo.isEmpty || layer != nil else { return (t,"no unique layer") }
                    guard !p.layers.contains(where: { TargetResolver.normalize($0.name) == TargetResolver.normalize(a.target) }) else { return (t,failure) }
                    _ = try MeshStage.create(name:a.target, shape:a.shape, vector:layer?.id, depth:a.from,
                                             yaw:a.x, pitch:a.y, roll:a.rotate, spin:a.value, distance:a.size,
                                             color:a.color, frames:Int(a.to), in:&draft)
                } else {
                    guard let l = StudioActions.exactLayer(a.target,in:p), l.meshStage != nil else { return (t,failure) }
                    try MeshStage.change(id:l.id, channel:a.shape, value:a.value, in:&draft)
                }
            case "cast_demo":
                failure = "bad cast"
                let names = names(a.switchTo)
                let heads = names.compactMap { StudioActions.exactBone($0,in:p)?.id }
                guard heads.count == names.count, Set(heads).count == heads.count, Set(heads).isSubset(of:Set(LiveCast.heads(in:p)))
                else { return (t,failure) }
                let n = try LiveCast.demo(in:&draft,start:t,name:a.target,heads:heads)
                let old = Set(p.actionInstanceList.map(\.id))
                let clips = draft.actionInstanceList.filter { !old.contains($0.id) }
                guard n > 0, clips.count == heads.count, let last = clips.map(\.end).max() else { return (t,failure) }
                end = last; detail = String(n)
            default: return (t,failure)
            }
        } catch { return (t,failure) }
        guard draft != p else { return (t,"bad unchanged edit") }
        p = draft
        return (end,detail)
    }

    static func detail(_ a: ActionSpec, fallback: String) -> String {
        if let op = StudioRegistry.byID[a.preset] { return op.detail(a,result:fallback) }
        let i = Int(exactly:a.from) ?? 0, j = Int(exactly:a.to) ?? 0
        switch a.preset {
        case "ink_stop": return "形状 \(i) · 锚点 \(j) · \(a.shape == "base" ? "基准" : "关键帧") · \(a.value) px · \(a.color)"
        case "ink_key":
            let flow = InkFlow(rawValue:a.shape) ?? .serial
            let phase = flow.perPath ? " · 错峰 \(a.value)" : ""
            return "形状 \(i) · \(flow.label)\(phase) · 可见弧长 \(a.x) → \(a.y) · 线宽 ×\(a.scaleX)"
        case "ink_brush" where a.shape == "clock":
            let mode = j == 0 ? "随动" : j < 0 ? "按秒" : "每 \(j) 帧"
            return "形状 \(i) · 重绘节拍 \(mode) · 保留笔刷强度和种子"
        case "ink_brush" where a.shape == "key":
            return "形状 \(i) · 手绘强度键 · 抖动 \(a.size) px · 粗细 \(a.x) · 色差 \(a.y) · 保留种子和重绘频率"
        case "ink_delete" where a.shape == "brush": return "形状 \(i) · 仅删除当前时间的笔刷噪声键"
        case "ink_brush": return "形状 \(i) · 抖动 \(a.size) px · 粗细 \(a.x) · 色差 \(a.y) · 种子 \(j) · \(a.value) fps"
        case "ink_edge": return "形状 \(i) · \(a.hint == "hide" ? "隐藏" : "显示")线段 \(j)，保留填色"
        case "ink_delete": return "形状 \(i) · 删除" + (a.shape == "reveal" ? "描边进度键" : "锚点 \(j) " + (a.shape == "base" ? "基准笔触" : "笔触键"))
        case "ink_clear": return "清除形状 \(i) 全部笔触设置、藏边及相关关键帧"
        case "local_pin":
            return "\(a.switchTo) · \(a.shape) · \(a.shape == "radius" ? "" : "(\(a.x), \(a.y)) px ") \(a.shape == "move" ? "" : "半径 \(a.value) px")"
        case "bone_parent" where a.shape == "batch": return "同步切换 \(parentBatch(a.switchTo)?.count ?? 0) 根骨骼父级，保持交接姿态"
        case "bone_parent": return a.shape == "switch" ? "切到父骨 \(a.switchTo)，保持切换瞬间的世界姿态" : a.shape == "world" ? "脱离父骨，切到世界坐标" : "移除此时刻的父骨切换"
        case "ik_lock": return (a.shape == "lock" ? "锁定" : "解锁") + " IK 关节，保留 FK"
        case "layer_transform_group" where !a.shape.isEmpty:
            return "\(a.shape == "inside" ? "全含" : "相交")框选 (\(a.x),\(a.y)) → (\(a.from),\(a.to)) · 二维设计画布，按图稿几何，不裁遮罩\n\(fallback)\n主选 \(a.target) · 位移 (\(a.moveX),\(a.moveY)) px · 旋转 \(a.rotate)° · 缩放 ×\(a.scaleX)"
        case "layer_transform_group": return "其他图层：\(a.switchTo) · 以主层为中心，世界位移 (\(a.moveX), \(a.moveY)) px · 旋转 \(a.rotate)° · 缩放 ×\(a.scaleX) · 写入 \(fallback) 个根层，子层继承"
        case "layer_visible_group": return "其他图层：\(a.switchTo) · \(a.hint == "show" ? "显示" : "隐藏") · 全片改变 \(fallback) 层"
        case "mesh_create": return "新建 \(a.shape) \(a.switchTo) · 深度 \(a.from) · 偏航/俯仰/滚转 \(a.x)°/\(a.y)°/\(a.rotate)° · 距离 \(a.size) · \(a.color) · 从第 0 帧生成 \(j) 帧投影，旋转 \(a.value)°"
        case "mesh_adjust" where a.shape == "projectdof":
            return a.value == 0 ? "关闭网格景深，恢复整层景深" : "取样三维网格景深 · 改焦点、光圈、机位后需重采样"
        case "mesh_adjust" where a.shape == "projectcamera":
            return a.value == 0 ? "恢复独立模型相机，重新生成投影" : "工程机位逐帧取样 · 半径比 \(a.value) · 改机位后需重采样"
        case "mesh_adjust": return "\(a.shape) → \(a.value) · 重新生成本机投影"
        case "cage_topology": return "创建自定义三角拓扑 · \(fallback) 个控制点"
        case "cast_demo": return "合成排练：\(a.switchTo) · \(fallback) 个动作键，不采集声音或人脸"
        case "shape_stack":
            if a.shape == "removeKey" { return "删除该时刻的整层形状排序键，其他时间不变" }
            let move = ShapeStackEdit.Move(rawValue:a.shape)?.title ?? ""
            if a.hint == "key" { return "排序键 · 形状 \(a.switchTo) · \(move) · 不改变源编号" }
            return "形状 \(a.switchTo) · \(move) · 新编号 \(fallback)"
        case "vector_bucket":
            guard let mode = VectorBucket.Mode(rawValue:a.shape) else { return fallback }
            if mode == .linked { return "联动填色 · 局部 (\(a.x), \(a.y)) · \(a.color) · 引用原线，不增加节点；分界线不再贯穿时填色暂隐。" }
            if mode == .bake { return "固定填色 · 局部 (\(a.x), \(a.y)) · 生成独立路径，停止跟随源线。" }
            let details = mode.isRecolor ? "改动 \(fallback) 个实色填充，不增删节点" : "补缝 \(a.value) px · \(fallback) 条路径命令"
            return "\(mode.title) · 局部 (\(a.x), \(a.y)) · \(a.color) · \(details)"
        case "vector_trim":
            let title = VectorTrim.Mode(rawValue:a.shape)?.title ?? ""
            return "\(title) · 局部 (\(a.x), \(a.y)) · 容差 \(a.value) px · 改写 \(fallback) 个源形状"
        default: return fallback
        }
    }
}
