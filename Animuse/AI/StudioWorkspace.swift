import Foundation

/// In-memory editorial operations only. Source discovery, refresh, file I/O and
/// render submission are NOT in this registry. Reuse the editors' typed mutators
/// on a draft, with the normal revision-bound review and one-step history.
enum StudioWorkspace: String, CaseIterable, StudioOperation {
    case bone = "bone_label"
    case create = "group_create"
    case reel = "extend_reel", snap = "layer_snap", pointSnap = "point_snap"
    case group = "group_composite", pass = "group_passthrough"
    case iris = "depth_iris", gaussian = "depth_gaussian"
    case aperture = "aperture_key", removeAperture = "aperture_remove"
    case metadata = "layer_metadata", erase = "layer_metadata_clear"
    case place = "link_place", local = "link_local", rig = "link_live_rig"
    case rigBoneKey = "link_rig_bone_key", rigBoneFollow = "link_rig_bone_follow"
    case rigLayerKey = "link_rig_layer_key", rigLayerFollow = "link_rig_layer_follow"
    case rigBoneDelete = "link_rig_bone_delete", rigLayerDelete = "link_rig_layer_delete"
    case rigVisibilityKey = "link_rig_visibility_key", rigVisibilityFollow = "link_rig_visibility_follow"
    case rigVisibilityDelete = "link_rig_visibility_delete"
    case rigDrawingKey = "link_rig_drawing_key", rigDrawingFollow = "link_rig_drawing_follow"
    case rigDrawingDelete = "link_rig_drawing_delete"
    case rigPointOffset = "link_rig_point_offset", rigPointFollow = "link_rig_point_follow"
    case rigPointKey = "link_rig_point_key", rigPointDelete = "link_rig_point_delete"
    case segment = "render_checkpoint", whole = "render_checkpoint_clear"

    var alwaysReviewsLiveRig: Bool {
        [.rig,.rigBoneKey,.rigBoneFollow,.rigBoneDelete,.rigLayerKey,.rigLayerFollow,.rigLayerDelete,
         .rigVisibilityKey,
         .rigVisibilityFollow,.rigVisibilityDelete,.rigDrawingKey,.rigDrawingFollow,.rigDrawingDelete,
         .rigPointOffset,.rigPointFollow,.rigPointKey,.rigPointDelete].contains(self)
    }

    enum RigStepKind: String {
        case visibility, drawing
    }

    var rigStepKind: RigStepKind? {
        switch self {
        case .rigVisibilityKey,.rigVisibilityFollow,.rigVisibilityDelete: return .visibility
        case .rigDrawingKey,.rigDrawingFollow,.rigDrawingDelete: return .drawing
        default: return nil
        }
    }

    var isRigScalarDelete: Bool { self == .rigBoneDelete || self == .rigLayerDelete }
    var hasRigScalarFrame: Bool { self == .rigBoneKey || self == .rigLayerKey || isRigScalarDelete }
    var rigScalarKind: String? {
        switch self {
        case .rigBoneKey,.rigBoneFollow,.rigBoneDelete: return "bone"
        case .rigLayerKey,.rigLayerFollow,.rigLayerDelete: return "layer"
        default: return nil
        }
    }

    var hasRigPointFrame: Bool { self == .rigPointKey || self == .rigPointDelete }
    var isRigPointEdit: Bool { self == .rigPointOffset || self == .rigPointFollow || hasRigPointFrame }

    static func rigPoint(_ shape:Double, _ command:Double, role:PointRef.Role) -> PointRef? {
        guard StudioSuite.integer(shape,0...4095), StudioSuite.integer(command,0...4095) else { return nil }
        return PointRef(shape:Int(shape),command:Int(command),role:role)
    }

    /// Existing anchor actions omit shape. Keep exactly one spelling per
    /// role; e.g. a misspelled control selector must never edit the endpoint.
    static func rigPoint(_ a:ActionSpec) -> PointRef? {
        let role:PointRef.Role
        switch a.shape {
        case "": role = .anchor
        case "controlIn": role = .controlIn
        case "controlOut": role = .controlOut
        default: return nil
        }
        return rigPoint(a.to,a.value,role:role)
    }

    // ActionSpec.ease has a historical easeInOut default. A separate,
    // explicit hint distinguishes an omitted curve from authored easing.
    static let rigCurveContract = " Optional hint=linear|easeIn|easeOut|easeInOut|segmentSmooth|segmentStep for explicit outgoing curve only. Omit to keep an existing curve (linear on new keys)."

    static let rigPointContract = "target exact live instance; switchTo original vector layer, NOT its copy. to/value = zero-based original shape/path-command indices. Omit shape for 锚点; set shape=controlIn for 入柄 (quadratic control or cubic C2), controlOut for 出柄 (cubic C1). Review and inspect_rig_point at the returned address, role and frame."

    var hasRigStepFrame: Bool {
        [.rigVisibilityKey,.rigVisibilityDelete,.rigDrawingKey,.rigDrawingDelete].contains(self)
    }

    var title: String {
        switch self {
        case .bone: return "控制骨标牌"
        case .create: return "新建隔离组"
        case .reel: return "延长片长"
        case .snap: return "吸附图层"
        case .pointSnap: return "吸附节点"
        case .group: return "隔离合成"
        case .pass: return "恢复穿透"
        case .aperture: return "光圈键"
        case .removeAperture: return "删除光圈键"
        case .iris: return "光斑光阑"
        case .gaussian: return "恢复高斯散焦"
        case .metadata: return "制作标注"
        case .erase: return "清除制作标注"
        case .place: return "定位引用组"
        case .local: return "引用组转本地"
        case .rig: return "新建实时角色引用"
        case .rigBoneKey: return "角色引用骨骼键"
        case .rigBoneFollow: return "角色引用骨骼恢复跟随"
        case .rigLayerKey: return "角色引用图层键"
        case .rigLayerFollow: return "角色引用图层恢复跟随"
        case .rigBoneDelete: return "角色引用骨骼删键"
        case .rigLayerDelete: return "角色引用图层删键"
        case .rigVisibilityKey: return "角色引用显隐键"
        case .rigVisibilityFollow: return "角色引用显隐恢复跟随"
        case .rigVisibilityDelete: return "角色引用显隐删键"
        case .rigDrawingKey: return "角色引用换画键"
        case .rigDrawingFollow: return "角色引用换画恢复跟随"
        case .rigDrawingDelete: return "角色引用换画删键"
        case .rigPointOffset: return "角色引用节点偏移"
        case .rigPointFollow: return "角色引用节点恢复跟随"
        case .rigPointKey: return "角色引用节点键"
        case .rigPointDelete: return "角色引用节点删键"
        case .segment: return "分段恢复"
        case .whole: return "清除分段恢复"
        }
    }

