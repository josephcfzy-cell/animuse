import Foundation

extension MohoReader {
    static func color(_ obj: Obj, divisor: Double = 1) throws -> String {
        guard let r = obj["r"] as? Double, let g = obj["g"] as? Double, let b = obj["b"] as? Double else {
            throw Problem.malformed
        }
        let a = obj["a"] as? Double ?? divisor
        return HexColor.format(r: r / divisor, g: g / divisor, b: b / divisor, a: a / divisor)
    }

    private func style(_ shape: Obj) throws -> VectorShape {
        let local = shape["style"] as? Obj ?? [:]
        let bases = ["inherited_style2_name", "inherited_style_name"].compactMap { key -> Obj? in
            guard let id = shape[key] as? String, !id.isEmpty else { return nil }
            return styles[id]
        }
        func resolved(_ flag: String) -> Obj {
            if local[flag] as? Bool == true { return local }
            return bases.first(where: { $0[flag] as? Bool == true }) ?? local
        }
        func paint(_ flag: String, _ channel: String, fallback: String) throws -> String {
            guard let track = resolved(flag)[channel] as? Obj, let vals = track["val"] as? [Obj],
                  let first = vals.first else { return fallback }
            if vals.count > 1 && channel == "line_color" { notes.insert("动画轮廓色暂取初始值。") }
            let times = track["when"] as? [Int] ?? []
            if let i = times.firstIndex(of: 0), vals.indices.contains(i) { return try Self.color(vals[i]) }
            return try Self.color(first)
        }
        let fill = shape["has_fill"] as? Bool == true
        let line = shape["has_outline"] as? Bool == true
        let inheritedWidth = Self.primaryWidthOwner(shape).flatMap { widthStyles[$0] }
        let width = resolved("define_line_width")["line_width"] as? Double ?? 0.002
        guard (0...2).contains(width) else { throw Problem.malformed }
        let f = fill ? try paint("define_fill_color", "fill_color", fallback: "#FFFFFF") : "#00000000"
        let stroke = line ? try paint("define_line_col", "line_color", fallback: "#000000") : nil
        var result = VectorShape(fillHex: f, strokeHex: stroke,
                                 strokeWidth: line ? inheritedWidth?.values.width ?? project.canvasHeight * width : 0,
                                 commands: [])
        if let inheritedWidth {
            result.styleLinks = StyleLinks(width:inheritedWidth.id)
        } else if let owner = Self.primaryWidthOwner(shape,localOverride:true), widthStyles[owner] != nil {
            overriddenWidths.insert(owner)
        }
        if fill {
            let source = resolved("define_fill_color")
            let name = (source["name"] as? String).flatMap { try? PaintStyle.checkedName($0) }
            if let channel = source["fill_color"] as? Obj {
                try readFill(channel,into:&result,share:local["define_fill_color"] as? Bool == true ? nil : name)
            }
        }
        return result
    }

    private struct Anchor {
        let x, y, width: Series
        var actions: [String: (Series, Series)] = [:]
    }
    private struct Knot {
        let index: Int
        let smooth, weightIn, weightOut, offsetIn, offsetOut: Series
        var curved: Bool
        var enabled: Bool
        var actions: [String: [String: Series]] = [:]
        func value(_ name: String, _ base: Series, _ frame: Int, _ action: String?) -> Double {
            guard let action else { return base.at(frame) }
            guard let s = actions[action]?[name] else { return base.at(0) }
            return base.at(0) + (s.at(frame) - s.at(0))
        }
        init(_ obj: Obj, count: Int, frames: inout Set<Int>, start: Int, end: Int) throws {
            guard let i = obj["point"] as? Int, (0..<count).contains(i) else { throw Problem.malformed }
            index = i
            enabled = obj["segments_on"] as? Bool ?? true
            smooth = try Series(obj["smoothness"], limit: 4)
            weightIn = try Series(obj["weight_in"], fallback: 1)
            weightOut = try Series(obj["weight_out"], fallback: 1)
            offsetIn = try Series(obj["offset_in"])
            offsetOut = try Series(obj["offset_out"])
            curved = smooth.values.contains(where: { $0 != 0 })
            for track in [smooth, weightIn, weightOut, offsetIn, offsetOut] { track.addFrames(&frames, start, end) }
        }
    }

