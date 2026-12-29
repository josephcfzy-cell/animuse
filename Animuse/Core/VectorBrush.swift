import Foundation

/// Procedural, editable brushes. Stamps and continuous pressure ribbons become
/// ordinary winding-rule vector paths. No Apple renderer, bitmap cache, tool
/// preset or random number generator is required for later playback/export.
enum VectorBrush {
    enum Family: String, CaseIterable, Codable {
        case paint = "绘画", dry = "肌理", print = "图形", modify = "修整"
    }

    enum Tip: String, Codable, CaseIterable {
        case blob, chisel, chalk, bristle, leaf, star, stamp, eraser, freehand
        var title: String {
            switch self {
            case .blob: return "融合笔"
            case .freehand: return "压感线"
            case .chisel: return "扁锋"
            case .chalk: return "粉彩"
            case .bristle: return "干刷"
            case .leaf: return "叶片"
            case .star: return "星芒"
            case .stamp: return "自绘印章"
            case .eraser: return "矢量橡皮"
            }
        }
        var family: Family {
            switch self {
            case .blob, .chisel, .freehand: return .paint
            case .bristle, .chalk: return .dry
            case .leaf, .star, .stamp: return .print
            case .eraser: return .modify
            }
        }
        var usesSpace: Bool { family == .print || self == .chalk }
        var usesSeed: Bool { family == .dry }
        var usesAngle: Bool { family == .print || self == .chisel || self == .bristle }
    }

    enum Problem: LocalizedError {
        case parameters, texture, layer, visibility, locked, transform, topology, complex, miss, style
        var errorDescription: String? {
            switch self {
            case .parameters: return "笔迹参数不合法。检查颜色、压力、画布坐标和播放时间。"
            case .texture: return "印章纹理为空或格式不支持。请选有墨量的图片或绘制纹理格。"
            case .layer: return "请选择要编辑的矢量图层或画格。橡皮不能在空白层上工作。"
            case .visibility: return "当前图层、父组或画稿不可见，请在可见的画格上落笔。"
            case .locked: return "关联工程的画稿为只读，请改源工程，或新建本地画笔层。"
            case .transform: return "当前图层无法逆变换，或使用三维取景。请先恢复平面视图与非零缩放。"
            case .topology: return "请先烘焙逐点/变形动画，或在没有骨骼权重的普通矢量图层上绘制。"
            case .complex: return "笔迹过于复杂，请分笔、放大间距、降低纹理密度或新建图层。"
            case .miss: return "这次没有擦到可见的矢量画稿。"
            case .style: return "不能直接擦除液态形状、渐变、线型动画或带锚点标记的轮廓。请先解除联动、显示锚点或转成普通画稿。"
            }
        }
    }

    static let sampleTexture = [
        "00012000", "00133200", "01233320", "13300331",
        "13300331", "02333210", "00233100", "00021000"
    ].joined()

    static func validTexture(_ text: String?) -> Bool {
        guard let text, text.utf8.count == 64 else { return false }
        return text.utf8.allSatisfy { (48...51).contains($0) } && text.utf8.contains { $0 != 48 }
    }

    static func colorIsValid(_ color: String) -> Bool {
        color.utf8.count == 7 && color.first == "#" && color.utf8.dropFirst().allSatisfy {
            (48...57).contains($0) || (65...70).contains($0) || (97...102).contains($0)
        }
    }

