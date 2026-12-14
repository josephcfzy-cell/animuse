import Foundation

/// For each influence i, skin_i(C) * inverse(skin_i(C)) = identity.
/// This also holds for a normalised weighted sum, without baking artwork,
/// moving mesh vertices or discarding an independent pin deformation.
enum RigidBindEdit {
    enum Edit {
        case capture(layer: UUID, bone: UUID, time: Double)
        case smooth(layer: UUID, bones: [UUID], time: Double)
        case clear(layer: UUID)
    }
    enum Problem: LocalizedError {
        case layer, bone, unstable
        var errorDescription: String? {
            switch self {
            case .layer: return "请选择本机普通矢量层或静态 PNG。请先解除原骨架绑定，或移除不兼容的变形和引用。"
            case .bone: return "请选择 1 根刚性骨或 2–4 根不重复的当前活动普通骨骼。"
            case .unstable: return "骨骼缩放接近零或姿态过大，不能安全保存逆矩阵。"
            }
        }
    }

    @discardableResult static func apply(_ op: Edit, in p: inout Project) throws -> UUID {
        let id: UUID, ids: [UUID], time: Double
        switch op {
        case let .capture(layer,bone,t): id = layer; ids = [bone]; time = t
        case let .smooth(layer,bones,t):
            guard (2...4).contains(bones.count), Set(bones).count == bones.count else { throw Problem.bone }
            id = layer; ids = bones; time = t
        case let .clear(layer): id = layer; ids = []; time = 0
        }
        guard let i = p.layerIndex(id), !p.linkedSceneList.contains(where:{ $0.layers.values.contains(id) }),
              !p.layers[i].tags.contains(where:{ $0.hasPrefix("animuse:linked:") }) else { throw Problem.layer }
        var l = p.layers[i]
        if case .clear = op {
            guard l.hasPoseOffsets else { throw Problem.layer }
            l.rigidBindOffset = nil; l.smoothBindOffsets = nil
            l.boundBoneIDs = l.overlayPins
            l.weightOverrides = nil
            l.bindingMode = .smooth
            p.layers[i] = l
            return id
        }
        guard l.skinBaseIDs.isEmpty, l.weightOverrides == nil, !l.hasPoseOffsets,
              !l.hasCurvers, !l.hasPointRig, l.jointPatch == nil else { throw Problem.layer }
        switch l.kind {
        case .vector: guard l.art?.isEmpty == false else { throw Problem.layer }
        case .image:
            guard l.isStaticRigBitmap(in:p),
                  ids.count == 1 || !p.layers.contains(where:{ $0.maskStencils.contains(where:{ $0.source == id }) })
            else { throw Problem.layer }
        default: throw Problem.layer
        }
        guard time.isFinite, time >= 0, time < p.duration else { throw Problem.bone }
        let pose = Pose(project:p,time:time)
        guard !pose.inactiveRigLayers.contains(id) else { throw Problem.layer }
        let inverses = try ids.map { bone -> AffineTransform in
            guard let b = p.bone(bone), !b.isIKTarget, !b.tags.contains("local-rig:anchor"),
                  !b.tags.contains("local-rig:pin"), !b.tags.contains(where: { $0.hasPrefix("animuse:linked:") }),
                  !p.linkedSceneList.contains(where:{ $0.bones.values.contains(bone) }),
                  pose.boneWorld[bone] != nil, !pose.inactiveBoneIDs.contains(bone) else { throw Problem.bone }
            let m = pose.skinMatrix(forBone:bone)
            guard m.array.allSatisfy({ abs($0) <= 1e8 }), abs(m.a*m.d-m.b*m.c) > 1e-9 else { throw Problem.unstable }
            let inv = m.inverted
            guard inv.array.allSatisfy({ abs($0) <= 1e8 }), abs(inv.a*inv.d-inv.b*inv.c) > 1e-10,
                  zip((m * inv).array,AffineTransform.identity.array).allSatisfy({abs($0.0-$0.1) < 1e-7})
            else { throw Problem.unstable }
            return inv
        }
        l.boundBoneIDs = ids + l.overlayPins
        if ids.count == 1 { l.bindingMode = .rigid; l.rigidBindOffset = inverses[0] }
        else { l.bindingMode = .smooth; l.smoothBindOffsets = inverses }
        p.layers[i] = l
        return id
    }
}
