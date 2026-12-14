import Foundation

/// A trim is a topology edit, unlike an ink hide. A pick on a tail removes the
/// whole dangling chain to the first junction. An interior cut requires two
/// junctions. A weld snaps an open end to a curve, or splits a selected crossing.
enum VectorTrim {
    enum Mode:String, CaseIterable, Identifiable {
        case tail, cut, weld
        var id:String { rawValue }
        var title:String {
            switch self {
            case .tail: return "裁尾"
            case .cut: return "切段"
            case .weld: return "焊接"
            }
        }
    }
    typealias Problem = VectorBucket.Problem
    private struct Hit {
        let index:Int
        let u:Double
        let distance:Double
        let point:Vec2
    }

    private static func nearest(_ q:Vec2,_ curves:[BucketCurve],radius:Double,excluding:Int? = nil) -> Hit? {
        var best:Hit?
        for (i,c) in curves.enumerated() where i != excluding {
            for chord in c.chords(0.035) {
                let u = chord.parameter(q)
                let p = u == 0 ? c.a : u == 1 ? c.b : c.split(u).0.b
                let d = p.distance(to:q)
                if d <= radius && d < (best?.distance ?? .infinity) { best = Hit(index:i,u:u,distance:d,point:p) }
            }
        }
        return best
    }

