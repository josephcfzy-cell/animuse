import Foundation

/// Restrict an easing to the preserved part of a move, rather than starting a
/// new acceleration after an editorial cut. Legacy keys have a nil window.
extension Easing {
    func phase(_ u: Double, within range: Vec2?) -> Double {
        guard let range else { return apply(u) }
        if u <= 0 { return 0 }
        if u >= 1 { return 1 }
        let a = apply(range.x), span = apply(range.y) - a
        return abs(span) > 1e-9 ? (apply(range.x + (range.y - range.x) * u) - a) / span : apply(u)
    }
    func valid(window: Vec2?) -> Bool {
        guard let window else { return true }
        return window.x >= 0 && window.x < window.y && window.y <= 1 &&
            abs(apply(window.y) - apply(window.x)) > 1e-9
    }
}

/// Shape keys contain geometry only. Fill/stroke, gradient, effects, pivot,
/// parent and rig remain editable on the original vector layer.
public struct VectorPointKey: Codable, Hashable, Identifiable {
    var curveWindow: Vec2?
    public let id: UUID
    public var time: Double
    public var positions: [Vec2]
    public var easing: Easing
    public var hold: Bool
    public init(id: UUID = UUID(), time: Double, positions: [Vec2], easing: Easing = .easeInOut, hold: Bool = false) {
        self.id = id; self.time = time; self.positions = positions
        self.easing = easing; self.hold = hold
    }
}

public enum VectorPointError: LocalizedError {
    case layer, topology, point, time, limit
    public var errorDescription: String? {
        switch self {
        case .layer: return "请先选中有路径的矢量层。"
        case .topology: return "路径拓扑不一致。请先烘焙当前形状，再增删节点或更换路径。"
        case .point: return "找不到该锚点或控制柄，或坐标超出可编辑范围。"
        case .time: return "节点关键帧时间无效或重复。"
        case .limit: return "单层最多 4096 个节点与控制柄、累计 100 万个关键坐标。"
        }
    }
}

public struct VectorPointAnimation: Codable, Hashable {
    /// One command stream per shape. M/L/Q/C/Z and subpath boundaries must match.
    public let topology: [String]
    /// Optional indexing hint for an R18 bake, never a playback dependency.
    /// Explicit geometry and ordinary point keys remain the source of truth.
    struct ClothLayout: Codable, Hashable {
        let columns: Int
        let rows: Int
        let seam: Int
        let pins: [Int]
        var valid: Bool {
            guard (2...10).contains(columns), (2...10).contains(rows),
                  (1..<columns).contains(seam),
                  (1...32).contains(pins.count), Set(pins).count == pins.count else { return false }
            let count = (columns + 1) * (rows + 1)
            return pins.count < count && pins.allSatisfy { (0..<count).contains($0) }
        }
    }
    var clothLayout: ClothLayout?
    public var keys: [VectorPointKey]
    public init(art: VectorArt) {
        topology = art.pointTopology
        keys = []
    }

    static func valid(_ p: Vec2) -> Bool {
        p.x.isFinite && p.y.isFinite && abs(p.x) <= 1_000_000 && abs(p.y) <= 1_000_000
    }

    public func validate(for art: VectorArt) throws {
        guard topology == art.pointTopology, clothLayout?.valid != false else { throw VectorPointError.topology }
        let base = PointEditing.points(in: art)
        guard !base.isEmpty, !keys.isEmpty else { throw VectorPointError.layer }
        guard base.count <= 4096, keys.count <= 1_000_000 / base.count else { throw VectorPointError.limit }
        guard base.allSatisfy({ Self.valid($0.position) }) else { throw VectorPointError.point }
        // Verify corresponding flattened point slots once, then check all
        // saved poses. Equal endpoints plus a shared interpolation clock imply
        // an unbroken junction throughout the in-betweens, including holds.
        var ties = [(Int,Int)]()
        if art.hasPointLabels {
            try art.validatePointLabels()
            var first = [Int:Int]()
            for (n,pt) in base.enumerated() where pt.ref.role == .anchor {
                guard let id = art.shapes[pt.ref.shape].pointJunctions?[pt.ref.command] else { continue }
                if let other = first[id] { ties.append((other,n)) } else { first[id] = n }
            }
        }
        var previous = -Double.infinity
        var seen = Set<UUID>()
        for key in keys {
            guard key.time.isFinite, key.time >= 0, key.time < 1_000_000, key.time - previous > 1e-7,
                  key.easing.valid(window: key.curveWindow),
                  seen.insert(key.id).inserted else { throw VectorPointError.time }
            guard key.positions.count == base.count else { throw VectorPointError.topology }
            guard key.positions.allSatisfy(Self.valid) else { throw VectorPointError.point }
            for (a,b) in ties where key.positions[a] != key.positions[b] { throw VectorPointError.topology }
            previous = key.time
        }
    }

    public func key(at t: Double) -> VectorPointKey? {
        keys.first { abs($0.time - t) <= 1e-7 }
    }

    /// Binary lookup, easing on the outgoing key, hold until the exact next exposure.
    public func positions(at t: Double) -> [Vec2]? {
        guard t.isFinite, let first = keys.first, let last = keys.last else { return nil }
        if t <= first.time { return first.positions }
        if t.nextUp >= last.time { return last.positions }
        var lo = 0, hi = keys.count - 1
        while hi - lo > 1 {
            let m = lo + (hi - lo) / 2
            if keys[m].time <= t.nextUp { lo = m } else { hi = m }
        }
        let a = keys[lo], b = keys[hi]
        guard !a.hold, b.time > a.time, b.positions.count == a.positions.count else { return a.positions }
        let u = a.easing.phase((t - a.time) / (b.time - a.time), within: a.curveWindow)
        return zip(a.positions, b.positions).map { $0.lerp($1, u) }
    }

    fileprivate mutating func put(_ art: VectorArt, at time: Double, easing: Easing) {
        let coords = PointEditing.points(in: art).map(\.position)
        if let i = keys.firstIndex(where: { abs($0.time - time) <= 1e-7 }) {
            keys[i].positions = coords
            keys[i].easing = easing
            keys[i].curveWindow = nil
        } else {
            let i = keys.firstIndex(where: { $0.time > time }) ?? keys.count
            keys.insert(VectorPointKey(time: time, positions: coords, easing: easing), at: i)
        }
    }
}

extension VectorArt {
    var pointTopology: [String] {
        shapes.map { shape in
            String(shape.commands.map { command -> Character in
                switch command {
                case .move: return "M"
                case .line: return "L"
                case .quad: return "Q"
                case .cubic: return "C"
                case .close: return "Z"
                }
            })
        }
    }

    /// PointEditing ordering: anchor, incoming control, outgoing control.
    /// Rebuild in one pass, never repeatedly moving neighbouring handles.
    func replacingPositions(_ q: [Vec2]) -> VectorArt? {
        var result = shapes, i = 0
        for s in result.indices {
            for c in result[s].commands.indices {
                let cmd = result[s].commands[c]
                if case .close = cmd { continue }
                guard i < q.count else { return nil }
                switch cmd {
                case .move: result[s].commands[c] = .move(q[i]); i += 1
                case .line: result[s].commands[c] = .line(q[i]); i += 1
                case .quad:
                    guard i + 1 < q.count else { return nil }
                    result[s].commands[c] = .quad(control: q[i+1], to: q[i]); i += 2
                case .cubic:
                    guard i + 2 < q.count else { return nil }
                    result[s].commands[c] = .cubic(c1: q[i+2], c2: q[i+1], to: q[i]); i += 3
                case .close: break
                }
            }
        }
        guard i == q.count else { return nil }
        return VectorArt(shapes: result)
    }
}

extension Layer {
    public var hasPointKeys: Bool { kind == .vector && pointAnimation?.keys.isEmpty == false }

    public func vectorArt(at time: Double, samplingPaint: Bool = true) -> VectorArt? {
        guard let source = art else { return nil }
        var base = samplingPaint && hasPaintKeys ? source.samplingPaint(at: time) : source
        if samplingPaint && source.hasRadiusKeys { base = base.samplingRadii(at: time) }
        guard hasPointKeys, let track = pointAnimation, base.pointTopology == track.topology,
              let coords = track.positions(at: time) else { return base }
        return base.replacingPositions(coords) ?? base
    }

    public mutating func keyVectorArt(_ shape: VectorArt, at time: Double, easing: Easing = .easeInOut) throws {
        guard kind == .vector, let base = art, !base.isEmpty else { throw VectorPointError.layer }
        guard time.isFinite, time >= 0, time < 1_000_000 else { throw VectorPointError.time }
        var track = pointAnimation ?? VectorPointAnimation(art: base)
        guard shape.pointTopology == track.topology else { throw VectorPointError.topology }
        if track.keys.isEmpty && time > 1e-7 { track.put(base, at: 0, easing: easing) }
        track.put(shape, at: time, easing: easing)
        try track.validate(for: base)
        pointAnimation = track
    }

    /// Apply a same-topology drawing correction to the bind artwork and to
    /// every stored pose, retaining timing, seam, point bindings and paint.
    mutating func correctAllPointPoses(_ ref:PointRef,to target:Vec2,at time:Double) throws {
        guard let base = art,let original = pointAnimation,!original.keys.isEmpty,
              let current = vectorArt(at:time,samplingPaint:false) else { throw VectorPointError.layer }
        try original.validate(for:base)
        var sample = self
        try sample.keyPoint(ref,to:target,at:time)
        guard let edited = sample.vectorArt(at:time,samplingPaint:false),
              edited.pointTopology == current.pointTopology else { throw VectorPointError.topology }
        let old = PointEditing.points(in:current).map(\.position)
        let new = PointEditing.points(in:edited).map(\.position)
        let delta = zip(old,new).map { $0.1-$0.0 }
        func shifted(_ positions:[Vec2]) throws -> [Vec2] {
            guard positions.count == delta.count else { throw VectorPointError.topology }
            let result = zip(positions,delta).map { $0.0+$0.1 }
            guard result.allSatisfy(VectorPointAnimation.valid) else { throw VectorPointError.point }
            return result
        }
        guard let drawing = base.replacingPositions(try shifted(PointEditing.points(in:base).map(\.position))) else {
            throw VectorPointError.topology
        }
        var track = original
        for i in track.keys.indices {
            try Task.checkCancellation()
            track.keys[i].positions = try shifted(track.keys[i].positions)
        }
        try track.validate(for:drawing)
        if drawing.hasLiquidShapes {
            // Reject an invalid operand at any stored extreme, not after a
            // user has left the tool or exported the clip.
            for key in track.keys {
                try Task.checkCancellation()
                guard let pose = drawing.replacingPositions(key.positions) else { throw VectorPointError.topology }
                _ = try pose.resolvingLiquidShapes(at:key.time)
            }
        }
        art = drawing
        pointAnimation = track
        // Keep the original mesh, cage, weights and pivot registration.
    }

    public mutating func capturePointKey(at time: Double, easing: Easing = .easeInOut) throws {
        guard let sample = vectorArt(at: time) else { throw VectorPointError.layer }
        try keyVectorArt(sample, at: time, easing: easing)
    }

    public mutating func keyPoint(_ ref: PointRef, to target: Vec2, at time: Double,
                                  easing: Easing = .easeInOut, moveHandles: Bool = true) throws {
        guard kind == .vector, var value = vectorArt(at: time) else { throw VectorPointError.layer }
        guard VectorPointAnimation.valid(target), PointEditing.points(in: value).contains(where: { $0.ref == ref })
        else { throw VectorPointError.point }
        // Closed Catmull-Rom/ellipse paths often repeat the first node just before Z.
        // Keep that shared seam and its two tangent handles welded.
        let commands = value.shapes[ref.shape].commands
        let start = PointEditing.subpathStart(commands, ref.command)
        if ref.role == .anchor,
           let stop = commands[(start+1)...].firstIndex(where: {
               switch $0 { case .move, .close: return true; default: return false }
           }), case .close = commands[stop], stop > start + 1,
           ref.command == start || ref.command == stop - 1,
           let a = commands[start].endPoint, let b = commands[stop-1].endPoint, a.distance(to: b) < 1e-7 {
            let pair = PointRef(shape: ref.shape, command: ref.command == start ? stop-1 : start, role: .anchor)
            PointEditing.move(pair, in: &value, to: target, moveHandles: moveHandles)
        }
        PointEditing.move(ref, in: &value, to: target, moveHandles: moveHandles && ref.role == .anchor)
        try keyVectorArt(value, at: time, easing: easing)
    }

    public mutating func removePointKey(_ id: UUID) {
        guard var track = pointAnimation else { return }
        track.keys.removeAll { $0.id == id }
        pointAnimation = track.keys.isEmpty ? nil : track
    }

    public mutating func bakePointShape(at time: Double) {
        guard hasPointKeys, let sample = vectorArt(at: time, samplingPaint: false) else { return }
        art = sample; bounds = sample.bounds; pointAnimation = nil
    }
}

/// Exact dyadic subdivision of a newly rigged drawing, in bind space.
/// A long cubic can span a shoulder, an elbow and a wrist. Transforming
/// just four handles lets its edge leave adjacent short painted details
/// when the bones turn. Cache the de Casteljau construction, not a frame:
/// point keys and Smart Shape offsets follow the same splits every time.
/// The source drawing, its editable point IDs and the rig are untouched.
struct LimbCurveSamples {
    static let tag="director:curve-binding:1"
    private struct Midpoint {
        let a,b:Int
    }
    private let steps:[Midpoint]
    private let indices:[Int]
    let art:VectorArt
    let rest:[Vec2]
    let original:Int
    #if ANIMUSE_FILM_HOST
    private(set) var spans=[Double]()
    #endif

    static func eligible(_ layer:Layer,_ art:VectorArt) -> Bool {
        guard layer.tags.contains(tag),layer.bindingMode == .smooth,
              (2...3).contains(layer.skinBaseIDs.count),
              (layer.flexibleBoneCount ?? layer.skinBaseIDs.count)>=2,
              layer.weightOverrides != nil,layer.pinOverlayCount==nil,
              layer.jointPatch==nil,!layer.hasCurvers,!layer.hasSmartPaint,
              !layer.hasPaintKeys,!layer.tags.contains(LiveCloth.enabled),
              !art.hasArtTracks,!art.hasRadiusKeys,!art.hasLiquidShapes,
              (1...128).contains(art.shapes.count) else { return false }
        return art.shapes.allSatisfy { shape in
            shape.ink==nil && shape.pointRig==nil && !shape.hasPointLabels &&
            shape.motionShade==nil && shape.strokeHex==nil &&
            (2...512).contains(shape.commands.count)
        }
    }

    init?(_ source:VectorArt,points input:[Vec2]) {
        guard (2...4096).contains(input.count),
              input.allSatisfy({ VectorPointAnimation.valid($0) }) else { return nil }
        var points=input,ops=[Midpoint](),order=[Int](),shapes=source.shapes
        var cursor=0,total=0
        #if ANIMUSE_FILM_HOST
        var lengths=[Double]()
        #endif
        func mid(_ a:Int,_ b:Int) -> Int {
            let i=points.count
            points.append((points[a]+points[b])*0.5)
            ops.append(.init(a:a,b:b))
            return i
        }
        // The native weighting grid has a nominal pitch of 20. Split
        // the hull until its length is below that pitch. Include the
        // implicit straight edge back to the first point of each path.
        for i in shapes.indices {
            var run=[PathCommand]()
            var first:Int?,previous:Int?
            func line(_ a:Int,_ b:Int,_ depth:Int,_ close:Bool) {
                if depth<5,points[a].distance(to:points[b])>14 {
                    let c=mid(a,b)
                    line(a,c,depth+1,false)
                    line(c,b,depth+1,close)
                } else {
                    #if ANIMUSE_FILM_HOST
                    lengths.append(1/Double(1<<depth))
                    #endif
                    if close { run.append(.close);return }
                    run.append(.line(points[b]))
                    order.append(b)
                }
            }
            func quad(_ a:Int,_ b:Int,_ c:Int,_ depth:Int) {
                if depth<5,points[a].distance(to:points[b])+points[b].distance(to:points[c])>14 {
                    let p=mid(a,b),q=mid(b,c),m=mid(p,q)
                    quad(a,p,m,depth+1)
                    quad(m,q,c,depth+1)
                } else {
                    #if ANIMUSE_FILM_HOST
                    lengths.append(1/Double(1<<depth))
                    #endif
                    run.append(.quad(control:points[b],to:points[c]))
                    order.append(c)
                    order.append(b)
                }
            }
            func cubic(_ a:Int,_ b:Int,_ c:Int,_ d:Int,_ depth:Int) {
                let left=points[a].distance(to:points[b]),right=points[c].distance(to:points[d])
                if depth<5,left+points[b].distance(to:points[c])+right>14 {
                    let p=mid(a,b),q=mid(b,c),r=mid(c,d)
                    let u=mid(p,q),v=mid(q,r),m=mid(u,v)
                    cubic(a,p,u,m,depth+1)
                    cubic(m,v,r,d,depth+1)
                } else {
                    #if ANIMUSE_FILM_HOST
                    lengths.append(1/Double(1<<depth))
                    #endif
                    run.append(.cubic(c1:points[b],c2:points[c],to:points[d]))
                    order.append(d)
                    order.append(c)
                    order.append(b)
                }
            }
            for command in shapes[i].commands {
                switch command {
                case .move:
                    guard input.indices.contains(cursor) else { return nil }
                    first=cursor
                    previous=cursor
                    run.append(.move(points[cursor]))
                    order.append(cursor)
                    cursor+=1
                case .line:
                    guard let a=previous,input.indices.contains(cursor) else { return nil }
                    line(a,cursor,0,false)
                    previous=cursor
                    cursor+=1
                case .quad:
                    guard let a=previous,input.indices.contains(cursor+1) else { return nil }
                    quad(a,cursor+1,cursor,0)
                    previous=cursor
                    cursor+=2
                case .cubic:
                    guard let a=previous,input.indices.contains(cursor+2) else { return nil }
                    cubic(a,cursor+2,cursor+1,cursor,0)
                    previous=cursor
                    cursor+=3
                case .close:
                    guard let a=previous,let b=first else { return nil }
                    line(a,b,0,true)
                    previous=b
                }
                guard ops.count<=16_384,order.count<=8192,total+run.count<=8192 else { return nil }
            }
            shapes[i].commands=run
            total+=run.count
        }
        guard cursor==input.count,!ops.isEmpty else { return nil }
        steps=ops
        indices=order
        rest=order.map { points[$0] }
        art=VectorArt(shapes:shapes)
        original=input.count
        #if ANIMUSE_FILM_HOST
        spans=lengths
        #endif
    }

    func evaluate(_ input:[Vec2]) -> [Vec2]? {
        guard input.count==original else { return nil }
        var points=input
        points.reserveCapacity(input.count+steps.count)
        for step in steps { points.append((points[step.a]+points[step.b])*0.5) }
        return indices.map { points[$0] }
    }
}

/// Project the same editable points for Metal, SVG and direct manipulation.
/// Bone weights are sampled on the *rest* mesh. A moved handle therefore keeps
/// its binding even if it crosses another limb. Painted weights use the same
/// two triangles per cell as MeshBuilder; each affine can be inverted for drag.
struct VectorPointPose {
    let local: VectorArt
    let posed: VectorArt
    let world: AffineTransform
    private let bindings: [PointRef: AffineTransform]
    private let corrective: [PointRef: Vec2]
    // Whole drawings bound to a single transform need no grid or
    // per-control dictionary. Keep the transform for point-tool drags.
    private var uniform:AffineTransform?
    private var slots:[AffineTransform]?
    fileprivate let field: CurverField

    // Stored only for fresh flexible limbs. The control-point tools
    // and inverse drag operations keep their original addresses. Delay
    // rebuilding the paint copy until an actual drawing is requested.
    private typealias Grid=(bounds:Rect,columns:Int,rows:Int,cell:Double)
    private struct PaintSkin {
        let mesh:SkinMesh
        let grid:Grid
        let transforms:[AffineTransform]
        let source,corrected:VectorArt
    }
    private var paintSkin:PaintSkin?
    private static func skin(at point:Vec2,grid:Grid,mesh:SkinMesh,transforms:[AffineTransform]) -> AffineTransform {
        let triangle = MeshBuilder.triangle(at:point,bounds:grid.bounds,columns:grid.columns,rows:grid.rows)
        var values = Array(repeating: 0.0, count: 6)
        for (index, factor) in triangle where factor > 0 {
            let vertex = mesh.vertices[index]
            var total = 0.0
            for (i, w) in zip(vertex.boneIndex, vertex.boneWeight) where w > 0 && transforms.indices.contains(i) {
                let m = transforms[i].array
                for k in 0..<6 { values[k] += m[k] * w * factor }
                total += w
            }
            if total < 0.001 { values[0] += factor; values[3] += factor }
        }
        return AffineTransform(array: values)
    }

    var paintSurface:VectorArt {
        guard let skin=paintSkin else { return posed }
        let base=PointEditing.points(in:skin.source).map(\.position)
        guard let plan=LimbCurveSamples(skin.source,points:base),
              let local=plan.evaluate(PointEditing.points(in:skin.corrected).map(\.position)) else { return posed }
        var output=local
        for i in output.indices {
            let m=Self.skin(at:plan.rest[i],grid:skin.grid,mesh:skin.mesh,transforms:skin.transforms)
            output[i]=m.apply(local[i])
        }
        return plan.art.replacingPositions(output) ?? posed
    }

    var paintCanvas:VectorArt {
        guard paintSkin != nil else { return canvas }
        return paintSurface.transformed(by:world)
    }


    init?(layer: Layer, pose: Pose) {
        self.init(layer:layer,pose:pose,direct:true)
    }

    #if ANIMUSE_FILM_HOST
    /// Independently evaluate the original polynomial on each subspan.
    /// The rest curve must be identical. For posed samples, compare both
    /// approximations with the continuous weighted field at that point.
    struct EdgeAudit {
        var count=0
        var source=0.0,curved=0.0,rest=0.0
        var originalPeak=0.0,curvedPeak=0.0
    }
    func inspectCurve() throws -> EdgeAudit? {
        guard let skin=paintSkin,
              let plan=LimbCurveSamples(skin.source,points:PointEditing.points(in:skin.source).map(\.position)) else { return nil }
        let drawing=paintSurface
        var audit=EdgeAudit()
        struct Edge {
            let a,b:Vec2
            let p,q:Vec2?
            func at(_ t:Double) -> Vec2 {
                let u=1-t
                if let p,let q {
                    let first=a*(u*u*u)+p*(3*t*u*u)
                    let last=q*(3*u*t*t)+b*(t*t*t)
                    return first+last
                }
                if let p { return a*(u*u)+p*(2*t*u)+b*(t*t) }
                return a*u+b*t
            }
        }
        func edges(_ shape:VectorShape) -> [Edge] {
            var start=Vec2.zero,v=Vec2.zero,parts=[Edge]()
            for cmd in shape.commands {
                switch cmd {
                case .move(let x): start=x;v=x
                case .line(let x): parts.append(Edge(a:v,b:x,p:nil,q:nil));v=x
                case .quad(let p,let x): parts.append(Edge(a:v,b:x,p:p,q:nil));v=x
                case .cubic(let p,let q,let x): parts.append(Edge(a:v,b:x,p:p,q:q));v=x
                case .close: parts.append(Edge(a:v,b:start,p:nil,q:nil));v=start
                }
            }
            return parts
        }
        var index=0
        for i in drawing.shapes.indices {
            let a=edges(skin.source.shapes[i]),b=edges(skin.corrected.shapes[i]),c=edges(posed.shapes[i])
            let split=edges(plan.art.shapes[i]),surface=edges(drawing.shapes[i])
            guard a.count==b.count,a.count==c.count,split.count==surface.count else { throw InkError.path }
            var cursor=0
            for j in a.indices {
                var from=0.0
                while from<1 {
                    guard plan.spans.indices.contains(index),surface.indices.contains(cursor) else { throw InkError.path }
                    let length=plan.spans[index]
                    guard length>0,from+length<=1 else { throw InkError.path }
                    for t in [0.25,0.5,0.75,1.0] {
                        let position=from+t*length
                        let rest=a[j].at(position),sample=b[j].at(position)
                        let expected=Self.skin(at:rest,grid:skin.grid,mesh:skin.mesh,transforms:skin.transforms).apply(sample)
                        let old=c[j].at(position).distance(to:expected)
                        let new=surface[cursor].at(t).distance(to:expected)
                        let delta=split[cursor].at(t).distance(to:rest)
                        guard delta<0.000001,old.isFinite,new.isFinite else { throw InkError.path }
                        audit.count+=1
                        audit.rest=max(audit.rest,delta)
                        audit.source+=old*old
                        audit.curved+=new*new
                        audit.originalPeak=max(audit.originalPeak,old)
                        audit.curvedPeak=max(audit.curvedPeak,new)
                    }
                    from+=length
                    index+=1
                    cursor+=1
                }
            }
            guard cursor==split.count else { throw InkError.path }
        }
        guard index==plan.spans.count,audit.count>0 else { throw InkError.path }
        return audit
    }

    // Compare the two solvers on the live film, including inverse edits.
    static func reference(_ layer:Layer,in pose:Pose) -> VectorPointPose? {
        VectorPointPose(layer:layer,pose:pose,direct:false)
    }
    var directBinding:Bool { uniform != nil || slots != nil }

    /// Run both stroke engines on the posed drawing. Compare every move,
    /// line and cap handle, including segments that collapse at this time.
    func checkSolid(_ layer:Layer,in pose:Pose) throws -> (paths:Int,commands:Int,reference:Double,solid:Double) {
        guard let original=layer.art,original.shapes.count==posed.shapes.count,
              !posed.hasLiquidShapes,!posed.hasArtTracks else { return (0,0,0,0) }
        try posed.validateInk()
        let cost=posed.shapes.reduce(0) { $0+($1.ink==nil ? 0 : $1.commands.count) }
        let cap=min(160,8192/max(1,cost))
        var paths=0,commands=0
        var general:UInt64=0,fast:UInt64=0
        for (i,shape) in posed.shapes.enumerated() {
            guard let p=shape.ink else { continue }
            let rest=original.shapes[i]
            let start=DispatchTime.now().uptimeNanoseconds
            guard let stroke=InkRibbon.Solid(p,on:shape,rest:rest,cap:cap),
                  let fixed=stroke.outline(shape) else { continue }
            let middle=DispatchTime.now().uptimeNanoseconds
            var reference=[VectorShape]()
            try InkRibbon(profile:p,time:pose.time,projectRate:pose.project.frameRate)
                .append(shape,rest:rest,cap:cap,to:&reference)
            general+=DispatchTime.now().uptimeNanoseconds-middle
            fast+=middle-start
            guard reference.count==1,let a=reference.first,a.commands==fixed,
                  a.fillHex==(shape.strokeHex ?? "#202531"),a.opacity==shape.opacity else {
                print("Online solid pen mismatch · \(shape.commands.count) source · \(fixed.count) output")
                throw InkError.path
            }
            paths+=1;commands+=fixed.count
        }
        return (paths,commands,Double(general)/1_000_000,Double(fast)/1_000_000)
    }
    #endif

    private init?(layer: Layer, pose: Pose, direct:Bool) {
        let tween = pose.switchDrawings[layer.id]
        guard layer.kind == .vector, let base = layer.art,
              let keyed = tween ?? layer.vectorArt(at: pose.time) else { return nil }
        let authored = tween == nil ? LiveCloth.evaluate(layer:layer,authored:keyed,pose:pose) : keyed
        let offsets = layer.smartOffsets(in: authored, rotations: pose.dialRotations)
        let nib = SmartPaint(layer,pose.dialRotations).widths(authored)
        corrective = offsets
        // The rest mesh remains unchanged; skin the corrected sample exactly once.
        let sample: VectorArt
        if offsets.isEmpty { sample = nib }
        else {
            let points = PointEditing.points(in: authored).map { $0.position + (offsets[$0.ref] ?? .zero) }
            guard let result = nib.replacingPositions(points) else { return nil }
            sample = result
        }
        guard let curveField = try? CurverField(layer: layer, pose: pose) else { return nil }
        field = curveField
        local = authored
        world = pose.layerTransform[layer.id] ?? .identity
        let bones = Array(layer.skinBaseIDs.prefix(60))
        let pins = LayerPinField(layer,pose)
        guard !bones.isEmpty || !pins.entries.isEmpty else { bindings = [:]; posed = sample; return }
        let transforms = bones.enumerated().map { index, id in
            let skin = pose.skinMatrix(forBone:id)
            return layer.bindInverse(slot:index).map { skin * $0 } ?? skin
        }
        let flexible = Array(bones.prefix(max(0, layer.flexibleBoneCount ?? bones.count)))
        if direct,tween==nil,pins.entries.isEmpty {
            if flexible.count==1,!base.shapes.contains(where:{ $0.pointRig != nil }) {
                bindings=[:]
                uniform=transforms[0]
                posed=sample.transformed(by:transforms[0])
                return
            }
            if let art=Self.boundByCommand(sample,transforms:transforms) {
                bindings=[:]
                slots=transforms
                posed=art
                return
            }
        }
        let grid = layer.meshSpec()
        // Build a flexible mesh only when an actual anchor needs
        // barycentric weights. A pin-only layer can use the identity.
        var cache:SkinMesh?
        func meshForSkinning() -> SkinMesh {
            if let cache { return cache }
            let lengths = Dictionary(bones.map { ($0, pose.project.bone($0)?.length ?? 0) }, uniquingKeysWith: { a, _ in a })
            let mesh = MeshBuilder.build(bounds: grid.bounds, columns: grid.columns, rows: grid.rows,
                                         bones: flexible, mode: layer.bindingMode, rest: pose.boneRest,
                                         lengths: lengths, overrides: layer.weightOverrides)
            cache=mesh
            return mesh
        }
        func affine(at point: Vec2) -> AffineTransform {
            if flexible.isEmpty { return .identity }
            if flexible.count == 1 { return transforms[0] }
            let u = (point.x - grid.bounds.minX) / max(0.000001, grid.bounds.width)
            let v = (point.y - grid.bounds.minY) / max(0.000001, grid.bounds.height)
            guard u.isFinite, v.isFinite else { return .identity }
            return Self.skin(at:point,grid:grid,mesh:meshForSkinning(),transforms:transforms)
        }
        #if ANIMUSE_FILM_HOST
        if !direct { _=meshForSkinning() }
        #endif
        var table: [PointRef: AffineTransform] = [:]
        for p in PointEditing.points(in: base) {
            let ref = p.ref, shape = base.shapes[ref.shape]
            let command = ref.command - (ref.role == .controlOut ? 1 : 0)
            if let slots = shape.pointRig, slots.count == shape.commands.count, slots.indices.contains(command),
               slots[command] != -2 {
                let index = slots[command]
                table[ref] = transforms.indices.contains(index) ? transforms[index] : .identity
            } else {
                let transform = affine(at:p.position)
                table[ref] = pins.entries.isEmpty ? transform :
                    AffineTransform.translation(pins.displacement(at:p.position)) * transform
            }
        }
        bindings = table
        if tween==nil,pins.entries.isEmpty,flexible.count>=2,
           LimbCurveSamples.eligible(layer,base),base.pointTopology==sample.pointTopology {
            paintSkin=PaintSkin(mesh:meshForSkinning(),grid:grid,transforms:transforms,
                                source:base,corrected:sample)
        }
        let positions = PointEditing.points(in: sample).map { (table[$0.ref] ?? .identity).apply($0.position) }
        posed = sample.replacingPositions(positions) ?? sample
    }

    var canvas: VectorArt {
        guard !field.isIdentity else { return posed.transformed(by: world) }
        let anchors = PointEditing.points(in: posed).map { field.apply($0.position) }
        return (posed.replacingPositions(anchors) ?? posed).transformed(by: world)
    }

    private static func matrix(_ slot:Int,_ transforms:[AffineTransform]) -> AffineTransform {
        transforms.indices.contains(slot) ? transforms[slot] : .identity
    }

