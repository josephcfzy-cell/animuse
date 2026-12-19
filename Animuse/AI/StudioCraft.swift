import Foundation

/// New reviewed edit families share the same authoritative registry as the
/// original director. No preset may advertise itself without an executor,
/// a preview, argument checks, a live prerequisite and an intent policy.
protocol StudioOperation {
    var rawValue: String { get }
    var title: String { get }
    var spec: String { get }
    var requiredNumbers: [ActionSpec.CodingKeys] { get }
    func timed(_ mode: String) -> Bool
    func prerequisite(in p: Project) -> String?
    func requiresExactRequest(_ a: ActionSpec) -> Bool
    func valid(_ a: ActionSpec) -> Bool
    func apply(_ a: ActionSpec, at t: Double, in p: inout Project) -> (end:Double, status:String)
    func detail(_ a: ActionSpec, result: String) -> String
}
extension StudioDirector: StudioOperation {}

enum StudioRegistry {
    static func supportsLongReel(_ action:ActionSpec) -> Bool {
        // Bounded tracking is an absolute-frame edit. Full-source tracking
        // retains its existing late-playhead restriction.
        if action.preset == "track_motion" {
            return StudioProduction.trackingWindow(action) != nil && StudioProduction.valid(action)
        }
        // A late edit may only change the on/off state, or remove one
        // existing local reference. Do not whitelist the entire operation:
        // it also has modes that change the clock, blend order or source.
        return StudioActionEdit.isPlacementState(action) || supportsLongReel(action.preset)
    }
    static func supportsLongReel(_ id:String) -> Bool {
        // Angle membership is static and cannot rewrite even a future cut.
        // A stored Action key/track is addressed in local source time; it
        // cannot add a placement, retime the master, or extend the reel.
        id == StudioRigGroupEdit.id || id == StudioWeightTransfer.id ||
        StudioActionEdit.isSource(id) || id == StudioLayerCompUpdate.id || id == StudioMasterLift.id || id == StudioMasterInsertSpan.id || id == StudioMasterRelocate.id || id == StudioMasterOverwrite.id || id == StudioMasterExtract.id || id == StudioMasterSlip.id || id == StudioMasterSlide.id || id == StudioMasterRoll.id || id == StudioMasterSoundTake.id || id == StudioMasterPicture.id || id == StudioShotFraming.id || id == StudioBoneSquashStretch.id || StudioBatchEdit(rawValue:id) != nil || StudioDrawing(rawValue:id) != nil || (id.hasPrefix("style_") && StudioCraft(rawValue:id) != nil) ||
        StudioPointRig(rawValue:id) != nil || StudioWorkspace(rawValue:id) != nil || StudioEditorial(rawValue:id) != nil ||
            StudioLayerEffect(rawValue:id) != nil || StudioPerformance(rawValue:id) != nil || StudioInk(rawValue:id) != nil ||
            StudioContinuity(rawValue:id) != nil || StudioTimeline(rawValue:id) != nil || StudioSound(rawValue:id) != nil
    }
    static let operations: [any StudioOperation] = {
        var list = [any StudioOperation]()
        list.append(contentsOf: StudioDirector.allCases.map { $0 as any StudioOperation })
        list.append(contentsOf: StudioCraft.allCases.map { $0 as any StudioOperation })
        list.append(contentsOf: StudioDynamics.allCases.map { $0 as any StudioOperation })
        list.append(contentsOf: StudioWorkspace.allCases.map { $0 as any StudioOperation })
        list.append(contentsOf: StudioEditorial.allCases.map { $0 as any StudioOperation })
        list.append(contentsOf: StudioLayerEffect.allCases.map { $0 as any StudioOperation })
        list.append(contentsOf: StudioPerformance.allCases.map { $0 as any StudioOperation })
        list.append(contentsOf: StudioInk.allCases.map { $0 as any StudioOperation })
        list.append(contentsOf: StudioContinuity.allCases.map { $0 as any StudioOperation })
        list.append(contentsOf: StudioTimeline.allCases.map { $0 as any StudioOperation })
        list.append(contentsOf: StudioSound.allCases.map { $0 as any StudioOperation })
        list.append(contentsOf: StudioActionEdit.allCases.map { $0 as any StudioOperation })
        list.append(contentsOf: StudioPointRig.allCases.map { $0 as any StudioOperation })
        list.append(contentsOf: StudioBatchEdit.allCases.map { $0 as any StudioOperation })
        list.append(contentsOf: StudioDrawing.allCases.map { $0 as any StudioOperation })
        list.append(StudioBoneSquashStretch())
        list.append(StudioWeightTransfer())
        list.append(StudioRigGroupEdit())
        list.append(StudioLayerCompUpdate())
        list.append(StudioShotFraming())
        list.append(StudioMasterPicture())
        list.append(StudioMasterSoundTake())
        list.append(StudioMasterRoll())
        list.append(StudioMasterLift())
        list.append(StudioMasterInsertSpan())
        list.append(StudioMasterRelocate())
        list.append(StudioMasterOverwrite())
        list.append(StudioMasterExtract())
        list.append(StudioMasterSlip())
        list.append(StudioMasterSlide())
        return list
    }()
    static let byID = Dictionary(uniqueKeysWithValues: operations.map { ($0.rawValue, $0) })
    static let instructions = operations.map { "- " + $0.rawValue + ": " + $0.spec }.joined(separator:"\n")
}

