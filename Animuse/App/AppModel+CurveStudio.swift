import Foundation

/// A transaction scoped to one editor document. Closing without Apply drops
/// every pending edit; Apply sends one snapshot to the normal undo stack.
struct CurveSession: Identifiable {
    struct State {
        var project: Project
        var lanes: [CurveStudio.Lane] = []
        var selected = Set<TimelineKey>()
        var scale = CurveDeck.Scale.normalized
        var name: String?
    }
    let id = UUID()
    let baseline: Project
    fileprivate let epoch: UUID
    fileprivate let revision: Int
    let available: [TimelineChannel]
    var state: State
    private var undoStack = [State]()
    private var redoStack = [State]()
    var canUndo: Bool { !undoStack.isEmpty }
    var canRedo: Bool { !redoStack.isEmpty }
    private(set) var status = ""

    init(project: Project, epoch: UUID, revision: Int, visible: [TimelineChannel],
         selected: Set<TimelineKey>, group: String?) {
        baseline = project
        self.epoch = epoch
        self.revision = revision
        available = CurveStudio.available(project)
        state = State(project: project)
        let chosen = Set(selected.map(\.row))
        if let saved = project.curveGroups?.first(where: { $0.name == group }) {
            load(saved)
        } else if chosen.isEmpty, let saved = project.curveGroups?.first {
            load(saved)
        } else {
            let live = Set(available)
            var rows = visible.filter { live.contains($0) && chosen.contains($0) }
            if rows.isEmpty { rows = Array(visible.filter(live.contains).prefix(4)) }
            if rows.isEmpty { rows = Array(available.prefix(4)) }
            state.lanes = rows.prefix(CurveDeck.trackLimit).enumerated().map { .init(row: $1, color: $0) }
            let restored = Set(state.lanes.map(\.row))
            let liveSelection = TimelineEditing.validSelection(selected, in: project)
            state.selected = liveSelection.filter { restored.contains($0.row) }
            if state.selected.count > CurveDeck.keyLimit { state.selected.removeAll() }
            if state.selected.count < selected.count { status = "超出本组范围的选帧未带入，原动画未修改。" }
        }
    }

    mutating func load(_ deck: CurveDeck) {
        let view = CurveStudio.restore(deck, in: state.project)
        state.name = deck.name
        state.lanes = view.lanes
        state.selected = view.selected
        state.scale = deck.scale
        status = view.lostTracks == 0 && view.lostKeys == 0 ? "已载入「\(deck.name)」" :
            "有 \(view.lostTracks) 条旧轨道、\(view.lostKeys) 个旧选帧不再可用。仅在明确更新本组时清除这些记录。"
    }

    mutating func toggle(_ row: TimelineChannel) throws {
        if let i = state.lanes.firstIndex(where: { $0.row == row }) {
            state.lanes.remove(at: i)
            state.selected = state.selected.filter { $0.row != row }
        } else {
            guard available.contains(row) else { throw CurveStudio.Problem.stale }
            guard state.lanes.count < CurveDeck.trackLimit else { throw CurveStudio.Problem.duplicate }
            let used = Set(state.lanes.map(\.color))
            let color = CurveStudio.palette.indices.first { !used.contains($0) } ?? 0
            state.lanes.append(.init(row: row, color: color))
        }
    }

    mutating func undo() {
        guard let previous = undoStack.popLast() else { return }
        redoStack.append(state); state = previous; status = "已撤销本次草稿修改"
    }
    mutating func redo() {
        guard let next = redoStack.popLast() else { return }
        undoStack.append(state); state = next; status = "已重做本次草稿修改"
    }

    private mutating func change(_ body: (inout State) throws -> String) throws {
        var next = state
        let message = try body(&next)
        if next.project != state.project {
            undoStack.append(state)
            if undoStack.count > 16 { undoStack.removeFirst() }
            redoStack.removeAll()
        }
        state = next; status = message
    }

    mutating func save(_ name: String) throws {
        try change { draft in
            try CurveStudio.save(name, lanes: draft.lanes, selected: draft.selected,
                                 scale: draft.scale, in: &draft.project)
            draft.name = name
            return "「\(name)」· 已暂存 \(draft.lanes.count) 轨、\(draft.selected.count) 个选帧，点应用写入工程"
        }
    }

    mutating func remove() throws {
        guard let name = state.name else { throw CurveStudio.Problem.missing }
        try change { draft in
            let result = try CurveStudio.remove(name, in: &draft.project)
            draft.name = nil
            return result
        }
    }

    mutating func edit(_ edit: CurveStudio.Edit) throws {
        try change { draft in
            try CurveStudio.edit(edit, selection: draft.selected, in: &draft.project).summary
        }
    }

