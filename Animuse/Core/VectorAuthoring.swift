import Foundation

/// Source-space edits shared by the precision panel and the reviewed planner.
/// No display paths, raster layers or metadata-only edit proxies. Command
/// indices (including M and Z) are local to the selected shape, zero based.
enum VectorAuthoring {
    enum Link: String, CaseIterable {
        case free, aligned, mirrored
        var title: String {
            switch self { case .free: return "独立"; case .aligned: return "对齐"; case .mirrored: return "镜像" }
        }
    }
    enum Falloff: String, CaseIterable {
        case smooth, linear, circular, constant
        var title: String {
            switch self {
            case .smooth: return "平滑"
            case .linear: return "线性"
            case .circular: return "圆形"
            case .constant: return "等强"
            }
        }
        func weight(_ d: Double) -> Double {
            if d >= 1 { return 0 }
            let x = max(0, 1-d)
            switch self {
            case .smooth: return x*x*(3-2*x)
            case .linear: return x
            case .circular: return sqrt(max(0,1-d*d))
            case .constant: return 1
            }
        }
    }
    enum Direction: String, CaseIterable {
        case auto, forward, reverse
        var title:String {
            switch self { case .auto: return "自动"; case .forward: return "顺向"; case .reverse: return "反向" }
        }
    }
    enum Ends: String, CaseIterable {
        case endStart, endEnd, startStart, startEnd
        var title:String {
            switch self {
            case .endStart: return "尾接头"
            case .endEnd: return "尾接尾"
            case .startStart: return "头接头"
            case .startEnd: return "头接尾"
            }
        }
    }
    enum Operation {
        case morph(reference:UUID, shape:Int, direction:Direction, seam:Int)
        case weld(other:Int, ends:Ends, tolerance:Double)
        case junction(command:Int, other:Int, anchor:Int, tolerance:Double)
        case release(command:Int)
        case visibility(command:Int, hidden:Bool)
        case move(command:Int, role:PointRef.Role, target:Vec2, link:Link)
        case split(command:Int, t:Double)
        case delete(command:Int)
        case curvature(command:Int, amount:Double)
        /// nil retains the whole-shape/cage tool. An empty explicit selection
        /// must never turn into a stroke across the whole drawing.
        case magnet(samples:[Vec2], radius:Double, strength:Double, restore:Bool,
                    falloff:Falloff = .smooth, anchors:[Int]? = nil)
    }
    enum Problem: LocalizedError {
        case input, path, handle, lock, topology, key, radius, complex, stale
        case contour, incompatible, orderedReference, weld, distance, indexed, slicing, junction, labeled, selection
        var errorDescription: String? {
            switch self {
            case .selection: return "请指定同一形状内 1–16 个可见且未联动的锚点。重复闭合点只选一端，不能选 Z、网格或发生开合变化的接缝。"
            case .junction: return "请选择同层不同形状的开放路径锚点，可选线中节点。每组 2–32 笔，每笔一个点；请检查该节点是否已经联动。"
            case .labeled: return "请先在精调路径中解除此笔的联动并恢复隐藏锚点，再重建命令编号。"
            case .contour: return "两个形状的子路径须逐一对应且开闭一致；指定起点只适用于单条闭合参考轮廓。"
            case .incompatible: return "请使用另一矢量形状作参照；只会复制当前秒的局部轮廓。"
            case .orderedReference: return "有笔锋或柔性权重的轮廓需要顺向、起点 0，参考稿须保留同样的命令类型和节点顺序。"
            case .weld: return "请选择相邻、同款、不透明、无填色的单条开放描边。闭合自身请用尾接头并保留至少三段。"
            case .distance: return "基准或某一节点帧的端点距离超过容差。没有焊接任何帧。"
            case .indexed: return "绑定、修形、关联、液态组、变形器、笔触索引或用作引导线的路径不能在此重建。"
            case .slicing: return "此处无法无损切分已有的缓动；请改用已有节点帧或更换时间。"
            case .input: return "请检查点坐标、颜色、线宽、抽稀或曲率。"
            case .path: return "请选择有效路径。开放路径至少保留两个点，闭合路径至少保留三个点。"
            case .handle: return "找不到这对控制柄。独立模式可调整单柄；先用曲率生成双柄。"
            case .lock: return "关联工程中的图层只读，请在源工程编辑。"
            case .topology: return "请先解除智能修形、墨线索引或局部绑定，再修改拓扑。"
            case .key: return "请改用节点帧，恢复笔须在第零帧之后且已有动画时使用。"
            case .radius: return "磁笔需要连续轨迹、有效半径和强度。请缩短轨迹或增大半径。"
            case .complex: return "点数过多，请先抽稀或将画稿拆到其他图层。"
            case .stale: return "工程或时间已变化，请重新预览。"
            }
        }
    }

    /// Stroke validation is also used by the wire validator. Never silently
    /// close an open stroke to satisfy a fill request, or invent a missing pen.
    static func stroke(points: [Vec2], smooth: Bool, tolerance: Double, closed: Bool,
                       fill: String?, stroke: String?, width: Double) throws -> VectorShape {
        func visible(_ color: String?) -> Bool {
            guard let color else { return false }
            return color.first == "#" && [7,9].contains(color.utf8.count) &&
                color.dropFirst().allSatisfy { $0.isASCII && $0.isHexDigit } &&
                (color.utf8.count == 7 || !color.hasSuffix("00"))
        }
        guard (2...4096).contains(points.count), points.allSatisfy(VectorPointAnimation.valid),
              (0...1024).contains(tolerance), fill == nil || (closed && visible(fill)),
              stroke == nil ? width == 0 : (visible(stroke) && (0.01...512).contains(width)),
              fill != nil || stroke != nil else { throw Problem.input }
        var clean = PathBuilder.decimate(points, minDistance: 0.000001)
        if closed, let a = clean.first, let b = clean.last, a.distance(to:b) < 1e-6 { clean.removeLast() }
        guard clean.count >= (closed ? 3 : 2) else { throw Problem.path }
        if tolerance > 0 { clean = PathBuilder.simplify(clean, tolerance:tolerance) }
        guard Set(clean).count >= (closed ? 3 : 2) else { throw Problem.path }
        if fill != nil {
            let normal = (clean[1]-clean[0]).perpendicular.normalized
            guard clean.contains(where: { abs(($0-clean[0]).dot(normal)) > 0.000001 }) else { throw Problem.path }
        }
        let commands = smooth ? PathBuilder.smoothPath(clean,closed:closed) : PathBuilder.polygonPath(clean,closed:closed)
        let result = VectorShape(fillHex:fill?.uppercased() ?? "#00000000", strokeHex:stroke?.uppercased(),
                                 strokeWidth:width, commands:commands)
        try check(VectorArt(shapes:[result]))
        return result
    }

    @discardableResult
    static func draw(name:String, points:[Vec2], smooth:Bool, tolerance:Double, closed:Bool,
                     fill:String?, stroke:String?, width:Double, appendTo:UUID?,
                     in project:inout Project) throws -> UUID {
        let path = try Self.stroke(points:points,smooth:smooth,tolerance:tolerance,closed:closed,
                                   fill:fill,stroke:stroke,width:width)
        if let id = appendTo {
            let i = try editable(id,in:project)
            var layer = project.layers[i]
            guard layer.kind == .vector else { throw VectorPointError.layer }
            guard !layer.hasPointRig, !layer.hasPointKeys, !layer.hasSmartShapes, layer.weightOverrides?.isEmpty != false,
                  layer.warpCage == nil else { throw Problem.topology }
            let updated = VectorArt(shapes:(layer.art?.shapes ?? []) + [path])
            try check(updated)
            layer.art = updated
            layer.bounds = updated.bounds
            project.layers[i] = layer
            return id
        }
        let title = name.trimmingCharacters(in:.whitespacesAndNewlines)
        guard title == name, !title.isEmpty, title.count <= 80,
              title.rangeOfCharacter(from:.controlCharacters) == nil, project.layers.count < 16384,
              project.maxOrder <= Int.max-10 else { throw Problem.input }
        let art = VectorArt(shapes:[path])
        let layer = Layer(name:title, kind:.vector, order:project.maxOrder + 10,
                          art:art, pivot:art.bounds.center, bounds:art.bounds,
                          bindingMode:.smooth, tags:["stroke","drawn"])
        project.layers.append(layer)
        return layer.id
    }