/// Exactly the Bone inspector edit: no generated starter keys, guessed
/// character root, inverse-kinematic reach change, or app/file effects.
struct StudioBoneSquashStretch: StudioOperation {
    static let id = "bone_squash_stretch"
    static let examples = "例如「自动挤压拉伸 前臂 强度50%」或「关闭自动挤压拉伸 前臂」。请指定唯一骨名和整数百分比。"
    let rawValue = Self.id
    let title = "自动挤压拉伸"
    let spec = "Only on exact 自动挤压拉伸 骨名 强度50% or 关闭自动挤压拉伸 骨名. target exact unique local bone name or UUID, not IK targets or references. value required integer percentage 0..100 (0 disables); no other fields. Static bone-local width compensation only. Never add animation keys, choose a root implicitly, or extend IK reach."
    let requiredNumbers: [ActionSpec.CodingKeys] = [.value]
    func timed(_ mode: String) -> Bool { false }
    func requiresExactRequest(_ a: ActionSpec) -> Bool { true }
    func prerequisite(in p: Project) -> String? {
        let linked = Set(p.linkedSceneList.flatMap { $0.bones.values })
        return p.bones.contains(where:{ !$0.isIKTarget && !linked.contains($0.id) }) ? nil : "needs_local_articulated_bone"
    }
    func valid(_ a: ActionSpec) -> Bool {
        guard a.preset == rawValue, StudioSuite.validName(a.target), StudioSuite.integer(a.value,0...100) else { return false }
        var canonical = ActionSpec()
        canonical.preset = rawValue; canonical.target = a.target; canonical.value = a.value
        return a == canonical
    }
    func apply(_ a: ActionSpec, at t: Double, in p: inout Project) -> (end:Double,status:String) {
        guard valid(a), t.isFinite, t >= 0, t <= p.duration,
              let bone = StudioActions.exactBone(a.target,in:p) else { return (t,"bad squash/stretch arguments or bone") }
        var draft = p
        do {
            try draft.setBoneSquashStretch(bone.id,strength:a.value / 100)
            guard draft != p else { return (t,"bad unchanged edit") }
            try ProjectFile.validate(draft)
        } catch { return (t,"bad squash/stretch: " + error.localizedDescription) }
        p = draft
        return (t,detail(a,result:""))
    }
    func detail(_ a: ActionSpec, result: String) -> String {
        a.value == 0 ? "关闭自动挤压拉伸 · 原动画保留" : "自动挤压拉伸 \(a.value.formatted())% · 不改变关键帧或 IK 触及距离"
    }
    static func mentions(_ source: String) -> Bool {
        source.contains("自动挤压拉伸") || source.lowercased().contains(id)
    }
    static func command(_ source: String) -> ActionSpec? {
        let target = #"([^;；\n]{1,96}?)"#
        let parsed: (name:String,value:Double)
        if let m = StudioPhrases.match(#"自动挤压拉伸\s+"# + target + #"\s+强度\s*([0-9]{1,3})\s*[%％]"#,source),
           let value = Double(m[2]) {
            parsed = (m[1],value)
        } else if let m = StudioPhrases.match(#"关闭自动挤压拉伸\s+"# + target,source) {
            parsed = (m[1],0)
        } else { return nil }
        var action = ActionSpec()
        action.preset = id; action.target = parsed.name; action.value = parsed.value
        return Self().valid(action) ? action : nil
    }
}

/// These commands are document operations, not file or service calls. Times are
/// absolute (seconds, or zero-based frames when specified), never playhead offsets.
enum StudioCraft: String, CaseIterable, StudioOperation {
    case subject = "subject_camera", removeSubject = "subject_remove"
    case lens = "depth_lens", legacy = "depth_legacy"
    // Keep toggle semantics separate from a real +180° stop write. A
    // positive seam address is used by the existing scalar receipt only.
    static func turnMode(_ a: ActionSpec) -> Bool? {
        guard a.preset == "smart_channel" else { return nil }
        switch a.text {
        case "turn:on": return true
        case "turn:off": return false
        default: return nil
        }
    }
    static func isTurnCommand(_ a: ActionSpec) -> Bool {
        turnMode(a) != nil || (a.preset == "smart_driver" && a.text == "turn:key")
    }

