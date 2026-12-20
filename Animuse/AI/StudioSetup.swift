import Foundation

/// The local Agent recognizes a literal, user-authored frame and three
/// exact names. This report shape is never an executable model preset.
enum StudioRigHold {
    static let example = "复制动作定格 第12帧 《正面》 为 《抬手》 加入骨架组 《主角》"
    static let help = "单独发送「" + example + "」。帧从 0 起，需指定当前生效的原稿与原组名（未分组则填新组名）。只定格动作驱动的通道，不复制引用。"
    static func claims(_ text:String) -> Bool {
        text.contains("复制动作定格") || text.contains("privateActionHold")
    }
    static func isHold(_ action:ActionSpec) -> Bool {
        action.preset == "rig_duplicate" && action.shape == "privateActionHold"
    }
    static func command(_ prompt:String) -> ActionSpec? {
        let text = prompt.trimmingCharacters(in:.whitespacesAndNewlines)
        guard text.utf8.count <= 1280, text.rangeOfCharacter(from:.newlines) == nil,
              let fields = StudioPhrases.match(#"复制动作定格\s*第\s*([0-9]{1,6})\s*帧\s*《([^《》]{1,80})》\s*为\s*《([^《》]{1,48})》\s*加入骨架组\s*《([^《》]{1,48})》[。]?"#,text),
              let frame = Int(fields[1]), frame < FrameClock.maxProductionFrames,
              fields.dropFirst(2).allSatisfy({ name in
                  StudioSuite.validName(name) && name.utf8.count <= 384 &&
                  !name.unicodeScalars.contains(where:{ $0.properties.isBidiControl })
              }) else { return nil }
        var a = ActionSpec()
        a.preset = "rig_duplicate"; a.shape = "privateActionHold"; a.from = Double(frame)
        a.target = fields[2]; a.switchTo = fields[3]; a.text = fields[4]
        return a
    }

    static func prepare(_ prompt:String,project:Project) throws -> PreparedPlan {
        guard let a = command(prompt), let frame = Int(exactly:a.from),
              let count = project.frameClock.count(seconds:project.duration), frame < count
        else { throw RigSetError.invalidCut }
        let roots = project.bones.filter { $0.name.caseInsensitiveCompare(a.target) == .orderedSame }
        guard roots.count == 1, let root = roots.first, root.name == a.target else { throw RigSetError.missingBone }
        let t = project.frameClock.seconds(frame)
        var next = project
        let copy = try next.duplicateHeldRigAngle(rootID:root.id,name:a.switchTo,groupName:a.text,at:t)
        guard copy.time == t, next.bone(copy.root)?.name == a.switchTo,
              next.rigSetList.contains(where:{ $0.name == a.text && $0.rootIDs.contains(root.id) && $0.activeRoot(at:t) == copy.root }),
              StudioWork.validCelTracks(next) else { throw RigSetError.holdMismatch }
        var plan = PlanSpec()
        plan.title = "复制动作定格"; plan.actions = [a]
        let detail = "第\(frame)帧（从 0 起）· 骨架组《\(a.text)》\n《\(a.target)》→《\(a.switchTo)》" +
            "\n定格 \(copy.boneKeys) 条骨骼通道、\(copy.layerKeys) 条画稿通道，每条替换为一个可编辑键。" +
            "\n切到副本后，其他动画仍会播放。原稿和动作引用不变，副本不继承后续动作或循环。"
        let report = ApplyReport(items:[AppliedAction(action:a,status:detail,endTime:t)],end:t)
        return PreparedPlan(scene:plan,report:report,verifiedProject:next)
    }
}

extension StudioActions {
    /// In-document operations only. None of these names is an app effect.
    static let setupPresets = StudioWork.presets + ["rig_set", "rig_cut", "rig_duplicate", "plane_depth", "multiplane", "rack_focus", "follow_path"]
    static let timedPresets: Set<String> = Set(StudioWork.timed + ["camera_move", "follow_through", "rack_focus", "follow_path"])
    static let instantPresets: Set<String> = Set(StudioWork.instant + ["freeze_keys", "rig_set", "rig_cut", "rig_duplicate", "plane_depth", "multiplane"])

    // The editor handles exact user-bound batch/reference commands before
    // planner selection. Never grant a model reply library or queue authority.
    static func manualWorkflow(_ prompt: String) -> PlanSpec? {
        // A local live-rig edit, including explicitly selected tool syntax,
        // must reach its own grammar or validated scope, never the file workflow.
        guard !StudioWorkspace.reservesRigRouter(prompt) else { return nil }
        let s = prompt.lowercased().filter { !$0.isWhitespace }
        let output = ["导出", "输出", "渲染", "export", "render"].contains { s.contains($0) }
        let batch = output && ["批量", "批处理", "分通道", "渲染队列", "导出队列", "渲染通道", "逐层", "分层导出",
                               "所有工程", "所有项目", "多个工程", "多个项目", "batch", "queue", "renderpasses",
                               "allprojects", "multipleprojects"].contains { s.contains($0) }
        let refs = ["跨工程", "跨项目", "引用图层", "图层引用", "刷新引用", "更新引用", "关联工程",
                    "crossproject", "linkedlayer", "referencelayer", "refreshreference"].contains { s.contains($0) }
        guard refs || batch else { return nil }
        var plan = PlanSpec()
        plan.reply = refs ? "请单独发送「引用工程《布景》」「刷新第1个引用」或「刷新全部引用」，核对本机来源后确认。"
                          : "请单独发送「批量导出 片头、片尾 合片 有声」或「开始渲染队列」。逐层分通道需在导出面板选择。本轮没有导出。"
        return plan
    }

    static func isSetupRequest(_ prompt: String) -> Bool {
        let s = prompt.lowercased()
        let normalized = s.filter { !$0.isWhitespace }
        if StudioShotFraming.claims(normalized) || StudioMasterPicture.claims(normalized) || StudioMasterSoundTake.claims(normalized) || StudioMasterRoll.claims(normalized) || StudioMasterLift.claims(normalized) || StudioMasterInsertSpan.claims(normalized) || StudioMasterRelocate.claims(normalized) || StudioMasterOverwrite.claims(normalized) || StudioMasterExtract.claims(normalized) || StudioMasterSlip.claims(normalized) || StudioMasterSlide.claims(normalized) { return true }
        if StudioBoneSquashStretch.mentions(normalized) || StudioWeightTransfer.claims(prompt) { return true }
        if StudioBatchEdit.allCases.contains(where:{ normalized.contains($0.title.lowercased()) }) { return true }
        if StudioProduction.multiRequest(normalized) { return true }
        if ["色板","横向弯曲","纵向弯曲","点群弯曲","节点扰动"].contains(where:normalized.contains) { return true }
        if StudioPointRig.mentions(normalized) { return true }
        if StudioDesk.mentions(prompt) { return true }
        if StudioCraft.matchesVocabulary(normalized) || StudioDynamics.matchesVocabulary(normalized) || StudioWorkspace.matchesVocabulary(normalized) { return true }
        if ["实时跟随","保姿绑定","骨架切点","透视转身","控制骨","专用层","骨骼层","音频层","视频层","模型层","注释层","改写注释","审片标记","审片意见",
            "lanerange","rigturn","rigcontrols","stagenote","reviewnote"].contains(where: { normalized.contains($0) }) { return true }
        if ["针骨","笔迹骨链","矢量画笔","矢量橡皮","曲线变形","曲线拨杆","曲线原轴","共享曲线","曲线共享","整组曲线","关节补片","关节缝补","摄影快门","图层快门","胶片颗粒","立体相机","媒体关联",
            "vectorbrush","curver","jointpatch","filmexposure","stereocamera","motionblur"].contains(where: { normalized.contains($0) }) { return true }
        if ["形状排序","笔触","动态描边","描边进度","笔刷噪声","线段显隐","隐藏线段","显示线段","矢量填色","联动填色","固定填色","油漆桶","父骨",
            "ik关节","框选图层","框选多层","多层变换","多层显隐","多层显示","多层隐藏","三维投影","3d投影","多人排练","多人合成",
            "inkstop","meshstage","castdemo","vectorbucket"].contains(where: { normalized.contains($0) }) { return true }
        if ["三维镜头","3d镜头","三维相机","3d相机","camera3d","长链ik","多节ik","ik链","ikchain","点群","点组",
            "面捕校准","面捕测试","合成面捕","辅助线"].contains(where: { normalized.contains($0) }) { return true }
        return ["曝光表", "摄影表", "液态形状", "液体形状", "运动跟踪", "运动追踪", "跟踪贴附", "追踪贴附", "稳像", "检查曝光表", "检查跟踪源", "检查动作库", "检查矢量层", "标记关键帧", "标记骨骼", "标记图层", "标记相机", "通道静音", "静音骨骼", "静音图层", "静音相机", "检查工程", "检查图层", "工具清单",
                "x-sheet", "x sheet", "exposure sheet", "liquid shape", "motion tracking", "track motion",
                "骨架组", "复制骨架", "图层纵深", "多平面", "按真实距离排序", "按深度排序", "按图层顺序排序", "跟随工程排序", "景深", "透视强度", "移焦", "对焦", "沿路径", "沿着路径",
                "图层组合", "画格轨", "画格层", "节点关键帧", "矢量点", "记录形状", "引用动作", "更新动作源", "动作源键", "动作源轨", "动作引用", "重定向动作", "录制动作", "复制动作",
                "混音片段", "声音片段", "音频片段", "layer comp", "point key", "audio clip", "drawing track",
                "rig set", "duplicate rig", "multiplane", "rack focus", "follow path"].contains { s.contains($0) }
    }

