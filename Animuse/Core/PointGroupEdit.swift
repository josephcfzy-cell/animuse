import Foundation

/// Layer-local geometry shared by the native editor and reviewed AI actions.
/// Deltas move only selected anchors and their own handles, never the layer pivot.
enum PointGroupEdit {
    enum Operation {
        case affine(scale: Vec2, rotation: Double, shear: Vec2, offset: Vec2, pivot: Vec2? = nil)
        case arc(vertical: Bool, degrees: Double)
        case jitter(radius: Double, seed: Int)
        case perspective(corners: [Vec2]) // top-left, top-right, bottom-right, bottom-left
        case restore(center: Vec2, radius: Double, strength: Double)
    }
    enum Problem: LocalizedError {
        case selection, parameters, perspective, keyed, locked, refinement, precision
        var errorDescription: String? {
            switch self {
            case .precision: return "无法在节点和精度预算内完成透视；请减小变形或拆成多个图层。"
            case .refinement: return "曲线需增补锚点，但此段绑定、布料、智能形变或逐点笔锋不能安全重排。请先在独立轮廓上处理。"
            case .selection: return "请选有效的矢量形状和锚点。"
            case .parameters: return "变形数值无效，或坐标超出工作范围。"
            case .perspective: return "需要非退化点群与顺时针凸四角形；控制柄也不能跨越投影消失线。"
            case .keyed: return "已有形状键或绘制权重，不能直接覆盖基准稿；可改为写入当前形状帧。吸附回基准也须先有形状键。"
            case .locked: return "此图层来自关联工程，请在源工程中编辑。"
            }
        }
    }

    static func anchorList(_ art: VectorArt, shape: Int) -> [ArtPoint] {
        guard shape == -2 || shape == -1 || art.shapes.indices.contains(shape) else { return [] }
        return PointEditing.points(in: art).filter { (shape < 0 || $0.ref.shape == shape) && $0.ref.role == .anchor }
    }

    // Stable within one topology, never a flattened point-list index.
    // 16-bit command field and 14-bit shape field fit on all supported hosts.
    static func anchorCode(_ ref:PointRef) -> Int {
        ref.shape * 65536 + ref.command
    }
    static func anchorCode(shape:Int, command:Int) -> Int? {
        guard (0...16383).contains(shape),(0...65535).contains(command) else { return nil }
        return shape * 65536 + command
    }

    /// Explicit rectangle, never an empty list: [] in apply means ALL.
    static func marquee(_ art:VectorArt, shape:Int, from:Vec2, to:Vec2) throws -> [Int] {
        guard VectorPointAnimation.valid(from), VectorPointAnimation.valid(to),
              abs(from.x-to.x) >= 1e-6, abs(from.y-to.y) >= 1e-6 else { throw Problem.selection }
        let xs = min(from.x,to.x)...max(from.x,to.x), ys = min(from.y,to.y)...max(from.y,to.y)
        let ids = anchorList(art,shape:shape).filter { xs.contains($0.position.x) && ys.contains($0.position.y) }
        guard !ids.isEmpty && ids.count <= 4096 else { throw Problem.selection }
        return ids.map { $0.ref.command }
    }

