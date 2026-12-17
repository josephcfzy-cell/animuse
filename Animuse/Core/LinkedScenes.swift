import Foundation

/// Local visual references materialize ordinary native layers. The renderer, undo
/// stack and package exporter need no disk or network access to draw an instance.
/// Only the library UI may choose or reopen a source. The planner gets no paths.
extension LinkedScenes {
    enum Problem: LocalizedError {
        case selfLink, nested, noSource, noVisuals, sourceLayer, invalid, orphanMask
        case changed, targeted, overrides, limits, stale, dependencyChanged, placement
        var errorDescription: String? {
            switch self {
            case .selfLink: return "不能把当前工程引用到自己。"
            case .nested: return "引用会形成循环，或超过 8 级、128 个嵌套实例；已保留原画面。"
            case .dependencyChanged: return "嵌套引用清单已变化。请从内向外逐个确认并保存新的直接来源，再查看清单并逐级刷新。"
            case .placement: return "引用组位置、缩放、透明度或时刻无效，或通道被其他动画控制。"
            case .noSource: return "找不到本机来源。已保留画面，可重新关联改名后的工程。"
            case .noVisuals: return "来源中没有可绘制的图层。"
            case .sourceLayer: return "来源图层已移除或移动，未覆盖本地快照。"
            case .invalid: return "来源包含无效或循环的图层、骨骼或素材关系，未更新。"
            case .orphanMask: return "选中图层使用了组外蒙版，请改为引用完整画面。"
            case .changed: return "引用组结构已在本地改变。请撤销改动或解除关联后再操作。"
            case .targeted: return "其他内容还在使用来源删除的对象，本地快照已保留。"
            case .overrides: return "来源删除了带本地修改的内容。可先解除关联，或明确选择按来源重置。"
            case .limits: return "引用数量或图层规模超过本机工作台上限。"
            case .stale: return "当前工程已切换或继续编辑。为了保留新改动，请重试。"
            }
        }
    }

    @discardableResult static func attach(source: Project, sourceID: String, sourceLayerID: UUID? = nil,
                                           hostID: String, to host: inout Project, modified: Date? = nil) throws -> UUID {
        guard host.linkedSceneList.count < LinkedScene.linkedSceneLimit, !sourceID.hasPrefix(LinkedScene.liveRigPrefix)
        else { throw Problem.limits }
        let link = LinkedScene(sourceID: sourceID, sourceName: source.name, sourceLayerID: sourceLayerID)
        try install(link, prior: nil, source: source, hostID: hostID, host: &host, modified: modified, reset: false)
        return link.id
    }

    static func refresh(_ id: UUID, source: Project, hostID: String, in host: inout Project,
                        relinkTo sourceID: String? = nil, modified: Date? = nil, reset: Bool = false) throws {
        guard let old = host.fileLinkedSceneList.first(where: { $0.id == id }),
              sourceID?.hasPrefix(LinkedScene.liveRigPrefix) != true else { throw Problem.changed }
        try validateOwnership(old, in: host)
        var link = old
        if let sourceID {
            // A renamed or imported copy keeps its source layer UUIDs. Never
            // silently replace a missing reference with an unrelated document.
            guard source.layers.contains(where: { old.layers[$0.id] != nil }) else { throw Problem.sourceLayer }
            link.sourceID = sourceID
        }
        // Preview eyes are not authored overrides. Merge with the underlying
        // eyes, update the return state, then reinstate the current display.
        // This also lets source deletions remove temporarily hidden objects.
        let hasPerformances = old.hasShotPerformances(in:host)
        // A temporary eye preview cannot be treated as authored visibility.
        // Refuse the whole refresh rather than stamp a new source onto stale
        // performance copies. Restore the named preview first.
        guard !hasPerformances || host.layerCompRestore == nil else { throw RigFailure.conflict }
        guard var originals = host.layerCompRestore else {
            var candidate = host
            try install(link, prior: old, source: source, hostID: hostID, host: &candidate, modified: modified, reset: reset)
            if hasPerformances { try candidate.refreshRigReferences(previous:host) }
            host = candidate
            return
        }
        var base = host
        let owned = Set(old.layers.values)
        var preview = [UUID: Bool]()
        for i in base.layers.indices {
            let localID = base.layers[i].id
            guard owned.contains(localID), let original = originals[localID] else { continue }
            preview[localID] = base.layers[i].visible
            base.layers[i].visible = original
        }
        try install(link, prior: old, source: source, hostID: hostID, host: &base, modified: modified, reset: reset)
        for i in base.layers.indices {
            let localID = base.layers[i].id
            guard let eye = preview[localID] else { continue }
            originals[localID] = base.layers[i].visible
            base.layers[i].visible = eye
        }
        base.layerCompRestore = originals
        host = base
    }

    /// Remove only link ownership. Former instance remains editable, including
    /// its group, its transforms, and the exact visual stacking relationship.
    @discardableResult static func unlink(_ id: UUID, in host: inout Project) -> Bool {
        guard let link = host.linkedSceneList.first(where: { $0.id == id }),
              !link.hasShotPerformances(in:host) else { return false }
        var draft = host
        draft.linkedScenes?.removeAll { $0.id == id }
        if draft.linkedScenes?.isEmpty == true { draft.linkedScenes = nil }
        if let playback = link.actionPlayback { playback.promote(into:&draft) }

        // Named palettes from different files can disagree. Renaming the
        // now-local palette (once per distinct linked style) preserves all
        // rendered colours and keyframes without mutating the host palette.
        let releasing = Set(link.layers.values)
        let reserved = host.paintReadOnlyLayers
        var palette = [String:PaintStyle]()
        for layer in host.layers where !reserved.contains(layer.id) {
            for shape in layer.art?.shapes ?? [] {
                if let paint = shape.paintStyle, !paint.name.isEmpty { palette[paint.name] = paint }
            }
        }
        var renamed = [PaintStyle:String]()
        for i in draft.layers.indices {
            if draft.layers[i].tags.contains(link.ownerTag) { draft.layers[i].tags.removeAll { $0 == link.ownerTag } }
            guard releasing.contains(draft.layers[i].id), var art = draft.layers[i].art else { continue }
            var edited = false
            for j in art.shapes.indices {
                guard var paint = art.shapes[j].paintStyle, !paint.name.isEmpty else { continue }
                if let name = renamed[paint] {
                    paint.name = name
                } else if let conflict = palette[paint.name], paint != conflict {
                    let stem = String(paint.name.unicodeScalars.prefix(44))
                    var k = 1, name = stem + " · 引用"
                    while palette[name] != nil { k += 1; name = stem + " · 引用 " + String(k) }
                    renamed[paint] = name
                    paint.name = name
                }
                if art.shapes[j].paintStyle?.name != paint.name { art.shapes[j].paintStyle = paint; edited = true }
                palette[paint.name] = paint
            }
            if edited { draft.layers[i].art = art }
        }
        for i in draft.bones.indices where draft.bones[i].tags.contains(link.ownerTag) {
            draft.bones[i].tags.removeAll { $0 == link.ownerTag }
        }
        do { try ProjectFile.validate(draft) } catch { return false }
        host = draft
        return true
    }

    private static func validateOwnership(_ old: LinkedScene, in host: Project) throws {
        let layers = Set(old.layers.values), bones = Set(old.bones.values)
        guard let group = host.layer(old.groupID), group.kind == .group,
              group.tags.contains(old.ownerTag), group.tags.contains(LinkedScene.stackTag),
              host.linkedSceneList.filter({ $0.id == old.id }).count == 1,
              !layers.contains(old.groupID), layers.count == old.layers.count, bones.count == old.bones.count,
              Set(host.descendants(ofLayer: group.id)) == layers,
              layers.allSatisfy({ host.layer($0)?.tags.contains(old.ownerTag) == true }),
              bones.allSatisfy({ host.bone($0)?.tags.contains(old.ownerTag) == true }),
              Set(old.assets.values).count == old.assets.count,
              Set(old.assets.values).isSubset(of: Set(host.assets.map(\.id))),
              Set(old.smartBones.values).count == old.smartBones.count,
              Set(old.rigs.values).count == old.rigs.count else { throw Problem.changed }
        let assignedAssets = Set(host.layers.filter { layers.contains($0.id) }.compactMap(\.assetID))
        guard Set(old.assets.values) == assignedAssets else { throw Problem.changed }
        let ownedSmart = host.smartBoneList.filter { old.smartBones.values.contains($0.id) }
        let ownedRigs = host.rigSetList.filter { old.rigs.values.contains($0.id) }
        guard ownedSmart.count == old.smartBones.count, ownedRigs.count == old.rigs.count,
              ownedSmart.allSatisfy({ bones.contains($0.boneID) && $0.targets.allSatisfy {
                  $0.kind == .boneRotation ? bones.contains($0.targetID) : layers.contains($0.targetID)
              }}), ownedRigs.allSatisfy({ Set($0.rootIDs).isSubset(of: bones) })
        else { throw Problem.changed }
        for other in host.linkedSceneList where other.id != old.id {
            guard other.groupID != group.id, layers.isDisjoint(with: other.layers.values),
                  bones.isDisjoint(with: other.bones.values), Set(old.assets.values).isDisjoint(with: other.assets.values),
                  Set(old.smartBones.values).isDisjoint(with: other.smartBones.values),
                  Set(old.rigs.values).isDisjoint(with: other.rigs.values) else { throw Problem.changed }
        }
    }

    /// Reject references spanning unrelated trees or broken parent chains. The
    /// sorted list and the live IK solver both assume these are acyclic.
    private static func checkTree<T>(_ rows: [T], id: KeyPath<T, UUID>, parent: KeyPath<T, UUID?>) throws {
        var links = [UUID: UUID](), known = Set<UUID>(), done = Set<UUID>()
        for row in rows {
            let key = row[keyPath: id]
            guard known.insert(key).inserted else { throw Problem.invalid }
            if let target = row[keyPath: parent] { links[key] = target }
        }
        for key in known where !done.contains(key) {
            var path = Set<UUID>(), cursor: UUID? = key
            while let k = cursor, !done.contains(k) {
                guard known.contains(k), path.insert(k).inserted else { throw Problem.invalid }
                cursor = links[k]
            }
            done.formUnion(path)
        }
    }

    struct Scope {
        var layerIDs: Set<UUID>
        var boneIDs: Set<UUID>
        var assetIDs: Set<UUID>
        var drivers: [SmartBone]
        var rigs: [RigSet]
    }

    static func sourceScope(_ source: Project, root: UUID?, validated: Bool = false) throws -> Scope {
        try sourceScope(source,root:root,validated:validated,shelfParent:nil)
    }

    private static func sourceScope(_ source:Project, root:UUID?, validated:Bool,
                                    shelfParent:UUID?) throws -> Scope {
        guard source.linkedSceneList.count <= LinkedScene.linkedSceneLimit else { throw Problem.limits }
        guard source.layers.count <= 8_192, source.bones.count <= 4_096 else { throw Problem.limits }
        if !validated { try ProjectFile.validate(source) }
        try checkTree(source.layers, id: \.id, parent: \.parentID)
        try checkTree(source.bones, id: \.id, parent: \.parentID)
        let layers: Set<UUID>
        if let root {
            guard let item = source.layer(root), item.parentID == shelfParent else { throw Problem.sourceLayer }
            layers = Set([root] + source.descendants(ofLayer: root))
        } else { layers = Set(source.layers.filter { $0.stageLane?.clip == nil }.map(\.id)) }
        let picked = source.layers.filter { layers.contains($0.id) }
        guard picked.contains(where: \.isRenderable) else { throw Problem.noVisuals }
        guard !picked.contains(where:{ $0.planeTravel != nil }) else { throw PlaneTravelEdit.Problem.target }
        let assets = Set(picked.compactMap(\.assetID))
        guard assets.isSubset(of: Set(source.assets.map(\.id))) else { throw Problem.invalid }
        var bones = root == nil ? Set(source.bones.map(\.id)) : Set<UUID>()
        let byID = Dictionary(uniqueKeysWithValues: source.layers.map { ($0.id, $0) })
        for layer in picked {
            guard Set(layer.childIDs).count == layer.childIDs.count,
                  layer.childIDs.allSatisfy({ layers.contains($0) && byID[$0]?.parentID == layer.id })
            else { throw Problem.invalid }
            guard layer.maskStencils.allSatisfy({ layers.contains($0.source) }) else { throw Problem.orphanMask }
            if let g = layer.pathFollow?.guide, !layers.contains(g) { throw Problem.sourceLayer }
            var masks = Set([layer.id]), next = layer.maskLayerID
            while let id = next {
                guard layers.contains(id) else { throw Problem.orphanMask }
                guard masks.insert(id).inserted else { throw Problem.invalid }
                next = byID[id]?.maskLayerID
            }
            bones.formUnion(layer.rigDriverIDs)
            if let patch = layer.jointPatch {
                guard layers.contains(patch.source) else { throw Problem.sourceLayer }
                bones.insert(patch.bone)
            }
            if let weights = layer.weightOverrides { for influences in weights.values { bones.formUnion(influences.keys) } }
        }

        // Closure of only the rig dependencies needed by the selected artwork.
        // Do not bring in unrelated images, tracks or a second character's art.
        var changed = true
        while changed {
            let count = bones.count
            for b in source.bones where bones.contains(b.id) {
                if let parent = b.parentID { bones.insert(parent) }
                bones.formUnion(b.ikHandles)
                bones.formUnion(b.switchedParentIDs)
                if let follow = b.fkFollow { bones.formUnion(follow.sources) }
                if let channels = b.smartChannels { bones.formUnion(channels.map(\.driver)) }
            }
            // A layer skinned just to a proximal bone still receives a long
            // chain driven by a distal joint. Carry its complete dependency.
            for tip in source.bones {
                guard tip.ikTargetID != nil else { continue }
                let ids = source.ikJoints(for: tip, length: tip.ikChain?.count ?? 2).map(\.id)
                if !bones.isDisjoint(with: ids) { bones.formUnion(ids); bones.formUnion(tip.ikHandles) }
            }
            for g in source.rigSetList where !bones.isDisjoint(with: g.rootIDs) { bones.formUnion(g.rootIDs) }
            for driver in source.smartBoneList where driver.targets.contains(where: {
                $0.kind == .boneRotation ? bones.contains($0.targetID) : layers.contains($0.targetID)
            }) { bones.insert(driver.boneID) }
            changed = bones.count > count
        }
        guard bones.isSubset(of: Set(source.bones.map(\.id))) else { throw Problem.invalid }
        let drivers: [SmartBone] = source.smartBoneList.compactMap { item in
            var driver = item
            driver.targets = item.targets.filter { $0.kind == .boneRotation ? bones.contains($0.targetID) : layers.contains($0.targetID) }
            return driver.targets.isEmpty ? nil : driver
        }
        guard Set(drivers.map(\.id)).count == drivers.count else { throw Problem.invalid }
        let rigs = source.rigSetList.filter { !bones.isDisjoint(with: $0.rootIDs) }
        return Scope(layerIDs: layers, boneIDs: bones, assetIDs: assets, drivers: drivers, rigs: rigs)
    }

