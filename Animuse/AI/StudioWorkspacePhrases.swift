import Foundation

extension StudioWorkspace {
    static func matchesVocabulary(_ text: String) -> Bool {
        StudioContinuity.matchesVocabulary(text) || StudioTimeline.matchesVocabulary(text) || StudioSound.matchesVocabulary(text) ||
        StudioPerformance.matchesVocabulary(text) || StudioInk.matchesVocabulary(text) ||
        StudioEditorial.matchesVocabulary(text) || allCases.contains { text.contains($0.title) || text.contains($0.rawValue) } ||
        [rigTakeCommand,rigSpanCommand,rigScalarPasteCommand,rigRelativeCommand,rigStepSpanCommand,rigPointSpanCommand,"散景叶片","制作标签","检查组隔离","检查引用组","检查光阑","检查分段渲染","筛选制作层"].contains(where:text.contains)
    }

    static let examples = """
    检查组隔离、检查光阑、检查制作标注、检查引用组、检查分段渲染、检查Moho兼容性
    检查控制骨标牌；控制骨标牌 头 骨色 #FFA033 标牌 视线
    新建隔离组 灯光 成员 暖光,辉光
    隔离合成 灯光 滤色 0秒 不透明度0.8；隔离合成 灯光 滤色 1秒 不透明度0.3
    隔离合成 灯光 柔光 1秒 保留透明度；恢复穿透 灯光
    光圈键 0秒 2.8 线性；光圈键 2秒 8 缓出；删除光圈键 2秒
    光斑光阑 6片 旋转15 宽高比1.25；恢复高斯散焦
    制作标注 云,星 标签 夜景,前景 色标 蓝色 注释 检查月光交界
    清除制作标注 云,星
    筛选制作层 全部 标签 夜景,前景 色标 蓝色 类型 vector 显隐 可见 搜索 交界
    筛选制作层 任一 标签 夜景,角色 色标 - 类型 - 显隐 不限 搜索 -
    定位引用组 引用 · 主角 1秒 位移24,0 缩放0.8 旋转5 不透明度1
    引用组转本地 引用 · 主角
    新建实时角色引用 小狐狸骨架
    复制角色实例表演 《领舞》 到《替身》 替换私有轨
    粘贴实例轴段 《领舞》 到《替身》 原骨《前臂》 横移 第8帧至第28帧 放到第36帧 保留段外
    相对粘贴实例轴段 《领舞》 到《搭档》 原骨《前臂》 旋转 第8帧至第28帧 放到第36帧 保留段外
    新建实时角色引用 《小狐狸骨架》 命名《小狐狸分身》 1秒 位移90,0 缩放1 旋转0 不透明度1
    角色引用骨骼键 《小狐狸分身》 原骨《前腿》 第24帧 旋转 30
    角色引用骨骼删键 《小狐狸分身》 原骨《前腿》 第24帧 旋转
    角色引用骨骼恢复跟随 《小狐狸分身》 原骨《前腿》 旋转
    角色引用图层键 《小狐狸分身》 原层《围巾》 第24帧 不透明度 0.5
    角色引用图层删键 《小狐狸分身》 原层《围巾》 第24帧 不透明度
    角色引用图层恢复跟随 《小狐狸分身》 原层《围巾》 不透明度
    角色引用显隐键 《小狐狸分身》 原层《围巾》 第24帧 隐藏
    角色引用显隐恢复跟随 《小狐狸分身》 原层《围巾》
    角色引用显隐删键 《小狐狸分身》 原层《围巾》 第24帧
    角色引用换画键 《小狐狸分身》 原层《嘴形》 第24帧 子稿《张嘴》
    角色引用换画恢复跟随 《小狐狸分身》 原层《嘴形》
    角色引用换画删键 《小狐狸分身》 原层《嘴形》 第24帧
    角色引用节点偏移 《小狐狸分身》 原层《围巾》 形状0 锚点1 偏移10,-4
    角色引用节点键 《小狐狸分身》 原层《围巾》 形状0 锚点1 第24帧 偏移10,-4
    角色引用节点键 《小狐狸分身》 原层《围巾》 形状0 入柄1 第12帧 偏移0,-6；第24帧 偏移0,0
    检查角色引用节点 《小狐狸分身》 原层《围巾》 形状0 出柄1 第12帧
    角色引用节点删键 《小狐狸分身》 原层《围巾》 形状0 锚点1 第24帧
    角色引用节点恢复跟随 《小狐狸分身》 原层《围巾》 形状0 锚点1
    检查角色引用节点 《小狐狸分身》 原层《围巾》 第24帧 第1页
    检查角色引用节点 《小狐狸分身》 原层《围巾》 形状0 锚点1 第24帧
    吸附图层 云,星 1秒 grid16
    吸附节点 云 1秒 形状0 命令1 锚点 grid16；吸附节点 云 1秒 形状0 命令1 入柄 angle15
    延长片长 1440帧；分段恢复 10秒；清除分段恢复
    """

