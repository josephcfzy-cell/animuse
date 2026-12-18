import Foundation

/// One guide for the native picker and read-only inspector. An action is
/// always a draft. External handoffs never become steps of a document macro.
struct StudioWorkflow: Identifiable {
    let id:String
    // The old comparison topics are search aliases, not promises about the
    // example. Both the picker and inspection display the actual operation.
    private let topic:String
    let title:String
    let prompt:String
    let note:String
    let separate:[String]
    let edit:StudioBatchEdit?
    init(_ id:String,_ topic:String,_ first:String,_ tip:String,_ next:String = "",edit:StudioBatchEdit? = nil,
         display:String? = nil, more:[String] = []) {
        self.id = id; self.topic = topic; prompt = first; note = tip; self.edit = edit
        title = display ?? edit?.title ?? topic
        separate = (next.isEmpty ? [] : [next]) + more
    }

    // Historical feature terms may be requested to learn the boundary.
    // Never fuzzy-match an edit, a path, or a panel command in chat.
    private var aliases:[String] {
        switch id {
        case "S10": return ["虚拟摄像头","多人表演"]
        case "O15": return ["独立进程","命令行渲染","批渲染清单"]
        case "W06": return ["双向无损","Moho 工程交换","Moho 动作提取"]
        default: return []
        }
    }

    static func lookup(_ key:String) -> String? {
        guard !key.isEmpty, key.utf8.count <= 256 else { return nil }
        let rows = all.filter { row in
            ([row.id,row.title,row.topic] + row.aliases).contains { $0.caseInsensitiveCompare(key) == .orderedSame }
        }
        return rows.count == 1 ? rows.first?.id : nil
    }

    func matches(_ filter:String) -> Bool {
        let words = [id,title,topic,prompt] + aliases + separate
        return filter.isEmpty || words.contains { $0.localizedCaseInsensitiveContains(filter) }
    }