    var spec: String {
        switch self {
        case .bone: return "Explicit 控制骨标牌 only. target CSV 1..64 local bones, color #RRGGBB; text exact label or empty to erase. Does not rename or affect animation."
        case .create: return "target NEW local group name. switchTo comma-separated 2..64 distinct sibling layers. Can preserve different child depths within one externally anchored group. Wrap in one identity isolated group at highest selected stacking slot, preserving local animation."
        case .reel: return "target project, value final total integer frame count, never a delta. Extend only, max 3600s at 1..60fps, no mixer clips. Does not stretch action, audio or submit renders."
        case .pointSnap: return "吸附节点 only. Exact local visible vector target. from absolute seconds; to shape index, value command index (both zero-based); shape anchor|controlIn|controlOut; switchTo grid8|grid16|grid32|angle15|angle45|grid16Angle45. Optional text x|y for single grid axis. Key projected point (depth: film pixels); angle from prior anchor or handle owner. Never guess indices."
        case .snap: return "target ordered comma-separated 1..64 local layer names; first is primary. shape grid8|grid16|grid32|angle15|angle45|grid16Angle45. from absolute seconds. Align primary in document space; preserve relative arrangement."
        case .group: return "target local group. Isolated compositing after projecting each child at its own depth; shape one of \(BlendMode.allCases.map(\.rawValue).joined(separator:"|")), from absolute seconds; opacity -1 to preserve keys or 0..1 to key the group (not each child)."
        case .pass: return "target isolated group. Only on 恢复穿透. Requires no group mask. Restore pass-through; keep authored opacity."
        case .aperture: return "target camera. Lens enabled. from absolute seconds to nearest frame; value aperture 1.2..22; ease linear|easeIn|easeOut|easeInOut. Key iris opening, not blade shape."
        case .removeAperture: return "target camera. Only 删除光圈键; from exact key in seconds. Delete that one stop, leave shape and focal calibration alone."
        case .iris: return "target camera. Requires enabled physical depth (depth_lens). value integer iris blade count 0 (round) or 3..11, rotate angle -180..180 degrees, scaleX squeeze 0.5..2."
        case .gaussian: return "target camera. Only on 恢复高斯散焦. Clear iris shape, retain depth and lens calibration."
        case .metadata: return "Explicit 制作标注 only. target comma-separated 1..64 local layer names. Replace artist metadata only: switchTo CSV tags (max 32), shape red|orange|yellow|green|cyan|blue|purple|pink|gray|none, text exact note. Never infer missing note or tags. No engine tags."
        case .erase: return "Explicit 清除制作标注 only. target comma-separated 1..64 local layer names. Remove artist tags, note and label; never touch bindings."
        case .place: return "target existing linked wrapper by exact group name. from absolute seconds, x/y local pixel offsets ±16384, scaleX uniform scale 0.01..10, rotate ±3600 degrees, opacity 0..1. Host transform only. No source access."
        case .local: return "Explicit 引用组转本地 only. target exact existing linked wrapper name. Keep visible local snapshot, remove live association. No source access."
        case .rig: return "Exact. Create target source,text name?; place from seconds,x,y,scaleX,rotate,opacity. target→switchTo same src unless relative. copy_take 复制角色实例表演;copy_span 移植角色实例轴;paste_scalar_span 粘贴实例轴段;paste_relative_span 相对粘贴实例轴段 bone.x/y/rotation deltas, bone.scaleX/scaleY ratios, 双轴位移 bone.xy, 双轴缩放 bone.scaleXY;paste_step_span 粘贴实例阶跃;paste_point_span 粘贴实例节点段. Spans text src,hint axis/layer.opacity/visibility/drawing/0:2:controlOut,from/to frames,value dest. inspect_rig_take before/after; review."
        case .rigBoneKey: return "Explicit 角色引用骨骼键 only. target is an exact unique live instance wrapper name or group UUID; switchTo is the exact original bone name or UUID inside that instance's source. shape is rotation|x|y|scaleX|scaleY, from is a zero-based absolute frame, value is a requested track value (rotation ±180°, x/y ±800px, scale 0.1…3). Override exactly one private channel; do not move the original, other instances, or change IK/Smart controls. Always requires review." + Self.rigCurveContract
        case .rigBoneFollow: return "Explicit 角色引用骨骼恢复跟随 only. target is an exact unique live instance wrapper or group UUID, switchTo the exact original bone name or UUID, shape rotation|x|y|scaleX|scaleY. Clear all private keys of this one existing override and restore source inheritance. No other channel changes. Always requires review."
        case .rigLayerKey: return "Explicit 角色引用图层键 only. target is the exact live instance wrapper name or group UUID; switchTo is the exact original source layer name or UUID mapped into that instance, not the copied child ID or the wrapper. shape=x|y|rotation|scaleX|scaleY|opacity. from is a zero-based absolute frame. value is parent-space pixels ±16384, rotation ±3600 degrees, scale 0.01...10, opacity 0...1. Replace just one instance layer channel, never source, siblings, wrapper placement or visibility. Always requires review." + Self.rigCurveContract
        case .rigLayerFollow: return "Explicit 角色引用图层恢复跟随 only. target is the exact live instance wrapper name or group UUID; switchTo is the exact mapped original layer name or UUID. shape=x|y|rotation|scaleX|scaleY|opacity. Clear one existing private channel and restore its inherited animation. Never edit the original, other instances or other axes. Always requires review."
        case .rigBoneDelete,.rigLayerDelete:
            let kind = self == .rigBoneDelete ? "bone" : "layer"
            let axes = "rotation|x|y|scaleX|scaleY" + (self == .rigLayerDelete ? "|opacity" : "")
            return "Explicit " + title + " only. target exact live instance wrapper; switchTo exact original " + kind +
                ", not copy. shape=" + axes + ". from=absolute zero-based project frame of one private key. No value or hint. " +
                "Delete only that key; the last key resumes inheritance. Agent: inspect_rig_channel at this instance, source, kind=" +
                kind + ", channel and frame before AND after. Review required."
        case .rigVisibilityKey: return "Explicit 角色引用显隐键 only. target is the exact live instance wrapper name or group UUID; switchTo is its exact mapped original layer name or UUID, not the copy. from is a zero-based absolute frame; shape=show|hide. Step this instance's visibility only, not opacity, wrapper placement or the original. Always requires review."
        case .rigVisibilityFollow: return "Explicit 角色引用显隐恢复跟随 only. target is the exact live instance wrapper; switchTo its unique original layer. Names or UUIDs. Clear its existing private visibility keys and resume the source's visibility. Keep opacity, other tracks and instances. Always requires review."
        case .rigVisibilityDelete: return "Explicit 角色引用显隐删键 only. exact instance target, original layer switchTo, from zero-based absolute frame of the existing private key. Delete only that key, never a source key; removing the last resumes source inheritance. Always requires review."
        case .rigDrawingKey: return "Explicit 角色引用换画键 only. target is the exact live instance wrapper; switchTo is its original Switch layer; text is the exact direct source child, never an index or a materialized copy. Unique names or UUIDs. from is a zero-based absolute frame. Select this instance's drawing as a step without changing the source, siblings or shape artwork. Always requires review."
        case .rigDrawingFollow: return "Explicit 角色引用换画恢复跟随 only. target is the exact live instance wrapper; switchTo its original Switch layer. Unique names or UUIDs. Clear that private drawing sequence and resume the source. Never change other channels or instances. Always requires review."
        case .rigDrawingDelete: return "Explicit 角色引用换画删键 only. exact instance target, original Switch layer switchTo, from zero-based absolute frame of the existing private key. Delete only that key, never a source drawing; removing the last resumes source inheritance. Always requires review."
        case .rigPointOffset: return "Explicit 角色引用节点偏移 only. " + Self.rigPointContract + " x/y = static local pixel offsets from animated source (±4096 each, not both zero). Cannot overwrite keys."
        case .rigPointFollow: return "Explicit 角色引用节点恢复跟随 only. " + Self.rigPointContract + " Clear just this role's static offset or ALL its private keys. Never change other roles or the original."
        case .rigPointKey: return "Explicit 角色引用节点键 only. " + Self.rigPointContract + " from = zero-based absolute project frame. x/y = local pixel offsets from animated source (±4096 each); zero is a key. For ; or ； beats repeat once per stated frame, in order, same address."
        case .rigPointDelete: return "Explicit 角色引用节点删键 only. " + Self.rigPointContract + " from = zero-based absolute project frame containing a private key. Delete just that key; final deletion resumes following."
        case .segment: return "target project, value integer checkpoint duration in seconds 1..600. Save a recovery recipe only. Does not queue, render, overwrite or export."
        case .whole: return "target project, only on 清除分段恢复. Clear checkpoint recipe only, not queue files, media or completed frames."
        }
    }

