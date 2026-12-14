import Foundation

/// Finite 2D cloth in stage pixels, +Y down. Each side owns a distinct
/// material vertex along the seam. Welds only constrain their positions:
/// releasing a stitch never drops a face or draws an artificial cutout.
/// Bake to existing, editable vector paths, not a playback-only simulation.
enum ClothStage {
    typealias Layout = VectorPointAnimation.ClothLayout

    enum Trigger: String, CaseIterable {
        case none, frame, strain
        var title: String {
            switch self {
            case .none: return "保持缝合"
            case .frame: return "指定帧"
            case .strain: return "拉伸阈值"
            }
        }
    }

    struct Settings: Equatable {
        var first = 0, last = 47
        var columns = 6, rows = 4, seam = 3
        var pins = [0,6]
        var wind = 160.0, gravity = 360.0, pull = 160.0
        var stiffness = 0.54, damping = 3.0
        var floorY = 0.0
        var trigger = Trigger.none
        var threshold = 0.0
        /// How many stitch vertices to release, starting at the bottom edge.
        var depth = 0
        var releaseInterval = 0 // frames per stitch, zero = simultaneous

        var layout: Layout { Layout(columns:columns,rows:rows,seam:seam,pins:pins.sorted()) }
        var valid: Bool {
            guard first >= 0, last > first, last <= 20_736_000, last-first <= 240,
                  layout.valid, abs(wind) <= 4096, abs(gravity) <= 4096,
                  (0...4096).contains(pull), (0.05...1).contains(stiffness),
                  (0...20).contains(damping), (0...65_536).contains(floorY)
            else { return false }
            guard (0...60).contains(releaseInterval) else { return false }
            if trigger == .none { return depth == 0 && threshold == 0 && releaseInterval == 0 }
            guard (1...(rows+1)).contains(depth),
                  !pins.contains(where:{ $0 % (columns+1) == seam && $0 / (columns+1) > rows-depth }) else { return false }
            if trigger == .frame {
                guard let frame = Int(exactly:threshold) else { return false }
                return first <= frame && frame < last
            }
            return (0.0001...2).contains(threshold)
        }
    }

    enum Problem: LocalizedError {
        case settings, source, obstacle, topology, bounds, budget, contact, inversion, pinned
        var errorDescription: String? {
            switch self {
            case .settings: return "请核对帧区间、2–10 格、缝列、钉点及断开条件。释放段不可设钉点。"
            case .source: return "请选择没有骨骼、引用、蒙版、动作、变形、节点键或锚点标记的根级矢量层。支持 XY 位移，不支持旋转、缩放和修饰器。"
            case .obstacle: return "圆形障碍需静止、无绑定的独立根层，半径至少 4 px。初始布料、障碍与地面不能相交。"
            case .topology: return "首个形状须为轴对齐矩形，其上可有最多 31 个内部凸多边形。只支持闭合纯色填充，无描边、渐变、笔刷或液态合成。"
            case .bounds: return "每格宽高须在 4–2048 px 内，且长宽比不能超过 6:1。"
            case .budget: return "网格、画稿或模拟时间过大。请缩短区间、简化花纹或减少网格。"
            case .contact: return "接触未收敛或约束过紧。请降低速度或移开障碍。"
            case .inversion: return "布面发生翻折。请降低外力、减慢钉点运动或提高刚度。"
            case .pinned: return "钉点进入了障碍或穿过地面。请调整位移轨。"
            }
        }
    }

    struct Report {
        let frames: Int, faces: Int, points: Int, steps: Int
        let released: Int, firstRelease: Int?
        let maxGap: Double, maxStrain: Double
        let floorSteps: Int, circleSteps: Int
        var summary: String {
            let tear = firstRelease.map { "从第 \($0) 帧起解除 \(released) 个缝点" } ?? "未断开"
            return "\(faces) 面 · \(frames) 个节点帧 · 每帧 \(points) 点 · \(tear) · 最大开缝 \(String(format:"%.2f",maxGap)) px · 地面接触 \(floorSteps) 步 · 圆障接触 \(circleSteps) 步"
        }
    }