    struct HandleSlot: Hashable {
        let curve, node, anchor, previous, next: Int
        let outgoing: Bool
        var neighbor: Int { outgoing ? next : previous }
    }
    enum GeometrySlot: Hashable {
        case anchor(Int), control(HandleSlot)
    }

    private struct Segment {
        var a, b: Knot
        var before, after: Int
        var curve, source, destination: Int
        var reversed = false
        var start: Int { reversed ? b.index : a.index }
        var end: Int { reversed ? a.index : b.index }
        var curved: Bool { a.curved || b.curved }

        var out: HandleSlot {
            .init(curve:curve,node:source,anchor:a.index,previous:before,next:b.index,outgoing:true)
        }
        var incoming: HandleSlot {
            .init(curve:curve,node:destination,anchor:b.index,previous:a.index,next:after,outgoing:false)
        }

        func draw(_ p: [Vec2], frame: Int, action: String? = nil) -> PathCommand {
            if !curved { return .line(p[end]) }
            let from = p[a.index], to = p[b.index], d = from.distance(to: to)
            let tangentOut = ((from - p[before]).normalized + (to - from).normalized).normalized
            let tangentIn = ((to - from).normalized + (p[after] - to).normalized).normalized
            let out = a.value("offset_out", a.offsetOut, frame, action)
            let incoming = b.value("offset_in", b.offsetIn, frame, action)
            let scale1 = a.value("smoothness", a.smooth, frame, action) * a.value("weight_out", a.weightOut, frame, action)
            let scale2 = b.value("smoothness", b.smooth, frame, action) * b.value("weight_in", b.weightIn, frame, action)
            let c1 = from + tangentOut.rotated(by: -out) * (d * scale1)
            let c2 = to - tangentIn.rotated(by: -incoming) * (d * scale2)
            return reversed ? .cubic(c1: c2, c2: c1, to: from) : .cubic(c1: c1, c2: c2, to: to)
        }
    }

    private struct Outline {
        var shape: VectorShape
        let edges: [Segment]
        var curve: Int?

        private enum DrawStep { case move(Int), lineOrCubic(Segment), close(Int) }

        // One emission order for artwork, point binding and the transient
        // mapping. Reversed edges and closing cubics must never go out of sync.
        private func steps(_ emit: (DrawStep) -> Void) {
            var previous: Int?, first: Int?
            for edge in edges {
                if previous != edge.start {
                    emit(.move(edge.start)); first = edge.start
                }
                let closed = edge.end == first
                if !closed || edge.curved { emit(.lineOrCubic(edge)) }
                if closed { emit(.close(edge.end)); previous = nil; first = nil }
                else { previous = edge.end }
            }
        }

        func draw(_ p: [Vec2], frame: Int, action: String? = nil, slots: [Int]? = nil) -> VectorShape {
            var result = shape, binding = [Int]()
            steps { step in
                switch step {
                case .move(let n):
                    result.commands.append(.move(p[n]))
                    if let slots { binding.append(slots[n]) }
                case .lineOrCubic(let edge):
                    result.commands.append(edge.draw(p,frame:frame,action:action))
                    if let slots { binding.append(slots[edge.end]) }
                case .close(let n):
                    result.commands.append(.close)
                    if let slots { binding.append(slots[n]) }
                }
            }
            if slots != nil { result.pointRig = binding }
            return result
        }

        var geometrySlots: [GeometrySlot] {
            var slots = [GeometrySlot]()
            steps { step in
                switch step {
                case .move(let n): slots.append(.anchor(n))
                case .lineOrCubic(let edge):
                    slots.append(.anchor(edge.end))
                    if edge.curved {
                        // PointEditing emits anchor, controlIn, controlOut.
                        slots.append(.control(edge.reversed ? edge.out : edge.incoming))
                        slots.append(.control(edge.reversed ? edge.incoming : edge.out))
                    }
                case .close: break
                }
            }
            return slots
        }
    }