    mutating func removeRedundantKeys() throws {
        try change { draft in
            let report = try CurveStudio.removeRedundantKeys(selection:draft.selected,in:&draft.project)
            draft.selected = TimelineEditing.validSelection(draft.selected,in:draft.project)
            return "已清理 \(report.tracks) 条轨道的 \(report.keys) 个冗余静止键"
        }
    }

    mutating func smoothValues(strength: Double) throws {
        try change { draft in
            let report = try CurveStudio.smoothValues(selection:draft.selected,strength:strength,in:&draft.project)
            return "已平滑 \(report.tracks) 条轨道的 \(report.keys) 个键" +
                (report.terminal == 0 ? "" : "，保留 \(report.terminal) 个首尾键")
        }
    }

    mutating func repairPlant(tip:UUID,reference:UUID? = nil,first:Int,last:Int,tolerance:Double) throws {
        try change { state in
            try CurveStudio.repairPlant(tipID:tip,referenceID:reference,first:first,last:last,tolerance:tolerance,in:&state.project).summary
        }
    }

    mutating func repairRotationTransition(_ ids:[UUID],first:Int,last:Int,cut:Int,maxStep:Double,maxDelta:Double,maxShift:Double) throws {
        try change { state in
            try CurveStudio.repairRotationTransition(ids,first:first,last:last,cut:cut,maxStep:maxStep,
                maxDelta:maxDelta,maxShift:maxShift,in:&state.project)
        }
    }

    mutating func repairTransition(root:UUID,first:Int,last:Int,cut:Int,maxCrossing:Double,maxVelocityDelta:Double,maxShift:Double,
                                   feet:[UUID] = [],contactTolerance:Double = 0) throws {
        try change { state in
            try CurveStudio.repairTransition(root:root,first:first,last:last,cut:cut,maxCrossing:maxCrossing,
                maxVelocityDelta:maxVelocityDelta,maxShift:maxShift,feet:feet,contactTolerance:contactTolerance,in:&state.project)
        }
    }

    mutating func repairSupport(center:UUID,left:UUID,right:UUID,schedule:CurveStudio.SupportSchedule,
                                floorY:Double,tolerance:Double,halfWidth:Double,maxShift:Double) throws {
        try change { state in
            try CurveStudio.repairSupport(center:center,left:left,right:right,schedule:schedule,floorY:floorY,
                tolerance:tolerance,halfWidth:halfWidth,maxShift:maxShift,in:&state.project)
        }
    }

    mutating func handoff(prop:UUID,giver:UUID,receiver:UUID,frame:Int,tolerance:Double) throws {
        try change { state in
            try CurveStudio.handoff(prop:prop,giver:giver,receiver:receiver,frame:frame,tolerance:tolerance,in:&state.project)
        }
    }

    mutating func repairDualGrip(_ firstTip:UUID,_ secondTip:UUID,reference:UUID,firstOffset:Vec2,secondOffset:Vec2,
                                 first:Int,last:Int,tolerance:Double) throws {
        try change { state in
            try CurveStudio.repairDualGrip(firstTip,secondTip,reference:reference,firstOffset:firstOffset,secondOffset:secondOffset,
                                           first:first,last:last,tolerance:tolerance,in:&state.project)
        }
    }

    mutating func stepFrames(from first: Int, to last: Int, step: Int, phase: Int) throws {
        try change { draft in
            draft.selected = try CurveStudio.holdFrames(draft.lanes.map(\.row),from:first,to:last,
                                                        step:step,phase:phase,in:&draft.project)
            if let name = draft.name {
                _ = try CurveStudio.save(name,lanes:draft.lanes,selected:draft.selected,
                                         scale:draft.scale,in:&draft.project)
            }
            return "已预演 \(draft.selected.count) 个留格键，点应用写入工程。"
        }
    }

    mutating func drag(_ delta: Vec2, plot: CurvePlot, snap: Bool) throws {
        try change { draft in
            try plot.drag(delta, snap: snap, selection: draft.selected, in: &draft.project).summary
        }
    }
}

extension AppModel {
    func startCurves(rows: [TimelineChannel], group: String?) -> CurveSession {
        pause()
        return CurveSession(project: project, epoch: documentEpoch, revision: revision, visible: rows,
                            selected: selectedKeys, group: group)
    }

    func commitCurves(_ session: CurveSession, visible rows: [TimelineChannel]) throws {
        guard session.epoch == documentEpoch, session.revision == revision, session.baseline == project else {
            throw CurveStudio.Problem.stale
        }
        let candidate = session.state.project
        try ProjectFile.validate(candidate)
        if project != candidate {
            pause()
            mutate(label: "多轨曲线", coalesce: 0) { $0 = candidate }
        }
        // No invisible selection may survive a switch back to a filtered
        // timeline: its ordinary delete button must never affect hidden rows.
        let visible = Set(rows)
        selectedKeys = TimelineEditing.validSelection(session.state.selected, in: candidate)
            .filter { visible.contains($0.row) }
    }
}