    /// Explicit command slots already describe the complete skin of a
    /// drawn limb. As with PointEditing, the first cubic handle travels
    /// with the preceding anchor. A -2 slot requests the flexible solver.
    private static func boundByCommand(_ art:VectorArt,transforms:[AffineTransform]) -> VectorArt? {
        guard art.shapes.allSatisfy({ shape in
            guard let rig=shape.pointRig,rig.count==shape.commands.count,
                  case .move? = shape.commands.first else { return false }
            return !rig.contains(-2)
        }) else { return nil }
        var shapes=art.shapes
        for i in shapes.indices {
            guard let rig=shapes[i].pointRig else { return nil }
            var commands=shapes[i].commands
            for j in commands.indices {
                let m=matrix(rig[j],transforms)
                switch commands[j] {
                case .move(let p): commands[j] = .move(m.apply(p))
                case .line(let p): commands[j] = .line(m.apply(p))
                case .quad(let c,let p): commands[j] = .quad(control:m.apply(c),to:m.apply(p))
                case .cubic(let c1,let c2,let p):
                    let from=matrix(rig[j-1],transforms)
                    commands[j] = .cubic(c1:from.apply(c1),c2:m.apply(c2),to:m.apply(p))
                case .close: break
                }
            }
            shapes[i].commands=commands
        }
        return VectorArt(shapes:shapes)
    }

    private func pointBinding(_ ref:PointRef) -> AffineTransform {
        if let uniform { return uniform }
        if let slots,local.shapes.indices.contains(ref.shape),let rig=local.shapes[ref.shape].pointRig {
            let anchor=ref.command-(ref.role == .controlOut ? 1 : 0)
            if rig.indices.contains(anchor) { return Self.matrix(rig[anchor],slots) }
        }
        return bindings[ref] ?? .identity
    }

    func localTarget(_ point: Vec2, for ref: PointRef) -> Vec2? {
        let binding = pointBinding(ref)
        let m = world * binding
        guard abs(m.a * m.d - m.b * m.c) > 1e-9 else { return nil }
        if field.isIdentity { return m.inverted.apply(point) - (corrective[ref] ?? .zero) }
        guard let seed = PointEditing.points(in: posed).first(where: { $0.ref == ref }),
              let local = field.inverse(world.inverted.apply(point), near: seed.position) else { return nil }
        return binding.inverted.apply(local) - (corrective[ref] ?? .zero)
    }
}

// MARK: - Editable liquid shape clusters

/// Operators are stored on source paths. A normal shape starts a cluster.
/// Boolean operations inherit its paint, clips carry their own fill.
public enum LiquidOperation: String, Codable, CaseIterable, Hashable {
    case normal, add, subtract, intersect, clip, blend
    /// The original clip remains fill-only for closed paths in older films.
    /// Retained ink is explicitly authored, never a change on reopening.
    case clipInk = "clip_ink"

    var isClip: Bool { self == .clip || self == .clipInk }
}

public enum LiquidShapeError: LocalizedError {
    case layer, index, closed, parameter, geometry, complexity, topology
    public var errorDescription: String? {
        switch self {
        case .layer: return "请选择矢量图层。"
        case .index: return "形状不存在，或前方没有可合成的底形。"
        case .closed: return "请使用闭合填充或无填色的普通矢量线条。"
        case .parameter: return "请检查坐标、颜色或圆角。圆角用于并、差、交，融合半径用于软融合，范围 0–128。"
        case .geometry: return "交点过近或路径过于复杂，请先简化形状。"
        case .complexity: return "每层最多 32 个液态操作，单次合成最多 2048 条展开边。"
        case .topology: return "已有节点帧或手绘权重，请先烘焙或另建图层，再添加形状。"
        }
    }
}

extension Layer {
    /// Bound liquid shapes must be composed *after* skinning their source
    /// handles, not by deforming a single pre-composited bitmap.
    var samplesVectorGeometry: Bool {
        jointPatch?.liveFill == true || hasPointKeys || hasPaintKeys || hasSmartShapes || hasSmartPaint || art?.hasArtTracks == true || hasPointRig || (kind == .vector && (hasPoseOffsets || (!boundBoneIDs.isEmpty && (tags.contains("local-rig:weighted") || tags.contains(LimbCurveSamples.tag))) || hasCurvers || art?.hasInk == true || (!boundBoneIDs.isEmpty && (art?.hasLiquidShapes == true || art?.hasBucketRegions == true))))
    }

    public mutating func setLiquidShape(at index: Int, operation: LiquidOperation, rounding: Double = 0,
                                        hollow: Bool = false) throws {
        guard kind == .vector, var draft = art else { throw LiquidShapeError.layer }
        guard draft.shapes.indices.contains(index) else { throw LiquidShapeError.index }
        guard rounding.isFinite, (0...128).contains(rounding),
              !hollow || operation == .normal,
              rounding == 0 || [.add, .subtract, .intersect, .blend].contains(operation) else {
            throw LiquidShapeError.parameter
        }
        if draft.shapes[index].liquidRadiusTrack != nil {
            // A mode or source-width change must never silently discard animation.
            guard draft.shapes[index].liquidMode == operation,
                  draft.shapes[index].liquidRounding ?? 0 == rounding else { throw ArtKeyError.keyed }
        }
        draft.shapes[index].liquidOperation = operation == .normal ? nil : operation
        draft.shapes[index].liquidRounding = rounding > 0 ? rounding : nil
        draft.shapes[index].liquidHollow = hollow ? true : nil
        if draft.hasInk { try draft.validateInk() }
        _ = try draft.resolvingLiquidShapes()
        art = draft
    }

    /// Translate or scale the whole operand, including cubic control handles.
    /// Explicit time keeps the base mesh untouched, so rig bindings stay stable.
    public mutating func moveLiquidShape(at index: Int, by delta: Vec2, scale: Double = 1,
                                         time: Double? = nil) throws {
        guard kind == .vector, var sample = time.flatMap({ vectorArt(at: $0) }) ?? art else { throw LiquidShapeError.layer }
        guard sample.shapes.indices.contains(index) else { throw LiquidShapeError.index }
        guard VectorPointAnimation.valid(delta), scale.isFinite, (0.01...100).contains(scale) else { throw LiquidShapeError.parameter }
        let source = sample.shapes[index]
        let center = VectorArt.computeBounds([source]).center
        let matrix = AffineTransform.translation(center + delta) * AffineTransform.scale(scale, scale)
            * AffineTransform.translation(-center)
        sample.shapes[index].commands = VectorArt.transformed(source.commands, by: matrix)
        sample.bounds = VectorArt.computeBounds(sample.shapes)
        guard PointEditing.points(in: VectorArt(shapes: [sample.shapes[index]])).allSatisfy({ VectorPointAnimation.valid($0.position) })
        else { throw LiquidShapeError.parameter }
        _ = try sample.resolvingLiquidShapes()
        if let time {
            try keyVectorArt(sample, at: time, easing: pointAnimation?.key(at: time)?.easing ?? .easeInOut)
        } else {
            guard !hasPointKeys, weightOverrides?.isEmpty != false else { throw LiquidShapeError.topology }
            art = sample
            bounds = sample.bounds
        }
    }

    /// The bounded assistant operation never touches a file or another layer.
    /// Shape indices stay stable for existing point keys; changes in topology
    /// are permitted only when no keyed geometry or painted grid is present.
    public mutating func appendLiquidShape(points: [Vec2], fillHex: String, operation: LiquidOperation,
                                            rounding: Double = 0) throws {
        guard (3...128).contains(points.count), points.allSatisfy(VectorPointAnimation.valid),
              Set(points).count >= 3, [7, 9].contains(fillHex.utf8.count), fillHex.hasPrefix("#"),
              fillHex.utf8.dropFirst().allSatisfy({ (48...57).contains($0) || (65...70).contains($0) || (97...102).contains($0) })
        else { throw LiquidShapeError.parameter }
        try appendLiquidSource(VectorShape(fillHex: fillHex, commands: PathBuilder.polygonPath(points, closed: true)),
                               operation: operation, rounding: rounding)
    }

    /// Strict native compound path grammar. Every command is explicit,
    /// absolute and consumes exactly its own coordinate pairs. Unlike an
    /// SVG document, this grammar has no resources, styles or partial parse.
    static func liquidPathCommands(_ text:String, allowOpen:Bool = false) -> [PathCommand]? {
        guard text.utf8.count <= 4096 else { return nil }
        let tokens = text.split(whereSeparator: { $0.isWhitespace })
        guard (2...256).contains(tokens.count) else { return nil }
        var result = [PathCommand](), open = false, segments = 0, controls = 0
        for token in tokens {
            guard let op = token.first else { return nil }
            let values = token.dropFirst().split(separator:",",omittingEmptySubsequences:false)
            if op == "Z" {
                guard token.count == 1, open, controls >= 2 else { return nil }
                result.append(.close); open = false; continue
            }
            let arity:Int
            switch op {
            case "M","L": arity = 2
            case "Q": arity = 4
            case "C": arity = 6
            default: return nil
            }
            guard values.count == arity else { return nil }
            let nums = values.compactMap { Double($0) }
            guard nums.count == arity else { return nil }
            let points = stride(from:0,to:arity,by:2).map { Vec2(nums[$0],nums[$0+1]) }
            guard points.allSatisfy(VectorPointAnimation.valid) else { return nil }
            if op == "M" {
                guard !open || (allowOpen && segments > 0) else { return nil }
                result.append(.move(points[0])); open = true; segments = 0; controls = 0
            } else {
                guard open else { return nil }
                switch op {
                case "L": result.append(.line(points[0]))
                case "Q": result.append(.quad(control:points[0],to:points[1]))
                case "C": result.append(.cubic(c1:points[0],c2:points[1],to:points[2]))
                default: return nil
                }
                segments += 1; controls += points.count
            }
        }
        guard !open || (allowOpen && segments > 0) else { return nil }
        return result
    }

    /// Create an editable operand, including oppositely wound holes and
    /// multiple contours. Open paths are allowed only as retained-ink clips.
    mutating func appendLiquidPath(_ text:String, fill:String, stroke:String? = nil,
                                   width:Double = 0, operation:LiquidOperation, rounding:Double = 0) throws {
        func color(_ s:String) -> Bool {
            [7,9].contains(s.utf8.count) && s.hasPrefix("#") && s.utf8.dropFirst().allSatisfy {
                (48...57).contains($0) || (65...70).contains($0) || (97...102).contains($0)
            }
        }
        guard operation != .normal,color(fill),
              stroke.map(color) ?? true,
              stroke == nil ? width == 0 : (0.0001...512).contains(width),
              stroke == nil || operation == .clipInk else { throw LiquidShapeError.parameter }
        let open = operation == .clipInk && stroke != nil && HexColor.parse(fill).a == 0
        guard let commands = Self.liquidPathCommands(text,allowOpen:open) else { throw LiquidShapeError.closed }
        try appendLiquidSource(VectorShape(fillHex:fill,strokeHex:stroke,strokeWidth:width,commands:commands),
                               operation:operation,rounding:rounding)
    }

    mutating func appendLiquidSource(_ source: VectorShape, operation: LiquidOperation, rounding: Double = 0) throws {
        guard kind == .vector else { throw LiquidShapeError.layer }
        guard !hasSmartShapes, !hasPointKeys, weightOverrides?.isEmpty != false else { throw LiquidShapeError.topology }
        var draft = self
        var shapes = art?.shapes ?? []
        guard shapes.count < 2000 else { throw LiquidShapeError.complexity }
        shapes.append(source)
        let value = VectorArt(shapes: shapes)
        draft.art = value
        draft.bounds = value.bounds
        try draft.setLiquidShape(at: shapes.count - 1, operation: operation, rounding: rounding)
        self = draft
    }
}

extension VectorArt {
    public var hasLiquidShapes: Bool {
        shapes.contains { $0.liquidMode != .normal || $0.liquidHollow == true || $0.liquidRounding != nil }
    }

    /// Validate source metadata without doing any quadratic geometry on import.
    func validateLiquidShapes() throws {
        if hasBucketRegions && hasLiquidShapes { throw LiquidShapeError.topology }
        var count = 0
        for i in shapes.indices {
            let shape = shapes[i], mode = shape.liquidMode
            let radius = shape.liquidRounding ?? 0
            guard radius.isFinite, (0...128).contains(radius),
                  radius == 0 || [.add, .subtract, .intersect, .blend].contains(mode),
                  shape.liquidHollow != true || mode == .normal else { throw LiquidShapeError.parameter }
            if mode != .normal || shape.liquidHollow == true {
                guard i > 0 || mode == .normal else { throw LiquidShapeError.index }
                count += 1
                guard count <= 32 else { throw LiquidShapeError.complexity }
            } else if i + 1 == shapes.count || shapes[i + 1].liquidMode == .normal { continue }
            guard !shape.commands.isEmpty, shape.commands.count <= 2048 else { throw LiquidShapeError.complexity }
            if shape.plainLiquidStroke {
                guard (0.0001...512).contains(shape.strokeWidth) else { throw LiquidShapeError.parameter }
                try (shape.ink ?? InkProfile()).validate(on: shape)
                continue
            }
            var open = false, controls = 0
            for command in shape.commands {
                switch command {
                case .move(let p):
                    guard !open, VectorPointAnimation.valid(p) else { throw LiquidShapeError.closed }
                    open = true; controls = 0
                case .line(let p):
                    guard open, VectorPointAnimation.valid(p) else { throw LiquidShapeError.closed }; controls += 1
                case .quad(let c, let p):
                    guard open, VectorPointAnimation.valid(c), VectorPointAnimation.valid(p) else { throw LiquidShapeError.closed }
                    controls += 2
                case .cubic(let c1, let c2, let p):
                    guard open, VectorPointAnimation.valid(c1), VectorPointAnimation.valid(c2), VectorPointAnimation.valid(p)
                    else { throw LiquidShapeError.closed }
                    controls += 3
                case .close:
                    guard open, controls >= 2 else { throw LiquidShapeError.closed }
                    open = false
                }
            }
            if open { throw LiquidShapeError.closed }
        }
    }

    /// A display-only copy, never a destructive replacement for source art.
    /// Keep slots (even for an empty result) for animated SVG and keep original
    /// bounds for native raster registration. Only the silhouette is flattened.
    public func resolvingLiquidShapes(at time: Double = 0) throws -> VectorArt {
        var outlines = [Int:[VectorShape]]()
        let result = try liquidComposite(at: time, outlines: &outlines)
        guard !outlines.isEmpty else { return result }
        var painted: [VectorShape] = []
        for (i, shape) in result.shapes.enumerated() {
            painted.append(shape)
            if let edges = outlines[i] { painted.append(contentsOf: edges) }
        }
        return VectorArt(shapes: painted, bounds: result.bounds)
    }

    /// Keep the editable source (including open centre lines) separate
    /// from the actual closed vector ribbons consumed by the CSG engine.
    fileprivate func liquidComposite(at time: Double, outlines: inout [Int:[VectorShape]],
                                     rest: VectorArt? = nil, projectRate: Double = 24,
                                     motion: ((Vec2) -> Vec2)? = nil, includeClipInk: Bool = true) throws -> VectorArt {
        if hasBucketRegions { return try resolvingBucketRegions() }
        guard hasLiquidShapes else { return self }
        guard time.isFinite else { throw InkError.parameter }
        try validateLiquidShapes()
        if hasInk { try validateInk() }
        var output = shapes
        var expandedStroke = false
        // Shared across all retained-pen clips in this layer and this frame.
        var clipInkBudget = 524_288
        var base = 0
        while base < shapes.count {
            var end = base + 1
            while end < shapes.count && shapes[end].liquidMode != .normal { end += 1 }
            if end > base + 1 {
                // Resolve the constructive stack first. Intersections then
                // constrain the final silhouette, and clips never cut it.
                let operators = (base + 1)..<end
                var strokeSources: [VectorShape] = []
                for slot in base..<end {
                    let source = shapes[slot]
                    if source.liquidMode == .clipInk {
                        // Ink uses the original path, not new cut boundaries.
                        // It never changes the shape of the material below it.
                    } else if source.plainLiquidStroke {
                        expandedStroke = true
                        var ribbons = [VectorShape]()
                        try InkRibbon(profile: source.ink ?? InkProfile(), time: time)
                            .append(source, rest: source, cap: 96, to: &ribbons)
                        guard ribbons.count == 1 else { throw InkError.liquid }
                        // Remove all internal strip edges before evaluating a
                        // soft blend, whose distance field measures the border.
                        output[slot].commands = try LiquidBoundary.compose(ribbons[0].commands, [], .add, 0)
                        output[slot].fillHex = ribbons[0].fillHex
                        output[slot].strokeHex = nil
                        output[slot].strokeWidth = 0
                    } else if source.ink != nil {
                        strokeSources.append(source)
                    }
                    output[slot].ink = nil
                }
                var contour = output[base].commands
                for pass in 0...2 {
                    for i in operators {
                        let op = shapes[i].liquidMode
                        let rank = op.isClip ? 2 : (op == .intersect ? 1 : 0)
                        guard rank == pass else { continue }
                        if op.isClip {
                            let source = shapes[i]
                            if op == .clipInk {
                                let hasPen = source.ink != nil || (source.strokeHex != nil && source.strokeWidth > 0)
                                if includeClipInk && hasPen {
                                    let unposed = rest?.shapes.indices.contains(i) == true ? rest?.shapes[i] : nil
                                    let original = unposed?.commands.count == source.commands.count ? unposed ?? source : source
                                    outlines[i] = try LiquidBoundary.clippedInk(source, rest:original, contour:contour,
                                                                                time:time, rate:projectRate, motion:motion,
                                                                                budget:&clipInkBudget)
                                }
                                // The empty slot maintains a stable source id
                                // without closing an open centre line into fill.
                                if source.plainLiquidStroke { output[i].commands = [] }
                                else { output[i].commands = try LiquidBoundary.compose(contour, source.commands, .intersect, 0) }
                            } else {
                                output[i].commands = try LiquidBoundary.clipFill(contour, output[i].commands)
                            }
                            // Neither mode draws an outline on a cut boundary.
                            output[i].strokeHex = nil; output[i].strokeWidth = 0
                        } else {
                            contour = try LiquidBoundary.compose(contour, output[i].commands, op, shapes[i].liquidRounding ?? 0)
                            output[i].commands = []
                        }
                        output[i].liquidOperation = nil
                        output[i].liquidRounding = nil
                        output[i].liquidRadiusTrack = nil
                    }
                }
                output[base].commands = contour
                if !strokeSources.isEmpty {
                    let hollow = shapes[base].liquidHollow == true
                    guard let pen = output[base].strokeHex ?? (hollow ? output[base].fillHex : nil),
                          output[base].strokeWidth > 0 || hollow else { throw InkError.liquid }
                    let width = output[base].strokeWidth > 0 ? output[base].strokeWidth : 2
                    let visible = try LiquidBoundary.visibleSegments(contour, sources: strokeSources, time: time)
                    outlines[base] = [VectorShape(fillHex: "#00000000", strokeHex: pen, strokeWidth: width,
                                                   commands: visible, opacity: output[base].opacity)]
                    output[base].strokeHex = nil
                    output[base].strokeWidth = 0
                }
            }
            if shapes[base].liquidHollow == true {
                if outlines[base] == nil && (output[base].strokeHex == nil || output[base].strokeWidth <= 0) {
                    output[base].strokeHex = shapes[base].fillHex
                    output[base].strokeWidth = 2
                }
                output[base].fillHex = "#00000000"
                output[base].gradient = nil
                output[base].paintStyle = nil
                output[base].liquidHollow = nil
            }
            base = end
        }
        // Smooth unions can grow beyond both input polygons. Pad around
        // the original center, so a static texture never shifts registration.
        var extent = bounds
        if expandedStroke || shapes.contains(where: { $0.liquidMode == .blend }) {
            let ink = VectorArt.computeBounds(output)
            let dx = max(0, max(bounds.minX - ink.minX, ink.maxX - bounds.maxX))
            let dy = max(0, max(bounds.minY - ink.minY, ink.maxY - bounds.maxY))
            extent = bounds.insetBy(-dx, -dy)
        }
        return VectorArt(shapes: output, bounds: extent)
    }
}

/// Build the arrangement of two nonzero-winding paths, keep only edges
/// separating filled from unfilled regions, and trace closed, oriented rings.
/// Shared collinear spans get *both* endpoints split. This avoids alpha seams,
/// fake strokes across overlaps, and accidental XOR when operands coincide.
enum LiquidBoundary {
    private struct Edge {
        var a: Vec2
        var b: Vec2
        var tool: Bool
        var command = -1
        var lo = 0.0, hi = 1.0
        var delta: Vec2 { b - a }
        var minX: Double { min(a.x, b.x) }
        var maxX: Double { max(a.x, b.x) }
        var minY: Double { min(a.y, b.y) }
        var maxY: Double { max(a.y, b.y) }
    }
    private struct Link: Hashable { let a, b: Vec2 }
    private static func cross(_ u: Vec2, _ v: Vec2) -> Double { u.x * v.y - u.y * v.x }
    private static func snap(_ p: Vec2) -> Vec2 {
        // Within 1e6 design units this still leaves > 1 bit of headroom.
        Vec2((p.x * 1e8).rounded() / 1e8, (p.y * 1e8).rounded() / 1e8)
    }

    private static func segments(_ source: [PathCommand], tool: Bool, tolerance: Double) throws -> [Edge] {
        var result: [Edge] = []
        var here = Vec2.zero, start = Vec2.zero, command = 0
        func line(_ point: Vec2, _ lo: Double = 0, _ hi: Double = 1) throws {
            let q = snap(point)
            guard q != here else { return }
            guard result.count < 2048 else { throw LiquidShapeError.complexity }
            result.append(Edge(a: here, b: q, tool: tool, command: command,lo:lo,hi:hi))
            here = q
        }
        func flatten(_ p: Vec2, _ a: Vec2, _ b: Vec2, _ q: Vec2, _ depth: Int,
                     _ lo: Double = 0, _ hi: Double = 1) throws {
            if depth >= 10 || (a.distanceToSegment(p, q) <= tolerance && b.distanceToSegment(p, q) <= tolerance) {
                try line(q,lo,hi); return
            }
            let (left, right) = PointEditing.splitCubic(p, a, b, q, 0.5)
            let middle=(lo+hi)*0.5
            try flatten(p, left.0, left.1, left.2, depth + 1,lo,middle)
            try flatten(left.2, right.0, right.1, q, depth + 1,middle,hi)
        }
        for (i, cmd) in source.enumerated() {
            command = i
            switch cmd {
            case .move(let point): here = snap(point); start = here
            case .line(let point): try line(point)
            case .quad(let control, let to):
                try flatten(here, here.lerp(control, 2.0/3), to.lerp(control, 2.0/3), to, 0)
            case .cubic(let a, let b, let to): try flatten(here, a, b, to, 0)
            case .close: try line(start)
            }
        }
        return result
    }

    /// Hide/reveal only the part of the final boundary traced from a
    /// particular authored edge. Clipped-away spans cannot reappear; fill and
    /// unrelated operands stay intact. The original uncut arc length owns the
    /// reveal interval, so moving an adjacent cutter does not retime the pen.
    static func visibleSegments(_ contour: [PathCommand], sources: [VectorShape], time: Double) throws -> [PathCommand] {
        struct PenEdge {
            let edge: Edge
            let start: Double
            let end: Double
        }
        var candidates: [PenEdge] = []
        for source in sources {
            guard let profile = source.ink else { continue }
            let lines = try segments(source.commands, tool: false, tolerance: 0.125)
            let window = profile.sample(at: time), hidden = Set(profile.hiddenEdges)
            var path = 0
            let paths = source.commands.enumerated().map { i, cmd -> Int in
                if case .move = cmd { path = i }
                return path
            }
            var spans: [(path:Int, lower:Double, upper:Double)] = []
            var length = 0.0
            for line in lines {
                let id = paths[line.command], lo = length
                length += line.delta.length
                if spans.last?.path == id { spans[spans.count-1].upper = length }
                else { spans.append((id,lo,length)) }
            }
            let windows = InkWindows(window,total:length,spans:spans)
            var cursor = 0.0
            for line in lines {
                let n = line.delta.length
                let span = windows[paths[line.command]]
                let lo = max(0, min(1, (span.lowerBound - cursor) / n))
                let hi = max(0, min(1, (span.upperBound - cursor) / n))
                if hidden.contains(line.command) || hi <= lo {
                    candidates.append(PenEdge(edge: line, start: 0, end: 0))
                } else if lo > 0 || hi < 1 {
                    candidates.append(PenEdge(edge: line, start: lo, end: hi))
                }
                cursor += n
                if candidates.count > 4096 { throw LiquidShapeError.complexity }
            }
        }
        guard !candidates.isEmpty else { return contour }
        let outline = try segments(contour, tool: false, tolerance: 0.125)
        var result = [PathCommand]()
        for edge in outline {
            if Task.isCancelled { throw CancellationError() }
            var start = 0.0, end = 1.0
            for pen in candidates {
                let source = pen.edge
                if edge.maxX + 1e-6 < source.minX || edge.minX - 1e-6 > source.maxX ||
                    edge.maxY + 1e-6 < source.minY || edge.minY - 1e-6 > source.maxY { continue }
                guard edge.a.distanceToSegment(source.a, source.b) < 1e-6,
                      edge.b.distanceToSegment(source.a, source.b) < 1e-6 else { continue }
                if pen.end <= pen.start { end = 0; break }
                let d = edge.delta, n = d.dot(d)
                guard n > 1e-16 else { continue }
                let a = (source.a.lerp(source.b, pen.start)-edge.a).dot(d) / n
                let b = (source.a.lerp(source.b, pen.end)-edge.a).dot(d) / n
                start = max(start, min(a,b)); end = min(end,max(a,b))
            }
            guard end > start + 1e-10 else { continue }
            let a = edge.a.lerp(edge.b,start), b = edge.a.lerp(edge.b,end)
            if result.last?.endPoint != a { result.append(.move(a)) }
            result.append(.line(b))
        }
        return result
    }

    /// Curves are subdivided to a subpixel tolerance. For very large art use
    /// progressively coarser contours rather than allocating unbounded memory.
    private static func input(_ a: [PathCommand], _ b: [PathCommand]) throws -> [Edge] {
        for tolerance in [0.125, 0.25, 0.5, 1.0, 2.0] {
            guard let first = try? segments(a, tool: false, tolerance: tolerance),
                  let second = try? segments(b, tool: true, tolerance: tolerance),
                  first.count + second.count <= 2048 else { continue }
            return first + second
        }
        throw LiquidShapeError.complexity
    }

    private static func intersections(_ a: Edge, _ b: Edge) -> [Vec2] {
        guard a.maxY >= b.minY, b.maxY >= a.minY else { return [] }
        let r = a.delta, s = b.delta, diff = b.a - a.a
        let z = cross(r, s)
        if abs(z) > 1e-12 * r.length * s.length {
            let t = cross(diff, s) / z, u = cross(diff, r) / z
            guard t >= -1e-12, t <= 1 + 1e-12, u >= -1e-12, u <= 1 + 1e-12 else { return [] }
            if t <= 1e-13 { return [a.a] }
            if t >= 1 - 1e-13 { return [a.b] }
            if u <= 1e-13 { return [b.a] }
            if u >= 1 - 1e-13 { return [b.b] }
            return [snap(a.a + r * t)]
        }
        guard abs(cross(diff, r)) <= r.length * 1e-8 else { return [] }
        func within(_ p: Vec2, _ e: Edge) -> Bool {
            p.x >= e.minX && p.x <= e.maxX && p.y >= e.minY && p.y <= e.maxY
        }
        return [a.a, a.b, b.a, b.b].filter { within($0, a) && within($0, b) }
    }

    /// y buckets are a broad phase only. The actual test is nonzero winding,
    /// including holes and self-intersections in either input.
    private struct Winding {
        var buckets = Array(repeating: [Edge](), count: 64)
        let yMin: Double
        let scale: Double
        init(_ edges: [Edge]) {
            yMin = edges.map(\.minY).min() ?? 0
            scale = 63 / max(1e-6, (edges.map(\.maxY).max() ?? 0) - yMin)
            for e in edges where e.minY < e.maxY {
                let lo = bucket(e.minY), hi = bucket(e.maxY)
                for i in lo...hi { buckets[i].append(e) }
            }
        }
        func bucket(_ y: Double) -> Int { Int(max(0, min(63, (y - yMin) * scale))) }
        func filled(_ p: Vec2, _ op: LiquidOperation) -> Bool {
            var a = 0, b = 0
            for e in buckets[bucket(p.y)] {
                guard e.maxX > p.x, (e.a.y <= p.y) != (e.b.y <= p.y) else { continue }
                let sign = e.a.y < e.b.y ? 1 : -1
                if cross(e.delta, p - e.a) * Double(sign) > 0 {
                    if e.tool { b += sign } else { a += sign }
                }
            }
            switch op {
            case .normal: return a != 0
            case .add, .blend: return a != 0 || b != 0
            case .subtract: return a != 0 && b == 0
            case .intersect, .clip, .clipInk: return a != 0 && b != 0
            }
        }
    }

    static func compose(_ lhs: [PathCommand], _ rhs: [PathCommand], _ op: LiquidOperation,
                        _ rounding: Double) throws -> [PathCommand] {
        let edges = try input(lhs,rhs)
        if op == .blend {
            if lhs.isEmpty { return rhs }
            if rhs.isEmpty { return lhs }
            return try blend(edges,radius:rounding)
        }
        return try compose(edges,op,rounding)
    }

    // Small painted masks can be magnified many times by a camera. The
    // half-edge arrangement supplies connectivity and the two parameters at
    // each cut. Restore surviving sections of the artist's Béziers instead
    // of exporting the broad-phase tessellation as the final outline.
    private struct Curve {
        let p,a,b,q:Vec2
        let straight:Bool
        func point(_ t:Double) -> Vec2 {
            let mid=a.lerp(b,t)
            return p.lerp(a,t).lerp(mid,t).lerp(mid.lerp(b.lerp(q,t),t),t)
        }
        func derivative(_ t:Double) -> Vec2 {
            let v=b-a
            return (a-p).lerp(v,t).lerp(v.lerp(q-b,t),t)*3
        }
        func section(_ start:Double,_ end:Double) -> PathCommand {
            if straight { return .line(point(end)) }
            let t0=min(start,end),t1=max(start,end)
            let left=PointEditing.splitCubic(p,a,b,q,t1).0
            let right=PointEditing.splitCubic(p,left.0,left.1,left.2,t0/t1).1
            if end<start { return .cubic(c1:right.1,c2:right.0,to:point(end)) }
            return .cubic(c1:right.0,c2:right.1,to:left.2)
        }
        static func read(_ path:[PathCommand]) -> [Int:Curve]? {
            guard case let .move(origin)?=path.first,case .close?=path.last else { return nil }
            var cursor=origin,parts=[Int:Curve]()
            for i in path.indices.dropFirst() {
                let curve:Curve
                switch path[i] {
                case .move: return nil
                case .close:
                    guard i==path.count-1 else { return nil }
                    curve=Curve(p:cursor,a:cursor.lerp(origin,1.0/3),b:cursor.lerp(origin,2.0/3),q:origin,straight:true)
                case let .line(to):
                    curve=Curve(p:cursor,a:cursor.lerp(to,1.0/3),b:cursor.lerp(to,2.0/3),q:to,straight:true)
                case let .quad(c,to):
                    curve=Curve(p:cursor,a:cursor.lerp(c,2.0/3),b:to.lerp(c,2.0/3),q:to,straight:false)
                case let .cubic(a,b,to):
                    curve=Curve(p:cursor,a:a,b:b,q:to,straight:false)
                }
                parts[i]=curve
                cursor=curve.q
            }
            return parts
        }
    }

    private struct CurvePair {
        let mask,paint:[Int:Curve]
        func original(_ e:Edge) -> Curve? { (e.tool ? paint : mask)[e.command] }

