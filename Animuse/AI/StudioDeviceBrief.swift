import Foundation

/// Keep the on-device session proportional to the request. Cloud planners
/// receive the complete protocol. Here we select whole native contracts from
/// that same protocol, never snippets or a model's rewritten description.
/// Limits are UTF-8 budgets, not promises about any particular tokenizer.
struct StudioDeviceBrief {
    static let instructionLimit = 6200
    static let requestLimit = 2400
    let instructions: String
    let request: String

    /// The generable schema also serves legacy motion. Default its mandatory
    /// intensity only when the native tool does not own that argument.
    static func editorIntensity(_ preset:String, generated:Double) -> Double {
        StudioRegistry.byID[preset]?.requiredNumbers.contains(.intensity) == true ? generated : 1
    }

    /// Preserve authored curve values through the typed Apple adapter.
    /// An incomplete curve must not silently become the default easing.
    static func mapGeneratedCurve(_ a: inout ActionSpec, ease: String,
                                  cp1x: Double?, cp1y: Double?, cp2x: Double?, cp2y: Double?) -> Bool {
        let supported = ["aperture_key","curver_key","curver_dial","curver_axis","live_follow","follow_key","cage_key",
                         "smart_shape","smart_capture","smart_channel","smart_driver"]
        let sourceCurve = a.preset == "source_key" && a.shape == "ease"
        let selectable = !StudioSuite.edits.contains(a.preset) || sourceCurve || supported.contains(a.preset)
        let curves = [cp1x,cp1y,cp2x,cp2y]
        if ease != "bezier" {
            guard curves.allSatisfy({ $0 == nil }) else { return false }
            a.ease = selectable ? ease : "easeInOut"
            return true
        }

        // Only tools which can actually use the handles may accept them.
        guard sourceCurve || a.preset == "raw" || a.preset == "camera_move",
              let x1 = cp1x, let y1 = cp1y, let x2 = cp2x, let y2 = cp2y,
              (0...1).contains(x1), (0...1).contains(x2), (-16...16).contains(y1), (-16...16).contains(y2)
        else { return false }
        a.ease = ease
        a.cp1x = x1; a.cp1y = y1; a.cp2x = x2; a.cp2y = y2
        return true
    }

