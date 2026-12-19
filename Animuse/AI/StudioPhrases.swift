import Foundation

/// Match a complete studio command before the permissive phrase matcher. Otherwise
/// "镜头右移" also translates the hero, and a frame delay may alter the project's fps.
enum StudioPhrases {
    static func match(_ pattern: String, _ source: String) -> [String]? {
        guard let re = try? NSRegularExpression(pattern: "^(?:" + pattern + ")$", options: .caseInsensitive),
              let hit = re.firstMatch(in: source, range: NSRange(source.startIndex..., in: source))
        else { return nil }
        return (0..<hit.numberOfRanges).map { i in
            Range(hit.range(at: i), in: source).map { String(source[$0]) } ?? ""
        }
    }

    static func plan(_ prompt: String) -> PlanSpec? {
        if StudioWeightTransfer.claims(prompt) {
            guard let action = StudioWeightTransfer.command(prompt) else { return StudioToolScope.reply(StudioWeightTransfer.help) }
            var result = PlanSpec(); result.title = StudioWeightTransfer().title; result.actions = [action]
            return result
        }
        if StudioPlaneTravel.claims(prompt) {
            guard let a = StudioPlaneTravel.command(prompt) else { return StudioToolScope.reply(StudioPlaneTravel.help) }
            var result = PlanSpec(); result.title = "图层纵深"; result.actions = [a]
            return result
        }
        if prompt.trimmingCharacters(in:.whitespacesAndNewlines).hasPrefix("选点磁笔") {
            guard let a = StudioInk.selectedCommand(prompt) else { return StudioToolScope.reply(StudioInk.selectedHelp) }
            var result = PlanSpec(); result.title = "选点磁笔"; result.actions = [a]
            return result
        }
        if StudioWorkspace.rigEditCommands.contains(where:prompt.hasPrefix) {
            // User-authored source/alias labels may contain words such as
            // “刷新引用”. Do not classify those data as an external command.
            return StudioWorkspace.literalRigPlan(prompt) ?? StudioToolScope.reply(StudioWorkspace.rigEditHelp(prompt))
        }
        if StudioRigGroupEdit.claims(prompt) {
            guard let a = StudioRigGroupEdit.command(prompt) else { return StudioToolScope.reply(StudioRigGroupEdit.help) }
            var result = PlanSpec(); result.title = StudioRigGroupEdit().title; result.actions = [a]
            return result
        }
        if StudioLayerCompUpdate.claims(prompt) {
            guard let a = StudioLayerCompUpdate.command(prompt) else { return StudioToolScope.reply(StudioLayerCompUpdate.help) }
            var result = PlanSpec(); result.title = StudioLayerCompUpdate().title; result.actions = [a]
            return result
        }
        if StudioMasterLift.claims(prompt) {
            guard let a = StudioMasterLift.command(prompt) else { return StudioToolScope.reply(StudioMasterLift.help) }
            var result = PlanSpec(); result.title = StudioMasterLift().title; result.actions = [a]
            return result
        }
        if StudioMasterInsertSpan.claims(prompt) {
            guard let a = StudioMasterInsertSpan.command(prompt) else { return StudioToolScope.reply(StudioMasterInsertSpan.help) }
            var result = PlanSpec(); result.title = StudioMasterInsertSpan().title; result.actions = [a]
            return result
        }
        if StudioMasterRelocate.claims(prompt) {
            guard let a = StudioMasterRelocate.command(prompt) else { return StudioToolScope.reply(StudioMasterRelocate.help) }
            var result = PlanSpec(); result.title = StudioMasterRelocate().title; result.actions = [a]
            return result
        }
        if StudioMasterOverwrite.claims(prompt) {
            guard let a = StudioMasterOverwrite.command(prompt) else { return StudioToolScope.reply(StudioMasterOverwrite.help) }
            var result = PlanSpec(); result.title = StudioMasterOverwrite().title; result.actions = [a]
            return result
        }
        if StudioMasterExtract.claims(prompt) {
            guard let a = StudioMasterExtract.command(prompt) else { return StudioToolScope.reply(StudioMasterExtract.help) }
            var result = PlanSpec(); result.title = StudioMasterExtract().title; result.actions = [a]
            return result
        }
        if StudioMasterSlip.claims(prompt) {
            guard let a = StudioMasterSlip.command(prompt) else { return StudioToolScope.reply(StudioMasterSlip.help) }
            var result = PlanSpec(); result.title = StudioMasterSlip().title; result.actions = [a]
            return result
        }
        if StudioMasterSlide.claims(prompt) {
            guard let a = StudioMasterSlide.command(prompt) else { return StudioToolScope.reply(StudioMasterSlide.help) }
            var result = PlanSpec(); result.title = StudioMasterSlide().title; result.actions = [a]
            return result
        }
        if StudioMasterRoll.claims(prompt) {
            guard let a = StudioMasterRoll.command(prompt) else { return StudioToolScope.reply(StudioMasterRoll.help) }
            var result = PlanSpec(); result.title = StudioMasterRoll().title; result.actions = [a]
            return result
        }
        if StudioMasterSoundTake.claims(prompt) {
            guard let a = StudioMasterSoundTake.command(prompt) else { return StudioToolScope.reply(StudioMasterSoundTake.help) }
            var result = PlanSpec(); result.title = StudioMasterSoundTake().title; result.actions = [a]
            return result
        }
        if StudioMasterPicture.claims(prompt) {
            guard let a = StudioMasterPicture.command(prompt) else { return StudioToolScope.reply(StudioMasterPicture.help) }
            var result = PlanSpec(); result.title = StudioMasterPicture().title; result.actions = [a]
            return result
        }
        if StudioShotFraming.claims(prompt) {
            guard let a = StudioShotFraming.command(prompt) else { return StudioToolScope.reply(StudioShotFraming.help) }
            var result = PlanSpec(); result.title = StudioShotFraming().title; result.actions = [a]
            return result
        }
        if StudioProduction.claimsWindow(prompt) {
            guard let a = StudioProduction.windowCommand(prompt) else {
                return StudioToolScope.reply(StudioProduction.windowHelp)
            }
            var result = PlanSpec(); result.title = "区间运动跟踪"; result.actions = [a]
            return result
        }
        if StudioDynamics.claimsRebound(prompt) {
            let text = prompt.trimmingCharacters(in:.whitespacesAndNewlines.union(CharacterSet(charactersIn:"。.!！")))
            guard text.utf8.count <= 2048, let a = command(text), StudioDynamics.isRebound(a) else {
                return StudioToolScope.reply(StudioDynamics.reboundHelp)
            }
            var result = PlanSpec(); result.title = "曲线组回弹"; result.actions = [a]
            return result
        }
        if let cycle = ScenePlanner.cyclePlan(prompt) { return cycle }
        if let lookup = StudioDiscovery.localPlan(prompt) { return lookup }
        if let qc = StudioPictureQC.natural(prompt) { return qc }
        if let files = StudioFileDesk.freePlan(prompt) { return files }
        if let media = StudioMedia.freePlan(prompt) { return media }
        if let render = StudioRenderPlan.freePlan(prompt) { return render }
        if let manual = StudioActions.manualWorkflow(prompt) { return manual }
        if let imageSequence = StudioSequence.plan(prompt) { return imageSequence }
        let advanced = StudioActions.isSetupRequest(prompt)
        guard prompt.utf8.count <= 2048 else {
            guard advanced else { return nil }
            var result = PlanSpec()
            result.reply = "专业指令过长，请分段发送。"
            return result
        }
        let text = prompt.trimmingCharacters(in: .whitespacesAndNewlines.union(CharacterSet(charactersIn: "。.!！")))
        let clauses = text.components(separatedBy: CharacterSet(charactersIn: ";；\n"))
            .map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        guard !clauses.isEmpty else { return nil }
        var plan = PlanSpec()
        plan.title = String(text.prefix(40))
        for clause in clauses {
            guard let action = command(clause) else {
                // Never let an incomplete studio command fall through to a broad motion match.
                if advanced {
                    plan.actions = []
                    if StudioBoneSquashStretch.mentions(text) {
                        plan.reply = StudioBoneSquashStretch.examples
                    } else if StudioPointRig.mentions(text) {
                        plan.reply = "请核对形状、节点和骨骼名称。\n" + StudioPointRig.examples
                    } else if ["跟踪", "追踪", "稳像"].contains(where: { text.contains($0) }) {
                        plan.reply = "请指定已导入的序列、首帧归一化坐标和图层。例如：运动跟踪 序列 0.25,0.48 到 星星。可选后缀：遮挡补间最多3张（1–8，默认丢点即停）。"
                    } else {
                        plan.reply = "请核对专业指令。例：保存图层组合 全景；新建画格轨 草稿；曝光表 草稿 12 帧起 8 帧 空白。输入「工具清单」查看示例。"
                    }
                    return plan
                }
                if !plan.actions.isEmpty || clause.contains("冻结") || clause.contains("帧跟随")
                    || clause.contains("帧 跟随") || clause.hasPrefix("智能骨骼") && clause.contains("驱动") {
                    plan.actions = []
                    plan.reply = "请核对专业指令。例：冻结骨骼 head；让 head 延迟 3 帧跟随 spine，持续 2 秒。其他动作请分开发送。"
                    return plan
                }
                return nil
            }
            if plan.actions.count >= 8 {
                plan.actions = []; plan.reply = "每次最多组合 8 条专业指令，请分段发送。"
                return plan
            }
            plan.actions.append(action)
        }
        return plan
    }

