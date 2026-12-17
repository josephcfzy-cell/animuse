import Foundation

/// Independent, non-destructive seam cap. The target artwork is the live
/// alpha stencil in all the existing mask-enabled renderers. The cap follows
/// the chosen joint, not a snapshot of the artwork at authoring time.
enum JointPatch {
    enum Edit {
        case create(name: String, source: UUID, bone: UUID, offset: Vec2, radius: Double, color: String, liveFill: Bool = false, above: UUID? = nil)
        case adjust(id: UUID, offset: Vec2, radius: Double, color: String, liveFill: Bool = false, above: UUID? = nil, source: UUID? = nil, bone: UUID? = nil)
        case remove(id: UUID)
    }

    enum Problem: LocalizedError {
        case input, source, bone, limit, missing, order, placement
        var errorDescription: String? {
            switch self {
            case .input: return "请输入 1–64 字的名称、有效偏移、1–2048 的半径与 #RRGGBB 色号。"
            case .source: return "请选择未加蒙版、特效或混合的本机不透明矢量源层；不能使用另一个缝补层。"
            case .bone: return "请选择本工程的一根有效骨骼。"
            case .limit: return "一个工程最多放置 128 个关节缝补。"
            case .missing: return "这个缝补层不存在，或它已成为关联工程的一部分。"
            case .placement: return "请选择源层上方的同景深本机前景层。请避开切换组、只读引用及重叠层序。"
            case .order: return "图层排序没有可用位置。请先整理图层顺序。"
            }
        }
    }

    static func preferredColor(_ layer: Layer) -> String? {
        layer.art?.shapes.last(where: { !$0.commands.isEmpty && $0.opacity == 1 && $0.gradient == nil && validColor($0.fillHex) })?.fillHex
    }

    static func validColor(_ hex: String) -> Bool {
        hex.utf8.count == 7 && hex.first == "#" && hex.dropFirst().allSatisfy { $0.isASCII && $0.isHexDigit }
    }

    @discardableResult static func apply(_ edit: Edit, in project: inout Project) throws -> UUID {
        switch edit {
        case let .create(rawName, source, bone, offset, radius, color, liveFill, above):
            guard !project.layers.contains(where:{ $0.planeTravel != nil }) else { throw PlaneTravelEdit.Problem.target }
            let name = rawName.trimmingCharacters(in: .whitespacesAndNewlines)
            guard (1...64).contains(name.count), name.utf8.count <= 256,
                  !name.unicodeScalars.contains(where: CharacterSet.controlCharacters.contains) else { throw Problem.input }
            guard project.layers.lazy.filter({ $0.jointPatch != nil }).count < 128 else { throw Problem.limit }
            let maxOrder = project.maxOrder
            guard maxOrder < Int.max else { throw Problem.order }
            let backup = liveFill && color.isEmpty ? (project.layer(source).flatMap(preferredColor) ?? "#000000") : color
            let spec = JointPatchSpec(source: source, bone: bone, offset: offset, radius: radius,
                                      color: backup.uppercased(), liveFill: liveFill ? true : nil)
            let contour = try art(for: spec, in: project)
            var layer = Layer(name: name, kind: .vector, order: maxOrder + 1, art: contour, bounds: contour.bounds,
                              boundBoneIDs: [bone], bindingMode: .rigid, tags: ["joint-patch"])
            layer.jointPatch = spec
            layer.maskLayerID = source
            layer.planeDistance = inheritedDistance(of: source, in: project)
            var draft = project
            draft.layers.append(layer)
            if let above { try place(layer.id, above: above, source: source, in: &draft) }
            project = draft
            return layer.id
        case let .adjust(id, offset, radius, color, liveFill, above, newSource, newBone):
            guard let i = project.layerIndex(id), var spec = project.layers[i].jointPatch, !linked(id, in: project) else { throw Problem.missing }
            guard newSource != id else { throw Problem.source }
            if let newSource { spec.source = newSource }
            if let newBone { spec.bone = newBone }
            spec.offset = offset; spec.radius = radius
            if !liveFill || !color.isEmpty { spec.color = color.uppercased() }
            spec.liveFill = liveFill ? true : nil
            let contour = try art(for: spec, in: project)
            var draft = project
            draft.layers[i].art = contour
            draft.layers[i].bounds = contour.bounds
            draft.layers[i].pointAnimation = nil
            draft.layers[i].weightOverrides = nil
            draft.layers[i].boundBoneIDs = [spec.bone]
            draft.layers[i].bindingMode = .rigid
            draft.layers[i].jointPatch = spec
            draft.layers[i].maskLayerID = spec.source
            draft.layers[i].planeDistance = inheritedDistance(of: spec.source, in: project)
            if let above { try place(id, above: above, source: spec.source, in: &draft) }
            project = draft
            return id
        case let .remove(id):
            guard project.layer(id)?.jointPatch != nil, !linked(id, in: project) else { throw Problem.missing }
            project.removeLayer(id)
            return id
        }
    }