    /// Events inside an embedded source must keep their identity even if an
    /// intermediate document has not saved the latest child revision. Derive
    /// new mapped IDs from (instance, domain, upstream UUID), not from names,
    /// timing, or refresh count. Existing files retain their stored mappings.
    fileprivate static func scoped(_ id: UUID, in owner: UUID, domain: String) -> UUID {
        var a: UInt64 = 0xcbf29ce484222325, b: UInt64 = 0x84222325cbf29ce4
        for byte in "\(owner)|\(domain)|\(id)".utf8 {
            a = (a ^ UInt64(byte)) &* 0x100000001b3
            b = (b &* 0x100000001b3) ^ UInt64(byte)
        }
        let high = a.bigEndian, low = b.bigEndian
        var bytes = withUnsafeBytes(of:high) { Array($0) } + withUnsafeBytes(of:low) { Array($0) }
        bytes[6] = (bytes[6] & 0x0f) | 0x80
        bytes[8] = (bytes[8] & 0x3f) | 0x80
        return bytes.withUnsafeBytes { UUID(uuid:$0.loadUnaligned(as:uuid_t.self)) }
    }

    private static func idMap<S: Sequence>(_ ids: S, old: [UUID: UUID], owner: UUID, kind: String) -> [UUID: UUID] where S.Element == UUID {
        var result = [UUID: UUID]()
        for id in ids { result[id] = old[id] ?? scoped(id, in:owner, domain:kind) }
        return result
    }

    /// A selected root can exclude whole independent referenced subtrees.
    /// If instead it needs one of their bones, keep that dependency as well;
    /// this never adds unrelated visible artwork to the copied selection.
    private static func manifest(_ source: Project, selected: Set<UUID>, boneIDs: Set<UUID>) throws -> [LinkedScene.Dependency] {
        var result: [LinkedScene.Dependency] = []
        // Same-document rigs are already materialized in the saved source;
        // they never create a nested external document read.
        for child in source.fileLinkedSceneList {
            guard selected.contains(child.groupID) || !selected.isDisjoint(with:child.layers.values) ||
                  !boneIDs.isDisjoint(with:child.bones.values) else { continue }
            try validateOwnership(child, in:source)
            guard result.count + child.dependencyList.count + 1 <= 128 else { throw Problem.limits }
            result.append(.init(path:[child.id], sourceID:child.sourceID, sourceName:child.sourceName,
                                scopeID:child.sourceLayerID, scopeName:child.sourceLayerName, modified:child.sourceModified))
            for var entry in child.dependencyList {
                entry.path.insert(child.id, at:0)
                result.append(entry)
            }
        }
        return result
    }

    static func dependencies(of source: Project, root: UUID?) throws -> [LinkedScene.Dependency] {
        let scope = try sourceScope(source, root:root)
        return try manifest(source, selected:scope.layerIDs, boneIDs:scope.boneIDs)
    }

    /// A reviewed, offline edit. Only the host-owned wrapper is animated;
    /// no linked child, source file, auto-refresh grant or link identity changes.
    static func place(_ id: UUID, at time: Double, x: Double, y: Double, scale: Double,
                      rotation: Double, opacity: Double, in host: inout Project) throws {
        guard let link = host.linkedSceneList.first(where: { $0.id == id }),
              let index = host.layerIndex(link.groupID) else { throw Problem.changed }
        try validateOwnership(link, in:host)
        guard time >= 0, time < 1_000_000, time <= host.duration, abs(x) <= 16_384, abs(y) <= 16_384,
              (0.01...10).contains(scale), abs(rotation) <= 3600, (0...1).contains(opacity) else { throw Problem.placement }
        var draft = host
        let props: [(LayerProperty,Double)] = [(.x,x),(.y,y),(.scaleX,scale),(.scaleY,scale),(.rotation,rotation),(.opacity,opacity)]
        for (property,value) in props {
            var t = draft.layers[index].anim[property]
            guard t.modifier == nil, !t.isMuted else { throw Problem.placement }
            if let key = t.key(at:time,tolerance:1e-8) { t.update(id:key.id, value:value) }
            else {
                let position = t.keys.firstIndex { $0.time > time } ?? t.keys.count
                t.keys.insert(Keyframe(time:time,value:value,easing:.linear),at:position)
            }
            draft.layers[index].anim[property] = t
        }
        try ProjectFile.validate(draft)
        let current = draft.evaluatingActions(at:time).layers[index].anim
        guard props.allSatisfy({ abs(current[$0.0].value(at:time) - $0.1) < 1e-6 }) else { throw Problem.placement }
        host = draft
    }

    /// Refresh is a three-way merge. Keep local overrides per individual channel,
    /// not per item: editing X must not stop an upstream update to Y or artwork.
    private struct Merge {
        var old: [String: UInt64]
        var baseline = [String: UInt64]()
        var kept = 0
        let reset: Bool
        private let encoder: JSONEncoder = {
            let e = JSONEncoder(); e.outputFormatting = [.sortedKeys]; return e
        }()

        private func fingerprint<T: Encodable>(_ value: T) throws -> UInt64 {
            // A stable change detector, not a security hash. Only ordered,
            // dictionary-free channel values enter it; UUID-keyed maps do not.
            let bytes = try encoder.encode(value)
            var hash: UInt64 = 14695981039346656037
            for byte in bytes { hash = (hash ^ UInt64(byte)) &* 1099511628211 }
            return hash
        }

        mutating func channel<T: Encodable>(_ name: String, source: T, local: T) throws -> T {
            baseline[name] = try fingerprint(source)
            if !reset, let previous = old[name], try fingerprint(local) != previous {
                kept += 1
                return local
            }
            return source
        }

        mutating func merge(_ layer: inout Layer, local: Layer) throws {
            let key = "L/" + layer.id.uuidString + "/"
            for p in LayerProperty.allCases {
                layer.anim[p] = try channel(key + p.rawValue, source: layer.anim[p], local: local.anim[p])
            }
            let keptBefore = kept
            layer.anim.switchIndex = try channel(key + "switch", source: layer.anim.switchIndex, local: local.anim.switchIndex)
            if kept > keptBefore && layer.childIDs != local.childIDs { throw Problem.overrides }
            layer.name = try channel(key + "name", source: layer.name, local: local.name)
            layer.visible = try channel(key + "visible", source: layer.visible, local: local.visible)
            layer.planeDistance = try channel(key + "distance", source: layer.planeDistance, local: local.planeDistance)
            if layer.pathFollow != nil || local.pathFollow != nil || old[key + "path"] != nil {
                layer.pathFollow = try channel(key + "path", source: layer.pathFollow, local: local.pathFollow)
            }
            layer.pointAnimation = try channel(key + "points", source: layer.pointAnimation, local: local.pointAnimation)
            if let motion = layer.pointAnimation, layer.art?.pointTopology != motion.topology { throw Problem.overrides }
            layer.effects = try channel(key + "effects", source: layer.effects, local: local.effects)
            layer.blendMode = try channel(key + "blend", source: layer.blendMode, local: local.blendMode)
        }

        mutating func merge(_ bone: inout Bone, local: Bone) throws {
            let key = "B/" + bone.id.uuidString + "/"
            for p in BoneProperty.allCases {
                bone.anim[p] = try channel(key + p.rawValue, source: bone.anim[p], local: local.anim[p])
            }
            bone.name = try channel(key + "name", source: bone.name, local: local.name)
            bone.constraints = try channel(key + "limits", source: bone.constraints, local: local.constraints)
            bone.dynamics = try channel(key + "dynamics", source: bone.dynamics, local: local.dynamics)
        }
    }

    private static func install(_ input: LinkedScene, prior: LinkedScene?, source: Project, hostID: String,
                                host: inout Project, modified: Date?, reset: Bool,
                                validatedScope: Scope? = nil) throws {
        guard input.sourceID != hostID else { throw Problem.selfLink }
        guard ProjectFile.isFileName(input.sourceID), ProjectFile.isFileName(hostID) else { throw Problem.noSource }
        let scope = try validatedScope ?? sourceScope(source, root: input.sourceLayerID)
        if validatedScope == nil { try ProjectFile.validate(host) }
        guard host.layers.count - input.layers.count + scope.layerIDs.count <= 16_384,
              host.bones.count - input.bones.count + scope.boneIDs.count <= 8_192,
              host.maxOrder < Int.max - 1_000 else { throw Problem.limits }
        var link = input
        let dependencies = try input.isLiveRig ? [] : manifest(source, selected:scope.layerIDs,boneIDs:scope.boneIDs)
        link.dependencies = dependencies.isEmpty ? nil : dependencies
        do { try link.validateDependencies(excluding:hostID) }
        catch { throw Problem.nested }
        link.sourceName = source.name
        link.sourceLayerName = source.layer(link.sourceLayerID)?.name
        link.sourceModified = modified
        link.layers = idMap(scope.layerIDs, old: input.layers, owner: input.id, kind: "layers")
        link.assets = idMap(scope.assetIDs, old: input.assets, owner: input.id, kind: "assets")
        link.bones = idMap(scope.boneIDs, old: input.bones, owner: input.id, kind: "bones")
        link.smartBones = idMap(scope.drivers.map(\.id), old: input.smartBones, owner: input.id, kind: "smartBones")
        link.rigs = idMap(scope.rigs.map(\.id), old: input.rigs, owner: input.id, kind: "rigs")
        link.cuts = idMap(scope.rigs.flatMap { $0.switches.map(\.id) }, old: input.cuts, owner: input.id, kind: "cuts")
        let localChannels = Dictionary(grouping:input.rigBoneChannelList,by:\.source)
        let privateLayers = Dictionary(grouping:input.rigLayerChannelList,by:\.source)
        let privateVisibility = Dictionary(uniqueKeysWithValues:input.rigVisibilityChannelList.map { ($0.source,$0.keys) })
        let privateDrawings = Dictionary(uniqueKeysWithValues:input.rigDrawingChannelList.map { ($0.source,$0.keys) })
        let privatePoints = Dictionary(grouping:input.rigPointOverrideList,by:\.source)
        guard localChannels.keys.allSatisfy({ link.bones[$0] != nil }),
              privateLayers.keys.allSatisfy({ link.layers[$0] != nil }),
              privateVisibility.keys.allSatisfy({ link.layers[$0] != nil }),
              privateDrawings.keys.allSatisfy({ link.layers[$0] != nil }),
              privatePoints.keys.allSatisfy({ link.layers[$0] != nil }) else { throw RigFailure.channelRemoved }
        link.actionPlayback = LinkedActionPlayback.snapshot(of: source, mappedBy: link)
        if input.isLiveRig, let animation = link.actionPlayback {
            guard animation.clips.count <= 64, Set(animation.clips.map(\.id)).count == animation.clips.count
            else { throw RigFailure.limit }
        }
        var merged = Merge(old: input.baseline, reset: reset)
        var draft = host
        let existingLayers = Dictionary(uniqueKeysWithValues: host.layers.map { ($0.id, $0) })
        let existingBones = Dictionary(uniqueKeysWithValues: host.bones.map { ($0.id, $0) })
        if let old = prior {
            try removeOld(old, next: link, from: &draft, reset: reset)
        }
        // A saved performance deliberately skips the storage/placement wrapper.
        // Its single selected child sits under the new independent wrapper.
        let roots = source.layers.filter { $0.parentID == nil || (input.isLiveRig && $0.id == input.sourceLayerID) }
            .compactMap { link.layers[$0.id] }
        if let i = draft.layerIndex(link.groupID) {
            draft.layers[i].childIDs = roots
        } else {
            // The group belongs to the host: global position, scale, visibility,
            // opacity, masks and animation always survive refresh and relink.
            let center = Vec2(source.canvasWidth / 2, source.canvasHeight / 2)
            let dest = Vec2(host.canvasWidth / 2, host.canvasHeight / 2)
            let scale = min(1, min(host.canvasWidth / source.canvasWidth, host.canvasHeight / source.canvasHeight))
            let title = input.isLiveRig ? "实时角色 · " + String((link.sourceLayerName ?? link.sourceName).prefix(48)) :
                "引用 · " + (link.sourceLayerName ?? link.sourceName)
            var group = Layer(id: link.groupID, name:title,
                              kind: .group, order: host.maxOrder + 10, childIDs: roots,
                              pivot: center, bounds: Rect(center: center, size: center * 2),
                              tags: [LinkedScene.stackTag, link.ownerTag])
            if input.isLiveRig, let parent = source.layer(input.sourceLayerID)?.parentID,
               let shelf = source.layer(parent) {
                // Seed its placement once (including size compensation between
                // different canvas sizes), never its eye, masks or permissions.
                group.pivot = shelf.pivot
                group.bounds = shelf.bounds
                group.anim = shelf.anim
            } else if dest != center {
                group.anim.x.setKey(time: 0, value: dest.x - center.x)
                group.anim.y.setKey(time: 0, value: dest.y - center.y)
            }
            if scale < 1 {
                group.anim.scaleX.setKey(time: 0, value: scale)
                group.anim.scaleY.setKey(time: 0, value: scale)
            }
            draft.layers.append(group)
        }
        for var item in source.assets {
            guard let mapped = link.assets[item.id] else { continue }
            item.id = mapped
            draft.assets.append(item)
        }
        for var b in source.bones {
            let originalID = b.id
            guard let mapped = link.bones[originalID] else { continue }
            b.id = mapped
            b.parentID = b.parentID.flatMap { link.bones[$0] }
            b.ikTargetID = b.ikTargetID.flatMap { link.bones[$0] }
            b.fkFollow = b.fkFollow?.remap { link.bones[$0] }
            b.smartChannels = SmartChannelTrack.remap(b.smartChannels) { link.bones[$0] }
            b.ikChain?.remap(link.bones, renewKeys: false)
            b.remapParents(link.bones)
            b.tags.removeAll { $0.hasPrefix("animuse:linked:") }
            b.tags.append(link.ownerTag)
            if input.isLiveRig {
                for item in localChannels[originalID] ?? [] { b.anim[item.channel] = item.track }
            } else {
                let local = existingBones[mapped] ?? b
                try merged.merge(&b, local: local)
            }
            draft.bones.append(b)
        }
        for var l in source.layers {
            let originalID = l.id
            guard let mapped = link.layers[originalID] else { continue }
            let originalChildren = l.childIDs
            l.id = mapped
            // Linked snapshots carry already-resolved values, not permission
            // to publish edits into the source or the host's palette.
            if var art = l.art, art.shapes.contains(where:{ $0.styleLinks != nil }) {
                for j in art.shapes.indices { art.shapes[j].styleLinks = nil }
                l.art = art
            }
            l.parentID = l.parentID.flatMap { link.layers[$0] } ?? link.groupID
            l.childIDs = l.childIDs.compactMap { link.layers[$0] }
            if let guide = l.pathFollow?.guide {
                guard let id = link.layers[guide] else { throw Problem.sourceLayer }
                l.pathFollow?.guide = id
            }
            l.remapStencils { link.layers[$0] }
            l.boundBoneIDs = l.boundBoneIDs.compactMap { link.bones[$0] }
            if l.boundBoneIDs.isEmpty { l.rigidBindOffset = nil }
            l.mapCurverBones(sharing:[:]) { link.bones[$0] }
            l.remapStageLane(link.bones)
            if var patch = l.jointPatch,
               let source = link.layers[patch.source], let bone = link.bones[patch.bone] {
                patch.source = source
                patch.bone = bone
                l.jointPatch = patch
            }

            l.assetID = l.assetID.flatMap { link.assets[$0] }
            if let weights = l.weightOverrides {
                l.weightOverrides = weights.mapValues { influences in
                    var mapped: [UUID: Double] = [:]
                    for (id, value) in influences { if let bone = link.bones[id] { mapped[bone] = value } }
                    return mapped
                }
            }
            l.tags.removeAll { $0.hasPrefix("animuse:linked:") }
            l.tags.append(link.ownerTag)
            if input.isLiveRig {
                // Pixel/rig identity follows the source; file reimport and
                // PSD merge authority remain with the source object only.
                l.psdBinding = nil; l.externalMedia = nil; l.portableLeaf = nil
                for item in privateLayers[originalID] ?? [] { l.anim[item.channel] = item.track }
                if let points = privatePoints[originalID] { try applyRigPointControls(points, to:&l) }
                if let keys = privateVisibility[originalID], let first = keys.first {
                    // This is the native visibility gate; opacity and the
                    // separate editorial start remain independently inherited.
                    l.visible = true
                    var block = l.timelineBlock ?? TimelineBlock()
                    block.gates = keys.map { .init(time:$0.time,shown:$0.value) }
                    if first.time > 0 { block.gates.insert(.init(time:0,shown:first.value),at:0) }
                    l.timelineBlock = block
                }
                if let keys = privateDrawings[originalID], let first = keys.first {
                    guard VectorSwitchInterpolation.ordinary(l), l.childIDs.count == originalChildren.count
                    else { throw RigFailure.channelRemoved }
                    let ordinal = Dictionary(uniqueKeysWithValues:originalChildren.enumerated().map { ($1,$0) })
                    guard let zero = ordinal[first.value] else { throw RigFailure.channelRemoved }
                    // Keep the authored source-child UUIDs in metadata while
                    // the normal renderer receives native current ordinals.
                    let cuts = try keys.map { key -> Keyframe in
                        guard let index = ordinal[key.value] else { throw RigFailure.channelRemoved }
                        return Keyframe(id:key.id,time:key.time,value:Double(index),easing:.linear)
                    }
                    l.anim.switchIndex = Track(defaultValue:Double(zero),isDiscrete:true,keys:cuts)
                    l.switchChildInterpolation = nil
                    if let channels = l.smartChannels {
                        let otherChannels = channels.filter { $0.property != .layerSwitch }
                        l.smartChannels = otherChannels.isEmpty ? nil : otherChannels
                    }
                }
            } else {
                let local = existingLayers[mapped] ?? l
                try merged.merge(&l, local: local)
            }
            draft.layers.append(l)
        }
        for var sb in scope.drivers {
            guard let mapped = link.smartBones[sb.id], let driver = link.bones[sb.boneID] else { throw Problem.invalid }
            sb.id = mapped; sb.boneID = driver
            // Do not let an inherited dial change the locally owned step.
            // Unrelated destinations on the same Smart Bone keep working.
            sb.targets.removeAll { $0.kind == .layerSwitch && privateDrawings[$0.targetID] != nil }
            for i in sb.targets.indices {
                let t = sb.targets[i]
                guard let new = t.kind == .boneRotation ? link.bones[t.targetID] : link.layers[t.targetID] else { throw Problem.invalid }
                sb.targets[i].targetID = new
            }
            draft.smartBones = draft.smartBoneList + [sb]
        }
        for var rig in scope.rigs {
            guard let mapped = link.rigs[rig.id], let initial = link.bones[rig.initialRootID] else { throw Problem.invalid }
            rig.id = mapped; rig.initialRootID = initial
            rig.rootIDs = rig.rootIDs.compactMap { link.bones[$0] }
            for i in rig.switches.indices {
                guard let root = link.bones[rig.switches[i].rootID],
                      let cut = link.cuts[rig.switches[i].id] else { throw Problem.invalid }
                rig.switches[i].rootID = root; rig.switches[i].id = cut
            }
            draft.rigSets = draft.rigSetList + [rig]
        }
        if prior != nil {
            // Rebuilding is a value replacement, not an implicit reorder. Keep
            // insertion order for unresolved name#N selectors and host edits.
            func stable<T: Identifiable>(_ current: [T], prior: [T]) throws -> [T] where T.ID == UUID {
                var remaining = [UUID: T]()
                for item in current {
                    guard remaining.updateValue(item, forKey: item.id) == nil else { throw Problem.changed }
                }
                var result = prior.compactMap { remaining.removeValue(forKey: $0.id) }
                result.append(contentsOf: current.filter { remaining[$0.id] != nil })
                return result
            }
            draft.layers = try stable(draft.layers, prior: host.layers)
            draft.bones = try stable(draft.bones, prior: host.bones)
            draft.assets = try stable(draft.assets, prior: host.assets)
            if let drivers = draft.smartBones { draft.smartBones = try stable(drivers, prior: host.smartBoneList) }
            if let sets = draft.rigSets { draft.rigSets = try stable(sets, prior: host.rigSetList) }
        }
        link.baseline = merged.baseline
        if let idx = draft.linkedSceneList.firstIndex(where: { $0.id == link.id }) {
            draft.linkedScenes?[idx] = link
        } else { draft.linkedScenes = draft.linkedSceneList + [link] }
        try validateOwnership(link, in: draft)
        // Include every destination in this very same atomic reference update.
        // Source reset applies only to referenced children, never to host plates.
        if let old = prior, !old.plateList.isEmpty {
            try Continuity.refresh(old: old, new: link, host: host, draft: &draft)
        }
        if validatedScope == nil { try ProjectFile.validate(draft) }
        host = draft
    }