    /// Positions are those of the current source geometry; rendering then
    /// applies native transforms, skinning and camera exactly as other point keys.
    @discardableResult
    static func apply(layerID: UUID, shape: Int, anchors: [Int], operation: Operation,
                      time: Double, keyed: Bool, in project: inout Project) throws -> Int {
        if shape == -1 || shape == -2 {
            return try acrossShapes(layerID:layerID, shapes:anchors, individual:shape == -2, operation:operation,
                                    time:time,keyed:keyed,in:&project)
        }
        guard let idx = project.layerIndex(layerID), project.layers[idx].kind == .vector,
              let base = project.layers[idx].art, !base.isEmpty else { throw Problem.selection }
        guard !project.linkedSceneList.contains(where: { $0.layers.values.contains(layerID) }) else { throw Problem.locked }
        guard time.isFinite, time >= 0, time <= project.duration else { throw VectorPointError.time }
        var layer = project.layers[idx]
        if !keyed && (layer.hasPointKeys || layer.weightOverrides?.isEmpty == false) {
            throw Problem.keyed
        }
        guard let current = (keyed ? layer.vectorArt(at: time) : base),
              current.shapes.indices.contains(shape) else { throw Problem.selection }
        // Bound work before allocating all art point records.
        var count = 0
        for item in current.shapes {
            for cmd in item.commands {
                switch cmd {
                case .close: continue
                case .move, .line: count += 1
                case .quad: count += 2
                case .cubic: count += 3
                }
                if count > 4096 { throw VectorPointError.limit }
            }
        }
        let artPoints = PointEditing.points(in: current)
        let basePoints = PointEditing.points(in: base)
        guard artPoints.count <= 4096, artPoints.count == basePoints.count else { throw VectorPointError.limit }
        let available = artPoints.filter { $0.ref.shape == shape && $0.ref.role == .anchor }
        guard !available.isEmpty, anchors.count <= 4096, Set(anchors).count == anchors.count else { throw Problem.selection }
        let all = Set(available.map { $0.ref.command })
        var selected = anchors.isEmpty ? all : Set(anchors)
        guard selected.isSubset(of: all) else { throw Problem.selection }
        let commands = current.shapes[shape].commands
        // Repeat-first end nodes generated by closed cubic paths are the same
        // logical anchor; when either is picked, transform both once.
        var first: Int?
        for i in commands.indices {
            if case .move = commands[i] { first = i }
            if case .close = commands[i], let j = first, i > j + 1,
               let a = commands[j].endPoint, let b = commands[i-1].endPoint,
               a.distance(to: b) < 1e-7, selected.contains(j) || selected.contains(i - 1) {
                selected.formUnion([j,i-1])
            }
        }
        let p = available.filter { selected.contains($0.ref.command) }.map(\.position)
        let left = p.map(\.x).min()!, right = p.map(\.x).max()!
        let top = p.map(\.y).min()!, bottom = p.map(\.y).max()!
        let center = Vec2((left + right) / 2, (top + bottom) / 2)
        var positions = artPoints.map(\.position)
        var transform: ((Vec2) throws -> Vec2)?
        var recovery: (center: Vec2, radius: Double, strength: Double)?
        var aroundAnchor: ((Vec2, Vec2, Int) throws -> Vec2)?
        var refinements = [Int:[Piece]]()
        switch operation {
        case let .affine(scale, rotation, shear, offset, fixed):
            let pivot = fixed ?? center
            guard VectorPointAnimation.valid(pivot) else { throw Problem.parameters }
            guard abs(scale.x) >= 0.01, abs(scale.y) >= 0.01,
                  abs(scale.x) <= 20, abs(scale.y) <= 20, abs(rotation) <= 3600,
                  abs(shear.x) <= 10, abs(shear.y) <= 10,
                  VectorPointAnimation.valid(offset), abs(1 - shear.x * shear.y) >= 1e-6
            else { throw Problem.parameters }
            let skew = AffineTransform(a: 1, b: shear.y, c: shear.x, d: 1, tx: 0, ty: 0)
            let matrix = AffineTransform.translation(pivot + offset)
                * AffineTransform.rotation(radians: rotation * Angle.deg2rad)
                * skew * AffineTransform.scale(scale.x, scale.y) * AffineTransform.translation(-pivot)
            transform = matrix.apply
        case let .arc(vertical, degrees):
            // Map the neutral line onto a circular arc of the same length.
            // Move each handle by the Jacobian at its own anchor. This keeps
            // collinear cubic tangents aligned even for an asymmetric cusp.
            let span = vertical ? bottom - top : right - left
            guard span > 1e-5, (0.001...300).contains(abs(degrees)) else { throw Problem.parameters }
            let k = degrees * Angle.deg2rad / span
            func axis(_ v:Vec2) -> Vec2 { vertical ? Vec2(v.y,v.x) : v }
            aroundAnchor = { v, a, _ in
                let q = axis(a - center), h = axis(v - a)
                let s = sin(k*q.x), c = cos(k*q.x), factor = 1 - k*q.y
                guard factor > 1e-6 else { throw Problem.parameters }
                let half = sin(k*q.x*0.5)
                let origin = Vec2(s*factor/k, 2*half*half/k + c*q.y)
                let tangent = Vec2(c,s)*(factor*h.x) + Vec2(-s,c)*h.y
                return center + axis(origin + tangent)
            }
        case let .jitter(radius, seed):
            guard (0.001...4096).contains(radius), (0...2_147_483_647).contains(seed) else { throw Problem.parameters }
            // Stable per command across preview, arbitrary selection order and
            // relaunch. A duplicated closing anchor uses its start's displacement.
            var aliases = [Int:Int]()
            var start: Int?
            for i in commands.indices {
                if case .move = commands[i] { start = i }
                if case .close = commands[i], let j = start, i > j+1,
                   let a = commands[j].endPoint, let b = commands[i-1].endPoint,
                   a.distance(to:b) < 1e-7 { aliases[i-1] = j }
            }
            aroundAnchor = { v, _, owner in
                var state = (UInt64(seed) << 32) | UInt64(aliases[owner] ?? owner)
                func unit() -> Double {
                    state &+= 0x9e3779b97f4a7c15
                    var z = state
                    z = (z ^ (z >> 30)) &* 0xbf58476d1ce4e5b9
                    z = (z ^ (z >> 27)) &* 0x94d049bb133111eb
                    return Double((z ^ (z >> 31)) >> 11) / 9007199254740992.0
                }
                let angle = 2 * Double.pi * unit(), distance = radius * unit().squareRoot()
                return v + Vec2(cos(angle),sin(angle))*distance
            }
        case .perspective(let corners):
            guard right-left > 1e-4, bottom-top > 1e-4 else { throw Problem.perspective }
            let map = try Quad(corners)
            func unit(_ p:Vec2) -> Vec2 { Vec2((p.x-left)/(right-left), (p.y-top)/(bottom-top)) }
            transform = { v in try map.project(unit(v)) }
            var budget = 4096 - count
            // A boundary segment with only one endpoint selected keeps the
            // original handle-owner rule, not a fictitious global homography.
            for i in commands.indices where i > 0 && selected.contains(i-1) && selected.contains(i) {
                guard let source = cubic(commands,i) else { continue }
                let uv = source.map(unit)
                let weights = uv.map { 1 + map.g * $0.x + map.h * $0.y }
                if weights.dropFirst().allSatisfy({ $0 == weights[0] }) { continue }
                if case .quad = commands[i] { budget -= 1 }
                guard budget >= 0 else { throw Problem.precision }
                var pieces = [Piece]()
                try map.fit(uv,from:0,to:1,depth:0,budget:&budget,into:&pieces)
                refinements[i] = pieces
            }
        case let .restore(center, radius, strength):
            guard keyed, layer.hasPointKeys else { throw Problem.keyed }
            guard VectorPointAnimation.valid(center), (0.1...100_000).contains(radius),
                  (0...1).contains(strength) else { throw Problem.parameters }
            recovery = (center, radius, strength)
        }
        let anchorPositions = Dictionary(uniqueKeysWithValues: available.map { ($0.ref.command, $0.position) })
        var changed = false
        var edited = Set<Int>()
        for (i, pt) in artPoints.enumerated() where pt.ref.shape == shape {
            let owner = pt.ref.role == .controlOut ? pt.ref.command - 1 : pt.ref.command
            guard selected.contains(owner), let anchor = anchorPositions[owner] else { continue }
            let next: Vec2
            if let transform {
                next = try transform(pt.position)
            } else if let aroundAnchor {
                next = try aroundAnchor(pt.position, anchor, owner)
            } else if let recovery {
                let u = max(0, 1 - anchor.distance(to: recovery.center) / recovery.radius)
                next = pt.position.lerp(basePoints[i].position, u*u*(3-2*u)*recovery.strength)
            } else { next = pt.position }
            guard VectorPointAnimation.valid(next) else { throw Problem.parameters }
            if next != pt.position {
                changed = true
                edited.insert(owner)
                positions[i] = next
            }
        }
        if !refinements.isEmpty {
            changed = true
            for i in refinements.keys { edited.formUnion([i-1,i]) }
        }
        guard changed else { return 0 }
        guard var replacement = current.replacingPositions(positions) else { throw VectorPointError.topology }
        if !refinements.isEmpty {
            replacement = try refined(replacement,shape:shape,by:refinements,projected:true)
            if replacement.pointTopology != base.pointTopology {
                guard layer.smartShapes?.isEmpty != false, layer.pointAnimation?.clothLayout == nil,
                      layer.weightOverrides?.isEmpty != false else { throw Problem.refinement }
                if keyed {
                    let source = try refined(base,shape:shape,by:refinements,projected:false)
                    if let previous = layer.pointAnimation {
                        try previous.validate(for:base)
                        let slots = PointEditing.points(in:source).count
                        let extra = previous.key(at:time) == nil ? 1 : 0
                        guard slots > 0 && previous.keys.count + extra <= 1_000_000 / slots else { throw VectorPointError.limit }
                        var track = VectorPointAnimation(art:source)
                        for var key in previous.keys {
                            guard let pose = base.replacingPositions(key.positions) else { throw VectorPointError.topology }
                            let exact = try refined(pose,shape:shape,by:refinements,projected:false)
                            key.positions = PointEditing.points(in:exact).map(\.position)
                            track.keys.append(key)
                        }
                        try track.validate(for:source)
                        layer.pointAnimation = track
                    }
                    layer.art = source
                    // Bounds and pivot belong to the setup drawing. A de
                    // Casteljau split changes the control hull, not the image.
                }
            }
        }
        try replacement.propagateJunctions(from:shape)
        if replacement.hasPointLabels {
            guard PointEditing.points(in:replacement).allSatisfy({VectorPointAnimation.valid($0.position)})
            else { throw VectorPointError.point }
        }
        // Reuse the same source metadata checks as the existing shape editor.
        try replacement.validateLiquidShapes()
        if keyed {
            let old = layer.pointAnimation?.key(at: time)
            try layer.keyVectorArt(replacement, at: time, easing: old?.easing ?? .easeInOut)
            if let old, let slot = layer.pointAnimation?.keys.firstIndex(where:{ $0.id == old.id }) {
                layer.pointAnimation?.keys[slot].curveWindow = old.curveWindow
            }
        } else {
            layer.art = replacement
            layer.bounds = replacement.bounds
        }
        if !refinements.isEmpty {
            var candidate = project
            candidate.layers[idx] = layer
            try ProjectFile.validate(candidate)
        }
        project.layers[idx] = layer
        return edited.count
    }

