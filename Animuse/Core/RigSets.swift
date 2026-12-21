import Foundation

/// A frame-held switch between separate *skeletons*, not a picture selector.
/// Keep persistent bone identifiers, not array indices: changing list order or removing
/// one angle must not reinterpret every later cut in the project.
public struct RigCut: Codable, Hashable, Identifiable {
    public var id = UUID()
    public var time: Double
    public var rootID: UUID
}

public struct RigSet: Codable, Hashable, Identifiable {
    public var id = UUID()
    public var name: String
    public var rootIDs: [UUID]
    public var initialRootID: UUID
    public var switches: [RigCut] = []

    public func activeRoot(at time: Double) -> UUID {
        guard time.isFinite else { return initialRootID }
        var lower = 0, upper = switches.count
        while lower < upper {
            let mid = lower + (upper - lower) / 2
            // A transport using frame * (1/fps) may be one ULP behind frame/fps.
            if switches[mid].time <= time.nextUp { lower = mid + 1 } else { upper = mid }
        }
        return lower == 0 ? initialRootID : switches[lower - 1].rootID
    }
}

enum RigSetError: LocalizedError {
    case invalidName, duplicateName, missing, bounds, missingBone, overlap, handle, invalidCut, noCut
    case incompleteArt, linkedSource, duplicateAngleName, sizeLimit, occupied, activeAction
    case noAction, unsafeHold, holdMismatch, holdLimit
    var errorDescription: String? {
        switch self {
        case .invalidName: return "请填写 1 到 48 个字的名称。"
        case .duplicateName: return "已有同名骨架组，请换个名称。"
        case .missing: return "找不到这组骨架，请重新选择。"
        case .bounds: return "每组需要 2 到 16 套独立骨架。"
        case .missingBone: return "骨骼已变更，或不是这组的成员。"
        case .overlap: return "同一组的骨架不能互为上下级。子组必须全部位于同一套上级造型内，不能跨套或复用起始骨。"
        case .handle: return "请选择角色或部件的骨骼，不要单独选择 IK 手柄。"
        case .occupied: return "这一帧已有切换点，请先移开或删除。"
        case .invalidCut: return "切换点超出范围、重复或顺序无效。"
        case .noCut: return "当前位置没有切换点。"
        case .incompleteArt: return "所选骨架与其他分支共用图层或控制器。请改选共同的父级，或手动分组。"
        case .activeAction: return "切换帧有动作引用正在驱动这套骨架或画稿。普通复制不会继承动作引用。请选择动作未生效的帧，或明确使用「复制动作定格」。"
        case .noAction: return "此帧没有动作引用驱动该分支。请检查时间、权重和静音状态，或使用普通复制。"
        case .unsafeHold: return "请选择正在显示的独立本机 FK 分支和空闲切换帧。定格不支持联动控制、外部引用、复杂变形、混合蒙版或母片。"
        case .holdMismatch: return "定格后的骨骼、画稿、图序或切换状态不能保持一致，未复制。"
        case .holdLimit: return "动作定格限 256 根复制骨、512 个复制层、20 万个变换及切换键。请在不超过 2048 骨、4096 层的工程中选较小分支。"
        case .duplicateAngleName: return "新角度不能与现有骨骼同名，请换个名称。"
        case .sizeLimit: return "复制后将超过此工作台的图层或骨骼数量上限。"
        case .linkedSource: return "引用内容请先解除关联，再创建新角度。"
        }
    }
}

extension Project {
    public var rigSetList: [RigSet] { rigSets ?? [] }

    private static func rigName(_ name: String) throws -> String {
        let n = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !n.isEmpty, n.utf8.count <= 384, n.count <= 48,
              n.rangeOfCharacter(from: .controlCharacters) == nil else { throw RigSetError.invalidName }
        return n
    }

    /// New group operations validate a temporary value first. An invalid model response
    /// cannot leave a half-created group or erase a previous key.
    @discardableResult mutating func addRigSet(name: String, roots: [UUID]) throws -> UUID {
        guard let first = roots.first else { throw RigSetError.bounds }
        let title = try Self.rigName(name)
        guard !rigSetList.contains(where: { $0.name.caseInsensitiveCompare(title) == .orderedSame })
        else { throw RigSetError.duplicateName }
        let group = RigSet(name: title, rootIDs: roots, initialRootID: first)
        var draft = self
        draft.rigSets = rigSetList + [group]
        try draft.validateRigSets()
        self = draft
        return group.id
    }

    func rigTime(_ time: Double) throws -> Double {
        guard time.isFinite, time >= 0, time <= duration, fps > 0, time < 1_000_000 else {
            throw RigSetError.invalidCut
        }
        // Match the same rational frame instant used by playback and export.
        // Dividing by the rounded Double rate can land before a Switch key.
        guard let frame = Int(exactly:(time * frameRate).rounded()) else { throw RigSetError.invalidCut }
        return min(duration, frameClock.seconds(frame))
    }

    mutating func switchRig(id: UUID, rootID: UUID, at time: Double) throws {
        let t = try rigTime(time)
        var sets = rigSetList
        guard let i = sets.firstIndex(where: { $0.id == id }) else { throw RigSetError.missing }
        guard sets[i].rootIDs.contains(rootID), bone(rootID) != nil else { throw RigSetError.missingBone }
        var cuts = sets[i].switches
        if let index = cuts.firstIndex(where: { abs($0.time - t) < 1e-8 }) {
            cuts[index].rootID = rootID
        } else {
            guard cuts.count < 60_000 else { throw RigSetError.invalidCut }
            let index = cuts.firstIndex { $0.time > t } ?? cuts.count
            cuts.insert(RigCut(time: t, rootID: rootID), at: index)
        }
        sets[i].switches = cuts
        rigSets = sets
    }