    private static let families: [(String,String)] = [
        ("同源登记 media_reuse_leaf","media_reuse_leaf"),
        ("分稿组合 psd_source_comp","psd_source_comp"),
        ("细分弯曲 bend_subdivide","bend_subdivide"),
        ("沿线笔压 压感变色 弧长补点 彩色笔锋 沿线变色 多色笔锋 压感渐变 布点@ ink_profile","ink_profile"),
        ("图像印章 图片印章 原色印章 纹理印章 图片笔刷 贴图笔刷 stamp_image","stamp_image"),
        ("多区上色 bucket_batch","bucket_batch"),
        ("融合包络 liquid_envelope","liquid_envelope"),
        ("专用层错帧 lane_stagger","lane_stagger"),
        ("表演混合 performance_mix","performance_mix"),
        ("轮廓建骨 alpha_rig","alpha_rig"),
        ("叠加针场 pin_field","pin_field"),
        ("双源牵引 ik_mix_bake","ik_mix_bake"),
        ("换父序列 parent_sequence","parent_sequence"),
        ("网格多钉 cage_patch","cage_patch"),
        ("骨骼效果驱动 bone_effect_bake","bone_effect_bake"),
        ("分发蒙版 mask_distribute","mask_distribute"),
        ("分段变速 layer_time_map","layer_time_map"),
        ("单镜构图 缓慢推近 缓慢拉远 改成定镜 shot_reframe","shot_reframe"),
        ("立体运镜 camera_path3d","camera_path3d"),
        ("区间审片 review_range","review_range"),
        ("色板 swatch","swatch_new swatch_select swatch_collect swatch_apply swatch_replace swatch_delete"),
        ("横向弯曲 纵向弯曲 点群弯曲 节点扰动","point_bend point_noise"),
        ("点色填充 清除点色", "point_color_fill point_color_clear"),
        ("同步布景灯光", "set_continuity"),
        ("关联布景灯光 还原布景灯光 解除布景灯光", "link_continuity restore_continuity detach_continuity"),
        ("照明键", "light_key"),
        ("预览区间 预览循环 预览全片 播放范围", "timeline_range timeline_full timeline_loop"),
        ("自动冻结 姿势打键 区间定姿", "auto_freeze pose_key pose_hold"),
        ("时间块 图层序列器 移动整组 移动单层 移动音画 移动联动组 显隐键","sequence_layer"),
        ("键列 多轨打键 关键帧列", "column_move column_add column_delete column_copy"),
        ("加入主音轨 主音轨 现有音轨", "sound_source"),
        ("配乐片段 柔音琴 雨幕 海潮 环境声 避让", "score_cue"),
        ("信号映射 音量驱动 手柄映射 控制杆 右杆 左杆 扳机", "signal_bind"),
        ("台词草稿 旁白草稿 配音草稿", "voice_cue"),
        ("混音总线 送至总线 片段路由 直出 总线推子 mixbus", "mix_bus mix_route mix_fader"),
        ("保调伸缩 恢复原速 mixstretch","mix_stretch"),
        ("增益键 音量键 声像键 混音自动化 mixautomation", "mix_key mix_move mix_remove mix_clear"),
        ("口型校正 音素 对嘴 嘴型 lip_patch lipsync", "lip_patch"),
        ("落地步态 交接 双支撑 脚滑 groundedgait", "gait_bake"),
        ("设定帧率 采样率 fps 帧率 分数帧率", "frame_rate"),
        ("图层效果键 图层发光 图层阴影 图层模糊 图层描边 layerfx", "layer_fx"),
        ("调整轮廓 轮廓线 改描边", "shape_outline"),
        ("调整填色 纯色填充 shape_fill", "shape_fill"),
        ("轮廓补间 轮廓匹配 形状补间 vector_morph", "vector_morph"),
        ("焊接笔画 笔画焊接 vector_weld", "vector_weld"),
        ("联动锚点 解除锚点联动 锚点显隐 隐藏锚点 显示锚点 共享锚点", "vector_junction vector_release vector_visibility"),
        ("手绘路径 精调节点 细分线段 删除锚点 节点曲率 连续磁笔", "vector_draw vector_move vector_split vector_delete vector_curve vector_magnet"),
        ("选点磁笔", "vector_magnet"),
        ("母片换画面 母片只换画面 master_picture","master_picture"),
        ("母片换声音 母片只换声音 master_sound_take","master_sound_take"),
        ("母片滚动切点 母片切点 master_roll","master_roll"),
        ("母片提取留黑 母片留黑 master_lift","master_lift"),
        ("母片插入声画 母片插入 master_insert_span","master_insert_span"),
        ("母片移段 移动母片帧 master_relocate","master_relocate"),
        ("母片覆盖声画 母片覆盖 master_overwrite","master_overwrite"),
        ("母片波纹删除 母片波纹 master_extract","master_extract"),
        ("母片滑动素材 母片滑动 master_slip","master_slip"),
        ("母片滑移镜头 母片滑移 master_slide","master_slide"),
        ("母片 母时间轴 插镜 移镜 裁镜 拆镜 跨镜 场次 jcut lcut master", "master_insert master_move master_trim master_audio master_scene master_move_scene master_remove master_split master_duplicate"),
        ("朝向 转向 嵌套骨架 转面 侧着走 侧身走 walking facing", "rig_facing rig_motion rig_path rig_facing_clear"),
        ("几何 矩形 椭圆 多边形 星形 螺旋 箭头 geometry", "draw_geometry"),
        ("画布尺寸 画幅 画布底色 画布渐变 canvas", "canvas_size canvas_fill canvas_gradient"),
        ("骨骼改名 添加骨骼 根骨 子骨 末骨", "bone_add bone_rename bone_delete"),
        ("图层改名 调整层序 图层眼睛 复制画稿 水平翻稿 复制分支 水平镜像分支 置顶 置底", "layer_rename layer_order layer_eye layer_copy layer_flip"),
        ("隔离合成 组混合 混合组 穿透 隔离组 整组透明度 groupblend", "group_create group_composite group_passthrough mask_stack mask_clear"),
        ("光阑 散焦 散景 叶片 光斑 散焦形状 bokeh iris", "depth_iris depth_gaussian depth_lens"),
        ("制作标注 标签 色标 制作信息 layerlabel", "layer_metadata layer_metadata_clear"),
        ("引用组 引用摆放 本地化 linkplacement", "link_place link_local"),
        ("分段恢复 分段渲染 恢复间隔 延长片长 长片 checkpoint", "render_checkpoint render_checkpoint_clear extend_reel"),
        ("吸附图层 网格吸附 角度吸附", "layer_snap"),
        ("吸附节点 节点吸附 笔柄吸附 point_snap", "point_snap"),
        ("沿径 路径跟随 沿路径 贴路径 弯曲路径 livefollow followpath", "live_follow follow_edit follow_key follow_key_remove follow_clear"),
        ("蒙版堆栈 蒙版权重 蒙版顺序 蒙版胶片 多重蒙版 遮罩 反相蒙版 maskstack", "mask_stack mask_clear"),
        ("变形网格 网格面 网格边 网格钉 网格绑定 warpcage", "cage_key cage_split cage_flip cage_rebind cage_key_remove cage_clear"),
        ("曲线组 多轨曲线 批量曲线 曲线手柄 留格 同刻度 curvegroup", "curve_group curve_transform curve_handles curve_view curve_ease curve_value curve_hold_frames curve_remove"),
        ("动作循环 往返循环 循环动作 actioncycle", "action_cycle action_cycle_clear"),
        ("洋葱皮 描图色 透写色 onion", "trace_tint trace_reset"),
        ("姿态镜像 镜像姿态 对称动作 镜像骨骼 posereflect", "pose_reflect"),
        ("布面烘焙 布面撕裂 布料模拟 clothbake", "cloth_bake"),
        ("刚体碰撞 刚体反弹 刚体物理 碰撞烘焙 rigidbody", "rigid_bake"),
        ("骨骼弹性 跨骨跟随 弹性跟随 错帧烘焙 springbake", "spring_bake"),
        ("裁尾 焊接 切段 trim", "vector_trim"),
        ("微缝原线填色 闭环原线填色 联动填色 固定填色 原线填色 跨层描摹 可见层填色 画面描摹 形状换色 同色替换", "vector_bucket"),
        ("波纹 插入帧 删除帧 时间线整体 ripple", "timeline_ripple"),
        ("跟拍 自动构图 主体构图 subjectcamera", "subject_camera subject_remove"),
        ("有限光圈景深 物理景深 传统景深 光圈 成像面 镜头焦距 fnumber", "depth_lens depth_legacy plane_depth rack_focus"),
        ("录制智能拨杆 智能拨杆 动作拨杆 smartrecord","smart_record smart_driver smart_channel"),
        ("智能骨形变 智能骨修形 修形 转盘形变 smartshape", "smart_shape smart_capture smart_shape_remove smart_driver"),
        ("智能骨通道 智能骨驱动 智能骨转盘 转盘通道 smartchannel", "smart_channel smart_channel_remove smart_driver"),
        ("共享样式 样式库 sharedstyle", "style_new style_capture style_link style_update style_detach style_rename style_delete"),
        ("渐变 色标 共享样式 渐变关键帧 paintstyle gradient", "paint_style paint_key paint_edge paint_link paint_detach paint_key_remove paint_clear"),
        ("三维顶点 网格顶点 顶点键 角点动画 meshvertex", "mesh_vertex mesh_vertex_remove"),
        ("面片 贴图 四角 网格贴图 meshmap texture uvturn uscale vscale uvx uvy", "mesh_map mesh_unmap mesh_scene mesh_create mesh_vertex"),
        ("三维场景 三维对象 模型场景 模型相机 meshscene", "mesh_scene mesh_add mesh_tint mesh_remove mesh_create mesh_adjust"),
        ("针骨 变形针 pin","local_pin local_pin_move local_pin_radius"),
        ("笔迹骨链 画骨链 drawchain","local_chain"),
        ("实时跟随 错帧 跟随骨 fkfollow","fk_follow fk_clear follow_through"),
        ("保姿 偏移绑定 刚性绑定 bindoffset","rig_bind_offset rig_unbind_offset"),
        ("透视转身 转身 转面 转角 换视角 turnrig","rig_turn rig_set rig_cut rig_duplicate"),
        ("骨架组 切点 骨架切换 rigset","rig_set rig_group_edit rig_cut rig_cut_move rig_initial rig_cut_delete rig_duplicate rig_dissolve"),
        ("控制骨 骨骼显隐 隐藏骨 显示骨 hidebone showbone","rig_controls"),
        ("审片 审核意见 reviewnote","review_note"),
        ("骨骼层 骨架层 bonelayer","lane_bone lane_range lane_mute lane_detach"),
        ("音频层 声音层 旁白层 audiolayer","lane_audio lane_range lane_mute audio_clip lane_detach"),
        ("注释层 注记层 注释 注记 便签 notelayer","lane_note lane_range lane_text lane_mute lane_detach"),
        ("视频层 视频轨 视频播放 视频速度 videolayer","lane_video lane_playback lane_range lane_mute lane_detach"),
        ("三维层 模型层 模型轨 meshlayer","lane_mesh lane_playback lane_range lane_mute mesh_create lane_detach"),
        ("专用层 专用图层 播放速度 倍速 循环播放 lane","lane_playback lane_range lane_mute lane_bone lane_note lane_audio lane_mesh lane_video lane_text lane_detach"),
        ("曲线原轴","curver_axis curver_key"),
        ("曲线变形 曲线拨杆 共享曲线 曲线共享 整组曲线 弯曲器 curver","curver_key curver_dial curver_link curver_axis curver_remove"),
        ("关节缝 关节补片 jointpatch","patch_create patch_adjust patch_remove"),
        ("快门 运动模糊 颗粒 shutter motionblur","shutter_set"),
        ("立体 双目 双眼 stereo","stereo_set stereo_clear"),
        ("媒体关联 解除关联 detachmedia","media_detach"),
        ("画笔 压感线 压感透明 橡皮 印章 粉彩 brush eraser","vector_brush"),
        ("笔触 线段 描边 线宽 笔刷噪声 ink","ink_stop ink_key ink_brush ink_edge ink_delete ink_clear"),
        ("填色 油漆桶 颜色填充 bucket","vector_bucket"),
        ("形状排序 形状顺序 shapestack","shape_stack"),
        ("父骨 父级 parentbone","bone_parent"),
        ("实时牵引","ik_retarget ik_key ik_remove"),
        ("ik 反向动力学 锁定关节","ik_chain ik_key ik_retarget ik_lock ik_remove iktarget"),
        ("多层 框选图层 框选多层 同时移动 图层显隐 layergroup","layer_transform_group layer_visible_group"),
        ("三维投影 拉伸体 旋转体 立方体 mesh","mesh_create mesh_adjust"),
        ("面捕 排练 演员 rehearsal","cast_demo face_demo"),
        ("点群 节点 透视点 顶点 point","point_key point_group point_perspective point_restore"),
        ("三维镜头 三维相机 3d相机 环绕 推轨 视场 camera3d","camera3d"),
        ("镜头 摄影机 相机 camera","camera_move camera3d rack_focus"),
        ("图层纵深 景深 移焦 焦距 对焦 多平面 按真实距离排序 按深度排序 按图层顺序排序 跟随工程排序 focus","multiplane plane_depth rack_focus"),
        ("曲线粒子 粒子节拍 沿线粒子 粒子错帧 particle emitter","curve_particles curve_particles_edit"),
        ("子画稿补间 切换组补间 同拓扑口型 子层插值","switch_interpolate"),
        ("辅助线 路径 轨迹 guide path","guide_line follow_path"),
        ("曝光表 摄影表 二拍 拍二 画格 逐帧 sheet cel","cel_layer x_sheet copy_sheet expose_drawing cel_stamp cel_move"),
        ("液态 液体 布尔 裁剪保留笔触 保留笔触裁剪 clip_ink liquid","liquid_shape liquid_move liquid_polygon"),
        ("通道静音 静音通道 换画通道 画格通道 切换通道 换图通道 换画关键帧 画格关键帧 切换关键帧 关键帧颜色 标记关键帧 keylabel mutechannel switchindex","key_label channel_mute"),
        ("跟踪 追踪 稳像 多点贴附 tracking","track_motion"),
        ("组合 图层组 layercomp","comp_save comp_apply comp_restore"),
        ("逐点绑定 逐点释放 逐点柔性 柔性骨组 pointbind flexiset","point_bind flexi_set"),
        ("动作源键 动作源轨 动作引用 重定向动作 sourcekey sourcetrack instanceaction retargetaction","source_key source_track instance_action retarget_action"),
        ("动作源 引用动作 动作引用 linkaction","link_action refresh_action"),
        ("保存动作 录制动作 复制动作 应用动作 saveaction applyaction","save_action apply_action"),
        ("混音 音频片段 声像 淡入 淡出 audioclip","audio_clip"),
        ("智能骨 驱动 smartbone","smartbone smart_shape smart_channel smart_capture smart_driver"),
        ("冻结 往复 修饰器 修饰 变速 减速 retime","freeze_keys modifier retime"),
        ("混合模式 蒙版 遮罩 blend mask","blend mask"),
        ("尾随 延迟 拖尾 followthrough","follow_through fk_follow")
    ]