    func context(in p:Project) -> String? {
        switch id {
        case "W06":
            return p.mohoOrigin == nil
                ? "当前工程没有 Moho 原件记录。仍可改画布底色，不能据此回写原件副本。"
                : "当前工程已记录 Moho 原件。还需重选同一原件并通过逐项检查。"
        case "S10":
            return "当前工程有 \(p.actionInstanceList.count) 个动作实例。"
        default: return nil
        }
    }
    static let all:[StudioWorkflow] = [
        .init("D04","点群缩放、旋转、斜切与透视",StudioBatchEdit.bend.example,"优先使用独立的线稿，确认新增节点后再绑定。",edit:.bend),
        .init("D09","逐点颜色、宽度曲线和随机线宽",StudioBatchEdit.ink.example,"沿锚点间距分配宽度和颜色，已有笔触键仍参与播放。",edit:.ink),
        .init("D10","图形笔、橡皮、笔刷纹理与分类",StudioBatchEdit.stamp.example,"深色模式用预乘灰度估算墨量，透明度模式直接取覆盖率。",edit:.stamp),
        .init("D15","填色桶：连接、补缝、可见层描摹、重着色",StudioBatchEdit.paint.example,"重着色时每个种子应落在不同区域。",edit:.paint),
        .init("D19","形状实时布尔、软融合与空心描边",StudioBatchEdit.seam.example,"先设置形状布尔运算，再添加融合动画。",edit:.seam),
        .init("R04","目标骨动画及重定目标",StudioBatchEdit.blend.example,"需已配置长链和两个独立来源，输出目标位置键。",edit:.blend),
        .init("R05","骨骼重设父级动画、跳过 IK",StudioBatchEdit.parent.example,"用独立道具试验不同父级，避免出现循环。",edit:.parent),
        .init("R06","针骨、偏移绑定、连笔建链",StudioBatchEdit.pins.example,"在静止局部坐标中放针，可继续用移动针骨命令。",edit:.pins),
        .init("R10","自定义三角网格及四边形变形",StudioBatchEdit.cage.example,"编号从零开始，网格尺寸必须与原笼一致。",edit:.cage),
        .init("R13","智能骨骼驱动其他属性",StudioBatchEdit.effect.example,"每帧从原工程姿态取世界角。通道已有同帧键时停止。",edit:.effect),
        .init("R17","骨骼惯性、风、地面、互碰","刚体碰撞 星 0到36帧 风0 重力600 反弹0.2 摩擦0.5 圆:1:90:0 滚动","使用圆心轴点，滚动会增加旋转通道。",display:"圆形刚体碰撞与滚动"),
        .init("R18","布料和撕裂","布面烘焙 红绸 0到47帧 6x4 钉0,6 缝3 定帧12 断5 风0 重力240 外拉380 刚度0.5 阻尼3 地面0 逐针2帧","需无描边矩形，按间隔从下缘逐针断开。",display:"布面烘焙与断针"),
        .init("R19","单图、分件图自动搭骨架",StudioBatchEdit.alphaRig.example,"需带透明背景的单独人物图，识别后检查肢体与蒙皮。",edit:.alphaRig),
        .init("L09","蒙版及裁剪",StudioBatchEdit.matte.example,"同一个矢量或图片源追加到多个目标栈。",edit:.matte),
        .init("L13","专用骨骼层、音频层、视频层、注记层与 3D 层",StudioBatchEdit.stagger.example,"先建立两条以上有时间段的专用层。","检查专用层",edit:.stagger,display:"专用层错帧"),
        .init("L17","外部媒体实时重载、跨机器源路径",StudioBatchEdit.reuse.example,"先查可复用的媒体编号。只补登记，刷新仍需用户选取并核对。","检查来源冲突",edit:.reuse,display:"同源媒体登记"),
        .init("L19","分层 Photoshop 导入",StudioBatchEdit.plates.example,"从检查结果读取批次和源层号。保存本地组合，原 PSD 和当前显隐保持不变。","检查来源冲突",edit:.plates,display:"已导入 PSD 的显隐组合"),
        .init("L21","动态 SVG 转轨道","导入动态SVG","声明式平移或透明度可用 paced 模式。选择文件后核对轨道。","检查矢量层",display:"动态 SVG 导入"),
        .init("L22","视频导入参考与图片序列",StudioBatchEdit.stagger.example,"可错开多条静音影片。成对声画须单独用保调重剪。","保调音画重剪 1 源4到20帧 放到24帧 倒放125%",edit:.stagger,display:"静音影片错帧与声画重剪"),
        .init("L23","视频/序列运动跟踪与人脸骨架重建","多点跟踪 序列 0.2,0.3+0.5,0.7+0.8,0.3+0.35,0.6 到 星 剔除单点","特征点须在同一平面，失配会终止写入。","检查跟踪源",display:"平面多点跟踪"),
        .init("T06","推帧、缩放时间、插入空档",StudioBatchEdit.ramp.example,"只改目标层普通变换和透明度键时间，不改音频。",edit:.ramp),
        .init("C02","摄影机滚转、俯仰、偏航与环绕",StudioBatchEdit.orbit.example,"相机路径绑定工程，网格投影需要更新取样。","三维投影 盒 工程镜头 0.24",edit:.orbit,display:"立体运镜与投影取样"),
        .init("C06","焦点转移、景深",StudioBatchEdit.orbit.example,"焦距采用米，按屈光度线性过渡。先开启物理景深检查焦面。","三维投影 盒 网格景深 开启",edit:.orbit,display:"立体运镜与焦点转移"),
        .init("C07","二维图层转成立体几何、挤出、物体导入","新建三维投影 牌 拉伸 源 星 深度 0.3","先选闭合轮廓。OBJ 导入需要本机选择。","打开面板 三维模型与 OBJ 导入",display:"闭合轮廓拉伸与 OBJ 导入"),
        .init("C10","多视图、立体左右眼与轨道视窗","立体相机 基线64 会聚10 棋盘","会聚单位米，基线单位毫米。分别检查双眼。","打开面板 立体输出",display:"立体相机与双眼输出"),
        .init("C12","真实快门运动模糊、全片胶片颗粒","摄影快门 180度 采样8 颗粒0.15 种子23 相位0 三角","离线渲染时按每个采样时刻求姿态，长镜头先测负载。","检查工程负载",display:"快门采样与胶片颗粒"),
        .init("S10","实时多角色录制、分层回放和虚拟摄像头",StudioBatchEdit.balance.example,"示例只调现有动作实例的播放强度，保留片段和录制数据。多人表演面板需手动选择演员、绑定与输入，不自动录制，也不提供系统虚拟摄像头。","打开面板 多人表演",edit:.balance,display:"本机表演混合与选角",more:["检查多人排练"]),
        .init("O07","独立 SVG、SVG 序列、变宽笔触导出","导出 SVG 序列 0 到 12 帧","根据实际帧范围预检可编辑矢量和变宽笔触。","打开面板 单帧与图像序列",display:"SVG 序列导出预检"),
        .init("O09","EXR 读写、浮点与色彩空间选择","导出 EXR ACEScg PIZ 范围0到12帧","先核对 HDR 底片、通道精度和色彩空间。","检查工程负载",display:"EXR 序列导出预检"),
        .init("O10","PNG 色彩配置、跨设备管理","导出 PNG P3 16位 范围0到12帧","核对透明度、位深和目标 ICC 配置。","检查工程负载",display:"PNG 色彩与位深预检"),
        .init("O11","立体、广播制式和分通道渲染","打开面板 立体输出","核对左右眼顺序、广播制式和通道拆分。","立体相机 基线64 会聚10 逐行",display:"立体输出与双眼设置"),
        .init("O12","OBJ、glTF、FBX 与引擎资产","打开面板 OBJ 动画包","OBJ 逐帧包可保留材质。「导出 GLB 动作库」或「导出 GLB 骨架动作库」可同时交付主时间线与独立动作；闭合纯色轮廓的逐点动画、智能修形或三角笼贴图可用「导出 GLB 形状键动作库」。发送「导出 FBX 骨架」或「导出 FBX 贴图动画」可单独交付骨骼与蒙皮。","打开面板 GLB 交付",display:"OBJ 动画包与模型交付"),
        .init("O15","批量图像、独立进程、命令行渲染","生成批渲染清单 0到23帧 静音 每12帧 附加tiff16","示例仅预检并生成本地清单：第 0–23 帧分两段，静音 MP4 附 TIFF16。须另行确认才能在本机渲染；不会自动排队、启动独立进程或调用命令行。","打开面板 渲染与合片队列",display:"分段批渲染清单与本机交付",more:["检查工程负载"]),
        .init("O16","渲染缓存与硬件加速","检查工程负载","离屏图层估算不代表帧率。用「设置预览帧缓存 100帧」启用本窗口播放缓存，「检查预览帧缓存」查实际复用次数。","检查渲染缓存",display:"工程负载估算与预览缓存"),
        .init("W06","原生 .moho 项目双向无损交接","画布底色 #204060","示例仅修改当前工程底色，不读写文件。原件副本只回写兼容字段，受拓扑、依赖和时基限制，不保证无损往返。可另发「调整层序 层名 置顶；延长片长 264帧」，或逐帧移动兼容的矢量锚点与控制柄。先检查原件，再到交换面板核对副本。提取普通动作是另一项操作，须手选工程、动作和映射并确认。","打开面板 Moho 工程交换",display:"画布底色与 .moho 副本回写",more:["检查Moho原件","从 Moho 工程提取动作"]),
        .init("W07","素材模板及角色向导","导入图片","没有内置角色、服装或场景模板。角色和布景请导入图片、SVG 或 PSD 后绑骨，或让已配置的云端模型绘制原创分层矢量。",display:"原创角色与布景入口",more:["Agent：画一个原创角色，按身体部件分层并自动绑骨","在对话的「更多」菜单选择「选角与预演」"]),
        .init("W08","多人库、权限、在线协作和审片版本",StudioBatchEdit.notes.example,"示例只在当前工程写入定帧意见。提交和审批须在审片台确认，不会自动共享文件或更改他人权限。","打开面板 协作审片台",edit:.notes,display:"本地定帧意见与审片台"),
        .init("W10","用户脚本、工具扩展及自动化","制作流程：细分弯曲 星 0 横 25 6；沿线笔压 星 0 2,7,2 #2145C0 #EB6454","可保存并复用本机指令，发送前核对目标。Lua 需另行审核。","打开面板 Lua 脚本工作台 · 弹跳",display:"本机编辑流程与脚本预审"),
    ]
    static func answer(_ code:String,in p:Project) -> String {
        if let row = all.first(where:{ $0.id == code }) {
            var lines = [row.id+" · "+row.title,row.note]
            if let status = row.context(in:p) { lines.append(status) }
            if let edit = row.edit {
                lines.append(edit.rawValue + " · " + edit.info.fields)
                if let reason = edit.missing(in:p) { lines.append("尚缺条件 · " + reason) }
            }
            lines.append("示例  " + row.prompt)
            for step in row.separate { lines.append("单独操作  " + step) }
            return lines.joined(separator:"\n")
        }
        return "输入「检查制作流程 R06」或「检查制作流程 多人表演」查看范围和示例。\n" + all.map { $0.id + " " + $0.title }.joined(separator:"\n")
    }

