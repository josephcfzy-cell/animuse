import Foundation

/// Source of truth: registered executors, not feature matrices, marketing
/// promises, UI labels or model-provided "success". A registered operation
/// must still pass native argument, project and revision checks.
enum StudioInventory {
    static func json(_ object: [String:Any]) -> String {
        guard let data = try? JSONSerialization.data(withJSONObject:object, options:[.sortedKeys,.prettyPrinted]),
              let string = String(data:data,encoding:.utf8) else { return #"{"state":"unavailable"}"# }
        return string
    }

    static func manifest(_ project: Project) -> String {
        let reviewed = Set(StudioWork.presets)
        let effects = ActionApplier.appPresets
        let scene = Set(ActionApplier.scenePresets + ["clip","transform","recolor","raw","camera"])
            .subtracting(reviewed).subtracting(effects)
        let motion = Set(MotionLibrary.names)
        let rules: [[String:Any]] = StudioRegistry.operations.map { op in
            var rule: [String:Any] = ["id":op.rawValue, "requiredNumbers":op.requiredNumbers.map(\.rawValue),
             "gate":op.prerequisite(in:project) ?? "validate_arguments_and_preview", "contract":op.spec]
            if let overrides = StudioSuite.requiredNumbersByShape(op.rawValue) {
                rule["requiredNumbersByShape"] = overrides
            }
            return rule
        }
        return json(["protocol":"animuse.studio.v1","scope":"registered_dispatch_not_device_or_provider_verification",
                     "explicitOrderedEditToolIDs":StudioToolScope.contracts.keys.sorted(),
                     "excludedAgentEditToolIDs":StudioToolScope.excludedAgentEdits.sorted(),
                     "directory":StudioDirectory.items.map { ["id":$0.id,"group":$0.group.rawValue,"title":$0.title,"draft":$0.prompt] },
                     "unmappedDocumentIDs":StudioBridge.documentIDs.subtracting(StudioToolScope.contracts.keys).sorted(),
                     "routerHandoffs":StudioDirectory.single.keys.sorted(),
                     "localCall":["prefix":"本机工具","fields":["tool","request"],"maxActions":1,"confirmEffects":true],
                     "editCall":["prefix":"工具调用","fields":["request","actions"],"maxActions":8,"requiresReview":true],
                     "maxActions":8, "reviewBeforeCommit":reviewed.sorted(),
                     "otherSceneEdits":scene.subtracting(motion).sorted(), "motion":motion.sorted(),
                     "inspections":StudioDiscovery.inspectionNames,
                     "localReviewedActions":[StudioFileDesk.id:StudioFileDesk.Mode.allCases.map(\.rawValue),
                                              StudioRenderPlan.id:["batch","cache","load"],
                                              StudioMedia.id:StudioMedia.Mode.allCases.map(\.rawValue),
                                              "web_exact":["逐帧导出有声网页","逐帧导出无声网页"],
                                              "picture_notes":["将审片结果标记到时间轴"]],
                     "editorDeskReview":["modes":StudioDesk.modes, "commands":EditorDesk.Command.allCases.map(\.rawValue)],
                     "localUIOnly":StudioTool.allCases.map(\.rawValue).sorted(),
                     "appEffectsRequireIntent":effects.subtracting(["studio_tool","inspect_stage"]).sorted(),
                     "directorContracts":rules])
    }

    static func projectedMatteExposure(_ p:Project) -> [String:Any]? {
        guard let recipe = p.camera.exposure, recipe.active,
              p.camera.multiplane?.enabled == true,
              let graph = try? CompositeMaskGraph.plan(p), graph.usesProjectedMattes else { return nil }
        let scan = recipe.readout ?? 0, profile = recipe.profile?.rawValue ?? "box"
        let mode = recipe.angle == 0 ? "grain_only" : scan == 0 ? "global_shutter" : "rolling_shutter"
        let stereo = p.camera.multiplane?.stereo != nil
        let pupil = CompositeMaskGraph.usesSampledPupil(p)
        let path = pupil ? "correlated_time_and_pupil_ray_integration"
            : (graph.usesGaussianMatte ? "sharp_projected_alpha_then_plane_gaussian_per_sample" : "sharp_projected_alpha_per_sample")
        var result:[String:Any] = ["mode":mode,"recipe":path,
            "sources":graph.order.count,"angle":recipe.angle,"samples":recipe.angle > 0 ? recipe.samples : 1,
            "phase":recipe.phase,"readout_frames":scan,"transmission":profile,
            "grain":recipe.grain,"seed":recipe.seed,"held_local_layers":FilmExposure.heldIDs(in:p).count,
            "scope":stereo ? "configured_per_eye_raster_not_rendered" : "configured_mono_raster_not_rendered",
            "eye_mode":stereo ? "independent_left_right" : "center"]
        if pupil, let iris = p.camera.multiplane?.photoDefocus?.iris {
            result["pupil_rays_per_pose"] = iris.footprint().taps.count
        }
        return result
    }

    static func camera(_ p: Project) -> [String] {
        var result = StudioCraftReadback.optics(p)
        if let lens = p.camera.multiplane, lens.enabled, lens.photoDefocus == nil,
           CompositeMaskGraph.hasBlurDriver(p), !CompositeMaskGraph.sources(in:p.layers).isEmpty {
            result.append("组合成蒙版使用智能骨虚化：逐采样求值，可回到清晰。基础值 \(lens.aperture)；用「检查智能骨」核对播放头合成值。")
        }
        if CompositeMaskGraph.usesSampledPupil(p),
           p.camera.multiplane?.trueDistanceSort == true || p.layers.contains(where:{ $0.childPlaneOrder == .distance }) {
            result.append("真实距离排序按每条入瞳光线到图层原点的距离重新计算，只在各自组内比较。画布为中心眼近似；本次未渲染。")
        }
        if CompositeMaskGraph.usesSampledPupil(p),
           let growth = try? CompositeMaskGraph.plan(p).pupilExpansion(), growth.depth > 0 {
            result.append("组合成蒙版按每条入瞳光线先取九个画布像素邻样的最大透明度，再反相、加权和组合；最长外扩链 \(growth.depth) 像素。此处是设置，不代表已渲染。")
        }
        if let e = p.camera.exposure {
            result.append("摄影快门 \(e.angle)° · 采样 \(e.samples) · 颗粒 \(e.grain) · 种子 \(e.seed) · 相位 \(e.phase) · \(e.profile?.title ?? "均匀") · \(e.scanTitle)")
        } else { result.append("摄影快门与颗粒已关闭。") }
        if let matte = projectedMatteExposure(p) {
            let optics = matte["recipe"] as? String == "sharp_projected_alpha_then_plane_gaussian_per_sample"
                ? "，再对接收平面做高斯景深" : ""
            let sampling = matte["mode"] as? String == "grain_only" ? "单张画面重建" : "每个快门子帧重建"
            let eyes = matte["eye_mode"] as? String == "independent_left_right"
                ? "双眼分别计算曝光，之后才合并输出" : "单眼离屏输出"
            if let rays = matte["pupil_rays_per_pose"] as? Int {
                result.append(eyes + "：每个时刻按 \(rays) 条入瞳光线重算组合成蒙版，之后才统一曝光积分。已配置，不代表已渲染。")
            } else {
                result.append(eyes + "：\(sampling)清晰组合成蒙版后裁切\(optics)；可在快门或立体预览核对，不代表已渲染。")
            }
        }
        let held = p.layers.filter { $0.holdLocalShutter == true }
        if !held.isEmpty {
            let names = held.prefix(12).map { StudioDiscovery.label($0.name) }.joined(separator: "、")
            result.append("图层快门 · 固定本帧（\(held.count) 层）：" + names + (held.count > 12 ? "…" : ""))
        }
        if let s = p.camera.multiplane?.stereo {
            let enabled = p.camera.multiplane?.enabled == true ? "" : "（当前景深层级停用）"
            result.append("立体相机\(enabled) · 基线 \(s.baselineMM) mm · 会聚 \(s.convergenceM) m · \(s.layout.title) · " + (s.swapEyes ? "交换眼序" : "正常眼序"))
            if enabled.isEmpty, let graph = try? CompositeMaskGraph.plan(p), graph.usesProjectedMattes {
                let optics = CompositeMaskGraph.usesSampledPupil(p)
                    ? "各眼对每条入瞳光线分别重算蒙版和接收图层"
                    : (graph.usesGaussianMatte ? "各眼先用清晰蒙版裁切，再按景深对接收平面做高斯模糊" : "各眼保持清晰")
                result.append("多平面组合成蒙版随左右眼分别求值；" + optics + "。普通画布和单眼导出仍用中心视图。")
            }
            let linked = p.layers.lazy.filter { $0.meshStage?.projectRadius != nil }.count
            if linked > 0 {
                result.append(p.isPerspectiveCamera
                    ? "立体输出有 \(linked) 条工程镜头网格可按各眼重投影；普通画布保留原取样。"
                    : "工程内有 \(linked) 条工程镜头网格，立体重投影前请启用三维镜头。")
            }

        } else { result.append("立体相机已关闭。") }
        return result
    }

    static func patch(_ l: Layer, in p: Project) -> String? {
        guard let cap = l.jointPatch else { return nil }
        let source = p.layer(cap.source).map { StudioDiscovery.label($0.name) } ?? "?"
        let bone = p.bone(cap.bone).map { StudioDiscovery.label($0.name) } ?? "?"
        let paint = cap.liveFill == true ? "实时取源填充（hint=source，含渐变动画，不含描边）" : "固定色 " + cap.color
        return "关节补片 \(StudioDiscovery.label(l.name)) · 源 \(source) · 骨骼 \(bone) · 偏移 \(cap.offset.x),\(cap.offset.y) · 半径 \(cap.radius) · " + paint
    }

    static func axisDefinition(_ phrase:String) -> (String,Int,Double)? {
        guard phrase.utf8.count <= 512, let m = StudioPhrases.match(
            #"检查曲线原轴\s+([^/\\;；]{1,80}?)\s+([0-4])\s+第?([0-9]{1,6}(?:\.[0-9]{1,7})?)秒"#,phrase
        ), StudioSuite.validName(m[1]), let index = Int(m[2]), let seconds = Double(m[3]) else { return nil }
        return (m[1],index,seconds)
    }

    static func axisDetail(_ phrase:String,in p:Project) -> String {
        guard let (target,i,t) = axisDefinition(phrase), t <= p.duration,
              let curves = StudioActions.exactLayer(target,in:p)?.curvers, curves.indices.contains(i),
              (curves[i].keys.first?.controls.count ?? 0) >= 3 else {
            return "请核对图层、曲线编号、时长及至少三个控制点。可先发送「检查曲线变形」。"
        }
        let track = curves[i], source = track.axisKeys ?? []
        let exact = source.first { abs($0.time-t) < 1e-7 }
        let key = exact ?? track.sourceAxis(at:t) ?? track.neutralAxis
        let state = source.isEmpty ? "静态原轴" : (exact == nil ? "采样值（非键）" : "原轴键")
        let easing = key.hold ? "保持" : key.easing.displayName
        let span = track.sharedID.map { sharedCurver($0,in:p) } ?? ""
        let values = zip(key.points,key.tensions).map { "\($0.x),\($0.y),\($1)" }
        return "曲线原轴 \(StudioDiscovery.label(target)) \(i) · \(t) 秒 · \(state) · \(easing)\(span)\n轴点与切线倍率：" + values.joined(separator:" ")
    }

    static func dialDefinition(_ phrase:String) -> (String,Int,String,Double)? {
        guard phrase.utf8.count <= 512, let m = StudioPhrases.match(
            #"检查曲线拨杆\s+([^/\\;；]{1,80}?)\s+([0-4])\s+骨骼\s+([^/\\;；]{1,80}?)\s+角度\s*([+-]?[0-9]{1,3}(?:\.[0-9]{1,7})?)(?:度|°)?"#,phrase
        ), let i = Int(m[2]), let angle = Double(m[4]), (0.01...180).contains(abs(angle)),
              StudioSuite.validName(m[1]), StudioSuite.validName(m[3]) else { return nil }
        return (m[1],i,m[3],angle)
    }
    static func dialDetail(_ phrase:String,in p:Project) -> String {
        guard let (target,i,driver,angle) = dialDefinition(phrase),
              let curves = StudioActions.exactLayer(target,in:p)?.curvers, curves.indices.contains(i),
              let id = StudioActions.exactBone(driver,in:p)?.id,
              let d = curves[i].dials?.first(where:{$0.driver == id}),
              let stop = d.stops.first(where:{abs($0.angle-angle) <= 1e-7}) else {
            return "没有找到唯一匹配的曲线拨杆角度。可先发送「检查曲线变形」。"
        }
        let values = zip(stop.offsets,stop.factors).map { "\($0.x),\($0.y),\($1)" }
        return "曲线拨杆 \(StudioDiscovery.label(target)) \(i) 骨骼 \(StudioDiscovery.label(driver)) 角度\(stop.angle) · \(stop.easing.displayName)\n偏移与宽度倍率：" + values.joined(separator:" ")
    }

    static func sharedCurver(_ id:UUID, in p:Project) -> String {
        let slots = p.sharedCurverSlots(id)
        let labels = slots.map { StudioDiscovery.label(p.layers[$0.layer].name) + " " + String($0.curve) }
        return " · 共享 \(slots.count) 层：" + labels.joined(separator:"、")
    }

    static func curves(_ l: Layer, in p: Project) -> [String] {
        (l.curvers ?? []).prefix(CurverTrack.capacity).enumerated().map { i,c in
            let names = c.bones.prefix(16).map { id in p.bone(id).map { StudioDiscovery.label($0.name) } ?? "-" }.joined(separator:",")
            let mode = c.compress ? "压缩" : "普通"
            let times = c.keys.prefix(16).map { String($0.time) }.joined(separator:",")
            let rest = c.restPath?.map { "\($0.x),\($0.y)" }.joined(separator:" ")
            var extra = c.sharedID.map { sharedCurver($0,in:p) } ?? ""
            if let rest { extra += " · 静轴 " + rest }
            if let source = c.axisKeys {
                extra += " · 原轴动画 \(source.count) 键 [" + source.prefix(12).map { String($0.time) }.joined(separator:",") + "]"
                if let last = source.last {
                    extra += " · 末帧原点和倍率 " + zip(last.points,last.tensions).map { "\($0.x),\($0.y),\($1)" }.joined(separator:" ")
                }
            }
            for dial in c.dials ?? [] {
                let driver = p.bone(dial.driver).map { StudioDiscovery.label($0.name) } ?? "?"
                extra += " · 曲线拨杆 " + driver + " " + dial.stops.prefix(8).map { String($0.angle) + "°" }.joined(separator:",")
                if dial.stops.count > 8 { extra += "…共\(dial.stops.count)角度" }
            }
            return "曲线变形 \(StudioDiscovery.label(l.name)) \(i) \(mode) · 轴 \(c.start.x),\(c.start.y) 到 \(c.end.x),\(c.end.y) · 半径 \(c.radius) · \(c.keys.first?.controls.count ?? 0) 控制点 · \(c.keys.count) 键 [\(times)]" +
                (names.isEmpty ? "" : " · 绑定 " + names) + extra
        }
    }

    static func pins(_ p: Project) -> [String] {
        Array(p.bones.lazy.filter { $0.tags.contains("local-rig:pin") || $0.tags.contains("local-rig:stroke") }.prefix(64).map { b in
            let name = StudioDiscovery.label(b.name)
            if b.tags.contains("local-rig:pin") {
                let radius = LocalRigTools.radius(of:b).map { " · 半径 \($0)" } ?? ""
                let owner = p.layers.first(where:{ $0.boundBoneIDs.contains(b.id) }).map { " · 源 " + StudioDiscovery.label($0.name) } ?? ""
                return "针骨 \(name) · 位置 \(b.head.x),\(b.head.y) · X/Y 键 \(b.anim.x.keys.count)/\(b.anim.y.keys.count)" + radius + owner
            }
            return "笔迹骨链 \(name) · 长度 \(b.length)"
        })
    }

    static func hints(_ p: Project) -> [String] {
        var lines = [String]()
        if let e = p.camera.exposure {
            let hint = e.profile.map { " hint=" + $0.rawValue } ?? ""
            lines.append("shutter_set: rotate=\(e.angle) from=\(e.samples) value=\(e.grain) to=\(e.seed) x=\(e.phase) y=\(e.readout ?? 0)" + hint)
        }
        for l in p.layers.lazy.filter({ $0.holdLocalShutter == true }).prefix(4) {
            lines.append("shutter_set: shape=layer value=0 target=" + StudioDiscovery.label(l.name))
        }
        if let s = p.camera.multiplane?.stereo {
            lines.append("stereo_set: from=\(s.baselineMM) to=\(s.convergenceM) shape=\(s.layout.rawValue) hint=" + (s.swapEyes ? "swap" : "normal"))
        }
        let slots = PortableMedia.entries(in:p).lazy.filter { $0.stamp != nil }.prefix(12).map { String($0.slot) }
        if !slots.isEmpty { lines.append("media_detach linked slots: " + slots.joined(separator:",")) }
        lines.append(contentsOf:pins(p).prefix(3))
        for l in p.layers where lines.count < 10 && (l.curvers != nil || l.jointPatch != nil) {
            lines.append(contentsOf:curves(l,in:p))
            if let cap = patch(l,in:p) { lines.append(cap) }
        }
        return lines
    }
}

extension StudioDirector {
    /// Coarse impossibility guards, evaluated again on the current *draft*
    /// so A can build the prerequisite for B inside one atomic proposal.
    /// No positive gate implies that every choice of target can succeed.
    func prerequisite(in p: Project) -> String? {
        switch self {
        case .pin:
            // Existing pins remain editable at capacity. LocalRigTools enforces
            // the exact classic/overlay creation limit against the chosen owner.
            if p.bones.count >= 512 {
                let pins = Set(p.bones.lazy.filter { $0.tags.contains("local-rig:pin") }.map(\.id))
                guard p.layers.contains(where: { !pins.isDisjoint(with:$0.boundBoneIDs) }) else { return "bone_limit" }
            }
            return p.layers.contains { $0.kind == .vector || $0.kind == .image } ? nil : "needs_vector_or_bitmap"
        case .perspective, .initial, .discard: return p.rigSetList.isEmpty ? "needs_rig_set" : nil
        case .moveCut, .deleteCut: return p.rigSetList.contains { !$0.switches.isEmpty } ? nil : "needs_rig_cut"
        case .controls, .boneLane: return p.bones.isEmpty ? "needs_bone" : nil
        case .review: return (try? ReviewDraftNote.frameCount(p)) == nil ? "needs_valid_timeline" : nil
        case .noteLane: return nil
        case .audioLane: return p.audioArrangement?.clips.isEmpty == false ? nil : "needs_mixer_clip"
        case .videoLane: return p.layers.contains { $0.mediaSamples != nil && $0.stageLane == nil } ? nil : "needs_video"
        case .meshLane: return p.layers.contains { $0.meshStage != nil && $0.stageLane == nil } ? nil : "needs_mesh"
        case .laneRange, .laneMute, .laneDetach: return p.layers.contains { $0.stageLane != nil } ? nil : "needs_lane"
        case .lanePlay: return p.layers.contains { $0.stageLane?.kind == .video || $0.stageLane?.kind == .mesh } ? nil : "needs_media_lane"
        case .laneText: return p.layers.contains { $0.stageLane?.kind == .note } ? nil : "needs_note_lane"
        case .followFK: return p.bones.count < 2 ? "needs_two_bones" : nil
        case .clearFK: return p.bones.contains { $0.fkFollow != nil } ? nil : "needs_fk_follow"
        case .bindOffset: return p.bones.isEmpty ? "needs_bone" : (p.layers.contains { ($0.kind == .vector || $0.kind == .image) && $0.skinBaseIDs.isEmpty } ? nil : "needs_unbound_art")
        case .clearOffset: return p.layers.contains { $0.hasPoseOffsets } ? nil : "needs_rigid_offset"
        case .movePin, .resizePin: return p.bones.contains { $0.tags.contains("local-rig:pin") } ? nil : "needs_pin"
        case .chain: return p.bones.count < 512 ? nil : "bone_limit"
        case .brush: return p.isPerspectiveCamera ? "needs_flat_view" : nil
        case .bend: return p.layers.contains { $0.kind == .vector || $0.kind == .image } ? nil : "needs_art"
        case .curverAxis:
            return p.layers.contains { l in l.curvers?.contains(where:{ ($0.keys.first?.controls.count ?? 0) >= 3 }) == true } ? nil : "needs_three_point_curve"
        case .curverLink:
            guard p.layers.lazy.filter({ $0.kind == .vector || $0.kind == .image }).prefix(2).count == 2 else { return "needs_two_art_layers" }
            return StudioDirector.unbend.prerequisite(in:p)
        case .curverDial: return p.bones.isEmpty ? "needs_bone" : StudioDirector.unbend.prerequisite(in:p)
        case .unbend: return p.layers.contains { $0.curvers?.isEmpty == false } ? nil : "needs_curver"
        case .patch:
            if p.bones.isEmpty { return "needs_bone" }
            return p.layers.contains { $0.kind == .vector } ? nil : "needs_vector"
        case .adjust, .remove: return p.layers.contains { $0.jointPatch != nil } ? nil : "needs_patch"
        case .shutter, .stereo: return nil
        case .mono: return p.camera.multiplane?.stereo == nil ? "needs_stereo" : nil
        case .detach: return PortableMedia.entries(in:p).contains { $0.stamp != nil } ? nil : "needs_link"
        }
    }
}

/// Transient, revision-bound commit receipt. Never store the user's text,
/// model reply, names, media hashes, paths or uploaded bytes. No receipt on
/// a preview or a failed/cancelled transaction. The next planner receives
/// just known executor IDs, with actual readback supplied by project hints.
struct StudioReceipt {
    let epoch: UUID
    let revision: Int
    let tools: [String]
    let deltaLayers: Int
    let deltaBones: Int
    let deltaAssets: Int
    private let tracking: [String:Int]?