    static func unsafeEffect(_ plan: PlanSpec) -> ActionSpec? {
        // A held angle's report is not an instruction. Never replay it as
        // an ordinary copy, including through "again" or a model tool call.
        if let held = plan.actions.first(where:StudioRigHold.isHold) { return held }
        if let move = plan.actions.first(where:StudioPlaneTravel.isMove),
           plan.clearFirst || plan.actions.count != 1 { return move }
        if let brush = plan.actions.first(where:StudioInk.isSelectedMagnet),
           plan.clearFirst || plan.actions.count != 1 { return brush }
        if let action = plan.actions.first(where: { StudioLocalEffect.ids.contains($0.preset) }) {
            return plan.actions.count == 1 && !plan.clearFirst && StudioLocalEffect.valid(action) ? nil : action
        }
        if let action = plan.actions.first(where: { $0.preset == StudioDesk.id }) {
            return plan.actions.count == 1 && !plan.clearFirst && StudioDesk.decode(action) != nil ? nil : action
        }
        if let one = plan.actions.first(where: { $0.preset == "studio_tool" || $0.preset == "inspect_stage" || StudioSequence.kind($0) != nil || StudioSequence.isEXRImport($0) }) {
            if plan.actions.count != 1 || plan.clearFirst { return one }
            return StudioTool.resolve(one) != nil || StudioDiscovery.valid(one) || StudioSequence.valid(one) ||
                StudioSequence.validEXRImport(one) || StudioWeb.soundChoice(one) != nil || StudioProRes.soundChoice(one) != nil ? nil : one
        }
        if let update = plan.actions.first(where:{ $0.preset == StudioLayerCompUpdate.id || $0.preset == StudioRigGroupEdit.id }),
           plan.actions.count != 1 || plan.clearFirst { return update }
        if let dedicated = plan.actions.first(where: { [StudioShotFraming.id,StudioMasterPicture.id,StudioMasterSoundTake.id,StudioMasterRoll.id,StudioMasterLift.id,StudioMasterInsertSpan.id,StudioMasterRelocate.id,StudioMasterOverwrite.id,StudioMasterExtract.id,StudioMasterSlip.id,StudioMasterSlide.id].contains($0.preset) || $0.preset == "cycle" || $0.preset == "frame_rate" || $0.preset == "timeline_ripple" || $0.preset == "media_detach" || $0.preset == "track_motion" || ($0.preset == "ik_chain" && $0.shape == "bake") }),
           plan.actions.count != 1 || plan.clearFirst { return dedicated }
        let editing = plan.actions.contains { setupPresets.contains($0.preset) }
        let exports = plan.actions.filter { $0.preset == "export" }
        if exports.count > 1 { return exports.last }
        let formats = ["mp4", "prores", "gif", "apng", "webp", "html", "png", "pngsequence", "psd"]
        return plan.actions.first { a in
            if editing && ActionApplier.appPresets.contains(a.preset) { return true }
            if a.preset == "export" {
                let format = a.shape.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                return !formats.contains(format) || !a.target.isEmpty || !a.text.isEmpty || !a.svg.isEmpty
            }
            return false
        }
    }

