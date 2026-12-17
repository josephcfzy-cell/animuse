import Foundation

// MARK: - Freehand → bezier

public enum PathBuilder {
    /// Ramer–Douglas–Peucker simplification so a finger stroke becomes a handful of clean anchors.
    public static func simplify(_ pts: [Vec2], tolerance: Double) -> [Vec2] {
        guard pts.count > 2 else { return pts }
        var keep = [Bool](repeating: false, count: pts.count)
        keep[0] = true; keep[pts.count - 1] = true
        var stack: [(Int, Int)] = [(0, pts.count - 1)]
        while let (a, b) = stack.popLast() {
            var maxD = 0.0, idx = -1
            for i in (a + 1)..<b {
                let d = pts[i].distanceToSegment(pts[a], pts[b])
                if d > maxD { maxD = d; idx = i }
            }
            if maxD > tolerance, idx >= 0 { keep[idx] = true; stack.append((a, idx)); stack.append((idx, b)) }
        }
        return pts.enumerated().filter { keep[$0.offset] }.map { $0.element }
    }

    /// Catmull-Rom spline through the points converted to cubic bezier commands.
    public static func smoothPath(_ pts: [Vec2], closed: Bool, tension: Double = 0.5) -> [PathCommand] {
        guard pts.count >= 2 else { return pts.first.map { [.move($0)] } ?? [] }
        let n = pts.count
        func p(_ i: Int) -> Vec2 {
            if closed { return pts[((i % n) + n) % n] }
            return pts[max(0, min(n - 1, i))]
        }
        var cmds: [PathCommand] = [.move(p(0))]
        let segments = closed ? n : n - 1
        for i in 0..<segments {
            let p0 = p(i - 1), p1 = p(i), p2 = p(i + 1), p3 = p(i + 2)
            let c1 = p1 + (p2 - p0) * (tension / 3)
            let c2 = p2 - (p3 - p1) * (tension / 3)
            cmds.append(.cubic(c1: c1, c2: c2, to: p2))
        }
        if closed { cmds.append(.close) }
        return cmds
    }

    public static func polygonPath(_ pts: [Vec2], closed: Bool) -> [PathCommand] {
        guard let f = pts.first else { return [] }
        var cmds: [PathCommand] = [.move(f)]
        for q in pts.dropFirst() { cmds.append(.line(q)) }
        if closed { cmds.append(.close) }
        return cmds
    }

    /// Removes points closer than `minDistance` to the previous kept point.
    public static func decimate(_ pts: [Vec2], minDistance: Double) -> [Vec2] {
        var out: [Vec2] = []
        for p in pts {
            if let last = out.last, last.distance(to: p) < minDistance { continue }
            out.append(p)
        }
        return out
    }
}

// MARK: - Point editing for vector layers

public struct PointRef: Hashable {
    public enum Role: String, Hashable { case anchor, controlIn, controlOut }
    public var shape: Int
    public var command: Int
    public var role: Role
    public init(shape: Int, command: Int, role: Role) { self.shape = shape; self.command = command; self.role = role }
}

public struct ArtPoint: Hashable {
    public var ref: PointRef
    public var position: Vec2
}

public enum PointEditing {
    /// All editable points: path anchors plus bezier control handles.
    public static func points(in art: VectorArt) -> [ArtPoint] {
        var out: [ArtPoint] = []
        for (si, shape) in art.shapes.enumerated() {
            for (ci, cmd) in shape.commands.enumerated() {
                switch cmd {
                case .move(let p): out.append(ArtPoint(ref: PointRef(shape: si, command: ci, role: .anchor), position: p))
                case .line(let p): out.append(ArtPoint(ref: PointRef(shape: si, command: ci, role: .anchor), position: p))
                case .quad(let c, let p):
                    out.append(ArtPoint(ref: PointRef(shape: si, command: ci, role: .anchor), position: p))
                    out.append(ArtPoint(ref: PointRef(shape: si, command: ci, role: .controlIn), position: c))
                case .cubic(let c1, let c2, let p):
                    out.append(ArtPoint(ref: PointRef(shape: si, command: ci, role: .anchor), position: p))
                    out.append(ArtPoint(ref: PointRef(shape: si, command: ci, role: .controlIn), position: c2))
                    out.append(ArtPoint(ref: PointRef(shape: si, command: ci, role: .controlOut), position: c1))
                case .close: break
                }
            }
        }
        return out
    }

    /// Point-tool hit testing and decoration must use exactly the same
    /// filter. Geometry, animation storage, rig slots and renderers use points().
    public static func visiblePoints(in art: VectorArt) -> [ArtPoint] {
        let all = points(in:art)
        guard art.shapes.contains(where: { $0.hiddenAnchors != nil }) else { return all }
        let hidden = art.shapes.map { Set($0.hiddenAnchors ?? []) }
        return all.filter { p in
            let owner = p.ref.command - (p.ref.role == .controlOut ? 1 : 0)
            return !hidden[p.ref.shape].contains(owner)
        }
    }

    /// Index of the command that starts the sub-path containing `command` (the last `.move` at or before it).
    static func subpathStart(_ cmds: [PathCommand], _ command: Int) -> Int {
        var i = command
        while i > 0 { if case .move = cmds[i] { return i }; i -= 1 }
        return 0
    }

    static func startPoint(_ cmds: [PathCommand], _ command: Int) -> Vec2? {
        if command == 0 { return nil }
        switch cmds[command - 1] {
        case .move(let p), .line(let p), .quad(_, let p), .cubic(_, _, let p): return p
        case .close: return nil
        }
    }

    /// Moves an anchor (optionally with its attached handles) or a single control point.
    public static func move(_ ref: PointRef, in art: inout VectorArt, to target: Vec2, moveHandles: Bool) {
        guard art.shapes.indices.contains(ref.shape), art.shapes[ref.shape].commands.indices.contains(ref.command) else { return }
        if ref.role == .anchor, let id = art.shapes[ref.shape].pointJunctions?[ref.command] {
            for member in art.junctionMembers(id) {
                moveOne(member,in:&art,to:target,moveHandles:moveHandles)
            }
        } else { moveOne(ref,in:&art,to:target,moveHandles:moveHandles) }
        art.bounds = VectorArt.computeBounds(art.shapes)
    }

    /// Move a single branch, leaving handle directions independent at a tee.
    static func moveOne(_ ref: PointRef, in art: inout VectorArt, to target: Vec2, moveHandles: Bool) {
        guard art.shapes.indices.contains(ref.shape), art.shapes[ref.shape].commands.indices.contains(ref.command) else { return }
        let old: Vec2
        switch art.shapes[ref.shape].commands[ref.command] {
        case .move(let p), .line(let p): old = p
        case .quad(let c, let p): old = ref.role == .controlIn ? c : p
        case .cubic(let c1, let c2, let p): old = ref.role == .controlIn ? c2 : (ref.role == .controlOut ? c1 : p)
        case .close: return
        }
        let delta = target - old
        func shift(_ p: Vec2, _ mask: Bool) -> Vec2 { mask ? p + delta : p }
        switch ref.role {
        case .anchor:
            switch art.shapes[ref.shape].commands[ref.command] {
            case .move: art.shapes[ref.shape].commands[ref.command] = .move(target)
            case .line: art.shapes[ref.shape].commands[ref.command] = .line(target)
            case .quad(let c, _): art.shapes[ref.shape].commands[ref.command] = .quad(control: shift(c, moveHandles), to: target)
            case .cubic(let c1, let c2, _): art.shapes[ref.shape].commands[ref.command] = .cubic(c1: c1, c2: shift(c2, moveHandles), to: target)
            case .close: break
            }
            // The next segment's outgoing control belongs to this anchor too.
            if moveHandles {
                let next = ref.command + 1
                if art.shapes[ref.shape].commands.indices.contains(next), case .cubic(let c1, let c2, let p) = art.shapes[ref.shape].commands[next] {
                    art.shapes[ref.shape].commands[next] = .cubic(c1: c1 + delta, c2: c2, to: p)
                }
            }
        case .controlIn:
            switch art.shapes[ref.shape].commands[ref.command] {
            case .quad(_, let p): art.shapes[ref.shape].commands[ref.command] = .quad(control: target, to: p)
            case .cubic(let c1, _, let p): art.shapes[ref.shape].commands[ref.command] = .cubic(c1: c1, c2: target, to: p)
            default: break
            }
        case .controlOut:
            if case .cubic(_, let c2, let p) = art.shapes[ref.shape].commands[ref.command] {
                art.shapes[ref.shape].commands[ref.command] = .cubic(c1: target, c2: c2, to: p)
            }
        }
    }