    private static func editable(_ id:UUID, in project:Project) throws -> Int {
        guard let i = project.layerIndex(id) else { throw VectorPointError.layer }
        guard !project.linkedSceneList.contains(where: { $0.layers.values.contains(id) }) else { throw Problem.lock }
        return i
    }
    private static func check(_ art:VectorArt) throws {
        guard !art.isEmpty, art.shapes.count <= 2048 else { throw Problem.complex }
        var total = 0
        for item in art.shapes {
            total += item.commands.count
            guard total <= 8192 else { throw Problem.complex }
        }
        let points = PointEditing.points(in:art)
        guard !points.isEmpty, points.count <= 4096 else { throw Problem.complex }
        guard points.allSatisfy({VectorPointAnimation.valid($0.position)}) else { throw VectorPointError.point }
        if art.hasPointLabels { try art.validatePointLabels() }
        if art.hasInk { try art.validateInk() }
        if art.hasLiquidShapes { try art.validateLiquidShapes() }
    }

    /// shape = -1 explicitly addresses a live cage, never a fallback from
    /// a missing shape. All operations stage locally, including the frame-0
    /// migration when the artist introduces new handles to a line/quad.
    @discardableResult
    static func apply(layerID:UUID, shape:Int, operation:Operation, time:Double, keyed:Bool,
                      in project:inout Project) throws -> Int {
        guard time.isFinite, (0...project.duration).contains(time) else { throw VectorPointError.time }
        let i = try editable(layerID,in:project)
        var layer = project.layers[i]
        if shape == -1, case let .magnet(path,radius,strength,restore,falloff,anchors) = operation {
            guard anchors == nil else { throw Problem.selection }
            guard keyed, let initial = layer.warpCage else { throw Problem.key }
            var cage = initial
            try cage.validate(boneIDs:Set(project.bones.map(\.id)))
            guard var key = cage.sample(at:time), let zero = cage.sample(at:0),
                  !restore || time > 1e-7 else { throw Problem.key }
            let brush = try Brush(path,radius:radius,strength:strength,restore:restore,falloff:falloff)
            var changed = 0
            for n in key.controls.indices {
                let p = key.controls[n], q = brush.apply(p,to:p,rest:zero.controls[n])
                if p != q { key.controls[n] = q; changed += 1 }
            }
            guard changed > 0 else { return 0 }
            if abs(key.time-time) > 1e-7 { key.curveWindow = nil }
            key.time = time
            cage.put(key)
            try project.installWarpCage(layerID:layerID, mesh:cage, at:time)
            return changed
        }
        guard layer.kind == .vector, let base = layer.art, base.shapes.indices.contains(shape) else {
            throw VectorPointError.layer
        }
        try check(base)
        try layer.pointAnimation?.validate(for:base)
        switch operation {
        case let .junction(c,other,anchor,tolerance):
            guard !keyed else { throw Problem.key }
            try attach(&layer,shape:shape,command:c,other:other,anchor:anchor,tolerance:tolerance,in:project)
            project.layers[i] = layer
            return 1
        case let .release(c):
            guard !keyed, let id = base.shapes[shape].pointJunctions?[c] else { throw Problem.junction }
            let members = base.junctionMembers(id)
            var next = base
            for r in members where members.count == 2 || r.shape == shape {
                next.shapes[r.shape].pointJunctions?.removeValue(forKey:r.command)
                if next.shapes[r.shape].pointJunctions?.isEmpty == true { next.shapes[r.shape].pointJunctions = nil }
            }
            try check(next)
            layer.art = next
            project.layers[i] = layer
            return 1
        case let .visibility(c,hidden):
            guard !keyed else { throw Problem.key }
            let j = try Join(base.shapes[shape].commands,at:c)
            let slots = j.repeated && j.anchor == j.start ? [j.start,j.last] : [j.anchor]
            var next = base, set = Set(base.shapes[shape].hiddenAnchors ?? [])
            if hidden { set.formUnion(slots) } else { set.subtract(slots) }
            next.shapes[shape].hiddenAnchors = set.isEmpty ? nil : set.sorted()
            guard next != base else { return 0 }
            try check(next)
            layer.art = next
            project.layers[i] = layer
            return 1
        case let .morph(reference,slot,direction,seam):
            guard keyed else { throw Problem.key }
            guard reference != layerID || slot != shape, let other = project.layer(reference),
                  other.kind == .vector, let referenceBase = other.art,
                  referenceBase.shapes.indices.contains(slot) else { throw Problem.incompatible }
            try check(referenceBase)
            try other.pointAnimation?.validate(for:referenceBase)
            guard let target = other.vectorArt(at:time,samplingPaint:false) else { throw Problem.incompatible }
            let count: Int
            let source = base.shapes[shape]
            let weighted = layer.weightOverrides?.isEmpty == false ||
                (!layer.boundBoneIDs.isEmpty && (layer.bindingMode != .rigid || layer.boundBoneIDs.count > 1))
            var referenceTopology = base
            referenceTopology.shapes[shape].commands = target.shapes[slot].commands
            let ordered = referenceTopology.pointTopology == base.pointTopology
            if source.ink != nil || (weighted && (!hasStableSkinGrid(layer) || ordered)) {
                // Painted and weighted nodes already carry stable identities.
                // Reusing their exact order leaves every attachment in place.
                guard direction == .forward, seam == 0 else { throw Problem.orderedReference }
                guard !source.hasPointLabels, !base.hasLiquidShapes, layer.pointAnimation?.clothLayout == nil,
                      layer.jointPatch == nil, !layer.hasPointRig,
                      var pose = layer.vectorArt(at:time,samplingPaint:false) else { throw Problem.indexed }
                try layer.pointAnimation?.validate(for:base)
                pose.shapes[shape].commands = target.shapes[slot].commands
                guard pose.pointTopology == base.pointTopology else { throw Problem.orderedReference }
                try check(pose)
                try installMorph(&layer,pose,time:time)
                count = pose.shapes[shape].commands.count
            } else {
                try affineTopology(layer,shape:shape,in:project)
                count = try morph(&layer,shape:shape,reference:target.shapes[slot].commands,
                                  direction:direction,seam:seam,time:time)
            }
            var candidate = project
            candidate.layers[i] = layer
            try ProjectFile.validate(candidate)
            project = candidate
            return count
        case let .weld(other,ends,tolerance):
            guard !keyed else { throw Problem.key }
            try eligible(layer,shape:shape,in:project)
            if base.shapes.indices.contains(other), base.shapes[other].hasPointLabels { throw Problem.labeled }
            try weld(&layer,shape:shape,other:other,ends:ends,tolerance:tolerance)
            if shape != other {
                try layer.remapPaintScopes { old in
                    if old == shape || old == other { return nil } // cannot merge independent paint
                    return old > max(shape,other) ? old - 1 : old
                }
            }
            project.layers[i] = layer
            return 1
        case .split(let c,let t):
            guard !keyed, t > 0, t < 1 else { throw Problem.input }
            if layer.hasSmartShapes || base.shapes[shape].ink != nil || hasStableSkinGrid(layer) ||
                (layer.bindingMode == .rigid && layer.boundBoneIDs.count == 1) {
                try refineInk(&layer,shape:shape,cuts:[(c,t)],replaceBase:true,in:project,preserveAffineRig:true)
                var candidate = project
                candidate.layers[i] = layer
                try ProjectFile.validate(candidate)
                project = candidate
            } else {
                try rewrite(&layer,shape:shape) { try split(&$0,at:c,t:t) }
                project.layers[i] = layer
            }
            return 1
        case .delete(let c):
            guard !keyed else { throw Problem.input }
            try rewrite(&layer,shape:shape) { try delete(&$0,at:c) }
            project.layers[i] = layer
            return 1
        default: break
        }
        guard keyed || (!layer.hasPointKeys && layer.weightOverrides?.isEmpty != false && layer.warpCage == nil)
        else { throw Problem.key }

        if case let .curvature(c, amount) = operation {
            guard (0...1).contains(amount) else { throw Problem.input }
            let commands = base.shapes[shape].commands
            let join = try Join(commands, at:c)
            let segments = [join.incoming, join.outgoing].compactMap { $0 }
            if segments.contains(where: { idx in
                if case .cubic = commands[idx] { return false }
                return true
            }) {
                try rewrite(&layer,shape:shape) { path in
                    // Descending order keeps original command indices valid
                    // if Z needs a new cubic just before it.
                    for index in Set(segments).sorted(by:>) { try elevate(&path,at:index) }
                }
            }
        }
        guard var sample = layer.vectorArt(at:time,samplingPaint:false) else { throw VectorPointError.layer }
        let original = sample.shapes[shape].commands
        var result = original, count = 1
        var restricted = false
        switch operation {
        case let .move(command,role,target,link):
            try move(&result,at:command,role:role,to:target,link:link)
        case let .curvature(command,amount):
            try curve(&result,at:command,amount:amount)
        case let .magnet(path,radius,strength,restore,falloff,anchors):
            guard !restore || (keyed && layer.hasPointKeys && time > 1e-7),
                  let zero = layer.vectorArt(at:0,samplingPaint:false) else { throw Problem.key }
            let brush = try Brush(path,radius:radius,strength:strength,restore:restore,falloff:falloff)
            let selection = try anchors.map {
                try magnetSlots($0,base:base.shapes[shape],current:sample.shapes[shape],zero:zero.shapes[shape])
            }
            if let selection, let track = layer.pointAnimation {
                try verifyMagnetSeams(selection,shape:shape,base:base,track:track)
            }
            restricted = selection != nil
            count = try brush.sweep(&result,rest:zero.shapes[shape].commands,selection:selection)
        case .split,.delete,.morph,.weld,.junction,.release,.visibility: throw Problem.input
        }
        guard original != result else { return 0 }
        sample.shapes[shape].commands = result
        // Restricted selections cannot contain junctions; do not touch
        // branches on any other shape, even to move them a zero distance.
        if !restricted { try sample.propagateJunctions(from:shape) }
        sample.bounds = VectorArt.computeBounds(sample.shapes)
        try check(sample)
        if keyed && restricted {
            // Point keys share one clock. Never retime an existing key or
            // restart a neighbouring anchor's easing when inserting a pose.
            guard time == 0 || time > 1e-7 else { throw Problem.slicing }
            if let near = layer.pointAnimation?.key(at:time), near.time != time { throw Problem.slicing }
            if let first = layer.pointAnimation?.keys.first, time > 0 && time <= first.time && first.time > 0 {
                // A track may start after frame zero. Its first pose is
                // implicitly held backwards; keep the original at zero.
                guard first.time > 1e-7, time > 1e-7 else { throw Problem.slicing }
                let initial = VectorPointKey(time:0,positions:first.positions)
                layer.pointAnimation?.keys.insert(initial,at:0)
            }
            try installMorph(&layer,sample,time:time)
        } else if keyed {
            let old = layer.pointAnimation?.key(at:time)
            try layer.keyVectorArt(sample,at:time,easing:old?.easing ?? .easeInOut)
            if let old, let slot = layer.pointAnimation?.keys.firstIndex(where: { $0.id == old.id }) {
                layer.pointAnimation?.keys[slot].curveWindow = old.curveWindow
            }
        } else {
            layer.art = sample
            layer.bounds = sample.bounds
        }
        project.layers[i] = layer
        return count
    }

