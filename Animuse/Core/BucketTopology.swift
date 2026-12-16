import Foundation

/// Editable path segments, never a polygonal replacement of a Bézier. Chords
/// are used only to find a hit/intersection or to compute a winding number.
struct BucketCurve {
    var shape: Int
    var command: Int
    var path: Int
    var a: Vec2
    var b: Vec2
    var handles: [Vec2]
    var width: Double
    var output: PathCommand {
        switch handles.count {
        case 1: return .quad(control:handles[0],to:b)
        case 2: return .cubic(c1:handles[0],c2:handles[1],to:b)
        default: return .line(b)
        }
    }
    var reversed: Self {
        Self(shape:shape,command:command,path:path,a:b,b:a,handles:Array(handles.reversed()),width:width)
    }
    func split(_ u: Double) -> (Self, Self) {
        var left = self, right = self
        switch handles.count {
        case 1:
            let (l,r) = PointEditing.splitQuad(a,handles[0],b,u)
            left.handles = [l.0]; right.handles = [r.0]
            left.b = l.1
        case 2:
            let (l,r) = PointEditing.splitCubic(a,handles[0],handles[1],b,u)
            left.handles = [l.0,l.1]; right.handles = [r.0,r.1]
            left.b = l.2
        default: left.b = a.lerp(b,u)
        }
        right.a = left.b
        return (left,right)
    }
    func derivative(_ u: Double) -> Vec2 {
        switch handles.count {
        case 1: return (handles[0]-a).lerp(b-handles[0],u)*2
        case 2:
            let middle = handles[1]-handles[0]
            return (handles[0]-a).lerp(middle,u).lerp(middle.lerp(b-handles[1],u),u)*3
        default: return b-a
        }
    }
    var direction: Double { ((handles.first(where:{$0 != a}) ?? b)-a).angle }
    struct Chord {
        let a: Vec2, b: Vec2, lo: Double, hi: Double
        func parameter(_ q: Vec2) -> Double {
            let v = b-a
            return lo + (hi-lo)*max(0,min(1,(q-a).dot(v)/max(1e-20,v.dot(v))))
        }
    }
    func chords(_ error:Double = 0.125) -> [Chord] {
        var result = [Chord]()
        func add(_ e:Self,_ lo:Double,_ hi:Double,_ remaining:Int) {
            if remaining == 0 || e.handles.allSatisfy({ $0.distanceToSegment(e.a,e.b) <= error }) {
                if e.a != e.b { result.append(Chord(a:e.a,b:e.b,lo:lo,hi:hi)) }
                return
            }
            let (l,r) = e.split(0.5), m = (lo+hi)*0.5
            add(l,lo,m,remaining-1); add(r,m,hi,remaining-1)
        }
        add(self,0,1,10)
        return result
    }
    static func read(_ s: VectorShape, shape:Int, implicitClose:Bool = false, hide:Bool = true) throws -> [Self] {
        guard s.commands.count <= 16_384, s.strokeWidth.isFinite else { throw VectorBucket.Problem.complexity }
        let hidden = Set(hide ? s.ink?.hiddenEdges ?? [] : [])
        var curves = [Self](), start:Vec2?, previous:Vec2?, path = 0
        func emit(_ p:Vec2, _ handles:[Vec2], _ i:Int) throws {
            guard VectorPointAnimation.valid(p), handles.allSatisfy(VectorPointAnimation.valid) else { throw VectorBucket.Problem.input }
            if let a = previous, !hidden.contains(i), a != p || handles.contains(where:{$0 != a}) {
                curves.append(Self(shape:shape,command:i,path:path,a:a,b:p,handles:handles,width:s.strokeWidth))
            }
            previous = p
        }
        for (i,c) in s.commands.enumerated() {
            switch c {
            case .move(let p):
                if implicitClose, let start { try emit(start,[],i) }
                guard VectorPointAnimation.valid(p) else { throw VectorBucket.Problem.input }
                start = p; previous = p; path = i
            case .line(let p): try emit(p,[],i)
            case .quad(let c, let p): try emit(p,[c],i)
            case .cubic(let c, let d, let p): try emit(p,[c,d],i)
            case .close: if let start { try emit(start,[],i) }
            }
        }
        if implicitClose, let start { try emit(start,[],s.commands.count) }
        return curves
    }

    static func winding(_ point:Vec2, _ a:Vec2, _ b:Vec2) -> Int {
        guard (a.y > point.y) != (b.y > point.y),
              a.x+(point.y-a.y)*(b.x-a.x)/(b.y-a.y) > point.x else { return 0 }
        return a.y < b.y ? 1 : -1
    }
}

