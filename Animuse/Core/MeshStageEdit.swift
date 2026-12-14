import Foundation

extension MeshStage {
    @discardableResult
    static func create(name: String, shape: String, vector: UUID? = nil, depth: Double = 1,
                       yaw: Double = 30, pitch: Double = -20, roll: Double = 0, spin: Double = 0,
                       distance: Double = 3, color: String = "#42BEEB", frames: Int = 1,
                       in project: inout Project) throws -> UUID {
        var mesh = try make(shape: shape,vector: vector,depth: depth,in: project)
        mesh.yaw = yaw; mesh.pitch = pitch; mesh.roll = roll; mesh.spin = spin
        mesh.distance = distance; mesh.color = color; mesh.frames = frames
        return try mesh.bake(name: name,in: &project)
    }

    static func change(id: UUID, channel: String, value: Double, in project: inout Project) throws {
        guard let parent = project.layer(id), var mesh = parent.meshStage else { throw Failure.input }
        switch channel {
        case "yaw": mesh.yaw = value
        case "pitch": mesh.pitch = value
        case "roll": mesh.roll = value
        case "spin": mesh.spin = value
        case "distance":
            guard mesh.projectRadius == nil else { throw Failure.stageCamera }
            mesh.distance = value
        case "projectcamera":
            mesh.projectRadius = value == 0 ? nil : value
            if value == 0 { mesh.projectPupil = nil }
        case "projectdof":
            guard value == 1 || (value == 0 && mesh.projectPupil == true),
                  mesh.projectRadius != nil else { throw Failure.stagePupil }
            mesh.projectPupil = value == 0 ? nil : true
        case "light": mesh.light = value
        case "depth": try mesh.adjustDepth(value)
        case "frames":
            guard let count = Int(exactly: value) else { throw Failure.input }
            mesh.frames = count
        default: throw Failure.input
        }
        try mesh.bake(name: parent.name,replacing: id,in: &project)
    }

    /// Updating a layer must not erase an independently edited image, a switched
    /// action or another layer's matte. Poster assets are immutable cache keys, so
    /// change their IDs even when retaining all references to the layer itself.
    private static func original(_ id: UUID, nextCount: Int, project p: Project) throws -> (Layer,[Layer],[UUID]) {
        guard let root = p.layer(id), let old = root.meshStage, root.kind == .switchLayer,
              root.tags.contains(tag), !root.tags.contains(where: { $0.hasPrefix("animuse:linked:") }),
              old.frames == old.checksums.count, root.childIDs.count == old.frames,
              Set(root.childIDs).count == old.frames, root.anim.switchIndex.isDiscrete,
              root.anim.switchIndex.modifier == nil, root.anim.switchIndex.keys.count == old.frames,
              !p.smartBoneList.contains(where: { $0.targets.contains { $0.kind == .layerSwitch && $0.targetID == id } }),
              !p.actionList.contains(where: { $0.layers[id]?.switchIndex.keys.isEmpty == false }),
              p.layers.filter({ $0.parentID == id }).count == old.frames else { throw Failure.ownership }
        try old.validate()
        var children = [Layer](), assets = [UUID]()
        for (i,lid) in root.childIDs.enumerated() {
            let k = root.anim.switchIndex.keys[i]
            guard k.value == Double(i), abs(k.time - old.frameClock.seconds(i)) < 1e-8,
                  let child = p.layer(lid), child.kind == .image, child.parentID == id,
                  child.tags == [frameTag], child.childIDs.isEmpty,
                  let aid = child.assetID, let asset = p.assets.first(where: { $0.id == aid }),
                  asset.pngBase64.utf8.count <= 8_000_000, let data = Data(base64Encoded: asset.pngBase64),
                  ZipCRC32.checksum(data) == old.checksums[i] else { throw Failure.ownership }
            if i >= nextCount {
                let canonical = Layer(id: child.id, name: root.name + " " + title(i),kind: .image,parentID: id,order: i,
                                      assetID: aid,pivot: root.pivot,bounds: root.bounds,bindingMode: .rigid,tags: [frameTag])
                guard child == canonical, k.editorialLabel == nil,
                      !p.layers.contains(where: { $0.maskStencils.contains(where: { $0.source == lid }) || $0.parentID == lid ||
                          ($0.id != id && $0.childIDs.contains(lid)) }),
                      !p.actionList.contains(where: { $0.layers[lid] != nil }),
                      !p.smartBoneList.contains(where: { $0.targets.contains { $0.targetID == lid } }),
                      !p.layerCompList.contains(where: { $0.visibility[lid] != nil }),
                      !p.linkedSceneList.contains(where: { $0.layers.values.contains(lid) }),
                      !(p.rigSets ?? []).contains(where: { $0.rootIDs.contains(lid) })
                else { throw Failure.ownership }
            }
            children.append(child)
            assets.append(aid)
        }
        return (root,children,assets)
    }