    mutating func removeRigSwitch(id: UUID, at time: Double) throws {
        guard let i = rigSetList.firstIndex(where: { $0.id == id }) else { throw RigSetError.missing }
        guard time.isFinite else { throw RigSetError.invalidCut }
        let t = (try? rigTime(time)) ?? time
        let keys = rigSetList[i].switches
        guard let k = keys.firstIndex(where: { abs($0.time - time) < 1e-8 }) ??
                keys.firstIndex(where: { abs($0.time - t) < 1e-8 }) else { throw RigSetError.noCut }
        rigSets?[i].switches.remove(at: k)
    }

    mutating func moveRigSwitch(id: UUID, keyID: UUID, to time: Double) throws {
        let t = try rigTime(time)
        guard let i = rigSetList.firstIndex(where: { $0.id == id }) else { throw RigSetError.missing }
        var keys = rigSetList[i].switches
        guard let k = keys.firstIndex(where: { $0.id == keyID }) else { throw RigSetError.noCut }
        var key = keys.remove(at: k)
        guard !keys.contains(where: { abs($0.time - t) < 1e-8 }) else { throw RigSetError.occupied }
        key.time = t
        keys.insert(key, at: keys.firstIndex(where: { $0.time > t }) ?? keys.count)
        rigSets?[i].switches = keys
    }

    mutating func removeRigSet(id: UUID) throws {
        guard let i = rigSetList.firstIndex(where: { $0.id == id }) else { throw RigSetError.missing }
        rigSets?.remove(at: i)
        if rigSets?.isEmpty == true { rigSets = nil }
    }

    mutating func editRigSet(id: UUID, name: String, roots: [UUID], initial: UUID) throws {
        var draft = self
        guard let i = rigSetList.firstIndex(where: { $0.id == id }) else { throw RigSetError.missing }
        let title = try Self.rigName(name)
        guard !rigSetList.contains(where: { $0.id != id && $0.name.caseInsensitiveCompare(title) == .orderedSame })
        else { throw RigSetError.duplicateName }
        draft.rigSets?[i].name = title
        draft.rigSets?[i].rootIDs = roots
        draft.rigSets?[i].initialRootID = initial
        draft.rigSets?[i].switches.removeAll { !roots.contains($0.rootID) }
        try draft.validateRigSets()
        self = draft
    }

    mutating func pruneRigSets(removing removed: Set<UUID>) {
        guard let sets = rigSets else { return }
        let retained: [RigSet] = sets.compactMap { set in
            var g = set
            g.rootIDs.removeAll { removed.contains($0) }
            guard g.rootIDs.count >= 2, let first = g.rootIDs.first else { return nil }
            if removed.contains(g.initialRootID) { g.initialRootID = first }
            g.switches.removeAll { removed.contains($0.rootID) }
            return g
        }
        rigSets = retained.isEmpty ? nil : retained
    }

    func validateRigSets() throws {
        guard let groups = rigSets, !groups.isEmpty else { return }
        guard groups.count <= bones.count / 2 else { throw RigSetError.bounds }
        var identifiers = Set<UUID>()
        _ = try RigPartition(self)
        let labels = Dictionary(uniqueKeysWithValues: bones.map { ($0.id, $0) })
        for g in groups {
            guard (2...16).contains(g.rootIDs.count), g.rootIDs.contains(g.initialRootID),
                  identifiers.insert(g.id).inserted else { throw RigSetError.bounds }
            _ = try Self.rigName(g.name)
            var used = Set<RigFacing>()
            for id in g.rootIDs {
                guard let root = labels[id] else { throw RigSetError.missingBone }
                let tags = root.tags.filter { $0.hasPrefix(RigFacing.prefix) }
                if !tags.isEmpty {
                    guard tags.count == 1, let view = root.rigFacing, !root.tags.contains("turn:bridge"),
                          used.insert(view).inserted else { throw RigDirectionError.duplicate }
                }
            }
            guard g.switches.count <= 60_000 else { throw RigSetError.invalidCut }
            var previous = -1.0
            for cut in g.switches {
                // A temporarily shortened timeline may still contain perfectly good later cuts.
                guard cut.time.isFinite, cut.time >= 0, cut.time < 1_000_000,
                      cut.time > previous, g.rootIDs.contains(cut.rootID),
                      identifiers.insert(cut.id).inserted else { throw RigSetError.invalidCut }
                previous = cut.time
            }
        }
        // A shared prop cannot depend on a parent hidden by another angle.
        try validateParentCuts()
    }
}

private struct RigTree {
    var ids = Set<UUID>()
    var handles = Set<UUID>()
    var children: [UUID: [UUID]] = [:]
    var drivers: [UUID: [UUID]] = [:]
    init(_ bones: [Bone]) {
        for b in bones {
            ids.insert(b.id)
            if let p = b.parentID { children[p, default: []].append(b.id) }
            if b.isIKTarget { handles.insert(b.id) }
            for id in b.ikHandles { drivers[id, default: []].append(b.id) }
        }
    }
    func branch(_ root: UUID) -> Set<UUID> {
        var result = Set<UUID>(), frontier = [root]
        while let id = frontier.popLast() {
            guard result.insert(id).inserted else { continue }
            frontier.append(contentsOf: children[id] ?? [])
        }
        return result
    }
}

/// Membership depends on the authored tree, not the order of groups or bones
/// in a file. A group can be entirely inside one variant, never halfway across
/// alternatives. DFS intervals also make parent-cut safety a constant-time test.
struct RigPartition {
    private(set) var groupForRoot = [UUID: UUID]()
    private(set) var enclosingRoot = [UUID: UUID]()
    private(set) var nearestRoot = [UUID: UUID]()
    private(set) var index = [UUID: Int]()
    private(set) var subtree = [UUID: Range<Int>]()
    private(set) var preorder = [UUID]()
    private(set) var parent = [UUID: UUID]()