    /// Protect even app effects consumed by the chat controller before PreparedPlan
    /// (e.g. "new project"). Do not retry with an unrelated command on a boundary failure.
    static func checkedModelPlan(_ plan: PlanSpec, prompt: String) -> PlanSpec {
        if StudioRigHold.claims(prompt) || plan.actions.contains(where:StudioRigHold.isHold) {
            return StudioToolScope.reply(StudioRigHold.help)
        }
        if StudioWeightTransfer.claims(prompt) || plan.actions.contains(where:{ $0.preset == StudioWeightTransfer.id }) {
            guard let action = StudioWeightTransfer.command(prompt), !plan.clearFirst, plan.actions == [action] else {
                return StudioToolScope.reply(StudioWeightTransfer.help)
            }
            return plan
        }
        if StudioRigGroupEdit.claims(prompt) || plan.actions.contains(where:{ $0.preset == StudioRigGroupEdit.id }) {
            guard let a = StudioRigGroupEdit.command(prompt), !plan.clearFirst, plan.actions == [a]
            else { return StudioToolScope.reply(StudioRigGroupEdit.help) }
            return plan
        }
        if StudioPlaneTravel.claims(prompt) || plan.actions.contains(where:StudioPlaneTravel.isMove) {
            guard let action = StudioPlaneTravel.command(prompt), !plan.clearFirst, plan.actions == [action]
            else { return StudioToolScope.reply(StudioPlaneTravel.help) }
            return plan
        }
        // Check both directions: an omitted selection must never become a
        // whole-shape magnetic stroke, or a different edit/app effect.
        if prompt.trimmingCharacters(in:.whitespacesAndNewlines).hasPrefix("选点磁笔") ||
            plan.actions.contains(where:StudioInk.isSelectedMagnet) ||
            (prompt.contains("选点磁笔") && plan.actions.contains(where:{ $0.preset == StudioInk.magnet.rawValue })) {
            guard !plan.clearFirst, let exact = StudioInk.selectedCommand(prompt), plan.actions == [exact]
            else { return StudioToolScope.reply(StudioInk.selectedHelp) }
            return plan
        }
        if StudioProduction.claimsWindow(prompt) ||
            plan.actions.contains(where:{ $0.preset == "track_motion" && !$0.side.isEmpty }) {
            guard !plan.clearFirst, let exact = StudioProduction.windowCommand(prompt), plan.actions == [exact]
            else { return StudioToolScope.reply(StudioProduction.windowHelp) }
            return plan
        }
        if StudioPhrases.claimsFullTurn(prompt) || plan.actions.contains(where:StudioCraft.isTurnCommand) {
            guard let exact = StudioPhrases.exactFullTurn(prompt), !plan.clearFirst, plan.actions == exact.actions
            else { return StudioToolScope.reply("请逐项指定整圈通道及驱动骨，不得把开关替换成写档或省略驱动键。") }
        }
        if let exact = StudioPhrases.exactDisplayGate(prompt), plan.clearFirst || plan.actions != exact.actions {
            return StudioToolScope.reply("显隐开关须与指定图层、驱动骨、角度和状态一致，不能替换成透明度或省略恢复档位。")
        }
        if StudioLayerCompUpdate.claims(prompt) || plan.actions.contains(where:{ $0.preset == StudioLayerCompUpdate.id }) {
            guard let a = StudioLayerCompUpdate.command(prompt), !plan.clearFirst, plan.actions == [a]
            else { return StudioToolScope.reply(StudioLayerCompUpdate.help) }
            return plan
        }
        if StudioMasterLift.claims(prompt) || plan.actions.contains(where:{ $0.preset == StudioMasterLift.id }) {
            guard let exact = StudioMasterLift.command(prompt), !plan.clearFirst, plan.actions == [exact]
            else { return StudioToolScope.reply(StudioMasterLift.help) }
            return plan
        }
        if StudioMasterInsertSpan.claims(prompt) || plan.actions.contains(where:{ $0.preset == StudioMasterInsertSpan.id }) {
            guard let exact = StudioMasterInsertSpan.command(prompt), !plan.clearFirst, plan.actions == [exact]
            else { return StudioToolScope.reply(StudioMasterInsertSpan.help) }
            return plan
        }
        if StudioMasterRelocate.claims(prompt) || plan.actions.contains(where:{ $0.preset == StudioMasterRelocate.id }) {
            guard let exact = StudioMasterRelocate.command(prompt), !plan.clearFirst, plan.actions == [exact]
            else { return StudioToolScope.reply(StudioMasterRelocate.help) }
            return plan
        }
        if StudioMasterOverwrite.claims(prompt) || plan.actions.contains(where:{ $0.preset == StudioMasterOverwrite.id }) {
            guard let exact = StudioMasterOverwrite.command(prompt), !plan.clearFirst, plan.actions == [exact]
            else { return StudioToolScope.reply(StudioMasterOverwrite.help) }
            return plan
        }
        if StudioMasterExtract.claims(prompt) || plan.actions.contains(where:{ $0.preset == StudioMasterExtract.id }) {
            guard let exact = StudioMasterExtract.command(prompt), !plan.clearFirst, plan.actions == [exact]
            else { return StudioToolScope.reply(StudioMasterExtract.help) }
            return plan
        }
        if StudioMasterSlip.claims(prompt) || plan.actions.contains(where:{ $0.preset == StudioMasterSlip.id }) {
            guard let exact = StudioMasterSlip.command(prompt), !plan.clearFirst, plan.actions == [exact]
            else { return StudioToolScope.reply(StudioMasterSlip.help) }
            return plan
        }
        if StudioMasterSlide.claims(prompt) || plan.actions.contains(where:{ $0.preset == StudioMasterSlide.id }) {
            guard let exact = StudioMasterSlide.command(prompt), !plan.clearFirst, plan.actions == [exact]
            else { return StudioToolScope.reply(StudioMasterSlide.help) }
            return plan
        }
        if StudioMasterRoll.claims(prompt) || plan.actions.contains(where:{ $0.preset == StudioMasterRoll.id }) {
            guard let exact = StudioMasterRoll.command(prompt), !plan.clearFirst, plan.actions == [exact]
            else { return StudioToolScope.reply(StudioMasterRoll.help) }
            return plan
        }
        if StudioMasterSoundTake.claims(prompt) || plan.actions.contains(where:{ $0.preset == StudioMasterSoundTake.id }) {
            guard let exact = StudioMasterSoundTake.command(prompt), !plan.clearFirst, plan.actions == [exact]
            else { return StudioToolScope.reply(StudioMasterSoundTake.help) }
            return plan
        }
        if StudioMasterPicture.claims(prompt) || plan.actions.contains(where:{ $0.preset == StudioMasterPicture.id }) {
            guard let exact = StudioMasterPicture.command(prompt), !plan.clearFirst, plan.actions == [exact]
            else { return StudioToolScope.reply(StudioMasterPicture.help) }
            return plan
        }
        if prompt.hasPrefix("有限光圈景深") ||
            plan.actions.contains(where:{ $0.preset == "depth_lens" && $0.shape == "pupil" }) {
            guard let literal = StudioPhrases.exactPupilCapture(prompt),
                  !plan.clearFirst, plan.actions == literal.actions
            else {
                return StudioToolScope.reply("请先指定镜头，例如「有限光圈景深 焦距85mm 光圈2 感光面36mm 叶片5 角度20 宽高比1.3」。同一轮可接一条相机快门，最后可接一条图层快门。")
            }
            return plan
        }
        if StudioShotFraming.claims(prompt) || plan.actions.contains(where:{ $0.preset == StudioShotFraming.id }) {
            guard let exact = StudioShotFraming.command(prompt), !plan.clearFirst, plan.actions == [exact] else {
                return StudioToolScope.reply(StudioShotFraming.help)
            }
            return plan
        }
        if let cycle = plan.actions.first(where: { $0.preset == "cycle" }) {
            guard plan.actions.count == 1, !plan.clearFirst, TimelineCycle.accepts(cycle),
                  ScenePlanner.requestsCycle(prompt) else {
                return StudioToolScope.reply(TimelineCycle.Problem.arguments.localizedDescription + "工程没有改动。")
            }
            if let exact = ScenePlanner.cyclePlan(prompt), exact.actions != plan.actions {
                return StudioToolScope.reply("循环次数或区间与输入不同，工程没有改动。")
            }
        }
        if StudioWorkspace.rigEditCommands.contains(where:prompt.hasPrefix) ||
           plan.actions.contains(where:{ StudioWorkspace(rawValue:$0.preset)?.alwaysReviewsLiveRig == true }) {
            guard !plan.clearFirst, let exact = StudioWorkspace.literalRigPlan(prompt), plan.actions == exact.actions
            else {
                return StudioToolScope.reply(StudioWorkspace.rigEditHelp(prompt,attempted:plan))
            }
            return plan
        }
        if StudioDynamics.claimsRebound(prompt) || plan.actions.contains(where:StudioDynamics.isRebound) {
            guard StudioDynamics.claimsRebound(prompt), !plan.clearFirst,
                  let exact = StudioPhrases.plan(prompt), !exact.clearFirst, exact.actions.count == 1,
                  let action = exact.actions.first, StudioDynamics.isRebound(action), plan.actions == exact.actions else {
                return StudioToolScope.reply(StudioDynamics.reboundHelp)
            }
            return plan
        }
        // A syntactically valid plain ease is not a safe replacement: it
        // would erase the original handles the stagger request must retain.
        if prompt.contains("曲线组缓动") && prompt.contains("阶梯错动") {
            guard !plan.clearFirst, let exact = StudioPhrases.plan(prompt),
                  exact.actions.contains(where:{ $0.preset == "curve_ease" && $0.shape == "stagger" }),
                  exact.actions == plan.actions else {
                return StudioToolScope.reply("请按原曲线组、出发键和级数操作。例如「曲线组缓动 水青 1到1秒 阶梯错动 4级」，恢复时写「取消阶梯错动」。没有改动。")
            }
        }
        if StudioDynamics.claimsMaskRevision(prompt) || plan.actions.contains(where:StudioDynamics.isMaskRevision) {
            guard !plan.clearFirst, let exact = StudioPhrases.plan(prompt), exact.actions.count == 1,
                  exact.actions == plan.actions, let action = exact.actions.first,
                  StudioDynamics.isMaskRevision(action) else {
                return StudioToolScope.reply("请一次明确一个接收层和蒙版；修改顺序时再指定前／后的锚点。未修改工程。")
            }
            return plan
        }
        let explicitAlpha = (prompt.contains("蒙版堆栈") || prompt.contains("联动组蒙版")) &&
            [":组合成","：组合成",":composite","：composite"].contains(where:prompt.contains)
        let plannedAlpha = plan.actions.contains { a in
            (a.preset == "mask_stack" && a.text.contains(":composite")) ||
            (a.preset == "group_mask_members" && StudioEditorial.memberRules(a.switchTo)?.contains(where:{ $0.role.composited }) == true)
        }
        if explicitAlpha || plannedAlpha {
            guard plannedAlpha, !plan.clearFirst, let exact = StudioPhrases.plan(prompt), exact.actions == plan.actions else {
                return StudioToolScope.reply("请明确组合成蒙版的来源组、目标和操作；未修改工程。")
            }
        }
        if StudioBoneSquashStretch.mentions(prompt) || plan.actions.contains(where:{ $0.preset == StudioBoneSquashStretch.id }) {
            guard let exact = StudioPhrases.plan(prompt), !plan.clearFirst, exact.actions == plan.actions,
                  exact.actions.contains(where:{ $0.preset == StudioBoneSquashStretch.id }) else {
                return StudioToolScope.reply(StudioBoneSquashStretch.examples)
            }
        }
        if plan.actions.contains(where:{ $0.preset == "studio_tool" && $0.shape == StudioProRes.shape }) {
            guard !plan.clearFirst, StudioProRes.localPlan(prompt)?.actions == plan.actions else {
                return StudioToolScope.reply("请先明确请求「导出有声 ProRes」或「导出无声 ProRes」。没有导出。")
            }
        }
        // A missing gust is as significant as an invented one: otherwise
        // a model can silently turn a timed wind change into a constant bake.
        let gustRequested = prompt.contains("骨骼弹性") &&
            (prompt.range(of:"阵风",options:.backwards).map { prompt[..<$0.lowerBound].contains("重力") } ?? false)
        if gustRequested || plan.actions.contains(where:{ $0.preset == "spring_bake" && !$0.text.isEmpty }) {
            guard !plan.clearFirst, let exact = StudioPhrases.plan(prompt),
                  exact.actions.contains(where:{ $0.preset == "spring_bake" && !$0.text.isEmpty && StudioDynamics.spring.valid($0) }),
                  exact.actions == plan.actions else {
                return StudioToolScope.reply("骨骼弹性请明确阵风起帧、停帧和叠加风，例如「阵风 6:12:360 16:20:-180」。未修改工程。")
            }
        }
        if StudioDynamics.claimsKeyedObstacle(prompt) || plan.actions.contains(where:StudioDynamics.keyedObstacle) {
            guard !plan.clearFirst,let exact = StudioPhrases.plan(prompt),exact.actions == plan.actions,
                  exact.actions.count == 1,exact.actions.contains(where:StudioDynamics.keyedObstacle) else {
                return StudioToolScope.reply("请明确保留碰撞层的顺序和随键障碍标记，例如「动方:0:0:0」。未修改工程。")
            }
        }
        if (prompt.contains("刚体碰撞") && (prompt.contains("定长杆") || prompt.contains("限长绳"))) ||
            plan.actions.contains(where:{ $0.preset == "rigid_bake" && !$0.shape.isEmpty }) {
            guard !plan.clearFirst, let exact = StudioPhrases.plan(prompt),
                  exact.actions.contains(where:{ $0.preset == "rigid_bake" && !$0.shape.isEmpty }),
                  exact.actions == plan.actions else {
                return StudioToolScope.reply("刚体连接需保留物体顺序、参数和末尾的定长杆或限长绳。未修改工程。")
            }
        }
        let specifiedLiveChain = prompt.contains("实时牵引") || (prompt.uppercased().contains("IK") && prompt.contains("手柄") && prompt.contains("位置"))
        if specifiedLiveChain || plan.actions.contains(where:StudioProfessional.liveChainRequest) {
            if let exact = StudioPhrases.plan(prompt), exact.actions.contains(where:StudioProfessional.liveChainRequest) {
                guard !plan.clearFirst, exact.actions == plan.actions else {
                    return StudioToolScope.reply("目标手柄、权重、过渡或顺序与指定内容不同，未改动工程。")
                }
            } else if specifiedLiveChain {
                return StudioToolScope.reply("请指定独立手柄和权重，例如「第1秒IK链 指尖 实时牵引 白标:1,红标:3 过渡0.5秒 平滑」。")
            }
        }
        if StudioBatchEdit.allCases.contains(where:{ prompt.contains($0.title) }) || prompt.contains("摄影快门") || prompt.contains("图层快门") || prompt.contains("逐针") ||
            (prompt.contains("滚动") && prompt.contains("刚体碰撞")) {
            if let exact = StudioPhrases.plan(prompt), !exact.actions.isEmpty,
               plan.clearFirst || plan.actions != exact.actions {
                return StudioToolScope.reply("步骤、顺序或参数与输入不同，工程没有改动。")
            }
        }
        let pointColorRequest = prompt.contains("点色填充 《") || prompt.contains("清除点色 《")
        let plannedPointColor = plan.actions.contains { StudioDrawing(rawValue:$0.preset)?.isPointColor == true }
        if pointColorRequest || plannedPointColor {
            guard !plan.clearFirst, let exact = StudioPhrases.plan(prompt),
                  exact.actions.contains(where:{ StudioDrawing(rawValue:$0.preset)?.isPointColor == true }),
                  exact.actions == plan.actions else { return StudioToolScope.reply(StudioDrawing.pointColorHelp) }
        }
        // A provider must not turn an animated brush edit into a permanent
        // change of the shared seed/rate, omit a stroke mode, or erase keys.
        if ["色板","横向弯曲","纵向弯曲","节点扰动"].contains(where:prompt.contains),
           let exact = StudioPhrases.plan(prompt), exact.actions.contains(where:{StudioDrawing(rawValue:$0.preset) != nil}),
           plan.clearFirst || plan.actions != exact.actions {
            return StudioToolScope.reply("模型更改了指定的色板、节点、顺序或参数。工程没有改动。")
        }
        if StudioProduction.multiRequest(prompt) || plan.actions.contains(where:{ $0.preset == "track_motion" && !$0.text.isEmpty }) {
            guard !plan.clearFirst, plan.actions.count == 1, let tracking = plan.actions.first,
                  tracking == StudioProduction.multiCommand(prompt) else {
                return StudioToolScope.reply("请单独指定 3 到 \(MotionTracking.markerLimit) 个首帧点，例如「多点跟踪 序列 0.2,0.3+0.5,0.7+0.8,0.3 到 星」。未改动工程。")
            }
            return plan
        }
        // A complete pressure command must not silently become a plain
        // stroke, another width mode or an edit of a different drawing.
        if (prompt.contains("压感透明") && (prompt.contains("矢量画笔") || prompt.contains("沿线笔压"))) ||
            (prompt.contains("压感变色") && prompt.contains("沿线笔压")) ||
            plan.actions.contains(where:{ $0.pressureInkRequest?.drift != nil || $0.pressureInkRequest?.swatch != nil }) {
            guard !plan.clearFirst, let literal = StudioPhrases.plan(prompt),
                  literal.actions.contains(where:{ $0.pressureInkRequest != nil }),
                  literal.actions == plan.actions else {
                return StudioToolScope.reply("请核对画稿、压力与参数。例：沿线笔压 潮线 0 压感透明 60，或：沿线笔压 潮线 0 压感变色 45 -20 10。")
            }
        }
        let requestedInk = prompt.contains("笔刷噪声键") || prompt.contains("笔刷噪声节拍") ||
            ((prompt.contains("描边进度") || prompt.contains("动态描边")) &&
             (prompt.contains("错峰") || InkFlow.allCases.contains(where: { prompt.contains($0.label) })))
        let plannedInk = plan.actions.contains { a in
            (a.preset == "ink_key" && !a.shape.isEmpty) || (a.preset == "ink_brush" && ["key","clock"].contains(a.shape)) ||
                (a.preset == "ink_delete" && a.shape == "brush")
        }
        if requestedInk || plannedInk {
            guard plannedInk, !plan.clearFirst, let exact = StudioPhrases.plan(prompt), exact.actions == plan.actions else {
                var no = PlanSpec()
                no.reply = "请核对描边方向、错峰、笔刷强度与时间。例：第1秒描边进度 星 0 0到1 分笔交替 错峰 0.4；第1秒笔刷噪声键 星 0 抖动 3 粗细 0.4 色差 0.2。未修改工程。"
                return no
            }
        }
        if prompt.contains("多骨保姿绑定") || prompt.contains("删除针骨") {
            guard let exact = StudioPhrases.plan(prompt), !exact.actions.isEmpty, !plan.clearFirst,
                  plan.actions == exact.actions else {
                var no = PlanSpec()
                no.reply = "请核对针骨、图层、绑定时间和骨骼列表。未修改工程。"
                return no
            }
        }
        if prompt.contains("渐变硬边") || plan.actions.contains(where:{ $0.preset == "paint_edge" }) {
            guard !plan.clearFirst, let exact = StudioPhrases.plan(prompt),
                  exact.actions.contains(where:{ $0.preset == "paint_edge" }), plan.actions == exact.actions else {
                var no = PlanSpec()
                no.reply = "请核对渐变硬边的样式、形状号、色标号和位置。例如「移动渐变硬边 光谱 0 晨线 色标1 到0.4」。未修改工程。"
                return no
            }
        }
        if prompt.contains("单帧姿态镜像") {
            // Never let a provider drop the frame-only flag, reinterpret a
            // frame index as seconds, or substitute a different pair.
            guard !plan.clearFirst, let local = StudioPhrases.plan(prompt), local.actions == plan.actions,
                  local.actions.contains(where:{ $0.preset == "pose_reflect" && $0.hint == "singleFrame" }) else {
                var no = PlanSpec()
                no.reply = "单帧姿态镜像必须与指定的骨架、帧号、方向和配对完全一致。未修改工程。"
                return no
            }
        }
        // The camera must be keyed *before* its mesh samples are baked. A
        // provider may not reorder clauses, add a camera move, substitute a
        // different radius or drop the requested projection from its reply.
        let sampling = plan.actions.contains { $0.preset == "mesh_adjust" && ["projectcamera","projectdof"].contains($0.shape) }
        let marker = prompt.contains("工程镜头") || prompt.contains("工程相机") || prompt.lowercased().contains("projectcamera")
            || prompt.contains("网格景深") || prompt.lowercased().contains("projectdof")
        if sampling || (marker && (prompt.contains("三维投影") || prompt.lowercased().contains("3d投影"))) {
            guard sampling, !plan.clearFirst, let exact = StudioPhrases.plan(prompt), exact.actions == plan.actions else {
                var no = PlanSpec()
                no.reply = "工程机位取样与请求不一致。请先写镜头关键帧，再指定轨道和半径比，例如「三维投影 盒 工程镜头 0.24」。设为 0 恢复独立相机。摄影景深可用「三维投影 盒 网格景深 开启」。"
                return no
            }
        }
        if prompt.contains("框选图层") || prompt.contains("框选多层") ||
            plan.actions.contains(where:{ $0.preset == "layer_transform_group" && !$0.shape.isEmpty }) {
            // A model must never expand an explicit rectangle, pick another
            // pivot, silently drop an operation or substitute raw movement.
            guard let local = StudioPhrases.plan(prompt), !local.actions.isEmpty, !plan.clearFirst,
                  local.actions == plan.actions, local.actions.contains(where:{
                      $0.preset == "layer_transform_group" && LayerMarquee.Rule(rawValue:$0.shape) != nil
                  }) else {
                var no = PlanSpec()
                no.reply = "框选计划与输入不符。请指定矩形、主选和变换，例如：全含框选图层 80,40 到 280,150 主选 星 位移 24,0。"
                return no
            }
        }
        if prompt.contains("遮挡补间") {
            guard !plan.clearFirst, plan.actions.count == 1, let tracking = plan.actions.first,
                  tracking.preset == "track_motion", StudioProduction.matchesSeed(tracking,prompt:prompt) else {
                var no = PlanSpec()
                no.reply = "请单独发送带准确坐标和补间上限的跟踪指令，例如：跟踪贴附 序列 0.25,0.48 到 星星 遮挡补间最多3张。未修改工程。"
                return no
            }
            return plan
        }
        if let query = StudioDiscovery.localPlan(prompt) { return query }
        // Never substitute an unrelated edit or a file action for a local
        // request naming a persistent sharing group, even if the response
        // drops the curver_link operation entirely.
        if prompt.contains("曲线原轴") {
            guard let exact = StudioPhrases.plan(prompt), exact.actions.contains(where:{ $0.preset == "curver_axis" }),
                  !plan.clearFirst, plan.actions == exact.actions else {
                var no = PlanSpec()
                no.reply = "请核对曲线原轴的图层、编号、时间和轴点。示例：第1秒曲线原轴 金带 0 线性 轴点32,110,1 160,96,1.3 288,110,1。未修改工程。"
                return no
            }
        }
        if ["共享曲线","解除曲线共享","删除整组曲线"].contains(where:prompt.contains),
           let exact = StudioPhrases.plan(prompt), exact.actions.contains(where:{ $0.preset == "curver_link" }),
           plan.clearFirst || plan.actions != exact.actions {
            var rejected = PlanSpec()
            rejected.reply = "共享曲线的操作、图层或编号与明确指令不符，未修改工程。"
            return rejected
        }
        if let checked = StudioPictureQC.checked(plan,prompt:prompt) { return checked }
        if StudioFileDesk.mentions(prompt), let files = StudioFileDesk.checked(plan,prompt:prompt) { return files }
        if StudioMedia.mentions(prompt) { return StudioMedia.checked(plan,prompt:prompt) }
        if StudioRenderPlan.mentions(prompt), let render = StudioRenderPlan.checked(plan,prompt:prompt) { return render }
        if let local = StudioLocalEffect.checked(plan,prompt:prompt) { return local }
        if let desk = StudioDesk.checked(plan,prompt:prompt) { return desk }
        // A complete local command is authoritative. A model must not turn a
        // specified removal into an insertion, or substitute another slot.
        let vocabulary = prompt.lowercased().filter { !$0.isWhitespace }
        if !plan.actions.isEmpty, StudioCraft.matchesVocabulary(vocabulary) || StudioDynamics.matchesVocabulary(vocabulary) || StudioWorkspace.matchesVocabulary(vocabulary),
           let exact = StudioPhrases.plan(prompt), exact.actions.contains(where: {
               StudioContinuity(rawValue:$0.preset) != nil || StudioTimeline(rawValue:$0.preset) != nil || StudioSound(rawValue:$0.preset) != nil ||
               StudioLayerEffect(rawValue:$0.preset) != nil || StudioPerformance(rawValue:$0.preset) != nil || StudioInk(rawValue:$0.preset) != nil ||
               StudioCraft(rawValue:$0.preset) != nil || StudioDynamics(rawValue:$0.preset) != nil || StudioWorkspace(rawValue:$0.preset) != nil || StudioEditorial(rawValue:$0.preset) != nil
                   || ["vector_bucket","vector_trim"].contains($0.preset)
           }),
           plan.clearFirst || plan.actions != exact.actions {
            var no = PlanSpec()
            no.reply = "返回的目标、时间或参数与完整指令不一致，未执行。"
            return no
        }
        if StudioPointRig.mentions(vocabulary) || plan.actions.contains(where: { StudioPointRig(rawValue:$0.preset) != nil }) {
            guard let exact = StudioPhrases.plan(prompt), !exact.actions.isEmpty,
                  exact.actions.contains(where:{ StudioPointRig(rawValue:$0.preset) != nil }),
                  !plan.clearFirst, plan.actions == exact.actions else {
                var no = PlanSpec()
                no.reply = "逐点绑定须指定图层、形状和节点编号；柔性骨组须逐一指定骨骼名。未修改工程。"
                return no
            }
        }
        let editingActions = plan.actions.contains { StudioActionEdit(rawValue:$0.preset) != nil }
        let preciseAction = ["动作源键","动作源轨","动作引用","重定向动作","复制动作","录制动作"].contains { vocabulary.contains($0) }
        if preciseAction, let exact = StudioPhrases.plan(prompt), !exact.actions.isEmpty,
           plan.clearFirst || plan.actions != exact.actions {
            var no = PlanSpec(); no.reply = "动作源或引用的参数与指令不一致，未修改工程。"; return no
        }
        if editingActions && (plan.clearFirst || ["不要","取消","别动","do not","don't"].contains(where:{ prompt.lowercased().contains($0) })) {
            var no = PlanSpec(); no.reply = "未修改动作源或引用。"; return no
        }
        if plan.actions.contains(where: { $0.preset == "studio_tool" }) {
            var no = PlanSpec(); no.reply = "打开工具需你单独指定。未打开工具，也没有运行代码。"; return no
        }
        if let sequence = StudioSequence.plan(prompt) {
            guard sequence.actions.count == 1, let request = sequence.actions.first else { return sequence }
            if plan.actions.count == 1, !plan.clearFirst, let output = plan.actions.first,
               StudioSequence.matches(output, request) { return plan }
            var no = PlanSpec(); no.reply = "模型返回的序列格式、色彩或范围与请求不符，未执行。"; return no
        }
        if plan.actions.contains(where: { StudioSequence.kind($0) != nil || StudioSequence.isEXRImport($0) }) {
            var no = PlanSpec(); no.reply = "请明确指定导出 PNG 或 EXR 及色彩配置，或单独说「导入 EXR」。"; return no
        }
        if let inspection = plan.actions.first(where: { $0.preset == "inspect_stage" }) {
            if plan.actions.count == 1 && !plan.clearFirst && StudioDiscovery.valid(inspection) { return plan }
            var no = PlanSpec(); no.reply = "请将检查与编辑分开发送。"; return no
        }
        if let tracking = plan.actions.first(where: { $0.preset == "track_motion" }),
           !StudioProduction.matchesSeed(tracking, prompt: prompt) {
            var no = PlanSpec(); no.reply = "跟踪需要首帧归一化坐标。例如：运动跟踪 序列 0.25,0.48 到 星星。"; return no
        }
        let requestsExport = plan.actions.contains { $0.preset == "export" }
        let s = prompt.lowercased()
        let normalized = s.filter { !$0.isWhitespace }
        let denied = ["不要","别","不需要","do not","don't"].contains { s.contains($0) }
        if let reason = StudioSuite.refusal(plan, prompt:prompt, denied:denied) {
            var no = PlanSpec(); no.reply = reason; return no
        }
        if plan.actions.contains(where: { $0.preset == "face_demo" }),
           denied || !["面捕校准","面捕测试","合成面捕","facialcalibration","facedemo"].contains(where: { normalized.contains($0) }) {
            var no = PlanSpec(); no.reply = "真人面捕请单独发送「打开实时面捕」。合成测试请说「预演面捕测试动作」。"; return no
        }
        if plan.actions.contains(where: { ($0.preset == "camera3d" && $0.shape == "reset") || ($0.preset == "ik_chain" && $0.shape == "clear") }),
           denied || !["重置","解除","清除","移除","reset","clear","detach"].contains(where: { normalized.contains($0) }) {
            var no = PlanSpec(); no.reply = "请明确指定要解除的骨链或重置的三维镜头。"; return no
        }
        if plan.actions.contains(where: { $0.preset == "ik_chain" && $0.shape == "bake" }),
           denied || !["烘焙","bake"].contains(where: { normalized.contains($0) }) {
            var no = PlanSpec(); no.reply = "IK 烘焙将替换全片的关节旋转键。请明确指定「烘焙IK链 末骨名」。"; return no
        }
        if plan.actions.contains(where: { $0.preset == "ik_remove" || ($0.preset == "camera3d" && $0.shape == "remove") }),
           denied || !["删除","移除","去掉","清除","remove","delete"].contains(where: { normalized.contains($0) }) {
            var no = PlanSpec(); no.reply = "请明确指定要删除的关键帧、通道和时间。"; return no
        }
        let format = ChatPlanner.format(in: s)
        let exportWord = ["导出", "输出", "存成", "保存成", "保存为", "下载", "分享", "发到", "export", "render"].contains { s.contains($0) }
            || (format != nil && ["做成", "生成", "给我", "来一个"].contains { s.contains($0) })
        let negative = ["不导出", "不要导出", "别导出", "无需导出", "do not export", "don't export"].contains { s.contains($0) }
        // A model may mistake “新建骨架组” for “新建工程”, or “切到侧面” for a request
        // to duplicate identical artwork. Require a specific request for the copy.
        let misrouted = isSetupRequest(prompt) && plan.actions.contains { ActionApplier.appPresets.contains($0.preset) }
        if plan.actions.contains(where: { $0.preset == "refresh_action" }) {
            let explicit = ["更新动作源", "替换动作源", "重录动作源", "覆盖动作源", "update action source",
                            "refresh action source", "replace action source"].contains { s.contains($0) }
            let denied = ["不要更新", "不更新", "别更新", "不要替换", "别替换", "do not", "don't"].contains { s.contains($0) }
            if !explicit || denied {
                var question = PlanSpec()
                question.reply = "更新动作源会同步改变所有引用。若确定，请指定动作名和时间，例如「更新动作源 偏头，持续 1 秒」。"
                return question
            }
        }
        let copy = plan.actions.contains { $0.preset == "rig_duplicate" }
        if copy && !["复制", "副本", "克隆", "duplicate", "copy", "clone"].contains(where: { s.contains($0) }) {
            var question = PlanSpec()
            question.reply = "要切到已有角度，还是复制一套骨架和画稿再编辑？复制不会自动绘制新视角。"
            return question
        }
        guard misrouted || unsafeEffect(plan) != nil || (requestsExport && (!exportWord || negative)) else { return plan }
        var refused = PlanSpec()
        refused.reply = "请先单独完成当前工程的编辑，再从界面选择工程或导出格式。未执行任何操作。"
        return refused
    }

