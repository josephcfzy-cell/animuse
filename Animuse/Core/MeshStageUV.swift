import Foundation

extension MeshStage.UVAtlas {
    /// Work in the undeformed model's coordinates only. Recompute neither UVs
    /// on a turntable nor their chart boundaries after keying a vertex.
    static func box(_ part: MeshStage.SceneObject) throws -> Self {
        guard let v = part.vertices.first else { throw MeshStage.Failure.geometry }
        var lo = v, hi = v
        for p in part.vertices {
            for k in 0..<3 { lo[k] = min(lo[k],p[k]); hi[k] = max(hi[k],p[k]) }
        }
        var points = [SIMD2<Double>](), faces = [MeshStage.Triangle]()
        var table = [SIMD2<Double>:Int]()
        for (i,f) in part.triangles.enumerated() {
            if i.isMultiple(of: 256) { try Task.checkCancellation() }
            let v = part.vertices
            let n = MeshStage.cross(v[f.y]-v[f.x],v[f.z]-v[f.x])
            var axis = 2
            for k in 0...1 where abs(n[k]) > abs(n[axis]) { axis = k }
            let x = axis == 0 ? 2 : 0, y = axis == 1 ? 2 : 1
            var result = MeshStage.Triangle.zero
            for j in 0..<3 {
                let p = v[f[j]]
                let u = (p[x]-lo[x])/(hi[x]-lo[x]), w = (p[y]-lo[y])/(hi[y]-lo[y])
                let uv = SIMD2((n[axis] < 0) != (axis == 0) ? 1-u : u,axis == 1 ? 1-w : w)
                guard u.isFinite, w.isFinite else { throw MeshStage.Failure.surface }
                if let index = table[uv] { result[j] = index }
                else { result[j] = points.count; table[uv] = points.count; points.append(uv) }
            }
            faces.append(result)
        }
        return Self(points: points,faces: faces,automatic: true)
    }

    /// Scale and rotate about the texture centre, then translate in OBJ units.
    func transformed() -> [SIMD2<Double>] {
        guard turn != 0 || scale != .init(repeating: 1) || offset != .zero else { return points }
        let centre = SIMD2<Double>(repeating: 0.5)
        let angle = turn * .pi / 180, c = cos(angle), s = sin(angle)
        return points.map {
            let p = ($0-centre)*scale
            return centre + SIMD2(p.x*c-p.y*s,p.x*s+p.y*c) + offset
        }
    }

    static let channels: [String: WritableKeyPath<Self,Double>] = [
        "uvx": \.offset.x, "uvy": \.offset.y, "uscale": \.scale.x,
        "vscale": \.scale.y, "uvturn": \.turn, "tile": \.tile
    ]
}

extension MeshStage.SceneObject {
    /// Texture coordinates are not material names. No path from a source OBJ,
    /// colour, image bytes, external URLs or hidden source asset names are emitted.
    func appendOBJFaces(to text: inout String,vertexBase: Int,uvBase: Int) throws {
        if let atlas = pose.atlas {
            for p in atlas.transformed() {
                guard abs(p.x) <= 65536, abs(p.y) <= 65536 else { throw MeshStage.Failure.limit }
                text += "vt \(p.x) \(p.y)\n"
            }
        }
        for (i,t) in triangles.enumerated() {
            if i.isMultiple(of: 512) {
                try Task.checkCancellation()
                guard text.utf8.count <= MeshStage.maximumBytes else { throw MeshStage.Failure.limit }
            }
            var line = "f"
            let uv = pose.atlas?.faces[i]
            for j in 0..<3 {
                line += " \(t[j]+vertexBase)"
                if let uv, uv[j] >= 0 { line += "/\(uv[j]+uvBase)" }
            }
            text += line + "\n"
        }
    }
}