    /// Never delete a target still used by a separate host object. Losing its
    /// mask, a parent, or a binding on source deletion is not a valid refresh.
    private static func removeOld(_ old: LinkedScene, next: LinkedScene, from p: inout Project, reset: Bool) throws {
        let layers = Set(old.layers.values), bones = Set(old.bones.values)
        let assets = Set(old.assets.values), smart = Set(old.smartBones.values), rigs = Set(old.rigs.values)
        let goneL = layers.subtracting(next.layers.values), goneB = bones.subtracting(next.bones.values)
        if !reset {
            var compare = Merge(old: old.baseline, reset: false)
            for var l in p.layers where goneL.contains(l.id) { let previous = l; try compare.merge(&l, local: previous) }
            for var b in p.bones where goneB.contains(b.id) { let previous = b; try compare.merge(&b, local: previous) }
            if compare.kept != 0 { throw Problem.overrides }
        }
        for l in p.layers where !layers.contains(l.id) {
            if let id = l.assetID, assets.contains(id) { throw Problem.targeted }
            if let id = l.parentID, goneL.contains(id) { throw Problem.targeted }
            if let id = l.pathFollow?.guide, goneL.contains(id) { throw Problem.targeted }
            if let patch = l.jointPatch, goneL.contains(patch.source) || goneB.contains(patch.bone) { throw Problem.targeted }
            if l.maskStencils.contains(where: { goneL.contains($0.source) }) { throw Problem.targeted }
            guard goneB.isDisjoint(with: l.rigDriverIDs),
                  l.id == old.groupID || goneL.isDisjoint(with: l.childIDs) else { throw Problem.targeted }
            if let weights = l.weightOverrides {
                for influence in weights.values where !goneB.isDisjoint(with: influence.keys) { throw Problem.targeted }
            }
        }
        for b in p.bones where !bones.contains(b.id) {
            if let id = b.parentID, goneB.contains(id) { throw Problem.targeted }
            if let f = b.fkFollow, !goneB.isDisjoint(with:f.sources) { throw Problem.targeted }
            if b.smartChannels?.contains(where: { goneB.contains($0.driver) }) == true { throw Problem.targeted }
            if !goneB.isDisjoint(with: b.ikHandles) || !goneB.isDisjoint(with: b.switchedParentIDs) { throw Problem.targeted }
        }
        if p.camera.smartChannels?.contains(where: { goneB.contains($0.driver) }) == true { throw Problem.targeted }
        for sb in p.smartBoneList where !smart.contains(sb.id) {
            guard !goneB.contains(sb.boneID), !sb.targets.contains(where: {
                $0.kind == .boneRotation ? goneB.contains($0.targetID) : goneL.contains($0.targetID)
            }) else { throw Problem.targeted }
        }
        for rig in p.rigSetList where !rigs.contains(rig.id) && !goneB.isDisjoint(with: rig.rootIDs) { throw Problem.targeted }
        for clip in p.actionList where !goneL.isDisjoint(with: clip.layers.keys) || !goneB.isDisjoint(with: clip.bones.keys) {
            throw Problem.targeted
        }
        p.layers.removeAll { layers.contains($0.id) }
        p.bones.removeAll { bones.contains($0.id) }
        p.assets.removeAll { assets.contains($0.id) }
        p.smartBones?.removeAll { smart.contains($0.id) }
        p.rigSets?.removeAll { rigs.contains($0.id) }
    }
}

extension LinkedScenes {
    private static let localHost = "animuse-current-document"

    static func isRigCandidate(_ layer:Layer, in p:Project) -> Bool {
        guard layer.kind == .group, layer.parentID == nil, !layer.childIDs.isEmpty else { return false }
        if layer.tags.contains(where:{ $0.hasPrefix("animuse:linked:") }) {
            return p.fileLinkedSceneList.contains { $0.groupID == layer.id && $0.savedRigRoot(in:p) != nil }
        }
        return !layer.boundBoneIDs.isEmpty || p.layers.contains { $0.parentID == layer.id &&
            (!$0.rigDriverIDs.isEmpty || !$0.childIDs.isEmpty) }
    }

    private static func liveScope(_ root:UUID, in p:Project) throws -> Scope {
        guard let layer = p.layer(root) else { throw RigFailure.source }
        var shelf:LinkedScene?
        if let parent = layer.parentID {
            guard let link = p.fileLinkedSceneList.first(where:{ $0.groupID == parent }),
                  link.savedRigRoot(in:p) == root else { throw RigFailure.source }
            try validateOwnership(link,in:p)
            shelf = link
        } else {
            guard isRigCandidate(layer,in:p), !p.linkedSceneList.contains(where:{ $0.groupID == root })
            else { throw RigFailure.source }
        }
        let scope = try sourceScope(p,root:root,validated:true,shelfParent:shelf?.groupID)
        guard !scope.boneIDs.isEmpty else { throw RigFailure.source }
        guard scope.layerIDs.count <= 128, scope.boneIDs.count <= 128 else { throw RigFailure.limit }
        if let shelf {
            guard scope.layerIDs == Set(shelf.layers.values), scope.boneIDs == Set(shelf.bones.values),
                  scope.assetIDs == Set(shelf.assets.values),
                  Set(scope.drivers.map(\.id)) == Set(shelf.smartBones.values),
                  Set(scope.rigs.map(\.id)) == Set(shelf.rigs.values) else { throw RigFailure.conflict }
        }
        for link in p.linkedSceneList where link.id != shelf?.id {
            guard !scope.layerIDs.contains(link.groupID),
                  scope.layerIDs.isDisjoint(with:link.layers.values),
                  scope.boneIDs.isDisjoint(with:link.bones.values) else { throw RigFailure.conflict }
        }
        guard p.layers.filter({ scope.layerIDs.contains($0.id) }).allSatisfy({
            [.group,.switchLayer,.vector,.image,.text].contains($0.kind) && $0.stageLane == nil &&
                $0.meshStage == nil && $0.mediaSamples == nil && $0.sourceSample == nil &&
                $0.psdArchive == nil && (!$0.hasCurvers || supportsLiveVectorCurvers($0))
        }), p.layerCompRestore == nil else { throw RigFailure.conflict }
        return scope
    }

    /// Keep bitmap deformation, Warp Cage and path bending on their
    /// existing paths until their reference ownership can be proved. Shared
    /// Curver groups cannot be imported as editable managed layers.
    private static func supportsLiveVectorCurvers(_ layer:Layer) -> Bool {
        guard layer.kind == .vector, layer.warpCage == nil, layer.pathFollow?.bend != true,
              layer.jointPatch == nil, let curves = layer.curvers, !curves.isEmpty else { return false }
        return curves.allSatisfy { $0.sharedID == nil }
    }

    struct LiveCurverWitness {
        var layers = 0
        var curves = 0
        var motionKeys = 0
        var axisKeys = 0
        var bones = 0
        var dials = 0
    }

    /// Read actual authored clocks and bindings on the staged instance.
    /// The alias and count alone cannot prove Curver ownership.
    static func liveCurverWitness(_ link:LinkedScene, in p:Project) -> LiveCurverWitness? {
        guard link.isLiveRig, let root = link.sourceLayerID, p.layer(root) != nil else { return nil }
        var result = LiveCurverWitness()
        for (originalID,copyID) in link.layers {
            guard var original = p.layer(originalID), let copy = p.layer(copyID) else { return nil }
            guard let curves = original.curvers, !curves.isEmpty else { continue }
            guard supportsLiveVectorCurvers(original), original.curverBoneIDs.allSatisfy({
                guard let mapped = link.bones[$0], mapped != $0 else { return false }
                return p.bone(mapped)?.tags.contains(link.ownerTag) == true
            }) else { return nil }
            original.mapCurverBones(sharing:[:]) { link.bones[$0] }
            guard original.curvers == copy.curvers, copy.tags.contains(link.ownerTag) else { return nil }
            result.layers += 1; result.curves += curves.count
            result.motionKeys += curves.reduce(0) { $0+$1.keys.count }
            result.axisKeys += curves.reduce(0) { $0+($1.axisKeys?.count ?? 0) }
            result.bones += curves.reduce(0) { $0+$1.bones.compactMap({ $0 }).count }
            result.dials += curves.reduce(0) { $0+($1.dials?.count ?? 0) }
        }
        return result.curves > 0 ? result : nil
    }

