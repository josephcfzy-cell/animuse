import Foundation

/// Editable model space (+Y up, +Z towards the pinhole). No external resource
/// resolution: an OBJ carries only geometry and numeric texture coordinates.
extension MeshStage {
    static let maximumBytes = 2 * 1024 * 1024
    static let tag = "animuse:mesh-stage"
    static let frameTag = "animuse:mesh-frame"

    static func dot(_ a: Point, _ b: Point) -> Double { a.x*b.x + a.y*b.y + a.z*b.z }
    static func cross(_ a: Point, _ b: Point) -> Point {
        Point(a.y*b.z - a.z*b.y, a.z*b.x - a.x*b.z, a.x*b.y - a.y*b.x)
    }
    static func length(_ a: Point) -> Double { sqrt(dot(a,a)) }

    /// Reject self-intersections (including touching non-neighbouring segments)
    /// before ear clipping. A fan is incorrect for concave illustrations.
    private static func triangulate(_ original: [Vec2]) throws -> [Triangle] {
        guard (3...256).contains(original.count) else { throw Failure.path }
        let box = Rect.bounding(points: original), scale = max(box.width, box.height)
        guard scale > 1e-10, scale.isFinite else { throw Failure.path }
        let p = original.map { ($0 - box.center) / scale }
        let n = p.count, eps = 1e-11
        func orient(_ a: Int, _ b: Int, _ c: Int) -> Double {
            let v = p[b] - p[a], w = p[c] - p[a]
            return v.x*w.y - v.y*w.x
        }
        var area = 0.0
        for a in 0..<n {
            let b = (a + 1) % n
            area += orient(0,a,b)
            guard p[a].distance(to: p[b]) > eps else { throw Failure.path }
            for c in (a+1)..<n {
                let d = (c+1) % n
                if b == c || d == a { continue }
                let ac = orient(a,b,c), ad = orient(a,b,d), ca = orient(c,d,a), cb = orient(c,d,b)
                if (ac * ad < 0 && ca * cb < 0) ||
                    (abs(ac) < eps && p[c].distanceToSegment(p[a],p[b]) < eps) ||
                    (abs(ad) < eps && p[d].distanceToSegment(p[a],p[b]) < eps) ||
                    (abs(ca) < eps && p[a].distanceToSegment(p[c],p[d]) < eps) ||
                    (abs(cb) < eps && p[b].distanceToSegment(p[c],p[d]) < eps) { throw Failure.path }
            }
        }
        guard abs(area) > eps else { throw Failure.path }
        var order = Array(0..<n), faces = [Triangle]()
        let winding = area > 0 ? 1.0 : -1.0
        while order.count > 2 {
            let m = order.count
            for i in 0..<m {
                let a = order[(i+m-1)%m], b = order[i], c = order[(i+1)%m]
                guard orient(a,b,c) * winding > eps else { continue }
                if order.contains(where: { k in
                    k != a && k != b && k != c && orient(a,b,k)*winding >= -eps &&
                    orient(b,c,k)*winding >= -eps && orient(c,a,k)*winding >= -eps
                }) { continue }
                faces.append(Triangle(a,b,c))
                order.remove(at: i)
                break
            }
            guard m > order.count else { throw Failure.path }
        }
        return faces
    }

    /// OBJ n-gons are projected onto their dominant plane; refuse a non-planar
    /// face rather than invent a tessellation that changes the artist's surface.
    private static func polygon(_ indices: [Int], vertices: [Point]) throws -> [Triangle] {
        guard indices.count > 3 else { return [Triangle(indices[0],indices[1],indices[2])] }
        let base = vertices[indices[0]]
        let pts = indices.map { vertices[$0] - base }
        var normal = Point.zero
        for i in 1..<pts.count { normal += cross(pts[i-1],pts[i]) }
        guard length(normal) > 1e-16 else { throw Failure.geometry }
        normal /= length(normal)
        let tolerance = max(1e-9, (pts.map(length).max() ?? 0) * 1e-5)
        guard pts.allSatisfy({ abs(dot($0, normal)) <= tolerance }) else { throw Failure.geometry }
        let flat = pts.map { v -> Vec2 in
            if abs(normal.x) > max(abs(normal.y), abs(normal.z)) { return Vec2(v.y,v.z) }
            return abs(normal.y) > abs(normal.z) ? Vec2(v.z,v.x) : Vec2(v.x,v.y)
        }
        return try triangulate(flat).map { Triangle(indices[$0.x],indices[$0.y],indices[$0.z]) }
    }