    case driver = "smart_driver", record = "smart_record"
    case map = "mesh_map", unmap = "mesh_unmap"
    case ripple = "timeline_ripple"
    case addMesh = "mesh_add", changeMesh = "mesh_scene", tintMesh = "mesh_tint", removeMesh = "mesh_remove"
    case vertex = "mesh_vertex", removeVertex = "mesh_vertex_remove"
    case shape = "smart_shape", capture = "smart_capture", removeShape = "smart_shape_remove"
    case channel = "smart_channel", removeChannel = "smart_channel_remove"
    case styleNew = "style_new", styleCapture = "style_capture", styleLink = "style_link"
    case styleDetach = "style_detach", styleUpdate = "style_update", styleRename = "style_rename", styleDelete = "style_delete"
    case paintEdge = "paint_edge"
    case clearPaint = "paint_clear"
    case paint = "paint_style", key = "paint_key", link = "paint_link", detach = "paint_detach", removeKey = "paint_key_remove"

    var title: String {
        switch self {
        case .lens: return "物理景深"
        case .legacy: return "恢复传统景深"
        case .record: return "录制智能拨杆"
        case .driver: return "智能骨转盘键"
        case .map: return "三维网格贴图"
        case .unmap: return "解除网格贴图"
        case .subject: return "主体跟拍与自动构图"
        case .removeSubject: return "删除跟拍时段"
        case .ripple: return "时间线波纹编辑"
        case .addMesh: return "添加三维对象快照"
        case .changeMesh: return "调整三维场景"
        case .tintMesh: return "三维对象着色"
        case .removeMesh: return "移除三维对象"
        case .vertex: return "三维顶点动画"
        case .removeVertex: return "删除三维顶点键"
        case .shape: return "智能骨形变"
        case .capture: return "采样智能骨形变"
        case .removeShape: return "删除智能骨形变角度"
        case .channel: return "智能骨通道"
        case .removeChannel: return "删除智能骨通道角度"
        case .styleNew: return "新建共享样式"
        case .styleCapture: return "提取共享样式"
        case .styleLink: return "关联共享样式"
        case .styleDetach: return "解除共享样式"
        case .styleUpdate: return "更新共享样式"
        case .styleRename: return "共享样式改名"
        case .styleDelete: return "删除共享样式"
        case .clearPaint: return "清除渐变覆盖"
        case .paintEdge: return "渐变硬边"
        case .paint: return "共享渐变样式"
        case .key: return "共享渐变关键帧"
        case .link: return "关联渐变样式"
        case .detach: return "解除渐变样式"
        case .removeKey: return "删除渐变关键帧"
        }
    }