    private func outlines(_ shapes: [Obj], curves: [[Segment]]) throws -> [Outline] {
        var result = [Outline]()
        for shape in shapes {
            guard let edges = shape["edges"] as? Obj, let ids = edges["curve"] as? [Int],
                  let indices = edges["segment"] as? [Int], ids.count == indices.count else { throw Problem.malformed }
            edgesLeft -= ids.count
            guard edgesLeft >= 0 else { throw Problem.limit }
            let paint = try style(shape)
            var path = [Segment]()
            for (id, i) in zip(ids, indices) {
                guard curves.indices.contains(id), curves[id].indices.contains(i) else { throw Problem.malformed }
                var edge = curves[id][i]
                if let tail = path.last, tail.end != edge.start {
                    if tail.end == edge.end { edge.reversed = true }
                    else if path.count == 1 && (tail.start == edge.start || tail.start == edge.end) {
                        path[0].reversed.toggle()
                        if path[0].end == edge.end { edge.reversed = true }
                    }
                }
                if edge.curved { notes.insert("控制柄由曲率、权重和偏移重建；贝塞尔弧度为近似。") }
                path.append(edge)
            }
            if !path.isEmpty {
                let curve = Set(ids).count == 1 ? ids.first : nil
                result.append(Outline(shape:paint,edges:path,curve:curve))
            }
        }
        return result
    }

    /// A Moho outgoing segment is an incoming command on the destination
    /// anchor in Animuse. Closing lines use .close; a closing cubic also has
    /// its own command. Keep the fill whole when its outline is hidden.
    private func stroke(_ path: Outline, specs: [Obj], anchors: [Anchor]) throws -> InkProfile? {
        guard let color = path.shape.strokeHex, path.shape.strokeWidth > 0 else { return nil }
        var profile = InkProfile(), command = 0
        func addStop(_ index: Int, _ source: Int) throws {
            let width = anchors[source].width, base = path.shape.strokeWidth
            let active = width.frames.count > 1
            guard active || abs(width.at(0)-1) > 1e-9 else { return }
            var times = Set<Int>()
            if active { width.addFrames(&times,first,last); times.insert(first) }
            keysLeft -= times.count + 1
            guard keysLeft >= 0 else { throw Problem.limit }
            func append(_ t: Int?) {
                let w = width.at(t ?? 0)*base
                if !(0...512).contains(w) { notes.insert("局部笔宽超出 0–512 像素，已限制。") }
                profile.stops.append(.init(command:index,width:min(512,max(0,w)),hex:color,time:t.map(seconds)))
            }
            append(nil)
            for f in times.sorted() { append(f) }
        }
        var previous: Int?, start: Int?
        for edge in path.edges {
            if previous != edge.start {
                start = edge.start; try addStop(command,edge.start); command += 1
            }
            if !edge.a.enabled { profile.hiddenEdges.append(command) }
            if edge.end != start {
                try addStop(command,edge.end); command += 1; previous = edge.end
            } else {
                command += edge.curved ? 2 : 1
                previous = nil; start = nil
            }
        }
        if let id = path.curve, specs.indices.contains(id) {
            let a = try Series(specs[id]["start_percent"],fallback:-0.1)
            let b = try Series(specs[id]["end_percent"],fallback:1.1)
            if a.frames.count > 1 || b.frames.count > 1 || a.at(first)>0 || b.at(first)<1 {
                var times: Set<Int> = [first]
                a.addFrames(&times,first,last); b.addFrames(&times,first,last)
                keysLeft -= times.count
                guard keysLeft >= 0 else { throw Problem.limit }
                for f in times.sorted() {
                    let lo = min(1,max(0,a.at(f))), hi = min(1,max(0,b.at(f)))
                    if hi < lo { notes.insert("反向线条显露区间未恢复，保留端点。") }
                    profile.keys.append(.init(time:seconds(f),start:lo,end:max(lo,hi),widthScale:1))
                }
            }
        }
        if profile == InkProfile() { return nil }
        if profile.stops.count > 4096 || profile.keys.count > 2048 || command > 2048 {
            notes.insert("线宽和隐藏边超过单形状编辑上限，使用基础轮廓。"); return nil
        }
        return profile
    }