    /// Transform complete selected shapes in one shared coordinate frame.
    /// Perspective uses a single homography and an exact common subdivision
    /// of the setup drawing and historical keys. No intermediate edit commits.
    private static func acrossShapes(layerID:UUID, shapes:[Int], individual:Bool, operation:Operation,
                                     time:Double, keyed:Bool, in project:inout Project) throws -> Int {
        guard let idx = project.layerIndex(layerID), project.layers[idx].kind == .vector,
              let base = project.layers[idx].art, !base.isEmpty else { throw Problem.selection }
        guard !project.linkedSceneList.contains(where: { $0.layers.values.contains(layerID) }) else { throw Problem.locked }
        guard time.isFinite, time >= 0, time <= project.duration else { throw VectorPointError.time }
        var layer = project.layers[idx]
        if !keyed && (layer.hasPointKeys || layer.weightOverrides?.isEmpty == false || layer.hasSmartShapes) {
            throw Problem.keyed
        }
        guard let current = keyed ? layer.vectorArt(at:time,samplingPaint:false) : base,
              current.pointTopology == base.pointTopology else { throw VectorPointError.topology }
        guard shapes.count <= 4096, Set(shapes).count == shapes.count else { throw Problem.selection }
        let all = Set(current.shapes.indices)
        let selected = individual || shapes.isEmpty ? all : Set(shapes)
        guard !selected.isEmpty,selected.isSubset(of:all) else { throw Problem.selection }
        // Whole-shape subset retains its earlier conservative boundary rule.
        guard individual || selected == all || !current.hasPointLabels else { throw Problem.refinement }
        var budget = 4096
        for item in current.shapes {
            for command in item.commands {
                switch command {
                case .close: break
                case .move,.line: budget -= 1
                case .quad: budget -= 2
                case .cubic: budget -= 3
                }
                guard budget >= 0 else { throw VectorPointError.limit }
            }
        }
        let points = PointEditing.points(in:current)
        let available = points.filter { $0.ref.role == .anchor }
        let validCodes = Set(available.map { anchorCode($0.ref) })
        var chosen = individual && !shapes.isEmpty ? Set(shapes) :
            Set(available.filter { selected.contains($0.ref.shape) }.map { anchorCode($0.ref) })
        guard !chosen.isEmpty,chosen.isSubset(of:validCodes) else { throw Problem.selection }

        // Expand closed-curve duplicate endpoints and explicit welds as a
        // single graph. Handles follow their owner. A junction is never
        // projected twice, even if selected through several linked shapes.
        if individual {
            var neighbors = [Int:Set<Int>]()
            func join(_ a:Int,_ b:Int) {
                neighbors[a,default:[]].insert(b)
                neighbors[b,default:[]].insert(a)
            }
            var leaders = [Int:Int]()
            for i in current.shapes.indices {
                let item = current.shapes[i]
                var first:Int?
                for j in item.commands.indices {
                    if case .move = item.commands[j] { first = j }
                    if case .close = item.commands[j], let k = first,j > k+1,
                       let a = item.commands[k].endPoint,let b = item.commands[j-1].endPoint,
                       a.distance(to:b) < 1e-7 {
                        join(i*65536+k,i*65536+j-1)
                    }
                    if let label = item.pointJunctions?[j] {
                        let code = i*65536+j
                        guard validCodes.contains(code) else { throw Problem.refinement }
                        if let previous = leaders[label] { join(previous,code) }
                        else { leaders[label] = code }
                    }
                }
            }
            var queue = Array(chosen)
            var cursor = 0
            while cursor < queue.count {
                let code = queue[cursor]; cursor += 1
                for next in neighbors[code] ?? [] where chosen.insert(next).inserted {
                    queue.append(next)
                }
            }
        }
        let anchors = available.filter { chosen.contains(anchorCode($0.ref)) }
        guard let left = anchors.map(\.position.x).min(), let right = anchors.map(\.position.x).max(),
              let top = anchors.map(\.position.y).min(), let bottom = anchors.map(\.position.y).max()
        else { throw Problem.selection }
        let transform: (Vec2) throws -> Vec2
        var refinements = [Int:[Int:[Piece]]]()
        switch operation {
        case let .affine(scale,rotation,shear,offset,fixed):
            let pivot = fixed ?? Vec2((left+right)/2,(top+bottom)/2)
            guard VectorPointAnimation.valid(pivot),VectorPointAnimation.valid(offset),
                  (0.01...20).contains(abs(scale.x)),(0.01...20).contains(abs(scale.y)),
                  abs(rotation) <= 3600, abs(shear.x) <= 10, abs(shear.y) <= 10,
                  abs(1-shear.x*shear.y) >= 1e-6 else { throw Problem.parameters }
            let skew = AffineTransform(a:1,b:shear.y,c:shear.x,d:1,tx:0,ty:0)
            let matrix = AffineTransform.translation(pivot+offset) *
                AffineTransform.rotation(radians:rotation*Angle.deg2rad) * skew *
                AffineTransform.scale(scale.x,scale.y) * AffineTransform.translation(-pivot)
            transform = matrix.apply
        case .perspective(let corners):
            guard right-left > 1e-4,bottom-top > 1e-4 else { throw Problem.perspective }
            let map = try Quad(corners)
            func unit(_ point:Vec2) -> Vec2 {
                Vec2((point.x-left)/(right-left),(point.y-top)/(bottom-top))
            }
            transform = { try map.project(unit($0)) }
            // Every selected curve uses the SAME source bounds; separate
            // per-shape homographies would destroy their relative position.
            for i in Set(anchors.map { $0.ref.shape }).sorted() {
                let commands = current.shapes[i].commands
                var edits = [Int:[Piece]]()
                for j in commands.indices where j > 0 &&
                    chosen.contains(i*65536+j-1) && chosen.contains(i*65536+j) {
                    guard let source = cubic(commands,j) else { continue }
                    let uv = source.map(unit)
                    let weights = uv.map { 1 + map.g*$0.x + map.h*$0.y }
                    if weights.dropFirst().allSatisfy({ $0 == weights[0] }) { continue }
                    if case .quad = commands[j] { budget -= 1 }
                    guard budget >= 0 else { throw Problem.precision }
                    var pieces = [Piece]()
                    try map.fit(uv,from:0,to:1,depth:0,budget:&budget,into:&pieces)
                    edits[j] = pieces
                }
                if !edits.isEmpty { refinements[i] = edits }
            }
        default: throw Problem.parameters
        }
        var changed = Set<PointRef>()
        let positions = try points.map { pt -> Vec2 in
            let owner = pt.ref.command - (pt.ref.role == .controlOut ? 1 : 0)
            guard chosen.contains(pt.ref.shape*65536+owner) else { return pt.position }
            let next = try transform(pt.position)
            guard VectorPointAnimation.valid(next) else { throw Problem.parameters }
            if next != pt.position {
                changed.insert(PointRef(shape:pt.ref.shape,command:owner,role:.anchor))
            }
            return next
        }
        for (shape,edits) in refinements {
            for j in edits.keys {
                changed.insert(PointRef(shape:shape,command:j-1,role:.anchor))
                changed.insert(PointRef(shape:shape,command:j,role:.anchor))
            }
        }
        guard !changed.isEmpty else { return 0 }
        guard var replacement = current.replacingPositions(positions) else { throw VectorPointError.topology }
        if !refinements.isEmpty {
            func refineAll(_ art:VectorArt,projected:Bool) throws -> VectorArt {
                var result = art
                for shape in refinements.keys.sorted() {
                    if let edits = refinements[shape] {
                        result = try refined(result,shape:shape,by:edits,projected:projected)
                    }
                }
                return result
            }
            replacement = try refineAll(replacement,projected:true)
            if replacement.pointTopology != base.pointTopology {
                guard layer.smartShapes?.isEmpty != false, layer.pointAnimation?.clothLayout == nil,
                      layer.weightOverrides?.isEmpty != false else { throw Problem.refinement }
                if keyed {
                    let source = try refineAll(base,projected:false)
                    if let previous = layer.pointAnimation {
                        try previous.validate(for:base)
                        let slots = PointEditing.points(in:source).count
                        let extra = previous.key(at:time) == nil ? 1 : 0
                        guard slots > 0, previous.keys.count + extra <= 1_000_000 / slots else { throw VectorPointError.limit }
                        var track = VectorPointAnimation(art:source)
                        for var key in previous.keys {
                            guard let pose = base.replacingPositions(key.positions) else { throw VectorPointError.topology }
                            let exact = try refineAll(pose,projected:false)
                            key.positions = PointEditing.points(in:exact).map(\.position)
                            track.keys.append(key)
                        }
                        try track.validate(for:source)
                        layer.pointAnimation = track
                    }
                    layer.art = source
                }
            }
        }
        // All selected welded anchors use one map. No per-shape propagation
        // that could project an already transformed shared anchor a second time.
        try replacement.validateLiquidShapes()
        if keyed {
            let old = layer.pointAnimation?.key(at:time)
            try layer.keyVectorArt(replacement,at:time,easing:old?.easing ?? .easeInOut)
            if let old, let slot = layer.pointAnimation?.keys.firstIndex(where: { $0.id == old.id }) {
                layer.pointAnimation?.keys[slot].curveWindow = old.curveWindow
            }
        } else {
            layer.art = replacement
            layer.bounds = replacement.bounds
        }
        var candidate = project
        candidate.layers[idx] = layer
        try ProjectFile.validate(candidate)
        project = candidate
        return changed.count
    }