    /// Existing layer: sample and invert current parent, object and flat plane
    /// transform. A cel hold is split by copying the current drawing, never by
    /// changing what appeared before the requested frame. No implicit file I/O.
    @discardableResult
    static func apply(layerID: UUID?, tip: Tip, points: [Vec2], pressure: [Double] = [],
                      width: Double, color: String = "#252937", spacing: Double = 1,
                      angle: Double = 0, seed: Int = 1, texture: String? = nil,
                      imageStamp: ImageStamp? = nil, pressureOpacity: Int = 0, fixedWidth: Bool = false,
                      time: Double = 0,
                      in project: inout Project) throws -> UUID {
        guard time.isFinite, time >= 0, time <= project.duration, time < 86_400 else { throw Problem.parameters }
        guard !project.isPerspectiveCamera else { throw Problem.transform }
        guard layerID != nil || tip != .eraser else { throw Problem.layer }
        let paint = try footprint(tip: tip, points: points, pressure: pressure, width: width, color: color,
                                  spacing: spacing, angle: angle, seed: seed, texture: texture, imageStamp: imageStamp,
                                  pressureOpacity: pressureOpacity, fixedWidth: fixedWidth)
        var draft = project
        var t = time
        let target: UUID
        if let layerID {
            guard !linked(layerID, in: project) else { throw Problem.locked }
            if let root = CelExposure.parent(for: layerID, in: project) {
                t = try CelExposure.frameTime(time, in: project)
                guard !linked(root, in: project), let source = CelExposure.active(rootID: root, at: t, in: project),
                      !linked(source.id, in: project), layerID == root || source.id == layerID,
                      Pose(project: project, time: t).activeChild[root] == source.id
                else { throw Problem.visibility }
                if CelExposure.rows(rootID: root, in: project).contains(where: { abs($0.time - t) <= 1e-8 }) {
                    target = source.id
                } else {
                    target = try CelExposure.stamp(rootID: root, at: t, mode: .duplicate, in: &draft)
                }
            } else { target = layerID }
        } else {
            guard draft.maxOrder <= Int.max - 10, draft.layers.count < 4096 else { throw Problem.complex }
            let n = draft.layers.filter { $0.tags.contains("vector-brush") }.count + 1
            let layer = Layer(name: "\(tip.title) \(n)", kind: .vector, order: draft.maxOrder + 10,
                              tags: ["vector-brush", "drawn", "brush:" + tip.rawValue])
            target = layer.id
            draft.layers.append(layer)
        }
        guard let i = draft.layerIndex(target), draft.layers[i].kind == .vector else { throw Problem.layer }
        let layer = draft.layers[i]
        guard !layer.hasPointKeys, !layer.hasSmartShapes, !layer.hasCurvers, layer.boundBoneIDs.isEmpty,
              layer.weightOverrides?.isEmpty != false else { throw Problem.topology }
        let pose = Pose(project: draft, time: t)
        guard pose.isVisible(layer) else { throw Problem.visibility }
        guard let transform = pose.layerTransform[target], transform.array.allSatisfy({ $0.isFinite }),
              abs(transform.a * transform.d - transform.b * transform.c) > 1e-10 else { throw Problem.transform }
        var source = paint
        if tip == .freehand {
            // A scalar pressure width can preserve world-space pen geometry
            // only under a similarity transform (reflection is fine).
            let x = Vec2(transform.a,transform.b), y = Vec2(transform.c,transform.d)
            let scale = x.length
            guard scale > 1e-8, abs(scale-y.length) <= 1e-8 * scale,
                  abs(x.dot(y)) <= 1e-8 * scale * scale else { throw Problem.transform }
            for i in source.shapes.indices {
                source.shapes[i].strokeWidth /= scale
                if var profile = source.shapes[i].ink {
                    for j in profile.stops.indices { profile.stops[j].width /= scale }
                    source.shapes[i].ink = profile
                }
                guard (0...512).contains(source.shapes[i].strokeWidth) else { throw Problem.transform }
            }
        }
        let local = source.transformed(by: transform.inverted)
        try checkGeometry(local)
        var shapes = layer.art?.shapes ?? []
        if tip == .eraser {
            guard let art = layer.art, !art.isEmpty else { throw Problem.layer }
            guard !art.hasLiquidShapes else { throw Problem.style }
            try checkGeometry(art)
            var surviving = [Int:Int]()
            shapes = try subtract(local.shapes[0], from: shapes, surviving:&surviving)
            try draft.layers[i].remapPaintScopes { surviving[$0] }
        } else if tip == .blob, let top = shapes.last, top.fillHex.lowercased() == color.lowercased(),
                  top.gradient == nil, top.strokeHex == nil, top.opacity == 1, top.ink == nil, !top.hasPointLabels,
                  top.liquidMode == .normal, top.liquidHollow != true, top.liquidRounding == nil,
                  top.commands.count <= 2048, top.commands.last == .close,
                  overlaps(VectorArt.computeBounds([top]), local.bounds) {
            // Merge only like-coloured adjacent paint; never re-stack art over
            // different coloured intervening shapes.
            let path = try union(top.commands, local.shapes[0].commands)
            guard !path.isEmpty else { throw Problem.complex }
            shapes[shapes.count - 1].commands = path
        } else {
            shapes.append(contentsOf: local.shapes)
        }
        let art = VectorArt(shapes: shapes)
        try checkGeometry(art)
        if art.hasPointLabels { try art.validatePointLabels() }
        if art.hasInk { try art.validateInk() }
        if art.hasLiquidShapes { try art.validateLiquidShapes() }
        draft.layers[i].art = art
        draft.layers[i].bounds = art.isEmpty ? .zero : art.bounds
        if layerID == nil { draft.layers[i].pivot = art.bounds.center }
        project = draft
        return target
    }

    private static func linked(_ id: UUID, in p: Project) -> Bool {
        p.linkedSceneList.contains { $0.groupID == id || $0.layers.values.contains(id) }
        || p.layer(id)?.tags.contains(where: { $0.hasPrefix("animuse:linked:") }) == true
    }

    private static func checkGeometry(_ art: VectorArt) throws {
        guard art.shapes.count <= 2000, art.shapes.reduce(0, { $0 + $1.commands.count }) <= 32_768,
              art.bounds.width <= 32_768, art.bounds.height <= 32_768,
              PointEditing.points(in: art).allSatisfy({ VectorPointAnimation.valid($0.position) })
        else { throw Problem.complex }
    }

    private static func overlaps(_ a: Rect, _ b: Rect) -> Bool {
        a.maxX >= b.minX && a.maxY >= b.minY && b.maxX >= a.minX && b.maxY >= a.minY
    }

    private struct Dab {
        var p: Vec2
        var r: Double
        // Source sample, not inferred from the eventual width. All other
        // brushes keep this nil and retain their existing reduction rules.
        var force: Double? = nil
        func lerp(_ other: Dab, _ u: Double) -> Dab {
            Dab(p: p.lerp(other.p,u), r: r + (other.r-r)*u)
        }
    }

    /// Used by the live preview, Shelf's pressure test card, touch commit and AI.
    static func nibTransform(_ radians:Double) -> AffineTransform {
        .rotation(radians:radians-0.68) * .scale(1,0.29)
    }

    /// The same split nib for sampled gestures and analytic brush paths.
    /// Each station consumes the original two signed pressure samples.
    struct Strand {
        let offset,gain:[Double]
        let radius,opacity:Double
        init(_ strand:Int,count:Int,rng:inout SeededRandom) {
            let centre=Double(strand)/3.9-0.89+rng.range(-0.035,0.035)
            let size=rng.range(0.065,0.158)
            var offsets=[Double](),radii=[Double]()
            offsets.reserveCapacity(count)
            radii.reserveCapacity(count)
            for _ in 0..<count {
                offsets.append(centre+rng.range(-0.045,0.045))
                radii.append(rng.range(0.55,1.22))
            }
            offset=offsets
            radius=size
            gain=radii
            opacity=rng.range(0.52,0.98)
        }
    }

