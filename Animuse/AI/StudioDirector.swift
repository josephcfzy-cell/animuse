import Foundation

/// One closed set for the planner's protocol, required wire fields, validator,
/// native dispatch, preview copy and runtime capability list. Adding an entry
/// requires implementing *all* switches, not merely writing some prompt text.
enum StudioDirector: String, CaseIterable {
    case pin = "local_pin", movePin = "local_pin_move", chain = "local_chain"
    case brush = "vector_brush"
    case bend = "curver_key", unbend = "curver_remove", curverDial = "curver_dial", curverLink = "curver_link", curverAxis = "curver_axis"
    case patch = "patch_create", adjust = "patch_adjust", remove = "patch_remove"
    case shutter = "shutter_set", stereo = "stereo_set", mono = "stereo_clear"
    case detach = "media_detach"
    case followFK = "fk_follow", clearFK = "fk_clear"
    case resizePin = "local_pin_radius", bindOffset = "rig_bind_offset", clearOffset = "rig_unbind_offset"
    case perspective = "rig_turn", controls = "rig_controls"
    case moveCut = "rig_cut_move", deleteCut = "rig_cut_delete"
    case initial = "rig_initial", discard = "rig_dissolve"
    case boneLane = "lane_bone", audioLane = "lane_audio", noteLane = "lane_note"
    case videoLane = "lane_video", meshLane = "lane_mesh"
    case laneRange = "lane_range", lanePlay = "lane_playback", laneMute = "lane_mute"
    case laneText = "lane_text", laneDetach = "lane_detach"
    case review = "review_note"

    var title: String {
        switch self {
        case .followFK: return "实时 FK 跟随"
        case .clearFK: return "解除实时 FK 跟随"
        case .resizePin: return "针骨范围与移除"
        case .bindOffset: return "保姿绑定"
        case .clearOffset: return "解除保姿绑定"
        case .perspective: return "生成可编辑透视转身"
        case .controls: return "骨骼编辑器显隐"
        case .moveCut: return "移动骨架切点"
        case .deleteCut: return "删除骨架切点"
        case .initial: return "骨架组默认视角"
        case .discard: return "解散骨架组"
        case .boneLane: return "建立骨骼控制层"
        case .audioLane: return "建立音频控制层"
        case .noteLane: return "建立注释层"
        case .videoLane: return "启用视频控制层"
        case .meshLane: return "启用模型控制层"
        case .laneRange: return "调整专用层时段"
        case .lanePlay: return "设置专用层播放"
        case .laneMute: return "专用层开关"
        case .laneText: return "改写注释"
        case .laneDetach: return "解除专用层控制"
        case .review: return "添加本机审片标记"
        case .pin: return "创建针骨"
        case .movePin: return "移动针骨"
        case .chain: return "沿笔迹建骨链"
        case .brush: return "矢量画笔"
        case .bend: return "曲线变形键"
        case .unbend: return "删除曲线变形"
        case .curverDial: return "智能曲线拨杆"
        case .curverLink: return "共享曲线变形"
        case .curverAxis: return "曲线原轴动画"
        case .patch: return "新建关节补片"
        case .adjust: return "调整关节补片"
        case .remove: return "删除关节补片"
        case .shutter: return "快门与胶片颗粒"
        case .stereo: return "立体相机"
        case .mono: return "关闭立体相机"
        case .detach: return "解除媒体关联"
        }
    }