    /// Inserts an anchor on the nearest segment within `maxDistance`.
    @discardableResult
    public static func insert(in art: inout VectorArt, near p: Vec2, maxDistance: Double) -> PointRef? {
        var best: (PointRef, Double)?
        var replacement: [PathCommand]?
        for (si, shape) in art.shapes.enumerated() {
            var start: Vec2? = nil
            for (ci, cmd) in shape.commands.enumerated() {
                let end: Vec2
                switch cmd {
                case .move(let q): start = q; continue
                case .line(let q): end = q
                case .quad(_, let q): end = q
                case .cubic(_, _, let q): end = q
                case .close: continue
                }
                guard let s = start else { continue }
                // sample the segment
                var bestT = 0.0, bestD = Double.infinity
                for k in 1...24 {
                    let t = Double(k) / 24
                    let q: Vec2
                    switch cmd {
                    case .line: q = s.lerp(end, t)
                    case .quad(let c, _): let mt = 1 - t; q = s * (mt * mt) + c * (2 * mt * t) + end * (t * t)
                    case .cubic(let c1, let c2, _): let mt = 1 - t; q = s * (mt * mt * mt) + c1 * (3 * mt * mt * t) + c2 * (3 * mt * t * t) + end * (t * t * t)
                    default: q = end
                    }
                    let d = q.distance(to: p)
                    if d < bestD { bestD = d; bestT = t }
                }
                if bestD < (best?.1 ?? .infinity), bestD <= maxDistance {
                    best = (PointRef(shape: si, command: ci, role: .anchor), bestD)
                    switch cmd {
                    case .line:
                        let mid = s.lerp(end, bestT)
                        replacement = [.line(mid), .line(end)]
                    case .quad(let c, _):
                        let (a, b) = splitQuad(s, c, end, bestT)
                        replacement = [.quad(control: a.0, to: a.1), .quad(control: b.0, to: b.1)]
                    case .cubic(let c1, let c2, _):
                        let (a, b) = splitCubic(s, c1, c2, end, bestT)
                        replacement = [.cubic(c1: a.0, c2: a.1, to: a.2), .cubic(c1: b.0, c2: b.1, to: b.2)]
                    default: replacement = nil
                    }
                }
                start = end
            }
        }
        guard let b = best, let rep = replacement, !art.shapes[b.0.shape].hasPointLabels else { return nil }
        art.shapes[b.0.shape].commands.replaceSubrange(b.0.command...b.0.command, with: rep)
        art.bounds = VectorArt.computeBounds(art.shapes)
        return PointRef(shape: b.0.shape, command: b.0.command, role: .anchor)
    }

    static func splitQuad(_ p0: Vec2, _ c: Vec2, _ p1: Vec2, _ t: Double) -> ((Vec2, Vec2), (Vec2, Vec2)) {
        let a = p0.lerp(c, t), b = c.lerp(p1, t), m = a.lerp(b, t)
        return ((a, m), (b, p1))
    }

    static func splitCubic(_ p0: Vec2, _ c1: Vec2, _ c2: Vec2, _ p3: Vec2, _ t: Double) -> ((Vec2, Vec2, Vec2), (Vec2, Vec2, Vec2)) {
        let a = p0.lerp(c1, t), b = c1.lerp(c2, t), c = c2.lerp(p3, t)
        let d = a.lerp(b, t), e = b.lerp(c, t), m = d.lerp(e, t)
        return ((a, d, m), (e, c, p3))
    }

    /// Deletes an anchor; a deleted `.move` promotes the following segment's end to the new start.
    public static func delete(_ ref: PointRef, in art: inout VectorArt) {
        guard ref.role == .anchor, art.shapes.indices.contains(ref.shape), !art.shapes[ref.shape].hasPointLabels else { return }
        var cmds = art.shapes[ref.shape].commands
        guard cmds.indices.contains(ref.command) else { return }
        let removed = cmds[ref.command]
        cmds.remove(at: ref.command)
        if case .move = removed, cmds.indices.contains(ref.command) {
            switch cmds[ref.command] {
            case .line(let p): cmds[ref.command] = .move(p)
            case .quad(_, let p): cmds[ref.command] = .move(p)
            case .cubic(_, _, let p): cmds[ref.command] = .move(p)
            case .move, .close: break
            }
        }
        art.shapes[ref.shape].commands = cmds
        art.bounds = VectorArt.computeBounds(art.shapes)
    }
}

extension PathCommand {
    var endPoint: Vec2? {
        switch self {
        case .move(let p), .line(let p), .quad(_, let p), .cubic(_, _, let p): return p
        case .close: return nil
        }
    }
}


// MARK: - Live and baked Follow Path

/// One connected, posed Bézier contour. Adaptive subdivision includes
/// collinear reversals; binary search is in stage distance, not Bézier t.
struct GuidePath {
    private var points: [Vec2] = []
    private var lengths: [Double] = []
    var total: Double { lengths.last ?? 0 }

    var closed = false

    init?(commands mapped: [PathCommand]) {
        guard (2...8192).contains(mapped.count) else { return nil }
        if case .close = mapped[mapped.count-1] { closed = true }
        guard case .move(let origin) = mapped[0], append(origin) else { return nil }
        for i in 1..<mapped.count {
            guard let last = points.last else { return nil }
            switch mapped[i] {
            case .move: return nil // never draw a bridge over a disconnected contour
            case .close: guard i == mapped.count - 1, append(origin) else { return nil }
            case .line(let end): guard append(end) else { return nil }
            case .quad(let c, let end):
                guard cubic(last, last.lerp(c, 2 / 3), end.lerp(c, 2 / 3), end, depth: 0) else { return nil }
            case .cubic(let a, let b, let end):
                guard cubic(last, a, b, end, depth: 0) else { return nil }
            }
        }
        guard total >= 0.5 else { return nil }
    }

    private mutating func append(_ p: Vec2) -> Bool {
        guard abs(p.x) <= 100_000, abs(p.y) <= 100_000, points.count < 8192 else { return false }
        let step = points.last?.distance(to: p) ?? 0
        if points.isEmpty || step > 1e-8 {
            points.append(p)
            lengths.append(total + step)
        }
        return true
    }

    private mutating func cubic(_ p: Vec2, _ a: Vec2, _ b: Vec2, _ q: Vec2, depth: Int) -> Bool {
        // A collinear cubic may double back, so flatness alone is insufficient.
        let excess = p.distance(to: a) + a.distance(to: b) + b.distance(to: q) - p.distance(to: q)
        guard excess.isFinite else { return false }
        if excess < 0.05 && a.distanceToSegment(p, q) <= 0.1 && b.distanceToSegment(p, q) <= 0.1 {
            return append(q)
        }
        guard depth < 12 else { return false }
        let ab = a.lerp(b, 0.5), pa = p.lerp(a, 0.5), bq = b.lerp(q, 0.5)
        let c = pa.lerp(ab, 0.5), d = ab.lerp(bq, 0.5), mid = c.lerp(d, 0.5)
        return cubic(p, pa, c, mid, depth: depth + 1) && cubic(mid, d, bq, q, depth: depth + 1)
    }

    func sample(_ fraction: Double) -> (position: Vec2, direction: Vec2) {
        let distance = max(0, min(1, fraction)) * total
        var lo = 0, hi = lengths.count - 1
        while hi > lo + 1 {
            let mid = (lo + hi) / 2
            if lengths[mid] < distance { lo = mid } else { hi = mid }
        }
        let u = (distance - lengths[lo]) / (lengths[hi] - lengths[lo])
        // A constant chord angle would stair-step visibly on a slow, smooth turn.
        // Blend directions across flat subdivisions, but leave sharp corners intact.
        let closed = points.first == points.last
        let segment = (points[hi] - points[lo]).normalized
        func smooth(_ adjacent: Vec2) -> Vec2 {
            let n = adjacent.normalized
            return n.dot(segment) > 0.9 ? (n + segment).normalized : segment
        }
        var a = segment, b = segment
        if lo > 0 || closed { a = smooth(points[lo] - points[lo > 0 ? lo - 1 : points.count - 2]) }
        if hi + 1 < points.count || closed { b = smooth(points[hi + 1 < points.count ? hi + 1 : 1] - points[hi]) }
        return (points[lo].lerp(points[hi], u), a.lerp(b, u).normalized)
    }
}

extension GuidePath {
    /// Wrapping happens at the seam, not during key interpolation. An open
    /// rail extends along its endpoint tangent so a bent tail never collapses.
    func along(_ distance: Double) -> (position: Vec2, direction: Vec2) {
        if closed {
            let value = distance.truncatingRemainder(dividingBy: total)
            return sample((value < 0 ? value + total : value) / total)
        }
        let u = min(total, max(0, distance))
        let p = sample(u / total)
        return (p.position + p.direction * (distance - u), p.direction)
    }
}

struct PathFollow: Hashable, Codable {
    var guide: UUID
    var shape: Int
    var progress: Track
    var orientation: Bool
    var offset: Double
    var normal: Double
    var bend: Bool
}

struct PathSample: Hashable {
    /// Stage position and travel tangent after the side offset, before
    /// the follower’s own translation and before optical projection.
    let position: Vec2
    let direction: Vec2
    let distance: Double
    let length: Double
    let progress: Double
}

/// Final local-space deformer: after skinning/Curvers, before the layer
/// and lens matrices. The stored inverse cancels only the follower matrix,
/// never the subsequently applied depth projection.
struct PathBend {
    let rail: GuidePath
    let pivot: Vec2
    let frame: AffineTransform
    let inverse: AffineTransform
    let origin: Vec2
    let tangent: Vec2
    let distance: Double
    let normal: Double

