import Foundation

extension MeshStage {
    /// Right-handed world, +Y up, +Z toward the default viewer. Precompute
    /// trig once per pose; viewing uses the exact transpose in reverse order.
    struct Orientation {
        let sx, cx, sy, cy, sz, cz: Double

        init(_ degrees: Point) {
            let d = degrees * (.pi/180)
            sx = sin(d.x); cx = cos(d.x)
            sy = sin(d.y); cy = cos(d.y)
            sz = sin(d.z); cz = cos(d.z)
        }

        func apply(_ a: Point) -> Point {
            let b = Point(cy*a.x+sy*a.z,a.y,-sy*a.x+cy*a.z)
            let c = Point(b.x,cx*b.y-sx*b.z,sx*b.y+cx*b.z)
            return Point(cz*c.x-sz*c.y,sz*c.x+cz*c.y,c.z)
        }

        func inverse(_ a: Point) -> Point {
            let b = Point(cz*a.x+sz*a.y,-sz*a.x+cz*a.y,a.z)
            let c = Point(b.x,cx*b.y+sx*b.z,-sx*b.y+cx*b.z)
            return Point(cy*c.x-sy*c.z,c.y,sy*c.x+cy*c.z)
        }
    }

    /// Normalize once against the rest geometry. A key on one vertex cannot
    /// shift the origin, scale, or pose of any other vertex in the scene.
    func worldPoints(_ part: SceneObject, frame: Int) throws -> [Point] {
        guard let first = part.vertices.first else { throw Failure.geometry }
        var lo = first, hi = first
        for v in part.vertices {
            lo = Point(min(lo.x,v.x),min(lo.y,v.y),min(lo.z,v.z))
            hi = Point(max(hi.x,v.x),max(hi.y,v.y),max(hi.z,v.z))
        }
        let center = (lo+hi)*0.5
        let radius = part.vertices.reduce(0.0) { max($0,Self.length($1-center)) }
        guard radius > 1e-10 else { throw Failure.geometry }
        let t = Double(frame)/Double(max(1,frames-1))
        let orbit = Orientation(Point(pitch,yaw+spin*t,roll))
        let pose = part.pose
        let rotation = Orientation(pose.rotation + Point(0,pose.spin*t,0))
        let translation = pose.position + pose.travel*t
        var points = part.vertices.map { ($0-center)/radius }
        for (i,keys) in Dictionary(grouping: pose.keys,by: \.vertex) {
            points[i] += Self.sampleOffset(keys,at: frame)
        }
        return points.map { orbit.apply(rotation.apply($0 * pose.scale) + translation) }
    }

    func eyePoints(_ part: SceneObject, frame: Int) throws -> [Point] {
        let pose = scene?.camera ?? Spatial()
        let t = Double(frame)/Double(max(1,frames-1))
        let eye = Point(0,0,distance) + pose.position + pose.travel*t
        let view = Orientation(pose.rotation + Point(0,pose.spin*t,0))
        return try worldPoints(part,frame: frame).map { view.inverse($0-eye) }
    }

    /// Export the actual assembled geometry at the selected sample. No camera,
    /// clipping, textures, private asset references or nested project metadata.
    func exportSceneOBJ(frame: Int, materials:Bool = false) throws -> Data {
        try validate()
        guard (0..<frames).contains(frame) else { throw Failure.input }
        var text = "# Animuse: world coordinates at frame \(frame)\n"
        if materials { text += "mtllib materials.mtl\n" }
        var first = 1, uvFirst = 1
        for index in 0..<objectCount {
            try Task.checkCancellation()
            let part = try sceneObject(index)
            let points = try worldPoints(part,frame: frame)
            text += "o object_\(index)\n"
            if materials { text += "usemtl mat_\(index)\n" }
            for v in points { text += "v \(v.x) \(v.y) \(v.z)\n" }
            try part.appendOBJFaces(to: &text,vertexBase: first,uvBase: uvFirst)
            uvFirst += part.pose.atlas?.points.count ?? 0
            guard text.utf8.count <= Self.maximumBytes else { throw Failure.limit }
            first += points.count
        }
        return Data(text.utf8)
    }