    /// Apply a topological rewrite to rest and every source frame, not just
    /// the displayed pose. De Casteljau and degree elevation are affine in
    /// the source coordinates: they commute with point-key interpolation.
    private static func rewrite(_ layer:inout Layer, shape:Int, edit:(inout [PathCommand]) throws -> Void) throws {
        guard let base = layer.art, !layer.hasPointRig, !layer.hasSmartShapes, layer.weightOverrides?.isEmpty != false,
              layer.warpCage == nil, layer.boundBoneIDs.isEmpty,
              base.shapes[shape].ink == nil else { throw Problem.topology }
        guard !base.shapes[shape].hasPointLabels else { throw Problem.labeled }
        try rewriteArt(&layer) { try edit(&$0.shapes[shape].commands) }
    }

    private static func rewriteArt(_ layer:inout Layer,preserveSmart:Bool = false,
                                   preserveSkinGrid:Bool = false,
                                   edit:(inout VectorArt) throws -> Void) throws {
        guard let base = layer.art else { throw VectorPointError.layer }
        var revised = base
        try edit(&revised)
        revised.bounds = VectorArt.computeBounds(revised.shapes)
        try check(revised)
        if let track = layer.pointAnimation {
            let size = PointEditing.points(in:revised).count
            guard track.keys.count <= 1_000_000 / max(1,size) else { throw VectorPointError.limit }
            var next = VectorPointAnimation(art:revised)
            next.keys = try track.keys.map { key in
                guard var artwork = base.replacingPositions(key.positions) else { throw VectorPointError.topology }
                try edit(&artwork)
                guard artwork.pointTopology == next.topology else { throw VectorPointError.topology }
                var newKey = key
                newKey.positions = PointEditing.points(in:artwork).map(\.position)
                return newKey
            }
            try next.validate(for:revised)
            layer.pointAnimation = next
        }
        if preserveSmart, var tracks = layer.smartShapes {
            // Subdivision is affine in source coordinates. Transform each
            // unscaled correction vector field with the same operation,
            // preserving signed angles, easing and strength independently.
            let old = PointEditing.points(in:base).map(\.position)
            let rest = PointEditing.points(in:revised).map(\.position)
            let stopCount = tracks.reduce(0) { $0+$1.stops.count }
            guard stopCount <= 1_000_000 / max(1,rest.count) else { throw SmartDialError.limit }
            for i in tracks.indices {
                guard tracks[i].topology == base.pointTopology else { throw SmartDialError.topology }
                tracks[i].topology = revised.pointTopology
                for j in tracks[i].stops.indices {
                    var stop = tracks[i].stops[j], goal = old
                    guard stop.indices.count == stop.deltas.count else { throw SmartDialError.point }
                    for (index,delta) in zip(stop.indices,stop.deltas) {
                        guard goal.indices.contains(index) else { throw SmartDialError.point }
                        goal[index] = goal[index]+delta
                    }
                    guard var frame = base.replacingPositions(goal) else { throw SmartDialError.topology }
                    try edit(&frame)
                    guard frame.pointTopology == revised.pointTopology else { throw SmartDialError.topology }
                    let moved = PointEditing.points(in:frame).map(\.position)
                    guard moved.count == rest.count else { throw SmartDialError.topology }
                    stop.indices = []; stop.deltas = []
                    for k in rest.indices {
                        let delta = moved[k]-rest[k]
                        if abs(delta.x) > 1e-9 || abs(delta.y) > 1e-9 {
                            stop.indices.append(k); stop.deltas.append(delta)
                        }
                    }
                    // A neutral stop is still an interpolation boundary.
                    if stop.indices.isEmpty { stop.indices = [0]; stop.deltas = [.zero] }
                    tracks[i].stops[j] = stop
                }
            }
            layer.smartShapes = tracks
        }
        layer.art = revised
        if !preserveSkinGrid { layer.bounds = revised.bounds }
    }
}