    static func obj(_ data: Data) throws -> MeshStage {
        guard (1...maximumBytes).contains(data.count), let text = String(data: data, encoding: .utf8),
              !data.contains(0) else { throw Failure.obj(1) }
        var vertices = [Point](), triangles = [Triangle](), budget = 2_000_000
        var coords = [SIMD2<Double>](), mapped = [Triangle]()
        var lineNumber = 0, dangling = 0
        let noUV = Triangle(repeating: -1)
        for line in text.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline) {
            lineNumber += 1
            if lineNumber % 128 == 0 { try Task.checkCancellation() }
            let body = line.prefix(while: { $0 != "#" })
            guard body.utf8.count <= 16_384 else { throw Failure.obj(lineNumber) }
            let words = body.split(whereSeparator: \.isWhitespace)
            guard let key = words.first else { continue }
            switch key {
            case "v":
                guard vertices.count < 8192, words.count == 4, let x = Double(words[1]),
                      let y = Double(words[2]), let z = Double(words[3]),
                      abs(x) <= 1e8, abs(y) <= 1e8, abs(z) <= 1e8 else { throw Failure.obj(lineNumber) }
                vertices.append(Point(x,y,z))
            case "vt":
                guard (2...4).contains(words.count), coords.count < 36_864 else { throw Failure.obj(lineNumber) }
                let numbers = words.dropFirst().compactMap { Double($0) }
                guard numbers.count == words.count-1, numbers.allSatisfy({ abs($0) <= 65536 }),
                      numbers.count < 3 || numbers[2] == 0 else { throw Failure.obj(lineNumber) }
                coords.append(SIMD2(numbers[0],numbers.count > 1 ? numbers[1] : 0))
            case "f":
                guard (4...257).contains(words.count),
                      triangles.count + words.count - 3 <= 12288 else { throw Failure.obj(lineNumber) }
                budget -= words.count * words.count
                guard budget >= 0 else { throw Failure.limit }
                var indices = [Int](), tex = [Int]()
                for w in words.dropFirst() {
                    let pieces = w.split(separator: "/", omittingEmptySubsequences: false)
                    guard (1...3).contains(pieces.count), let id = Int(pieces[0]), id != 0,
                          id <= vertices.count && id >= -vertices.count,
                          pieces.count == 1 || pieces.last?.isEmpty == false,
                          pieces.dropFirst().allSatisfy({ $0.isEmpty || (Int($0) ?? 0) != 0 })
                    else { throw Failure.obj(lineNumber) }
                    indices.append(id > 0 ? id - 1 : vertices.count + id)
                    if pieces.count > 1, let idx = Int(pieces[1]) {
                        if coords.isEmpty {
                            // Legacy geometry-only imports sometimes reference a
                            // missing UV table. Never fabricate UVs from such IDs.
                            dangling = lineNumber
                        } else {
                            guard idx >= -coords.count, idx != 0, idx <= coords.count else { throw Failure.obj(lineNumber) }
                            tex.append(idx > 0 ? idx-1 : coords.count+idx)
                        }
                    }
                }
                guard tex.isEmpty || tex.count == indices.count else { throw Failure.obj(lineNumber) }
                let faces: [Triangle]
                do { faces = try polygon(indices,vertices: vertices) }
                catch { throw Failure.obj(lineNumber) }
                if tex.isEmpty {
                    mapped += Array(repeating: noUV,count: faces.count)
                } else {
                    // Ear clipping may reorder corners of a concave polygon.
                    // Geometry includes a unique index for each original corner;
                    // reject repeated indices instead of trapping constructing a map.
                    var byVertex = [Int:Int]()
                    for (i,j) in zip(indices,tex) {
                        guard byVertex.updateValue(j,forKey: i) == nil else { throw Failure.obj(lineNumber) }
                    }
                    for face in faces {
                        guard let u = byVertex[face.x], let v = byVertex[face.y], let w = byVertex[face.z]
                        else { throw Failure.obj(lineNumber) }
                        mapped.append(Triangle(u,v,w))
                    }
                }
                triangles += faces
            case "g","o","s","mtllib","usemtl","vn": continue
            default: throw Failure.obj(lineNumber)
            }
        }
        if dangling > 0 && !coords.isEmpty { throw Failure.obj(dangling) }
        var mesh = MeshStage(source: "obj", vertices: vertices, triangles: triangles)
        if mapped.contains(where: { $0 != noUV }) {
            var layout = Layout()
            layout.primary.atlas = UVAtlas(points: coords,faces: mapped)
            mesh.scene = layout
        }
        try mesh.validate()
        return mesh
    }

    func exportOBJ() throws -> Data {
        try validate()
        var s = "# Animuse: model coordinates, geometry and UV only\n"
        for v in vertices { s += "v \(v.x) \(v.y) \(v.z)\n" }
        try sceneObject(0).appendOBJFaces(to: &s,vertexBase: 1,uvBase: 1)
        guard s.utf8.count <= Self.maximumBytes else { throw Failure.limit }
        return Data(s.utf8)
    }

    static func make(shape: String, vector: UUID? = nil, depth: Double = 1, in p: Project) throws -> MeshStage {
        guard (0.01...3).contains(depth), ["extrude","lathe","inflate"].contains(shape) == (vector != nil) else { throw Failure.input }
        var path: [Vec2]
        switch shape {
        case "quad":
            return MeshStage(source: "quad",
                             vertices: [Point(-1,1,0),Point(1,1,0),Point(1,-1,0),Point(-1,-1,0)],
                             triangles: [Triangle(0,1,2), Triangle(0,2,3)], yaw: 0, pitch: 0, color: "#FFFFFF")
        case "cube": path = [Vec2(-1,-1), Vec2(1,-1), Vec2(1,1), Vec2(-1,1)]
        case "prism": path = [Vec2(-1,-0.6), Vec2(1,-0.6), Vec2(0,1)]
        case "extrude", "lathe", "inflate":
            guard let l = p.layer(vector), l.kind == .vector, let first = l.art?.shapes.first,
                  !first.commands.isEmpty, first.commands.count <= 258, case .close = first.commands.last,
                  first.commands.filter({ if case .move = $0 { return true }; return false }).count == 1,
                  first.commands.filter({ if case .close = $0 { return true }; return false }).count == 1
            else { throw Failure.path }
            let lines = HTMExport.flatten(first.commands)
            guard lines.count == 1, let line = lines.first, (4...257).contains(line.count) else { throw Failure.path }
            path = line.dropLast().map { Vec2($0.x,-$0.y) }
        default: throw Failure.input
        }
        let bounds = Rect.bounding(points: path), scale = max(bounds.width,bounds.height)
        guard scale > 1e-9 && scale.isFinite else { throw Failure.path }
        path = path.map { ($0-bounds.center)/scale }
        let n = path.count
        var area = 0.0
        for i in path.indices { area += path[i].perpendicular.dot(path[(i+1)%n]) }
        if area < 0 { path.reverse() }
        var faces = try triangulate(path)
        if shape == "lathe" { return try lathe(path,depth:depth) }
        if shape == "inflate" { return try inflate(path,depth:depth) }
        let z = depth * 0.5
        let vertices = path.map { Point($0.x,$0.y,z) } + path.map { Point($0.x,$0.y,-z) }
        let back = faces.map { Triangle($0.z+n,$0.y+n,$0.x+n) }
        faces += back
        for i in 0..<n {
            let j = (i+1)%n
            faces.append(Triangle(i,i+n,j+n))
            faces.append(Triangle(i,j+n,j))
        }
        let result = MeshStage(source: shape, vertices: vertices, triangles: faces, depth: 2*z)
        try result.validate()
        return result
    }
}