    var spec: String {
        switch self {
        case .followFK: return "target follower, switchTo driver. shape rotation (default)|position (XY)|scale (XY)|all. from integer delay -48..96 frames (negative leads), value mix 0.01..1. Each group can differ. Live authored FK only, no bake, IK or cycles."
        case .clearFK: return "target existing follower. shape rotation|position|scale|all (default). Explicit 解除实时跟随 only. Keeps authored keys."
        case .resizePin: return "target existing pin, switchTo owner vector/PNG, size radius 8..2048. Only for explicit 删除针骨 NAME 源 LAYER use hint remove, size 0 to remove that pin and its keys."
        case .bindOffset: return "target local vector/PNG without ordinary skin. Timed, before clip end. switchTo one bone or, only for 多骨保姿绑定, shape smooth with 2–4 comma-separated active regular bones. Capture one inverse per bone; preserve art, pins."
        case .clearOffset: return "target offset-bound layer. Explicit 解除保姿绑定 only. Release offsets and ordinary binding; retain original art, pins and bones."
        case .perspective: return "target and switchTo=two exact existing root bones in one rig_set with corresponding authored vector topology. from,to absolute seconds covering 2..240 frames; rotate signed degrees (5..150 magnitude), value depth crossing 0.05..0.95. Optional shape motion (保留动作) samples both animated rigs every frame, including nested expressions; otherwise endpoints only. hint occlusion only on explicit 允许遮挡 to allow named one-sided vector art. Writes an editable intermediate angle and cuts. Not a 3D rebuild."
        case .controls: return "target local non-anchor bone, shape single|branch|list. list only: switchTo comma-separated additional distinct bones. Max 64 total. hint hide|show, editor controls only, not art."
        case .moveCut: return "target exact rig group, from=absolute seconds of existing cut, to=destination seconds; no overwriting."
        case .deleteCut: return "target exact rig group, from=absolute seconds of one existing cut. Only on explicit 删除骨架切点."
        case .initial: return "target rig group, switchTo existing member root. Retains cuts."
        case .discard: return "target exact rig group. Only on explicit 解散骨架组; removes ALL cuts of the group, not bones or art."
        case .boneLane: return "target unique NEW layer name (1..48 chars), switchTo exact local bone name. One control per root."
        case .audioLane: return "target unique NEW layer name (1..48 chars), from existing one-based mixer clip number. No filenames, no publishing."
        case .noteLane: return "target unique NEW layer name (1..48 chars), from,to absolute seconds [in,out), text single-line local note (1..1024 chars). Not subtitles."
        case .videoLane: return "target existing identified video layer, enable controls on it. Never import or read files."
        case .meshLane: return "target existing mesh_create projection layer, enable controls on it."
        case .laneRange: return "target existing specialized lane, from,to absolute seconds [in,out) within project and audio source duration; mix edits require manual republishing."
        case .lanePlay: return "target existing video or mesh lane, from nonnegative offset in source seconds before end, value forward playback speed 0.125..8, hint once|loop."
        case .laneMute: return "target existing lane, hint mute|unmute. Audio changes require manual republishing."
        case .laneText: return "target note lane, text replacement single line (1..1024 chars), explicit 改写注释 required."
        case .laneDetach: return "target exact lane, only on explicit 解除专用层. Removes controller settings or note, preserves underlying source."
        case .review: return "target timeline, from zero-based integer frame, text single line 1..512 UTF8 bytes. Local marker only, no submission, message, approval or credentials."
        case .pin: return "Exact local vector/static PNG. No shape: legacy create, target NEW pin, switchTo layer, x,y rest pixels, size radius. Explicit shape: target layer, switchTo NEW pin for create or existing pin name/UUID on that layer. create x,y rest + value radius; optional hint overlay. move x,y absolute world at relative start seconds. radius value only. center x,y rest + value radius, keeps displacement keys. Static except move. Unique names 1–40 chars, coordinates ±100000, radius 8..2048 covering art. Up to 16 overlay pins or 3 classic. No deletion."
        case .movePin: return "target existing pin, x,y absolute position ±100000, timed strictly before clip end. Write initial and destination keys for motion."
        case .chain: return "target new chain prefix (1–40 chars), text='20,20 40,25 65,40' 2–17 world points, segment lengths 3..4096, coordinates ±100000. Creates one bone per segment, not a binding or IK constraint."
        case .brush: return "target layer, hint new (unique name) or append (local vector/active cel). Timed. shape freehand|blob|chisel|chalk|bristle|leaf|star|stamp|eraser (freehand creates an editable pressure centreline, 2+ samples, no angle/spacing/texture; on triples only, optional value integer 1..100 for pressure opacity %, add side=constant to keep width fixed), text='x,y x,y' or all x,y,pressure triples (world px, 1–512 pts, pressure 0..1). size width 1..256, color #RRGGBB except eraser. Optional scaleX spacing 0.25..4, rotate ±360°, to integer seed 0..1e6. stamp only switchTo=64 digits 0..3 alpha mask. Eraser: append only; require user's exact layer/width/path."
        case .bend: return "target local vector/image; from index 0..4 (count appends), shape bend|compress, x,y bind start, moveX,moveY bind end. Optional hint='0,0 40,10 70,0' curved rest XY, 3–16 pairs matching controls and bind ends. Omit on subsequent keys. text='0,0,1 40,30,1.4 70,0,1' 2–16 layer-local x,y,width triples, width 0.05..8. Timed. Optional size falloff px (0=all), switchTo comma-separated exact bones or - per control, ease, hold 0/1. Keep bind axis, count, radius and mode unchanged on later keys."
        case .curverDial: return "target layer with existing curve, from=zero-based curve index, switchTo=exact driver bone, rotate=signed stop angle ±0.01..180 degrees. shape set: text='0,0,1 0,-20,1.4 0,0,1' dx,dy,width-factor triples, one per control; ease. shape remove: explicit 删除曲线拨杆 only. Preserves timeline and all other stops."
        case .curverAxis: return "Only exact request, target existing curve layer, from=0..4, start=seconds from review origin (0..600). shape set, text=3..16 triples x,y,tangentFactor (0.05..2) ordered along bind axis with unchanged endpoints. Independent source axis, does not set control or width keys. ease linear|easeIn|easeOut|easeInOut; hold 0|1. shape tangent: to=one-based point, value=0.05..2. Keep sampled XY and other gains at this time. shape remove: explicit time required in request, exact key, no text. All linked layers."
        case .curverLink: return "Only exact request: target layer, from=existing curve index 0..4; shape share + switchTo=other local vector/image appends a linked curve (共享曲线 金带 0 到 碧带); local unlinks one, retaining animation (解除曲线共享 金带 0); remove deletes the entire shared curve on all its layers (删除整组曲线 金带 0). Edits of keys and dials are bidirectional. Same artwork coordinates."
        case .unbend: return "target layer, from curve index, shape key for exact timed key (all peers; not last shared key) or curve for whole curve on this layer only. Only by exact request."
        case .patch: return "target unique new patch name, switchTo opaque vector source, text bone, x,y offset in bone rest coordinates ±4096, size radius 1..2048. Exactly one: hint=source (live fill/animated gradient, no outline, omit color), or color #RRGGBB (manual, omit hint). Optional shape=exact foreground layer to insert patch just above it."
        case .adjust: return "target existing patch, x,y offset, size radius, hint=source (omit color) or manual color #RRGGBB (omit hint). Optionally switchTo=new source, text=new bone, shape=exact foreground to move above; omit to keep them."
        case .remove: return "target exact patch name. Only on explicit request; does not remove original shape."
        case .shutter: return "target camera, rotate shutter angle 0..360, from integer samples 2..16, value grain 0..1, to integer seed 0..2147483647, x centre phase -0.5..0.5. Optional hint triangle or sine for explicit 三角 or 正弦 temporal response. Optional y signed readout -1..1 frames (positive scans down, default 0 global) only with nonzero angle. Both angle and grain 0 disables. Alternative shape layer, target exact local layer, value 0 hold local tracks at output frame or 1 follow shutter; no other args. Exact request for readout, layer, profile or disable. Legacy Gaussian projected group mattes are resolved anew at every shutter sample, independently in each configured stereo eye, then integrated before packing RGB and alpha. Preview in shutter or stereo output, not SVG/HTML or the live canvas. A finite pupil with projected group mattes can use the joint shutter/pupil raster path. Photographic Gaussian remains unavailable for projected group mattes. Settings not an export."
        case .stereo: return "target camera, from baseline mm 0..400, to convergence m 2..100, shape pair|sideBySide|topBottom|anaglyph|rows|columns|checker, hint normal|swap. Settings only, enables depth. Flat-sheet composed masks use independent eye projections. For legacy Gaussian use multiplane shape aperture (0..36): clip to each eye’s sharp group alpha, then blur the receiving plane. Native shutter_set is integrated independently inside each eye before output packing. No photographic defocus, text in matte sources, scoped particles, expanded masks or true meshes in those shots. Otherwise project-camera mesh tracks use real stereo geometry. To deliver send 打开立体输出 separately."
        case .mono: return "target camera, only on explicit request to disable stereo."
        case .detach: return "target one-based slot as digit string from 检查媒体关联. Require explicit 解除媒体关联 N; keeps embedded asset. Relinking requires separate 打开媒体管理, no names/paths."
        }
    }

    var requiredNumbers: [ActionSpec.CodingKeys] {
        switch self {
        case .followFK: return [.from,.value]
        case .clearFK: return []
        case .resizePin: return [.size]
        case .bindOffset, .clearOffset: return []
        case .perspective: return [.from, .to, .rotate, .value]
        case .moveCut, .noteLane, .laneRange: return [.from, .to]
        case .deleteCut, .audioLane, .review: return [.from]
        case .lanePlay: return [.from, .value]
        case .initial, .discard, .controls, .boneLane, .videoLane, .meshLane, .laneMute, .laneText, .laneDetach: return []
        case .pin: return [.x, .y, .size]
        case .movePin: return [.x, .y]
        case .chain: return []
        case .brush: return [.size]
        case .bend: return [.from, .x, .y, .moveX, .moveY]
        case .curverDial: return [.from,.rotate]
        case .unbend, .curverLink, .curverAxis: return [.from]
        case .patch, .adjust: return [.x, .y, .size]
        case .shutter: return [.rotate, .from, .value, .to, .x]
        case .stereo: return [.from, .to]
        case .mono, .remove, .detach: return []
        }
    }

    func timed(_ mode: String) -> Bool {
        self == .bindOffset || self == .movePin || (self == .pin && mode == "move") ||
            self == .brush || self == .bend || self == .curverAxis || (self == .unbend && mode == "key")
    }

