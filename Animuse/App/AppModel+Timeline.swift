import Foundation

extension AppModel {
    func setTimelinePreview(_ range:Project.PreviewRange?, loop:Bool) {
        guard range != project.previewRange || loop != project.loop else { return }
        var candidate = project
        do {
            try candidate.setPreviewRange(range)
            candidate.loop = loop
            pause()
            mutate(label:"预览区间与循环",coalesce:0) { $0 = candidate }
            if let area = candidate.previewTimes, currentTime < area.start || currentTime >= area.end {
                scrub(to:area.start)
            }
        } catch { showToast("预览区间应位于镜头内，且入点不晚于出点。",error:true) }
    }

    /// Apply the exact previewed native column transaction. Revalidate both
    /// document identity and affected key IDs before touching undo history.
    func commitTimelineColumns(original:Project, result:Project, report:TimelineEditing.ColumnReport,
                               at frame:Int, label:String) {
        guard project == original, original != result, report.changed > 0,
              let count = result.frameClock.count(seconds:result.duration), (0..<count).contains(frame),
              TimelineEditing.validSelection(report.selection,in:result) == report.selection,
              (try? ProjectFile.validate(result)) != nil else {
            showToast("工程或已选键发生变化，请重新预演。",error:true); return
        }
        pause()
        mutate(label:label,coalesce:0) { $0 = result }
        selectedKeys = report.selection
        scrub(to:result.frameClock.seconds(frame))
        showToast("\(label) · \(report.rows) 轨 / \(report.changed) 键")
    }

    func setTimelineClock(_ clock: FrameClock) {
        guard project.frameClock != clock else { return }
        var next = project
        do {
            try next.setFrameRate(numerator:clock.numerator,denominator:clock.denominator)
            pause()
            mutate(label:"时间轴帧率",coalesce:0) { $0 = next }
            showToast("已设为 " + clock.label + " fps，保留关键帧时间")
        } catch { showToast(error.localizedDescription,error:true) }
    }

    func setAutoFreezePoses(_ enabled: Bool) {
        guard enabled != (project.autoFreezePoses == true) else { return }
        pause()
        mutate(label:"自动冻结姿势",coalesce:0) { $0.autoFreezePoses = enabled ? true : nil }
        showToast(enabled ? "改一根骨骼时，同一角色的可编辑通道会一并打键" : "已关闭自动冻结，保留已有关键帧")
    }

    @discardableResult
    func writePose(_ changes: [PoseKeys.Change], at time: Double, label: String, coalesce: Double = 0.6) -> Bool {
        var candidate = project
        do {
            let report = try PoseKeys.write(changes,at:time,in:&candidate)
            guard candidate != project else { return true }
            // Coalesce motion events at the same pose, never adjacent frames.
            mutate(label:label,coalesce:min(coalesce,TimelineEditing.epsilon)) { $0 = candidate }
            if report.skipped > 0 && report.inserted > 0 { showToast(report.detail) }
            return true
        } catch { showToast(error.localizedDescription,error:true); return false }
    }

    func holdPose(_ id: UUID, frames: Project.PreviewRange) {
        var candidate = project
        do {
            let report = try PoseKeys.hold(id,frames:frames,in:&candidate)
            guard candidate != project else { showToast("该角色已定姿"); return }
            try ProjectFile.validate(candidate)
            pause()
            mutate(label:"区间定姿",coalesce:0) { $0 = candidate }
            scrub(to:candidate.frameClock.seconds(frames.first))
            showToast("已定姿 " + frames.label + " · " + report.detail)
        } catch { showToast(error.localizedDescription,error:true) }
    }

    /// These are independent editor commands. Do not merge consecutive presses
    /// merely because they happen to share a label and a playhead time.
    func freezeTimeline(_ scope: TimelineEditing.FreezeScope) {
        pause()
        var candidate = project
        let result = TimelineEditing.freeze(scope, at: currentTime, in: &candidate)
        if result.inserted > 0 {
            mutate(label: "记录姿势", coalesce: 0) { $0 = candidate }
        }
        selectedKeys = result.selection
        let summary = result.inserted > 0 ? "已记录 \(result.inserted) 个关键帧" :
            (result.selection.isEmpty ? "没有可记录的轨道" : "此处已有姿势关键帧")
        showToast(summary + (result.skipped == 0 ? "" : "，已跳过 \(result.skipped) 条受控或不适用轨道"))
    }

    func jumpTimeline(rows: [TimelineChannel], forward: Bool) {
        pause()
        guard let target = TimelineEditing.adjacentTime(in: project, rows: rows, at: currentTime, forward: forward) else {
            showToast(forward ? "当前筛选内没有下一关键帧" : "当前筛选内没有上一关键帧")
            return
        }
        scrub(to: target)
        selectedKeys = []
    }