    static let rigCommand = "新建实时角色引用"
    static let rigTakeCommand = "复制角色实例表演"
    static let rigSpanCommand = "移植角色实例轴"
    static let rigRelativeCommand = "相对粘贴实例轴段"
    static let rigRelativeHelp = "例如「相对粘贴实例轴段 《领舞》 到《搭档》 原骨《前臂》 旋转 第8帧至第28帧 放到第36帧 保留段外」。同源图层用「原层《围巾》」。位移、旋转和图层不透明度按变化量；横向缩放、纵向缩放按倍率。双轴位移或双轴缩放一次粘贴两轴。各轴起止实键需匹配变化量或倍率。跨原稿限同名同层级简单 FK 骨架。"
    static let rigScalarPasteCommand = "粘贴实例轴段"
    static let rigScalarPasteHelp = "例如「粘贴实例轴段 《领舞》 到《替身》 原骨《前臂》 横移 第8帧至第28帧 放到第36帧 保留段外」。同源同私有轴，两端各有对应的同值实键。只替换段内，不能用插值代替实键，也可用原层与不透明度。"
    static let rigStepSpanCommand = "粘贴实例阶跃"
    static let rigPointSpanCommand = "粘贴实例节点段"
    static let rigPointSpanHelp = "例如「粘贴实例节点段 《领舞》 到《替身》 原层《围巾》 形状0 出柄1 第12帧至第60帧 放到第12帧 对齐端点」。选同源同一节点/柄，双方端点已有相同偏移。移到不同起帧要求原稿两段时钟均为线性。"
    static let rigStepSpanHelp = "例如「粘贴实例阶跃 《领舞》 到《替身》 原层《嘴形》 换画 第12帧至第15帧 放到第48帧 保留段外」。同源且双方需有同层私有轨，可只粘一帧。显隐和换画分开。"
    static let rigSpanHelp = "例如「移植角色实例轴 《领舞》 到《替身》 原骨《前臂》 横移 第12帧至第36帧 放到第48帧 替换此轴」。先有私有轨，同源，目标段需在片长内。只替换接收的同一轴，段外保持端点。也可用原层与不透明度。"
    static let rigTakeHelp = "例如「复制角色实例表演 《领舞》 到《替身》 替换私有轨」。两个现有实例必须跟随同一原稿，领舞须有私有轨。替换只在确认后发生，不复制摆放。"
    static let rigScalarDeleteHelp = "例如「角色引用骨骼删键 《分身》 原骨《前腿》 第24帧 旋转」或「角色引用图层删键 《分身》 原层《围巾》 第24帧 不透明度」。帧号从 0 起，须有精确落在该帧的私有键。最后一键删除后该轴恢复跟随。非整帧键请在实例轨面板按原键删除，重名请填写 UUID。"
    static let rigSteppedTools = allCases.filter { $0.rigStepKind != nil }
    static let rigEditCommands = [rigCommand,rigTakeCommand,rigSpanCommand,rigScalarPasteCommand,rigRelativeCommand,rigStepSpanCommand,rigPointSpanCommand] +
        allCases.filter { $0 != .rig && $0.alwaysReviewsLiveRig }.map(\.title)
    static let rigPointTools = allCases.filter(\.isRigPointEdit)
    static let rigPointHelp = "例如「角色引用节点键 《分身》 原层《围巾》 形状0 锚点1 第12帧 偏移10,-4；第24帧 偏移0,0」。每次可为同一点按时间顺序写 1–8 键。形状、路径命令、帧从 0 起；可把锚点换成入柄（二次控制点或三次 C2）、出柄（三次 C1）。「角色引用节点删键」加地址和帧号，只删该帧；「角色引用节点恢复跟随」只加地址，清除该点的全部本地偏移。无键时用「角色引用节点偏移」加地址和偏移设置常量。重名请填 UUID。"

