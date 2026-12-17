import Foundation

/// One guide for the native picker and read-only inspector. An action is
/// always a draft. External handoffs never become steps of a document macro.
struct StudioWorkflow: Identifiable {
    let id:String
    let title:String
    let prompt:String
    let note:String
    let follow:String
    let edit:StudioBatchEdit?
    init(_ id:String,_ name:String,_ first:String,_ tip:String,_ next:String = "",edit:StudioBatchEdit? = nil) {
        self.id = id; title = name; prompt = first; note = tip; follow = next; self.edit = edit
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
        .init("R17","骨骼惯性、风、地面、互碰","刚体碰撞 星 0到36帧 风0 重力600 反弹0.2 摩擦0.5 圆:1:90:0 滚动","使用圆心轴点，滚动会增加旋转通道。"),
        .init("R18","布料和撕裂","布面烘焙 红绸 0到47帧 6x4 钉0,6 缝3 定帧12 断5 风0 重力240 外拉380 刚度0.5 阻尼3 地面0 逐针2帧","需无描边矩形，按间隔从下缘逐针断开。"),
        .init("R19","单图、分件图自动搭骨架",StudioBatchEdit.alphaRig.example,"需带透明背景的单独人物图，识别后检查肢体与蒙皮。",edit:.alphaRig),
        .init("L09","蒙版及裁剪",StudioBatchEdit.matte.example,"同一个矢量或图片源追加到多个目标栈。",edit:.matte),
        .init("L13","专用骨骼层、音频层、视频层、注记层与 3D 层",StudioBatchEdit.stagger.example,"先建立两条以上有时间段的专用层。","检查专用层",edit:.stagger),
        .init("L17","外部媒体实时重载、跨机器源路径",StudioBatchEdit.reuse.example,"先查可复用的媒体编号。只补登记，刷新仍需用户选取并核对。","检查来源冲突",edit:.reuse),
        .init("L19","分层 Photoshop 导入",StudioBatchEdit.plates.example,"从检查结果读取批次和源层号。保存本地组合，原 PSD 和当前显隐保持不变。","检查来源冲突",edit:.plates),
        .init("L21","动态 SVG 转轨道","导入动态SVG","声明式平移或透明度可用 paced 模式。选择文件后核对轨道。","检查矢量层"),
        .init("L22","视频导入参考与图片序列",StudioBatchEdit.stagger.example,"可错开多条静音影片。成对声画须单独用保调重剪。","保调音画重剪 1 源4到20帧 放到24帧 倒放125%",edit:.stagger),
        .init("L23","视频/序列运动跟踪与人脸骨架重建","多点跟踪 序列 0.2,0.3+0.5,0.7+0.8,0.3+0.35,0.6 到 星 剔除单点","特征点须在同一平面，失配会终止写入。","检查跟踪源"),
        .init("T06","推帧、缩放时间、插入空档",StudioBatchEdit.ramp.example,"只改目标层普通变换和透明度键时间，不改音频。",edit:.ramp),
        .init("C02","摄影机滚转、俯仰、偏航与环绕",StudioBatchEdit.orbit.example,"相机路径绑定工程，网格投影需要更新取样。","三维投影 盒 工程镜头 0.24",edit:.orbit),
        .init("C06","焦点转移、景深",StudioBatchEdit.orbit.example,"焦距采用米，按屈光度线性过渡。先开启物理景深检查焦面。","三维投影 盒 网格景深 开启",edit:.orbit),
        .init("C07","二维图层转成立体几何、挤出、物体导入","新建三维投影 牌 拉伸 源 星 深度 0.3","先选闭合轮廓。OBJ 导入需要本机选择。","打开面板 三维模型与 OBJ 导入"),
        .init("C10","多视图、立体左右眼与轨道视窗","立体相机 基线64 会聚10 棋盘","会聚单位米，基线单位毫米。分别检查双眼。","打开面板 立体输出"),
        .init("C12","真实快门运动模糊、全片胶片颗粒","摄影快门 180度 采样8 颗粒0.15 种子23 相位0 三角","离线渲染时按每个采样时刻求姿态，长镜头先测负载。","检查工程负载"),
        .init("S10","实时多角色录制、分层回放和虚拟摄像头",StudioBatchEdit.balance.example,"调节各个动作实例的播放强度，源片段与录制数据不变。","打开面板 多人表演",edit:.balance),
        .init("O07","独立 SVG、SVG 序列、变宽笔触导出","导出 SVG 序列 0 到 12 帧","根据实际帧范围预检可编辑矢量和变宽笔触。","打开面板 单帧与图像序列"),
        .init("O09","EXR 读写、浮点与色彩空间选择","导出 EXR ACEScg PIZ 范围0到12帧","先核对 HDR 底片、通道精度和色彩空间。","检查工程负载"),
        .init("O10","PNG 色彩配置、跨设备管理","导出 PNG P3 16位 范围0到12帧","核对透明度、位深和目标 ICC 配置。","检查工程负载"),
        .init("O11","立体、广播制式和分通道渲染","打开面板 立体输出","核对左右眼顺序、广播制式和通道拆分。","立体相机 基线64 会聚10 逐行"),
        .init("O12","OBJ、glTF、FBX 与引擎资产","打开面板 OBJ 动画包","OBJ 逐帧包可保留材质。「导出 GLB 动作库」或「导出 GLB 骨架动作库」可同时交付主时间线与独立动作；闭合纯色轮廓的逐点动画、智能修形或三角笼贴图可用「导出 GLB 形状键动作库」。发送「导出 FBX 骨架」或「导出 FBX 贴图动画」可单独交付骨骼与蒙皮。","打开面板 GLB 交付"),
        .init("O15","批量图像、独立进程、命令行渲染","生成批渲染清单 0到23帧 静音 每12帧 附加tiff16","仅生成本地清单，启动渲染需要确认。","打开面板 渲染与合片队列"),
        .init("O16","渲染缓存与硬件加速","检查工程负载","离屏图层估算不代表帧率。用「设置预览帧缓存 100帧」启用本窗口播放缓存，「检查预览帧缓存」查实际复用次数。","检查渲染缓存"),
        .init("W06","原生 .moho 项目双向无损交接","画布底色 #204060","可改纯色或透明背景，也可说「调整层序 层名 置顶；延长片长 264帧」。也可按帧移动原生矢量锚点与可表达的控制柄。受原件拓扑、依赖与时基限制。重选原件，在面板核对副本。","打开面板 Moho 工程交换"),
        .init("W07","素材模板及角色向导",StudioBatchEdit.ensemble.example,"按当前画布规划角色站位和色彩，建立合演排练。","打开面板 多人表演",edit:.ensemble),
        .init("W08","多人库、权限、在线协作和审片版本",StudioBatchEdit.notes.example,"仅创建本地定帧意见，提交和审批在审片台确认。","打开面板 协作审片台",edit:.notes),
        .init("W10","用户脚本、工具扩展及自动化","制作流程：细分弯曲 星 0 横 25 6；沿线笔压 星 0 2,7,2 #2145C0 #EB6454","可保存并复用本机指令，发送前核对目标。Lua 需另行审核。","打开面板 Lua 脚本工作台 · 弹跳"),
    ]
    static func answer(_ code:String,in p:Project) -> String {
        if let row = all.first(where:{ $0.id == code }) {
            var lines = [row.id+" · "+row.title,row.note]
            if let edit = row.edit {
                lines.append(edit.rawValue + " · " + edit.info.fields)
                if let reason = edit.missing(in:p) { lines.append("尚缺条件 · " + reason) }
            }
            lines.append("示例  " + row.prompt)
            if !row.follow.isEmpty { lines.append("单独操作  " + row.follow) }
            return lines.joined(separator:"\n")
        }
        return "输入「检查制作流程 R06」查看条件和示例。\n" + all.map { $0.id + " " + $0.title }.joined(separator:"\n")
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