    init(_ project: Project) throws {
        let tree = RigTree(project.bones)
        guard tree.ids.count == project.bones.count else { throw RigSetError.overlap }
        for g in project.rigSetList {
            for id in g.rootIDs {
                guard tree.ids.contains(id) else { throw RigSetError.missingBone }
                guard !tree.handles.contains(id) else { throw RigSetError.handle }
                guard groupForRoot.updateValue(g.id, forKey: id) == nil else { throw RigSetError.overlap }
            }
        }
        // No recursion or repeated full subtree walks, including pasted,
        // reverse-order or pathologically deep graphs.
        var stack = [(id: UUID, exit: Bool)]()
        for b in project.bones {
            if let p = b.parentID, tree.ids.contains(p) { parent[b.id] = p }
            else { stack.append((b.id, false)) }
        }
        while let (id, exit) = stack.popLast() {
            if exit {
                if let start = index[id] { subtree[id] = start..<preorder.count }
                continue
            }
            guard index.updateValue(preorder.count, forKey: id) == nil else { throw RigSetError.overlap }
            preorder.append(id)
            let outer = parent[id].flatMap { nearestRoot[$0] }
            if groupForRoot[id] != nil {
                enclosingRoot[id] = outer
                nearestRoot[id] = id
            } else { nearestRoot[id] = outer }
            stack.append((id, true))
            for child in tree.children[id] ?? [] { stack.append((child, false)) }
        }
        guard preorder.count == project.bones.count else { throw RigSetError.overlap }
        for g in project.rigSetList {
            guard let first = g.rootIDs.first else { throw RigSetError.bounds }
            let owner = enclosingRoot[first]
            guard g.rootIDs.allSatisfy({ enclosingRoot[$0] == owner }),
                  owner.flatMap({ groupForRoot[$0] }) != g.id else { throw RigSetError.overlap }
        }
    }

    func contains(_ bone: UUID, under root: UUID) -> Bool {
        guard let i = index[bone], let interval = subtree[root] else { return false }
        return interval.contains(i)
    }

    func allowsParent(of child: UUID, to target: UUID) -> Bool {
        guard let required = nearestRoot[target] else { return true }
        return contains(child, under: required)
    }

    func path(above root: UUID) -> [UUID] {
        var id = enclosingRoot[root], path = [UUID]()
        while let current = id {
            path.append(current)
            id = enclosingRoot[current]
        }
        return Array(path.reversed())
    }
}

/// Evaluated *before* Smart Bones and live IK. Merely hiding a drawing is not
/// enough: an inactive solver must not keep changing the visible actor.
struct RigActivation {
    var inactive = Set<UUID>()
    // For a hidden branch, store the first different, visible alternative.
    // An outer switch takes priority over every nested switch below it.
    private var alternative = [UUID: UUID]()
    private var topology: RigPartition?

    init(_ project: Project, at time: Double) {
        let groups = project.rigSetList
        let gated = Set(project.layers.compactMap { layer -> UUID? in
            guard case .bone(let root, let span) = layer.stageLane,
                  !layer.visible || !span.contains(time) else { return nil }
            return root
        })
        guard !groups.isEmpty || !gated.isEmpty else { return }
        let tree = RigTree(project.bones)
        if !groups.isEmpty, let map = try? RigPartition(project) {
            topology = map
            var selections = [UUID: UUID]()
            for g in groups { selections[g.id] = g.activeRoot(at: time) }
            for id in map.preorder {
                if let p = map.parent[id], inactive.contains(p) {
                    inactive.insert(id)
                    alternative[id] = alternative[p]
                } else if gated.contains(id) {
                    inactive.insert(id)
                } else if let g = map.groupForRoot[id], let chosen = selections[g], chosen != id {
                    inactive.insert(id)
                    alternative[id] = chosen
                }
            }
        } else {
            // Incoming invalid graphs fail closed until the import gate
            // rejects them. Stage-only documents never need a partition.
            for root in gated.union(groups.flatMap(\.rootIDs)) where !inactive.contains(root) {
                inactive.formUnion(tree.branch(root))
            }
        }
        for (handle, drivers) in tree.drivers where tree.handles.contains(handle) &&
            drivers.allSatisfy({ inactive.contains($0) }) {
            inactive.formUnion(tree.branch(handle))
        }
    }

    func hides(_ layer: Layer) -> Bool {
        guard !inactive.isEmpty else { return false }
        let drivers = layer.rigDriverIDs
        for id in drivers where inactive.contains(id) {
            guard let alt = alternative[id], let map = topology else { return true }
            // A common torso isn't the other arm. A mesh explicitly weighted
            // to a live sibling variant (or its active finger) is shared.
            if !drivers.contains(where: { !inactive.contains($0) && map.contains($0, under: alt) }) { return true }
        }
        return false
    }
}

private extension Track {
    mutating func renewRigKeys() {
        for i in keys.indices { keys[i].id = UUID() }
    }

    /// A held track must match the sampler exactly, including defaults and
    /// modifier clocks on untouched tracks. Only the key IDs may differ.
    func matchesRigCopy(of source:Track) -> Bool {
        guard keys.count == source.keys.count else { return false }
        var checked = self
        for i in keys.indices {
            guard keys[i].id != source.keys[i].id else { return false }
            checked.keys[i].id = source.keys[i].id
        }
        return checked == source
    }
}

