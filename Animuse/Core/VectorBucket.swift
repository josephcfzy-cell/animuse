import Foundation

/// All edits use a target-local seed. Only editable path commands or existing
/// color fields are written to the project, never the temporary raster.
enum VectorBucket {
    enum Mode: String, CaseIterable, Identifiable {
        case vector, linked, bake, trace = "", visible, canvas, recolor, swatch, ring, seam
        var id: String { rawValue }
        var isRecolor: Bool { self == .recolor || self == .swatch }
        var takesGap: Bool { !isRecolor && self != .linked && self != .ring && self != .seam && self != .bake }
        var title: String {
            switch self {
            case .vector: return "原线填色"
            case .linked: return "联动填色"
            case .ring: return "闭环原线填色"
            case .seam: return "微缝原线填色"
            case .bake: return "固定填色"
            case .trace: return "本层描摹"
            case .visible: return "跨层描摹"
            case .canvas: return "画面描摹"
            case .recolor: return "形状换色"
            case .swatch: return "同色替换"
            }
        }
    }
    enum Problem: LocalizedError {
        case input, overlay, seed, open, complexity, protected, profile, canvas, occupied, trim, linked, ring, seam
        var errorDescription: String? {
            switch self {
            case .linked: return "联动填色需要同层两条普通无填充描边：用直线贯穿凸曲线或简单多边形，或用一段单调的二次、三次曲线贯穿凸多边形。分界线须有两个明确交点；有节点动画时不能固定。"
            case .seam: return "微缝原线填色需要同层一条无填充简单折线或凸曲线轮廓，首尾间距不超过 2 局部像素。多笔须已用焊点接成一条链；不处理分叉、交叉或多个缺口。"
            case .ring: return "闭环原线填色需要已有联动端点的凸闭环。多个闭环必须彼此分离；不处理接触、交叉、重叠、孔洞或分叉。"
            case .input: return "请检查颜色、坐标和时间；新增路径请选无形状键和布尔效果的本地矢量层。"
            case .overlay: return "没有可用的边界，或目标图层只读、隐藏、受骨骼变形控制。"
            case .seed: return "请点选远离边线的区域内部。"
            case .open: return "这里与外部相连。请闭合缺口或略微增加补缝距离。"
            case .complexity: return "线稿、填色面积或轮廓过于复杂，请缩小工作区域。"
            case .protected: return "只替换实色填充。渐变和关联样式请用样式编辑器修改。"
            case .profile: return "原线操作不处理动态笔触、遮罩或透视投影。请改用画面描摹。"
            case .canvas: return "无法获取当前合成画面。请检查设备上的渲染器或改用本层描摹。"
            case .occupied: return "这个位置已有填色。请选择形状换色或同色替换。"
            case .trim: return "请点在有相交线的线尾、待切线段或要焊合的开口端点附近。"
            }
        }
    }
    private struct Segment { var a: Vec2; var b: Vec2; var thickness: Double }
    private struct Edge: Hashable { let a: Int; let b: Int; let dir: Int }

    static func srgb(_ color: String, alpha:Bool = false) -> Bool {
        (color.utf8.count == 7 || (alpha && color.utf8.count == 9)) && color.first == "#" &&
            color.utf8.dropFirst().allSatisfy {
                (48...57).contains($0) || (65...70).contains($0) || (97...102).contains($0)
            }
    }
    static func hasStroke(_ s:VectorShape) -> Bool {
        guard s.opacity > 0.001, s.opacity.isFinite, s.strokeWidth > 0, s.strokeWidth.isFinite,
              let hex = s.strokeHex, srgb(hex,alpha:true) else { return false }
        return HexColor.parse(hex).a*s.opacity > 0.001
    }
    static func hasFill(_ s:VectorShape) -> Bool {
        s.opacity > 0.001 && s.opacity.isFinite &&
        (s.gradient != nil || s.paintStyle != nil || (srgb(s.fillHex,alpha:true) && HexColor.parse(s.fillHex).a*s.opacity > 0.001))
    }