    var resolution: Double {
        max(0.5, min(12, rail.total / 48) / max(0.01, max(frame.scaleX, frame.scaleY)))
    }

    func apply(_ p: Vec2) -> Vec2 {
        let d = frame.applyVector(p - pivot)
        let here = rail.along(distance + d.dot(tangent))
        let offset = here.direction.perpendicular * (normal + d.dot(tangent.perpendicular))
        return pivot + inverse.applyVector(here.position + offset - origin)
    }
}

extension PathFollow {
    enum Problem: LocalizedError {
        case target, source, cycle, range, motion, key, complexity
        var errorDescription: String? {
            switch self {
            case .target: return "请使用未受路径约束的本地图层或组。弯曲支持矢量，以及不充当蒙版的图片、单行文字。"
            case .source: return "请选择单条连续的矢量轮廓。路径过短、断开或当前帧缩放为零。"
            case .cycle: return "跟随路径和父组引用不能形成循环，也不能引用缺失图层。"
            case .range: return "请检查帧范围、转向角度和侧向距离。起止时间需相隔至少一帧。"
            case .motion: return "开曲线进度为 0–100%，闭合路径最多正反 100 圈。请检查缓动和进度键。"
            case .key: return "未找到该帧的路径键。至少保留一个进度键，或直接解除路径。"
            case .complexity: return "单工程最多 256 条跟随约束、每条 8192 个键。请简化引导曲线。"
            }
        }
    }

    static let easings: [Easing] = [.linear, .easeIn, .easeOut, .easeInOut]

    /// Dependencies can include a guide's animated ancestors and even
    /// another follower. Validate the complete graph, not just source IDs.
    /// Nonrecursive Kahn ordering avoids stack growth on imported trees.
    static func order(_ layers: [Layer]) -> [Int]? {
        var indices = [UUID: Int]()
        for i in layers.indices {
            guard indices.updateValue(i, forKey: layers[i].id) == nil else { return nil }
        }
        var pending = Array(repeating: 0, count: layers.count)
        var uses = [[Int]](repeating: [], count: layers.count)
        var queue = [Int]()
        for i in layers.indices {
            for dependency in [layers[i].parentID, layers[i].pathFollow?.guide] {
                guard let id = dependency else { continue }
                guard let previous = indices[id] else { return nil }
                pending[i] += 1
                uses[previous].append(i)
            }
            if pending[i] == 0 { queue.append(i) }
        }
        var cursor = 0
        while cursor < queue.count {
            for index in uses[queue[cursor]] {
                pending[index] -= 1
                if pending[index] == 0 { queue.append(index) }
            }
            cursor += 1
        }
        return queue.count == layers.count ? queue : nil
    }

    /// First/last held, reversals on a key use the outgoing segment. At
    /// standstill use incoming travel (or the first future move at the head).
    /// This never reads the previous rendered frame.
    func travelSign(at time: Double) -> Double {
        let keys = progress.keys
        guard keys.count > 1 else { return 1 }
        var incoming: Double?
        for i in 1..<keys.count {
            let delta = keys[i].value - keys[i-1].value
            if keys[i].time <= time {
                if delta != 0 { incoming = delta }
                continue
            }
            if delta != 0 { return delta < 0 ? -1 : 1 }
            if let incoming { return incoming < 0 ? -1 : 1 }
        }
        return (incoming ?? 1) < 0 ? -1 : 1
    }

    func validateMotion(closed: Bool) throws {
        let keys = progress.keys
        let range: ClosedRange<Double> = closed ? -100...100 : 0...1
        guard (1...8192).contains(keys.count), Set(keys.map(\.id)).count == keys.count else { throw Problem.complexity }
        guard !progress.isDiscrete, !progress.isMuted, progress.modifier == nil,
              range.contains(progress.defaultValue) else { throw Problem.motion }
        var previous = -1.0
        for k in keys {
            guard (0..<1_000_000).contains(k.time), k.time - previous > 1e-7,
                  range.contains(k.value), Self.easings.contains(k.easing),
                  k.cp1 == nil, k.cp2 == nil else { throw Problem.motion }
            if let w = k.curveWindow {
                guard k.easing.valid(window: w) else { throw Problem.motion }
            }
            previous = k.time
        }
    }
}

extension Project {
    func validatePathFollows() throws {
        let followers = layers.filter { $0.pathFollow != nil }
        guard !followers.isEmpty else { return }
        guard followers.count <= 256 else { throw PathFollow.Problem.complexity }
        guard PathFollow.order(layers) != nil else { throw PathFollow.Problem.cycle }
        let table = Dictionary(uniqueKeysWithValues: layers.map { ($0.id, $0) })
        let masks = Set(layers.flatMap { $0.maskStencils.map(\.source) })
        var checked = [UUID: [Int: Bool]]()
        var remaining = 262_144
        var accounted = Set<UUID>()
        for l in followers {
            guard let f = l.pathFollow, l.stageLane == nil, l.jointPatch == nil else { throw PathFollow.Problem.target }
            guard abs(f.offset) <= 360, abs(f.normal) <= 16_384,
                  f.orientation || (!f.bend && f.offset == 0) else { throw PathFollow.Problem.range }
            if f.bend {
                switch l.kind {
                case .vector:
                    guard let drawing = l.art, !drawing.isEmpty else { throw PathFollow.Problem.target }
                case .image:
                    guard let asset = assets.first(where: { $0.id == l.assetID }),
                          MaskStackEdit.validPNG(asset.pngBase64), !l.bounds.isEmpty, !masks.contains(l.id)
                    else { throw PathFollow.Problem.target }
                case .text:
                    guard let text = l.text, text.boxWidth == 0, !text.text.isEmpty, text.text.count <= 2048,
                          !text.text.contains(where: \.isNewline), !l.bounds.isEmpty, !masks.contains(l.id)
                    else { throw PathFollow.Problem.target }
                default: throw PathFollow.Problem.target
                }
            }
            guard let g = table[f.guide], g.kind == .vector, g.jointPatch == nil,
                  let art = g.art, art.shapes.indices.contains(f.shape) else { throw PathFollow.Problem.source }
            if accounted.insert(g.id).inserted {
                for shape in art.shapes {
                    remaining -= shape.commands.count
                    if remaining < 0 { throw PathFollow.Problem.complexity }
                }
            }
            if let closed = checked[g.id]?[f.shape] {
                try f.validateMotion(closed: closed)
            } else {
                guard let path = GuidePath(commands: art.shapes[f.shape].commands) else { throw PathFollow.Problem.source }
                checked[g.id, default: [:]][f.shape] = path.closed
                try f.validateMotion(closed: path.closed)
            }
        }
    }
}

extension GuidePath {
    var polyline: [Vec2] { points }

    /// Touch projection uses the *same* distances as playback. For coincident
    /// crossings, keep the branch nearest the previous progress instead of
    /// jumping to the first segment in drawing order.
    func nearestFraction(to point: Vec2, around progress: Double) -> Double {
        var best = Double.infinity, fraction = progress
        for i in 1..<points.count {
            let ab = points[i] - points[i-1]
            let t = min(1, max(0, (point - points[i-1]).dot(ab) / ab.dot(ab)))
            let error = point.distance(to: points[i-1] + ab * t)
            var u = (lengths[i-1] + t * (lengths[i] - lengths[i-1])) / total
            if closed { u += (progress - u).rounded() }
            if error < best - 1e-7 || (abs(error-best) <= 1e-7 && abs(u-progress) < abs(fraction-progress)) {
                best = error
                fraction = u
            }
        }
        return min(100, max(-100, fraction))
    }
}


// MARK: - D06 / persistent source-point identity

extension VectorArt {
    var hasPointLabels:Bool { shapes.contains(where: \.hasPointLabels) }
    func junctionMembers(_ id:Int) -> [PointRef] {
        var refs = [PointRef]()
        for (s,shape) in shapes.enumerated() {
            guard let slots = shape.pointJunctions else { continue }
            for (c,n) in slots where n == id {
                refs.append(PointRef(shape:s,command:c,role:.anchor))
            }
        }
        return refs
    }

    /// Only explicit links count. Coincidence at a particular frame is never
    /// an instruction to attach another stroke. One knot per shape per link.
    func validatePointLabels() throws {
        if hasBucketRegions { try validateBucketRegions() }
        guard shapes.count <= 2048 else { throw VectorPointError.limit }
        var shared = [Int:(point:Vec2,count:Int)]()
        var total = 0
        for s in shapes {
            total += s.commands.count
            guard total <= 8192 else { throw VectorPointError.limit }
            if let hidden = s.hiddenAnchors {
                guard !hidden.isEmpty, hidden.count <= s.commands.count else { throw VectorPointError.topology }
                var prior = -1
                for c in hidden {
                    guard c > prior, s.commands.indices.contains(c), s.commands[c].endPoint != nil
                    else { throw VectorPointError.point }
                    prior = c
                }
            }
            guard let slots = s.pointJunctions else { continue }
            guard !slots.isEmpty, slots.count <= s.commands.count, Set(slots.values).count == slots.count
            else { throw VectorPointError.topology }
            var open = false
            // Detect eligible open subpaths in one pass, including multiple M's.
            var pending = false
            for (i,c) in s.commands.enumerated() {
                if case .move = c { open = true; pending = false }
                if case .close = c {
                    guard !pending else { throw VectorPointError.topology }
                    open = false
                }
                guard let id = slots[i] else { continue }
                guard open, (1...4096).contains(id), let q = c.endPoint,
                      VectorPointAnimation.valid(q) else { throw VectorPointError.point }
                pending = true
                let other = shared[id] ?? (point:q,count:0)
                guard q == other.point, other.count < 32 else { throw VectorPointError.topology }
                shared[id] = (point:q,count:other.count+1)
            }
            guard slots.keys.allSatisfy(s.commands.indices.contains) else { throw VectorPointError.point }
        }
        guard shared.values.allSatisfy({ $0.count > 1 }) else { throw VectorPointError.topology }
    }

