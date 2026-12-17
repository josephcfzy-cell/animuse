import Foundation

/// Typed, local navigation. This enum cannot carry a path, a script, a sensor
/// sample or an export destination. A model response never opens a tool.
enum StudioTool: String, CaseIterable {
    case desk
    case meshPack = "mesh_package"
    case pointGroup, palette, order, bucket, editPoints, pointRig, outline, localRig, rigidBind, pathFollow, patch, fkFollow, pinRadius, gait, celTable, tracks, sequenceLayers, columns, ripple, lanes, geometry
    case tracker, mixer, rigs, chain, actions, comps, cloth, rigid, spring, subjects, mouth, dials, poses, cels, trace, glb, fbx, fbxArt = "fbx_art", film
    case glbActions = "glb_actions", glbRigActions = "glb_rig_actions"
    case glbMorphs = "glb_morphs", glbMorphActions = "glb_morph_actions"
    case styles
    case master = "film_master"
    case batch, review = "review_desk"
    case media, stereo, face, moho, luaBounce, luaShake, luaOrbit, frames, mesh, cast
    case mohoAction = "moho_action"

    var title: String {
        switch self {
        case .pointGroup: return "点群变形"
        case .palette: return "工程色板"
        case .order: return "形状排序"
        case .bucket: return "矢量填色"
        case .editPoints: return "节点精修"
        case .pointRig: return "逐点绑定"
        case .outline: return "矢量描边"
        case .localRig: return "局部骨架"
        case .rigidBind: return "刚性绑定"
        case .pathFollow: return "沿路径运动"
        case .patch: return "关节补片"
        case .fkFollow: return "骨骼延迟跟随"
        case .pinRadius: return "针骨半径"
        case .gait: return "落脚步态"
        case .celTable: return "逐格摄影表"
        case .tracks: return "制作轨道"
        case .sequenceLayers: return "图层错帧"
        case .columns: return "时间轴键列"
        case .ripple: return "时间线波纹编辑"
        case .lanes: return "专用图层"
        case .geometry: return "几何预设"
        case .tracker: return "运动跟踪"
        case .mixer: return "音频混音"
        case .rigs: return "多套骨架"
        case .chain: return "多骨 IK"
        case .actions: return "动作引用"
        case .comps: return "图层组合"
        case .cloth: return "布面模拟"
        case .rigid: return "刚体模拟"
        case .spring: return "弹性跟随"
        case .subjects: return "主体跟拍"
        case .mouth: return "口型校正"
        case .dials: return "智能拨杆"
        case .poses: return "姿态镜像"
        case .cels: return "曝光表"
        case .trace: return "移位描摹"
        case .glb: return "GLB 交付"
        case .glbActions: return "GLB 动作库"
        case .glbRigActions: return "GLB 骨架动作库"
        case .glbMorphs: return "GLB 形状键"
        case .glbMorphActions: return "GLB 形状键动作库"
        case .fbx: return "FBX 骨架"
        case .fbxArt: return "FBX 贴图动画"
        case .film: return "AI 短片"
        case .styles: return "共享样式库"
        case .desk: return "工作区与快捷键"
        case .master: return "母时间轴"
        case .batch: return "渲染与合片队列"
        case .review: return "协作审片台"
        case .media: return "外部媒体管理"
        case .stereo: return "立体输出"
        case .frames: return "单帧与图像序列"
        case .meshPack: return "OBJ 动画包"
        case .mesh: return "三维模型与 OBJ 导入"
        case .cast: return "多人表演"
        case .face: return "实时面捕"
        case .moho: return "Moho 工程交换"
        case .mohoAction: return "从 Moho 工程提取动作"
        case .luaBounce: return "Lua 脚本工作台 · 弹跳"
        case .luaShake: return "Lua 脚本工作台 · 摇摆"
        case .luaOrbit: return "Lua 脚本工作台 · 环绕"
        }
    }
    enum Focus { case vector, layer, bone, none }
    var focus: Focus {
        switch self {
        case .pointGroup, .palette, .order, .bucket, .editPoints, .pointRig, .outline: return .vector
        case .rigidBind, .pathFollow, .patch: return .layer
        case .fkFollow, .pinRadius: return .bone
        default: return .none
        }
    }
    var explanation: String {
        switch self {
        case .pointGroup, .palette, .order, .bucket, .editPoints, .pointRig, .outline, .localRig, .rigidBind, .pathFollow, .patch, .fkFollow, .pinRadius, .gait, .celTable, .tracks, .sequenceLayers, .columns, .ripple, .lanes, .geometry,
             .tracker, .mixer, .rigs, .chain, .actions, .comps, .cloth, .rigid, .spring, .subjects, .mouth, .dials, .poses, .cels, .trace, .glb, .film:
            return "进入「" + title + "」后可以选择目标并调整参数。打开面板不会改动工程、启动采集或输出文件。"
        case .glbActions, .glbRigActions:
            let detail = self == .glbActions ? "还含图层名和完整贴图，包括遮挡区域及只在动作里出现的画稿。" : "不含贴图，仅图层键的动作不适用。"
            return "确认后在本机生成 GLB，分开保留主时间线与全部本地动作（含未使用的动作和名称），保留骨骼名。" + detail + "保存位置由你选择。"
        case .glbMorphs, .glbMorphActions:
            let detail = self == .glbMorphActions ? "同时附带全部本地动作，包括未使用的动作及名称。" : "仅输出主时间线。"
            return "确认后在本机生成 GLB，包含图层与骨骼名称、完整贴图及适用的形状键（闭合纯色轮廓的逐点动画、智能修形或三角笼贴图；同层多个形状须不透明）。" + detail + "保存位置由你选择。"
        case .fbx: return "确认后在本机生成骨骼和指示网格的 FBX，保留骨骼名，不含原图。保存位置由你选择。"
        case .fbxArt: return "确认后在本机生成 FBX，含图层名、骨骼名和完整贴图（包括遮挡区域）。有遮罩或逐点动画时会简化。保存位置由你选择。"
        case .styles: return "只打开样式库。手动选择样式文件并核对影响范围后才能更新，未自动读取、保存或分享。"
        case .desk: return "只打开设置。布局和按键保存在本机，需核对后应用。"
        case .master: return "打开可编辑镜头、场次和声音的母时间轴。请手动选择外部工程或开始合片；不会自动打开来源或渲染。"
        case .batch: return "只打开渲染队列。请手动选择工程、顺序和格式；不会自动创建任务或写出文件。"
        case .review: return "只打开本机审片台。你可以手动保存快照或预览审片单；对话不会代为提交、审批或发布。"
        case .media: return "只打开本机媒体管理。需要重连时请手动选择文件；不会自动读取外部来源或更新素材。"
        case .stereo: return "只打开立体输出设置。请手动核对左右眼、布局和会聚距离，再决定是否生成，不会自动导出或分享。"
        case .frames: return "仅打开输出设置。手动选择格式和帧范围后再决定是否生成，不会自动导出或分享。"
        case .meshPack: return "选择工程内的模型，核对帧数、材质和嵌入贴图后手动保存 ZIP。"
        case .mesh: return "仅打开模型面板。需要导入时，请手动选择 OBJ 文件；不会读取外部路径。"
        case .cast: return "仅打开多人表演面板。请手动选择演员、绑定与输入；不自动录制、启用设备或导入动作。"
        case .face: return "进入后手动选择输入和绑定。不会自动启用摄像头、麦克风或记录动作。"
        case .moho: return "仅打开交换面板。手动选择文件或准备导出，先看兼容性说明。只支持部分可编辑内容，不会自动读写工程。"
        case .mohoAction: return "只打开本机选择面板。请手选 .moho 或 .mohoproj 和一个普通动作，核对接收目标并确认。不会替换工程、读取外部素材或把源文件发送给模型。不支持独立 .mohoaction / .asaction。"
        case .luaBounce, .luaShake, .luaOrbit:
            let goal = self == .luaShake ? "首根可编辑骨骼的旋转" :
                self == .luaOrbit ? "首个可编辑顶层图层的横纵位移" : "首个可编辑顶层图层的纵向位移"
            return "仅载入内置模板，目标是\(goal)。手动检查、预演后再决定是否应用。不会自动运行脚本。"
        }
    }
    var action: ActionSpec {
        var a = ActionSpec(); a.preset = "studio_tool"; a.shape = rawValue; return a
    }
    static func resolve(_ a: ActionSpec) -> StudioTool? {
        if StudioFrames.decode(a) != nil { return .frames }
        guard a.preset == "studio_tool", let tool = StudioTool(rawValue: a.shape), tool.action == a else { return nil }
        return tool
    }
    private static let names: [String:StudioTool] = [
        "打开共享样式库":.styles, "打开样式库":.styles, "导入样式库":.styles, "导出样式库":.styles, "openstylelibrary":.styles,
        "打开工作区":.desk, "打开快捷键":.desk, "打开工作区设置":.desk, "openworkspace":.desk,
        "打开母时间轴":.master, "打开母片剪辑":.master, "openfilmmaster":.master, "打开moho原件回写":.moho,
        "打开渲染队列":.batch, "打开合片":.batch, "打开合片队列":.batch, "openbatchqueue":.batch,
        "打开审片台":.review, "打开协作审片":.review, "openreviewdesk":.review,
        "导入moho.dat":.moho, "导出moho.dat":.moho, "打开mohoswitch1":.moho,
        "导入mohoswitch1":.moho, "导出mohoswitch1":.moho, "导入口型切换表":.moho, "导出口型切换表":.moho,
        "打开立体输出":.stereo, "打开立体导出":.stereo, "打开双眼输出":.stereo, "openstereodelivery":.stereo,
        "打开媒体管理":.media, "重连外部媒体":.media, "重新关联媒体":.media, "openportablemedia":.media,
        "打开单帧与图像序列":.frames, "打开图像序列导出":.frames, "openframedelivery":.frames,
        "打开glb":.glb, "导出glb":.glb, "打开glb交付":.glb,
        "导出glb动作库":.glbActions, "导出glb贴图动作库":.glbActions, "exportglbactions":.glbActions,
        "导出glb骨架动作库":.glbRigActions, "exportglbrigactions":.glbRigActions,
        "导出glb矢量形状键":.glbMorphs, "导出glb形状键":.glbMorphs, "导出glb网格变形":.glbMorphs, "exportglbmorphs":.glbMorphs,
        "导出glb矢量形状键动作库":.glbMorphActions, "导出glb形状键动作库":.glbMorphActions, "导出glb变形动作库":.glbMorphActions, "exportglbmorphactions":.glbMorphActions,
        "打开fbx":.fbx, "导出fbx":.fbx, "打开fbx骨架":.fbx, "导出fbx骨架":.fbx, "导出fbx骨骼动画":.fbx, "exportfbx":.fbx,
        "打开fbx贴图动画":.fbxArt, "导出fbx贴图动画":.fbxArt, "导出带贴图的fbx":.fbxArt, "exporttexturedfbx":.fbxArt,
        "打开obj动画包":.meshPack,"导出obj动画包":.meshPack,
        "打开三维模型":.mesh, "打开obj导入":.mesh, "导入obj":.mesh, "openobjimport":.mesh, "importobj":.mesh,
        "打开多人面捕":.cast, "打开多人表演":.cast, "openlivecast":.cast,
        "打开视频面捕":.face, "打开实时面捕":.face, "打开面捕":.face, "打开面部捕捉":.face, "openfacecapture":.face,
        "打开moho工程交换":.moho, "打开moho交换":.moho, "打开moho导入":.moho, "打开moho导出":.moho, "openmohoexchange":.moho,
        "从moho工程提取动作":.mohoAction, "提取moho工程动作":.mohoAction,
        "打开moho动作提取":.mohoAction, "extractmohoprojectaction":.mohoAction,
        "打开lua脚本工作台":.luaBounce, "打开lua工作台":.luaBounce, "打开lua弹跳":.luaBounce,
        "打开lua摇摆":.luaShake, "打开lua环绕":.luaOrbit,
        "openluaworkbench":.luaBounce, "openluabounce":.luaBounce, "openluashake":.luaShake, "openluaorbit":.luaOrbit
    ]
    // These requests belong to the local file picker even when malformed.
    // A plain question about Moho compatibility is not a file request.
    static func reservesMohoFile(_ text:String) -> Bool {
        let s = text.lowercased().filter { !$0.isWhitespace }
        return s.contains(".asaction") || s.contains(".moho") || s.contains("moho_action") ||
            (s.contains("moho") && (s.contains("提取") || s.contains("extract") ||
             (s.contains("动作") && ["导入","导出","载入","读取"].contains(where:s.contains))))
    }
    static let mohoFileHelp = "请单独发送「打开 Moho 工程交换」或「从 Moho 工程提取动作」，再手动选择 .moho 或 .mohoproj。不读写独立 .mohoaction / .asaction，也不接收路径。"