    private struct Samples {
        var points = [Vec2]()
        var scalars = [Double]()
        init?(_ text: String, curve: Bool) {
            guard text.utf8.count <= (curve ? 2048 : 32768) else { return nil }
            let pieces = text.split(whereSeparator: { $0 == " " || $0 == "\t" })
            guard (curve ? 2...16 : 1...512).contains(pieces.count) else { return nil }
            for piece in pieces {
                let v = piece.split(omittingEmptySubsequences:false) { $0 == "," || $0 == "，" }
                guard v.count == 2 || v.count == 3,
                      v.allSatisfy({ !$0.isEmpty && $0.utf8.count <= 24 && $0.utf8.allSatisfy { (48...57).contains($0) || [43,45,46].contains($0) } }),
                      let x = Double(v[0]), let y = Double(v[1]), abs(x) <= 1e6, abs(y) <= 1e6 else { return nil }
                points.append(Vec2(x,y))
                if v.count == 3 {
                    guard let z = Double(v[2]), (curve ? (0.05...8) : (0...1)).contains(z) else { return nil }
                    scalars.append(z)
                }
            }
            guard (scalars.isEmpty && !curve) || scalars.count == points.count else { return nil }
        }
    }

    private func laneName(_ s: String) -> Bool { s.count <= 48 && s.utf8.count <= 192 }

