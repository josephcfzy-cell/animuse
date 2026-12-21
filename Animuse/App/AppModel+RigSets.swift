import Foundation

/// Shared by the sheet and the inline angle menus. Every command is one undo step;
/// validation errors leave selection, playback and history untouched.
enum RigEdit {
    case configure(id: UUID?, name: String, roots: [UUID], initial: UUID)
    case duplicate(root: UUID, name: String, groupName: String)
    case duplicateHeld(root: UUID, name: String, groupName: String)
    case set(group: UUID, root: UUID)
    case expose(group: UUID, root: UUID)
    case facing(group: UUID, root: UUID, value: RigFacing?)
    case move(group: UUID, cut: UUID)
    case deleteCut(group: UUID, time: Double)
    case dissolve(group: UUID)

    var label: String {
        switch self {
        case .configure(let id, _, _, _): return id == nil ? "建立角度组" : "编辑角度组"
        case .duplicate: return "复制骨架为新角度"
        case .duplicateHeld: return "复制动作定格"
        case .set: return "切换骨架"
        case .expose: return "切换角度及其上级"
        case .facing: return "设置原稿朝向"
        case .move: return "移动角度切换点"
        case .deleteCut: return "删除角度切换点"
        case .dissolve: return "解散角度组"
        }
    }
}

extension AppModel {
    func applyRigEdit(_ edit: RigEdit) throws {
        var next = project
        var groupID: UUID?
        var snapped: Double?
        var select: UUID?
        switch edit {
        case let .configure(id, name, roots, initial):
            if let id {
                try next.editRigSet(id: id, name: name, roots: roots, initial: initial)
                groupID = id
            } else {
                let newID = try next.addRigSet(name: name, roots: roots)
                if initial != roots.first {
                    try next.editRigSet(id: newID, name: name, roots: roots, initial: initial)
                }
                groupID = newID
            }
        case let .duplicate(root, name, groupName):
            select = try next.duplicateRigAngle(rootID: root, name: name, groupName: groupName, at: currentTime)
            snapped = try next.rigTime(currentTime)
        case let .duplicateHeld(root, name, groupName):
            let held = try next.duplicateHeldRigAngle(rootID:root,name:name,groupName:groupName,at:currentTime)
            select = held.root
            snapped = held.time
        case let .set(group, root):
            try next.switchRig(id: group, rootID: root, at: currentTime)
            snapped = try next.rigTime(currentTime)
            groupID = group
        case let .expose(group, root):
            try next.selectRigPath(group: group, root: root, at: currentTime)
            snapped = try next.rigTime(currentTime)
            groupID = group
        case let .facing(group, root, value):
            try next.setRigFacing(group: group, root: root, facing: value)
        case let .move(group, cut):
            try next.moveRigSwitch(id: group, keyID: cut, to: currentTime)
            snapped = try next.rigTime(currentTime)
            groupID = group
        case let .deleteCut(group, time):
            try next.removeRigSwitch(id: group, at: time)
            groupID = group
        case let .dissolve(group):
            try next.removeRigSet(id: group)
        }
        try next.validateRigSets()
        if let groupID, let group = next.rigSetList.first(where: { $0.id == groupID }) {
            select = group.activeRoot(at: snapped ?? currentTime)
        }
        pause()
        if next != project {
            mutate(label: edit.label, coalesce: 0) { $0 = next }
        }
        if let snapped { scrub(to: snapped) }
        if let select { selectBone(select) }
    }
}

/// Compute a reviewed value outside the UI thread. Neither stale data nor a
/// cancelled analysis can overwrite the currently edited project.
struct RigTravelReview {
    let source: Project
    let result: Project
    let first: Double
    let groupID: UUID
    let added: [RigCut]

    init(project: Project, group: UUID, driver: UUID, first: Double, last: Double,
         threshold: Double) throws {
        var draft = project
        _ = try draft.followRigMotion(group: group, driver: driver, from: first, to: last, threshold: threshold)
        guard let prior = project.rigSetList.first(where: { $0.id == group }),
              let updated = draft.rigSetList.first(where: { $0.id == group }) else { throw RigSetError.missing }
        let old = Set(prior.switches.map(\.id))
        self.first = try draft.rigTime(first)
        self.groupID = group
        self.source = project
        self.result = draft
        self.added = updated.switches.filter { !old.contains($0.id) }
    }

    struct Stale: LocalizedError {
        var errorDescription: String? { "工程已改变，请重新检查移动方向。" }
    }
}

extension AppModel {
    func commitRigTravel(_ review: RigTravelReview) throws {
        guard project == review.source else { throw RigTravelReview.Stale() }
        guard !review.added.isEmpty, let first = review.added.first else { return }
        pause()
        mutate(label: "按移动方向切换造型", coalesce: 0) { $0 = review.result }
        scrub(to: first.time)
        selectBone(first.rootID)
    }
}