    /// Error is Euclidean in layer-local design pixels, before skinning or
    /// camera zoom. It describes centerlines at the edited pose, not stroke
    /// coverage or an intermediate animated projection.
    static let tolerance = 0.02
    private struct Piece {
        let start:Double, end:Double
        let command:PathCommand
    }

    private static func cubic(_ path:[PathCommand],_ index:Int) -> [Vec2]? {
        guard index > 0, let a = path[index-1].endPoint else { return nil }
        switch path[index] {
        case .quad(let b,let c): return [a,a.lerp(b,2.0/3),c.lerp(b,2.0/3),c]
        case .cubic(let b,let c,let d): return [a,b,c,d]
        default: return nil
        }
    }

    /// Blossom identity: B[u,u,v], B[u,v,v], B[v,v,v] are the exact
    /// cubic controls over [u,v]. All poses get the SAME dyadic partition,
    /// hence linear shape interpolation commutes with the subdivision.
    private static func slice(_ p:[Vec2],_ u:Double,_ v:Double) -> PathCommand {
        func first(_ t:Double) -> (Vec2,Vec2) {
            let a = p[0].lerp(p[1],t), b = p[1].lerp(p[2],t), c = p[2].lerp(p[3],t)
            return (a.lerp(b,t),b.lerp(c,t))
        }
        let l = first(u), r = first(v)
        return .cubic(c1:l.0.lerp(l.1,v),c2:r.0.lerp(r.1,u),to:v == 1 ? p[3] : r.0.lerp(r.1,v))
    }