    static func destination(_ layerID:UUID, time:Double, in p:Project, changeTopology:Bool) throws -> (Int,VectorArt) {
        guard time >= 0, time.isFinite, time <= p.duration, let i = p.layerIndex(layerID),
              p.layers[i].kind == .vector else { throw Problem.input }
        let l = p.layers[i]
        let art = l.art ?? VectorArt(shapes:[])
        guard !art.hasLiquidShapes, !l.hasSmartShapes, art.shapes.count < 2048,
              !changeTopology || (!l.hasPointKeys && l.weightOverrides?.isEmpty != false && !l.hasCurvers) else { throw Problem.input }
        guard !l.tags.contains(where: { $0.hasPrefix("animuse:linked:") }), l.jointPatch == nil,
              !p.linkedSceneList.contains(where: { $0.groupID == layerID || $0.layers.values.contains(layerID) }),
              p.layer(l.parentID)?.meshStage == nil else { throw Problem.overlay }
        return (i,art)
    }

    /// Same nonzero winding rule used by the native rasterizer and SVG.
    /// A gradient on top of a solid is a protected hit, not a click-through.
    private static func hit(_ art:VectorArt, _ seed:Vec2, rejectStroke:Bool) throws -> Int? {
        var budget = 100_000
        for i in art.shapes.indices.reversed() {
            let s = art.shapes[i], fill = hasFill(s), line = rejectStroke && hasStroke(s)
            guard fill || line else { continue }
            let curves = try BucketCurve.read(s,shape:i,implicitClose:fill,hide:false)
            let hidden = Set(s.ink?.hiddenEdges ?? [])
            var winding = 0
            for c in curves {
                let flat = c.chords(0.035)
                budget -= flat.count
                guard budget > 0 else { throw Problem.complexity }
                for part in flat {
                    if line, !hidden.contains(c.command), c.command < s.commands.count,
                       seed.distanceToSegment(part.a,part.b) <= s.strokeWidth/2 { throw Problem.seed }
                    winding += BucketCurve.winding(seed,part.a,part.b)
                }
            }
            if fill && winding != 0 { return i }
        }
        return nil
    }
    private static func solid(_ s:VectorShape) -> String? {
        guard hasFill(s), s.gradient == nil, s.paintStyle == nil else { return nil }
        let h = s.fillHex.uppercased()
        return h.count == 7 ? h+"FF" : h
    }

    static func sample(layerID:UUID,seed:Vec2,time:Double,in p:Project) throws -> (index:Int,color:String,matches:Int) {
        let (i,_) = try destination(layerID,time:time,in:p,changeTopology:false)
        guard VectorPointAnimation.valid(seed), let art = p.layers[i].vectorArt(at:time),
              let index = try hit(art.resolvingBucketRegions(),seed,rejectStroke:true) else { throw Problem.seed }
        guard let value = solid(art.shapes[index]) else { throw Problem.protected }
        return (index,art.shapes[index].fillHex,art.shapes.filter{solid($0) == value}.count)
    }

    static func mapping(_ layerID:UUID, pose:Pose) throws -> AffineTransform {
        guard let target = pose.layerAt(layerID), pose.isVisible(target), target.boundBoneIDs.isEmpty,
              !target.hasCurvers, !target.hasSmartShapes, pose.depthPlanes?[layerID]?.pinhole == nil,
              let m = pose.layerTransform[layerID], abs(m.a*m.d-m.b*m.c) > 1e-8,
              m.scaleX.isFinite, m.scaleY.isFinite else { throw Problem.overlay }
        return m
    }