    /// Fast UI filter. Whole-document ownership and artwork checked again at bake.
    static func candidate(_ l: Layer) -> Bool {
        RigidStage.candidate(l) && l.kind == .vector && l.art?.isEmpty == false && l.art?.hasPointLabels != true &&
        !l.hasPointRig && l.hasPoseOffsets == false && l.weightOverrides == nil &&
        l.maskStencils.isEmpty && l.psdBinding == nil && !l.tags.contains(where:{ $0.hasPrefix("animuse:linked:") })
    }

    static func fixedCandidate(_ l: Layer) -> Bool {
        RigidStage.candidate(l) && l.anim.x.keys.isEmpty && l.anim.y.keys.isEmpty &&
        !l.hasPointRig && l.hasPoseOffsets == false && l.weightOverrides == nil
    }

    private static func checkDrivers(_ l: Layer, in p: Project) throws {
        let a = l.anim
        guard !p.linkedSceneList.contains(where:{ $0.layers.values.contains(l.id) }),
              !p.smartBoneList.contains(where:{ $0.enabled && $0.targets.contains(where:{ $0.targetID == l.id }) }),
              !p.actionInstanceList.contains(where:{ instance in
                  p.actionList.contains { $0.id == instance.clipID && $0.layers[l.id] != nil }
              }),
              !p.layers.contains(where:{ $0.pathFollow?.guide == l.id || $0.maskStencils.contains(where:{ $0.source == l.id }) }),
              a.rotation.keys.isEmpty, a.scaleX.keys.isEmpty, a.scaleY.keys.isEmpty else { throw Problem.source }
        for k in [a.x,a.y,a.rotation,a.scaleX,a.scaleY] {
            guard !k.isMuted, !k.isDiscrete, k.modifier == nil, k.keys.count <= 8192,
                  k.keys.allSatisfy({ $0.time >= 0 && $0.time.isFinite && abs($0.value) <= 100_000 }),
                  zip(k.keys,k.keys.dropFirst()).allSatisfy({ $0.time < $1.time }) else { throw Problem.source }
        }
    }

    private struct Disk {
        let center: Vec2
        let radius: Double
    }

    private struct Edge {
        let a: Int, b: Int
        let length: Double
        let diagonal: Bool
    }

    private struct Face {
        let a: Int, b: Int, c: Int
    }

    /// Regular grid, plus one private right-side seam vertex per row.
    private struct Mesh {
        let layout: Layout
        let dx: Double, dy: Double
        let rest: [Vec2]
        let movable: [Double]
        let side: [Double]
        let stitches: [(Int,Int)]
        let edges: [Edge]
        let faces: [Face]

        init(_ layout: Layout, rect: Rect) throws {
            self.layout = layout
            let w = layout.columns, h = layout.rows, seam = layout.seam
            let pitch = rect.width / Double(w), height = rect.height / Double(h)
            guard (4...2048).contains(pitch), (4...2048).contains(height),
                  max(pitch,height) <= 6*min(pitch,height) else { throw Problem.bounds }
            dx = pitch; dy = height
            let pinned = Set(layout.pins), size = (w+1)*(h+1)
            var vertices = [Vec2](), inv = [Double](), sides = [Double](), pairs = [(Int,Int)]()
            for i in 0..<(size+h+1) {
                let duplicate = i >= size
                let r = duplicate ? i-size : i/(w+1)
                let c = duplicate ? seam : i%(w+1)
                vertices.append(Vec2(rect.minX + Double(c)*pitch,rect.minY + Double(r)*height))
                inv.append(pinned.contains(r*(w+1)+c) ? 0 : 1)
                sides.append(duplicate || c > seam ? 1 : -1)
                if duplicate { pairs.append((r*(w+1)+seam,i)) }
            }
            var links = [Edge](), triangles = [Face]()
            func add(_ a: Int, _ b: Int, shear: Bool = false) {
                links.append(Edge(a:a,b:b,length:vertices[b].distance(to:vertices[a]),diagonal:shear))
            }
            for r in 0..<h {
                for c in 0..<w {
                    let a = c == seam ? size+r : r*(w+1)+c
                    let b = r*(w+1)+c+1
                    let d = c == seam ? size+r+1 : (r+1)*(w+1)+c
                    let e = b+w+1
                    add(a,b); add(a,d)
                    if r == h-1 { add(d,e) }
                    if c == seam-1 || c == w-1 { add(b,e) }
                    add(b,d,shear:true); add(a,e,shear:true)
                    triangles.append(Face(a:a,b:b,c:d))
                    triangles.append(Face(a:b,b:e,c:d))
                }
            }
            rest = vertices; movable = inv; side = sides
            stitches = pairs; edges = links; faces = triangles
        }
    }