    /// Bounded, data-only hints. No document locations or linked file metadata.
    static func stageHints(_ p: Project) -> [String] {
        var result = [String]()
        if let m = p.camera.multiplane {
            result.append("multiplane enabled=\(m.enabled), aperture=\(m.aperture), perspective=\(m.perspective), focus keys=\(m.focus.keys.count), order=\(m.trueDistanceSort == true ? "distance" : "depth")")
        }
        for layer in p.layers.lazy.filter({ $0.isolatedGroup == true && $0.childPlaneOrder != nil }).prefix(8) {
            if let mode = layer.childPlaneOrder {
                result.append("group \(layer.name.prefix(80)) child order=\(mode.rawValue)")
            }
        }
        if !p.rigSetList.isEmpty {
            var totals = [String: Int](), order = [String: Int](), labels = [UUID: String]()
            for b in p.bones { totals[TargetResolver.normalize(b.name), default: 0] += 1 }
            for b in p.bones {
                let key = TargetResolver.normalize(b.name)
                order[key, default: 0] += 1
                let n = order[key] ?? 1
                labels[b.id] = String(b.name.prefix(80)) + ((totals[key] ?? 0) > 1 ? "#\(n)" : "")
            }
            for g in p.rigSetList.prefix(8) {
                let names = g.rootIDs.prefix(16).compactMap { labels[$0] }.joined(separator: ", ")
                result.append("rig_set \(g.name): \(names)")
            }
        }
        for l in p.layers where result.count < 24 {
            if let z = l.planeTravel, let a = z.keys.first, let b = z.keys.last {
                result.append("plane travel \(l.name.prefix(80)) (\(z.keys.count) keys): \(a.time)s=\(a.value)m -> \(b.time)s=\(b.value)m")
            } else if let d = l.planeDistance { result.append("plane \(l.name.prefix(80)): \(d)m") }
            else if l.kind == .vector, l.boundBoneIDs.isEmpty, l.art?.shapes.count == 1, l.tags.contains("stroke") {
                result.append("drawn guide candidate: \(l.name.prefix(80))")
            }
        }
        return result
    }