        // The endpoints of two chords bracket a nearby intersection. Only
        // accept a root on BOTH original segments and near this crossing.
        // Tangencies, coincident boundaries and unstable roots keep the
        // fine polygon ring produced by the general solver.
        func crossing(_ a:Curve,_ b:Curve,_ end:Edge,_ start:Edge) -> (Double,Double)? {
            var t=end.hi,u=start.lo
            for _ in 0..<9 {
                let p=a.point(t),q=b.point(u),offset=p-q
                if offset.length<=1e-7 {
                    guard (p-end.b).length<=0.04 else { return nil }
                    return (t,u)
                }
                let da=a.derivative(t),db=b.derivative(u)
                let d=LiquidBoundary.cross(da,db)
                guard abs(d)>1e-11 else { return nil }
                t-=LiquidBoundary.cross(offset,db)/d
                u-=LiquidBoundary.cross(offset,da)/d
                guard (-1e-7...1.0000001).contains(t),(-1e-7...1.0000001).contains(u) else { return nil }
                t=min(1,max(0,t))
                u=min(1,max(0,u))
            }
            return nil
        }

        func restored(_ ring:[Edge]) -> [PathCommand]? {
            func continues(_ a:Edge,_ b:Edge) -> Bool {
                a.command==b.command && a.tool==b.tool && abs(a.hi-b.lo)<1e-8 && (a.hi-a.lo)*(b.hi-b.lo)>0
            }
            guard let start=ring.indices.first(where:{ !continues(ring[($0+ring.count-1)%ring.count],ring[$0]) }) else { return nil }
            var spans=[Edge]()
            for step in ring.indices {
                let edge=ring[(step+start)%ring.count]
                if let prior=spans.last,continues(prior,edge) {
                    let i=spans.count-1
                    spans[i].hi=edge.hi
                    spans[i].b=edge.b
                } else { spans.append(edge) }
            }
            guard spans.count>=2,spans.count<=64 else { return nil }
            let curves=spans.compactMap(original)
            guard curves.count==spans.count else { return nil }
            let directions=spans.map { $0.hi-$0.lo }
            for i in spans.indices {
                let j=(i+1)%spans.count
                guard let (end,begin)=crossing(curves[i],curves[j],spans[i],spans[j]) else { return nil }
                spans[i].hi=end
                spans[j].lo=begin
            }
            var result=[PathCommand.move(curves[0].point(spans[0].lo))]
            for i in spans.indices {
                let a=spans[i].lo,b=spans[i].hi
                guard (b-a)*directions[i]>0 else { return nil }
                result.append(curves[i].section(a,b))
            }
            result.append(.close)
            return result
        }
    }

    // If the control hull is strictly inside an inscribed convex ring,
    // the entire painted curve survives. Keep even its original command
    // types. This also avoids doing an arrangement for each small glint.
    private static func encloses(_ outer:[Int:Curve],_ inner:[Int:Curve]) -> Bool {
        guard (2...10).contains(outer.count),inner.count<=12 else { return false }
        var rim=[Vec2]()
        for id in outer.keys.sorted() {
            guard let arc=outer[id] else { return false }
            if arc.straight { rim.append(arc.p); continue }
            for j in 0..<6 { rim.append(arc.point(Double(j)/6)) }
        }
        guard rim.count>=3 else { return false }
        let center=rim.reduce(Vec2.zero,+)/Double(rim.count)
        let moved=inner.values.flatMap { [$0.p,$0.a,$0.b,$0.q] }
        var last=rim[rim.count-1],direction=0.0
        for p in rim {
            let v=p-last
            if v.length<1e-10 { last=p; continue }
            let side=cross(v,center-last)
            if abs(side)<1e-9 { return false }
            if direction==0 { direction=side>0 ? 1 : -1 }
            if side*direction<=0 { return false }
            for point in rim where cross(v,point-last)*direction < -1e-8 { return false }
            for point in moved where cross(v,point-last)*direction<=1e-6 { return false }
            last=p
        }
        // The control handles of every subarc must be on the
        // exterior side of its chord for the inscribed test to hold.
        for arc in outer.values where !arc.straight {
            for j in 0..<6 {
                let t=Double(j)/6,u=Double(j+1)/6
                let start=arc.point(t),delta=arc.point(u)-start
                if cross(delta,arc.derivative(t))*direction>1e-7 ||
                   cross(delta,arc.derivative(u))*direction < -1e-7 { return false }
            }
        }
        return direction != 0
    }

    /// A 960-unit drawing board often holds contours too large for
    /// the per-frame iris solver. During authoring only, use bounded
    /// subdivision to locate intersections and reconstruct the
    /// surviving intervals on the original curves. Never manufacture
    /// a loop from a subset of the resulting contours.
    static func inkCut(_ mask:[PathCommand],_ paint:[PathCommand],limit:Int) throws -> [PathCommand]? {
        guard mask.count+paint.count<=100,
              let a=Curve.read(mask),let b=Curve.read(paint) else { return nil }
        let curves=Array(a.values)+Array(b.values)
        guard curves.contains(where:{ !$0.straight }) else { return nil }
        let box=Rect.bounding(points:curves.flatMap { [$0.p,$0.a,$0.b,$0.q] })
        let span=max(box.width,box.height)
        guard span>196 || mask.count+paint.count>40 else { return nil }
        try Task.checkCancellation()
        // Reserve the tighter subdivision for individual marks. The
        // upper bound is within CurvePair's local crossing tolerance.
        let tolerance=min(0.03125,max(1.0/256,span/65536))
        guard let left=try? segments(mask,tool:false,tolerance:tolerance),
              let right=try? segments(paint,tool:true,tolerance:tolerance),
              left.count+right.count<=1152 else { return nil }
        let cut:[PathCommand]
        do { cut=try compose(left+right,.intersect,0,restoring:CurvePair(mask:a,paint:b)) }
        catch is LiquidShapeError { return nil }
        guard cut.count<=limit+2,case .move?=cut.first,case .close?=cut.last else { return nil }
        var curved=false
        for command in cut.dropFirst().dropLast() {
            switch command {
            case .quad,.cubic: curved=true
            case .line: continue
            case .move,.close: return nil
            }
        }
        guard curved else { return nil }
        #if ANIMUSE_GLM_LIVE
        print("Online curve intersection · \(left.count+right.count) search edges · \(cut.count-2) retained segments · limit \(limit)")
        #endif
        return cut
    }

    static func clipFill(_ mask:[PathCommand],_ paint:[PathCommand]) throws -> [PathCommand] {
        // A closed aperture can collapse to a horizontal segment. It
        // has no interior, even when the two edges run in opposite
        // directions. Check every handle before skipping intersection.
        if case .move(let start)?=mask.first,mask.allSatisfy({ cmd in
            func level(_ p:Vec2) -> Bool { abs(p.y-start.y)<1e-10 }
            switch cmd {
            case .move(let p),.line(let p): return level(p)
            case .quad(let a,let p): return level(a) && level(p)
            case .cubic(let a,let b,let p): return level(a) && level(b) && level(p)
            case .close: return true
            }
        }) { return [] }
        guard mask.count+paint.count<=40,
              let a=Curve.read(mask),let b=Curve.read(paint),
              a.values.contains(where:{ !$0.straight }) || b.values.contains(where:{ !$0.straight }) else {
            return try compose(mask,paint,.intersect,0)
        }
        // Bound the additional work for large or elaborate art. For a
        // simple close-up 1/256 unit is 1/8 pixel at 32x enlargement.
        let ends=(Array(a.values)+Array(b.values)).flatMap { [$0.p,$0.a,$0.b,$0.q] }
        let bounds=Rect.bounding(points:ends)
        if max(bounds.width,bounds.height)<=196,encloses(a,b) { return paint }
        if max(bounds.width,bounds.height)<=196,
           let left=try? segments(mask,tool:false,tolerance:1.0/256),
           let right=try? segments(paint,tool:true,tolerance:1.0/256),left.count+right.count<=640,
           let shape=try? compose(left+right,.intersect,0,restoring:CurvePair(mask:a,paint:b)) { return shape }
        return try compose(mask,paint,.intersect,0)
    }

    private static func compose(_ edges:[Edge], _ op:LiquidOperation, _ rounding:Double,
                                restoring originals:CurvePair?=nil) throws -> [PathCommand] {
        let ordered = edges.indices.sorted { edges[$0].minX < edges[$1].minX }
        var cuts = edges.map { [$0.a, $0.b] }
        var splitCount = 0
        for (position, i) in ordered.enumerated() {
            let a = edges[i]
            for j in ordered[(position + 1)...] {
                let b = edges[j]
                if b.minX > a.maxX { break }
                for point in intersections(a, b) {
                    if point != a.a && point != a.b { cuts[i].append(point); splitCount += 1 }
                    if point != b.a && point != b.b { cuts[j].append(point); splitCount += 1 }
                    if splitCount > 8192 { throw LiquidShapeError.complexity }
                }
            }
        }
        var boundary: [Edge] = []
        var seen = Set<Link>()
        let winding = Winding(edges)
        for (i, edge) in edges.enumerated() {
            let direction = edge.delta
            let nodes = cuts[i].sorted { ($0 - edge.a).dot(direction) < ($1 - edge.a).dot(direction) }
            var from = nodes[0]
            for to in nodes.dropFirst() where to != from {
                let mid = (from + to) / 2
                let delta = to - from
                let normal = delta.perpendicular.normalized * min(1e-6, delta.length * 0.025)
                let left = winding.filled(mid + normal, op), right = winding.filled(mid - normal, op)
                if left != right {
                    let key = left ? Link(a: from, b: to) : Link(a: to, b: from)
                    if seen.insert(key).inserted {
                        var segment=Edge(a:key.a,b:key.b,tool:edge.tool,command:edge.command)
                        if originals != nil {
                            let d=direction.dot(direction)
                            func parameter(_ point:Vec2) -> Double {
                                let fraction=min(1,max(0,(point-edge.a).dot(direction)/d))
                                return edge.lo+fraction*(edge.hi-edge.lo)
                            }
                            segment.lo=parameter(key.a)
                            segment.hi=parameter(key.b)
                        }
                        boundary.append(segment)
                    }
                }
                from = to
            }
        }
        var outgoing: [Vec2: [Int]] = [:]
        for (i, edge) in boundary.enumerated() { outgoing[edge.a, default: []].append(i) }
        var used = Array(repeating: false, count: boundary.count)
        var commands: [PathCommand] = []
        for index in boundary.indices where !used[index] {
            var ring: [Edge] = []
            var cursor = index
            while true {
                let edge = boundary[cursor]
                used[cursor] = true; ring.append(edge)
                if edge.b == boundary[index].a { break }
                // At a point contact follow the leftmost available edge so
                // touching shapes do not become a single crossing outline.
                let candidates = outgoing[edge.b, default: []].filter { !used[$0] }
                func turn(_ j: Int) -> Double {
                    atan2(cross(edge.delta, boundary[j].delta), edge.delta.dot(boundary[j].delta))
                }
                guard let next = candidates.max(by: { turn($0) < turn($1) }) else {
                    throw LiquidShapeError.geometry
                }
                cursor = next
            }
            guard ring.count >= 3 else { continue } // collapsed shape: intentionally transparent
            if let curved=originals?.restored(ring) { commands+=curved }
            else { commands += path(ring, rounding: rounding) }
        }
        return commands
    }

    /// Intersect the already coloured strips, not their skeleton. This
    /// masks pressure edges, round caps, authored alpha and hidden arcs
    /// without generating a stroke at the artificial clip boundary.
    static func clippedInk(_ source:VectorShape, rest:VectorShape, contour:[PathCommand], time:Double,
                           rate:Double, motion:((Vec2)->Vec2)?, budget:inout Int) throws -> [VectorShape] {
        let p = source.ink ?? InkProfile()
        let motionTick = p.redrawEvery == 0 ? InkRibbon.movement(source.commands, transform:motion) : nil
        let lines = source.commands.reduce(0) { count, cmd in
            if case .move = cmd { return count }
            return count + 1
        }
        guard lines > 0, lines <= 512 else { throw LiquidShapeError.complexity }
        let cap = min(96, 512 / lines)
        var strips = [VectorShape]()
        try InkRibbon(profile:p,time:time,projectRate:rate,motionTick:motionTick)
            .append(source,rest:rest,cap:cap,to:&strips)
        let stencil = try segments(contour,tool:false,tolerance:0.125)
        let winding = Winding(stencil)
        for i in strips.indices {
            if Task.isCancelled { throw CancellationError() }
            let path = strips[i].commands
            guard !path.isEmpty, !stencil.isEmpty else { strips[i].commands = []; continue }
            let box = Rect.bounding(points:path.flatMap { command -> [Vec2] in
                switch command {
                case .move(let a), .line(let a): return [a]
                case .quad(let a, let b): return [a,b]
                case .cubic(let a, let b, let c): return [a,b,c]
                case .close: return []
                }
            })
            budget -= stencil.count
            guard budget >= 0 else { throw LiquidShapeError.complexity }
            // No clip edge in this box means its entire connected area is
            // in or out (the full window and any hole also have edges).
            if !stencil.contains(where: { $0.maxX >= box.minX && $0.minX <= box.maxX &&
                                          $0.maxY >= box.minY && $0.minY <= box.maxY }) {
                if !winding.filled(box.center,.normal) { strips[i].commands = [] }
                continue
            }
            let ribbon = try segments(path,tool:true,tolerance:0.125)
            let edgeCount = stencil.count+ribbon.count
            budget -= edgeCount
            guard edgeCount <= 2048, budget >= 0 else { throw LiquidShapeError.complexity }
            strips[i].commands = try compose(stencil+ribbon,.intersect,0)
        }
        return strips
    }

    /// Round only boundaries where the operand supplying the contour changes.
    /// The trim length is measured along the polyline, not the first tiny
    /// flattened segment, and capped before adjacent junctions meet.
    private static func path(_ ring: [Edge], rounding: Double) -> [PathCommand] {
        let joints = ring.indices.filter { ring[$0].tool != ring[($0 + ring.count - 1) % ring.count].tool }
        guard rounding > 0, joints.count >= 2 else {
            return PathBuilder.polygonPath(ring.map(\.a), closed: true)
        }
        var runs: [[Vec2]] = []
        for (j, a) in joints.enumerated() {
            let b = joints[(j + 1) % joints.count]
            var i = a
            var points = [ring[i].a]
            while i != b {
                points.append(ring[i].b)
                i = (i + 1) % ring.count
            }
            runs.append(points)
        }
        let lengths = runs.map { points in
            zip(points, points.dropFirst()).reduce(0.0) { $0 + $1.0.distance(to: $1.1) }
        }
        let trims = lengths.indices.map { min(rounding, 0.45 * min(lengths[$0], lengths[($0 + lengths.count - 1) % lengths.count])) }
        func trim(_ points: [Vec2], _ amount: Double) -> [Vec2] {
            var left = amount
            for i in 1..<points.count {
                let d = points[i - 1].distance(to: points[i])
                if d > left { return [points[i - 1].lerp(points[i], left / d)] + points[i...] }
                left -= d
            }
            return [points[points.count - 1]]
        }
        var result: [PathCommand] = []
        var first = Vec2.zero
        for (i, run) in runs.enumerated() {
            let front = trim(run, trims[i])
            let points = Array(trim(Array(front.reversed()), trims[(i + 1) % trims.count]).reversed())
            if i == 0 { first = points[0]; result.append(.move(first)) }
            else { result.append(.quad(control: run[0], to: points[0])) }
            result += points.dropFirst().map { .line($0) }
        }
        result.append(.quad(control: runs[0][0], to: first))
        result.append(.close)
        return result
    }

    /// Smooth union of two signed Euclidean distance fields. Unlike a
    /// fillet, this can bridge a gap *before* the original contours touch.
    /// Bounded grid, no temporary bitmap or disk dependency. Reconstructed
    /// oriented rings remain vectors in the SVG and in the native rasterizer.
    private static func blend(_ edges: [Edge], radius: Double) throws -> [PathCommand] {
        guard !edges.isEmpty else { return [] }
        let k = radius > 0 ? radius : 12
        let box = Rect.bounding(points: edges.map(\.a))
        let side = min(200, (6_000_000 / Double(edges.count)).squareRoot())
        let step = max(0.125, (max(box.width, box.height) + k * 0.5) / side)
        let pad = k * 0.25 + 2.5 * step
        let bounds = box.insetBy(-pad, -pad)
        let cols = Int(ceil(bounds.width / step)) + 1
        let rows = Int(ceil(bounds.height / step)) + 1
        let xs = (0..<cols).map { bounds.minX + Double($0) * step }
        let ys = (0..<rows).map { bounds.minY + Double($0) * step }
        let band = k + 2 * step

        func field(_ operand: Bool) -> [Double] {
            var squared = [Double](repeating: band * band, count: rows * cols)
            var crossings = Array(repeating: [(Double, Int)](), count: rows)
            func index(_ v: Double, _ origin: Double, _ size: Int) -> Int {
                max(0, min(size - 1, Int((v - origin) / step)))
            }
            for edge in edges where edge.tool == operand {
                let v = edge.delta
                let length2 = v.dot(v)
                if length2 < 1e-16 { continue }
                let x0 = index(edge.minX - band, bounds.minX, cols)
                let x1 = index(edge.maxX + band, bounds.minX, cols)
                let y0 = index(edge.minY - band, bounds.minY, rows)
                let y1 = index(edge.maxY + band, bounds.minY, rows)
                for row in y0...y1 {
                    let dy = ys[row] - edge.a.y
                    if (edge.a.y <= ys[row]) != (edge.b.y <= ys[row]) {
                        crossings[row].append((edge.a.x + v.x * dy / v.y, v.y > 0 ? 1 : -1))
                    }
                    for col in x0...x1 {
                        let dx = xs[col] - edge.a.x
                        let t = max(0, min(1, (dx * v.x + dy * v.y) / length2))
                        let ux = dx - t * v.x, uy = dy - t * v.y
                        let d2 = ux * ux + uy * uy
                        let j = row * cols + col
                        if d2 < squared[j] { squared[j] = d2 }
                    }
                }
            }
            for row in 0..<rows {
                let line = crossings[row].sorted { $0.0 < $1.0 }
                var cursor = 0, winding = 0
                for col in 0..<cols {
                    while cursor < line.count && line[cursor].0 <= xs[col] {
                        winding += line[cursor].1
                        cursor += 1
                    }
                    let j = row * cols + col
                    squared[j] = squared[j].squareRoot() * (winding == 0 ? 1 : -1)
                }
            }
            return squared
        }
        let left = field(false), right = field(true)
        var signed = [Double]()
        signed.reserveCapacity(left.count)
        for (a, b) in zip(left, right) {
            let influence = max(0, k - abs(a - b))
            signed.append(min(a, b) - influence * influence / (4 * k))
        }

        // March in a consistent winding. Edge *indices*, not floating
        // coordinates, identify neighbours even at exact grid-vertex hits.
        var next: [Int: Int] = [:], ordered: [Int] = []
        func link(_ from: Int, _ to: Int) {
            next[from] = to; ordered.append(from)
        }
        for y in 0..<(rows - 1) {
            for x in 0..<(cols - 1) {
                let j = y * cols + x
                let a = signed[j], b = signed[j + 1], c = signed[j + cols + 1], d = signed[j + cols]
                var code = a < 0 ? 1 : 0
                if b < 0 { code |= 2 }; if c < 0 { code |= 4 }; if d < 0 { code |= 8 }
                let top = j * 2, bottom = top + cols * 2, west = top + 1, east = top + 3
                switch code {
                case 1: link(top, west)
                case 2: link(east, top)
                case 3: link(east, west)
                case 4: link(bottom, east)
                case 5:
                    if a * c > b * d { link(top, east); link(bottom, west) }
                    else { link(top, west); link(bottom, east) }
                case 6: link(bottom, top)
                case 7: link(bottom, west)
                case 8: link(west, bottom)
                case 9: link(top, bottom)
                case 10:
                    if b * d > a * c { link(east, bottom); link(west, top) }
                    else { link(east, top); link(west, bottom) }
                case 11: link(east, bottom)
                case 12: link(west, east)
                case 13: link(top, east)
                case 14: link(west, top)
                default: break
                }
            }
        }
        guard ordered.count <= 12_000 else { throw LiquidShapeError.complexity }
        func point(_ id: Int) -> Vec2 {
            let j = id / 2, vertical = !id.isMultiple(of: 2)
            let s = signed[j], q = signed[j + (vertical ? cols : 1)]
            let t = s == q ? 0.5 : s / (s - q)
            return Vec2(xs[j % cols] + (vertical ? 0 : t * step), ys[j / cols] + (vertical ? t * step : 0))
        }
        var answer: [PathCommand] = []
        for id in ordered where next[id] != nil {
            var ring: [Vec2] = []
            var current = id
            repeat {
                guard let following = next.removeValue(forKey: current) else { throw LiquidShapeError.geometry }
                ring.append(point(current)); current = following
            } while current != id
            ring.append(ring[0])
            let reduced = PathBuilder.simplify(ring, tolerance: step * 0.15).dropLast()
            guard reduced.count > 2 else { continue }
            answer += Shapes.polygon(Array(reduced))
            guard answer.count <= 2048 else { throw LiquidShapeError.complexity }
        }
        return answer
    }
}

// MARK: - Non-destructive pressure, colour, write-on and hand-drawn lines

public enum InkError: LocalizedError {
    case shape, path, parameter, complexity, liquid, missing
    public var errorDescription: String? {
        switch self {
        case .shape: return "请选择矢量图层中存在的形状。"
        case .path: return "线条需要有效路径。起点不能隐藏入边，闭合指令不能设置锚点。"
        case .parameter: return "线条的颜色、压力、时间或显露区间无效。"
        case .complexity: return "线条过于复杂，请简化路径、拆分图层或减少线型关键帧。"
        case .liquid: return "要在液态组保留彩色笔锋或抖线，请使用「裁剪保留笔触」。其他运算仅支持纯矢量线条、显露和隐藏边；填色轮廓还需底形描边且不能单独改变线宽。"
        case .missing: return "此处没有对应的线型记录。"
        }
    }
}

/// A nil time is an ordinary base value, not a hidden key at zero.
public struct InkStop: Codable, Hashable {
    public var command: Int
    public var width: Double
    public var hex: String
    public var time: Double?

    /// Only opted-in pressure strokes record the input at retained base
    /// anchors. The ordinary RGBA remains authoritative for all readers.
    /// Neither a width nor a colour is sufficient to infer missing pressure.
    struct Pressure: Codable, Hashable {
        let force: Double
        var strength: Int
        var pigment: Pigment? = nil
        var valid: Bool {
            (0...1).contains(force) && (0...100).contains(strength) && pigment?.valid != false
        }
        var alpha: Int {
            guard valid else { return 0 }
            return Int(((100 - Double(strength) + Double(strength) * force) * 255 / 100).rounded())
        }

        func applying(to color: String) -> String {
            String(color.prefix(7)) + (alpha == 255 ? "" : String(format:"%02X",alpha))
        }
    }
    /// Signed change at full pressure. Hue wraps in degrees; saturation
    /// and value add percentage points in encoded RGB space, not linear light.
    struct Drift: Codable, Hashable {
        var hue = 0
        var saturation = 0
        var value = 0
        var valid: Bool {
            (-180...180).contains(hue) && (-100...100).contains(saturation) && (-100...100).contains(value)
        }
        var label: String { "H \(hue)° · S \(saturation) · V \(value)" }
    }

    /// Keep a source swatch distinct from the quantised result. No source
    /// is invented for legacy marks, interpolated points or manual colours.
    struct Pigment: Codable, Hashable {
        let source: String
        var drift = Drift()
        var valid: Bool {
            drift.valid && source.utf8.count == 7 && source.first == "#" && source.utf8.dropFirst().allSatisfy {
                (48...57).contains($0) || (65...70).contains($0) || (97...102).contains($0)
            }
        }

        func rgb(force: Double) -> String {
            guard valid, (0...1).contains(force), force > 0, drift != Drift() else { return source }
            let c = HexColor.parse(source)
            let peak = max(c.r,c.g,c.b)
            let span = peak - min(c.r,c.g,c.b)
            // One turn is six sectors. Achromatic input starts at hue zero.
            var h = 0.0
            if span > 0 {
                if peak == c.r { h = (c.g - c.b) / span }
                else if peak == c.g { h = 2 + (c.b - c.r) / span }
                else { h = 4 + (c.r - c.g) / span }
            }
            h += force * Double(drift.hue) / 60
            h -= 6 * floor(h / 6)
            let initial = peak > 0 ? span / peak : 0
            let s = min(1, max(0, initial + force * Double(drift.saturation) / 100))
            let v = min(1, max(0, peak + force * Double(drift.value) / 100))
            func channel(_ shift: Double) -> Double {
                let k = (h + shift).truncatingRemainder(dividingBy:6)
                let component = v * (1 - s * max(0, min(1, k, 4-k)))
                // Round exact half bytes up even at a sector boundary.
                return floor(component * 255 + 0.5 + 1e-10) / 255
            }
            return HexColor.rgb(channel(5),channel(3),channel(1))
        }
    }
    /// A target swatch is an input to *relative* HSV editing, not an
    /// absolute colour to interpolate with. No new stored fields: old
    /// readers still see the same source, drift and materialised RGBA.
    enum Swatch: Equatable {
        case primary(String), full(String)
        var rgb: String {
            switch self { case .primary(let v), .full(let v): return v }
        }
        var valid: Bool { Pigment(source:rgb).valid }

        /// Reuse Pigment's achromatic convention. For greyscale targets
        /// hue has no meaning; black also need not desaturate halfway.
        static func relative(from source:String, to target:String) -> Drift? {
            guard Pigment(source:source).valid, Pigment(source:target).valid else { return nil }
            func hsv(_ hex:String) -> (h:Double,s:Double,v:Double) {
                let c = HexColor.parse(hex)
                let peak = max(c.r,c.g,c.b)
                let span = peak - min(c.r,c.g,c.b)
                guard span > 0 else { return (0,0,peak) }
                var sector:Double
                if peak == c.r { sector = (c.g - c.b) / span }
                else if peak == c.g { sector = 2 + (c.b - c.r) / span }
                else { sector = 4 + (c.r - c.g) / span }
                return (sector * 60,span / peak,peak)
            }
            let a = hsv(source), b = hsv(target)
            var h = b.s == 0 ? 0 : b.h-a.h
            if h > 180 { h -= 360 }
            if h < -180 { h += 360 }
            let s = b.v == 0 ? 0 : (b.s-a.s)*100
            return Drift(hue:Int(h.rounded()),saturation:Int(s.rounded()),value:Int(((b.v-a.v)*100).rounded()))
        }
    }
    var pressure: Pressure? = nil
    /// Optional static widths inside the segment whose endpoint owns this stop.
    /// n values occur at Bézier t = 1/(n+1)...n/(n+1). They never alter point
    /// topology or become keyframe addresses. Nil retains legacy arc-length interpolation.
    public var segmentWidths: [Double]? = nil

    /// Never repaint an explicitly authored alpha or a timeline key, even
    /// if another editing route copied the provenance along with its value.
    var adjustablePressure: Pressure? {
        guard time == nil, let input = pressure, input.valid,
              HexColor.parse(hex).a == Double(input.alpha)/255 else { return nil }
        return input
    }

    var adjustablePigment: Pigment? {
        guard let input = adjustablePressure, let pigment = input.pigment,
              pigment.rgb(force:input.force).uppercased() == String(hex.prefix(7)).uppercased() else { return nil }
        return pigment
    }
}

/// Path order is independent of authored geometry. In particular a pressure
/// stop, hidden edge or bone binding keeps its command index when reversed.
public enum InkFlow: String, Codable, CaseIterable, Hashable {
    case serial, reverse, parallel, parallelReverse, alternate
    public var perPath: Bool { self != .serial && self != .reverse }
    public var label: String {
        switch self {
        case .serial: return "连续正写"
        case .reverse: return "连续反写"
        case .parallel: return "分笔正写"
        case .parallelReverse: return "分笔反写"
        case .alternate: return "分笔交替"
        }
    }
}

public struct InkBrushKey: Codable, Hashable {
    public var time: Double
    public var jitter: Double
    public var widthNoise: Double
    public var colorNoise: Double
    var enabled: Bool { jitter > 0 || widthNoise > 0 || colorNoise > 0 }
}

public struct InkKey: Codable, Hashable {
    public var time: Double
    public var start: Double
    public var end: Double
    public var widthScale: Double
    /// Absent on pre-flow documents. Mode and spacing hold from this key
    /// until the next one; only the trim endpoints and width interpolate.
    public var flow: InkFlow? = nil
    public var stagger: Double? = nil
    public var route: InkFlow { flow ?? .serial }
    public var spacing: Double { stagger ?? 0 }
}

/// Common distance-space window for both ribbon pens and filled CSG outlines.
/// Gaps never advance the clock; hidden edges do. Do not base stroke numbers
/// on the visible strip count: masking an edge must not reorder other strokes.
private struct InkWindows {
    private var ranges: [Int: ClosedRange<Double>] = [:]
    private var fallback = 0.0...0.0
    init(_ key: InkKey, total: Double, spans: [(path:Int, lower:Double, upper:Double)]) {
        let reverse = key.route == .reverse
        fallback = (total * (reverse ? 1-key.end : key.start))...(total * (reverse ? 1-key.start : key.end))
        guard key.route.perPath else { return }
        let paths = spans.filter { $0.upper > $0.lower }
        let delay = paths.count <= 1 ? 0 : key.spacing
        for (ordinal, span) in paths.enumerated() {
            let lag = delay * Double(ordinal) / Double(max(1, paths.count-1))
            let reversed = key.route == .parallelReverse || (key.route == .alternate && !ordinal.isMultiple(of: 2))
            func phase(_ x: Double) -> Double {
                if x >= 1 { return 1 }
                return min(1, max(0, (x - lag) / (1 - delay)))
            }
            let head = phase(key.start), tail = phase(key.end)
            let length = span.upper - span.lower
            let lo = span.lower + length * (reversed ? 1-tail : head)
            let hi = span.lower + length * (reversed ? 1-head : tail)
            ranges[span.path] = lo...hi
        }
    }
    subscript(path: Int) -> ClosedRange<Double> { ranges[path] ?? fallback }
}

public struct InkProfile: Codable, Hashable {
    public var stops: [InkStop] = []
    public var keys: [InkKey] = []
    /// This path owns its intensity track. Seed and redraw rate still come
    /// from the base/shared style. Optional so old documents stay unchanged.
    public var brushKeys: [InkBrushKey]?
    /// nil: legacy redraws per second, 0: movement, 1...240: project frames.
    /// Keeping this local avoids mutating the underlying shared brush style.
    public var redrawEvery: Int?
    var hasBrushKeys: Bool { brushKeys?.isEmpty == false }
    var usesTimeNoise: Bool { hasNoise && (redrawEvery.map { $0 > 0 } ?? (fps > 0)) }
    var hasNoise: Bool {
        jitter > 0 || widthNoise > 0 || colorNoise > 0 || brushKeys?.contains(where: { $0.enabled }) == true
    }
    public var hiddenEdges: [Int] = []
    public var jitter = 0.0
    public var widthNoise = 0.0
    public var colorNoise = 0.0
    public var seed = 1
    public var fps = 12.0
    public init() {}

    static func same(_ a: Double?, _ b: Double?) -> Bool {
        if let a, let b { return abs(a-b) < 1e-7 }
        return a == nil && b == nil
    }

    public func sample(at t: Double) -> InkKey {
        guard let a = keys.first else { return InkKey(time: t, start: 0, end: 1, widthScale: 1) }
        guard let i = keys.firstIndex(where: { $0.time > t }) else { return keys.last ?? a }
        guard i > 0 else { return a }
        let l = keys[i-1], r = keys[i], u = (t-l.time)/(r.time-l.time)
        return InkKey(time: t, start: l.start + (r.start-l.start)*u, end: l.end + (r.end-l.end)*u,
                      widthScale: l.widthScale + (r.widthScale-l.widthScale)*u, flow: l.flow, stagger: l.stagger)
    }