private extension VectorAuthoring {
    /// An M and the coincident endpoint immediately before Z form one
    /// logical anchor. Never borrow a tangent from another subpath.
    struct Join {
        let start:Int, last:Int, closed:Bool, repeated:Bool
        let incoming:Int?, outgoing:Int?
        let anchor:Int
        init(_ path:[PathCommand], at index:Int) throws {
            guard path.indices.contains(index), path[index].endPoint != nil else { throw VectorPointError.point }
            let begin = PointEditing.subpathStart(path,index)
            guard case .move(let p) = path[begin] else { throw Problem.path }
            var end = begin+1
            while end < path.count {
                if case .move = path[end] { break }
                if case .close = path[end] { break }
                end += 1
            }
            guard index < end, end > begin + 1, let q = path[end-1].endPoint else { throw Problem.path }
            start = begin; last = end-1
            closed = end < path.count && path[end] == .close
            repeated = closed && q.distance(to:p) < 1e-7
            anchor = repeated && index == last ? start : index
            incoming = anchor == start ? (closed ? (repeated ? last : end) : nil) : anchor
            outgoing = anchor == last ? (closed ? end : nil) : anchor + 1
        }
    }

    static func split(_ path:inout [PathCommand], at i:Int, t:Double) throws {
        guard path.indices.contains(i), let start = PointEditing.startPoint(path,i) else { throw Problem.path }
        let parts:[PathCommand]
        switch path[i] {
        case .move: throw Problem.path
        case .close:
            guard let end = path[PointEditing.subpathStart(path,i)].endPoint, start.distance(to:end) > 1e-7
            else { throw Problem.path }
            parts = [.line(start.lerp(end,t)), .close]
        case .line(let end):
            guard start.distance(to:end) > 1e-7 else { throw Problem.path }
            parts = [.line(start.lerp(end,t)), .line(end)]
        case .quad(let c,let end):
            let (a,b) = PointEditing.splitQuad(start,c,end,t)
            parts = [.quad(control:a.0,to:a.1), .quad(control:b.0,to:b.1)]
        case .cubic(let c1,let c2,let end):
            let (a,b) = PointEditing.splitCubic(start,c1,c2,end,t)
            parts = [.cubic(c1:a.0,c2:a.1,to:a.2), .cubic(c1:b.0,c2:b.1,to:b.2)]
        }
        path.replaceSubrange(i...i,with:parts)
    }

    /// Delete only the chosen knot. Retain both outer tangent handles for
    /// a cubic pair instead of leaving a handle tied to the deleted knot.
    static func delete(_ path:inout [PathCommand], at i:Int) throws {
        let j = try Join(path,at:i)
        let count = j.last - j.start + (j.repeated ? 0 : 1)
        guard count > (j.closed ? 3 : 2) else { throw Problem.path }
        let a = j.anchor
        if a == j.start {
            guard let q = path[a+1].endPoint else { throw Problem.path }
            if j.repeated {
                switch (path[j.last],path[a+1]) {
                case let (.cubic(c1,_,_),.cubic(_,c2,_)): path[j.last] = .cubic(c1:c1,c2:c2,to:q)
                case let (_, .quad(c,_)): path[j.last] = .quad(control:c,to:q)
                default: path[j.last] = .line(q)
                }
            }
            path[a+1] = .move(q)
        } else if a < j.last,
                  case let .cubic(c1,_,_) = path[a],
                  case let .cubic(_,c2,end) = path[a+1] {
            path[a+1] = .cubic(c1:c1,c2:c2,to:end)
        }
        path.remove(at:a)
    }

    static func elevate(_ path:inout [PathCommand], at i:Int) throws {
        guard path.indices.contains(i), let p = PointEditing.startPoint(path,i) else { throw Problem.path }
        func line(_ q:Vec2) -> PathCommand { .cubic(c1:p.lerp(q,1.0/3),c2:q.lerp(p,1.0/3),to:q) }
        switch path[i] {
        case .line(let q): path[i] = line(q)
        case .quad(let c,let q): path[i] = .cubic(c1:p.lerp(c,2.0/3),c2:q.lerp(c,2.0/3),to:q)
        case .close:
            guard let q = path[PointEditing.subpathStart(path,i)].endPoint else { throw Problem.path }
            path.insert(line(q),at:i)
        case .cubic: break
        case .move: throw Problem.path
        }
    }

    static func move(_ path:inout [PathCommand], at i:Int, role:PointRef.Role, to target:Vec2, link:Link) throws {
        guard path.indices.contains(i), VectorPointAnimation.valid(target) else { throw VectorPointError.point }
        let j = try Join(path,at:role == .controlOut ? i-1 : i)
        guard let anchor = path[j.anchor].endPoint else { throw Problem.path }
        if role == .anchor {
            guard link == .free else { throw Problem.handle }
            let delta = target-anchor
            let slots = j.anchor == j.start && j.repeated ? [j.start,j.last] : [j.anchor]
            for n in slots {
                switch path[n] {
                case .move: path[n] = .move(target)
                case .line: path[n] = .line(target)
                case .quad(let c,_): path[n] = .quad(control:c+delta,to:target)
                case .cubic(let a,let b,_): path[n] = .cubic(c1:a,c2:b+delta,to:target)
                case .close: throw Problem.path
                }
            }
            if let next = j.outgoing, case .cubic(let a,let b,let q) = path[next] {
                path[next] = .cubic(c1:a+delta,c2:b,to:q)
            }
            return
        }
        switch (path[i],role) {
        case let (.quad(_,q),.controlIn): path[i] = .quad(control:target,to:q)
        case let (.cubic(a,_,q),.controlIn): path[i] = .cubic(c1:a,c2:target,to:q)
        case let (.cubic(_,b,q),.controlOut): path[i] = .cubic(c1:target,c2:b,to:q)
        default: throw Problem.handle
        }
        guard link != .free else { return }
        let delta = target-anchor
        func linked(_ opposite:Vec2) throws -> Vec2 {
            if link == .mirrored { return anchor-delta }
            guard delta.length > 1e-8 else { throw Problem.handle }
            return anchor-delta.normalized*anchor.distance(to:opposite)
        }
        if role == .controlIn, let n = j.outgoing, case let .cubic(a,b,q) = path[n] {
            path[n] = .cubic(c1:try linked(a),c2:b,to:q)
        } else if role == .controlOut, let n = j.incoming, case let .cubic(a,b,q) = path[n] {
            path[n] = .cubic(c1:a,c2:try linked(b),to:q)
        } else { throw Problem.handle }
    }

    /// Tangent bisector with independent arm lengths. Zero retracts both
    /// arms (peak). At .5 a straight segment's controls are at thirds.
    static func curve(_ path:inout [PathCommand], at i:Int, amount:Double) throws {
        let join = try Join(path,at:i)
        guard let a = path[join.anchor].endPoint else { throw Problem.path }
        let before = join.incoming.flatMap { PointEditing.startPoint(path,$0) }
        let after = join.outgoing.flatMap { path[$0].endPoint }
        let u = a - (before ?? a), v = (after ?? a)-a
        let mean = (u.normalized+v.normalized).normalized
        let tangent = mean.length > 1e-8 ? mean : (v.length > 0 ? v : u).normalized
        if let n = join.incoming, case .cubic(let c,_,let q) = path[n] {
            path[n] = .cubic(c1:c,c2:a-tangent*(u.length*amount*2/3),to:q)
        }
        if let n = join.outgoing, case .cubic(_,let c,let q) = path[n] {
            path[n] = .cubic(c1:a+tangent*(v.length*amount*2/3),c2:c,to:q)
        }
    }
}