    /// Reuse the production pose, including switch selection, timed transforms,
    /// smart offsets, curvers and stroke reveals. Masks and optical transforms
    /// require the actual composited frame and must not create phantom walls.
    static func visibleArt(layerID:UUID,time:Double,in p:Project) throws -> VectorArt {
        guard time.isFinite, time >= 0, time <= p.duration, p.layers.count <= 16_384 else { throw Problem.input }
        let pose = Pose(project:p,time:time)
        let inverse = try mapping(layerID,pose:pose).inverted
        var result = [VectorShape](), budget = 80_000
        for l in p.renderOrder where l.kind == .vector && pose.isVisible(l) && l.art?.isEmpty == false {
            guard l.maskLayerID == nil, pose.depthPlanes?[l.id]?.pinhole == nil,
                  let sample = VectorPointPose(layer:l,pose:pose) else { throw Problem.profile }
            let poseArt = try sample.renderedArt(layer:l,pose:pose)
            let m = inverse * sample.world
            let scale = sqrt(abs(m.a*m.d-m.b*m.c))
            guard scale.isFinite else { throw Problem.input }
            if scale < 1e-8 { continue }
            let opacity = pose.effectiveOpacity(l)
            for var s in poseArt.shapes {
                s.opacity *= opacity
                if !hasFill(s) && !hasStroke(s) { continue }
                budget -= s.commands.count
                guard budget >= 0, result.count < 8192 else { throw Problem.complexity }
                s.commands = VectorArt.transformed(s.commands,by:m)
                s.strokeWidth *= scale
                result.append(s)
            }
        }
        guard !result.isEmpty else { throw Problem.overlay }
        return VectorArt(shapes:result)
    }

    @discardableResult static func apply(layerID: UUID, seed: Vec2, gap: Double, color: String,
                                         mode: Mode = .trace, time: Double = 0,
                                         in p: inout Project) throws -> Int {
        guard VectorPointAnimation.valid(seed), (0...16).contains(gap),
              mode == .bake ? color.isEmpty : srgb(color),
              mode.takesGap || gap == 0 else { throw Problem.input }
        let loop = mode == .ring || mode == .seam
        let (i,art) = try destination(layerID,time:time,in:p,changeTopology:!mode.isRecolor && mode != .linked && !loop)
        if loop { return try linkLoop(index:i,seed:seed,color:color,time:time,closingSeam:mode == .seam,in:&p) }
        if mode == .bake {
            guard !p.layers[i].hasPointKeys, p.layers[i].boundBoneIDs.isEmpty,
                  !p.layers[i].hasCurvers, art.hasBucketRegions else { throw Problem.linked }
            let resolved = try art.resolvingBucketRegions()
            guard let slot = try hit(resolved,seed,rejectStroke:true),
                  art.shapes[slot].bucketRole?.isPaint == true else { throw Problem.seed }
            var next = art
            next.shapes[slot] = resolved.shapes[slot]
            if !next.shapes.contains(where:{ $0.bucketRole?.isPaint == true }) {
                for n in next.shapes.indices { next.shapes[n].bucketRole = nil }
            }
            if next.hasPointLabels { try next.validatePointLabels() }
            p.layers[i].art = next
            return next.shapes[slot].commands.count
        }
        if mode.isRecolor {
            let selection = try sample(layerID:layerID,seed:seed,time:time,in:p)
            let sampleColor = solid(art.shapes[selection.index])
            var edited = art, count = 0
            for j in art.shapes.indices where j == selection.index ||
                (mode == .swatch && sampleColor != nil && solid(art.shapes[j]) == sampleColor) {
                let value = art.shapes[j].fillHex
                if value.prefix(7).uppercased() == color.uppercased() { continue }
                edited.shapes[j].fillHex = color + value.dropFirst(7)
                count += 1
            }
            guard count > 0 else { throw Problem.occupied }
            p.layers[i].art = edited
            return count
        }
        let filled: VectorArt, count: Int
        if mode == .linked {
            return try linkRegion(index:i,seed:seed,color:color,time:time,in:&p)
        }
        if mode != .canvas, try hit(art.resolvingBucketRegions(),seed,rejectStroke:false) != nil { throw Problem.occupied }
        if mode == .vector {
            (filled,count) = try BucketTopology(art:art,gap:gap).paint(seed,color)
        } else {
            let fill: VectorShape
            var shapes = art.shapes
            if mode == .canvas {
                let frame = try BucketCanvas.capture(layerID:layerID,time:time,in:p)
                fill = try frame.trace(seed:seed,gap:gap,color:color)
                shapes.append(fill) // a sampled color patch must cover existing paint
            } else {
                let source = mode == .visible ? try visibleArt(layerID:layerID,time:time,in:p) : try art.resolvingInk(at:time)
                fill = try compute(source,seed:seed,gap:gap,color:color)
                shapes.insert(fill,at:0)
            }
            filled = VectorArt(shapes:shapes)
            count = fill.commands.count
        }
        guard PointEditing.points(in:filled).allSatisfy({VectorPointAnimation.valid($0.position)}) else { throw Problem.input }
        // A guide stores shape ordinals. Inserting paint below it must not
        // silently retarget the follower to the new bucket polygon.
        if mode != .canvas, filled.shapes.count > art.shapes.count {
            let followers = p.layers.indices.filter { p.layers[$0].pathFollow?.guide == layerID }
            let locked = p.paintReadOnlyLayers
            guard followers.allSatisfy({ j in
                !locked.contains(p.layers[j].id) && art.shapes.indices.contains(p.layers[j].pathFollow?.shape ?? -1)
            }) else { throw Problem.overlay }
            try p.layers[i].remapPaintScopes { $0 + 1 }
            for j in followers { p.layers[j].pathFollow?.shape += 1 }
        }
        p.layers[i].art = filled
        p.layers[i].bounds = filled.bounds
        return count
    }

