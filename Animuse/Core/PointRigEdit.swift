import Foundation

/// Transaction shared by the inspector and reviewed chat plans. A pin is an
/// exact rest-geometry binding, not a weight painted on a nearby grid vertex.
enum PointRigEdit {
    enum Binding: Equatable {
        case pin(UUID), free, flexi
    }
    enum Edit {
        case points(shape: Int, anchors: [Int], binding: Binding)
        case palette([UUID])
        case detach
    }
    enum Failure: LocalizedError {
        case layer, bone, selection, flexi, capacity, unchanged, stale
        var errorDescription: String? {
            switch self {
            case .layer: return "请选择本机普通矢量层。刚性、网格、针骨、补片或手涂权重请先在专用工具处理。"
            case .bone: return "请选择本机的不重复骨骼，不可引用关联工程或专用针骨。"
            case .selection: return "请选择原始锚点，不含闭合指令或控制柄；单次最多 128 个。"
            case .flexi: return "请先给这层指定柔性骨组。"
            case .capacity: return "柔性骨组与独立固定的骨骼合计最多 60 根。"
            case .unchanged: return "所选绑定没有改变。"
            case .stale: return "当前工程已变化，请重新打开逐点绑定。"
            }
        }
    }

    static func flexibleIDs(_ layer: Layer) -> [UUID] {
        guard layer.bindingMode == .smooth else { return [] }
        return Array(layer.boundBoneIDs.prefix(max(0, layer.flexibleBoneCount ?? layer.boundBoneIDs.count)))
    }

    static func binding(_ layer: Layer, shape: Int, anchor: Int) -> Binding? {
        guard let art = layer.art, art.shapes.indices.contains(shape),
              art.shapes[shape].commands.indices.contains(anchor),
              art.shapes[shape].commands[anchor].endPoint != nil else { return nil }
        if layer.bindingMode == .rigid, let bone = layer.boundBoneIDs.first {
            return layer.boundBoneIDs.count == 1 ? .pin(bone) : nil
        }
        if let slots = art.shapes[shape].pointRig {
            guard slots.indices.contains(anchor) else { return nil }
            let slot = slots[anchor]
            if slot == -1 { return .free }
            if slot >= 0 { return layer.boundBoneIDs.indices.contains(slot) ? .pin(layer.boundBoneIDs[slot]) : nil }
            guard slot == -2 else { return nil }
        }
        return (layer.flexibleBoneCount ?? layer.boundBoneIDs.count) > 0 ? .flexi : .free
    }

    static func canEdit(_ source: Layer, in p: Project) -> Bool {
        guard source.kind == .vector, source.art?.isEmpty == false,
              source.bindingMode == .smooth || source.boundBoneIDs.isEmpty,
              source.hasPoseOffsets == false, source.jointPatch == nil, source.warpCage == nil,
              source.weightOverrides?.isEmpty != false, !source.hasCurvers,
              !source.tags.contains("local-rig:weighted"),
              !source.tags.contains(where: { $0.hasPrefix("animuse:linked:") }),
              p.layer(source.parentID)?.meshStage == nil,
              !p.linkedSceneList.contains(where: { $0.layers.values.contains(source.id) }),
              source.boundBoneIDs.count <= 60, Set(source.boundBoneIDs).count == source.boundBoneIDs.count
        else { return false }
        return true
    }

    static func available(_ bone: Bone, in p: Project) -> Bool {
        !bone.tags.contains(where: {
            $0.hasPrefix("animuse:linked:") || $0 == "local-rig:pin" || $0 == "local-rig:anchor"
        }) && !p.linkedSceneList.contains(where: { $0.bones.values.contains(bone.id) })
    }