    /// The first/last authored strengths hold outside the keys, just like
    /// reveal. Freeze (fps == 0) pins the random field, not its intensity.
    public func brush(at t: Double) -> InkBrushKey {
        guard let keys = brushKeys, let first = keys.first else {
            return .init(time: t, jitter: jitter, widthNoise: widthNoise, colorNoise: colorNoise)
        }
        guard let i = keys.firstIndex(where: { $0.time > t }) else { return keys.last ?? first }
        guard i > 0 else { return first }
        let a = keys[i-1], b = keys[i]
        let u = (t-a.time) / (b.time-a.time)
        return .init(time: t, jitter: a.jitter + (b.jitter-a.jitter)*u,
                     widthNoise: a.widthNoise + (b.widthNoise-a.widthNoise)*u,
                     colorNoise: a.colorNoise + (b.colorNoise-a.colorNoise)*u)
    }

    struct PressureSummary {
        let strength: Int
        let count: Int
        let minimum: Int
        let maximum: Int
        var detail: String {
            "压感透明 \(strength)% · \(count) 个基准点 · α \(minimum)–\(maximum)/255"
        }
    }

    var pressureSummary: PressureSummary? {
        let inputs = stops.compactMap(\.adjustablePressure)
        guard let first = inputs.first, inputs.allSatisfy({ $0.strength == first.strength }) else { return nil }
        let bytes = inputs.map(\.alpha)
        return PressureSummary(strength:first.strength,count:inputs.count,
                               minimum:bytes.min() ?? 0,maximum:bytes.max() ?? 0)
    }

    struct DriftSummary: Equatable {
        let drift: InkStop.Drift
        let count, shifted: Int
        let command: Int
        let originalRGB, baseRGBA: String
        /// Hypothetical full force may not occur in the stored samples.
        var fullRGB: String { InkStop.Pigment(source:originalRGB,drift:drift).rgb(force:1) }
        var detail: String {
            "压感变色 \(drift.label) · \(count) 点中 \(shifted) 点偏离原色 · 点 \(command) \(originalRGB) → \(baseRGBA)"
        }
    }

    /// Report a real source command, favouring the strongest affected point,
    /// including when it is outside the first page of an Agent inspection.
    var driftSummary: DriftSummary? {
        var count = 0, shifted = 0
        var sample: (InkStop,InkStop.Pigment)?
        for stop in stops {
            guard let pigment = stop.adjustablePigment, let force = stop.pressure?.force else { continue }
            if let sample, sample.1.drift != pigment.drift { return nil }
            let changed = pigment.source.uppercased() != String(stop.hex.prefix(7)).uppercased()
            count += 1
            if sample == nil || (changed && shifted == 0) ||
                ((changed || shifted == 0) && force > (sample?.0.pressure?.force ?? -1)) {
                sample = (stop,pigment)
            }
            if changed { shifted += 1 }
        }
        guard let (point,pigment) = sample else { return nil }
        return DriftSummary(drift:pigment.drift,count:count,shifted:shifted,command:point.command,
                            originalRGB:pigment.source,baseRGBA:point.hex)
    }

    /// A static stop also sets the pressure/colour before the first key. Where
    /// the artist hasn't drawn a stop, inherit the source pen, not its neighbours.
    public func stop(_ command: Int, on source: VectorShape, at t: Double?) -> InkStop {
        let base = InkStop(command: command, width: source.strokeWidth > 0 ? min(512, source.strokeWidth) : 2,
                           hex: source.strokeHex ?? "#202531", time: nil)
        return Self.evaluate(stops.filter { $0.command == command }, fallback: base, at: t)
    }

    fileprivate static func evaluate(_ list: [InkStop], fallback: InkStop, at t: Double?) -> InkStop {
        let base = list.first(where: { $0.time == nil }) ?? fallback
        guard let t else { return base }
        var previous = base
        for s in list {
            guard let end = s.time else { continue }
            if end <= t { previous = s; continue }
            let start = previous.time ?? 0
            let u = min(1, max(0, (t - start) / max(1e-10, end-start)))
            return InkStop(command: s.command, width: previous.width+(s.width-previous.width)*u,
                           hex: HexColor.mix(previous.hex, s.hex, u), time: t)
        }
        return previous
    }

    fileprivate func validate(on shape: VectorShape) throws {
        let cmds = shape.commands
        guard cmds.count <= 2048, stops.count <= 4096, keys.count <= 2048, (brushKeys?.count ?? 0) <= 2048,
              hiddenEdges.count <= cmds.count else { throw InkError.complexity }
        guard (0...64).contains(jitter), (0...1).contains(widthNoise), (0...1).contains(colorNoise),
              (0...1_000_000).contains(seed), (0...60).contains(fps),
              (0...240).contains(redrawEvery ?? 0) else { throw InkError.parameter }
        var open = false, edges = 0
        for c in cmds {
            switch c {
            case .move(let p):
                guard VectorPointAnimation.valid(p) else { throw InkError.path }
                open = true
            case .line(let p):
                guard open && VectorPointAnimation.valid(p) else { throw InkError.path }
                edges += 1
            case .quad(let a, let p):
                guard open && VectorPointAnimation.valid(a) && VectorPointAnimation.valid(p) else { throw InkError.path }
                edges += 1
            case .cubic(let a, let b, let p):
                guard open && VectorPointAnimation.valid(a) && VectorPointAnimation.valid(b) && VectorPointAnimation.valid(p)
                else { throw InkError.path }
                edges += 1
            case .close:
                guard open else { throw InkError.path }
                open = false
            }
        }
        guard edges > 0 else { throw InkError.path }
        var last = -1
        for c in hiddenEdges {
            guard c > last, cmds.indices.contains(c) else { throw InkError.path }
            if case .move = cmds[c] { throw InkError.path }
            last = c
        }
        var prior = -1.0
        last = -1
        for s in stops {
            guard cmds.indices.contains(s.command), cmds[s.command].endPoint != nil else { throw InkError.path }
            if let v=s.segmentWidths {
                guard s.time==nil,(1...8).contains(v.count),v.allSatisfy({(0...512).contains($0)}) else { throw InkError.parameter }
                switch cmds[s.command] { case .line,.quad,.cubic:break; default:throw InkError.path }
            }
            let hex = s.hex.utf8
            guard s.pressure?.valid != false, (0...512).contains(s.width), s.hex.hasPrefix("#"), [7,9].contains(hex.count),
                  hex.dropFirst().allSatisfy({ (48...57).contains($0) || (65...70).contains($0) || (97...102).contains($0) })
            else { throw InkError.parameter }
            if let t = s.time, !(0..<1_000_000).contains(t) { throw InkError.parameter }
            let time = s.time ?? -1
            guard s.command > last || (s.command == last && time - prior >= 1e-7) else { throw InkError.parameter }
            last = s.command; prior = time
        }
        prior = -1
        for k in keys {
            guard (0..<1_000_000).contains(k.time), k.time-prior >= 1e-7, (0...1).contains(k.start),
                  (0...1).contains(k.end), k.start <= k.end, (0...8).contains(k.widthScale),
                  (0...0.95).contains(k.spacing), k.route.perPath || k.spacing == 0 else { throw InkError.parameter }
            prior = k.time
        }
        prior = -1
        for k in brushKeys ?? [] {
            guard (0..<1_000_000).contains(k.time), k.time-prior >= 1e-7,
                  (0...64).contains(k.jitter), (0...1).contains(k.widthNoise),
                  (0...1).contains(k.colorNoise) else { throw InkError.parameter }
            prior = k.time
        }
    }
}

extension Layer {
    /// Commit only a validated candidate. No bounds, pivot, rest-mesh weight,
    /// point animation or source command is rewritten by a brush edit.
    private mutating func changeInk(_ shape: Int, _ change: (inout InkProfile) throws -> Void) throws {
        guard kind == .vector, var value = art, value.shapes.indices.contains(shape) else { throw InkError.shape }
        var profile = value.shapes[shape].ink ?? InkProfile()
        try change(&profile)
        value.shapes[shape].ink = profile == InkProfile() ? nil : profile
        try value.validateInk()
        if value.hasLiquidShapes { _ = try value.resolvingLiquidShapes() }
        art = value
    }

    public mutating func setInkStop(shape: Int, command: Int, width: Double, hex: String, time: Double? = nil) throws {
        try changeInk(shape) { p in
            // A width or RGB edit keeps the pressure link. Authoring a
            // different alpha takes this single point out of the response.
            let previous = p.stops.first { $0.command == command && InkProfile.same($0.time, time) }
            let input = previous?.adjustablePressure
            var keep = input.flatMap { HexColor.parse(hex).a == Double($0.alpha)/255 ? $0 : nil }
            if let previous, previous.hex.prefix(7).uppercased() != hex.prefix(7).uppercased() {
                keep?.pigment = nil // protect a hand-picked RGB, retain pressure opacity
            }
            p.stops.removeAll { $0.command == command && InkProfile.same($0.time, time) }
            p.stops.append(InkStop(command: command, width: width, hex: hex.uppercased(), time: time, pressure:keep, segmentWidths:previous?.segmentWidths))
            p.stops.sort { a, b in
                if a.command != b.command { return a.command < b.command }
                return (a.time ?? -1) < (b.time ?? -1)
            }
        }
    }

    /// Re-evaluate from original samples, never from a quantised previous
    /// alpha. Zero disables modulation without discarding the input samples.
    mutating func setPressureOpacity(shape: Int, strength: Int) throws {
        guard (0...100).contains(strength) else { throw InkError.parameter }
        try changeInk(shape) { p in
            guard let before = p.pressureSummary else { throw InkError.missing }
            for i in p.stops.indices {
                guard var input = p.stops[i].adjustablePressure else { continue }
                input.strength = strength
                p.stops[i].hex = input.applying(to:p.stops[i].hex)
                p.stops[i].pressure = input
            }
            guard let after = p.pressureSummary, after.count == before.count,
                  after.maximum > 0 || after.count < p.stops.count else { throw InkError.parameter }
        }
    }

    /// Absolute, not cumulative. Never touch the alpha spelling (including
    /// an explicit FF), manually coloured points or timed stops.
    mutating func setPressureDrift(shape: Int, drift: InkStop.Drift) throws {
        guard drift.valid else { throw InkError.parameter }
        try changeInk(shape) { p in
            guard let before = p.driftSummary else { throw InkError.missing }
            for i in p.stops.indices {
                let stop = p.stops[i]
                guard var pigment = stop.adjustablePigment, let force = stop.pressure?.force else { continue }
                pigment.drift = drift
                p.stops[i].hex = pigment.rgb(force:force) + String(stop.hex.dropFirst(7))
                p.stops[i].pressure?.pigment = pigment
            }
            guard let after = p.driftSummary, after.drift == drift, after.count == before.count
            else { throw InkError.parameter }
        }
    }

    private enum SwatchError: LocalizedError {
        case unsupported, incomplete, unchanged
        var errorDescription: String? {
            switch self {
            case .unsupported: return "请选择主色来源一致的压感线。共享描边、共享笔刷和已另改基础色的线条不能在这里换色。"
            case .incomplete: return "有路径点缺少基准笔锋，修改主色会把它一起染色。请先补齐，再换主色。"
            case .unchanged: return "主色或整数 HSV 偏移没有变化，保留原稿。"
            }
        }
    }

    /// Preserve manual and timed stops; never detach a shared stroke or
    /// recolour holes in an incomplete pressure drawing via its fallback.
    mutating func setPressureSwatch(shape: Int, choice: InkStop.Swatch) throws {
        guard choice.valid, kind == .vector, var value = art, value.shapes.indices.contains(shape) else {
            throw InkError.parameter
        }
        let original = value.shapes[shape]
        guard original.styleLinks?.stroke == nil, original.styleLinks?.brush == nil,
              let pen = original.strokeHex, original.strokeWidth > 0,
              var ink = original.ink, let before = ink.driftSummary,
              before.originalRGB.uppercased() == pen.uppercased(),
              ink.stops.allSatisfy({ $0.adjustablePigment.map { $0.source.uppercased() == pen.uppercased() } ?? true })
        else { throw SwatchError.unsupported }
        let next = choice.rgb.uppercased()
        switch choice {
        case .full:
            guard let drift = InkStop.Swatch.relative(from:pen,to:next), drift != before.drift
            else { throw SwatchError.unchanged }
            try setPressureDrift(shape:shape,drift:drift)
        case .primary:
            let explicit = Set(ink.stops.filter { $0.time == nil }.map(\.command))
            guard next != pen.uppercased() else { throw SwatchError.unchanged }
            guard original.commands.indices.allSatisfy({
                original.commands[$0].endPoint == nil || explicit.contains($0)
            }) else { throw SwatchError.incomplete }
            let pigment = InkStop.Pigment(source:next,drift:before.drift)
            for i in ink.stops.indices {
                let stop = ink.stops[i]
                guard stop.adjustablePigment != nil, let force = stop.pressure?.force else { continue }
                ink.stops[i].pressure?.pigment = pigment
                ink.stops[i].hex = pigment.rgb(force:force) + String(stop.hex.dropFirst(7))
            }
            guard let after = ink.driftSummary, after.count == before.count, after.drift == before.drift,
                  after.originalRGB == next else { throw InkError.parameter }
            value.shapes[shape].strokeHex = next
            value.shapes[shape].ink = ink
            guard value.shapes[shape].styleLinks == original.styleLinks else { throw InkError.parameter }
            try value.validateInk()
            if value.hasLiquidShapes { _ = try value.resolvingLiquidShapes() }
            art = value
        }
    }

    /// Change only the interior widths at a command without resplitting its authored
    /// quadratic/cubic. Pass nil to return to ordinary endpoint interpolation.
    public mutating func setInkSegmentWidths(shape:Int, command:Int, widths:[Double]?) throws {
        try changeInk(shape) { p in
            guard let j=p.stops.firstIndex(where:{$0.command==command && $0.time==nil}) else { throw InkError.missing }
            p.stops[j].segmentWidths=widths
        }
    }

    public mutating func removeInkStop(shape: Int, command: Int, time: Double? = nil) throws {
        try changeInk(shape) { p in
            guard let i = p.stops.firstIndex(where: { $0.command == command && InkProfile.same($0.time, time) }) else { throw InkError.missing }
            p.stops.remove(at: i)
        }
    }

    public mutating func setInkKey(shape: Int, time: Double, start: Double = 0, end: Double = 1, widthScale: Double = 1,
                                   flow: InkFlow = .serial, stagger: Double = 0) throws {
        try changeInk(shape) { p in
            p.keys.removeAll { InkProfile.same($0.time, time) }
            p.keys.append(InkKey(time: time, start: start, end: end, widthScale: widthScale,
                                 flow: flow == .serial ? nil : flow, stagger: stagger == 0 ? nil : stagger))
            p.keys.sort { $0.time < $1.time }
        }
    }

    public mutating func removeInkKey(shape: Int, time: Double) throws {
        try changeInk(shape) { p in
            guard let i = p.keys.firstIndex(where: { InkProfile.same($0.time, time) }) else { throw InkError.missing }
            p.keys.remove(at: i)
        }
    }

    public mutating func setInkBrush(shape: Int, jitter: Double = 0, widthNoise: Double = 0, colorNoise: Double = 0,
                                     seed: Int = 1, fps: Double = 12) throws {
        try changeInk(shape) { p in
            p.jitter = jitter; p.widthNoise = widthNoise; p.colorNoise = colorNoise; p.seed = seed; p.fps = fps
        }
    }

    public mutating func setInkRedraw(shape: Int, everyFrames: Int?) throws {
        try changeInk(shape) { $0.redrawEvery = everyFrames }
    }

    public mutating func setInkBrushKey(shape: Int, time: Double, jitter: Double, widthNoise: Double, colorNoise: Double) throws {
        try changeInk(shape) { p in
            var keys = p.brushKeys ?? []
            keys.removeAll { InkProfile.same($0.time, time) }
            keys.append(.init(time:time, jitter:jitter, widthNoise:widthNoise, colorNoise:colorNoise))
            keys.sort { $0.time < $1.time }
            p.brushKeys = keys
        }
    }

    public mutating func removeInkBrushKey(shape: Int, time: Double) throws {
        try changeInk(shape) { p in
            guard var keys = p.brushKeys, let i = keys.firstIndex(where: { InkProfile.same($0.time,time) }) else {
                throw InkError.missing
            }
            keys.remove(at: i)
            p.brushKeys = keys.isEmpty ? nil : keys
        }
    }

    public mutating func setInkEdge(shape: Int, command: Int, hidden: Bool) throws {
        guard let source = art, source.shapes.indices.contains(shape),
              source.shapes[shape].commands.indices.contains(command) else { throw InkError.path }
        if case .move = source.shapes[shape].commands[command] { throw InkError.path }
        try changeInk(shape) { p in
            p.hiddenEdges.removeAll { $0 == command }
            if hidden { p.hiddenEdges.append(command); p.hiddenEdges.sort() }
        }
    }

    public mutating func clearInk(shape: Int) throws { try changeInk(shape) { $0 = InkProfile() } }
}

extension VectorArt {
    public var hasInk: Bool { shapes.contains { $0.ink != nil } }
    public var hasAnimatedInk: Bool {
        shapes.contains { shape in
            guard let p = shape.ink else { return false }
            return !p.keys.isEmpty || p.stops.contains { $0.time != nil }
                || p.hasBrushKeys || p.usesTimeNoise || (p.redrawEvery == 0 && p.hasNoise)
        }
    }
    func validateInk() throws {
        var commands = 0, records = 0, interiorWidths = 0
        for i in shapes.indices {
            guard let p = shapes[i].ink else { continue }
            if shapes[i].liquidMode != .clipInk &&
                (shapes[i].liquidMode != .normal || (i+1 < shapes.count && shapes[i+1].liquidMode != .normal)) {
                guard p.stops.isEmpty, !p.hasBrushKeys, !p.hasNoise, p.redrawEvery == nil else { throw InkError.liquid }
                if !shapes[i].plainLiquidStroke {
                    var base = i
                    while base > 0 && shapes[base].liquidMode != .normal { base -= 1 }
                    let hasOutline = shapes[base].liquidHollow == true ||
                        (shapes[base].strokeHex != nil && shapes[base].strokeWidth > 0 && !shapes[base].plainLiquidStroke)
                    guard hasOutline, shapes[i].liquidMode != .clip, p.keys.allSatisfy({ $0.widthScale == 1 }) else {
                        throw InkError.liquid
                    }
                }
            }
            commands += shapes[i].commands.count
            let added=p.stops.reduce(0){$0+($1.segmentWidths?.count ?? 0)}
            interiorWidths += added
            guard interiorWidths<=1024 else { throw InkError.complexity }
            records += p.keys.count + p.stops.count + (p.brushKeys?.count ?? 0) + added
            guard commands <= 4096, records <= 16_384 else { throw InkError.complexity }
            try p.validate(on: shapes[i])
        }
    }
}

extension VectorArt {
    /// Evaluate *after* point keys, bone skinning and liquid contours. The
    /// optional rest path fixes the tessellation schedule across animated frames.
    /// New fill-only strips are ordinary paths, shared by Metal, SVG and stencils.
    public func resolvingInk(at time: Double, rest: VectorArt? = nil) throws -> VectorArt {
        try drawingSlots(at: time, rest: rest).painted
    }

    /// In the HTML player paths retain a stable ID (and gradient, clip and
    /// pressure identities) while <use> nodes change depth. Metal and SVG
    /// consume the exact same permutation directly as a composed drawing.
    struct DrawingSlots {
        var art: VectorArt
        var order: [Int]?
        /// Ink ribbons are filled polygons, unlike ordinary strokes. Remember
        /// which display slots came from ink before flattening and painting.
        /// Keep hidden slots for the HTML player's animated path indices.
        var inkSlots: Set<Int> = []
        // A liquid centreline becomes a fill but remains pen-coloured.
        var liquidPenSlots: Set<Int> = []
        /// Map expanded ink strips and CSG outline slots back to the address
        /// selected by the user. Non-expanded artwork uses the identity map.
        var paintSources: [Int]? = nil
        func fillOnly() -> DrawingSlots {
            var copy = self
            for i in copy.art.shapes.indices {
                copy.art.shapes[i].strokeHex = nil
                if inkSlots.contains(i) { copy.art.shapes[i].opacity = 0 }
            }
            return copy
        }
        var painted: VectorArt {
            guard let order else { return art }
            return VectorArt(shapes: order.map { art.shapes[$0] }, bounds: art.bounds)
        }
    }

    func drawingSlots(at time: Double, rest: VectorArt? = nil, projectRate: Double = 24,
                      motion: ((Vec2) -> Vec2)? = nil) throws -> DrawingSlots {
        guard time.isFinite else { throw InkError.parameter }
        let order = hasStackKeys ? drawOrder(at: time) : nil
        let input = hasRadiusKeys ? samplingRadii(at: time) : self
        var outlines = [Int:[VectorShape]]()
        let source = try input.liquidComposite(at:time,outlines:&outlines,rest:rest,projectRate:projectRate,motion:motion)
        let penSources = hasLiquidShapes ? Set(input.shapes.indices.filter {
            input.shapes[$0].liquidMode != .clipInk && input.shapes[$0].plainLiquidStroke && source.shapes[$0].strokeHex == nil
        }) : Set<Int>()
        guard hasInk || !outlines.isEmpty else { return DrawingSlots(art: source, order: order, liquidPenSlots:penSources) }
        try validateInk()
        let count = source.shapes.reduce(0) { $0 + ($1.ink == nil ? 0 : $1.commands.count) }
        let cap = min(160, 8192 / max(count, 1))
        var result: [VectorShape] = []
        var offsets: [Int] = []
        var inkSlots = Set<Int>(), penSlots = Set<Int>()
        for (i, shape) in source.shapes.enumerated() {
            offsets.append(result.count)
            guard let p = shape.ink else {
                if penSources.contains(i) { penSlots.insert(result.count) }
                result.append(shape)
                if let edges = outlines[i] {
                    inkSlots.formUnion(result.count..<result.count+edges.count)
                    result.append(contentsOf:edges)
                }
                continue
            }
            if Task.isCancelled { throw CancellationError() }
            var fill = shape
            fill.ink = nil; fill.strokeHex = nil
            result.append(fill)
            let original: VectorShape
            if let rest, rest.shapes.indices.contains(i), rest.shapes[i].commands.count == shape.commands.count {
                original = rest.shapes[i]
            } else { original = shape }
            let start = result.count
            if let solid=InkRibbon.Solid(p,on:shape,rest:original,cap:cap),
               let outline=solid.outline(shape) {
                result.append(VectorShape(fillHex:shape.strokeHex ?? "#202531",commands:outline,opacity:shape.opacity))
            } else {
                let tick = p.redrawEvery == 0 ? InkRibbon.movement(shape.commands, transform:motion) : nil
                try InkRibbon(profile:p,time:time,projectRate:projectRate,motionTick:tick)
                    .append(shape,rest:original,cap:cap,to:&result)
            }
            inkSlots.formUnion(start..<result.count)
        }
        offsets.append(result.count)
        let expanded = order.map { slots in slots.flatMap { offsets[$0]..<offsets[$0+1] } }
        var sources = [Int]()
        sources.reserveCapacity(result.count)
        for i in source.shapes.indices {
            sources.append(contentsOf:repeatElement(i,count:offsets[i+1]-offsets[i]))
        }
        // Retained Clip ink can never grow outside the stencil; preserve
        // layer/texture registration even when the entire pen is clipped.
        let onlyClipInk = input.shapes.allSatisfy { $0.ink == nil || $0.liquidMode == .clipInk }
            && input.shapes.contains { $0.liquidMode == .clipInk }
        return DrawingSlots(art: VectorArt(shapes: result, bounds:onlyClipInk ? source.bounds : nil),
                            order:expanded,inkSlots:inkSlots,liquidPenSlots:penSlots,paintSources:sources)
    }
}

private struct InkRibbon {
    let profile: InkProfile
    let time: Double
    let window: InkKey
    let intensity: InkBrushKey
    let salt: UInt64

    /// Hash sampled world-space geometry, not elapsed time or the previous
    /// displayed frame. Scrubbing, reverse playback and render workers agree;
    /// a moving parent changes the field while all stationary frames hold.
    static func movement(_ commands: [PathCommand], transform: ((Vec2) -> Vec2)?) -> UInt64 {
        var h: UInt64 = 0xCBF29CE484222325
        func mix(_ p: Vec2) {
            let q = transform?(p) ?? p
            // Suppress floating point residue at a stationary pose.
            let a = (q.x * 1024).rounded(), b = (q.y * 1024).rounded()
            h = (h ^ (a == 0 ? 0 : a.bitPattern)) &* 0x100000001B3
            h = (h ^ (b == 0 ? 0 : b.bitPattern)) &* 0x100000001B3
        }
        for c in commands {
            switch c {
            case .move(let p), .line(let p): mix(p)
            case .quad(let a,let p): mix(a); mix(p)
            case .cubic(let a,let b,let p): mix(a); mix(b); mix(p)
            case .close: break
            }
        }
        return h
    }

    init(profile: InkProfile, time: Double, projectRate: Double = 24, motionTick: UInt64? = nil) {
        self.profile = profile
        self.time = time
        window = profile.sample(at: time)
        intensity = profile.brush(at: time)
        let tick: UInt64
        let t = min(1_000_000,max(0,time))
        if let motionTick { tick = motionTick }
        else if let frames = profile.redrawEvery, frames > 0 {
            tick = UInt64(floor(t*min(240,max(0,projectRate)) + 1e-8)) / UInt64(frames)
        } else { tick = UInt64(floor(t*profile.fps + 1e-8)) }
        salt = (UInt64(profile.seed) << 32) ^ (tick &* 0xD1B54A32D192ED03)
    }

    /// Stable across launches, source/target devices and random access playback.
    /// Smooth value noise is indexed by rest subdivision, never by visible length.
    func noise(_ index: Int, _ channel: UInt64) -> Double {
        func hash(_ i: Int) -> Double {
            var x = salt &+ (UInt64(i) &* 0x9E3779B97F4A7C15) &+ (channel &* 0xD2B74407B1CE6E93)
            x = (x ^ (x >> 30)) &* 0xBF58476D1CE4E5B9
            x = (x ^ (x >> 27)) &* 0x94D049BB133111EB
            x = x ^ (x >> 31)
            return Double(x >> 11) / 4503599627370496 - 1
        }
        let n = index / 3, u = Double(index % 3) / 3
        return hash(n) + (hash(n+1)-hash(n))*u*u*(3-2*u)
    }

    private struct Sample {
        let center: Vec2
        let radius: Double
        let color: HexColor.RGBA
        let distance: Double
    }
    private struct Piece {
        let a: Sample
        let b: Sample
        let path: Int
        let visible: Bool
    }

    // Shared with the framing proof. The sample lattice belongs to the
    // rest path, including peaks authored partway through an edge.
    static func steps(_ ref:PathCommand,from original:Vec2,to q:Vec2,cap:Int,divisions:Int) throws -> Int {
        let span: Double, minimum: Int
        switch ref {
        case .quad(let c, _):
            span = original.distance(to: c) + c.distance(to: q); minimum = 10
        case .cubic(let a, let b, _):
            span = original.distance(to: a) + a.distance(to: b) + b.distance(to: q); minimum = 16
        default:
            span = original.distance(to: q); minimum = 1
        }
        guard span.isFinite else { throw InkError.path }
        let baseSteps = min(cap, max(minimum, Int(min(Double(cap), ceil(span / 3.5)))))
        // Include every specified peak/tip exactly on the source Bézier, even
        // on a short straight segment with zero-width ends. Additional steps
        // are bounded by the global interiorWidths budget and stay stable on playback.
        return ((baseSteps+divisions-1)/divisions)*divisions
    }

    /// A solid pen with no reveal has one centreline lattice for its
    /// entire exposure. Keep the rest step count and pressure stops,
    /// but measure the length of each newly posed Bézier before
    /// interpolating the pressure. A pinch can split any edge.
    struct Solid {
        private struct Edge {
            var steps=0
            var width:Double?
            var hidden=false
        }
        private let edges:[Edge]
        private let base:Double
        private let capacity:Int

        init?(_ pen:InkProfile,on shape:VectorShape,rest:VectorShape,cap:Int) {
            guard pen.keys.isEmpty,!pen.hasNoise,!pen.hasBrushKeys,
                  shape.commands.count==rest.commands.count,!shape.commands.isEmpty else { return nil }
            let colour=shape.strokeHex ?? "#202531"
            var rows=Array(repeating:Edge(),count:shape.commands.count)
            for stop in pen.stops {
                guard stop.time==nil,stop.segmentWidths==nil,stop.hex==colour,
                      rows.indices.contains(stop.command) else { return nil }
                rows[stop.command].width=stop.width
            }
            for i in pen.hiddenEdges {
                guard rows.indices.contains(i) else { return nil }
                rows[i].hidden=true
            }
            var p=Vec2.zero,origin=Vec2.zero,budget=0
            for (i,command) in rest.commands.enumerated() {
                if case .move(let point)=command { origin=point;p=point;continue }
                let next=command.endPoint ?? origin
                guard let n=try? InkRibbon.steps(command,from:p,to:next,cap:cap,divisions:1),n>0 else { return nil }
                rows[i].steps=n
                if !rows[i].hidden { budget+=n }
                p=next
            }
            base=InkProfile().stop(0,on:shape,at:nil).width
            capacity=budget
            edges=rows
        }

        private struct Span {
            let p:Vec2, q:Vec2, normal:Vec2
            let r:Double, s:Double
            var previous:Vec2?
            var next:Vec2?
        }

        func outline(_ shape:VectorShape) -> [PathCommand]? {
            guard shape.commands.count==edges.count else { return nil }
            var spans=[Span]()
            spans.reserveCapacity(capacity)
            var total=0.0,subpath=0,anchor=0
            var first=Vec2.zero,p=Vec2.zero
            var connected=false
            var points=[Vec2](),distances=[Double]()
            for (i,command) in shape.commands.enumerated() {
                let edge=edges[i],n=edge.steps
                if case .move(let point)=command {
                    guard n==0 else { return nil }
                    first=point;p=point;subpath=i;anchor=i;connected=false
                    continue
                }
                guard n>0 else { return nil }
                let end=command.endPoint ?? first
                points.removeAll(keepingCapacity:true)
                distances.removeAll(keepingCapacity:true)
                points.append(p); distances.append(0)
                for j in 1...n {
                    let v=InkRibbon.curve(command,from:p,to:end,at:Double(j)/Double(n))
                    distances.append(distances[j-1]+points[j-1].distance(to:v))
                    points.append(v)
                }
                let length=distances[n]
                let welded=command.endPoint==nil ||
                    (i+1<edges.count && shape.commands[i+1].endPoint==nil && first.distance(to:end)<1e-7)
                let tail=welded && edge.width==nil ? subpath : i
                if edge.hidden {
                    connected=false
                } else {
                    let a=edges[anchor].width ?? base,b=edges[tail].width ?? base
                    var radius=0.5*a
                    var distance=total
                    for j in 1...n {
                        let u=length>1e-9 ? distances[j]/length : 0
                        let tip=0.5*(a+(b-a)*u),next=total+distances[j]
                        if next>distance+1e-9,next>0,max(radius,tip)>1e-7 {
                            let from=points[j-1],to=points[j]
                            let normal=(to-from).normalized.perpendicular
                            // Preserve the endpoint arithmetic of the
                            // fully open distance window, including t=1.
                            var span=Span(p:from.lerp(to,0),q:from.lerp(to,1),
                                          normal:normal,r:radius,s:radius+(tip-radius))
                            if connected,let last=spans.last?.normal,normal.dot(last) > -0.7 {
                                span.previous=last
                                spans[spans.count-1].next=normal
                            }
                            spans.append(span)
                            connected=true
                        } else { connected=false }
                        radius=tip;distance=next
                    }
                }
                total+=length;p=end;anchor=tail
            }
            var commands=[PathCommand]()
            commands.reserveCapacity(spans.count*5)
            for span in spans {
                let n=span.normal
                let start=(span.previous.map { InkRibbon.offset(n,$0) } ?? n)*span.r
                let end=(span.next.map { InkRibbon.offset(n,$0) } ?? n)*span.s
                InkRibbon.strip(span.p,span.q,start,end,
                                roundStart:span.previous==nil && span.r>1e-7,
                                roundEnd:span.next==nil && span.s>=1e-7,into:&commands)
            }
            return commands
        }
    }