    var requiredNumbers: [ActionSpec.CodingKeys] {
        switch self {
        case .group: return [.from,.opacity]
        case .rigBoneKey,.rigLayerKey: return [.from,.value]
        case .rigBoneDelete,.rigLayerDelete: return [.from]
        case .rigPointOffset: return [.to,.value,.x,.y]
        case .rigPointKey: return [.to,.value,.from,.x,.y]
        case .rigPointDelete: return [.to,.value,.from]
        case .rigPointFollow: return [.to,.value]
        case .rigVisibilityKey,.rigVisibilityDelete,.rigDrawingKey,.rigDrawingDelete: return [.from]
        case .iris: return [.value,.rotate,.scaleX]
        case .place: return [.from,.x,.y,.scaleX,.rotate,.opacity]
        case .segment,.reel: return [.value]
        case .aperture: return [.from,.value]
        case .removeAperture,.snap: return [.from]
        case .pointSnap: return [.from,.to,.value]
        default: return []
        }
    }
    func timed(_ mode: String) -> Bool { false }
    func requiresExactRequest(_ a: ActionSpec) -> Bool {
        switch self {
        case .bone,.pass,.gaussian,.metadata,.erase,.local,.whole,.removeAperture,.pointSnap: return true
        default: return alwaysReviewsLiveRig
        }
    }
    func prerequisite(in p: Project) -> String? {
        switch self {
        case .bone: return p.bones.isEmpty ? "needs_local_bones" : nil
        case .create: return p.layers.count < 2 ? "needs_sibling_layers" : nil
        case .group:
            let local = LayerMetadataEdit.localIDs(in:p).subtracting(p.linkedSceneList.map(\.groupID))
            return p.layers.contains { $0.kind == .group && $0.stageLane == nil && local.contains($0.id) } ? nil : "needs_local_group"
        case .reel: return FrameClock.editingRates.contains(p.fps) && p.duration < 3600 && p.audioArrangement?.clips.isEmpty != false ? nil : "needs_unmixed_extensible_timeline"
        case .pass: return p.layers.contains { $0.isolatedGroup == true } ? nil : "needs_isolated_group"
        case .removeAperture: return p.camera.multiplane?.enabled == true && p.camera.multiplane?.photoDefocus?.irisStops?.isEmpty == false ? nil : "needs_keyed_lens"
        case .aperture,.iris: return p.camera.multiplane?.enabled == true && p.camera.multiplane?.photoDefocus != nil ? nil : "needs_enabled_lens"
        case .gaussian: return p.camera.multiplane?.photoDefocus?.iris == nil ? "needs_iris" : nil
        case .pointSnap: return p.layers.contains { $0.kind == .vector && $0.art?.isEmpty == false && $0.jointPatch == nil && $0.pointAnimation?.clothLayout == nil && !p.paintReadOnlyLayers.contains($0.id) } ? nil : "needs_local_vector"
        case .metadata,.snap: return p.layers.isEmpty ? "needs_local_layers" : nil
        case .erase: return p.layers.contains { $0.production != nil } ? nil : "needs_artist_metadata"
        case .place,.local: return p.linkedSceneList.isEmpty ? "needs_existing_local_reference" : nil
        case .rigBoneKey,.rigLayerKey: return p.liveRigReferences.isEmpty ? "needs_existing_live_rig" : nil
        case .rigPointOffset,.rigPointKey:
            return p.liveRigReferences.contains { link in
                link.layers.keys.contains { p.layer($0).map(LinkedScenes.canEditLiveRigPoints) == true }
            } ? nil : "needs_live_rig_source_vector"
        case .rigPointDelete:
            return p.liveRigReferences.contains { link in
                link.rigPointOverrideList.contains { $0.keys?.isEmpty == false }
            } ? nil : "needs_live_rig_point_key"
        case .rigPointFollow:
            return p.liveRigReferences.contains { !$0.rigPointOverrideList.isEmpty } ? nil : "needs_live_rig_source_point_override"
        case .rigVisibilityKey: return p.liveRigReferences.isEmpty ? "needs_existing_live_rig" : nil
        case .rigVisibilityFollow,.rigVisibilityDelete: return p.liveRigReferences.contains { !$0.rigVisibilityChannelList.isEmpty } ?
            nil : "needs_existing_live_rig_visibility_override"
        case .rigDrawingKey: return p.liveRigReferences.contains { link in
            link.layers.keys.contains { id in
                guard let layer = p.layer(id) else { return false }
                return VectorSwitchInterpolation.ordinary(layer) && !layer.childIDs.isEmpty
            }
        } ? nil : "needs_existing_live_rig_switch"
        case .rigDrawingFollow,.rigDrawingDelete: return p.liveRigReferences.contains { !$0.rigDrawingChannelList.isEmpty } ?
            nil : "needs_existing_live_rig_drawing_override"
        case .rigLayerFollow,.rigLayerDelete: return p.liveRigReferences.contains { !$0.rigLayerChannelList.isEmpty } ?
            nil : "needs_existing_live_rig_layer_channel_override"
        case .rigBoneFollow,.rigBoneDelete: return p.liveRigReferences.contains { !$0.rigBoneChannelList.isEmpty } ?
            nil : "needs_existing_live_rig_channel_override"
        case .rig:
            let links = p.liveRigReferences
            return (links.count < LinkedScene.liveRigLimit &&
                    p.linkedSceneList.count < LinkedScene.linkedSceneLimit &&
                    p.layers.contains(where:{ p.mayReferenceRig($0) })) ||
                links.contains(where:{ from in links.contains { LinkedScenes.mayTransferRigTake(from,to:$0) } }) ||
                links.filter({ $0.rigBoneChannelList.contains { row in
                    LinkedScenes.RigScalarAxis.bone(row.channel).relativeRange != nil
                } }).count >= 2 ? nil : "needs_rig_source_capacity_or_compatible_instances"
        case .segment: return FrameClock.editingRates.contains(p.fps) && p.duration > 0 && p.duration <= 3600 ? nil : "needs_delivery_frame_rate_and_duration"
        case .whole: return p.renderCheckpointSeconds == nil ? "needs_checkpoint_recipe" : nil
        }
    }

    static func tags(_ raw: String) -> [String]? {
        if raw.isEmpty { return [] }
        guard raw.utf8.count <= 4096 else { return nil }
        let tags = StudioSuite.names(raw)
        guard tags.allSatisfy(StudioSuite.validName), LayerProduction.cleanedTags(tags) == tags else { return nil }
        return tags
    }

