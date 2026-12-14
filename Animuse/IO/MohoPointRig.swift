import Foundation

extension MohoReader {
    /// The point's parent uses a skeleton-local index, not a project-wide
    /// bone index. The pipe-delimited layer subset is a separate control:
    /// Kusi's hand has a one-bone Flexi range and *other* pinned fingers.
    /// Mark explicitly detached points -1 and flexible points -2. Never
    /// silently broaden malformed or out-of-range references to the full rig.
    func readPointRig(_ obj: Obj, mesh: Obj, into layer: inout Layer, rig: [UUID]) throws -> [Int]? {
        guard !rig.isEmpty else { return nil }
        let whole = obj["parent_bone"] as? Int ?? -1
        if rig.indices.contains(whole) {
            layer.boundBoneIDs = [rig[whole]]
            layer.bindingMode = .rigid
            return nil
        }
        if whole != -1 { notes.insert("图层父骨超出当前骨架；仅检查逐点绑定。") }
        guard let points = mesh["points"] as? [Obj], points.count <= pointsLeft else { throw Problem.limit }
        var parents = [Int](), pinned = Set<Int>()
        for point in points {
            guard let p = point["parent"] as? Int, p == -2 || p == -1 || rig.indices.contains(p) else {
                if point["parent"] != nil { notes.insert("逐点骨骼编号无效；相应锚点保留在图层坐标中。") }
                parents.append(-1); continue
            }
            parents.append(p)
            if p >= 0 { pinned.insert(p) }
        }
        let wantsFlexi = parents.contains(-2)
        guard wantsFlexi || !pinned.isEmpty else { return nil }
        var flexible = [Int]()
        let raw = obj["flexi_bone_subset"] as? String
        if let raw, !raw.isEmpty {
            guard raw.utf8.count <= 4096 else { throw Problem.limit }
            let parts = raw.split(separator:"|", omittingEmptySubsequences:false)
            let indices = parts.compactMap { Int($0) }
            if indices.count == parts.count, Set(indices).count == indices.count,
               indices.allSatisfy(rig.indices.contains) {
                flexible = indices
            } else { notes.insert("柔性骨骼子集无效；柔性点保持静止，不扩大为全骨架。") }
        } else if obj["flexi_bone_subset"] != nil && raw == nil {
            notes.insert("柔性骨骼子集类型错误；柔性点保持静止，不扩大为全骨架。")
        } else if wantsFlexi {
            flexible = Array(rig.indices)
        }
        let palette = flexible + pinned.subtracting(flexible).sorted()
        guard !palette.isEmpty else { return nil }
        guard palette.count <= 60 else {
            notes.insert("绑定调色板超过 60 根骨骼；该层保留静态点位与节点动画，不截断或替换绑定。")
            return nil
        }
        layer.boundBoneIDs = palette.map { rig[$0] }
        layer.bindingMode = .smooth
        if wantsFlexi { notes.insert("柔性点只使用指定的骨骼范围。强度、关节和权重按 Animuse 蒙皮近似。") }
        guard !pinned.isEmpty || parents.contains(-1) else { return nil }
        let index = Dictionary(uniqueKeysWithValues: palette.enumerated().map { ($1, $0) })
        layer.flexibleBoneCount = flexible.count
        notes.insert("保留逐点指定骨骼和未绑定点；曲线手柄随所属锚点变换，弧度可能与原件不同。")
        return parents.map { p in p == -2 && !flexible.isEmpty ? -2 : index[p] ?? -1 }
    }
}

extension MohoWriter {
    /// Export the *local* palette as indices into our single output
    /// skeleton. Writing all bound IDs as the subset would inadvertently
    /// include rigidly pinned bones in flexible weighting.
    func writeFlexi(_ layer: Layer, into obj: inout Obj) throws {
        guard layer.bindingMode == .smooth, !layer.boundBoneIDs.isEmpty else { return }
        let count = layer.flexibleBoneCount ?? layer.boundBoneIDs.count
        guard (0...layer.boundBoneIDs.count).contains(count) else { throw Problem.malformed }
        let subset = try layer.boundBoneIDs.prefix(count).map { id -> String in
            guard let index = boneIndices[id] else { throw Problem.malformed }
            return String(index)
        }
        obj["flexi_bone_subset"] = subset.joined(separator: "|")
        if layer.weightOverrides?.isEmpty == false {
            notes.insert("保留柔性骨骼范围，不写入 Animuse 独立网格的笔刷权重。")
        }
    }

    func pointParent(_ layer: Layer, slot: Int) throws -> Int {
        if slot == -1 || slot == -2 { return slot }
        guard layer.boundBoneIDs.indices.contains(slot),
              let bone = boneIndices[layer.boundBoneIDs[slot]] else { throw Problem.malformed }
        return bone
    }
}

/// A transient correspondence computed only after the user reselects the
/// exact original. No imported artwork, indices or paths are persisted. The
/// document can have nested skeletons, reversed curves and several drawn
/// shapes sharing the same native point, so positions are never identities.
struct MohoBindingMap: Equatable {
    typealias Failure = MohoOverlay.Failure
    let flexible: [Int]
    let parents: [Int:Int]
    init(layer: Layer, project: Project, scope: Range<Int>, refs: [[Int]]) throws {
        guard layer.kind == .vector, layer.bindingMode == .smooth, layer.hasPoseOffsets == false,
              layer.weightOverrides?.isEmpty != false, let art = layer.art, art.shapes.count == refs.count,
              !scope.isEmpty, scope.lowerBound >= 0, scope.upperBound <= project.bones.count
        else { throw Failure.dependency }
        var indices = [UUID:Int]()
        for i in scope { indices[project.bones[i].id] = i - scope.lowerBound }
        let palette = try layer.boundBoneIDs.map { id -> Int in
            guard let i = indices[id] else { throw Failure.dependency }
            return i
        }
        let count = layer.flexibleBoneCount ?? palette.count
        guard (0...palette.count).contains(count), Set(palette).count == palette.count else { throw Failure.structure }
        flexible = Array(palette.prefix(count))
        var result = [Int:Int]()
        for (i, shape) in art.shapes.enumerated() {
            let native = refs[i]
            guard native.count == shape.commands.count, shape.pointRig?.count ?? native.count == native.count
            else { throw Failure.structure }
            for (k, point) in native.enumerated() {
                let slot = shape.pointRig?[k] ?? (count > 0 ? -2 : -1)
                let parent: Int
                if slot == -1 || (slot == -2 && count > 0) { parent = slot }
                else if palette.indices.contains(slot) { parent = palette[slot] }
                else { throw Failure.structure }
                if let old = result.updateValue(parent, forKey:point), old != parent { throw Failure.sharedPoint }
            }
        }
        parents = result
    }
}