    /// Barycentric UV attachment for each authored path anchor.
    private struct Vertex {
        let face: Face
        let u: Double, v: Double
        func sample(_ p: [Vec2]) -> Vec2 {
            let origin = p[face.a]
            if u == 0 && v == 0 { return origin }
            if u == 1 && v == 0 { return p[face.b] }
            if u == 0 && v == 1 { return p[face.c] }
            return origin + (p[face.b]-origin)*u + (p[face.c]-origin)*v
        }
    }

    private static func cross(_ a: Vec2, _ b: Vec2) -> Double { a.x*b.y-a.y*b.x }
    private static func area(_ q: [Vec2]) -> Double {
        guard q.count >= 3 else { return 0 }
        var sum = 0.0
        for i in 1..<(q.count-1) { sum += cross(q[i]-q[0],q[i+1]-q[0]) }
        return sum * 0.5
    }

    private static func polygon(_ shape: VectorShape) throws -> [Vec2] {
        guard shape.liquidMode == .normal, shape.liquidHollow != true, shape.ink == nil,
              shape.paintStyle == nil, shape.gradient == nil, shape.strokeHex == nil || shape.strokeWidth == 0,
              shape.pointRig == nil, (0...1).contains(shape.opacity),
              (4...66).contains(shape.commands.count), case .close = shape.commands.last,
              case let .move(a) = shape.commands[0], VectorPointAnimation.valid(a) else { throw Problem.topology }
        var points = [a]
        for command in shape.commands.dropFirst().dropLast() {
            guard case let .line(b) = command, VectorPointAnimation.valid(b) else { throw Problem.topology }
            points.append(b)
        }
        if points.last == a { points.removeLast() }
        guard points.count >= 3, Set(points).count == points.count, abs(area(points)) >= 1e-4 else { throw Problem.topology }
        if area(points) < 0 { points.reverse() }
        // Check against all half-planes (not just neighboring turns: stars
        // can have a consistent turn while crossing their own edges).
        for i in points.indices {
            let start = points[i], edge = points[(i+1)%points.count]-start
            guard points.allSatisfy({ cross(edge,$0-start) >= -1e-8 }) else { throw Problem.topology }
        }
        return points
    }

    private static func clip(_ subject: [Vec2], to triangle: [Vec2]) -> [Vec2] {
        var result = subject
        for i in 0..<3 {
            guard var previous = result.last else { return [] }
            let a = triangle[i], edge = triangle[(i+1)%3]-a
            var prev = cross(edge,previous-a)
            var next = [Vec2]()
            for current in result {
                let now = cross(edge,current-a)
                if (now >= 0) != (prev >= 0) {
                    next.append(previous.lerp(current,prev/(prev-now)))
                }
                if now >= 0 { next.append(current) }
                previous = current; prev = now
            }
            result.removeAll(keepingCapacity:true)
            for p in next where (result.last?.distance(to:p) ?? 1) > 1e-8 { result.append(p) }
            if result.count > 1, result[0].distance(to:result[result.count-1]) < 1e-8 { result.removeLast() }
        }
        return result
    }