    /// Reconstituting a canonical action prevents unrelated fields (including
    /// silently supplied transforms, lifecycle flags and external payloads).
    func valid(_ a: ActionSpec) -> Bool {
        guard a.preset == rawValue, StudioSuite.validName(a.target) else { return false }
        var c = ActionSpec()
        c.preset = rawValue; c.target = a.target
        switch self {
        case .bone:
            let names = StudioSuite.names(a.target)
            guard (1...64).contains(names.count), StudioDynamics.Arguments.unique(names),
                  RigVisibility.validColor(a.color), a.text.isEmpty || Bone.validControlLabel(a.text) else { return false }
            c.color = a.color; c.text = a.text
        case .create:
            guard a.switchTo.utf8.count <= 4096, StudioSuite.names(a.target).count == 1 else { return false }
            let members = StudioSuite.names(a.switchTo)
            guard (2...64).contains(members.count), StudioDynamics.Arguments.unique(members) else { return false }
            c.switchTo = a.switchTo
        case .group:
            guard BlendMode(rawValue:a.shape) != nil, (0...86400).contains(a.from),
                  a.opacity == -1 || (0...1).contains(a.opacity) else { return false }
            c.shape = a.shape; c.from = a.from; c.opacity = a.opacity
        case .rigBoneDelete,.rigLayerDelete:
            guard StudioSuite.validName(a.switchTo), StudioSuite.integer(a.from,0...FrameClock.maxProductionFrames),
                  let kind = rigScalarKind, LinkedScenes.RigScalarAxis(code:kind+"."+a.shape) != nil
            else { return false }
            c.switchTo = a.switchTo; c.shape = a.shape; c.from = a.from
        case .rigBoneKey,.rigBoneFollow:
            if self == .rigBoneKey && !a.hint.isEmpty {
                guard let e = Easing(rawValue:a.hint), LinkedScene.rigInterpolations.contains(e) else { return false }
                c.hint = a.hint
            }
            guard StudioSuite.validName(a.switchTo), let channel = BoneProperty(rawValue:a.shape)
            else { return false }
            c.switchTo = a.switchTo; c.shape = channel.rawValue
            if self == .rigBoneKey {
                guard StudioSuite.integer(a.from,0...FrameClock.maxProductionFrames), channel.range.contains(a.value)
                else { return false }
                c.from = a.from; c.value = a.value
            }
        case .rigLayerKey,.rigLayerFollow:
            if self == .rigLayerKey && !a.hint.isEmpty {
                guard let e = Easing(rawValue:a.hint), LinkedScene.rigInterpolations.contains(e) else { return false }
                c.hint = a.hint
            }
            guard StudioSuite.validName(a.switchTo), let channel = LayerProperty(rawValue:a.shape)
            else { return false }
            c.switchTo = a.switchTo; c.shape = channel.rawValue
            if self == .rigLayerKey {
                guard StudioSuite.integer(a.from,0...FrameClock.maxProductionFrames),
                      channel.rigOverrideRange.contains(a.value) else { return false }
                c.from = a.from; c.value = a.value
            }
        case .rigVisibilityKey,.rigVisibilityFollow,.rigVisibilityDelete,.rigDrawingKey,.rigDrawingFollow,.rigDrawingDelete:
            guard StudioSuite.validName(a.switchTo) else { return false }
            c.switchTo = a.switchTo
            if hasRigStepFrame {
                guard StudioSuite.integer(a.from,0...FrameClock.maxProductionFrames) else { return false }
                c.from = a.from
            }
            if self == .rigVisibilityKey {
                guard ["show","hide"].contains(a.shape) else { return false }
                c.shape = a.shape
            }
            if self == .rigDrawingKey {
                guard StudioSuite.validName(a.text) else { return false }
                c.text = a.text
            }
        case .rigPointOffset,.rigPointFollow,.rigPointKey,.rigPointDelete:
            guard StudioSuite.validName(a.switchTo), Self.rigPoint(a) != nil else { return false }
            c.switchTo=a.switchTo; c.to=a.to; c.value=a.value; c.shape=a.shape
            if hasRigPointFrame {
                guard StudioSuite.integer(a.from,0...FrameClock.maxProductionFrames) else { return false }
                c.from=a.from
            }
            if self == .rigPointOffset || self == .rigPointKey {
                guard a.x.isFinite, a.y.isFinite, LinkedScenes.liveRigPointRange.contains(a.x), LinkedScenes.liveRigPointRange.contains(a.y),
                      self == .rigPointKey || a.x != 0 || a.y != 0 else { return false }
                c.x=a.x; c.y=a.y
            }
        case .pass,.local: break
        case .rig:
            if a.shape == "paste_point_span" {
                guard StudioSuite.validName(a.switchTo), StudioSuite.validName(a.text),
                      TargetResolver.normalize(a.target) != TargetResolver.normalize(a.switchTo),
                      StudioWorkspace.rigPointSpan(a) != nil else { return false }
                c.shape = a.shape; c.switchTo = a.switchTo; c.text = a.text; c.hint = a.hint
                c.from = a.from; c.to = a.to; c.value = a.value
                return c == a
            }
            if a.shape == "paste_step_span" {
                guard StudioSuite.validName(a.switchTo), StudioSuite.validName(a.text),
                      TargetResolver.normalize(a.target) != TargetResolver.normalize(a.switchTo),
                      StudioWorkspace.rigStepSpan(a) != nil else { return false }
                c.shape = a.shape; c.switchTo = a.switchTo; c.text = a.text; c.hint = a.hint
                c.from = a.from; c.to = a.to; c.value = a.value
                return c == a
            }
            if Self.rigScalarShapes.contains(a.shape) {
                guard StudioSuite.validName(a.switchTo), StudioSuite.validName(a.text),
                      TargetResolver.normalize(a.target) != TargetResolver.normalize(a.switchTo),
                      StudioWorkspace.rigSpan(a) != nil else { return false }
                c.shape = a.shape; c.switchTo = a.switchTo; c.text = a.text; c.hint = a.hint
                c.from = a.from; c.to = a.to; c.value = a.value
                return c == a
            }
            if a.shape == "copy_take" {
                guard StudioSuite.validName(a.switchTo),
                      TargetResolver.normalize(a.target) != TargetResolver.normalize(a.switchTo) else { return false }
                c.shape = a.shape; c.switchTo = a.switchTo
                return c == a
            }
            guard a.target.count <= 160, a.text.isEmpty ||
                    (a.text.count <= 64 && StudioSuite.validName(a.text) && UUID(uuidString:a.text) == nil)
            else { return false }
            c.text = a.text
            if a.shape == "place" {
                guard (0...86400).contains(a.from), abs(a.x) <= 16384, abs(a.y) <= 16384,
                      (0.01...10).contains(a.scaleX), abs(a.rotate) <= 3600, (0...1).contains(a.opacity)
                else { return false }
                c.shape = a.shape; c.from = a.from; c.x = a.x; c.y = a.y
                c.scaleX = a.scaleX; c.rotate = a.rotate; c.opacity = a.opacity
            }
        case .iris:
            guard a.target == "camera", a.value == 0 || StudioSuite.integer(a.value,3...11),
                  abs(a.rotate) <= 180, (0.5...2).contains(a.scaleX) else { return false }
            c.value = a.value; c.rotate = a.rotate; c.scaleX = a.scaleX
        case .aperture,.removeAperture:
            guard a.target == "camera", (0...86400).contains(a.from) else { return false }
            c.from = a.from
            if self == .aperture {
                guard (1.2...22).contains(a.value), let e = Easing(rawValue:a.ease), e != .bezier else { return false }
                c.ease = a.ease; c.value = a.value
            }
        case .gaussian: guard a.target == "camera" else { return false }
        case .pointSnap:
            guard (0...86400).contains(a.from), StudioSuite.integer(a.to,0...4095),
                  StudioSuite.integer(a.value,0...8191), PointRef.Role(rawValue:a.shape) != nil,
                  let preset = CanvasSnap.Preset(rawValue:a.switchTo), preset != .off,
                  a.text.isEmpty || (preset.angleDegrees == nil && ["x","y"].contains(a.text)) else { return false }
            c.from = a.from; c.to = a.to; c.value = a.value
            c.switchTo = a.switchTo; c.shape = a.shape; c.text = a.text
        case .metadata,.erase,.snap:
            let names = StudioSuite.names(a.target)
            guard (1...64).contains(names.count), StudioDynamics.Arguments.unique(names) else { return false }
            if self == .snap {
                guard (0...86400).contains(a.from), a.shape != "off", CanvasSnap.Preset(rawValue:a.shape) != nil else { return false }
                c.shape = a.shape; c.from = a.from
            }
            if self == .metadata {
                guard let tags = Self.tags(a.switchTo),
                      a.shape == "none" || LayerProduction.Color(rawValue:a.shape) != nil,
                      LayerProduction.cleanedNote(a.text) == a.text,
                      a.text.isEmpty || (a.text.rangeOfCharacter(from:.controlCharacters.union(.init(charactersIn:"/\\;；"))) == nil),
                      !(tags.isEmpty && a.shape == "none" && a.text.isEmpty) else { return false }
                c.shape = a.shape; c.switchTo = a.switchTo; c.text = a.text
            }
        case .place:
            guard (0...86400).contains(a.from), abs(a.x) <= 16384, abs(a.y) <= 16384,
                  (0.01...10).contains(a.scaleX), abs(a.rotate) <= 3600, (0...1).contains(a.opacity) else { return false }
            c.from = a.from; c.x = a.x; c.y = a.y; c.scaleX = a.scaleX; c.rotate = a.rotate; c.opacity = a.opacity
        case .reel:
            guard a.target == "project", StudioSuite.integer(a.value,1...FrameClock.maxProductionFrames) else { return false }
            c.value = a.value
        case .segment:
            guard a.target == "project", StudioSuite.integer(a.value,1...600) else { return false }
            c.value = a.value
        case .whole: guard a.target == "project" else { return false }
        }
        return c == a
    }