    static func rig(_ a: ActionSpec, at t: Double, in p: inout Project) -> String {
        let name = a.target.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, name.utf8.count <= 384, a.switchTo.utf8.count <= 4096 else { return "bad rig name" }
        do {
            if a.preset == "rig_duplicate" {
                let groupName = a.text.trimmingCharacters(in: .whitespacesAndNewlines)
                guard a.shape.isEmpty, let root = bone(name, in: p), !groupName.isEmpty, groupName.count <= 48,
                      !a.switchTo.isEmpty, a.switchTo.count <= 48 else { return "bad rig duplicate" }
                if let current = p.rigSetList.first(where: { $0.rootIDs.contains(root.id) }),
                   current.name.caseInsensitiveCompare(groupName) != .orderedSame { return "bad rig duplicate" }
                // The core enforces final skeleton and layer limits. Bound chat's key-renewal
                // work too; a full shot can contain many dense per-frame baked tracks.
                var budget = 200_000
                for b in p.bones {
                    for k in [b.anim.x, b.anim.y, b.anim.rotation, b.anim.scaleX, b.anim.scaleY] { budget -= k.keys.count }
                    guard budget >= 0 else { return "bad rig duplicate size" }
                }
                for l in p.layers {
                    let a = l.anim
                    for k in [a.x, a.y, a.rotation, a.scaleX, a.scaleY, a.opacity, a.switchIndex] { budget -= k.keys.count }
                    guard budget >= 0 else { return "bad rig duplicate size" }
                }
                try p.duplicateRigAngle(rootID: root.id, name: a.switchTo, groupName: groupName, at: t)
                return "rig duplicate"
            }
            if a.preset == "rig_set" {
                let refs = a.switchTo.components(separatedBy: CharacterSet(charactersIn: "，,、"))
                guard a.start == 0, (2...16).contains(refs.count) else { return "bad rig roots" }
                let ids = refs.compactMap { bone($0, in: p)?.id }
                guard ids.count == refs.count else { return "no unique bone" }
                try p.addRigSet(name: name, roots: ids)
                return "rig set \(ids.count) variants"
            }
            let groups = p.rigSetList.filter { $0.name.caseInsensitiveCompare(name) == .orderedSame }
            guard groups.count == 1, let group = groups.first,
                  let root = bone(a.switchTo, in: p), group.rootIDs.contains(root.id) else { return "bad rig cut" }
            try p.switchRig(id: group.id, rootID: root.id, at: t)
            return "rig cut"
        } catch RigSetError.activeAction {
            return "bad rig duplicate active action"
        } catch {
            if a.preset == "rig_duplicate" { return "bad rig duplicate" }
            return a.preset == "rig_set" ? "bad rig roots" : "bad rig cut"
        }
    }