    /// A precision brush, transform or warp can move multiple source knots
    /// together. Follow each changed anchor exactly once, preserving the
    /// follower's local handle offsets rather than copying handle directions.
    mutating func propagateJunctions(from index:Int) throws {
        guard let source = shapes[index].pointJunctions else { return }
        var targets = [Int:Vec2]()
        for (c,id) in source {
            guard shapes[index].commands.indices.contains(c),
                  let q = shapes[index].commands[c].endPoint else { throw VectorPointError.point }
            targets[id] = q
        }
        for i in shapes.indices where i != index {
            guard let slots = shapes[i].pointJunctions else { continue }
            for (c,id) in slots {
                guard let q = targets[id] else { continue }
                let ref = PointRef(shape:i,command:c,role:.anchor)
                PointEditing.moveOne(ref,in:&self,to:q,moveHandles:true)
            }
        }
        bounds = VectorArt.computeBounds(shapes)
        try validatePointLabels()
    }
}

// MARK: - D15 / linked paint between a contour and a finite divider

extension VectorArt {
    /// One explicitly welded cycle, not a nearest-point search or a
    /// temporary face assembled from split paths. Persist the participating
    /// source roles and reuse their existing two-way junction identities.
    func bucketLoopOrder() throws -> [(slot:Int,reversed:Bool)] {
        let sources = shapes.indices.filter { shapes[$0].bucketRole == .rim }
        let order = try bucketLoopComponents(sources)
        guard order.count == 1, let ring = order.first else { throw VectorPointError.topology }
        return ring
    }

    /// Entire connected components, by explicit two-way junction identity.
    /// No geometric nearest-neighbor or angle-dependent traversal.
    func bucketLoopComponents(_ sources:[Int]) throws -> [[(slot:Int,reversed:Bool)]] {
        guard (2...128).contains(sources.count), Set(sources).count == sources.count,
              sources.allSatisfy(shapes.indices.contains) else { throw VectorPointError.topology }
        struct End {
            let slot:Int
            let tail:Bool
        }
        var ends = [Int:[End]](), pairs = [Int:(Int,Int)](), segments = 0
        for i in sources {
            let shape = shapes[i], commands = shape.commands
            guard commands.count >= 2, case .move? = commands.first,
                  commands.dropFirst().allSatisfy({
                      switch $0 { case .line,.quad,.cubic: return true; default: return false }
                  }), let junctions = shape.pointJunctions, junctions.count == 2,
                  let a = junctions[0], let b = junctions[commands.count-1], a != b,
                  shape.pointRig == nil, shape.ink == nil
            else { throw VectorPointError.topology }
            ends[a,default:[]].append(.init(slot:i,tail:false))
            ends[b,default:[]].append(.init(slot:i,tail:true))
            pairs[i] = (a,b); segments += commands.count-1
        }
        guard (3...512).contains(segments), ends.values.allSatisfy({ $0.count == 2 }) else { throw VectorPointError.topology }
        // An unrelated branch sharing a boundary junction is unqualified.
        let sourceSet = Set(sources)
        guard shapes.indices.filter({ !sourceSet.contains($0) }).allSatisfy({ i in
            (shapes[i].pointJunctions ?? [:]).values.allSatisfy { ends[$0] == nil }
        }) else { throw VectorPointError.topology }
        var loops = [[(slot:Int,reversed:Bool)]](), seen = Set<Int>()
        for first in sources where !seen.contains(first) {
            var order = [(slot:Int,reversed:Bool)]()
            var i = first, reverse = false, curves = 0
            while seen.insert(i).inserted {
                guard let pair = pairs[i], let next = ends[reverse ? pair.0 : pair.1]?.first(where:{ $0.slot != i })
                else { throw VectorPointError.topology }
                order.append((i,reverse)); curves += shapes[i].commands.count-1; i = next.slot; reverse = next.tail
            }
            guard i == first, !reverse, (2...32).contains(order.count), (3...128).contains(curves)
            else { throw VectorPointError.topology }
            loops.append(order)
            guard loops.count <= 12 else { throw VectorPointError.topology }
        }
        return loops
    }

    /// The seam is deliberately not a junction. Only two *unlabelled*
    /// terminals of a single explicit chain may be joined, and only in
    /// the display copy. No nearest-neighbour search at edit or play time.
    static let bucketSeamLimit = 2.0
    struct BucketSeam {
        let order:[(slot:Int,reversed:Bool)]
        let first:PointRef
        let last:PointRef
        let gap:Double
    }

    func bucketSeam(_ sources:[Int]) throws -> BucketSeam {
        let chosen = Set(sources)
        guard (1...32).contains(sources.count), chosen.count == sources.count,
              sources.allSatisfy(shapes.indices.contains) else { throw VectorPointError.topology }
        var joins = [Int:[PointRef]](), free = [PointRef](), segments = 0
        for i in sources {
            let shape = shapes[i], path = shape.commands
            let ids = shape.pointJunctions ?? [:]
            guard (2...129).contains(path.count), case .move? = path.first,
                  path.dropFirst().allSatisfy({
                      switch $0 { case .line,.quad,.cubic: return true; default: return false }
                  }), ids.keys.allSatisfy({ $0 == 0 || $0 == path.count-1 }),
                  ids.values.allSatisfy({ (1...4096).contains($0) }), Set(ids.values).count == ids.count,
                  shape.pointRig == nil, shape.ink == nil else { throw VectorPointError.topology }
            segments += path.count-1
            for command in [0,path.count-1] {
                let ref = PointRef(shape:i,command:command,role:.anchor)
                if let id = ids[command] { joins[id,default:[]].append(ref) }
                else { free.append(ref) }
            }
        }
        guard free.count == 2, (3...128).contains(segments),
              joins.values.allSatisfy({ $0.count == 2 }),
              shapes.indices.filter({ !chosen.contains($0) }).allSatisfy({ i in
                  (shapes[i].pointJunctions ?? [:]).values.allSatisfy { joins[$0] == nil }
              }) else { throw VectorPointError.topology }
        var entry = free[0], seen = Set<Int>(), order = [(slot:Int,reversed:Bool)]()
        while seen.insert(entry.shape).inserted {
            let i = entry.shape, reverse = entry.command != 0
            order.append((i,reverse))
            let exit = PointRef(shape:i,command:reverse ? 0 : shapes[i].commands.count-1,role:.anchor)
            guard exit != free[1] else {
                // A detached cycle alongside a valid open chain is ambiguous.
                guard seen == chosen, let a = shapes[free[0].shape].commands[free[0].command].endPoint,
                      let b = shapes[i].commands[exit.command].endPoint,
                      VectorPointAnimation.valid(a), VectorPointAnimation.valid(b)
                else { throw VectorPointError.topology }
                return BucketSeam(order:order,first:free[0],last:exit,gap:a.distance(to:b))
            }
            guard let id = shapes[i].pointJunctions?[exit.command],
                  let next = joins[id]?.first(where:{ $0.shape != i }) else { throw VectorPointError.topology }
            entry = next
        }
        throw VectorPointError.topology
    }

    /// For a convex anchor polygon, each curve occupies its own exterior
    /// half-plane and stays strictly inside all other edge half-planes
    /// except at shared corners. The Bézier convex-hull property plus
    /// monotone chord controls certifies disjoint sections without chords.
    func bucketLoopPath() throws -> [PathCommand]? { try bucketLoopPath(try bucketLoopOrder()) }