extension MeshStage {
    mutating func adjustDepth(_ value: Double) throws {
        guard source != "obj", source != "quad", (0.01...3).contains(value), (0.01...3).contains(depth) else { throw Failure.input }
        let factor = value/depth
        var next = self
        for i in next.vertices.indices {
            next.vertices[i].z *= factor
            if source == "lathe" { next.vertices[i].x *= factor }
        }
        next.depth = value
        try next.validate()
        self = next
    }

    /// Revolve around the left supporting line. Weld the longitudinal seam
    /// and every on-axis pole. Consecutive on-axis edges have zero area.
    private static func lathe(_ path: [Vec2], depth: Double) throws -> MeshStage {
        let n = path.count, axis = path.map(\.x).min()!
        let segments = min(36,12288/(2*n))
        let onAxis = path.map { abs($0.x-axis) < 1e-10 }
        let starts = path.indices.filter { onAxis[$0] && !onAxis[($0+n-1)%n] }
        guard starts.count == 1 else { throw Failure.profile }
        var v = [Point](), f = [Triangle](), ring = [[Int]]()
        for i in path.indices {
            let q = path[i]
            if onAxis[i] {
                if onAxis[(i+n-1)%n] && onAxis[(i+1)%n] { ring.append([]); continue }
                ring.append(Array(repeating:v.count,count:segments))
                v.append(Point(0,q.y,0))
            } else {
                let radius = (q.x-axis)*depth
                ring.append(Array(v.count..<(v.count+segments)))
                for j in 0..<segments {
                    let theta = Double(j)*2*Double.pi/Double(segments)
                    v.append(Point(radius*cos(theta),q.y,radius*sin(theta)))
                }
            }
        }
        for i in path.indices {
            let k = (i+1)%n
            if onAxis[i] && onAxis[k] { continue }
            for j in 0..<segments {
                let h = (j+1)%segments
                let a = ring[i][j], b = ring[k][j], c = ring[k][h], d = ring[i][h]
                if b != c { f.append(Triangle(a,b,c)) }
                if a != d { f.append(Triangle(a,c,d)) }
            }
        }
        let model = MeshStage(source:"lathe",vertices:v,triangles:f,depth:depth)
        try model.validate()
        return model
    }