extension VectorAuthoring {
    static let magnetLimit = 16

    /// A selection addresses command numbers, never a flattened point index.
    /// Only expand a seam when M and the final endpoint are exactly the same
    /// in the source, the displayed pose and frame zero. A coincidental overlap
    /// at one time cannot authorize another endpoint to move.
    static func magnetSlots(_ requested:[Int],base:VectorShape,current:VectorShape,zero:VectorShape) throws -> Set<Int> {
        guard (1...magnetLimit).contains(requested.count) else { throw Problem.selection }
        var slots = Set<Int>()
        for n in requested {
            let join = try Join(current.commands,at:n)
            var owners = [n]
            if join.closed && (n == join.start || n == join.last) {
                for path in [base.commands,current.commands,zero.commands] {
                    guard path.indices.contains(join.last),
                          let start = path[join.start].endPoint, let end = path[join.last].endPoint,
                          (join.repeated ? start == end : start.distance(to:end) >= 1e-7) else { throw Problem.selection }
                }
                if join.repeated { owners = [join.start,join.last] }
            }
            for owner in owners {
                guard base.hiddenAnchors?.contains(owner) != true, base.pointJunctions?[owner] == nil,
                      slots.insert(owner).inserted else { throw Problem.selection }
            }
        }
        return slots
    }

    /// Two endpoints can also coincide at rest and frame zero but separate
    /// in a later pose. Such a pair isn't a stable shared anchor.
    private static func verifyMagnetSeams(_ slots:Set<Int>,shape:Int,base:VectorArt,track:VectorPointAnimation) throws {
        let commands = base.shapes[shape].commands
        var aliases = [(Int,Int)]()
        for n in slots {
            guard case .move = commands[n] else { continue }
            let join = try Join(commands,at:n)
            if join.repeated { aliases.append((join.start,join.last)) }
        }
        if aliases.isEmpty { return }
        var offsets = [Int:Int]()
        for (i,pt) in PointEditing.points(in:base).enumerated() where pt.ref.shape == shape && pt.ref.role == .anchor {
            offsets[pt.ref.command] = i
        }
        // validate(for:) already checked every key's size against this topology.
        for (first,last) in aliases {
            guard let a = offsets[first], let b = offsets[last],
                  track.keys.allSatisfy({ $0.positions[a] == $0.positions[b] }) else { throw Problem.selection }
        }
    }

    /// Read the actual staged geometry, including the outgoing cubic stored
    /// on the *next* command. Report touched slots beyond the generic first
    /// eight commands and distinguish a handle-only recovery from a miss.
    static func magnetReport(_ anchors:[Int],shape:Int,time:Double,before:Layer,after:Layer) throws -> String {
        guard let source = before.art, source.shapes.indices.contains(shape),
              let old = before.vectorArt(at:time,samplingPaint:false),
              let next = after.vectorArt(at:time,samplingPaint:false),
              let zero = before.vectorArt(at:0,samplingPaint:false),
              source.pointTopology == old.pointTopology, source.pointTopology == next.pointTopology,
              source.pointTopology == zero.pointTopology else { throw Problem.selection }
        let slots = try magnetSlots(anchors,base:source.shapes[shape],current:old.shapes[shape],zero:zero.shapes[shape])
        func number(_ x:Double) -> String { if let n = Int(exactly:x) { return String(n) }; return String(x) }
        func xy(_ p:Vec2) -> String { "\(number(p.x)),\(number(p.y))" }
        var edits = [Int:[String]]()
        for (a,b) in zip(PointEditing.points(in:old),PointEditing.points(in:next)) where a.position != b.position {
            let owner = a.ref.command - (a.ref.role == .controlOut ? 1 : 0)
            guard a.ref.shape == shape, slots.contains(owner) else { throw Problem.selection }
            let name = a.ref.role == .anchor ? "锚" : (a.ref.role == .controlOut ? "出柄" : "入柄")
            edits[owner,default:[]].append("\(name) \(xy(a.position)) → \(xy(b.position))")
        }
        guard !edits.isEmpty else { throw Problem.selection }
        return slots.sorted().map { slot in
            "#\(slot) " + (edits[slot]?.joined(separator:" · ") ?? "未变")
        }.joined(separator:"\n")
    }

    /// A continuous brush, not one imprint per reported touch. Restoration
    /// takes the strongest falloff on the swept capsule. Push advects each
    /// anchor along the polyline using steps <= radius/6; collinear input
    /// samples are collapsed so tablet polling rate does not change a drag.
    struct Brush {
        let steps:[(Vec2,Vec2)]
        let radius:Double, strength:Double, restore:Bool, falloff:Falloff

        init(_ path:[Vec2], radius:Double, strength:Double, restore:Bool, falloff:Falloff) throws {
            guard (2...1024).contains(path.count), (0.1...100_000).contains(radius),
                  strength > 0, strength <= 1, path.allSatisfy(VectorPointAnimation.valid)
            else { throw Problem.radius }
            var trace = [Vec2]()
            for p in path {
                if let b = trace.last {
                    if b.distance(to:p) < 1e-7 { continue }
                    if trace.count >= 2, b.distanceToSegment(trace[trace.count-2],p) < 1e-7 {
                        trace.removeLast()
                    }
                }
                trace.append(p)
            }
            guard trace.count >= 2 else { throw Problem.radius }
            var items = [(Vec2,Vec2)]()
            for (a,b) in zip(trace,trace.dropFirst()) {
                if restore { items.append((a,b)); continue }
                let n = max(1,Int(ceil(a.distance(to:b)*6/radius)))
                guard n <= 4096-items.count else { throw Problem.radius }
                for i in 0..<n {
                    items.append((a.lerp(b,Double(i)/Double(n)), a.lerp(b,Double(i+1)/Double(n))))
                }
            }
            self.radius = radius; self.strength = strength; self.restore = restore
            self.falloff = falloff; steps = items
        }

        private func response(_ anchor:Vec2) -> (delta:Vec2,blend:Double) {
            if restore {
                var d = radius
                for (a,b) in steps { d = min(d,anchor.distanceToSegment(a,b)) }
                return (.zero,falloff.weight(d/radius)*strength)
            }
            var cursor = anchor
            for (a,b) in steps {
                let gain = falloff.weight(cursor.distance(to:a)/radius)*strength
                if gain == 1 && cursor == a { cursor = b }
                else if gain > 0 { cursor += (b-a)*gain }
            }
            return (cursor-anchor,0)
        }

        func apply(_ anchor:Vec2, to point:Vec2, rest:Vec2) -> Vec2 {
            let edit = response(anchor)
            return edit.blend == 1 ? rest : point.lerp(rest,edit.blend)+edit.delta
        }

