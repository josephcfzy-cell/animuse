import Foundation

/// Commands use the very same transactions as the planner. Sliders and text
/// fields do not create keys until committed. A gesture coalesces its moves.
enum ChainEdit {
    case configure(tip: UUID, length: Int, target: UUID?)
    case key(tip: UUID, position: Vec2?, influence: Double?, handle:UUID? = nil)
    case retarget(tip: UUID, handle: UUID)
    case liveTargets(tip:UUID,targets:[IKChain.Target],fade:IKChain.Fade?)
    case addHandle(tip: UUID)
    case remove(tip: UUID, time: Double, kind: IKChainKey, handle:UUID? = nil)
    case detach(tip: UUID)
    case parent(bone: UUID, parent: UUID?)
    case removeParent(bone: UUID, time: Double)
    case lock(bone: UUID, locked: Bool)
    case squashStretch(bone: UUID, strength: Double?)

    var label: String {
        switch self {
        case .configure: return "配置多段 IK"
        case .key: return "写入 IK 关键帧"
        case .retarget: return "切换 IK 目标"
        case .liveTargets: return "设置实时 IK 牵引"
        case .addHandle: return "新建并切换 IK 目标"
        case .remove: return "移除 IK 关键帧"
        case .detach: return "解除多段 IK"
        case .parent: return "切换骨骼父级"
        case .removeParent: return "删除父级键"
        case .lock: return "切换跳过 IK"
        case .squashStretch: return "自动挤压拉伸"
        }
    }
}

extension AppModel {
    func applyParentBatch(_ changes:[IK.ParentChange]) throws {
        var next = project
        try IK.parentCuts(changes,at:currentTime,in:&next)
        try ProjectFile.validate(next)
        pause()
        if next != project { mutate(label:"同步切换骨骼父级",coalesce:0) { $0 = next } }
        if let first = changes.first { selectBone(first.boneID) }
    }

    func applyChainEdit(_ edit: ChainEdit) throws {
        var next = project
        let id: UUID
        switch edit {
        case let .configure(tip, length, target):
            try IK.configureChain(tipID: tip, count: length, targetID: target, at: currentTime, in: &next)
            id = tip
        case let .key(tip, position, influence, handle):
            try PoseKeys.prepareChain(tip,position:position != nil,at:currentTime,handleID:handle,in:&next)
            try IK.keyChain(tipID: tip, at: currentTime, position: position, influence: influence, handleID:handle,in:&next)
            id = tip
        case let .retarget(tip, handle):
            try IK.retargetChain(tipID: tip, at: currentTime, targetID: handle, in: &next)
            id = tip
        case let .liveTargets(tip,targets,fade):
            try IK.retargetChain(tipID:tip,at:currentTime,targets:targets,fade:fade,in:&next)
            id = tip
        case let .addHandle(tip):
            try IK.addChainHandle(tipID: tip, at: currentTime, in: &next)
            id = tip
        case let .remove(tip, time, kind, handle):
            try IK.removeChainKey(tipID:tip,at:time,kind:kind,handleID:handle,in:&next)
            id = tip
        case let .detach(tip):
            try IK.clearChain(tipID: tip, in: &next)
            id = tip
        case let .parent(bone, parent):
            try IK.parentCut(boneID: bone, parentID: parent, at: currentTime, in: &next)
            id = bone
        case let .removeParent(bone, time):
            try IK.removeParentCut(boneID: bone, at: time, in: &next)
            id = bone
        case let .lock(bone, locked):
            try IK.lockJoint(boneID: bone, locked: locked, in: &next)
            id = bone
        case let .squashStretch(bone,strength):
            try next.setBoneSquashStretch(bone,strength:strength)
            try ProjectFile.validate(next)
            id = bone
        }
        try next.validateIKChains()
        pause()
        if next != project { mutate(label: edit.label, coalesce: 0) { $0 = next } }
        selectBone(id)
    }

    func dragChain(tip: UUID, position: Vec2, handle:UUID? = nil) {
        var next = project
        do {
            try PoseKeys.prepareChain(tip,position:true,at:currentTime,handleID:handle,in:&next)
            try IK.keyChain(tipID:tip,at:currentTime,position:position,influence:nil,handleID:handle,in:&next)
            if next != project { mutate(label: "拖动 IK 手柄") { $0 = next } }
        } catch {
            showToast(error.localizedDescription, error: true)
        }
    }
}