    struct Corner {
        var p: Point
        /// Homogeneous UV weights, not screen-linear texture coordinates.
        var uv: Point
    }

    /// For a convex planar quad the diagonal intersection must sample (½,½)
    /// from both triangles. Weighting the two pairs by their own diagonal
    /// fractions removes the diagonal kink even on a trapezoid. A folded quad
    /// instead uses ordinary perspective-correct triangles in 3D.
    static func quadUV(_ v: [Point]) -> [Point] {
        let plain = [Point(0,0,1),Point(1,0,1),Point(1,1,1),Point(0,1,1)]
        let a = v[2]-v[0], b = v[3]-v[1], r = v[1]-v[0]
        let n = cross(a,b), denom = dot(n,n)
        guard denom > 1e-16 else { return plain }
        let t = dot(cross(r,b),n)/denom, u = dot(cross(r,a),n)/denom
        guard (1e-6...0.999999).contains(t), (1e-6...0.999999).contains(u),
              length(v[0]+a*t-v[1]-b*u) < 1e-7 else { return plain }
        return [plain[0]/(1-t),plain[1]/(1-u),plain[2]/t,plain[3]/u]
    }

    struct ClipPlane {
        let normal: Point
        let offset: Double

        func distance(_ p: Point) -> Double { MeshStage.dot(normal,p) + offset }
    }

    /// In view space d = -z. Keep d between near/far and |x|,|y| <= d/(2*f).
    /// Never divide by the depth of a behind-eye or clipped vertex.
    static func frustum(_ l: Layout) -> [ClipPlane] {
        [.init(normal: Point(0,0,-1),offset: -l.near),
         .init(normal: Point(0,0,1),offset: l.far),
         .init(normal: Point(l.focal,0,-0.5),offset: 0),
         .init(normal: Point(-l.focal,0,-0.5),offset: 0),
         .init(normal: Point(0,l.focal,-0.5),offset: 0),
         .init(normal: Point(0,-l.focal,-0.5),offset: 0)]
    }

    static func clip(_ triangle: [Corner], to planes: [ClipPlane]) -> [Corner] {
        var polygon = triangle
        for plane in planes {
            guard var previous = polygon.last else { return [] }
            if polygon.allSatisfy({ plane.distance($0.p) >= 0 }) { continue }
            var d0 = plane.distance(previous.p)
            var clipped: [Corner] = []
            for current in polygon {
                let d1 = plane.distance(current.p)
                if (d0 < 0) != (d1 < 0) {
                    let t = d0/(d0-d1)
                    let vertex = previous.p + (current.p-previous.p)*t
                    let uv = previous.uv + (current.uv-previous.uv)*t
                    clipped.append(Corner(p: vertex,uv: uv))
                }
                if d1 >= 0 { clipped.append(current) }
                previous = current
                d0 = d1
            }
            polygon = clipped
        }
        return polygon
    }
}

extension MeshStage {
    /// Display one handle for an arbitrary mesh, all four on a quad. Offscreen
    /// points stay editable through the numeric inspector.
    func handles(object: Int, vertex: Int, frame: Int,stage: StageEye? = nil) throws -> [Int:Vec2] {
        try validate()
        guard (0..<frames).contains(frame) else { throw Failure.input }
        let part = try sceneObject(object)
        guard projectRadius == stage?.radius else { throw Failure.stageCamera }
        var result = [Int:Vec2]()
        if let stage {
            let points = try worldPoints(part,frame:frame)
            for i in points.indices where part.source == "quad" || i == vertex {
                if let v = try? stage.project(points[i]) {
                    result[i] = Vec2(0.5-v.x/v.z,0.5+v.y/v.z)
                }
            }
            return result
        }
        let p = try eyePoints(part,frame: frame)
        let l = scene ?? Layout(), planes = Self.frustum(l)
        for i in p.indices where part.source == "quad" || i == vertex {
            let v = p[i]
            guard planes.allSatisfy({ $0.distance(v) >= 0 }) else { continue }
            result[i] = Vec2(0.5-v.x*l.focal/v.z,0.5+v.y*l.focal/v.z)
        }
        return result
    }