    /// Each original shape remains one paintable shape. All its material
    /// pieces share one compound path so touching edges do not alpha fringe.
    private static func attach(_ art: VectorArt, layout: Layout) throws -> (Mesh,VectorArt,[Vertex]) {
        guard (1...32).contains(art.shapes.count), !art.hasArtTracks, !art.hasLiquidShapes else { throw Problem.topology }
        let sources = try art.shapes.map(polygon)
        let box = Rect.bounding(points:sources[0])
        guard sources[0].count == 4, sources[0].allSatisfy({ ($0.x == box.minX || $0.x == box.maxX) && ($0.y == box.minY || $0.y == box.maxY) }),
              sources.allSatisfy({ $0.allSatisfy(box.contains) }),
              art.shapes[0].opacity > 0, HexColor.parse(art.shapes[0].fillHex).a > 0 else { throw Problem.topology }
        let mesh = try Mesh(layout,rect:box)
        var vertices = [Vertex](), shapes = art.shapes
        for i in sources.indices {
            var commands = [PathCommand](), covered = 0.0
            for f in mesh.faces {
                let a = mesh.rest[f.a], b = mesh.rest[f.b], c = mesh.rest[f.c]
                let triangle = [a,b,c]
                let piece = i == 0 ? triangle : clip(sources[i],to:triangle)
                let magnitude = area(piece)
                if magnitude <= 1e-9 { continue }
                covered += magnitude
                let denominator = cross(b-a,c-a)
                for (index,point) in piece.enumerated() {
                    let u = cross(point-a,c-a)/denominator
                    let v = cross(b-a,point-a)/denominator
                    vertices.append(Vertex(face:f,u:u,v:v))
                    commands.append(index == 0 ? .move(point) : .line(point))
                }
                commands.append(.close)
                guard vertices.count <= 4096 else { throw Problem.budget }
            }
            let expected = area(sources[i])
            guard !commands.isEmpty, abs(covered-expected) <= max(1e-6,expected * 1e-8) else { throw Problem.topology }
            shapes[i].commands = commands
        }
        return (mesh,VectorArt(shapes:shapes),vertices)
    }

    private struct Solver {
        let mesh: Mesh
        let settings: Settings
        let disk: Disk?
        var position: [Vec2], velocity: [Vec2]
        var steps = 0, floorSteps = 0, circleSteps = 0
        var firstRelease: Int?
        var released = 0
        var maxGap = 0.0, maxStrain = 0.0

        init(mesh: Mesh, settings: Settings, origin: Vec2, disk: Disk?) throws {
            self.mesh = mesh; self.settings = settings; self.disk = disk
            position = mesh.rest.map { $0+origin }
            velocity = Array(repeating:.zero,count:position.count)
            let box = Rect.bounding(points:position)
            guard settings.floorY == 0 || box.maxY <= settings.floorY else { throw Problem.obstacle }
            if let d = disk {
                let q = Vec2(min(box.maxX,max(box.minX,d.center.x)),min(box.maxY,max(box.minY,d.center.y)))
                guard d.center.distance(to:q) >= d.radius,
                      settings.floorY == 0 || d.center.y+d.radius <= settings.floorY else { throw Problem.obstacle }
            }
        }

        /// Project closest points of whole edges, not just the vertex sites.
        /// Barycentric weights distribute the correction while pins stay fixed.
        mutating func projectCircle(_ d: Disk, check: Bool) throws -> Bool {
            var hit = false
            for e in mesh.edges {
                let a = position[e.a], b = position[e.b], center = d.center
                if min(a.x,b.x) > center.x+d.radius || max(a.x,b.x) < center.x-d.radius ||
                   min(a.y,b.y) > center.y+d.radius || max(a.y,b.y) < center.y-d.radius { continue }
                let line = b-a
                let t = min(1,max(0,(center-a).dot(line)/max(1e-12,line.dot(line))))
                let v = a + line*t-center
                let dist = v.length, depth = d.radius-dist
                if depth <= 1e-9 { continue }
                if check {
                    guard depth < 0.02 else { throw Problem.contact }
                    continue
                }
                let wa = mesh.movable[e.a]*(1-t), wb = mesh.movable[e.b]*t
                let weight = wa*(1-t)+wb*t
                guard dist > 1e-8, weight > 1e-8 else { throw Problem.pinned }
                let correction = v*(depth/(dist*weight))
                position[e.a] += correction*wa
                position[e.b] += correction*wb
                hit = true
            }
            return hit
        }

        mutating func projectFloor() throws -> Bool {
            let plane = settings.floorY
            guard plane != 0 else { return false }
            var contact = false
            for i in position.indices where position[i].y > plane {
                guard mesh.movable[i] > 0 else { throw Problem.pinned }
                position[i].y = plane
                contact = true
            }
            return contact
        }

        mutating func sew() {
            let count = mesh.stitches.count - released
            for (a,b) in mesh.stitches.prefix(count) {
                let average = (position[a]+position[b])*0.5
                position[a] = average; position[b] = average
            }
        }