    @discardableResult static func apply(layerID:UUID, seed:Vec2, tolerance:Double, mode:Mode, in p:inout Project) throws -> Int {
        guard VectorPointAnimation.valid(seed), (0.5...16).contains(tolerance) else { throw Problem.input }
        let (index,art) = try VectorBucket.destination(layerID,time:0,in:p,changeTopology:true)
        guard !art.hasBucketRegions else { throw Problem.linked }
        guard p.layers[index].boundBoneIDs.isEmpty, !p.layers.contains(where: { $0.pathFollow?.guide == layerID })
        else { throw Problem.overlay }
        let graph = try BucketTopology(art:art,gap:0)
        var edges = graph.edges, touched = Set<Int>(), removed = Set<Int>()
        func touch(_ q:Vec2) {
            for d in graph.incident[q] ?? [] { touched.insert(graph.edges[d/2].shape) }
        }
        switch mode {
        case .tail, .cut:
            guard let hit = nearest(seed,edges,radius:tolerance) else { throw Problem.trim }
            func walk(_ id:Int) throws -> Vec2 {
                var d = id
                for _ in 0...edges.count {
                    let edge = graph.oriented(d)
                    touched.insert(edge.shape); removed.insert(d/2)
                    guard let incident = graph.incident[edge.b] else { throw Problem.trim }
                    if incident.count != 2 { return edge.b }
                    d = incident[0] == (d ^ 1) ? incident[1] : incident[0]
                }
                throw Problem.trim
            }
            let a = try walk(2*hit.index), b = try walk(2*hit.index+1)
            let left = graph.incident[a]?.count ?? 0, right = graph.incident[b]?.count ?? 0
            guard a != b, seed.distance(to:a) > 0.01 || left == 1,
                  seed.distance(to:b) > 0.01 || right == 1 else { throw Problem.trim }
            if mode == .tail {
                guard (left == 1 && right > 2) || (right == 1 && left > 2) else { throw Problem.trim }
            } else {
                guard left > 2, right > 2 else { throw Problem.trim }
            }
            touch(a); touch(b)
        case .weld:
            let candidates = graph.incident.keys.filter { point in
                let degree = graph.incident[point]?.count ?? 0
                return degree != 2 && seed.distance(to:point) <= tolerance
            }
            guard let q = candidates.min(by:{
                (seed.distance(to:$0),$0.x,$0.y) < (seed.distance(to:$1),$1.x,$1.y)
            }), let incident = graph.incident[q], let source = incident.first else { throw Problem.trim }
            touch(q)
            if incident.count == 1 {
                let i = source/2
                guard let hit = nearest(q,edges,radius:tolerance,excluding:i), hit.distance > 1e-7 else { throw Problem.trim }
                let other = edges[hit.index], point = hit.point
                guard point != graph.oriented(source).b else { throw Problem.trim }
                touched.insert(other.shape)
                if source%2 == 0 { edges[i].a = point } else { edges[i].b = point }
                if hit.u > 1e-9 && hit.u < 1-1e-9 {
                    let (l,r) = other.split(hit.u)
                    edges.replaceSubrange(hit.index...hit.index,with:[l,r])
                } else { touch(point) }
            }
        }
        // Fail before mutating anything if a connected style cannot be remapped.
        guard touched.allSatisfy({ art.shapes.indices.contains($0) &&
            !VectorBucket.hasFill(art.shapes[$0]) && art.shapes[$0].ink == nil && !art.shapes[$0].hasPointLabels }) else { throw Problem.profile }
        var groups = [Int:[BucketCurve]]()
        for (i,c) in edges.enumerated() where !removed.contains(i) && touched.contains(c.shape) {
            groups[c.shape,default:[]].append(c)
        }
        let affected = touched.sorted()
        if mode == .weld, affected.count == 2, affected[0]+1 == affected[1] {
            // Adjacent equal-style simple paths become one continuous path.
            // Non-adjacent paths never jump across an unrelated paint layer.
            let first = affected[0], last = affected[1]
            var styleA = art.shapes[first], styleB = art.shapes[last]
            styleA.commands = []; styleB.commands = []
            let controlled = p.layers[index].smartChannels?.contains { t in
                t.scope?.shape == first || t.scope?.shape == last
            } == true
            if !controlled, styleA == styleB, let a = groups[first], let b = groups[last],
               let joined = join(a,b) {
                groups[first] = joined
                groups[last] = []
            }
        }
        var shapes = [VectorShape](), changed = 0
        var slots = [Int:Int]()
        for (k,var s) in art.shapes.enumerated() {
            slots[k] = shapes.count
            if !touched.contains(k) { shapes.append(s); continue }
            guard let parts = groups[k], !parts.isEmpty else { slots[k] = nil; changed += 1; continue }
            var stream = [PathCommand](), previous:BucketCurve?, start:Vec2?
            for c in parts {
                if previous?.b != c.a || previous?.path != c.path {
                    stream.append(.move(c.a)); start = c.a
                }
                if s.commands.indices.contains(c.command), s.commands[c.command] == .close,
                   c.b == start, c.handles.isEmpty { stream.append(.close) }
                else { stream.append(c.output) }
                previous = c
            }
            if stream != s.commands { changed += 1 }
            guard stream.count <= 16_384 else { throw Problem.complexity }
            s.commands = stream; shapes.append(s)
        }
        guard !shapes.isEmpty, changed > 0 else { throw Problem.trim }
        let edited = VectorArt(shapes:shapes)
        try p.layers[index].remapPaintScopes { slots[$0] }
        p.layers[index].art = edited
        p.layers[index].bounds = edited.bounds
        return changed
    }

    private static func join(_ left:[BucketCurve], _ right:[BucketCurve]) -> [BucketCurve]? {
        guard let a = left.first, let b = right.first, let c = left.last, let d = right.last,
              a.a != c.b, b.a != d.b, left.allSatisfy({$0.path == a.path}),
              right.allSatisfy({$0.path == b.path}) else { return nil }
        let ordered: [BucketCurve]
        if c.b == b.a { ordered = left+right }
        else if c.b == d.b { ordered = left+right.reversed().map(\.reversed) }
        else if a.a == d.b { ordered = right+left }
        else if a.a == b.a { ordered = left.reversed().map(\.reversed)+right }
        else { return nil }
        return ordered.map { edge in
            var result = edge
            result.path = 0; result.command = -1
            return result
        }
    }
}
