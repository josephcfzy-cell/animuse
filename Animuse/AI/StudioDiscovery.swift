import Foundation

/// Inspection is resolved against the editor snapshot. Only bounded summaries
/// enter a planner context. No asset bytes, filenames, sound names or source
/// project locations are read to compute these answers.
enum StudioDiscovery {
    static let queries = [
        "检查制作流程":"workflow","检查来源冲突":"source_audit",
        "检查色板":"swatches","检查工程色板":"swatches","inspect swatches":"swatches",
        "检查嵌入素材":"asset_slots","检查素材序号":"asset_slots","inspect embedded assets":"asset_slots",
        "检查时间轴键列":"timeline_columns","inspect timeline columns":"timeline_columns",
        "检查声音设计":"sound_design","检查混音总线":"sound_design","inspect sound design":"sound_design",
        "检查帧率":"sampling","inspect frame rate":"sampling","检查口型轨":"mouth_tracks","inspect mouth tracks":"mouth_tracks",
        "检查图层效果":"layer_effects","inspect layer effects":"layer_effects",
        "检查步态":"gait_pose","inspect gait":"gait_pose","检查轮廓":"outlines","inspect outlines":"outlines",
        "检查母片恢复":"master_recovery",
        "检查母时间轴":"master","检查母片":"master","inspect master":"master",
        "检查骨架朝向":"rig_directions","检查视角方向":"rig_directions","inspect rig directions":"rig_directions",
        "检查画布":"canvas","检查画幅":"canvas","inspect canvas":"canvas",
        "检查动画层":"animated_layers","检查动画图层":"animated_layers","inspect animated layers":"animated_layers",
        "检查层序":"layer_order","检查图层顺序":"layer_order","inspect layer order":"layer_order",
        "检查moho原件":"moho_overlay","检查 moho 原件":"moho_overlay","inspect moho overlay":"moho_overlay",
        "检查控制骨标牌":"bone_labels","检查骨标":"bone_labels","inspect bone labels":"bone_labels",
        "检查组隔离":"isolation","检查合成组":"isolation","inspect isolation":"isolation",
        "检查光阑":"iris","检查光斑":"iris","inspect iris":"iris",
        "检查引用组":"references","检查引用依赖":"references","inspect references":"references",
        "检查分段渲染":"segments","检查分段恢复":"segments","inspect segments":"segments",
        "检查制作标注":"metadata","检查制作标签":"metadata","inspect metadata":"metadata",
        "检查moho兼容性":"moho","检查 moho 兼容性":"moho","inspect moho":"moho",
        "检查实时沿径":"follow","检查沿径":"follow","inspect follow":"follow",
        "检查蒙版堆栈":"masks","检查蒙版":"masks","inspect masks":"masks",
        "检查布面":"cloth","检查布料":"cloth","inspect cloth":"cloth",
        "检查变形网格":"cages","inspect cages":"cages",
        "检查动作循环":"cycles","inspect cycles":"cycles",
        "检查曲线组":"curves","inspect curves":"curves",
        "检查洋葱皮":"trace","inspect trace":"trace",
        "检查姿态镜像":"pose","检查骨骼姿态":"pose","inspect pose":"pose",
        "检查波纹编辑":"ripple","inspect ripple":"ripple",
        "检查跟拍时段":"subjects","检查跟拍":"subjects","inspect subjects":"subjects",
        "检查智能骨":"smart","检查智能骨形变":"smart","inspect smart":"smart",
        "检查共享样式":"paints","检查样式库":"paints","inspect styles":"paints",
        "检查渐变样式":"paints","inspect paints":"paints",
        "检查三维场景":"meshscene","inspect meshscene":"meshscene",
        "检查专用层":"lanes","检查专用图层":"lanes","inspect lanes":"lanes",
        "检查骨架组":"rigs","检查透视转身":"rigs","inspect rigs":"rigs",
        "检查审片标记":"review","inspect review":"review","检查控制骨":"controls","检查保姿绑定":"controls","inspect controls":"controls",
        "检查合片":"batch","检查合片设置":"batch","inspect batch":"batch",
        "检查切换轨":"switches","检查moho切换轨":"switches","inspect switches":"switches",
        "检查ai工具":"capabilities", "检查 ai 工具":"capabilities", "inspect capabilities":"capabilities",
        "检查ai回执":"receipt", "检查 ai 回执":"receipt", "inspect receipt":"receipt",
        "检查双眼视差":"stereo_probe", "inspect stereo disparity":"stereo_probe",
        "检查摄影设置":"photography", "检查立体相机":"photography", "检查摄影快门":"photography", "inspect photography":"photography",
        "检查曲线变形":"curvers", "inspect curvers":"curvers", "检查关节补片":"patches", "检查关节缝补":"patches", "inspect patches":"patches",
        "检查媒体关联":"media", "外部媒体状态":"media", "inspect media":"media",
        "检查针骨":"pins", "检查笔迹骨链":"pins", "inspect pins":"pins",
        "检查父骨":"parenting", "检查关节":"parenting", "inspect parenting":"parenting",
        "检查三维投影":"meshes", "检查3d投影":"meshes", "inspect meshes":"meshes",
        "检查多人排练":"cast", "检查演员":"cast", "inspect cast":"cast",
        "检查三维镜头":"camera3d", "检查3d镜头":"camera3d", "检查3d相机":"camera3d", "inspect camera3d":"camera3d",
        "检查ik链":"ik", "检查 ik 链":"ik", "检查 ik链":"ik", "检查多节ik":"ik", "inspect ik":"ik",
        "工具清单":"tools", "专业工具":"tools", "检查工程":"overview", "检查动作库":"actions",
        "检查曝光表":"sheets", "检查矢量层":"vectors", "检查跟踪源":"tracking",
        "inspect stage":"overview", "inspect tools":"tools", "inspect actions":"actions",
        "inspect sheets":"sheets", "inspect vectors":"vectors", "inspect tracking":"tracking"
    ]
    static var inspectionNames: [String] { Set(queries.values).union(["tool_lookup","tool_contract","layer","bucket","production_filter","master_frame","master_picture","master_sound_take","master_roll","master_lift","master_lift_two","master_insert_span","master_relocate","master_overwrite","master_extract","master_slip","master_slide","shot_camera","point_rig","rig_steps","rig_point"]).union(StudioPictureQC.shapes).sorted() }
    static func localPlan(_ prompt: String) -> PlanSpec? {
        if prompt.hasPrefix("打开面板") { return StudioTool.localPlan(prompt) }
        if prompt.hasPrefix("执行编辑命令") {
            let key = String(prompt.dropFirst("执行编辑命令".count)).trimmingCharacters(in:.whitespaces)
            let matches = EditorDesk.Command.allCases.filter { $0.rawValue == key || $0.title == key }
            guard matches.count == 1, let entry = matches.first else {
                return StudioToolScope.reply("请单独指定完整的编辑命令，例如「执行编辑命令 duplicate」。")
            }
            var p = PlanSpec(); p.actions = [StudioDesk.action("command",target:entry.rawValue)]; return p
        }
        if let report = queries[prompt.lowercased()] {
            var action = ActionSpec(); action.preset = "inspect_stage"; action.shape = report
            if valid(action) { var plan = PlanSpec(); plan.actions = [action]; return plan }
        }
        let raw = prompt.trimmingCharacters(in: .whitespacesAndNewlines.union(CharacterSet(charactersIn:"。！？!?")))
        // A question about a capability is not permission to open the
        // associated hardware, render queue or file picker. Resolve exact
        // guide names before the standalone handoff vocabulary sees them.
        if raw.hasPrefix("检查制作流程") {
            let key = String(raw.dropFirst("检查制作流程".count)).trimmingCharacters(in:.whitespaces)
            var action = ActionSpec(); action.preset = "inspect_stage"; action.shape = "workflow"
            if !key.isEmpty {
                guard let code = StudioWorkflow.lookup(key) else {
                    return StudioToolScope.reply("请使用一个流程编号或完整名称，例如「检查制作流程 R06」。")
                }
                action.target = code
            }
            guard valid(action) else { return StudioToolScope.reply("无法检查此流程。") }
            var plan = PlanSpec(); plan.actions = [action]; return plan
        }
        if let qc = StudioPictureQC.localPlan(prompt) { return qc }
        if let local = StudioMedia.localPlan(prompt) { return local }
        if let local = StudioFileDesk.localPlan(prompt) { return local }
        if let local = StudioRenderPlan.localPlan(prompt) { return local }
        if let tool = StudioTool.localPlan(prompt) { return tool }
        var a = ActionSpec(); a.preset = "inspect_stage"
        if let kind = queries[raw.lowercased()] { a.shape = kind }
        else if raw.hasPrefix(StudioWorkspaceReadback.pointInspectionCommand) {
            guard StudioWorkspaceReadback.isPointInspection(raw) else {
                return StudioToolScope.reply(StudioWorkspaceReadback.pointInspectionHelp)
            }
            a.shape = "rig_point"; a.target = raw
        }
        else if StudioWorkspaceReadback.isStepInspection(raw) {
            guard StudioWorkspaceReadback.StepInspection(raw) != nil else {
                return StudioToolScope.reply(StudioWorkspaceReadback.stepInspectionHelp)
            }
            a.shape = "rig_steps"; a.target = raw
        }
        else if raw.lowercased().filter({ !$0.isWhitespace }).hasPrefix("查找ai工具") {
            guard let m = StudioPhrases.match(#"查找 *AI *工具 +(.+)"#,raw),
                  let q = StudioToolFinder.Query.parse(m[1]) else { return StudioToolScope.reply(StudioToolFinder.usage) }
            a.shape = "tool_lookup"; a.target = q.target
        }
        else if raw.utf8.count <= 256,
                let m = StudioPhrases.match(#"(?:检查 *AI *工具|inspect tool) +(.+)"#,raw) {
            guard let target = StudioToolFinder.id(m[1]) else {
                return StudioToolScope.reply(StudioToolFinder.text(m[1]).map(StudioToolFinder.selectionError) ?? StudioToolFinder.usage)
            }
            a.shape = "tool_contract"; a.target = target
        } else if raw.lowercased().filter({ !$0.isWhitespace }).hasPrefix("检查ai工具") || raw.lowercased().hasPrefix("inspect tool ") {
            return StudioToolScope.reply(StudioToolFinder.usage)
        } else if let target = StudioSound.automationTarget(raw), StudioSound.automationQuery(target) != nil {
            a.shape = "sound_design"; a.target = target
        }
        else if ["检查混音片段","检查声音片段","检查音频片段","检查混音总线"].contains(where:raw.hasPrefix) {
            var no = PlanSpec(); no.reply = "请单独发送「检查混音片段1 增益键 第1页」或「检查混音片段1 声像键」。"; return no
        }
        else if raw.hasPrefix("检查曲线原轴") {
            guard StudioInventory.axisDefinition(raw) != nil else {
                var no = PlanSpec(); no.reply = "请单独发送「检查曲线原轴 金带 0 第0.25秒」。"; return no
            }
            a.shape = "curvers"; a.target = raw
        }
        else if raw.hasPrefix("检查曲线拨杆") {
            guard StudioInventory.dialDefinition(raw) != nil else {
                var no = PlanSpec(); no.reply = "请单独发送「检查曲线拨杆 飘带 0 骨骼 风 角度45」。"; return no
            }
            a.shape = "curvers"; a.target = raw
        }
        else if raw.hasPrefix("检查逐点绑定") {
            guard raw.utf8.count <= 1024, let m = StudioPhrases.match(
                #"检查逐点绑定\s+([^/\\;；]{1,128}?)(?:\s+形状\s*([0-9]{1,4})(?:\s+从节点\s*([0-9]{1,5}))?)?"#,raw
            ) else {
                var no = PlanSpec(); no.reply = "请单独发送「检查逐点绑定 图层名 形状0 从节点0」。"; return no
            }
            a.shape = "point_rig"; a.target = m[1]; a.from = Double(m[2]) ?? 0; a.to = Double(m[3]) ?? 0
        }
        else if raw.hasPrefix("检查母片留黑") {
            guard let request = StudioMasterLift.command(raw,prefix:"检查母片留黑") else {
                return StudioToolScope.reply(StudioMasterLift.help)
            }
            a.shape = request.shape == StudioMasterLift.two ? "master_lift_two" : "master_lift"
            a.from = request.from; a.to = request.to; a.x = request.x; a.y = request.y
        }
        else if raw.hasPrefix("检查母片插入") {
            guard var command = StudioMasterInsertSpan.command(raw,prefix:"检查母片插入") else {
                return StudioToolScope.reply(StudioMasterInsertSpan.help)
            }
            command.preset = "inspect_stage"; command.shape = "master_insert_span"; a = command
        }
        else if raw.hasPrefix("检查母片移段") {
            guard var command = StudioMasterRelocate.command(raw,prefix:"检查母片移段") else {
                return StudioToolScope.reply(StudioMasterRelocate.help)
            }
            command.preset = "inspect_stage"; command.shape = "master_relocate"; a = command
        }
        else if raw.hasPrefix("检查母片覆盖") {
            guard var command = StudioMasterOverwrite.command(raw,prefix:"检查母片覆盖") else {
                return StudioToolScope.reply(StudioMasterOverwrite.help)
            }
            command.preset = "inspect_stage"; command.shape = "master_overwrite"; a = command
        }
        else if raw.hasPrefix("检查母片波纹") {
            guard let pair = StudioMasterExtract.framePair(raw,prefix:"检查母片波纹") else {
                return StudioToolScope.reply(StudioMasterExtract.help)
            }
            a.shape = "master_extract"; a.from = Double(pair.first); a.to = Double(pair.last)
        }
        else if raw.hasPrefix("检查母片滑动") {
            guard let m = StudioPhrases.match(#"检查母片滑动\s+镜([1-9][0-9]{0,3})"#,raw)
            else { return StudioToolScope.reply("请单独说「检查母片滑动 镜2」。") }
            a.shape = "master_slip"; a.target = m[1]
        }
        else if raw.hasPrefix("检查母片滑移") {
            guard let m = StudioPhrases.match(#"检查母片滑移\s+镜([1-9][0-9]{0,3})"#,raw)
            else { return StudioToolScope.reply("请单独说「检查母片滑移 镜2」。") }
            a.shape = "master_slide"; a.target = m[1]
        }
        else if raw.hasPrefix("检查母片切点") {
            guard let m = StudioPhrases.match(#"检查母片切点\s+镜([1-9][0-9]{0,3})"#,raw)
            else { return StudioToolScope.reply("请单独说「检查母片切点 镜2」。") }
            a.shape = "master_roll"; a.target = m[1]
        }
        else if raw.hasPrefix("检查母片声音") {
            guard let m = StudioPhrases.match(#"检查母片声音\s+镜([1-9][0-9]{0,3})"#,raw)
            else { return StudioToolScope.reply("请单独说「检查母片声音 镜2」。") }
            a.shape = "master_sound_take"; a.target = m[1]
        }
        else if raw.hasPrefix("检查母片画面") {
            guard let m = StudioPhrases.match(#"检查母片画面\s+镜([1-9][0-9]{0,3})"#,raw)
            else { return StudioToolScope.reply("请单独说「检查母片画面 镜2」。") }
            a.shape = "master_picture"; a.target = m[1]
        }
        else if raw.hasPrefix("检查单镜构图") {
            guard let m = StudioPhrases.match(#"检查单镜构图\s+第([1-9][0-9]?)镜"#,raw)
            else { return StudioToolScope.reply("请单独说「检查单镜构图 第2镜」。") }
            a.shape = "shot_camera"; a.target = m[1]
        }
        else if let m = StudioPhrases.match(#"检查母时间轴\s+镜([1-9][0-9]{0,3})"#,raw), let n = Int(m[1]) {
            a.shape = "master"; a.target = String(n - 1)
        }
        else if let m = StudioPhrases.match(#"检查母片帧\s+([0-9]{1,6})"#,raw) {
            a.shape = "master_frame"; a.target = m[1]
        }
        else if let m = StudioPhrases.match(#"(?:检查\s*Moho\s*原件\s+图层|inspect moho overlay layer)\s+([^/\\;；]{1,128})"#,raw) {
            a.shape = "moho_overlay"; a.target = m[1]
        }
        else if raw.hasPrefix("检查母片") || raw.hasPrefix("检查母时间轴") || raw.lowercased().filter({ !$0.isWhitespace }).hasPrefix("检查moho原件") {
            var no = PlanSpec()
            no.reply = "请单独发送「检查母时间轴」「检查母时间轴 镜25」「检查母片帧 36」或「检查Moho原件 图层 层名」。"
            return no
        }
        else if raw.hasPrefix("筛选制作层") {
            let criteria = String(raw.dropFirst("筛选制作层".count)).trimmingCharacters(in:.whitespaces)
            guard StudioWorkspace.query(criteria) != nil else {
                var no = PlanSpec()
                no.reply = "筛选示例：筛选制作层 全部 标签 夜景 色标 蓝色 类型 vector 显隐 可见 搜索 -。不用的条件填 -，显隐可选不限。"
                return no
            }
            a.shape = "production_filter"; a.target = criteria
        }
        else if raw.hasPrefix("检查取色") || raw.lowercased().hasPrefix("inspect bucket") {
            let n = #"([+-]?[0-9]{1,7}(?:\.[0-9]{1,9})?)"#
            let pattern = #"(?:检查取色|inspect bucket)\s+([^/\\;；]{1,128}?)\s+"# + n + #"\s*[,，]\s*"# + n
            guard raw.utf8.count <= 1024, let m = StudioPhrases.match(pattern,raw),
                  let x = Double(m[2]), let y = Double(m[3]) else {
                var no = PlanSpec()
                no.reply = "请给出图层名称和局部坐标，例如「检查取色 线稿 40,30」。"
                return no
            }
            a.shape = "bucket"; a.target = m[1]; a.x = x; a.y = y
        }
        else if let prefix = ["检查图层 ", "inspect layer "].first(where: { raw.lowercased().hasPrefix($0) }) {
            a.shape = "layer"; a.target = String(raw.dropFirst(prefix.count)).trimmingCharacters(in: .whitespaces)
        } else { return nil }
        guard valid(a) else {
            var explanation = PlanSpec()
            explanation.reply = "请只指定一个图层名称，如「检查图层 星星」。"
            return explanation
        }
        var plan = PlanSpec(); plan.actions = [a]; return plan
    }

    static func valid(_ a: ActionSpec) -> Bool {
        guard a.preset == "inspect_stage", a.start == 0, a.text.isEmpty, a.svg.isEmpty, a.switchTo.isEmpty,
              a.hint.isEmpty, a.target.utf8.count <= 512, !a.target.contains("://"),
              a.target.rangeOfCharacter(from: .controlCharacters.union(CharacterSet(charactersIn:";；"))) == nil
        else { return false }
        var canonical = ActionSpec()
        canonical.preset = "inspect_stage"; canonical.target = a.target; canonical.shape = a.shape
        if a.shape == "picture_qc" { return StudioPictureQC.decode(a) != nil }
        if a.shape == "picture_result" { return canonical == a && a.target.isEmpty }
        if a.shape == "picture_notes" { return a == PictureQCNotes.command }
        if a.shape == "point_rig" {
            canonical.from = a.from; canonical.to = a.to
            return canonical == a && StudioSuite.validName(a.target) &&
                StudioSuite.integer(a.from,0...2047) && StudioSuite.integer(a.to,0...16383)
        }
        if a.shape == "bucket" {
            canonical.x = a.x; canonical.y = a.y
            return canonical == a && StudioSuite.validName(a.target) && abs(a.x) <= 1e6 && abs(a.y) <= 1e6
        }
        if a.shape == "master_insert_span" {
            var edit = a; edit.preset = StudioMasterInsertSpan.id; edit.shape = ""
            return StudioMasterInsertSpan().valid(edit)
        }
        if a.shape == "master_relocate" {
            var edit = a; edit.preset = StudioMasterRelocate.id; edit.shape = ""
            return StudioMasterRelocate().valid(edit)
        }
        if a.shape == "master_overwrite" {
            var edit = a; edit.preset = StudioMasterOverwrite.id; edit.shape = ""
            return StudioMasterOverwrite().valid(edit)
        }
        if a.shape == "master_lift_two" {
            guard a.target.isEmpty else { return false }
            var edit = a; edit.preset = StudioMasterLift.id; edit.shape = StudioMasterLift.two; edit.target = "master"
            return StudioMasterLift().valid(edit)
        }
        if a.shape == "master_extract" || a.shape == "master_lift" {
            canonical.from = a.from; canonical.to = a.to
            let frames = 0...(FrameClock.maxProductionFrames-1)
            return canonical == a && a.target.isEmpty && StudioSuite.integer(a.from,frames) &&
                StudioSuite.integer(a.to,frames) && a.from <= a.to
        }
        guard canonical == a else { return false }
        if a.shape == "rig_point" { return StudioWorkspaceReadback.isPointInspection(a.target) }
        if a.shape == "rig_steps" { return StudioWorkspaceReadback.StepInspection(a.target) != nil }
        if a.shape == "curvers" {
            return a.target.isEmpty || StudioInventory.dialDefinition(a.target) != nil || StudioInventory.axisDefinition(a.target) != nil
        }
        if a.shape == "sound_design" { return a.target.isEmpty || StudioSound.automationQuery(a.target) != nil }
        if a.shape == "moho_overlay" { return a.target.isEmpty || StudioSuite.validName(a.target) }
        if a.shape == "master_slip" {
            guard let n = Int(a.target) else { return false }
            return (1...FilmMaster.maxCuts).contains(n) && String(n) == a.target
        }
        if a.shape == "master_slide" {
            guard let n = Int(a.target) else { return false }
            return (2..<FilmMaster.maxCuts).contains(n) && String(n) == a.target
        }
        if a.shape == "master_roll" {
            guard let n = Int(a.target) else { return false }
            return (1..<FilmMaster.maxCuts).contains(n) && String(n) == a.target
        }
        if ["master_picture","master_sound_take"].contains(a.shape) {
            guard let n = Int(a.target) else { return false }
            return (1...FilmMaster.maxCuts).contains(n) && String(n) == a.target
        }
        if a.shape == "shot_camera" {
            guard let n = Int(a.target) else { return false }
            return (1...99).contains(n) && String(n) == a.target
        }
        if a.shape == "master" && a.target.isEmpty { return true }
        if a.shape == "master_frame" || a.shape == "master" {
            guard let index = Int(a.target), String(index) == a.target else { return false }
            return index >= 0 && index < (a.shape == "master" ? 1024 : FrameClock.maxProductionFrames)
        }
        if a.shape == "production_filter" { return StudioWorkspace.query(a.target) != nil }
        if a.shape == "tool_lookup" { return StudioToolFinder.Query.parse(a.target)?.target == a.target }
        if a.shape == "workflow" { return a.target.isEmpty || StudioWorkflow.all.contains(where:{ $0.id == a.target }) }
        if a.shape == "tool_contract" { return StudioToolScope.validID(a.target) }
        if a.shape == "layer" { return !a.target.isEmpty && !a.target.contains("/") && !a.target.contains("\\") }
        return a.target.isEmpty && queries.values.contains(a.shape)
    }

    static func label(_ s: String) -> String {
        let label = String(s.prefix(64))
        guard !label.contains("/"), !label.contains("\\"), !label.contains("://"),
              label.rangeOfCharacter(from: .controlCharacters) == nil else { return "〈名称已隐藏〉" }
        return label
    }

    static func actionHint(_ clip: ActionClip) -> String {
        let bones = clip.bones.values.lazy.filter { !$0.isEmpty }.count
        let layers = clip.layers.values.lazy.filter { !$0.isEmpty }.count
        return "\(label(clip.name)) (\(clip.duration)s; bones=\(bones), layers=\(layers))"
    }

    static func celHint(_ l: Layer, fps: Double) -> String {
        let times = l.anim.switchIndex.keys.prefix(12).map { key -> String in
            let f = Int(exactly: (key.time * Double(fps)).rounded()) ?? -1
            return "\(f):\(Int(exactly: key.value) ?? -1)"
        }
        return "cel \(label(l.name)): switchIndex=\(l.anim.switchIndex.isMuted ? "muted" : "active"); drawings=\(l.childIDs.count); frame:index " + times.joined(separator: ",")
    }

    static func vectorHint(_ l: Layer) -> String {
        let shapes = l.art?.shapes ?? []
        let ops = shapes.prefix(8).enumerated().map { i, shape -> String in
            let type = shape.commands.last == .close ? "closed" : "open"
            let valid = shape.commands.prefix(16).enumerated().compactMap { $1 == .close ? nil : String($0) }
            let anchors = valid.joined(separator: ",") + (shape.commands.count > 16 ? "…" : "")
            let ink = shape.ink.map { profile -> String in
                let flow = profile.keys.first.map { " firstFlow=" + $0.route.rawValue } ?? ""
                return " ink=\(profile.stops.count) stops,\(profile.keys.count) reveals\(flow),\(profile.brushKeys?.count ?? 0) brushKeys"
            } ?? ""
            let depth = shape.paintOrderTrack.map { " depthKeys=\($0.keys.count)" } ?? ""
            let radius = shape.liquidRadiusTrack.map { " radiusKeys=\($0.keys.count)" } ?? ""
            let pins = shape.pointRig.map { " pointRig=[" + $0.prefix(16).map(String.init).joined(separator:",") + "]" } ?? ""
            return "\(i):\(shape.liquidMode.rawValue)/\(type) anchors=[\(anchors)]\(ink)\(depth)\(radius)\(pins)"
        }
        let flex = l.hasPointRig ? " Flexi=\(l.flexibleBoneCount ?? l.boundBoneIDs.count) (-1=free,-2=flexible,>=0=bone slot);" : ""
        return "vector \(label(l.name)): shapes=\(shapes.count), keyed=\(l.hasPointKeys);\(flex) " + ops.joined(separator: ",")
    }

    static func meshHint(_ l: Layer) -> String? {
        guard let m = l.meshStage else { return nil }
        return "mesh \(label(l.name)): \(m.source), frames=\(m.frames), yaw=\(m.yaw), pitch=\(m.pitch), roll=\(m.roll), spin=\(m.spin), distance=\(m.distance), light=\(m.light), projectcamera=\(m.projectRadius ?? 0) projectdof=\(m.projectPupil == true ? 1 : 0)"
    }

    static func castLabels(_ p: Project) -> [String] {
        let ids = Set(LiveCast.heads(in:p))
        var totals = [String:Int](), seen = [String:Int](), labels = [String]()
        for b in p.bones { totals[TargetResolver.normalize(b.name), default:0] += 1 }
        for b in p.bones where labels.count < 64 {
            let key = TargetResolver.normalize(b.name)
            seen[key, default:0] += 1
            guard ids.contains(b.id) else { continue }
            let suffix = (totals[key] ?? 0) > 1 ? "#\(seen[key] ?? 1)" : ""
            labels.append(label(b.name) + suffix)
        }
        return labels
    }

    static func suiteHints(_ p: Project, at time: Double) -> [String] {
        let lines = p.layers.lazy.filter { $0.meshStage != nil }.prefix(4).compactMap(meshHint).map { $0 }
        var result = Array(lines)
        let heads = castLabels(p).prefix(8)
        if heads.count > 1 { result.append("cast candidates: " + heads.joined(separator:", ")) }
        for b in p.bones.lazy.filter({ $0.parentCuts != nil || $0.ikLocked == true }).prefix(6) {
            let parent = p.bone(b.activeParentID(at:time)).map { label($0.name) } ?? "world"
            result.append("bone \(label(b.name)) parent=\(parent), cuts=\(b.parentCuts?.count ?? 0), ikLock=\(b.ikLocked == true)")
        }
        return result
    }

    static func productionHints(_ p: Project) -> [String] {
        var hints = [String]()
        for l in p.layers.lazy.filter(MotionTracking.isSequence).prefix(3) {
            let span = MotionTracking.frameExtent(l,in:p).map { "; project ticks \($0.lowerBound)...\($0.upperBound)" } ?? ""
            hints.append("track_motion source \(label(l.name)) frame layers=\(l.childIDs.count)\(span); user seed required; value=0 unless user specifies 遮挡补间最多N张 (1–8)")
        }
        for l in p.layers.lazy.filter({ $0.kind == .vector && ($0.art?.shapes.count ?? 0) > 1 }).prefix(3) {
            hints.append(vectorHint(l))
        }
        return hints
    }

    /// Promote the actual named resource above inventory truncation. In a large
    /// document an installed action need not appear in the first 8 library slots.
    static func namedHints(for prompt: String, in p: Project) -> [String] {
        guard prompt.utf8.count <= 8192 else { return [] }
        let s = TargetResolver.normalize(prompt)
        func requested(_ name: String) -> Bool {
            let n = TargetResolver.normalize(name)
            return !n.isEmpty && n.utf8.count <= 256 && s.contains(n)
        }
        var data: [String] = []
        if let book = p.swatchBook, prompt.contains("色板") || prompt.lowercased().contains("swatch") {
            for palette in book.palettes where data.count < 4 && (requested(palette.name) || book.selected == palette.name) {
                let colors = palette.colors.prefix(16).joined(separator:" ")
                data.append("swatch \(palette.name) selected=\(book.selected == palette.name) count=\(palette.colors.count) first slots: " + colors)
            }
        }
        if let mixer = StudioSound.namedMixHint(prompt,in:p) { data.append(mixer) }
        for clip in p.actionList where data.count < 3 && requested(clip.name) {
            data.append("action: " + actionHint(clip))
        }
        for layer in p.layers where data.count < 6 && requested(layer.name) {
            if let drawings = StudioActionEdit.drawings(layer,in:p) { data.append(drawings) }
            data += StudioWorkspaceReadback.layer(layer,at:0,expanded:false)
            data += StudioDynamicsReadback.layer(layer,in:p,at:0,expanded:false)
            if layer.meshStage != nil { data += StudioCraftReadback.scene(layer,limit:3) }
            data += StudioCraftReadback.paints(layer).prefix(2)
            data += StudioCraftReadback.smart(layer,p).prefix(2)
            if s.contains("智能骨") || s.contains("smart"), let line = StudioCraftReadback.points(layer) { data.append(line) }
            if let lane = StudioReadback.lane(layer,in:p) { data.append(lane) }
            if let bind = StudioReadback.binds(layer,in:p) { data.append(bind) }
            if let cap = StudioInventory.patch(layer,in:p) { data.append(cap) }
            data.append(contentsOf:StudioInventory.curves(layer,in:p))
            if let mesh = meshHint(layer) { data.append(mesh) }
            else if CelExposure.isTrack(layer) { data.append(celHint(layer, fps: p.frameRate)) }
            else if MotionTracking.isSequence(layer) { data.append("sequence \(label(layer.name)) frame layers=\(layer.childIDs.count)") }
            else if layer.kind == .vector {
                if StudioPointRig.mentions(prompt) { data.append(StudioPointRig.palette(layer,in:p)) }
                data.append(vectorHint(layer))
            }
        }
        return data
    }

    /// This is displayed in a selectable native sheet, not fed back to a provider.
    static func answer(_ a: ActionSpec, in p: Project, at playhead: Double = 0) -> String {
        guard valid(a) else { return "无法识别查询。请输入「工具清单」。" }
        if let result = StudioTimeline.read(a,in:p,at:playhead) { return result }
        if a.shape == "picture_qc" { return "需在本机确认后才能逐帧审片，尚未渲染。" }
        if a.shape == "picture_result" { return StudioPictureQC.missing }
        if a.shape == "point_rig" { return StudioPointRig.inspect(a,in:p) }
        if a.shape == "asset_slots" { return StudioMedia.inspect(p) }
        if let result = StudioSound.read(a,in:p,at:playhead) { return result }
        if let result = StudioPerformance.read(a,in:p,at:playhead) { return result }
        if let result = StudioEditorial.inspect(a,in:p,at:playhead) { return result }
        if let result = StudioWorkspaceReadback.answer(a,in:p,at:playhead) { return result }
        if let result = StudioDynamicsReadback.answer(a,in:p,at:playhead) { return result }
        func list(_ lines: [String], empty: String) -> String { lines.isEmpty ? empty : lines.joined(separator: "\n") }
        func sheet(_ l: Layer) -> String {
            let cuts = l.anim.switchIndex.keys.prefix(20).map { k in
                "\(Int(exactly: (k.time * p.frameRate).rounded()) ?? -1)→\(Int(exactly: k.value) ?? -1)"
            }.joined(separator: "，")
            return "\(label(l.name)) · \(l.childIDs.count) 稿 · \(l.anim.switchIndex.keys.count) 切点\n帧→稿号：\(cuts)" +
                   (l.anim.switchIndex.keys.count > 20 ? "…" : "")
        }
        func vector(_ l: Layer) -> String {
            let shapes = l.art?.shapes ?? []
            let mode = ["normal":"正常", "add":"并", "subtract":"减", "intersect":"交","blend":"融合", "clip":"裁剪"]
            let ops = shapes.prefix(16).enumerated().map { i, s in
                let op = mode[s.liquidMode.rawValue] ?? ""
                let anchors = s.commands.prefix(32).enumerated().compactMap { $1 == .close ? nil : String($0) }.joined(separator: ",")
                let suffix = s.commands.count > 32 ? "…" : ""
                let ink = s.ink.map { profile -> String in
                    let stops = profile.stops.prefix(8).map { stop -> String in
                        let when = stop.time.map { "\($0)s" } ?? "基准"
                        let force = stop.adjustablePressure.map { " 压力\($0.force)" } ?? ""
                        let pigment = stop.adjustablePigment.map { " 原色" + $0.source } ?? ""
                        return "\(stop.command)@\(when) \(stop.width)px \(stop.hex)" + force + pigment
                    }.joined(separator:"，")
                    let k = profile.sample(at:playhead), brush = profile.brush(at:playhead)
                    let phase = k.route.perPath ? " 错峰 \(k.spacing)" : ""
                    let trim = " · 描边键 \(profile.keys.count) · \(k.route.label)\(phase) · 范围 \(k.start) 到 \(k.end) · 线宽 ×\(k.widthScale)"
                    let redraw = profile.redrawEvery.map { $0 == 0 ? "随动" : "每 \($0) 帧" } ?? "每秒 \(profile.fps) 次"
                    let tone = " · 手绘强度键 \(profile.brushKeys?.count ?? 0) · 抖动 \(brush.jitter) 粗细 \(brush.widthNoise) 色差 \(brush.colorNoise) · 种子 \(profile.seed) 重绘 \(redraw)"
                    let opacity = profile.pressureSummary.map { " · " + $0.detail } ?? ""
                    let response = opacity + (profile.driftSummary.map { " · " + $0.detail + " · 满压近似色 " + $0.fullRGB } ?? "")
                    return " · 笔触 \(profile.stops.count)（\(stops)）" + response + trim + tone + " · 隐藏线段 \(profile.hiddenEdges.prefix(16))"
                } ?? ""
                return "\(i) \(s.commands.last == .close ? "闭" : "开") · \(op)\(s.liquidHollow == true ? "镂空" : "") · 锚点 \(anchors)\(suffix)\(ink)"
            }.joined(separator: "，")
            return "\(label(l.name)) · \(shapes.count) 形状 · \(l.pointAnimation?.keys.count ?? 0) 组节点帧\n" + ops + (shapes.count > 16 ? "…" : "")
        }
        switch a.shape {
        case "ripple": return StudioCraftReadback.timeline(p) + "。全片编辑，会在提交前检查轨道、片段和关键帧。"
        case "subjects": return list(StudioCraftReadback.optics(p).filter { $0.hasPrefix("subject_camera") },empty:"没有跟拍时段。")
        case "smart":
            let layers = p.layers.lazy.filter { $0.kind == .vector }.prefix(12)
            let points = layers.compactMap(StudioCraftReadback.points)
            let camera = StudioCraftReadback.lensReading(p,at:playhead)
            return list(camera + StudioCraftReadback.dials(p,maxLines:96) + Array(points),empty:"暂无智能骨或可编辑的矢量稿件。")
        case "source_audit": return StudioSourceAudit.answer(p)
        case "workflow": return StudioWorkflow.answer(a.target,in:p)
        case "swatches":
            guard let book = p.swatchBook else { return "暂无工程色板。可试「新建色板 夜景 #182749 #FFD688」。" }
            return book.palettes.map { pal in
                let slots = pal.colors.enumerated().map { "\($0.offset)=\($0.element)" }.joined(separator:" ")
                return (pal.name == book.selected ? "当前 · " : "") + label(pal.name) + " · " + slots
            }.joined(separator:"\n")
        case "paints": return list(StudioCraftReadback.palette(p,maxLines:96),empty:"暂无共享样式或动画渐变。")
        case "meshscene":
            let layers = p.layers.lazy.filter { $0.meshStage != nil }.prefix(16)
            return list(Array(layers.flatMap { StudioCraftReadback.scene($0) }),empty:"尚无三维场景。")
        case "lanes":
            let rows = p.layers.lazy.filter { $0.stageLane != nil }.prefix(96).compactMap { StudioReadback.lane($0,in:p) }
            return list(Array(rows),empty:"尚未建立专用层。可新建骨骼、音频、注释层，或启用已有视频、模型轨。")
        case "rigs":
            let rows = p.rigSetList.prefix(32).map { StudioReadback.rig($0,in:p) }
            let generated = p.bones.lazy.filter { $0.tags.contains("turn:bridge") }.count
            return list(rows,empty:"暂无骨架组。") + "\n透视转身中间骨架：" + String(generated)
        case "controls":
            let rows = p.layers.lazy.filter { $0.hasPoseOffsets }.prefix(64).compactMap { StudioReadback.binds($0,in:p) }
            return list(StudioReadback.controls(p) + Array(rows),empty:"暂无隐藏控制骨、实时跟随或保姿绑定。")
        case "review": return StudioReadback.notes(p) ?? "本机时间线上没有审片标记。"
        case "batch": return StudioReadback.batch(p)
        case "switches": return StudioReadback.switches(p)
        case "capabilities": return StudioInventory.manifest(p)
        case "tool_contract": return StudioToolScope.detail(a.target,in:p)
        case "tool_lookup": return StudioToolFinder.report(a.target,project:p)
        case "receipt": return StudioReceipt.none // Controller substitutes a fresh commit receipt, never a model response.
        case "media": return PortableMedia.summary(in:p)
        case "stereo_probe":
            do { return try StereoProbe(p,at:playhead).summary }
            catch { return error.localizedDescription }
        case "photography": return StudioInventory.camera(p).joined(separator:"\n") + "\n这里只检查已保存的参数，不代表已经输出。"
        case "pins": return list(StudioInventory.pins(p),empty:"暂无针骨或笔迹骨链。")
        case "patches":
            let layers = p.layers.lazy.filter { $0.jointPatch != nil }.prefix(64)
            return list(Array(layers.compactMap { StudioInventory.patch($0,in:p) }),empty:"暂无关节补片。")
        case "curvers":
            if a.target.hasPrefix("检查曲线原轴") { return StudioInventory.axisDetail(a.target,in:p) }
            if !a.target.isEmpty { return StudioInventory.dialDetail(a.target,in:p) }
            let layers = p.layers.lazy.filter { $0.curvers != nil }.prefix(32)
            return list(Array(layers.flatMap { StudioInventory.curves($0,in:p) }),empty:"暂无曲线变形。")
        case "tools":
            let names = StudioWork.presets.compactMap { ChatPlanner.labels[$0] }.joined(separator: "、")
            return """
            可预演：\(names)。

            本机审片：「像素审片 0到47帧 切点12,36」→ 确认渲染 → 定位问题。「检查审片结果」可复查。显式用「参考审片指标：」开头才会将限量数字提供给所选模型，不发送画面。

            只读查询：检查工程、检查三维镜头、检查 IK 链、检查动作库、检查曝光表、检查矢量层、检查跟踪源、检查父骨、检查多人排练、检查三维投影，或「检查图层 星星」。检查不调用云端。

            本机只读：检查针骨、检查媒体关联、检查关节补片、检查曲线变形、检查摄影设置。
            检查专用层、检查骨架组、检查控制骨、检查审片标记、检查合片、检查切换轨。
            可按名称查找：「查找AI工具 样式」，用「检查AI工具 新建共享样式」查看契约。
            机器可读：检查AI工具（注册表和前置条件）、检查AI回执（当前版本已确认的专业编辑）。

            用当前工程里的名称替换示例：
            \(StudioPointRig.examples)
            \(StudioActionEdit.examples)
            \(StudioViewport.examples)
            \(StudioTrace.examples)
            \(StudioContinuity.example)
            \(StudioTimeline.examples)
            \(StudioSound.examples)
            \(StudioMedia.examples)
            复制当前工程、在新窗口打开工程副本、打包当前工程、备份工程到 iCloud、恢复工程包副本
            保存导出副本、分享导出结果、取消当前导出
            检查工程负载、检查渲染缓存、生成批渲染清单 2到7帧 有声
            设置预览帧缓存 100帧、检查预览帧缓存、清空预览帧缓存、关闭预览帧缓存（仅本窗口）
            附送一张 .dat：导入口型切换表 口型层名｜片段 UUID｜源帧率 24/1｜到干声末（本机预演，不将表发给模型）
            检查干声口型；导入干声口型 口型层名｜片段 UUID｜2400-4400:0,4400-8400:2（本机预演，48 kHz 原声时间码，不重新配音）
            \(StudioPerformance.examples)
            \(StudioInk.examples)
            \(StudioEditorial.examples)
            \(StudioWorkspace.examples)
            \(StudioDynamics.examples)
            多点跟踪 序列 0.2,0.3+0.5,0.7+0.8,0.3 到 星
            \(StudioDrawing.examples)
            \(StudioBatchEdit.allCases.map { $0.example }.joined(separator:"\n"))
            \(StudioCraft.examples)
            新建矢量画笔 晚霞 粉彩 宽24 #A1723D 间距0.8 种子44 80,120,0.33 300,80,0.8
            追加矢量画笔 晚霞 星芒 宽18 #FFBE44 140,75 180,95
            新建矢量画笔 潮线 压感线 宽40 #457AFC 压感透明80 等宽 40,110,0.2 220,110,1 420,110,0.35
            沿线笔压 潮线 0 压感透明 60（0–100，按原压力重调；「检查矢量层」读回）
            沿线笔压 潮线 0 压感变色 45 -20 10（色相、饱和度、明度；0 0 0 恢复当前主色）
            沿线笔压 潮线 0 压感变色 满压色 #FF0000（按目标反算整数 HSV）
            沿线笔压 潮线 0 压感变色 主色 #0000FF（换主色并保持相对偏移）
            矢量橡皮 晚霞 宽12 140,75
            第1秒曲线变形 飘带 0 压缩 轴0,0到100,0 控制点0,0,1 40,30,1.4 70,0,1
            曲线变形 金带 0 压缩 轴32,110到288,110 静轴32,110 160,70 288,110 控制点32,110,1 160,70,1 288,110,1
            曲线拨杆 金带 0 骨骼 摆幅 角度60 线性 偏移0,0,1 0,36,1.5 0,0,1
            检查曲线拨杆 金带 0 骨骼 摆幅 角度60；删除曲线拨杆 金带 0 骨骼 摆幅 角度60（分别发送）
            第1秒曲线原轴 金带 0 线性 轴点32,110,0.6 160,96,1.65 288,110,0.6
            第1秒曲线原轴 金带 0 第2点 切线倍率1.3（点从 1 起，曲线从 0 起）
            检查曲线原轴 金带 0 第0.25秒（按工程绝对时间查询，不改变工程）
            第1秒删除曲线原轴帧 金带 0（只移除原轴的时间键）
            共享曲线 金带 0 到 碧带（双向同步时间键、静轴和拨杆；用「检查曲线变形」读回）
            解除曲线共享 碧带 0（保留本层动画）或 删除整组曲线 金带 0（影响整组，单独发送）
            第1秒删除曲线变形键 飘带 0；删除曲线变形器 飘带 0
            新建针骨 衣角 源 布料 位置10,10 半径48
            移动针骨 衣角 到10,10；第1秒移动针骨 衣角 到40,25
            实时跟随 飘带 源 手 延迟3帧 混合0.75 平移；实时跟随 飘带 源 手 提前2帧 混合0.5 缩放；解除实时跟随 飘带 平移（通道可选旋转、平移、缩放或全部；省略时设置旋转、解除全部）
            针骨半径 衣角 源 布料 72
            第1秒保姿绑定 徽章 到 胸；解除保姿绑定 徽章
            第0.5秒多骨保姿绑定 织物 到 肩,肘；新建针骨 袖扣 源 织物 位置120,80 半径60
            删除针骨 袖扣 源 织物
            隐藏控制骨 手,肘；显示控制骨分支 胸
            骨架组 主角 默认 正面
            编辑骨架组 《主角》 加入 《背面》、编辑骨架组 《主角》 移出 《背面》、编辑骨架组 《主角》 改名 《演员》（分别发送；不能移出默认角度或任何切点引用的角度）
            透视转身 正面 到 侧面 0到1秒 转角90 交接0.5
            移动骨架切点 主角 1到2秒；删除骨架切点 主角 2秒
            解散骨架组 主角（会删除整组切点）
            新建骨骼层 主演 根 胸；新建音频层 旁白 片段1
            新建注释层 提示 0到2秒：收肩后回头
            启用视频层 参考；启用模型层 盒
            专用层时段 参考 0到2秒；专用层播放 参考 偏移0 速度0.5 循环
            停用专用层 旁白；启用专用层 旁白
            改写注释 提示：放慢转身；解除专用层 参考
            审片标记 第12帧：核对左右脚接触点（仅本机工程）
            笔迹骨链 尾部 30,40 70,42 95,50 125,80
            新建关节补片 肘缝 源 前臂 骨骼 肘 偏移0,0 半径18 #FDA670
            调整关节补片 肘缝 偏移2,-4 半径20 跟随源填充
            删除关节补片 肘缝
            摄影快门 180度 采样8 颗粒0.15 种子23 相位0 正弦 向下扫描0.5帧
            图层快门 线稿 固定本帧；图层快门 倒影 跟随采样
            立体相机 基线64 会聚10 左右；检查双眼视差；关闭立体相机
            解除媒体关联 1（单独发送，仅解除关联，不会删除素材）
            基准笔触 星 0:1 宽6 #825AD9；第1秒笔触键 星 0:1 宽12 #FF6633
            描边进度 星 0 0到0；第1秒描边进度 星 0 0到1 线宽 1.2
            描边进度 星 0 0到0 分笔交替 错峰 0.4；第1秒描边进度 星 0 0到1 分笔交替 错峰 0.4
            描边方向：连续正写、连续反写、分笔正写、分笔反写或分笔交替。分笔错峰 0–0.95，0 为同步。
            笔刷噪声键 星 0 抖动 0 粗细 0 色差 0；第1秒笔刷噪声键 星 0 抖动 3 粗细 0.4 色差 0.2
            第1秒删除笔刷噪声键 星 0
            笔刷噪声节拍 星 0 随动（可换成「每4帧」或「按秒」，不重置种子）
            笔刷噪声 星 0 抖动 1 粗细 0.2 色差 0.1 种子 37 帧率 12
            隐藏线段 星 0:1；显示线段 星 0:2
            联动填色 线稿 40,70 #FBAA32（直线贯穿凸曲线或简单多边形，或单段单调贝塞尔贯穿凸多边形，取点所在侧）
            固定填色 线稿 40,70（无节点动画时转为独立路径）
            矢量填色 线稿 40,30 补缝 2 #825AD9
            形状排序 星 0,2 置顶
            第1秒切换父骨 花 到 手；第2秒脱离父骨 花
            锁定 IK 关节 肘
            多层变换 主层:星,月 位移 18,-5 旋转 30 缩放 1.2
            多层隐藏 主层:星,月
            第1秒全含框选图层 80,40 到 280,150 主选 星 位移 16,-8 旋转 10 缩放 1.2
            相交框选图层 80,40 到 280,150 主选 月 位移 20,0（二维设计坐标，依图稿几何，不裁遮罩）
            新建三维投影 盒 立方体 旋转 90度 12帧
            新建三维投影 牌 拉伸 源 星 深度 0.3
            三维投影 盒 灯光 -60
            三维投影 盒 工程镜头 0.24
            从7米移焦到13米 持续0.5秒；三维投影 盒 网格景深 开启
            合成多人排练 对话：甲头,乙头
            三维镜头 水平环绕 0；第2秒三维镜头 水平环绕 25度
            IK链 指尖 3节；第1秒IK链 指尖 位置 320,480 权重 0.8
            第2秒IK链 指尖 新建手柄
            第1秒IK链 指尖 实时牵引 白标:1,红标:3 过渡0.5秒 平滑；第1.25秒IK链 指尖 手柄 白标 位置 320,480
            辅助线 引导 网格16 12,25 到 72,130 #8A70FE 宽4
            第1秒点群 星 0:0,1 偏移 8,-3
            基准点群 星 0 框选 10,10 到 40,50 绕 18,20 旋转 30度
            点群 星 0 绕 20,20 缩放 1.2,1 旋转 15 斜切 0.1,0 偏移 8,-3
            点群 星 0 透视 0,0 90,0 112,64 0,64
            点群 星 0 还原 40,30 半径 60 强度 0.5
            预演面捕测试动作（合成校准，不采集）
            新建画格轨 流光；曝光表 流光 12 帧起 8 帧 空白
            曝光表 流光 12 帧起 8 帧 复制到 24 帧
            曝光表 流光 24 帧起 4 帧 用稿 0
            液态形状 星 1 相减，圆角 5
            第 1 秒液态形状 星 1 偏移 24,-8
            第 1 秒标记骨骼 head 旋转关键帧为蓝色
            静音图层 星星 横移通道
            静音图层 流光 换画通道；第0.5秒标记图层 流光 换画关键帧为珊瑚色
            解除静音图层 流光 换画通道（长按时间轴行名也可切换）
            运动跟踪 序列 0.25,0.48 到 星星
            跟踪贴附 序列 0.25,0.48 + 0.625,0.48 到 星星 遮挡补间最多3张
            运动跟踪 序列 0.25,0.48 + 0.625,0.48 到 星星 半径4/12+自动 范围1到12帧
            生成一张透明背景的 PNG
            导出 EXR ACEScg
            导出第 4 帧 PSD / 导出分层 PSD 序列 2 到 5 帧 16位 / 导出分层 PSD 序列
            导出所有图层组合 PNG P3

            需在本机手动操作（单独发送）：
            打开媒体管理 / 打开立体输出
            打开实时面捕 / 打开多人表演
            打开 OBJ 导入 / 打开单帧与图像序列
            导出当前帧 SVG / 导出 TIFF 序列 0 到 23 帧
            导出透明透视 SVG 序列 0 到 12 帧（需启用三维镜头，纯色、渐变与矢量蒙版）
            导出透明透视渐变 SVG 序列 0 到 12 帧（按现有矢量填色投影，不会重绘）
            导出透明透视硬切渐变 SVG 序列 0 到 12 帧（在渐变样式中用同位置的两个色标形成硬边）
            导出透明 TIFF 16位 PackBits 序列 11 到 13 帧 / 导出当前帧 JPEG 质量85
            导出透明 BMP 32位 / 导出全部组合 TGA RLE 序列 0 到 7 帧 50%
            打开 Moho 工程交换 / 导入口型切换表
            打开渲染队列 / 打开审片台
            打开 Lua 脚本工作台 / 打开 Lua 摇摆 / 打开 Lua 环绕

            曝光表帧号、稿号和形状号从 0 开始。跟踪点为首帧归一化位置。图像序列会先显示确认页，不能与编辑混发。
            """
        case "parenting":
            let rows = p.bones.prefix(96).map { b -> String in
                let initial = p.bone(b.parentID).map { label($0.name) } ?? "世界"
                let cuts = (b.parentCuts ?? []).prefix(12).map { cut in
                    "\(cut.time)s→" + (p.bone(cut.parentID).map { label($0.name) } ?? "世界")
                }.joined(separator:"，")
                let lock = b.ikLocked == true ? " · IK 锁定" : ""
                return "\(label(b.name)) · 原父骨 \(initial)\(lock) · \(b.parentCuts?.count ?? 0) 次切换 \(cuts)"
            }
            return list(rows, empty:"还没有骨骼。")
        case "meshes":
            let rows = p.layers.lazy.filter { $0.meshStage != nil }.prefix(32).compactMap { l -> String? in
                guard let m = l.meshStage else { return nil }
                let dof = m.projectPupil == true ? " · 网格景深已取样" : ""
                let lens = m.projectRadius.map { "工程镜头快照 · 半径比 \($0) · 改机位后请重采样" } ?? "距离 \(m.distance)"
                return "\(label(l.name)) · \(m.source) · \(m.vertices.count) 顶点 / \(m.triangles.count) 三角面 · \(m.frames) 帧 · 偏航/俯仰/滚转 \(m.yaw)°/\(m.pitch)°/\(m.roll)° · 旋转 \(m.spin)° · \(lens)\(dof) · 灯光 \(m.light)°"
            }
            return list(Array(rows), empty:"尚无三维投影。可新建几何体或单独发送「打开 OBJ 导入」。")
        case "cast":
            let heads = castLabels(p)
            return list(heads, empty:"还没有标记为 head 的头骨。") + "\n合成排练需 2–4 位不同演员，不使用摄像头或麦克风。"
        case "camera3d":
            guard let lens = p.camera.multiplane, let rig = lens.camera3D else {
                return "尚未启用三维镜头。例：三维镜头 偏航 0；第2秒三维镜头 偏航 15度"
            }
            let lines = Camera3DEdit.Channel.allCases.map { c -> String in
                let keys = rig.track(c).keys
                let values = keys.prefix(16).map { "\($0.time)s→\($0.value)" }.joined(separator: "，")
                let suffix = keys.count > 16 ? "…" : ""
                return "\(c.title) · 默认 \(c.initial)\(c == .dolly ? " 米" : "°") · \(keys.count) 键 \(values)\(suffix)"
            }
            let camera = StudioCraftReadback.lensReading(p,at:playhead)
            return "三维镜头" + (lens.enabled && rig.enabled ? "已启用" : "已停用") + "\n" + (camera+lines).joined(separator:"\n")
        case "ik":
            let lines = p.bones.lazy.filter { $0.ikChain != nil }.prefix(64).compactMap { tip -> String? in
                guard let chain = tip.ikChain else { return nil }
                let target = p.bone(tip.ikTargetID).map { label($0.name) } ?? "缺失"
                func weights(_ list:[IKChain.Target]) -> String {
                    list.map { item in
                        let name = p.bone(item.id).map { label($0.name) } ?? "缺失"
                        return name + String(format:" %.2f%%",item.weight*100)
                    }.joined(separator:"、")
                }
                let cuts = chain.cuts.prefix(16).map { cut in
                    let fade = cut.fade.map { " · \($0.duration)s \($0.curve.title)过渡" } ?? ""
                    return "\(cut.time)s→" + weights(cut.normalized) + fade
                }.joined(separator:"，")
                return "\(label(tip.name)) · \(chain.count) 节 · 默认手柄 \(target) · \(chain.influence.keys.count) 权重键\n切换 \(chain.cuts.count) 次 \(cuts)\n播放头实时牵引：" + weights(tip.ikTargets(at:playhead))

            }
            let names = p.bones.lazy.filter(\.isIKTarget).prefix(64).map { label($0.name) }.joined(separator: "、")
            return list(Array(lines), empty: "没有多节 IK 链。例：IK链 指尖 3节") + "\n手柄：" + (names.isEmpty ? "无" : names)
        case "actions":
            let entries = p.actionList.prefix(256).map { clip -> String in
                let b = clip.bones.values.lazy.filter { !$0.isEmpty }.count
                let l = clip.layers.values.lazy.filter { !$0.isEmpty }.count
                let n = p.actionInstanceList.lazy.filter { $0.clipID == clip.id }.count
                let lines = clip.editableRows(in:p).prefix(12).map { row -> String in
                    let keys = row.track.keys.prefix(12).map { "\($0.time)s=\($0.value)" }.joined(separator:", ")
                    let active = row.track.isMuted ? " · 静音" : ""
                    return StudioActionEdit.rowTitle(row,in:p) + " · " + (row.track.modifier?.name ?? "无修饰") + active + " · " + keys
                }
                let uses = p.actionInstanceList.filter { $0.clipID == clip.id }.prefix(12).map { item in
                    "↳ " + label(item.name) + " · \(item.start)–\(item.end)s ×\(item.repeats) 权重 \(item.weight)" + (item.muted ? " · 暂停" : "")
                }
                return (["\(label(clip.name)) · \(clip.duration) 秒 · \(b) 根骨骼 · \(l) 个图层 · \(n) 处引用"] + lines + uses).joined(separator:"\n")
            }
            return list(entries, empty: "工程还没有动作源。先保存动作，或在动作库中选取并确认导入。")
        case "sheets":
            let sheets = p.layers.filter(CelExposure.isTrack)
            return list(sheets.prefix(32).map(sheet), empty: "没有画格轨。可先发送「新建画格轨 流光」。") +
                (sheets.count > 32 ? "\n仅列出前 32 条轨道。可用「检查图层 名称」单查。" : "")
        case "vectors":
            let vectors = p.layers.filter { $0.kind == .vector }
            return list(vectors.prefix(16).map(vector), empty: "还没有矢量层。") +
                (vectors.count > 16 ? "\n仅列出前 16 层。可用「检查图层 名称」单查。" : "")
        case "tracking":
            let sources = p.layers.filter(MotionTracking.isSequence)
            let names = sources.prefix(16).map { source in
                let span = MotionTracking.frameExtent(source,in:p).map { " · 工程帧 \($0.lowerBound)–\($0.upperBound)" } ?? ""
                return "\(label(source.name)) · \(source.childIDs.count) 张画面 · \(source.anim.switchIndex.keys.count) 个切点" + span
            }
            return list(names, empty: "未找到跟踪源。请先导入视频或序列帧。") +
                (sources.count > 16 ? "\n仅列出前 16 层。" : "") +
                "\n需明确指定首帧中的归一化坐标；系统不会猜测主体。默认丢点即停；可明确加上「遮挡补间最多3张」（1–8 张，须有前后实测，可检查橙色键）。" +
                "\n可在末尾加「范围24到71帧」，按工程帧从 0 起、含首尾，在第 24 帧选点。所列为时间范围，实际需连续可见、2–180 次曝光；区间外恢复原位。" +
                "\n可在范围前写「半径4/12+自动」，按选点顺序每点一项，模板 4–9、搜索 10–24 分析像素。未指明半径时全部自动。"
        case "layer":
            guard let l = StudioActions.layer(a.target, in: p) else { return "未找到唯一匹配项。同名图层可加 #2 等序号。" }
            let title = "\(label(l.name)) · \(l.kind.displayName) · \(l.visible ? "显示" : "隐藏")\n"
            let detail = CelExposure.isTrack(l) ? sheet(l) : l.kind == .vector ? vector(l) :
                "绑定 \(l.boundBoneIDs.count) 根骨骼 · \(l.childIDs.count) 个子层"
            var extra = StudioInventory.curves(l,in:p) + [StudioInventory.patch(l,in:p), StudioReadback.lane(l,in:p), StudioReadback.binds(l,in:p)].compactMap { $0 }
            extra.append(LayerSequencer.summary(l,in:p))
            if let drawings = StudioActionEdit.drawings(l,in:p) { extra.append(drawings) }
            if l.kind == .switchLayer, l.meshStage == nil, l.mediaSamples == nil {
                let setup = Int(exactly:l.anim.switchIndex.defaultValue) ?? -1
                let state = l.anim.switchIndex.isMuted ? "已静音（固定默认稿）" : "已启用"
                extra.append("换画通道 switchIndex · " + state + " · 默认稿 " + String(setup))
            }
            if l.hasPointRig { extra.append(StudioPointRig.palette(l,in:p) + " · 单查：检查逐点绑定 " + label(l.name)) }
            extra += StudioWorkspaceReadback.layer(l,at:playhead,expanded:true)
            extra += StudioDynamicsReadback.layer(l,in:p,at:playhead,expanded:true)
            extra += StudioCraftReadback.smart(l,p)
            extra += StudioCraftReadback.scene(l)
            extra += StudioCraftReadback.paints(l)
            if let info = StudioCraftReadback.points(l) { extra.append(info) }
            return title + detail + (extra.isEmpty ? "" : "\n" + extra.joined(separator:"\n")) + "\nX / Y / 旋转关键帧：\(l.anim.x.keys.count) / \(l.anim.y.keys.count) / \(l.anim.rotation.keys.count)"
        default:
            return """
            \(p.duration) 秒 · \(p.frameClock.label) fps · \(p.layers.count) 个图层 · \(p.bones.count) 根骨骼
            动作库 \(p.actionList.count) · 动作引用 \(p.actionInstanceList.count) · 骨架组 \(p.rigSetList.count)
            画格轨 \(p.layers.filter(CelExposure.isTrack).count) · 矢量层 \(p.layers.filter { $0.kind == .vector }.count) · 跟踪源 \(p.layers.filter(MotionTracking.isSequence).count)
            图层组合 \(p.layerCompList.count) · 混音片段 \(p.audioArrangement?.clips.count ?? 0)

            输入「工具清单」查看查询和操作示例。
            """
        }
    }
}