    func selectTimelineColumn(rows: [TimelineChannel]) {
        pause()
        selectedKeys = TimelineEditing.column(in: project, rows: rows, at: currentTime)
        if selectedKeys.isEmpty { showToast("当前时刻没有关键帧") }
    }

    func moveTimelineKeys(by seconds: Double) {
        pause()
        var candidate = project
        switch TimelineEditing.move(selectedKeys, by: seconds, in: &candidate) {
        case .moved:
            let atPlayhead = selectedKeys.filter { ref in
                ref.row.track(in: project)?.keys.contains {
                    $0.id == ref.keyID && abs($0.time - currentTime) < TimelineEditing.epsilon
                } == true
            }
            let follow = atPlayhead.first { TimelineEditing.celTrack($0.row, in: project) } ?? atPlayhead.first
            let destination = follow.flatMap { ref in
                ref.row.track(in: candidate)?.keys.first(where: { $0.id == ref.keyID })?.time
            }
            mutate(label: "移动关键帧", coalesce: 0) { $0 = candidate }
            if let destination { scrub(to: destination) }
        case .outside: showToast("整组选帧会超出片长，未移动", error: true)
        case .collision: showToast("目标位置已有关键帧，未覆盖", error: true)
        case .missing: showToast("选帧已更改，请重新选择", error: true)
        case .protectedKey: showToast("画格轨的起点固定，其他曝光只能移动到完整画格。", error: true)
        case .unchanged: break
        }
    }

    func deleteTimelineKeys() {
        guard TimelineEditing.validSelection(selectedKeys,in:project) == selectedKeys,
              selectedKeys.allSatisfy({ TimelineEditing.canEdit($0.row,in:project) }) else {
            showToast("所选关键帧已改变或包含只读引用，未删除。",error:true); return
        }
        guard !selectedKeys.contains(where: { TimelineEditing.protectsFirstExposure($0, in: project) }) else {
            showToast("画格轨的第 0 帧不能删除。", error: true)
            return
        }
        let grouped = Dictionary(grouping: selectedKeys, by: \.row)
        guard !grouped.isEmpty else { return }
        pause()
        mutate(label: "删除关键帧", coalesce: 0) { project in
            for (row, refs) in grouped {
                row.edit(in: &project) { track in
                    for ref in refs { track.remove(id: ref.keyID) }
                }
            }
        }
        selectedKeys = []
    }

    func setTimelineEasing(_ easing: Easing) {
        guard selectedKeys.allSatisfy({ TimelineEditing.canEdit($0.row,in:project) }) else {
            showToast("已选轨道包含只读引用，未更改缓动。",error:true); return
        }
        let editable = selectedKeys.filter { $0.row.track(in: project)?.isDiscrete == false }
        let grouped = Dictionary(grouping: editable, by: \.row)
        guard !grouped.isEmpty else { return }
        pause()
        mutate(label: "批量缓动", coalesce: 0) { project in
            for (row, refs) in grouped {
                row.edit(in: &project) { track in
                    for ref in refs { track.update(id: ref.keyID, easing: easing) }
                }
            }
        }
    }

    /// The graph inspector edits a draft; commit one scalar or nothing. Reject
    /// stale bindings rather than updating a different key after undo/import.
    @discardableResult
    func commitTimelineValue(_ value: Double, ref: TimelineKey, original: Keyframe) -> Bool {
        guard value.isFinite, ref.row.valueRange.contains(value), TimelineEditing.canEdit(ref.row,in:project),
              let track = ref.row.track(in: project), !track.isDiscrete,
              track.keys.first(where: { $0.id == ref.keyID }) == original else {
            showToast("关键帧已改变或数值不适用，请重新选择", error: true)
            return false
        }
        if original.value != value {
            pause()
            if case .bone(let id,let prop) = ref.row, project.autoFreezePoses == true {
                return writePose([.init(id,prop,value)],at:original.time,label:"调整关键帧数值",coalesce:0)
            }
            mutate(label: "调整关键帧数值", coalesce: 0) { project in
                ref.row.edit(in: &project) { $0.update(id: ref.keyID, value: value) }
            }
        }
        return true
    }
}


extension AppModel {
    func setTimelineMute(_ paused: Bool, row: TimelineChannel) {
        var candidate = project
        do {
            guard try TimelineEditing.setMuted(paused, for: row, in: &candidate) else { return }
            pause()
            mutate(label: paused ? "静音动画通道" : "恢复动画通道", coalesce: 0) { $0 = candidate }
        } catch { showToast(error.localizedDescription, error: true) }
    }
    func labelTimelineKeys(_ label: Keyframe.EditorialLabel?) {
        var candidate = project
        do {
            guard try TimelineEditing.label(label, keys: selectedKeys, in: &candidate) else { return }
            pause()
            mutate(label: "标记关键帧颜色", coalesce: 0) { $0 = candidate }
        } catch { showToast(error.localizedDescription, error: true) }
    }
}