    /// Certify disjoint closed components by the separating-axis test on
    /// their control hulls. Containment, touching and intersecting control
    /// hulls fail closed, even where rendered outlines might barely miss.
    static func ringSelection(in art:VectorArt, seed:Vec2, closingSeam:Bool = false) throws -> Set<Int> {
        let invalid:Problem = closingSeam ? .seam : .ring
        guard !art.hasBucketRegions, VectorPointAnimation.valid(seed),
              art.shapes.allSatisfy({ hasStroke($0) && !hasFill($0) && $0.strokeWidth <= 512 })
        else { throw invalid }
        struct Region {
            let slots:Set<Int>
            let curves:[BucketCurve]
            let hull:[Vec2]
            let strokeRadius:Double
        }
        func cross(_ a:Vec2,_ b:Vec2) -> Double { a.x*b.y-a.y*b.x }
        func hull(_ points:[Vec2]) -> [Vec2] {
            let sorted = Set(points).sorted { ($0.x,$0.y) < ($1.x,$1.y) }
            func chain(_ points:[Vec2]) -> [Vec2] {
                var out = [Vec2]()
                for p in points {
                    while out.count >= 2, cross(out[out.count-1]-out[out.count-2],p-out[out.count-1]) <= 0 {
                        out.removeLast()
                    }
                    out.append(p)
                }
                return out
            }
            return Array(chain(sorted).dropLast()) + Array(chain(Array(sorted.reversed())).dropLast())
        }
        func separated(_ l:Region,_ r:Region) -> Bool {
            let margin = l.strokeRadius+r.strokeRadius+1e-6
            for polygon in [l.hull,r.hull] {
                for i in polygon.indices {
                    let edge = polygon[(i+1)%polygon.count]-polygon[i]
                    guard edge.length > 1e-8 else { continue }
                    let axis = edge.normalized.perpendicular
                    let a = l.hull.map { $0.dot(axis) }, b = r.hull.map { $0.dot(axis) }
                    if a.max()!+margin < b.min()! || b.max()!+margin < a.min()! { return true }
                }
            }
            return false
        }
        var regions = [Region]()
        do {
            let slots = Array(art.shapes.indices)
            let groups:[[(slot:Int,reversed:Bool)]]
            if closingSeam {
                groups = [try art.bucketSeam(slots).order]
            } else {
                groups = try art.bucketLoopComponents(slots)
            }
            for order in groups {
                guard let path = try art.bucketLoopPath(order,closingSeam:closingSeam) else { throw invalid }
                let curves = try BucketCurve.read(VectorShape(fillHex:"#000000",commands:path),shape:0)
                let boundary = hull(curves.flatMap { [$0.a,$0.b]+$0.handles })
                guard boundary.count >= 3 else { throw invalid }
                let slots = Set(order.map(\.slot))
                let radius = slots.map { art.shapes[$0].strokeWidth*0.5 }.max() ?? 0
                let region = Region(slots:slots,curves:curves,hull:boundary,strokeRadius:radius)
                guard regions.allSatisfy({ separated($0,region) }) else { throw invalid }
                regions.append(region)
            }
        } catch { throw invalid }
        var selected:Set<Int>?
        var budget = 25_000
        for region in regions {
            var winding = 0
            // A Bézier piece lies within the same error tube as its
            // control hull. If the click is outside every tube, replacing
            // each piece by its chord cannot change winding at the click.
            let error = 0.005
            func certify(_ curve:BucketCurve,_ depth:Int) throws {
                budget -= 1
                guard budget > 0 else { throw Problem.complexity }
                if curve.handles.allSatisfy({ $0.distanceToSegment(curve.a,curve.b) <= error }) {
                    guard seed.distanceToSegment(curve.a,curve.b) > region.strokeRadius+error else { throw Problem.seed }
                    winding += BucketCurve.winding(seed,curve.a,curve.b)
                } else {
                    guard depth > 0 else { throw Problem.complexity }
                    let pair = curve.split(0.5)
                    try certify(pair.0,depth-1); try certify(pair.1,depth-1)
                }
            }
            for curve in region.curves { try certify(curve,12) }
            if winding != 0 {
                guard selected == nil else { throw invalid }
                selected = region.slots
            }
        }
        guard let selected else { throw Problem.seed }
        return selected
    }