    private static let styleFields = "target exact style name; text one or more space-separated fields e.g. fill:#EFF4FF stroke:#112233FF width:6 brush:1,0.1,0.2,23,12. Colors #RRGGBB[AA], width 0.01..512, brush jitter px 0..64,width noise 0..1,color noise 0..1,integer seed 0..1000000,fps 0..60. No files; inspect paints."
    private static let styleSelection = "target vector layer, from zero-based shape; text comma-separated channels fill,stroke,width,brush. Solid fill only. Preserve all unmentioned properties."
    private static let ramp = "target vector layer; from zero-based shape index; switchTo style name 1..64; shape linear|radial. x,y start/centre and moveX,moveY end/focus in 0..1; radial also size radius 0.001..4. text='0:#264079 0.42:#DA593A 1:#FFD379FF' 2..32 ordered offset:hex stops. Repeat an offset for a hard edge; keep stop order. Affects ALL local uses."
    private static let dial = "target vector layer; switchTo bone; rotate signed degrees from rest (magnitude 0.01..180), value strength 0..2, ease linear|easeIn|easeOut|easeInOut."
    var spec: String {
        switch self {
        case .lens: return "target camera; from focal length 18..200 mm, to f-number 1.2..22, value sensor width 16..70 mm. For the literal 有限光圈景深 only, shape pupil, x blades 0 or 3..11, rotate -180..180 degrees, y squeeze 0.5..2. Exact lowercase fields; verify receipt with inspect_project scene. Projected mattes use bounded correlated pupil rays for raster delivery; can integrate a requested shutter, never Web/SVG. Unshaped legacy lens does not create an iris."
        case .legacy: return "target camera. Only on 恢复传统景深. Clear physical lens calibration, keep focus and current multiplane mode."
        case .record: return "target exact named action source, switchTo driver name, shape new|existing, rotate signed 0.01..180 degrees. Convert unmuted changes relative to the action's first pose to editable additive controls; no source or key deletion, never overwrite an occupied branch. No modifiers. Use smart_driver separately for playback."
        case .driver: return "target independent driver bone; from absolute seconds, rotate degrees -180..180 including neutral zero, ease linear|easeIn|easeOut|easeInOut. Validates resolved pose. Only for exact 整圈角度 requests on a driver with a looping layer channel: text=turn:key, 180 < abs(rotate) <= 3600. Never wrap the key."
        case .map: return "target projection, from object index 0..15, switchTo existing local embedded PNG layer. Keep OBJ UV, auto box UV when absent; preserves projective quads. Never read files."
        case .unmap: return "target projection, from object index 0..15. Only on 解除面片贴图 or 解除网格贴图. Source and UV remain."
        case .subject: return "target camera; switchTo 1..8 comma-separated exact layers. from,to absolute seconds. shape pan|frame; size margin 0.02..0.4, x lookAhead and y smooth 0..0.5s, value blend 0..0.8. Optional hint steady|handheld|impact for camera movement; omitted preserves an existing preset. Tracks flat, multiplane or perspective artwork bounds; respects existing depth/FOV/eye disparity. Re-save a legacy paused shot to enable depth tracking. Same snapped window updates; others must not overlap."
        case .removeSubject: return "target camera, from,to seconds of one exact existing shot. Only on 删除跟拍."
        case .ripple: return "Standalone. target timeline; from integer zero-based frame, value integer +N to insert holds or -N to remove [from,from+N), 1..144000. Only delete on exact 波纹删除. Changes duration and tracks, never republishes audio."
        case .addMesh: return "target existing projection, switchTo distinct existing single-model projection. Adds geometry snapshot to target's depth buffer, not a link, leaves source in place."
        case .changeMesh: return "target existing mesh layer; from integer -1 scene camera, 0 primary, 1..15 added object; shape channel, value scalar. x/y/z/dx/dy/dz ±20 (+z towards viewer); yaw/pitch/roll ±360; spin ±1440 (deltas or spin require 2+ frames). Objects sx/sy/sz 0.01..10; camera near 0.01..10, far 0.02..100, near<far, focal 0.1..5. Non-quad object with UV: uvx/uvy ±64, uscale/vscale 0.01..32, uvturn ±360 degrees, tile 1 repeat/0 clamp. Any object: opacity 0..1 enables sorted transparency; blend 1 enables full alpha, 0 resets opacity and restores coverage."
        case .tintMesh: return "target projection, from zero-based object 0..15, color #RRGGBB."
        case .removeMesh: return "target projection, from added object 1..15; remaining objects reindex. Only on 移除三维对象."
        case .vertex: return "target projection; from zero-based object 0..15, to vertex 0..8191, value zero-based mesh source frame 0..47; x,y,moveX local rest offsets X,Y,Z ±20. Rebuilds projection, not a global timeline key."
        case .removeVertex: return "target projection; from object index, to vertex index, value local mesh frame. Only on 删除三维顶点键."
        case .shape: return Self.dial + " text='0,8,0 2,-3,6' up to 512 unique zero-based pointIndex,dx,dy triples, local offsets. Inspect smart before picking points."
        case .capture: return Self.dial + " text exact compatible local vector source layer, from absolute seconds for snapshot; same layer permitted."
        case .removeShape: return "target vector layer, switchTo driver, rotate exact signed angle. Remove one corrective stop only on 删除智能骨形变."
        case .channel: return "target layer, bone, or camera; switchTo driver bone; rotate signed degrees from rest (magnitude 0.01..180); shape=effectBlur|effectGlowRadius|effectOutlineWidth|effectShadowBlur|effectShadowX|effectShadowY (local unbound vector/image/text, px additive ±64 radius, ±32 outline, ±128 offset; enable glow/outline/shadow first) or layerX|layerY|layerRotation|layerScaleX|layerScaleY|layerOpacity|layerSwitch|boneX|boneY|boneRotation|boneScaleX|boneScaleY|cameraX|cameraY|cameraZoom. target=camera, active multiplane: cameraFocus ±98m, cameraBlur ±36 (legacy; projected group mattes resolve per eye and shutter ray; inspect_bone_pose verifies dial stop and key), cameraPerspective ±1 (not 3D); 3D only: cameraYaw ±130, cameraPitch ±120, cameraRoll ±1440, cameraOrbitYaw ±140, cameraOrbitPitch ±110, cameraFOV ±110 (degrees), cameraDolly ±81.75m; physical defocus: cameraIris ±20.8 f-number, cameraFocalMM ±182, cameraSensorMM ±54. Vector layer only: fillR|fillG|fillB|strokeR|strokeG|strokeB ±255; fillGain|strokeGain ±1 (alpha × 1+delta); strokeWidth ±512; rampX|rampY ±4 box units, rampRotation ±3600 degrees, rampScale -0.99..9. Existing paint only; preserves shared styles. Omit text for the entire layer. For paint only: text=shape:2 targets zero-based source shape 2. For fillR/G/B or fillGain, text=shape:2/stop:1 targets only gradient stop 1 on that shape. Never broaden a requested scope. value additive delta above existing keys: XY ±16384, rotation ±3600, scale/zoom -0.99..9, opacity ±1, switch integer. ease linear|easeIn|easeOut|easeInOut. Exception: shape=layerVisibility, local vector/image/text, one driver, no text, ease=linear only; held Bool value 0=hide, 1=follow authored eye/gates; never opacity. Exact 开启整圈/关闭整圈 only: text=turn:on or text=turn:off, shape=layerX|layerY|layerRotation, rotate=180, value=0, ease=linear. Toggle the existing track, not the stop. First inspect +180 scope empty; require turn_ready before enabling. Both signed endpoints must match. Repeat that inspection after."
        case .removeChannel: return "target, switchTo, shape, rotate and same optional text=shape:2 or shape:2/stop:1 identify one smart_channel stop. Only on 删除智能骨通道."
        case .clearPaint: return "target vector layer, from zero-based shape. Only on 清除渐变覆盖. Removes gradient on this shape, not all linked shapes."
        case .styleNew: return "Create unused local style. " + Self.styleFields
        case .styleUpdate: return "Recolor ALL linked uses of these fields, including hidden ones. " + Self.styleFields
        case .styleCapture: return Self.styleSelection + " switchTo new style name. shape single or matches (only on explicit 全部匹配: all matching unlinked local shapes including hidden)."
        case .styleLink: return Self.styleSelection + " switchTo existing style name, replace these links only."
        case .styleDetach: return Self.styleSelection + " Only on 解除共享样式. Keep appearance."
        case .styleRename: return "target existing style name, switchTo new name. Only on 共享样式改名."
        case .styleDelete: return "target existing style name, only on 删除共享样式. Freeze all linked values."
        case .paintEdge: return "Only for exact 插入渐变硬边, 移动渐变硬边 or 渐变硬边键. target vector layer, switchTo exact paint style. from=shape index, to=stop index (zero-based), value=destination offset 0..1, x=absolute seconds (0 for base). shape insert (after stop) or move (group), both unkeyed; key moves group at x. Affects all local uses."
        case .paint: return Self.ramp + " Set base; cannot overwrite unrelated style."
        case .key: return Self.ramp + " to absolute seconds; keep stop count and gradient type. Link first."
        case .link: return "target vector layer, from zero-based shape, switchTo existing exact style name. Subsequent edits affect all uses."
        case .detach: return "target vector layer, from zero-based shape. Only on 解除渐变样式."
        case .removeKey: return "target vector layer, from zero-based shape, to absolute seconds. Removes one key across ALL linked uses. Only on 删除渐变键."
        }
    }
    var requiredNumbers: [ActionSpec.CodingKeys] {
        switch self {
        case .lens: return [.from,.to,.value]
        case .styleNew,.styleUpdate,.styleRename,.styleDelete: return []
        case .styleCapture,.styleLink,.styleDetach: return [.from]
        case .legacy: return []
        case .driver: return [.from,.rotate]
        case .map,.unmap: return [.from]
        case .subject: return [.from,.to,.size,.x,.y,.value]
        case .removeSubject,.removeKey: return [.from,.to]
        case .changeMesh,.ripple: return [.from,.value]
        case .addMesh: return []
        case .tintMesh,.removeMesh,.link,.detach,.clearPaint: return [.from]
        case .vertex: return [.from,.to,.value,.x,.y,.moveX]
        case .removeVertex: return [.from,.to,.value]
        case .shape,.channel: return [.rotate,.value]
        case .capture: return [.rotate,.value,.from]
        case .removeShape,.removeChannel,.record: return [.rotate]
        case .paintEdge: return [.from,.to,.value,.x]
        case .paint: return [.from,.x,.y,.moveX,.moveY]
        case .key: return [.from,.to,.x,.y,.moveX,.moveY]
        }
    }