    @discardableResult static func createLiveRig(_ selected:UUID, in p:inout Project) throws -> UUID {
        guard p.linkedSceneList.count < LinkedScene.linkedSceneLimit,
              p.liveRigReferences.count < LinkedScene.liveRigLimit else {
            throw RigFailure.limit
        }
        try ProjectFile.validate(p)
        guard let row = p.layer(selected), isRigCandidate(row,in:p) else { throw RigFailure.source }
        let root = p.fileLinkedSceneList.first(where:{ $0.groupID == selected })?.savedRigRoot(in:p) ?? selected
        let scope = try liveScope(root,in:p)
        var link = LinkedScene(sourceID:LinkedScene.liveRigPrefix + root.uuidString,
                               sourceName:p.name,sourceLayerID:root)
        link.sameDocumentRig = true
        let original = p
        var draft = p
        try install(link,prior:nil,source:original,hostID:localHost,host:&draft,
                    modified:nil,reset:true,validatedScope:scope)
        try ProjectFile.validate(draft)
        if scope.layerIDs.contains(where:{ p.layer($0)?.curvers?.isEmpty == false }) {
            guard let installed = draft.liveRigReferences.first(where:{ $0.id == link.id }),
                  liveCurverWitness(installed,in:draft) != nil else { throw RigFailure.conflict }
        }
        p = draft
        return link.groupID
    }

    enum LiveRigChannelEdit {
        case key(frame:Int, value:Double, outgoing:Easing? = nil)
        case deleteKey(UUID)
        case followSource
    }

    private static func editingRigOverride(_ previous:Track?, range:ClosedRange<Double>,
                                           defaultValue:Double, edit:LiveRigChannelEdit,
                                           in p:Project, seed:()->Double) throws -> Track? {
        switch edit {
        case .key(let frame,let value,let outgoing):
            guard let count = p.frameClock.count(seconds:p.duration), (0..<count).contains(frame),
                  range.contains(value) else { throw RigFailure.channelValue }
            var curve = previous ?? Track(defaultValue:defaultValue)
            if curve.isEmpty && frame > 0 {
                // Begin with the currently inherited frame-zero value, not a
                // baked copy of the whole inherited action.
                let anchor = seed()
                guard range.contains(anchor) else { throw RigFailure.channelValue }
                curve.setKey(time:0,value:anchor,easing:.linear)
            }
            let time = p.frameClock.seconds(frame)
            if let outgoing, !LinkedScene.rigInterpolations.contains(outgoing) { throw RigFailure.channelValue }
            if let key = curve.key(at:time), outgoing == nil {
                // Updating just the value must not replace a private curve or
                // restart its timing after a non-linear ripple splice.
                curve.update(id:key.id,value:value)
            } else {
                curve.setKey(time:time,value:value,easing:outgoing ?? .linear)
            }
            return curve
        case .deleteKey(let id):
            guard var previous, previous.keys.contains(where:{ $0.id == id }) else { throw RigFailure.changed }
            previous.keys.removeAll(where:{ $0.id == id })
            return previous.isEmpty ? nil : previous
        case .followSource: return nil
        }
    }

    /// A private track replaces only this one inherited axis. Edit metadata
    /// rather than writing a child bone: all edit paths continue to treat
    /// materialized geometry as read-only until the entire rig is detached.
    static func editLiveRigChannel(_ wrapper:UUID, sourceBone:UUID, channel:BoneProperty,
                                   edit:LiveRigChannelEdit, in p:inout Project) throws {
        guard let index = p.linkedSceneList.firstIndex(where:{ $0.groupID == wrapper && $0.isLiveRig }),
              let copy = p.linkedSceneList[index].bones[sourceBone],
              p.bone(sourceBone) != nil, p.bone(copy) != nil, p.layerCompRestore == nil
        else { throw RigFailure.changed }
        var link = p.linkedSceneList[index]
        var items = link.rigBoneChannelList
        let slot = items.firstIndex(where:{ $0.source == sourceBone && $0.channel == channel })
        let defaultValue = channel == .scaleX || channel == .scaleY ? 1.0 : 0.0
        let curve = try editingRigOverride(slot.map { items[$0].track },range:channel.range,
                                           defaultValue:defaultValue,edit:edit,in:p) {
            p.evaluatingActions(at:0).bone(copy)!.anim[channel].value(at:0)
        }
        if let slot {
            if let curve { items[slot].track = curve }
            else { items.remove(at:slot) }
        } else if let curve { items.append(.init(source:sourceBone,channel:channel,track:curve)) }
        else { return }
        link.rigBoneChannels = items.isEmpty ? nil : items
        try installRigOverride(link, at:index,in:&p)
    }

    static func editLiveRigLayerChannel(_ wrapper:UUID, sourceLayer:UUID, channel:LayerProperty,
                                        edit:LiveRigChannelEdit, in p:inout Project) throws {
        guard let index = p.linkedSceneList.firstIndex(where:{ $0.groupID == wrapper && $0.isLiveRig }),
              let copy = p.linkedSceneList[index].layers[sourceLayer],
              p.layer(sourceLayer) != nil, p.layer(copy) != nil, p.layerCompRestore == nil
        else { throw RigFailure.changed }
        var link = p.linkedSceneList[index]
        var items = link.rigLayerChannelList
        let slot = items.firstIndex(where:{ $0.source == sourceLayer && $0.channel == channel })
        let defaultValue = channel == .scaleX || channel == .scaleY || channel == .opacity ? 1.0 : 0.0
        let curve = try editingRigOverride(slot.map { items[$0].track },range:channel.rigOverrideRange,
                                           defaultValue:defaultValue,edit:edit,in:p) {
            p.evaluatingActions(at:0).layer(copy)!.anim[channel].value(at:0)
        }
        if let slot {
            if let curve { items[slot].track = curve }
            else { items.remove(at:slot) }
        } else if let curve { items.append(.init(source:sourceLayer,channel:channel,track:curve)) }
        else { return }
        link.rigLayerChannels = items.isEmpty ? nil : items
        try installRigOverride(link, at:index,in:&p)
    }

    enum LiveRigVisibilityEdit {
        case key(frame:Int,visible:Bool)
        case deleteKey(UUID)
        case followSource
    }

    enum LiveRigDrawingEdit {
        case key(frame:Int,sourceChild:UUID)
        case deleteKey(UUID)
        case followSource
    }

    enum LiveRigPointEdit {
        case offset(point: PointRef, delta: Vec2)
        case key(point: PointRef, frame: Int, delta: Vec2)
        case deleteKey(point: PointRef, id: UUID)
        case followSource(point: PointRef)
        case remove(UUID)
    }

    /// A normal point pose shares one clock across the entire drawing.
    /// Restrict that clock at each private key rather than restarting easing
    /// on every segment or silently baking the other anchors to frame samples.
    struct RigPointClock {
        let source: VectorPointAnimation?
        init(_ source: VectorPointAnimation?) { self.source = source }

        private func leftIndex(at time:Double) -> Int? {
            guard let keys = source?.keys, let first = keys.first, let last = keys.last,
                  first.time <= time && time < last.time else { return nil }
            var a = 0, b = keys.count-1
            while a+1 < b {
                let m = a+(b-a)/2
                if keys[m].time <= time { a = m } else { b = m }
            }
            return a
        }

        /// The original key's window might already be an editorial slice.
        private func restricted(_ segment: VectorPointKey, end: Double, from t0: Double, to t1: Double) throws -> Vec2? {
            guard !segment.hold, segment.easing != .linear, segment.easing != .segmentStep else { return nil }
            if t0 == segment.time && t1 == end { return segment.curveWindow }
            let original = segment.curveWindow ?? Vec2(0,1)
            func bound(_ t: Double) -> Double {
                if t == segment.time { return original.x }
                if t == end { return original.y }
                return original.x + (original.y-original.x)*((t-segment.time)/(end-segment.time))
            }
            let window = Vec2(bound(t0),bound(t1))
            guard segment.easing.valid(window:window) else { throw RigFailure.pointTiming }
            return window
        }

        /// Interpolate a private row on *its own* interval, split only by
        /// source poses. Inserting a key on another node must not affect it.
        func value(_ row: LinkedScene.RigPointOverride, at time:Double) throws -> Vec2 {
            guard let keys = row.keys, let first = keys.first, let last = keys.last else { return row.delta }
            // The renderer treats an exposure one ULP before a pose as
            // that exact pose. A held source can otherwise produce a stale
            // readback when only the source has a key at this boundary.
            var t = time
            if let source, let i = leftIndex(at:t), source.keys[i+1].time == t.nextUp { t = t.nextUp }
            if t <= first.time { return first.value }
            if t.nextUp >= last.time { return last.value }
            var a = 0, b = keys.count-1
            while a+1 < b {
                let m = a+(b-a)/2
                if keys[m].time <= t.nextUp { a = m } else { b = m }
            }
            let left = keys[a], right = keys[b]
            if left.value == right.value || t.nextUp == left.time || t == left.time { return left.value }
            func linear(_ time:Double) -> Vec2 {
                left.value.lerp(right.value,(time-left.time)/(right.time-left.time))
            }
            guard let i = leftIndex(at:t), let source else { return linear(t) }
            let segment = source.keys[i], end = source.keys[i+1].time
            let t0 = max(left.time,segment.time), t1 = min(right.time,end)
            if segment.hold || segment.easing == .segmentStep { return linear(t0) }
            if segment.easing == .linear { return linear(t) }
            let arc = try restricted(segment,end:end,from:t0,to:t1)
            return linear(t0).lerp(linear(t1),segment.easing.phase((t-t0)/(t1-t0),within:arc))
        }

        func setTiming(of key:inout VectorPointKey, until end:Double) throws {
            guard let i = leftIndex(at:key.time), let source else {
                key.easing = .linear; key.hold = false; key.curveWindow = nil
                return
            }
            let original = source.keys[i], finish = source.keys[i+1].time
            guard key.time >= original.time && end <= finish else { throw RigFailure.pointTiming }
            key.easing = original.easing
            key.hold = original.hold || original.easing == .segmentStep
            key.curveWindow = try restricted(original,end:finish,from:key.time,to:end)
        }
    }

    private static func applyRigPointControls(_ controls:[LinkedScene.RigPointOverride], to layer:inout Layer) throws {
        let controls = try resolveRigPointControls(controls,layer:layer)
        guard let base = layer.art else { throw RigFailure.pointIdentity }
        let flat = PointEditing.points(in:base)
        let positions = Dictionary(uniqueKeysWithValues:flat.enumerated().map { ($1.ref,$0) })
        let edits = try controls.map { row -> (slot:Int, control:LinkedScene.RigPointOverride) in
            guard let slot = positions[row.point] else { throw RigFailure.pointIdentity }
            return (slot,row.control)
        }
        let clock = RigPointClock(layer.pointAnimation)
        func adjusted(_ coords:[Vec2], at t:Double) throws -> [Vec2] {
            guard coords.count == flat.count else { throw RigFailure.pointIdentity }
            var points = coords
            for edit in edits {
                let new = try points[edit.slot] + clock.value(edit.control,at:t)
                guard VectorPointAnimation.valid(new) else { throw RigFailure.point }
                points[edit.slot] = new
            }
            return points
        }
        let baseline = flat.map(\.position)
        guard let rest = base.replacingPositions(try adjusted(baseline,at:0)) else {
            throw RigFailure.pointIdentity
        }
        var times = Set(edits.flatMap { $0.control.keys?.map(\.time) ?? [] })
        if times.isEmpty {
            if var track = layer.pointAnimation {
                for i in track.keys.indices { track.keys[i].positions = try adjusted(track.keys[i].positions,at:0) }
                try track.validate(for:rest)
                layer.pointAnimation = track
            }
        } else {
            // Merge exact key times, keeping source IDs and stable identifiers
            // for inserted poses. No random IDs on refresh or preview replay.
            let source = layer.pointAnimation
            if let source { times.formUnion(source.keys.map(\.time)) }
            guard (1...4096).contains(flat.count), times.count <= 1_000_000 / flat.count
            else { throw VectorPointError.limit }
            let ordered = times.sorted()
            var track = VectorPointAnimation(art:rest), index = 0
            for (n,t) in ordered.enumerated() {
                if n > 0 && t-ordered[n-1] <= 1e-7 { throw RigFailure.pointTiming }
                var key: VectorPointKey
                if let source, index < source.keys.count, source.keys[index].time == t {
                    key = source.keys[index]; index += 1
                } else {
                    let id = scoped(layer.id,in:layer.id,domain:"rig-point-\(t.bitPattern)")
                    key = VectorPointKey(id:id,time:t,positions:source?.positions(at:t) ?? baseline,easing:.linear)
                }
                key.positions = try adjusted(key.positions,at:t)
                if n+1 < ordered.count { try clock.setTiming(of:&key,until:ordered[n+1]) }
                track.keys.append(key)
            }
            try track.validate(for:rest)
            layer.pointAnimation = track
        }
        layer.art = rest
        layer.bounds = layer.bounds.union(rest.bounds)
    }

    static func liveRigPointOffsets(_ wrapper:UUID, sourceLayer:UUID, in p:Project)
        -> [(control:LinkedScene.RigPointOverride, point:PointRef)] {
        guard let link = p.liveRigReferences.first(where:{ $0.groupID == wrapper }),
              link.layers[sourceLayer] != nil, let source = p.layer(sourceLayer) else { return [] }
        let controls = link.rigPointOverrideList.filter { $0.source == sourceLayer }
        guard !controls.isEmpty else { return [] }
        return (try? resolveRigPointControls(controls,layer:source)) ?? []
    }

    static func liveRigPointOffset(_ wrapper:UUID, sourceLayer:UUID, point:PointRef, in p:Project) -> Vec2? {
        liveRigPointOffsets(wrapper,sourceLayer:sourceLayer,in:p).first { $0.point == point }?.control.delta
    }

    static func liveRigPointOffset(_ wrapper:UUID, sourceLayer:UUID, point:PointRef, at time:Double, in p:Project) -> Vec2? {
        guard time.isFinite, let original = p.layer(sourceLayer),
              let control = liveRigPointOffsets(wrapper,sourceLayer:sourceLayer,in:p).first(where:{ $0.point == point })?.control
        else { return nil }
        return try? RigPointClock(original.pointAnimation).value(control,at:time)
    }

    static func canEditLiveRigPoints(_ original:Layer) -> Bool { pointArt(original) != nil }