    func apply(_ a: ActionSpec, at t: Double, in p: inout Project) -> (end: Double, status: String) {
        guard valid(a), t.isFinite, t >= 0, t <= p.duration else { return (t,"bad studio arguments") }
        let bad = "bad " + rawValue
        guard prerequisite(in:p) == nil else { return (t,bad) }
        var draft = p
        var result = "ok"
        do {
            switch self {
            case .bone:
                let names = StudioSuite.names(a.target)
                let ids = names.compactMap { StudioActions.exactBone($0,in:p)?.id }
                guard ids.count == names.count else { return (t,bad) }
                let changed = try RigVisibility.annotate(bones:ids,label:a.text.isEmpty ? nil : a.text,color:a.color,in:&draft)
                result = "\(changed) 根控制骨 · \(a.color) · " + (a.text.isEmpty ? "移除标牌" : "标牌「\(a.text)」")
            case .create:
                let names = StudioSuite.names(a.switchTo)
                let ids = names.compactMap { StudioActions.exactLayer($0,in:p)?.id }
                guard ids.count == names.count, Set(ids).count == ids.count,
                      !p.layers.contains(where:{ TargetResolver.normalize($0.name) == TargetResolver.normalize(a.target) }) else { return (t,bad) }
                _ = try GroupCompositeEdit.create(name:a.target,members:ids,in:&draft)
                result = "把 \(ids.count) 个同级层合成为隔离组，按所选最高层安排组顺序\n\(a.switchTo)"
            case .group,.pass:
                guard let l = StudioActions.exactLayer(a.target,in:p), l.kind == .group,
                      LayerMetadataEdit.localIDs(in:p).contains(l.id),
                      a.from <= p.duration,
                      self != .pass || l.isolatedGroup == true else { return (t,bad) }
                let blend = BlendMode(rawValue:a.shape) ?? .normal
                try GroupCompositeEdit.apply(target:l.id,isolate:self == .group,blend:blend,
                                             opacity:a.opacity == -1 ? nil : a.opacity,at:a.from,in:&draft)
                result = self == .group ? "整组合成一次 · " + blend.displayName : "恢复子图层穿透，保留组透明度轨"
            case .iris:
                try PhotographicDepthEdit.apply(.iris(blades:Int(a.value),angle:a.rotate,squeeze:a.scaleX),in:&draft)
                result = StudioWorkspaceReadback.optics(draft,at:t)
            case .aperture,.removeAperture:
                if self == .aperture {
                    guard let ease = Easing(rawValue:a.ease) else { return (t,bad) }
                    try PhotographicDepthEdit.apply(.apertureKey(time:a.from,fNumber:a.value,ease:ease),in:&draft)
                    let keyTime = draft.camera.multiplane?.photoDefocus?.irisStops?.key(at:a.from,tolerance:1e-8)?.time ??
                        min(draft.duration,(a.from * draft.frameRate).rounded()/draft.frameRate)
                    result = "\(keyTime)s · f/\(a.value) · \(a.ease)"
                } else {
                    try PhotographicDepthEdit.apply(.removeApertureKey(time:a.from),in:&draft)
                    result = "删除 \(a.from)s 光圈键，不改变光阑形状"
                }
            case .gaussian:
                try PhotographicDepthEdit.apply(.gaussian,in:&draft)
                result = "只重置散焦形状；保留焦距、光圈及对焦轨"
            case .rigBoneDelete,.rigLayerDelete:
                guard let deletion = RigScalarDeletion(a,in:p) else { return (t,bad) }
                try deletion.apply(in:&draft)
                guard deletion.matches(draft,original:p) else { return (t,bad) }
                result = deletion.summary
            case .rigBoneKey,.rigBoneFollow:
                guard let link = StudioActions.exactLiveRig(a.target,in:p),
                      let bone = StudioActions.exactLiveRigSourceBone(a.switchTo,of:link,in:p),
                      let original = p.bone(bone),
                      let channel = BoneProperty(rawValue:a.shape) else { return (t,bad) }
                let wrapper = p.layer(link.groupID)?.name ?? a.target
                if self == .rigBoneKey, let frame = Int(exactly:a.from) {
                    try draft.editRigReferenceChannel(link.groupID,sourceBone:bone,channel:channel,edit:.key(frame:frame,value:a.value,outgoing:Easing(rawValue:a.hint)))
                    result = "仅「\(wrapper)」的源骨「\(original.name)」 · \(channel.rawValue) · 第 \(frame) 帧 = \(a.value)；保留源骨、其它实例和通道"
                    if let ease = Easing(rawValue:a.hint) { result += "；出段：" + LinkedScene.rigInterpolationTitle(ease) }
                } else {
                    guard link.rigBoneChannelList.contains(where:{ $0.source == bone && $0.channel == channel })
                    else { return (t,bad) }
                    try draft.editRigReferenceChannel(link.groupID,sourceBone:bone,channel:channel,edit:.followSource)
                    result = "移除「\(wrapper)」中「\(original.name)」的 \(channel.rawValue) 本地键，恢复该通道跟随来源"
                }
            case .rigLayerKey,.rigLayerFollow:
                guard let link = StudioActions.exactLiveRig(a.target,in:p),
                      let layerID = StudioActions.exactLiveRigSourceLayer(a.switchTo,of:link,in:p),
                      let original = p.layer(layerID),
                      let channel = LayerProperty(rawValue:a.shape) else { return (t,bad) }
                let wrapper = p.layer(link.groupID)?.name ?? a.target
                if self == .rigLayerKey {
                    guard let frame = Int(exactly:a.from) else { return (t,bad) }
                    try draft.editRigReferenceLayerChannel(link.groupID,sourceLayer:layerID,channel:channel,
                                                           edit:.key(frame:frame,value:a.value,outgoing:Easing(rawValue:a.hint)))
                    result = "仅「\(wrapper)」的源层「\(original.name)」 · \(channel.title) · 第 \(frame) 帧 = \(a.value)；保留原件、其他实例和通道"
                    if let ease = Easing(rawValue:a.hint) { result += "；出段：" + LinkedScene.rigInterpolationTitle(ease) }
                } else {
                    guard link.rigLayerChannelList.contains(where:{ $0.source == layerID && $0.channel == channel })
                    else { return (t,bad) }
                    try draft.editRigReferenceLayerChannel(link.groupID,sourceLayer:layerID,channel:channel,edit:.followSource)
                    result = "移除「\(wrapper)」中「\(original.name)」的 \(channel.title) 本地键，恢复该通道跟随来源"
                }
            case .rigVisibilityKey,.rigVisibilityFollow,.rigVisibilityDelete,.rigDrawingKey,.rigDrawingFollow,.rigDrawingDelete:
                guard let link = StudioActions.exactLiveRig(a.target,in:p),
                      let layerID = StudioActions.exactLiveRigSourceLayer(a.switchTo,of:link,in:p),
                      let original = p.layer(layerID) else { return (t,bad) }
                let label = "「\(p.layer(link.groupID)?.name ?? a.target)」的原层「\(original.name)」"
                switch self {
                case .rigVisibilityKey:
                    guard let frame = Int(exactly:a.from) else { return (t,bad) }
                    try draft.editRigReferenceVisibility(link.groupID,sourceLayer:layerID,
                                                         edit:.key(frame:frame,visible:a.shape == "show"))
                    result = label + " · 第 \(frame) 帧起" + (a.shape == "show" ? "显示" : "隐藏") + "，不修改不透明度或原件"
                case .rigVisibilityFollow:
                    guard link.rigVisibilityChannelList.contains(where:{ $0.source == layerID }) else { return (t,bad) }
                    try draft.editRigReferenceVisibility(link.groupID,sourceLayer:layerID,edit:.followSource)
                    result = label + " · 移除本地显隐键，恢复跟随"
                case .rigVisibilityDelete:
                    guard let frame = Int(exactly:a.from), let count = p.frameClock.count(seconds:p.duration),
                          frame < count, let row = link.rigVisibilityChannelList.first(where:{ $0.source == layerID }),
                          let key = row.keys.first(where:{ abs($0.time-p.frameClock.seconds(frame)) <= 1e-9 })
                    else { return (t,bad) }
                    try draft.editRigReferenceVisibility(link.groupID,sourceLayer:layerID,edit:.deleteKey(key.id))
                    result = label + " · 删除第 \(frame) 帧的本地显隐键" + (row.keys.count == 1 ? "，恢复跟随来源" : "")
                case .rigDrawingKey:
                    guard let frame = Int(exactly:a.from),
                          let child = StudioActions.exactLiveRigSourceDrawing(a.text,under:original,of:link,in:p)
                    else { return (t,bad) }
                    try draft.editRigReferenceDrawing(link.groupID,sourceLayer:layerID,
                                                      edit:.key(frame:frame,sourceChild:child.id))
                    result = label + " · 第 \(frame) 帧切换到「\(child.name)」"
                case .rigDrawingFollow:
                    guard original.kind == .switchLayer,
                          link.rigDrawingChannelList.contains(where:{ $0.source == layerID }) else { return (t,bad) }
                    try draft.editRigReferenceDrawing(link.groupID,sourceLayer:layerID,edit:.followSource)
                    result = label + " · 移除本地换画键，恢复跟随"
                case .rigDrawingDelete:
                    guard let frame = Int(exactly:a.from), let count = p.frameClock.count(seconds:p.duration),
                          frame < count, let row = link.rigDrawingChannelList.first(where:{ $0.source == layerID }),
                          let key = row.keys.first(where:{ abs($0.time-p.frameClock.seconds(frame)) <= 1e-9 })
                    else { return (t,bad) }
                    try draft.editRigReferenceDrawing(link.groupID,sourceLayer:layerID,edit:.deleteKey(key.id))
                    result = label + " · 删除第 \(frame) 帧的本地换画键" + (row.keys.count == 1 ? "，恢复跟随来源" : "")
                default: return (t,bad)
                }
            case .rigPointOffset,.rigPointFollow,.rigPointKey,.rigPointDelete:
                guard let link = StudioActions.exactLiveRig(a.target,in:p),
                      let layerID = StudioActions.exactLiveRigSourceLayer(a.switchTo,of:link,in:p),
                      let original = p.layer(layerID), let point = Self.rigPoint(a),
                      LinkedScenes.canEditLiveRigPoints(original), let art = original.art,
                      PointEditing.points(in:art).contains(where:{ $0.ref == point })
                else { return (t,bad) }
                let role = Self.rigPointLabel(point.role)
                let label = "「\(p.layer(link.groupID)?.name ?? a.target)」的原层「\(original.name)」 · 形状 \(point.shape) \(role)命令 \(point.command)"
                let existing = LinkedScenes.liveRigPointOffsets(link.groupID,sourceLayer:layerID,in:p)
                    .first(where:{ $0.point == point })?.control
                switch self {
                case .rigPointOffset:
                    guard existing?.keys == nil else { return (t,bad) }
                    try draft.editRigReferencePoint(link.groupID,sourceLayer:layerID,edit:.offset(point:point,delta:Vec2(a.x,a.y)))
                    result = label + " · 局部偏移 \(a.x), \(a.y) px；保留来源形状动画"
                case .rigPointKey,.rigPointDelete:
                    guard let frame = Int(exactly:a.from), let count = p.frameClock.count(seconds:p.duration),
                          (0..<count).contains(frame) else { return (t,bad) }
                    let time = p.frameClock.seconds(frame)
                    let keys = existing?.keys ?? []
                    let key = keys.first(where:{ abs($0.time - time) <= 1e-9 })
                    if self == .rigPointKey {
                        let delta = Vec2(a.x,a.y)
                        guard key?.value != delta else { return (t,bad) }
                        try draft.editRigReferencePoint(link.groupID,sourceLayer:layerID,edit:.key(point:point,frame:frame,delta:delta))
                        let start = keys.isEmpty && frame > 0 ? "；从第 0 帧当前偏移开始" : ""
                        result = label + " · 第 \(frame) 帧偏移 \(a.x), \(a.y) px" + start + "；原稿动画不变"
                    } else {
                        guard let key else { return (t,bad) }
                        try draft.editRigReferencePoint(link.groupID,sourceLayer:layerID,edit:.deleteKey(point:point,id:key.id))
                        result = label + " · 删除第 \(frame) 帧的私有偏移键" + (keys.count == 1 ? "，恢复跟随原件" : "")
                    }
                case .rigPointFollow:
                    guard let existing else { return (t,bad) }
                    try draft.editRigReferencePoint(link.groupID,sourceLayer:layerID,edit:.followSource(point:point))
                    let removed = existing.keys.map { "解除该\(role)的全部 \($0.count) 个偏移键" } ?? "只解除该\(role)偏移"
                    result = label + " · " + removed + "，恢复跟随原件"
                default: return (t,bad)
                }
            case .rig:
                if a.shape == "paste_point_span" {
                    guard let from = StudioActions.exactLiveRig(a.target,in:p),
                          let to = StudioActions.exactLiveRig(a.switchTo,in:p),
                          let donor = p.layer(from.groupID), let target = p.layer(to.groupID),
                          let transfer = StudioWorkspace.rigPointSpan(a),
                          let source = StudioActions.exactLiveRigSourceLayer(a.text,of:from,in:p)
                    else { return (t,bad) }
                    try LinkedScenes.pasteRigPointSpan(from:from.groupID,to:to.groupID,source:source,
                                                      point:transfer.point,span:transfer.span,in:&draft)
                    let span = transfer.span
                    result = "「\(donor.name)」→「\(target.name)」 · \(a.text) 形状\(transfer.point.shape) \(StudioWorkspace.rigPointLabel(transfer.point.role))\(transfer.point.command) · F\(span.first)–F\(span.last) → F\(span.destination)–F\(span.placedLast)。保留端点与段外"
                    break
                }
                if a.shape == "paste_step_span" {
                    guard let from = StudioActions.exactLiveRig(a.target,in:p),
                          let to = StudioActions.exactLiveRig(a.switchTo,in:p),
                          let donor = p.layer(from.groupID), let target = p.layer(to.groupID),
                          let transfer = StudioWorkspace.rigStepSpan(a),
                          let source = StudioActions.exactLiveRigSourceLayer(a.text,of:from,in:p)
                    else { return (t,bad) }
                    try LinkedScenes.pasteRigStepSpan(from:from.groupID,to:to.groupID,source:source,
                                                    axis:transfer.axis,span:transfer.span,in:&draft)
                    let span = transfer.span
                    result = "「\(donor.name)」→「\(target.name)」 · \(a.text) \(transfer.axis.title) · F\(span.first)–F\(span.last) → F\(span.destination)–F\(span.placedLast)；段外保留接收已有控制"
                    break
                }
                if Self.rigScalarShapes.contains(a.shape) {
                    guard let from = StudioActions.exactLiveRig(a.target,in:p),
                          let to = StudioActions.exactLiveRig(a.switchTo,in:p),
                          let donor = p.layer(from.groupID), let target = p.layer(to.groupID),
                          let transfer = StudioWorkspace.rigSpan(a),
                          let source = StudioWorkspace.rigSpanOriginal(a.text,axis:transfer.axis,from:from,in:p)
                    else { return (t,bad) }
                    let relative = a.shape == "paste_relative_span"
                    let keep = relative || a.shape == "paste_scalar_span"
                    try LinkedScenes.transferRigScalarSpan(from:from.groupID,to:to.groupID,source:source,
                                                          axis:transfer.axis,span:transfer.span,preserveOutside:keep,relative:relative,paired:transfer.paired,in:&draft)
                    let span = transfer.span
                    let scope:String
                    if relative {
                        guard let dest = LinkedScenes.relativeRigBone(from:from,to:to,source:source,axis:transfer.axis,in:p),
                              let prior = transfer.axis.privateTrack(dest,in:to),
                              let donorTrack = transfer.axis.privateTrack(source,in:from) else { return (t,bad) }
                        let base = prior.value(at:p.frameClock.seconds(span.destination))
                        let initial = donorTrack.value(at:p.frameClock.seconds(span.first))
                        let mode = transfer.axis.usesRelativeRatio ? "按倍率" : "按变化量"
                        var origins = String(initial) + " → " + String(base)
                        if transfer.paired {
                            guard let y = transfer.axis.relativePartner,
                                  let second = y.privateTrack(source,in:from),
                                  let recipient = y.privateTrack(dest,in:to) else { return (t,bad) }
                            let y0 = second.value(at:p.frameClock.seconds(span.first))
                            let y1 = recipient.value(at:p.frameClock.seconds(span.destination))
                            origins = "X " + origins + "、Y " + String(y0) + " → " + String(y1)
                        }
                        scope = "相对粘贴 · 轴起值 " + origins + "；" + mode + "，保留段外"
                    } else {
                        scope = keep ? "仅替换段内表演，保留接收两端值及段外曲线" : "只替换该轴，段外保持端点"
                    }
                    result = "「\(donor.name)」→「\(target.name)」 · \(a.text) / \(a.hint) · F\(span.first)–F\(span.last) → F\(span.destination)–F\(span.placedLast)；\(scope)"
                    break
                }
                if a.shape == "copy_take" {
                    guard let from = StudioActions.exactLiveRig(a.target,in:p),
                          let to = StudioActions.exactLiveRig(a.switchTo,in:p),
                          let donor = p.layer(from.groupID), let target = p.layer(to.groupID) else { return (t,bad) }
                    try LinkedScenes.transferRigTake(from:from.groupID,to:to.groupID,in:&draft)
                    result = "「\(donor.name)」→「\(target.name)」 · 替换 \(LinkedScenes.privateTakeCount(to)) 条私有轨为 \(LinkedScenes.privateTakeCount(from)) 条；保留摆放、原稿与供体，未复制的轴恢复跟随"
                    break
                }
                guard let source = StudioActions.exactRigSource(a.target,in:p),
                      a.shape != "place" || a.from <= p.duration,
                      a.text.isEmpty || !p.layers.contains(where: {
                          TargetResolver.normalize($0.name) == TargetResolver.normalize(a.text)
                      }) else { return (t,bad) }
                let group = try draft.makeRigReference(to:source.id)
                guard let edge = draft.liveRigReferences.first(where:{ $0.groupID == group }),
                      let layerIndex = draft.layerIndex(group) else { return (t,bad) }
                if !a.text.isEmpty { draft.layers[layerIndex].name = a.text }
                if a.shape == "place" {
                    try LinkedScenes.place(edge.id,at:a.from,x:a.x,y:a.y,scale:a.scaleX,
                                           rotation:a.rotate,opacity:a.opacity,in:&draft)
                }
                let placement = a.shape == "place" ?
                    " · \(a.from)s 位移(\(a.x),\(a.y)) 缩放\(a.scaleX) 旋转\(a.rotate)° 不透明度\(a.opacity)" : ""
                let follows = p.fileLinkedSceneList.contains(where:{ $0.groupID == source.id }) ?
                    " · 跟随已载入的角色；更新工程引用时同步，不读取或授权文件" : " · 来源实时跟随，不读取文件"
                result = "「\(draft.layers[layerIndex].name)」←「\(source.name)」 · \(edge.layers.count) 层 / \(edge.bones.count) 骨" +
                    placement + follows
            case .place,.local:
                guard let layer = StudioActions.exactLayer(a.target,in:p) else { return (t,bad) }
                let links = p.linkedSceneList.filter { $0.groupID == layer.id }
                guard links.count == 1, let link = links.first else { return (t,bad) }
                if self == .place {
                    try LinkedScenes.place(link.id,at:a.from,x:a.x,y:a.y,scale:a.scaleX,rotation:a.rotate,opacity:a.opacity,in:&draft)
                    result = "仅写本机摆放组，不读取来源"
                } else {
                    guard LinkedScenes.unlink(link.id,in:&draft) else { return (t,bad) }
                    result = "保留 \(link.layers.count) 层并解除 \(link.dependencyList.count) 个嵌套依赖的关联，不再跟随来源刷新"
                }
            case .pointSnap:
                guard let l = StudioActions.exactLayer(a.target,in:p), let preset = CanvasSnap.Preset(rawValue:a.switchTo),
                      let role = PointRef.Role(rawValue:a.shape), let shape = Int(exactly:a.to),
                      let command = Int(exactly:a.value) else { return (t,bad) }
                let ref = PointRef(shape:shape,command:command,role:role)
                let axis = CanvasSnap.Axis(rawValue:a.text) ?? .xy
                let move = try CanvasSnap.alignPoint(id:l.id,ref:ref,preset:preset,axis:axis,time:a.from,in:&draft)
                let unit = p.camera.multiplane?.enabled == true ? "成片像素" : "画布像素"
                let hits = String(format:"(%.3f,%.3f) → (%.3f,%.3f)",move.from.x,move.from.y,move.to.x,move.to.y)
                result = "\(move.time)s 形状\(shape) 命令\(command) \(a.shape) · \(preset.title) \(axis.title) · \(unit) \(hits)；写节点帧，保留原稿和绑定"
            case .metadata,.erase,.snap:
                let names = StudioSuite.names(a.target)
                let ids = names.compactMap { StudioActions.exactLayer($0,in:p)?.id }
                guard ids.count == names.count, Set(ids).count == ids.count else { return (t,bad) }
                if self == .snap {
                    guard let primary = ids.first, let preset = CanvasSnap.Preset(rawValue:a.shape), a.from <= p.duration else { return (t,bad) }
                    let count = try CanvasSnap.alignLayers(ids:ids,primary:primary,preset:preset,time:a.from,in:&draft)
                    result = "\(a.from)s · \(a.shape) · 以 \(names[0]) 为主选，吸附 \(count) 层"
                    break
                }
                let count: Int
                if self == .erase { count = try LayerMetadataEdit.apply(.clear(ids:ids),in:&draft) }
                else {
                    guard let tags = Self.tags(a.switchTo) else { return (t,bad) }
                    count = try LayerMetadataEdit.apply(.replace(ids:ids,tags:tags,note:a.text,
                                                                color:LayerProduction.Color(rawValue:a.shape)),in:&draft)
                }
                result = "\(count)/\(ids.count) 层制作信息有变动，骨架标签不变"
            case .reel:
                try draft.extendProduction(frames:Int(a.value))
                result = "工程 \(p.duration)s → \(draft.duration)s（\(Int(a.value)) 帧），不拉伸已有动作，未入队"
            case .segment,.whole:
                try draft.setRenderCheckpoint(seconds:self == .whole ? nil : Int(a.value))
                result = draft.renderCheckpointSummary
            }
            guard draft != p else { return (t,"bad unchanged edit") }
            try ProjectFile.validate(draft)
        } catch { return (t,bad) }
        p = draft
        return (t,result)
    }