    private static let rules: [String:String] = {
        let lines = (StudioWork.instructions + "\n" + StudioActions.instructions).split(separator:"\n").map(String.init)
        let names = Set(StudioActions.setupPresets + ["smartbone","camera_move","freeze_keys","follow_through","iktarget","retime","blend","modifier","mask"])
        var result = StudioToolScope.contracts
        for name in names where result[name] == nil {
            if let line = lines.first(where: { $0.contains(" " + name + ":") }) { result[name] = line }
        }
        return result
    }()

    private static func contracts(for text: String) -> [String] {
        var order = [String]()
        let words = text.split(whereSeparator: { !$0.isASCII || (!$0.isLetter && !$0.isNumber && $0 != "_") })
        order.append(contentsOf:words.map(String.init).filter { rules[$0] != nil })
        let compact = text.filter { !$0.isWhitespace }
        for name in rules.keys.sorted() {
            if let title = ChatPlanner.labels[name], compact.contains(title.lowercased().filter { !$0.isWhitespace }) { order.append(name) }
        }
        for (triggers, ids) in families {
            if triggers.split(separator:" ").contains(where:{ compact.contains($0) }) {
                order += ids.split(separator:" ").map(String.init)
            }
        }
        var seen = Set<String>()
        return order.compactMap { id in
            guard let rule = rules[id], seen.insert(rule).inserted else { return nil }
            return rule
        }
    }