        /// Attached handles share the anchor's displacement or recovery
        /// factor. This keeps tangent length and angle on untouched knots.
        func sweep(_ path:inout [PathCommand], rest:[PathCommand], selection:Set<Int>? = nil) throws -> Int {
            guard path.count == rest.count else { throw VectorPointError.topology }
            let before = path
            var prior = (delta:Vec2.zero,blend:0.0)
            var changes = Set<Int>()
            func mapped(_ point:Vec2, _ target:Vec2, _ edit:(delta:Vec2,blend:Double), owner:Int) -> Vec2 {
                if edit.blend == 0 && edit.delta == .zero { return point }
                let next = edit.blend == 1 ? target : point.lerp(target,edit.blend)+edit.delta
                if next != point { changes.insert(owner) }
                return next
            }
            for i in path.indices {
                guard let anchor = before[i].endPoint else { prior = (.zero,0); continue }
                let edit = selection?.contains(i) == false ? (delta:Vec2.zero,blend:0.0) : response(anchor)
                switch (before[i],rest[i]) {
                case (.move(let p),.move(let p0)):
                    path[i] = .move(mapped(p,p0,edit,owner:i))
                case (.line(let p),.line(let p0)):
                    path[i] = .line(mapped(p,p0,edit,owner:i))
                case (.quad(let c,let p),.quad(let c0,let p0)):
                    path[i] = .quad(control:mapped(c,c0,edit,owner:i),to:mapped(p,p0,edit,owner:i))
                case (.cubic(let a,let b,let p),.cubic(let a0,let b0,let p0)):
                    path[i] = .cubic(c1:mapped(a,a0,prior,owner:i-1),c2:mapped(b,b0,edit,owner:i),
                                     to:mapped(p,p0,edit,owner:i))
                default: throw VectorPointError.topology
                }
                prior = edit
            }
            return changes.count
        }
    }
}

// MARK: - Topology transfer and animated endpoint welding

private extension VectorAuthoring {
    static func eligible(_ layer:Layer,shape:Int,in p:Project) throws {
        guard let base = layer.art, !layer.hasPointRig, !layer.hasSmartShapes, !layer.hasCurvers,
              layer.boundBoneIDs.isEmpty, layer.weightOverrides?.isEmpty != false,
              !layer.tags.contains(where: { $0.hasPrefix("animuse:linked:") }),
              p.layer(layer.parentID)?.meshStage == nil,
              !p.layers.contains(where: { $0.pathFollow?.guide == layer.id }),
              !base.hasLiquidShapes, base.shapes[shape].ink == nil else { throw Problem.indexed }
        guard !base.shapes[shape].hasPointLabels else { throw Problem.labeled }
    }

    /// Smooth skin weights address a spatial lattice, independently of path
    /// commands. Keep its registration when changing the contour topology.
    static func hasStableSkinGrid(_ layer:Layer) -> Bool {
        layer.bindingMode == .smooth && !layer.boundBoneIDs.isEmpty &&
            !layer.hasPointRig && layer.pinOverlayCount == nil && layer.warpCage == nil &&
            layer.pointAnimation?.clothLayout == nil && layer.jointPatch == nil
    }

    /// Refine rest contours, animation keys and additive Smart Bone stops
    /// together. Point-indexed deformation modes need their own remapper.
    static func affineTopology(_ layer:Layer,shape:Int,in project:Project) throws {
        guard !layer.hasPointRig,layer.pinOverlayCount == nil,layer.warpCage == nil,
              layer.pointAnimation?.clothLayout == nil,layer.jointPatch == nil,
              layer.boundBoneIDs.isEmpty || (layer.bindingMode == .rigid && layer.boundBoneIDs.count == 1) ||
                hasStableSkinGrid(layer)
        else { throw Problem.indexed }
        try layer.validateSmartShapes(bones:Set(project.bones.map(\.id)))
        var plain = layer
        plain.boundBoneIDs = []
        if hasStableSkinGrid(layer) { plain.weightOverrides = nil }
        plain.smartShapes = nil
        try eligible(plain,shape:shape,in:project)
    }

    /// Directed join: keep the first knot's exact path at every existing
    /// source key. Snap the second branch (and its existing peers) to it,
    /// translating each owned tangent by the same delta. No paint merger or
    /// topology renumbering, and coincident but unselected strokes stay free.
    static func attach(_ layer:inout Layer,shape:Int,command:Int,other:Int,anchor:Int,
                       tolerance:Double,in p:Project) throws {
        guard let base = layer.art, base.shapes.indices.contains(other), shape != other,
              (0...512).contains(tolerance) else { throw Problem.junction }
        guard !layer.hasPointRig, !layer.hasSmartShapes, !layer.hasCurvers, layer.warpCage == nil,
              layer.weightOverrides?.isEmpty != false, layer.boundBoneIDs.isEmpty,
              layer.pointAnimation?.clothLayout == nil, !base.hasLiquidShapes,
              !layer.tags.contains(where:{ $0.hasPrefix("animuse:linked:") }),
              p.layer(layer.parentID)?.meshStage == nil,
              !p.layers.contains(where:{ $0.pathFollow?.guide == layer.id }) else { throw Problem.indexed }
        let lhs = try Join(base.shapes[shape].commands,at:command)
        let rhs = try Join(base.shapes[other].commands,at:anchor)
        guard !lhs.closed, !rhs.closed else { throw Problem.junction }
        let a = base.shapes[shape].pointJunctions?[command]
        let b = base.shapes[other].pointJunctions?[anchor]
        guard a == nil || a != b else { throw Problem.junction }
        let leaders = a.map(base.junctionMembers) ?? [PointRef(shape:shape,command:command,role:.anchor)]
        let followers = b.map(base.junctionMembers) ?? [PointRef(shape:other,command:anchor,role:.anchor)]
        let members = leaders + followers
        guard members.count <= 32, Set(members.map(\.shape)).count == members.count else { throw Problem.junction }
        let used = Set(base.shapes.flatMap { $0.pointJunctions.map { Array($0.values) } ?? [] })
        guard let id = a ?? b ?? (1...4096).first(where:{ !used.contains($0) }) else { throw Problem.complex }
        try rewriteArt(&layer) { frame in
            guard let primary = frame.shapes[shape].commands[command].endPoint else { throw Problem.junction }
            for r in followers {
                guard let q = frame.shapes[r.shape].commands[r.command].endPoint,
                      q.distance(to:primary) <= tolerance else { throw Problem.distance }
                PointEditing.moveOne(r,in:&frame,to:primary,moveHandles:true)
            }
            for r in members {
                var slots = frame.shapes[r.shape].pointJunctions ?? [:]
                slots[r.command] = id
                frame.shapes[r.shape].pointJunctions = slots
            }
        }
    }

    /// Promote once, exactly. The same subdivision schedule is replayed for
    /// every historical pose. Never resample a curve as a chain of chords.
    struct Span {
        var a:Vec2, c:Vec2, d:Vec2, b:Vec2
        static func line(_ a:Vec2,_ b:Vec2) -> Span {
            Span(a:a,c:a.lerp(b,1.0/3),d:b.lerp(a,1.0/3),b:b)
        }
        var flipped:Span { Span(a:b,c:d,d:c,b:a) }
        var command:PathCommand { .cubic(c1:c,c2:d,to:b) }
        var weight:Double { a.distance(to:c) + c.distance(to:d) + d.distance(to:b) }
        var mid:Vec2 { (a + (c+d)*3 + b)/8 }
        func subdivide(_ n:Int, into out:inout [Span]) {
            var edge = self
            if n > 1 {
                for k in stride(from:n,through:2,by:-1) {
                    let (l,r) = PointEditing.splitCubic(edge.a,edge.c,edge.d,edge.b,1.0/Double(k))
                    out.append(Span(a:edge.a,c:l.0,d:l.1,b:l.2))
                    edge = Span(a:l.2,c:r.0,d:r.1,b:r.2)
                }
            }
            out.append(edge)
        }
    }

    struct Contour {
        var spans:[Span]
        let closed:Bool
        let implicitClosure:Bool