/// Temporary planar graph shared by exact fill, tail removal and welding.
/// New graph vertices at intersections are split with de Casteljau, so the
/// editable result contains the source line/quadratic/cubic sections.
struct BucketTopology {
    typealias Problem = VectorBucket.Problem
    typealias Curve = BucketCurve
    private(set) var edges: [Curve]
    private(set) var incident: [Vec2:[Int]] = [:]
    private let original: VectorArt

    init(art: VectorArt, gap:Double) throws {
        original = art
        var curves = [Curve]()
        for (i,s) in art.shapes.enumerated() where VectorBucket.hasStroke(s) {
            if let ink = s.ink, !ink.keys.isEmpty || !ink.stops.isEmpty || ink.hasBrushKeys || ink.hasNoise || ink.redrawEvery != nil { throw Problem.profile }
            curves += try Curve.read(s,shape:i)
            guard curves.count <= 4096 else { throw Problem.complexity }
        }
        guard !curves.isEmpty else { throw Problem.overlay }
        var cuts = Array(repeating:Set<Double>([0,1]), count:curves.count)
        let pieces = try Self.pieces(curves)
        try Self.intersections(pieces,curves,&cuts)
        if gap > 0 { try Self.bridge(pieces,gap:gap,curves:&curves,cuts:&cuts) }
        var made = [Curve]()
        // Endpoints computed by two independent Bézier evaluations share a node.
        var canonical = [Vec2:Vec2]()
        func snap(_ q:Vec2) -> Vec2 {
            let key = Vec2((q.x*1e5).rounded(),(q.y*1e5).rounded())
            if let p = canonical[key] { return p }
            canonical[key] = q
            return q
        }
        for (i,c) in curves.enumerated() {
            var rest = c, u = 0.0
            for v in cuts[i].sorted() where v > u+1e-9 {
                let pair = v >= 1-1e-9 ? (rest,rest) : rest.split((v-u)/(1-u))
                var e = pair.0
                rest = pair.1; u = v
                e.a = snap(e.a); e.b = snap(e.b)
                if e.a == e.b && e.handles.isEmpty { continue }
                made.append(e)
                guard made.count <= 8192 else { throw Problem.complexity }
            }
        }
        edges = made
        for (i,e) in made.enumerated() {
            incident[e.a,default:[]].append(2*i)
            incident[e.b,default:[]].append(2*i+1)
        }
    }
    private struct Piece {
        let i:Int
        let c: Curve.Chord
        var left: Double { min(c.a.x,c.b.x) }
        var right: Double { max(c.a.x,c.b.x) }
    }
    private static func pieces(_ curves:[Curve]) throws -> [Piece] {
        var result = [Piece]()
        for (i,e) in curves.enumerated() {
            for c in e.chords(0.05) { result.append(Piece(i:i,c:c)) }
            guard result.count <= 20_000 else { throw Problem.complexity }
        }
        return result.sorted { ($0.left,$0.i,$0.c.lo) < ($1.left,$1.i,$1.c.lo) }
    }
    private static func intersections(_ pieces:[Piece],_ curves:[Curve],_ cuts:inout [Set<Double>]) throws {
        func cross(_ a:Vec2, _ b:Vec2) -> Double { a.x*b.y-a.y*b.x }
        var budget = 2_000_000, hits = 0
        for (k,p) in pieces.enumerated() {
            let s = p.c.b-p.c.a
            for j in (k+1)..<pieces.count {
                let q = pieces[j]
                if q.left > p.right+1e-8 { break }
                budget -= 1
                guard budget > 0 else { throw Problem.complexity }
                if p.i == q.i && (p.c.hi == q.c.lo || p.c.lo == q.c.hi) { continue }
                if max(p.c.a.y,p.c.b.y) < min(q.c.a.y,q.c.b.y)-1e-8 ||
                   max(q.c.a.y,q.c.b.y) < min(p.c.a.y,p.c.b.y)-1e-8 { continue }
                let t = q.c.b-q.c.a, d = q.c.a-p.c.a, det = cross(s,t)
                guard abs(det) > 1e-12 else { continue }
                let a = cross(d,t)/det, b = cross(d,s)/det
                guard a >= -1e-8, a <= 1+1e-8, b >= -1e-8, b <= 1+1e-8 else { continue }
                var u = p.c.lo + a*(p.c.hi-p.c.lo), v = q.c.lo + b*(q.c.hi-q.c.lo)
                let x = curves[p.i], y = curves[q.i]
                // Refine the chord hit in the original pair of parameter spaces.
                for _ in 0..<8 {
                    let diff = y.split(v).0.b-x.split(u).0.b
                    if diff.length < 1e-10 { break }
                    let dx = x.derivative(u), dy = y.derivative(v), denom = cross(dx,dy)
                    guard abs(denom) > 1e-11 else { break }
                    u += cross(diff,dy)/denom; v += cross(diff,dx)/denom
                    if u < -0.01 || v < -0.01 || u > 1.01 || v > 1.01 { break }
                }
                guard u >= -1e-8, v >= -1e-8, u <= 1+1e-8, v <= 1+1e-8,
                      x.split(u).0.b.distance(to:y.split(v).0.b) < 1e-7 else { continue }
                cuts[p.i].insert(max(0,min(1,u))); cuts[q.i].insert(max(0,min(1,v)))
                hits += 1
                guard hits <= 24_000 else { throw Problem.complexity }
            }
        }
    }