    static func footprint(tip: Tip, points: [Vec2], pressure: [Double] = [], width: Double, color: String,
                          spacing: Double = 1, angle: Double = 0, seed: Int = 1, texture: String? = nil,
                          imageStamp: ImageStamp? = nil, pressureOpacity: Int = 0, fixedWidth: Bool = false,
                          diameters:[Double]? = nil) throws -> VectorArt {
        // Authored drawing commands can specify the diameter of each
        // knot directly. Keep Pencil pressure calibration for the editor.
        if let diameters {
            guard width.isFinite,width>=1,tip == .chisel || tip == .bristle,pressure.isEmpty,
                  diameters.count==points.count,diameters.allSatisfy({ (0...width).contains($0) }),
                  diameters.contains(where:{ $0>0 }) else { throw Problem.parameters }
        }
        guard tip == .freehand || (pressureOpacity == 0 && !fixedWidth),
              (1...512).contains(points.count), points.allSatisfy(VectorPointAnimation.valid),
              pressure.isEmpty || pressure.count == points.count, pressure.allSatisfy({ (0...1).contains($0) }),
              (1...256).contains(width), (0.25...4).contains(spacing), (-360...360).contains(angle),
              (0...1_000_000).contains(seed), colorIsValid(color) else { throw Problem.parameters }
        if imageStamp != nil {
            guard tip == .stamp, texture == nil else { throw Problem.texture }
        } else {
            guard tip == .stamp ? validTexture(texture) : texture == nil else { throw Problem.texture }
        }
        if tip == .freehand {
            return VectorArt(shapes:[try freehand(points,pressure:pressure,width:width,color:color,smooth:true,closed:false,
                                                   pressureOpacity:pressureOpacity,fixedWidth:fixedWidth)])
        }
        var knots: [Dab] = []
        for (i, p) in points.enumerated() {
            let force = pressure.isEmpty ? 1 : pressure[i]
            let r = diameters.map { $0[i]*0.5 } ?? width * (0.08 + 0.42 * force)
            if let last = knots.last, p.distance(to: last.p) < 1e-6 {
                knots[knots.count-1].r = max(last.r, r)
            } else { knots.append(Dab(p: p, r: r)) }
        }
        let rad = angle * Angle.deg2rad
        var shapes = [VectorShape]()
        switch tip {
        case .freehand: throw Problem.parameters
        case .blob, .eraser, .chisel:
            let simple = diameters == nil ? reduced(knots, tolerance: min(0.45, width*0.04)) : knots
            let transform: AffineTransform = tip == .chisel
                ? nibTransform(rad) : .identity
            let inverse = transform.inverted
            let samples = simple.map { Dab(p: inverse.apply($0.p), r: $0.r) }
            let path = VectorArt.transformed(sweep(samples), by: transform)
            shapes.append(VectorShape(fillHex: color, commands: path))
        case .bristle:
            var rng = SeededRandom(seed: seed)
            let simple = diameters == nil ? reduced(knots, tolerance: min(0.7, width*0.065)) : knots
            for strand in 0..<8 {
                let fibre=Strand(strand,count:simple.count,rng:&rng)
                var trace = [Dab]()
                for i in simple.indices {
                    let a = simple[max(0,i-1)], b = simple[min(i+1,simple.count-1)], d = simple[i]
                    let normal = (a.p == b.p ? Vec2.unitY : (b.p-a.p).normalized.perpendicular).rotated(by: rad)
                    let q = d.p + normal * (d.r*fibre.offset[i])
                    trace.append(Dab(p:q,r:d.r*fibre.radius*fibre.gain[i]))
                }
                shapes.append(VectorShape(fillHex: color, commands: sweep(trace), opacity:fibre.opacity))
            }
        case .leaf, .star, .chalk, .stamp:
            var rng = SeededRandom(seed: seed)
            let step = max(1.25, width * spacing * (tip == .chalk ? 0.24 : 1.13))
            let stamp = try imageStamp?.template() ?? template(tip: tip, texture: texture)
            var count = 0
            func put(_ sample: Dab, _ tangent: Vec2) throws {
                let motif = tip == .chalk ? chalk(using: &rng) : stamp
                let transverse = tip == .leaf ? tangent.angle : 0
                let m = AffineTransform.translation(sample.p) * .rotation(radians: rad + transverse)
                    * .scale(sample.r, sample.r)
                for var part in motif {
                    count += part.commands.count
                    guard count <= 8192 else { throw Problem.complex }
                    part.commands = VectorArt.transformed(part.commands, by: m)
                    if imageStamp?.channel != .color { part.fillHex = color }
                    shapes.append(part)
                }
            }
            let initial = knots.count > 1 ? knots[1].p - knots[0].p : .unitX
            try put(knots[0], initial)
            var remaining = step
            for i in knots.indices.dropFirst() {
                let a = knots[i-1], b = knots[i], v = b.p-a.p, length = v.length
                while remaining <= length + 1e-8 {
                    try put(a.lerp(b,min(1,remaining/length)),v)
                    remaining += step
                }
                remaining -= length
            }
        }
        let art = VectorArt(shapes: shapes)
        guard !art.isEmpty, art.shapes.reduce(0, { $0 + $1.commands.count }) <= 8192 else { throw Problem.complex }
        return art
    }

