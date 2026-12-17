import Foundation

/// Shared entry for the master cut list, authored angle changes and everyday
/// document edits. Every command is static or uses an absolute clock and
/// leaves the working duration intact. No file or system clipboard effects.
enum StudioEditorial: String, CaseIterable, StudioOperation {
    case maskMembers = "group_mask_members"
    case maskSplit = "group_mask_split"
    case moveScene = "master_move_scene"
    case insert = "master_insert", move = "master_move", trim = "master_trim"
    case sound = "master_audio", scene = "master_scene", remove = "master_remove"
    case split = "master_split", duplicate = "master_duplicate"
    case facing = "rig_facing", clearFacing = "rig_facing_clear"
    case path = "rig_path", motion = "rig_motion"
    case geometry = "draw_geometry", size = "canvas_size", fill = "canvas_fill", gradient = "canvas_gradient"
    case add = "bone_add", renameBone = "bone_rename", deleteBone = "bone_delete"
    case rename = "layer_rename", order = "layer_order", eye = "layer_eye"
    case copy = "layer_copy", flip = "layer_flip"

    var title: String {
        switch self {
        case .maskMembers: return "联动组蒙版"
        case .maskSplit: return "分发组蒙版"
        case .moveScene: return "母片移场"
        case .insert: return "母片插镜"
        case .move: return "母片移镜"
        case .trim: return "母片裁镜"
        case .sound: return "母片混音"
        case .scene: return "母片场次"
        case .remove: return "母片删镜"
        case .split: return "母片拆镜"
        case .duplicate: return "母片复制"
        case .facing: return "指定朝向"
        case .clearFacing: return "清除朝向"
        case .path: return "切换嵌套骨架"
        case .motion: return "按位移转向"
        case .geometry: return "绘制几何"
        case .size: return "画布尺寸"
        case .fill: return "画布底色"
        case .gradient: return "画布渐变"
        case .add: return "添加骨骼"
        case .renameBone: return "骨骼改名"
        case .deleteBone: return "删除末骨"
        case .rename: return "图层改名"
        case .order: return "调整层序"
        case .eye: return "图层眼睛"
        case .copy: return "复制画稿"
        case .flip: return "水平翻稿"
        }
    }
    var spec: String {
        switch self {
        case .maskMembers: return "Only on exact 联动组蒙版. target isolated folder; shape hide/reveal/stack/off; switchTo comma-separated child:role, role=skip/add/addHidden/subtract/replace/replaceHidden. For a direct isolated collection use groupAdd/groupAddHidden/groupSubtract/groupReplace/groupReplaceHidden: raw member union ignoring eyes and group opacity. For explicit resolved isolated-group alpha use compositeAdd/compositeAddHidden/compositeSubtract/compositeReplace/compositeReplaceHidden, never :fill with these roles; :expand works in flat or finite-aperture projects. Finite aperture also permits a free direct vector sibling in the same group with an active composed source. Append :fill to any vector source role except skip for 排除描边. For 外扩一像素 append :expand (after :fill if present) to a direct vector/PNG or explicit composite-alpha source; shape=expand|unexpand toggles that one option on switchTo=one existing source. For a finite-aperture :expand toggle the Agent supports one direct affected receiver. Read verify_with_inspect_mask_stack then finish. Replace all rules only on a new explicit policy. shape=fill|full toggles this option on switchTo=one existing source only, preserving other roles. Other/future members clip in layer order. off omits switchTo. shape=join moves switchTo=root artwork into an active live root group, preserving rules."
        case .maskSplit: return "Only on exact 分发组蒙版. target=masked isolated group; switchTo=comma-separated direct children to exempt. Move group mask stack to each remaining child; after compositing can differ from before. Do not replace child masks."
        case .moveScene: return "target master; from=zero-based cut index inside a contiguous same-title scene. shape previous|next. Move the whole scene across one neighboring scene; review the revised order."
        case .insert: return "target master. Editor 镜1 = from 0. from=zero-based insertion slot 0...N; to=source 0 (current) or 1..64 ALREADY staged. x=zero-based first source frame; value=frame COUNT not endpoint. text=scene 1..50 chars. Integer frames throughout. Never open a file."
        case .move: return "target master; from=zero-based cut index, to=final zero-based index. Later indices refer to result."
        case .trim: return "target master; from=zero-based cut index, x=new zero-based first source frame and value=frame COUNT. Preserve sound handles."
        case .sound: return "target master; from=zero-based cut index. value=gain 0..2; x,y=extra leading/trailing sound frames (J/L), moveX,moveY=fade-in/out frames. All required integers except gain. Needs enough source handles; does not publish audio."
        case .scene: return "target master; from=zero-based cut index, text=exact scene 1..50 chars. Only on 母片场次."
        case .remove: return "Only on exact 母片删镜. target master; from=zero-based cut index. No source deletion."
        case .split: return "target master; from=zero-based cut index, value=relative integer offset in frames, strictly inside cut without splitting fades."
        case .duplicate: return "target master; from=zero-based existing cut, to=zero-based insertion slot 0..N. Reuse staged source, duplicate edit only."
        case .facing: return "target exact rig set, switchTo existing member bone, shape left|right|front|back|frontLeft|frontRight|backLeft|backRight. Artist-supplied views only."
        case .clearFacing: return "Only on exact 清除朝向; target rig set, switchTo existing member. Remove direction label, not drawing."
        case .motion: return "target rig set, switchTo existing motion driver bone. from,to absolute seconds; value movement threshold 0.01..100 pixels/frame. Write cuts from movement using only authored directions; no missing-view synthesis."
        case .path: return "target exact nested rig set; switchTo member bone; from absolute seconds. Select target and containing branches at same time."
        case .geometry: return "target unique new layer, shape rectangle|ellipse|triangle|polygon|star|arrow|spiral. x,y center px; moveX,moveY width,height 1..16384. color fill #RRGGBB[AA] (#00000000 spiral), color2 stroke #RRGGBB[AA] or empty, size stroke width 0..512. from count (polygon 3..64, star 3..32, spiral 1..12, else 5), value detail 0.08..0.88 (star core/arrow shaft, else 0.45). All numbers required."
        case .size: return "target canvas. x,y integer document width,height 16..8192 total ≤33554432 px. Crop/extend only; no rescale or render. Only on explicit 画布尺寸."
        case .fill: return "target canvas. shape transparent or solid (color #RRGGBB). Either clears the gradient."
        case .gradient: return "target canvas; color and color2 #RRGGBB; rotate degrees 0..360. Disables transparent background."
        case .add: return "target unique new bone. shape root (x,y world head) or child (switchTo exact parent, x,y head in parent-local px). size length 1..16384; rotate rest degrees -360..360. No binding."
        case .renameBone: return "target local bone; switchTo unique new name. Exact 骨骼改名 only. Preserve IDs."
        case .deleteBone: return "Only on exact 删除末骨. target unreferenced local leaf bone. Cannot delete descendants, controllers, bindings or action data."
        case .rename: return "target local layer; switchTo unique new name. Exact 图层改名 only. Preserve layer ID, masks and keys."
        case .order: return "target local layer; shape up|down|front|back (sibling slots within depth). No reparenting."
        case .eye: return "target local layer; shape show|hide. Set saved eye, not opacity, animation, or ancestor state."
        case .copy: return "Exact 复制画稿: standalone vector. Exact 复制分支 / 镜像复制分支: shape=branch/mirrorBranch, target top-level visual, switchTo unique new group, x,y optional px offsets. Local detached rig/action snapshot, never clipboard access."
        case .flip: return "Exact 水平翻稿: standalone vector. Exact 水平镜像分支: shape=branch, target top-level visual; non-destructive group mirror about document center."
        }
    }

    var requiredNumbers: [ActionSpec.CodingKeys] {
        switch self {
        case .insert: return [.from,.to,.x,.value]
        case .move,.duplicate: return [.from,.to]
        case .split: return [.from,.value]
        case .trim: return [.from,.x,.value]
        case .sound: return [.from,.value,.x,.y,.moveX,.moveY]
        case .scene,.remove,.path,.moveScene: return [.from]
        case .motion: return [.from,.to,.value]
        case .geometry: return [.x,.y,.moveX,.moveY,.size,.from,.value]
        case .add: return [.x,.y,.size,.rotate]
        case .gradient: return [.rotate]
        case .size: return [.x,.y]
        default: return []
        }
    }

    var master: Bool { rawValue.hasPrefix("master_") }
    func timed(_ mode:String) -> Bool { false }
    func requiresExactRequest(_ a: ActionSpec) -> Bool {
        switch self {
        case .maskMembers,.maskSplit,.scene,.remove,.clearFacing,.size,.renameBone,.deleteBone,.rename,.copy,.flip: return true
        default: return false
        }
    }
    func prerequisite(in p: Project) -> String? {
        switch self {
        case .insert:
            return (try? FilmMaster.sourceFrames(p)) != nil && (p.filmMaster?.cuts.count ?? 0) < FilmMaster.maxCuts ? nil : "needs_master_space"
        case .move,.trim,.sound,.scene,.remove,.split,.duplicate,.moveScene:
            return p.filmMaster?.cuts.isEmpty == false ? nil : "needs_master_cut"
        case .facing,.clearFacing,.motion,.path:
            return p.rigSetList.isEmpty ? "needs_rig_set" : nil
        case .size: return p.filmMaster?.sources.isEmpty == false ? "fixed_master_canvas" : nil
        case .geometry: return p.layers.count >= 16384 ? "layer_limit" : nil
        case .fill,.gradient: return nil
        case .add: return p.bones.count >= 512 ? "bone_limit" : nil
        case .renameBone,.deleteBone: return p.bones.isEmpty ? "needs_local_bone" : nil
        case .maskMembers,.maskSplit,.rename,.order,.eye,.copy,.flip: return p.layers.isEmpty ? "needs_local_layer" : nil
        }
    }

    static func name(_ s: String) -> Bool {
        StudioSuite.validName(s) && s.count <= 80 && !s.contains("://")
    }

    /// Keep wire roles independent from the localized menu. More than one
    /// occurrence of a child is ambiguous even when the roles match.
    typealias MemberRule = (name:String, role:MemberMask.Role, fill:Bool, expand:Bool)
    static func memberRules(_ text:String, localized:Bool = false) -> [MemberRule]? {
        if text.isEmpty { return [] }
        guard text.utf8.count <= 4096 else { return nil }
        let fields = StudioSuite.names(text)
        guard fields.count <= 64 else { return nil }
        var seen = Set<String>(), result = [MemberRule]()
        let fill = localized ? "排除描边" : "fill"
        let expand = localized ? "外扩一像素" : "expand"
        for field in fields {
            let pair = field.components(separatedBy:CharacterSet(charactersIn:":："))
            let options = Array(pair.dropFirst(2))
            guard pair.count >= 2, options.isEmpty || options == [fill] || options == [expand] || options == [fill,expand],
                  StudioSuite.validName(pair[0]),
                  seen.insert(TargetResolver.normalize(pair[0])).inserted,
                  let role = MemberMask.Role.allCases.first(where:{ (localized ? $0.title : $0.rawValue) == pair[1] })
            else { return nil }
            guard (!role.silhouettes && role != .skip) || pair.count == 2,
                  !role.composited || !options.contains(fill) else { return nil }
            result.append((pair[0],role,options.contains(fill),options.contains(expand)))
        }
        return result
    }