    init?(_ review: StudioReview, result: Project, revision: Int) {
        let executed = review.report.items
        guard result == review.proposed, result != review.original, !executed.isEmpty,
              executed.count == review.plan.actions.count, executed.allSatisfy(\.isOK),
              executed.contains(where:{ StudioToolScope.contracts[$0.action.preset] != nil }) else { return nil }
        self.epoch = review.epoch; self.revision = revision
        let allowed = Set(ActionApplier.scenePresets + MotionLibrary.names + ["clip","transform","recolor","raw","camera"])
        tools = executed.map { allowed.contains($0.action.preset) ? $0.action.preset : "other" }
        deltaLayers = result.layers.count - review.original.layers.count
        deltaBones = result.bones.count - review.original.bones.count
        deltaAssets = result.assets.count - review.original.assets.count
        if executed.count == 1, let action = executed.first?.action,
           let selection = StudioProduction.trackingSelection(action) {
            guard let layer = StudioActions.exactLayer(action.target,in:result),
                  var data = MotionTracking.windowReadback(selection.window,targetID:layer.id,pair:action.moveX != 0,reseed:selection.reseed,
                                                            before:review.original,after:result) else { return nil }
            // These are reviewed matcher inputs, not inferred from baked
            // positions. Never put coordinates or project labels in the hint.
            if !selection.radii.isEmpty {
                data["radiusSlots"] = selection.radii.count
                for (index, item) in selection.radii.enumerated() {
                    guard let item else { continue }
                    data["requestedTemplateRadius\(index+1)"] = item.template
                    data["requestedSearchRadius\(index+1)"] = item.search
                }
            }
            if let reset = selection.reseed { data["reseedFrame"] = reset.frame }
            tracking = data
        } else { tracking = nil }
    }

    func matches(_ epoch: UUID, _ revision: Int) -> Bool { self.epoch == epoch && self.revision == revision }

    var hint: String { "committed_edit_ids (past, do not replay): " + tools.joined(separator:",") }

    var json: String {
        var fields: [String:Any] = ["protocol":"animuse.receipt.v1","state":"committed_in_document","revision":revision,
                                   "tools":tools,"layerDelta":deltaLayers,"boneDelta":deltaBones,"assetDelta":deltaAssets,
                                   "fileWritten":false,"providerVerified":false]
        if let tracking { fields["trackingWindow"] = tracking }
        return StudioInventory.json(fields)
    }

    static let none = #"{"protocol":"animuse.receipt.v1","state":"no_current_commit"}"#
}