/// A readback for an explicit cut hold, not a new archive record. Each
/// counted channel is a single, editable key on the new branch only.
struct RigAngleCopy {
    let root: UUID
    let time: Double
    let boneKeys: Int
    let layerKeys: Int
}

extension Project {
    /// Duplicate a branch as an editable starting point, retaining its position, order,
    /// transforms and image assets. No offsets, redrawing or relinking external files.
    /// Validating a local copy keeps an invalid cloning request entirely non-mutating.
    @discardableResult
    mutating func duplicateRigAngle(rootID: UUID, name: String, groupName: String, at time: Double) throws -> UUID {
        try copyRigAngle(rootID:rootID,name:name,groupName:groupName,at:time,holdAction:false).root
    }

    /// Freeze only the effective Action channels in the copy. Do not clone
    /// a placement, change its other targets or pretend to inherit its clock.
    @discardableResult
    mutating func duplicateHeldRigAngle(rootID: UUID, name: String, groupName: String, at time: Double) throws -> RigAngleCopy {
        try copyRigAngle(rootID:rootID,name:name,groupName:groupName,at:time,holdAction:true)
    }

    private mutating func copyRigAngle(rootID: UUID, name: String, groupName: String, at time: Double,
                                       holdAction: Bool) throws -> RigAngleCopy {
        try ProjectFile.validate(self)
        guard let root = bone(rootID) else { throw RigSetError.missingBone }
        guard !root.isIKTarget else { throw RigSetError.handle }
        let title = try Self.rigName(name)
        guard !bones.contains(where: { $0.name.caseInsensitiveCompare(title) == .orderedSame }) else {
            throw RigSetError.duplicateAngleName
        }
        let cutTime = try rigTime(time)
        let group = rigSetList.first { $0.rootIDs.contains(rootID) }
        if let group, group.rootIDs.count >= 16 { throw RigSetError.bounds }
        let tree = RigTree(bones)
        var branch = tree.branch(rootID)
        // A standalone IK handle used only by this arm belongs to the arm too.
        // A deliberately shared controller stays common to the new and original poses.
        for (handle, users) in tree.drivers where tree.handles.contains(handle) &&
            users.allSatisfy({ branch.contains($0) }) && !branch.contains(handle) {
            guard let target = bone(handle), target.parentID == nil, tree.children[handle] == nil
            else { throw RigSetError.incompleteArt }
            branch.insert(handle)
        }
        guard !linkedSceneList.contains(where: { !branch.isDisjoint(with: $0.bones.values) }) else {
            throw RigSetError.linkedSource
        }
        var ancestors = Set<UUID>()
        var parent = root.parentID
        while let p = parent {
            guard !branch.contains(p), ancestors.insert(p).inserted else { throw RigSetError.overlap }
            parent = bone(p)?.parentID
        }
        let permitted = branch.union(ancestors)
        var artIDs = Set<UUID>()
        var layerChildren: [UUID: [UUID]] = [:]
        for l in layers {
            if let p = l.parentID { layerChildren[p, default: []].append(l.id) }
            if !branch.isDisjoint(with: l.rigDriverIDs) {
                guard l.rigDriverIDs.allSatisfy({ permitted.contains($0) }) else { throw RigSetError.incompleteArt }
                artIDs.insert(l.id)
            }
        }
        // A bound container owns its unbound artwork. Conversely, a selector such
        // as a hand/eye Switch may itself be unbound but own all the bound cels.
        var pending = Array(artIDs)
        while let id = pending.popLast() {
            for child in layerChildren[id] ?? [] where artIDs.insert(child).inserted { pending.append(child) }
        }
        var remaining = layerChildren.mapValues { $0.filter { !artIDs.contains($0) }.count }
        let byID = Dictionary(uniqueKeysWithValues: layers.map { ($0.id, $0) })
        pending = remaining.compactMap { $0.value == 0 ? $0.key : nil }
        while let id = pending.popLast() {
            guard let l = byID[id], l.isContainer, l.boundBoneIDs.isEmpty, artIDs.insert(id).inserted else { continue }
            if let p = l.parentID {
                remaining[p, default: 0] -= 1
                if remaining[p] == 0 { pending.append(p) }
            }
        }
        guard !linkedSceneList.contains(where: { !artIDs.isDisjoint(with: $0.layers.values) }) else {
            throw RigSetError.linkedSource
        }
        guard bones.count + branch.count <= 8_192, layers.count + artIDs.count <= 16_384
        else { throw RigSetError.sizeLimit }
        for l in layers {
            if artIDs.contains(l.id) {
                guard l.childIDs.allSatisfy({ artIDs.contains($0) }),
                      l.rigDriverIDs.allSatisfy({ permitted.contains($0) }) else { throw RigSetError.incompleteArt }
                if let pid = l.parentID, !artIDs.contains(pid), byID[pid]?.kind != .group {
                    // Adding a child to a shared Switch changes its index semantics.
                    throw RigSetError.incompleteArt
                }
            } else if l.maskStencils.contains(where: { artIDs.contains($0.source) }) { throw RigSetError.incompleteArt }
        }

        // Action placements address original UUIDs only. A clone receives
        // authored tracks, not those placements. At the snapped selection
        // frame, refuse to silently substitute base animation for the mixed
        // tracks. Ask the same sampler as Pose: a muted, unrelated, or
        // out-of-window placement is not a reason to block this branch.
        if holdAction {
            if let group {
                guard group.name == groupName else { throw RigSetError.missing }
                guard !group.switches.contains(where:{ abs($0.time-cutTime) < 1e-8 }) else { throw RigSetError.occupied }
            }
            try validateActionHold(branch:branch,art:artIDs,time:cutTime)
        }
        let sampled = evaluatingActions(at:cutTime)
        var boneKeys = 0, layerKeys = 0
        for i in bones.indices where branch.contains(bones[i].id) {
            let old = bones[i].anim, mixed = sampled.bones[i].anim
            guard old != mixed else { continue }
            guard holdAction else { throw RigSetError.activeAction }
            for slot in BoneProperty.allCases where old[slot] != mixed[slot] { boneKeys += 1 }
        }
        for i in layers.indices where artIDs.contains(layers[i].id) {
            let old = layers[i].anim, mixed = sampled.layers[i].anim
            guard old != mixed else { continue }
            guard holdAction else { throw RigSetError.activeAction }
            for slot in LayerProperty.allCases where old[slot] != mixed[slot] { layerKeys += 1 }
            if old.switchIndex != mixed.switchIndex {
                guard layers[i].kind == .switchLayer,
                      let index = Int(exactly:mixed.switchIndex.value(at:cutTime)),
                      layers[i].childIDs.indices.contains(index) else { throw RigSetError.unsafeHold }
                layerKeys += 1
            }
        }
        if holdAction && boneKeys + layerKeys == 0 { throw RigSetError.noAction }

        let boneMap = Dictionary(uniqueKeysWithValues: branch.map { ($0, UUID()) })
        let layerMap = Dictionary(uniqueKeysWithValues: artIDs.map { ($0, UUID()) })
        guard let newRoot = boneMap[rootID] else { throw RigSetError.missingBone }
        var draft = self
        for (i,b) in bones.enumerated() {
            guard let newID = boneMap[b.id] else { continue }
            var copy = b
            // mixAction substitutes only driven tracks, including the
            // categorical Switch default. Renew its temporary seed ID below.
            if holdAction { copy.anim = sampled.bones[i].anim }
            copy.id = newID
            if b.id == rootID { copy.tags.removeAll { $0.hasPrefix(RigFacing.prefix) } }
            copy.name = b.id == rootID ? title : title + " · " + b.name
            copy.parentID = b.parentID.map { boneMap[$0] ?? $0 }
            copy.ikTargetID = b.ikTargetID.map { boneMap[$0] ?? $0 }
            copy.fkFollow = b.fkFollow?.remap { boneMap[$0] ?? $0 }
            copy.smartChannels = SmartChannelTrack.remap(b.smartChannels) { boneMap[$0] ?? $0 }
            copy.ikChain?.remap(boneMap, renewKeys: true)
            copy.remapParents(boneMap)
            copy.anim.x.renewRigKeys(); copy.anim.y.renewRigKeys(); copy.anim.rotation.renewRigKeys()
            copy.anim.scaleX.renewRigKeys(); copy.anim.scaleY.renewRigKeys()
            draft.bones.append(copy)
        }
        let curveGroups = Project.freshCurverGroups(layers.filter { layerMap[$0.id] != nil })
        for (i,l) in layers.enumerated() {
            guard let newID = layerMap[l.id] else { continue }
            var copy = l
            if holdAction { copy.anim = sampled.layers[i].anim }
            copy.id = newID
            copy.name = title + " · " + l.name
            copy.parentID = l.parentID.map { layerMap[$0] ?? $0 }
            copy.childIDs = l.childIDs.compactMap { layerMap[$0] }
            if var f = copy.pathFollow {
                f.guide = layerMap[f.guide] ?? f.guide
                f.progress.renewRigKeys()
                copy.pathFollow = f
            }
            copy.remapStencils { layerMap[$0] ?? $0 }
            copy.boundBoneIDs = l.boundBoneIDs.map { boneMap[$0] ?? $0 }
            copy.mapCurverBones(sharing:curveGroups) { boneMap[$0] ?? $0 }
            copy.remapStageLane(boneMap)
            if var patch = copy.jointPatch {
                patch.source = layerMap[patch.source] ?? patch.source
                patch.bone = boneMap[patch.bone] ?? patch.bone
                copy.jointPatch = patch
            }

            copy.weightOverrides = l.weightOverrides?.mapValues { weights in
                var result = [UUID: Double]()
                for (id, w) in weights { result[boneMap[id] ?? id] = w }
                return result
            }
            copy.anim.x.renewRigKeys(); copy.anim.y.renewRigKeys(); copy.anim.rotation.renewRigKeys()
            copy.anim.scaleX.renewRigKeys(); copy.anim.scaleY.renewRigKeys()
            copy.anim.opacity.renewRigKeys(); copy.anim.switchIndex.renewRigKeys()
            if let pid = l.parentID, layerMap[pid] == nil, let i = draft.layerIndex(pid),
               draft.layers[i].childIDs.contains(l.id) {
                draft.layers[i].childIDs.append(newID)
            }
            draft.layers.append(copy)
        }
        for (i, driver) in smartBoneList.enumerated() {
            func remap(_ target: SmartBoneTarget) -> SmartBoneTarget? {
                let map = target.kind == .boneRotation ? boneMap : layerMap
                guard let id = map[target.targetID] else { return nil }
                var out = target
                out.targetID = id
                return out
            }
            if let source = boneMap[driver.boneID] {
                var copy = driver
                copy.id = UUID(); copy.boneID = source; copy.name = title + " · " + driver.name
                copy.targets = driver.targets.map { remap($0) ?? $0 }
                draft.smartBones?.append(copy)
            } else {
                // Common parent controls still reach the alternate expression/pose.
                let additional = driver.targets.compactMap(remap)
                if !additional.isEmpty {
                    guard !linkedSceneList.contains(where: { $0.smartBones.values.contains(driver.id) })
                    else { throw RigSetError.linkedSource }
                    draft.smartBones?[i].targets.append(contentsOf: additional)
                }
            }
        }
        // Copy the nested selectors, not merely the currently exposed drawings.
        // Their keys are independent; an enclosed child must never go live twice.
        var titles = Set(rigSetList.map { $0.name.lowercased() })
        for inner in rigSetList where inner.id != group?.id && !branch.isDisjoint(with: inner.rootIDs) {
            guard inner.rootIDs.allSatisfy({ boneMap[$0] != nil }), let initial = boneMap[inner.initialRootID]
            else { throw RigSetError.overlap }
            let base = String((title + " · " + inner.name).prefix(40))
            var name = base, suffix = 2
            while !titles.insert(name.lowercased()).inserted {
                name = base + " #" + String(suffix)
                suffix += 1
            }
            var clone = RigSet(name: name, rootIDs: inner.rootIDs.compactMap { boneMap[$0] }, initialRootID: initial)
            for key in inner.switches {
                guard let id = boneMap[key.rootID] else { throw RigSetError.missingBone }
                clone.switches.append(RigCut(time: key.time, rootID: id))
            }
            draft.rigSets = draft.rigSetList + [clone]
        }
        let groupID: UUID
        if let group {
            groupID = group.id
            try draft.editRigSet(id: group.id, name: group.name, roots: group.rootIDs + [newRoot],
                                 initial: group.initialRootID)
        } else {
            groupID = try draft.addRigSet(name: groupName, roots: [rootID, newRoot])
        }
        try draft.selectRigPath(group: groupID, root: newRoot, at: time)
        try ProjectFile.validate(draft)
        if holdAction {
            try verifyActionHold(draft,sampled:sampled,boneMap:boneMap,layerMap:layerMap,time:cutTime)
        }
        self = draft
        return RigAngleCopy(root:newRoot,time:cutTime,boneKeys:boneKeys,layerKeys:layerKeys)
    }
}