    private static func curve(_ command:PathCommand,from p:Vec2,to end:Vec2,at u:Double) -> Vec2 {
        switch command {
        case .quad(let c,_): return p.lerp(c,u).lerp(c.lerp(end,u),u)
        case .cubic(let a,let b,_):
            let ab=a.lerp(b,u)
            return p.lerp(a,u).lerp(ab,u).lerp(ab.lerp(b.lerp(end,u),u),u)
        default: return p.lerp(end,u)
        }
    }

    private func samples(_ shape: VectorShape, rest: VectorShape, cap: Int) throws -> [Piece] {
        var pieces: [Piece] = []
        let stops = Dictionary(grouping: profile.stops, by: \.command)
        let hidden = Set(profile.hiddenEdges)
        let base = InkProfile().stop(0, on: shape, at: nil)
        func style(_ index: Int) -> InkStop {
            InkProfile.evaluate(stops[index] ?? [], fallback: base, at: time)
        }
        var total = 0.0, subpath = 0, anchor = 0, seam = 0
        var first = Vec2.zero, p = Vec2.zero, original = Vec2.zero, origin = Vec2.zero
        for (i, command) in shape.commands.enumerated() {
            if case .move(let point) = command {
                first = point; p = point; subpath = i; anchor = i; seam = pieces.count
                origin = rest.commands[i].endPoint ?? point; original = origin
                continue
            }
            let end = command.endPoint ?? first, ref = rest.commands[i], q = ref.endPoint ?? origin
            let inner = stops[i]?.first(where:{$0.time == nil})?.segmentWidths ?? []
            let divisions = inner.count+1
            let n=try Self.steps(ref,from:original,to:q,cap:cap,divisions:divisions)
            var points = [p], distances = [0.0]
            for j in 1...n {
                let u = Double(j)/Double(n)
                let v=Self.curve(command,from:p,to:end,at:u)
                distances.append(distances[j-1] + points[j-1].distance(to: v)); points.append(v)
            }
            let length = distances[n]
            // A repeated first anchor in a closed cubic is a welded seam.
            let closes = command.endPoint == nil ||
                (i+1 < shape.commands.count && shape.commands[i+1].endPoint == nil && first.distance(to: end) < 1e-7)
            let tail = closes && stops[i] == nil ? subpath : i
            let a = style(anchor), b = style(tail)
            let ca = HexColor.parse(a.hex), cb = HexColor.parse(b.hex)
            let index = pieces.count
            func sample(_ j: Int) -> Sample {
                let u = length > 1e-9 ? distances[j]/length : 0
                let k = closes && j == n ? seam : index + j
                var pt = points[j]
                if intensity.jitter > 0 { pt += Vec2(noise(k, 1), noise(k, 2)) * intensity.jitter }
                let w:Double
                if inner.isEmpty { w=(a.width+(b.width-a.width)*u)*window.widthScale }
                else {
                    let stride=n/divisions, interval=min(divisions-1,j/stride)
                    let ratio=Double(j-interval*stride)/Double(stride)
                    let lo=interval==0 ? a.width : inner[interval-1]
                    let hi=interval==inner.count ? b.width : inner[interval]
                    w=(lo+(hi-lo)*ratio)*window.widthScale
                }
                let noiseScale = intensity.widthNoise > 0 ? 1+noise(k, 3)*intensity.widthNoise : 1
                func channel(_ a: Double, _ b: Double, _ lane: UInt64) -> Double {
                    let delta = intensity.colorNoise > 0 ? noise(k,lane)*intensity.colorNoise : 0
                    return min(1,max(0,a+(b-a)*u+delta))
                }
                let c = HexColor.RGBA(r: channel(ca.r,cb.r,4), g: channel(ca.g,cb.g,5),
                                      b: channel(ca.b,cb.b,6), a: ca.a+(cb.a-ca.a)*u)
                return Sample(center: pt, radius: 0.5*w*noiseScale, color: c, distance: total + distances[j])
            }
            var previous = sample(0)
            for j in 1...n {
                let next = sample(j)
                let visible = !hidden.contains(i) && next.distance > previous.distance + 1e-9
                    && next.distance > 0 && max(previous.radius,next.radius) > 1e-7
                pieces.append(Piece(a: previous, b: next, path: subpath, visible: visible))
                previous = next
            }
            total += length; p = end; original = q; anchor = tail
        }
        return pieces
    }

    private static func offset(_ a:Vec2,_ b:Vec2) -> Vec2 {
        let mid=(a+b).normalized
        return mid/max(0.6,a.dot(mid))
    }

    private static func strip(_ p:Vec2,_ q:Vec2,_ start:Vec2,_ end:Vec2,roundStart:Bool,
                              roundEnd:Bool,into outline:inout [PathCommand]) {
        outline.append(.move(p+start))
        outline.append(.line(q+end))
        func round(_ center: Vec2, _ radial: Vec2) {
            let tangent = -radial.perpendicular, k = Shapes.kappa
            outline.append(.cubic(c1: center+radial+tangent*k, c2: center+tangent+radial*k, to: center+tangent))
            outline.append(.cubic(c1: center+tangent-radial*k, c2: center-radial+tangent*k, to: center-radial))
        }
        if !roundEnd { outline.append(.line(q-end)) } else { round(q,end) }
        outline.append(.line(p-start))
        if roundStart { round(p,-start) }
        outline.append(.close)
    }

    /// A centreline clipped by distance produces two pressure edges. Shared
    /// vertices use the same miter at joins, with bounded extension at cusps.
    /// Round caps are only emitted at true breaks or moving trim endpoints.
    func append(_ shape: VectorShape, rest: VectorShape, cap: Int, to result: inout [VectorShape]) throws {
        let pieces = try samples(shape, rest: rest, cap: cap)
        let total = pieces.last?.b.distance ?? 0
        var spans: [(path:Int, lower:Double, upper:Double)] = []
        if window.route.perPath {
            for piece in pieces {
                if spans.last?.path == piece.path { spans[spans.count-1].upper = piece.b.distance }
                else { spans.append((piece.path, piece.a.distance, piece.b.distance)) }
            }
        }
        let windows = InkWindows(window,total:total,spans:spans)
        let ink = HexColor.parse(shape.strokeHex ?? "#202531")
        // Reserve the same path slots across frames even when the colour
        // strength goes through zero. HTML and animated stencil IDs are stable.
        let uniform = intensity.colorNoise == 0 && profile.stops.allSatisfy { HexColor.parse($0.hex) == ink }
        let reserve = uniform && profile.brushKeys?.contains(where: { $0.colorNoise > 0 }) == true
        var united: [PathCommand] = []
        func visible(_ i: Int, path: Int) -> Bool {
            guard pieces.indices.contains(i) else { return false }
            let d = pieces[i]
            let span = windows[path]
            return d.path == path && d.visible && d.b.distance > span.lowerBound && d.a.distance < span.upperBound
        }
        func normal(_ i: Int) -> Vec2 {
            (pieces[i].b.center - pieces[i].a.center).normalized.perpendicular
        }
        for (i, piece) in pieces.enumerated() {
            let a = piece.a, b = piece.b
            var outline: [PathCommand] = []
            let span = windows[piece.path], lower = span.lowerBound, upper = span.upperBound
            if upper > lower && visible(i, path: piece.path) {
                let d = b.distance-a.distance
                let u = max(0, (lower-a.distance)/d), v = min(1, (upper-a.distance)/d)
                var p = a.center.lerp(b.center,u)
                let q = a.center.lerp(b.center,v)
                let r = a.radius + (b.radius-a.radius)*u, s = a.radius + (b.radius-a.radius)*v
                let n = normal(i)
                let left = u <= 0 && visible(i-1, path: piece.path) && n.dot(normal(i-1)) > -0.7
                let right = v >= 1 && visible(i+1, path: piece.path) && n.dot(normal(i+1)) > -0.7
                let start = (left ? Self.offset(n, normal(i-1)) : n) * r
                let end = (right ? Self.offset(n, normal(i+1)) : n) * s
                // Overlap the anti-aliased edge of adjacent opaque colour
                // patches. Uniform pressure paths instead use one winding fill.
                if left && !uniform && min(a.color.a,b.color.a)*shape.opacity >= 0.999 {
                    p += n.perpendicular * min(0.9, (p-q).length*0.45)
                }
                Self.strip(p,q,start,end,roundStart:!left && r>1e-7,
                           roundEnd:!right && s>=1e-7,into:&outline)
            }
            if uniform { united.append(contentsOf: outline) }
            else {
                let x = a.color, y = b.color
                let hex = HexColor.format(r: (x.r+y.r)*0.5, g: (x.g+y.g)*0.5, b: (x.b+y.b)*0.5, a: (x.a+y.a)*0.5)
                result.append(VectorShape(fillHex: hex, commands: outline, opacity: shape.opacity))
            }
        }
        if uniform {
            result.append(VectorShape(fillHex: shape.strokeHex ?? "#202531", commands: united, opacity: shape.opacity))
            if reserve && pieces.count > 1 {
                let placeholder = VectorShape(fillHex: shape.strokeHex ?? "#202531", commands: [], opacity: shape.opacity)
                result.append(contentsOf: repeatElement(placeholder, count: pieces.count-1))
            }
        }
    }
}

// MARK: - Curve deformation (applied to rendered paths, never to saved topology)

enum CurverError: LocalizedError {
    case layer, controls, topology, time, index, owned, image, binding, complexity, sharing, lastSharedKey, axisKey
    var errorDescription: String? {
        switch self {
        case .layer: return "请选择有内容的矢量层或图片层。"
        case .controls: return "需 2 至 16 个控制点，宽度为 0.05 至 8 倍；绑定轴及控制线不可退化为一点。"
        case .topology: return "已绑定的控制点数量不能变更，请新建曲线。"
        case .time: return "时间超出片长、关键帧重复或未找到该帧。"
        case .index: return "曲线序号错误，每层最多 \(CurverTrack.capacity) 条。"
        case .owned: return "请先解除工程引用、独立三维投影或移除关节补片，再编辑曲线。"
        case .image: return "图片需要有效素材，且不能同时作为其他层的蒙版。"
        case .binding: return "控制点绑定了不存在的骨骼。"
        case .sharing: return "曲线共享需 2 至 32 个不同的本地画稿层，每层仅一条同组曲线。请先解除共享再单独移时。"
        case .axisKey: return "原轴动画要求 3–16 个向前排列的点，首尾与绑定轴相同，切线倍率 0.05–2，不能折返。原轴帧存在时不能直接重绑静轴。"
        case .lastSharedKey: return "这是共享曲线仅存的一帧。请先解除共享，或明确移除本层曲线或整组。"
        case .complexity: return "曲线变形超出安全范围，请拆分图层、减少关键帧或缩小变形幅度。"
        }
    }
}

struct CurverKey: Codable, Hashable {
    var time: Double
    var controls: [Vec2]
    var widths: [Double]
    var easing: Easing
    var hold: Bool
    var curveWindow: Vec2?
}

/// Independent signed poses on top of the ordinary timeline. Deltas are
/// measured before point bones, and widths are factors, not absolute values.
struct CurverDialStop: Codable, Hashable, DialStop {
    var angle: Double
    var offsets: [Vec2]
    var factors: [Double]
    var easing: Easing
}

struct CurverDial: Codable, Hashable {
    var driver: UUID
    var stops: [CurverDialStop]
}

/// Independent animated source geometry. A point's third value scales the
/// length of its Hermite tangent; it is not the drawing's thickness.
struct CurverAxisKey: Codable, Hashable {
    var time:Double
    var points:[Vec2]
    var tensions:[Double]
    var easing:Easing
    var hold:Bool
    var curveWindow:Vec2?

    func valid(start:Vec2,end:Vec2,count:Int) -> Bool {
        guard (3...16).contains(count), points.count == count, tensions.count == count,
              points.first == start, points.last == end, points.allSatisfy(VectorPointAnimation.valid),
              tensions.allSatisfy({ (0.05...2).contains($0) }),
              [.linear,.easeIn,.easeOut,.easeInOut].contains(easing),
              easing.valid(window:curveWindow) else { return false }
        // Each segment advances along the same chord. The convex constraint
        // also holds *between* keys; non-monotone easing is deliberately absent.
        let x = (end-start).normalized
        for i in 1..<count {
            let d = points[i]-points[i-1], u = d.dot(x)
            guard u > 0.02, abs(d.dot(x.perpendicular)) < 10*u else { return false }
        }
        return true
    }
}

struct CurverTrack: Codable, Hashable {
    /// Each layer may carry up to 16 bendable curves (raised from 5).
    static let capacity = 16
    var start: Vec2
    var end: Vec2
    var compress: Bool
    /// Zero is full layer; otherwise use a smooth capsule around the bind axis.
    var radius: Double
    var bones: [UUID?]
    var keys: [CurverKey]
    /// Nil retains the legacy straight-axis math and file representation.
    var restPath: [Vec2]?
    var dials: [CurverDial]?
    // A shared source is a value replicated at its insertion point on each
    // layer. All values with this ID must be identical. Renderers (including
    // older ones) therefore never dereference a remote or hidden layer.
    var sharedID: UUID?
    static let maxSharedLayers = 32
    var axisKeys:[CurverAxisKey]?

    func sourceAxis(at t:Double) -> CurverAxisKey? {
        guard t.isFinite, let list = axisKeys, let a = list.first, let z = list.last else { return nil }
        if t <= a.time { return a }
        if t.nextUp >= z.time { return z }
        var lo = 0, hi = list.count-1
        while hi-lo > 1 {
            let i = (lo+hi)/2
            if list[i].time <= t.nextUp { lo = i } else { hi = i }
        }
        let l = list[lo], r = list[hi]
        if l.hold || l.time >= r.time { return l }
        let u = l.easing.phase(max(0,min(1,(t-l.time)/(r.time-l.time))),within:l.curveWindow)
        var key = l
        key.time = t
        key.points = zip(l.points,r.points).map { $0.lerp($1,u) }
        key.tensions = zip(l.tensions,r.tensions).map { $0+($1-$0)*u }
        return key
    }

    var neutralAxis:CurverAxisKey {
        let count = keys.first?.controls.count ?? 0
        // end can be 0.1 and start 10000. Computing start+(end-start)*1
        // does not round-trip; bind endpoints are exact structural identities.
        let points = restPath ?? (0..<count).map { i -> Vec2 in
            if i == 0 { return start }
            if i == count-1 { return end }
            return start.lerp(end,Double(i)/Double(max(1,count-1)))
        }
        return CurverAxisKey(time:0,points:points,tensions:Array(repeating:1,count:count),easing:.linear,hold:false)
    }

    static func validRest(_ pts: [Vec2], start: Vec2, end: Vec2, count: Int) -> Bool {
        guard pts.count == count, (3...16).contains(count), pts.first == start, pts.last == end,
              pts.allSatisfy(VectorPointAnimation.valid) else { return false }
        // Reject ambiguous branches: consecutive reversals, crossed spans,
        // non-adjacent spans which touch, and zero-length chords.
        for i in 1..<count {
            let a = pts[i-1], b = pts[i], u = b-a
            guard u.length > 0.01 else { return false }
            if i > 1, u.normalized.dot((a - pts[i-2]).normalized) < -0.995 { return false }
            for j in 1..<max(1,i-1) {
                let c = pts[j-1], d = pts[j], v = d-c
                if min(a.distanceToSegment(c,d), b.distanceToSegment(c,d),
                       c.distanceToSegment(a,b), d.distanceToSegment(a,b)) < 0.01 { return false }
                if (c-a).dot(u.perpendicular) * (d-a).dot(u.perpendicular) < 0 &&
                    (a-c).dot(v.perpendicular) * (b-c).dot(v.perpendicular) < 0 { return false }
            }
        }
        return true
    }

    func resolved(_ source: CurverKey, rotations: [UUID: Double]) -> CurverKey {
        guard let dials else { return source }
        var result = source
        for dial in dials {
            guard let angle = rotations[dial.driver] else { continue }
            var gain = Array(repeating: 1.0, count: source.controls.count)
            dial.stops.sampleDial(at: angle) { stop, amount in
                guard source.controls.count == stop.offsets.count, gain.count == stop.factors.count else { return }
                for i in gain.indices {
                    result.controls[i] += stop.offsets[i] * amount
                    gain[i] += (stop.factors[i] - 1) * amount
                }
            }
            for i in result.widths.indices where gain.indices.contains(i) { result.widths[i] *= gain[i] }
        }
        result.widths = result.widths.map { max(0.05,min(8,$0)) }
        return result
    }


    func validate(boneIDs: Set<UUID>) throws {
        guard VectorPointAnimation.valid(start), VectorPointAnimation.valid(end), start.distance(to: end) > 0.01,
              (0...100_000).contains(radius), let count = keys.first?.controls.count,
              (2...16).contains(count), bones.isEmpty || bones.count == count else { throw CurverError.controls }
        guard keys.count <= 4096 else { throw CurverError.complexity }
        if let restPath, !Self.validRest(restPath,start:start,end:end,count:count) { throw CurverError.topology }
        if let axisKeys {
            guard (1...4096).contains(axisKeys.count) else { throw CurverError.complexity }
            var last = -1.0
            for key in axisKeys {
                guard (0..<1e6).contains(key.time), key.time-last >= 1e-7,
                      key.valid(start:start,end:end,count:count) else { throw CurverError.axisKey }
                last = key.time
            }
        }
        if let dials {
            guard (1...8).contains(dials.count) else { throw CurverError.complexity }
            var ids = Set<UUID>()
            for dial in dials {
                guard boneIDs.contains(dial.driver), ids.insert(dial.driver).inserted else { throw CurverError.binding }
                try dial.stops.validateDial()
                for stop in dial.stops {
                    guard stop.offsets.count == count, stop.factors.count == count,
                          stop.offsets.allSatisfy({ abs($0.x) <= 16384 && abs($0.y) <= 16384 }),
                          stop.factors.allSatisfy({ (0.05...8).contains($0) }),
                          [.linear,.easeIn,.easeOut,.easeInOut].contains(stop.easing)
                    else { throw CurverError.controls }
                }
            }
        }
        guard bones.compactMap({ $0 }).allSatisfy(boneIDs.contains) else { throw CurverError.binding }
        var previous = -1.0
        for key in keys {
            guard key.time.isFinite, key.time >= 0, key.time < 1e6, key.time - previous >= 1e-7,
                  key.easing.valid(window: key.curveWindow) else {
                throw CurverError.time
            }
            previous = key.time
            guard key.controls.count == count, key.widths.count == count,
                  key.controls.allSatisfy(VectorPointAnimation.valid),
                  key.widths.allSatisfy({ (0.05...8).contains($0) }),
                  key.controls.contains(where: { $0.distance(to: key.controls[0]) > 0.01 })
            else { throw CurverError.controls }
        }
    }

    func sample(at time: Double) -> CurverKey? {
        guard time.isFinite, let a = keys.first, let z = keys.last else { return nil }
        if time <= a.time { return a }
        if time.nextUp >= z.time { return z }
        var lo = 0, hi = keys.count - 1
        while hi - lo > 1 {
            let i = (lo + hi) / 2
            if keys[i].time <= time.nextUp { lo = i } else { hi = i }
        }
        let l = keys[lo], r = keys[hi]
        guard !l.hold, l.time < r.time else { return l }
        let u = l.easing.phase(max(0, min(1, (time - l.time) / (r.time - l.time))), within: l.curveWindow)
        var out = l
        out.time = time
        out.controls = zip(l.controls, r.controls).map { $0.lerp($1, u) }
        out.widths = zip(l.widths, r.widths).map { max(0.05, min(8, $0 + ($1 - $0) * u)) }
        return out
    }
}

extension Layer {
    /// All downstream consumers must sample the same nonlinear deformation stack.
    var hasCurvers: Bool { curvers?.isEmpty == false || warpCage != nil || pathFollow?.bend == true }
    var curverBoneIDs: [UUID] {
        let controls = curvers?.flatMap { $0.bones.compactMap { $0 } } ?? []
        let drivers = curvers?.flatMap { $0.dials?.map(\.driver) ?? [] } ?? []
        return controls + drivers + (warpCage?.bones.compactMap { $0 } ?? [])
    }
    var rigDriverIDs: [UUID] {
        var driven = hasCurvers ? boundBoneIDs + curverBoneIDs : boundBoneIDs
        if let smartShapes { driven += smartShapes.map(\.driver) }
        if let smartChannels { driven += smartChannels.map(\.driver) }
        return stageLane?.root.map { driven + [$0] } ?? driven
    }

    mutating func mapCurverBones(sharing: [UUID:UUID]? = nil, _ map: (UUID) -> UUID?) {
        smartChannels = SmartChannelTrack.remap(smartChannels, map)
        if let tracks = smartShapes {
            let next = tracks.compactMap { value -> SmartShapeTrack? in
                guard let id = map(value.driver) else { return nil }
                var copy = value; copy.driver = id
                return copy
            }
            smartShapes = next.isEmpty ? nil : next
        }
        if var cage = warpCage {
            cage.bones = cage.bones.map { $0.flatMap(map) }
            warpCage = cage
        }
        guard var list = curvers else { return }
        for i in list.indices {
            // Remapping a subset or importing a linked snapshot must never
            // join it to the old document's editable sharing group.
            if let sharing { list[i].sharedID = list[i].sharedID.flatMap { sharing[$0] } }
            list[i].bones = list[i].bones.map { $0.flatMap(map) }
            if let dials = list[i].dials {
                let mapped = dials.compactMap { item -> CurverDial? in
                    guard let driver = map(item.driver) else { return nil }
                    return CurverDial(driver:driver,stops:item.stops)
                }
                list[i].dials = mapped.isEmpty ? nil : mapped
            }
        }
        curvers = list
    }

    func validateCurvers(bones: Set<UUID>) throws {
        if let cage = warpCage {
            try cage.validate(boneIDs:bones)
            guard jointPatch == nil, kind != .image || bounds == cage.bounds else { throw WarpCageError.dimensions }
        }
        let list = curvers ?? []
        guard list.count <= CurverTrack.capacity, curvers == nil || !list.isEmpty else { throw CurverError.index }
        switch kind {
        case .vector:
            guard let source = art, !source.isEmpty else { throw CurverError.layer }
            guard source.shapes.count <= 8192, source.shapes.reduce(0, { $0 + $1.commands.count }) <= 50_000
            else { throw CurverError.complexity }
        case .image:
            guard assetID != nil, !bounds.isEmpty, VectorPointAnimation.valid(Vec2(bounds.minX, bounds.minY)),
                  VectorPointAnimation.valid(Vec2(bounds.maxX, bounds.maxY)) else { throw CurverError.image }
        case .text:
            guard pathFollow?.bend == true, list.isEmpty, warpCage == nil, !bounds.isEmpty,
                  VectorPointAnimation.valid(Vec2(bounds.minX, bounds.minY)),
                  VectorPointAnimation.valid(Vec2(bounds.maxX, bounds.maxY)) else { throw CurverError.layer }
        default: throw CurverError.layer
        }
        for curve in list { try curve.validate(boneIDs: bones) }
    }
}

extension Project {
    // Layer order and curve index are not identities. Each receiver keeps its
    // own transform, source artwork, mesh, other curves and stack position.
    func sharedCurverSlots(_ id:UUID) -> [(layer:Int, curve:Int)] {
        var out = [(layer:Int, curve:Int)]()
        for i in layers.indices {
            for (k,track) in (layers[i].curvers ?? []).enumerated() where track.sharedID == id {
                out.append((i,k))
            }
        }
        return out
    }

    static func freshCurverGroups(_ layers:[Layer]) -> [UUID:UUID] {
        var counts = [UUID:Int]()
        for l in layers {
            for id in (l.curvers ?? []).compactMap(\.sharedID) { counts[id,default:0] += 1 }
        }
        return counts.filter { $0.value > 1 }.mapValues { _ in UUID() }
    }

    func validateSharedCurvers() throws {
        var sources = [UUID:CurverTrack](), counts = [UUID:Int]()
        var managed: Set<UUID>?
        for layer in layers {
            var here = Set<UUID>()
            for curve in layer.curvers ?? [] {
                guard let id = curve.sharedID else { continue }
                if managed == nil { managed = Set(linkedSceneList.flatMap { $0.layers.values }) }
                guard managed?.contains(layer.id) != true, here.insert(id).inserted,
                      sources[id] == nil || sources[id] == curve else { throw CurverError.sharing }
                sources[id] = curve
                counts[id,default:0] += 1
                guard counts[id,default:0] <= CurverTrack.maxSharedLayers else { throw CurverError.sharing }
            }
        }
        guard !counts.values.contains(1) else { throw CurverError.sharing }
    }

    mutating func localizeLastCurver(_ group:UUID) {
        let slots = sharedCurverSlots(group)
        if slots.count == 1, let only = slots.first { layers[only.layer].curvers?[only.curve].sharedID = nil }
    }
}

/// Arc-length lookup over cubic Hermite pieces through the actual controls.
/// Chord-limited tangents avoid long loops next to a short neighbouring span.
struct CurverSpline {
    private struct Knot {
        let p: Vec2
        let tangent: Vec2
        let width: Double
        let distance: Double
    }
    private struct Block {
        let range: Range<Int>
        let minX, minY, maxX, maxY: Double
        init(_ path:[Knot], _ range:Range<Int>) {
            self.range = range
            let points = path[(range.lowerBound-1)..<range.upperBound]
            minX = points.map(\.p.x).min() ?? 0; maxX = points.map(\.p.x).max() ?? 0
            minY = points.map(\.p.y).min() ?? 0; maxY = points.map(\.p.y).max() ?? 0
        }
        func distanceSquared(_ p:Vec2) -> Double {
            let x = max(0,minX-p.x,p.x-maxX), y = max(0,minY-p.y,p.y-maxY)
            return x*x + y*y
        }
    }
    private let knots: [Knot]
    private let rest: [Knot]
    private let blocks: [Block]
    private let start: Vec2
    private let end: Vec2
    private let radius: Double
    private let compress: Bool
    private let direction: Vec2
    private let length: Double
    private(set) var identity = false
    private(set) var resolution: Double
    var path: [Vec2] { knots.map(\.p) }
    var bindPath: [Vec2] { rest.isEmpty ? [start,end] : rest.map(\.p) }

    init?(_ track: CurverTrack, pose: Pose) {
        guard let base = track.sample(at: pose.time), (2...16).contains(base.controls.count),
              base.controls.count == base.widths.count else { return nil }
        let key = track.resolved(base,rotations:pose.dialRotations)
        var pts = key.controls
        for (i, bone) in track.bones.enumerated() where pts.indices.contains(i) {
            if let bone { pts[i] = pose.skinMatrix(forBone: bone).apply(pts[i]) }
        }
        guard pts.allSatisfy(VectorPointAnimation.valid) else { return nil }
        let n = pts.count - 1
        let a = track.start, b = track.end
        guard a.distance(to:b) > 0.01 else { return nil }
        start = a; end = b
        direction = (b - a).normalized
        compress = track.compress; radius = track.radius
        let axis: [Vec2]
        let sourceKey = track.sourceAxis(at:pose.time)
        // A neutral key must reproduce the original mapping exactly, including
        // the straight fast path and its out-of-range extension.
        let neutral = sourceKey.map { $0.points == track.neutralAxis.points && $0.tensions.allSatisfy({ $0 == 1 }) } ?? true
        let shape = neutral ? nil : sourceKey?.tensions
        if let path = (neutral ? track.restPath : sourceKey?.points) {
            guard CurverTrack.validRest(path,start:a,end:b,count:pts.count) else { return nil }
            axis = path
            guard shape == nil || shape?.count == path.count else { return nil }
            let source = Self.samples(path,widths:Array(repeating:1,count:path.count),direction:direction,weights:shape)
            rest = source
            length = source.last?.distance ?? 0
            blocks = stride(from:1,to:source.count,by:16).map { i in
                Block(source,i..<min(source.count,i+16))
            }
        } else {
            axis = pts.indices.map { a.lerp(b,Double($0)/Double(n)) }
            rest = []; blocks = []; length = a.distance(to:b)
        }
        guard length > 0.01 else { return nil }
        resolution = max(0.25, min(radius == 0 ? length : radius, length / Double(n)) / 2)
        identity = shape == nil && pts.indices.allSatisfy { pts[$0].distance(to:axis[$0]) < 1e-8 && abs(key.widths[$0]-1) < 1e-9 }
        knots = Self.samples(pts,widths:key.widths,direction:direction)
    }

    private static func samples(_ pts:[Vec2], widths:[Double], direction:Vec2, weights:[Double]? = nil) -> [Knot] {
        var knots = [Knot]()
        let n = pts.count-1
        var tangents = pts.indices.map { i -> Vec2 in
            if i == 0 { return pts[1] - pts[0] }
            if i == n { return pts[n] - pts[n-1] }
            let x = pts[i] - pts[i-1], y = pts[i+1] - pts[i]
            let d = min(x.length, y.length)
            return (x.normalized + y.normalized) * (d * 0.5)
        }
        if let weights {
            // Component-wise Hermite monotonicity on the bind axis leaves
            // inverse dragging with one ordered chart, even at a steep bend.
            for i in tangents.indices {
                let t = tangents[i]*weights[i]
                let left = i > 0 ? (pts[i]-pts[i-1]).dot(direction) : Double.infinity
                let right = i < n ? (pts[i+1]-pts[i]).dot(direction) : Double.infinity
                let maxAlong = 2.95*min(left,right)
                let projected = t.dot(direction)
                tangents[i] = projected > maxAlong ? t*(maxAlong/projected) : t
            }
        }
        var distance = 0.0
        for i in 0..<n {
            let p = pts[i], q = pts[i+1], u = tangents[i], v = tangents[i+1]
            let b2 = (q - p) * 3 - u * 2 - v
            let b3 = (p - q) * 2 + u + v
            for k in (i == 0 ? 0 : 1)...32 {
                let t = Double(k) / 32
                let point = p + (u + (b2 + b3 * t) * t) * t
                if let last = knots.last {
                    let span = point.distance(to: last.p)
                    if span < 1e-9 { continue }
                    distance += span
                }
                var dir = (u + b2 * (2 * t) + b3 * (3 * t * t)).normalized
                if dir.length < 0.5 { dir = (q - p).normalized }
                if dir.length < 0.5 { dir = knots.last?.tangent ?? direction }
                let width = widths[i] + t * (widths[i+1] - widths[i])
                knots.append(Knot(p: point, tangent: dir, width: width, distance: distance))
            }
        }
        // A bone pair may momentarily coincide during rotation. Use a stable
        // tangent at zero length rather than losing the entire frame.
        if knots.count == 1, let first = knots.first {
            knots.append(Knot(p: first.p + direction * 1e-7, tangent: direction, width: first.width, distance: 1e-7))
        }
        return knots
    }

    /// Preserve the tangential residual of the chord projection. This makes
    /// rigid transfers exact even just off the curve. Width changes affect
    /// only the normal, and the two end tangents extend beyond the bind span.
    private func location(_ p: Vec2) -> (s:Double, tangent:Double, normal:Double, distance:Double) {
        if rest.isEmpty {
            let delta = p-start
            return (delta.dot(direction),0,delta.dot(direction.perpendicular),
                    radius > 0 ? p.distanceToSegment(start,end) : 0)
        }
        var minimum = Double.infinity, index = 1, t = 0.0
        for block in blocks where block.distanceSquared(p) <= minimum {
            for i in block.range {
                let x = rest[i-1].p, edge = rest[i].p-x
                let value = min(1,max(0,(p-x).dot(edge)/edge.dot(edge)))
                let delta = p - (x+edge*value)
                let d = delta.dot(delta)
                if d < minimum { minimum = d; index = i; t = value }
            }
        }
        // A projection purely onto straight chords jumps between adjacent
        // chords on the inside of a bend. Find the zero of the smoothly
        // interpolated tangent distance in that local chart. Retaining the
        // residual below also keeps rigid motion exact at endpoints.
        func side(_ i:Int) -> Double { (p-rest[i].p).dot(rest[i].tangent) }
        for _ in 0..<4 {
            if index > 1, side(index-1) < 0 { index -= 1; t = 1 }
            else if index+1 < rest.count, side(index) > 0 { index += 1; t = 0 }
            else { break }
        }
        let a = rest[index-1], b = rest[index]
        if side(index-1) >= 0 && side(index) <= 0 {
            let span = b.p-a.p, dt = b.tangent-a.tangent
            for _ in 0..<5 {
                let q = p-a.p-span*t, dir = a.tangent+dt*t
                let residual = q.dot(dir)
                let derivative = q.dot(dt)-span.dot(dir)
                guard abs(residual) > 1e-12, abs(derivative) > 1e-12 else { break }
                t = max(0,min(1,t-residual/derivative))
            }
        }
        let dir = a.tangent.lerp(b.tangent,t).normalized
        let delta = p - a.p.lerp(b.p,t)
        let along = delta.dot(dir), normal = delta.dot(dir.perpendicular)
        let s = a.distance + (b.distance - a.distance)*t
        if (s <= 1e-10 && along < 0) || (s >= length-1e-10 && along > 0) {
            return (s+along,0,normal,minimum.squareRoot())
        }
        return (s,along,normal,minimum.squareRoot())
    }