    /// Editable centreline and one independent width stop per surviving point.
    /// Width-aware compaction never discards a pressure peak just because its
    /// coordinates are on a straight line. Mouse/stylus-neutral strokes keep
    /// the existing constant-width, simplified-path behaviour.
    static func freehand(_ points:[Vec2], pressure:[Double], width:Double, color:String,
                         smooth:Bool, closed:Bool, guided:Bool = false,
                         pressureOpacity:Int = 0, fixedWidth:Bool = false) throws -> VectorShape {
        guard (0...100).contains(pressureOpacity), !fixedWidth || pressureOpacity > 0,
              pressureOpacity == 0 || (!closed && !guided && !pressure.isEmpty),
              (2...512).contains(points.count), points.allSatisfy(VectorPointAnimation.valid),
              pressure.isEmpty || pressure.count == points.count,
              pressure.allSatisfy({ (0...1).contains($0) }), (1...256).contains(width),
              colorIsValid(color) else { throw Problem.parameters }
        if guided && points[0].distance(to:points[points.count-1]) <= 1e-6 { throw Problem.parameters }
        let p = pressure.isEmpty ? Array(repeating:1.0,count:points.count) : pressure
        let pen = closed ? HexColor.darker(color,0.3) : color
        let fill = closed ? color : "#00000000"
        let steady = (p.max() ?? 1) - (p.min() ?? 1) < 0.012
        if pressureOpacity == 0 && steady {
            let reduced = guided ? points : PathBuilder.simplify(PathBuilder.decimate(points,minDistance:3),tolerance:2.5)
            guard reduced.count >= 2 else { throw Problem.parameters }
            let commands = guided ? Shapes.line(reduced[0],reduced[reduced.count-1]) : (smooth ? PathBuilder.smoothPath(reduced,closed:closed) : PathBuilder.polygonPath(reduced,closed:closed))
            return VectorShape(fillHex:fill,strokeHex:pen,strokeWidth:width*max(0.25,p.reduce(0,+)/Double(p.count)),commands:commands)
        }
        // Keep the old low-variance width rule, but no longer throw away
        // faint pressure variations when opacity is the channel being drawn.
        let steadyWidth = width * max(0.25,p.reduce(0,+)/Double(p.count))
        var samples:[Dab] = []
        for (i,v) in points.enumerated() {
            let dynamic = steady ? steadyWidth : width*(0.16+0.84*p[i])
            let dab = Dab(p:v,r:(fixedWidth ? width : dynamic)*0.5,force:pressureOpacity > 0 ? p[i] : nil)
            if let last = samples.last, last.p.distance(to:v) < 1e-6 {
                samples[samples.count-1].r = max(last.r,dab.r)
                if let force = dab.force { samples[samples.count-1].force = max(last.force ?? 0,force) }
            } else { samples.append(dab) }
        }
        let filtered = reduced(samples,tolerance:min(0.45,width*0.035))
        guard filtered.count >= 2 else { throw Problem.parameters }
        let path = filtered.map(\.p)
        let commands = smooth ? PathBuilder.smoothPath(path,closed:closed) : PathBuilder.polygonPath(path,closed:closed)
        let baseWidth = steady && !fixedWidth ? steadyWidth : width
        var source = VectorShape(fillHex:fill,strokeHex:pen,strokeWidth:baseWidth,commands:commands)
        let anchors = commands.indices.filter { commands[$0].endPoint != nil }
        guard anchors.count >= filtered.count else { throw Problem.complex }
        var ink = InkProfile()
        ink.stops = anchors.enumerated().map { i,c in
            let dab = filtered[i % filtered.count]
            let capture = dab.force.map {
                InkStop.Pressure(force:$0,strength:pressureOpacity,pigment:.init(source:pen))
            }
            return InkStop(command:c,width:2*dab.r,hex:capture?.applying(to:pen) ?? pen,time:nil,pressure:capture)
        }
        if pressureOpacity > 0 {
            guard let summary = ink.pressureSummary, summary.maximum > 0 else { throw Problem.parameters }
        }
        source.ink = ink
        try VectorArt(shapes:[source]).validateInk()
        return source
    }

    private static func template(tip: Tip, texture: String?) throws -> [VectorShape] {
        switch tip {
        case .leaf:
            let a = Vec2(-1,0), b = Vec2(1,0)
            return [VectorShape(fillHex: "", commands: [
                .move(a),.cubic(c1:Vec2(-0.39,-0.82),c2:Vec2(0.33,-0.62),to:b),
                .cubic(c1:Vec2(0.45,0.47),c2:Vec2(-0.34,0.84),to:a),.close])]
        case .star:
            let polygon = (0..<10).map { i -> Vec2 in
                let angle = (Double(i)*0.2-0.5)*Double.pi
                return Vec2(cos(angle),sin(angle)) * (i.isMultiple(of: 2) ? 1 : 0.43)
            }
            return [VectorShape(fillHex: "", commands: Shapes.polygon(polygon))]
        case .stamp:
            guard let texture, validTexture(texture) else { throw Problem.texture }
            let pixels = Array(texture.utf8).map { Int($0)-48 }
            var motif: [VectorShape] = []
            for strength in 1...3 {
                var path: [PathCommand] = []
                // Run-length vectorization. Each density has a single winding
                // fill, so abutting cells at the same level cannot form seams.
                for y in 0..<8 {
                    var x = 0
                    while x < 8 {
                        guard pixels[y*8+x] == strength else { x += 1; continue }
                        let start = x
                        while x < 8 && pixels[y*8+x] == strength { x += 1 }
                        let r = Rect(minX:Double(start)/4-1, minY:Double(y)/4-1,
                                     maxX:Double(x)/4-1, maxY:Double(y+1)/4-1)
                        path += Shapes.rect(r)
                    }
                }
                if !path.isEmpty { motif.append(VectorShape(fillHex:"",commands:path,opacity:Double(strength)/3)) }
            }
            return motif
        default: return []
        }
    }

    /// Pitted particles with a sparse outer fringe. Three independent densities
    /// stop the texture from behaving like a single jittered solid outline.
    private static func chalk(using rng: inout SeededRandom) -> [VectorShape] {
        var paths = [[PathCommand]](repeating: [],count:3)
        for i in 0..<11 {
            let theta = rng.next() * 2 * Double.pi
            let radius = rng.next().squareRoot() * (i < 3 ? 0.62 : 0.99)
            let center = Vec2(cos(theta),sin(theta)) * radius
            let rx = rng.range(0.072,0.27), ry = rx*rng.range(0.44,0.94)
            let theta2 = rng.next()*Double.pi
            let d = Vec2(rx,0).rotated(by: theta2)
            let n = Vec2(0,ry).rotated(by: theta2)
            paths[i%3] += Shapes.polygon([center-d,center-n,center+d,center+n])
        }
        return paths.enumerated().map { index, path in
            VectorShape(fillHex:"", commands:path, opacity:[0.28,0.58,0.83][index])
        }
    }

    /// Geometric RDP alone would remove a pressure peak on a straight stroke.
    /// Keep the knot if either centre position OR interpolated radius differs.
    private static func reduced(_ knots: [Dab], tolerance: Double) -> [Dab] {
        guard knots.count > 2 else { return knots }
        var keep = [Bool](repeating:false,count:knots.count)
        keep[0] = true; keep[knots.count-1] = true
        var queue = [(0,knots.count-1)]
        while let (a,b) = queue.popLast() {
            let u = knots[b].p-knots[a].p, length2 = u.dot(u)
            var largest = tolerance, index = a
            for i in (a+1)..<b {
                let w = knots[i].p-knots[a].p
                let s = length2 > 1e-10 ? max(0,min(1,w.dot(u)/length2)) : 0
                let projected = knots[a].lerp(knots[b],s)
                var error = max(projected.p.distance(to:knots[i].p),abs(projected.r-knots[i].r))
                // Keep pressure excursions larger than half an alpha code
                // at full response, even on a straight, fixed-width stroke.
                if let l = knots[a].force, let r = knots[b].force, let f = knots[i].force {
                    error = max(error, abs(l+(r-l)*s-f) * 510 * tolerance)
                }
                if error > largest { largest = error; index = i }
            }
            if index != a {
                keep[index] = true
                queue.append((a,index)); queue.append((index,b))
            }
        }
        return knots.indices.compactMap { keep[$0] ? knots[$0] : nil }
    }