private extension Project {
    /// Holding an Action is narrower than cloning authored tracks. In
    /// particular, do not leave a camera/follow control pointing to a
    /// newly hidden branch, or rewrite a shared parent to install the copy.
    func validateActionHold(branch:Set<UUID>,art:Set<UUID>,time:Double) throws {
        guard time < duration, filmMaster == nil, linkedSceneList.isEmpty, localLayerReferences.isEmpty,
              camera.multiplane?.enabled != true,
              camera.smartChannels?.contains(where:{ branch.contains($0.driver) }) != true,
              camera.subjectCues?.contains(where:{ !art.isDisjoint(with:$0.targets) }) != true,
              RigActivation(self,at:time).inactive.isDisjoint(with:branch) else { throw RigSetError.unsafeHold }
        guard bones.count <= 2048, layers.count <= 4096, branch.count <= 256, art.count <= 512
        else { throw RigSetError.holdLimit }
        for rig in smartBoneList {
            guard !branch.contains(rig.boneID),
                  !rig.targets.contains(where:{ branch.contains($0.targetID) || art.contains($0.targetID) })
            else { throw RigSetError.unsafeHold }
        }
        var budget = 200_000
        for b in bones {
            guard branch.isDisjoint(with:b.fkFollow?.sources ?? []),
                  b.smartChannels?.contains(where:{ branch.contains($0.driver) }) != true
            else { throw RigSetError.unsafeHold }
            guard branch.contains(b.id) else { continue }
            guard b.ikTargetID == nil, b.ikChain == nil, !b.isIKTarget, b.fkFollow == nil,
                  b.smartChannels == nil, b.parentCuts == nil, b.dynamics == nil, !b.tags.contains("turn:bridge")
            else { throw RigSetError.unsafeHold }
            for slot in BoneProperty.allCases { budget -= b.anim[slot].keys.count }
        }
        for l in layers {
            if !art.contains(l.id) {
                if let guide = l.pathFollow?.guide, art.contains(guide) { throw RigSetError.unsafeHold }
                if let cage = l.warpCage, !branch.isDisjoint(with:cage.bones.compactMap({ $0 })) {
                    throw RigSetError.unsafeHold
                }
                continue
            }
            guard l.parentID.map({ art.contains($0) }) ?? true,
                  l.kind != .particle, l.stageLane == nil, l.sourceSample == nil, l.meshStage == nil,
                  l.mediaSamples == nil, l.externalMedia == nil, l.psdBinding == nil, l.psdArchive == nil,
                  l.jointPatch == nil, l.maskStencils.isEmpty, l.memberMask == nil, l.pathFollow == nil,
                  l.smartShapes == nil, l.smartChannels == nil, l.curvers == nil, l.warpCage == nil,
                  l.switchChildInterpolation != true, !l.isCelExposureTrack,
                  l.boundBoneIDs.isEmpty || (l.bindingMode == .rigid && l.boundBoneIDs.count == 1)
            else { throw RigSetError.unsafeHold }
            for slot in LayerProperty.allCases { budget -= l.anim[slot].keys.count }
            budget -= l.anim.switchIndex.keys.count
        }
        guard budget >= 0 else { throw RigSetError.holdLimit }
    }