    static func localPlan(_ prompt: String) -> PlanSpec? {
        if prompt.hasPrefix("打开面板") {
            let key = String(prompt.dropFirst(4)).trimmingCharacters(in:.whitespaces)
            guard let item = Self.allCases.first(where:{ $0.rawValue == key || $0.title == key })
            else { return StudioToolScope.reply("请指定一个完整面板名称，例如「打开面板 运动跟踪」。") }
            var plan = PlanSpec(); plan.actions = [item.action]; return plan
        }
        if let web = StudioWeb.localPlan(prompt) { return web }
        if let movie = StudioProRes.localPlan(prompt) { return movie }
        let raw = prompt.trimmingCharacters(in: .whitespacesAndNewlines.union(CharacterSet(charactersIn:"。！!"))).lowercased()
        let s = raw.filter { !$0.isWhitespace }
        var plan = PlanSpec()
        if let tool = names[s] {
            plan.actions = [tool.action]
            return plan
        }
        if reservesMohoFile(s) {
            plan.reply = mohoFileHelp
            return plan
        }
        if s.contains("glb") {
            plan.reply = "请单独发送「打开 GLB 交付」「导出 GLB 动作库」「导出 GLB 骨架动作库」或「导出 GLB 形状键」，再确认包含的内容。未读取或写入文件。"
            return plan
        }
        if s.contains("fbx") {
            plan.reply = "请单独发送「导出 FBX 骨架」或「导出 FBX 贴图动画」，再确认要包含的内容。未读取或写入文件。"
            return plan
        }
        if s.contains("样式库") && ["导入","导出","读取","写入","打开","保存","分享","上传","同步"].contains(where:s.contains) ||
           s.contains("openstylelibrary") {
            plan.reply = "请单独发送「打开共享样式库」，由你选择文件并确认。没有导入、导出或修改。"
            return plan
        }
        if let desk = StudioDesk.localPlan(prompt) { return desk }
        if ["打开母时间轴","打开母片剪辑","openfilmmaster","导出母片","母片导出","合成母片","母片导入","导入母片"].contains(where:s.contains) {
            plan.reply = "请单独发送「打开母时间轴」，再手动选择镜头来源或发起合片。没有读写文件。"
            return plan
        }
        if ["打开合片","打开渲染队列","openbatchqueue","审片台","协作审片","openreviewdesk","发送审片","上传审片","发布审片","提交审片","通过审片","审批审片","审片服务","审片链接","提交审批","审片凭证","reviewtoken","publishreview","submitreview","approvereview"].contains(where:s.contains) {
            plan.reply = "请单独发送「打开渲染队列」或「打开审片台」。请勿在对话中粘贴密钥。不会自动提交、审批、发布或渲染。"
            return plan
        }
        if ["mohoswitch1","moho.dat","口型切换表"].contains(where:s.contains) {
            plan.reply = "请单独发送「打开 Moho 工程交换」，由你选择文件和切换轨道。"
            return plan
        }
        let output = ["导出","打开","输出","生成","保存","渲染","export","render","open"].contains(where:s.contains)
        if ["打开媒体管理","重连外部媒体","重新关联媒体","openportablemedia","媒体重连","选择外部媒体","打开外部媒体"].contains(where:s.contains) ||
            (output && ["立体输出","立体导出","双眼输出","双目","左右眼","立体相机","立体图","stereo"].contains(where:s.contains)) {
            plan.reply = "请单独发送「打开媒体管理」或「打开立体输出」。只有你可以选择文件或开始输出。"
            return plan
        }
        if let frames = StudioFrames.localPlan(s) { return frames }
        let mesh = s.contains(".obj") || (s.contains("obj") && ["读取","打开","导入","导出","import","export","open"].contains { s.contains($0) })
        if mesh || s.contains("打开三维模型") {
            plan.reply = "请单独发送「打开 OBJ 导入」，再手动选择模型文件。"
            return plan
        }
        // Guard the command vocabulary even when it is misspelled, negated,
        // contains code / paths, or is mixed with edits. Do not call a provider.
        let scriptAction = ["脚本工作台","运行脚本","执行脚本","加载脚本","打开脚本","导入脚本"].contains { s.contains($0) }
        let fileOrScript = s.contains("lua") || scriptAction || s.contains(".moho") ||
            (s.contains("moho") && ["导入","导出","打开","交换","读取","写入","保存","import","export","open"].contains { s.contains($0) })
        let sensor = ["多人面捕","打开多人表演","openlivecast","实时面捕","打开面捕","采集面捕","录制面捕","面部捕捉","摄像头","麦克风","facecapture","webcam","microphone"].contains { s.contains($0) }
        guard fileOrScript || sensor else { return nil }
        plan.reply = "请单独发送「打开实时面捕」「打开多人表演」「打开 Moho 工程交换」或「打开 Lua 脚本工作台」。对话不执行代码，不会读取文件或启用设备。"
        return plan
    }
}