    /// Insert immediately over the selected foreground *without* covering
    /// accessories in front. Validate the actual depth-sorted draw order, not
    /// just integer order. No changes escape the draft if the slot is invalid.
    private static func place(_ id: UUID, above anchor: UUID, source: UUID, in p: inout Project) throws {
        guard let i = p.layerIndex(id), let foreground = p.layer(anchor), anchor != id, anchor != source,
              p.layers[i].parentID == foreground.parentID, foreground.isRenderable,
              foreground.jointPatch == nil, foreground.stageLane == nil, !linked(anchor,in:p),
              foreground.order < Int.max else { throw Problem.placement }
        let original = p.renderOrder.filter { $0.id != id }.map(\.id)
        guard let a = original.firstIndex(of:anchor), let s = original.firstIndex(of:source), s < a else {
            throw Problem.placement
        }
        let slot = foreground.order + 1
        // Preserve absolute order if the requested slot is already clear.
        let others = p.layers.indices.filter { $0 != i }
        let occupied = Set(others.map { p.layers[$0].order })
        if occupied.contains(slot) {
            var gap = slot
            while occupied.contains(gap) {
                guard gap < Int.max else { throw Problem.order }
                gap += 1
            }
            for j in others where (slot..<gap).contains(p.layers[j].order) {
                guard p.layers[j].order < Int.max, !linked(p.layers[j].id,in:p) else { throw Problem.placement }
                p.layers[j].order += 1
            }
        }
        p.layers[i].order = slot
        var expected = original
        expected.insert(id, at:a+1)
        guard p.renderOrder.map(\.id) == expected else { throw Problem.placement }
        if p.camera.multiplane?.enabled == true {
            let z = p.planeDistances()
            guard z[anchor] == z[id] else { throw Problem.placement }
        }
    }

    private static func linked(_ id: UUID, in p: Project) -> Bool {
        p.linkedSceneList.contains { $0.layers.values.contains(id) }
    }

    private static func inheritedDistance(of id: UUID, in p: Project) -> Double? {
        var current: UUID? = id
        var visited = Set<UUID>()
        while let item = current, visited.insert(item).inserted, let layer = p.layer(item) {
            if let depth = layer.planeDistance { return depth }
            current = layer.parentID
        }
        return nil
    }

    private static func art(for spec: JointPatchSpec, in p: Project) throws -> VectorArt {
        guard abs(spec.offset.x) <= 4096, abs(spec.offset.y) <= 4096,
              (1...2048).contains(spec.radius), validColor(spec.color) else { throw Problem.input }
        guard let layer = p.layer(spec.source), layer.kind == .vector, layer.jointPatch == nil,
              layer.maskLayerID == nil, !layer.effectSettings.isActive, (layer.blendMode ?? .normal) == .normal,
              (JointFill.supports(layer) || (spec.liveFill != true && preferredColor(layer) != nil)),
              !linked(spec.source, in: p) else { throw Problem.source }
        guard p.bone(spec.bone) != nil, !p.linkedSceneList.contains(where: { $0.bones.values.contains(spec.bone) }),
              let bindMatrix = Pose(project: p, time: 0).boneRest[spec.bone]
        else { throw Problem.bone }
        let center = bindMatrix.apply(spec.offset)
        guard abs(center.x) <= 1e7, abs(center.y) <= 1e7 else { throw Problem.input }
        // A reader without live paint must not expose a black fallback blob.
        let pigment = spec.liveFill == true ? "#00000000" : spec.color
        return VectorArt(shapes: [VectorShape(fillHex:pigment,commands:Shapes.circle(center:center,r:spec.radius))])
    }
}