    private static func title(_ i: Int) -> String {
        "三维投影 " + String(format: "%02d", i+1)
    }

    /// Keep all intermediate frames private until validation and PNG encoding
    /// succeeded. The UI applies this snapshot as one undoable transaction.
    @discardableResult
    func bake(name: String, replacing id: UUID? = nil, in project: inout Project) throws -> UUID {
        var source = self
        source.fps = project.fps
        source.frameRateDenominator = project.frameRateDenominator
        source.checksums.removeAll()
        try source.validate()
        let clean = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard (1...48).contains(clean.count), clean.utf8.count <= 192,
              clean.rangeOfCharacter(from: .controlCharacters) == nil,
              !project.layers.contains(where: { $0.id != id && $0.name.caseInsensitiveCompare(clean) == .orderedSame }),
              project.duration.isFinite, project.duration > source.frameClock.seconds(frames-1),
              (1...100_000).contains(project.canvasWidth), (1...100_000).contains(project.canvasHeight)
        else { throw Failure.input }
        guard side*side*frames <= 12_582_912, project.layers.count <= 32768 - frames - 1,
              project.maxOrder <= Int.max-10 else { throw Failure.limit }
        var root: Layer
        var oldChildren = [Layer](), oldAssets = [UUID]()
        if let id {
            (root,oldChildren,oldAssets) = try Self.original(id,nextCount: frames,project: project)
            root.name = clean
        } else {
            let length = min(project.canvasWidth,project.canvasHeight)*0.8
            let center = Vec2(project.canvasWidth/2,project.canvasHeight/2)
            let b = Rect(center: center,size: Vec2(length,length))
            root = Layer(name: clean,kind: .switchLayer,order: project.maxOrder+10,
                         pivot: center,bounds: b,bindingMode: .rigid,tags: [Self.tag])
        }
        if source.projectPupil == true {
            guard let lens = project.camera.multiplane?.photoDefocus, lens.valid else { throw Failure.stagePupil }
            let rays = lens.iris?.footprint().taps.count ?? 36
            let faces = (source.scene?.objects ?? []).reduce(source.triangles.count) { $0 + $1.triangles.count }
            guard side*side*frames*rays <= 67_108_864, faces*frames*rays <= 8_000_000
            else { throw Failure.limit }
        }
        let plane = root
        let previousKeys = root.anim.switchIndex.keys
        root.anim.switchIndex = Track(defaultValue: 0,isDiscrete: true)
        root.childIDs = []
        var children = [Layer](), assets = [Asset]()
        var remaining = 160_000_000, byteBudget = 56_000_000
        for i in 0..<frames {
            try Task.checkCancellation()
            let camera = try source.stageEye(frame: i, root: plane, in: project)
            let image = try source.png(frame: i,side: side,remaining: &remaining,camera: camera)
            byteBudget -= image.count
            guard !image.isEmpty, byteBudget >= 0 else { throw Failure.limit }
            let asset = Asset(name: clean + " " + Self.title(i),pngBase64: image.base64EncodedString())
            source.checksums.append(ZipCRC32.checksum(image))
            assets.append(asset)
            var child = oldChildren.indices.contains(i) ? oldChildren[i] :
                Layer(name: clean + " " + Self.title(i),kind: .image,parentID: root.id,order: i,
                      pivot: root.pivot,bounds: root.bounds,bindingMode: .rigid,tags: [Self.frameTag])
            if oldChildren.indices.contains(i), let old = project.layer(id), child.name == old.name + " " + Self.title(i) {
                child.name = clean + " " + Self.title(i)
            }
            child.assetID = asset.id
            children.append(child)
            root.childIDs.append(child.id)
            var key = previousKeys.indices.contains(i) ? previousKeys[i] : Keyframe(time: 0,value: Double(i),easing: .linear)
            key.time = source.frameClock.seconds(i)
            root.anim.switchIndex.keys.append(key)
        }
        root.meshStage = source
        try Task.checkCancellation()
        var draft = project
        if let id, let i = draft.layerIndex(id) { draft.layers[i] = root }
        else { draft.layers.append(root) }
        for child in children {
            if let i = draft.layerIndex(child.id) { draft.layers[i] = child }
            else { draft.layers.append(child) }
        }
        if oldChildren.count > frames {
            let stale = Set(oldChildren.dropFirst(frames).map(\.id))
            draft.layers.removeAll { stale.contains($0.id) }
        }
        let keep = Set(draft.layers.compactMap(\.assetID) + draft.linkedSceneList.flatMap { $0.assets.values })
        let orphaned = Set(oldAssets).subtracting(keep)
        draft.assets.removeAll { orphaned.contains($0.id) }
        draft.assets.append(contentsOf: assets)
        try ProjectFile.validate(draft)
        project = draft
        return root.id
    }
}