    /// Include exact requested names first, even if buried in a crowded file.
    /// Encode complete labels; an over-budget string must not become a shorter
    /// and potentially different valid target.
    private static func data(_ names:[String], matching text:String, bytes:Int, width:Int) -> String {
        let pool = names.filter { !$0.isEmpty && $0.utf8.count <= width }
        var selected = [String](), used = 2
        let encoder = JSONEncoder()
        for matching in [true,false] {
            for name in pool where text.contains(name.lowercased()) == matching {
                guard selected.count < 24, used < bytes else { break }
                guard let encoded = try? encoder.encode(name), used + encoded.count + 1 <= bytes else { continue }
                selected.append(String(decoding:encoded,as:UTF8.self))
                used += encoded.count + 1
            }
        }
        return "[" + selected.joined(separator:",") + "]"
    }

    static func make(prompt:String,context c:PlannerContext,taskContext:String = "") -> StudioDeviceBrief? {
        guard !prompt.isEmpty, prompt.utf8.count <= 1800 else { return nil }
        let scope: StudioToolScope?
        switch StudioToolScope.parse(prompt) {
        case .invalid: return nil
        case .selected(let value): scope = value
        case .ordinary: scope = nil
        }
        let body = scope?.body ?? prompt
        let text = body.lowercased()
        let selected = contracts(for:text)
        let common = AnimuseTaskManual.device + """
        Exact targets only. Don't guess files, credentials, devices, indices or deletions. If unclear or unsupported, reply briefly in user's language; no actions.
        Up to 8 actions. No app/edit mixing. Edits: clearFirst=false. Unused: empty strings, 0 except duration/repeatCount/intensity/scaleX/scaleY=1, opacity=-1, ease=easeInOut. Timed start=relative seconds, else 0. Pixels: +x right,+y down.
        Clip \(c.duration)s, \(c.fps)fps. Partial data:
        Bones \(data(c.boneNames,matching:text,bytes:410,width:240))
        Layers \(data(c.layerNames,matching:text,bytes:410,width:240))
        State \(data(c.studioHints + [c.scene],matching:text,bytes:1160,width:460))
        """
        var guide = common
        // Include whole local contracts only for their own family. These
        // routes are intercepted locally even with a cloud planner selected.
        if let scope {
            guide += "\n" + scope.instructions
            guard guide.utf8.count <= instructionLimit, body.utf8.count + 14 <= requestLimit else { return nil }
            return .init(instructions:guide,request:"User request: " + body)
        }
        let media = StudioMedia.mentions(text)
        let fileDesk = StudioFileDesk.mentions(text)
        let renderPlan = StudioRenderPlan.mentions(text)
        let desk = StudioDesk.mentions(text)
        if text.contains("psd") && !media { guide += "\n" + StudioSequence.psdInstructions }
        if media { guide += "\n" + StudioMedia.instructions }
        if fileDesk { guide += "\n" + StudioFileDesk.instructions }
        if renderPlan { guide += "\n" + StudioRenderPlan.instructions }
        if desk { guide += "\n" + StudioDesk.instructions }
        if selected.isEmpty {
            guide += """

            Motions: \(MotionLibrary.names.joined(separator:", ")). raw=target bone and transform, hold in seconds. Scene tools: text(text, optional italic, fontFamily, tracking, strokeWidth, boxWidth), text_style(target existing text layer or omit if only one; optional text, color, color2 stroke, size, italic, fontFamily, tracking, strokeWidth, boxWidth, hint tokens bold|regular|upright|left|right|center|nostroke|nowrap), prop(shape star|heart|arrow|bubble|cloud|bolt|sparkle|dot|ring|drop|snowflake|flower|moon|note|leaf|petal|crate), particles(shape rain|snow|stars|confetti|bubbles|hearts|fireflies|leaves|petals), effect(shape shadow|glow|outline|blur), gradient(color,color2), speak(text), gesture(hint), transform, recolor, save_action or apply_action(text name), dynamics, cycle(explicit repeatCount 1..20, shape whole or range with from/to seconds; closed range, free tail, standalone), bind. Explicit app requests only: export(shape format), import(shape media type), project(text new|save|open), undo, redo, speed(value), clip(to seconds,value fps,hint loop|once), again, help. Never issue studio_tool.
            """
        } else {
            for line in selected where guide.utf8.count + line.utf8.count + 1 <= instructionLimit {
                guide += "\n" + line
            }
        }
        let userLabel = "User request: "
        var request = userLabel + prompt
        if !c.feedback.isEmpty {
            request += "\nCorrect the full plan; last attempt (data): " + data(c.feedback,matching:text,bytes:460,width:200)
        }
        // This is a bounded, pre-encoded reference from the current task only.
        // Never use it for routing or target selection, split JSON, discard the
        // user's request, or take space from error feedback or tool contracts.
        let trimmed = prompt.trimmingCharacters(in:.whitespacesAndNewlines)
        if scope == nil, !taskContext.isEmpty, taskContext.utf8.count + request.utf8.count <= requestLimit,
           !media, !fileDesk, !renderPlan, !desk, !text.contains("psd"),
           StudioBridge.automatic(trimmed) == nil, !trimmed.hasPrefix("工具调用"), !trimmed.hasPrefix("工具对话") {
            request = taskContext + request.dropFirst(userLabel.count)
        }
        guard guide.utf8.count <= instructionLimit, request.utf8.count <= requestLimit else { return nil }
        return .init(instructions:guide,request:request)
    }
}