    func valid(_ a: ActionSpec) -> Bool {
        guard a.preset == rawValue, StudioSuite.validName(a.target) else { return false }
        var c = ActionSpec(); c.preset = rawValue; c.target = a.target
        if master {
            guard a.target == "master", StudioSuite.integer(a.from,0...(FilmMaster.maxCuts-1)) else { return false }
            c.from = a.from
        }
        switch self {
        case .maskMembers:
            guard (["join","fill","full","expand","unexpand"].contains(a.shape) && StudioSuite.validName(a.switchTo)) ||
                  (a.shape == "off" && a.switchTo.isEmpty) ||
                  (MemberMask.Seed(rawValue:a.shape) != nil && Self.memberRules(a.switchTo) != nil)
            else { return false }
            c.shape = a.shape; c.switchTo = a.switchTo
        case .maskSplit:
            let names = StudioSuite.names(a.switchTo)
            guard (1...63).contains(names.count), a.switchTo.utf8.count <= 4096, names.allSatisfy(StudioSuite.validName),
                  Set(names.map { TargetResolver.normalize($0) }).count == names.count else { return false }
            c.switchTo = a.switchTo
        case .insert,.trim:
            guard StudioSuite.integer(a.x,0...(FrameClock.maxProductionFrames-1)), StudioSuite.integer(a.value,1...FrameClock.maxProductionFrames),
                  a.value + a.x <= Double(FrameClock.maxProductionFrames) else { return false }
            c.x = a.x; c.value = a.value
            if self == .insert {
                guard StudioSuite.integer(a.to,0...FilmMaster.maxSources), Self.name(a.text), FilmMaster.nameOK(a.text) else { return false }
                c.to = a.to; c.text = a.text
            }
        case .moveScene:
            guard ["previous","next"].contains(a.shape) else { return false }
            c.shape = a.shape
        case .move,.duplicate:
            guard StudioSuite.integer(a.to,0...(FilmMaster.maxCuts-1)), self != .move || a.from != a.to else { return false }
            c.to = a.to
        case .split:
            guard StudioSuite.integer(a.value,1...(FrameClock.maxProductionFrames-1)) else { return false }
            c.value = a.value
        case .sound:
            guard (0...2).contains(a.value),
                  [a.x,a.y,a.moveX,a.moveY].allSatisfy({ StudioSuite.integer($0,0...FrameClock.maxProductionFrames) }) else { return false }
            c.value = a.value; c.x = a.x; c.y = a.y; c.moveX = a.moveX; c.moveY = a.moveY
        case .scene:
            guard Self.name(a.text), FilmMaster.nameOK(a.text) else { return false }
            c.text = a.text
        case .remove: break
        case .facing,.clearFacing,.motion,.path:
            guard StudioSuite.validName(a.switchTo) else { return false }
            c.switchTo = a.switchTo
            if self == .facing {
                guard RigFacing(rawValue:a.shape) != nil else { return false }
                c.shape = a.shape
            }
            if self == .path || self == .motion {
                guard (0...3600).contains(a.from) else { return false }
                c.from = a.from
            }
            if self == .motion {
                guard a.to > a.from, a.to <= 3600, (0.01...100).contains(a.value) else { return false }
                c.to = a.to; c.value = a.value
            }
        case .geometry:
            guard let kind = GeometryPreset.Kind(rawValue:a.shape), Self.name(a.target),
                  abs(a.x) <= 100000, abs(a.y) <= 100000, (1...16384).contains(a.moveX),
                  (1...16384).contains(a.moveY), (0...512).contains(a.size),
                  StudioSuite.color(a.color,alpha:true), a.color2.isEmpty ? a.size == 0 : StudioSuite.color(a.color2,alpha:true) && a.size > 0,
                  (0.08...0.88).contains(a.value) else { return false }
            switch kind {
            case .polygon: guard StudioSuite.integer(a.from,3...64) else { return false }
            case .star: guard StudioSuite.integer(a.from,3...32) else { return false }
            case .spiral: guard StudioSuite.integer(a.from,1...12), a.color == "#00000000", a.size > 0 else { return false }
            default: guard a.from == 5 else { return false }
            }
            if kind != .star && kind != .arrow && a.value != 0.45 { return false }
            c.shape = a.shape; c.x = a.x; c.y = a.y; c.moveX = a.moveX; c.moveY = a.moveY
            c.size = a.size; c.color = a.color; c.color2 = a.color2; c.from = a.from; c.value = a.value
        case .size:
            guard a.target == "canvas", CanvasFormat.valid(a.x,a.y) else { return false }
            c.x = a.x; c.y = a.y
        case .fill:
            guard a.target == "canvas", a.shape == "transparent" || (a.shape == "solid" && StudioSuite.color(a.color)) else { return false }
            c.shape = a.shape
            if a.shape == "solid" { c.color = a.color }
        case .gradient:
            guard a.target == "canvas", StudioSuite.color(a.color), StudioSuite.color(a.color2),
                  (0...360).contains(a.rotate) else { return false }
            c.color = a.color; c.color2 = a.color2; c.rotate = a.rotate
        case .add:
            guard Self.name(a.target), (1...16384).contains(a.size), abs(a.rotate) <= 360,
                  abs(a.x) <= 100000, abs(a.y) <= 100000,
                  a.shape == "root" || (a.shape == "child" && StudioSuite.validName(a.switchTo)) else { return false }
            c.shape = a.shape; c.x = a.x; c.y = a.y; c.rotate = a.rotate; c.size = a.size
            if a.shape == "child" { c.switchTo = a.switchTo }
        case .renameBone,.rename,.copy:
            guard Self.name(a.switchTo), a.target != a.switchTo else { return false }
            c.switchTo = a.switchTo
            if self == .copy, ["branch","mirrorBranch"].contains(a.shape) {
                guard abs(a.x) <= 100000, abs(a.y) <= 100000 else { return false }
                c.shape = a.shape; c.x = a.x; c.y = a.y
            }
        case .flip:
            if a.shape == "branch" { c.shape = a.shape }
        case .deleteBone: break
        case .order:
            guard ["up","down","front","back"].contains(a.shape) else { return false }
            c.shape = a.shape
        case .eye:
            guard ["show","hide"].contains(a.shape) else { return false }
            c.shape = a.shape
        }
        return c == a
    }
    func detail(_ a:ActionSpec,result:String) -> String { result }
}

/// Re-direct one numbered shot on the current timeline. Never treat the
/// one-based director number as seconds, a movie file, or a FilmMaster slot.
/// Each protected cut is an existing frame-aligned, outgoing step on all
/// three tracks, so another shot cannot interpolate towards this replacement.
struct StudioShotFraming: StudioOperation {
    static let id = "shot_reframe"
    static let example = "把第2镜改成缓慢推近12%"
    static let help = "请单独说「把第2镜改成缓慢推近12%」「把第2镜改成缓慢拉远」「把第2镜改成定镜」「单镜构图 第2镜 移到中心1080,510 倍率1.4」「单镜构图 第2镜 固定中心960,540 倍率1.2」或「单镜构图 第2镜 起点中心960,540 倍率1.2 终点中心1080,510 倍率1.4」。也可说「单镜构图 第2镜 自动适配 Actor 边距20」（1–4 个唯一可绘制图层、普通角色组或切换组名称或 ID，用逗号分隔，例如 Actor,Partner）。动态跟拍请说「单镜构图 第2镜 自动跟拍 Actor 边距20」；平滑跟拍请说「单镜构图 第2镜 平滑跟拍 Actor 边距20」。加密平滑跟拍请说「单镜构图 第2镜 加密平滑跟拍 Actor 边距20」，明确允许在本镜补充逐帧相机键。使用已有硬切保护的编号平面镜头。"
    let rawValue = Self.id
    let title = "单镜构图"
    let spec = "Standalone target=camera, from=1-based protected flat shot. 推近/拉远: shape=push/pull, value=1..80 integer %, default 12. 定镜: hold,value=0. 单镜构图 第2镜 移到中心400,205 倍率1.5: move,x/y/value=end. 固定中心: compose,x/y/value=both ends. 起点中心320,180 倍率1.2 终点中心400,205 倍率1.5: path,moveX/moveY/size=start,x/y/value=end. 自动适配/自动跟拍/平滑跟拍/加密平滑跟拍 Actor 边距20: fit/follow/smoothFollow/denseSmoothFollow,switchTo=1..4 comma-separated layers/groups,value=margin px; 120/240/240/240 frames. Dense mode explicitly permits new in-shot frame keys; retains existing IDs, cut boundaries and motion checks. Absolute px, zoom 1..6. Inspect before/after."
    let requiredNumbers:[ActionSpec.CodingKeys] = [.from,.value]
    func timed(_ mode:String) -> Bool { false }
    func requiresExactRequest(_ a:ActionSpec) -> Bool { true }
    func prerequisite(in p:Project) -> String? {
        Shot.starts(p) != nil ? nil : "needs_flat_numbered_shots"
    }

