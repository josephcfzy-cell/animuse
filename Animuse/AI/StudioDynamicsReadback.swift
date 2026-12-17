import Foundation

/// Read only the current document. Keep the full inspection on the host and
/// give the next planning turn bounded, path-free summaries, not media or UUIDs.
enum StudioDynamicsReadback {
    private static func point(_ v: Vec2) -> String { "(\(v.x),\(v.y))" }
    private static func follow(_ l: Layer, in p: Project, sample: PathSample? = nil) -> String? {
        guard let rail = l.pathFollow else { return nil }
        let guide = p.layer(rail.guide).map { StudioDiscovery.label($0.name) } ?? "?"
        let mode = rail.bend ? "bend" : rail.orientation ? "tangent" : "fixed"
        let keys = rail.progress.keys.prefix(16).map { "\($0.time):\($0.value) \($0.easing.rawValue)" }
        var line = "live_follow \(StudioDiscovery.label(l.name)) ← \(guide) shape=\(rail.shape) \(mode) offset=\(rail.offset) normal=\(rail.normal)"
        if let s = sample {
            line += " progress=\(s.progress) distance=\(s.distance)/\(s.length) stage=\(point(s.position)) tangent=\(point(s.direction))"
        }
        return line + " keys=\(rail.progress.keys.count) [\(keys.joined(separator:","))]"
    }

    private static func mask(_ l: Layer, in p: Project) -> String? {
        let entries = l.maskStencils
        guard !entries.isEmpty || l.memberMask != nil else { return nil }
        let names = entries.prefix(MaskStencil.limit).map { e -> String in
            let name = p.layer(e.source).map { StudioDiscovery.label($0.name) } ?? "?"
            return "\(name):\(e.operation.rawValue):\(e.inverted ? "invert" : "normal"):\(e.opacity)"
                + (e.excludeStrokes == true ? ":fill（排除描边）" : "")
                + (e.composited == true ? ":composite（组合成 Alpha）" : "")
                + (e.expandPixel == true ? ":expand（外扩一像素）" : "")
        }
        var summary = names.joined(separator:" → ")
        if let policy = l.memberMask {
            let roles = Dictionary(policy.rules.map { ($0.child,$0) },uniquingKeysWith:{ first,_ in first })
            let children = p.sortedLayers.filter { $0.parentID == l.id }
            let lines = children.prefix(64).map { child -> String in
                let role = roles[child.id]?.title ?? "接收"
                return StudioDiscovery.label(child.name) + ":" + role
            }
            summary += " group_mask_members \(policy.seed.title) · 自下而上 " + lines.joined(separator:" → ")
            if children.count > 64 { summary += " …共\(children.count)层" }
        }
        return "mask_stack \(StudioDiscovery.label(l.name)) · " + summary
    }

    private static func cage(_ l: Layer, in p: Project, at time: Double, expanded: Bool) -> String? {
        guard let mesh = l.warpCage else { return nil }
        let times = mesh.keys.prefix(12).map { "\($0.time):\($0.hold ? "hold" : $0.easing.rawValue)" }
        var text = "cage_key \(StudioDiscovery.label(l.name)) \(mesh.columns)x\(mesh.rows) vertices=\(mesh.rest.count) faces=\(mesh.triangles.count / 3) keys=\(mesh.keys.count) [\(times.joined(separator:","))]"
        text += mesh.isPerspectiveQuad ? " perspectiveQuad" : " affineTriangles"
        guard expanded else { return text }
        if let pose = mesh.sample(at:time) {
            let pins = mesh.rest.indices.prefix(48).compactMap { i -> String? in
                guard pose.controls.indices.contains(i), mesh.bones.indices.contains(i) else { return nil }
                let bone = p.bone(mesh.bones[i]).map { "→" + StudioDiscovery.label($0.name) } ?? ""
                return "\(i):\(point(mesh.rest[i]))+\(point(pose.controls[i] - mesh.rest[i]))\(bone)"
            }
            text += "\n局部原点+偏移 @\(time)s · " + pins.joined(separator:" ")
        }
        let count = min(mesh.triangles.count / 3,48)
        let faces = (0..<count).map { i -> String in
            let v = mesh.triangles
            return "\(i):\(v[3*i]),\(v[3*i+1]),\(v[3*i+2])"
        }
        text += "\n三角面 " + faces.joined(separator:" ")
        if count < mesh.triangles.count / 3 || mesh.rest.count > 48 { text += " …（各最多显示 48 项）" }
        return text
    }

