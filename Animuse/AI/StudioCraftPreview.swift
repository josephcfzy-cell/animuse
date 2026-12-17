import Foundation

extension StudioCraft {
    static func previewTime(_ a: ActionSpec, in p: Project) -> Double? {
        guard let op = StudioCraft(rawValue:a.preset) else { return nil }
        let time: Double
        switch op {
        case .subject,.removeSubject: time = (a.from + a.to)/2
        case .ripple: time = (a.from + max(a.value,0)/2) / max(1,p.frameRate)
        case .capture,.driver: time = a.from
        case .paintEdge: time = a.x
        case .key,.removeKey: time = a.to
        case .vertex,.removeVertex:
            guard let layer = StudioActions.exactLayer(a.target,in:p), let mesh = layer.meshStage else { return nil }
            let local = a.value / Double(max(1,mesh.fps))
            if let play = layer.stageLane?.playback, let span = layer.stageLane?.span, let period = layer.stagePeriod {
                var delta = local - play.offset
                if delta < 0 && play.loop { delta += period }
                guard delta >= 0, play.rate > 0, span.start + delta/play.rate < span.end else { return span.start }
                time = span.start + delta/play.rate
            } else { time = local }
        default: return nil
        }
        return min(p.duration,max(time,0))
    }

    func detail(_ a: ActionSpec, result: String) -> String {
        let index = Int(exactly:a.from) ?? 0, vertex = Int(exactly:a.to) ?? 0
        switch self {
        case .subject:
            return "\(result) · \(a.shape == "pan" ? "平移跟拍" : "自动构图") \(a.switchTo) · 留边 \(a.size) · 预判 \(a.x)s · 平滑 \(a.y)s · 过渡 \(a.value)"
        case .removeSubject: return "删除 \(result) 的跟拍设置；保留基础相机键"
        case .lens:
            let finite = a.shape == "pupil" ? " · \(Int(a.x)) 叶 · \(a.rotate)° · 宽高比 \(a.y)" : ""
            return "启用多平面 · \(a.from) mm · f/\(a.to) · 感光面宽 \(a.value) mm" + finite
        case .legacy: return "只清除物理镜头参数，保留当前多平面模式、焦点和图层距离"
        case .ripple: return result + " · 不会自动发布混音"
        case .addMesh: return "加入来自 \(a.switchTo) 的静态副本 · 共 \(result) 对象，共用深度 · 保留原图层"
        case .changeMesh:
            if a.shape == "blend" { return "对象 \(index) · " + (a.value == 1 ? "启用半透明深度混合" : "关闭深度混合并重置不透明度") }
            if a.shape == "opacity" { return "对象 \(index) · 启用半透明深度混合，不透明度 → \(a.value)" }
            return (index == -1 ? "场景相机" : "对象 \(index)") + " · \(a.shape) → \(a.value) · 重建投影"
        case .tintMesh: return "对象 \(index) · \(a.color) · 重建投影"
        case .removeMesh: return "仅移除对象 \(index) 和该对象全部顶点键；后续编号前移 · 剩余 \(result) 个对象"
        case .map: return "对象 \(index) · 从工程内 \(a.switchTo) 复制像素，沿用面片或 OBJ 的 UV，无坐标时自动盒式展开；不读取外部文件"
        case .unmap: return "移除对象 \(index) 的贴图，保留原素材图层"
        case .vertex,.removeVertex:
            let prefix = "对象 \(index) · 顶点 \(vertex) · 模型源帧 \(Int(exactly:a.value) ?? 0)"
            return prefix + (self == .vertex ? " · 局部偏移 (\(a.x), \(a.y), \(a.moveX))" : " · 只删除此键，保留顶点")
        case .record:
            let mode = a.shape == "new" ? "新建" : "沿用"
            return "动作「\(a.target)」→ \(mode)「\(a.switchTo)」0° 至 \(a.rotate)° · \(result) · 保留原动作和时间键，增量随拨杆叠加"
        case .driver: return "\(a.from)s · 驱动角 \(a.rotate)° · \(a.ease)；更新现有旋转轨"
        case .shape,.capture:
            let info = self == .capture ? "采样 \(a.text) @ \(a.from)s" : "节点号,dx,dy：\n" + String(a.text.prefix(320)) + (a.text.count > 320 ? "…" : "")
            return "驱动骨 \(a.switchTo) · \(a.rotate)° · 强度 \(a.value) · \(a.ease) · \(info)"
        case .removeShape: return "只移除 \(a.switchTo) 在 \(a.rotate)° 的修形；保留原稿"
        case .channel:
            if let enabled = Self.turnMode(a) {
                let label = enabled ? "开启整圈，270° 读取 −90°；暂停 .moho 交换" : "关闭整圈，回到正负分支末档保持"
                return "图层 \(a.target) · \(a.shape) ← \(a.switchTo) · \(label)；所有档位和时间键不变"
            }
            if a.shape == SmartProperty.layerVisibility.rawValue {
                let mode = a.value == 0 ? "隐藏" : "跟随原显隐"
                return "图层 \(a.target) · 驱动骨 \(a.switchTo) · 到达 \(a.rotate)° → \(mode) · 保持至同侧下一档，不改透明度"
            }
            if let optic = SmartProperty(rawValue:a.shape)?.optic {
                return "驱动骨 \(a.switchTo) · \(a.rotate)° · 相机\(optic.title) (\(a.shape)) 叠加 \(a.value)\(optic.unit) · \(a.ease) · 保留镜头键" + (result == "ok" ? "" : " · " + result)
            }
            if let name = SmartProperty(rawValue:a.shape)?.paintTitle {
                let address = Self.paintScope(a.text).map { $0.label + " · " } ?? "整层"
                return "驱动骨 \(a.switchTo) · \(a.rotate)° · \(address)\(name) (\(a.shape)) 增量 \(a.value) · \(a.ease) · 不改共享样式"
            }
            return "驱动骨 \(a.switchTo) · \(a.rotate)° · \(a.shape) 叠加 \(a.value) · \(a.ease)"
        case .removeChannel:
            if a.shape == SmartProperty.layerVisibility.rawValue {
                return "图层 \(a.target) · 仅移除 \(a.switchTo) 在 \(a.rotate)° 的显隐开关；保留原显隐键和透明度"
            }
            let scope = Self.paintScope(a.text).map { $0.label + " · " } ?? ""
            return "只移除 \(a.switchTo) → \(scope)\(a.shape) 在 \(a.rotate)° 的增量"
        case .styleNew: return "\(a.target) · \(a.text) · 仅存入工程样式库"
        case .styleUpdate: return "\(a.target) · \(a.text) · 同步所有关联属性（含隐藏图层）· \(result)"
        case .styleRename: return "\(a.target) → \(a.switchTo) · 保留全部引用"
        case .styleDelete: return "删除 \(a.target)，保留所有画稿当前值 · \(result)"
        case .styleCapture,.styleLink,.styleDetach:
            let keys = StyleChannel.label(Self.styleChannels(a.text) ?? [])
            let scope = a.shape == "matches" ? "本工程所有匹配项（含隐藏图层，跳过已关联属性）" : "仅此形状"
            return "\(a.target) · 形状 \(index) · \(a.switchTo) · \(keys) · \(scope) · \(result)"
        case .paintEdge:
            let task = a.shape == "insert" ? "在色标 \(vertex) 后插入" : "移动色标 \(vertex) 所在组"
            let when = a.shape == "key" ? "写帧 \(a.x)s" : "基准"
            return "形状 \(index) · \(a.switchTo) · \(when) · \(task) → \(a.value) · 同步 \(result) 个形状（含隐藏图层）"
        case .paint,.key:
            let kind = a.shape == "radial" ? "径向 · 半径 \(a.size)" : "线性"
            let frame = self == .key ? "\(a.to)s" : "基准"
            return "形状 \(index) · \(a.switchTo) · \(frame) · 共影响 \(result) 个形状\n\(kind) · (\(a.x),\(a.y)) → (\(a.moveX),\(a.moveY))\n" + a.text
        case .link: return "形状 \(index) 关联 \(a.switchTo)，替换本形状原渐变；之后有 \(result) 个形状同步变化"
        case .detach: return "形状 \(index) 独立编辑，保留渐变和已有色标帧"
        case .removeKey: return "形状 \(index) 的渐变 · 删除 \(a.to)s 处的键，共影响 \(result) 个形状"
        case .clearPaint: return "仅清除形状 \(index) 的渐变及动画，恢复底色；其余形状不变"
        }
    }
}
