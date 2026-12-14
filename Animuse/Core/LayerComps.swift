import Foundation

enum LayerCompError: LocalizedError {
    case invalidName, duplicateName, missing, noLayers, invalidLayer, tooLarge, noRestore
    var errorDescription: String? {
        switch self {
        case .invalidName: return "请填写 1 到 80 个字的单行名字。"
        case .duplicateName: return "已有同名图层组合，请换一个名称。"
        case .missing: return "找不到这个图层组合，请重新选择。"
        case .noLayers: return "没有可记录或仍匹配的图层。"
        case .invalidLayer: return "图层已移除或层级无效，请重新选择。"
        case .tooLarge: return "每个工程至多 64 个组合，每个组合至多 32768 层。"
        case .noRestore: return "没有可还原的图层显隐状态。"
        }
    }
}

extension Project {
    private func checkedCompName(_ input: String, except id: UUID? = nil) throws -> String {
        guard let name = LayerComp.cleanName(input) else { throw LayerCompError.invalidName }
        let key = LayerComp.nameKey(name)
        guard !layerCompList.contains(where: { $0.id != id && LayerComp.nameKey($0.name) == key })
        else { throw LayerCompError.duplicateName }
        return name
    }

    private func compIndex(_ id: UUID) throws -> Int {
        guard let index = layerCompList.firstIndex(where: { $0.id == id }) else { throw LayerCompError.missing }
        return index
    }

    /// Empty selection means an exact eye snapshot. Solo selection opens
    /// the selected rows and their ancestors; eyes *inside* each selected
    /// group stay as authored. Hidden stencils remain wired to their targets:
    /// making an external matte visible would paint it into the beauty pass.
    private func compEyes(isolating ids: [UUID]) throws -> [UUID: Bool] {
        guard !layers.isEmpty else { throw LayerCompError.noLayers }
        guard layers.count <= LayerComp.maxLayers else { throw LayerCompError.tooLarge }
        var eyes: [UUID: Bool] = [:]
        var children = [UUID: [UUID]](), parents = [UUID: UUID]()
        for layer in layers {
            guard eyes.updateValue(layer.visible, forKey: layer.id) == nil else { throw LayerCompError.invalidLayer }
            if !ids.isEmpty, let parent = layer.parentID {
                children[parent, default: []].append(layer.id)
                parents[layer.id] = parent
            }
        }
        guard !ids.isEmpty else { return eyes }
        let selected = Set(ids)
        guard selected.isSubset(of: eyes.keys) else { throw LayerCompError.invalidLayer }
        var open = Set<UUID>(), within = Set<UUID>(), pending = Array(selected)
        while let id = pending.popLast() {
            guard within.insert(id).inserted else { continue }
            pending.append(contentsOf: children[id] ?? [])
        }
        for id in selected where !open.contains(id) {
            var seen = Set<UUID>(), current: UUID? = id
            while let cursor = current, !open.contains(cursor) {
                guard eyes[cursor] != nil, seen.insert(cursor).inserted else { throw LayerCompError.invalidLayer }
                current = parents[cursor]
            }
            open.formUnion(seen)
        }
        for layer in layers {
            eyes[layer.id] = open.contains(layer.id) || (within.contains(layer.id) && layer.visible)
        }
        return eyes
    }

    /// Saving a preset never changes the current shot. Applying it is separate.
    @discardableResult
    public mutating func addLayerComp(name: String, isolating layerIDs: [UUID] = []) throws -> UUID {
        guard layerCompList.count < LayerComp.maxCount else { throw LayerCompError.tooLarge }
        let item = LayerComp(id: UUID(), name: try checkedCompName(name), visibility: try compEyes(isolating: layerIDs))
        layerComps = layerCompList + [item]
        return item.id
    }

    public mutating func updateLayerComp(id: UUID) throws {
        let index = try compIndex(id)
        let flags = try compEyes(isolating: [])
        layerComps?[index].visibility = flags
    }

    public mutating func renameLayerComp(id: UUID, name: String) throws {
        let index = try compIndex(id)
        let title = try checkedCompName(name, except: id)
        layerComps?[index].name = title
    }

    public mutating func removeLayerComp(id: UUID) throws {
        let index = try compIndex(id)
        layerComps?.remove(at: index)
        if layerComps?.isEmpty == true { layerComps = nil }
        // Do not discard the return state even when the last preset is removed.
    }

    /// Switching presets is static and UUID-based. Unknown layers keep their
    /// current eyes. Missing members do not resurrect or attach by name.
    public mutating func applyLayerComp(id: UUID) throws {
        let item = layerCompList[try compIndex(id)]
        guard layers.contains(where: { item.visibility[$0.id] != nil }) else { throw LayerCompError.noLayers }
        let present = Set(layers.map(\.id))
        var original = (layerCompRestore ?? [:]).filter { present.contains($0.key) }
        for layer in layers where item.visibility[layer.id] != nil && original[layer.id] == nil {
            original[layer.id] = layer.visible
        }
        guard original.count <= LayerComp.maxLayers else { throw LayerCompError.tooLarge }
        for i in layers.indices {
            if let flag = item.visibility[layers[i].id] { layers[i].visible = flag }
        }
        layerCompRestore = original
    }

    public mutating func restoreLayerComp() throws {
        guard let original = layerCompRestore else { throw LayerCompError.noRestore }
        for i in layers.indices {
            if let flag = original[layers[i].id] { layers[i].visible = flag }
        }
        layerCompRestore = nil
    }

    /// Keep the current eyes as real author edits, including local linked
    /// overrides. Unlike restore, this is an explicit commit.
    public mutating func commitLayerComp() throws {
        guard canRestoreLayerComp else { throw LayerCompError.noRestore }
        layerCompRestore = nil
    }

    /// Render the preset on a value copy; no mutation, undo, autosave or
    /// source refresh in the editor, even on a failed or cancelled export.
    public func layerCompSnapshot(id: UUID?) throws -> Project {
        guard let id else { return self }
        var copy = self
        try copy.applyLayerComp(id: id)
        return copy
    }
}