    /// Only whitelisted, typed native edits may enter a stored workflow.
    /// Resolve each clause and compare to the complete checked batch. This
    /// prevents a partial parse or a quoted compound command from being run.
    static func parse(_ raw:String) -> PlanSpec? {
        guard raw.hasPrefix("制作流程") else { return nil }
        let no = StudioToolScope.reply("流程未执行。请用「制作流程：」开头，以分号分隔 1–8 条完整的工程编辑指令。检查、面板、脚本、文件和导出请分开发送。")
        guard raw.hasPrefix("制作流程：") || raw.hasPrefix("制作流程:"), raw.utf8.count <= 2048 else { return no }
        let body = String(raw.dropFirst(5)).trimmingCharacters(in:.whitespacesAndNewlines)
        let clauses = body.components(separatedBy:CharacterSet(charactersIn:";；\n"))
        guard (1...8).contains(clauses.count) else { return no }
        var batch = PlanSpec()
        for clause in clauses {
            let text = clause.trimmingCharacters(in:.whitespaces)
            guard !text.isEmpty, !text.hasPrefix("制作流程"), let step = StudioPhrases.plan(text),
                  step.actions.count == 1, !step.clearFirst, let a = step.actions.first,
                  let op = StudioRegistry.byID[a.preset], op.valid(a),
                  StudioActions.checkedModelPlan(step,prompt:text).actions == step.actions else { return no }
            batch.actions.append(a)
        }
        guard StudioBridge.allowed(batch), let combined = StudioPhrases.plan(body), combined.actions == batch.actions,
              StudioActions.checkedModelPlan(batch,prompt:body).actions == batch.actions else { return no }
        batch.title = "制作流程 · \(clauses.count) 步"
        return batch
    }
}