    /// Persist only source roles and one empty paint slot. A virtual
    /// closure is a separate explicit mode, never a fallback for a broken
    /// welded ring. The same source/animation remapping applies to both.
    private static func linkLoop(index i:Int,seed:Vec2,color:String,time:Double,closingSeam:Bool,in p:inout Project) throws -> Int {
        let invalid:Problem = closingSeam ? .seam : .ring
        var layer = p.layers[i]
        guard var art = layer.art, !art.hasBucketRegions, let sample = layer.vectorArt(at:time,samplingPaint:false),
              !layer.hasCurvers, layer.boundBoneIDs.isEmpty, !layer.hasPointRig,
              layer.weightOverrides?.isEmpty != false, layer.pointAnimation?.clothLayout == nil,
              !art.hasArtTracks, !art.hasInk, !layer.hasSmartPaint, !layer.hasPoseOffsets,
              art.shapes.allSatisfy({ hasStroke($0) && !hasFill($0) && $0.pointColors == nil })
        else { throw invalid }
        let selected = try ringSelection(in:sample,seed:seed,closingSeam:closingSeam)
        for j in selected { art.shapes[j].bucketRole = .rim }
        var paint = VectorShape(fillHex:color,commands:[]); paint.bucketRole = closingSeam ? .seam : .positive
        art.shapes.insert(paint,at:0)
        do { try art.validatePointLabels() } catch { throw invalid }
        let followers = p.layers.indices.filter { p.layers[$0].pathFollow?.guide == layer.id }
        let locked = p.paintReadOnlyLayers
        guard followers.allSatisfy({ j in
            !locked.contains(p.layers[j].id) && (0..<art.shapes.count-1).contains(p.layers[j].pathFollow?.shape ?? -1)
        }) else { throw Problem.overlay }
        if let track = layer.pointAnimation {
            var aligned = VectorPointAnimation(art:art)
            aligned.keys = track.keys
            try aligned.validate(for:art)
            layer.pointAnimation = aligned
        }
        try layer.remapPaintScopes { $0+1 }
        layer.art = art
        guard let shown = try layer.vectorArt(at:time)?.resolvingBucketRegions(),
              !shown.shapes[0].commands.isEmpty else { throw invalid }
        guard try hit(shown,seed,rejectStroke:true) == 0 else { throw Problem.seed }
        p.layers[i] = layer
        for j in followers { p.layers[j].pathFollow?.shape += 1 }
        return shown.shapes[0].commands.count
    }

