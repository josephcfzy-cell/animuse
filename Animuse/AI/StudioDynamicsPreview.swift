import Foundation

extension StudioDynamics {
    static func previewTime(_ a: ActionSpec, in p: Project) -> Double? {
        guard let kind = Self(rawValue:a.preset) else { return nil }
        let time: Double
        switch kind {
        case .cloth:
            guard let settings = Arguments(kind,a)?.clothSettings else { return nil }
            let anchor = settings.trigger == .frame ? Int(settings.threshold) : settings.first
            time = p.frameClock.seconds((anchor+settings.last+1)/2)
        case .transition:
            guard Arguments(kind,a) != nil else { return nil }
            time = p.frameClock.seconds(Int(a.value))
        case .support:
            guard Arguments(kind,a) != nil else { return nil }
            time = p.frameClock.seconds((min(Int(a.from),Int(a.x))+max(Int(a.to),Int(a.y)))/2)
        case .handoff:
            guard Arguments(kind,a) != nil else { return nil }
            time = p.frameClock.seconds(Int(a.from))
        case .rigid,.spring,.holdFrames,.plant:
            guard let params = Arguments(kind,a) else { return nil }
            time = p.frameClock.seconds(params.springGusts.first?.stop ?? ((Int(a.from) + Int(a.to))/2))
        case .easeGroup:
            time = (a.from + a.to)*0.5
            if SegmentMotion.Mode(rawValue:a.shape) != nil || a.shape == "clearRebound",
               let deck = p.curveGroups?.first(where:{ $0.name == a.target }) {
                for lane in CurveStudio.restore(deck,in:p).lanes {
                    guard let keys = lane.row.track(in:p)?.keys,
                          let index = keys.firstIndex(where:{ $0.time >= a.from && $0.time <= a.to }) else { continue }
                    let start = keys[index].time
                    let end = index+1 < keys.count ? keys[index+1].time : p.duration
                    let phase = a.shape == "customElastic" ? (a.hint == "reverse" ? 0.8 : 0.2) : 0.37
                    return min(p.duration,start+(end-start)*phase)
                }
            }
        case .follow,.handles,.values,.view: time = (a.from + a.to) * 0.5
        case .transform: time = a.from + a.x + (a.to-a.from) * a.y * 0.5
        case .progress,.editFollow,.dropProgress,.cage,.dropCageKey: time = a.from
        case .reflect:
            guard Arguments(kind,a) != nil else { return nil }
            time = a.hint == "singleFrame" ? p.frameClock.seconds(Int(a.from)) : a.from
        case .cycle,.stopCycle:
            guard let instance = placement(a.target,in:p) else { return nil }
            time = (instance.start + instance.end) * 0.5
        default: return nil
        }
        return max(0,min(time,p.duration))
    }