        /// Z can supply its own straight closing edge or merely confirm a
        /// repeated cubic endpoint. Its role is fixed from the rest drawing;
        /// recomputing that choice per pose could silently misalign old keys.
        static func read(_ path:[PathCommand], like rest:[Contour]? = nil) throws -> [Contour] {
            var result = [Contour](), edges = [Span]()
            var cursor:Vec2?
            func finish(_ closed:Bool) throws {
                guard let start = edges.first?.a, let end = cursor else { throw Problem.contour }
                let implicit:Bool
                if let rest {
                    guard rest.indices.contains(result.count), rest[result.count].closed == closed else { throw Problem.contour }
                    implicit = rest[result.count].implicitClosure
                } else { implicit = closed && start != end }
                if implicit { edges.append(.line(end,start)) }
                if closed && !implicit && end != start { throw Problem.contour }
                guard edges.count <= 1365 else { throw VectorPointError.limit }
                result.append(Contour(spans:edges,closed:closed,implicitClosure:implicit))
                edges = []; cursor = nil
            }
            for cmd in path {
                if case let .move(q) = cmd {
                    if cursor != nil { try finish(false) }
                    cursor = q
                    continue
                }
                guard let a = cursor else { throw Problem.contour }
                switch cmd {
                case .move: throw Problem.contour
                case let .line(b): edges.append(.line(a,b))
                case let .quad(c,b): edges.append(Span(a:a,c:a.lerp(c,2.0/3),d:b.lerp(c,2.0/3),b:b))
                case let .cubic(c,d,b): edges.append(Span(a:a,c:c,d:d,b:b))
                case .close: try finish(true); continue
                }
                cursor = cmd.endPoint
            }
            if cursor != nil { try finish(false) }
            guard !result.isEmpty, rest == nil || rest?.count == result.count else { throw Problem.contour }
            return result
        }
        var output:[PathCommand] {
            guard let first = spans.first else { return [] }
            return [.move(first.a)] + spans.map(\.command) + (closed ? [.close] : [])
        }

        /// Allocate extra knots to the largest remaining control polygon
        /// share. Knot locations can never drift with the animation.
        func schedule(_ count:Int) -> [Int] {
            var counts = [Int](repeating:1,count:spans.count)
            let lengths = spans.map(\.weight)
            for _ in spans.count..<count {
                var best = 0
                for i in 1..<counts.count where lengths[i]*Double(counts[best]) > lengths[best]*Double(counts[i]) {
                    best = i
                }
                counts[best] += 1
            }
            return counts
        }
        func refined(_ counts:[Int]) throws -> Contour {
            guard counts.count == spans.count else { throw Problem.contour }
            var output = [Span]()
            for (edge,n) in zip(spans,counts) { edge.subdivide(n,into:&output) }
            return Contour(spans:output,closed:closed,implicitClosure:false)
        }

        /// A single orientation for the whole drawing preserves winding of
        /// holes. Each closed subpath can independently choose its best seam.
        func matched(to source:Contour, reverse:Bool, automatic:Bool, seam:Int) -> (Contour,Double) {
            let n = spans.count
            func edge(_ i:Int,_ offset:Int) -> Span {
                reverse ? spans[(offset+n-1-i)%n].flipped : spans[(offset+i)%n]
            }
            var best = Double.infinity, offset = seam
            for k in (automatic && closed ? 0..<n : seam..<(seam+1)) {
                var score = 0.0
                for i in 0..<n {
                    let target = edge(i,k), current = source.spans[i]
                    let a = target.a - current.a, b = target.b - current.b, m = target.mid - current.mid
                    score += a.dot(a) + b.dot(b) + m.dot(m)
                    if score >= best { break }
                }
                if score < best { best = score; offset = k }
            }
            let ordered = (0..<n).map { edge($0,offset) }
            return (Contour(spans:ordered,closed:closed,implicitClosure:false),best)
        }
    }

    static func morph(_ layer:inout Layer,shape:Int,reference:[PathCommand],
                      direction:Direction,seam:Int,time:Double) throws -> Int {
        guard let base = layer.art, let sample = layer.vectorArt(at:time,samplingPaint:false) else { throw Problem.incompatible }
        let rest = try Contour.read(base.shapes[shape].commands)
        let current = try Contour.read(sample.shapes[shape].commands,like:rest)
        let target = try Contour.read(reference)
        guard current.count == target.count, seam >= 0,
              seam == 0 || (direction != .auto && target.count == 1 && target[0].closed &&
                            target[0].spans.indices.contains(seam)) else { throw Problem.contour }
        var schedule = [[Int]](), forward = [PathCommand](), reversed = [PathCommand]()
        var normalCost = 0.0, reverseCost = 0.0, total = 0
        for (a,b) in zip(current,target) {
            guard a.closed == b.closed else { throw Problem.contour }
            let n = max(a.spans.count,b.spans.count)
            total += n
            guard 3*total + current.count <= 4096 else { throw VectorPointError.limit }
            let s = a.schedule(n), t = b.schedule(n)
            schedule.append(s)
            let left = try a.refined(s), right = try b.refined(t)
            let offset = t.prefix(seam).reduce(0,+)
            if direction != .reverse {
                let (path,cost) = right.matched(to:left,reverse:false,automatic:direction == .auto,seam:offset)
                normalCost += cost; forward += path.output
            }
            if direction != .forward {
                let (path,cost) = right.matched(to:left,reverse:true,automatic:direction == .auto,seam:offset)
                reverseCost += cost; reversed += path.output
            }
        }
        let match = direction == .reverse || (direction == .auto && reverseCost < normalCost) ? reversed : forward
        let preserveSkinGrid = hasStableSkinGrid(layer)
        try rewriteArt(&layer,preserveSmart:true,preserveSkinGrid:preserveSkinGrid) { art in
            let parts = try Contour.read(art.shapes[shape].commands,like:rest)
            art.shapes[shape].commands = try zip(parts,schedule).flatMap { try $0.refined($1).output }
        }
        guard var output = layer.vectorArt(at:time,samplingPaint:false) else { throw Problem.incompatible }
        output.shapes[shape].commands = match
        try check(output)
        try installMorph(&layer,output,time:time)
        return total
    }

    /// Point tracks share a clock. A new pose in the middle of an existing
    /// move must not re-ease other shapes in that same track.
    static func installMorph(_ layer:inout Layer,_ art:VectorArt,time:Double) throws {
        guard let base = layer.art else { throw Problem.incompatible }
        guard var track = layer.pointAnimation else {
            try layer.keyVectorArt(art,at:time)
            return
        }
        let q = PointEditing.points(in:art).map(\.position)
        if let i = track.keys.firstIndex(where:{ abs($0.time-time) <= 1e-7 }) {
            track.keys[i].positions = q
        } else {
            let i = track.keys.firstIndex(where:{ $0.time > time }) ?? track.keys.count
            var key = VectorPointKey(time:time,positions:q)
            if i > 0 && i < track.keys.count {
                let a = track.keys[i-1], b = track.keys[i]
                key.hold = a.hold
                key.easing = a.easing
                if !a.hold {
                    let w = a.curveWindow ?? Vec2(0,1)
                    let u = w.x + (w.y-w.x)*(time-a.time)/(b.time-a.time)
                    let left = Vec2(w.x,u), right = Vec2(u,w.y)
                    guard a.easing.valid(window:left), a.easing.valid(window:right) else { throw Problem.slicing }
                    track.keys[i-1].curveWindow = left
                    key.curveWindow = right
                }
            }
            track.keys.insert(key,at:i)
        }
        try track.validate(for:base)
        layer.pointAnimation = track
    }