    /// Unproject through camera, stage orbit and nonuniform object transform.
    /// Dragging holds the selected vertex at its current *eye* depth.
    mutating func dragVertex(object: Int, vertex: Int, frame: Int, target: Vec2, stage: StageEye? = nil) throws {
        try validate()
        guard (0..<frames).contains(frame), (0...1).contains(target.x), (0...1).contains(target.y)
        else { throw Failure.input }
        let part = try sceneObject(object)
        guard part.vertices.indices.contains(vertex) else { throw Failure.input }
        guard projectRadius == stage?.radius else { throw Failure.stageCamera }
        let l = scene ?? Layout(), t = Double(frame)/Double(max(1,frames-1))
        let stageDelta: Point
        if let stage {
            // Hold the vertex at its existing world Z; unproject the requested
            // film-gate point before undoing orbit and local object transforms.
            let v = try stage.project(worldPoints(part,frame:frame)[vertex])
            guard target.x > 0, target.x < 1, target.y > 0, target.y < 1 else { throw Failure.stageFraming }
            stageDelta = Point((target.x-0.5)*(-v.z)-v.x,(0.5-target.y)*(-v.z)-v.y,0) / (stage.a * stage.radius)
        } else {
            let v = try eyePoints(part,frame: frame)[vertex]
            guard (l.near...l.far).contains(-v.z) else { throw Failure.input }
            let goal = Point((target.x-0.5)*(-v.z)/l.focal,(0.5-target.y)*(-v.z)/l.focal,v.z)
            let camera = Orientation(l.camera.rotation + Point(0,l.camera.spin*t,0))
            stageDelta = camera.apply(goal-v)
        }
        let orbit = Orientation(Point(pitch,yaw+spin*t,roll))
        let local = Orientation(part.pose.rotation + Point(0,part.pose.spin*t,0))
        let delta = local.inverse(orbit.inverse(stageDelta)) / part.pose.scale
        let old = try vertexOffset(object: object,vertex: vertex,frame: frame)
        try setVertexKey(object: object,vertex: vertex,frame: frame,offset: old+delta)
    }
}

extension MeshStage {
    /// Project onto the track's *unwarped* sheet along rays from the animated
    /// project eye. The normal sheet homography (Metal/HTML) then aims those
    /// same rays through the lens once, including pan, pitch, yaw, roll and FOV.
    /// With a = sheetZ - eyeZ and dz = vertex height above the sheet, the
    /// intersection is (a * vertexXY - dz * eyeXY) / (a - dz). Keep this
    /// homogeneous through depth testing and perspective-correct UV sampling.
    struct StageEye {
        static let far = 1_000.0
        let radius: Double
        let height: Double
        let eye: Vec2
        let a: Double
        var focus: Double = 0
        var pupil: [Vec2] = []
        var ray = Vec2.zero

        var localEye: Point { Point(eye.x/radius,eye.y/radius,a/height) }

        func project(_ point: Point) throws -> Point {
            let dz = point.z * height
            let d = a - dz
            // Each aperture ray converges on the same stage-parallel
            // focus plane. Shift is affine before division: no post-blur
            // of a depth map and no double application of lens orientation.
            let q = Point(a * radius * point.x - dz * eye.x + ray.x * (d-focus),
                          a * radius * point.y - dz * eye.y + ray.y * (d-focus), -d)
            guard d > PlaneHomography.near, d < Self.far,
                  abs(q.x) < 0.5*d, abs(q.y) < 0.5*d else { throw Failure.stageFraming }
            return q
        }
    }