    private static func refined(_ art:VectorArt,shape:Int,by edits:[Int:[Piece]],projected:Bool) throws -> VectorArt {
        var result = art
        var item = art.shapes[shape]
        let old = item.commands
        var slots = item.pointRig
        var commands = [PathCommand](), ranges = [Range<Int>]()
        var palette = [Int]()
        if let slots, slots.count != old.count { throw Problem.refinement }
        for i in old.indices {
            let start = commands.count
            if let segments = edits[i] {
                guard let source = cubic(old,i) else { throw VectorPointError.topology }
                if let slots, slots[i] != slots[i-1],
                   segments.count > 1 || old[i].isQuadraticForGroup { throw Problem.refinement }
                for part in segments {
                    commands.append(projected ? part.command : slice(source,part.start,part.end))
                }
            } else { commands.append(old[i]) }
            ranges.append(start..<commands.count)
            if let slots { palette.append(contentsOf:repeatElement(slots[i],count:commands.count-start)) }
        }
        if slots != nil { slots = palette }
        item.commands = commands; item.pointRig = slots
        func endpoint(_ i:Int) throws -> Int {
            guard ranges.indices.contains(i), let end = ranges[i].last else { throw Problem.refinement }
            return end
        }
        if let labels = item.pointJunctions {
            var next = [Int:Int]()
            for (c,n) in labels { next[try endpoint(c)] = n }
            item.pointJunctions = next
        }
        if let hidden = item.hiddenAnchors { item.hiddenAnchors = try hidden.map(endpoint) }
        if var ink = item.ink, commands.count != old.count {
            // Never reset interpolated pressure or re-seed a moving brush
            // because one original segment became several commands.
            guard ink.stops.isEmpty, !ink.hasBrushKeys, !ink.hasNoise, ink.redrawEvery == nil else { throw Problem.refinement }
            ink.hiddenEdges = try ink.hiddenEdges.flatMap { index -> [Int] in
                guard ranges.indices.contains(index) else { throw Problem.refinement }
                return Array(ranges[index])
            }
            item.ink = ink
        }
        result.shapes[shape] = item
        result.bounds = VectorArt.computeBounds(result.shapes)
        try result.validateInk()
        return result
    }

