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
        case .maskMembers: return "Only on exact 联动组蒙版. target isolated folder; shape hide/reveal/stack/off; switchTo comma-separated child:role, role=skip/add/addHidden/subtract/replace/replaceHidden. For a direct isolated collection use groupAdd/groupAddHidden/groupSubtract/groupReplace/groupReplaceHidden: raw member union ignoring eyes and group opacity. For explicit resolved isolated-group alpha use compositeAdd/compositeAddHidden/compositeSubtract/compositeReplace/compositeReplaceHidden, never :fill with these roles; :expand allowed in flat camera projects. Append :fill to any vector source role except skip for 排除描边. For 外扩一像素 append :expand (after :fill if present) to a direct vector/PNG or explicit composite-alpha source; shape=expand|unexpand toggles that one option on switchTo=one existing source. Replace all rules. shape=fill|full toggles this option on switchTo=one existing source only, preserving other roles. Other/future members clip in layer order. off omits switchTo. shape=join moves switchTo=root artwork into an active live root group, preserving rules."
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