    /// Keep one grammar for the original command and the body of a
    /// frame-limited edit. Never recursively parse a general plan here.
    static func tracking(_ t:String) -> ActionSpec? {
        if StudioProduction.multiRequest(t) { return StudioProduction.multiCommand(t) }
        let name = #"([\p{Han}A-Za-z0-9_.·#-]{1,80}?)"#
        var a = ActionSpec()
        let point = #"((?:0)?\.\d{1,12})\s*[,，]\s*((?:0)?\.\d{1,12})"#
        let anchors = point + #"(?:\s*\+\s*"# + point + #")?"#
        let recovery = #"(?:\s+遮挡补间最多\s*([1-8])\s*张)?"#
        if let m = match(#"(运动跟踪|运动追踪|跟踪贴附|追踪贴附)\s*"# + name + #"\s+"# + anchors + #"\s*(?:到|至)\s*"# + name + recovery, t) {
            a.value = Double(m[8]) ?? 0
            a.preset = "track_motion"; a.switchTo = m[2]; a.target = m[7]
            if !m[5].isEmpty {
                a.moveX = Double(m[5]) ?? -1; a.moveY = Double(m[6]) ?? -1
                guard a.moveX > 0, a.moveY > 0 else { return nil }
            }
            a.shape = m[1].contains("贴附") ? "pin" : "follow"
            a.from = Double(m[3]) ?? -1; a.to = Double(m[4]) ?? -1; return a
        }
        if let m = match(#"(?:运动稳像|跟踪稳像|追踪稳像)\s*"# + name + #"\s+"# + anchors + recovery, t) {
            a.value = Double(m[6]) ?? 0
            if !m[4].isEmpty {
                a.moveX = Double(m[4]) ?? -1; a.moveY = Double(m[5]) ?? -1
                guard a.moveX > 0, a.moveY > 0 else { return nil }
            }
            a.preset = "track_motion"; a.target = m[1]; a.switchTo = m[1]; a.shape = "stabilize"
            a.from = Double(m[2]) ?? -1; a.to = Double(m[3]) ?? -1; return a
        }
        return nil
    }

