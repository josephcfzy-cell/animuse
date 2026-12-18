import Foundation

/// Synthesize a clean v1040 JSON member from supported native fields, not a
/// copy of the incoming object. No external file references, thumbnail data
/// or scripts are copied. Production comments and tags require an opt-in.
final class MohoWriter {
    typealias Obj = MohoExchange.Object
    typealias Problem = MohoExchange.Problem
    var p: Project
    var includeProduction = false
    var palette = [String: Obj]()
    var paletteSources = [String: PaintStyle]()
    var guideCurves = [UUID: [Int: Int]]()
    var actionBoneNames = [UUID: String]()
    var actionDials = [UUID: [Branch]]()
    var actionTitles = [UUID: String]()
    var usedActions = Set<String>()
    var notes = Set<String>()
    var unit: Double { p.canvasHeight / 2 }
    var center: Vec2 { Vec2(p.canvasWidth / 2, unit) }
    var end = 1
    var pointsLeft = 8000, samplesLeft = MohoPreflight.documentSampleBudget, workLeft = MohoPreflight.documentWorkBudget
    var groups = [UUID?: [Layer]]()
    var written = Set<UUID>()
    var boneIndices = [UUID: Int]()
    let interp: Obj = ["im": 1, "v1": 0.1, "v2": 0.5, "in": 1, "h": 0, "s": false, "t": 0]

    init(_ project: Project) { self.p = project }