    /// A rounded envelope made of nested copies of a star-shaped section.
    /// Each ring follows an elliptical meridian. Test the kernel explicitly:
    /// otherwise a concave outline can fold back through the entire object.
    private static func inflate(_ path: [Vec2], depth: Double) throws -> MeshStage {
        let n = path.count
        var total = 0.0, center = Vec2.zero
        for i in path.indices {
            let a = path[i], b = path[(i+1)%n], w = a.perpendicular.dot(b)
            total += w; center += (a+b)*w
        }
        guard total > 1e-10 else { throw Failure.profile }
        center = center/(3*total)
        for i in path.indices {
            let a = path[i], b = path[(i+1)%n]
            guard (b-a).perpendicular.dot(center-a) > 1e-10 else { throw Failure.profile }
        }
        let steps = min(12,12288/(4*n)), rings = 2*steps-1
        var v = [Point(center.x,center.y,-depth/2)], f = [Triangle]()
        for j in 1...rings {
            let theta = Double(j-steps)*Double.pi/Double(2*steps)
            for p in path {
                let q = center+(p-center)*cos(theta)
                v.append(Point(q.x,q.y,sin(theta)*depth/2))
            }
        }
        let top = v.count
        v.append(Point(center.x,center.y,depth/2))
        for i in path.indices {
            let next = (i+1)%n, last = 1+(rings-1)*n
            f.append(Triangle(0,1+next,1+i))
            for j in 0..<(rings-1) {
                let a = 1+j*n+i, b = 1+j*n+next
                f.append(Triangle(a,b,b+n)); f.append(Triangle(a,b+n,a+n))
            }
            f.append(Triangle(last+i,last+next,top))
        }
        let model = MeshStage(source:"inflate",vertices:v,triangles:f,depth:depth)
        try model.validate()
        return model
    }
}
