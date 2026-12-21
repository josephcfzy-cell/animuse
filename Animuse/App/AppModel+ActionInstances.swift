import Foundation

/// Does not depend on SwiftUI. Each action edit will either commit exactly once
/// through the normal undo path or leave project, playback and history untouched.
enum ActionPlacementEdit {
    case capture(name: String, from: Double, to: Double)
    case refresh(id: UUID, from: Double, to: Double)
    case place(clip: UUID, name: String, start: Double, duration: Double, weight: Double, repeats: Int)
    case update(id: UUID, name: String, start: Double, duration: Double, weight: Double, repeats: Int)
    case sourceKey(clip: UUID, row: TimelineChannel, key: Keyframe)
    case editTrack(clip: UUID, row: TimelineChannel, edit: SourceActionEdit)
    case isolate(id: UUID, name: String)
    case mute(UUID)
    case move(id: UUID, offset: Int)
    case remove(UUID)
    case deleteSource(UUID)
    case copy(clip: UUID, at: Double)

    var title: String {
        switch self {
        case .capture: return "保存动作"
        case .refresh: return "更新源动作"
        case .place: return "添加动作引用"
        case .update: return "修改动作引用"
        case .sourceKey: return "编辑源动作关键帧"
        case .editTrack: return "编辑源动作通道"
        case .isolate: return "独立动作引用"
        case .mute: return "切换动作引用"
        case .move: return "调整动作顺序"
        case .remove: return "移除动作引用"
        case .deleteSource: return "删除源动作"
        case .copy: return "复制动作关键帧"
        }
    }
}

extension AppModel {
    func applyActionPlacement(_ change: ActionPlacementEdit) throws {
        var next = project
        var goTo: Double?
        func index(_ id: UUID) throws -> Int {
            guard let i = next.actionInstanceList.firstIndex(where: { $0.id == id }) else { throw ActionInstanceError.missing }
            return i
        }
        func extendIfNeeded(_ end: Double) throws {
            guard end.isFinite, end <= max(next.duration, 600) else { throw ActionInstanceError.invalidRange }
            next.duration = max(next.duration, end)
        }
        switch change {
        case let .capture(name, from, to):
            let title = name.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !title.isEmpty, title.count <= 64, title.utf8.count <= 512,
                  title.rangeOfCharacter(from: .controlCharacters) == nil else { throw ActionInstanceError.invalidName }
            guard from >= 0, to <= next.duration, to.isFinite, to - from >= 1e-6 else { throw ActionInstanceError.invalidRange }
            let clip = try ActionLibrary.capture(next, name: title, from: from, to: to)
            guard clip.hasTargets(in: next) else { throw ActionInstanceError.empty }
            try next.storeAction(clip)
        case let .refresh(id, from, to):
            try next.updateActionSource(id: id, from: from, to: to)
        case let .sourceKey(clip, row, key):
            guard var c = next.actionList.first(where: { $0.id == clip }) else { throw ActionInstanceError.missing }
            try c.editSourceKey(row: row, key: key, in: next)
            try next.replaceActionSource(c)
        case let .editTrack(clip, row, edit):
            try next.editActionTrack(clip, row: row, edit: edit)
        case let .isolate(id, name):
            try next.isolateActionInstance(id: id, name: name)
        case let .place(clip, name, start, span, weight, repeats):
            try next.linkAction(clipID: clip, name: name, start: start, duration: span, weight: weight, repeats: repeats)
            try extendIfNeeded(start + span)
            goTo = start
        case let .update(id, name, start, span, weight, repeats):
            try next.updateActionInstance(id: id, name: name, start: start, duration: span, weight: weight, repeats: repeats)
            try extendIfNeeded(start + span)
            goTo = start
        case let .mute(id):
            let i = try index(id)
            try next.setActionInstanceMuted(id:id,muted:!next.actionInstanceList[i].muted)
        case let .move(id, delta):
            let i = try index(id)
            guard (delta == 1 || delta == -1), next.actionInstanceList.indices.contains(i + delta) else {
                throw ActionInstanceError.invalid
            }
            next.actionInstances?.swapAt(i, i + delta)
        case let .remove(id):
            try next.removeActionInstance(id: id)
        case let .deleteSource(id):
            try next.deleteActionSource(id: id)
        case let .copy(clip, start):
            guard let source = next.actionList.first(where: { $0.id == clip }) else { throw ActionInstanceError.missing }
            guard source.hasTargets(in: next), start >= 0 else { throw ActionInstanceError.empty }
            try extendIfNeeded(start + source.duration)
            try ActionLibrary.copyKeys(source, to: &next, at: start)
        }
        try next.validateActionInstances()
        if next != project {
            pause()
            mutate(label: change.title, coalesce: 0) { $0 = next }
        }
        if let goTo { scrub(to: goTo) }
    }
}
