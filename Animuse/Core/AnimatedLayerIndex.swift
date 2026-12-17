import Foundation

/// Identifies authored animation and the layers depending on animated rig
/// channels. Ancestors are included as navigation context, not marked animated.
struct AnimatedLayerIndex {
    private(set) var authored = Set<UUID>()
    private(set) var listed = Set<UUID>()

    init(_ project: Project) {
        var layers = [UUID: Layer]()
        var bones = [UUID: Bone]()
        for layer in project.layers where layers[layer.id] == nil { layers[layer.id] = layer }
        for bone in project.bones where bones[bone.id] == nil { bones[bone.id] = bone }
        func animated(_ track: Track) -> Bool { !track.isEmpty || track.modifier != nil }

        var moving = Set(bones.values.filter { bone in
            bone.parentCuts != nil || bone.smartChannels != nil || BoneProperty.allCases.contains { animated(bone.anim[$0]) }
        }.map(\.id))
        var placedRotations = Set<UUID>()
        func mark(_ clips: [ActionClip], _ placements: [ActionInstance]) {
            let active = Set(placements.filter { !$0.muted && $0.weight > 0 && $0.start <= project.duration }.map(\.clipID))
            for clip in clips where active.contains(clip.id) {
                for (id, anim) in clip.bones where !anim.isEmpty && bones[id] != nil {
                    moving.insert(id)
                    if !anim.rotation.isEmpty { placedRotations.insert(id) }
                }
                for (id, anim) in clip.layers where !anim.isEmpty && layers[id] != nil { authored.insert(id) }
            }
        }
        mark(project.actionList, project.actionInstanceList)
        for link in project.linkedSceneList {
            if let playback = link.actionPlayback { mark(playback.clips, playback.instances) }
        }
        for driver in project.smartBoneList where driver.enabled &&
            (placedRotations.contains(driver.boneID) || bones[driver.boneID].map({ animated($0.anim.rotation) }) == true) {
            for target in driver.targets {
                switch target.kind {
                case .boneRotation: moving.insert(target.targetID)
                case .layerSwitch, .layerX, .layerY, .layerScale, .layerOpacity:
                    if layers[target.targetID] != nil { authored.insert(target.targetID) }
                }
            }
        }
        for set in project.rigSetList where !set.switches.isEmpty {
            moving.formUnion(set.rootIDs)
        }
        for bone in bones.values {
            if let chain = bone.ikChain {
                let ids = project.ikJoints(for: bone, length: chain.count).map(\.id)
                if !chain.cuts.isEmpty || !chain.influence.isEmpty || !moving.isDisjoint(with: bone.ikHandles)
                    || !moving.isDisjoint(with: ids) {
                    moving.formUnion(ids)
                }
            } else if let target = bone.ikTargetID, moving.contains(target) {
                moving.insert(bone.id)
                if let parent = bone.parentID { moving.insert(parent) }
            }
        }

        var cache = [UUID: Bool]()
        func moves(_ id: UUID) -> Bool {
            if let value = cache[id] { return value }
            var path = Set<UUID>(), current: UUID? = id
            var result = false
            while let item = current, path.insert(item).inserted {
                if moving.contains(item) { result = true; break }
                if let value = cache[item] { result = value; break }
                current = bones[item]?.parentID
            }
            cache[id] = result
            return result
        }

        for layer in layers.values {
            if layer.planeTravel != nil || layer.effectSettings.animated || layer.timelineBlock != nil || layer.pathFollow != nil || layer.stageLane != nil || layer.hasSmartShapes || layer.smartChannels != nil || layer.hasPointKeys || layer.hasPaintKeys || layer.art?.hasArtTracks == true || layer.hasCurvers || layer.art?.hasAnimatedInk == true || LayerProperty.allCases.contains(where: { animated(layer.anim[$0]) }) ||
                (layer.kind == .switchLayer && animated(layer.anim.switchIndex)) ||
                layer.rigDriverIDs.contains(where: moves) {
                authored.insert(layer.id)
            }
        }
        // A still joint can still change when its source paint, shape,
        // ancestor transform, or active switch is animated.
        for layer in layers.values {
            guard let patch = layer.jointPatch, patch.liveFill == true else { continue }
            var cursor: UUID? = patch.source
            var seen = Set<UUID>()
            while let id = cursor, seen.insert(id).inserted {
                if authored.contains(id) { authored.insert(layer.id); break }
                cursor = layers[id]?.parentID
            }
        }
        listed = authored
        let guides = Set(layers.values.compactMap { $0.pathFollow?.guide })
        listed.formUnion(guides)
        for root in authored.union(guides) {
            var next = layers[root]?.parentID
            while let id = next, layers[id] != nil, listed.insert(id).inserted {
                next = layers[id]?.parentID
            }
        }
    }
}