    /// The opening anchor and the duplicated endpoint of a closed cubic
    /// represent the same knot. Never weld merely coincident separate paths.
    static func targets(_ commands: [PathCommand], _ selected: [Int]) throws -> Set<Int> {
        var result = Set(selected)
        guard (1...128).contains(selected.count), selected.count == result.count,
              selected.allSatisfy({ commands.indices.contains($0) && commands[$0].endPoint != nil })
        else { throw Failure.selection }
        var first: Int?
        for (i, c) in commands.enumerated() {
            switch c {
            case .move: first = i
            case .close:
                guard let start = first, start < i-1 else { throw Failure.selection }
                if result.contains(start) { result.insert(i) }
                if let a = commands[i-1].endPoint, let b = commands[start].endPoint, a.distance(to:b) < 1e-7,
                   result.contains(start) || result.contains(i-1) {
                    result.formUnion([start, i-1, i])
                }
                first = nil
            default: break
            }
        }
        return result
    }

    static func apply(_ edit: Edit, layer id: UUID, in p: inout Project) throws {
        guard let index = p.layerIndex(id) else { throw Failure.layer }
        let source = p.layers[index]
        guard canEdit(source, in:p), var art = source.art else { throw Failure.layer }
        var palette = source.boundBoneIDs
        let count = source.flexibleBoneCount ?? palette.count
        guard (0...palette.count).contains(count) else { throw Failure.layer }
        var flex = Array(palette.prefix(count))
        func allowed(_ id: UUID) -> Bool { p.bone(id).map { available($0, in:p) } == true }

        switch edit {
        case let .points(i, anchors, binding):
            guard art.shapes.indices.contains(i) else { throw Failure.selection }
            let commands = art.shapes[i].commands
            let indices = try targets(commands, anchors)
            var slots = art.shapes[i].pointRig ?? Array(repeating: count == 0 ? -1 : -2, count:commands.count)
            guard slots.count == commands.count else { throw Failure.selection }
            let value: Int
            switch binding {
            case .pin(let bone):
                guard allowed(bone) else { throw Failure.bone }
                if let found = palette.firstIndex(of:bone) { value = found }
                else { value = palette.count; palette.append(bone) }
            case .free: value = -1
            case .flexi:
                guard !flex.isEmpty else { throw Failure.flexi }
                value = -2
            }
            guard indices.contains(where: { slots[$0] != value }) else { throw Failure.unchanged }
            for command in indices { slots[command] = value }
            art.shapes[i].pointRig = slots
        case let .palette(ids):
            guard (1...60).contains(ids.count) else { throw Failure.capacity }
            guard Set(ids).count == ids.count, ids.allSatisfy(allowed) else { throw Failure.bone }
            guard ids != flex else { throw Failure.unchanged }
            flex = ids
        case .detach:
            guard !palette.isEmpty else { throw Failure.unchanged }
            flex = []
            for i in art.shapes.indices { art.shapes[i].pointRig = nil }
        }

        // Preserve each explicit pin by UUID when the Flexi prefix changes.
        // Compaction is global across every source shape, including holes.
        var result = flex
        for i in art.shapes.indices {
            guard var slots = art.shapes[i].pointRig else { continue }
            for k in slots.indices where slots[k] >= 0 {
                guard palette.indices.contains(slots[k]) else { throw Failure.bone }
                let bone = palette[slots[k]]
                if let pos = result.firstIndex(of:bone) { slots[k] = pos }
                else {
                    guard result.count < 60 else { throw Failure.capacity }
                    slots[k] = result.count; result.append(bone)
                }
            }
            art.shapes[i].pointRig = slots
        }
        var candidate = p, next = source
        // Replacing the generic palette invalidates positional slots. Install
        // the remapped drawing *after* the generic observer has fired.
        next.bindingMode = .smooth
        next.boundBoneIDs = result
        next.art = art
        next.flexibleBoneCount = flex.count
        if result.isEmpty { next.clearPointRig() }
        candidate.layers[index] = next
        guard candidate != p else { throw Failure.unchanged }
        try ProjectFile.validate(candidate)
        p = candidate
    }
}