        mutating func substep(dt: Double, time: Double, frame: Int, offset: Vec2) throws {
            guard !Task.isCancelled else { throw CancellationError() }
            steps += 1
            let old = position
            let decay = exp(-settings.damping*dt)
            let gust = settings.wind*(1+0.35*sin(time*5.1)+0.18*sin(time*9.7))
            let limit = min(mesh.dx,mesh.dy,disk?.radius ?? .infinity)*0.75
            for i in position.indices {
                if mesh.movable[i] == 0 {
                    position[i] = mesh.rest[i]+offset
                } else {
                    let accel = Vec2(gust + settings.pull*mesh.side[i], settings.gravity)
                    position[i] += (velocity[i]*decay + accel*dt)*dt
                }
                guard position[i].distance(to:old[i]) <= limit else { throw Problem.contact }
            }

            // Measure opening strain across two adjacent rest cells, before
            // projection. A failed stitch releases the configured seam section.
            if firstRelease == nil, settings.trigger != .none {
                var strain = 0.0
                for (left,_) in mesh.stitches.suffix(settings.depth) {
                    let width = position[left-1].distance(to:position[left+1])
                    strain = max(strain,width/(2*mesh.dx)-1)
                }
                maxStrain = max(maxStrain,strain)
                if settings.trigger == .frame ? Double(frame) >= settings.threshold : strain >= settings.threshold {
                    firstRelease = frame
                }
            }
            if let first = firstRelease {
                released = settings.releaseInterval == 0 ? settings.depth :
                    min(settings.depth,1 + max(0,frame-first)/settings.releaseInterval)
            }
            var floorHit = false, circleHit = false
            // Alternating Gauss-Seidel sweeps reduce directional bias.
            // Explicit shear links prevent the lattice from becoming a chain.
            let k = settings.stiffness
            for iteration in 0..<8 {
                let backwards = !iteration.isMultiple(of:2)
                for j in mesh.edges.indices {
                    let edge = mesh.edges[backwards ? mesh.edges.count-1-j : j]
                    let a = edge.a, b = edge.b
                    let wa = mesh.movable[a], wb = mesh.movable[b]
                    if wa+wb == 0 { continue }
                    let delta = position[b]-position[a]
                    let length = delta.length
                    guard length > 1e-8 else { throw Problem.inversion }
                    let rate = edge.diagonal ? k*0.23 : k
                    let correction = delta*((length-edge.length)*rate/(length*(wa+wb)))
                    position[a] += correction*wa
                    position[b] -= correction*wb
                }
                sew()
                if let disk, try projectCircle(disk,check:false) { circleHit = true }
                if try projectFloor() { floorHit = true }
                sew()
            }
            if let disk {
                // Additional contact-only passes to settle a stitched edge
                // straddling a disk without shrinking the plate or moving pins.
                for _ in 0..<10 {
                    if try !projectCircle(disk,check:false) { break }
                    circleHit = true
                    if try projectFloor() { floorHit = true }
                    sew()
                }
                _ = try projectCircle(disk,check:true)
            }
            if circleHit { circleSteps += 1 }
            if floorHit { floorSteps += 1 }
            let areaLimit = mesh.dx*mesh.dy*0.02
            for tri in mesh.faces {
                let a = position[tri.a]
                guard cross(position[tri.b]-a,position[tri.c]-a) >= areaLimit else { throw Problem.inversion }
            }
            for i in position.indices {
                velocity[i] = (position[i]-old[i])/dt
                if settings.floorY > 0 && position[i].y == settings.floorY { velocity[i].x *= exp(-8*dt) }
            }
        }
    }