    /// Create a source-bound paint slot without inserting a single point
    /// into the authored geometry or its animation. Explicit mode only: the
    /// existing "vector" command continues to produce editable snapshots.
    private static func linkRegion(index i:Int, seed:Vec2, color:String, time:Double,
                                   in p:inout Project) throws -> Int {
        var l = p.layers[i]
        guard var art = l.art, let sample = l.vectorArt(at:time),
              !l.hasCurvers, l.boundBoneIDs.isEmpty, !l.hasPointRig,
              l.weightOverrides?.isEmpty != false, l.pointAnimation?.clothLayout == nil,
              !art.hasArtTracks, !art.hasInk, !l.hasSmartPaint, !l.hasPoseOffsets
        else { throw Problem.linked }
        if art.hasBucketRegions {
            try art.validateBucketRegions()
        } else {
            guard art.shapes.count == 2, !art.hasPointLabels,
                  art.shapes.allSatisfy({ hasStroke($0) && !hasFill($0) }),
                  let rim = art.shapes.firstIndex(where: { $0.commands.last == .close })
            else { throw Problem.linked }
            art.shapes[rim].bucketRole = .rim
            art.shapes[1-rim].bucketRole = .divider
        }
        guard let index = art.shapes.firstIndex(where:{ $0.bucketRole == .divider }),
              let rim = art.shapes.firstIndex(where:{ $0.bucketRole == .rim }),
              sample.shapes.count == art.shapes.count else { throw Problem.linked }
        let divider = sample.shapes[index].commands
        let role:BucketRole
        if let (start,end) = VectorArt.bucketDividerAxis(divider) {
            let d = end-start
            let sign = (seed-start).dot(Vec2(-d.y,d.x))
            guard sign.isFinite, d.length > 1e-7, abs(sign) > 1e-7*d.length else { throw Problem.seed }
            role = sign > 0 ? .positive : .negative
        } else {
            // The seed can be across the endpoint chord while still on the
            // curve's positive side. Hit-test the actual clipped geometry.
            let paths = VectorArt.bucketPaths(rim:sample.shapes[rim].commands,divider:divider)
            guard let path = paths[.positive] else { throw Problem.linked }
            let side = VectorArt(shapes:[VectorShape(fillHex:color,commands:path)])
            role = try hit(side,seed,rejectStroke:false) == nil ? .negative : .positive
        }
        guard !art.shapes.contains(where:{ $0.bucketRole == role }) else { throw Problem.occupied }
        if try hit(sample.resolvingBucketRegions(),seed,rejectStroke:true) != nil { throw Problem.occupied }
        let followers = p.layers.indices.filter { p.layers[$0].pathFollow?.guide == l.id }
        let locked = p.paintReadOnlyLayers
        guard followers.allSatisfy({ j in
            !locked.contains(p.layers[j].id) && art.shapes.indices.contains(p.layers[j].pathFollow?.shape ?? -1)
        }) else { throw Problem.overlay }
        var paint = VectorShape(fillHex:color,commands:[])
        paint.bucketRole = role
        art.shapes.insert(paint,at:0)
        try art.validatePointLabels()
        if let track = l.pointAnimation {
            try track.validate(for:sample)
            var aligned = VectorPointAnimation(art:art)
            aligned.keys = track.keys
            try aligned.validate(for:art)
            l.pointAnimation = aligned
        }
        try l.remapPaintScopes { $0+1 }
        l.art = art
        guard let view = try l.vectorArt(at:time)?.resolvingBucketRegions(),
              !view.shapes[0].commands.isEmpty else { throw Problem.linked }
        guard try hit(view,seed,rejectStroke:true) == 0 else { throw Problem.seed }
        p.layers[i] = l
        for j in followers { p.layers[j].pathFollow?.shape += 1 }
        return view.shapes[0].commands.count
    }