    /// The exact project/group painter order operation. Do not conflate it
    /// with absolute plane depth, camera perspective or focal distance.
    static func isPlaneOrder(_ a:ActionSpec) -> Bool {
        a.preset == "multiplane" && (a.target.isEmpty
            ? ["distance","depth"].contains(a.shape)
            : ["authored","depth","distance","inherit"].contains(a.shape))
    }

    static func plane(_ a: ActionSpec, in p: inout Project) -> String {
        guard a.start == 0 else { return "bad static setting" }
        var draft = p
        var lens = p.camera.multiplane ?? MultiplaneCamera()
        if a.preset == "plane_depth" {
            if StudioPlaneTravel.isMove(a) { return StudioPlaneTravel.apply(a,in:&p) }
            guard let l = layer(a.target, in: p), let i = p.layerIndex(l.id) else { return "no unique layer" }
            guard l.planeTravel == nil else { return "bad plane travel: " + PlaneTravelEdit.Problem.existing.localizedDescription }
            if a.shape == "inherit", a.value == 0 {
                draft.layers[i].planeDistance = nil
            } else if a.shape.isEmpty, MultiplaneCamera.range.contains(a.value) {
                draft.layers[i].planeDistance = a.value
            } else { return "bad plane depth" }
            lens.enabled = true
        } else if !a.target.isEmpty {
            guard a.value == 0, let folder = layer(a.target,in:p),
                  ChildPlaneOrder.editable(folder,in:p), let index = p.layerIndex(folder.id),
                  a.shape == "inherit" || ChildPlaneOrder(rawValue:a.shape) != nil else { return "bad child order" }
            draft.layers[index].childPlaneOrder = ChildPlaneOrder(rawValue:a.shape)
            lens.enabled = true
        } else {
            lens.enabled = true
            switch a.shape {
            case "on" where a.value == 0: break
            case "off" where a.value == 0: lens.enabled = false
            case "distance" where a.value == 0: lens.trueDistanceSort = true
            case "depth" where a.value == 0: lens.trueDistanceSort = nil
            case "aperture" where MultiplaneCamera.apertureRange.contains(a.value): lens.aperture = a.value
            case "perspective" where (0...1).contains(a.value): lens.perspective = a.value
            default: return "bad lens"
            }
        }
        draft.camera.multiplane = lens
        do { try GroupCompositeEdit.validate(draft) }
        catch { return "bad lens: " + error.localizedDescription }
        p = draft
        return a.preset == "plane_depth" ? "plane depth" : "multiplane \(a.shape)"
    }