    @discardableResult
    static func bake(_ input: Settings, layerID: UUID, circleID: UUID? = nil, in p: inout Project) throws -> Report {
        guard input.valid else { throw Problem.settings }
        let frames = try PhysicsKeys.window(input.first,input.last,in:p)
        guard let index = p.layerIndex(layerID), candidate(p.layers[index]), let original = p.layers[index].art
        else { throw Problem.source }
        let source = p.layers[index]
        try checkDrivers(source,in:p)
        let (mesh,drawing,vertices) = try attach(original,layout:input.layout)
        var disk: Disk?
        if let id = circleID {
            guard id != layerID, let l = p.layer(id), fixedCandidate(l),
                  l.bounds.width > 0, l.bounds.height > 0, VectorPointAnimation.valid(l.bounds.center) else { throw Problem.obstacle }
            try checkDrivers(l,in:p)
            let radius = max(l.bounds.width,l.bounds.height)/2
            guard (4...65_536).contains(radius) else { throw Problem.obstacle }
            disk = Disk(center:l.bounds.center,radius:radius)
        }
        func offset(_ t: Double) -> Vec2 {
            Vec2(source.anim.x.isEmpty ? 0 : source.anim.x.value(at:t),
                 source.anim.y.isEmpty ? 0 : source.anim.y.value(at:t))
        }
        let clock = p.frameClock
        let ticks = max(1,Int(ceil(clock.seconds(1)*120 - 1e-10)))
        let dt = clock.seconds(1)/Double(ticks)
        let totalSteps = (frames.count-1)*ticks
        guard totalSteps <= 2400, totalSteps*mesh.edges.count <= (disk == nil ? 1_000_000 : 650_000),
              vertices.count*frames.count <= 1_000_000 else { throw Problem.budget }
        let start = offset(clock.seconds(input.first))
        guard VectorPointAnimation.valid(start) else { throw Problem.source }
        var solver = try Solver(mesh:mesh,settings:input,origin:start,disk:disk)
        var track = VectorPointAnimation(art:drawing)
        track.clothLayout = input.layout
        var moved = false
        for f in frames {
            let t = clock.seconds(f)
            if f != input.first {
                for j in 1...ticks {
                    let tickTime = j == ticks ? t : clock.seconds(f-1)+Double(j)*dt
                    try solver.substep(dt:dt,time:tickTime,frame:f-1,offset:offset(tickTime))
                }
            }
            let origin = offset(t)
            var local = mesh.rest
            for i in local.indices where mesh.movable[i] > 0 {
                local[i] = solver.position[i]-origin
                if local[i].distance(to:mesh.rest[i]) > 1e-7 { moved = true }
            }
            for (a,b) in mesh.stitches { solver.maxGap = max(solver.maxGap,local[a].distance(to:local[b])) }
            let coords = vertices.map { $0.sample(local) }
            track.keys.append(VectorPointKey(time:t,positions:coords,easing:.linear))
        }
        guard moved else { throw PhysicsKeys.Problem.unchanged }
        guard !Task.isCancelled else { throw CancellationError() }
        var draft = p
        draft.layers[index].art = drawing
        draft.layers[index].bounds = drawing.bounds
        draft.layers[index].pointAnimation = track
        try ProjectFile.validate(draft)
        p = draft
        return Report(frames:frames.count,faces:mesh.faces.count,points:vertices.count,steps:solver.steps,
                      released:solver.released,firstRelease:solver.firstRelease,
                      maxGap:solver.maxGap,maxStrain:solver.maxStrain,floorSteps:solver.floorSteps,circleSteps:solver.circleSteps)
    }

    /// Measure gaps directly from current editable keys. A timeline retime or
    /// artist's correction changes the answer; a tag alone is never evidence.
    struct Reading {
        let layout: Layout
        let keys: Int
        let left: [Vec2], right: [Vec2]
        var gaps: [Double] { zip(left,right).map { $0.distance(to:$1) } }
        var open: Int { gaps.filter { $0 > 0.01 }.count }
        var maxGap: Double { gaps.max() ?? 0 }
    }
    static func read(_ l: Layer, at time: Double) -> Reading? {
        guard let track = l.pointAnimation, let layout = track.clothLayout, layout.valid,
              l.kind == .vector,
              track.topology.first == String(repeating:"MLLZ",count:layout.rows*layout.columns*2),
              let q = track.positions(at:time), q.count >= 6*layout.rows*layout.columns else { return nil }
        var left = [Vec2](), right = [Vec2]()
        for r in 0...layout.rows {
            let last = r == layout.rows
            let start = (min(r,layout.rows-1)*layout.columns+layout.seam)*6
            left.append(q[start-6+(last ? 4 : 1)])
            right.append(q[start+(last ? 2 : 0)])
        }
        return Reading(layout:layout,keys:track.keys.count,left:left,right:right)
    }
}
