import Foundation

extension StudioRenderPlan {
    static func recipe(_ a:ActionSpec, in p:Project) throws -> MovieBatchPlan {
        guard valid(a), a.shape == "batch" else { throw MovieBatchPlan.Problem.badRequest }
        if a.text == "svg" && p.camera.exposure?.active == true {
            throw FrameDeliveryProblem.unsupported("快门合成或胶片颗粒")
        }
        var plan = try MovieBatchPlan(project:p,first:Int(a.from),last:Int(a.to),scale:1,audio:a.hint == "sound")
        plan.chunk = Int(a.value); plan.companion = a.text
        return plan
    }

    static func answer(_ a:ActionSpec, in p:Project, at time:Double) throws -> String {
        guard valid(a) else { throw MovieBatchPlan.Problem.badRequest }
        if a.shape == "batch" { return try recipe(a,in:p).manifest() }
        let frames = try FrameDeliveryRecipe.frameCount(p)
        guard time.isFinite, (0...p.duration).contains(time) else { throw FrameDeliveryProblem.range }
        let at = min(frames - 1, Int(floor(time * p.frameRate + 1e-7)))
        let window = ShotTextureWindow(project:p)
        let renderable = p.layers.filter(\.isRenderable).count
        let pinned = window?.pinned.count ?? renderable
        let shapes = p.layers.reduce(0) { $0 + ($1.art?.shapes.count ?? 0) }
        let maskSources = Set(p.layers.flatMap { $0.maskStencils.map(\.source) }).union(GroupCompositeEdit.memberSourceIDs(in:p))
        let counts = "图层 \(p.layers.count) · 可绘制 \(renderable) · 形状 \(shapes) · 骨骼 \(p.bones.count) · 工程引用 \(p.linkedSceneList.count)"
        let timeline = "帧钟 \(p.frameClock.label) · 总帧 \(frames) · 当前帧 \(at)"
        let policy = "离屏纹理：固定 \(pinned) · 按需 \(renderable - pinned) · 蒙版源 \(maskSources.count)"
        var particles = 0
        let scoped = try CompositeMaskGraph.plan(p).particleLayers
        for layer in p.layers where layer.kind == .particle {
            guard let ps = layer.particle else { throw FrameDeliveryProblem.unsupported("该粒子设置") }
            let fixed = ps.scatterPoints?.count ?? 0
            let burst = scoped.contains(layer.id) && fixed > 0 ? fixed : ps.count
            guard (0...65_535).contains(burst), fixed <= 65_535 else {
                throw FrameDeliveryProblem.unsupported("该粒子设置")
            }
            particles += max(burst,fixed)
            guard particles <= 100_000 else { throw FrameDeliveryProblem.unsupported("超过十万个粒子") }
        }
        // The inspection runs on the local editor actor. Bound aggregate work,
        // including particle synthesis, instead of traversing a feature film.
        let weight = max(1,p.layers.count + p.bones.count * 2 + particles + shapes)
        let n = a.shape == "cache" ? 1 : min(frames,24,max(1,12_000 / weight))
        var positions:Set<Int> = [at]
        if n > 1 {
            for i in 0..<n { positions.insert((frames - 1) * i / (n - 1)) }
        }
        var peak = 0, floorCount = Int.max, peakAt = at, current = 0, visible = 0
        // Use the same temporal policy as the renderer. Changes in the set
        // matter even when successive frames contain the same layer count.
        var previous:Set<UUID>?, entered = 0, evicted = 0, peakChurn = 0, changeAt = at
        let allIDs = Set(p.layers.filter(\.isRenderable).map(\.id))
        for frame in positions.sorted() {
            try Task.checkCancellation()
            let pose = Pose(project:p,time:p.frameClock.seconds(frame))
            let ids = window?.resident(in:pose) ?? allIDs
            let count = ids.count
            if let previous {
                let add = ids.subtracting(previous).count, remove = previous.subtracting(ids).count
                entered += add; evicted += remove
                if add+remove > peakChurn { peakChurn = add+remove; changeAt = frame }
            }
            previous = ids
            if frame == at { current = count; visible = p.layers.filter(pose.isVisible).count }
            if count > peak { peak = count; peakAt = frame }
            floorCount = min(floorCount,count)
        }
        var lines = [counts,timeline,policy,"当前帧：需驻留 \(current) · 无须驻留 \(renderable - current) · 可见 \(visible)"]
        if a.shape == "load" {
            lines.append("抽样 \(positions.count) 帧：驻留范围 \(floorCount)–\(peak) · 抽样峰值帧 \(peakAt)")
        }
        if positions.count > 1 {
            lines.append("采样间累计调入 \(entered) 层，移出 \(evicted) 层。最大变动 \(peakChurn) 层，采样终点第 \(changeAt) 帧。")
        }
        if let exposure = p.camera.exposure, exposure.angle > 0 {
            lines.append("快门每帧 \(exposure.samples) 次时域取样，\(exposure.profile?.title ?? "均匀")曲线。")
        }
        lines.append("按离屏渲染器的实际图层选择规则计算；不含临时合成面与变形缓存，不是设备实测显存、峰值内存或速度。")
        return lines.joined(separator:"\n")
    }
}