    static func editableLiveRigPoints(_ original:Layer) -> [ArtPoint] {
        guard let art = pointArt(original) else { return [] }
        let contours = art.shapes.map(pointContour)
        var eligible = Set<Int>()
        for (shape,path) in contours.enumerated() {
            guard (2...128).contains(path.count), path.first?.kind == .move,
                  path.allSatisfy({ $0.endpoint.map(VectorPointAnimation.valid) != false })
            else { continue }
            guard let anchor = path.first?.endpoint else { continue }
            let address = RigPointAddress(contour:path,target:.anchor(anchor))
            guard !contours.enumerated().contains(where:{ $0.offset != shape && address.preservesContour($0.element) })
            else { continue }
            eligible.insert(shape)
        }
        return PointEditing.points(in:art).filter { point in
            guard eligible.contains(point.ref.shape) else { return false }
            let path = contours[point.ref.shape]
            return rigPointAddress(point.ref,in:path)?.match(path) == point.ref.command
        }
    }

    private static func rigPointAddress(_ point:PointRef, in path:[RigPointAddress.Knot]) -> RigPointAddress? {
        guard path.indices.contains(point.command), let anchor = path[point.command].endpoint else { return nil }
        switch point.role {
        case .anchor: return .init(contour:path,target:.anchor(anchor))
        case .controlIn: return .init(contour:path,target:.controlIn(point.command))
        case .controlOut: return .init(contour:path,target:.controlOut(point.command))
        }
    }

    static func editLiveRigPoint(_ wrapper:UUID, sourceLayer:UUID, edit:LiveRigPointEdit, in p:inout Project) throws {
        let (index,original,_) = try rigStepTarget(wrapper,sourceLayer:sourceLayer,in:p)
        var link = p.linkedSceneList[index], all = link.rigPointOverrideList
        switch edit {
        case .remove(let id):
            guard let slot = all.firstIndex(where:{ $0.id == id && $0.source == sourceLayer }) else { throw RigFailure.changed }
            all.remove(at:slot)
        case .followSource(let point):
            guard let row = liveRigPointOffsets(wrapper,sourceLayer:sourceLayer,in:p).first(where:{ $0.point == point })
            else { return }
            all.removeAll { $0.id == row.control.id }
        case .deleteKey(let point,let id):
            guard let row = liveRigPointOffsets(wrapper,sourceLayer:sourceLayer,in:p).first(where:{ $0.point == point }),
                  let slot = all.firstIndex(where:{ $0.id == row.control.id }),
                  var keys = row.control.keys, let key = keys.firstIndex(where:{ $0.id == id })
            else { throw RigFailure.changed }
            keys.remove(at:key)
            if let first = keys.first { all[slot].keys = keys; all[slot].delta = first.value }
            else { all.remove(at:slot) }
        case .offset(let point,let delta), .key(let point,_,let delta):
            guard let art = pointArt(original), art.shapes.indices.contains(point.shape),
                  liveRigPointRange.contains(delta.x), liveRigPointRange.contains(delta.y) else { throw RigFailure.point }
            let existing = liveRigPointOffsets(wrapper,sourceLayer:sourceLayer,in:p).first(where:{ $0.point == point })
            let contours = art.shapes.map(pointContour)
            guard let address = existing?.control.address ?? rigPointAddress(point,in:contours[point.shape]),
                  resolveRigPoint(address,contours:contours) == point else { throw RigFailure.point }
            let slot = existing.flatMap { item in all.firstIndex { $0.id == item.control.id } }
            if case .key(_,let frame,_) = edit {
                var row = existing?.control ?? .init(source:sourceLayer,address:address,delta:.zero)
                // A non-grid authored key is not an instruction to replace
                // the nearest integer frame. It is deletable by exact ID.
                let tick = p.frameClock.seconds(frame)
                guard row.keys?.contains(where:{ abs($0.time-tick) <= 1e-7 && abs($0.time-tick) > 1e-9 }) != true
                else { throw RigFailure.pointTiming }
                let keys = try setRigStep(row.keys ?? [],edit:.key(frame,delta),in:p) { row.delta }
                guard let first = keys.first else { throw RigFailure.channelValue }
                row.keys = keys; row.delta = first.value
                if let slot { all[slot] = row } else { all.append(row) }
            } else if let slot {
                guard all[slot].keys == nil else { throw RigFailure.pointTiming }
                if delta == .zero { all.remove(at:slot) } else { all[slot].delta = delta }
            } else if delta != .zero {
                all.append(.init(source:sourceLayer,address:address,delta:delta))
            } else { return }
        }
        link.rigPointOverrides = all.isEmpty ? nil : all
        try installRigOverride(link,at:index,in:&p)
    }

    private enum RigStepEdit<Value> {
        case key(Int,Value), deleteKey(UUID), followSource
    }

    private static func setRigStep<Value>(_ input:[LinkedScene.RigStepKey<Value>], edit:RigStepEdit<Value>,
                                          in p:Project, seed:()->Value) throws -> [LinkedScene.RigStepKey<Value>] {
        var keys = input
        switch edit {
        case .key(let frame,let value):
            guard let count = p.frameClock.count(seconds:p.duration), (0..<count).contains(frame)
            else { throw RigFailure.channelValue }
            if keys.isEmpty && frame > 0 { keys.append(.init(time:0,value:seed())) }
            let t = p.frameClock.seconds(frame)
            if let i = keys.firstIndex(where:{ abs($0.time-t) <= 1e-8 }) { keys[i].value = value }
            else {
                let index = keys.firstIndex { $0.time > t } ?? keys.count
                keys.insert(.init(time:t,value:value),at:index)
            }
        case .deleteKey(let id):
            guard keys.contains(where:{ $0.id == id }) else { throw RigFailure.changed }
            keys.removeAll { $0.id == id }
        case .followSource:
            keys.removeAll()
        }
        return keys
    }

    private static func rigStepTarget(_ wrapper:UUID, sourceLayer:UUID, in p:Project) throws -> (Int,Layer,Layer) {
        guard let index = p.linkedSceneList.firstIndex(where:{ $0.groupID == wrapper && $0.isLiveRig }),
              let destination = p.linkedSceneList[index].layers[sourceLayer],
              let original = p.layer(sourceLayer), let copy = p.layer(destination), p.layerCompRestore == nil
        else { throw RigFailure.changed }
        return (index,original,copy)
    }

    static func editLiveRigVisibility(_ wrapper:UUID, sourceLayer:UUID, edit:LiveRigVisibilityEdit,
                                      in p:inout Project) throws {
        let (index,_,copy) = try rigStepTarget(wrapper,sourceLayer:sourceLayer,in:p)
        var link = p.linkedSceneList[index]
        var rows = link.rigVisibilityChannelList
        let slot = rows.firstIndex { $0.source == sourceLayer }
        let update:RigStepEdit<Bool>
        switch edit {
        case .key(let frame,let visible): update = .key(frame,visible)
        case .deleteKey(let id): update = .deleteKey(id)
        case .followSource: update = .followSource
        }
        let keys = try setRigStep(slot.map { rows[$0].keys } ?? [],edit:update,in:p) {
            var gates = copy.timelineBlock ?? TimelineBlock()
            gates.start = 0
            return copy.visible && gates.shown(at:0)
        }
        if let slot {
            if keys.isEmpty { rows.remove(at:slot) } else { rows[slot].keys = keys }
        } else if !keys.isEmpty { rows.append(.init(source:sourceLayer,keys:keys)) }
        else { return }
        link.rigVisibilityChannels = rows.isEmpty ? nil : rows
        try installRigOverride(link,at:index,in:&p)
    }

    static func editLiveRigDrawing(_ wrapper:UUID, sourceLayer:UUID, edit:LiveRigDrawingEdit,
                                   in p:inout Project) throws {
        let (index,original,copy) = try rigStepTarget(wrapper,sourceLayer:sourceLayer,in:p)
        guard VectorSwitchInterpolation.ordinary(original), let first = original.childIDs.first
        else { throw RigFailure.drawing }
        var link = p.linkedSceneList[index]
        var rows = link.rigDrawingChannelList
        let slot = rows.firstIndex { $0.source == sourceLayer }
        let update:RigStepEdit<UUID>
        switch edit {
        case .key(let frame,let child):
            guard original.childIDs.contains(child), p.layer(child)?.parentID == sourceLayer, link.layers[child] != nil
            else { throw RigFailure.drawing }
            update = .key(frame,child)
        case .deleteKey(let id): update = .deleteKey(id)
        case .followSource: update = .followSource
        }
        let keys = try setRigStep(slot.map { rows[$0].keys } ?? [],edit:update,in:p) {
            let current = Pose(project:p,time:0).activeChild[copy.id]
            return original.childIDs.first { link.layers[$0] == current } ?? first
        }
        if let slot {
            if keys.isEmpty { rows.remove(at:slot) } else { rows[slot].keys = keys }
        } else if !keys.isEmpty { rows.append(.init(source:sourceLayer,keys:keys)) }
        else { return }
        link.rigDrawingChannels = rows.isEmpty ? nil : rows
        try installRigOverride(link,at:index,in:&p)
    }

    /// Copy only instance-owned performance data. Addresses remain the original
    /// bone/layer/point/cel identities. Each new key has a destination-scoped ID.
    /// Ask no filesystem questions and leave both placement wrappers untouched.
    static func privateTakeCount(_ link:LinkedScene) -> Int {
        link.rigBoneChannelList.count + link.rigLayerChannelList.count +
            link.rigVisibilityChannelList.count + link.rigDrawingChannelList.count +
            link.rigPointOverrideList.count
    }

    static func mayTransferRigTake(_ from:LinkedScene, to:LinkedScene) -> Bool {
        from.isLiveRig && to.isLiveRig && from.groupID != to.groupID &&
            from.sourceLayerID != nil && from.sourceLayerID == to.sourceLayerID &&
            from.sourceID == to.sourceID && Set(from.layers.keys) == Set(to.layers.keys) &&
            Set(from.bones.keys) == Set(to.bones.keys) && privateTakeCount(from) > 0
    }

    static func rigTakeTransferred(_ source:LinkedScene, to target:LinkedScene) -> LinkedScene? {
        guard mayTransferRigTake(source,to:target) else { return nil }
        var result = target
        func rekey(_ track:Track, domain:String) -> Track {
            var copy = track
            for ix in copy.keys.indices {
                copy.keys[ix].id = scoped(track.keys[ix].id,in:target.id,domain:domain)
            }
            return copy
        }
        func rekeySteps<T>(_ keys:[LinkedScene.RigStepKey<T>], domain:String) -> [LinkedScene.RigStepKey<T>] {
            keys.map { key in
                .init(id:scoped(key.id,in:target.id,domain:domain),time:key.time,value:key.value)
            }
        }
        result.rigBoneChannels = source.rigBoneChannels.map { rows in
            rows.map { row in
                var copy = row
                copy.track = rekey(row.track,domain:"take-bone-\(row.source)-\(row.channel.rawValue)")
                return copy
            }
        }
        result.rigLayerChannels = source.rigLayerChannels.map { rows in
            rows.map { row in
                var copy = row
                copy.track = rekey(row.track,domain:"take-layer-\(row.source)-\(row.channel.rawValue)")
                return copy
            }
        }
        result.rigVisibilityChannels = source.rigVisibilityChannels.map { rows in
            rows.map { .init(source:$0.source,keys:rekeySteps($0.keys,domain:"take-eye-\($0.source)")) }
        }
        result.rigDrawingChannels = source.rigDrawingChannels.map { rows in
            rows.map { .init(source:$0.source,keys:rekeySteps($0.keys,domain:"take-drawing-\($0.source)")) }
        }
        result.rigPointOverrides = source.rigPointOverrides.map { rows in
            rows.map { row in
                var copy = row
                copy.id = scoped(row.id,in:target.id,domain:"take-point")
                copy.keys = row.keys.map { rekeySteps($0,domain:"take-point-keys-\(row.id)") }
                return copy
            }
        }
        return result
    }

    static func transferRigTake(from:UUID, to:UUID, in p:inout Project) throws {
        guard p.layerCompRestore == nil,
              let donor = p.liveRigReferences.first(where:{ $0.groupID == from }),
              let index = p.linkedSceneList.firstIndex(where:{ $0.isLiveRig && $0.groupID == to }),
              let replacement = rigTakeTransferred(donor,to:p.linkedSceneList[index]),
              replacement != p.linkedSceneList[index] else { throw RigFailure.changed }
        try validateOwnership(donor,in:p)
        try validateOwnership(p.linkedSceneList[index],in:p)
        try installRigOverride(replacement,at:index,in:&p)
    }

    enum RigScalarAxis: Hashable {
        case bone(BoneProperty), layer(LayerProperty)

        init?(code:String) {
            let parts = code.split(separator:".")
            guard parts.count == 2 else { return nil }
            switch parts[0] {
            case "bone":
                guard let axis = BoneProperty(rawValue:String(parts[1])) else { return nil }
                self = .bone(axis)
            case "layer":
                guard let axis = LayerProperty(rawValue:String(parts[1])) else { return nil }
                self = .layer(axis)
            default: return nil
            }
            guard self.code == code else { return nil }
        }

        var code:String {
            switch self {
            case .bone(let axis): return "bone." + axis.rawValue
            case .layer(let axis): return "layer." + axis.rawValue
            }
        }

        var relativeRange:ClosedRange<Double> {
            switch self {
            case .bone(let channel): return channel.range
            case .layer(let channel): return channel.rigOverrideRange
            }
        }

        var usesRelativeRatio:Bool {
            switch self {
            case .bone(.scaleX), .bone(.scaleY), .layer(.scaleX), .layer(.scaleY): return true
            default: return false
            }
        }

        /// A pair is explicitly requested; a single-axis edit never changes
        /// another channel. The Y curve keeps its own knots and timing.
        var relativePartner:RigScalarAxis? {
            switch self {
            case .bone(.x): return .bone(.y)
            case .bone(.scaleX): return .bone(.scaleY)
            case .layer(.x): return .layer(.y)
            case .layer(.scaleX): return .layer(.scaleY)
            default: return nil
            }
        }

        /// The renderer samples the materialized bone/layer, not the link table.
        /// A matching private row alone is not a valid splice or review witness.
        func materializedTrack(_ source:UUID, in link:LinkedScene, project:Project) -> Track? {
            switch self {
            case .bone(let axis):
                guard project.bone(source) != nil, let id = link.bones[source] else { return nil }
                return project.bone(id)?.anim[axis]
            case .layer(let axis):
                guard project.layer(source) != nil, let id = link.layers[source] else { return nil }
                return project.layer(id)?.anim[axis]
            }
        }

        func privateTrack(_ source:UUID, in link:LinkedScene) -> Track? {
            switch self {
            case .bone(let axis):
                return link.rigBoneChannelList.first { $0.source == source && $0.channel == axis }?.track
            case .layer(let axis):
                return link.rigLayerChannelList.first { $0.source == source && $0.channel == axis }?.track
            }
        }
    }

    struct RigScalarSpan: Hashable {
        let first:Int
        let last:Int
        let destination:Int

        var placedLast:Int { destination + last - first }

