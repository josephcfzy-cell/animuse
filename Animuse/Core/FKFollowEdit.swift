import Foundation

enum FKFollowEdit {
    enum Group:String, CaseIterable {
        case rotation, position, scale, all
        var axes:[FKFollowSpec.Axis] {
            switch self {
            case .rotation: return [.rotation]
            case .position: return [.position]
            case .scale: return [.scale]
            case .all: return FKFollowSpec.Axis.allCases
            }
        }
        var title:String { self == .all ? "全部" : axes[0].title }
        init?(label:String) {
            guard let item = Self.allCases.first(where:{ $0.title == label }) else { return nil }
            self=item
        }
    }
    enum Edit {
        // Pre-existing calls change rotation only or release the whole control.
        case set(follower:UUID,source:UUID,frames:Int,mix:Double,group:Group = .rotation)
        case clear(follower:UUID,group:Group = .all)
    }
    enum Problem:LocalizedError {
        case target, settings, loop, absent
        var errorDescription:String? {
            switch self {
            case .target:return "请选择不属于外部引用、且未被 IK 解算的普通 FK 骨骼。"
            case .settings:return "错帧范围 −48…96，混合范围 1%…100%。"
            case .loop:return "跟随关系会构成环路或超过 16 级。"
            case .absent:return "所选通道尚未设置实时跟随。"
            }
        }
    }

    static func eligible(_ id:UUID,in p:Project) -> Bool {
        guard let b = p.bone(id), !b.isIKTarget, !b.tags.contains("local-rig:anchor"),
              !b.tags.contains("local-rig:pin"), !p.linkedSceneList.contains(where: { $0.bones.values.contains(id) }),
              !p.chainOwnsRotation(id), b.ikTargetID == nil else { return false }
        return !p.bones.contains { $0.ikTargetID != nil && $0.ikChain == nil && $0.parentID == id }
    }

    @discardableResult static func apply(_ edit:Edit,in p:inout Project) throws -> UUID {
        let id:UUID
        switch edit { case let .set(f,_,_,_,_),let .clear(f,_):id=f }
        guard let i = p.boneIndex(id), !p.linkedSceneList.contains(where: { $0.bones.values.contains(id) })
        else { throw Problem.target }
        var spec = p.bones[i].fkFollow ?? FKFollowSpec()
        switch edit {
        case let .set(_,source,frames,mix,group):
            let next = FKFollowSpec.Link(source:source,frames:frames,mix:mix)
            guard next.isValid else { throw Problem.settings }
            guard eligible(id,in:p),eligible(source,in:p) else { throw Problem.target }
            for axis in group.axes { spec[axis] = next }
        case let .clear(_,group):
            guard group.axes.contains(where:{ spec[$0] != nil }) else { throw Problem.absent }
            for axis in group.axes { spec[axis] = nil }
        }
        var draft = p
        draft.bones[i].fkFollow = spec.isEmpty ? nil : spec
        do { try ProjectFile.validate(draft) } catch ProjectFile.ReadError.invalidFKFollow { throw Problem.loop }
        p = draft
        return id
    }
}