    func valid(_ a: ActionSpec) -> Bool {
        guard a.preset == rawValue, StudioSuite.validName(a.target), a.switchTo.utf8.count <= 4096,
              timed(a.shape) ? (0...600).contains(a.start) : a.start == 0 else { return false }
        var c = ActionSpec()
        c.preset = rawValue; c.target = a.target; c.start = a.start
        switch self {
        case .followFK:
            guard StudioSuite.validName(a.switchTo), a.target != a.switchTo, StudioSuite.integer(a.from,-48...96),
                  (0.01...1).contains(a.value), a.shape.isEmpty || FKFollowEdit.Group(rawValue:a.shape) != nil else { return false }
            c.from = a.from; c.value = a.value; c.switchTo = a.switchTo; c.shape = a.shape
        case .clearFK:
            guard a.shape.isEmpty || FKFollowEdit.Group(rawValue:a.shape) != nil else { return false }
            c.shape = a.shape
        case .resizePin:
            guard StudioSuite.validName(a.switchTo),
                  (a.hint.isEmpty && (8...2048).contains(a.size)) || (a.hint == "remove" && a.size == 0)
            else { return false }
            c.size = a.size; c.switchTo = a.switchTo; c.hint = a.hint
        case .bindOffset:
            if a.shape == "smooth" {
                let names = StudioSuite.names(a.switchTo)
                guard (2...4).contains(names.count), names.allSatisfy(StudioSuite.validName),
                      Set(names.map(TargetResolver.normalize)).count == names.count else { return false }
                c.shape = a.shape
            } else if !a.shape.isEmpty || !StudioSuite.validName(a.switchTo) { return false }
            c.switchTo = a.switchTo
        case .clearOffset: break
        case .perspective:
            guard StudioSuite.validName(a.switchTo), (0...600).contains(a.from), (0...600).contains(a.to),
                  a.to > a.from, (5...150).contains(abs(a.rotate)), (0.05...0.95).contains(a.value) else { return false }
            guard a.hint.isEmpty || a.hint == "occlusion", a.shape.isEmpty || a.shape == "motion" else { return false }
            c.shape = a.shape
            c.hint = a.hint; c.from = a.from; c.to = a.to; c.rotate = a.rotate; c.value = a.value; c.switchTo = a.switchTo
        case .controls:
            guard ["hide","show"].contains(a.hint), ["single","list","branch"].contains(a.shape) else { return false }
            if a.shape == "list" {
                let others = StudioSuite.names(a.switchTo)
                guard (1...63).contains(others.count), others.allSatisfy(StudioSuite.validName) else { return false }
                c.switchTo = a.switchTo
            }
            c.hint = a.hint; c.shape = a.shape
        case .moveCut, .deleteCut:
            guard (0...600).contains(a.from) else { return false }
            if self == .moveCut {
                guard (0...600).contains(a.to), a.from != a.to else { return false }
                c.to = a.to
            }
            c.from = a.from
        case .initial, .boneLane:
            guard StudioSuite.validName(a.switchTo), self == .initial || laneName(a.target) else { return false }
            c.switchTo = a.switchTo
        case .discard, .videoLane, .meshLane, .laneDetach: break
        case .audioLane:
            guard laneName(a.target), StudioSuite.integer(a.from,1...AudioArrangement.maximumClips) else { return false }
            c.from = a.from
        case .noteLane, .laneText, .laneRange:
            if self != .laneRange {
                guard (1...1024).contains(a.text.count), a.text.utf8.count <= 4096,
                      a.text == a.text.trimmingCharacters(in:.whitespacesAndNewlines),
                      !a.text.unicodeScalars.contains(where:{ $0.properties.generalCategory == .control || $0.properties.isBidiControl || $0.value == 0x2028 || $0.value == 0x2029 }) else { return false }
                c.text = a.text
            }
            if self != .laneText {
                guard (0...600).contains(a.from), (0...600).contains(a.to), a.from < a.to,
                      self != .noteLane || laneName(a.target) else { return false }
                c.from = a.from; c.to = a.to
            }
        case .lanePlay:
            guard (0...86400).contains(a.from), (0.125...8).contains(a.value), ["once","loop"].contains(a.hint) else { return false }
            c.from = a.from; c.value = a.value; c.hint = a.hint
        case .laneMute:
            guard ["mute","unmute"].contains(a.hint) else { return false }
            c.hint = a.hint
        case .review:
            guard a.target == "timeline", StudioSuite.integer(a.from,0...20_735_999),
                  (try? ReviewDraftNote.clean(a.text)) == a.text else { return false }
            c.from = a.from; c.text = a.text
        case .pin where !a.shape.isEmpty:
            guard StudioSuite.numberOverrides[rawValue]?[a.shape] != nil,
                  StudioSuite.validName(a.switchTo) else { return false }
            c.shape = a.shape; c.switchTo = a.switchTo
            if a.shape != "radius" {
                guard abs(a.x) <= 100_000, abs(a.y) <= 100_000 else { return false }
                c.x = a.x; c.y = a.y
            }
            if a.shape != "move" {
                guard (8...2048).contains(a.value) else { return false }
                c.value = a.value
            }
            if a.shape == "create" {
                guard a.switchTo.count <= 40, a.hint.isEmpty || a.hint == "overlay" else { return false }
                c.hint = a.hint
            }
        case .pin, .movePin:
            guard abs(a.x) <= 100000, abs(a.y) <= 100000 else { return false }
            if self == .pin {
                guard a.target.count <= 40, StudioSuite.validName(a.switchTo), (8...2048).contains(a.size) else { return false }
                c.switchTo = a.switchTo; c.size = a.size
            }
            c.x = a.x; c.y = a.y
        case .chain:
            guard a.target.count <= 40, let sample = Samples(a.text,curve:false),
                  sample.scalars.isEmpty, (2...17).contains(sample.points.count) else { return false }
            c.text = a.text
        case .brush:
            guard let tip = VectorBrush.Tip(rawValue:a.shape), ["new","append"].contains(a.hint),
                  a.hint != "new" || (a.target.count <= 64 && tip != .eraser),
                  (1...256).contains(a.size), (0.25...4).contains(a.scaleX), abs(a.rotate) <= 360,
                  StudioSuite.integer(a.to,0...1_000_000), Samples(a.text,curve:false) != nil else { return false }
            if tip == .stamp {
                guard a.switchTo.utf8.count == 64, a.switchTo.utf8.allSatisfy({ (48...51).contains($0) }),
                      a.switchTo.utf8.contains(where:{ $0 != 48 }) else { return false }
                c.switchTo = a.switchTo
            }
            if tip == .freehand {
                guard let path = Samples(a.text,curve:false), path.points.count >= 2,
                      a.scaleX == 1, a.rotate == 0, a.to == 0,
                      StudioSuite.integer(a.value,0...100),
                      a.value == 0 || path.scalars.count == path.points.count,
                      a.side.isEmpty || (a.value > 0 && a.side == "constant") else { return false }
                c.value = a.value; c.side = a.side
            }
            if tip != .eraser {
                guard StudioSuite.color(a.color) else { return false }
                c.color = a.color; c.scaleX = a.scaleX; c.rotate = a.rotate; c.to = a.to
            }
            c.shape = a.shape; c.hint = a.hint; c.size = a.size; c.text = a.text
        case .curverAxis:
            guard StudioSuite.integer(a.from,0...(CurverTrack.capacity-1)), ["set","tangent","remove"].contains(a.shape) else { return false }
            c.from = a.from; c.shape = a.shape
            if a.shape == "tangent" {
                guard StudioSuite.integer(a.to,1...16), (0.05...2).contains(a.value) else { return false }
                c.to = a.to; c.value = a.value
            } else if a.shape == "set" {
                guard let input = Samples(a.text,curve:true), input.points.count >= 3,
                      input.scalars.allSatisfy({ (0.05...2).contains($0) }),
                      ["linear","easeIn","easeOut","easeInOut"].contains(a.ease),
                      a.hold == 0 || a.hold == 1 else { return false }
                c.text = a.text; c.ease = a.ease; c.hold = a.hold
            }
        case .curverLink:
            guard StudioSuite.integer(a.from,0...(CurverTrack.capacity-1)), ["share","local","remove"].contains(a.shape) else { return false }
            if a.shape == "share" {
                guard StudioSuite.validName(a.switchTo), TargetResolver.normalize(a.target) != TargetResolver.normalize(a.switchTo)
                else { return false }
                c.switchTo = a.switchTo
            }
            c.from = a.from; c.shape = a.shape
        case .curverDial:
            guard StudioSuite.integer(a.from,0...(CurverTrack.capacity-1)), StudioSuite.validName(a.switchTo),
                  (0.01...180).contains(abs(a.rotate)), ["set","remove"].contains(a.shape) else { return false }
            c.from = a.from; c.switchTo = a.switchTo; c.shape = a.shape; c.rotate = a.rotate
            if a.shape == "set" {
                guard ["linear","easeIn","easeOut","easeInOut"].contains(a.ease),
                      let data = Samples(a.text,curve:true),
                      data.points.allSatisfy({ abs($0.x) <= 16384 && abs($0.y) <= 16384 }) else { return false }
                c.text = a.text; c.ease = a.ease
            }
        case .bend:
            guard StudioSuite.integer(a.from,0...(CurverTrack.capacity-1)), ["bend","compress"].contains(a.shape),
                  abs(a.x) <= 1e6, abs(a.y) <= 1e6, abs(a.moveX) <= 1e6, abs(a.moveY) <= 1e6,
                  hypot(a.moveX-a.x,a.moveY-a.y) > 0.01, (0...100_000).contains(a.size),
                  ["linear","easeIn","easeOut","easeInOut"].contains(a.ease), a.hold == 0 || a.hold == 1,
                  let sample = Samples(a.text,curve:true) else { return false }
            if !a.hint.isEmpty {
                guard a.hint.utf8.count <= 1800, let rest = Samples(a.hint,curve:false), rest.scalars.isEmpty,
                      CurverTrack.validRest(rest.points,start:Vec2(a.x,a.y),end:Vec2(a.moveX,a.moveY),count:sample.points.count)
                else { return false }
                c.hint = a.hint
            }
            if !a.switchTo.isEmpty {
                let names = StudioSuite.names(a.switchTo)
                guard names.count == sample.points.count, names.allSatisfy(StudioSuite.validName) else { return false }
                c.switchTo = a.switchTo
            }
            c.from = a.from; c.shape = a.shape; c.x = a.x; c.y = a.y; c.moveX = a.moveX; c.moveY = a.moveY
            c.text = a.text; c.size = a.size; c.ease = a.ease; c.hold = a.hold
        case .unbend:
            guard StudioSuite.integer(a.from,0...(CurverTrack.capacity-1)), ["key","curve"].contains(a.shape) else { return false }
            c.from = a.from; c.shape = a.shape
        case .patch, .adjust:
            guard abs(a.x) <= 4096, abs(a.y) <= 4096, (1...2048).contains(a.size),
                  (a.hint == "source" && a.color.isEmpty) || (a.hint.isEmpty && StudioSuite.color(a.color)) else { return false }
            c.hint = a.hint
            guard a.shape.isEmpty || StudioSuite.validName(a.shape),
                  (self == .adjust && a.switchTo.isEmpty) || StudioSuite.validName(a.switchTo),
                  (self == .adjust && a.text.isEmpty) || StudioSuite.validName(a.text),
                  self == .adjust || a.target.count <= 64 else { return false }
            c.shape = a.shape; c.switchTo = a.switchTo; c.text = a.text
            c.x = a.x; c.y = a.y; c.size = a.size; c.color = a.color
        case .remove: break
        case .shutter:
            if a.shape == "layer" {
                guard a.value == 0 || a.value == 1 else { return false }
                c.shape = a.shape; c.value = a.value
                break
            }
            guard (-1...1).contains(a.y), a.y == 0 || a.rotate > 0 else { return false }
            c.y = a.y
            guard a.target == "camera", (0...360).contains(a.rotate), StudioSuite.integer(a.from,2...16),
                  (0...1).contains(a.value), StudioSuite.integer(a.to,0...2147483647), (-0.5...0.5).contains(a.x) else { return false }
            guard a.hint.isEmpty || (a.rotate > 0 && FilmExposure.Profile(rawValue:a.hint) != nil) else { return false }
            c.hint = a.hint
            c.rotate = a.rotate; c.from = a.from; c.value = a.value; c.to = a.to; c.x = a.x
        case .stereo:
            guard a.target == "camera", (0...400).contains(a.from), (2...100).contains(a.to),
                  StereoLayout(rawValue:a.shape) != nil, ["normal","swap"].contains(a.hint) else { return false }
            c.from = a.from; c.to = a.to; c.shape = a.shape; c.hint = a.hint
        case .mono: guard a.target == "camera" else { return false }
        case .detach:
            guard let slot = Int(a.target), String(slot) == a.target, (1...32768).contains(slot) else { return false }
        }
        return a == c
    }