    func bucketLoopPath(_ order:[(slot:Int,reversed:Bool)], closingSeam:Bool = false) throws -> [PathCommand]? {
        // The persisted path evaluator is also used by the offline master
        // renderer. It needs exact authored segments, not the interactive
        // bucket splitter/arrangement or any planar-graph dependencies.
        struct Edge {
            let a:Vec2, b:Vec2, handles:[Vec2]
            var reversed:Self { .init(a:b,b:a,handles:Array(handles.reversed())) }
            var output:PathCommand {
                switch handles.count {
                case 1: return .quad(control:handles[0],to:b)
                case 2: return .cubic(c1:handles[0],c2:handles[1],to:b)
                default: return .line(b)
                }
            }
        }
        var edges = [Edge]()
        for (i,reverse) in order {
            let shape = shapes[i], commands = shape.commands
            guard shape.strokeWidth.isFinite, case .move(let start)? = commands.first,
                  VectorPointAnimation.valid(start) else { throw VectorPointError.topology }
            var prior = start, span = [Edge]()
            for command in commands.dropFirst() {
                let end:Vec2, controls:[Vec2]
                switch command {
                case .line(let p): end = p; controls = []
                case .quad(let h,let p): end = p; controls = [h]
                case .cubic(let h,let k,let p): end = p; controls = [h,k]
                default: throw VectorPointError.topology
                }
                guard VectorPointAnimation.valid(end), controls.allSatisfy(VectorPointAnimation.valid)
                else { throw VectorPointError.topology }
                guard prior != end || controls.contains(where:{ $0 != prior }) else { return nil }
                span.append(.init(a:prior,b:end,handles:controls)); prior = end
            }
            edges += reverse ? span.reversed().map(\.reversed) : span
        }
        guard let first = edges.first, let last = edges.last, edges.count >= 3 else { return nil }
        // Preserve every sampled line/handle. The final close command, not
        // a new source point or a new visible stroke, bridges the free ends.
        let authored = edges
        func cross(_ a:Vec2,_ b:Vec2) -> Double { a.x*b.y-a.y*b.x }
        if closingSeam {
            guard first.a.distance(to:last.b) <= Self.bucketSeamLimit else { return nil }
            if last.b != first.a { edges.append(Edge(a:last.b,b:first.a,handles:[])) }
            if edges.allSatisfy({ $0.handles.isEmpty }) {
                // A straight chain may be concave. Test every non-adjacent
                // pair including the temporary chord, not just the ink.
                guard edges.allSatisfy({ $0.a.distance(to:$0.b) > 1e-5 }),
                      zip(edges,Array(edges.dropFirst())+[first]).allSatisfy({ $0.0.b == $0.1.a }),
                      BucketSlice.simplePolygon(edges.map(\.a)) else { return nil }
                return [.move(first.a)] + authored.map(\.output) + [.close]
            }
            // A seam often continues a straight edge (e.g. the final two
            // pixels of a rectangle). Merge only exact forward-collinear
            // lines for the convexity proof. Never flatten a curve, round a
            // corner, reconnect a broken junction, or erase a reversal.
            func merges(_ l:Edge,_ r:Edge) -> Bool {
                let d = l.b-l.a, e = r.b-r.a
                return l.handles.isEmpty && r.handles.isEmpty && l.b == r.a &&
                    cross(d,e) == 0 && d.dot(e) > 0
            }
            var proof = [Edge]()
            for edge in edges {
                guard edge.a.distance(to:edge.b) > 1e-5 else { return nil }
                if let prior = proof.last, merges(prior,edge) {
                    proof[proof.count-1] = Edge(a:prior.a,b:edge.b,handles:[])
                } else { proof.append(edge) }
            }
            if proof.count >= 2, let end = proof.last, merges(end,proof[0]) {
                proof[0] = Edge(a:end.a,b:proof[0].b,handles:[])
                proof.removeLast()
            }
            edges = proof
        }
        guard edges.count >= 3, zip(edges,Array(edges.dropFirst())+[edges[0]]).allSatisfy({ $0.0.b == $0.1.a })
        else { return nil }
        let turn = cross(edges[0].b-edges[0].a,edges[1].b-edges[1].a)
        guard abs(turn) > 1e-7 else { return nil }
        let sign = turn > 0 ? 1.0 : -1.0
        let vertices = edges.map(\.a)
        let epsilon = 1e-7
        for (i,edge) in edges.enumerated() {
            let d = edge.b-edge.a, length = d.length
            guard length > 1e-5 else { return nil }
            let axis = d/length
            func side(_ p:Vec2) -> Double { sign*cross(axis,p-edge.a) }
            guard vertices.indices.allSatisfy({ $0 == i || $0 == (i+1)%edges.count || side(vertices[$0]) > epsilon })
            else { return nil }
            for j in edges.indices where j != i {
                guard edges[j].handles.allSatisfy({ side($0) > epsilon }) else { return nil }
            }
            var previous = 0.0
            for h in edge.handles {
                let u = (h-edge.a).dot(axis)
                guard u > previous+epsilon, u < length-epsilon, side(h) <= 0 else { return nil }
                previous = u
            }
        }
        return [.move(first.a)] + authored.map(\.output) + [.close]
    }
}


/// Source labels, not command offsets. The generated side has no authored
/// points: moving its original paths is the only way to change its geometry.
enum BucketRole: String, Codable, Hashable {
    case rim, divider, positive, negative, seam
    var isPaint: Bool { self == .positive || self == .negative || self == .seam }
}

extension VectorArt {
    var hasBucketRegions: Bool { shapes.contains { $0.bucketRole != nil } }
    var hasBucketSeam: Bool { shapes.contains { $0.bucketRole == .seam } }
    var hasBucketLoop: Bool {
        !hasBucketSeam && !shapes.contains(where:{ $0.bucketRole == .divider }) &&
            shapes.filter { $0.bucketRole == .rim }.count >= 2
    }

    /// Positions are deliberately not part of the graph invariant. A moving
    /// line can leave the contour and come back. Never retarget another line.
    func validateBucketRegions() throws {
        guard !hasLiquidShapes, shapes.count <= 2048 else { throw VectorPointError.topology }
        if hasBucketSeam || hasBucketLoop {
            let role:BucketRole = hasBucketSeam ? .seam : .positive
            let paint = shapes.filter { $0.bucketRole == role }
            guard paint.count == 1, let slot = paint.first, slot.commands.isEmpty,
                  slot.pointRig == nil, slot.ink == nil, slot.pointJunctions == nil, slot.hiddenAnchors == nil,
                  slot.strokeHex == nil, slot.strokeWidth == 0,
                  shapes.allSatisfy({ $0.bucketRole == nil || $0.bucketRole == role || $0.bucketRole == .rim })
            else { throw VectorPointError.topology }
            if role == .seam {
                _ = try bucketSeam(shapes.indices.filter { shapes[$0].bucketRole == .rim })
            } else { _ = try bucketLoopOrder() }
            return
        }
        var seen = Set<BucketRole>()
        for s in shapes {
            guard let role = s.bucketRole else { continue }
            guard seen.insert(role).inserted else { throw VectorPointError.topology }
            let path = s.commands
            if role.isPaint {
                guard path.isEmpty, s.pointRig == nil, s.ink == nil, s.pointJunctions == nil,
                      s.hiddenAnchors == nil, s.strokeHex == nil, s.strokeWidth == 0
                else { throw VectorPointError.topology }
                continue
            }
            guard case .move? = path.first else { throw VectorPointError.topology }
            if role == .divider {
                guard (2...130).contains(path.count), path.dropFirst().allSatisfy({
                    switch $0 {
                    case .line: return true
                    case .quad, .cubic: return path.count == 2
                    default: return false
                    }
                }) else { throw VectorPointError.topology }
            } else {
                guard (4...130).contains(path.count), path.last == .close else { throw VectorPointError.topology }
                for c in path.dropFirst().dropLast() {
                    switch c {
                    case .line, .quad, .cubic: break
                    default: throw VectorPointError.topology
                    }
                }
            }
        }
        guard seen.contains(.rim), seen.contains(.divider), seen.contains(where: { $0.isPaint })
        else { throw VectorPointError.topology }
    }

    /// A segmented straight divider is still one directed finite line.
    /// Animated folds, reversals or zero-length segments hide the live fill,
    /// rather than silently replacing the authored line with its chord.
    static func bucketDividerAxis(_ path:[PathCommand]) -> (Vec2,Vec2)? {
        guard (2...130).contains(path.count),case .move(let a)? = path.first,
              case .line(let b)? = path.last,
              VectorPointAnimation.valid(a),VectorPointAnimation.valid(b) else { return nil }
        let delta = b-a, length = delta.length
        guard length > 1e-7 else { return nil }
        let axis = delta/length, normal = Vec2(-axis.y,axis.x)
        var previous = 0.0
        for command in path.dropFirst() {
            guard case .line(let q) = command,VectorPointAnimation.valid(q) else { return nil }
            let along = (q-a).dot(axis)
            guard abs((q-a).dot(normal)) <= 1e-7,along-previous > 1e-7,
                  along <= length+1e-7 else { return nil }
            previous = along
        }
        return (a,b)
    }

    static func bucketPaths(rim: [PathCommand], divider: [PathCommand]) -> [BucketRole:[PathCommand]] {
        if let (a,b) = bucketDividerAxis(divider) {
            return BucketSlice.solve(rim,from:a,to:b)
        }
        return BucketSlice.solveCurve(rim,divider:divider)
    }