    /// Read-only projection for grouped drawing instructions. The artist
    /// supplies the patch and draws inside a local coordinate square. Use
    /// the editor's rational curve fit, never an affine warp of its handles.
    struct PatchProjection {
        private let quad:Quad
        let side:Double
        init(corners:[Vec2],side:Double) throws {
            guard side.isFinite,side>0 else { throw Problem.perspective }
            quad=try Quad(corners)
            self.side=side
        }

        /// Locate one authored pen station on the projective grid.
        /// Use path(_:limit:) to warp an already drawn filled contour.
        func station(_ p:Vec2) throws -> Vec2 {
            guard (0...side).contains(p.x),(0...side).contains(p.y) else { throw Problem.perspective }
            return try quad.project(p/side)
        }

        func path(_ input:[PathCommand],limit:Int) throws -> [PathCommand] {
            guard (3...128).contains(limit),input.count<=limit+2,
                  case .move(let origin)?=input.first,case .close?=input.last else { throw Problem.selection }
            func unit(_ p:Vec2) throws -> Vec2 {
                guard (0...side).contains(p.x),(0...side).contains(p.y) else { throw Problem.perspective }
                return p/side
            }
            var commands=[PathCommand.move(try quad.project(unit(origin)))]
            var remaining=3*limit
            for i in input.indices.dropFirst().dropLast() {
                switch input[i] {
                case .line(let p): commands.append(.line(try quad.project(unit(p))))
                case .cubic,.quad:
                    guard let controls=PointGroupEdit.cubic(input,i) else { throw Problem.selection }
                    var pieces=[Piece]()
                    try quad.fit(controls.map(unit),from:0,to:1,depth:0,budget:&remaining,into:&pieces)
                    commands.append(contentsOf:pieces.map { $0.command })
                default: throw Problem.selection
                }
                guard commands.count<=limit+1 else { throw Problem.precision }
            }
            commands.append(.close)
            return commands
        }
    }