    func detail(_ a: ActionSpec, result: String) -> String {
        let i = Int(exactly:a.from) ?? 0, v = Int(exactly:a.value) ?? 0
        let window = "\(a.from)–\(a.to)s"
        switch self {
        case .cloth:
            guard let s = Arguments(self,a)?.clothSettings else { return result }
            let obstacle = a.switchTo.isEmpty ? "无" : a.switchTo
            let release = s.trigger == .none ? "保持缝合" : "\(s.trigger.title) \(s.threshold) · 下沿断 \(s.depth) 点"
            return """
            \(a.target) · \(s.first)–\(s.last) 帧 · \(result)
            \(s.columns)×\(s.rows) 格 · 钉 \(a.text) · 缝列 \(s.seam) · \(release)
            风 \(s.wind) · 重力 \(s.gravity) · 外拉 \(s.pull) · 刚度 \(s.stiffness) · 阻尼 \(s.damping) · 地面 \(s.floorY) · 圆障 \(obstacle)
            \(s.releaseInterval == 0 ? "同时释放" : "逐针间隔 \(s.releaseInterval) 帧") · 将原画稿细分为三角面，写入节点动画，不是实时约束。请先检查裂口与花纹。
            """
        case .spring:
            return "\(a.switchTo) → \(a.target) · \(i)–\(Int(exactly:a.to) ?? 0) 帧 · \(result)\n错帧 \(a.rotate) · 增益 \(a.intensity) · 质量 \(a.value) · 刚度 \(a.stiffness) · 阻尼比 \(a.moveY) · 风 \(a.x) · 重力 \(a.y)\n以起点为基准，写入普通键；结束后保持末帧，不建立实时约束。"
        case .rigid:
            guard let args = Arguments(self,a) else { return result }
            let rows = zip(args.names,args.colliders).map { name, body in
                let motion = body.mass == 0 ? "固定" : "质量 \(body.mass) · 初速 \(body.velocity.x),\(body.velocity.y)"
                return "\(name) · \(body.proxy.title) · \(motion)" +
                    (body.explicitSpin ? " · 初始角速度 \(body.spin)°/s" : "")
            }
            return (["\(i)–\(Int(exactly:a.to) ?? 0) 帧 · \(result)",
                     "风 \(a.x) · 重力 \(a.y) · 反弹 \(a.value) · 摩擦 \(a.moveX) · \(a.hint == "roll" ? "圆体/旋转矩形角动力学" : "仅平移") · 边界 \(args.rigidBoundary.title) · 结束后保持末帧"] + rows).joined(separator:"\n")
        case .follow,.editFollow:
            let mode = ["tangent":"沿切线","fixed":"保持方向","bend":"随路径弯曲"][a.shape] ?? a.shape
            return "\(result)\n引导 \(a.switchTo) · 形状 \(v) · \(mode) · 偏角 \(a.rotate)° · 法向 \(a.moveY) px · 保留原位移轨"
        case .progress,.unmask,.removeGroup,.stopCycle: return result
        case .dropProgress: return "仅移除 \(a.from)s 进度键，保留路径约束"
        case .unfollow: return "解除整段实时沿径和全部进度键；保留引导路径及普通位移键"
        case .mask:
            let layers = Arguments(self,a)?.mattes.map {
                "\($0.operation.label) \($0.name) · \($0.inverted ? "反相" : "正常") · 强度 \($0.opacity)"
            } ?? []
            return ([result] + layers).joined(separator:"\n")
        case .cage:
            let link = a.shape == "keep" ? "保留绑定" : a.shape == "bind" ? "全片绑定 \(a.switchTo)" : "全片解绑此点"
            let mode = a.hold == 1 ? "保持" : a.ease
            return "\(a.from)s · \(Int(exactly:a.x) ?? 0)×\(Int(exactly:a.y) ?? 0) 格 · 点 \(v) 偏移 (\(a.moveX),\(a.moveY)) px · \(mode)\n\(link) · \(result)"
        case .dropCageKey: return "\(a.from)s · 删除该时刻所有控制点的网格帧 · 保留 \(result)"
        case .removeCage: return "移除整张变形网格、绑点和所有网格关键帧；保留原画稿"
        case .split: return "面 \(i) · 重心参数 (\(a.x),\(a.y)) · 全帧细分 · \(result)"
        case .flip: return "点 \(i)–\(Int(exactly:a.to) ?? 0) · 全帧替换共享对角线 · \(result)"
        case .rebind: return "点 \(i) 的原始位置 → (\(a.x),\(a.y)) px · 保留各帧偏移 · \(result)"
        case .curves: return "\(result)\n\(a.switchTo)"
        case .transform:
            if a.shape == "removeRedundant" { return "\(window) · 清理无标签线性静止内部键，连续标量曲线不变\n\(result)" }
            if a.shape == "smoothValues" { return "\(window) · 数值平滑强度 \(a.moveX) · 保留键时刻与首尾键\n\(result)" }
            if a.shape == "snapFrames" { return "\(window) · 吸附最近项目整帧，保留值与关键帧 ID；冲突整批拒绝\n\(result)" }
            return "\(window) · 时间 ×\(a.y) 再移 \(a.x)s · 数值 ×\(a.moveX) 再加 \(a.moveY)\n\(result)"
        case .handles: return "\(window) · 出发键贝塞尔手柄 (\(a.x),\(a.y))、(\(a.moveX),\(a.moveY))\n\(result)"
        case .easeGroup:
            let detail:String
            switch SegmentMotion.Mode(rawValue:a.shape) {
            case .neighborSmooth: detail = "邻键平滑 · 使用相邻时值计算切线"
            case .customBounce: detail = "自定义弹跳 \(v) 次 · 高度比 \(a.x)"
            case .customElastic: detail = "自定义弹性 · 幅度 \(a.value) · " + (a.hint == "reverse" ? "反向" : "正向")
            case nil where a.shape == "clearRebound": detail = "移除自定义弹跳或弹性 · 恢复原曲线"
            case .stagger:
                detail = a.value == 1 ? "取消阶梯错动 · 恢复原曲线" : "阶梯错动 \(v) 级 · 等分原曲段时间，不增加关键帧"
            case .rangeCycle: detail = "回指循环 \(a.x)–\(a.y)s · 直到下一键或片尾"
            case .customNoise: detail = "自定义噪声 · 幅度 \(a.x) · \(a.y) Hz · 种子 \(Int(exactly:a.value) ?? 0)"
            default: detail = a.shape
            }
            return "\(window) · 出发键 \(detail)\n\(result)"
        case .transition:
            if a.shape == "rotationGroup" {
                return "\(a.target),\(a.switchTo) · F\(Int(a.from))–\(Int(a.to)) · 接缝 F\(Int(a.value)) · 角步 \(a.x)° · 角速差 \(a.y)°/s · 限角 \(a.size)°\n"+result
            }
            let feet = a.shape == "plantedRoot" ? " · 双脚 "+a.text+","+a.switchTo+" 锁地 \(a.moveX) px" : ""
            return "\(a.target) · F\(Int(a.from))–\(Int(a.to)) · 接缝 F\(Int(a.value)) · 位移 \(a.x) px · 速度差 \(a.y) px/s · 限移 \(a.size) px"+feet+"\n"+result
        case .support: return "\(a.target) · 左 \(a.text) F\(Int(a.from))–\(Int(a.to)) · 右 \(a.switchTo) F\(Int(a.x))–\(Int(a.y)) · 地面 \(a.floorY) · 半宽 \(a.size) · 容差 \(a.value) · 最大修正 \(a.moveX) px"+(a.shape == "contactSupport" ? " · 脚限移 \(a.moveY) px" : "")+"\n"+result
        case .handoff: return "\(a.target) · \(a.text) → \(a.switchTo) · F\(Int(a.from)) · 双方容差 \(a.value) px · 世界矩阵保持\n"+result
        case .plant:
            let mode = a.shape == "gaitDrift" ? "与 "+a.switchTo+" 步态候选漂移修正（地面 \(a.floorY)，地差 \(a.size)，速限 \(a.x)，最短 \(Int(a.hold)) 帧，限移 \(a.moveX)）" : a.shape == "mutualContact" ? "与 "+a.switchTo+" 双向接触（原中点、每端限移 \(a.x) px）" : a.shape == "boneContact" ? "跟随 "+a.switchTo+" 的原骨端" : a.shape == "gripGroup" ? "与 "+a.text+" 联合握持 "+a.switchTo+"（局部接触点 "+a.hint+"）" : a.shape == "plantGroup" ? "与 "+a.text+" 联合锁地（各自原锚点）" : a.shape == "dualGrip" ? "与 "+a.text+" 同步跟随 "+a.switchTo+" 的局部点 (\(a.x),\(a.y)) / (\(a.moveX),\(a.moveY))" :
                a.switchTo.isEmpty ? "锁地" : "跟随 "+a.switchTo+" 的轴心"
            return "\(a.target) · \(mode) · 第 \(Int(a.from))–\(Int(a.to)) 帧 · 容差 \(a.value) px · 仅改独占 IK 手柄，逐帧复检\n"+result
        case .holdFrames: return "从第 \(Int(a.from)) 帧到第 \(Int(a.to)) 帧 · 每 \(Int(a.value)) 帧 · 相位 \(Int(a.x))\n"+result
        case .values: return "\(window) · 所选键均改为 \(a.value)\n\(result)"
        case .view:
            let scale = CurveDeck.Scale(rawValue:a.shape)?.title ?? a.shape
            return "\(window) · \(scale) · 轨道配色 \(a.switchTo) · 仅保存选帧和视图\n\(result)"
        case .cycle: return "\(result) · \(a.value) 倍 · 相位 \(a.from) · \(a.hint == "reverse" ? "反向" : "正向") · 不改动作源"
        case .reflect:
            let sides = StudioSuite.names(a.switchTo)
            let pairs = stride(from:1,to:sides.count,by:2).map { "\(sides[$0-1]) / \(sides[$0])" }
            let axis = PoseReflectEdit.Axis(rawValue:a.text) ?? .bindVertical
            let scope = a.hint == "singleFrame" ? "第 \(i) 帧（从 0 起）· \(axis.title)镜像骨骼两端，相邻帧加保护键" : "\(a.from)s · 以根骨局部坐标镜像，写入变换键"
            return "\(scope) · \(result)\n" + pairs.joined(separator:"，")
        case .tint: return "\(result)帧 · \(a.color) · 不透明度 \(a.value) · 仅影响编辑器，不写入成片"
        case .resetTint: return "恢复\(result)帧默认颜色与不透明度，保留另一侧；不写入成片"
        }
    }
}