    func apply(_ a: ActionSpec, at t: Double, in p: inout Project) -> (end:Double, status:String) {
        guard valid(a), t.isFinite, t >= 0, t <= p.duration else { return (t, "bad studio arguments") }
        guard prerequisite(in:p) == nil else { return (t,"bad " + rawValue) }
        var draft = p
        let existing = StudioActions.exactLayer(a.target,in:p)
        let freeName = !p.layers.contains { TargetResolver.normalize($0.name) == TargetResolver.normalize(a.target) }
        var result = "ok"
        do {
            switch self {
            case .followFK, .clearFK:
                guard let follower = StudioActions.exactBone(a.target,in:p) else { return (t,"no unique bone") }
                if self == .followFK {
                    guard let source = StudioActions.exactBone(a.switchTo,in:p) else { return (t,"no unique bone") }
                    let group = FKFollowEdit.Group(rawValue:a.shape) ?? .rotation
                    _ = try FKFollowEdit.apply(.set(follower:follower.id,source:source.id,frames:Int(a.from),mix:a.value,group:group),in:&draft)
                } else {
                    let group = FKFollowEdit.Group(rawValue:a.shape) ?? .all
                    _ = try FKFollowEdit.apply(.clear(follower:follower.id,group:group),in:&draft)
                }
            case .resizePin:
                guard let pin = StudioActions.exactBone(a.target,in:p), let owner = StudioActions.exactLayer(a.switchTo,in:p) else { return (t,"bad pin owner") }
                if a.hint == "remove" {
                    _ = try LocalRigTools.apply(.removePin(layer:owner.id,id:pin.id),in:&draft)
                } else {
                    _ = try LocalRigTools.apply(.resizePin(layer:owner.id,id:pin.id,radius:a.size),in:&draft)
                }
            case .bindOffset, .clearOffset:
                guard let id = existing?.id else { return (t,"no unique layer") }
                if self == .bindOffset && a.shape == "smooth" {
                    let names = StudioSuite.names(a.switchTo)
                    let ids = names.compactMap { StudioActions.exactBone($0,in:p)?.id }
                    guard ids.count == names.count else { return (t,"no unique bone") }
                    _ = try RigidBindEdit.apply(.smooth(layer:id,bones:ids,time:t),in:&draft)
                } else if self == .bindOffset {
                    guard let b = StudioActions.exactBone(a.switchTo,in:p) else { return (t,"no unique bone") }
                    _ = try RigidBindEdit.apply(.capture(layer:id,bone:b.id,time:t),in:&draft)
                } else {
                    _ = try RigidBindEdit.apply(.clear(layer:id),in:&draft)
                }
            case .perspective:
                guard let from = StudioActions.exactBone(a.target,in:p), let to = StudioActions.exactBone(a.switchTo,in:p),
                      from.id != to.id else { return (t,"no unique bone") }
                let root = try draft.bakePerspectiveTurn(fromRoot:from.id,toRoot:to.id,start:a.from,end:a.to,
                                                         degrees:a.rotate,crossing:a.value,allowOcclusion:a.hint == "occlusion",
                                                         followMotion:a.shape == "motion")
                guard let born = draft.bone(root) else { return (t,"bad rig_turn") }
                result = StudioDiscovery.label(born.name)
            case .controls:
                guard let bone = StudioActions.exactBone(a.target,in:p) else { return (t,"no unique bone") }
                var ids = [bone.id]
                if a.shape == "branch" { ids = try RigVisibility.branch(bone.id,in:p) }
                if a.shape == "list" {
                    for name in StudioSuite.names(a.switchTo) {
                        guard let next = StudioActions.exactBone(name,in:p) else { return (t,"no unique bone") }
                        ids.append(next.id)
                    }
                }
                result = String(try RigVisibility.apply(bones:ids,hidden:a.hint == "hide",in:&draft))
            case .moveCut, .deleteCut, .initial, .discard:
                let groups = p.rigSetList.filter { $0.name.caseInsensitiveCompare(a.target) == .orderedSame }
                guard groups.count == 1, let g = groups.first,
                      !p.linkedSceneList.contains(where:{ $0.rigs.values.contains(g.id) }) else { return (t,"bad rig group") }
                if self == .discard {
                    try draft.removeRigSet(id:g.id); result = String(g.switches.count)
                } else if self == .initial {
                    guard let next = StudioActions.exactBone(a.switchTo,in:p), g.rootIDs.contains(next.id) else { return (t,"bad rig member") }
                    try draft.editRigSet(id:g.id,name:g.name,roots:g.rootIDs,initial:next.id)
                } else {
                    let source = try draft.rigTime(a.from)
                    guard let cut = g.switches.first(where:{ abs($0.time - source) < 1e-8 }) else { return (t,"bad rig cut") }
                    if self == .moveCut {
                        let dest = try draft.rigTime(a.to)
                        guard dest != source else { return (t,"bad rig cut") }
                        try draft.moveRigSwitch(id:g.id,keyID:cut.id,to:dest)
                        result = "\(source)s → \(dest)s"
                    } else {
                        try draft.removeRigSwitch(id:g.id,at:cut.time); result = "\(cut.time)s"
                    }
                }
            case .boneLane, .audioLane, .noteLane:
                guard freeName else { return (t,"bad duplicate layer") }
                let edit: StageLanes.Edit
                if self == .boneLane {
                    guard let root = StudioActions.exactBone(a.switchTo,in:p) else { return (t,"no unique bone") }
                    edit = .bone(name:a.target,root:root.id)
                } else if self == .audioLane { edit = .audio(name:a.target,clip:Int(a.from)-1) }
                else { edit = .note(name:a.target,text:a.text,start:a.from,end:a.to) }
                _ = try StageLanes.apply(edit,in:&draft)
            case .videoLane, .meshLane, .laneRange, .lanePlay, .laneMute, .laneText, .laneDetach:
                guard let layer = existing else { return (t,"no unique layer") }
                let id = layer.id
                let edit: StageLanes.Edit
                switch self {
                case .videoLane: edit = .video(layer:id)
                case .meshLane: edit = .mesh(layer:id)
                case .laneRange: edit = .range(layer:id,start:a.from,end:a.to)
                case .lanePlay: edit = .playback(layer:id,offset:a.from,rate:a.value,loop:a.hint == "loop")
                case .laneMute: edit = .muted(layer:id,muted:a.hint == "mute")
                case .laneText: edit = .text(layer:id,text:a.text)
                case .laneDetach: edit = .detach(layer:id)
                default: return (t,"bad stage lane")
                }
                result = layer.stageLane?.kind.rawValue ?? "new"
                _ = try StageLanes.apply(edit,in:&draft)
            case .review:
                _ = try ReviewDraftNote.add(to:&draft,frame:Int(a.from),text:a.text)
            case .pin, .movePin, .chain:
                let edit: LocalRigTools.Edit
                if self == .pin, !a.shape.isEmpty {
                    // Explicit shapes address the owner first. Never infer that a
                    // malformed legacy request meant the opposite addressing.
                    guard let layer = existing else { return (t,"no unique layer") }
                    if a.shape == "create" {
                        edit = .pin(layer:layer.id,name:a.switchTo,center:Vec2(a.x,a.y),radius:a.value)
                    } else {
                        guard let pin = StudioActions.exactBone(a.switchTo,in:p),
                              layer.boundBoneIDs.contains(pin.id) else { return (t,"bad pin owner") }
                        switch a.shape {
                        case "move": edit = .movePin(id:pin.id,time:t,position:Vec2(a.x,a.y))
                        case "radius": edit = .resizePin(layer:layer.id,id:pin.id,radius:a.value)
                        case "center": edit = .recenterPin(layer:layer.id,id:pin.id,center:Vec2(a.x,a.y),radius:a.value)
                        default: return (t,"bad local_pin")
                        }
                    }
                } else if self == .pin {
                    guard let art = StudioActions.exactLayer(a.switchTo,in:p) else { return (t,"no unique layer") }
                    edit = .pin(layer:art.id,name:a.target,center:Vec2(a.x,a.y),radius:a.size)
                } else if self == .movePin {
                    guard let pin = StudioActions.exactBone(a.target,in:p) else { return (t,"no unique bone") }
                    edit = .movePin(id:pin.id,time:t,position:Vec2(a.x,a.y))
                } else {
                    guard let sample = Samples(a.text,curve:false) else { return (t,"bad local_chain") }
                    edit = .chain(name:a.target,points:sample.points)
                }
                let ids = try LocalRigTools.apply(edit,in:&draft,overlay:a.hint == "overlay")
                if self == .pin, !a.shape.isEmpty { try ProjectFile.validate(draft) }
                if self == .chain || (self == .pin && (a.shape.isEmpty || a.shape == "create")) {
                    let names = Set(p.bones.map { TargetResolver.normalize($0.name) })
                    guard !ids.isEmpty, ids.allSatisfy({ id in
                        guard let b = draft.bone(id) else { return false }
                        return !names.contains(TargetResolver.normalize(b.name))
                    }) else { return (t,"bad " + rawValue) }
                }
                result = String(ids.count)
            case .brush:
                guard let samples = Samples(a.text,curve:false), let tip = VectorBrush.Tip(rawValue:a.shape),
                      a.hint == "new" ? freeName : existing != nil else { return (t,"bad vector_brush") }
                let id = try VectorBrush.apply(layerID:a.hint == "new" ? nil : existing?.id, tip:tip,
                    points:samples.points, pressure:samples.scalars, width:a.size, color:tip == .eraser ? "#252937" : a.color,
                    spacing:a.scaleX, angle:a.rotate, seed:Int(a.to), texture:tip == .stamp ? a.switchTo : nil,
                    pressureOpacity:Int(a.value),fixedWidth:a.side == "constant",time:t, in:&draft)
                guard let i = draft.layerIndex(id) else { return (t,"bad vector_brush") }
                if a.hint == "new" { draft.layers[i].name = a.target }
                let shapes = draft.layers[i].art?.shapes ?? []
                result = String(shapes.count)
                if a.value > 0 {
                    guard let response = shapes.last?.ink?.pressureSummary,
                          response.strength == Int(a.value) else { return (t,"bad vector_brush") }
                    result = "形状 \(shapes.count-1) · " + response.detail
                }
            case .curverAxis:
                guard let layer = existing, let easing = Easing(rawValue:a.ease) else { return (t,"bad curver_axis") }
                if a.shape == "tangent" {
                    let index = Int(a.from), point = Int(a.to)-1
                    guard let curves = layer.curvers, curves.indices.contains(index) else { return (t,"bad curver_axis") }
                    let track = curves[index]
                    var axis = track.sourceAxis(at:t) ?? track.neutralAxis
                    guard axis.tensions.indices.contains(point) else { return (t,"bad curver_axis") }
                    axis.tensions[point] = a.value
                    try draft.editCurverAxis(layerID:layer.id,index:index,time:t,points:axis.points,
                                             tensions:axis.tensions,easing:axis.easing,hold:axis.hold)
                } else {
                    let source = Samples(a.text,curve:true)
                    guard a.shape == "remove" || source != nil else { return (t,"bad curver_axis") }
                    try draft.editCurverAxis(layerID:layer.id,index:Int(a.from),time:t,points:source?.points,
                                              tensions:source?.scalars,easing:easing,hold:a.hold == 1)
                }
            case .curverLink:
                guard let layer = existing else { return (t,"no unique layer") }
                if a.shape == "share" {
                    guard let target = StudioActions.exactLayer(a.switchTo,in:p) else { return (t,"no unique layer") }
                    try draft.shareCurver(layerID:layer.id,index:Int(a.from),with:target.id,time:t)
                } else {
                    try draft.releaseCurver(layerID:layer.id,index:Int(a.from),eraseGroup:a.shape == "remove",time:t)
                }
            case .curverDial:
                guard let layer = existing, let bone = StudioActions.exactBone(a.switchTo,in:p),
                      let easing = Easing(rawValue:a.ease) else { return (t,"bad curver_dial") }
                let data = Samples(a.text,curve:true)
                guard a.shape == "remove" || data != nil else { return (t,"bad curver_dial") }
                try draft.editCurverDial(layerID:layer.id,index:Int(a.from),driver:bone.id,angle:a.rotate,
                                          offsets:data?.points,factors:data?.scalars,easing:easing,time:t)
            case .bend:
                let rest = a.hint.isEmpty ? nil : Samples(a.hint,curve:false)?.points
                guard let layer = existing, let samples = Samples(a.text,curve:true), let easing = Easing(rawValue:a.ease) else { return (t,"bad curver_key") }
                var bones = [UUID?]()
                if !a.switchTo.isEmpty {
                    for name in StudioSuite.names(a.switchTo) {
                        if name == "-" { bones.append(nil) }
                        else if let bone = StudioActions.exactBone(name,in:p) { bones.append(bone.id) }
                        else { return (t,"no unique bone") }
                    }
                }
                // A later key is not permission to silently rebind all
                // previous keys, change the radius or replace a rig.
                if let list = layer.curvers, list.indices.contains(Int(a.from)) {
                    let track = list[Int(a.from)]
                    guard track.start == Vec2(a.x,a.y), track.end == Vec2(a.moveX,a.moveY),
                          track.compress == (a.shape == "compress"), track.radius == a.size,
                          rest == nil || track.restPath == rest,
                          bones.isEmpty || track.bones == bones else { return (t,"bad curver_key") }
                }
                try draft.setCurver(layerID:layer.id, index:Int(a.from), start:Vec2(a.x,a.y), end:Vec2(a.moveX,a.moveY),
                    controls:samples.points, widths:samples.scalars, compress:a.shape == "compress", time:t, easing:easing,
                    hold:a.hold == 1, bones:bones, radius:a.size,restPath:rest)
            case .unbend:
                guard let layer = existing else { return (t,"no unique layer") }
                try draft.removeCurver(layerID:layer.id,index:Int(a.from),time:a.shape == "key" ? t : nil)
            case .patch:
                guard freeName, let source = StudioActions.exactLayer(a.switchTo,in:p),
                      let bone = StudioActions.exactBone(a.text,in:p) else { return (t,"bad patch_create") }
                let above = a.shape.isEmpty ? nil : StudioActions.exactLayer(a.shape,in:p)?.id
                guard a.shape.isEmpty || above != nil else { return (t,"bad patch_create") }
                _ = try JointPatch.apply(.create(name:a.target,source:source.id,bone:bone.id,offset:Vec2(a.x,a.y),
                    radius:a.size,color:a.color,liveFill:a.hint == "source",above:above),in:&draft)
            case .adjust, .remove:
                guard let id = existing?.id, existing?.jointPatch != nil else { return (t,"bad " + rawValue) }
                if self == .adjust {
                    let above = a.shape.isEmpty ? nil : StudioActions.exactLayer(a.shape,in:p)?.id
                    let source = a.switchTo.isEmpty ? nil : StudioActions.exactLayer(a.switchTo,in:p)?.id
                    let bone = a.text.isEmpty ? nil : StudioActions.exactBone(a.text,in:p)?.id
                    guard a.shape.isEmpty || above != nil, a.switchTo.isEmpty || source != nil,
                          a.text.isEmpty || bone != nil else { return (t,"bad patch_adjust") }
                    _ = try JointPatch.apply(.adjust(id:id,offset:Vec2(a.x,a.y),radius:a.size,color:a.color,
                        liveFill:a.hint == "source",above:above,source:source,bone:bone),in:&draft)
                } else { _ = try JointPatch.apply(.remove(id:id),in:&draft) }
            case .shutter:
                if a.shape == "layer" {
                    guard let layer = existing else { return (t, "no unique layer") }
                    var held = FilmExposure.heldIDs(in: draft)
                    if a.value == 0 { held.insert(layer.id) } else { held.remove(layer.id) }
                    try FilmExposure.setHeld(held, in: &draft)
                } else {
                    try FilmExposure(angle: a.rotate, samples: Int(a.from), grain: a.value, seed: Int(a.to),
                                     phase: a.x, profile: FilmExposure.Profile(rawValue: a.hint),
                                     readout: a.y == 0 ? nil : a.y).apply(to: &draft)
                }
            case .stereo:
                guard let layout = StereoLayout(rawValue:a.shape) else { return (t,"bad stereo_set") }
                try StereoEdit.set(baselineMM:a.from,convergenceM:a.to,layout:layout,swapEyes:a.hint == "swap").apply(to:&draft)
            case .mono: try StereoEdit.clear.apply(to:&draft)
            case .detach:
                guard let slot = Int(a.target) else { return (t,"bad media_detach") }
                try PortableMedia.detach(in:&draft,slot:slot)
            }
        } catch {
            if [.stereo,.shutter].contains(self), error is CompositeMaskGraph.Problem {
                return (t,"bad " + rawValue + ": " + error.localizedDescription)
            }
            return (t,"bad " + rawValue)
        }
        if [.curverLink,.curverDial,.unbend,.bend,.curverAxis].contains(self), let layer = existing {
            let stage = self == .curverLink && a.shape == "share" ? draft : p
            if let curves = stage.layer(layer.id)?.curvers, curves.indices.contains(Int(a.from)),
               let group = curves[Int(a.from)].sharedID { result = StudioInventory.sharedCurver(group,in:stage) }
        }
        guard draft != p else { return (t,"bad unchanged edit") }
        p = draft
        return (t,result)
    }