    func apply(_ p: Vec2) -> Vec2 {
        if identity { return p }
        let v = location(p)
        let weight: Double
        if radius > 0 {
            let a = max(0, 1 - v.distance / radius)
            if a <= 0 { return p }
            weight = a * a * (3 - 2 * a)
        } else { weight = 1 }
        let last = knots[knots.count - 1]
        let s = compress ? v.s * last.distance / length : v.s
        let value: Vec2
        if s <= 0 || s >= last.distance {
            let k = s <= 0 ? knots[0] : last
            value = k.p + k.tangent * (s - k.distance + v.tangent) + k.tangent.perpendicular * (v.normal * k.width)
        } else {
            var l = 0, h = knots.count - 1
            while h - l > 1 {
                let m = (h + l) / 2
                if knots[m].distance < s { l = m } else { h = m }
            }
            let a = knots[l], b = knots[h], u = (s - a.distance) / (b.distance - a.distance)
            let mix = a.tangent.lerp(b.tangent, u).normalized
            let tangent = mix.length > 0.5 ? mix : a.tangent
            value = a.p.lerp(b.p, u) + tangent * v.tangent + tangent.perpendicular * (v.normal * (a.width + (b.width-a.width) * u))
        }
        return p.lerp(value, weight)
    }
}

struct CurverField {
    let splines: [CurverSpline]
    let cage: WarpCageField?
    let pathBend: PathBend?
    var isIdentity: Bool { splines.isEmpty && cage?.identity != false && pathBend == nil }
    init(layer: Layer, pose: Pose) throws {
        cage = try layer.warpCage.map { try WarpCageField($0,pose:pose) }
        pathBend = layer.pathFollow?.bend == true ? pose.pathBends[layer.id] : nil
        let tracks = layer.curvers ?? []
        guard tracks.count <= CurverTrack.capacity else { throw CurverError.index }
        splines = try tracks.compactMap { track -> CurverSpline? in
            guard let curve = CurverSpline(track, pose: pose) else { throw CurverError.controls }
            return curve.identity ? nil : curve
        }
    }
    func apply(_ p: Vec2) -> Vec2 {
        let result = splines.reduce(cage?.apply(p) ?? p) { $1.apply($0) }
        return pathBend?.apply(result) ?? result
    }

    /// Local inverse branch around the contacted source anchor. A fold or
    /// singularity refuses the drag instead of jumping to another limb.
    func inverse(_ value: Vec2, near seed: Vec2) -> Vec2? {
        if isIdentity { return value }
        if splines.isEmpty, pathBend == nil, let source = cage?.inverse(value) { return source }
        var p = seed
        for _ in 0..<12 {
            let q = apply(p), delta = value - q
            if delta.length < 0.00001 { return p }
            let dx = (apply(p + Vec2(0.001,0)) - q) * 1000
            let dy = (apply(p + Vec2(0,0.001)) - q) * 1000
            let det = dx.x * dy.y - dx.y * dy.x
            guard abs(det) > 1e-7 else { return nil }
            let update = Vec2(delta.x * dy.y - delta.y * dy.x, dx.x * delta.y - dx.y * delta.x) / det
            guard update.length <= max(64, delta.length * 8), VectorPointAnimation.valid(p + update) else { return nil }
            p += update
        }
        return nil
    }
}

extension CurverField {
    /// Flatten in the warped domain, not just at the original anchors: a
    /// rectangle has two horizontal edges and still needs to bend smoothly.
    /// Subdivision sees quarter points too, so an S-curve is not mistaken for
    /// a straight line just because its midpoint crosses the chord.
    func art(_ source: VectorArt) throws -> VectorArt {
        guard !isIdentity else { return source }
        let maxSpan = min(splines.map(\.resolution).min() ?? 100, cage?.resolution ?? 100, pathBend?.resolution ?? 100)
        var remaining = 131_072
        var out = source.shapes
        for s in out.indices {
            var path = [PathCommand](), cursor = Vec2.zero, start = Vec2.zero
            var open = false
            func point(_ p: Vec2) throws -> Vec2 {
                let value = apply(p)
                guard VectorPointAnimation.valid(value) else { throw CurverError.complexity }
                return value
            }
            func segment(_ p: Vec2, _ c1: Vec2, _ c2: Vec2, _ q: Vec2,
                         _ a: Vec2, _ b: Vec2, _ depth: Int) throws {
                guard remaining > 0 else { throw CurverError.complexity }
                let left = p.lerp(c1, 0.5), mid = c1.lerp(c2, 0.5), right = c2.lerp(q, 0.5)
                let l = left.lerp(mid, 0.5), r = mid.lerp(right, 0.5), m = l.lerp(r, 0.5)
                let v = try point(m)
                var recurse = p.distance(to: q) > maxSpan || v.distanceToSegment(a,b) > 0.18
                if !recurse {
                    let t = try point((p + (left + l) * 3 + m) / 8)
                    let u = try point((m + (r + right) * 3 + q) / 8)
                    recurse = t.distanceToSegment(a,b) > 0.18 || u.distanceToSegment(a,b) > 0.18
                }
                if recurse && depth < 11 {
                    try segment(p,left,l,m,a,v,depth+1)
                    try segment(m,r,right,q,v,b,depth+1)
                } else {
                    remaining -= 1; path.append(.line(b))
                }
            }
            func line(_ q: Vec2) throws {
                if cursor != q {
                    try segment(cursor, cursor.lerp(q,1.0/3.0), cursor.lerp(q,2.0/3.0), q, point(cursor), point(q), 0)
                }
            }
            for command in out[s].commands {
                guard remaining > 0 else { throw CurverError.complexity }
                switch command {
                case .move(let p):
                    remaining -= 1; start = p; cursor = p; open = true; path.append(.move(try point(p)))
                case .line(let p):
                    guard open else { throw CurverError.layer }
                    try line(p); cursor = p
                case .quad(let c, let p):
                    guard open else { throw CurverError.layer }
                    try segment(cursor,cursor.lerp(c,2.0/3.0),p.lerp(c,2.0/3.0),p,point(cursor),point(p),0)
                    cursor = p
                case .cubic(let c1, let c2, let p):
                    guard open else { throw CurverError.layer }
                    try segment(cursor,c1,c2,p,point(cursor),point(p),0); cursor = p
                case .close:
                    guard open else { throw CurverError.layer }
                    try line(start); path.append(.close); cursor = start; open = false; remaining -= 1
                }
            }
            out[s].commands = path
        }
        return VectorArt(shapes: out)
    }
}

extension VectorPointPose {
    /// One source of truth for native textures, animated HTML/SVG, still
    /// delivery and stencils. Ink sampling uses original edge indices before
    /// the adaptive tessellation adds any points.
    func renderedArt(layer: Layer, pose: Pose, excludingStrokes: Bool = false) throws -> VectorArt {
        let drawing = try renderedSlots(layer: layer, pose: pose)
        return (excludingStrokes ? drawing.fillOnly() : drawing).painted
    }

    func renderedSlots(layer: Layer, pose: Pose) throws -> VectorArt.DrawingSlots {
        var surface=paintSurface
        if layer.hasPointKeys,!layer.hasCurvers,!layer.hasSmartPaint,
           pose.switchDrawings[layer.id]==nil,let rest=layer.art,
           rest.shapes.count==posed.shapes.count,rest.shapes.contains(where:{ $0.motionShade != nil }),
           let stage=LiveCloth.stage(layer,pose) {
            // Use the final, collision-limited points. Sample before ink
            // expands the shape list and leave the source and keys intact.
            surface=posed.shadingMotion(from:rest,stage:stage)
        }
        var slots = try surface.drawingSlots(at:pose.time,rest:layer.art,projectRate:pose.project.frameRate) { point in
            world.apply(field.isIdentity ? point : field.apply(point))
        }
        if layer.hasCurvers { slots.art = try field.art(slots.art) }
        if layer.hasSmartPaint {
            slots.art = SmartPaint(layer,pose.dialRotations).grade(slots.art, pens:slots.inkSlots.union(slots.liquidPenSlots), sources:slots.paintSources)
        }
        return slots
    }
}

extension VectorArt {
    /// Each exposure depends only on its own geometry. No previous-frame
    /// state to leak across a cut, a reverse seek, or an alternate view.
    func shadingMotion(from rest:VectorArt,stage:AffineTransform) -> VectorArt {
        guard shapes.count==rest.shapes.count else { return self }
        var result=self,budget=1024
        for i in shapes.indices {
            let source=rest.shapes[i],current=shapes[i]
            guard let material=source.motionShade,current.motionShade==material,
                  source.gradient==current.gradient,current.paintStyle==nil,current.styleLinks==nil,
                  current.pointColors==nil,current.liquidMode == .normal,current.bucketRole==nil,
                  source.commands.count==current.commands.count,(4...128).contains(source.commands.count),
                  budget>=source.commands.count else { continue }
            budget-=source.commands.count
            if let ramp=material.sample(rest:source,posed:current,stage:stage) {
                result.shapes[i].gradient=ramp
            }
        }
        return result
    }
}

extension MotionShade {
    /// Least-squares affine transport of a gradient through matching
    /// contour samples. A gradient is a covector, so a shear acts by
    /// the inverse transpose, not by the point transform.
    private struct Fit {
        let origin:Vec2
        let current:Vec2
        let x:Vec2
        let y:Vec2
        let det:Double

        init?(_ a:[Vec2],_ b:[Vec2]) {
            guard a.count==b.count,a.count>=3 else { return nil }
            let p=a.reduce(Vec2.zero,+)/Double(a.count)
            let q=b.reduce(Vec2.zero,+)/Double(b.count)
            var xx=0.0,xy=0.0,yy=0.0,u=Vec2.zero,v=Vec2.zero
            for (s,t) in zip(a,b) {
                let r=s-p,d=t-q
                xx+=r.x*r.x
                xy+=r.x*r.y
                yy+=r.y*r.y
                u+=d*r.x
                v+=d*r.y
            }
            let area=xx*yy-xy*xy
            guard area.isFinite,area>1e-6*(xx+yy)*(xx+yy) else { return nil }
            let dx=(u*yy-v*xy)/area,dy=(v*xx-u*xy)/area
            let determinant=dx.x*dy.y-dy.x*dx.y
            guard (0.35...2.8).contains(determinant),
                  (0.4...2.5).contains(dx.length),(0.4...2.5).contains(dy.length) else { return nil }
            origin=p
            current=q
            x=dx
            y=dy
            det=determinant
        }

        func vector(_ v:Vec2) -> Vec2 { x*v.x+y*v.y }

        func normal(_ n:Vec2) -> Vec2 {
            Vec2(y.y*n.x-x.y*n.y,x.x*n.y-y.x*n.x)/det
        }
    }

    fileprivate func sample(rest:VectorShape,posed:VectorShape,stage:AffineTransform) -> Gradient? {
        guard (-1...1).contains(side),let gradient=rest.gradient,!gradient.isRadial,
              let start=gradient.start,let end=gradient.end,var stops=gradient.stops,
              stops.count==(kind == .strand ? 6 : 4),
              stops.first?.offset==0,stops.last?.offset==1,
              (try? PaintStyle.check(gradient)) != nil else { return nil }
        let a=LiveCloth.polygon(rest),b=LiveCloth.polygon(posed)
        let original=Rect.bounding(points:a),box=Rect.bounding(points:b)
        let sx=stage.applyVector(.unitX),sy=stage.applyVector(.unitY)
        guard min(original.width,original.height,box.width,box.height)>0.5,
              abs(sx.x*sy.y-sx.y*sy.x)>1e-7,let fit=Fit(a,b) else { return nil }
        let axis=end-start
        guard abs(axis.length-1)<1e-5 else { return nil }
        let normal=Vec2(axis.x/original.width,axis.y/original.height)
        let transported=fit.normal(normal)
        let scaled=Vec2(transported.x*box.width,transported.y*box.height)
        guard scaled.length.isFinite,scaled.length>0.1 else { return nil }
        let p=fit.origin
        let local=Vec2((p.x-original.minX)/original.width,(p.y-original.minY)/original.height)
        let center=(local-start).dot(axis)+(box.center-fit.current).dot(transported)
        let ray=Vec2(Double(side)*0.65,side==0 ? 1 : 0.76).normalized
        let along=normal.normalized
        let moved=fit.vector(along)
        let world=stage.applyVector(moved)
        guard world.length.isFinite,world.length>1e-6 else { return nil }
        let turn=(world.normalized-along).dot(ray)
        var direction=scaled.normalized
        let shift:Double
        switch kind {
        case .strand:
            // Slide the narrow band along a swinging lock.
            shift=max(-0.065,min(0.065,-0.16*turn))
        case .crease:
            // In compression expose more of the dark root.
            shift=max(-0.055,min(0.055,0.22*(moved.length-1)-0.035*turn))
        case .cloth,.backHair:
            // Bias broad planes toward the stage light while preserving
            // the fabric's own motion. Hair uses the lit side of the ramp.
            let key=Vec2(sx.dot(ray)*box.width,sy.dot(ray)*box.height).normalized
            let sign:Double=kind == .cloth ? 1 : -1
            direction=(direction*0.70+key*(sign*0.30)).normalized
            shift=max(-0.045,min(0.045,-0.08*turn))
        }
        // Translate all interior stops together. Keep the authored
        // colour pairs, transition width, hard edges and end swatches.
        let middle=(stops[1].offset+stops[stops.count-2].offset)*0.5
        let delta=0.5+(middle-center)/scaled.length-middle+shift
        let low=max(-0.12,0.004-stops[1].offset)
        let high=min(0.12,0.996-stops[stops.count-2].offset)
        guard delta.isFinite,low<=high,direction.length>0.99 else { return nil }
        let slide=max(low,min(high,delta))
        if abs(slide)<1e-7,direction.distance(to:axis)<1e-7 { return nil }
        for i in 1..<(stops.count-1) { stops[i].offset+=slide }
        let half=direction*0.5
        let result=Gradient(stops:stops,start:Vec2(0.5,0.5)-half,end:Vec2(0.5,0.5)+half)
        guard (try? PaintStyle.check(result)) != nil else { return nil }
        return result
    }
}

/// A joint patch is a moving **window**, not a gradient rescaled into a disc.
/// Keep the source in its own paint coordinate system and move that coordinate
/// system below the clip. Sampling before stroke tessellation drops ink ribbons
/// as well as ordinary outlines, preserving the underlying fill and holes.
struct JointFill: Equatable {
    let art: VectorArt
    let order: [Int]?
    let sourceToPatch: AffineTransform

    var painted: VectorArt {
        VectorArt.DrawingSlots(art: art, order: order).painted
    }

    static func supports(_ source: Layer) -> Bool {
        guard source.kind == .vector, source.jointPatch == nil, let art = source.art,
              (1...512).contains(art.shapes.count) else { return false }
        var filled = false
        var budget = 8192
        for shape in art.shapes {
            budget -= shape.commands.count
            guard budget >= 0 else { return false }
            if shape.commands.isEmpty || shape.liquidHollow == true || shape.opacity == 0 { continue }
            if let gradient = shape.gradient {
                let colors = gradient.stops?.map(\.hex) ?? [gradient.fromHex,gradient.toHex]
                if !colors.isEmpty && colors.allSatisfy({ HexColor.parse($0).a > 0 }) { filled = true }
            } else if HexColor.parse(shape.fillHex).a > 0 { filled = true }
        }
        return filled
    }

    static func relativeTransform(_ layer: Layer, source: Layer, pose: Pose) -> AffineTransform? {
        let a = pose.layerTransform[layer.id] ?? .identity
        let b = pose.layerTransform[source.id] ?? .identity
        guard abs(a.a*a.d - a.b*a.c) > 1e-10, abs(b.a*b.d - b.b*b.c) > 1e-10 else { return nil }
        let relative = a.inverted * b
        guard relative.array.allSatisfy({ $0.isFinite && abs($0) < 1e9 }) else { return nil }
        return relative
    }

    init?(layer: Layer, pose: Pose, nativeTexture: Bool = false) {
        guard let patch = layer.jointPatch, patch.liveFill == true,
              let source = pose.layerAt(patch.source), Self.supports(source),
              let sample = VectorPointPose(layer: source, pose: pose) else { return nil }
        // A zero-scale key hides the patch in Pose. Keep the HTML timeline
        // stable across that invisible frame, with no singular matrix inverse.
        var matrix = Self.relativeTransform(layer, source: source, pose: pose) ?? .identity
        var sourceArt = sample.posed
        // The ordinary single-bone Metal path skins a cached bitmap; keep the
        // gradient in rest coordinates and apply that same affine just once.
        if nativeTexture && !source.samplesVectorGeometry && source.boundBoneIDs.count == 1,
           let bone = source.boundBoneIDs.first, let rest = source.art {
            sourceArt = rest
            matrix = matrix * pose.skinMatrix(forBone: bone)
        }
        var outlines = [Int:[VectorShape]]()
        guard var fills = try? sourceArt.liquidComposite(at:pose.time,outlines:&outlines,includeClipInk:false) else { return nil }
        for i in fills.shapes.indices {
            // Retain strokeWidth for the legacy two-colour gradient bounds.
            fills.shapes[i].strokeHex = nil
            fills.shapes[i].ink = nil
        }
        if source.hasCurvers {
            guard let warped = try? sample.field.art(fills) else { return nil }
            fills = warped
        }
        if source.hasSmartPaint {
            let pens = Set(sourceArt.shapes.indices.filter { sourceArt.shapes[$0].plainLiquidStroke })
            fills = SmartPaint(source,pose.dialRotations).grade(fills,pens:pens)
        }
        art = fills
        order = sourceArt.hasStackKeys ? sourceArt.drawOrder(at: pose.time) : nil
        sourceToPatch = matrix
    }
}

/// Same triangle lattice for the Metal UV buffer and both SVG writers.
/// Painted skin weights retain their original grid indices (interpolated
/// within the same diagonal split); the new UV vertices are never stored.
/// A compact deformation field evaluated in the author's original layer
/// coordinates. Bone matrices are sampled once per pose, not per vertex.
/// Adding an unmoved pin contributes zero displacement. Multiple moved pins
/// share a bounded falloff, independent of the ordinary four painted weights.
private struct LayerPinField {
    struct Entry { let center: Vec2; let radius: Double; let matrix: AffineTransform }
    let entries: [Entry]
    init(_ layer: Layer, _ pose: Pose) {
        entries = layer.overlayPins.compactMap { id in
            guard let pin = pose.project.bone(id), let radius = pin.localPinRadius,
                  pose.boneWorld[id] != nil, !pose.inactiveBoneIDs.contains(id) else { return nil }
            return Entry(center:pin.head,radius:radius,matrix:pose.skinMatrix(forBone:id))
        }
    }
    func displacement(at point: Vec2) -> Vec2 {
        var shift = Vec2.zero, total = 0.0
        for pin in entries {
            let x = max(0,1 - point.distance(to:pin.center) / pin.radius)
            let w = x*x*(3-2*x)
            shift += (pin.matrix.apply(point) - point) * w
            total += w
        }
        return shift / max(1,total)
    }
}

struct CurverImageGrid {
    let source: [Vec2]
    let uv: [Vec2]
    let vertices: [Vec2]
    let indices: [UInt32]
    let bounds: Rect
    let columns: Int
    let rows: Int

    init(layer: Layer, pose: Pose, padded: Rect? = nil) throws {
        let b = padded ?? layer.bounds
        guard layer.kind == .image || (layer.kind == .text && layer.pathFollow?.bend == true), !b.isEmpty, b.width > 1e-4, b.height > 1e-4,
              b.width.isFinite, b.height.isFinite else { throw CurverError.image }
        bounds = b
        let field = try CurverField(layer: layer, pose: pose)
        let grid: (positions:[Vec2], uvs:[Vec2], indices:[UInt32])
        if let cage = layer.warpCage {
            guard layer.bounds == cage.bounds else { throw WarpCageError.dimensions }
            columns = cage.columns; rows = cage.rows
            grid = try cage.imageMesh(padded:b,refine:!layer.boundBoneIDs.isEmpty || layer.curvers != nil || layer.pathFollow?.bend == true)
        } else if layer.deformsBitmap && !layer.hasCurvers {
            let size = layer.rasterSkinResolution
            columns = size.columns; rows = size.rows
            grid = MeshBuilder.grid(bounds:b,columns:columns,rows:rows)
        } else {
            let w = max(b.width,b.height)
            columns = max(3, Int((24 * b.width / w).rounded()))
            rows = max(3, Int((24 * b.height / w).rounded()))
            grid = MeshBuilder.grid(bounds:b,columns:columns,rows:rows)
        }
        source = grid.positions; uv = grid.uvs; indices = grid.indices
        var points = grid.positions
        let bones = Array(layer.skinBaseIDs.prefix(60))
        if !bones.isEmpty {
            let spec = layer.meshSpec()
            let lengths = Dictionary(bones.map { ($0, pose.project.bone($0)?.length ?? 0) }, uniquingKeysWith: { a, _ in a })
            let mesh = MeshBuilder.build(bounds: spec.bounds, columns: spec.columns, rows: spec.rows,
                                         bones: bones, mode: layer.bindingMode, rest: pose.boneRest,
                                         lengths: lengths, overrides: layer.weightOverrides)
            let transforms = bones.enumerated().map { index,id in
                let skin = pose.skinMatrix(forBone:id)
                return layer.bindInverse(slot:index).map { skin * $0 } ?? skin
            }
            let skinned = mesh.vertices.map { vertex -> Vec2 in
                var sum = Vec2.zero, total = 0.0
                for (i, weight) in zip(vertex.boneIndex,vertex.boneWeight) where weight > 0 && transforms.indices.contains(i) {
                    sum += transforms[i].apply(vertex.position) * weight; total += weight
                }
                return total > 0.001 ? sum / total : vertex.position
            }
            guard spec.bounds.width > 0 && spec.bounds.height > 0 else { throw CurverError.image }
            for (k, p) in grid.positions.enumerated() {
                let u = min(1, max(0,(p.x - spec.bounds.minX) / spec.bounds.width)) * Double(spec.columns)
                let v = min(1, max(0,(p.y - spec.bounds.minY) / spec.bounds.height)) * Double(spec.rows)
                let col = min(spec.columns-1, Int(u)), row = min(spec.rows-1, Int(v))
                let a = u - Double(col), t = v - Double(row)
                let stride = spec.columns + 1, i = row * stride + col
                if a + t <= 1 {
                    let x: Vec2 = skinned[i] * (1.0 - a - t)
                    let y: Vec2 = skinned[i+1] * a
                    let z: Vec2 = skinned[i+stride] * t
                    points[k] = x + y + z
                } else {
                    let x: Vec2 = skinned[i+1] * (1.0 - t)
                    let y: Vec2 = skinned[i+stride] * (1.0 - a)
                    let z: Vec2 = skinned[i+stride+1] * (a + t - 1.0)
                    points[k] = x + y + z
                }
            }
        }
        let pins = LayerPinField(layer,pose)
        if !pins.entries.isEmpty {
            for i in points.indices { points[i] += pins.displacement(at:grid.positions[i]) }
        }
        vertices = points.map(field.apply)
        guard vertices.allSatisfy(VectorPointAnimation.valid) else { throw CurverError.complexity }
    }

    /// Matrix from the source image cell to the posed triangle. Named, white-
    /// listed numeric data only for the HTML player. Source order is fixed.
    func transforms() -> [AffineTransform] {
        var result = [AffineTransform]()
        func basis(_ p: [Vec2], _ a: Int, _ b: Int, _ c: Int) -> AffineTransform {
            let x = p[b] - p[a], y = p[c] - p[a]
            return AffineTransform(a:x.x,b:x.y,c:y.x,d:y.y,tx:p[a].x,ty:p[a].y)
        }
        for i in stride(from: 0, to: indices.count, by: 3) {
            let a = Int(indices[i]), b = Int(indices[i+1]), c = Int(indices[i+2])
            result.append(basis(vertices, a,b,c) * basis(source,a,b,c).inverted)
        }
        return result
    }
}

extension Layer {
    func posedDrawingBounds(_ pose: Pose) -> Rect {
        if let interpolated = pose.switchDrawings[id] { return interpolated.bounds }
        if hasCurvers || deformsBitmap || (kind == .image && hasPoseOffsets) {
            if kind == .image || kind == .text, let mesh = try? CurverImageGrid(layer:self, pose:pose) {
                return Rect.bounding(points:mesh.vertices)
            }
            if let sample = VectorPointPose(layer:self, pose:pose), let art = try? sample.renderedArt(layer:self,pose:pose) {
                return art.bounds
            }
        }
        if hasSmartPaint, let sample = VectorPointPose(layer:self,pose:pose),
           let art = try? sample.renderedArt(layer:self,pose:pose) { return art.bounds }
        return (hasPointKeys || hasSmartShapes) ? (VectorPointPose(layer:self, pose:pose)?.posed.bounds ?? bounds) : bounds
    }
}

extension VectorPointPose {
    /// Follow the skeletal centreline, not a filled outline generated by
    /// variable-width ink, stroke exposure, gradients or Boolean compositing.
    func guidePath(shape: Int) -> GuidePath? {
        guard posed.shapes.indices.contains(shape) else { return nil }
        let drawing = VectorArt(shapes: [posed.shapes[shape]])
        guard let commands = try? field.art(drawing).shapes.first?.commands else { return nil }
        return GuidePath(commands: VectorArt.transformed(commands, by: world))
    }
}

// MARK: - Non-destructive, triangulated 2D deformation cages

enum WarpCageError: LocalizedError {
    case dimensions, topology, vertex, folded, binding, key, owned, complex
    var errorDescription: String? {
        switch self {
        case .dimensions: return "网格需有效的矢量或图片范围；行列数各为 1–16。已有网格请沿用原尺寸。"
        case .topology: return "网格拓扑无效。只能在三角形内部插点或翻转凸四边形的公共边。"
        case .vertex: return "顶点不存在或位移超限。每轴位移最多 100000。"
        case .folded: return "此操作会使网格翻面或塌陷。请减小位移，或在两帧间增加过渡。"
        case .binding: return "控制点绑定了不可用的骨骼。"
        case .key: return "网格帧时间无效、重复或未找到。"
        case .owned: return "请先解除工程引用、三维投影、关节补片或图片蒙版。"
        case .complex: return "每层最多 512 个顶点、1024 个三角形、4096 帧及 100 万个关键坐标。"
        }
    }
}

struct WarpCageKey: Codable, Hashable {
    var time: Double
    var controls: [Vec2]
    var easing: Easing
    var hold: Bool
    var curveWindow: Vec2?
}

/// The rectangular boundary and all UVs live in bind space, independent of
/// keyed motion. Triangle numbers and vertex indices persist across frames.
struct WarpCage: Codable, Hashable {
    let columns: Int
    let rows: Int
    let bounds: Rect
    var rest: [Vec2]
    var triangles: [Int]
    var bones: [UUID?]
    var keys: [WarpCageKey]

    init(bounds: Rect, columns: Int, rows: Int) throws {
        guard Self.valid(bounds,columns,rows) else { throw WarpCageError.dimensions }
        self.bounds = bounds; self.columns = columns; self.rows = rows
        let grid = MeshBuilder.grid(bounds:bounds,columns:columns,rows:rows)
        rest = grid.positions
        triangles = grid.indices.map(Int.init)
        bones = Array(repeating:nil,count:rest.count)
        keys = [.init(time:0,controls:rest,easing:.easeInOut,hold:false)]
    }

    /// Explicit custom interior topology, anchored by the four existing
    /// rectangular perimeter corners in row-major order. Input vertices
    /// are normalized (0,1) coordinates; no files or arbitrary SVG parsing.
    static func custom(bounds:Rect,text:String) throws -> WarpCage {
        guard text.utf8.count <= 32_768 else { throw WarpCageError.complex }
        let parts = text.split(separator:"|",omittingEmptySubsequences:false)
        guard parts.count == 2 else { throw WarpCageError.topology }
        let vertices = parts[0].split(whereSeparator:{ $0.isWhitespace })
        let faces = parts[1].split(whereSeparator:{ $0.isWhitespace })
        guard (1...508).contains(vertices.count), (1...1024).contains(faces.count) else { throw WarpCageError.complex }
        var mesh = try WarpCage(bounds:bounds,columns:1,rows:1)
        for token in vertices {
            let pair = token.split(separator:",",omittingEmptySubsequences:false)
            guard pair.count == 2,let u = Double(pair[0]),let v = Double(pair[1]),
                  u.isFinite,v.isFinite,u > 0,u < 1,v > 0,v < 1 else { throw WarpCageError.vertex }
            mesh.rest.append(Vec2(bounds.minX+u*bounds.width,bounds.minY+v*bounds.height))
            mesh.bones.append(nil)
        }
        mesh.triangles = []
        for token in faces {
            let triple = token.split(separator:",",omittingEmptySubsequences:false)
            guard triple.count == 3 else { throw WarpCageError.topology }
            let ids = triple.compactMap { Int($0) }
            guard ids.count == 3,Set(ids).count == 3,ids.allSatisfy(mesh.rest.indices.contains) else { throw WarpCageError.topology }
            mesh.triangles += ids
        }
        mesh.keys = [.init(time:0,controls:mesh.rest,easing:.easeInOut,hold:false)]
        try mesh.validate(boneIDs:[])
        return mesh
    }

    private static func valid(_ b:Rect, _ c:Int, _ r:Int) -> Bool {
        (1...16).contains(c) && (1...16).contains(r) && b.width > 0.001 && b.height > 0.001 &&
            VectorPointAnimation.valid(Vec2(b.minX,b.minY)) && VectorPointAnimation.valid(Vec2(b.maxX,b.maxY))
    }
    var isPerspectiveQuad: Bool { columns == 1 && rows == 1 && rest.count == 4 }
    var perimeter: [Int] {
        let n = columns + 1
        var ids = (0..<rows).map { $0*n }
        ids += (0..<columns).map { rows*n + $0 }
        ids += (1...rows).reversed().map { $0*n + columns }
        ids += Array((1...columns).reversed())
        return ids
    }
    private static func cross(_ a:Vec2,_ b:Vec2) -> Double { a.x*b.y-a.y*b.x }
    private func area(_ pts:[Vec2],_ i:Int) -> Double {
        let a = pts[triangles[i]]
        return Self.cross(pts[triangles[i+2]]-a,pts[triangles[i+1]]-a)
    }
    /// A complete, connected, consistently wound simplicial disc. Every
    /// interior half-edge has exactly one reverse, all boundary half-edges
    /// match the original rectangle. This excludes holes and duplicated faces.
    func validateTopology() throws {
        guard Self.valid(bounds,columns,rows) else { throw WarpCageError.dimensions }
        let original = MeshBuilder.grid(bounds:bounds,columns:columns,rows:rows).positions
        guard rest.count >= original.count, rest.count <= 512, triangles.count <= 3072 else { throw WarpCageError.complex }
        let ring = perimeter
        guard triangles.count == (2 * rest.count - 2 - ring.count) * 3, bones.count == rest.count,
              Set(rest).count == rest.count, rest.allSatisfy({ bounds.insetBy(-1e-8,-1e-8).contains($0) && VectorPointAnimation.valid($0) }),
              triangles.allSatisfy(rest.indices.contains), Set(triangles).count == rest.count,
              ring.allSatisfy({ original[$0] == rest[$0] }) else { throw WarpCageError.topology }
        var edges = Set<Int>()
        for i in stride(from:0,to:triangles.count,by:3) {
            guard area(rest,i) > 1e-8 else { throw WarpCageError.topology }
            for j in 0..<3 {
                let a = triangles[i+j], b = triangles[i+(j+1)%3]
                guard edges.insert(a*512+b).inserted else { throw WarpCageError.topology }
            }
        }
        let boundary = Set(ring.indices.map { ring[$0]*512 + ring[($0+1)%ring.count] })
        let unmatched = edges.filter { !edges.contains(($0%512)*512 + $0/512) }
        guard unmatched == boundary else { throw WarpCageError.topology }
    }