    /// A linearly changing pressure produces the convex hull of the endpoint
    /// discs. Tangencies stay exact even when one disc contains the other.
    /// All contours have the same winding: doubled-back lines never cancel.
    private static func sweep(_ samples: [Dab]) -> [PathCommand] {
        guard let first = samples.first else { return [] }
        if samples.count == 1 { return Shapes.circle(center:first.p,r:first.r) }
        var path: [PathCommand] = []
        func arc(_ dab: Dab, from start: Double, span: Double) {
            if dab.r==0 { return }
            let pieces = max(1,Int(ceil(span/(Double.pi/2))))
            let step = span/Double(pieces), control = (4.0/3)*tan(step/4)
            for i in 0..<pieces {
                let a = start + step*Double(i)
                let u = Vec2(cos(a),sin(a))*dab.r
                let v = Vec2(cos(a+step),sin(a+step))*dab.r
                path.append(.cubic(c1:dab.p+u+u.perpendicular*control,
                                   c2:dab.p+v-v.perpendicular*control, to:dab.p+v))
            }
        }
        for i in samples.indices.dropFirst() {
            let a = samples[i-1], b = samples[i]
            let v = b.p - a.p
            if v.length <= abs(a.r - b.r) + 1e-7 {
                let big = a.r > b.r ? a : b
                path += Shapes.circle(center: big.p, r: big.r)
                continue
            }
            let h = acos((a.r-b.r)/v.length), k = v.angle
            let top = Vec2(cos(k-h),sin(k-h)), bottom = Vec2(cos(k+h),sin(k+h))
            path.append(.move(a.p+top*a.r)); path.append(.line(b.p+top*b.r))
            arc(b,from:k-h,span:2*h)
            path.append(.line(a.p+bottom*a.r))
            arc(a,from:k+h,span:2*Double.pi-2*h)
            path.append(.close)
        }
        return path
    }

    private static func union(_ a:[PathCommand], _ b:[PathCommand]) throws -> [PathCommand] {
        do { return try LiquidBoundary.compose(a,b,.add,0) }
        catch { throw Problem.complex }
    }

    /// Expand ordinary round-cap, round-join strokes only when hit. No white
    /// paint, no hidden layers, and crucially no new outline along an erasure.
    private static func outlined(_ shape: VectorShape) throws -> [PathCommand] {
        let r = shape.strokeWidth/2
        guard r.isFinite && r > 0 && r <= 512 else { throw Problem.style }
        var trace: [Dab] = [], result: [PathCommand] = []
        func cap() throws {
            if trace.count > 1 {
                let simplified = reduced(trace,tolerance:0.08)
                let segments = sweep(simplified)
                result.append(contentsOf:segments)
                guard result.count <= 8192 else { throw Problem.complex }
            }
            trace.removeAll(keepingCapacity:true)
        }
        func line(_ p:Vec2) throws {
            guard trace.count < 1024 else { throw Problem.complex }
            if trace.last?.p != p { trace.append(Dab(p:p,r:r)) }
        }
        func cubic(_ p:Vec2, _ a:Vec2, _ b:Vec2, _ q:Vec2, _ depth:Int) throws {
            if depth >= 10 || (a.distanceToSegment(p,q) <= 0.12 && b.distanceToSegment(p,q) <= 0.12) {
                try line(q)
                return
            }
            let (l,r) = PointEditing.splitCubic(p,a,b,q,0.5)
            try cubic(p,l.0,l.1,l.2,depth+1)
            try cubic(l.2,r.0,r.1,q,depth+1)
        }
        for cmd in shape.commands {
            switch cmd {
            case .move(let p): try cap(); try line(p)
            case .line(let p): try line(p)
            case .quad(let c,let q):
                guard let p = trace.last?.p else { throw Problem.style }
                try cubic(p,p.lerp(c,2.0/3),q.lerp(c,2.0/3),q,0)
            case .cubic(let a,let b,let q):
                guard let p = trace.last?.p else { throw Problem.style }
                try cubic(p,a,b,q,0)
            case .close:
                if let start = trace.first { try line(start.p) }
                try cap()
            }
        }
        try cap()
        return result
    }

    private static func closeFilled(_ path:[PathCommand]) -> [PathCommand] {
        var out: [PathCommand] = [], open = false
        for cmd in path {
            if case .move = cmd {
                if open { out.append(.close) }
                open = true
            }
            if case .close = cmd { open = false }
            out.append(cmd)
        }
        if open { out.append(.close) }
        return out
    }

    private static func subtract(_ tool: VectorShape, from shapes:[VectorShape], surviving:inout [Int:Int]) throws -> [VectorShape] {
        let extent = VectorArt.computeBounds([tool])
        let cutter = try union([], tool.commands)
        guard !cutter.isEmpty else { throw Problem.miss }
        var changed = false, checks = 0
        var output = [VectorShape]()
        for (slot,shape) in shapes.enumerated() {
            surviving[slot] = output.count
            guard shape.opacity > 0, overlaps(extent, VectorArt.computeBounds([shape])) else {
                output.append(shape); continue
            }
            guard shape.gradient == nil, shape.ink == nil, !shape.hasPointLabels else { throw Problem.style }
            var solids: [VectorShape] = []
            if HexColor.parse(shape.fillHex).a > 0.001 {
                solids.append(VectorShape(fillHex:shape.fillHex, commands:closeFilled(shape.commands),opacity:shape.opacity))
            }
            if let stroke = shape.strokeHex, shape.strokeWidth > 0, HexColor.parse(stroke).a > 0.001 {
                let border = try outlined(shape)
                if !border.isEmpty { solids.append(VectorShape(fillHex:stroke,commands:border,opacity:shape.opacity)) }
            }
            var parts = [VectorShape](), hit = false
            for var solid in solids {
                checks += cutter.count + solid.commands.count
                guard checks <= 180_000 else { throw Problem.complex }
                do {
                    let inside = try LiquidBoundary.compose(solid.commands,cutter,.intersect,0)
                    if !inside.isEmpty {
                        hit = true
                        solid.commands = try LiquidBoundary.compose(solid.commands,cutter,.subtract,0)
                    }
                } catch { throw Problem.complex }
                if !solid.commands.isEmpty { parts.append(solid) }
            }
            // Erasing even part of a stroke may split fill and outline into
            // separate solids, so a scoped dial has no safe unique successor.
            if hit { surviving[slot] = nil; output += parts; changed = true } else { output.append(shape) }
        }
        guard changed else { throw Problem.miss }
        return output
    }
}

