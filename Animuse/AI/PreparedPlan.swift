import Foundation

/// The planner returns a complete replacement on each correction, not a patch.
/// Stage it on a copy. The caller commits once, then runs the accepted app effects.
struct PreparedPlan {
    let scene: PlanSpec
    let report: ApplyReport
    let editedProject: Project?
    let effects: [ActionSpec]

    /// The local shelf can span documents. Only the exact controller command
    /// carries this capability: provider plans cannot request or replay it.
    init(paste snapshot:LayerTransfer, title:String, offset:Vec2, mirrored:Bool, project:Project, at start:Double) throws {
        var candidate = project
        try snapshot.paste(into:&candidate,as:title,offset:offset,mirrored:mirrored)
        candidate = try candidate.reconcilingLiveRigEdit(from:project)
        guard StudioWork.validCelTracks(candidate) else { throw LayerTransfer.Problem.invalid }
        var a = ActionSpec()
        a.preset = "layer_copy"; a.target = snapshot.name; a.switchTo = title
        a.shape = mirrored ? "privateMirror" : "privatePaste"; a.x = offset.x; a.y = offset.y
        var plan = PlanSpec(); plan.actions = [a]
        let detail = (mirrored ? "镜像粘贴" : "粘贴") + snapshot.summary + " → 「\(title)」偏移 \(offset.x),\(offset.y)"
        scene = plan; effects = []; editedProject = candidate
        report = ApplyReport(items:[AppliedAction(action:a,status:detail,endTime:start)],end:start)
    }

    /// The private tool session has already applied each step once, in
    /// order, and frozen the native report. Never replay those operations.
    init(scene:PlanSpec,report:ApplyReport,verifiedProject:Project) {
        self.scene = scene; self.report = report; self.editedProject = verifiedProject; self.effects = []
    }

    init(_ plan: PlanSpec, project: Project, at start: Double) {
        var scene = plan
        scene.actions.removeAll { ActionApplier.appPresets.contains($0.preset) }
        self.scene = scene
        if let first = plan.actions.first, StudioSequence.kind(first) != nil, ["allComps","rangeComps"].contains(first.text), project.layerCompList.isEmpty {
            report = ApplyReport(items: [AppliedAction(action: first, status: "bad split sequence", endTime: start)])
            effects = []
            editedProject = nil
            return
        }
        if let action = StudioActions.unsafeEffect(plan) {
            report = ApplyReport(items: [AppliedAction(action: action, status: "bad editor effect", endTime: start)])
            effects = []
            editedProject = nil
            return
        }
        var candidate = project
        var report = scene.actions.isEmpty ? ApplyReport() : ActionApplier.apply(scene, to: &candidate, at: start)
        if let last = scene.actions.last, !StudioWork.validCelTracks(candidate) {
            report.items.append(AppliedAction(action: last, status: "bad cel key", endTime: start))
        }
        if let last = scene.actions.last, report.items.allSatisfy(\.isOK) {
            do {
                candidate = try candidate.reconcilingLiveRigEdit(from:project,
                    detaching:Self.rigDetachTargets(scene,in:project))
            } catch {
                let detail = (error as? LinkedScene.LiveRigFailure)?.localizedDescription ??
                    LinkedScene.LiveRigFailure.conflict.localizedDescription
                report.items.append(AppliedAction(action:last,status:"bad live rig: " + detail,endTime:start))
            }
        }
        if let last = scene.actions.last, report.items.allSatisfy(\.isOK) {
            do { try PlaneTravelEdit.validate(in:candidate) }
            catch { report.items.append(AppliedAction(action:last,status:"bad plane travel: " + error.localizedDescription,endTime:start)) }
        }
        self.report = report
        let accepted = report.items.allSatisfy { $0.isOK }
        editedProject = accepted && !scene.actions.isEmpty ? candidate : nil
        effects = accepted ? plan.actions.filter { ActionApplier.appPresets.contains($0.preset) } : []
    }

    static func rigDetachTargets(_ plan:PlanSpec,in project:Project) -> Set<UUID> {
        guard !project.liveRigReferences.isEmpty else { return [] }
        return Set(plan.actions.compactMap { action in
            guard action.preset == "link_local" else { return nil }
            return StudioActions.exactLayer(action.target,in:project)?.id
        })
    }