    /// During linear interpolation the signed area is a quadratic polynomial.
    /// Evaluate its interior minimum as well as both ends: even two valid
    /// poses (e.g. a 180° turn) can collapse halfway between frames.
    func validatePose(_ points:[Vec2], from start:[Vec2]? = nil) throws {
        guard points.count == rest.count, points.allSatisfy(VectorPointAnimation.valid) else { throw WarpCageError.vertex }
        // A single projective quad must remain convex on *both* diagonals.
        let ids = isPerspectiveQuad ? [0,2,1, 1,2,3, 0,2,3, 0,3,1] : triangles
        for i in stride(from:0,to:ids.count,by:3) {
            let a = ids[i], b = ids[i+2], c = ids[i+1]
            let threshold = max(1e-9,Self.cross(rest[b]-rest[a],rest[c]-rest[a])*1e-6)
            guard Self.cross(points[b]-points[a],points[c]-points[a]) > threshold else { throw WarpCageError.folded }
            if let start {
                let x = start[b]-start[a], y = start[c]-start[a]
                let dx = points[b]-points[a]-x, dy = points[c]-points[a]-y
                let q = Self.cross(dx,dy), r = Self.cross(x,dy)+Self.cross(dx,y)
                if q > 0, r < 0, -r < 2*q {
                    let t = -r/(2*q)
                    guard Self.cross(x+dx*t, y+dy*t) > threshold else { throw WarpCageError.folded }
                }
            }
        }
        if isPerspectiveQuad { _ = try WarpQuad(bounds,points) }
        // Local orientation alone doesn't prevent one arm of a bent mesh
        // crossing the opposite outside edge. Reject such an evaluated pose.
        let ring = perimeter.map { points[$0] }
        for i in ring.indices {
            let a = ring[i], b = ring[(i+1)%ring.count]
            for j in (i+2)..<max(i+2, ring.count - (i == 0 ? 1 : 0)) {
                let c = ring[j], d = ring[(j+1)%ring.count]
                if max(a.x,b.x) < min(c.x,d.x) || max(c.x,d.x) < min(a.x,b.x) ||
                   max(a.y,b.y) < min(c.y,d.y) || max(c.y,d.y) < min(a.y,b.y) { continue }
                if Self.cross(b-a,c-a)*Self.cross(b-a,d-a) <= 0 && Self.cross(d-c,a-c)*Self.cross(d-c,b-c) <= 0 {
                    throw WarpCageError.folded
                }
            }
        }
    }
    func validate(boneIDs:Set<UUID>) throws {
        try validateTopology()
        guard bones.compactMap({$0}).allSatisfy(boneIDs.contains) else { throw WarpCageError.binding }
        guard !keys.isEmpty, keys.count <= min(4096,1_000_000/rest.count) else { throw WarpCageError.complex }
        var previous: WarpCageKey?
        for key in keys {
            guard key.time.isFinite, key.time >= 0, key.time < 1e6, key.time-(previous?.time ?? -1) >= 1e-7,
                  key.easing.valid(window:key.curveWindow) else { throw WarpCageError.key }
            guard zip(key.controls,rest).allSatisfy({ abs($0.x-$1.x) <= 100_000 && abs($0.y-$1.y) <= 100_000 })
            else { throw WarpCageError.vertex }
            try validatePose(key.controls,from:previous?.hold == false ? previous?.controls : nil)
            previous = key
        }
    }

    func sample(at t:Double) -> WarpCageKey? {
        guard t.isFinite, let a = keys.first, let b = keys.last else { return nil }
        if t <= a.time { return a }
        if t.nextUp >= b.time { return b }
        var lo = 0, hi = keys.count-1
        while hi-lo > 1 {
            let i = (lo+hi)/2
            if keys[i].time <= t.nextUp { lo = i } else { hi = i }
        }
        var left = keys[lo]
        let right = keys[hi]
        guard !left.hold, right.time > left.time else { return left }
        // Clamp elastic/back overshoot so the interval validated above is
        // exactly the set of possible interpolated shapes.
        let u = min(1,max(0,left.easing.phase((t-left.time)/(right.time-left.time),within:left.curveWindow)))
        left.controls = zip(left.controls,right.controls).map { $0.lerp($1,u) }
        left.time = t
        return left
    }

    mutating func put(_ key:WarpCageKey) {
        if let i = keys.firstIndex(where:{ abs($0.time-key.time) < 1e-7 }) { keys[i] = key }
        else { keys.insert(key,at:keys.firstIndex(where:{$0.time>key.time}) ?? keys.count) }
    }
    mutating func split(face:Int, u:Double, v:Double) throws {
        guard (0..<(triangles.count/3)).contains(face), u >= 0.01, v >= 0.01, 1-u-v >= 0.01 else { throw WarpCageError.topology }
        guard rest.count < 512 else { throw WarpCageError.complex }
        let f = face*3, a = triangles[f], b = triangles[f+1], c = triangles[f+2], k = rest.count
        func blend(_ row:[Vec2]) -> Vec2 { row[a]*(1-u-v)+row[b]*u+row[c]*v }
        let p = blend(rest)
        let quad = isPerspectiveQuad
        rest.append(p)
        // Do not invent a binding at the junction of different drivers.
        bones.append(bones[a] == bones[b] && bones[b] == bones[c] ? bones[a] : nil)
        for i in keys.indices {
            let q = quad ? try WarpQuad(bounds,keys[i].controls).apply(p) : blend(keys[i].controls)
            keys[i].controls.append(q)
        }
        triangles[f+2] = k
        triangles += [b,c,k,c,a,k]
    }
    mutating func flip(vertex:Int, other:Int) throws {
        var first: (Int,Int)?, second: (Int,Int)?
        for i in stride(from:0,to:triangles.count,by:3) {
            for j in 0..<3 {
                let a = triangles[i+j], b = triangles[i+(j+1)%3], c = triangles[i+(j+2)%3]
                if a == vertex && b == other { first = (i,c) }
                if a == other && b == vertex { second = (i,c) }
            }
        }
        guard let (i,c) = first, let (j,d) = second, i != j else { throw WarpCageError.topology }
        triangles.replaceSubrange(i..<i+3,with:[c,vertex,d])
        triangles.replaceSubrange(j..<j+3,with:[d,other,c])
        try validateTopology()
    }
}

/// A four-control cage maps the unit square projectively, not as two
/// unrelated affine triangles. The displaced diagonals therefore intersect
/// at the image of the bind centre even on a strongly tapered trapezoid.
private struct WarpQuad {
    let b:Rect, a:Vec2, x:Vec2, y:Vec2, g:Double, h:Double
    private static func cross(_ u:Vec2,_ v:Vec2) -> Double { u.x*v.y-u.y*v.x }
    init(_ bounds:Rect, _ q:[Vec2]) throws {
        let u = q[1]-q[3], v = q[2]-q[3], r = q[0]-q[1]-q[2]+q[3]
        let det = Self.cross(u,v)
        guard abs(det) > 1e-9 else { throw WarpCageError.folded }
        let g = Self.cross(r,v)/det, h = Self.cross(u,r)/det
        guard min(1+g,1+h,1+g+h) > 1e-7 else { throw WarpCageError.folded }
        self.g = g; self.h = h; b = bounds; a = q[0]
        x = q[1]*(1+g)-q[0]; y = q[2]*(1+h)-q[0]
    }
    func apply(_ p:Vec2) -> Vec2 {
        let s = (p.x-b.minX)/b.width, t = (p.y-b.minY)/b.height
        return (a+x*s+y*t)/(1+g*s+h*t)
    }
    func inverse(_ p:Vec2) -> Vec2? {
        let u = x-p*g, v = y-p*h, det = Self.cross(u,v)
        guard abs(det) > 1e-10 else { return nil }
        let s = Self.cross(p-a,v)/det, t = Self.cross(u,p-a)/det
        guard s >= -1e-7, t >= -1e-7, s <= 1.0000001, t <= 1.0000001 else { return nil }
        return Vec2(b.minX+s*b.width,b.minY+t*b.height)
    }
}

/// One piecewise affine map for authored points, tessellated paths and PNGs.
/// Bind-space bins avoid scanning all 1,024 faces for every curve sample.
struct WarpCageField {
    let cage: WarpCage
    let positions: [Vec2]
    let identity: Bool
    let resolution: Double
    private let bins: [[Int]]
    private let matrices: [AffineTransform]
    private let sides: [AffineTransform]
    private let quad: WarpQuad?
    private static func slot(_ x:Double,_ base:Double,_ length:Double) -> Int {
        Int(max(0,min(15,16*(x-base)/length)))
    }

    init(_ cage: WarpCage, pose: Pose) throws {
        guard let key = cage.sample(at:pose.time), key.controls.count == cage.rest.count else { throw WarpCageError.vertex }
        try cage.validateTopology()
        var pts = key.controls
        for (i,b) in cage.bones.enumerated() {
            if let b {
                guard pose.project.bone(b) != nil else { throw WarpCageError.binding }
                pts[i] = pose.skinMatrix(forBone:b).apply(pts[i])
            }
        }
        try cage.validatePose(pts)
        self.cage = cage; positions = pts; identity = pts == cage.rest
        quad = cage.isPerspectiveQuad ? try WarpQuad(cage.bounds,pts) : nil
        var bin = Array(repeating:[Int](),count:256), affines = [AffineTransform](), inverse = [AffineTransform]()
        var step = 100.0
        let bounds = cage.bounds
        for i in stride(from:0,to:cage.triangles.count,by:3) {
            let a = cage.triangles[i], b = cage.triangles[i+1], c = cage.triangles[i+2]
            func basis(_ row:[Vec2]) -> AffineTransform {
                let u = row[b]-row[a], v = row[c]-row[a]
                return AffineTransform(a:u.x,b:u.y,c:v.x,d:v.y,tx:row[a].x,ty:row[a].y)
            }
            let bind = basis(cage.rest).inverted
            inverse.append(bind)
            affines.append(basis(pts)*bind)
            let p = cage.rest[a], q = cage.rest[b], r = cage.rest[c]
            let box = Rect.bounding(points:[p,q,r])
            step = min(step, min(box.width,box.height)*0.4)
            let x0 = Self.slot(box.minX,bounds.minX,bounds.width), x1 = Self.slot(box.maxX,bounds.minX,bounds.width)
            let y0 = Self.slot(box.minY,bounds.minY,bounds.height), y1 = Self.slot(box.maxY,bounds.minY,bounds.height)
            for y in y0...y1 { for x in x0...x1 { bin[y*16+x].append(i/3) } }
        }
        resolution = max(0.5,step); bins = bin; matrices = affines; sides = inverse
    }
    func apply(_ point:Vec2) -> Vec2 {
        if identity { return point }
        let b = cage.bounds
        let p = Vec2(min(b.maxX,max(b.minX,point.x)),min(b.maxY,max(b.minY,point.y)))
        if let quad { return quad.apply(p) + (point-p) }
        let slot = Self.slot(p.y,b.minY,b.height)*16 + Self.slot(p.x,b.minX,b.width)
        for f in bins[slot] {
            let uv = sides[f].apply(p)
            if uv.x >= -1e-7 && uv.y >= -1e-7 && uv.x + uv.y <= 1.0000001 {
                return matrices[f].apply(p) + (point-p)
            }
        }
        return point
    }
    /// Exact inverse on the controlled surface (including sharp creases).
    func inverse(_ point:Vec2) -> Vec2? {
        if let quad { return quad.inverse(point) }
        for f in matrices.indices {
            let p = matrices[f].inverted.apply(point)
            let uv = sides[f].apply(p)
            if uv.x >= -1e-7 && uv.y >= -1e-7 && uv.x + uv.y <= 1.0000001 { return p }
        }
        return nil
    }
}

extension WarpCage {
    /// Use the authored indices and UV vertices, not a rectangular resample.
    /// Padding for Metal effects gets a separate outside strip. If a second
    /// nonlinear operation shares the layer, subdivide the SAME triangles;
    /// keep counts invariant over time so HTML transform rows always line up.
    func imageMesh(padded b:Rect, refine:Bool) throws -> (positions:[Vec2], uvs:[Vec2], indices:[UInt32]) {
        guard b.minX <= bounds.minX, b.minY <= bounds.minY, b.maxX >= bounds.maxX, b.maxY >= bounds.maxY
        else { throw WarpCageError.dimensions }
        var points = rest, ids = triangles
        if b != bounds {
            let ring = perimeter, start = points.count, n = columns+1
            for id in ring {
                var p = rest[id]
                if id%n == 0 { p.x = b.minX }
                if id%n == columns { p.x = b.maxX }
                if id/n == 0 { p.y = b.minY }
                if id/n == rows { p.y = b.maxY }
                points.append(p)
            }
            for i in ring.indices {
                let j = (i+1)%ring.count
                ids += [ring[j],ring[i],start+i, start+i,start+j,ring[j]]
            }
        }
        if refine || isPerspectiveQuad {
            while ids.count < 3*(refine ? 768 : 512) {
                var midpoint = [Int:Int](), next = [Int]()
                func bisect(_ x:Int, _ y:Int) -> Int {
                    let key = min(x,y)*65536+max(x,y)
                    if let i = midpoint[key] { return i }
                    let m = points[x].lerp(points[y],0.5), id = points.count
                    points.append(m); midpoint[key] = id; return id
                }
                for i in stride(from:0,to:ids.count,by:3) {
                    let x = ids[i], y = ids[i+1], z = ids[i+2]
                    let a = bisect(x,y), c = bisect(y,z), d = bisect(z,x)
                    next += [x,a,d, a,y,c, d,c,z, a,c,d]
                }
                ids = next
            }
        }
        let uv = points.map { Vec2(($0.x-b.minX)/b.width,($0.y-b.minY)/b.height) }
        return (points,uv,ids.map(UInt32.init))
    }
}

// MARK: - Shape depth and liquid-radius channels

enum ArtKeyError: LocalizedError {
    case invalid, keyed, missing, limit, operand
    var errorDescription: String? {
        switch self {
        case .invalid: return "形状顺序或液态半径键的时间、插值或数值无效。"
        case .keyed: return "此形状的半径有动画，请先清除半径键，再改变操作或基准半径。"
        case .missing: return "所选时间没有可删除的关键帧。"
        case .limit: return "形状动画过于复杂。每通道最多 4096 键，每层合计最多 131072 键。"
        case .operand: return "只能给融合、合并、相减、相交形状写入半径键。"
        }
    }
}

extension Track {
    /// Unlike the freehand smoothing path, adjacent 60/120 fps keys must
    /// not be merged. Preserve identity when correcting an existing key.
    mutating func putArtKey(time: Double, value: Double, ease: Easing) throws {
        guard (0..<1_000_000).contains(time), value.isFinite else { throw ArtKeyError.invalid }
        if let i = keys.firstIndex(where: { abs($0.time - time) <= 1e-8 }) {
            keys[i].value = value
            keys[i].easing = ease
            keys[i].curveWindow = nil
        } else {
            guard keys.count < 4096 else { throw ArtKeyError.limit }
            keys.insert(Keyframe(time: time, value: value, easing: ease),
                        at: keys.firstIndex { $0.time > time } ?? keys.count)
        }
    }

    func validateArtChannel(range: ClosedRange<Double>, discrete: Bool) throws {
        guard !keys.isEmpty, keys.count <= 4096, modifier == nil, muted == nil,
              isDiscrete == discrete, range.contains(defaultValue),
              !discrete || Int(exactly: defaultValue) != nil else { throw ArtKeyError.invalid }
        var previous = -1.0, ids = Set<UUID>()
        for key in keys {
            guard (0..<1_000_000).contains(key.time), key.time - previous > 1e-8,
                  ids.insert(key.id).inserted, range.contains(key.value),
                  key.cp1 == nil, key.cp2 == nil,
                  [.linear,.easeIn,.easeOut,.easeInOut].contains(key.easing),
                  key.easing.valid(window: key.curveWindow),
                  !discrete || (Int(exactly: key.value) != nil && key.easing == .linear && key.curveWindow == nil)
            else { throw ArtKeyError.invalid }
            previous = key.time
        }
    }
}

extension VectorArt {
    var hasRadiusKeys: Bool { shapes.contains { $0.liquidRadiusTrack != nil } }
    var hasStackKeys: Bool { shapes.contains { $0.paintOrderTrack != nil } }
    var hasArtTracks: Bool { shapes.contains { $0.liquidRadiusTrack != nil || $0.paintOrderTrack != nil } }
    func validateArtTracks() throws {
        var keys = 0
        for shape in shapes {
            if let track = shape.liquidRadiusTrack {
                guard [.add,.subtract,.intersect,.blend].contains(shape.liquidMode) else { throw ArtKeyError.operand }
                try track.validateArtChannel(range: (shape.liquidMode == .blend ? 1.0 : 0.0)...128, discrete: false)
                keys += track.keys.count
            }
            if let track = shape.paintOrderTrack {
                try track.validateArtChannel(range: 0...16383, discrete: true)
                keys += track.keys.count
            }
            if keys > 131072 { throw ArtKeyError.limit }
        }
    }

    func samplingRadii(at t: Double) -> VectorArt {
        var result = self
        for i in shapes.indices {
            guard let track = shapes[i].liquidRadiusTrack else { continue }
            let radius = track.value(at: t)
            result.shapes[i].liquidRounding = radius > 0 ? radius : nil
            result.shapes[i].liquidRadiusTrack = nil
        }
        return result
    }

    /// A base plus all following boolean operands is an indivisible painter
    /// block. Ordering is evaluated on source slots before clipping expands ink.
    var painterBlocks: [Range<Int>] {
        var result: [Range<Int>] = [], i = 0
        while i < shapes.count {
            var end = i + 1
            while end < shapes.count && shapes[end].liquidMode != .normal { end += 1 }
            result.append(i..<end)
            i = end
        }
        return result
    }

    func painterBlocks(at time: Double) -> [Range<Int>] {
        guard hasStackKeys else { return painterBlocks }
        let ranked = painterBlocks.map { span -> (Range<Int>, Double) in
            let i = span.lowerBound
            guard let track = shapes[i].paintOrderTrack, let first = track.keys.first, time >= first.time
            else { return (span, Double(i)) }
            return (span, track.value(at: time))
        }
        return ranked.sorted { a,b in
            a.1 == b.1 ? a.0.lowerBound < b.0.lowerBound : a.1 < b.1
        }.map { $0.0 }
    }

    func drawOrder(at time: Double) -> [Int] { painterBlocks(at: time).flatMap { $0 } }
}

extension Layer {
    mutating func keyLiquidRadius(at index: Int, radius: Double, time: Double, easing: Easing = .easeInOut) throws {
        guard kind == .vector, var draft = art, draft.shapes.indices.contains(index) else { throw LiquidShapeError.index }
        let shape = draft.shapes[index]
        guard [.add,.subtract,.intersect,.blend].contains(shape.liquidMode) else { throw ArtKeyError.operand }
        let original = shape.liquidRounding ?? (shape.liquidMode == .blend ? 12 : 0)
        var track = shape.liquidRadiusTrack ?? Track(defaultValue: original)
        if track.isEmpty && time > 1e-8 { try track.putArtKey(time: 0, value: original, ease: easing) }
        try track.putArtKey(time: time, value: radius, ease: easing)
        draft.shapes[index].liquidRadiusTrack = track
        try draft.validateArtTracks()
        var sample = self
        sample.art = draft
        _ = try sample.vectorArt(at: time)?.resolvingLiquidShapes(at:time)
        art = draft
    }

    mutating func removeLiquidRadius(at index: Int, time: Double? = nil) throws {
        guard kind == .vector, var draft = art, draft.shapes.indices.contains(index),
              var track = draft.shapes[index].liquidRadiusTrack else { throw ArtKeyError.missing }
        if let time {
            guard let i = track.keys.firstIndex(where: { abs($0.time-time) <= 1e-8 }) else { throw ArtKeyError.missing }
            track.keys.remove(at: i)
            draft.shapes[index].liquidRadiusTrack = track.isEmpty ? nil : track
        } else {
            draft.shapes[index].liquidRadiusTrack = nil
        }
        art = draft
    }
}

private extension VectorShape {
    var plainLiquidStroke: Bool {
        gradient == nil && paintStyle == nil && liquidHollow != true &&
        HexColor.parse(fillHex).a == 0 && strokeHex != nil && strokeWidth > 0
    }
}


/// Evaluated world-space drawable bounds for 2D framing, not a rendered-pixel test.
enum EvaluatedFraming {
    // Geometry shared by editor framing and film production. Use the evaluated
    // drawing, including point animation, Smart Bone corrections and skin,
    // not merely the authored layer rectangle. Raster grids use the same
    // local mesh vertices as still export. This is not a pixel/occlusion test.
    static func bounds(_ id:UUID,pose:Pose) -> Rect? {
        guard let layer = pose.layerAt(id),let world = pose.layerTransform[id],
              world.array.allSatisfy(\.isFinite),pose.depthPlanes == nil else { return nil }
        let box:Rect
        if layer.kind == .vector {
            guard let art = layer.art,!art.isEmpty,
                  art.shapes.count <= 512,
                  art.shapes.reduce(0,{ $0+$1.commands.count }) <= 8192,
                  let sample = VectorPointPose(layer:layer,pose:pose),
                  let drawing = try? sample.renderedArt(layer:layer,pose:pose),
                  !drawing.isEmpty,drawing.shapes.reduce(0,{ $0+$1.commands.count }) <= 32768 else { return nil }
            box = drawing.transformed(by:world).bounds
        } else if (layer.kind == .image && layer.samplesTextureMesh) ||
                    (layer.kind == .text && layer.pathFollow?.bend == true) {
            guard let grid = try? CurverImageGrid(layer:layer,pose:pose),
                  (1...65536).contains(grid.vertices.count) else { return nil }
            let points = grid.vertices.map { world.apply($0) }
            guard points.allSatisfy({ $0.x.isFinite && $0.y.isFinite }) else { return nil }
            box = Rect.bounding(points:points)
        } else if layer.kind == .image || layer.kind == .text {
            let b = layer.bounds
            guard !b.isEmpty,layer.boundBoneIDs.count <= 1 else { return nil }
            let matrix = layer.boundBoneIDs.first.map { world * pose.skinMatrix(forBone:$0) * (layer.rigidBindOffset ?? .identity) } ?? world
            let points = [Vec2(b.minX,b.minY),Vec2(b.maxX,b.minY),Vec2(b.maxX,b.maxY),Vec2(b.minX,b.maxY)].map { matrix.apply($0) }
            guard points.allSatisfy({ $0.x.isFinite && $0.y.isFinite }) else { return nil }
            box = Rect.bounding(points:points)
        } else { return nil } // No reliable particle coverage without rendering.
        guard !box.isEmpty,box.width > 0,box.height > 0,
              [box.minX,box.minY,box.maxX,box.maxY].allSatisfy({ $0.isFinite && abs($0)<1e8 }) else { return nil }
        return box
    }

    /// A camera scan changes only camera keys. Prepare immutable artwork
    /// once and evaluate the pose at each requested time, including subframes.
    /// Any unsupported pen, mesh or switch tween uses the full drawing.
    struct Scan {
        private struct Extent {
            var x=Double.infinity, y=Double.infinity
            var r = -Double.infinity, b = -Double.infinity
            mutating func add(_ p:Vec2) {
                x=min(x,p.x); y=min(y,p.y); r=max(r,p.x); b=max(b,p.y)
            }
            mutating func append(_ shape:VectorShape,_ world:AffineTransform) -> Bool {
                append(shape.commands,world)
            }
            mutating func append(_ commands:[PathCommand],_ world:AffineTransform) -> Bool {
                func point(_ p:Vec2) -> Bool {
                    guard VectorPointAnimation.valid(p) else { return false }
                    add(world.apply(p))
                    return true
                }
                for command in commands {
                    switch command {
                    case .move(let v),.line(let v): guard point(v) else { return false }
                    case .quad(let c,let v):guard point(c),point(v) else { return false }
                    case .cubic(let a,let b,let v):guard point(a),point(b),point(v) else { return false }
                    case .close:break
                    }
                }
                return true
            }
            func box(_ pad:Double) -> Rect? {
                let box=Rect(minX:x-pad,minY:y-pad,maxX:r+pad,maxY:b+pad)
                guard !box.isEmpty,box.width>0,box.height>0,
                      [box.minX,box.minY,box.maxX,box.maxY].allSatisfy({ $0.isFinite && abs($0)<1e8 }) else { return nil }
                return box
            }
        }

        // A pressure contour wholly inside the control hull's bounding
        // box cannot change the camera. Border contours still use the
        // renderer's InkRibbon, with its original round caps and miters.
        private struct Outlined {
            let cap:Int
            let pad:Double
            let solid:[Int:InkRibbon.Solid]
            let width:[Int:Double]
            // Local controls are contiguous in PointEditing order.
            // Construct drawable contours only along exposed borders.
            let windows:[Int:Range<Int>]
            let direct:Part?
            let art:VectorArt
            init?(_ layer:Layer,bind:BindPose?) {
                guard layer.kind == .vector,let source=layer.art,source.shapes.count<=512,
                      source.hasInk,!layer.hasSmartPaint,!layer.hasCurvers,layer.jointPatch==nil,
                      !source.hasLiquidShapes,!source.hasBucketRegions,!source.hasArtTracks,
                      !source.hasAnimatedInk,(try? source.validateInk()) != nil else { return nil }
                var limit=source.shapes.reduce(0) { $0+$1.commands.count }
                guard limit<=8192 else { return nil }
                let count=source.shapes.reduce(0) { $0+($1.ink==nil ? 0 : $1.commands.count) }
                cap=min(160,8192/max(1,count))
                var weights=[Int:Double]()
                var strokes=[Int:InkRibbon.Solid]()
                for (i,shape) in source.shapes.enumerated() {
                    guard let p=shape.ink else { continue }
                    let color=HexColor.parse(shape.strokeHex ?? "#202531")
                    guard !p.hasNoise,p.stops.allSatisfy({ HexColor.parse($0.hex)==color }) else { return nil }
                    var weight=InkProfile().stop(0,on:shape,at:nil).width
                    var divisions=[Int:Int]()
                    for stop in p.stops {
                        weight=max(weight,stop.width,stop.segmentWidths?.max() ?? 0)
                        divisions[stop.command]=(stop.segmentWidths?.count ?? 0)+1
                    }
                    guard weight.isFinite else { return nil }
                    weights[i]=weight
                    strokes[i]=InkRibbon.Solid(p,on:shape,rest:shape,cap:cap)
                    // A visible interval emits at most eight commands, even
                    // with both caps. Respect the full path's work limit.
                    var last=Vec2.zero,origin=Vec2.zero
                    let hidden=Set(p.hiddenEdges)
                    for (j,c) in shape.commands.enumerated() {
                        if case .move(let v)=c { origin=v; last=v; continue }
                        let end=c.endPoint ?? origin
                        if !hidden.contains(j) {
                            guard let n=try? InkRibbon.steps(c,from:last,to:end,cap:cap,divisions:divisions[j] ?? 1) else { return nil }
                            limit+=8*n
                            guard limit<=32768 else { return nil }
                        }
                        last=end
                    }
                }
                solid=strokes
                width=weights
                let plan=Part(layer,ink:true,bind:bind)
                var spans=[Int:Range<Int>]()
                if let plan {
                    var offset=0
                    for (index,shape) in source.shapes.enumerated() {
                        let end=offset+PointEditing.points(in:VectorArt(shapes:[shape])).count
                        if weights[index] != nil {
                            guard end>offset else { return nil }
                            spans[index]=offset..<end
                        }
                        offset=end
                    }
                    guard offset==plan.rest.count else { return nil }
                }
                windows=spans
                direct=plan
                art=source
                pad=(source.shapes.map { $0.strokeWidth/2 }.max() ?? 0)+1
            }

            func bounds(_ id:UUID,pose:Pose) -> Rect? {
                guard pose.depthPlanes==nil,pose.time.isFinite,pose.switchDrawings[id]==nil,
                      let layer=pose.layerAt(id),let world=pose.layerTransform[id],
                      world.array.allSatisfy({ $0.isFinite && abs($0)<1e7 }) else { return nil }
                var all=Extent()
                var pens=[(Int,Extent,Double)]()
                let drawing:VectorArt?,points:[Vec2]?
                if let direct,let linked=direct.boundPoints(in:pose) {
                    points=linked
                    drawing=nil
                    for vertex in linked {
                        guard VectorPointAnimation.valid(vertex) else { return nil }
                        all.add(world.apply(vertex))
                    }
                    for (i,window) in windows {
                        guard let w=width[i] else { return nil }
                        var hull=Extent()
                        for vertex in linked[window] { hull.add(world.apply(vertex)) }
                        pens.append((i,hull,w))
                    }
                } else {
                    guard let posed=VectorPointPose(layer:layer,pose:pose)?.posed,
                          posed.shapes.count==art.shapes.count else { return nil }
                    drawing=posed
                    points=nil
                    for (i,shape) in posed.shapes.enumerated() {
                        if let w=width[i] {
                            var hull=Extent()
                            guard hull.append(shape,world),hull.x.isFinite else { return nil }
                            all.add(Vec2(hull.x,hull.y)); all.add(Vec2(hull.r,hull.b))
                            pens.append((i,hull,w))
                        } else if !all.append(shape,world) { return nil }
                    }
                }
                let sx=abs(world.a)+abs(world.c),sy=abs(world.b)+abs(world.d)
                for (index,hull,w) in pens {
                    // Bézier samples are convex combinations. Nib radius is
                    // <= w/2, miter extension <= radius/0.6 and round cap
                    // controls <= (1+kappa)*radius. Include rounding margin.
                    let dx=(w+0.001)*(sx+1e-8),dy=(w+0.001)*(sy+1e-8)
                    if hull.x-dx>all.x,hull.r+dx<all.r,hull.y-dy>all.y,hull.b+dy<all.b { continue }
                    let shape:VectorShape
                    if let drawing { shape=drawing.shapes[index] }
                    else {
                        guard let points,let span=windows[index],
                              let line=VectorArt(shapes:[art.shapes[index]])
                                .replacingPositions(Array(points[span]))?.shapes.first else { return nil }
                        shape=line
                    }
                    guard let p=shape.ink else { return nil }
                    if let commands=solid[index]?.outline(shape) {
                        guard all.append(commands,world) else { return nil }
                        continue
                    }
                    var outlines=[VectorShape]()
                    do {
                        try InkRibbon(profile:p,time:pose.time,projectRate:pose.project.frameRate)
                            .append(shape,rest:art.shapes[index],cap:cap,to:&outlines)
                    } catch { return nil }
                    for outline in outlines where !all.append(outline,world) { return nil }
                }
                return all.box(pad)
            }
        }

        /// The film actor's binding grid is fixed even while a cuff
        /// changes shape. Build it once per scan, using Pose's rest
        /// transforms and the same painted vertex weights as the editor.
        private struct BindPose {
            let rest:[UUID:AffineTransform]
            let lengths:[UUID:Double]
            init?(_ p:Project,layers:[Layer]) {
                guard layers.contains(where:{ $0.kind == .vector && $0.boundBoneIDs.count>1 && $0.art != nil }),
                      p.actionInstanceList.isEmpty,!p.linkedSceneList.contains(where:{ $0.actionPlayback != nil }) else {
                    return nil
                }
                rest=Pose.unprojected(project:p,time:0).boneRest
                lengths=Dictionary(p.bones.map { ($0.id,$0.length) },uniquingKeysWith:{ first,_ in first })
            }
        }