    func detail(_ a: ActionSpec, result: String) -> String {
        switch self {
        case .group: return result + (a.opacity == -1 ? " · 保留透明度轨" : " · \(a.from)s 透明度 \(a.opacity)")
        case .place: return "\(a.from)s · 位移 (\(a.x),\(a.y)) · 缩放 \(a.scaleX) · 旋转 \(a.rotate)° · 透明度 \(a.opacity)\n\(result)"
        case .metadata: return result + "\n\(a.target)\n替换：标签 [\(a.switchTo)] · 色标 \(a.shape) · 注释「\(a.text)」"
        case .erase: return "\(result)\n清除 \(a.target) 的全部制作标签、色标和注释"
        default: return result
        }
    }
}


extension StudioWorkspace {
    /// Key identity comes from the private curve, never from the (possibly
    /// identical) inherited sample or the editor's nearest-key tolerance.
    struct RigScalarDeletion {
        let instance, source:UUID
        let axis:LinkedScenes.RigScalarAxis
        let frame:Int
        let key:Keyframe
        let remaining:Track
        let summary:String

        init?(_ a:ActionSpec,in p:Project) {
            guard let op = StudioWorkspace(rawValue:a.preset), op.isRigScalarDelete, op.valid(a),
                  let kind = op.rigScalarKind, let axis = LinkedScenes.RigScalarAxis(code:kind+"."+a.shape),
                  let frame = Int(exactly:a.from), let count = p.frameClock.count(seconds:p.duration),
                  (0..<count).contains(frame), let link = StudioActions.exactLiveRig(a.target,in:p),
                  let source = StudioWorkspace.rigSpanOriginal(a.switchTo,axis:axis,from:link,in:p),
                  var track = axis.privateTrack(source,in:link),
                  axis.materializedTrack(source,in:link,project:p) == track,
                  let i = track.keys.firstIndex(where:{ $0.time == p.frameClock.seconds(frame) })
            else { return nil }
            let key = track.keys.remove(at:i)
            let label:String
            switch axis {
            case .bone(let property): label = "原骨「\(p.bone(source)?.name ?? a.switchTo)」 · " + property.title
            case .layer(let property): label = "原层「\(p.layer(source)?.name ?? a.switchTo)」 · " + property.title
            }
            self.instance = link.groupID; self.source = source; self.axis = axis
            self.frame = frame; self.key = key; self.remaining = track
            let effect = track.isEmpty ? "该轴最后一键，删除后恢复跟随来源" : "保留该轴其余 \(track.keys.count) 键，按剩余曲线采样"
            summary = "「\(p.layer(link.groupID)?.name ?? a.target)」 · \(label) · 只删第 \(frame) 帧私有键（原值 \(key.value)）；\(effect)"
        }

