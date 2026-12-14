import Foundation

extension MeshStage {
    var objectCount: Int { 1 + (scene?.objects.count ?? 0) }

    /// Value snapshots only. Never resolves a source URL or retains a hidden
    /// reference to another project's object, layer transform, timing or camera.
    func sceneObject(_ index: Int) throws -> SceneObject {
        guard (0..<objectCount).contains(index) else { throw Failure.input }
        if index == 0 {
            return SceneObject(source: source,vertices: vertices,triangles: triangles,
                               color: color,pose: scene?.primary ?? Spatial())
        }
        guard let scene else { throw Failure.input }
        return scene.objects[index-1]
    }

    func objectColor(_ index: Int) throws -> String { try sceneObject(index).color }
    func objectSource(_ index: Int) throws -> String { try sceneObject(index).source }
    func vertexCount(_ index: Int) throws -> Int { try sceneObject(index).vertices.count }
    func hasSurface(_ index: Int) throws -> Bool { try sceneObject(index).pose.map != nil }

    private static func modify(_ id: UUID, in p: inout Project, _ body: (inout MeshStage) throws -> Void) throws {
        guard let root = p.layer(id), var m = root.meshStage else { throw Failure.input }
        try body(&m)
        try m.bake(name: root.name,replacing: id,in: &p)
    }

    static func addObject(id: UUID, source: UUID, in p: inout Project) throws {
        guard source != id, let other = p.layer(source)?.meshStage else { throw Failure.input }
        try modify(id,in: &p) { try $0.appendObject(other) }
    }

    static func editScene(id: UUID, object: Int, channel: String, value: Double, in p: inout Project) throws {
        try modify(id,in: &p) { try $0.setSceneValue(object: object,channel: channel,value: value) }
    }

    static func tintObject(id: UUID, object: Int, color: String, in p: inout Project) throws {
        try modify(id,in: &p) { try $0.setObjectColor(object,color: color) }
    }

    static func keyVertex(id: UUID, object: Int, vertex: Int, frame: Int, offset: Point?, in p: inout Project) throws {
        try modify(id,in: &p) { try $0.setVertexKey(object: object,vertex: vertex,frame: frame,offset: offset) }
    }

    static func mapQuad(id: UUID, object: Int, source: UUID?, in p: inout Project) throws {
        let surface = try source.map { try Surface.snapshot($0, in: p) }
        try modify(id,in: &p) { try $0.setSurface(surface,on: object) }
    }

    mutating func appendObject(_ other: MeshStage) throws {
        guard other.objectCount == 1, objectCount < 16 else { throw Failure.input }
        try other.validate()
        var part = try other.sceneObject(0)
        // Copy model-space geometry and material, not another track's animation.
        part.pose = Spatial(position: Point(0.55,0,0),
                            rotation: Point(other.pitch,other.yaw,other.roll),
                            scale: Point(repeating: 0.65),map: part.pose.map,atlas: part.pose.atlas,blendAlpha: part.pose.blendAlpha)
        var layout = scene ?? Layout()
        layout.objects.append(part)
        try replaceLayout(layout)
    }

    private mutating func replaceLayout(_ layout: Layout) throws {
        var candidate = self
        candidate.scene = layout == Layout() ? nil : layout
        try candidate.validate()
        self = candidate
    }

    mutating func setObjectColor(_ index: Int, color tint: String) throws {
        guard (0..<objectCount).contains(index) else { throw Failure.input }
        var candidate = self
        if index == 0 { candidate.color = tint } else { candidate.scene?.objects[index-1].color = tint }
        try candidate.validate()
        self = candidate
    }

    mutating func setSurface(_ surface: Surface?, on index: Int) throws {
        let part = try sceneObject(index)
        var layout = scene ?? Layout()
        var pose = part.pose
        if surface != nil && part.source != "quad" && pose.atlas == nil {
            try validate()
            pose.atlas = try UVAtlas.box(part)
        }
        pose.map = surface
        if index == 0 { layout.primary = pose } else { layout.objects[index-1].pose = pose }
        try replaceLayout(layout)
    }

    /// Use one channel table for both readback and editing. Camera translations
    /// are world-space offsets from (0,0,distance); object 0 is always the host.
    private static let spatialChannels: [String: WritableKeyPath<Spatial,Double>] = [
        "x": \.position.x, "y": \.position.y, "z": \.position.z,
        "pitch": \.rotation.x, "yaw": \.rotation.y, "roll": \.rotation.z,
        "sx": \.scale.x, "sy": \.scale.y, "sz": \.scale.z,
        "dx": \.travel.x, "dy": \.travel.y, "dz": \.travel.z, "spin": \.spin
    ]