        private struct Flexible {
            struct Tap {
                let slot:Int
                let weight,factor:Double
            }
            struct Span {
                let point:Int
                let taps:Range<Int>
            }
            let taps:[Tap]
            let spans:[Span]
            let bones:[UUID]
            let offsets:[AffineTransform?]

            init?(_ layer:Layer,bind:BindPose,bones:[UUID],count:Int,points:[Vec2],indices:[Int]) {
                let grid=layer.meshSpec()
                guard (1...256).contains(grid.columns),(1...256).contains(grid.rows),
                      (grid.columns+1)*(grid.rows+1)<=4096,
                      [grid.bounds.minX,grid.bounds.minY,grid.bounds.width,grid.bounds.height]
                        .allSatisfy({ $0.isFinite && abs($0)<1e8 }) else { return nil }
                let mesh=MeshBuilder.build(bounds:grid.bounds,columns:grid.columns,rows:grid.rows,
                    bones:Array(bones.prefix(count)),mode:layer.bindingMode,rest:bind.rest,
                    lengths:bind.lengths,overrides:layer.weightOverrides)
                var taps=[Tap](),spans=[Span]()
                taps.reserveCapacity(indices.count*5)
                spans.reserveCapacity(indices.count)
                for point in indices {
                    let q=points[point],first=taps.count
                    guard VectorPointAnimation.valid(q) else { return nil }
                    let triangle=MeshBuilder.triangle(at:q,bounds:grid.bounds,columns:grid.columns,rows:grid.rows)
                    for (vertex,factor) in triangle where factor>0 {
                        guard mesh.vertices.indices.contains(vertex) else { return nil }
                        let v=mesh.vertices[vertex]
                        var total=0.0
                        for (slot,w) in zip(v.boneIndex,v.boneWeight) where w>0 && bones.indices.contains(slot) {
                            taps.append(Tap(slot:slot,weight:w,factor:factor))
                            total+=w
                        }
                        if total<0.001 { taps.append(Tap(slot:-1,weight:1,factor:factor)) }
                    }
                    spans.append(Span(point:point,taps:first..<taps.count))
                }
                self.bones=bones
                self.offsets=bones.indices.map { layer.bindInverse(slot:$0) }
                self.spans=spans
                self.taps=taps
            }

            func apply(_ points:inout [Vec2],in pose:Pose) {
                let palette=bones.indices.map { index -> AffineTransform in
                    let m=pose.skinMatrix(forBone:bones[index])
                    return offsets[index].map { m * $0 } ?? m
                }
                // Preserve vertex order and both multiplies. Combining
                // weights first changes the last bit of camera bounds.
                for span in spans {
                    var a=0.0,b=0.0,c=0.0,d=0.0,x=0.0,y=0.0
                    for j in span.taps {
                        let tap=taps[j],f=tap.factor,w=tap.weight
                        if tap.slot<0 { a+=f; d+=f; continue }
                        let m=palette[tap.slot]
                        a+=m.a*w*f; b+=m.b*w*f
                        c+=m.c*w*f; d+=m.d*w*f
                        x+=m.tx*w*f; y+=m.ty*w*f
                    }
                    let m=AffineTransform(a:a,b:b,c:c,d:d,tx:x,ty:y)
                    points[span.point]=m.apply(points[span.point])
                }
            }
        }

        private struct Binding {
            let bone:UUID?
            let offset:AffineTransform?
            let slots:[Int]
        }
        private struct Part {
            let rest:[Vec2]
            let track:VectorPointAnimation?
            let binding:[Binding]
            let flexible:Flexible?
            let curve:LimbCurveSamples?
            let corrections:[SmartShapeTrack]
            let pad:Double
            init?(_ layer:Layer,ink:Bool=false,bind:BindPose?=nil) {
                guard layer.kind == .vector,let art=layer.art,!art.isEmpty,
                      art.shapes.count<=512,art.shapes.reduce(0,{ $0+$1.commands.count })<=8192,
                      !layer.hasSmartPaint,!layer.hasCurvers,!layer.hasPaintKeys,
                      !art.hasArtTracks,!art.hasRadiusKeys,art.hasInk==ink,!art.hasBucketRegions,
                      !art.hasLiquidShapes,layer.pinOverlayCount==nil,layer.jointPatch==nil,
                      !layer.tags.contains(LiveCloth.enabled) || layer.tags.contains(LiveCloth.paused) else { return nil }
                let bones=Array(layer.skinBaseIDs.prefix(60))
                let flexible=min(bones.count,max(0,layer.flexibleBoneCount ?? bones.count))
                let guide=PointEditing.points(in:art)
                guard !guide.isEmpty else { return nil }
                var groups=[Int:[Int]]()
                var elastic=[Int]()
                for (i,point) in guide.enumerated() {
                    let shape=art.shapes[point.ref.shape]
                    let owner=point.ref.command-(point.ref.role == .controlOut ? 1 : 0)
                    let slot:Int
                    if !bones.isEmpty,let rig=shape.pointRig,rig.count==shape.commands.count,
                       rig.indices.contains(owner),rig[owner] != -2 {
                        slot=bones.indices.contains(rig[owner]) ? rig[owner] : -1
                    } else if flexible<2 { slot=flexible-1 }
                    else { elastic.append(i); continue }
                    groups[slot,default:[]].append(i)
                }
                rest=guide.map(\.position)
                curve=LimbCurveSamples.eligible(layer,art) ? LimbCurveSamples(art,points:rest) : nil
                if elastic.isEmpty { self.flexible=nil }
                else {
                    let input=curve?.rest ?? rest
                    let slots=curve==nil ? elastic : Array(input.indices)
                    guard curve==nil || groups.isEmpty,
                          let bind,let mesh=Flexible(layer,bind:bind,bones:bones,count:flexible,
                                                     points:input,indices:slots) else { return nil }
                    self.flexible=mesh
                }
                let topology=art.pointTopology
                corrections=(layer.smartShapes ?? []).filter { $0.topology==topology }
                track=layer.hasPointKeys && layer.pointAnimation?.topology==topology ? layer.pointAnimation : nil
                binding=groups.map { slot,indices in
                    guard slot>=0 else { return Binding(bone:nil,offset:nil,slots:indices) }
                    return Binding(bone:bones[slot],offset:layer.bindInverse(slot:slot),slots:indices)
                }
                pad=(art.shapes.map { $0.strokeWidth/2 }.max() ?? 0)+1
            }

            // A pressure nib is constructed after skinning and before
            // the layer transform. Keep the two spaces distinct even
            // under nonuniform scale or a reflected actor.
            func boundPoints(in pose:Pose) -> [Vec2]? {
                var points=track?.positions(at:pose.time) ?? rest
                guard points.count==rest.count else { return nil }
                if !corrections.isEmpty {
                    // Smart Shapes are sampled in animated local space.
                    // Accumulate all dials first, then add to the key
                    // once as VectorPointPose does for an edited limb.
                    var delta=Array(repeating:Vec2.zero,count:points.count)
                    let rotations=pose.dialRotations
                    for track in corrections {
                        guard let angle=rotations[track.driver] else { continue }
                        track.stops.sampleDial(at:angle) { stop,weight in
                            for (i,d) in zip(stop.indices,stop.deltas) where points.indices.contains(i) {
                                delta[i]+=d*(weight*stop.strength)
                            }
                        }
                    }
                    for i in points.indices { points[i]+=delta[i] }
                }
                if let curve {
                    guard let expanded=curve.evaluate(points) else { return nil }
                    points=expanded
                }
                flexible?.apply(&points,in:pose)
                for group in binding {
                    guard let bone=group.bone else { continue }
                    var local=pose.skinMatrix(forBone:bone)
                    if let offset=group.offset { local=local*offset }
                    for i in group.slots { points[i]=local.apply(points[i]) }
                }
                return points
            }

            func bounds(_ id:UUID,pose:Pose) -> Rect? {
                guard pose.depthPlanes==nil,pose.time.isFinite,pose.switchDrawings[id]==nil,
                      let world=pose.layerTransform[id],world.array.allSatisfy(\.isFinite) else { return nil }
                var all=Extent()
                // Plain filled shapes and pressure strokes share the
                // exact same deformation before the pen is expanded.
                // Evaluate the shape dials and the mesh in local space.
                if flexible != nil || !corrections.isEmpty {
                    guard let points=boundPoints(in:pose) else { return nil }
                    for point in points {
                        guard VectorPointAnimation.valid(point) else { return nil }
                        let v=world.apply(point)
                        guard v.x.isFinite,v.y.isFinite else { return nil }
                        all.add(v)
                    }
                    return all.box(pad)
                }
                let points=track?.positions(at:pose.time) ?? rest
                guard points.count==rest.count else { return nil }
                for group in binding {
                    var local=AffineTransform.identity
                    if let bone=group.bone {
                        local=pose.skinMatrix(forBone:bone)
                        if let offset=group.offset { local=local*offset }
                    }
                    for i in group.slots {
                        let v=world.apply(local.apply(points[i]))
                        guard v.x.isFinite,v.y.isFinite else { return nil }
                        all.add(v)
                    }
                }
                return all.box(pad)
            }
        }

        private let parts:[UUID:Part]
        private let ink:[UUID:Outlined]
        init(_ project:Project,layers:[Layer]) {
            let ids=Set(layers.map(\.id))
            var plans=[UUID:Part](),pens=[UUID:Outlined]()
            let bind=BindPose(project,layers:layers)
            var remaining=200_000
            for layer in project.layers where remaining>0 && ids.contains(layer.id) {
                if let part=Part(layer,bind:bind) {
                    let cost=part.rest.count+(part.flexible?.taps.count ?? 0)+(part.curve?.rest.count ?? 0)
                    guard cost<=remaining else { continue }
                    plans[layer.id]=part
                    remaining-=cost
                } else if let pen=Outlined(layer,bind:bind) {
                    let taps=pen.direct?.flexible?.taps.count ?? 0
                    let cost=pen.art.shapes.reduce(taps) { $0+3*$1.commands.count }
                    guard cost<=remaining else { continue }
                    pens[layer.id]=pen
                    remaining-=cost
                }
            }
            parts=plans
            ink=pens
        }
        #if ANIMUSE_FILM_HOST
        func boundInk(_ id:UUID) -> Bool { ink[id]?.direct != nil }
        func curved(_ id:UUID) -> Bool { parts[id]?.curve != nil }
        func boundPaint(_ id:UUID) -> Bool {
            guard let plan=parts[id] else { return false }
            return plan.flexible != nil || !plan.corrections.isEmpty
        }
        func boundMesh(_ id:UUID) -> Bool { parts[id]?.flexible != nil || ink[id]?.direct?.flexible != nil }
        func linkedPositions(_ id:UUID,in pose:Pose) -> [Vec2]? {
            parts[id]?.boundPoints(in:pose) ?? ink[id]?.direct?.boundPoints(in:pose)
        }
        #endif
        func bounds(_ id:UUID,pose:Pose) -> Rect? {
            direct(id,pose:pose) ?? EvaluatedFraming.bounds(id,pose:pose)
        }
        func direct(_ id:UUID,pose:Pose) -> Rect? {
            parts[id]?.bounds(id,pose:pose) ?? ink[id]?.bounds(id,pose:pose)
        }
    }

    // Resolve matte-only members once per project before frame scans.
    static func members(in p:Project) throws -> [UUID:Layer] {
        var result = [UUID:Layer]()
        for layer in try MemberMask.resolve(p.sortedLayers) {
            guard result.updateValue(layer,forKey:layer.id) == nil else {
                throw Problem.duplicateLayer
            }
        }
        return result
    }
    enum Problem: Error { case duplicateLayer }
}

/// Secondary movement for the director's bound wardrobe. Playback, scrubbing
/// and offline rendering evaluate the same bounded interval without retaining
/// mutable simulation state or evaluating a recursive project pose.
enum LiveCloth {
    static let enabled = "director:live-cloth"
    static let paused = "director:cloth-baked"
    static let anatomy = "director:body:"
    static let floorTag = "director:cloth-floor:"
    static let floorSource = "director:cloth-floor-source:"
    static let role = "director:cloth-part:"
    static let historyWindow = 0.35 // seconds of transform history for the live ripple

    struct Capsule {
        let a:Vec2
        let b:Vec2
        let radius:Double

        // Keep the swept displacement outside a supporting half-plane.
        // Already-overlapping paint may belong on opposite depth planes.
        func fraction(_ p:Vec2,_ delta:Vec2) -> Double {
            let line = b-a
            let u = min(1,max(0,(p-a).dot(line)/max(1e-9,line.dot(line))))
            let normal = p-(a+line*u)
            let distance = normal.length
            let toward = -delta.dot(normal)
            guard distance >= radius,toward > 1e-9 else { return 1 }
            return min(1,(distance-radius)*distance/toward)
        }

        // Both endpoints can miss a narrow wrist crossed by a long hem.
        // Separate the whole edge from the axis, then bound both swept ends
        // against the same supporting plane.
        func edge(_ p:Vec2,_ q:Vec2,_ nextP:Vec2,_ nextQ:Vec2) -> Double {
            if min(p.x,q.x,nextP.x,nextQ.x) > max(a.x,b.x)+radius ||
               max(p.x,q.x,nextP.x,nextQ.x) < min(a.x,b.x)-radius ||
               min(p.y,q.y,nextP.y,nextQ.y) > max(a.y,b.y)+radius ||
               max(p.y,q.y,nextP.y,nextQ.y) < min(a.y,b.y)-radius { return 1 }
            func nearest(_ x:Vec2,_ y:Vec2,_ z:Vec2) -> Vec2 {
                let d = z-y
                return y+d*min(1,max(0,(x-y).dot(d)/max(1e-10,d.dot(d))))
            }
            var n = p-nearest(p,a,b)
            func consider(_ v:Vec2) {
                if v.dot(v) < n.dot(n) { n = v }
            }
            consider(q-nearest(q,a,b))
            consider(nearest(a,p,q)-a)
            consider(nearest(b,p,q)-b)
            guard n.length > 1e-7 else { return 1 }
            let unit = n.normalized
            let plane = max(a.dot(unit),b.dot(unit))+radius
            let d0 = p.dot(unit)-plane,d1 = q.dot(unit)-plane
            guard min(d0,d1) >= -1e-7 else { return 1 }
            let s0 = (p-nextP).dot(unit),s1 = (q-nextQ).dot(unit)
            return min(1,s0 > 1e-8 ? max(0,d0)/s0 : 1,s1 > 1e-8 ? max(0,d1)/s1 : 1)
        }
    }

    static func polygon(_ shape:VectorShape) -> [Vec2] {
        var result = [Vec2]()
        for cmd in shape.commands {
            switch cmd {
            case .move(let p):
                guard result.isEmpty else { return [] }
                result.append(p)
            case .line(let p): result.append(p)
            case .quad(let a,let b):
                guard let p = result.last else { return [] }
                for i in 1...6 {
                    let t = Double(i)/6
                    result.append(p.lerp(a,t).lerp(a.lerp(b,t),t))
                }
            case .cubic(let a,let b,let c):
                guard let p = result.last else { return [] }
                for i in 1...8 {
                    let t = Double(i)/8
                    let mid = a.lerp(b,t)
                    result.append(p.lerp(a,t).lerp(mid,t).lerp(mid.lerp(b.lerp(c,t),t),t))
                }
            case .close: break
            }
        }
        if result.first == result.last && !result.isEmpty { result.removeLast() }
        return result
    }

    // A pair of non-neighbouring boundary segments cannot close a gap
    // faster than its largest endpoint-relative speed. Common translation
    // cancels. Leave a small clearance even between opposing thin folds.
    static func selfLimit(_ ring:[Vec2],_ next:[Vec2]) -> Double {
        let n = ring.count
        guard n == next.count,n >= 4 else { return 1 }
        guard n <= 192 else { return 0 }
        let v = zip(ring,next).map { $0.1-$0.0 }
        var gain = 1.0
        for i in 0..<(n-2) {
            let j = i+1
            for k in (i+2)..<n {
                let l = (k+1)%n
                if l == i { continue }
                let speed = max((v[i]-v[k]).length,(v[i]-v[l]).length,
                                (v[j]-v[k]).length,(v[j]-v[l]).length)
                guard speed > 1e-7 else { continue }
                let margin = speed*gain+1.5
                if max(ring[i].x,ring[j].x)+margin < min(ring[k].x,ring[l].x) ||
                   max(ring[k].x,ring[l].x)+margin < min(ring[i].x,ring[j].x) ||
                   max(ring[i].y,ring[j].y)+margin < min(ring[k].y,ring[l].y) ||
                   max(ring[k].y,ring[l].y)+margin < min(ring[i].y,ring[j].y) { continue }
                let d = min(ring[i].distanceToSegment(ring[k],ring[l]),ring[j].distanceToSegment(ring[k],ring[l]),
                            ring[k].distanceToSegment(ring[i],ring[j]),ring[l].distanceToSegment(ring[i],ring[j]))
                if d > 1e-6 { gain = min(gain,(d-min(1.5,0.25*d))/speed) }
            }
        }
        return gain
    }

    // Bound a short run of edges over the entire linear interpolation.
    // Each swept edge stays in the hull of its four endpoint positions.
    // A gap wider than the maximum narrow-phase margin is safe even for
    // two shapes crossing between frames. Include the closing edge too.
    private struct Sweep {
        let edges:Range<Int>
        let box:Rect

        static func runs(_ ring:[Vec2],_ next:[Vec2]) -> [Self] {
            stride(from:0,to:ring.count,by:4).map { first in
                let end=min(first+4,ring.count)
                var box=Rect(center:ring[first],size:.zero)
                for i in first...end {
                    let j=i==ring.count ? 0 : i
                    box=box.union(Rect(center:ring[j],size:.zero)).union(Rect(center:next[j],size:.zero))
                }
                return Self(edges:first..<end,box:box)
            }
        }

        func clear(of other:Self) -> Bool {
            box.maxX+1.5 < other.box.minX || other.box.maxX+1.5 < box.minX ||
            box.maxY+1.5 < other.box.minY || other.box.maxY+1.5 < box.minY
        }
    }

    // Two closed paint islands can be disjoint even when their bounding boxes
    // overlap (e.g. diagonal pleats, or a tab in the opening of a U-shaped hem).
    // A nil result means already touching/overlapping authored paint, not a
    // simulated collision. Never separate a deliberate highlight from its fill.
    private static func interLobeLimit(_ a:[Vec2],_ va:[Vec2],_ first:[Sweep],
                                       _ b:[Vec2],_ vb:[Vec2],_ second:[Sweep],budget:inout Int) -> Double? {
        func contains(_ q:Vec2,in ring:[Vec2]) -> Bool {
            var inside = false
            var p = ring[ring.count-1]
            for r in ring {
                if (p.y > q.y) != (r.y > q.y),
                   q.x < p.x+(r.x-p.x)*(q.y-p.y)/(r.y-p.y) { inside.toggle() }
                p = r
            }
            return inside
        }
        budget -= a.count+b.count
        guard budget >= 0 else { return 0 }
        if contains(a[0],in:b) || contains(b[0],in:a) { return nil }
        var limit = 1.0
        for left in first {
            for right in second {
                if left.clear(of:right) {
                    budget -= 1
                    guard budget >= 0 else { return 0 }
                    continue
                }
                for i in left.edges {
                    let j = (i+1)%a.count, da = a[j]-a[i]
                    for k in right.edges {
                        budget -= 1
                        guard budget >= 0 else { return 0 }
                        let l = (k+1)%b.count, db = b[l]-b[k]
                        // On a fixed separating axis all four endpoint differences
                        // are affine in the shared interpolation fraction. Bounding
                        // those differences holds over the WHOLE interval, even if
                        // the edge crosses its neighbour and exits before frame end.
                        // Because any one axis is sufficient, use the largest valid
                        // allowance. Parallel collinear segments also need a tangent.
                        var separated = false, best = 0.0
                        func axis(_ direction:Vec2) {
                            let length = direction.length
                            guard length > 1e-10 else { return }
                            let d = direction/length
                            let p = (a[i]-b[k]).dot(d), qa = da.dot(d), qb = db.dot(d)
                            let low = p+min(0,qa)-max(0,qb), high = p+max(0,qa)-min(0,qb)
                            let sign:Double
                            let gap:Double
                            if low > 1e-8 { sign = 1; gap = low }
                            else if high < -1e-8 { sign = -1; gap = -high }
                            else { return }
                            separated = true
                            let margin = min(1.5,gap*0.25)
                            var cap = 1.0
                            func bound(_ initial:Double,_ relative:Vec2) {
                                let closing = -sign*relative.dot(d)
                                if closing > 0 { cap = min(cap,(sign*initial-margin)/closing) }
                            }
                            bound(p,va[i]-vb[k]); bound(p-qb,va[i]-vb[l])
                            bound(p+qa,va[j]-vb[k]); bound(p+qa-qb,va[j]-vb[l])
                            best = max(best,cap)
                        }
                        axis(.unitX)
                        if best < limit || !separated { axis(.unitY) }
                        if best < limit || !separated { axis(da.perpendicular) }
                        if best < limit || !separated { axis(db.perpendicular) }
                        if best < limit || !separated { axis(da) }
                        if best < limit || !separated { axis(db) }
                        // With no separating axis these segments start in contact.
                        // Keep walking AFTER a candidate reduction; a later edge can
                        // reveal an intentional overlap of the two source shapes.
                        guard separated else { return nil }
                        limit = min(limit,best)
                    }
                }
            }
        }
        return limit
    }

    static func surfaceLimit(_ base:VectorArt,_ proposed:VectorArt,
                             matrix:AffineTransform,obstacles:[Capsule]) -> Double {
        guard base.shapes.count == proposed.shapes.count else { return 0 }
        var gain = 1.0, budget = 48_000
        // Separate initially disjoint lobes of a garment as well. Nested
        // highlights and trim are deliberately painted over the base.
        var lobes = [(bounds:Rect,velocity:Rect,ring:[Vec2],deltas:[Vec2],sweeps:[Sweep])]()
        var interLobeBudget = 48_000
        func barrier(_ gap:Double,_ closing:Double) -> Double {
            guard gap > 1e-6 else { return 0 }
            return closing > 1e-8 ? min(1,(gap-min(1.5,gap*0.25))/closing) : 1
        }
        for (a,b) in zip(base.shapes,proposed.shapes) {
            let ring = polygon(a)
            guard ring.count <= 192 else { return 0 }
            budget -= ring.count*ring.count
            guard budget >= 0 else { return 0 }
            let next = polygon(b)
            guard next.count == ring.count,ring.count >= 3 else { return 0 }
            gain = min(gain,selfLimit(ring,next))
            let box = Rect.bounding(points:ring)
            let deltas = zip(ring,next).map { $0.1-$0.0 }
            let v = Rect.bounding(points:deltas)
            let sweeps=Sweep.runs(ring,next)
            for (other,speed,prior,velocities,priorSweeps) in lobes {
                interLobeBudget -= 1
                guard interLobeBudget >= 0 else { return 0 }
                let x = max(barrier(box.minX-other.maxX,speed.maxX-v.minX),
                            barrier(other.minX-box.maxX,v.maxX-speed.minX))
                let y = max(barrier(box.minY-other.maxY,speed.maxY-v.minY),
                            barrier(other.minY-box.maxY,v.maxY-speed.minY))
                if x > 0 || y > 0 { gain = min(gain,max(x,y)); continue }
                // Equal translational velocity cannot change relative contact.
                if speed.width == 0,speed.height == 0,v.minX == speed.minX,
                   v.maxX == speed.maxX,v.minY == speed.minY,v.maxY == speed.maxY { continue }
                if let cap = interLobeLimit(ring,deltas,sweeps,prior,velocities,priorSweeps,budget:&interLobeBudget) {
                    if cap <= 0 { return 0 }
                    gain = min(gain,cap)
                }
            }
            lobes.append((box,v,ring,deltas,sweeps))
            let from = ring.map { matrix.apply($0) }
            let to = next.map { matrix.apply($0) }
            for i in from.indices {
                let j = (i+1)%from.count
                for body in obstacles {
                    gain = min(gain,body.edge(from[i],from[j],to[i],to[j]))
                    if gain <= 1e-8 { return 0 }
                }
            }
        }
        return gain
    }

    static func stage(_ layer:Layer,_ pose:Pose) -> AffineTransform? {
        guard let m = pose.layerTransform[layer.id] else { return nil }
        return (pose.depthPlanes?[layer.id]?.projection.inverted ?? .identity)*m
    }

    static func colliders(_ layers:[Layer],pose:Pose) -> [Capsule] {
        var out = [Capsule]()
        for layer in layers {
            guard let tag = layer.tags.first(where:{ $0.hasPrefix(anatomy) }),
                  let world = stage(layer,pose),let id = layer.boundBoneIDs.first,
                  !pose.inactiveBoneIDs.contains(id),pose.isVisible(layer) else { continue }
            let label = String(tag.dropFirst(anatomy.count))
            let box = layer.art?.bounds ?? layer.bounds
            let scaled = min(world.scaleX,world.scaleY)
            if label == "头" || label == "躯干" {
                let m = world*pose.skinMatrix(forBone:id)
                let r = min(box.width*0.35,box.height*(label == "头" ? 0.39 : 0.24))
                out.append(.init(a:m.apply(Vec2(box.center.x,box.minY+r)),
                                 b:m.apply(Vec2(box.center.x,box.maxY-r)),radius:r*min(m.scaleX,m.scaleY)))
            } else if ["近腿","远腿","近臂","远臂","尾"].contains(label) {
                let width = min(36,min(box.width,box.height)*0.28)
                var tip:Vec2?
                if layer.boundBoneIDs.count > 1 {
                    for boneID in layer.boundBoneIDs.prefix(3) {
                        guard let bone = pose.project.bone(boneID),pose.boneWorld[boneID] != nil else { continue }
                        let a = world.apply(pose.boneHead(bone)),b = world.apply(pose.boneTail(bone))
                        let r = min(width*scaled,0.32*a.distance(to:b))
                        out.append(.init(a:a,b:b,radius:max(1,r)))
                        tip = b
                    }
                } else {
                    let m = world*pose.skinMatrix(forBone:id)
                    let end = (PointEditing.points(in:layer.art ?? VectorArt(shapes:[])).map(\.position)
                        .max { $0.distance(to:layer.pivot) < $1.distance(to:layer.pivot) }) ?? box.center
                    let b = m.apply(end)
                    out.append(.init(a:m.apply(layer.pivot),b:b,radius:width*scaled))
                    tip = b
                }
                if let tip,label != "尾" {
                    out.append(.init(a:tip,b:tip,radius:max(2,width*scaled*0.86)))
                }
            }
        }
        return out
    }

    // The long, low-frequency swing lives in the editable point keys.
    // Integrate a shorter, faster ripple against the current root motion.
    // At a hold boundary no force is carried into a different shot.
    static func ripple(time:Double,keys:[VectorPointKey],rate:Double,
                       position:(Double)->Vec2,axis:Vec2) -> Double {
        guard rate > 0,rate <= 240,time.isFinite,!keys.isEmpty else { return 0 }
        var lo = 0,hi = keys.count
        while lo < hi {
            let mid = (lo+hi)/2
            if keys[mid].time <= time { lo = mid+1 } else { hi = mid }
        }
        guard lo > 0,lo < keys.count,!keys[lo-1].hold else { return 0 }
        var start = lo-1
        while start > 0,lo-start <= 10,!keys[start-1].hold { start -= 1 }
        let span = min(historyWindow,time-keys[start].time)
        guard span > 1e-6 else { return 0 }
        var end = lo
        while end < keys.count-1,end < lo+3,!keys[end].hold { end += 1 }
        let fade = min(1,(keys[end].time-time)*rate/3,span*rate/3)
        let steps = max(1,Int(ceil(span*rate)))
        let h = span/Double(steps)
        let sub = max(1,Int(ceil(h*120)))
        let dt = h/Double(sub)
        var prior = position(time-span)
        var x = 0.0,v = 0.0
        for i in 1...steps {
            let p = position(time-span+h*Double(i))
            let speed = (p-prior).dot(axis)/(h*max(0.0001,axis.dot(axis)))
            prior = p
            let target = max(-7,min(7,-speed*0.016))
            for _ in 0..<sub {
                v += ((target-x)*900-v*38)*dt
                x += v*dt
            }
        }
        return min(9,max(-9,x))*fade
    }

    static func evaluate(layer:Layer,authored:VectorArt,pose:Pose) -> VectorArt {
        guard layer.tags.contains(enabled),!layer.tags.contains(paused),
              layer.bindingMode == .rigid,layer.boundBoneIDs.count == 1,
              let id = layer.boundBoneIDs.first,let base = layer.art,let track = layer.pointAnimation,
              let parent = layer.parentID,let root = pose.layerAt(parent),
              root.tags.contains("director:drawn-rig"),pose.isVisible(layer),
              let world = stage(layer,pose),pose.boneWorld[id] != nil,
              let floorText = layer.tags.first(where:{ $0.hasPrefix(floorTag) }),
              let archivedFloor = Double(floorText.dropFirst(floorTag.count)),archivedFloor.isFinite else { return authored }
        var ground=archivedFloor
        if let source=layer.tags.first(where:{ $0.hasPrefix(floorSource) }),
           let anchor=UUID(uuidString:String(source.dropFirst(floorSource.count))),
           let track=pose.layerAt(anchor)?.anim.y {
            let height=track.value(at:pose.time)
            if height.isFinite { ground=height }
        }
        let m = world*pose.skinMatrix(forBone:id)
        guard layer.bindInverse(slot:0) == nil,!layer.hasPointRig,!layer.hasCurvers,
              !layer.hasSmartShapes,layer.pinOverlayCount == nil else { return authored }
        let rest = PointEditing.points(in:base).map(\.position)
        let baked = PointEditing.points(in:authored).map(\.position)
        guard rest.count == baked.count,(3...4096).contains(rest.count) else { return authored }
        let box = Rect.bounding(points:rest)
        let seam = box.minY+box.height*(layer.tags.contains(role+"后发") ? 0.42 : 0.18)
        let span = box.maxY-seam
        guard span > 1 else { return authored }
        let probe = Vec2(box.center.x,seam+0.7*span)
        func place(_ p:Vec2,_ l:Layer,_ t:Double) -> Vec2 {
            let a = l.anim,q = p-l.pivot
            let local = Vec2(q.x*a.scaleX.value(at:t),q.y*a.scaleY.value(at:t))
            let angle = a.rotation.value(at:t)*Angle.deg2rad
            return l.pivot+Vec2(a.x.value(at:t),a.y.value(at:t))+local.rotated(by:angle)
        }
        let wave = ripple(time:pose.time,keys:track.keys,rate:pose.project.frameClock.rate,
                          position:{ t in place(place(probe,layer,t),root,t) },axis:m.applyVector(.unitX))
        if abs(wave) < 1e-9 && baked == rest { return authored }
        let obstacles = colliders(pose.project.layers,pose:pose)
        var candidate = baked,gain = 1.0
        for i in rest.indices where rest[i].y > seam {
            let u = min(1,(rest[i].y-seam)/span)
            let dx = min(0.10*span,9)*wave/9*u*u
            candidate[i] += Vec2(dx,-0.5*dx*dx/(span*u))
            let p = m.apply(rest[i]),delta = m.applyVector(candidate[i]-rest[i])
            if delta.y > 1e-9 { gain = min(gain,max(0,(ground-p.y)/delta.y)) }
            for obstacle in obstacles { gain = min(gain,obstacle.fraction(p,delta)) }
        }
        guard let attempt = authored.replacingPositions(candidate) else { return authored }
        gain = min(gain,surfaceLimit(base,attempt,matrix:m,obstacles:obstacles))
        var result = baked
        for i in rest.indices where rest[i].y > seam {
            result[i] = rest[i].lerp(candidate[i],gain)
        }
        return authored.replacingPositions(result) ?? authored
    }
}