    private static func command(_ t: String) -> ActionSpec? {
        // Exact Chinese and common imported rig names. Never reinterpret a partial match
        // such as "missing_head" as "head", or a quoted file label as another command.
        let name = #"([\p{Han}A-Za-z0-9_.·#-]{1,80}?)"#
        let n = #"([0-9]{1,6}(?:\.[0-9]{1,6})?)"#
        let time = #"(?:在?第?\s*"# + n + #"\s*秒(?:时|处|的时候)?[，,]?\s*)?"#
        let length = #"(?:[，,]?\s*(?:持续|用时|用)\s*"# + n + #"\s*秒)?"#
        if let action = tracking(t) { return action }
        if StudioProduction.multiRequest(t) { return nil }
        if let action = StudioBatchEdit.command(t) { return action }
        if let action = StudioDrawing.command(t) { return action }
        if let action = StudioPointRig.command(t) { return action }
        if let action = StudioBoneSquashStretch.command(t) { return action }
        if let action = StudioActionEdit.command(t) { return action }
        if let action = StudioContinuity.command(t) { return action }
        if let action = StudioTimeline.command(t) { return action }
        if let action = StudioSound.command(t) { return action }
        if let action = StudioPerformance.command(t) { return action }
        if let action = StudioInk.command(t) { return action }
        if let action = editorialCommand(t) { return action }
        if let action = workspaceCommand(t) { return action }
        if let action = dynamicsCommand(t,name:name) { return action }
        if let action = craftCommand(t,name:name) { return action }
        if let action = stageCommand(t,name:name,time:time) { return action }
        if let action = directorCommand(t, name:name, time:time) { return action }
        if let action = suiteCommand(t, name:name, time:time) { return action }
        if let action = professionalCommand(t, name: name, time: time) { return action }
        var a = ActionSpec()
        let sheet = #"(?:曝光表|摄影表)\s*([\p{Han}A-Za-z0-9_.·#、,， -]{1,500}?)\s+(?:从|第)?\s*([0-9]{1,6})\s*帧(?:开始|起)\s*[，,]?\s*(?:共)?\s*([0-9]{1,4})\s*帧\s*"#
        if let m = match(sheet + #"(保持|空白|复制|插入|删除|倒序|反转|拍二|拍三|一拍二|一拍三)"#, t) {
            a.preset = "x_sheet"; a.target = m[1]; a.from = Double(m[2]) ?? -1; a.to = Double(m[3]) ?? -1
            a.shape = StudioProduction.modes[m[4].replacingOccurrences(of: "一拍", with: "拍")] ?? ""; return a
        }
        if let m = match(sheet + #"(用稿|复用稿|复制到)\s*(?:第)?\s*([0-9]{1,6})\s*帧?"#, t) {
            a.preset = m[4] == "复制到" ? "copy_sheet" : "expose_drawing"
            a.target = m[1]; a.from = Double(m[2]) ?? -1; a.to = Double(m[3]) ?? -1; a.switchTo = m[5]; return a
        }
        let liquid = #"(?:液态形状|液体形状)\s*"# + name
        if let m = match(time + liquid + #"\s+([0-9]{1,5})\s*(?:融合半径键|半径键|圆角键)\s*"# + n + #"\s*(?:px|像素)?(?:\s*(线性|缓入|缓出|缓入缓出))?"#, t) {
            a.preset = "liquid_move"; a.target = m[2]; a.from = Double(m[3]) ?? -1
            a.start = Double(m[1]) ?? 0; a.shape = "radius"; a.value = Double(m[4]) ?? -1
            a.ease = ["线性":"linear","缓入":"easeIn","缓出":"easeOut","缓入缓出":"easeInOut"][m[5]] ?? "easeInOut"
            return a
        }
        if let m = match(time + liquid + #"\s+([0-9]{1,5})\s*(删除半径键|清除全部半径键)"#, t) {
            guard m[4] == "删除半径键" || m[1].isEmpty else { return nil }
            a.preset = "liquid_move"; a.target = m[2]; a.from = Double(m[3]) ?? -1
            a.start = Double(m[1]) ?? 0; a.shape = m[4] == "删除半径键" ? "removeRadius" : "clearRadius"
            return a
        }
        if let m = match(time + liquid + #"\s+([0-9]{1,5})\s*(源偏移|偏移|移动)\s*([+-]?[0-9]{1,5}(?:\.[0-9]{1,4})?)\s*[,，]\s*([+-]?[0-9]{1,5}(?:\.[0-9]{1,4})?)(?:[，,]?\s*缩放\s*"# + n + #"\s*倍?)?"#, t) {
            a.preset = "liquid_move"; a.target = m[2]; a.from = Double(m[3]) ?? -1
            a.start = Double(m[1]) ?? 0; a.shape = m[4] == "源偏移" ? "source" : "key"
            a.moveX = Double(m[5]) ?? 0; a.moveY = Double(m[6]) ?? 0; a.scaleX = Double(m[7]) ?? 1; return a
        }
        let row = #"(?:(骨骼|图层)\s*"# + name + #"\s+|(相机)\s*)(换画|换图|切换|画格|曝光|switchIndex|对焦|focus|旋转|变焦|不透明度|横移|纵移|缩放X|缩放Y|rotation|zoom|opacity|scaleX|scaleY|偏航|俯仰|滚转|水平环绕|垂直环绕|推轨|水平视角|视场角|yaw|pitch|roll|orbitYaw|orbitPitch|dolly|fov|x|y)"#
        func targetChannel(_ m: [String], start: Int) {
            a.shape = m[start+2].isEmpty ? (m[start] == "骨骼" ? "bone" : "layer") : "camera"
            a.target = a.shape == "camera" ? "camera" : m[start+1]
            let key = m[start+3].lowercased()
            if a.shape == "camera", let c = Camera3DEdit.Channel.allCases.first(where: { $0.title == key || $0.rawValue.lowercased() == key || ($0 == .fov && key == "视场角") }) {
                a.switchTo = c.rawValue
                return
            }
            if ["换画","换图","切换","画格","曝光","switchindex"].contains(key) {
                a.switchTo = "switchIndex"; return
            }
            a.switchTo = ["旋转":"rotation", "变焦":"zoom", "对焦":"focus", "不透明度":"opacity", "横移":"x", "纵移":"y",
                          "缩放x":"scaleX", "缩放y":"scaleY", "scalex":"scaleX", "scaley":"scaleY"][key] ?? key
        }
        if let m = match(#"(静音|取消静音|解除静音)\s*"# + row + #"\s*通道"#, t) {
            a.preset = "channel_mute"; targetChannel(m, start: 2); a.hint = m[1] == "静音" ? "mute" : "unmute"; return a
        }
        if let m = match(#"第?\s*"# + n + #"\s*秒\s*标记\s*"# + row + #"\s*关键帧\s*(?:为)?\s*(红|橙|绿|蓝|紫|军蓝|珊瑚|粉|棕褐|青绿|黄|清除)色?"#, t) {
            a.preset = "key_label"; targetChannel(m, start: 2); a.from = Double(m[1]) ?? -1
            a.hint = Keyframe.EditorialLabel.allCases.first(where:{ $0.title == m[6] })?.rawValue ?? "clear"; return a
        }
        let boolean = #"(正常|合并|相加|相减|减去|相交|融合|裁剪|剪裁|镂空)"#
        let radius = #"(?:\s*[，,]?\s*圆角\s*"# + n + #"\s*(?:像素|px)?)?"#
        let shapeMode = #"(裁剪保留笔触|保留笔触裁剪|"# + String(boolean.dropFirst())
        if let m = match(liquid + #"\s+([0-9]{1,5})\s*"# + shapeMode + radius, t) {
            a.preset = "liquid_shape"; a.target = m[1]; a.from = Double(m[2]) ?? -1
            a.shape = StudioProduction.operations[m[3]] ?? ""; a.hint = m[3] == "镂空" ? "hollow" : ""
            a.value = Double(m[4]) ?? 0; return a
        }
        if let m = match(#"(?:添加|追加)"# + liquid + #"\s+"# + boolean + #"\s*(#[0-9A-Fa-f]{6})\s+([0-9.,，+\- ]{5,1800}?)"# + radius, t) {
            a.preset = "liquid_polygon"; a.target = m[1]; a.shape = StudioProduction.operations[m[2]] ?? ""
            a.color = m[3]; a.text = m[4]; a.value = Double(m[5]) ?? 0; return a
        }
        let pointTime = #"(?:在?第?\s*"# + n + #"\s*(秒|帧)(?:时|处|的时候)?[，,]?\s*)?"#
        let pointLayer = #"([\p{Han}A-Za-z0-9_.·# -]{1,120}?)"#
        func pointAction(_ m:[String]) -> ActionSpec {
            var point = ActionSpec()
            point.preset = "point_key"; point.target = m[3]
            if m[2] == "帧" {
                point.hint = "frame"; point.value = Double(m[1]) ?? -1
            } else { point.start = Double(m[1]) ?? 0 }
            return point
        }
        if let m = match(pointTime + #"矢量点\s*"# + pointLayer + #"\s+([0-9]{1,5})\s*[:：]\s*([0-9]{1,5})\s*(锚点|入柄|出柄)\s*(?:偏移|移动)\s*([+-]?[0-9]{1,5}(?:\.[0-9]{1,4})?)\s*[,，]\s*([+-]?[0-9]{1,5}(?:\.[0-9]{1,4})?)"#, t) {
            a = pointAction(m); a.from = Double(m[4]) ?? -1; a.to = Double(m[5]) ?? -1
            a.shape = ["锚点":"anchor", "入柄":"controlIn", "出柄":"controlOut"][m[6]] ?? ""
            a.moveX = Double(m[7]) ?? 0; a.moveY = Double(m[8]) ?? 0; return a
        }
        if let m = match(pointTime + #"记录形状\s*"# + pointLayer, t) {
            a = pointAction(m); a.shape = "capture"; return a
        }
        if let m = match(#"(?:创建|保存|新建)图层组合\s*"# + name + #"(?:\s*[:：]\s*([\p{Han}A-Za-z0-9_.·#、,， -]{1,500}))?"#, t) {
            a.preset = "comp_save"; a.target = m[1]; a.switchTo = m[2]; return a
        }
        if let m = match(#"(?:应用|切到|切换到)图层组合\s*"# + name, t) {
            a.preset = "comp_apply"; a.target = m[1]; return a
        }
        if ["还原图层组合", "恢复图层组合"].contains(t) { a.preset = "comp_restore"; return a }
        if let m = match(time + #"引用动作\s*"# + name + #"\s*(?:为|命名为)\s*"# + name + length + #"(?:[，,]?\s*重复\s*([0-9]{1,3})\s*次)?(?:[，,]?\s*权重\s*"# + n + #")?"#, t) {
            a.preset = "link_action"; a.start = Double(m[1]) ?? 0; a.target = m[2]; a.text = m[3]
            a.duration = Double(m[4]) ?? 1; a.repeatCount = Int(m[5]) ?? 1
            a.intensity = Double(m[6]) ?? 1; return a
        }
        if let m = match(time + #"更新动作源\s*"# + name + #"[，,]?\s*持续\s*"# + n + #"\s*秒"#, t) {
            a.preset = "refresh_action"; a.start = Double(m[1]) ?? 0; a.target = m[2]
            a.duration = Double(m[3]) ?? 0; return a
        }
        if let m = match(#"(?:新建|创建)(?:画格轨|画格层)\s*"# + name, t) {
            a.preset = "cel_layer"; a.target = m[1]; return a
        }
        if let m = match(time + #"(?:画格轨|画格层)\s*"# + name + #"\s*(空白|复制|复用|采集)\s*([\p{Han}A-Za-z0-9_.·#-]{0,80})"#, t) {
            a.preset = "cel_stamp"; a.start = Double(m[1]) ?? 0; a.target = m[2]
            a.shape = ["空白":"blank", "复制":"duplicate", "复用":"reuse", "采集":"capture"][m[3]] ?? ""
            a.switchTo = m[4]; return a
        }
        if let m = match(#"(?:把|将)?(?:画格轨|画格层)\s*"# + name + #"\s*从\s*"# + n + #"\s*秒移到\s*"# + n + #"\s*秒"#, t) {
            a.preset = "cel_move"; a.target = m[1]; a.from = Double(m[2]) ?? -1; a.to = Double(m[3]) ?? -1; return a
        }
        let clip = #"(?:声音|混音|音频)片段\s*([1-9][0-9]?)\s*"#
        if let m = match(clip + #"(音量|增益|声像|起点)\s*(?:设为|调到|改为|设置为)?\s*(-?[0-9]{1,5}(?:\.[0-9]{1,5})?)\s*秒?"#, t) {
            a.preset = "audio_clip"; a.target = m[1]
            a.shape = ["音量":"gain", "增益":"gain", "声像":"pan", "起点":"start"][m[2]] ?? ""
            a.value = Double(m[3]) ?? -999; return a
        }
        if let m = match(clip + #"(静音|解除静音|取消静音)"#, t) {
            a.preset = "audio_clip"; a.target = m[1]; a.shape = m[2] == "静音" ? "mute" : "unmute"; return a
        }
        if let m = match(clip + #"淡入\s*"# + n + #"\s*秒[，,]?\s*淡出\s*"# + n + #"\s*秒"#, t) {
            a.preset = "audio_clip"; a.target = m[1]; a.shape = "fade"
            a.from = Double(m[2]) ?? -1; a.to = Double(m[3]) ?? -1; return a
        }
        if let m = match(clip + #"裁切\s*"# + n + #"\s*秒(?:到|至)\s*"# + n + #"\s*秒"#, t) {
            a.preset = "audio_clip"; a.target = m[1]; a.shape = "trim"
            a.from = Double(m[2]) ?? -1; a.to = Double(m[3]) ?? -1; return a
        }
        if let m = match(time + #"复制骨架\s*"# + name + #"\s*(?:为|成)\s*"# + name + #"\s*[，,]?\s*加入骨架组\s*"# + name, t) {
            a.preset = "rig_duplicate"; a.start = Double(m[1]) ?? 0; a.target = m[2]
            a.switchTo = m[3]; a.text = m[4]; return a
        }
        if let m = match(#"(?:建立|创建|新建)骨架组\s*"# + name + #"\s*[：:]\s*([\p{Han}A-Za-z0-9_.·#、,， -]{1,500})"#, t) {
            a.preset = "rig_set"; a.target = m[1]; a.switchTo = m[2]; return a
        }
        if let m = match(time + #"(?:把|将)?骨架组\s*"# + name + #"\s*(?:切到|切换为|切换到|换成)\s*"# + name, t) {
            a.preset = "rig_cut"; a.start = Double(m[1]) ?? 0; a.target = m[2]; a.switchTo = m[3]
            return a
        }
        if let m = match(#"(?:把|将)?图层\s*"# + name + #"\s*(?:的)?(?:景深距离|深度)\s*(?:设为|调为|设成|设置为|改为)\s*"# + n + #"\s*米"#, t) {
            a.preset = "plane_depth"; a.target = m[1]; a.value = Double(m[2]) ?? 0; return a
        }
        if let m = match(#"(?:让)?图层\s*"# + name + #"\s*继承(?:景深距离|深度)"#, t) {
            a.preset = "plane_depth"; a.target = m[1]; a.shape = "inherit"; return a
        }
        if let m = match(#"合成组\s*"# + name + #"\s*(按真实距离|按深度|按图层顺序|跟随工程)排序"#, t) {
            a.preset = "multiplane"; a.target = m[1]
            a.shape = ["按真实距离":"distance", "按深度":"depth", "按图层顺序":"authored", "跟随工程":"inherit"][m[2]] ?? ""
            return a
        }
        if let m = match(#"(?:多平面|图层)?按(真实距离|深度)排序"#, t) {
            a.preset = "multiplane"; a.shape = m[1] == "真实距离" ? "distance" : "depth"; return a
        }
        if let m = match(#"(开启|打开|关闭)多平面(?:镜头|相机)?"#, t) {
            a.preset = "multiplane"; a.shape = m[1] == "关闭" ? "off" : "on"; return a
        }
        if let m = match(#"(?:把|将)?(景深强度|透视强度)\s*(?:设为|调为|设成|设置为|改为)\s*"# + n, t) {
            a.preset = "multiplane"; a.shape = m[1] == "景深强度" ? "aperture" : "perspective"
            a.value = Double(m[2]) ?? 0; return a
        }
        let focus = time + #"(?:镜头|相机)?(?:从\s*"# + n + #"\s*米)?(?:移焦|对焦)(?:到|至)\s*"#
        if let m = match(focus + n + #"\s*米"# + length, t) {
            a.preset = "rack_focus"; a.start = Double(m[1]) ?? 0; a.from = Double(m[2]) ?? 0
            a.value = Double(m[3]) ?? 0; a.duration = Double(m[4]) ?? 2; return a
        }
        if let m = match(focus + #"图层\s*"# + name + length, t) {
            a.preset = "rack_focus"; a.start = Double(m[1]) ?? 0; a.from = Double(m[2]) ?? 0
            a.target = m[3]; a.duration = Double(m[4]) ?? 2; return a
        }
        let path = time + #"(?:让)?(图层|根骨骼|根骨)\s*"# + name + #"\s*(反向)?沿(?:着)?路径\s*(stroke\s+[0-9]{1,5}|[\p{Han}A-Za-z0-9_.·#-]{1,80}?)\s*(?:移动|运动|飞行)(?:[，,]?\s*(?:并)?(沿切线转向|沿切线旋转|跟随方向))?"#
        if let m = match(path + length, t) {
            a.preset = "follow_path"; a.start = Double(m[1]) ?? 0
            a.shape = m[2] == "图层" ? "layer" : "root"; a.target = m[3]
            if !m[4].isEmpty { a.from = 1; a.to = 0 }
            a.switchTo = m[5]; a.hint = m[6].isEmpty ? "" : "tangent"
            a.ease = "linear"; a.duration = Double(m[7]) ?? 2; return a
        }
        if let m = match(time + #"冻结\s*(镜头|相机|所有骨骼|全部骨骼|全身|骨骼|图层)\s*([\p{Han}A-Za-z0-9_.·#-]{0,80})"#, t) {
            a.preset = "freeze_keys"; a.start = Double(m[1]) ?? 0
            switch m[2] {
            case "相机", "镜头": a.shape = "camera"
            case "图层": a.shape = "layer"
            case "骨骼": a.shape = "bone"
            default: a.shape = "allBones"
            }
            a.target = m[3]; return a
        }
        if let m = match(time + #"(?:镜头|相机)\s*(?:向|往|朝)?\s*(左|右|上|下)(?:平移|移|移动|摇)?\s*"# + n + #"\s*(?:像素|px)?(?:[，,]?\s*(?:并|同时)?(?:推近|拉远|变焦|推)到\s*"# + n + #"\s*倍)?"# + length, t) {
            a.preset = "camera_move"; a.start = Double(m[1]) ?? 0
            let delta = Double(m[3]) ?? 0
            switch m[2] {
            case "左": a.moveX = -delta
            case "右": a.moveX = delta
            case "上": a.moveY = -delta
            default: a.moveY = delta
            }
            a.value = Double(m[4]) ?? 0; a.duration = Double(m[5]) ?? 2
            return a
        }
        if let m = match(time + #"(?:让|给)?\s*"# + name + #"\s*(延迟|延后|提前)\s*([0-9]{1,4})\s*帧\s*(反向)?跟随\s*"# + name + length, t) {
            a.preset = "follow_through"; a.start = Double(m[1]) ?? 0
            a.switchTo = m[2]; a.target = m[6]; a.value = (Double(m[4]) ?? 0) * (m[3] == "提前" ? -1 : 1)
            a.hint = m[5].isEmpty ? "" : "inverse"; a.duration = Double(m[7]) ?? 2
            return a
        }
        if let m = match(#"智能骨骼\s*"# + name + #"\s*驱动\s*"# + name + #"\s*(切换|旋转|水平位移|垂直位移|缩放|不透明度)\s*(?:至|到)?\s*(-?[0-9]{1,6}(?:\.[0-9]{1,6})?)\s*(?:度|像素|倍)?"#, t) {
            a.preset = "smartbone"; a.target = m[1]; a.switchTo = m[2]
            a.shape = ["切换": "layerSwitch", "旋转": "boneRotation", "水平位移": "layerX",
                       "垂直位移": "layerY", "缩放": "layerScale", "不透明度": "layerOpacity"][m[3]] ?? ""
            a.rotate = ["layerScale", "layerOpacity"].contains(a.shape) ? 1 : 0
            a.moveX = Double(m[4]) ?? 0
            return a
        }
        if let m = match(#"(?:把|将|用)?\s*"# + name + #"\s*(?:设为|作为|当作|做|设置为)\s*"# + name + #"\s*的?蒙版"#, t) {
            a.preset = "mask"; a.target = m[2]; a.switchTo = m[1]; return a
        }
        if let m = match(#"(?:给|为)?\s*"# + name + #"\s*(?:加个|加一个|加上|添加|建立|创建)\s*ik\s*(?:手柄|目标|控制器)?"#, t) {
            a.preset = "iktarget"; a.target = m[1]; return a
        }
        if let m = match(#"(?:给|为)?\s*"# + name + #"\s*(?:的)?(旋转|水平|垂直|缩放)?(?:曲线)?\s*(?:加个|加一个|加上|添加|设置|设为|应用)\s*(往复|弹跳|随机抖动|平滑|清除)\s*(?:修饰器|修饰|曲线)?"#, t) {
            a.preset = "modifier"; a.target = m[1]
            a.shape = ["往复": "oscillate", "弹跳": "bounce", "随机抖动": "noise", "平滑": "smooth", "清除": "clear"][m[3]] ?? ""
            a.switchTo = ["水平": "x", "垂直": "y", "缩放": "scale"][m[2]] ?? "rotation"
            return a
        }
        if let m = match(#"(?:把|将)?\s*"# + name + #"\s*(?:设为|调为|改成|设成|改为|设置为)\s*(正片叠底|滤色|线性减淡|变暗|变亮|正常|叠加|强光|柔光|颜色减淡|颜色加深|差值|排除|色相|饱和度|颜色|明度)"#, t) {
            a.preset = "blend"; a.target = m[1]
            a.shape = m[2] == "线性减淡" ? "add" : (BlendMode.allCases.first { $0.displayName == m[2] }?.rawValue ?? "")
            return a
        }
        if let m = match(#"(?:把|将)?\s*"# + n + #"\s*(?:秒)?\s*(?:到|至|~|-)\s*"# + n + #"\s*(?:秒|s)?\s*(加快|放慢|提速|加速|慢放|speed up|slow down)\s*"# + n + #"\s*(?:倍|x)?"#, t) {
            let factor = Double(m[4]) ?? 0
            a.preset = "retime"; a.from = Double(m[1]) ?? 0; a.to = Double(m[2]) ?? 0
            a.value = factor == 0 ? -1 : (["放慢", "慢放", "slow down"].contains(m[3].lowercased()) ? 1 / factor : factor)
            return a
        }
        return nil
    }
}