    func build() throws -> Obj {
        guard (1...8192).contains(p.canvasWidth), (1...8192).contains(p.canvasHeight),
              p.fps <= 120, let pictures = MohoPreflight.exchangeFrames(p), p.layers.count <= 1024, p.bones.count <= 512,
              p.markersList.count <= 4095 else { throw Problem.limit }
        end = pictures
        if p.audio != nil || p.audioArrangement != nil || !p.assets.isEmpty {
            notes.insert("不嵌入音频、图像或其他外部素材。")
        }
        try prepareActions()
        try bakeInstances()
        if !p.smartBoneList.isEmpty || !(p.rigSets ?? []).isEmpty {
            notes.insert("旧版单向骨骼映射与多角度切换不写入新式角度分档。")
        }
        // Warn only about data actually in this document. A decoded local
        // preview of the exchange subset is not a desktop round-trip check.
        var nativeFeatures = [String]()
        if p.voiceCues?.isEmpty == false { nativeFeatures.append("待配音台词") }
        if p.microphoneDial != nil || p.controllerDial != nil { nativeFeatures.append("麦克风和手柄映射") }
        if p.layers.contains(where: { $0.art?.hasStackKeys == true }) { nativeFeatures.append("形状排序动画") }
        if p.layers.contains(where: { $0.art?.hasRadiusKeys == true }) { nativeFeatures.append("液态半径动画") }
        if p.bones.contains(where: { $0.fkFollow != nil }) { nativeFeatures.append("FK 跟随与延迟") }
        if p.bones.contains(where: { $0.squashStretch != nil }) { nativeFeatures.append("骨骼自动挤压拉伸的宽度补偿") }
        if p.layers.contains(where: { $0.rigidBindOffset != nil }) { nativeFeatures.append("刚性绑定姿态偏移") }
        if p.layers.contains(where: { $0.smoothBindOffsets != nil }) { nativeFeatures.append("多骨保姿绑定") }
        if p.layers.contains(where: { $0.timelineBlock != nil && !MohoPreflight.supportsVisibility($0,in:p) }) {
            nativeFeatures.append("非整帧、超出范围或不支持层的序列器图层入点与显隐切点")
        }
        if p.layers.contains(where: { $0.stageLane != nil }) { nativeFeatures.append("专用控制层及播放设置") }
        if p.layers.contains(where: { $0.curvers?.isEmpty == false || $0.warpCage != nil }) { nativeFeatures.append("曲线变形与网格钉位") }
        if p.layers.contains(where: { $0.jointPatch != nil }) { nativeFeatures.append("关节补片及其蒙版") }
        if p.bones.contains(where: { $0.tags.contains("local-rig:pin") || $0.tags.contains("local-rig:anchor") })
            || p.layers.contains(where: { $0.tags.contains("local-rig:weighted") }) {
            nativeFeatures.append("局部针骨控制与权重")
        }
        if p.camera.subjectCues?.isEmpty == false { nativeFeatures.append("相机主体跟随与取景") }
        if p.camera.smartChannels != nil { nativeFeatures.append("智能骨骼相机驱动") }
        if p.camera.multiplane?.photoDefocus != nil { nativeFeatures.append("摄影景深") }
        if p.layers.contains(where: { $0.meshStage != nil }) { nativeFeatures.append("三维场景与网格源") }
        if p.layers.contains(where: { $0.art?.shapes.contains(where: {
            $0.paintStyle?.keys.isEmpty == false && !MohoPreflight.isSolidPaint($0)
        }) == true }) { nativeFeatures.append("非纯色渐变动画") }
        if p.camera.multiplane?.stereo != nil { nativeFeatures.append("立体相机") }
        if p.camera.exposure?.active == true { nativeFeatures.append("快门与胶片颗粒") }
        if p.layers.contains(where: { $0.externalMedia != nil || $0.mediaSamples != nil || $0.sourceSample != nil })
            || p.audio?.externalMedia != nil
            || p.audioArrangement?.clips.contains(where: { $0.source.externalMedia != nil }) == true {
            nativeFeatures.append("外部媒体关联和采样信息")
        }
        if !nativeFeatures.isEmpty {
            notes.insert("本次 .moho 交换不保留以下可编辑设置，也不烘焙其画面效果："
                         + nativeFeatures.joined(separator: "、") + "。请另存 Animuse 原工程。")
        }
        if p.backgroundGradient != nil || p.camera.multiplane != nil {
            notes.insert("使用纯色背景、平面镜头；不带多平面、深度与镜头特效。")
        }
        if !p.linkedSceneList.isEmpty { notes.insert("工程引用按当前展开图层导出，不保留外部链接。") }
        if !p.localLayerReferences.isEmpty { notes.insert("本工程实时图层引用按各图层当前内容导出，不保留来源关系和通道同步。") }
        boneIndices = Dictionary(uniqueKeysWithValues: p.bones.enumerated().map { ($1.id, $0) })
        groups = Dictionary(grouping: p.layers, by: \.parentID)
        var layers = try children(nil, depth: 0)
        try writePathLinks(&layers)
        if written.count < p.layers.count { notes.insert("未导出非矢量层、孤立层或无法解析的父子关系。") }
        var rigID: UUID?
        if !p.bones.isEmpty {
            let wrapper = Layer(name: "Animuse Rig", kind: .group, pivot: center)
            var rig = try common(wrapper)
            rigID = wrapper.id
            rig["type"] = "BoneLayer"
            container(&rig, layers: layers)
            let bones = try p.bones.map { try bone($0) }
            rig["skeleton"] = ["type": "Skeleton", "binding_mode": 1, "bones": bones] as Obj
            guard usedActions.count <= 256 else { throw Problem.limit }
            if !usedActions.isEmpty { rig["actions"] = catalog(usedActions) }
            layers = [rig]
            notes.insert("骨骼置于统一骨架组；保留父子、旋转、位移与长度缩放。蒙皮、子骨位移为近似，保留静态角度上下限，不带其他约束、IK 或物理。")
        }
        if actionTitles.values.contains(where: { !usedActions.contains($0) }) { notes.insert("空动作或仅含不支持目标的动作未写入。") }
        let comps: [Obj] = p.layerCompList.map { comp in
            var visible = p.layers.filter { written.contains($0.id) && (comp.visibility[$0.id] ?? $0.visible) }
                .map { $0.id.uuidString.lowercased() }
            if let rigID { visible.append(rigID.uuidString.lowercased()) }
            return ["uuid": comp.id.uuidString.lowercased(), "name": comp.name, "layer_ids": visible]
        }
        let back = HexColor.parse(p.backgroundHex)
        let background: Obj = ["r": Int((back.r * 255).rounded()), "g": Int((back.g * 255).rounded()),
                               "b": Int((back.b * 255).rounded()), "a": p.transparentBackground ? 0 : Int((back.a * 255).rounded())]
        let settings: Obj = ["width": Int(p.canvasWidth.rounded()), "height": Int(p.canvasHeight.rounded()),
                             "start_frame": 1, "end_frame": end, "fps": p.frameRate, "back_color": background,
                             "antialiasing": true, "depth_sort": false, "distance_sort": false, "depth_of_field": false,
                             "soundtrack": "", "pixelation": 0, "noise_grain": 0, "stereo_mode": 0]
        let state: Obj = ["DocState_viewportSetting": 1, "DocState_zoom0": 0.9,
                          "DocState_viewOffset0": xy(.zero), "DocState_playStart": -1, "DocState_playEnd": -1]
        let camera = try cameraValues()
        return ["mime_type": MohoExchange.mime, "major_version": 1, "version": 1040,
                "rev_version": 0, "doc_uuid": UUID().uuidString.lowercased(), "comment": "Animuse vector exchange",
                "project_data": settings, "styles": palette.keys.sorted().compactMap { palette[$0] }, "layercomps": comps, "onions_enabled": false,
                "metadata": ["what": 0], "action_refs": [], "animated_values": camera,
                "layers": layers, "documentviewstate": state]
    }