    /// Snapshot one source-clock sample. Root/ancestor placement may animate:
    /// project from the eye in track-local XY and scale object Z by the
    /// geometric mean of XY scales. Retimed tracks and independently offset
    /// image children cannot preserve the one-sample/one-pose correspondence.
    func stageEye(frame: Int, root: Layer?, in project: Project) throws -> StageEye? {
        guard projectRadius != nil else { return nil }
        let time = project.frameClock.seconds(frame)
        return try stageEye(frame:frame,root:root,pose:Pose(project:project,time:time))
    }

    /// Geometry is selected by the track's authored drawing, but the eye is
    /// evaluated at the actual shutter/field timestamp. An off-axis eye must
    /// never reuse the centre eye's intersection with the carrier sheet.
    func stageEye(frame: Int, root: Layer?, pose: Pose) throws -> StageEye? {
        guard let radius = projectRadius else { return nil }
        guard (0..<frames).contains(frame), (0.01...0.48).contains(radius) else { throw Failure.stageCamera }
        let project = pose.project, time = pose.time
        guard let planes = pose.depthPlanes, let view = planes.frame else { throw Failure.stageCamera }
        var width = min(project.canvasWidth,project.canvasHeight)*0.8
        var center = Vec2(project.canvasWidth/2,project.canvasHeight/2)
        var distance = MultiplaneCamera.reference
        var transform = AffineTransform.identity
        if let root, project.layer(root.id) != nil {
            guard let plane = planes[root.id], let xy = pose.layerTransform[root.id],
                  root.stageLane == nil, root.timelineBlock == nil, root.boundBoneIDs.isEmpty,
                  !root.anim.switchIndex.isMuted,
                  abs(root.bounds.width - root.bounds.height) < 1e-6 else { throw Failure.stageCamera }
            distance = plane.distance
            transform = xy
            width = root.bounds.width
            center = root.bounds.center
            if root.childIDs.indices.contains(frame) {
                let id = root.childIDs[frame]
                guard let child = project.layer(id), child.bounds == root.bounds,
                      child.boundBoneIDs.isEmpty, !child.samplesTextureMesh, child.pathFollow == nil,
                      child.curvers == nil, child.warpCage == nil,
                      child.stageLane == nil, child.timelineBlock == nil,
                      planes[id]?.distance == distance, pose.layerTransform[id] == xy
                else { throw Failure.stageCamera }
            }
        }
        let determinant = abs(transform.a * transform.d - transform.b * transform.c)
        let a = distance - view.eyeZ
        guard width.isFinite, width > 1e-6, determinant.isFinite, determinant > 1e-12,
              a > PlaneHomography.near else { throw Failure.stageFraming }
        let relative = (transform.inverted.apply(view.eyeXY) - center) / width
        let height = radius * width * view.metresPerPixel * sqrt(determinant)
        var result = StageEye(radius: radius,height: height,eye: Vec2(relative.x,-relative.y),a: a)
        if projectPupil == true {
            guard let lens = planes.resolvedLens.photoDefocus, lens.valid else { throw Failure.stagePupil }
            let focus = planes.focus - view.eyeZ
            let separation = 1000*focus - lens.focalMM
            guard separation > 1, view.focalPixels > 0 else { throw Failure.stagePupil }
            // A vertex at distance d has signed sensor blur radius
            // f²(d-F)/(2 N d (1000F-f)), in mm. Undo the project
            // magnification to express it as a shift on the unwarped
            // image gate. XY axes on the gate point right/up, unlike
            // stage coordinates. Moving a camera off axis keeps this
            // stage-parallel focus plane, like the ordinary sheet model.
            let k = lens.focalMM*lens.focalMM*project.canvasWidth /
                (2*lens.fNumber(at:time)*lens.sensorMM*separation)
            let factor = k*a / (width*view.metresPerPixel*view.focalPixels)
            let iris = lens.iris ?? CineIris(blades:0,angle:0,squeeze:1)
            let inverse = transform.inverted
            result.focus = focus
            result.pupil = iris.footprint().taps.map {
                let shift = inverse.applyVector($0)*factor
                return Vec2(shift.x,-shift.y)
            }
        }
        return result
    }
}