    // Close only exposed ends. Do not globally inflate line widths, erase small
    // islands or shrink the boundary of a drawing merely because gap > 0.
    private static func bridge(_ pieces:[Piece],gap:Double,curves:inout [Curve],cuts:inout [Set<Double>]) throws {
        var degree = [Vec2:Int]()
        for (i,e) in curves.enumerated() {
            degree[e.a,default:0] += 1; degree[e.b,default:0] += 1
            for u in cuts[i] where u > 1e-9 && u < 1-1e-9 { degree[e.split(u).0.b,default:0] += 2 }
        }
        var free = Set(degree.filter{$0.value == 1}.keys)
        let order = free.sorted { ($0.y,$0.x) < ($1.y,$1.x) }
        guard free.count <= 4096, free.count*pieces.count <= 4_000_000 else { throw Problem.complexity }
        for tip in order where free.contains(tip) {
            var best: (index:Int, t:Double, point:Vec2, d:Double)?
            for p in pieces {
                let e = curves[p.i]
                guard e.a != tip, e.b != tip, p.left-gap <= tip.x, p.right+gap >= tip.x else { continue }
                let t = p.c.parameter(tip), q = e.split(t).0.b, d = tip.distance(to:q)
                guard d > 1e-8, d <= gap, d < (best?.d ?? .infinity) else { continue }
                if degree[q] == 1 && !free.contains(q) { continue }
                best = (p.i,t,q,d)
            }
            guard let m = best else { continue }
            free.remove(tip); free.remove(m.point)
            cuts[m.index].insert(m.t)
            curves.append(Curve(shape:-1,command:-1,path:-1,a:tip,b:m.point,handles:[],width:0))
            cuts.append([0,1])
        }
    }

    func oriented(_ id:Int) -> Curve { id % 2 == 0 ? edges[id/2] : edges[id/2].reversed }
    struct Face {
        var path: [Curve]
        var chords: [Curve.Chord]
        var area: Double
        func contains(_ q:Vec2) -> Bool {
            chords.reduce(0) { $0 + Curve.winding(q,$1.a,$1.b) } != 0
        }
        var commands: [PathCommand] {
            guard let first = path.first else { return [] }
            var stream = [PathCommand.move(first.a)]
            for (i,e) in path.enumerated() where i < path.count-1 || !e.handles.isEmpty { stream.append(e.output) }
            stream.append(.close)
            return stream
        }
    }

    private func faces(_ seed:Vec2) throws -> [Face] {
        var next = [Int:Int]()
        for list in incident.values {
            let sorted = list.sorted {
                let l = oriented($0).direction, r = oriented($1).direction
                return l == r ? $0 < $1 : l < r
            }
            for (i,e) in sorted.enumerated() { next[e ^ 1] = sorted[(i+sorted.count-1)%sorted.count] }
        }
        var seen = Set<Int>(), result = [Face](), budget = 80_000
        for first in 0..<(2*edges.count) where !seen.contains(first) {
            var ids = [Int](), cursor = first
            repeat {
                guard let n = next[cursor], seen.insert(cursor).inserted else { throw Problem.complexity }
                if ids.last == (cursor ^ 1) { ids.removeLast() } else { ids.append(cursor) }
                cursor = n
            } while cursor != first
            var left = 0, right = ids.count
            while right-left >= 2 && ids[left] == (ids[right-1] ^ 1) { left += 1; right -= 1 }
            let path = ids[left..<right].map(oriented)
            var area = 0.0, lines = [Curve.Chord]()
            for e in path {
                let flat = e.chords(0.05)
                budget -= flat.count
                guard budget > 0 else { throw Problem.complexity }
                for s in flat {
                    guard seed.distanceToSegment(s.a,s.b) > max(0.05,e.width/2) else { throw Problem.seed }
                    area += s.a.x*s.b.y-s.a.y*s.b.x
                }
                lines += flat
            }
            if abs(area) > 1e-5 { result.append(Face(path:path,chords:lines,area:area/2)) }
        }
        return result
    }