    var failure: String? {
        let failed = report.items.filter { !$0.isOK }
        guard !failed.isEmpty else { return nil }
        let names = failed.prefix(4).map { ChatPlanner.labels[$0.action.preset] ?? $0.action.preset }
        let guidance: String
        switch failed.first?.status {
        case let failure? where failure.hasPrefix("bad plane travel: "):
            guidance = String(failure.dropFirst("bad plane travel: ".count))
        case let failure? where failure.hasPrefix("bad cycle: "):
            guidance = String(failure.dropFirst("bad cycle: ".count))
        case let failure? where failure.hasPrefix("bad live rig: "):
            guidance = String(failure.dropFirst("bad live rig: ".count))
        case let failure? where failure.hasPrefix("bad matte removal: "):
            guidance = String(failure.dropFirst("bad matte removal: ".count))
        case "cannot split image rig":
            guidance = "请使用未绑定、无动画的独立 PNG，并检查每个角色的轮廓。无法完整拆分，原图未改动。"
        case "unknown character":
            guidance = "此角色没有对应的经典造型。请使用动画导演绘制或指定已有图层。"
        case "bad master_lift":
            guidance = "请核对母片帧段和区外跨镜/淡化。留黑保留原素材和片长，不会截掉区外声音。没有改动。"
        case "bad master_insert_span":
            guidance = "请核对原母片插入帧及已暂存源的声画长度；插入点不能截断其他镜头的先入、延出或淡化。没有改动母片。"
        case "bad master_relocate":
            guidance = "请检查母片移段，核对原帧范围和原落点。原选段两端、落点任一处如有仍在使用的先入/延出或淡化，不能自动截掉。没有改动。"
        case "bad master_overwrite":
            guidance = "请核对母片起止帧、已导入的有声源及源入点。不能影响区外仍有用的跨镜或淡化；请先检查母片覆盖。没有改动母片。"
        case "bad master_extract":
            guidance = "请先「检查母片波纹 31–40帧」核对范围。请选择母片帧并避开保留区的先入、延出或淡化，且至少保留一帧。母片未改动。"
        case "bad master_slip":
            guidance = "请用「检查母片滑动 镜2」核实声画可用帧数。当前源、备选声画与先入/延出都要有余量。没有改动母片。"
        case "bad master_slide":
            guidance = "请选择前后都有相邻镜头的中间镜号，确认两侧保留至少一帧，且有足够已发布的画面、声音及跨镜余量。没有改动母片。"
        case "bad master_roll":
            guidance = "请核对相邻镜号和方向，两镜都要保留至少1帧，备选画面和已发布音源要够新长度及原跨镜余量。没有改动母片。"
        case "bad master_sound_take":
            guidance = "请选有已发布音轨的兼容备选源，确保入点两侧够先入、延出和整镜长度，且目标镜头并未静音；原工程未改动。"
        case "bad master_picture":
            guidance = "候选镜头和原镜头必须已存在、规格一致，并有足够画面帧数。请核对母时间轴镜号、源号、入点和片长；原片未修改。"
        case "bad shot_reframe":
            guidance = "需使用导演连续编号且有硬切保护的平面镜头；不支持跟拍、景深、智能驱动、受控或静音轨。请检查目标视窗未超出画布，倍率在 1–6 之间。"
        case "bad master_insert", "bad master_move", "bad master_move_scene", "bad master_trim", "bad master_audio", "bad master_scene", "bad master_remove", "bad master_split", "bad master_duplicate":
            guidance = "请先「检查母时间轴」。镜号从 1 开始，源 0 是当前工程，入点从 0 开始。核对声画余量与淡入淡出；外部来源需先在母时间轴手动导入。"
        case "bad rig_facing", "bad rig_facing_clear", "bad rig_motion", "bad rig_path":
            guidance = "先「检查骨架朝向」。每个方向只分配一套原稿；位移骨须在角度组外，区间 1–3600 帧，不可覆盖冲突切点。"
        case "bad layer_fx":
            guidance = "先「检查图层效果」。指定唯一图层、帧号、效果、颜色和尺寸；阴影还需偏移。删除只适用于已有键。"
        case "bad gait_bake":
            guidance = "先「检查步态」。选侧视原画、两条独立腿链及空闲帧，每步至少 4 帧。脚踝超出可达范围时缩短步幅。"
        case "bad lip_patch":
            guidance = "先「检查口型轨」。请指定本机未受控切换组、0 起首帧及帧数，音量为每帧一个 0–3 级别。"
        case "bad frame_rate":
            guidance = "请先「检查帧率」。切换须保持画格关键帧对齐；已有母片、相同帧率或非法比率不会改动。"
        case "bad vector_junction","bad vector_release","bad vector_visibility":
            guidance = "先「检查轮廓」。指定形状号和锚点命令号；联动需不同形状的开放路径，基准和各节点帧均不能超过容差。显隐仅影响点工具，不改描边。"
        case "bad shape_fill":
            guidance = "请指定已有纯色填充的本机闭合形状，形状从 0 开始；静态改色须非透明。关键帧用「调整填色键 图层 形状0 24帧 #2271AC80」，不改设置色；支持透明度 00。渐变、点色、液态和引用画稿不会被改写。"
        case "bad vector_magnet":
            guidance = "请先「检查轮廓」，确认笔迹扫到目标。恢复需要已有动画和晚于第零帧的时间。选点磁笔限同一形状内 1–16 个可见、未联动的锚点；重复闭合点只选一端，不能无损切分缓动时请选已有节点帧。"
        case "bad shape_outline","bad vector_morph","bad vector_weld","bad vector_draw","bad vector_move","bad vector_split","bad vector_curve","bad vector_delete":
            guidance = "请先「检查轮廓」。形状和路径命令从 0 起，增删锚点需要未绑定点动画的可编辑原稿。"
        case "bad draw_geometry":
            guidance = "使用新图层名，填色或描边须可见。螺旋线只用描边，星形可选 3–32 个角。"
        case "bad canvas_size","bad canvas_fill","bad canvas_gradient":
            guidance = "先「检查画布」。尺寸为 16–8192 的整数，母片含外部来源时画幅固定，不会拉伸现有画稿。"
        case "bad bone_add","bad bone_rename","bad bone_delete":
            guidance = "请给出本机骨骼的明确名称。只可删除没有子骨、关键帧或关联数据的末骨。"
        case "bad layer_rename","bad layer_order","bad layer_eye","bad layer_copy","bad layer_flip":
            guidance = "先「检查层序」。复制画稿、水平翻稿限独立矢量；含绑定请「复制分支 船 改为 船影」或「水平镜像分支 船」，指定顶层且蒙版和路径在组内。"
        case "bad extend_reel":
            guidance = "请写延长后的总帧数，仅可延长，不会截短。混音工程须先单独处理时间范围。"
        case "bad point_snap":
            guidance = "请先检查轮廓。指定当前帧可见的本机矢量节点，例如「吸附节点 云 1秒 形状0 命令1 锚点 grid16」。隐藏、只读、无法稳定反投影或已对齐不会写入。"
        case "bad layer_snap":
            guidance = "请按顺序选择可编辑图层，首个为主选。吸附会拒绝活动约束、无法分解的变换与无效时间。"
        case "bad group_create","bad group_composite","bad group_passthrough":
            guidance = "请先「检查组隔离」。请使用本机普通组。组内可跨景深，组外按组所在平面排序。恢复穿透前需清除组蒙版。"
        case "bad depth_iris","bad depth_gaussian":
            guidance = "「检查光阑」可查看当前摄影景深。先校准镜头，叶片数 0 或 3–11，宽高比 0.5–2。"
        case "bad layer_metadata","bad layer_metadata_clear":
            guidance = "请输入「检查制作标注」。一次可选 1–64 个明确、不重复的本机图层；不能改引用内部。"
        case "bad link_rig_bone_delete","bad link_rig_layer_delete":
            guidance = StudioWorkspace.rigScalarDeleteHelp
        case "bad link_rig_bone_key","bad link_rig_bone_follow":
            guidance = "请选择唯一的实例组和其原骨，指定实际已有的通道。 " + StudioWorkspace.rigBoneHelp
        case "bad link_rig_layer_key","bad link_rig_layer_follow":
            guidance = "请选择唯一实例及其原层，不能用复制子层或摆放组代替原层。 " + StudioWorkspace.rigLayerHelp
        case "bad link_rig_visibility_key","bad link_rig_visibility_follow","bad link_rig_drawing_key","bad link_rig_drawing_follow",
             "bad link_rig_visibility_delete","bad link_rig_drawing_delete":
            guidance = "请指定唯一的实例、原层和直接子稿，不能使用复制层或下标。 " + StudioWorkspace.rigStepHelp
        case "bad link_rig_point_offset","bad link_rig_point_follow","bad link_rig_point_key","bad link_rig_point_delete":
            guidance = "请选择唯一实例与原矢量层中的现有锚点或控制柄。帧号、坐标或拓扑不合规，或指定键未变化时，整组不写入。 " + StudioWorkspace.rigPointHelp
        case "bad link_live_rig":
            if let a = failed.first?.action, StudioWorkspace.rigCopyShapes.contains(a.shape) {
                var attempt = PlanSpec(); attempt.actions = [a]
                guidance = StudioWorkspace.rigEditHelp("",attempted:attempt)
            } else {
                guidance = "请指定唯一的顶层角色组、已载入的单角色工程引用组或其 UUID。实例名称不能重复；位置时间须在片内。不能引用另一个表演实例。 " + StudioWorkspace.rigCommandHelp
            }
        case "bad link_place","bad link_local":
            guidance = "请「检查引用组」，指定已存在的本机引用组完整名称。本次编辑不读来源；如需更新，单独发送「刷新第1个引用」并核对来源。"
        case "bad render_checkpoint","bad render_checkpoint_clear":
            guidance = "请「检查分段渲染」。设置 1–600 秒的整数恢复间隔，不会自动入队。"
        case "bad live_follow","bad follow_edit","bad follow_key","bad follow_key_remove","bad follow_clear":
            guidance = "输入「检查实时沿径」。需要本机单轮廓引导和独立跟随层。开放路径的进度限 0–1，删除时须留下至少一个进度键。"
        case let failure? where failure.hasPrefix("bad mask_stack: ") || failure.hasPrefix("bad mask_clear: "):
            guidance = String(failure.dropFirst(failure.hasPrefix("bad mask_stack: ") ? "bad mask_stack: ".count : "bad mask_clear: ".count))
        case "bad mask_stack","bad mask_clear":
            guidance = "请检查蒙版堆栈。普通来源用本机矢量或 PNG；需要隔离组的合成结果时，请明确指定「组合成」。每次最多 8 个不同来源。去除蒙版请指定目标图层。"
        case "bad cage_key","bad cage_key_remove","bad cage_clear","bad cage_split","bad cage_flip","bad cage_rebind":
            guidance = "输入「检查变形网格」。使用已有行列数和从 0 开始的编号；不可翻面或塌陷。删除最后一帧请用「解除变形网格 图层名」。"
        case "bad curve_hold_frames":
            guidance = "请在所有选定轨道的入点、出点先打键。步长为正整数，相位小于步长，最多 20000 个键。请避开同轨动作覆盖和实时约束。"
        case "bad curve_group","bad curve_remove","bad curve_transform","bad curve_handles","bad curve_ease","bad curve_value","bad curve_view":
            guidance = "输入「检查曲线组」。请使用已打键的唯一通道和片内时段；不能覆盖或越过其它关键帧。换画轨与外部引用仅供对照。"
        case "bad rig_group_edit":
            guidance = "请用「检查骨架组」核对本机组名、唯一骨名和切点。每组 2–16 个独立角度；不能移出默认或切点使用的角度，不能操作关联骨架。"
        case "bad comp_update":
            return "图层组合不存在、重名或没有可记录的图层；未改动。"
        case "bad action_cycle","bad action_cycle_clear":
            guidance = "输入「检查动作循环」。请用动作实例名而不是动作源名，速度 0.125–8，相位 0–1。"
        case "bad pose_reflect":
            guidance = "请先「检查姿态镜像」。按秒镜像需同时配对不同父骨；跨父骨可用「单帧姿态镜像 胸 第12帧 互换 左腕,右腕」。检查帧号、限位、IK 与延迟跟随。"
        case let value? where value.hasPrefix("bad cloth_bake: "):
            guidance = String(value.dropFirst("bad cloth_bake: ".count))
        case "bad cloth_bake":
            guidance = "请用未绑定的独立矩形矢量层。若已烘焙，先「检查布面」或在副本中调整节点。圆障须为另一静止图层。"
        case "bad trace_tint","bad trace_reset":
            guidance = "请输入「检查洋葱皮」。分别设置过去或将来帧的 #RRGGBB 和 0–1 不透明度。"
        case "bad vector trim":
            guidance = "请在本机独立线稿上给出命中的坐标和 0.5–16 像素容差：裁尾选悬空段，切段选两个交点之间，焊接选交点或开口端点。"
        case "bad subject_camera", "bad subject_remove":
            guidance = "请检查跟拍时段。选 1–8 个本机稿件或组，避免重叠；删除时需给出同一时段。"
        case "bad depth_lens", "bad depth_legacy":
            guidance = "请检查摄影设置。物理镜头需要焦距 18–200 mm、光圈 f/1.2–22、感光面宽 16–70 mm；旧版跟拍时段需重新保存后再启用景深。"
        case "bad timeline_ripple":
            guidance = "请先检查波纹编辑。独立发送，从第 0 帧开始编号；检查片长、引用、混音和被切开的关键帧。"
        case let value? where value.hasPrefix("bad smart_channel: "):
            guidance = String(value.dropFirst("bad smart_channel: ".count))
        case let value? where value.hasPrefix("bad smart_record: "):
            guidance = String(value.dropFirst("bad smart_record: ".count))
        case "bad smart_record":
            guidance = "请先检查动作库。请选择有变化的本地动作、新名称或独立控制骨，给出正负角度。"
        case "bad smart_shape","bad smart_capture","bad smart_shape_remove","bad smart_channel","bad smart_channel_remove","bad smart_driver":
            guidance = "请检查智能骨。使用独立驱动骨和本机目标，检查角度、通道和节点顺序。采样稿件拓扑须一致且有实际差异。"
        case "bad style_new","bad style_capture","bad style_link","bad style_update","bad style_rename","bad style_delete","bad style_detach":
            guidance = "请检查共享样式。选择本机矢量形状、存在的属性和准确的样式名；不能用实色覆盖渐变。线色和线宽需共同启用。"
        case "bad paint_edge":
            guidance = "核对样式名、形状和色标编号。只在未设键的相邻两色间插入，移动时不可越过邻色；有动画请使用渐变硬边键。"
        case "bad paint_style","bad paint_key","bad paint_link","bad paint_detach","bad paint_key_remove","bad paint_clear":
            guidance = "请检查渐变样式。指定本机图层、形状号和色标；共享样式须先关联，新增关键帧须匹配原有类型与色标数量。"
        case "bad mesh_add","bad mesh_scene","bad mesh_tint","bad mesh_remove","bad mesh_vertex","bad mesh_vertex_remove","bad mesh_map","bad mesh_unmap":
            guidance = "请检查三维场景。对象 0 是主模型，−1 是场景相机；顶点和源帧均从 0 起。面片只接收工程内图片。已有手改的投影不会被覆盖。"
        case "bad rig_turn":
            guidance = "先检查骨架组：两个已有角度须在同组，画稿可配对，时段内不能有别的切点。请预留 2–240 帧，转角幅度 5–150 度。"
        case "bad rig group", "bad rig member", "bad rig_cut_move", "bad rig_cut_delete", "bad rig_initial", "bad rig_dissolve":
            guidance = "请输入「检查骨架组」核对本机组名、成员和切点。不能移动到已有切点，也不能编辑工程引用。"
        case "bad rig_controls":
            guidance = "请指定 1–64 根本机控制骨，不得重复，也不能选择内部锚点或引用骨骼。"
        case "bad fk_follow", "bad fk_clear":
            guidance = "请用本机普通 FK 骨，避免 IK 和循环依赖。延迟 −48 到 96 整帧，混合 0.01 到 1。末尾可指定旋转、平移、缩放或全部。"
        case "bad rig_bind_offset", "bad rig_unbind_offset":
            guidance = "请选择未绑普通骨的本机矢量或 PNG。单骨用「保姿绑定」，2–4 根骨用「多骨保姿绑定」。须在片尾前选活动骨。"
        case "bad lane_audio", "bad lane_bone", "bad lane_mesh", "bad lane_video", "bad duplicate layer":
            guidance = "请核对名称及现有来源。音频按混音台序号从 1 开始，视频和模型轨须已有素材；同一来源不能重复建立。"
        case "bad lane_note", "bad lane_range", "bad lane_text", "bad lane_playback", "bad lane_mute", "bad lane_detach", "bad stage lane":
            guidance = "请先检查专用层。时段须在片内，声音长度不能超出素材。视频或模型偏移须早于源片尾，速度 0.125–8 倍。"
        case "bad review_note":
            guidance = "请指定片内从 0 开始的帧号及不超过 512 字节的单行意见。不能重复添加同帧同文标记。"
        case "bad local_pin_radius", "bad pin owner", "bad local_pin", "bad local_pin_move", "bad local_chain":
            guidance = "请检查骨骼重名、绑骨状态、针骨半径以及位置。笔迹骨链需 2–17 个点，每节长度 3–4096。"
        case "bad vector_brush":
            guidance = "请检查图层名、笔尖、压力和坐标。矢量橡皮需擦到可见画稿；逐点动画请先转成普通画稿。"
        case "bad curver_axis":
            guidance = "原轴动画需 3–16 个有序点，端点与绑定轴相同，切线倍率 0.05–2。发送「检查曲线变形」查看原轴键。"
        case "bad curver_link":
            guidance = "请先「检查曲线变形」。用「共享曲线 金带 0 到 碧带」追加到另一未满曲线数上限的本地画稿层。要独立保留动画，请用「解除曲线共享 碧带 0」。"
        case "bad curver_dial":
            guidance = "先「检查曲线变形」。请给出骨骼名、非零角度，并依次给出每个控制点的偏移和宽度倍率。"
        case "bad curver_key", "bad curver_remove":
            guidance = "请从「检查曲线变形」核对绑定轴、控制点和从 0 开始的编号。删除帧需给出准确时间。"
        case "bad patch_create", "bad patch_adjust", "bad patch_remove":
            guidance = "请从「检查关节补片」核对图层、骨骼与半径。源层需为未遮罩、无特效的不透明本地矢量画稿。"
        case let failure? where ["bad stereo_set: ", "bad shutter_set: ", "bad depth_lens: ", "bad depth_legacy: ", "bad lens: "].contains(where:failure.hasPrefix):
            let prefixes = ["bad stereo_set: ", "bad shutter_set: ", "bad depth_lens: ", "bad depth_legacy: ", "bad lens: "]
            guidance = String(failure.dropFirst(prefixes.first(where:failure.hasPrefix)?.count ?? 0))
        case "bad shutter_set", "bad stereo_set", "bad stereo_clear":
            guidance = "请先发送「检查摄影设置」核对快门参数与立体布局。"
        case "bad media_detach":
            guidance = "请先发送「检查媒体关联」核对当前槽位。只能解除已记录指纹的单个来源。"
        case "bad ink":
            guidance = "请检查本地矢量线稿、形状及锚点或线段编号（从 0 开始）。先发送「检查矢量层」查看可用编号。"
        case "bad parenting":
            guidance = "请核对父骨切换时间和绑定。不能循环指定、修改外部引用或切换受 IK 控制的关节。可先发送「检查父骨」。"
        case "bad batch layers":
            guidance = "请指定 2–64 个不同的本地图层，避免受驱动的通道和不可分解的层级变换。"
        case "bad mesh":
            guidance = "请核对模型名称、投影参数、片长及封闭轮廓。已手改的投影轨不能覆盖。可先发送「检查三维投影」。"
        case "bad cast":
            guidance = "请指定 2–4 位不同演员的头骨并使用未占用的排练名称。可先发送「检查多人排练」。"
        case "bad stack":
            guidance = "请使用未做布尔运算的矢量图层，核对形状编号及排序方向。"
        case "bad linked bucket":
            guidance = "选同层无填充轮廓和贯穿线，指定一侧的局部内点。直线可贯穿凸曲线或简单多边形；单段单调贝塞尔须贯穿凸多边形。只能固定已有的静态联动填色。"
        case "bad bucket seam":
            guidance = VectorBucket.Problem.seam.localizedDescription
        case "bad bucket ring":
            guidance = VectorBucket.Problem.ring.localizedDescription
        case "bad bucket":
            guidance = "请选未绑权重且没有形状键的本地闭合线稿，指定图层局部坐标内点和 0–16 像素的补缝值。"
        case "bad camera3d":
            guidance = "请核对镜头通道、数值和片内时间。删除键需指定准确时间。可先发送「检查三维镜头」。"
        case "bad guide line":
            guidance = "请指定新的图层名、不同的起终点、十六进制颜色和 1–120 像素线宽。"
        case "bad chain overlap","bad ik chain":
            guidance = "请选择连续且无重叠的 3–16 节骨链，手柄需独立。可先发送「检查 IK 链」。"
        case "bad point group":
            guidance = "请检查可编辑矢量图层、形状号及锚点编号。透视需顺时针凸四边形。已有形状帧请改写关键帧，不能覆盖基准稿。"
        case "bad face demo":
            guidance = "请检查头部、眼或嘴绑定，预留两秒，并选择未使用的动作名。这是合成校准，不是真人采集。"
        case "bad unchanged edit":
            guidance = "没有实际变化，未重复记入撤销历史。"
        case "bad studio range":
            guidance = "请检查时间和强度，起点按当前编辑位置偏移。"
        case "bad scalar channel", "bad editorial label":
            guidance = "请核对骨骼、图层或相机的通道名称和已经存在的关键帧。引用工程的通道不可编辑。"
        case "bad unchanged channel":
            guidance = "通道已经处于指定状态，未重复记录。"
        case "bad production arguments", "bad studio arguments":
            guidance = "请核对参数。曝光表按整数帧计；运动跟踪需提供首帧归一化坐标。输入「工具清单」可查看格式。"
        case "bad sheet target", "bad sheet edit", "bad sheet drawing":
            guidance = "请核对画格轨、稿号及帧范围；有动作驱动或插入后会丢失切点时不会写入。输入「检查曝光表」查看现有画稿。"
        case "bad liquid target", "bad liquid polygon", "bad liquid geometry":
            guidance = "请核对闭合路径及从 0 开始的形状编号，运算形状前需有底形。已有节点帧或手绘权重时不能添加形状。"
        case "bad tracking source", "bad tracking result":
            guidance = "请先导入连续画面，选未绑骨、无位置动画的独立图层，并在首帧指定清晰且不靠边的跟踪点。跟踪不可靠时不会写入位置键。"
        case let failure? where failure.hasPrefix("bad tracking window: "):
            guidance = String(failure.dropFirst("bad tracking window: ".count))
        case "bad action modifier":
            guidance = "修饰器和静音属于整条轨道。请选完整源范围，或改用「引用动作」以保留目标键。"
        case "bad source_key", "bad source_track", "bad instance_action", "bad retarget_action":
            guidance = "先「检查动作库」。源内时间从 0 秒起，轨道和引用须唯一；重定向要求子树可一一对应。"
        case "bad action source", "bad action placement":
            guidance = "请核对动作库名称、实例名称和时间。动作源需有可用关键帧，实例名称不能重复。"
        case "bad mixer edit":
            guidance = "请先在混音台加入音源，按从 1 开始的片段编号调整；音量 0–2，声像 -1–1。"
        case "bad point frame":
            guidance = "请指定当前工程范围内从 0 开始的整帧和唯一矢量层名。例如「第24帧 矢量点 导线 0:1 入柄 偏移 0,26」。"
        case "bad point offset", "bad point target":
            guidance = "请核对矢量层、从 0 开始的形状与命令序号，以及实际存在的锚点或控制柄。"
        case "bad comp selection":
            guidance = "请核对组合和图层名称。创建组合不能覆盖已有名称，还原需先应用组合。"
        case "bad cel track", "bad cel name", "bad cel key", "bad cel source":
            guidance = "请使用独立画格轨以及片内空帧。采集时请选择未绑骨的矢量层，不能覆盖已有画稿。"
        case "bad retime collision":
            guidance = "变速会合并画格或节点关键帧，请降低倍速。"
        case "bad split sequence":
            guidance = "先保存至少一个图层组合，再按组合输出序列。"
        case "bad editor effect":
            guidance = "请单独发送编辑指令，再从界面选择工程和导出格式。"
        case "bad rig name", "bad rig roots":
            guidance = "请指定新组名和 2–16 个不重叠、尚未分组的骨架分支。"
        case "bad rig duplicate":
            guidance = "请检查原骨架、新名称和组名。已分组的骨架必须加入原组，不能直接复制引用内容或与其他骨架混绑的图层。"
        case "bad rig duplicate active action":
            guidance = RigSetError.activeAction.localizedDescription + "\n" + StudioRigHold.help
        case "bad rig duplicate size":
            guidance = "每次只能复制一套骨架；骨骼与图层合计超过 20 万关键帧时请在界面中操作。"
        case "bad rig cut":
            guidance = "请核对组名及成员骨骼，并将切换时间设在片段内。"
        case "bad static setting":
            guidance = "图层距离和多平面设置是全片属性，请去掉起始时间。"
        case "bad child order":
            guidance = "请指定唯一的本机隔离合成组，例如「合成组 布景 按真实距离排序」。不能修改引用内的组。"
        case "bad plane depth", "bad lens":
            guidance = "距离应为 2–100 米，景深强度 0–36，透视强度 0–1。"
        case "bad smart focus":
            guidance = "智能骨已在驱动焦面，所选端点无法在 2–100 米原始范围内合成。请先调整拨杆或选择其他距离。"
        case "bad focus curve":
            guidance = "请设置大于 0 的景深强度，使用普通缓动，移焦至少持续一帧。"
        case "bad path guide":
            guidance = "请单独画一条静态路径，例如在新图层画一笔，使用名称 stroke_1。"
        case "bad path range", "bad path target", "bad path root":
            guidance = "请使用与路径同级的未绑骨图层，或顶层根骨。沿切线转向只适用于图层，时长不超过 30 秒。"
        case "no usable follow pair", "nothing to follow":
            guidance = "请先给源骨骼添加旋转动作，确认时间段内有变化；受控骨骼不能已有 IK、智能骨骼或旋转修饰。"
        case "bad follow range":
            guidance = "请用 1–120 个整帧的提前或延迟，持续时间不超过 30 秒。"
        case "bad retime range", "bad retime length":
            guidance = "请按先后顺序指定片内起止秒数和有效变速倍数。"
        case "bad mask cycle", "no drawable mask":
            guidance = "请用另一个可绘制的非粒子图层作为蒙版，避免循环引用。"
        case "bad duplicate smart bone output", "no available driven bone", "bad translation output", "bad scale output", "bad opacity output":
            guidance = "请检查输出范围，并使用尚未设置关键帧或其他驱动的目标通道。"
        case "bad freeze time", "nothing to freeze":
            guidance = "请在片段内选取未被约束或修饰器占用的轨道。"
        case "no unique bone", "no unique layer", "no unique driver", "no unique driven layer":
            guidance = "请核对名称。多个同名目标可用 head#2 这样的编号指定第二个。"
        case let status? where status.hasPrefix("no bone (") || status.hasPrefix("no layer ("):
            // Name only what the user can act on; the preset is in the list above.
            guidance = "需要的骨骼或图层当前工程里没有。请先给角色绑骨，或删去这几个动作后重发；同一计划里的其他动作不会单独应用。"
        default:
            guidance = "请检查目标名称或调整指令。"
        }
        return "未能完成「" + names.joined(separator: "、") + "」，原动画没有改动。" + guidance
    }
}