    static func compute(_ art: VectorArt, seed: Vec2, gap: Double, color: String) throws -> VectorShape {
        guard VectorPointAnimation.valid(seed), (0...16).contains(gap), srgb(color) else { throw Problem.input }
        var lines = [Segment]()
        var maxStroke = 1.0
        for (i,shape) in art.shapes.enumerated() {
            let outline = hasStroke(shape), fill = hasFill(shape)
            guard outline || fill else { continue }
            let width = outline ? shape.strokeWidth : 0
            guard width <= 512 else { throw Problem.complexity }
            maxStroke = max(maxStroke,width)
            for curve in try BucketCurve.read(shape,shape:i,implicitClose:fill) {
                for c in curve.chords() {
                    lines.append(Segment(a:c.a,b:c.b,thickness:width))
                    guard lines.count <= 40_000 else { throw Problem.complexity }
                }
            }
        }
        guard !lines.isEmpty else { throw Problem.overlay }
        let x0 = lines.reduce(Double.infinity) { min($0,$1.a.x,$1.b.x) }
        let x1 = lines.reduce(-Double.infinity) { max($0,$1.a.x,$1.b.x) }
        let y0 = lines.reduce(Double.infinity) { min($0,$1.a.y,$1.b.y) }
        let y1 = lines.reduce(-Double.infinity) { max($0,$1.a.y,$1.b.y) }
        let pad = maxStroke+gap+8
        let extent = max(x1-x0,y1-y0) + 2*pad
        guard extent.isFinite, extent > 0, extent <= 11_520 else { throw Problem.complexity }
        let cell = max(1, extent/738)
        let x = x0-pad, y = y0-pad
        let w = Int(ceil((x1-x0+2*pad)/cell))+2, h = Int(ceil((y1-y0+2*pad)/cell))+2
        guard w > 2, h > 2, w*h <= 550_000 else { throw Problem.complexity }
        guard seed.x >= x, seed.y >= y, seed.x < x+Double(w)*cell, seed.y < y+Double(h)*cell else { throw Problem.seed }
        // 0 = passable, 1 = source line, 2 = visited paint region.
        var grid = [UInt8](repeating:0,count:w*h)
        var operations = 0
        for l in lines {
            let a = Vec2((l.a.x-x)/cell,(l.a.y-y)/cell), b = Vec2((l.b.x-x)/cell,(l.b.y-y)/cell)
            let r = max(0.6, l.thickness/(2*cell) - 0.2)
            let lx = max(1,Int(floor(min(a.x,b.x)-r))), hx = min(w-2,Int(ceil(max(a.x,b.x)+r)))
            let ly = max(1,Int(floor(min(a.y,b.y)-r))), hy = min(h-2,Int(ceil(max(a.y,b.y)+r)))
            guard lx <= hx, ly <= hy else { continue }
            operations += (hx-lx+1)*(hy-ly+1)
            guard operations <= 32_000_000 else { throw Problem.complexity }
            for py in ly...hy {
                for px in lx...hx where grid[py*w+px] == 0 {
                    if Vec2(Double(px)+0.5,Double(py)+0.5).distanceToSegment(a,b) <= r { grid[py*w+px] = 1 }
                }
            }
        }
        let origin = Int((seed.y-y)/cell)*w + Int((seed.x-x)/cell)
        return try region(grid:grid,w:w,h:h,origin:origin,gap:gap/cell,color:color) {
            Vec2(x+$0.x*cell,y+$0.y*cell)
        }
    }