        init?(first:Int, last:Int, destination:Int) {
            let bounds = 0...7_000_000
            guard bounds.contains(first), bounds.contains(last), bounds.contains(destination),
                  last > first, bounds.contains(destination+last-first) else { return nil }
            self.first = first; self.last = last; self.destination = destination
        }
    }

    /// Crop the function, not a frame bake. Interior authored keys are kept;
    /// cut endpoints inherit the appropriate subinterval of the original curve.
    /// The relocated clip holds its first/last value outside the copied span.
    private static func rigScalarClip(_ track:Track, source:UUID, axis:RigScalarAxis,
                                      span:RigScalarSpan, clock:FrameClock, owner:UUID) throws -> Track {
        let start = clock.seconds(span.first), finish = clock.seconds(span.last)
        let placed = clock.seconds(span.destination)
        let times = [start] + track.keys.map(\.time).filter { $0 > start && $0 < finish } + [finish]
        guard times.count <= LinkedScene.rigChannelKeyLimit else { throw RigFailure.limit }
        let token = "scalar-clip/\(axis.code)/\(span.first):\(span.last):\(span.destination)"
        var result = Track(defaultValue:track.defaultValue)
        var previousTime = -1.0
        for (i,t) in times.enumerated() {
            // Author keys that are exact whole frames on the project's rational
            // clock at exact destination frames. Do not round imported subframes.
            let f = Int((t*clock.rate).rounded())
            let relocated = clock.seconds(f) == t ?
                clock.seconds(span.destination + f-span.first) : placed + t-start
            guard relocated > previousTime+1e-8 else { throw RigFailure.channelValue }
            previousTime = relocated
            let matching = track.key(at:t,tolerance:0)
            var key = Keyframe(id:scoped(source,in:owner,domain:token+"/\(i)"),time:relocated,
                               value:matching?.value ?? track.value(at:t),easing:.linear)
            key.editorialLabel = matching?.editorialLabel
            if i+1 < times.count, let next = track.keys.firstIndex(where:{ $0.time > t }), next > 0 {
                let left = track.keys[next-1], right = track.keys[next], dt = right.time-left.time
                guard dt > 1e-8, times[i+1] <= right.time else { throw RigFailure.channelValue }
                key.easing = left.easing
                if left.easing != .linear, left.easing != .segmentStep, left.value != right.value {
                    let old = left.curveWindow ?? Vec2(0,1)
                    let a = min(1,max(0,(t-left.time)/dt)), b = min(1,max(0,(times[i+1]-left.time)/dt))
                    let lo = old.x+a*(old.y-old.x), hi = old.x+b*(old.y-old.x)
                    guard hi > lo, left.baseCurve(hi)-left.baseCurve(lo) > 1e-9 else { throw RigFailure.channelValue }
                    key.curveWindow = lo == 0 && hi == 1 ? nil : Vec2(lo,hi)
                } else if left.value == right.value {
                    key.easing = .linear
                }
            }
            result.keys.append(key)
        }
        return result
    }

    /// Match authored channels, not solver output. Layer curves are in the
    /// source parent's space: even an identical FK skeleton says nothing about
    /// the local space or pivot of a similarly named drawing in another rig.
    static func relativeRigDestination(from donor:LinkedScene, to target:LinkedScene, source:UUID,
                                       axis:RigScalarAxis, in p:Project) -> UUID? {
        guard donor.isLiveRig, target.isLiveRig, donor.groupID != target.groupID else { return nil }
        if case .layer = axis {
            guard mayTransferRigTake(donor,to:target), donor.layers[source] != nil,
                  target.layers[source] != nil, p.layer(source) != nil else { return nil }
            return source
        }
        // Only bone channels can cross originals. Require a bijection of the
        // full named FK topology; never infer a match from array position.
        guard donor.bones[source] != nil, let original = p.bone(source) else { return nil }
        if mayTransferRigTake(donor,to:target) { return source }
        guard let lhs = donor.sourceLayerID, let rhs = target.sourceLayerID, lhs != rhs,
              donor.bones.count == target.bones.count, donor.smartBones.isEmpty, target.smartBones.isEmpty,
              donor.rigs.isEmpty, target.rigs.isEmpty,
              Set(donor.bones.keys).isDisjoint(with:target.bones.keys) else { return nil }

        // The chooser may ask for several candidate pairs in one frame.
        // Index relevant source bones once rather than scanning the whole
        // document twice per joint. Reject duplicate identities, never trap.
        var byID = [UUID:Bone]()
        for bone in p.bones where donor.bones[bone.id] != nil || target.bones[bone.id] != nil {
            guard byID.updateValue(bone,forKey:bone.id) == nil else { return nil }
        }
        func skeleton(_ link:LinkedScene) -> [String:Bone]? {
            var byName = [String:Bone]()
            for id in link.bones.keys {
                guard let bone = byID[id], !bone.name.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty,
                      byName[bone.name] == nil, bone.parentID.map({ link.bones[$0] != nil }) ?? true,
                      bone.parentCuts?.isEmpty != false, bone.ikTargetID == nil, !bone.isIKTarget,
                      bone.ikChain == nil, bone.fkFollow == nil, bone.dynamics == nil, bone.constraints == nil,
                      bone.smartChannels?.isEmpty != false, bone.localPinRadius == nil else { return nil }
                byName[bone.name] = bone
            }
            return byName
        }
        guard let first = skeleton(donor), let second = skeleton(target) else { return nil }
        for (name,one) in first {
            guard let two = second[name],
                  one.parentID.flatMap({ byID[$0]?.name }) == two.parentID.flatMap({ byID[$0]?.name })
            else { return nil }
        }
        return second[original.name]?.id
    }

    /// Splice only a complete sequence of native private segments. Matching
    /// *authored* seam values prevent any change to the recipient's incoming
    /// or following interpolation. In particular the left key owns its outgoing
    /// curve; the right key must keep the recipient's curve, not the donor's.
    private static func rigScalarSplice(_ input:Track, replacing old:Track, source:UUID, axis:RigScalarAxis,
                                        span:RigScalarSpan, clock:FrameClock, owner:UUID, relative:Bool) throws -> Track {
        let lo = clock.seconds(span.first), hi = clock.seconds(span.last)
        let start = clock.seconds(span.destination), end = clock.seconds(span.placedLast)
        guard let first = input.keys.firstIndex(where:{ $0.time == lo }),
              let last = input.keys.firstIndex(where:{ $0.time == hi }), first < last,
              let left = old.keys.firstIndex(where:{ $0.time == start }),
              let right = old.keys.firstIndex(where:{ $0.time == end }), left < right else {
            throw relative ? RigFailure.relativeSeams : RigFailure.scalarSeams
        }
        let ratio = relative && axis.usesRelativeRatio
        let baseline = input.keys[first].value, anchor = old.keys[left].value
        if relative {
            let range = axis.relativeRange
            guard range.contains(baseline), range.contains(anchor),
                  range.contains(input.keys[last].value), range.contains(old.keys[right].value)
            else { throw RigFailure.relativeSeams }
        }
        func remap(_ value:Double) -> Double {
            guard relative else { return value }
            // Scale 1.0 → 1.5 on a 0.5 baseline becomes 0.75, not 1.0.
            return ratio ? anchor * (value / baseline) : anchor + (value - baseline)
        }
        let mappedEnd = remap(input.keys[last].value), actualEnd = old.keys[right].value
        // Decimal scales decoded as Double may differ by a few ULPs after
        // division and multiplication. Never rewrite either keyed seam.
        let matched:Bool
        if ratio {
            matched = abs(mappedEnd-actualEnd) <= 8 * actualEnd.ulp
        } else if relative, case .layer = axis {
            // Decimal alpha and multi-turn keys may incur cancellation near
            // zero. Bound error by the operands, not a fixed pixel tolerance.
            let unit = max(anchor.ulp,baseline.ulp,input.keys[last].value.ulp,actualEnd.ulp)
            matched = abs(mappedEnd-actualEnd) <= 4 * unit
        } else {
            matched = mappedEnd == actualEnd
        }
        guard remap(input.keys[first].value) == old.keys[left].value, matched else {
            throw relative ? RigFailure.relativeSeams : RigFailure.scalarSeams
        }
        guard old.keys.count - (right-left) + (last-first) <= LinkedScene.rigChannelKeyLimit else {
            throw RigFailure.channelValue
        }

        var result = old
        result.keys[left].easing = input.keys[first].easing
        result.keys[left].curveWindow = input.keys[first].curveWindow
        let scope = "scalar-paste/\(source)/\(axis.code)/\(span.first):\(span.last):\(span.destination)"
        var interior = [Keyframe]()
        var prior = left+1
        for authored in input.keys[(first+1)..<last] {
            var key = authored
            if relative {
                key.value = remap(authored.value)
                guard axis.relativeRange.contains(key.value) else { throw RigFailure.relativeSeams }
            }
            if lo != start {
                // Whole-frame keys stay on the rational project clock. Do not
                // round imported subframes, re-ease or sample them into keys.
                guard let f = Int(exactly:(authored.time*clock.rate).rounded()) else {
                    throw RigFailure.channelValue
                }
                key.time = clock.seconds(f) == authored.time ?
                    clock.seconds(span.destination+f-span.first) : start + (authored.time-lo)
            }
            guard key.time > start, key.time < end else { throw RigFailure.channelValue }
            while prior < right && old.keys[prior].time < key.time { prior += 1 }
            // Keep an existing destination key's identity when editing at the
            // same instant. Repeating a paste must not only churn private IDs.
            key.id = prior < right && old.keys[prior].time == key.time ?
                old.keys[prior].id : scoped(authored.id,in:owner,domain:scope)
            interior.append(key)
        }
        result.keys.replaceSubrange((left+1)..<right,with:interior)
        guard zip(result.keys,result.keys.dropFirst()).allSatisfy({ $0.1.time > $0.0.time+1e-8 }),
              Set(result.keys.map(\.id)).count == result.keys.count else { throw RigFailure.channelValue }
        return result
    }

    static func rigScalarSpanTransferred(from donor:LinkedScene, to target:LinkedScene, source:UUID,
                                          axis:RigScalarAxis, span:RigScalarSpan, preserveOutside:Bool = false,
                                          relative:Bool = false, paired:Bool = false, in p:Project) throws -> LinkedScene {
        if paired {
            guard relative, preserveOutside, let partner = axis.relativePartner else { throw RigFailure.relativeSeams }
            // Neither operation installs a copy or modifies p. If the
            // second splice fails the first one cannot escape to the user.
            let horizontal = try rigScalarSpanTransferred(from:donor,to:target,source:source,axis:axis,
                                                         span:span,preserveOutside:true,relative:true,in:p)
            return try rigScalarSpanTransferred(from:donor,to:horizontal,source:source,axis:partner,
                                                span:span,preserveOutside:true,relative:true,in:p)
        }
        let destination:UUID
        if relative {
            guard preserveOutside, let match = relativeRigDestination(from:donor,to:target,source:source,axis:axis,in:p)
            else { throw RigFailure.relativeSeams }
            destination = match
        } else {
            guard mayTransferRigTake(donor,to:target) else { throw RigFailure.changed }
            destination = source
        }
        guard p.layerCompRestore == nil,
              let count = p.frameClock.count(seconds:p.duration), span.last < count, span.placedLast < count,
              let track = axis.privateTrack(source,in:donor) else { throw RigFailure.changed }
        var replacement = target
        if preserveOutside {
            guard let old = axis.privateTrack(destination,in:target) else {
                throw relative ? RigFailure.relativeSeams : RigFailure.scalarSeams
            }
            guard axis.materializedTrack(source,in:donor,project:p) == track,
                  axis.materializedTrack(destination,in:target,project:p) == old else { throw RigFailure.changed }
            let pasted = try rigScalarSplice(track,replacing:old,source:source,axis:axis,
                                             span:span,clock:p.frameClock,owner:target.id,relative:relative)
            // Updating in place preserves row order, including unrelated axes.
            switch axis {
            case .bone(let b):
                guard let i = target.rigBoneChannelList.firstIndex(where:{ $0.source == destination && $0.channel == b })
                else { throw RigFailure.changed }
                replacement.rigBoneChannels?[i].track = pasted
            case .layer(let l):
                guard let i = target.rigLayerChannelList.firstIndex(where:{ $0.source == destination && $0.channel == l })
                else { throw RigFailure.changed }
                replacement.rigLayerChannels?[i].track = pasted
            }
            return replacement
        }
        let clip = try rigScalarClip(track,source:source,axis:axis,span:span,clock:p.frameClock,owner:target.id)
        switch axis {
        case .bone(let b):
            guard target.bones[source] != nil else { throw RigFailure.changed }
            replacement.rigBoneChannels = target.rigBoneChannelList.filter { $0.source != source || $0.channel != b }
                + [.init(source:source,channel:b,track:clip)]
        case .layer(let l):
            guard target.layers[source] != nil else { throw RigFailure.changed }
            replacement.rigLayerChannels = target.rigLayerChannelList.filter { $0.source != source || $0.channel != l }
                + [.init(source:source,channel:l,track:clip)]
        }
        return replacement
    }

    static func transferRigScalarSpan(from donor:UUID, to target:UUID, source:UUID,
                                      axis:RigScalarAxis, span:RigScalarSpan, preserveOutside:Bool = false,
                                      relative:Bool = false, paired:Bool = false, in p:inout Project) throws {
        guard let from = p.liveRigReferences.first(where:{ $0.groupID == donor }),
              let index = p.linkedSceneList.firstIndex(where:{ $0.isLiveRig && $0.groupID == target }) else {
            throw RigFailure.changed
        }
        let to = p.linkedSceneList[index]
        try validateOwnership(from,in:p)
        try validateOwnership(to,in:p)
        let replacement = try rigScalarSpanTransferred(from:from,to:to,source:source,axis:axis,span:span,
                                                        preserveOutside:preserveOutside,relative:relative,paired:paired,in:p)
        guard replacement != to else { throw RigFailure.changed }
        try installRigOverride(replacement,at:index,in:&p)
    }

    enum RigDiscreteAxis: String, Hashable {
        case visibility, drawing

        var title:String { self == .visibility ? "显隐" : "换画" }

        func keyCount(_ source:UUID, in link:LinkedScene) -> Int {
            switch self {
            case .visibility: return link.rigVisibilityChannelList.first { $0.source == source }?.keys.count ?? 0
            case .drawing: return link.rigDrawingChannelList.first { $0.source == source }?.keys.count ?? 0
            }
        }
    }

    struct RigStepSpan: Hashable {
        let first:Int
        let last:Int
        let destination:Int
        var placedLast:Int { destination + last - first }
        var resume:Int { placedLast + 1 }

        init?(first:Int, last:Int, destination:Int) {
            let valid = 0..<7_000_000
            guard valid.contains(first), valid.contains(last), valid.contains(destination),
                  last >= first, valid.contains(destination+last-first) else { return nil }
            self.first = first; self.last = last; self.destination = destination
        }
    }