    func xy(_ v: Vec2) -> Obj { ["x": v.x, "y": v.y] }
    func xyz(_ v: Vec2, _ z: Double = 0) -> Obj { ["x": v.x, "y": v.y, "z": z] }
    func delta(_ v: Vec2) -> Vec2 { Vec2(v.x, -v.y) / unit }
    func absolute(_ v: Vec2) -> Obj { xy(delta(v - center)) }

    func channel(_ kind: String, _ frames: [Int], _ vals: [Any]) -> Obj {
        ["type": kind, "ref": false, "mute": false, "when": frames, "val": vals,
         "interp": Array(repeating: interp, count: frames.count)]
    }
    func fixed(_ kind: String, _ val: Any) -> Obj { channel(kind, [0], [val]) }
    func val(_ n: Double) -> Obj { fixed("Val", n) }
    func frame(_ time: Double) throws -> Int {
        guard time.isFinite, (0...1_000_000).contains(time) else { throw Problem.malformed }
        return min(end, Int((time * p.frameRate).rounded()) + 1)
    }
    func seconds(_ f: Int) -> Double { p.frameClock.seconds(max(0,f-1)) }

    /// A vector channel may combine X and Y keys at different times. Nonlinear
    /// curves and modifiers are sampled on every visible frame, never dropped.
    func animated(_ kind: String, _ tracks: [Track], rest: Any? = nil,
                  sample: (Double) -> Any) throws -> Obj {
        let active = tracks.filter { !$0.isEmpty && !$0.isMuted }
        if active.isEmpty { return fixed(kind, rest ?? sample(0)) }
        var frames: Set<Int> = [0, 1, end]
        for track in active {
            guard track.keys.count <= 16_384 else { throw Problem.limit }
            if track.modifier != nil || track.keys.contains(where: { $0.easing != .linear || $0.motion != nil }) {
                frames.formUnion(1...end)
                notes.insert("非线性变换与修饰器按帧采样。")
            }
            for key in track.keys {
                guard key.time.isFinite, (0...1_000_000).contains(key.time) else { throw Problem.malformed }
                MohoPreflight.keyPictures(key.time, clock: p.frameClock, last: end,
                                          held: track.isDiscrete, into: &frames)
            }
        }
        let sorted = frames.sorted()
        samplesLeft -= sorted.count
        workLeft -= sorted.count * active.reduce(0) { $0 + $1.keys.count }
        guard samplesLeft >= 0, workLeft >= 0 else { throw Problem.limit }
        return channel(kind, sorted, sorted.map { f -> Any in
            if f == 0, let rest { return rest }
            return sample(seconds(f))
        })
    }