    /// Called *after* sampling point animation/rigging. An open, tangent or
    /// ambiguous region is empty for this pose, never frozen or flood-filled.
    /// Strip the tags in the display copy to avoid applying the operator twice.
    func resolvingBucketRegions() throws -> VectorArt {
        guard hasBucketRegions else { return self }
        try validateBucketRegions()
        if hasBucketSeam || hasBucketLoop, let slot = shapes.firstIndex(where:{ $0.bucketRole?.isPaint == true }) {
            var result = self
            if hasBucketSeam {
                let seam = try bucketSeam(shapes.indices.filter { shapes[$0].bucketRole == .rim })
                result.shapes[slot].commands = try bucketLoopPath(seam.order,closingSeam:true) ?? []
            } else {
                result.shapes[slot].commands = try bucketLoopPath() ?? []
            }
            for i in result.shapes.indices { result.shapes[i].bucketRole = nil }
            return result
        }
        guard let rim = shapes.first(where: { $0.bucketRole == .rim }),
              let divider = shapes.first(where: { $0.bucketRole == .divider })
        else { throw VectorPointError.topology }
        let paths = Self.bucketPaths(rim:rim.commands,divider:divider.commands)
        var result = self
        for i in shapes.indices {
            guard let role = shapes[i].bucketRole else { continue }
            result.shapes[i].bucketRole = nil
            if role.isPaint { result.shapes[i].commands = paths[role] ?? [] }
        }
        return result
    }
}

/// Straight divider through a convex Bézier rim or a simple polygon;
/// alternatively a single monotone Bézier through a convex polygon.
/// Split only for display, in parameter space, so cubic handles survive every frame.
private enum BucketSlice {
    private struct Piece {
        var start: Vec2
        var command: PathCommand
        var end: Vec2 { command.endPoint ?? start }
        var controls: [Vec2] {
            switch command {
            case let .quad(c,_): return [c]
            case let .cubic(c,d,_): return [c,d]
            default: return []
            }
        }
        func split(_ t: Double) -> (Self,Self) {
            switch command {
            case let .quad(c,b):
                let (l,r) = PointEditing.splitQuad(start,c,b,t)
                return (Self(start:start,command:.quad(control:l.0,to:l.1)),
                        Self(start:l.1,command:.quad(control:r.0,to:r.1)))
            case let .cubic(c,d,b):
                let (l,r) = PointEditing.splitCubic(start,c,d,b,t)
                return (Self(start:start,command:.cubic(c1:l.0,c2:l.1,to:l.2)),
                        Self(start:l.2,command:.cubic(c1:r.0,c2:r.1,to:r.2)))
            default:
                let q = start.lerp(end,t)
                return (Self(start:start,command:.line(q)),Self(start:q,command:command))
            }
        }
    }

    /// Reject self-crossings, concave control hulls and doubled-back edges.
    /// Monotone winding of exactly one turn permits straight collinear spans.
    private static func convex(_ points: [Vec2]) -> Bool {
        guard points.count >= 3 else { return false }
        var turn = 0.0, direction = 0.0
        for i in points.indices {
            let a = points[(i+1) % points.count] - points[i]
            let b = points[(i+2) % points.count] - points[(i+1) % points.count]
            let angle = atan2(a.x*b.y - a.y*b.x, a.dot(b))
            guard abs(angle) < Double.pi - 1e-8 else { return false }
            if abs(angle) <= 1e-9 { continue }
            if direction == 0 { direction = angle }
            guard direction * angle > 0 else { return false }
            turn += angle
        }
        return abs(abs(turn) - 2 * Double.pi) < 1e-6
    }

    /// Nonconvex straight-sided rims may be supported without assuming that
    /// a nonconvex Bezier control polygon certifies a simple curved boundary.
    /// Reject non-adjacent touching/overlapping edges and adjacent reversals.
    static func simplePolygon(_ vertices:[Vec2]) -> Bool {
        let n = vertices.count, epsilon = 1e-7
        guard (3...130).contains(n) else { return false }
        func cross(_ a:Vec2,_ b:Vec2) -> Double { a.x*b.y-a.y*b.x }
        var area = 0.0
        for i in vertices.indices {
            let a = vertices[i], b = vertices[(i+1)%n], c = vertices[(i+2)%n]
            let ab = b-a, bc = c-b
            guard ab.length > epsilon else { return false }
            if abs(cross(ab,bc)) <= epsilon*max(ab.length,bc.length), ab.dot(bc) <= 0 {
                return false
            }
            area += cross(a-vertices[0],b-vertices[0])
        }
        guard area.isFinite,abs(area) > epsilon else { return false }
        for i in vertices.indices {
            let a = vertices[i], b = vertices[(i+1)%n], d = b-a
            for j in (i+1)..<n {
                if j == i+1 || (i == 0 && j == n-1) { continue }
                let c = vertices[j], e = vertices[(j+1)%n], v = e-c
                if a.distanceToSegment(c,e) <= epsilon || b.distanceToSegment(c,e) <= epsilon ||
                    c.distanceToSegment(a,b) <= epsilon || e.distanceToSegment(a,b) <= epsilon { return false }
                let ca = cross(d,c-a), ea = cross(d,e-a)
                let ac = cross(v,a-c), bc = cross(v,b-c)
                if (ca > 0) != (ea > 0), (ac > 0) != (bc > 0) { return false }
            }
        }
        return true
    }

    /// Clip the authored Bézier against each inward half-plane. Require one
    /// unambiguous entry and exit; do not substitute the endpoint chord for a
    /// bent stroke, including on a frame where its control points double back.
    static func solveCurve(_ path:[PathCommand], divider:[PathCommand]) -> [BucketRole:[PathCommand]] {
        let eps = 1e-7
        guard divider.count == 2, case .move(let a) = divider[0],
              case .move(let first)? = path.first, path.last == .close,
              (4...130).contains(path.count) else { return [:] }
        let curve = Piece(start:a,command:divider[1])
        guard !curve.controls.isEmpty else { return [:] }
        let controls = [a]+curve.controls+[curve.end]
        let axis = (curve.end-a).normalized
        guard controls.allSatisfy(VectorPointAnimation.valid),
              zip(controls,controls.dropFirst()).allSatisfy({ ($1-$0).dot(axis) > eps })
        else { return [:] }
        var vertices = [first]
        for c in path.dropFirst().dropLast() {
            guard case .line(let p) = c else { return [:] }
            vertices.append(p)
        }
        if vertices.last == first { vertices.removeLast() }
        guard vertices.allSatisfy(VectorPointAnimation.valid), convex(vertices) else { return [:] }
        let n = vertices.count
        var area = 0.0
        for i in vertices.indices {
            area += (vertices[i]-first).perpendicular.dot(vertices[(i+1)%n]-first)
        }
        guard abs(area) > eps else { return [:] }
        let winding = area > 0 ? 1.0 : -1.0
        var entry = (t:0.0,edge:-1), exit = (t:1.0,edge:-1)
        var normals = [Vec2]()
        for i in vertices.indices {
            let start = vertices[i], edge = vertices[(i+1)%n]-start
            guard edge.length > eps else { return [:] }
            let normal = edge.normalized.perpendicular * winding
            normals.append(normal)
            func distance(_ p:Vec2) -> Double { (p-start).dot(normal) }
            let d = controls.map(distance)
            if d.allSatisfy({ $0 >= 0 }), d.contains(where:{ $0 > eps }) { continue }
            // Exactly one Bernstein sign change certifies a single crossing.
            // Multiple crossings of a supporting line are out of scope even
            // if they would happen on the extension of a short polygon edge.
            let signs = d.filter { $0 != 0 }.map { $0 > 0 }
            guard abs(d[0]) > eps, abs(d[d.count-1]) > eps,
                  zip(signs,signs.dropFirst()).filter({ $0 != $1 }).count == 1 else { return [:] }
            var lo = 0.0, hi = 1.0
            for _ in 0..<48 {
                let mid = (lo+hi)/2
                if (distance(curve.split(mid).0.end) < 0) == (d[0] < 0) { lo = mid } else { hi = mid }
            }
            let t = (lo+hi)/2
            if d[0] < 0 {
                if t > entry.t { entry = (t,i) }
            } else if t < exit.t { exit = (t,i) }
        }
        guard entry.edge >= 0, exit.edge >= 0, entry.edge != exit.edge, entry.t < exit.t else { return [:] }
        let middle = curve.split(exit.t).0.split(entry.t/exit.t).1
        // Avoid corners, slivers and coincident planes. This also checks the
        // roots on their finite edges instead of on infinite extensions.
        for (p,index) in [(middle.start,entry.edge),(middle.end,exit.edge)] {
            for i in vertices.indices {
                let distance = (p-vertices[i]).dot(normals[i])
                if i == index ? abs(distance) > eps : distance <= eps { return [:] }
            }
        }
        let reverse:PathCommand
        switch middle.command {
        case .quad(let c,_): reverse = .quad(control:c,to:middle.start)
        case .cubic(let c1,let c2,_): reverse = .cubic(c1:c2,c2:c1,to:middle.start)
        default: return [:]
        }
        func loop(_ start:Vec2,_ divider:PathCommand,from:Int,to:Int) -> [PathCommand] {
            var commands = [PathCommand.move(start),divider], i = from
            while i != to { i = (i+1)%n; commands.append(.line(vertices[i])) }
            commands.append(.close)
            return commands
        }
        // The forward curve's left side is positive, independent of winding.
        let forward = loop(middle.start,middle.command,from:exit.edge,to:entry.edge)
        let backward = loop(middle.end,reverse,from:entry.edge,to:exit.edge)
        return area > 0 ? [.positive:forward,.negative:backward] : [.positive:backward,.negative:forward]
    }