    private struct Quad {
        let a: Vec2, b: Vec2, c: Vec2
        let g: Double, h: Double

        init(_ p: [Vec2]) throws {
            guard p.count == 4, p.allSatisfy(VectorPointAnimation.valid) else { throw Problem.perspective }
            func cross(_ a: Vec2, _ b: Vec2) -> Double { a.x*b.y - a.y*b.x }
            for i in 0..<4 {
                guard cross(p[(i+1)%4]-p[i], p[(i+2)%4]-p[(i+1)%4]) > 1e-6 else { throw Problem.perspective }
            }
            let d1 = p[1]-p[2], d2 = p[3]-p[2], s = p[0]-p[1]+p[2]-p[3]
            let det = cross(d1,d2)
            guard abs(det) > 1e-6 else { throw Problem.perspective }
            let g = cross(s,d2)/det, h = cross(d1,s)/det
            guard min(1+g, 1+h, 1+g+h) > 0.01 else { throw Problem.perspective }
            self.g = g; self.h = h
            a = p[1]*(1+g)-p[0]; b = p[3]*(1+h)-p[0]; c = p[0]
        }

        /// H(P(t)) is rational, not the Bézier through H(P_i).
        /// Match both endpoint derivatives, then bound the residual in
        /// Bernstein form. For degree-6 k, the candidate error numerator
        /// coefficient is Σ C(3,i) C(3,k-i) w_i (p_i - c_(k-i))/C(6,k).
        /// Dividing by the elevated weight coefficient cancels C(6,k).
        /// The true error is a convex combination of these seven vectors.
        func fit(_ source:[Vec2],from:Double,to:Double,depth:Int,
                 budget:inout Int,into pieces:inout [Piece]) throws {
            let q = try source.map(project)
            let w = source.map { 1 + g*$0.x + h*$0.y }
            let controls = [q[0],q[0].lerp(q[1],w[1]/w[0]),q[3].lerp(q[2],w[2]/w[3]),q[3]]
            let coeff:[Double] = [1,3,3,1]
            var accepted = controls.allSatisfy(VectorPointAnimation.valid)
            if accepted {
                for k in 0...6 {
                    var sum = Vec2.zero, total = 0.0
                    for i in max(0,k-3)...min(3,k) {
                        let a = coeff[i]*coeff[k-i]*w[i]
                        sum += (q[i]-controls[k-i])*a; total += a
                    }
                    // Leave a guard band for double-precision projection.
                    if !(sum.length <= total * (PointGroupEdit.tolerance * 0.99)) {
                        accepted = false; break
                    }
                }
            }
            if accepted {
                pieces.append(Piece(start:from,end:to,command:.cubic(c1:controls[1],c2:controls[2],to:controls[3])))
                return
            }
            guard depth < 16, budget >= 3 else { throw Problem.precision }
            budget -= 3
            let a = source[0].lerp(source[1],0.5), b = source[1].lerp(source[2],0.5), c = source[2].lerp(source[3],0.5)
            let d = a.lerp(b,0.5), e = b.lerp(c,0.5), f = d.lerp(e,0.5)
            let middle = (from+to)/2
            try fit([source[0],a,d,f],from:from,to:middle,depth:depth+1,budget:&budget,into:&pieces)
            try fit([f,e,c,source[3]],from:middle,to:to,depth:depth+1,budget:&budget,into:&pieces)
        }

        func project(_ p: Vec2) throws -> Vec2 {
            let w = 1 + g*p.x + h*p.y
            guard w.isFinite, w > 0.01 else { throw Problem.perspective }
            return (a*p.x+b*p.y+c)/w
        }
    }
}

private extension PathCommand {
    var isQuadraticForGroup:Bool { if case .quad = self { return true }; return false }
}