    static func weld(_ layer:inout Layer,shape:Int,other:Int,ends:Ends,tolerance:Double) throws {
        guard let art = layer.art, art.shapes.indices.contains(other), abs(other-shape) <= 1,
              (0...512).contains(tolerance), !art.hasArtTracks, shape != other || ends == .endStart else { throw Problem.weld }
        var lhs = art.shapes[shape], rhs = art.shapes[other]
        lhs.commands = []; rhs.commands = []
        guard lhs == rhs, lhs.ink == nil, lhs.gradient == nil, lhs.paintStyle == nil,
              lhs.opacity == 1, lhs.fillHex.count == 9, lhs.fillHex.hasSuffix("00"),
              let pen = lhs.strokeHex, (pen.count == 7 || (pen.count == 9 && pen.hasSuffix("FF"))),
              lhs.strokeWidth > 0 else { throw Problem.weld }
        try rewriteArt(&layer) { frame in
            func stroke(_ n:Int,reverse:Bool) throws -> [Span] {
                let path = try Contour.read(frame.shapes[n].commands)
                guard path.count == 1, !path[0].closed else { throw Problem.weld }
                let spans = path[0].spans
                return reverse ? spans.reversed().map(\.flipped) : spans
            }
            var a = try stroke(shape,reverse:ends == .startEnd || ends == .startStart)
            var b = shape == other ? a : try stroke(other,reverse:ends == .startEnd || ends == .endEnd)
            guard shape != other || a.count >= 3 else { throw Problem.weld }
            let last = a.count - 1, left = a[last].b, right = b[0].a
            guard left.distance(to:right) <= tolerance else { throw Problem.distance }
            let join = (left+right)/2
            a[last].d = a[last].d + (join-left)
            a[last].b = join
            b[0].c = b[0].c + (join-right)
            b[0].a = join
            if shape == other { a[0] = b[0] } else { a += b }
            let result = Contour(spans:a,closed:shape == other,implicitClosure:false)
            frame.shapes[min(shape,other)].commands = result.output
            if shape != other { frame.shapes.remove(at:max(shape,other)) }
        }
    }
}

extension VectorAuthoring {
    /// Multiple edits use the same rest-space split parameters on every
    /// point key, rather than replaying N complete topology migrations.
    static func refineInk(_ layer:inout Layer, shape:Int, cuts:[(slot:Int,t:Double)],
                          replaceBase:Bool, in project:Project,preserveAffineRig:Bool = false) throws {
        guard !cuts.isEmpty, cuts.count <= 256, let base = layer.art, base.shapes.indices.contains(shape),
              layer.pointAnimation?.clothLayout == nil, layer.warpCage == nil,
              layer.jointPatch == nil else { throw Problem.indexed }
        var draft = layer
        let source = base.shapes[shape]
        // Noise uses source command indices; subdividing would change the
        // random pattern. Keep that case explicit rather than re-seeding it.
        if let ink = source.ink {
            guard !ink.hasNoise, !ink.hasBrushKeys, ink.redrawEvery == nil else { throw Problem.indexed }
        }
        var eligibility = draft
        eligibility.art?.shapes[shape].ink = nil
        if preserveAffineRig { try affineTopology(eligibility,shape:shape,in:project) }
        else { try eligible(eligibility,shape:shape,in:project) }
        try draft.pointAnimation?.validate(for:base)
        var bySlot = [Int:[Double]]()
        for cut in cuts {
            guard source.commands.indices.contains(cut.slot),cut.slot > 0,
                  cut.t.isFinite, (cut.t > 0), (cut.t < 1),
                  cut.t > (bySlot[cut.slot]?.last ?? 0) else { throw Problem.input }
            bySlot[cut.slot,default:[]].append(cut.t)
        }
        var remapped = source.ink
        if var profile = remapped {
            let old = profile
            var ends = [Int:Int](), edges = [Int:Range<Int>]()
            var cursor = 0
            for slot in source.commands.indices {
                let count = (bySlot[slot]?.count ?? 0)+1
                edges[slot] = cursor..<(cursor+count)
                ends[slot] = cursor+count-1
                cursor += count
            }
            profile.stops = try old.stops.map { stop in
                // Re-indexing an untouched edge keeps its parameterised nib profile.
                // Splitting a profiled edge needs a knot remap, not arc-length
                // endpoint interpolation. Refuse rather than changing the ink.
                guard let index = ends[stop.command],
                      stop.segmentWidths == nil || bySlot[stop.command] == nil else { throw Problem.indexed }
                var next = stop; next.command = index; return next
            }
            profile.hiddenEdges = try old.hiddenEdges.flatMap { slot -> [Int] in
                guard let span = edges[slot] else { throw Problem.indexed }
                return Array(span)
            }
            // Carry the previous stroke's style to each inserted anchor at
            // the rest-space arc fraction. Endpoint records remain exact.
            // Intermediate sRGB values use the existing 8-bit color mixer.
            for slot in bySlot.keys.sorted() {
                guard let ts = bySlot[slot], let span = edges[slot],
                      let start = source.commands[slot-1].endPoint else { throw Problem.path }
                let command = source.commands[slot]
                let right: Int
                let length: Double
                if case .close = command {
                    right = PointEditing.subpathStart(source.commands,slot)
                    guard let end = source.commands[right].endPoint else { throw Problem.path }
                    length = start.distance(to:end)
                } else {
                    right = slot
                    length = ContourTools.arcLength(from:start,command:command)
                }
                guard length.isFinite,length > 1e-8 else { throw Problem.path }
                let left = slot-1
                let rawTimes = old.stops.filter { $0.command == left || $0.command == right }.compactMap(\.time).sorted()
                var times = [Double]()
                for t in rawTimes where times.last.map({ t-$0 >= 1e-7 }) ?? true { times.append(t) }
                guard profile.stops.count + ts.count*(times.count+1) <= 4096 else { throw InkError.complexity }
                for (n,t) in ts.enumerated() {
                    let u:Double
                    switch command {
                    case .line,.close: u = t
                    case let .quad(control,end):
                        let (prefix,_) = PointEditing.splitQuad(start,control,end,t)
                        u = ContourTools.arcLength(from:start,command:.quad(control:prefix.0,to:prefix.1))/length
                    case let .cubic(c1,c2,end):
                        let (prefix,_) = PointEditing.splitCubic(start,c1,c2,end,t)
                        u = ContourTools.arcLength(from:start,command:.cubic(c1:prefix.0,c2:prefix.1,to:prefix.2))/length
                    case .move: throw Problem.path
                    }
                    guard u.isFinite,(0...1).contains(u) else { throw Problem.path }
                    for time in [nil] + times.map({ Optional($0) }) {
                        let lhs = old.stop(left,on:source,at:time), rhs = old.stop(right,on:source,at:time)
                        profile.stops.append(InkStop(command:span.lowerBound+n,width:lhs.width+(rhs.width-lhs.width)*u,
                                                     hex:HexColor.mix(lhs.hex,rhs.hex,u),time:time))
                    }
                }
            }
            profile.stops.sort {
                $0.command == $1.command ? ($0.time ?? -1) < ($1.time ?? -1) : $0.command < $1.command
            }
            remapped = profile
        }
        // Apply the SAME subdivision to base and every shape key. The
        // remapped style is common source metadata, not baked into geometry.
        let preserveSkinGrid = hasStableSkinGrid(draft)
        try rewriteArt(&draft,preserveSmart:preserveAffineRig,preserveSkinGrid:preserveSkinGrid) { artwork in
            var path = artwork.shapes[shape].commands
            var next = path.count, end = 1.0
            for cut in cuts.reversed() {
                guard cut.slot <= next, cut.t.isFinite, cut.t > 0 else { throw Problem.input }
                if cut.slot != next { end = 1 }
                guard cut.t < end else { throw Problem.input }
                try split(&path,at:cut.slot,t:cut.t/end)
                next = cut.slot
                end = cut.t
            }
            artwork.shapes[shape].commands = path
            artwork.shapes[shape].ink = remapped
        }
        if let art = draft.art { try art.validateInk() }
        if preserveAffineRig { try draft.validateSmartShapes(bones:Set(project.bones.map(\.id))) }
        layer = draft
    }
}