    private static func cycle(_ item: ActionInstance, in p: Project, at time: Double) -> String {
        var status = "action_cycle \(StudioDiscovery.label(item.name)) \(item.start)–\(item.end)s repeats=\(item.repeats)"
        if let c = item.cycle {
            status += " \(c.mode.rawValue) speed=\(c.rate) phase=\(c.phase) reverse=\(c.reverse)"
        } else { status += " legacy" }
        if let clip = p.actionList.first(where: { $0.id == item.clipID }),
           let local = item.localTime(at:time,length:clip.duration) { status += " @\(time)s source=\(local)s" }
        else { status += " inactive" }
        return status
    }

    private static func tint(_ p: Project) -> String {
        let rows = TraceAppearance.Side.allCases.map { side -> String in
            guard let saved = p.traceAppearance?[side], saved.valid else { return "\(side.rawValue)=default" }
            return "\(side.rawValue)=\(saved.color):\(saved.opacity)"
        }
        return "trace_tint · " + rows.joined(separator:" · ") + " · 仅编辑器"
    }

    private static func pose(_ p: Project, at time: Double) -> String {
        let sample = Pose(project:p,time:time)
        let rows = p.bones.prefix(64).compactMap { b -> String? in
            guard let world = sample.boneWorld[b.id] else { return nil }
            let parent = p.bone(b.activeParentID(at:time)).map { StudioDiscovery.label($0.name) } ?? "world"
            return "\(StudioDiscovery.label(b.name)) parent=\(parent) rotationKey=\(b.anim.rotation.value(at:time))° head=\(point(world.translation)) tip=\(point(world.apply(Vec2(b.length,0))))"
        }
        return (["pose_reflect · 骨骼世界姿态 @\(time)s · 最多 64 根，不自动配对"] + rows).joined(separator:"\n")
    }

    private static func cloth(_ l: Layer, at time: Double, expanded: Bool) -> String? {
        guard let q = ClothStage.read(l,at:time) else { return nil }
        let grid = q.layout
        let pins = grid.pins.map(String.init).joined(separator:",")
        var line = "cloth_bake \(StudioDiscovery.label(l.name)) \(grid.columns)x\(grid.rows) pins=\(pins) seam=\(grid.seam) keys=\(q.keys) open=\(q.open) maxGap=\(String(format:"%.3f",q.maxGap))px @\(time)s"
        if expanded {
            line += "\n局部节点 · 从上至下的缝距（px） " + q.gaps.map { String(format:"%.3f",$0) }.joined(separator:",")
            line += "\n钉号为烘焙时设置；开缝按当前节点实测，阈值 0.01 px。"
        }
        return line
    }

    static func layer(_ l: Layer, in p: Project, at time: Double, expanded: Bool) -> [String] {
        [follow(l,in:p), mask(l,in:p), cage(l,in:p,at:time,expanded:expanded), cloth(l,at:time,expanded:expanded)].compactMap { $0 }
    }

