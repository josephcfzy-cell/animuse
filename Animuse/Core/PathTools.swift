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
        let old: Vec2
        switch art.shapes[ref.shape].commands[ref.command] {
        case .move(let p), .line(let p), .quad(_, let p): old = p
        case .cubic(let c1, let c2, let p): old = ref.role == .controlIn ? c2 : (ref.role == .controlOut ? c1 : p)
        case .close: return
        }
        let delta = target - old
        func shift(_ p: Vec2, _ mask: Bool) -> Vec2 { mask ? p + delta : p }
        switch ref.role {
        case .anchor:
            switch art.shapes[ref.shape].commands[ref.command] {
            case .move(let p): art.shapes[ref.shape].commands[ref.command] = .move(p + delta)
            case .line(let p): art.shapes[ref.shape].commands[ref.command] = .line(p + delta)
            case .quad(let c, let p): art.shapes[ref.shape].commands[ref.command] = .quad(control: shift(c, moveHandles), to: p + delta)
            case .cubic(let c1, let c2, let p): art.shapes[ref.shape].commands[ref.command] = .cubic(c1: c1, c2: shift(c2, moveHandles), to: p + delta)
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
        art.bounds = VectorArt.computeBounds(art.shapes)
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
        guard let b = best, let rep = replacement else { return nil }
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
        guard ref.role == .anchor, art.shapes.indices.contains(ref.shape) else { return }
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