    /// Compare evaluated matrices and exposure, not merely authored key
    /// counts. Names break painter-order ties; even a correct transform is
    /// insufficient if renaming the copy moves it behind another drawing.
    func verifyActionHold(_ draft:Project,sampled:Project,boneMap:[UUID:UUID],layerMap:[UUID:UUID],time:Double) throws {
        guard draft.bones.prefix(bones.count).elementsEqual(bones),
              draft.layers.prefix(layers.count).elementsEqual(layers),
              draft.actions == actions, draft.actionInstances == actionInstances,
              draft.smartBones == smartBones else { throw RigSetError.holdMismatch }
        let before = Pose(project:self,time:time), after = Pose(project:draft,time:time)
        guard before.camera == after.camera else { throw RigSetError.holdMismatch }
        for (i,b) in bones.enumerated() {
            let id = boneMap[b.id] ?? b.id
            guard before.boneWorld[b.id] == after.boneWorld[id],
                  before.boneRest[b.id] == after.boneRest[id],
                  before.dialRotations[b.id] == after.dialRotations[id]
            else { throw RigSetError.holdMismatch }
            if id != b.id {
                guard before.boneWorld[b.id] != nil, after.boneWorld[b.id] == nil, let copy = draft.bone(id)
                else { throw RigSetError.holdMismatch }
                for slot in BoneProperty.allCases {
                    guard copy.anim[slot].matchesRigCopy(of:sampled.bones[i].anim[slot]) else { throw RigSetError.holdMismatch }
                }
            }
        }
        for (i,l) in layers.enumerated() {
            let id = layerMap[l.id] ?? l.id
            let selected = before.activeChild[l.id].map { layerMap[$0] ?? $0 }
            guard let copy = after.layerAt(id), before.layerTransform[l.id] == after.layerTransform[id],
                  before.layerOpacity[l.id] == after.layerOpacity[id],
                  before.effectiveOpacity(l) == after.effectiveOpacity(copy),
                  selected == after.activeChild[id], id == l.id || !after.isVisible(l)
            else { throw RigSetError.holdMismatch }
            if id != l.id {
                let track = sampled.layers[i].anim
                guard copy.anim.switchIndex.matchesRigCopy(of:track.switchIndex) else { throw RigSetError.holdMismatch }
                for slot in LayerProperty.allCases {
                    guard copy.anim[slot].matchesRigCopy(of:track[slot]) else { throw RigSetError.holdMismatch }
                }
            }
        }
        let expected = sortedLayers.filter { before.isVisible($0) }.map { layerMap[$0.id] ?? $0.id }
        let actual = draft.sortedLayers.filter { after.isVisible($0) }.map(\.id)
        guard actual == expected else { throw RigSetError.holdMismatch }
    }
}