    static func rackFocus(_ a: ActionSpec, at t: Double, in p: inout Project) -> String {
        var lens = p.camera.multiplane ?? MultiplaneCamera()
        guard (1...120).contains(p.fps), a.duration >= 1 / p.frameRate,
              let ease = Easing(rawValue: a.ease), [.linear, .easeIn, .easeOut, .easeInOut].contains(ease),
              !lens.focus.isMuted, !lens.focus.isDiscrete, lens.focus.modifier == nil, lens.aperture > 0 || lens.photoDefocus?.valid == true
        else { return "bad focus curve" }
        let initialOffset = MultiplaneEdit.focusOffset(in:p,at:t)
        let start = a.from == 0 ? MultiplaneCamera.distance(lens.focusDistance(at:t) + initialOffset) : a.from
        let end: Double
        if a.target.isEmpty { end = a.value }
        else {
            guard a.value == 0, let l = layer(a.target, in: p) else { return "no unique layer" }
            end = p.planeDistance(for:l.id,at:t+a.duration)
        }
        guard MultiplaneCamera.range.contains(start), MultiplaneCamera.range.contains(end)
        else { return "bad plane depth" }
        let finalOffset = MultiplaneEdit.focusOffset(in:p,at:t+a.duration)
        let first = a.from == 0 ? lens.focusDistance(at:t) : MultiplaneEdit.focusBase(start,offset:initialOffset)
        guard let initial = first, let final = MultiplaneEdit.focusBase(end,offset:finalOffset) else {
            return "bad smart focus"
        }
        if a.from != 0, t > 0 {
            let before = max(0, t - 1 / p.frameRate)
            if !lens.focus.keys.contains(where: { $0.time >= before && $0.time < t }) {
                replace([Keyframe(time: before, value: lens.focusDistance(at: before), easing: .linear)], in: &lens.focus)
            }
        }
        let keys = [Keyframe(time: t, value: initial, easing: ease), Keyframe(time: t + a.duration, value: final)]
        replace(keys, in: &lens.focus)
        lens.enabled = true
        p.camera.multiplane = lens
        return "rack focus \(start)→\(end)m"
    }
}

/// Preserve the old static plane_depth contract. Dynamic Z is opt-in,
/// literal and standalone: neither filling in a missing frame nor replacing
/// an existing move is authorized.
enum StudioPlaneTravel {
    static let help = "先开启多平面，单独发送「图层纵深 云 第0至24帧 到6米」。再用「图层纵深 云 第12帧 加键到8米」「图层纵深 云 第12帧 改键到9米」「图层纵深 云 第12帧 删键」或「移除图层纵深 云」。帧从 0 开始，距离 2–100 米。"
    static func claims(_ prompt:String) -> Bool {
        let t = prompt.trimmingCharacters(in:.whitespacesAndNewlines)
        return t.hasPrefix("图层纵深") || t.hasPrefix("移除图层纵深")
    }