    static func solve(_ path:[PathCommand], from a:Vec2, to b:Vec2) -> [BucketRole:[PathCommand]] {
        let delta = b-a, length = delta.length, epsilon = 1e-7
        guard VectorPointAnimation.valid(a), VectorPointAnimation.valid(b), length > epsilon,
              case .move(let origin)? = path.first else { return [:] }
        let axis = delta / length, normal = Vec2(-axis.y,axis.x)
        func side(_ p:Vec2) -> Double { (p-a).dot(normal) }
        var segments = [Piece](), hull = [origin], previous = origin
        for c in path.dropFirst() {
            let segment = Piece(start:previous,command:c == .close ? .line(origin) : c)
            let points = segment.controls + [segment.end]
            guard points.allSatisfy(VectorPointAnimation.valid) else { return [:] }
            for v in points where hull.last?.distance(to:v) ?? 0 > epsilon { hull.append(v) }
            if points.contains(where:{ $0.distance(to:previous) > epsilon }) { segments.append(segment) }
            previous = segment.end
        }
        if let last = hull.last, last.distance(to:origin) <= epsilon { hull.removeLast() }
        let straight = segments.allSatisfy { $0.controls.isEmpty }
        guard convex(hull) || (straight && simplePolygon(hull)) else { return [:] }

        var runs = [(piece:Piece, positive:Bool)]()
        // Subdivide only where the control distances straddle zero. A curve
        // can cross twice even if its two endpoints lie on the same side.
        var budget = 1024
        func classify(_ s:Piece, _ depth:Int) -> Bool {
            budget -= 1
            guard budget >= 0 else { return false }
            let offsets = ([s.start]+s.controls+[s.end]).map(side)
            let signs = offsets.filter { abs($0) > epsilon }.map { $0 > 0 }
            guard let first = signs.first else { return false }
            let flips = zip(signs,signs.dropFirst()).filter { $0 != $1 }.count
            if flips == 0 {
                runs.append((s,first)); return true
            }
            if flips > 1 || abs(side(s.start)) <= epsilon || abs(side(s.end)) <= epsilon {
                guard depth < 24 else { return false }
                let (l,r) = s.split(0.5)
                return classify(l,depth+1) && classify(r,depth+1)
            }
            // One sign change in the Bernstein coefficients gives one root.
            var lo = 0.0, hi = 1.0
            for _ in 0..<48 {
                let mid = (lo+hi)/2
                if (side(s.split(mid).0.end) > 0) == first { lo = mid } else { hi = mid }
            }
            let (l,r) = s.split((lo+hi)/2)
            runs.append((l,first)); runs.append((r,!first))
            return true
        }
        guard segments.allSatisfy({ classify($0,0) }), runs.count > 1 else { return [:] }
        let starts = runs.indices.filter { runs[$0].positive != runs[($0+runs.count-1)%runs.count].positive }
        guard starts.count == 2 else { return [:] }
        var result = [BucketRole:[PathCommand]]()
        for start in starts {
            let at = runs[start].piece.start
            let u = (at-a).dot(axis)
            guard u >= -epsilon, u <= length+epsilon, abs(side(at)) <= epsilon else { return [:] }
            var commands = [PathCommand.move(at)]
            var i = start
            repeat {
                commands.append(runs[i].piece.command)
                i = (i+1) % runs.count
            } while runs[i].positive == runs[start].positive
            commands.append(.close)
            result[runs[start].positive ? .positive : .negative] = commands
        }
        return result
    }
}

// MARK: - Switch-layer vector interpolation

/// A switch track always chooses one direct child. Opt-in interpolation only
/// replaces that child's sampled drawing between two compatible key values.
enum VectorSwitchInterpolation {
    static let maxChildren = 64
    private static let maxShapes = 128
    private static let maxCommands = 4096

    enum Problem: LocalizedError {
        case owner, artwork, unchanged

        var errorDescription: String? {
            switch self {
            case .owner: return "请选择本地普通切换组，不能使用序列、三维缓存或带换画时钟的组。"
            case .artwork: return "需要 2–64 份拓扑一致的矢量画稿。请选择按相同顺序排列的子层和路径；不支持将绑定、曲线变形、蒙版、特效或动态画笔插入这类补间。"
            case .unchanged: return "切换组的补间设置没有变化。"
            }
        }
    }

    struct Pair {
        let from: UUID
        let to: UUID
        let phase: Double
    }

    static func ordinary(_ layer: Layer) -> Bool {
        layer.kind == .switchLayer && layer.mediaSamples == nil &&
        layer.meshStage == nil && layer.stageLane == nil
    }

    static func available(_ layer: Layer, in project: Project) -> Bool {
        guard ordinary(layer), (2...maxChildren).contains(layer.childIDs.count),
              !layer.tags.contains(where: { $0.hasPrefix("animuse:linked:") }),
              !project.linkedSceneList.contains(where: {
                  $0.groupID == layer.id || $0.layers.values.contains(layer.id)
              }) else { return false }
        return true
    }

    static func compatibleChildren(_ layer: Layer, _ children: [Layer]) -> Bool {
        guard ordinary(layer), (2...maxChildren).contains(children.count),
              children.map(\.id) == layer.childIDs, Set(layer.childIDs).count == children.count,
              children.allSatisfy({ $0.parentID == layer.id }),
              let first = children.first.flatMap({ drawing($0, at: 0) }) else { return false }
        return children.dropFirst().allSatisfy { child in
            guard let art = drawing(child, at: 0) else { return false }
            return compatible(first, art)
        }
    }

    static func set(_ id: UUID, enabled: Bool, in project: inout Project) throws {
        guard let i = project.layerIndex(id), ordinary(project.layers[i]) else { throw Problem.owner }
        let group = project.layers[i]
        guard !project.linkedSceneList.contains(where: { $0.groupID == id || $0.layers.values.contains(id) })
        else { throw Problem.owner }
        guard (group.switchChildInterpolation == true) != enabled else { throw Problem.unchanged }
        if enabled {
            guard available(group, in: project),
                  compatibleChildren(group, group.childIDs.compactMap { project.layer($0) })
            else { throw Problem.artwork }
        }
        project.layers[i].switchChildInterpolation = enabled ? true : nil
    }

    static func sampledIDs(in project: Project) -> Set<UUID> {
        Set(project.layers.lazy.filter { $0.switchChildInterpolation == true && ordinary($0) }
            .flatMap(\.childIDs))
    }

    static func pair(_ layer: Layer, track: Track, time: Double, chosen: UUID) -> Pair? {
        guard layer.switchChildInterpolation == true, ordinary(layer),
              (2...maxChildren).contains(layer.childIDs.count), track.isDiscrete,
              !track.isMuted, track.modifier == nil, !track.keys.isEmpty, time.isFinite, time > 0,
              let last = track.keys.last, time < last.time else { return nil }
        // The implicit setup choice is at time zero. Find the adjacent authored
        // keys, not any previous sampled frame (export may seek in any order).
        var lo = 0, hi = track.keys.count
        while lo < hi {
            let mid = lo + (hi-lo)/2
            if track.keys[mid].time <= time { lo = mid+1 } else { hi = mid }
        }
        guard lo < track.keys.count else { return nil }
        let left = lo > 0 ? track.keys[lo-1] : nil
        let right = track.keys[lo]
        let start = left?.time ?? 0
        guard start < time, time < right.time, right.time - start > 1e-9,
              let a = Int(exactly: left?.value ?? track.defaultValue), layer.childIDs.indices.contains(a),
              let b = Int(exactly: right.value), layer.childIDs.indices.contains(b),
              a != b, layer.childIDs[a] == chosen else { return nil }
        let u = (time - start) / (right.time - start)
        guard u > 0, u < 1 else { return nil }
        return Pair(from:chosen, to:layer.childIDs[b], phase:u)
    }

    private static func drawing(_ layer: Layer, at time: Double) -> VectorArt? {
        guard layer.kind == .vector, layer.visible, layer.childIDs.isEmpty,
              layer.stageLane == nil, layer.timelineBlock == nil, layer.pathFollow == nil,
              layer.planeTravel == nil, layer.planeDistance == nil, layer.jointPatch == nil,
              layer.boundBoneIDs.isEmpty, !layer.hasPointRig, !layer.hasPoseOffsets,
              !layer.hasCurvers, !layer.hasVisualEffects, !layer.hasSmartShapes,
              !layer.hasSmartPaint, !layer.hasPaintKeys, layer.hasDynamicEffects == false,
              layer.maskLayerID == nil, layer.memberMask == nil, (layer.blendMode ?? .normal) == .normal,
              layer.pointAnimation?.clothLayout == nil,
              let art = layer.vectorArt(at: time, samplingPaint: false),
              (1...maxShapes).contains(art.shapes.count), !art.hasBucketRegions, !art.hasLiquidShapes,
              !art.hasArtTracks, !art.hasInk else { return nil }
        var remaining = maxCommands
        for shape in art.shapes {
            guard shape.gradient == nil, shape.paintStyle == nil, shape.styleLinks == nil,
                  !shape.commands.isEmpty else { return nil }
            remaining -= shape.commands.count
            guard remaining >= 0 else { return nil }
        }
        return art
    }