    private func cameraValues() throws -> Obj {
        let cam = p.camera
        let pan = try animated("Vec3", [cam.x, cam.y]) { time -> Obj in
            let x = cam.x.isMuted || (cam.x.isEmpty && cam.y.isEmpty) ? center.x : cam.x.value(at: time)
            let y = cam.y.isMuted || (cam.x.isEmpty && cam.y.isEmpty) ? center.y : cam.y.value(at: time)
            return xyz(delta(Vec2(x, y) - center), 3.732051)
        }
        let zoom = try animated("Val", [cam.zoom]) { 2 * cam.zoom.value(at: $0) }
        var labels = [Int: String]()
        for m in p.markersList where m.time < p.duration {
            let f = try frame(m.time)
            if let old = labels[f] { labels[f] = String((old + " / " + m.name).prefix(256)) }
            else { labels[f] = String(m.name.prefix(256)) }
        }
        let times = labels.keys.sorted()
        let marks = channel("String", [-1_000_000] + times, [""] + times.map { labels[$0] ?? "" })
        return ["camera_track": pan, "camera_zoom": zoom, "camera_roll": val(0),
                "camera_pan_tilt": fixed("Vec2", xy(.zero)), "timeline_markers": marks]
    }

    private func common(_ layer: Layer) throws -> Obj {
        let a = layer.anim
        let translation = try animated("Vec3", [a.x, a.y]) { t -> Obj in
            xyz(delta(Vec2(a.x.value(at: t), a.y.value(at: t))))
        }
        let scale = try animated("Vec3", [a.scaleX, a.scaleY]) { t -> Obj in
            xyz(Vec2(a.scaleX.value(at: t), a.scaleY.value(at: t)), 1)
        }
        let angle = try animated("Val", [a.rotation]) { -a.rotation.value(at: $0) * Angle.deg2rad }
        let opacity = try animated("Val", [a.opacity]) { max(0, min(1, a.opacity.value(at: $0))) }
        let transforms: Obj = ["translation": translation, "scale": scale, "rotation_x": val(0), "rotation_y": val(0),
                               "rotation_z": angle, "flip_h": fixed("Bool", false), "flip_v": fixed("Bool", false),
                               "shear": fixed("Vec3", xyz(.zero)), "following": val(0), "physics_nudge": fixed("Vec2", xy(.zero))]
        var visibility = fixed("Bool",true)
        var hasVisibility = false
        if let block = layer.timelineBlock,
           MohoPreflight.supportsVisibility(layer,in:p),
           let plan = MohoPreflight.visibilityPlan(block,clock:p.frameClock,pictures:end) {
            samplesLeft -= plan.frames.count
            guard samplesLeft >= 0 else { throw Problem.limit }
            visibility = channel("Bool",plan.frames,plan.values.map { $0 as Any })
            hasVisibility = true
        }
        let effects: Obj = ["visibility": visibility, "blur": val(0), "alpha": opacity,
                            "ambient_occlusion": val(0), "threshold": val(0), "noise": val(0), "pixelation": val(0)]
        let rigid = layer.bindingMode == .rigid ? layer.boundBoneIDs.first.flatMap { boneIndices[$0] } : nil
        var result: Obj = ["name": String(layer.name.prefix(128)), "uuid": layer.id.uuidString.lowercased(),
                "label_col": 0, "quality_flags": 4092, "animated_layer_effects": !a.opacity.isEmpty || hasVisibility,
                "origin": absolute(layer.pivot), "parent_bone": rigid ?? -1, "visible": layer.visible,
                "scale_compensation": true, "scale_normalization": 1.0, "masking": 0,
                "blend_mode": 0, "timing_offset": 0, "follow_curve": -1, "transforms": transforms,
                "layer_effects": effects, "timeline_markers": channel("String", [-1_000_000], [""])]
        if includeProduction, let metadata = layer.production {
            result["layer_user_comments"] = metadata.note
            result["layer_user_tags"] = metadata.tags.joined(separator: ", ")
        }
        return result
    }