    /// Scatter only the selected right-continuous interval onto another
    /// already-author-owned step track. Unlike a scalar segment splice, a
    /// step can restore a recipient's exact state at the first exterior frame.
    private static func pasteRigSteps<T>(_ input:[LinkedScene.RigStepKey<T>],
                                          replacing target:[LinkedScene.RigStepKey<T>],
                                          source:UUID, axis:RigDiscreteAxis, span:RigStepSpan,
                                          clock:FrameClock, duration:Double, owner:UUID) throws -> [LinkedScene.RigStepKey<T>] {
        guard let a = input.first, let b = target.first else { throw RigFailure.channelValue }
        let lo = clock.seconds(span.first), hi = clock.seconds(span.last+1)
        let start = clock.seconds(span.destination), resume = clock.seconds(span.resume)
        let token = "step-paste/\(axis.rawValue)/\(span.first):\(span.last):\(span.destination)"
        func key(_ phase:String,_ t:Double,_ v:T) -> LinkedScene.RigStepKey<T> {
            .init(id:scoped(source,in:owner,domain:token+"/"+phase),time:t,value:v)
        }
        // Original metadata keys outside the overwritten interval survive.
        var result = target.filter { $0.time < start }
        if result.isEmpty && start > 0 {
            // A private step holds its first value even before its first key.
            result.append(key("before",0,b.value))
        }
        result.append(key("entry",start,input.last(where:{ $0.time <= lo })?.value ?? a.value))
        for original in input where original.time > lo && original.time < hi && original.time <= duration {
            let f = Int((original.time*clock.rate).rounded())
            let t = clock.seconds(f) == original.time ?
                clock.seconds(span.destination + (f-span.first)) : start + (original.time-lo)
            guard t > start, t < resume else { throw RigFailure.channelValue }
            if t <= duration {
                result.append(key("copied/"+original.id.uuidString,t,original.value))
            }
        }
        let tail = target.filter { $0.time >= resume }
        if resume <= duration && tail.first?.time != resume {
            result.append(key("resume",resume,target.last(where:{ $0.time <= resume })?.value ?? b.value))
        }
        result += tail
        guard result.count <= LinkedScene.rigChannelKeyLimit,
              zip(result,result.dropFirst()).allSatisfy({ $0.1.time-$0.0.time > 1e-8 }),
              Set(result.map(\.id)).count == result.count else { throw RigFailure.channelValue }
        return result
    }

    static func rigStepSpanPasted(from donor:LinkedScene, to target:LinkedScene, source:UUID,
                                  axis:RigDiscreteAxis, span:RigStepSpan, in p:Project) throws -> LinkedScene {
        guard mayTransferRigTake(donor,to:target), p.layerCompRestore == nil,
              donor.layers[source] != nil, target.layers[source] != nil,
              let count = p.frameClock.count(seconds:p.duration), span.last < count, span.placedLast < count
        else { throw RigFailure.changed }
        var replacement = target
        switch axis {
        case .visibility:
            let rows = target.rigVisibilityChannelList
            guard let input = donor.rigVisibilityChannelList.first(where:{ $0.source == source })?.keys,
                  let slot = rows.firstIndex(where:{ $0.source == source }) else { throw RigFailure.channelValue }
            let keys = try pasteRigSteps(input,replacing:rows[slot].keys,source:source,axis:axis,span:span,
                                        clock:p.frameClock,duration:p.duration,owner:target.id)
            replacement.rigVisibilityChannels?[slot].keys = keys
        case .drawing:
            let rows = target.rigDrawingChannelList
            guard let original = p.layer(source), VectorSwitchInterpolation.ordinary(original),
                  let input = donor.rigDrawingChannelList.first(where:{ $0.source == source })?.keys,
                  let slot = rows.firstIndex(where:{ $0.source == source }),
                  input.allSatisfy({ original.childIDs.contains($0.value) && target.layers[$0.value] != nil })
            else { throw RigFailure.drawing }
            let keys = try pasteRigSteps(input,replacing:rows[slot].keys,source:source,axis:axis,span:span,
                                        clock:p.frameClock,duration:p.duration,owner:target.id)
            replacement.rigDrawingChannels?[slot].keys = keys
        }
        return replacement
    }

    static func pasteRigStepSpan(from donor:UUID, to target:UUID, source:UUID,
                                axis:RigDiscreteAxis, span:RigStepSpan, in p:inout Project) throws {
        guard let from = p.liveRigReferences.first(where:{ $0.groupID == donor }),
              let index = p.linkedSceneList.firstIndex(where:{ $0.isLiveRig && $0.groupID == target }) else {
            throw RigFailure.changed
        }
        let to = p.linkedSceneList[index]
        try validateOwnership(from,in:p)
        try validateOwnership(to,in:p)
        let replacement = try rigStepSpanPasted(from:from,to:to,source:source,axis:axis,span:span,in:p)
        guard replacement != to else { throw RigFailure.changed }
        try installRigOverride(replacement,at:index,in:&p)
    }

    /// Point tracks borrow the original layer's pose clock. A same-time
    /// splice between matching authored endpoint offsets keeps even held or
    /// nonlinear intervals exact. A shifted splice is safe only if both
    /// windows have linear offset clocks; never approximate phase.
    static func rigPointSpanPasted(from donor:LinkedScene, to target:LinkedScene, source:UUID,
                                   point:PointRef, span:RigScalarSpan, in p:Project) throws -> LinkedScene {
        guard mayTransferRigTake(donor,to:target), p.layerCompRestore == nil,
              let count = p.frameClock.count(seconds:p.duration), span.last < count, span.placedLast < count,
              let original = p.layer(source),
              let rowA = try resolveRigPointControls(donor.rigPointOverrideList.filter { $0.source == source },
                                                     layer:original).first(where:{ $0.point == point })?.control,
              let rowB = try resolveRigPointControls(target.rigPointOverrideList.filter { $0.source == source },
                                                     layer:original).first(where:{ $0.point == point })?.control,
              let input = rowA.keys, let old = rowB.keys
        else { throw RigFailure.point }
        let clock = p.frameClock
        let lo = clock.seconds(span.first), hi = clock.seconds(span.last)
        let start = clock.seconds(span.destination), end = clock.seconds(span.placedLast)
        // Retain the exact recipient seam keys; no inserted key may change
        // either adjacent outside interpolation segment.
        guard let inA = input.first(where:{ $0.time == lo }), let outA = input.first(where:{ $0.time == hi }),
              let inB = old.first(where:{ $0.time == start }), let outB = old.first(where:{ $0.time == end }),
              inA.value == inB.value, outA.value == outB.value else { throw RigFailure.pointTiming }
        if lo != start, let sourceKeys = original.pointAnimation?.keys {
            let intervals = zip(sourceKeys,sourceKeys.dropFirst())
            func linear(_ l:Double,_ r:Double) -> Bool {
                intervals.allSatisfy { left,right in
                    right.time <= l || left.time >= r || (left.easing == .linear && !left.hold)
                }
            }
            guard linear(lo,hi), linear(start,end) else { throw RigFailure.pointTiming }
        }

        let scope = "point-paste/\(span.first)/\(span.last)/\(span.destination)"
        let interior = try input.filter { $0.time > lo && $0.time < hi }.map { key -> LinkedScene.RigStepKey<Vec2> in
            let f = Int((key.time*clock.rate).rounded())
            let t = lo == start ? key.time : clock.seconds(f) == key.time ?
                clock.seconds(span.destination+f-span.first) : start + (key.time-lo)
            guard t > start, t < end else { throw RigFailure.pointTiming }
            return .init(id:scoped(key.id,in:rowB.id,domain:scope),time:t,value:key.value)
        }
        let keys = old.filter { $0.time <= start } + interior + old.filter { $0.time >= end }
        guard keys.count <= LinkedScene.rigChannelKeyLimit,
              zip(keys,keys.dropFirst()).allSatisfy({ $0.1.time-$0.0.time > 1e-7 }),
              Set(keys.map(\.id)).count == keys.count,
              let index = target.rigPointOverrideList.firstIndex(where:{ $0.id == rowB.id })
        else { throw RigFailure.pointTiming }
        var replacement = target
        replacement.rigPointOverrides?[index].keys = keys
        return replacement
    }

    static func pasteRigPointSpan(from donor:UUID, to target:UUID, source:UUID,
                                  point:PointRef, span:RigScalarSpan, in p:inout Project) throws {
        guard let from = p.liveRigReferences.first(where:{ $0.groupID == donor }),
              let index = p.linkedSceneList.firstIndex(where:{ $0.isLiveRig && $0.groupID == target }) else {
            throw RigFailure.changed
        }
        let to = p.linkedSceneList[index]
        try validateOwnership(from,in:p)
        try validateOwnership(to,in:p)
        let replacement = try rigPointSpanPasted(from:from,to:to,source:source,point:point,span:span,in:p)
        guard replacement != to else { throw RigFailure.changed }
        try installRigOverride(replacement,at:index,in:&p)
    }

    private static func installRigOverride(_ link:LinkedScene, at index:Int, in p:inout Project) throws {
        var draft = p
        draft.linkedScenes?[index] = link
        try draft.refreshRigReferences(previous:p)
        p = draft
    }

    /// Source edits and refresh are one value transaction. Never merge a
    /// private child edit into a shared rig; wrapper channels are independent.
    /// Fast path ignores playback/camera/UI and project changes that cannot
    /// affect the source definition.
    static func refreshLiveRigs(in p:inout Project, previous:Project?) throws {
        let links = p.liveRigReferences
        guard !links.isEmpty else { return }
        if let previous, previous.bones == p.bones,
           previous.assets == p.assets, previous.actions == p.actions, previous.actionInstances == p.actionInstances,
           previous.smartBones == p.smartBones, previous.rigSets == p.rigSets,
           previous.linkedScenes == p.linkedScenes, previous.layers.count == p.layers.count,
           previous.layerCompRestore == p.layerCompRestore {
            let wrappers = Set(links.map(\.groupID))
            var same = true
            for (old,next) in zip(previous.layers,p.layers) where old != next {
                guard old.id == next.id, wrappers.contains(old.id), old.kind == next.kind,
                      old.parentID == next.parentID, old.childIDs == next.childIDs, old.tags == next.tags,
                      old.maskStencils == next.maskStencils else { same = false; break }
            }
            if same { return }
        }
        // Temporary named eye preview is neither a source edit nor a reference
        // override. Restoring it returns to the saved authored values.
        if p.layerCompRestore != nil { return }
        try ProjectFile.validate(p)
        let source = p
        var byRoot = [UUID:Scope]()
        var draft = p
        for link in links {
            guard let root = link.sourceLayerID else { throw RigFailure.invalid }
            let scope:Scope
            if let cached = byRoot[root] { scope = cached }
            else {
                scope = try liveScope(root,in:source)
                byRoot[root] = scope
            }
            try validateOwnership(link,in:draft)
            try install(link,prior:link,source:source,hostID:localHost,host:&draft,
                        modified:nil,reset:true,validatedScope:scope)
        }
        try ProjectFile.validate(draft)
        p = draft
    }
}

extension Project {
    func mayReferenceRig(_ layer:Layer) -> Bool { LinkedScenes.isRigCandidate(layer,in:self) }
    @discardableResult mutating func makeRigReference(to root:UUID) throws -> UUID {
        try LinkedScenes.createLiveRig(root,in:&self)
    }
    mutating func editRigReferenceChannel(_ wrapper:UUID, sourceBone:UUID, channel:BoneProperty,
                                          edit:LinkedScenes.LiveRigChannelEdit) throws {
        try LinkedScenes.editLiveRigChannel(wrapper,sourceBone:sourceBone,channel:channel,edit:edit,in:&self)
    }
    mutating func editRigReferenceLayerChannel(_ wrapper:UUID, sourceLayer:UUID, channel:LayerProperty,
                                               edit:LinkedScenes.LiveRigChannelEdit) throws {
        try LinkedScenes.editLiveRigLayerChannel(wrapper,sourceLayer:sourceLayer,channel:channel,edit:edit,in:&self)
    }
    mutating func editRigReferenceVisibility(_ wrapper:UUID, sourceLayer:UUID,
                                             edit:LinkedScenes.LiveRigVisibilityEdit) throws {
        try LinkedScenes.editLiveRigVisibility(wrapper,sourceLayer:sourceLayer,edit:edit,in:&self)
    }
    mutating func editRigReferenceDrawing(_ wrapper:UUID, sourceLayer:UUID,
                                          edit:LinkedScenes.LiveRigDrawingEdit) throws {
        try LinkedScenes.editLiveRigDrawing(wrapper,sourceLayer:sourceLayer,edit:edit,in:&self)
    }
    mutating func editRigReferencePoint(_ wrapper:UUID, sourceLayer:UUID,
                                        edit:LinkedScenes.LiveRigPointEdit) throws {
        try LinkedScenes.editLiveRigPoint(wrapper,sourceLayer:sourceLayer,edit:edit,in:&self)
    }
    mutating func refreshRigReferences(previous:Project? = nil) throws {
        try LinkedScenes.refreshLiveRigs(in:&self,previous:previous)
    }
    mutating func unlinkRigReference(_ groupID:UUID) throws {
        guard let link = liveRigReferences.first(where:{ $0.groupID == groupID }),
              LinkedScenes.unlink(link.id,in:&self) else { throw LinkedScene.LiveRigFailure.changed }
    }

    /// A planned edit must already render as its reviewed source and
    /// instances, not rely on UIKit's project observer to repair it later.
    /// Whole-project tools can legitimately update both base and copies, but
    /// a write on a private copy must equal either the old or the exact
    /// derived new content. Do not silently drop an unauthorized half-edit.
    func reconcilingLiveRigEdit(from previous:Project, detaching wrappers:Set<UUID> = []) throws -> Project {
        let old = previous.liveRigReferences, next = liveRigReferences
        guard !old.isEmpty || !next.isEmpty else { return self }
        let nextIDs = Set(next.map(\.id))
        guard old.allSatisfy({ nextIDs.contains($0.id) || wrappers.contains($0.groupID) })
        else { throw LinkedScene.LiveRigFailure.conflict }
        var result = self
        try result.refreshRigReferences(previous:previous)

        let retained = old.filter { nextIDs.contains($0.id) }
        func consistent<T: Identifiable & Equatable>(_ before:[T],_ draft:[T],_ resolved:[T],_ ids:Set<UUID>) -> Bool where T.ID == UUID {
            guard !ids.isEmpty else { return true }
            let a = Dictionary(uniqueKeysWithValues:before.filter { ids.contains($0.id) }.map { ($0.id,$0) })
            let b = Dictionary(uniqueKeysWithValues:draft.filter { ids.contains($0.id) }.map { ($0.id,$0) })
            let c = Dictionary(uniqueKeysWithValues:resolved.filter { ids.contains($0.id) }.map { ($0.id,$0) })
            return ids.allSatisfy { b[$0] == a[$0] || b[$0] == c[$0] }
        }
        guard consistent(previous.layers,layers,result.layers,Set(retained.flatMap { Array($0.layers.values) })),
              consistent(previous.bones,bones,result.bones,Set(retained.flatMap { Array($0.bones.values) })),
              consistent(previous.assets,assets,result.assets,Set(retained.flatMap { Array($0.assets.values) })),
              consistent(previous.smartBoneList,smartBoneList,result.smartBoneList,Set(retained.flatMap { Array($0.smartBones.values) })),
              consistent(previous.rigSetList,rigSetList,result.rigSetList,Set(retained.flatMap { Array($0.rigs.values) }))
        else { throw LinkedScene.LiveRigFailure.conflict }
        return result
    }
}