    static func claims(_ prompt:String) -> Bool {
        let s = prompt.filter { !$0.isWhitespace }
        return s.hasPrefix("单镜构图") || s.range(of:#"^(?:请)?(?:把|将)?第[0-9]+镜(?:头)?(?:改为|改成)"#,options:.regularExpression) != nil
    }
    static func command(_ prompt:String) -> ActionSpec? {
        guard prompt.utf8.count <= 512 else { return nil }
        let s = prompt.trimmingCharacters(in:.whitespacesAndNewlines.union(CharacterSet(charactersIn:"。！!")))
        let shot = #"第\s*([1-9][0-9]?)\s*镜(?:头)?"#
        let n = #"([0-9]{1,5}(?:\.[0-9]{1,6})?)"#
        var a = ActionSpec(); a.preset = id; a.target = "camera"
        if let m = StudioPhrases.match(#"(?:请\s*)?(?:[把将]\s*)?"# + shot + #"\s*改[成为]\s*((?:缓慢)?推近|(?:缓慢)?拉远|定镜)(?:\s*([1-9][0-9]?)\s*[%％])?"#,s),
           let index = Double(m[1]) {
            a.from = index
            if m[2] == "定镜" {
                guard m[3].isEmpty else { return nil }
                a.shape = "hold"
            } else {
                a.shape = m[2].hasSuffix("推近") ? "push" : "pull"
                a.value = Double(m[3]) ?? 12
            }
        } else if let m = StudioPhrases.match(#"单镜构图\s+"# + shot + #"\s+(移到中心|固定中心)\s*"# + n + #"\s*[,，]\s*"# + n + #"\s+倍率\s*"# + n,s),
                  let index = Double(m[1]), let x = Double(m[3]), let y = Double(m[4]), let z = Double(m[5]) {
            a.shape = m[2] == "固定中心" ? "compose" : "move"
            a.from = index; a.x = x; a.y = y; a.value = z
        } else if let m = StudioPhrases.match(#"单镜构图\s+"# + shot + #"\s+起点中心\s*"# + n + #"\s*[,，]\s*"# + n + #"\s+倍率\s*"# + n + #"\s+终点中心\s*"# + n + #"\s*[,，]\s*"# + n + #"\s+倍率\s*"# + n,s),
                  let index = Double(m[1]), let sx = Double(m[2]), let sy = Double(m[3]), let sz = Double(m[4]),
                  let ex = Double(m[5]), let ey = Double(m[6]), let ez = Double(m[7]) {
            a.shape = "path"; a.from = index
            a.moveX = sx; a.moveY = sy; a.size = sz; a.x = ex; a.y = ey; a.value = ez
        } else if let m = StudioPhrases.match(#"单镜构图\s+"# + shot + #"\s+(自动适配|自动跟拍|平滑跟拍|加密平滑跟拍)\s+([^\s；;:：]{1,400})\s+边距\s*([0-9]{1,4})"#,s),
                  let index = Double(m[1]), let margin = Double(m[4]) {
            switch m[2] {
            case "加密平滑跟拍": a.shape = "denseSmoothFollow"
            case "平滑跟拍": a.shape = "smoothFollow"
            case "自动跟拍": a.shape = "follow"
            default: a.shape = "fit"
            }
            a.from = index; a.switchTo = m[3].replacingOccurrences(of:"，",with:","); a.value = margin
        } else { return nil }
        return Self().valid(a) ? a : nil
    }
    func valid(_ a:ActionSpec) -> Bool {
        guard StudioSuite.integer(a.from,1...99) else { return false }
        var c = ActionSpec(); c.preset = rawValue; c.target = "camera"
        c.shape = a.shape; c.from = a.from
        switch a.shape {
        case "push","pull":
            guard StudioSuite.integer(a.value,1...80) else { return false }
            c.value = a.value
        case "move","compose","path":
            guard (1...6).contains(a.value), (0...8192).contains(a.x), (0...8192).contains(a.y) else { return false }
            c.x = a.x; c.y = a.y; c.value = a.value
            if a.shape == "path" {
                guard (1...6).contains(a.size), (0...8192).contains(a.moveX), (0...8192).contains(a.moveY) else { return false }
                c.moveX = a.moveX; c.moveY = a.moveY; c.size = a.size
            }
        case "fit","follow","smoothFollow","denseSmoothFollow":
            guard StudioSuite.integer(a.value,0...4096), Self.fitTargets(a.switchTo) != nil else { return false }
            c.switchTo = a.switchTo; c.value = a.value
        case "hold": break
        default: return false
        }
        return c == a
    }
    static func isFitMode(_ shape:String) -> Bool { ["fit","follow","smoothFollow","denseSmoothFollow"].contains(shape) }
    static func isSmoothMode(_ shape:String) -> Bool { ["smoothFollow","denseSmoothFollow"].contains(shape) }
    static func fitTargets(_ literal:String) -> [String]? {
        guard literal.utf8.count <= 400 else { return nil }
        let names = literal.split(separator:",",omittingEmptySubsequences:false).map(String.init)
        guard (1...4).contains(names.count),Set(names).count == names.count,
              names.allSatisfy({ !$0.isEmpty && $0.utf8.count <= 120 &&
                  $0.rangeOfCharacter(from:.whitespacesAndNewlines.union(.controlCharacters)) == nil &&
                  !$0.contains("/") && !$0.contains("\\") &&
                  $0.rangeOfCharacter(from:CharacterSet(charactersIn:"，；;:：")) == nil }) else { return nil }
        return names
    }
    static func fitLayers(_ literal:String,in p:Project) -> [Layer]? {
        guard let names = fitTargets(literal) else { return nil }
        var layers:[Layer] = [], seen = Set<UUID>()
        for name in names {
            guard let layer = StudioActions.exactLayer(name,in:p),
                  layer.isRenderable || layer.isContainer,
                  seen.insert(layer.id).inserted else { return nil }
            layers.append(layer)
        }
        return layers
    }

    // Each requested root has its own set of drawable descendants. Reject
    // overlapping selections, including a group plus one of its children.
    // Explicit drawable targets remain required on every frame.
    static func fitMembers(_ literal:String,in p:Project) -> [[Layer]]? {
        guard let roots = fitLayers(literal,in:p) else { return nil }
        var result:[[Layer]] = [], seen = Set<UUID>()
        for root in roots {
            let members:[Layer]
            if root.isRenderable {
                members = [root]
            } else {
                let descendants = Set(p.descendants(ofLayer:root.id))
                guard descendants.count <= 256 else { return nil }
                members = p.layers.filter { descendants.contains($0.id) && $0.isRenderable }
            }
            guard !members.isEmpty,members.count <= 64,
                  members.allSatisfy({ seen.insert($0.id).inserted }),seen.count <= 64 else { return nil }
            result.append(members)
        }
        return result
    }
    static func framingBounds(_ id:UUID,pose:Pose) -> Rect? {
        EvaluatedFraming.bounds(id,pose:pose)
    }
    struct Shot {
        let number:Int, first:Int, last:Int
        let begin:Double, end:Double
        let camera:CameraAnimation
        let width:Double, height:Double

        static func starts(_ p:Project) -> [Int]? {
            let c = p.camera
            guard c.useTrackCenter, c.multiplane == nil, c.smartChannels == nil, c.subjectCues == nil,
                  let count = p.frameClock.count(seconds:p.duration), count > 1 else { return nil }
            var frames = [Int]()
            for m in p.markersList.sorted(by:{ $0.time < $1.time }) {
                let s = m.name.trimmingCharacters(in:.whitespacesAndNewlines)
                let prefix = s.prefix { !$0.isWhitespace && $0 != "：" && $0 != ":" }
                if prefix.uppercased() == "CUT" || prefix == "切镜" { return nil }
                guard !prefix.isEmpty, prefix.allSatisfy({ $0.isASCII && $0.isNumber }),
                      s.dropFirst(prefix.count).hasPrefix(" · ") else { continue }
                guard prefix.count <= 2, Int(prefix) == frames.count + 1,
                      let frame = Int(exactly:(m.time*p.frameRate).rounded()),
                      (0..<count).contains(frame), m.time == p.frameClock.seconds(frame),
                      frames.last.map({ frame > $0 }) ?? (frame == 0) else { return nil }
                frames.append(frame)
            }
            guard !frames.isEmpty else { return nil }
            return frames + [count]
        }

        init?(_ number:Int, in p:Project) {
            guard let marks = Self.starts(p), number > 0, number < marks.count else { return nil }
            let first = marks[number-1], last = marks[number]-1
            let begin = p.frameClock.seconds(first), end = p.frameClock.seconds(last)
            guard last > first else { return nil }
            for track in [p.camera.x,p.camera.y,p.camera.zoom] {
                let keys = track.keys
                guard !track.isMuted, !track.isDiscrete, track.modifier == nil,
                      keys.allSatisfy({ $0.motion == nil }),
                      zip(keys,keys.dropFirst()).allSatisfy({ $0.time < $1.time }),
                      let start = keys.firstIndex(where:{ $0.time == begin }),
                      let finish = keys.lastIndex(where:{ $0.time == end }) else { return nil }
                // Removing the final numbered marker leaves the preceding
                // numbers consecutive. An interior step can still be a lost
                // cut: do not overwrite it. A locked shot has only two equal
                // keys with a hold spanning the whole shot, not an inner cut.
                if keys[start..<finish].contains(where:{ $0.easing == .segmentStep }) {
                    guard finish == start+1, keys[start].value == keys[finish].value else { return nil }
                }
                if first > 0 {
                    guard start > 0, keys[start-1].time == p.frameClock.seconds(first-1),
                          keys[start-1].easing == .segmentStep, keys[start-1].curveWindow == nil else { return nil }
                }
                if number+1 < marks.count {
                    guard finish+1 < keys.count, keys[finish+1].time == p.frameClock.seconds(last+1),
                          keys[finish].easing == .segmentStep else { return nil }
                } else if finish+1 < keys.count && keys[finish+1].time < p.duration { return nil }
            }
            self.first = first; self.last = last; self.number = number
            self.begin = begin; self.end = end; camera = p.camera
            width = p.canvasWidth; height = p.canvasHeight
        }

        /// No names or scene descriptions in provider receipts.
        func sample(_ t:Double) -> [Double] {
            [camera.x.value(at:t),camera.y.value(at:t),camera.zoom.value(at:t)]
        }
        var report:String {
            let a = sample(begin), b = sample(end)
            return "第\(number)镜 · 第\(first)–\(last)帧 · 中心 (\(a[0]),\(a[1])) → (\(b[0]),\(b[1])) · 倍率 \(a[2]) → \(b[2])"
        }
        // Largest feasible constant zoom; the centre is restricted to the
        // intersection of the safe-subject and in-canvas viewport intervals.
        static func fitComposition(_ b:Rect,width w:Double,height h:Double,margin m:Double) -> [Double]? {
            guard [b.minX,b.minY,b.maxX,b.maxY,w,h,m].allSatisfy(\.isFinite),
                  !b.isEmpty, m >= 0, w > 2*m, h > 2*m else { return nil }
            let bw = b.maxX-b.minX, bh = b.maxY-b.minY
            guard bw > 0,bh > 0 else { return nil }
            let z = min(6,min((w-2*m)/bw,(h-2*m)/bh))
            // The viewport must stay inside the stage. A smaller zoom
            // cannot rescue a subject that is too close to a stage edge:
            // its world-space margin would only increase.
            let edge = min(min(b.minX,w-b.maxX),min(b.minY,h-b.maxY))
            guard z.isFinite,z >= 1,edge >= 0,edge*z+1e-8 >= m else { return nil }
            let hx = w/(2*z), hy = h/(2*z)
            let sx = (w/2-m)/z, sy = (h/2-m)/z
            let lx = max(hx,b.maxX-sx), ux = min(w-hx,b.minX+sx)
            let ly = max(hy,b.maxY-sy), uy = min(h-hy,b.minY+sy)
            guard lx <= ux+1e-8,ly <= uy+1e-8 else { return nil }
            return [min(ux,max(lx,b.center.x)),min(uy,max(ly,b.center.y)),z]
        }

        private struct FitSample {
            let bounds:[Rect]
            let center:Vec2
            let zoom:Double
        }
        private func fitSamples(_ a:ActionSpec,in p:Project) -> [FitSample]? {
            guard StudioShotFraming.isFitMode(a.shape), StudioShotFraming().valid(a), a.from == Double(number),
                  last-first < (a.shape == "fit" ? 120 : 240),width.isFinite,height.isFinite,width > 2*a.value,height > 2*a.value,
                  let roots = StudioShotFraming.fitLayers(a.switchTo,in:p),
                  let members = StudioShotFraming.fitMembers(a.switchTo,in:p),
                  members.reduce(0,{ $0+$1.count })*(last-first+1) <= 7680,
                  let resolved = try? MemberMask.resolve(p.sortedLayers) else { return nil }
            var byID:[UUID:Layer] = [:]
            for layer in resolved {
                guard byID.updateValue(layer,forKey:layer.id) == nil else { return nil }
            }
            let receivers = members.map { group in group.compactMap { byID[$0.id] } }
            guard zip(members,receivers).allSatisfy({ $0.0.count == $0.1.count }) else { return nil }
            var samples:[FitSample] = []
            for frame in first...last {
                if Task.isCancelled { return nil }
                let pose = Pose(project:p,time:p.frameClock.seconds(frame)), camera = pose.camera
                guard pose.depthPlanes == nil,[camera.center.x,camera.center.y,camera.zoom].allSatisfy(\.isFinite),
                      camera.zoom > 0 else { return nil }
                var boxes:[Rect] = []
                for i in roots.indices {
                    var combined:Rect? = nil
                    for (layer,receiver) in zip(members[i],receivers[i]) {
                        let opacity = pose.effectiveOpacity(receiver)
                        guard opacity.isFinite else { return nil }
                        if opacity <= 0.001 {
                            if roots[i].isRenderable { return nil }
                            // Hidden leaves and inactive switch alternatives do
                            // not contribute; an entirely absent root fails.
                            continue
                        }
                        guard let box = StudioShotFraming.framingBounds(layer.id,pose:pose) else { return nil }
                        combined = combined.map { $0.union(box) } ?? box
                    }
                    guard let combined else { return nil }
                    boxes.append(combined)
                }
                samples.append(FitSample(bounds:boxes,center:camera.center,zoom:max(0.01,camera.zoom)))
            }
            return samples
        }
        func fitCoverage(_ a:ActionSpec,in p:Project) -> (outsideFrames:Int,targetOutsideFrames:[Int])? {
            guard let samples = fitSamples(a,in:p),let first = samples.first else { return nil }
            let m = a.value, epsilon = 1e-6
            var counts = Array(repeating:0,count:first.bounds.count), outside = 0
            for s in samples {
                var bad = false
                for (i,b) in s.bounds.enumerated() {
                    let c = s.center,z = s.zoom
                    if (b.minX-c.x)*z+width/2 < m-epsilon ||
                       (b.maxX-c.x)*z+width/2 > width-m+epsilon ||
                       (b.minY-c.y)*z+height/2 < m-epsilon ||
                       (b.maxY-c.y)*z+height/2 > height-m+epsilon {
                        counts[i] += 1; bad = true
                    }
                }
                if bad { outside += 1 }
            }
            return (outside,counts)
        }
        func fitOutsideCount(_ a:ActionSpec,in p:Project) -> Int? {
            fitCoverage(a,in:p)?.outsideFrames
        }
        // Feasible centre intervals at a constant optical scale. Backward
        // reachability prevents a greedy centre from missing a later target.
        static func followAxis(_ intervals:[(lo:Double,hi:Double)],preferred:[Double],times:[Double],speed:Double) -> [Double]? {
            guard !intervals.isEmpty,intervals.count == preferred.count,intervals.count == times.count,
                  speed.isFinite,speed > 0,
                  intervals.allSatisfy({ $0.lo.isFinite && $0.hi.isFinite && $0.lo <= $0.hi }),
                  preferred.allSatisfy(\.isFinite),times.allSatisfy(\.isFinite),
                  zip(times,times.dropFirst()).allSatisfy({ $0.0 < $0.1 }) else { return nil }
            var reachable = intervals
            if intervals.count > 1 {
                for i in stride(from:intervals.count-2,through:0,by:-1) {
                    let step = speed*(times[i+1]-times[i])
                    let lo = max(intervals[i].lo,reachable[i+1].lo-step)
                    let hi = min(intervals[i].hi,reachable[i+1].hi+step)
                    guard lo <= hi else { return nil }
                    reachable[i] = (lo,hi)
                }
            }
            var result:[Double] = []
            for i in intervals.indices {
                var (lo,hi) = reachable[i]
                if let previous = result.last {
                    let step = speed*(times[i]-times[i-1])
                    lo = max(lo,previous-step); hi = min(hi,previous+step)
                }
                guard lo <= hi else { return nil }
                result.append(min(hi,max(lo,preferred[i])))
            }
            return result
        }
        // Exact feasibility of a constant-velocity line inside every sampled
        // centre interval. For each pair of timestamps eliminate the unknown
        // intercept; intersect the resulting slope bounds with the speed cap.
        // Prefer the smallest absolute slope, then the nearest mean centre.
        static func linearFollowAxis(_ intervals:[(lo:Double,hi:Double)],preferred:[Double],times:[Double],speed:Double) -> [Double]? {
            guard (2...240).contains(intervals.count),intervals.count == preferred.count,intervals.count == times.count,
                  speed.isFinite,speed > 0,
                  intervals.allSatisfy({ $0.lo.isFinite && $0.hi.isFinite && $0.lo <= $0.hi }),
                  preferred.allSatisfy(\.isFinite),times.allSatisfy(\.isFinite),
                  zip(times,times.dropFirst()).allSatisfy({ $0.0 < $0.1 }) else { return nil }
            let origin = times[0], relative = times.map { $0-origin }
            var low = -speed, high = speed
            for i in intervals.indices {
                for j in (i+1)..<intervals.count {
                    let dt = relative[j]-relative[i]
                    guard dt.isFinite,dt > 0 else { return nil }
                    let a = (intervals[j].lo-intervals[i].hi)/dt
                    let b = (intervals[j].hi-intervals[i].lo)/dt
                    guard a.isFinite,b.isFinite else { return nil }
                    low = max(low,a); high = min(high,b)
                    if low > high { return nil }
                }
            }
            let slope = min(high,max(low,0))
            var lo = -Double.infinity, hi = Double.infinity, mean = 0.0
            for i in intervals.indices {
                let offset = slope*relative[i]
                guard offset.isFinite else { return nil }
                lo = max(lo,intervals[i].lo-offset)
                hi = min(hi,intervals[i].hi-offset)
                mean += (preferred[i]-offset)/Double(intervals.count)
            }
            guard lo.isFinite,hi.isFinite,mean.isFinite,lo <= hi+1e-8 else { return nil }
            let intercept = min(hi,max(lo,mean))
            let result = relative.map { intercept+slope*$0 }
            guard result.allSatisfy(\.isFinite),
                  result.indices.allSatisfy({ result[$0] >= intervals[$0].lo-1e-7 && result[$0] <= intervals[$0].hi+1e-7 })
            else { return nil }
            return result
        }
        // Shape-preserving cubic Hermite tangents, shared by adjacent
        // segments. At a reversal or a plateau use zero tangent. The
        // normalized Bezier x handles make time affine in the cubic parameter.
        static func smoothSegments(values:[Double],times:[Double]) -> [(c1:Double,c2:Double)]? {
            guard values.count >= 2,values.count == times.count,
                  values.allSatisfy(\.isFinite),times.allSatisfy(\.isFinite),
                  zip(times,times.dropFirst()).allSatisfy({ $0.0 < $0.1 }) else { return nil }
            var secants: [Double] = []
            secants.reserveCapacity(values.count-1)
            for i in 0..<(values.count-1) {
                let dv: Double = values[i+1] - values[i]
                let dt: Double = times[i+1] - times[i]
                let slope: Double = dv / dt
                guard slope.isFinite else { return nil }
                secants.append(slope)
            }
            var tangents = [secants[0]]
            for i in 1..<secants.count {
                let a = secants[i-1],b = secants[i]
                tangents.append(a*b > 0 ? (a > 0 ? min(a,b) : max(a,b)) : 0)
            }
            tangents.append(secants[secants.count-1])
            var segments:[(c1:Double,c2:Double)] = []
            for i in secants.indices {
                let d = secants[i]
                if d == 0 { segments.append((1.0/3,2.0/3)); continue }
                let c1 = tangents[i]/d/3,c2 = 1-tangents[i+1]/d/3
                guard c1.isFinite,c2.isFinite,0 <= c1,c1 <= c2,c2 <= 1 else { return nil }
                segments.append((c1,c2))
            }
            return segments
        }
        // Convex-hull bounds of the analytic first and second derivatives,
        // in canvas pixels/s and pixels/s², valid between keys as well as
        // on integer frames. Conservative, not sampled peak estimates.
        static func cubicMotionBounds(values:[Double],times:[Double],segments:[(c1:Double,c2:Double)]) -> (speed:Double,acceleration:Double)? {
            guard values.count >= 2,values.count == times.count,segments.count == values.count-1,
                  values.allSatisfy(\.isFinite),times.allSatisfy(\.isFinite) else { return nil }
            var speed = 0.0,acceleration = 0.0
            var previousEnd:Double? = nil
            for i in segments.indices {
                let dt = times[i+1]-times[i],d = values[i+1]-values[i]
                let c = segments[i]
                guard dt.isFinite,dt > 0,c.c1.isFinite,c.c2.isFinite,0 <= c.c1,c.c1 <= c.c2,c.c2 <= 1 else { return nil }
                let v0 = 3*d*c.c1/dt,v1 = 3*d*(c.c2-c.c1)/dt,v2 = 3*d*(1-c.c2)/dt
                guard [v0,v1,v2].allSatisfy(\.isFinite),
                      previousEnd.map({ abs($0-v0) <= 1e-6*max(1,max(abs($0),abs(v0))) }) ?? true else { return nil }
                previousEnd = v2
                speed = max(speed,max(abs(v0),max(abs(v1),abs(v2))))
                acceleration = max(acceleration,2*max(abs(v1-v0),abs(v2-v1))/dt)
            }
            return speed.isFinite && acceleration.isFinite ? (speed,acceleration) : nil
        }
        func smoothMotion(in c:CameraAnimation) -> [Double]? {
            var result:[Double] = []
            for track in [c.x,c.y] {
                let keys = track.keys.filter { (begin...end).contains($0.time) }
                guard keys.count >= 2,keys.last?.easing == .segmentStep else { return nil }
                var segments:[(c1:Double,c2:Double)] = []
                for key in keys.dropLast() {
                    guard key.easing == .bezier,key.curveWindow == nil,
                          let a = key.cp1,let b = key.cp2,a.x == 1.0/3,b.x == 2.0/3 else { return nil }
                    segments.append((a.y,b.y))
                }
                guard let metrics = Self.cubicMotionBounds(values:keys.map(\.value),times:keys.map(\.time),segments:segments) else { return nil }
                result += [metrics.speed,metrics.acceleration]
            }
            return result
        }
        func smoothVerified(in c:CameraAnimation) -> Bool {
            guard let m = smoothMotion(in:c) else { return false }
            return m[0] <= width*1.5+1e-6 && m[1] <= width*8+1e-6 &&
                   m[2] <= height*1.5+1e-6 && m[3] <= height*8+1e-6
        }
        /// Add keys only inside the explicitly selected protected shot.
        /// Deterministic IDs allow the Agent to independently replay and compare
        /// the exact native transaction. Existing authored IDs and labels survive.
        private func denseCamera(in p:Project) -> CameraAnimation? {
            let clock = p.frameClock
            let frames = first...last
            let times = frames.map { clock.seconds($0) }
            let allowed = Set(times)
            var used = Set((camera.x.keys + camera.y.keys + camera.zoom.keys).map(\.id))
            func densify(_ track:inout Track) -> Bool {
                let source = track
                let inside = source.keys.filter { (begin...end).contains($0.time) }
                guard let seed = inside.first?.id,inside.allSatisfy({ allowed.contains($0.time) }) else { return false }
                let existing = Set(inside.map(\.time))
                for (frame,time) in zip(frames,times) where !existing.contains(time) {
                    // Mix the absolute frame into the final four UUID bytes;
                    // a collision with any existing camera key fails closed.
                    let u = seed.uuid
                    let n = UInt32(frame) &+ 1
                    let id = UUID(uuid:(u.0,u.1,u.2,u.3,u.4,u.5,u.6,u.7,u.8,u.9,u.10,u.11,
                        u.12 ^ UInt8(truncatingIfNeeded:n >> 24),u.13 ^ UInt8(truncatingIfNeeded:n >> 16),
                        u.14 ^ UInt8(truncatingIfNeeded:n >> 8),u.15 ^ UInt8(truncatingIfNeeded:n)))
                    guard used.insert(id).inserted else { return false }
                    let value = source.value(at:time)
                    guard value.isFinite else { return false }
                    track.keys.append(Keyframe(id:id,time:time,value:value,easing:.linear))
                }
                track.keys.sort { $0.time < $1.time }
                return true
            }
            var result = camera
            guard densify(&result.x),densify(&result.y),densify(&result.zoom) else { return nil }
            return result
        }
        private func followCamera(_ samples:[FitSample],margin:Double,smooth:Bool,dense:Bool,in p:Project) -> CameraAnimation? {
            // Legacy modes retain synchronized frame-aligned authored knots.
            // Only the explicit dense mode adds keys; no authored subframes
            // are removed or silently quantized.
            let base:CameraAnimation
            if dense {
                guard let expanded = denseCamera(in:p) else { return nil }
                base = expanded
            } else { base = camera }
            let times = base.x.keys.filter { (begin...end).contains($0.time) }.map(\.time)
            guard times.count >= 2,
                  base.y.keys.filter({ (begin...end).contains($0.time) }).map(\.time) == times,
                  base.zoom.keys.filter({ (begin...end).contains($0.time) }).map(\.time) == times else { return nil }
            let clock = p.frameClock
            let frames = times.compactMap { t -> Int? in
                guard let f = Int(exactly:(t*p.frameRate).rounded()),(first...last).contains(f),clock.seconds(f) == t else { return nil }
                return f-first
            }
            guard frames.count == times.count else { return nil }
            var boxes:[Rect] = [], zoom = 6.0, minimumZoom = 1.0
            for sample in samples {
                guard let initial = sample.bounds.first else { return nil }
                let b = sample.bounds.dropFirst().reduce(initial) { $0.union($1) }
                guard let composition = Self.fitComposition(b,width:width,height:height,margin:margin) else { return nil }
                zoom = min(zoom,composition[2])
                let edge = min(min(b.minX,width-b.maxX),min(b.minY,height-b.maxY))
                if margin > 0 {
                    guard edge > 0 else { return nil }
                    minimumZoom = max(minimumZoom,margin/edge)
                }
                boxes.append(b)
            }
            guard zoom >= minimumZoom,zoom >= 1,zoom.isFinite else { return nil }
            let frameTimes = (first...last).map { clock.seconds($0) }
            // Wider alternate scales may allow gentler trajectories without
            // moving the protected cut or adding keys. Legacy follow keeps
            // its original single-scale behavior.
            let scales = smooth ? [zoom,max(minimumZoom,zoom*0.8),max(minimumZoom,zoom*0.6),minimumZoom] : [zoom]
            var tried = Set<Double>()
            for z in scales where tried.insert(z).inserted {
                if Task.isCancelled { return nil }
                let hx = width/(2*z),hy = height/(2*z)
                let sx = (width/2-margin)/z,sy = (height/2-margin)/z
                let xIntervals = boxes.map { b in (lo:max(hx,b.maxX-sx),hi:min(width-hx,b.minX+sx)) }
                let yIntervals = boxes.map { b in (lo:max(hy,b.maxY-sy),hi:min(height-hy,b.minY+sy)) }
                let px = boxes.map { $0.center.x },py = boxes.map { $0.center.y }
                guard let x = Self.followAxis(xIntervals,preferred:px,times:frameTimes,speed:width*1.5),
                      let y = Self.followAxis(yIntervals,preferred:py,times:frameTimes,speed:height*1.5) else { continue }
                // Try the established subject-centred trajectory first. If it
                // fails cubic limits or sparse-key coverage, try constant-
                // velocity alternatives on either or both axes at this scale.
                var candidates = [(x,y)]
                if smooth {
                    let lx = Self.linearFollowAxis(xIntervals,preferred:px,times:frameTimes,speed:width*1.5)
                    let ly = Self.linearFollowAxis(yIntervals,preferred:py,times:frameTimes,speed:height*1.5)
                    if let lx,let ly { candidates.append((lx,ly)) }
                    if let lx { candidates.append((lx,y)) }
                    if let ly { candidates.append((x,ly)) }
                }
                for (cx,cy) in candidates {
                    if Task.isCancelled { return nil }
                    var result = base
                    func write(_ track:inout Track,_ values:[Double],segments:[(c1:Double,c2:Double)]? = nil) {
                        var j = 0
                        for i in track.keys.indices where (begin...end).contains(track.keys[i].time) {
                            track.keys[i].value = values[frames[j]]
                            track.keys[i].curveWindow = nil; track.keys[i].cp1 = nil; track.keys[i].cp2 = nil
                            if j == frames.count-1 { track.keys[i].easing = .segmentStep }
                            else if let segments {
                                track.keys[i].easing = .bezier
                                track.keys[i].cp1 = Vec2(1.0/3,segments[j].c1)
                                track.keys[i].cp2 = Vec2(2.0/3,segments[j].c2)
                            } else { track.keys[i].easing = .linear }
                            j += 1
                        }
                    }
                    if smooth {
                        guard let xs = Self.smoothSegments(values:frames.map { cx[$0] },times:times),
                              let ys = Self.smoothSegments(values:frames.map { cy[$0] },times:times) else { continue }
                        write(&result.x,cx,segments:xs); write(&result.y,cy,segments:ys)
                    } else { write(&result.x,cx); write(&result.y,cy) }
                    write(&result.zoom,Array(repeating:z,count:samples.count))
                    if smooth && !smoothVerified(in:result) { continue }
                    // Both modes must verify the actual authored sparse curve
                    // before accepting a candidate, not only its selected knots.
                    let safe = frameTimes.indices.allSatisfy { i in
                        let x = result.x.value(at:frameTimes[i]),y = result.y.value(at:frameTimes[i])
                        return x >= xIntervals[i].lo-1e-7 && x <= xIntervals[i].hi+1e-7 &&
                               y >= yIntervals[i].lo-1e-7 && y <= yIntervals[i].hi+1e-7
                    }
                    guard safe else { continue }
                    return result
                }
            }
            return nil
        }
        func replacement(_ a:ActionSpec,in p:Project) -> CameraAnimation? {
            guard StudioShotFraming.isFitMode(a.shape) else { return replacement(a) }
            guard let samples = fitSamples(a,in:p),let first = samples.first?.bounds.first else { return nil }
            if a.shape != "fit" {
                guard let camera = followCamera(samples,margin:a.value,smooth:StudioShotFraming.isSmoothMode(a.shape),dense:a.shape == "denseSmoothFollow",in:p) else { return nil }
                var candidate = p; candidate.camera = camera
                guard fitOutsideCount(a,in:candidate) == 0 else { return nil }
                return camera
            }
            let bounds = samples.flatMap(\.bounds).reduce(first) { $0.union($1) }
            guard let composition = Self.fitComposition(bounds,width:width,height:height,margin:a.value) else { return nil }
            var compose = a; compose.shape = "compose"; compose.switchTo = ""
            compose.x = composition[0]; compose.y = composition[1]; compose.value = composition[2]
            guard let camera = replacement(compose) else { return nil }
            var candidate = p; candidate.camera = camera
            guard fitOutsideCount(a,in:candidate) == 0 else { return nil }
            return camera
        }
        func replacement(_ a:ActionSpec) -> CameraAnimation? {
            guard StudioShotFraming().valid(a), a.from == Double(number),!StudioShotFraming.isFitMode(a.shape) else { return nil }
            var start = sample(begin), finish = sample(end)
            switch a.shape {
            case "push": finish = start; finish[2] *= 1+a.value/100
            case "pull": start = finish; start[2] *= 1+a.value/100
            case "move": finish = [a.x,a.y,a.value]
            case "compose": start = [a.x,a.y,a.value]; finish = start
            case "path": start = [a.moveX,a.moveY,a.size]; finish = [a.x,a.y,a.value]
            default: finish = start
            }
            // 1/z is convex. One common monotone progress curve for all
            // channels keeps the viewport inside the canvas between endpoints.
            for point in [start,finish] {
                let z = point[2]
                guard (1...6).contains(z), min(point[0],width-point[0])+1e-7 >= width/(2*z),
                      min(point[1],height-point[1])+1e-7 >= height/(2*z) else { return nil }
            }
            var result = camera
            // Preserve every key ID, time and editorial label. Each existing
            // interval samples a slice of one eased path; never restart an ease
            // on each frame of an already densely keyed conversation.
            func replace(_ track:inout Track, _ index:Int) {
                for i in track.keys.indices {
                    let time = track.keys[i].time
                    guard begin <= time && time <= end else { continue }
                    let phase = (time-begin)/(end-begin)
                    let u = Easing.segmentSmooth.apply(phase)
                    let value = time == end ? finish[index] : start[index]+(finish[index]-start[index])*u
                    var key = track.keys[i]
                    key.value = value; key.cp1 = nil; key.cp2 = nil
                    key.easing = time == end ? .segmentStep : .segmentSmooth
                    key.curveWindow = time == end ? nil : Vec2(phase,(track.keys[i+1].time-begin)/(end-begin))
                    track.keys[i] = key
                }
            }
            replace(&result.x,0); replace(&result.y,1); replace(&result.zoom,2)
            return result
        }
    }
    func apply(_ a:ActionSpec, at t:Double, in p:inout Project) -> (end:Double,status:String) {
        guard valid(a), t.isFinite, t >= 0, t <= p.duration,
              let shot = Shot(Int(a.from),in:p), let camera = shot.replacement(a,in:p) else { return (t,"bad " + rawValue) }
        guard camera != p.camera else { return (t,"bad unchanged edit") }
        var draft = p; draft.camera = camera
        guard (try? ProjectFile.validate(draft)) != nil, let next = Shot(shot.number,in:draft) else { return (t,"bad " + rawValue) }
        p = draft
        return (t,next.report + (StudioShotFraming.isFitMode(a.shape) ? "。指定主体逐帧求值几何边界均在安全框内（非像素验证）。" : "。仅重写本镜的平面相机曲线。角色、台词和剪辑点不变，请检查主体是否出框。"))
    }
    func detail(_ a:ActionSpec,result:String) -> String { result }
}

/// The film-master cut stays anchored to the original sound source. The
/// candidate only overrides the picture. No picker, file lookup or import.
struct StudioMasterPicture: StudioOperation {
    static let id = "master_picture"
    static let example = "母片换画面 镜2 源1 入24帧"
    static let help = "请单独说「母片换画面 镜2 源1 入24帧」。镜号从 1 起，源号使用已授权并导入母时间轴的工程（0 是当前工程），源入点从第 0 帧起。只换画面，原声音与片长不变。"
    let rawValue = Self.id
    let title = "母片只换画面"
    let spec = "Standalone, exact literal 母片换画面 镜2 源1 入24帧. target=master. from=ONE-based existing master cut (NOT director marker), to=staged candidate source (0 is current), x=zero-based source in-frame. Inspect inspect_master_picture with matching shot and candidate before and after. Preserve cut length/position, original sound incl. J/L handles, fades and adjacent edits. Never import or read another file."
    let requiredNumbers:[ActionSpec.CodingKeys] = [.from,.to,.x]
    func timed(_ mode:String) -> Bool { false }
    func requiresExactRequest(_ a:ActionSpec) -> Bool { true }
    static func claims(_ s:String) -> Bool {
        s.filter { !$0.isWhitespace }.hasPrefix("母片换画面")
    }
    static func command(_ prompt:String) -> ActionSpec? {
        guard prompt.utf8.count <= 512 else { return nil }
        let s = prompt.trimmingCharacters(in:.whitespacesAndNewlines.union(CharacterSet(charactersIn:"。！？!?")))
        guard let m = StudioPhrases.match(#"母片换画面\s+镜\s*([1-9][0-9]{0,3})\s+源\s*(0|[1-9][0-9]?)\s+入\s*(0|[1-9][0-9]{0,5})\s*帧?"#,s),
              let shot = Double(m[1]), let source = Double(m[2]), let start = Double(m[3]) else { return nil }
        var a = ActionSpec(); a.preset = id; a.target = "master"; a.from = shot; a.to = source; a.x = start
        return Self().valid(a) ? a : nil
    }
    func valid(_ a:ActionSpec) -> Bool {
        guard StudioSuite.integer(a.from,1...FilmMaster.maxCuts),
              StudioSuite.integer(a.to,0...FilmMaster.maxSources),
              StudioSuite.integer(a.x,0...(FrameClock.maxProductionFrames-1)) else { return false }
        var exact = ActionSpec(); exact.preset = rawValue; exact.target = "master"
        exact.from = a.from; exact.to = a.to; exact.x = a.x
        return a == exact
    }
    func prerequisite(in p:Project) -> String? {
        p.filmMaster?.cuts.isEmpty == false ? nil : "needs_master_cut"
    }

    struct Row {
        let shot:Int, start:Int
        let cut:FilmMaster.Cut
        init?(_ shot:Int,in p:Project) {
            guard let m = p.filmMaster, (1...FilmMaster.maxCuts).contains(shot),
                  m.cuts.indices.contains(shot-1) else { return nil }
            self.shot = shot; cut = m.cuts[shot-1]
            start = m.cuts.prefix(shot-1).reduce(0) { $0+$1.count }
        }
        var text:String {
            "镜\(shot) · 母片第\(start)–\(start+cut.count-1)帧 · 画面源\(cut.pictureSource) 入点\(cut.pictureStart) · 声音源\(cut.soundSource) 入点\(cut.soundStart)，增益\(cut.gain)，先入/延出\(cut.lead)/\(cut.tail)，淡入/淡出\(cut.fadeIn)/\(cut.fadeOut)"
        }
    }
    func apply(_ a:ActionSpec, at t:Double, in p:inout Project) -> (end:Double,status:String) {
        guard valid(a), let old = Row(Int(a.from),in:p) else { return (t,"bad " + rawValue) }
        var draft = p
        do {
            try draft.masterReplacePicture(at:Int(a.from)-1,source:Int(a.to),start:Int(a.x))
            // Embedded data may have become invalid in a separately imported
            // document even though the cached source metadata still matches.
            // Check the exact candidate through the export reader before approval.
            _ = try FilmMaster.picture(project:draft,frame:old.start)
            try ProjectFile.validate(draft)
        } catch { return (t,"bad " + rawValue) }
        guard let row = Row(old.shot,in:draft) else { return (t,"bad " + rawValue) }
        p = draft
        return (t,row.text + "。只替换本镜画面，保留所有剪辑点和原有音轨。")
    }
    func detail(_ a:ActionSpec,result:String) -> String { result }
}

/// Picture, base timing, scene, gain and fade keys are never rewritten.
struct StudioMasterSoundTake: StudioOperation {
    static let id = "master_sound_take"
    static let example = "母片换声音 镜2 源1 入24帧"
    static let help = "请单独说「母片换声音 镜2 源1 入24帧」。镜号从 1 起，源号使用已导入并带已发布音轨的同规格工程（0 是当前工程），源入点从第 0 帧起。请保留足够的先入、延出余量。只换声音，画面与片长不变。"
    let rawValue = Self.id
    let title = "母片只换声音"
    let spec = "Standalone exact 母片换声音 镜2 源1 入24帧. target=master; from=ONE-based master cut; to=already staged audible candidate (0=current); x=zero-based sound in-frame. inspect_master_sound_take same shot and candidate before and after. Preserve the picture and cut length/position, mix gain, original J/L handle lengths and fades; refuse short/unaudible sources. Play preview only locally."
    let requiredNumbers:[ActionSpec.CodingKeys] = [.from,.to,.x]
    func timed(_ mode:String) -> Bool { false }
    func requiresExactRequest(_ a:ActionSpec) -> Bool { true }
    static func claims(_ prompt:String) -> Bool {
        prompt.filter { !$0.isWhitespace }.hasPrefix("母片换声音")
    }
    static func command(_ prompt:String) -> ActionSpec? {
        guard prompt.utf8.count <= 512 else { return nil }
        let text = prompt.trimmingCharacters(in:.whitespacesAndNewlines.union(CharacterSet(charactersIn:"。！？!?")))
        guard let m = StudioPhrases.match(#"母片换声音\s+镜\s*([1-9][0-9]{0,3})\s+源\s*(0|[1-9][0-9]?)\s+入\s*(0|[1-9][0-9]{0,5})\s*帧?"#,text),
              let cut = Double(m[1]), let source = Double(m[2]), let frame = Double(m[3]) else { return nil }
        var a = ActionSpec(); a.preset = id; a.target = "master"; a.from = cut; a.to = source; a.x = frame
        return Self().valid(a) ? a : nil
    }
    func valid(_ a:ActionSpec) -> Bool {
        guard StudioSuite.integer(a.from,1...FilmMaster.maxCuts),
              StudioSuite.integer(a.to,0...FilmMaster.maxSources),
              StudioSuite.integer(a.x,0...(FrameClock.maxProductionFrames-1)) else { return false }
        var exact = ActionSpec(); exact.preset = rawValue; exact.target = "master"
        exact.from = a.from; exact.to = a.to; exact.x = a.x
        return exact == a
    }
    func prerequisite(in p:Project) -> String? {
        p.filmMaster?.cuts.isEmpty == false ? nil : "needs_master_cut"
    }
    func apply(_ a:ActionSpec, at time:Double, in p:inout Project) -> (end:Double,status:String) {
        guard valid(a), StudioMasterPicture.Row(Int(a.from),in:p) != nil else { return (time,"bad "+rawValue) }
        var draft = p
        do {
            let capacity = try FilmMaster.soundCapacity(Int(a.to),in:p)
            try draft.masterReplaceSound(at:Int(a.from)-1,source:Int(a.to),start:Int(a.x),limit:capacity)
            guard let row = StudioMasterPicture.Row(Int(a.from),in:draft) else { return (time,"bad "+rawValue) }
            try ProjectFile.validate(draft)
            p = draft
            return (time,row.text+"。只替换本镜的声音，原有画面、跨镜长度与淡入淡出不变。")
        } catch { return (time,"bad "+rawValue) }
    }
    func detail(_ a:ActionSpec,result:String) -> String { result }
}

/// Move both sides of one master cut without rippling the rest of the reel.
struct StudioMasterRoll: StudioOperation {
    static let id = "master_roll"
    static let example = "母片滚动切点 镜2 后移6帧"
    static let help = "请单独说「母片滚动切点 镜2 后移6帧」或「母片滚动切点 镜2 前移6帧」。镜2表示镜2与镜3之间的切点；正数延长左镜，负数缩短左镜。每次1–1200帧，保留总片长、原声画取景及跨镜长度。"
    let rawValue = Self.id
    let title = "母片滚动切点"
    let spec = "Standalone literal 母片滚动切点 镜2 后移6帧. target=master; from=ONE-based left cut, x=signed integer delta ±1..1200 frames; 后移 positive, 前移 negative. inspect_master_roll same left shot before and after. Roll both sides without ripple. Preserve every other cut, source IDs, absolute A/V phase, fade/J/L lengths and reel duration. Refuse exhausted source handles."
    let requiredNumbers:[ActionSpec.CodingKeys] = [.from,.x]
    func timed(_ mode:String) -> Bool { false }
    func requiresExactRequest(_ a:ActionSpec) -> Bool { true }
    static func claims(_ p:String) -> Bool {
        p.filter { !$0.isWhitespace }.hasPrefix("母片滚动切点")
    }
    static func command(_ prompt:String) -> ActionSpec? {
        guard prompt.utf8.count <= 512 else { return nil }
        let text = prompt.trimmingCharacters(in:.whitespacesAndNewlines.union(CharacterSet(charactersIn:"。！？!?")))
        guard let m = StudioPhrases.match(#"母片滚动切点\s+镜\s*([1-9][0-9]{0,3})\s+(前移|后移)\s*([1-9][0-9]{0,3})\s*帧"#,text),
              let cut = Double(m[1]), let delta = Double(m[3]) else { return nil }
        var a = ActionSpec(); a.preset = id; a.target = "master"; a.from = cut; a.x = m[2] == "后移" ? delta : -delta
        return Self().valid(a) ? a : nil
    }
    func valid(_ a:ActionSpec) -> Bool {
        guard StudioSuite.integer(a.from,1...(FilmMaster.maxCuts-1)),
              StudioSuite.integer(a.x,-1200...1200), a.x != 0 else { return false }
        var exact = ActionSpec(); exact.preset = rawValue; exact.target = "master"; exact.from = a.from; exact.x = a.x
        return exact == a
    }
    func prerequisite(in p:Project) -> String? {
        (p.filmMaster?.cuts.count ?? 0) >= 2 ? nil : "needs_adjacent_master_cuts"
    }
    struct Boundary {
        let left:StudioMasterPicture.Row, right:StudioMasterPicture.Row
        init?(_ shot:Int,in p:Project) {
            guard (1..<FilmMaster.maxCuts).contains(shot), let a = StudioMasterPicture.Row(shot,in:p),
                  let b = StudioMasterPicture.Row(shot+1,in:p) else { return nil }
            left = a; right = b
        }
        var text:String {
            "镜\(left.shot)/\(right.shot) 切点：母片第\(right.start)帧切入右镜。\n"+left.text+"\n"+right.text
        }
    }

    func apply(_ a:ActionSpec, at time:Double, in p:inout Project) -> (end:Double,status:String) {
        guard valid(a), let old = Boundary(Int(a.from),in:p) else { return (time,"bad "+rawValue) }
        var draft = p
        do {
            try draft.masterRoll(after:Int(a.from)-1,by:Int(a.x))
            guard let next = Boundary(Int(a.from),in:draft), let m = draft.filmMaster else { return (time,"bad "+rawValue) }
            var caps = [Int:Int]()
            for c in [next.left.cut,next.right.cut] where c.gain > 0 {
                let id = c.soundSource
                if id == 0 ? draft.audio == nil : !m.sources[id-1].hasAudio { continue }
                let end = try caps[id] ?? FilmMaster.soundCapacity(id,in:draft)
                caps[id] = end
                guard c.soundStart+c.count+c.tail <= end else { return (time,"bad "+rawValue) }
            }
            try ProjectFile.validate(draft)
            p = draft
            return (time,"切点第\(old.right.start)帧 → 第\(next.right.start)帧。总片长、其他切点和两侧声画源保持不变；原跨镜与淡入淡出长度随新边界。")
        } catch { return (time,"bad "+rawValue) }
    }
    func detail(_ a:ActionSpec,result:String) -> String { result }
}

/// A three-cut slide is distinct from moving an item in the list or rolling
/// one boundary. The center travels with its source, not its neighbors' phase.
struct StudioMasterSlide: StudioOperation {
    static let id = "master_slide"
    static let example = "母片滑移镜头 镜2 后移6帧"
    static let help = "请单独说「母片滑移镜头 镜2 后移6帧」或「母片滑移镜头 镜2 前移6帧」。镜2是整段移动的中间镜头，须有前后两镜；每次1–1200帧，保留中间镜头声画入点、片长及母片总时长。"
    let rawValue = Self.id
    let title = "母片滑移镜头"
    let spec = "Exact literal 母片滑移镜头 镜2 后移6帧. target=master; from=ONE-based MIDDLE cut (not boundary); x=signed frame delta ±1..1200 (later positive). inspect_master_slide same shot before/after. Move the middle shot intact; adjust both neighbors with locked absolute source phase. Keep outer boundaries, all other edits, source references and J/L/fade lengths. Refuse exhausted handles. Review only."
    let requiredNumbers:[ActionSpec.CodingKeys] = [.from,.x]
    func timed(_ mode:String) -> Bool { false }
    func requiresExactRequest(_ a:ActionSpec) -> Bool { true }
    static func claims(_ text:String) -> Bool {
        text.filter { !$0.isWhitespace }.hasPrefix("母片滑移镜头")
    }
    static func command(_ prompt:String) -> ActionSpec? {
        guard prompt.utf8.count <= 512 else { return nil }
        let text = prompt.trimmingCharacters(in:.whitespacesAndNewlines.union(CharacterSet(charactersIn:"。！？!?")))
        guard let m = StudioPhrases.match(#"母片滑移镜头\s+镜\s*([1-9][0-9]{0,3})\s+(前移|后移)\s*([1-9][0-9]{0,3})\s*帧"#,text),
              let cut = Double(m[1]), let offset = Double(m[3]) else { return nil }
        var a = ActionSpec(); a.preset = id; a.target = "master"; a.from = cut; a.x = m[2] == "后移" ? offset : -offset
        return Self().valid(a) ? a : nil
    }
    func valid(_ a:ActionSpec) -> Bool {
        guard StudioSuite.integer(a.from,2...(FilmMaster.maxCuts-1)),
              StudioSuite.integer(a.x,-1200...1200), a.x != 0 else { return false }
        var expected = ActionSpec(); expected.preset = rawValue; expected.target = "master"
        expected.from = a.from; expected.x = a.x
        return expected == a
    }
    func prerequisite(in p:Project) -> String? {
        (p.filmMaster?.cuts.count ?? 0) >= 3 ? nil : "needs_three_master_cuts"
    }
    struct Window {
        let left:StudioMasterPicture.Row, middle:StudioMasterPicture.Row, right:StudioMasterPicture.Row
        init?(_ shot:Int,in p:Project) {
            guard (2..<FilmMaster.maxCuts).contains(shot),
                  let a = StudioMasterPicture.Row(shot-1,in:p), let b = StudioMasterPicture.Row(shot,in:p),
                  let c = StudioMasterPicture.Row(shot+1,in:p) else { return nil }
            left = a; middle = b; right = c
        }
        var text:String {
            "镜\(middle.shot) 左右切点：第\(middle.start)帧 / 第\(right.start)帧。\n" +
              middle.text + "\n前一镜：" + left.text + "\n后一镜：" + right.text
        }
    }
    func apply(_ a:ActionSpec,at time:Double,in p:inout Project) -> (end:Double,status:String) {
        guard valid(a), let old = Window(Int(a.from),in:p) else { return (time,"bad "+rawValue) }
        var draft = p
        do {
            try draft.masterSlide(at:Int(a.from)-1,by:Int(a.x))
            guard let next = Window(Int(a.from),in:draft), let m = draft.filmMaster else { return (time,"bad "+rawValue) }
            var capacity = [Int:Int]()
            // A formerly padded legacy look must not silently extend into
            // missing samples. Check real published sources on both sides.
            for row in [next.left,next.middle,next.right] where row.cut.gain > 0 {
                let cut = row.cut, id = cut.soundSource
                if id == 0 ? draft.audio == nil : !m.sources[id-1].hasAudio { continue }
                let limit = try capacity[id] ?? FilmMaster.soundCapacity(id,in:draft)
                capacity[id] = limit
                guard cut.soundStart+cut.count+cut.tail <= limit else { return (time,"bad "+rawValue) }
            }
            try ProjectFile.validate(draft)
            p = draft
            return (time,"镜\(old.middle.shot)的两端切点 \(old.middle.start)/\(old.right.start) → \(next.middle.start)/\(next.right.start)。镜头本身的声画取景、时长和总片长不变，只调整相邻两镜；保留原有跨镜及淡化长度。")
        } catch { return (time,"bad "+rawValue) }
    }
    func detail(_ a:ActionSpec,result:String) -> String { result }
}

/// A linked slip changes which portion of the same source is played in
/// a fixed slot. It must not be implemented as a reorder, slide or two edits.
struct StudioMasterSlip: StudioOperation {
    static let id = "master_slip"
    static let example = "母片滑动素材 镜2 后移6帧"
    static let help = "请单独说「母片滑动素材 镜2 后移6帧」或「母片滑动素材 镜2 前移6帧」。每次1–1200帧。只改变镜内声画源入点，不移动剪辑点。用「检查母片滑动 镜2」确认前后余量。"
    let rawValue = Self.id
    let title = "母片滑动素材"
    let spec = "Exact standalone 母片滑动素材 镜2 后移6帧. target=master; from=ONE-based cut; x=signed source delta ±1..1200 (later source positive). inspect_master_slip same shot before/after. Both picture and sound advance by x; fixed cut positions, durations, J/L lengths and fades. Review only; never slide the shot."
    let requiredNumbers:[ActionSpec.CodingKeys] = [.from,.x]
    func timed(_ mode:String) -> Bool { false }
    func requiresExactRequest(_ a:ActionSpec) -> Bool { true }
    static func claims(_ text:String) -> Bool {
        text.filter { !$0.isWhitespace }.hasPrefix("母片滑动素材")
    }
    static func command(_ prompt:String) -> ActionSpec? {
        guard prompt.utf8.count <= 512 else { return nil }
        let text = prompt.trimmingCharacters(in:.whitespacesAndNewlines.union(CharacterSet(charactersIn:"。！？!?")))
        guard let m = StudioPhrases.match(#"母片滑动素材\s+镜\s*([1-9][0-9]{0,3})\s+(前移|后移)\s*([1-9][0-9]{0,3})\s*帧"#,text),
              let cut = Double(m[1]), let offset = Double(m[3]) else { return nil }
        var a = ActionSpec(); a.preset = id; a.target = "master"; a.from = cut; a.x = m[2] == "后移" ? offset : -offset
        return Self().valid(a) ? a : nil
    }
    func valid(_ a:ActionSpec) -> Bool {
        guard StudioSuite.integer(a.from,1...FilmMaster.maxCuts),
              StudioSuite.integer(a.x,-1200...1200), a.x != 0 else { return false }
        var expected = ActionSpec(); expected.preset = rawValue; expected.target = "master"
        expected.from = a.from; expected.x = a.x
        return expected == a
    }
    func prerequisite(in p:Project) -> String? {
        p.filmMaster?.cuts.isEmpty == false ? nil : "needs_master_cut"
    }
    func apply(_ a:ActionSpec,at time:Double,in p:inout Project) -> (end:Double,status:String) {
        guard valid(a), let old = StudioMasterPicture.Row(Int(a.from),in:p) else { return (time,"bad "+rawValue) }
        var draft = p
        do {
            try draft.masterSlip(at:old.shot-1,by:Int(a.x))
            try ProjectFile.validate(draft)
            guard let next = StudioMasterPicture.Row(old.shot,in:draft) else { return (time,"bad "+rawValue) }
            p = draft
            return (time,"镜\(old.shot) 画面入点 \(old.cut.pictureStart) → \(next.cut.pictureStart)，声音入点 \(old.cut.soundStart) → \(next.cut.soundStart)。声画一起滑动；切点、镜长、先入/延出和其他镜头不动。")
        } catch { return (time,"bad "+rawValue) }
    }
    func detail(_ a:ActionSpec,result:String) -> String { result }
}

/// Master extract is a single, literal ripple-delete transaction. It
/// cannot be emulated by multiple trims, source deletes, or one remove-cut.
struct StudioMasterExtract: StudioOperation {
    static let id = "master_extract"
    static let example = "母片波纹删除 31–40帧"
    static let help = "请单独说「母片波纹删除 31–40帧」。使用母片第0帧起算，包含首尾，至少保留一帧。先「检查母片波纹 31–40帧」核对。不能切掉保留区仍在使用的跨镜声音或淡化。"
    let rawValue = Self.id
    let title = "母片波纹删除"
    let spec = "Exact standalone 母片波纹删除 31–40帧. target=master, from=first and to=last, both inclusive zero-based MASTER frames. Read inspect_master_extract with exactly this first and last before/after. Delete only this contiguous time window, close the gap, preserve the surrounding source phases and all source media. Refuse any audible outside-span fade/J/L damage. Review required."
    let requiredNumbers:[ActionSpec.CodingKeys] = [.from,.to]
    func timed(_ mode:String) -> Bool { false }
    func requiresExactRequest(_ a:ActionSpec) -> Bool { true }
    static func claims(_ text:String) -> Bool {
        text.filter { !$0.isWhitespace }.hasPrefix("母片波纹删除")
    }
    static func framePair(_ prompt:String,prefix:String) -> (first:Int,last:Int)? {
        guard prompt.utf8.count <= 512 else { return nil }
        let t = prompt.trimmingCharacters(in:.whitespacesAndNewlines.union(CharacterSet(charactersIn:"。！？!?")))
        guard let m = StudioPhrases.match(prefix + #"\s+(0|[1-9][0-9]{0,5})\s*(?:–|-|到|至)\s*(0|[1-9][0-9]{0,5})\s*帧"#,t),
              let first = Int(m[1]), let last = Int(m[2]), first <= last,
              last < FrameClock.maxProductionFrames else { return nil }
        return (first,last)
    }
    static func command(_ text:String) -> ActionSpec? {
        guard let (first,last) = framePair(text,prefix:"母片波纹删除") else { return nil }
        var a = ActionSpec(); a.preset = id; a.target = "master"
        a.from = Double(first); a.to = Double(last)
        return a
    }
    func valid(_ a:ActionSpec) -> Bool {
        let frames = 0...(FrameClock.maxProductionFrames-1)
        guard StudioSuite.integer(a.from,frames), StudioSuite.integer(a.to,frames), a.from <= a.to else { return false }
        var expected = ActionSpec(); expected.preset = rawValue; expected.target = "master"
        expected.from = a.from; expected.to = a.to
        return a == expected
    }
    func prerequisite(in p:Project) -> String? {
        (p.filmMaster?.frames ?? 0) > 1 ? nil : "needs_master_cut"
    }
    static func witness(_ master:FilmMaster,at frame:Int) -> [Int] {
        guard let row = master.index(at:frame) else { return [] }
        return [row.cut+1,row.source,row.frame]
    }
    static func read(_ p:Project,range:Range<Int>) -> String {
        guard let master = p.filmMaster, range.upperBound <= master.frames else { return "所选帧段不在母片内。没有改动。" }
        var copy = p
        do {
            try copy.masterExtract(range)
            return "将删除母片第\(range.lowerBound)–\(range.upperBound-1)帧，共\(range.count)帧；\(master.frames) → \(master.frames-range.count)帧。保留所有源。未改动母片。"
        } catch { return "无法安全删除该帧段：" + error.localizedDescription + " 没有改动。" }
    }
    func apply(_ a:ActionSpec,at time:Double,in p:inout Project) -> (end:Double,status:String) {
        guard valid(a), let old = p.filmMaster else { return (time,"bad "+rawValue) }
        let first = Int(a.from), last = Int(a.to)
        var draft = p
        do {
            try draft.masterExtract(first..<(last+1))
            guard let master = draft.filmMaster else { return (time,"bad "+rawValue) }
            for edge in [first-1,first] where (0..<master.frames).contains(edge) {
                _ = try FilmMaster.picture(project:draft,frame:edge)
            }
            try ProjectFile.validate(draft)
            p = draft
            return (time,"删除第\(first)–\(last)帧（\(last-first+1)帧）；母片 \(old.frames) → \(master.frames) 帧。保留全部源；后段整体提前。")
        } catch { return (time,"bad "+rawValue) }
    }
    func detail(_ a:ActionSpec,result:String) -> String { result }
}

/// The held output duration makes overwrite distinct from insert/extract.
/// The source handles must support the entire protected sound/picture take.
struct StudioMasterOverwrite: StudioOperation {
    static let id = "master_overwrite"
    static let example = "母片覆盖声画 31–40帧 源1 入13帧"
    static let help = "请单独说「母片覆盖声画 31–40帧 源1 入13帧」。母片帧和源帧均从0起，含首尾；源必须已导入并且有足够已发布声音。覆盖声画、不改片长；先「检查母片覆盖 31–40帧 源1 入13帧」核对。"
    let rawValue = Self.id
    let title = "母片覆盖声画"
    let spec = "Exact standalone 母片覆盖声画 31–40帧 源1 入13帧. target=master; from and to inclusive zero-based master frames, x=pre-staged audible source, y=source in-frame. Read inspect_master_overwrite with exact first,last,source,start before/after. Replace linked picture and audio only in this range; preserve reel duration, outside phase and published sources. Refuse short samples or outside-span J/L/fade damage. Review only."
    let requiredNumbers:[ActionSpec.CodingKeys] = [.from,.to,.x,.y]
    func timed(_ mode:String) -> Bool { false }
    func requiresExactRequest(_ a:ActionSpec) -> Bool { true }
    static func claims(_ text:String) -> Bool {
        text.filter { !$0.isWhitespace }.hasPrefix("母片覆盖声画")
    }
    static func command(_ prompt:String,prefix:String = "母片覆盖声画") -> ActionSpec? {
        guard prompt.utf8.count <= 512 else { return nil }
        let t = prompt.trimmingCharacters(in:.whitespacesAndNewlines.union(CharacterSet(charactersIn:"。！？!?")))
        guard let m = StudioPhrases.match(prefix + #"\s+(0|[1-9][0-9]{0,5})\s*(?:–|-|到|至)\s*(0|[1-9][0-9]{0,5})\s*帧\s+源\s*(0|[1-9][0-9]?)\s+入\s*(0|[1-9][0-9]{0,5})\s*帧"#,t),
              let first = Double(m[1]), let last = Double(m[2]),
              let source = Double(m[3]), let start = Double(m[4]) else { return nil }
        var a = ActionSpec(); a.preset = id; a.target = "master"
        a.from = first; a.to = last; a.x = source; a.y = start
        return Self().valid(a) ? a : nil
    }
    func valid(_ a:ActionSpec) -> Bool {
        let f = 0...(FrameClock.maxProductionFrames-1)
        guard StudioSuite.integer(a.from,f), StudioSuite.integer(a.to,f), a.from <= a.to,
              StudioSuite.integer(a.x,0...FilmMaster.maxSources), StudioSuite.integer(a.y,f) else { return false }
        var expected = ActionSpec(); expected.preset = rawValue; expected.target = "master"
        expected.from = a.from; expected.to = a.to; expected.x = a.x; expected.y = a.y
        return a == expected
    }
    func prerequisite(in p:Project) -> String? { p.filmMaster?.cuts.isEmpty == false ? nil : "needs_master_cut" }
    static func read(_ a:ActionSpec,in p:Project) -> String {
        var edit = a; edit.preset = id
        edit.shape = ""
        guard Self().valid(edit) else { return help }
        var copy = p
        let first = Int(a.from), last = Int(a.to), source = Int(a.x), start = Int(a.y)
        do {
            try copy.masterOverwrite(first..<(last+1),source:source,start:start)
            return "母片第\(first)–\(last)帧拟换为源\(source)第\(start)–\(start+last-first)帧的声画，片长维持\(copy.filmMaster?.frames ?? 0)帧。尚未改动。"
        } catch { return "无法安全覆盖：" + error.localizedDescription + " 没有改动母片。" }
    }
    func apply(_ a:ActionSpec,at time:Double,in p:inout Project) -> (end:Double,status:String) {
        guard valid(a) else { return (time,"bad "+rawValue) }
        let first = Int(a.from), last = Int(a.to), source = Int(a.x), start = Int(a.y)
        var draft = p
        do {
            try draft.masterOverwrite(first..<(last+1),source:source,start:start)
            try ProjectFile.validate(draft)
            p = draft
            return (time,"母片第\(first)–\(last)帧覆盖为源\(source)第\(start)–\(start+last-first)帧的同步声画；片长和两边源地址不变。")
        } catch { return (time,"bad "+rawValue) }
    }
    func detail(_ a:ActionSpec,result:String) -> String { result }
}

/// Transplant the exact source interval and its interior transitions;
/// neither overwrite its destination nor change the length of the reel.
struct StudioMasterRelocate: StudioOperation {
    static let id = "master_relocate"
    static let example = "母片移段 31–40帧 到第60帧前"
    static let help = "请单独说「母片移段 31–40帧 到第60帧前」。起止帧含首尾，落点按原母片（从0计），可指定原片总帧数表示片尾。不要把选段移到自身或紧邻边界；有跨镜声或淡化挡住切点时拒绝。"
    let rawValue = Self.id
    let title = "母片移段"
    let spec = "Exact standalone 母片移段 31–40帧 到第60帧前. target=master; from/to are inclusive original zero-based frames; x is ORIGINAL insertion boundary (may equal total length). Read inspect_master_relocate(first,last,landing) before and after. Move exact content and internal transitions; no source, timing-length or outside-envelope damage. Review only."
    let requiredNumbers:[ActionSpec.CodingKeys] = [.from,.to,.x]
    func timed(_ mode:String) -> Bool { false }
    func requiresExactRequest(_ a:ActionSpec) -> Bool { true }
    static func claims(_ text:String) -> Bool {
        text.filter { !$0.isWhitespace }.hasPrefix("母片移段")
    }
    static func command(_ prompt:String,prefix:String = "母片移段") -> ActionSpec? {
        guard prompt.utf8.count <= 512 else { return nil }
        let t = prompt.trimmingCharacters(in:.whitespacesAndNewlines.union(CharacterSet(charactersIn:"。！？!?")))
        guard let m = StudioPhrases.match(prefix + #"\s+(0|[1-9][0-9]{0,5})\s*(?:–|-|到|至)\s*(0|[1-9][0-9]{0,5})\s*帧\s+到\s*第?\s*(0|[1-9][0-9]{0,5})\s*帧前"#,t),
              let first = Double(m[1]), let last = Double(m[2]), let landing = Double(m[3]) else { return nil }
        var a = ActionSpec(); a.preset = id; a.target = "master"
        a.from = first; a.to = last; a.x = landing
        return Self().valid(a) ? a : nil
    }
    func valid(_ a:ActionSpec) -> Bool {
        let f = 0...(FrameClock.maxProductionFrames-1)
        guard StudioSuite.integer(a.from,f), StudioSuite.integer(a.to,f), a.from <= a.to,
              StudioSuite.integer(a.x,0...FrameClock.maxProductionFrames),
              a.x < a.from || a.x > a.to+1 else { return false }
        var expected = ActionSpec(); expected.preset = rawValue; expected.target = "master"
        expected.from = a.from; expected.to = a.to; expected.x = a.x
        return a == expected
    }
    func prerequisite(in p:Project) -> String? { (p.filmMaster?.frames ?? 0) > 1 ? nil : "needs_master_cut" }
    static func target(_ first:Int,_ last:Int,_ landing:Int) -> Int {
        landing > last ? landing-(last-first+1) : landing
    }
    /// Nominal primary audio address for a frame, independent of picture
    /// overrides. It is not a report of neighboring overlapping J/L stems.
    static func soundWitness(_ master:FilmMaster,at frame:Int) -> [Int] {
        guard let loc = master.index(at:frame) else { return [] }
        let first = master.cuts.prefix(loc.cut).reduce(0) { $0+$1.count }
        let cut = master.cuts[loc.cut]
        return [cut.soundSource,cut.soundStart+frame-first]
    }
    static func read(_ a:ActionSpec,in p:Project) -> String {
        var edit = a; edit.preset = id; edit.shape = ""
        guard Self().valid(edit) else { return help }
        var copy = p
        let first = Int(a.from), last = Int(a.to), landing = Int(a.x)
        do {
            try copy.masterRelocate(first..<(last+1),before:landing)
            let moved = target(first,last,landing)
            return "原第\(first)–\(last)帧将移到原第\(landing)帧前，移后是第\(moved)–\(moved+last-first)帧。片长维持\(copy.filmMaster?.frames ?? 0)帧。尚未写入。"
        } catch { return "无法安全移段：" + error.localizedDescription + " 没有改动母片。" }
    }
    func apply(_ a:ActionSpec,at time:Double,in p:inout Project) -> (end:Double,status:String) {
        guard valid(a) else { return (time,"bad "+rawValue) }
        let first = Int(a.from), last = Int(a.to), landing = Int(a.x)
        var draft = p
        do {
            try draft.masterRelocate(first..<(last+1),before:landing)
            let at = Self.target(first,last,landing)
            for edge in [at,at+last-first] { _ = try FilmMaster.picture(project:draft,frame:edge) }
            try ProjectFile.validate(draft)
            p = draft
            return (time,"移走原第\(first)–\(last)帧，移后为第\(at)–\(at+last-first)帧。保留全部素材和内部转接，总片长不变。")
        } catch { return (time,"bad "+rawValue) }
    }
    func detail(_ a:ActionSpec,result:String) -> String { result }
}

/// The in-point may split an existing master slot; retain absolutely
/// every old frame and route the rear section to the shifted clock.
struct StudioMasterInsertSpan: StudioOperation {
    static let id = "master_insert_span"
    static let example = "母片插入声画 第31帧前 源1 第13–22帧"
    static let help = "请单独说「母片插入声画 第31帧前 源1 第13–22帧」。插入位置按原母片从第0帧起；源帧含首尾。已暂存音源要有已发布声音。先用「检查母片插入 第31帧前 源1 第13–22帧」，遇跨镜或淡化切点会拒绝。"
    let rawValue = Self.id
    let title = "母片插入声画"
    let spec = "Exact standalone 母片插入声画 第31帧前 源1 第13–22帧. target=master; from=ORIGINAL master insertion frame; x=staged source; y/to=inclusive source first/last. Read inspect_master_insert_span(before,source,first,last) before and after. Insert linked A/V, keep every old frame, move only suffix; preserve boundary audio and add exactly the requested length. Review only."
    let requiredNumbers:[ActionSpec.CodingKeys] = [.from,.x,.y,.to]
    func timed(_ mode:String) -> Bool { false }
    func requiresExactRequest(_ a:ActionSpec) -> Bool { true }
    static func claims(_ text:String) -> Bool {
        text.filter { !$0.isWhitespace }.hasPrefix("母片插入声画")
    }
    static func command(_ prompt:String,prefix:String = "母片插入声画") -> ActionSpec? {
        guard prompt.utf8.count <= 512 else { return nil }
        let t = prompt.trimmingCharacters(in:.whitespacesAndNewlines.union(CharacterSet(charactersIn:"。！？!?")))
        guard let m = StudioPhrases.match(prefix + #"\s+第?\s*(0|[1-9][0-9]{0,5})\s*帧前\s+源\s*(0|[1-9][0-9]?)\s+第?\s*(0|[1-9][0-9]{0,5})\s*(?:–|-|到|至)\s*(0|[1-9][0-9]{0,5})\s*帧"#,t),
              let anchor = Double(m[1]), let source = Double(m[2]),
              let first = Double(m[3]), let last = Double(m[4]) else { return nil }
        var a = ActionSpec(); a.preset = id; a.target = "master"
        a.from = anchor; a.x = source; a.y = first; a.to = last
        return Self().valid(a) ? a : nil
    }
    func valid(_ a:ActionSpec) -> Bool {
        let frames = 0...(FrameClock.maxProductionFrames-1)
        guard StudioSuite.integer(a.from,0...FrameClock.maxProductionFrames),
              StudioSuite.integer(a.x,0...FilmMaster.maxSources),
              StudioSuite.integer(a.y,frames), StudioSuite.integer(a.to,frames), a.y <= a.to else { return false }
        var expected = ActionSpec(); expected.preset = rawValue; expected.target = "master"
        expected.from = a.from; expected.x = a.x; expected.y = a.y; expected.to = a.to
        return a == expected
    }
    func prerequisite(in p:Project) -> String? { p.filmMaster?.cuts.isEmpty == false ? nil : "needs_master_cut" }

    static func read(_ a:ActionSpec,in p:Project) -> String {
        var edit = a; edit.preset = id; edit.shape = ""
        guard Self().valid(edit), let old = p.filmMaster else { return help }
        let anchor = Int(a.from), id = Int(a.x), first = Int(a.y), last = Int(a.to)
        var copy = p
        do {
            try copy.masterInsertSpan(before:anchor,source:id,range:first..<(last+1))
            return "拟在原第\(anchor)帧前插入源\(id)的第\(first)–\(last)帧，共\(last-first+1)帧。片长 \(old.frames) → \(copy.filmMaster?.frames ?? 0)帧。尚未改动。"
        } catch { return "无法安全插入：" + error.localizedDescription + " 没有改动母片。" }
    }
    func apply(_ a:ActionSpec,at time:Double,in p:inout Project) -> (end:Double,status:String) {
        guard valid(a), let old = p.filmMaster else { return (time,"bad "+rawValue) }
        let anchor = Int(a.from), source = Int(a.x), first = Int(a.y), last = Int(a.to)
        var draft = p
        do {
            try draft.masterInsertSpan(before:anchor,source:source,range:first..<(last+1))
            try ProjectFile.validate(draft)
            p = draft
            return (time,"在原第\(anchor)帧前插入源\(source)第\(first)–\(last)帧，声画同步。片长 \(old.frames) → \(draft.filmMaster?.frames ?? 0) 帧；原片没有少一帧。")
        } catch { return (time,"bad "+rawValue) }
    }
    func detail(_ a:ActionSpec,result:String) -> String { result }
}


/// Unlike extract, lift opens a black/silent slot of the same length.
/// The pack is an ordinary frozen native project, never an invalid source ID.
struct StudioMasterLift: StudioOperation {
    static let id = "master_lift"
    static let example = "母片提取留黑 31–40帧"
    static let two = "two"
    static let help = "请单独说「母片提取留黑 31–40帧」或「母片提取留黑 5–8帧、31–40帧」。从第0帧起算，含首尾；两段须按顺序且中间至少保留一帧。可先说「检查母片留黑」加相同帧段。"
    let rawValue = Self.id
    let title = "母片提取留黑"
    let spec = "Exact standalone 母片提取留黑 31–40帧 or 母片提取留黑 5–8帧、31–40帧. target=master; from/to first inclusive zero-based span. For two, require shape=two and x/y second inclusive span; ordered with one or more retained frames between. Identically inspect_master_lift or inspect_master_lift_pair(first,last,second_first,second_last) before/after. One review, no ripple; refuse protected J/L or fades."
    let requiredNumbers:[ActionSpec.CodingKeys] = [.from,.to]
    func timed(_ mode:String) -> Bool { false }
    func requiresExactRequest(_ a:ActionSpec) -> Bool { true }
    static func claims(_ text:String) -> Bool {
        text.filter { !$0.isWhitespace }.hasPrefix("母片提取留黑")
    }
    static func command(_ prompt:String) -> ActionSpec? { command(prompt,prefix:"母片提取留黑") }
    static func command(_ prompt:String,prefix:String) -> ActionSpec? {
        guard prompt.utf8.count <= 512 else { return nil }
        let t = prompt.trimmingCharacters(in:.whitespacesAndNewlines.union(CharacterSet(charactersIn:"。！？!?")))
        let span = #"(0|[1-9][0-9]{0,5})\s*(?:–|-|到|至)\s*(0|[1-9][0-9]{0,5})\s*帧"#
        guard let m = StudioPhrases.match(prefix + #"\s+"# + span + #"(?:\s*[、，,]\s*"# + span + ")?",t),
              let first = Double(m[1]), let last = Double(m[2]) else { return nil }
        var a = ActionSpec(); a.preset = id; a.target = "master"; a.from = first; a.to = last
        if let second = Double(m[3]), let tail = Double(m[4]) { a.shape = two; a.x = second; a.y = tail }
        return Self().valid(a) ? a : nil
    }
    static func ranges(_ a:ActionSpec) -> [Range<Int>]? {
        let frames = 0...(FrameClock.maxProductionFrames-1)
        guard StudioSuite.integer(a.from,frames), StudioSuite.integer(a.to,frames), a.from <= a.to else { return nil }
        var ranges = [Int(a.from)..<(Int(a.to)+1)]
        if a.shape == two {
            guard StudioSuite.integer(a.x,frames), StudioSuite.integer(a.y,frames), a.x <= a.y, a.to+1 < a.x else { return nil }
            ranges.append(Int(a.x)..<(Int(a.y)+1))
        } else if !a.shape.isEmpty { return nil }
        return ranges
    }
    func valid(_ a:ActionSpec) -> Bool {
        guard Self.ranges(a) != nil else { return false }
        var expected = ActionSpec(); expected.preset = rawValue; expected.target = "master"
        expected.from = a.from; expected.to = a.to
        if a.shape == Self.two { expected.shape = a.shape; expected.x = a.x; expected.y = a.y }
        return a == expected
    }
    static func inspection(_ ranges:[Range<Int>]) -> String {
        ranges.count == 2 ? "inspect_master_lift_pair" : "inspect_master_lift"
    }
    static func inspectionParameters(_ ranges:[Range<Int>]) -> [String:Int] {
        let first = ranges[0]
        var values = ["first":first.lowerBound,"last":first.upperBound-1]
        if ranges.count == 2 {
            values["second_first"] = ranges[1].lowerBound
            values["second_last"] = ranges[1].upperBound-1
        }
        return values
    }
    static func inspectionTag(_ ranges:[Range<Int>]) -> String {
        inspection(ranges) + ":" + ranges.map { "\($0.lowerBound):\($0.upperBound-1)" }.joined(separator:":")
    }
    static func summary(_ ranges:[Range<Int>]) -> String {
        ranges.map { "第\($0.lowerBound)–\($0.upperBound-1)帧" }.joined(separator:"、")
    }
    func prerequisite(in p:Project) -> String? {
        (p.filmMaster?.frames ?? 0) > 0 ? nil : "needs_master_cut"
    }

    static func isBlank(_ master:FilmMaster,range:Range<Int>,in p:Project) -> Bool {
        guard !range.isEmpty, let first = master.index(at:range.lowerBound),
              let last = master.index(at:range.upperBound-1), first.cut == last.cut,
              first.source > 0, master.sources.indices.contains(first.source-1),
              let row = StudioMasterPicture.Row(first.cut+1,in:p) else { return false }
        let c = row.cut
        return row.start == range.lowerBound && c.count == range.count && c.gain == 0 &&
               c.lead == 0 && c.tail == 0 && c.fadeIn == 0 && c.fadeOut == 0 &&
               c.pictureTake == nil && c.soundTake == nil && c.start == 0 &&
               FilmMaster.isLiftGap(master.sources[first.source-1],in:p)
    }
    static func read(_ a:ActionSpec,in p:Project) -> String {
        var edit = a; edit.preset = id; edit.shape = a.shape == "master_lift_two" ? two : ""; edit.target = "master"
        guard Self().valid(edit), let ranges = ranges(edit) else { return help }
        var copy = p
        do {
            try copy.masterLift(ranges)
            return "原\(summary(ranges))将留黑静音，共\(ranges.reduce(0){ $0+$1.count })帧；片长仍为\(copy.filmMaster?.frames ?? 0)帧。尚未修改。"
        } catch { return "无法安全留黑：" + error.localizedDescription + " 没有改动母片。" }
    }
    func apply(_ a:ActionSpec,at time:Double,in p:inout Project) -> (end:Double,status:String) {
        guard valid(a), let ranges = Self.ranges(a) else { return (time,"bad "+rawValue) }
        var draft = p
        do {
            try draft.masterLift(ranges)
            try ProjectFile.validate(draft)
            p = draft
            return (time,"\(Self.summary(ranges))改为黑场静音；母片时长、区外声画和全部原素材不变。")
        } catch { return (time,"bad "+rawValue) }
    }
    func detail(_ a:ActionSpec,result:String) -> String { result }
}