    private func container(_ obj: inout Obj, layers: [Obj]) {
        obj["layers"] = layers
        obj["expanded"] = true
        obj["group_mask"] = 0
        obj["depth_sort"] = false
        obj["layer_ordering"] = fixed("String", "")
        obj["enable_physics"] = fixed("Bool", false)
        obj["gravity"] = xy(Vec2(0, -10))
    }

    private func children(_ parent: UUID?, depth: Int) throws -> [Obj] {
        guard depth < 32 else { throw Problem.limit }
        var result = [Obj]()
        let inSwitch = p.layer(parent)?.kind == .switchLayer
        for layer in (groups[parent] ?? []).sorted(by: { $0.order < $1.order }) {
            guard layer.isContainer || layer.kind == .vector || inSwitch else { continue }
            var obj = try common(layer)
            if layer.memberMask != nil || layer.maskLayerID != nil || (layer.blendMode ?? .normal) != .normal || layer.effects != nil {
                notes.insert("图层效果、混合模式和蒙版未导出。")
            }
            if layer.isContainer {
                obj["type"] = "GroupLayer"
                let sub = try children(layer.id, depth: depth + 1)
                container(&obj, layers: sub)
                if layer.kind == .switchLayer { try switchLayer(&obj, layer, sub) }
            } else {
                guard inSwitch || layer.art?.isEmpty == false else { continue }
                // A joint window has no independent colour: exporting its
                // raw disc without the stencil would invent a visible blob.
                // Preserve the named slot (also for switch exposures), not
                // that construction path. The native project is untouched.
                let patch = layer.jointPatch != nil
                let art = layer.kind == .vector && !patch ? (layer.art ?? VectorArt(shapes: [])) : VectorArt(shapes: [])
                if patch { notes.insert("关节补片仅保留同名空图层，避免未剪裁的圆片覆盖画稿。") }
                if layer.kind != .vector {
                    notes.insert("切换组中的非矢量子层按同名空白画格导出；仅保留曝光顺序，不带原素材。")
                }
                obj["type"] = "MeshLayer"
                obj["antialiasing"] = true
                obj["3d_mode"] = 0
                try writeFlexi(layer, into: &obj)
                obj["mesh"] = try mesh(art, layer: layer)
            }
            try writeLayerActions(layer, object: &obj)
            written.insert(layer.id)
            result.append(obj)
        }
        return result
    }

    private func bone(_ b: Bone) throws -> Obj {
        let parent = b.parentID.flatMap { boneIndices[$0] } ?? -1
        let head = b.head - (parent < 0 ? center : .zero)
        let pos = try animated("Vec2", [b.anim.x, b.anim.y], rest: xy(delta(head))) { t -> Obj in
            xy(delta(head + Vec2(b.anim.x.value(at: t), b.anim.y.value(at: t))))
        }
        let rot = try animated("Val", [b.anim.rotation], rest: -b.restAngle * Angle.deg2rad) { t in
            -(b.restAngle + b.anim.rotation.value(at: t)) * Angle.deg2rad
        }
        let scale = try animated("Val", [b.anim.scaleX], rest: 1.0) { b.anim.scaleX.value(at: $0) }
        var object: Obj = ["type": "Bone", "name": actionBoneNames[b.id] ?? String(b.name.prefix(128)), "parent": parent,
                "angle_control_parent": -1, "pos_control_parent": -1, "scale_control_parent": -1,
                "length": b.length / unit, "strength": 1.0, "offset": xy(.zero),
                "constraints": false, "bone_dynamics": fixed("Bool", false),
                "anim_pos": pos, "anim_angle": rot, "anim_scale": scale,
                "flip_h": fixed("Bool", false), "flip_v": fixed("Bool", false),
                "target_bone": val(-1), "anim_parent": val(Double(parent)), "ik_lock": fixed("Bool", false),
                "ik_parent_target": fixed("Vec2", xy(.zero)), "ik_global_angle": val(0)]
        try writeBoneActions(b, head: head, object: &object)
        return object
    }
}