extension VectorBrush {
    /// Brush library lives in per-device user defaults. Only editable vector
    /// geometry is saved in documents, never a reference to a private palette.
    struct Recipe: Codable, Hashable {
        var tip = Tip.blob
        var width: Double = 30
        var color = "#EC885D"
        var spacing: Double = 1
        var angle: Double = 0
        var seed: Int = 1
        var texture = VectorBrush.sampleTexture
        var imageStamp: ImageStamp?
        // Missing fields in existing favourites mean the legacy pen.
        var pressureOpacity: Int?
        var fixedWidth: Bool?
        var activePressureOpacity: Int { tip == .freehand ? (pressureOpacity ?? 0) : 0 }
        var activeFixedWidth: Bool { activePressureOpacity > 0 && fixedWidth == true }
        var activeImage: ImageStamp? { tip == .stamp ? imageStamp : nil }
        var stamp: String? { tip == .stamp && imageStamp == nil ? texture : nil }

        var valid: Bool {
            VectorBrush.colorIsValid(color) && (1...256).contains(width)
                && (0.25...4).contains(spacing) && (-360...360).contains(angle)
                && (0...1_000_000).contains(seed)
                && texture.utf8.count == 64 && texture.utf8.allSatisfy { (48...51).contains($0) }
                && (0...100).contains(pressureOpacity ?? 0)
                && imageStamp?.valid != false
                && (tip != .stamp || imageStamp != nil || VectorBrush.validTexture(texture))
        }

        func preview(points: [Vec2], pressure: [Double]) throws -> VectorArt {
            try VectorBrush.footprint(tip:tip, points:points, pressure:pressure, width:width,
                color:tip == .eraser ? "#F26B85" : color, spacing:spacing, angle:angle, seed:seed, texture:stamp,
                imageStamp:activeImage,pressureOpacity:activePressureOpacity,fixedWidth:activeFixedWidth)
        }

        @discardableResult func apply(layerID: UUID?, points: [Vec2], pressure: [Double], time: Double,
                                      in p: inout Project) throws -> UUID {
            try VectorBrush.apply(layerID:layerID, tip:tip, points:points, pressure:pressure, width:width,
                                  color:color, spacing:spacing, angle:angle, seed:seed, texture:stamp,
                                  imageStamp:activeImage,pressureOpacity:activePressureOpacity,
                                  fixedWidth:activeFixedWidth,time:time, in:&p)
        }
    }

    struct Preset: Codable, Identifiable, Hashable {
        let id: UUID
        var folder: String
        var name: String
        var recipe: Recipe
        static func validName(_ s: String) -> Bool {
            (1...32).contains(s.count) && s.utf8.count <= 96 && s == s.trimmingCharacters(in:.whitespacesAndNewlines)
                && s.rangeOfCharacter(from:.controlCharacters) == nil
        }
        static func load(_ data: Data) -> [Preset] {
            // 48 64x64 RGBA dabs, bounded even with base64 slash escaping.
            guard data.count <= 2_200_000, let presets = try? JSONDecoder().decode([Preset].self,from:data),
                  presets.count <= 48, Set(presets.map(\.id)).count == presets.count,
                  presets.allSatisfy({ validName($0.folder) && validName($0.name) && $0.recipe.valid })
            else { return [] }
            return presets
        }
    }

    struct Touch {
        let document: UUID
        let revision: Int
        let time: Double
        let recipe: Recipe
        let layer: UUID?
        let requireSelection: Bool

        /// A finger has no force sensor. Disable only this gesture's capture,
        /// not the user's active preset or the next Pencil gesture.
        func withoutForceSensor() -> Touch {
            var local = recipe
            local.pressureOpacity = nil
            return Touch(document:document,revision:revision,time:time,recipe:local,
                         layer:layer,requireSelection:requireSelection)
        }
    }
}

extension VectorBrush {
    /// A local, bounded brush snapshot, not a reference to an image layer or
    /// a file name. Mask recipes retain only one coverage byte per cell.
    /// Color recipes hold straight RGBA with zero RGB for transparent pixels.
    struct ImageStamp: Codable, Hashable {
        enum Channel: String, Codable, CaseIterable {
            case alpha, dark, color
            var title: String {
                switch self {
                case .alpha: return "透明度"
                case .dark: return "暗度"
                case .color: return "原色"
                }
            }
        }
        let channel: Channel
        let edge: Int
        let width: Int
        let height: Int
        let pixels: Data
        static let edges = [8,16,32,64]

        private static func count(_ n:Int, _ longer:Int, _ edge:Int) -> Int {
            max(1,(n*edge + longer/2)/longer)
        }
        var columns:Int { Self.count(width,max(width,height),edge) }
        var rows:Int { Self.count(height,max(width,height),edge) }
        var valid: Bool {
            guard Self.edges.contains(edge), (1...512).contains(width), (1...512).contains(height) else { return false }
            let stride = channel == .color ? 4 : 1
            guard pixels.count == columns*rows*stride else { return false }
            var painted = false
            let bytes = [UInt8](pixels)
            for i in Swift.stride(from:0,to:bytes.count,by:stride) {
                if bytes[i+stride-1] > 0 { painted = true }
                else if stride == 4 && (bytes[i] | bytes[i+1] | bytes[i+2]) != 0 { return false }
            }
            return painted
        }