    private static let lensChannels: [String: WritableKeyPath<Layout,Double>] = [
        "near": \.near, "far": \.far, "focal": \.focal
    ]

    private func spatialPath(object: Int, channel: String) throws -> WritableKeyPath<Spatial,Double> {
        guard (-1..<objectCount).contains(object), let path = Self.spatialChannels[channel],
              !(object == -1 && ["sx","sy","sz"].contains(channel)) else { throw Failure.input }
        return path
    }

    func sceneValue(object: Int, channel: String) throws -> Double {
        let layout = scene ?? Layout()
        if object == -1, let path = Self.lensChannels[channel] { return layout[keyPath: path] }
        if channel == "blend" || channel == "opacity" {
            let alpha = try sceneObject(object).pose.blendAlpha
            return channel == "blend" ? (alpha == nil ? 0 : 1) : (alpha ?? 1)
        }
        if let path = UVAtlas.channels[channel] {
            guard let atlas = try sceneObject(object).pose.atlas else { throw Failure.surface }
            return atlas[keyPath: path]
        }
        let path = try spatialPath(object: object,channel: channel)
        let pose = object == -1 ? layout.camera : try sceneObject(object).pose
        return pose[keyPath: path]
    }

    mutating func setSceneValue(object: Int, channel: String, value: Double) throws {
        guard object != -1 || projectRadius == nil else { throw Failure.stageCamera }
        var layout = scene ?? Layout()
        if channel == "remove" {
            guard value == 1, (1..<objectCount).contains(object) else { throw Failure.input }
            layout.objects.remove(at: object-1)
        } else if object == -1, let path = Self.lensChannels[channel] {
            layout[keyPath: path] = value
        } else if channel == "blend" || channel == "opacity" {
            var pose = try sceneObject(object).pose
            if channel == "blend" {
                guard value == 0 || value == 1 else { throw Failure.input }
                pose.blendAlpha = value == 1 ? (pose.blendAlpha ?? 1) : nil
            } else { pose.blendAlpha = value }
            if object == 0 { layout.primary = pose } else { layout.objects[object-1].pose = pose }
        } else if let path = UVAtlas.channels[channel] {
            guard var atlas = try sceneObject(object).pose.atlas else { throw Failure.surface }
            atlas[keyPath: path] = value
            if object == 0 { layout.primary.atlas = atlas }
            else { layout.objects[object-1].pose.atlas = atlas }
        } else {
            let path = try spatialPath(object: object,channel: channel)
            if object == -1 { layout.camera[keyPath: path] = value }
            else if object == 0 { layout.primary[keyPath: path] = value }
            else { layout.objects[object-1].pose[keyPath: path] = value }
        }
        try replaceLayout(layout)
    }

    mutating func setVertexKey(object: Int, vertex: Int, frame: Int, offset: Point?) throws {
        var layout = scene ?? Layout()
        let part = try sceneObject(object)
        guard part.vertices.indices.contains(vertex), (0..<frames).contains(frame) else { throw Failure.input }
        var keys = part.pose.keys
        if let i = keys.firstIndex(where: { $0.vertex == vertex && $0.frame == frame }) {
            keys.remove(at: i)
        } else if offset == nil { throw Failure.input }
        if let offset { keys.append(VertexKey(vertex: vertex,frame: frame,offset: offset)) }
        if object == 0 { layout.primary.keys = keys }
        else { layout.objects[object-1].pose.keys = keys }
        try replaceLayout(layout)
    }

    /// Rest pose at time zero unless explicitly keyed. Linear interpolation
    /// until the last key, then hold. Unrelated vertices never share a channel.
    static func sampleOffset(_ keys: [VertexKey], at frame: Int) -> Point {
        var from = 0, start = Point.zero, next: VertexKey?
        for key in keys {
            if key.frame <= frame && key.frame >= from {
                from = key.frame; start = key.offset
            } else if key.frame > frame && key.frame < (next?.frame ?? Int.max) {
                next = key
            }
        }
        guard let next else { return start }
        let t = Double(frame-from) / Double(next.frame-from)
        return start + (next.offset-start)*t
    }

    func vertexOffset(object: Int, vertex: Int, frame: Int) throws -> Point {
        let part = try sceneObject(object)
        guard part.vertices.indices.contains(vertex), (0..<frames).contains(frame) else { throw Failure.input }
        return Self.sampleOffset(part.pose.keys.filter { $0.vertex == vertex },at: frame)
    }
}