        func apply(in p:inout Project) throws {
            switch axis {
            case .bone(let property):
                try p.editRigReferenceChannel(instance,sourceBone:source,channel:property,edit:.deleteKey(key.id))
            case .layer(let property):
                try p.editRigReferenceLayerChannel(instance,sourceLayer:source,channel:property,edit:.deleteKey(key.id))
            }
        }

        /// Compare all metadata and all materialized content, not just the
        /// sample at the gap. The last key also restores inherited Actions;
        /// derive those from the original with the one row removed.
        func matches(_ result:Project,original:Project) -> Bool {
            guard let i = original.linkedSceneList.firstIndex(where:{ $0.isLiveRig && $0.groupID == instance })
            else { return false }
            var expected = original, link = original.linkedSceneList[i]
            switch axis {
            case .bone(let property):
                var rows = link.rigBoneChannelList
                guard let j = rows.firstIndex(where:{ $0.source == source && $0.channel == property }),
                      let copy = link.bones[source], let k = expected.boneIndex(copy) else { return false }
                if remaining.isEmpty { rows.remove(at:j) }
                else { rows[j].track = remaining; expected.bones[k].anim[property] = remaining }
                link.rigBoneChannels = rows.isEmpty ? nil : rows
            case .layer(let property):
                var rows = link.rigLayerChannelList
                guard let j = rows.firstIndex(where:{ $0.source == source && $0.channel == property }),
                      let copy = link.layers[source], let k = expected.layerIndex(copy) else { return false }
                if remaining.isEmpty { rows.remove(at:j) }
                else { rows[j].track = remaining; expected.layers[k].anim[property] = remaining }
                link.rigLayerChannels = rows.isEmpty ? nil : rows
            }
            expected.linkedScenes?[i] = link
            if remaining.isEmpty {
                do { try expected.refreshRigReferences(previous:original) }
                catch { return false }
            }
            return expected == result
        }
    }