    func makeArt(_ mesh: Obj, layer: inout Layer, rig: UUID?, slots: [Int]?) throws {
        guard let points = mesh["points"] as? [Obj], let specs = mesh["curves"] as? [Obj],
              let shapes = mesh["shapes"] as? [Obj] else { throw Problem.malformed }
        pointsLeft -= points.count
        guard pointsLeft >= 0, shapes.count <= 4096 else { throw Problem.limit }
        var frames = Set<Int>()
        var shapeFrames = [String: Set<Int>]()
        func register(_ name: String, _ s: Series) throws -> Bool {
            guard dials[MohoActionID(rig: rig, name: name)] != nil, s.frames.first == 0 else {
                notes.insert("未关联单调骨骼驱动或缺少静止帧的独立点动作未导入。")
                return false
            }
            keysLeft -= s.frames.count
            guard keysLeft >= 0 else { throw Problem.limit }
            shapeFrames[name, default: []].formUnion(s.frames.dropFirst())
            return true
        }
        let anchors = try points.map { obj -> Anchor in
            guard let position = obj["position"] else { throw Problem.malformed }
            let x = try Series(position, "x"), y = try Series(position, "y")
            x.addFrames(&frames, first, last); y.addFrames(&frames, first, last)
            var anchor = Anchor(x:x, y:y, width:try Series(obj["width"],fallback:1,limit:4096))
            for (name, pose) in try motions(position, kind: "Vec2") {
                let ax = try Series(pose, "x"), ay = try Series(pose, "y")
                if try register(name, ax) { anchor.actions[name] = (ax, ay) }
            }
            return anchor
        }
        var curves = [[Segment]]()
        for (curveIndex,spec) in specs.enumerated() {
            guard let raw = spec["points"] as? [Obj], raw.count == spec["num_points"] as? Int else { throw Problem.malformed }
            edgesLeft -= raw.count
            guard edgesLeft >= 0 else { throw Problem.limit }
            let nodes = try raw.map { source -> Knot in
                var k = try Knot(source, count: points.count, frames: &frames, start: first, end: last)
                for key in ["smoothness", "weight_in", "weight_out", "offset_in", "offset_out"] {
                    for (name, pose) in try motions(source[key], kind: "Val") {
                        let s = try Series(pose, limit: key == "smoothness" ? 4 : 120)
                        if try register(name, s) {
                            k.actions[name, default: [:]][key] = s
                            if key == "smoothness" && s.values.contains(where: { $0 != 0 }) { k.curved = true }
                        }
                    }
                }
                return k
            }
            let n = nodes.count, closed = spec["closed"] as? Bool == true
            var parts = [Segment]()
            if n >= 2 {
                for i in 0..<(closed ? n : n-1) {
                    let prev = closed ? (i+n-1) % n : max(0, i-1)
                    let next = closed ? (i+2) % n : min(i+2, n-1)
                    parts.append(Segment(a:nodes[i],b:nodes[(i+1)%n],before:nodes[prev].index,after:nodes[next].index,
                                         curve:curveIndex,source:i,destination:(i+1)%n))
                }
            }
            curves.append(parts)
        }
        var paths = try outlines(shapes, curves: curves)
        for curve in (pathRequests[layer.id] ?? []).sorted() where curves.indices.contains(curve) {
            let full = curves[curve]
            guard !full.isEmpty else { continue }
            if let index = paths.firstIndex(where: { path in
                path.edges.count == full.count && zip(path.edges,full).allSatisfy {
                    $0.start == $1.start && $0.end == $1.end && !$0.reversed
                }
            }) {
                guideShapes[layer.id, default:[:]][curve] = index
            } else {
                guideShapes[layer.id, default:[:]][curve] = paths.count
                paths.append(.init(shape:VectorShape(fillHex:"#00000000",commands:[]), edges:full))
                notes.insert("未着色的引导曲线保留为可编辑的透明轮廓。")
            }
        }
        for i in paths.indices {
            paths[i].shape.ink = try stroke(paths[i],specs:specs,anchors:anchors)
            if paths[i].shape.styleLinks?.width != nil,
               paths[i].shape.ink?.stops.contains(where:{ $0.width == 512 }) == true {
                // Cannot recover ratios once an imported pressure is clipped.
                // Keep the sampled appearance but don't claim an editable link.
                paths[i].shape.makeLocal(.width)
                notes.insert("共享线宽含达到上限的局部压力，只保留导入外观。")
            }
        }
        if paths.isEmpty {
            if !points.isEmpty { notes.insert("未上色且没有描边的辅助曲线不作为画面形状导入。") }
            layer.art = VectorArt(shapes: [])
            return
        }
        func draw(_ frame: Int) -> VectorArt {
            let positions = anchors.map { point(Vec2($0.x.at(frame), $0.y.at(frame))) }
            return VectorArt(shapes: paths.map { $0.draw(positions, frame: frame, slots: frame == first ? slots : nil) })
        }
        let art = draw(first)
        if pointSources != nil {
            // Reuse precisely the same contour emission as the artwork,
            // including reversed edges, seam duplicates and close commands.
            let positions = anchors.map { point(Vec2($0.x.at(first), $0.y.at(first))) }
            let raw = Array(points.indices)
            pointSources?[layer.id] = paths.map { $0.draw(positions,frame:first,slots:raw).pointRig ?? [] }
        }
        let handles = PointEditing.points(in: art)
        if pointGeometry != nil && handles.count <= 4096 {
            pointGeometry?[layer.id] = paths.flatMap(\.geometrySlots)
        }
        guard handles.allSatisfy({ VectorPointAnimation.valid($0.position) }) else { throw Problem.limit }
        layer.art = art; layer.bounds = art.bounds
        if !shapeFrames.isEmpty {
            // Sample action deltas from setup (Moho frame 0), never from the
            // selected playback range. Draw through the same ordered edges to
            // preserve reversed paths, duplicated seams and tangent handles.
            let setup = PointEditing.points(in: draw(0))
            var tracks = [SmartShapeTrack]()
            for name in shapeFrames.keys.sorted() {
                let id = MohoActionID(rig: rig, name: name)
                guard let dial = dials[id], let keys = shapeFrames[name], !keys.isEmpty else { continue }
                let j = tracks.firstIndex { $0.driver == dial.driver }
                var stops = j.map { tracks[$0].stops } ?? []
                guard keys.count + stops.count <= 32, j != nil || tracks.count < 16, setup.count <= 4096 else {
                    notes.insert("智能骨骼点动作超过本地单层上限，该分支未导入。"); continue
                }
                samplesLeft -= keys.count * max(setup.count, anchors.count)
                guard samplesLeft >= 0 else { throw Problem.limit }
                for f in keys.sorted() {
                    let positions = anchors.map { a -> Vec2 in
                        var v = Vec2(a.x.at(0), a.y.at(0))
                        if let (x,y) = a.actions[name] { v = v + Vec2(x.at(f) - x.at(0), y.at(f) - y.at(0)) }
                        return point(v)
                    }
                    let moved = VectorArt(shapes: paths.map { $0.draw(positions, frame: f, action: name) })
                    let sample = PointEditing.points(in: moved)
                    guard sample.count == setup.count else { throw Problem.malformed }
                    var indices = [Int](), deltas = [Vec2]()
                    for i in sample.indices {
                        let d = sample[i].position - setup[i].position
                        guard abs(d.x) <= 16_384, abs(d.y) <= 16_384 else { throw Problem.limit }
                        if d.length > 1e-8 { indices.append(i); deltas.append(d) }
                    }
                    // A zero-return endpoint is a real stop: omitting it
                    // would incorrectly hold the previous deformation.
                    if indices.isEmpty { indices = [0]; deltas = [.zero] }
                    stops.append(.init(angle: dial.angle(f), indices: indices, deltas: deltas,
                                       strength: 1, easing: .linear))
                }
                stops.sort { $0.angle < $1.angle }
                guard (try? stops.validateDial()) != nil else {
                    notes.insert("智能骨骼点动作含相同或越界角度，该分支未挂接。"); continue
                }
                if let j { tracks[j].stops = stops }
                else { tracks.append(.init(driver: dial.driver, topology: art.pointTopology, stops: stops)) }
                activeDials.insert(id)
            }
            if !tracks.isEmpty { layer.smartShapes = tracks }
        }
        guard !frames.isEmpty else { return }
        frames.insert(first)
        samplesLeft -= frames.count * max(handles.count, anchors.count)
        guard handles.count <= 4096, samplesLeft >= 0 else { throw Problem.limit }
        var track = VectorPointAnimation(art: art)
        for frame in frames.sorted() {
            let positions = PointEditing.points(in: frame == first ? art : draw(frame)).map(\.position)
            track.keys.append(VectorPointKey(time: seconds(frame), positions: positions, easing: .linear))
        }
        try track.validate(for: art)
        layer.pointAnimation = track
        notes.insert("动画点与控制柄按关键帧并集转换，帧间线性插值。")
    }
}