        /// Integrate the entire footprint, in integer grid units, including
        /// fractional source pixels at the boundaries. Area averaging must
        /// precede unpremultiplication to avoid halos next to clear pixels.
        init(_ surface:MeshStage.Surface, channel:Channel, edge:Int) throws {
            let w = surface.width, h = surface.height
            guard Self.edges.contains(edge), (1...512).contains(w), (1...512).contains(h),
                  surface.rgba.count == w*h*4 else { throw Problem.texture }
            let cols = Self.count(w,max(w,h),edge), rows = Self.count(h,max(w,h),edge)
            let bytes = [UInt8](surface.rgba)
            var result = Data(capacity:cols*rows*(channel == .color ? 4 : 1))
            let area = w*h
            for y in 0..<rows {
                let y0 = y*h, y1 = y0+h
                for x in 0..<cols {
                    let x0 = x*w, x1 = x0+w
                    var r = 0, g = 0, b = 0, a = 0
                    for py in (y0/rows)...((y1-1)/rows) {
                        let dy = min(y1,(py+1)*rows) - max(y0,py*rows)
                        for px in (x0/cols)...((x1-1)/cols) {
                            let dx = min(x1,(px+1)*cols) - max(x0,px*cols)
                            let weight = dx*dy, pos = (py*w+px)*4
                            let alpha = bytes[pos+3]
                            guard max(bytes[pos],bytes[pos+1],bytes[pos+2]) <= alpha else { throw Problem.texture }
                            r += Int(bytes[pos])*weight
                            g += Int(bytes[pos+1])*weight
                            b += Int(bytes[pos+2])*weight
                            a += Int(alpha)*weight
                        }
                    }
                    let opacity = UInt8((a + area/2)/area)
                    switch channel {
                    case .alpha: result.append(opacity)
                    case .dark:
                        let value = 10000*a - 2126*r - 7152*g - 722*b
                        result.append(UInt8((value+5000*area)/(10000*area)))
                    case .color:
                        for component in [r,g,b] {
                            result.append(opacity == 0 ? 0 : UInt8((component*255 + a/2)/a))
                        }
                        result.append(opacity)
                    }
                }
            }
            self.channel = channel
            self.edge = edge
            width = w
            height = h
            pixels = result
            guard valid else { throw Problem.texture }
        }

        /// Merge contiguous runs vertically as well as horizontally. Group
        /// nonoverlapping rectangles by color+opacity in first-appearance
        /// order. The exact source aspect survives even for a 1×N sliver.
        fileprivate func template() throws -> [VectorShape] {
            guard valid else { throw Problem.texture }
            struct Run:Hashable {
                let first:Int, last:Int, paint:UInt32
            }
            let bytes = [UInt8](pixels)
            let w = columns, h = rows
            func paint(_ x:Int,_ y:Int) -> UInt32 {
                let i = y*w+x
                if channel != .color { return UInt32(bytes[i]) }
                let k = i*4
                let rg = UInt32(bytes[k]) << 24 | UInt32(bytes[k+1]) << 16
                return rg | UInt32(bytes[k+2]) << 8 | UInt32(bytes[k+3])
            }
            var spans = [(run:Run,top:Int,bottom:Int)](), previous = [Run:Int]()
            for y in 0..<h {
                var x = 0, current = [Run:Int]()
                while x < w {
                    let first = x, code = paint(x,y)
                    x += 1
                    while x < w && paint(x,y) == code { x += 1 }
                    guard code & 255 != 0 else { continue }
                    let run = Run(first:first,last:x,paint:code)
                    if let i = previous[run] {
                        spans[i].bottom = y+1
                        current[run] = i
                    } else {
                        current[run] = spans.count
                        spans.append((run,y,y+1))
                    }
                }
                previous = current
            }
            let sx = Double(width)/Double(max(width,height)), sy = Double(height)/Double(max(width,height))
            func x(_ i:Int) -> Double { sx*(2*Double(i)/Double(w)-1) }
            func y(_ i:Int) -> Double { sy*(2*Double(i)/Double(h)-1) }
            var index = [UInt32:Int](), parts = [VectorShape]()
            for span in spans {
                let code = span.run.paint
                let i = index[code] ?? parts.count
                if i == parts.count {
                    index[code] = i
                    let fill = channel == .color ? String(format:"#%06X",code >> 8) : ""
                    parts.append(VectorShape(fillHex:fill,commands:[],opacity:Double(code & 255)/255))
                }
                parts[i].commands += Shapes.rect(Rect(minX:x(span.run.first),minY:y(span.top),
                                                      maxX:x(span.run.last),maxY:y(span.bottom)))
            }
            return parts
        }
    }
}