// MARK: - Authored facing and hierarchical rig selection

/// On a 2D stage, downstage is towards the viewer (positive Y). Metadata
/// stays on the artist's root bone when it is renamed, cloned or relinked.
enum RigFacing: String, CaseIterable {
    case left, right, front, back, frontLeft, frontRight, backLeft, backRight
    static let prefix = "animuse:rig-facing:"
    var title: String {
        switch self {
        case .left: return "左侧"
        case .right: return "右侧"
        case .front: return "正面"
        case .back: return "背面"
        case .frontLeft: return "左前"
        case .frontRight: return "右前"
        case .backLeft: return "左后"
        case .backRight: return "右后"
        }
    }

    static func heading(_ delta: Vec2, available: [Self: UUID]) -> Self {
        let circle: [Self] = [.right, .frontRight, .front, .frontLeft, .left, .backLeft, .back, .backRight]
        let bin = Int((delta.angle * 4 / Double.pi).rounded())
        let nearest = circle[(bin + 8) % 8]
        if available[nearest] != nil || bin.isMultiple(of: 2) { return nearest }
        // Don't substitute a front view when lateral motion dominates.
        if abs(delta.x) >= abs(delta.y) { return delta.x > 0 ? .right : .left }
        return delta.y > 0 ? .front : .back
    }
}

extension Bone {
    var rigFacing: RigFacing? {
        guard let tag = tags.first(where: { $0.hasPrefix(RigFacing.prefix) }) else { return nil }
        return RigFacing(rawValue: String(tag.dropFirst(RigFacing.prefix.count)))
    }
}

enum RigDirectionError: LocalizedError {
    case duplicate, noDrawing(RigFacing), noTravel, gated, feedback, bounds, bridge
    var errorDescription: String? {
        switch self {
        case .duplicate: return "每个方向只能对应一套原稿。请先取消原来的方向标记。"
        case .noDrawing(let d): return "缺少「\(d.title)」造型。请先在角度组中标明对应方向，未写入任何切换点。"
        case .noTravel: return "区间内没有达到阈值的移动，请改选位移骨、调整区间或降低阈值。"
        case .gated: return "这段时间内上级造型、控制骨或所选分支未启用，请先切换上级或缩短区间。"
        case .feedback: return "请使用不受本组切换影响的公共位移骨，避免位置和朝向互相驱动。"
        case .bounds: return "请在片长内选择 1–3600 帧，阈值 0.01–100 像素/帧。复杂骨架请分段处理。"
        case .bridge: return "中间转身分支不能当作固定方向原稿。"
        }
    }
}

extension Project {
    func rigContainers(of group: UUID) throws -> [UUID] {
        guard let root = rigSetList.first(where: { $0.id == group })?.rootIDs.first else {
            throw RigSetError.missing
        }
        return try RigPartition(self).path(above: root)
    }

    private func requireLocalRig(_ group: UUID, roots: [UUID]) throws {
        let ids = Set(roots)
        guard !linkedSceneList.contains(where: {
            $0.rigs.values.contains(group) || !ids.isDisjoint(with: $0.bones.values)
        }) else { throw RigSetError.linkedSource }
    }

    mutating func setRigFacing(group: UUID, root: UUID, facing: RigFacing?) throws {
        guard let g = rigSetList.first(where: { $0.id == group }), g.rootIDs.contains(root),
              let i = boneIndex(root) else { throw RigSetError.missingBone }
        try requireLocalRig(group, roots: g.rootIDs)
        guard !bones[i].tags.contains("turn:bridge") else { throw RigDirectionError.bridge }
        var draft = self
        draft.bones[i].tags.removeAll { $0.hasPrefix(RigFacing.prefix) }
        if let facing { draft.bones[i].tags.append(RigFacing.prefix + facing.rawValue) }
        try draft.validateRigSets()
        self = draft
    }