    /// Isolated closed paths keep all their original points and stroke identity.
    /// For joined or intersecting paths, preserve the source and write only the
    /// face containing the seed, with clockwise exterior and opposite holes.
    func paint(_ seed:Vec2, _ color:String) throws -> (VectorArt,Int) {
        let loops = try faces(seed)
        guard let shell = loops.filter({ $0.area > 0 && $0.contains(seed) }).min(by:{$0.area < $1.area})
        else { throw Problem.open }
        var holes = [Face](), budget = 4_000_000
        for hole in loops.filter({$0.area < 0}).sorted(by:{$0.area < $1.area}) {
            guard !hole.contains(seed), let start = hole.path.first?.a else { continue }
            budget -= shell.chords.count
            guard budget >= 0 else { throw Problem.complexity }
            guard shell.contains(start) else { continue }
            var nested = false
            for other in holes {
                budget -= other.chords.count
                guard budget >= 0 else { throw Problem.complexity }
                if other.contains(start) { nested = true; break }
            }
            if !nested { holes.append(hole) }
        }
        if holes.isEmpty, let index = shell.path.first?.shape, index >= 0,
           shell.path.allSatisfy({$0.shape == index}), edges.filter({$0.shape == index}).count == shell.path.count {
            let s = original.shapes[index]
            if s.commands.last == .close, s.commands.filter({if case .move = $0 { return true }; return false}).count == 1,
               s.ink?.hiddenEdges.isEmpty != false, !VectorBucket.hasFill(s) {
                var result = original
                result.shapes[index].fillHex = color
                return (result,s.commands.count)
            }
        }
        let stream = shell.commands + holes.flatMap(\.commands)
        guard stream.count <= 8192 else { throw Problem.complexity }
        let fill = VectorShape(fillHex:color,commands:stream)
        return (VectorArt(shapes:[fill]+original.shapes),stream.count)
    }
}


extension VectorArt {
    /// One explicitly welded cycle, not a nearest-point search or a
    /// temporary face assembled from split paths. Persist the participating
    /// source roles and reuse their existing two-way junction identities.
    func bucketLoopOrder() throws -> [(slot:Int,reversed:Bool)] {
        let sources = shapes.indices.filter { shapes[$0].bucketRole == .rim }
        guard (2...32).contains(sources.count), let first = sources.first else { throw VectorPointError.topology }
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
        guard (3...128).contains(segments), ends.values.allSatisfy({ $0.count == 2 }) else { throw VectorPointError.topology }
        // An unrelated branch sharing a boundary junction is unqualified.
        let sourceSet = Set(sources)
        guard shapes.indices.filter({ !sourceSet.contains($0) }).allSatisfy({ i in
            (shapes[i].pointJunctions ?? [:]).values.allSatisfy { ends[$0] == nil }
        }) else { throw VectorPointError.topology }
        var order = [(slot:Int,reversed:Bool)](), seen = Set<Int>()
        var i = first, reverse = false
        while seen.insert(i).inserted {
            guard let pair = pairs[i], let next = ends[reverse ? pair.0 : pair.1]?.first(where:{ $0.slot != i })
            else { throw VectorPointError.topology }
            order.append((i,reverse)); i = next.slot; reverse = next.tail
        }
        guard i == first, !reverse, order.count == sources.count else { throw VectorPointError.topology }
        return order
    }

    /// For a convex anchor polygon, each curve occupies its own exterior
    /// half-plane and stays strictly inside all other edge half-planes
    /// except at shared corners. The Bézier convex-hull property plus
    /// monotone chord controls certifies disjoint sections without chords.
    func bucketLoopPath() throws -> [PathCommand]? {
        var edges = [BucketCurve]()
        for (i,reverse) in try bucketLoopOrder() {
            let shape = shapes[i], span = try BucketCurve.read(shape,shape:i)
            guard span.count == shape.commands.count-1 else { return nil }
            edges += reverse ? span.reversed().map(\.reversed) : span
        }
        guard let first = edges.first, edges.count >= 3,
              zip(edges,Array(edges.dropFirst())+[first]).allSatisfy({ $0.0.b == $0.1.a }) else { return nil }
        func cross(_ a:Vec2,_ b:Vec2) -> Double { a.x*b.y-a.y*b.x }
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
        return [.move(first.a)] + edges.map(\.output) + [.close]
    }
}