    func detail(_ a: ActionSpec, result: String) -> String {
        let index = Int(exactly:a.from) ?? 0
        switch self {
        case .followFK:
            let group = FKFollowEdit.Group(rawValue:a.shape) ?? .rotation
            let timing = index < 0 ? "提前 \(index.magnitude) 帧" : "延迟 \(index) 帧"
            return "跟随 \(a.switchTo) 的 FK \(group.title) · \(timing) · 混合 \(a.value) · 不烘焙"
        case .clearFK:
            let group = FKFollowEdit.Group(rawValue:a.shape) ?? .all
            return "解除 FK \(group.title)跟随；保留原有关键帧"
        case .resizePin:
            if a.hint == "remove" { return "从图层 \(a.switchTo) 删除针骨 \(a.target) 及其关键帧；保留底层蒙皮" }
            return "图层 \(a.switchTo) · 重算针骨权重，半径 \(a.size) px，保留关键帧"
        case .bindOffset: return "从指定姿态跟随 \(a.switchTo)，不改变原画坐标"
        case .clearOffset: return "解除骨骼和偏移矩阵；保留源画稿与骨骼，其他帧的位置会改变"
        case .perspective: return "转到 \(a.switchTo) · \(a.from)–\(a.to)s · \(a.rotate)° · 深度交接 \(a.value)"
            + (a.shape == "motion" ? " · 逐帧保留双稿动作" : " · 仅取起止姿势")
            + " · 写入中间骨架 \(result)、逐点键与切点" + (a.hint == "occlusion" ? "（允许单侧遮挡）" : "")
        case .controls:
            let set = a.shape == "branch" ? "及其整条分支" : a.shape == "list" ? "、" + a.switchTo : ""
            return set + " · " + (a.hint == "hide" ? "隐藏" : "显示") + " \(result) 根控制骨，不影响成片"
        case .moveCut: return "按工程帧率移动切点 · \(result)"
        case .deleteCut: return "移除 \(result) 处单个切点，不删除画稿"
        case .initial: return "默认视角改为 \(a.switchTo)，保留已有切点"
        case .discard: return "解散此组并删除其全部 \(result) 个切点；不删除骨骼或画稿"
        case .boneLane: return "控制骨骼 \(a.switchTo) 的分支"
        case .audioLane: return "关联第 \(index) 个混音片段；不写入音频文件"
        case .noteLane: return "\(a.from)–\(a.to)s · 仅编辑器注释，不是成片字幕\n" + a.text
        case .videoLane: return "为已导入的视频序列添加播放控制，不读取外部文件"
        case .meshLane: return "为现有模型投影添加播放控制"
        case .laneRange: return "\(a.from)–\(a.to)s" + (result == "audio" ? " · 修改混音，请手动重新发布" : "")
        case .lanePlay: return "源偏移 \(a.from)s · \(a.value) 倍速 · " + (a.hint == "loop" ? "循环" : "单次")
        case .laneMute: return (a.hint == "mute" ? "停用" : "启用") + (result == "audio" ? " · 修改混音，请手动重新发布" : "")
        case .laneText: return "替换注释全文为：\n" + a.text
        case .laneDetach: return result == "note" ? "删除该注释和控制层" : "解除专用层控制，保留底层素材"
        case .review: return "第 \(index) 帧 · 仅添加工程标记，不会发送、审批或发布\n" + a.text
        case .pin where !a.shape.isEmpty:
            let pin = "图层 \(a.target) · 针骨 \(a.switchTo)"
            switch a.shape {
            case "move": return "\(pin) · 世界坐标 (\(a.x),\(a.y))"
            case "radius": return "\(pin) · 调整半径为 \(a.value) px"
            case "center": return "\(pin) · 重设中心 (\(a.x),\(a.y)) · 半径 \(a.value) px · 保留位移键，轨迹随中心平移"
            default: return "\(pin) · 新建\(a.hint == "overlay" ? "叠加" : "")针骨 (\(a.x),\(a.y)) · 半径 \(a.value) px"
            }
        case .pin: return "图层 \(a.switchTo) · 静止坐标 (\(a.x),\(a.y)) · 半径 \(a.size) px · 保留底层蒙皮与原稿"
        case .movePin: return "绝对位置 (\(a.x),\(a.y)) · 写入横纵两个关键帧"
        case .chain: return "生成 \(result) 节可编辑骨链，尚未绑稿或接入 IK\n" + a.text
        case .brush:
            let label = a.hint == "new" ? "新图层" : "已有画稿"
            let tip = a.shape == "eraser" ? "擦除" : a.shape + " " + a.color
            let count = Samples(a.text,curve:false)?.points.count ?? 0
            let output = a.value > 0 ? (a.side == "constant" ? "等宽 · " : "变宽 · ") + result : "\(result) 个形状"
            return "\(label) · \(tip) · 宽 \(a.size) px · \(count) 个世界坐标点 · 结果 \(output)\n" + String(a.text.prefix(240)) + (a.text.count > 240 ? "…" : "")
        case .curverAxis:
            let affected = result == "ok" ? "" : result
            if a.shape == "remove" { return "删除曲线 \(index) 的原轴帧。最后一帧移除后恢复原始绑定" + affected }
            if a.shape == "tangent" {
                return "曲线 \(index) 第 \(Int(exactly:a.to) ?? 0) 点 · 切线倍率 \(a.value) · 写入本帧原轴，保留该时刻其余轴点与倍率" + affected
            }
            let ease = a.hold == 1 ? "保持" : a.ease
            return "曲线 \(index) 的原轴帧 · \(ease) · 不覆盖变形控制点和宽度键" + affected + "\n位置及切线倍率：" + a.text
        case .curverLink:
            if a.shape == "share" { return "曲线 \(index) 追加到 \(a.switchTo) · 共享静轴、时间键和拨杆；后续双向同步" + result }
            if a.shape == "local" { return "仅让本层曲线 \(index) 独立，保留全部动画 · 原" + result }
            return "从下列所有图层删除同一共享曲线及全部时间键和拨杆，保留其他曲线" + result
        case .curverDial:
            let head = "曲线 \(index) · \(a.switchTo) · \(a.rotate)°"
            return head + (result == "ok" ? "" : result) + (a.shape == "remove" ? " · 仅删除此角度，保留时间键" :
                " · \(a.ease) · 按原控制点顺序，位置偏移与宽度倍率：\n" + a.text)
        case .bend:
            let bones = a.switchTo.isEmpty ? "" : " · 骨骼 " + a.switchTo
            return "第 \(index) 号 · " + (a.shape == "compress" ? "可压缩" : "普通") + (result == "ok" ? "" : result) +
                " · 绑定轴 (\(a.x),\(a.y)) → (\(a.moveX),\(a.moveY)) · 半径 \(a.size)\(bones)" +
                (a.hint.isEmpty ? "" : "\n静轴：" + a.hint) + "\n控制点与宽度：" + a.text
        case .unbend:
            let affected = result == "ok" ? "" : result
            if a.shape == "key" { return "删除第 \(index) 号变形器此时的关键帧" + affected }
            return "仅删除本层第 \(index) 号变形器及其全部关键帧" + affected
        case .patch, .adjust:
            let link = (a.switchTo.isEmpty ? "" : "源 \(a.switchTo) · ") +
                       (a.text.isEmpty ? "" : "跟随 \(a.text) · ") +
                       (a.shape.isEmpty ? "" : "放在 \(a.shape) 上方 · ")
            let paint = a.hint == "source" ? "实时取源填充（含渐变动画，不含描边）" : "固定色 " + a.color
            return link + "骨骼局部偏移 (\(a.x),\(a.y)) · 半径 \(a.size) px · " + paint
        case .remove: return "只移除补片，保留源画稿与骨骼"
        case .shutter:
            if a.shape == "layer" {
                return a.target + (a.value == 0 ? " · 固定本帧的图层变换、透明度和换画。相机、父层与骨骼仍按快门采样" :
                    " · 恢复图层随快门采样") + "，未修改全局快门、未导出"
            }
            if a.rotate == 0 && a.value == 0 { return "关闭快门模糊和颗粒，未导出" }
            return "\(a.rotate)° · \(index) 次采样 · 颗粒 \(a.value) · 种子 \(Int(exactly:a.to) ?? 0) · 相位 \(a.x) · \(FilmExposure.Profile(rawValue:a.hint)?.title ?? "均匀") · \(FilmExposure(readout: a.y).scanTitle)，未导出"
        case .stereo: return "启用景深层级 · 基线 \(a.from) mm · 会聚 \(a.to) m · \(a.shape) · " + (a.hint == "swap" ? "交换左右眼" : "正常眼序") + "，未导出"
        case .mono: return "只清除立体输出设置，不删除深度和相机键"
        case .detach: return "解除槽位 \(a.target) 的外部关联；保留已嵌入的素材，不读写文件"
        }
    }
}