    /// Geodesic reconnect: temporarily expand the barriers, then regrow only
    /// the interior up to the original walls. A large gap setting must not
    /// leave an unpainted band between the fill and every stroke.
    static func region(grid source:[UInt8], w:Int,h:Int,origin:Int,gap:Double,color:String,
                       localPoint:(Vec2)->Vec2) throws -> VectorShape {
        guard w > 2, h > 2, w <= 2048, h <= 2048, w*h <= 1_600_000, source.count == w*h,
              source.indices.contains(origin), source[origin] == 0, gap.isFinite, gap >= 0,
              gap <= 64 else { throw Problem.seed }
        var grid = source
        let steps = Int(ceil(gap/2))
        if steps > 0 {
            var frontier = source.indices.filter { source[$0] == 1 }
            for _ in 0..<steps {
                var next = [Int]()
                for v in frontier {
                    let px = v%w, py = v/w
                    guard px > 0, py > 0, px < w-1, py < h-1 else { continue }
                    for n in [v-1,v+1,v-w,v+w,v-w-1,v-w+1,v+w-1,v+w+1] where grid[n] == 0 {
                        grid[n] = 3; next.append(n)
                    }
                }
                frontier = next
            }
        }
        guard grid[origin] == 0 else { throw Problem.seed }
        var queue = [origin], pointer = 0
        grid[origin] = 2
        while pointer < queue.count {
            let v = queue[pointer], px = v%w, py = v/w
            pointer += 1
            guard px > 0, py > 0, px < w-1, py < h-1 else { throw Problem.open }
            for n in [v-1,v+1,v-w,v+w] where grid[n] == 0 {
                grid[n] = 2; queue.append(n)
            }
        }
        var start = 0
        for _ in 0..<steps {
            let end = queue.count
            for i in start..<end {
                let v = queue[i]
                for n in [v-1,v+1,v-w,v+w,v-w-1,v-w+1,v+w-1,v+w+1] where grid[n] == 3 {
                    guard n%w > 0, n%w < w-1, n/w > 0, n/w < h-1 else { throw Problem.open }
                    grid[n] = 2; queue.append(n)
                }
            }
            start = end
        }
        let pitch = w+1
        var edges = Set<Edge>()
        for v in queue {
            let px = v%w, py = v/w, u = py*pitch+px, down = u+pitch
            if grid[v-w] != 2 { edges.insert(Edge(a:u,b:u+1,dir:0)) }
            if grid[v+1] != 2 { edges.insert(Edge(a:u+1,b:down+1,dir:1)) }
            if grid[v+w] != 2 { edges.insert(Edge(a:down+1,b:down,dir:2)) }
            if grid[v-1] != 2 { edges.insert(Edge(a:down,b:u,dir:3)) }
            guard edges.count < 24_000 else { throw Problem.complexity }
        }
        let ordered = edges.sorted { $0.a == $1.a ? $0.dir < $1.dir : $0.a < $1.a }
        let index = Dictionary(grouping:ordered,by: \.a)
        var stream = [PathCommand]()
        func local(_ key: Int) -> Vec2 { localPoint(Vec2(Double(key%pitch),Double(key/pitch))) }
        // Walk each contour, keeping the filled area to the right at a vertex.
        // Hole loops are naturally opposite-winding; no boolean approximation.
        let priority = [1,0,3,2]
        for start in ordered where edges.contains(start) {
            var e = start, loop = [start.a], lastDir = e.dir
            edges.remove(e)
            while e.b != start.a {
                guard let candidates = index[e.b] else { throw Problem.complexity }
                let forward = candidates.filter(edges.contains).min {
                    priority[($0.dir+4-e.dir)%4] < priority[($1.dir+4-e.dir)%4]
                }
                guard let forward else { throw Problem.complexity }
                if forward.dir != lastDir { loop.append(e.b) }
                if loop.count > 4096 { throw Problem.complexity }
                edges.remove(forward); e = forward; lastDir = e.dir
            }
            guard loop.count >= 3 else { continue }
            stream.append(contentsOf:Shapes.polygon(loop.map(local)))
            guard stream.count <= 8192 else { throw Problem.complexity }
        }
        guard !stream.isEmpty else { throw Problem.seed }
        return VectorShape(fillHex:color,commands:stream)
    }
}