    static let rigScalarShapes: Set<String> = ["copy_span","paste_scalar_span","paste_relative_span"]
    static let rigCopyShapes = rigScalarShapes.union(["copy_take","paste_step_span","paste_point_span"])

    static func rigPointSpan(_ a:ActionSpec) -> (point:PointRef,span:LinkedScenes.RigScalarSpan)? {
        let parts = a.hint.split(separator:":").map(String.init)
        guard parts.count == 3, let shape = Int(parts[0]), let command = Int(parts[1]),
              let role = PointRef.Role(rawValue:parts[2]), (0...4095).contains(shape), (0...4095).contains(command),
              parts[0] == String(shape), parts[1] == String(command),
              let first = Int(exactly:a.from), let last = Int(exactly:a.to), let destination = Int(exactly:a.value),
              let span = LinkedScenes.RigScalarSpan(first:first,last:last,destination:destination) else { return nil }
        let point = PointRef(shape:shape,command:command,role:role)
        guard a.hint == String(point.shape)+":"+String(point.command)+":"+point.role.rawValue else { return nil }
        return (point,span)
    }

    static func rigStepSpan(_ a:ActionSpec) -> (axis:LinkedScenes.RigDiscreteAxis,span:LinkedScenes.RigStepSpan)? {
        guard let axis = LinkedScenes.RigDiscreteAxis(rawValue:a.hint),
              let first = Int(exactly:a.from), let last = Int(exactly:a.to), let destination = Int(exactly:a.value),
              let span = LinkedScenes.RigStepSpan(first:first,last:last,destination:destination) else { return nil }
        return (axis,span)
    }

    static func rigSpan(_ a:ActionSpec) -> (axis:LinkedScenes.RigScalarAxis,span:LinkedScenes.RigScalarSpan,paired:Bool)? {
        let paired = a.hint == "bone.xy" || a.hint == "bone.scaleXY"
        let code = paired ? (a.hint == "bone.xy" ? "bone.x" : "bone.scaleX") : a.hint
        guard !paired || a.shape == "paste_relative_span",
              let axis = LinkedScenes.RigScalarAxis(code:code),
              a.shape != "paste_relative_span" || axis.relativeRange != nil,
              let first = Int(exactly:a.from), let last = Int(exactly:a.to), let destination = Int(exactly:a.value),
              let span = LinkedScenes.RigScalarSpan(first:first,last:last,destination:destination) else { return nil }
        return (axis,span,paired)
    }

    static func rigSpanOriginal(_ name:String, axis:LinkedScenes.RigScalarAxis,
                                from edge:LinkedScene, in p:Project) -> UUID? {
        switch axis {
        case .bone: return StudioActions.exactLiveRigSourceBone(name,of:edge,in:p)
        case .layer: return StudioActions.exactLiveRigSourceLayer(name,of:edge,in:p)
        }
    }
}