private extension LinkedActionPlayback {
    static func snapshot(of source: Project, mappedBy link: LinkedScene) -> LinkedActionPlayback? {
        var clips = [ActionClip](), instances = [ActionInstance](), names = Set<String>()
        let localChannels = Dictionary(grouping:link.rigBoneChannelList,by:\.source)
        let privateLayers = Dictionary(grouping:link.rigLayerChannelList,by:\.source)
        let privateDrawingOwners = Set(link.rigDrawingChannelList.map(\.source))
        // Child actions render before local ones, as in evaluatingActions.
        // A duplicated child often has the same source clip and placement
        // UUIDs; namespace them by child instance, then by target mapping.
        func append(_ sources:[ActionClip], _ placements:[ActionInstance], child:UUID?) {
            let includeLibrary = link.isLiveRig && child == nil
            guard !placements.isEmpty || includeLibrary else { return }
            let needed = Set(placements.map(\.clipID))
            var remap: [UUID:UUID] = [:]
            for original in sources where includeLibrary || needed.contains(original.id) {
                var c = original
                c.layers = [:]; c.bones = [:]
                for (id, source) in original.layers where !source.isEmpty {
                    guard let mapped = link.layers[id] else { continue }
                    var a = source
                    for item in privateLayers[id] ?? [] { a[item.channel] = Track() }
                    if privateDrawingOwners.contains(id) { a.switchIndex = Track(isDiscrete:true) }
                    if !a.isEmpty { c.layers[mapped] = a }
                }
                for (id, source) in original.bones where !source.isEmpty {
                    guard let mapped = link.bones[id] else { continue }
                    var a = source
                    // Inherited action clips must not fight an authored local
                    // axis. The other axes and clip placement remain live.
                    for item in localChannels[id] ?? [] { a[item.channel] = Track() }
                    if !a.isEmpty { c.bones[mapped] = a }
                }
                guard c.hasTracks else { continue }
                if let child { c.id = LinkedScenes.scoped(original.id, in:child, domain:"clip") }
                remap[original.id] = c.id
                clips.append(c)
            }
            for var item in placements {
                guard let clip = remap[item.clipID] else { continue }
                item.clipID = clip
                if let child { item.id = LinkedScenes.scoped(item.id, in:child, domain:"placement") }
                let base = item.name.trimmingCharacters(in:.whitespacesAndNewlines)
                var name = base, i = 1
                while !names.insert(name.lowercased()).inserted {
                    i += 1
                    name = String(base.unicodeScalars.prefix(48)) + " " + String(i)
                }
                item.name = name
                instances.append(item)
            }
        }
        for child in source.linkedSceneList {
            if let nested = child.actionPlayback { append(nested.clips, nested.instances, child:child.id) }
        }
        append(source.actionList,source.actionInstanceList,child:nil)
        guard !clips.isEmpty else { return nil }
        return LinkedActionPlayback(clips:clips,instances:instances)
    }

    func promote(into host: inout Project) {
        var names = Set((host.actionList.map(\.name) + host.actionInstanceList.map(\.name)).map { $0.lowercased() })
        func reserve(_ source: String) -> String {
            let safe = source.components(separatedBy: .controlCharacters).joined(separator: " ")
            let stem = "引用 · " + String(safe.unicodeScalars.prefix(42))
            var title = stem, n = 2
            while !names.insert(title.lowercased()).inserted { title = stem + " " + String(n); n += 1 }
            return title
        }
        var clipIDs: [UUID: UUID] = [:]
        var local = [ActionClip]()
        for var clip in clips {
            let id = UUID()
            clipIDs[clip.id] = id
            clip.id = id; clip.name = reserve(clip.name)
            local.append(clip)
        }
        let promoted = instances.compactMap { original -> ActionInstance? in
            guard let clipID = clipIDs[original.clipID] else { return nil }
            var placement = original
            placement.clipID = clipID; placement.id = UUID()
            placement.name = reserve(placement.name)
            return placement
        }
        host.actions = host.actionList + local
        host.actionInstances = promoted + host.actionInstanceList
    }
}

extension LinkedScenes {
    /// Screen-space continuity: an editable vector set and an animated light
    /// plate. A reference chosen on the shelf is the only allowed source.
    /// No file lookup, auto-refresh grant, camera or transport changes here.
    enum Continuity {
        enum Problem: LocalizedError {
            case invalid, ownership, conflict, missing, light, time
            var errorDescription: String? {
                switch self {
                case .invalid: return "请选择同一引用组里的两张矢量画稿和本镜两张独立的矢量层。请勿选择骨骼、蒙版或变形层。"
                case .ownership: return "目标已关联或来源不唯一。请检查工程引用中的布景灯光。"
                case .conflict: return "布景灯光不再兼容。已保留本镜画面，请先解除该组合。"
                case .missing: return "布景或灯光层已移除。已保留上一版画面，可解除该组合后重试。"
                case .light: return "请选择只有一个填色形状的本地矢量层。已有渐变须为独立的双色径向渐变。"
                case .time: return "请核对镜头偏移、灯光时刻和关键帧数量（每个渐变最多 512 个键）。"
                }
            }
        }

        static func eligible(_ l: Layer) -> Bool {
            guard l.kind == .vector, let art = l.art, !art.shapes.isEmpty, !art.bounds.isEmpty,
                  !l.bounds.isEmpty, l.boundBoneIDs.isEmpty, l.childIDs.isEmpty, l.maskLayerID == nil,
                  l.maskStack == nil, l.jointPatch == nil, l.curvers == nil, l.pointAnimation == nil,
                  l.pathFollow == nil, l.warpCage == nil, l.smartShapes == nil, l.meshStage == nil,
                  l.stageLane == nil, l.text == nil, l.assetID == nil, l.weightOverrides == nil else { return false }
            return art.shapes.allSatisfy { $0.ink == nil && $0.liquidRadiusTrack == nil && $0.paintOrderTrack == nil }
        }

        /// A delayed track holds its initial value before the shot; an advanced
        /// track starts at an exact interpolated sample. Do not shift by adding
        /// a key to an existing channel (that stretches its first segment).
        static func shifted(_ value: PaintStyle, by offset: Double) throws -> PaintStyle {
            guard offset.isFinite, abs(offset) <= 86400 else { throw Problem.time }
            try value.validate()
            var out = value
            // A name from another document may collide with a host palette.
            // Leave the stops and keys fully editable, not linked by name.
            out.name = ""
            guard offset != 0, !value.keys.isEmpty else { return out }
            out.base = value.sample(at: max(0, -offset))
            out.keys.removeAll()
            if offset > 0 { out.keys.append(PaintKey(time: offset, gradient: out.base)) }
            for key in value.keys where key.time > max(0, -offset) {
                let time = key.time + offset
                guard time < 1_000_000, time - (out.keys.last?.time ?? -1) > 1e-7 else { throw Problem.time }
                out.keys.append(PaintKey(time: time, gradient: key.gradient))
            }
            guard out.keys.count <= 512 else { throw Problem.time }
            try out.validate()
            return out
        }

        /// Fit without stretching into the host drawing box. Never use a
        /// previously transformed destination drawing as the next source.
        static func artwork(_ source: Layer, in destination: Layer, offset: Double) throws -> VectorArt {
            guard eligible(source), eligible(destination), var art = source.art else { throw Problem.invalid }
            let from = art.bounds, to = destination.bounds
            if from != to {
                let scale = min(to.width / from.width, to.height / from.height)
                guard (0.001...1000).contains(scale) else { throw Problem.invalid }
                let center = to.center - from.center * scale
                let transform = AffineTransform.translation(center) * .scale(scale, scale)
                for i in art.shapes.indices {
                    art.shapes[i].commands = VectorArt.transformed(art.shapes[i].commands, by: transform)
                    art.shapes[i].strokeWidth *= scale
                }
                art.bounds = to
            }
            for i in art.shapes.indices {
                if let paint = art.shapes[i].paintStyle {
                    let output = try shifted(paint, by: offset)
                    art.shapes[i].paintStyle = output
                    art.shapes[i].gradient = output.base
                }
            }
            return art
        }

        private static func validate(_ host: Project) throws {
            try LinkedScene.validatePlateMappings(host.linkedSceneList)
        }

        /// Compare against the previous saved source, not the new one. A local
        /// edit protects that one whole plate, not its companion or another shot.
        /// Overrides intentionally survive "reset referenced children".
        private static func install(_ pair: LinkedScene.PlatePair, from link: LinkedScene,
                                    previous: (LinkedScene, Project)? = nil, in draft: inout Project) throws {
            for (remote, dest) in [(pair.sourceSet, pair.targetSet), (pair.sourceLight, pair.targetLight)] {
                guard let sourceID = link.layers[remote], let source = draft.layer(sourceID),
                      let i = draft.layerIndex(dest) else { throw Problem.missing }
                let local = draft.layers[i]
                guard eligible(local), eligible(source), !draft.paintReadOnlyLayers.contains(dest),
                      source.tags.contains(link.ownerTag), draft.layer(local.parentID)?.meshStage == nil else { throw Problem.conflict }
                if let (old, host) = previous {
                    guard let before = old.layers[remote], let input = host.layer(before),
                          let prior = host.layer(dest) else { throw Problem.missing }
                    let baseline = try artwork(input, in: prior, offset: pair.offset)
                    if baseline != prior.art { continue }
                }
                draft.layers[i].art = try artwork(source, in: local, offset: pair.offset)
            }
        }

        static func refresh(old: LinkedScene, new: LinkedScene, host: Project, draft: inout Project) throws {
            try validate(draft)
            for pair in new.plateList {
                try install(pair, from: new, previous: (old, host), in: &draft)
            }
        }

        static func bind(set: UUID, light: UUID, to targetSet: UUID, _ targetLight: UUID,
                         offset: Double, in project: inout Project) throws {
            guard Set([set, light, targetSet, targetLight]).count == 4, abs(offset) <= 86400 else { throw Problem.invalid }
            let links = project.linkedSceneList
            let matches = links.indices.filter { !links[$0].isLiveRig &&
                links[$0].layers.values.contains(set) && links[$0].layers.values.contains(light) }
            guard matches.count == 1, let i = matches.first,
                  let first = links[i].layers.first(where: { $0.value == set })?.key,
                  let second = links[i].layers.first(where: { $0.value == light })?.key else { throw Problem.ownership }
            try validateOwnership(links[i], in: project)
            let pair = LinkedScene.PlatePair(sourceSet: first, sourceLight: second, targetSet: targetSet,
                                             targetLight: targetLight, offset: offset)
            var draft = project
            draft.linkedScenes?[i].platePairs = links[i].plateList + [pair]
            try validate(draft)
            try install(pair, from: links[i], in: &draft)
            try ProjectFile.validate(draft)
            project = draft
        }

        static func change(set: UUID, light: UUID, detach: Bool, in project: inout Project) throws {
            var draft = project
            let links = project.linkedSceneList
            let matches = links.indices.filter { i in links[i].plateList.contains { $0.targetSet == set && $0.targetLight == light } }
            guard matches.count == 1, let i = matches.first,
                  let pair = links[i].plateList.first(where: { $0.targetSet == set && $0.targetLight == light })
            else { throw Problem.missing }
            if detach {
                // Removing a broken mapping must work after a layer was deleted.
                let rest = links[i].plateList.filter { $0 != pair }
                draft.linkedScenes?[i].platePairs = rest.isEmpty ? nil : rest
            } else {
                try validateOwnership(links[i], in: draft)
                try validate(draft)
                try install(pair, from: links[i], in: &draft)
            }
            try ProjectFile.validate(draft)
            project = draft
        }

        /// Set one radial illumination cue on an independent, editable drawing.
        /// Layer opacity (exposure), masks, painter order and camera stay intact.
        static func lightKey(_ id: UUID, at time: Double, center: Vec2, radius: Double,
                             rgb: String, gain: Double, in project: inout Project) throws {
            guard time >= 0, time <= project.duration, time < 1_000_000, (0...1).contains(gain),
                  (0.001...4).contains(radius), (0...1).contains(center.x), (0...1).contains(center.y),
                  rgb.utf8.count == 7, rgb.first == "#", rgb.dropFirst().allSatisfy({ $0.isASCII && $0.isHexDigit }),
                  let i = project.layerIndex(id), !project.paintReadOnlyLayers.contains(id),
                  eligible(project.layers[i]), project.layer(project.layers[i].parentID)?.meshStage == nil,
                  var art = project.layers[i].art, art.shapes.count == 1,
                  art.shapes[0].commands.contains(.close), art.shapes[0].liquidHollow != true else { throw Problem.light }
            var shape = art.shapes[0]
            func gradient(_ inside: String, _ outside: String) -> Gradient {
                Gradient(stops: [.init(offset: 0, hex: inside), .init(offset: 1, hex: outside)],
                         start: center, end: center, radial: true, radius: radius)
            }
            let alpha = Int((gain * 255).rounded())
            let color = rgb.uppercased()
            let cue = gradient(alpha == 255 ? color : color + String(format:"%02X", alpha), color + "00")
            let base = shape.gradient ?? gradient(shape.fillHex, shape.fillHex)
            var paint = shape.paintStyle ?? PaintStyle(name: "", base: base)
            guard paint.name.isEmpty, paint.base.isRadial, paint.base.stops?.count == 2 else { throw Problem.light }
            if let j = paint.keys.firstIndex(where: { abs($0.time - time) < 1e-7 }) {
                paint.keys[j].gradient = cue
            } else {
                paint.keys.append(PaintKey(time: time, gradient: cue))
                paint.keys.sort { $0.time < $1.time }
            }
            try paint.validate()
            shape.paintStyle = paint
            shape.gradient = paint.base
            art.shapes[0] = shape
            var draft = project
            draft.layers[i].art = art
            try ProjectFile.validate(draft)
            project = draft
        }
    }
}