    /// A separate command from keying a local selector: expose a dormant
    /// expression AND its containing body in one reversible transaction.
    @discardableResult
    mutating func selectRigPath(group: UUID, root: UUID, at time: Double) throws -> Int {
        let t = try rigTime(time)
        let map = try RigPartition(self)
        guard map.groupForRoot[root] == group else { throw RigSetError.missingBone }
        var draft = self, written = 0
        for id in map.path(above: root) + [root] {
            guard let owner = map.groupForRoot[id], let g = rigSetList.first(where: { $0.id == owner })
            else { throw RigSetError.missing }
            if owner == group || g.activeRoot(at: t) != id {
                try requireLocalRig(owner, roots: g.rootIDs)
                try draft.switchRig(id: owner, rootID: id, at: t)
                written += 1
            }
        }
        guard !RigActivation(draft, at: t).inactive.contains(root) else { throw RigDirectionError.gated }
        try draft.validateRigSets()
        self = draft
        return written
    }

    /// Sample the evaluated world-space trajectory (not camera motion or just
    /// raw X keys). Emit normal editable hold keys for [from,to), preserving
    /// stationary poses and restoring the original view at a partial range end.
    @discardableResult
    mutating func followRigMotion(group: UUID, driver: UUID, from: Double, to: Double,
                                  threshold: Double) throws -> Int {
        try validateRigSets()
        guard (1...240).contains(fps), (0.01...100).contains(threshold),
              let gIndex = rigSetList.firstIndex(where: { $0.id == group }),
              let control = bone(driver) else { throw RigDirectionError.bounds }
        let g = rigSetList[gIndex]
        try requireLocalRig(group, roots: g.rootIDs)
        let map = try RigPartition(self)
        guard !g.rootIDs.contains(where: { map.contains(driver, under: $0) }) else { throw RigDirectionError.feedback }
        let lo = try rigTime(from), hi = try rigTime(to), rate = frameRate
        let start = Int((lo * rate).rounded()), end = Int((hi * rate).rounded())
        guard (1...3600).contains(end - start), bones.count <= 8192,
              (end - start + 1) * bones.count <= 2_000_000 else { throw RigDirectionError.bounds }
        func time(_ frame: Int) -> Double { min(hi, Double(frame) / rate) }
        var available = [RigFacing: UUID]()
        for root in g.rootIDs {
            if let direction = bone(root)?.rigFacing { available[direction] = root }
        }
        var fixed = [Int: UUID]()
        for key in g.switches where key.time >= lo - 1e-8 && key.time < hi - 1e-8 {
            let frame = Int((key.time * rate).rounded())
            guard abs(key.time - time(frame)) < 1e-8, fixed.updateValue(key.rootID, forKey: frame) == nil else {
                throw RigSetError.occupied
            }
        }
        // Evaluation needs stage gates and all bone/action/solver channels,
        // not unrelated artwork, particle systems or the camera.
        func sampleRig(_ project: Project) -> Project {
            var sample = project
            sample.layers.removeAll { layer in
                if case .bone = layer.stageLane { return false }
                return true
            }
            sample.camera.multiplane = nil
            sample.camera.subjectCues = nil
            return sample
        }
        let sample = sampleRig(self)
        func point(_ pose: Pose) throws -> Vec2 {
            guard pose.boneWorld[driver] != nil else { throw RigDirectionError.gated }
            let v = pose.boneHead(control)
            guard v.x.isFinite && v.y.isFinite, abs(v.x) < 1e10, abs(v.y) < 1e10 else {
                throw RigDirectionError.bounds
            }
            return v
        }
        var locations = [Vec2]()
        for frame in start...end {
            if Task.isCancelled { throw CancellationError() }
            locations.append(try point(Pose(project: sample, time: time(frame))))
        }
        var inserted = [RigCut](), selected = g.activeRoot(at: lo), moved = false
        for i in start..<end {
            let delta = locations[i - start + 1] - locations[i - start]
            let desired: UUID
            if delta.length >= threshold {
                moved = true
                let direction = RigFacing.heading(delta, available: available)
                guard let view = available[direction] else { throw RigDirectionError.noDrawing(direction) }
                desired = view
            } else { desired = fixed[i] ?? selected }
            if let prior = fixed[i] {
                guard prior == desired else { throw RigSetError.occupied }
            } else if desired != selected {
                inserted.append(RigCut(time: time(i), rootID: desired))
            }
            selected = desired
        }
        guard moved else { throw RigDirectionError.noTravel }
        let resume = g.activeRoot(at: hi)
        if hi < duration - 1e-8 && selected != resume && !g.switches.contains(where: { abs($0.time - hi) < 1e-8 }) {
            inserted.append(RigCut(time: hi, rootID: resume))
        }
        guard g.switches.count + inserted.count <= 60_000 else { throw RigSetError.invalidCut }
        var draft = self
        draft.rigSets?[gIndex].switches = (g.switches + inserted).sorted { $0.time < $1.time }
        try draft.validateRigSets()
        let verified = sampleRig(draft)
        let finalGroup = draft.rigSetList[gIndex]
        for i in start...end {
            if Task.isCancelled { throw CancellationError() }
            let pose = Pose(project: verified, time: time(i))
            if i < end && pose.boneWorld[finalGroup.activeRoot(at: time(i))] == nil { throw RigDirectionError.gated }
            guard try point(pose).distance(to: locations[i - start]) < 1e-6 else { throw RigDirectionError.feedback }
        }
        self = draft
        return inserted.count
    }
}