/// Art-directed surface marks, not a scene generator. A convex boundary is
/// authored in canvas coordinates; even antialias-free geometry stays inside
/// it. Each tuft or broken stroke remains a normal editable VectorShape.
enum NativeSurfaceTexture {
    enum Tip:String { case rock="stone-hatch", needle="needle-spray", dry="dry-rake" }
    enum Problem:Error { case parameters, polygon, budget, empty }
    static let instructions = """
    For selective editable surface texture use brush="stone-hatch" (broken angled rock strokes), "needle-spray" (tapered needle fans), or "dry-rake" (broken parallel dry-ink fibres). points are the 3–12 vertices of ONE strictly convex unclosed face in boundary order, not a line; split a concave silhouette into smaller faces. Set stroke=#RRGGBB, width=4…128 (nominal motif length in canvas pixels), spacing=0.45…3.0 (larger = sparser), angle=-360…360 in degrees clockwise, seed=0…1000000, optional opacity. No path/fill/gradient/pressure. Use the form's tangent; vary angles, scale and colour between locally authored faces instead of covering the full image. The boundary is hard: leave negative space and overlap sparsely. Work is capped at 256 cells / 8192 commands per mark; shrink the face, increase width or space marks farther apart if rejected.
    """
    private struct Stream {
        var state:UInt64
        mutating func unit()->Double {
            // Defined integer arithmetic for reproducible reopen and scoped retakes.
            state=state &* 6364136223846793005 &+ 1442695040888963407
            return Double(state >> 11) / 9007199254740992.0
        }
        mutating func signed()->Double { unit()*2-1 }
    }
    private static func cross(_ a:Vec2,_ b:Vec2)->Double { a.x*b.y-a.y*b.x }
    private static func area2(_ p:[Vec2])->Double {
        guard p.count>2 else {return 0};let o=p[0]
        return (1..<(p.count-1)).reduce(0) { $0+cross(p[$1]-o,p[$1+1]-o) }
    }
    private static func boundary(_ v:[Vec2]) throws -> [Vec2] {
        guard (3...12).contains(v.count),v.allSatisfy({$0.x.isFinite && $0.y.isFinite && abs($0.x)<=32768 && abs($0.y)<=32768}),
              abs(area2(v))>=2 else {throw Problem.polygon}
        let p=area2(v)>0 ? v : Array(v.reversed())
        for i in p.indices {
            let j=(i+1)%p.count, edge=p[j]-p[i]
            guard edge.length>=0.25 else {throw Problem.polygon}
            // Testing every vertex against every edge also rejects star/self-crossing lists.
            for k in p.indices where k != i && k != j {
                guard cross(edge,p[k]-p[i])>edge.length*0.00001 else {throw Problem.polygon}
            }
        }
        return p
    }
    private static func clip(_ poly:[Vec2],to p:[Vec2])->[Vec2] {
        var a=poly
        for i in p.indices {
            let o=p[i],e=p[(i+1)%p.count]-o
            guard var last=a.last else {return []}
            var dl=cross(e,last-o), b=[Vec2]()
            for next in a {
                let dn=cross(e,next-o)
                if (dl>=0) != (dn>=0) { b.append(last.lerp(next,dl/(dl-dn))) }
                if dn>=0 { b.append(next) }
                last=next;dl=dn
            }
            a=b
        }
        return abs(area2(a))>=0.015 ? a : []
    }
    static func geometry(_ tip:Tip, polygon:[Vec2],width:Double,spacing:Double,angle:Double,
                         color:String,seed:Int,opacity:Double) throws -> [VectorShape] {
        guard width.isFinite,(4...128).contains(width),spacing.isFinite,(0.45...3).contains(spacing),
              angle.isFinite,(-360...360).contains(angle),(0...1_000_000).contains(seed),
              VectorBrush.colorIsValid(color),opacity>0,opacity<=1 else {throw Problem.parameters}
        let p=try boundary(polygon), rad=angle * .pi/180, u=Vec2(cos(rad),sin(rad)),v=u.perpendicular
        let box=Rect.bounding(points:p.map{Vec2($0.dot(u),$0.dot(v))})
        let dx=width*spacing,dy=width*spacing*(tip == .rock ? 0.48 : tip == .dry ? 0.55 : 0.83)
        let nx=max(1,Int(ceil(box.width/dx))),ny=max(1,Int(ceil(box.height/dy)))
        guard nx<=256,ny<=256/nx else {throw Problem.budget}
        var ink=[VectorShape](), commandCount=0
        // Shift the phase by row. Independent cell jitter does not reorder drawings.
        var rng=Stream(state:UInt64(seed)^0xB0721932)
        let sx=box.width/Double(nx),sy=box.height/Double(ny)
        for row in 0..<ny { for col in 0..<nx {
            let phase=(row.isMultiple(of:2) ? -0.09 : 0.09)+rng.signed()*0.24
            let ax=box.minX+(Double(col)+0.5+phase)*sx
            let ay=box.minY+(Double(row)+0.5+rng.signed()*0.35)*sy
            let center=u*ax+v*ay
            let dir=u.rotated(by:rng.signed()*(tip == .needle ? 0.27 : 0.14)),side=dir.perpendicular
            let len=width*(0.50+0.58*rng.unit()),thick=len*(0.032+0.047*rng.unit())
            var paths=[[Vec2]]()
            func point(_ x:Double,_ y:Double)->Vec2 { center+dir*(x*len)+side*y }
            switch tip {
            case .rock:
                let bend=thick*(0.25+1.8*rng.unit()) * (rng.unit()<0.5 ? 1 : -1)
                paths.append([point(-0.52,0),point(-0.10,-thick),point(0.10,bend-thick),
                              point(0.51,bend*0.2),point(0.24,bend+thick*0.12),point(0.07,bend+thick*0.18),point(-0.19,thick*0.18)])
                if rng.unit()<0.52 { paths.append([point(-0.29,thick*1.8),point(-0.03,thick*1.3),point(0.10,thick*1.8),point(-0.04,thick*1.9)]) }
            case .needle:
                let spread=0.11+0.12*rng.unit()
                for blade in -1...1 {
                    let lateral=(Double(blade)*spread+rng.signed()*0.04)*len
                    let reach=0.40+0.18*rng.unit(),mid=lateral*0.45
                    paths.append([point(-0.43,Double(blade)*thick*0.22),point(-0.10,mid-thick*0.41),
                                  point(reach,lateral),point(0.04,mid+thick*0.44)])
                }
            case .dry:
                for band in -1...1 {
                    let y=Double(band)*thick*1.45,k=thick*(0.17+0.19*rng.unit())
                    let gap=0.03+rng.unit()*0.13,start = -0.51+0.14*rng.unit(),stop=0.32+0.18*rng.unit()
                    let mid = -0.15+0.25*rng.unit()
                    paths.append([point(start,y+k),point(start+0.08,y-k),point(mid,y-k*0.4),point(mid-0.01,y+k)])
                    paths.append([point(mid+gap,y-k*0.2),point(mid+gap+0.03,y-k),point(stop,y+k*0.15),point(mid+gap+0.04,y+k)])
                }
            }
            var commands=[PathCommand]()
            for path in paths {
                let bounded=clip(path,to:p);guard let first=bounded.first else {continue}
                commands.append(.move(first));commands += bounded.dropFirst().map{.line($0)};commands.append(.close)
            }
            if !commands.isEmpty {
                commandCount+=commands.count;guard commandCount<=8192 else {throw Problem.budget}
                ink.append(VectorShape(fillHex:color,commands:commands,opacity:opacity*(0.51+0.49*rng.unit())))
            }
        }}
        guard !ink.isEmpty else {throw Problem.empty};return ink
    }
}