    func timed(_ mode: String) -> Bool { false }
    func requiresExactRequest(_ a: ActionSpec) -> Bool {
        switch self {
        case .legacy,.unmap,.clearPaint,.removeSubject,.removeMesh,.removeVertex,.removeShape,.removeChannel,.removeKey,.detach: return true
        case .paintEdge,.styleDetach,.styleRename,.styleDelete: return true
        case .driver,.channel: return Self.isTurnCommand(a)
        case .lens: return a.shape == "pupil"
        case .styleCapture: return a.shape == "matches"
        case .ripple: return a.value < 0
        default: return false
        }
    }

    func prerequisite(in p: Project) -> String? {
        switch self {
        case .lens: return p.camera.multiplane?.enabled != true && p.camera.subjectCues?.contains(where:{ $0.tracksDepth != true }) == true ? "has_live_subject" : nil
        case .legacy: return p.camera.multiplane?.photoDefocus == nil ? "needs_physical_lens" : nil
        case .record: return p.actionList.isEmpty ? "needs_action" : nil
        case .driver: return p.bones.isEmpty ? "needs_bone" : nil
        case .map,.unmap:
            if self == .map && !p.layers.contains(where: { $0.kind == .image }) { return "needs_embedded_image" }
            return p.layers.contains { layer in
                guard let stage = layer.meshStage else { return false }
                return (0..<stage.objectCount).contains { i in
                    self == .map || (try? stage.hasSurface(i)) == true
                }
            } ? nil : (self == .map ? "needs_mesh" : "needs_mapped_mesh")
        case .subject: return p.layers.isEmpty ? "needs_art" : nil
        case .removeSubject: return p.camera.subjectCues?.isEmpty == false ? nil : "needs_subject_cue"
        case .ripple: return p.fileLinkedSceneList.isEmpty ? nil : "has_linked_scene"
        case .addMesh: return p.layers.lazy.filter { $0.meshStage != nil }.prefix(2).count == 2 ? nil : "needs_two_meshes"
        case .changeMesh,.vertex,.tintMesh: return p.layers.contains { $0.meshStage != nil } ? nil : "needs_mesh"
        case .removeMesh: return p.layers.contains { ($0.meshStage?.objectCount ?? 0) > 1 } ? nil : "needs_added_mesh"
        case .removeVertex:
            return p.layers.contains { layer in
                guard let scene = layer.meshStage?.scene else { return false }
                return !scene.primary.keys.isEmpty || scene.objects.contains { !$0.pose.keys.isEmpty }
            } ? nil : "needs_vertex_key"
        case .shape,.capture: return p.bones.isEmpty ? "needs_bone" : (p.layers.contains { $0.kind == .vector } ? nil : "needs_vector")
        case .removeShape: return p.layers.contains { $0.smartShapes?.isEmpty == false } ? nil : "needs_smart_shape"
        case .channel: return p.bones.isEmpty ? "needs_bone" : nil
        case .removeChannel:
            return p.camera.smartChannels?.isEmpty == false || p.bones.contains { $0.smartChannels?.isEmpty == false } ||
                p.layers.contains { $0.smartChannels?.isEmpty == false } ? nil : "needs_smart_channel"
        case .styleNew: return p.sharedStyles.count < 256 ? nil : "style_library_full"
        case .styleLink,.styleUpdate,.styleRename,.styleDelete: return p.sharedStyles.isEmpty ? "needs_shared_style" : nil
        case .styleDetach: return p.layers.contains { $0.art?.shapes.contains { $0.styleLinks != nil } == true } ? nil : "needs_style_link"
        case .styleCapture,.paint: return p.layers.contains { $0.kind == .vector } ? nil : "needs_vector"
        case .paintEdge,.key,.link,.detach: return p.paintStyles.isEmpty ? "needs_paint_style" : nil
        case .clearPaint: return p.layers.contains { $0.art?.shapes.contains { $0.gradient != nil } == true } ? nil : "needs_gradient"
        case .removeKey: return p.layers.contains { $0.art?.shapes.contains { $0.paintStyle?.keys.isEmpty == false } == true } ? nil : "needs_paint_key"
        }
    }
}