    static func isMove(_ a:ActionSpec) -> Bool {
        isStop(a) || (a.preset == "plane_depth" && (a.shape == "travel" || a.shape == "removeTravel"))
    }

    static func isStop(_ a:ActionSpec) -> Bool {
        a.preset == "plane_depth" && ["addStop","editStop","dropStop"].contains(a.shape)
    }

    /// Independently reconstruct a one-key delta, including the IDs of
    /// neighboring keys. Never let reconciliation change another layer.
    static func verifiesStop(_ action:ActionSpec,before:Project,after:Project) -> Bool {
        guard isStop(action), before.camera.multiplane?.enabled == true,
              let old = StudioActions.exactLayer(action.target,in:before),
              let i = before.layerIndex(old.id),
              var wanted = old.planeTravel, let actual = after.layer(old.id)?.planeTravel,
              let start = wanted.keys.first, let frame = Int(exactly:action.from),
              let n = before.frameClock.count(seconds:before.duration), (0..<n).contains(frame)
        else { return false }
        let t = before.frameClock.seconds(frame)
        guard t > start.time else { return false }
        let index = wanted.keys.firstIndex { $0.time == t }
        switch action.shape {
        case "addStop":
            guard index == nil,
                  let inserted = actual.keys.first(where:{ $0.time == t }),
                  !wanted.keys.contains(where:{ $0.id == inserted.id }) else { return false }
            let next = wanted.keys.firstIndex { $0.time > t } ?? wanted.keys.count
            let fresh = Keyframe(id:inserted.id,time:t,value:action.value,easing:.linear)
            wanted.keys.insert(fresh,at:next)
        case "editStop":
            guard let index else { return false }
            wanted.keys[index].value = action.value
        default:
            guard let index else { return false }
            wanted.keys.remove(at:index)
        }
        var expected = before
        expected.layers[i].planeTravel = wanted
        return before != after && after == expected
    }

    static func command(_ prompt:String) -> ActionSpec? {
        let t = prompt.trimmingCharacters(in:.whitespacesAndNewlines)
        let name = #"([\p{Han}A-Za-z0-9_.·#-]{1,80})"#
        var a = ActionSpec()
        a.preset = "plane_depth"
        if let m = StudioPhrases.match(#"移除图层纵深\s+"# + name,t) {
            a.target = m[1]; a.shape = "removeTravel"
            return a
        }
        let key = #"图层纵深\s+"# + name + #"\s+第\s*([0-9]{1,7})\s*帧\s*"#
        if let m = StudioPhrases.match(key + #"(加键|改键)到\s*([0-9]{1,3}(?:\.[0-9]{1,4})?)\s*米"#,t),
           let frame = Int(m[2]), let value = Double(m[4]), MultiplaneCamera.range.contains(value) {
            a.target = m[1]; a.from = Double(frame); a.value = value
            a.shape = m[3] == "加键" ? "addStop" : "editStop"
            return a
        }
        if let m = StudioPhrases.match(key + #"删键"#,t), let frame = Int(m[2]) {
            a.target = m[1]; a.from = Double(frame); a.shape = "dropStop"
            return a
        }
        guard let m = StudioPhrases.match(#"图层纵深\s+"# + name +
                #"\s+第\s*([0-9]{1,7})\s*(?:至|到)\s*([0-9]{1,7})\s*帧\s*到\s*([0-9]{1,3}(?:\.[0-9]{1,4})?)\s*米"#,t),
              let first = Int(m[2]), let last = Int(m[3]), first < last,
              let d = Double(m[4]), MultiplaneCamera.range.contains(d) else { return nil }
        a.target = m[1]; a.shape = "travel"; a.from = Double(first); a.to = Double(last); a.value = d
        return a
    }

    static func apply(_ a:ActionSpec, in p:inout Project) -> String {
        guard let layer = StudioActions.exactLayer(a.target,in:p) else { return "no unique layer" }
        var literal = ActionSpec()
        literal.target = a.target; literal.preset = "plane_depth"; literal.shape = a.shape
        do {
            if a.shape == "removeTravel", a == literal {
                try PlaneTravelEdit.remove(layer.id,in:&p)
                return "已移除图层纵深 · 恢复原静态距离或继承"
            }
            if isStop(a) {
                literal.from = a.from
                if a.shape != "dropStop" { literal.value = a.value }
                guard literal == a, let frame = Int(exactly:a.from) else { return "bad plane depth" }
                let change:PlaneTravelEdit.StopChange
                let label:String
                switch a.shape {
                case "addStop": change = .insert(a.value); label = "加键"
                case "editStop": change = .update(a.value); label = "改键"
                default: change = .remove; label = "删键"
                }
                let z = try PlaneTravelEdit.edit(layer.id,frame:frame,change:change,in:&p)
                let t = p.frameClock.seconds(frame)
                let old = layer.planeTravel?.value(at:t) ?? z.defaultValue
                return "图层纵深 · 第\(frame)帧 \(label) · \(old)m → \(z.value(at:t))m · 共 \(z.keys.count) 键，分段线性"
            }
            literal.from = a.from; literal.to = a.to; literal.value = a.value
            guard a.shape == "travel", a == literal,
                  let first = Int(exactly:a.from), let last = Int(exactly:a.to) else { return "bad plane depth" }
            let z = try PlaneTravelEdit.write(layer.id,first:first,last:last,destination:a.value,in:&p)
            return "图层纵深 · 第\(first)帧 \(z.defaultValue)m → 第\(last)帧 \(a.value)m · 线性，首尾保持"
        } catch { return "bad plane travel: " + error.localizedDescription }
    }
}