    static func hints(_ p: Project, at time: Double) -> [String] {
        var rows = [String]()
        if let l = p.layers.first(where: { $0.pathFollow != nil }), let line = follow(l,in:p) { rows.append(line) }
        if let l = p.layers.first(where: { $0.maskStack != nil || $0.memberMask != nil }), let line = mask(l,in:p) { rows.append(line) }
        if let l = p.layers.first(where: { $0.warpCage != nil }), let line = cage(l,in:p,at:time,expanded:false) { rows.append(line) }
        if let l = p.layers.first(where:{ $0.pointAnimation?.clothLayout != nil }), let line = cloth(l,at:time,expanded:false) { rows.append(line) }
        if let item = p.actionInstanceList.first(where: { $0.cycle != nil }) { rows.append(cycle(item,in:p,at:time)) }
        if p.traceAppearance != nil { rows.append(tint(p)) }
        for group in (p.curveGroups ?? []).prefix(3) {
            rows.append("curve_group \(StudioDiscovery.label(group.name)) \(group.scale.rawValue) tracks=\(group.rows.count) selected=\(group.rows.reduce(0) { $0+$1.keys.count })")
        }
        return rows
    }

    static func answer(_ a: ActionSpec, in p: Project, at time: Double) -> String? {
        guard ["follow","masks","cloth","cages","cycles","trace","curves","pose","bucket"].contains(a.shape) else { return nil }
        guard time.isFinite, time >= 0, time <= p.duration else { return "请将播放头移到片内。" }
        func list(_ lines: [String], _ empty: String) -> String {
            let result = lines.joined(separator:"\n")
            return lines.isEmpty ? empty : String(result.prefix(32_768)) + (result.count > 32_768 ? "\n…已截断" : "")
        }
        switch a.shape {
        case "trace": return tint(p)
        case "curves": return CurveStudio.inspect(p,at:time)
        case "pose": return pose(p,at:time)
        case "cycles": return list(p.actionInstanceList.prefix(64).map { cycle($0,in:p,at:time) },"没有动作实例。")
        case "masks":
            let layers = p.layers.lazy.filter { !$0.maskStencils.isEmpty || $0.memberMask != nil }.prefix(48)
            return list(Array(layers.compactMap { mask($0,in:p) }),"没有图层蒙版。")
        case "cloth":
            let layers = p.layers.lazy.filter { $0.pointAnimation?.clothLayout != nil }.prefix(32)
            return list(Array(layers.compactMap { cloth($0,at:time,expanded:true) }),"没有可测的布面节点帧；布料骨链不含撕裂面。")
        case "cages":
            let layers = p.layers.lazy.filter { $0.warpCage != nil }.prefix(16)
            return list(Array(layers.compactMap { cage($0,in:p,at:time,expanded:true) }),"没有变形网格。")
        case "follow":
            let layers = p.layers.lazy.filter { $0.pathFollow != nil }.prefix(48)
            guard !layers.isEmpty else { return "暂无实时沿径。普通烘焙动画不包含实时路径约束。" }
            let sample = Pose(project:p,time:time)
            let rows = layers.compactMap { follow($0,in:p,sample:sample.pathSamples[$0.id]) }
            return "引导位置和方向 @\(time)s · 不包含图层自身偏移\n" + list(Array(rows),"")
        case "bucket":
            let missing = "未找到唯一可取色的矢量图层或命中纯色。请检查名称和局部内点。"
            guard let l = StudioActions.exactLayer(a.target,in:p) else { return missing }
            var status = ""
            if let art = l.vectorArt(at:time,samplingPaint:false),
               let slot = art.shapes.firstIndex(where:{ $0.bucketRole == .seam }),
               let seam = try? art.bucketSeam(art.shapes.indices.filter { art.shapes[$0].bucketRole == .rim }),
               let view = try? art.resolvingBucketRegions() {
                let state = view.shapes[slot].commands.isEmpty ? "色块暂隐" : "轮廓有效"
                status = String(format:" · 微缝原线填色：首尾 %.3f 局部像素，%@",seam.gap,state)
            }
            guard let sample = try? VectorBucket.sample(layerID:l.id,seed:Vec2(a.x,a.y),time:time,in:p),
                  StudioSuite.color(sample.color,alpha:true) else {
                return status.isEmpty ? missing : "未命中可取色的纯色"+status
            }
            return "vector_bucket \(StudioDiscovery.label(l.name)) @\(time)s · (\(a.x),\(a.y)) · 形状 \(sample.index) · \(sample.color) · 同色 \(sample.matches) 处"+status
        default: return nil
        }
    }
}