    private static func compatible(_ a: VectorArt, _ b: VectorArt) -> Bool {
        guard a.shapes.count == b.shapes.count else { return false }
        for (left,right) in zip(a.shapes,b.shapes) {
            guard left.commands.count == right.commands.count else { return false }
            for (x,y) in zip(left.commands,right.commands) {
                switch (x,y) {
                case (.move, .move), (.line, .line), (.quad, .quad), (.cubic, .cubic), (.close, .close): break
                default: return false
                }
            }
        }
        return true
    }

    static func drawing(from: Layer, to: Layer, relativeA: AffineTransform,
                        relativeB: AffineTransform, at time: Double, phase: Double) -> VectorArt? {
        guard phase.isFinite, phase > 0, phase < 1, from.id != to.id,
              from.parentID != nil, from.parentID == to.parentID,
              let a = drawing(from, at: time), let b = drawing(to, at: time),
              compatible(a,b), abs(relativeA.a*relativeA.d - relativeA.b*relativeA.c) > 1e-8
              else { return nil }
        // Convert the target into the outgoing child's local space. Shared
        // parent transforms, camera motion and projection stay outside the
        // morph so they are composed once, even for hidden parents/rewinds.
        let target = relativeA.inverted * relativeB
        let end = b.transformed(by:target)
        let first = PointEditing.points(in:a).map(\.position)
        let last = PointEditing.points(in:end).map(\.position)
        guard first.count == last.count else { return nil }
        let points = zip(first,last).map { $0.lerp($1,phase) }
        guard points.allSatisfy(VectorPointAnimation.valid) else { return nil }
        // Fill/stroke stay on the source choice until the authored switch.
        return a.replacingPositions(points)
    }
}

// MARK: - Live particle banks

extension CurveParticles {
    /// Evaluate the guide after its animated non-uniform scale, before the
    /// bank/ancestor transform. Arc-length spacing belongs to the local bank.
    static func path(_ guide: Layer, time t: Double) -> GuidePath? {
        guard guide.kind == .vector, let art = guide.vectorArt(at:t,samplingPaint:false),
              art.shapes.count == 1, let stroke = art.shapes.first,
              stroke.gradient == nil, stroke.paintStyle == nil,
              (stroke.fillHex.isEmpty || stroke.fillHex == "none" ||
               (stroke.fillHex.count == 9 && stroke.fillHex.hasSuffix("00"))),
              (2...2048).contains(stroke.commands.count) else { return nil }
        let a = guide.anim
        let centre = guide.pivot + Vec2(a.x.value(at:t),a.y.value(at:t))
        let m = AffineTransform.translation(centre)
              * AffineTransform.rotation(radians:a.rotation.value(at:t)*Angle.deg2rad)
              * AffineTransform.scale(a.scaleX.value(at:t),a.scaleY.value(at:t))
              * AffineTransform.translation(-guide.pivot)
        return GuidePath(commands:VectorArt.transformed(stroke.commands,by:m))
    }

    private static func independent(_ ids:Set<UUID>, in p:Project) -> Bool {
        !p.linkedSceneList.contains { link in
            ids.contains(link.groupID) || link.layers.values.contains(where:ids.contains)
        } && !p.layers.contains { layer in
            ids.contains(layer.id) && layer.tags.contains { $0.hasPrefix("animuse:linked:") }
        }
    }

    static func simple(_ l:Layer) -> Bool {
        guard l.kind == .vector, let art = l.art, !art.isEmpty, l.parentID == nil,
              l.boundBoneIDs.isEmpty, l.pathFollow == nil, !l.hasPointRig, !l.hasCurvers,
              !l.hasSmartShapes, l.smartChannels == nil, l.warpCage == nil, l.jointPatch == nil,
              l.maskStencils.isEmpty, l.effects == nil, !l.hasPaintKeys, !art.hasArtTracks,
              !art.hasLiquidShapes, !art.hasBucketRegions, !art.hasInk, l.planeTravel == nil, l.planeDistance == nil,
              l.stageLane == nil, l.timelineBlock == nil, (l.blendMode ?? .normal) == .normal,
              l.pointAnimation?.clothLayout == nil else { return false }
        return art.shapes.allSatisfy { $0.styleLinks == nil }
    }

    private static func copyTracks(_ input:LayerAnimation) -> LayerAnimation {
        var output = input
        for path in [\LayerAnimation.x,\.y,\.rotation,\.scaleX,\.scaleY,\.opacity,\.switchIndex] {
            for j in output[keyPath:path].keys.indices { output[keyPath:path].keys[j].id = UUID() }
        }
        return output
    }

    /// The originals are read only. The new hidden guide has real point keys
    /// and the sprites have real layer tracks: editing these inside the new
    /// group updates every copy without regenerating or deleting source art.
    @discardableResult
    static func create(guide:UUID, artwork:[UUID], recipe:Recipe, in p:inout Project) throws -> String {
        let ids = Set(artwork + [guide])
        guard ids.count == artwork.count+1, independent(ids,in:p) else { throw Issue.artwork }
        guard let rail = p.layer(guide), simple(rail), path(rail,time:0) != nil else { throw Issue.guide }
        let sources = p.sortedLayers.filter { ids.contains($0.id) && $0.id != guide }
        guard (1...8).contains(sources.count), sources.count == artwork.count,
              sources.allSatisfy({ simple($0) && !$0.hasPointKeys }),
              !p.smartBoneList.contains(where:{ controller in
                  controller.enabled && controller.targets.contains { ids.contains($0.targetID) }
              }) else { throw Issue.artwork }
        guard p.layers.count + artwork.count + 2 <= 4096, abs(Double(p.maxOrder)) < 1e9,
              sources.allSatisfy({ ($0.art?.shapes.count ?? 0) <= 256 && ($0.art?.shapes.reduce(0) { $0 + $1.commands.count } ?? 0) <= 4096 }) else {
            throw Issue.budget
        }
        let partitions = try recipe.partitions(sources.count)
        let occupied = Set(p.layers.map { $0.name.lowercased() })
        let prefix = String(rail.name.prefix(32)) + "·粒子"
        var suffix = 1, title = prefix
        while occupied.contains(title.lowercased()) ||
                (0...sources.count).contains(where:{ occupied.contains((title+"·"+String($0)).lowercased()) }) {
            suffix += 1; title = prefix + String(suffix)
        }
        var group = Layer(name:title,kind:.group,order:p.maxOrder+10,tags:[groupTag])
        var guideCopy = Layer(name:title+"·0",kind:.vector,parentID:group.id,order:0,visible:false,
                              art:rail.art,pivot:rail.pivot,bounds:rail.bounds,tags:[guideTag],anim:copyTracks(rail.anim))
        if var points = rail.pointAnimation {
            points.keys = points.keys.map { k in
                var copy = VectorPointKey(time:k.time,positions:k.positions,easing:k.easing,hold:k.hold)
                copy.curveWindow = k.curveWindow
                return copy
            }
            guideCopy.pointAnimation = points
        }
        var children = [guideCopy]
        for (i,source) in sources.enumerated() {
            var ps = ParticleSettings()
            ps.seed = recipe.seed; ps.count = partitions[i].count; ps.kind = "curve"
            ps.areaW = p.canvasWidth; ps.areaH = p.canvasHeight
            ps.drift = .zero; ps.twinkle = false; ps.sizeMin = 1; ps.sizeMax = 1
            ps.curve = CurveParticles(recipe:recipe,slots:partitions[i])
            children.append(Layer(name:title+"·"+String(i+1),kind:.particle,parentID:group.id,order:i+1,
                                  art:source.art,pivot:source.pivot,bounds:source.bounds,bindingMode:.rigid,
                                  tags:["particles","curve"],anim:copyTracks(source.anim),particle:ps))
        }
        group.childIDs = children.map(\.id)
        p.layers.append(group)
        p.layers.append(contentsOf:children)
        return title
    }

    static func update(group id:UUID, recipe:Recipe, in p:inout Project) throws {
        guard let group = p.layer(id), group.kind == .group, group.tags.contains(groupTag) else { throw Issue.group }
        let children = p.sortedLayers.filter { $0.parentID == id }
        let assets = children.filter { $0.kind == .particle && $0.particle?.curve != nil }
        let guides = children.filter { $0.kind == .vector && $0.tags.contains(guideTag) }
        guard guides.count == 1, children.count == assets.count+1,
              Set(children.map(\.id)) == Set(group.childIDs),
              independent(Set(group.childIDs + [id]),in:p) else { throw Issue.group }
        let partitions = try recipe.partitions(assets.count)
        var edits = [(Int,ParticleSettings)]()
        for (i,child) in assets.enumerated() {
            guard let slot = p.layerIndex(child.id), var ps = child.particle else { throw Issue.group }
            ps.curve = CurveParticles(recipe:recipe,slots:partitions[i])
            ps.count = partitions[i].count; ps.seed = recipe.seed
            if child.particle != ps { edits.append((slot,ps)) }
        }
        guard !edits.isEmpty else { throw Issue.recipe }
        for (slot,ps) in edits { p.layers[slot].particle = ps }
    }
}