    static let rigPointName = #"\s+形状\s*([0-9]{1,4})\s+(锚点|入柄|出柄)\s*([0-9]{1,4})"#
    static let rigPointRole: [String:PointRef.Role] = ["锚点":.anchor,"入柄":.controlIn,"出柄":.controlOut]
    static func rigPointLabel(_ role:PointRef.Role) -> String {
        switch role {
        case .anchor: return "锚点"
        case .controlIn: return "入柄"
        case .controlOut: return "出柄"
        }
    }
    static let rigStepHelp = "例如「角色引用显隐键 《分身》 原层《围巾》 第24帧 隐藏」或「角色引用换画键 《分身》 原层《嘴形》 第24帧 子稿《张嘴》」。发送「角色引用显隐恢复跟随」或「角色引用换画恢复跟随」加实例和原层，可解除该条局部覆盖。「角色引用显隐删键」或「角色引用换画删键」加第几帧，仅移除该帧的私有键。帧号从 0 开始；子稿须是来源切换层的直接子稿。重名可用本机命令或指定工具填 UUID。"
    static let rigCurveHelp = " 数值后可加「出段 平滑」；可选线性、缓入、缓出、缓入缓出、平滑、保持。仅影响该键到下一键。"
    static let rigLayerHelp = "例如「角色引用图层键 《分身》 原层《围巾》 第24帧 不透明度 0.5」或「角色引用图层恢复跟随 《分身》 原层《围巾》 不透明度」。支持横移、纵移、旋转、横向缩放、纵向缩放、不透明度。帧号从 0 开始，重名请填实例组和原层 UUID。" + rigCurveHelp

    static func rigEditHelp(_ prompt:String, attempted:PlanSpec? = nil) -> String {
        let operations = attempted?.actions.compactMap { StudioWorkspace(rawValue:$0.preset) } ?? []
        if prompt.hasPrefix(rigPointSpanCommand) || attempted?.actions.first?.shape == "paste_point_span" { return rigPointSpanHelp }
        if prompt.hasPrefix(rigStepSpanCommand) || attempted?.actions.first?.shape == "paste_step_span" { return rigStepSpanHelp }
        if prompt.hasPrefix(rigRelativeCommand) || attempted?.actions.first?.shape == "paste_relative_span" { return rigRelativeHelp }
        if prompt.hasPrefix(rigScalarPasteCommand) || attempted?.actions.first?.shape == "paste_scalar_span" { return rigScalarPasteHelp }
        if prompt.hasPrefix(rigSpanCommand) || attempted?.actions.first?.shape == "copy_span" { return rigSpanHelp }
        if prompt.hasPrefix(rigTakeCommand) || attempted?.actions.first?.shape == "copy_take" { return rigTakeHelp }
        if prompt.hasPrefix(rigCommand) || operations.contains(.rig) { return rigCommandHelp }
        if rigPointTools.contains(where:{ prompt.hasPrefix($0.title) || operations.contains($0) }) { return rigPointHelp }
        if rigSteppedTools.contains(where:{ prompt.hasPrefix($0.title) || operations.contains($0) }) { return rigStepHelp }
        if prompt.hasPrefix(rigBoneDelete.title) || prompt.hasPrefix(rigLayerDelete.title) ||
           operations.contains(where:\.isRigScalarDelete) { return rigScalarDeleteHelp }
        if prompt.hasPrefix(rigLayerKey.title) || prompt.hasPrefix(rigLayerFollow.title) ||
           operations.contains(.rigLayerKey) || operations.contains(.rigLayerFollow) { return rigLayerHelp }
        return rigBoneHelp
    }
    static let rigBoneHelp = "例如「角色引用骨骼键 《分身》 原骨《前腿》 第24帧 旋转 30」或「角色引用骨骼恢复跟随 《分身》 原骨《前腿》 旋转」。通道可用旋转、横移、纵移、横向缩放、纵向缩放；时间是从 0 起的绝对帧。重名请填写 UUID。" + rigCurveHelp