extension ActionSpec {
    /// Shared argument decoder for native validation and Agent receipts.
    /// A nil shape is the newly appended path. Never infer old pressure
    /// or original pigment from a legacy width or current RGB.
    var pressureInkRequest: (shape:Int?,percent:Int?,drift:InkStop.Drift?,swatch:InkStop.Swatch?)? {
        if preset == "vector_brush", shape == "freehand",
           let percent = Int(exactly:value), (1...100).contains(percent) { return (nil,percent,nil,nil) }
        guard preset == "ink_profile" else { return nil }
        let fields = text.components(separatedBy:" ")
        guard let first = fields.first, let slot = Int(first), (0...16383).contains(slot) else { return nil }
        if fields.count == 3, fields[1] == "压感透明",
           let percent = Int(fields[2]), (0...100).contains(percent) { return (slot,percent,nil,nil) }
        if fields.count == 4, fields[1] == "压感变色" {
            let choice:InkStop.Swatch
            switch fields[2] {
            case "主色": choice = .primary(fields[3])
            case "满压色": choice = .full(fields[3])
            default: return nil
            }
            return choice.valid ? (slot,nil,nil,choice) : nil
        }
        guard fields.count == 5, fields[1] == "压感变色", let h = Int(fields[2]),
              let s = Int(fields[3]), let v = Int(fields[4]) else { return nil }
        let drift = InkStop.Drift(hue:h,saturation:s,value:v)
        return drift.valid ? (slot,nil,drift,nil) : nil
    }
}