    /// These are in-document edits. A quoted name next to “引用” must not
    /// cause the app to request project-library access or forward the literal.
    static func reservesRigRouter(_ input:String) -> Bool {
        if rigEditCommands.contains(where:input.hasPrefix) { return true }
        let wrappers = ["仅用工具", "工具调用", "制作流程", "智能编排"]
        guard wrappers.contains(where:input.hasPrefix) else { return false }
        let selectors = rigEditCommands + allCases.filter(\.alwaysReviewsLiveRig).map(\.rawValue)
        return selectors.contains(where:input.contains)
    }

    static func literalRigPlan(_ text:String) -> PlanSpec? {
        guard rigEditCommands.contains(where:text.hasPrefix), text.utf8.count <= 2048 else { return nil }
        // One literal address, never a list of arbitrary commands. Keep empty
        // clauses so a dropped frame or a trailing separator fails closed.
        let beats = text.hasPrefix(rigPointKey.title) ?
            text.components(separatedBy:CharacterSet(charactersIn:";；")) : [text]
        guard (1...8).contains(beats.count),
              let action = StudioPhrases.workspaceCommand(beats[0].trimmingCharacters(in:.whitespaces)),
              let op = StudioWorkspace(rawValue:action.preset),
              op.alwaysReviewsLiveRig, op.valid(action) else { return nil }
        var plan = PlanSpec()
        plan.title = action.shape == "paste_relative_span" ? rigRelativeCommand :
            (action.shape == "paste_scalar_span" ? rigScalarPasteCommand : op.title)
        plan.actions = [action]
        for beat in beats.dropFirst() {
            let n = #"([+-]?[0-9]{1,7}(?:\.[0-9]{1,10})?)"#
            guard op == .rigPointKey, let m = StudioPhrases.match(
                #"\s*第([0-9]{1,7})帧\s+偏移\s*"# + n + #"\s*[,，]\s*"# + n + #"\s*"#,beat),
                  let frame = Double(m[1]), let x = Double(m[2]), let y = Double(m[3]),
                  let last = plan.actions.last, frame > last.from else { return nil }
            var next = action
            next.from = frame; next.x = x; next.y = y
            guard op.valid(next) else { return nil }
            plan.actions.append(next)
        }
        return plan
    }
    static let rigCommandHelp = "发送「新建实时角色引用 小狐狸骨架」。可用来源 UUID，或写「新建实时角色引用 《小狐狸骨架》 命名《分身》 1秒 位移90,0 缩放1 旋转0 不透明度1」。修改只在审阅后应用。"

    static func colorName(_ token:String) -> String? {
        if token == "-" || token == "none" || token == "无" { return "none" }
        return LayerProduction.Color.allCases.first { $0.rawValue == token || $0.title == token }?.rawValue
    }

    /// Search text is part of the local request. Always require an explicit
    /// placeholder for each unused field so a typo cannot silently widen a filter.
    static func query(_ input:String) -> LayerMetadataEdit.Query? {
        guard StudioSuite.validName(input), let m = StudioPhrases.match(
            #"(全部|任一)\s+标签\s+(.{1,256}?)\s+色标\s+(\S{1,12})\s+类型\s+(\S{1,16})\s+显隐\s+(可见|隐藏|不限)\s+搜索\s+(.{1,200})"#, input
        ), let tags = tags(m[2] == "-" ? "" : m[2]), let color = colorName(m[3]) else { return nil }
        let kind = LayerKind(rawValue:m[4])
        guard kind != nil || m[4] == "-" else { return nil }
        return .init(text:m[6] == "-" ? "" : m[6],tags:tags,matchAll:m[1] == "全部",
                     color:LayerProduction.Color(rawValue:color),kind:kind,
                     visibility:m[5] == "可见" ? .visible : m[5] == "隐藏" ? .hidden : .any)
    }
}

extension StudioPhrases {
    static func workspaceCommand(_ source: String) -> ActionSpec? {
        guard StudioWorkspace.matchesVocabulary(source) else { return nil }
        var a = ActionSpec()
        // Real imported references are named “引用 · NAME”; spaces and the
        // middle dot are intentional. Ordinary filenames and path separators
        // are not an alternate way to address sources.
        let target = #"\s+([^/\\;；]{1,160}?)"#
        let n = #"([+-]?[0-9]{1,7}(?:\.[0-9]{1,10})?)"#
        let pair = n + #"\s*[,，]\s*"# + n
        let at = #"\s+"# + n + #"\s*秒"#
        func number(_ token:String) -> Double { Double(token) ?? .nan }
        for op in [StudioWorkspace.gaussian,.whole] where source == op.title {
            a.preset = op.rawValue; a.target = op == .whole ? "project" : "camera"; return a
        }
        for op in [StudioWorkspace.erase,.local,.pass] where source.hasPrefix(op.title) {
            if let m = match(op.title + target,source) {
                a.preset = op.rawValue; a.target = m[1]; return a
            }
        }
        if let m = match("控制骨标牌" + target + #"\s+骨色\s+(#[A-Fa-f0-9]{6})\s+标牌\s+(.{1,40})"#,source) {
            a.preset = "bone_label"; a.target = m[1]; a.color = m[2]; a.text = m[3] == "-" ? "" : m[3]; return a
        }
        if let m = match("新建隔离组" + target + #"\s+成员\s+(.{1,1024})"#,source) {
            a.preset = "group_create"; a.target = m[1]; a.switchTo = m[2]; return a
        }
        if let m = match(#"隔离合成"# + target + #"\s+(\S{1,28})"# + at + #"\s+(?:保留透明度|不透明度\s*"# + n + ")",source) {
            guard let mode = BlendMode.allCases.first(where: { $0.rawValue == m[2] || $0.displayName == m[2] }) else { return nil }
            a.preset = "group_composite"; a.target = m[1]; a.shape = mode.rawValue; a.from = number(m[3])
            a.opacity = m[4].isEmpty ? -1 : number(m[4])
            if !m[4].isEmpty && a.opacity < 0 { return nil }
            return a
        }
        if let m = match("光圈键" + at + #"\s+(?:f/)?"# + n + #"\s+([A-Za-z]{1,24}|线性|缓入|缓出|缓入缓出)"#,source) {
            a.preset = "aperture_key"; a.target = "camera"; a.from = number(m[1]); a.value = number(m[2])
            a.ease = ["线性":"linear","缓入":"easeIn","缓出":"easeOut","缓入缓出":"easeInOut"][m[3]] ?? m[3]
            return a
        }
        if let m = match("删除光圈键" + at,source) {
            a.preset = "aperture_remove"; a.target = "camera"; a.from = number(m[1]); return a
        }
        let optical = #"(?:光斑光阑|散景叶片)\s+([0-9]{1,2})片\s+旋转\s*"# + n + #"(?:°|度)?\s+宽高比\s*"# + n
        if let m = match(optical,source) {
            a.preset = "depth_iris"; a.target = "camera"; a.value = number(m[1]); a.rotate = number(m[2]); a.scaleX = number(m[3]); return a
        }
        let placement = "定位引用组" + target + at + #"\s+位移\s*"# + pair
        let appearance = #"\s+缩放\s*"# + n + #"\s+旋转\s*"# + n + #"(?:°|度)?\s+不透明度\s*"# + n
        if let tool = StudioWorkspace.rigPointTools.first(where:{ source.hasPrefix($0.title) }) {
            let address = #"\s+《([^《》/\\;；\n\r]{1,160})》\s+原(?:图)?层\s*《([^《》/\\;；\n\r]{1,160})》"#
            let frame = tool.hasRigPointFrame ? #"\s+第([0-9]{1,7})帧"# : ""
            let withOffset = tool == .rigPointOffset || tool == .rigPointKey
            let suffix = withOffset ? #"\s+偏移\s*"# + pair : ""
            guard let m = match(tool.title + address + StudioWorkspace.rigPointName + frame + suffix,source),
                  let role = StudioWorkspace.rigPointRole[m[4]] else { return nil }
            a.preset=tool.rawValue; a.target=m[1]; a.switchTo=m[2]
            a.to=number(m[3]); a.value=number(m[5]); a.shape = role == .anchor ? "" : role.rawValue
            if tool.hasRigPointFrame { a.from=number(m[6]) }
            if withOffset {
                let i = tool.hasRigPointFrame ? 7 : 6
                a.x=number(m[i]); a.y=number(m[i+1])
            }
            return a
        }
        if let tool = StudioWorkspace.rigSteppedTools.first(where:{ source.hasPrefix($0.title) }) {
            let address = #"\s+《([^《》/\\;；\n\r]{1,160})》\s+原(?:图)?层\s*《([^《》/\\;；\n\r]{1,160})》"#
            let frame = #"\s+第([0-9]{1,7})帧"#
            let suffix: String
            switch tool {
            case .rigVisibilityKey: suffix = frame + #"\s+(显示|隐藏|show|hide)"#
            case .rigDrawingKey: suffix = frame + #"\s+子稿\s*《([^《》/\\;；\n\r]{1,160})》"#
            case .rigVisibilityDelete,.rigDrawingDelete: suffix = frame
            default: suffix = ""
            }
            guard let m = match(tool.title + address + suffix,source) else { return nil }
            a.preset = tool.rawValue; a.target = m[1]; a.switchTo = m[2]
            if tool.hasRigStepFrame { a.from = number(m[3]) }
            if tool == .rigVisibilityKey { a.shape = ["显示","show"].contains(m[4].lowercased()) ? "show" : "hide" }
            if tool == .rigDrawingKey { a.text = m[4] }
            return a
        }
        if let scalar = StudioWorkspace.allCases.first(where:{ $0.rigScalarKind != nil && source.hasPrefix($0.title) }) {
            let layerOverride = scalar.rigScalarKind == "layer"
            let wrapper = #"\s+《([^《》/\\;；\n\r]{1,160})》"#
            let original = (layerOverride ? #"\s+原(?:图)?层"# : #"\s+原骨"#) + #"\s*《([^《》/\\;；\n\r]{1,160})》"#
            let axis = #"\s+(旋转|横移|纵移|横向缩放|纵向缩放|rotation|x|y|scaleX|scaleY"# +
                (layerOverride ? "|不透明度|opacity)" : ")")
            func code(_ axis:String) -> String {
                let labels = ["旋转":"rotation","横移":"x","纵移":"y","横向缩放":"scaleX","纵向缩放":"scaleY","不透明度":"opacity"]
                if let raw = labels[axis] { return raw }
                return LayerProperty.allCases.first { $0.rawValue.lowercased() == axis.lowercased() }?.rawValue ?? ""
            }
            if scalar.isRigScalarDelete {
                guard let m = match(scalar.title + wrapper + original + #"\s+第([0-9]{1,7})帧"# + axis,source) else { return nil }
                a.preset = scalar.rawValue; a.target = m[1]; a.switchTo = m[2]
                a.from = number(m[3]); a.shape = code(m[4]); return a
            }
            let key:StudioWorkspace = layerOverride ? .rigLayerKey : .rigBoneKey
            let follow:StudioWorkspace = layerOverride ? .rigLayerFollow : .rigBoneFollow
            let curve = #"(?:\s+出段\s*(线性|缓入缓出|缓入|缓出|平滑|保持))?"#
            if let m = match(key.title + wrapper + original + #"\s+第([0-9]{1,7})帧"# + axis + #"\s+"# + n + curve,source) {
                if !m[6].isEmpty {
                    guard let e = LinkedScene.rigInterpolations.first(where:{ LinkedScene.rigInterpolationTitle($0) == m[6] })
                    else { return nil }
                    a.hint = e.rawValue
                }
                a.preset = key.rawValue
                a.target = m[1]; a.switchTo = m[2]; a.from = number(m[3])
                a.shape = code(m[4]); a.value = number(m[5]); return a
            }
            if let m = match(follow.title + wrapper + original + axis,source) {
                a.preset = follow.rawValue
                a.target = m[1]; a.switchTo = m[2]; a.shape = code(m[3]); return a
            }
            return nil
        }
        if source.hasPrefix(StudioWorkspace.rigPointSpanCommand) {
            let name = #"《([^《》/\\;；\n\r]{1,160})》"#
            let frames = #"\s+第([0-9]{1,7})帧\s*至\s*第([0-9]{1,7})帧\s+放到第([0-9]{1,7})帧\s+对齐端点"#
            guard let m = match(StudioWorkspace.rigPointSpanCommand + #"\s+"# + name + #"\s+到\s*"# + name +
                                #"\s+原层\s*"# + name + StudioWorkspace.rigPointName + frames,source),
                  let role = StudioWorkspace.rigPointRole[m[5]], let shape = Int(m[4]), let command = Int(m[6])
            else { return nil }
            a.preset = StudioWorkspace.rig.rawValue; a.shape = "paste_point_span"
            a.target = m[1].trimmingCharacters(in:.whitespaces); a.switchTo = m[2].trimmingCharacters(in:.whitespaces)
            a.text = m[3].trimmingCharacters(in:.whitespaces); a.hint = "\(shape):\(command):\(role.rawValue)"
            a.from = number(m[7]); a.to = number(m[8]); a.value = number(m[9])
            return a
        }
        if source.hasPrefix(StudioWorkspace.rigStepSpanCommand) {
            let name = #"《([^《》/\\;；\n\r]{1,160})》"#
            let frames = #"\s+第([0-9]{1,7})帧\s*至\s*第([0-9]{1,7})帧\s+放到第([0-9]{1,7})帧\s+保留段外"#
            guard let m = match(StudioWorkspace.rigStepSpanCommand + #"\s+"# + name + #"\s+到\s*"# + name +
                                #"\s+原层\s*"# + name + #"\s+(显隐|换画)"# + frames,source) else { return nil }
            a.preset = StudioWorkspace.rig.rawValue; a.shape = "paste_step_span"
            a.target = m[1].trimmingCharacters(in:.whitespaces); a.switchTo = m[2].trimmingCharacters(in:.whitespaces)
            a.text = m[3].trimmingCharacters(in:.whitespaces)
            a.hint = m[4] == "显隐" ? "visibility" : "drawing"
            a.from = number(m[5]); a.to = number(m[6]); a.value = number(m[7])
            return a
        }
        let relative = source.hasPrefix(StudioWorkspace.rigRelativeCommand)
        let pasteScalar = relative || source.hasPrefix(StudioWorkspace.rigScalarPasteCommand)
        if pasteScalar || source.hasPrefix(StudioWorkspace.rigSpanCommand) {
            let command = relative ? StudioWorkspace.rigRelativeCommand :
                (pasteScalar ? StudioWorkspace.rigScalarPasteCommand : StudioWorkspace.rigSpanCommand)
            let name = #"《([^《》/\\;；\n\r]{1,160})》"#
            let axis = #"(旋转|横移|纵移|横向缩放|纵向缩放|不透明度|双轴位移|双轴缩放)"#
            let frames = #"\s+第([0-9]{1,7})帧\s*至\s*第([0-9]{1,7})帧\s+放到第([0-9]{1,7})帧\s+"# +
                (pasteScalar ? "保留段外" : "替换此轴")
            guard let m = match(command + #"\s+"# + name + #"\s+到\s*"# + name +
                                #"\s+原(骨|层)\s*"# + name + #"\s+"# + axis + frames,source) else { return nil }
            let labels = ["旋转":"rotation","横移":"x","纵移":"y","横向缩放":"scaleX","纵向缩放":"scaleY","不透明度":"opacity",
                          "双轴位移":"xy","双轴缩放":"scaleXY"]
            guard let key = labels[m[5]],
                  !m[5].hasPrefix("双轴") || relative else { return nil }
            a.preset = StudioWorkspace.rig.rawValue
            a.shape = relative ? "paste_relative_span" : (pasteScalar ? "paste_scalar_span" : "copy_span")
            a.target = m[1].trimmingCharacters(in:.whitespaces); a.switchTo = m[2].trimmingCharacters(in:.whitespaces)
            a.text = m[4].trimmingCharacters(in:.whitespaces)
            a.hint = (m[3] == "骨" ? "bone." : "layer.") + key
            a.from = number(m[6]); a.to = number(m[7]); a.value = number(m[8])
            return a
        }
        if source.hasPrefix(StudioWorkspace.rigTakeCommand) {
            let name = #"《([^《》/\\;；\n\r]{1,160})》"#
            guard let m = match(StudioWorkspace.rigTakeCommand + #"\s+"# + name + #"\s+到\s*"# + name + #"\s+替换私有轨"#,source)
            else { return nil }
            a.preset = StudioWorkspace.rig.rawValue
            a.shape = "copy_take"; a.target = m[1].trimmingCharacters(in:.whitespaces)
            a.switchTo = m[2].trimmingCharacters(in:.whitespaces)
            return a
        }
        if source.hasPrefix(StudioWorkspace.rigCommand) {
            let address = #"\s+《([^《》/\\;；\n\r]{1,160})》"#
            let alias = #"(?:\s+命名\s*《([^《》/\\;；\n\r]{1,64})》)?"#
            let positioned = "(?:" + at + #"\s+位移\s*"# + pair + appearance + ")?"
            a.preset = StudioWorkspace.rig.rawValue
            if let m = match(StudioWorkspace.rigCommand + address + alias + positioned,source) {
                a.target = m[1].trimmingCharacters(in:.whitespaces); a.text = m[2].trimmingCharacters(in:.whitespaces)
                guard !a.target.isEmpty, m[2].isEmpty || !a.text.isEmpty else { return nil }
                if !m[3].isEmpty {
                    a.shape = "place"; a.from = number(m[3]); a.x = number(m[4]); a.y = number(m[5])
                    a.scaleX = number(m[6]); a.rotate = number(m[7]); a.opacity = number(m[8])
                }
                return a
            }
            if let m = match(StudioWorkspace.rigCommand + #"\s+([^《》/\\;；\n\r]{1,160})"#,source) {
                let name = m[1].trimmingCharacters(in:.whitespaces)
                guard !name.contains(" 位移"), !name.contains(" 命名"), !name.contains(" 缩放"),
                      !name.contains(" 旋转"), !name.contains(" 不透明度") else { return nil }
                a.target = name; return a
            }
            return nil
        }
        if let m = match(placement + appearance,source) {
            a.preset = "link_place"; a.target = m[1]; a.from = number(m[2]); a.x = number(m[3]); a.y = number(m[4])
            a.scaleX = number(m[5]); a.rotate = number(m[6]); a.opacity = number(m[7]); return a
        }
        let knot = #"\s+形状\s*([0-9]{1,4})\s+命令\s*([0-9]{1,4})\s+(锚点|入柄|出柄|anchor|controlIn|controlOut)"#
        if let m = match("吸附节点" + target + at + knot + #"\s+(grid8|grid16|grid32|angle15|angle45|grid16Angle45)(?:\s+仅([XY]))?"#,source) {
            a.preset = "point_snap"; a.target = m[1]; a.from = number(m[2]); a.to = number(m[3]); a.value = number(m[4])
            a.shape = ["锚点":"anchor","入柄":"controlIn","出柄":"controlOut"][m[5]] ?? m[5]
            a.switchTo = m[6]; a.text = m[7].lowercased(); return a
        }
        if let m = match(#"吸附图层\s+(.{1,512}?)"# + at + #"\s+([A-Za-z0-9]{1,24})"#,source) {
            a.preset = "layer_snap"; a.target = m[1]; a.from = number(m[2]); a.shape = m[3]; return a
        }
        if let m = match(#"延长片长\s+([0-9]{1,6})\s*帧"#,source) {
            a.preset = "extend_reel"; a.target = "project"; a.value = number(m[1]); return a
        }
        if let m = match(#"分段恢复\s+([0-9]{1,3})\s*秒"#,source) {
            a.preset = "render_checkpoint"; a.target = "project"; a.value = number(m[1]); return a
        }
        if let m = match(#"制作标注\s+(.{1,512}?)\s+标签\s+(.{1,512}?)\s+色标\s+(\S{1,12})\s+注释\s+(.{1,1000})"#,source),
           let color = StudioWorkspace.colorName(m[3]) {
            a.preset = "layer_metadata"; a.target = m[1]; a.switchTo = m[2] == "-" ? "" : m[2]
            a.shape = color; a.text = m[4] == "-" ? "" : m[4]; return a
        }
        return nil
    }
}
