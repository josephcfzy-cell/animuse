import Foundation

/// A revision-bound proposal, never a request to re-run the model. The offscreen
/// preview and the eventual commit see the exact same project, IDs and keyframes.
struct StudioReview: Identifiable {
    let id = UUID()
    let original: Project
    let proposed: Project
    let epoch: UUID
    let revision: Int
    let request: String
    let at: Double
    let inChat: Bool
    let wasPlaying: Bool
    let plan: PlanSpec
    let report: ApplyReport

    static func request(_ raw: String) -> (prompt: String, preview: Bool) {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        for marker in ["预演：", "预演:", "预览：", "预览:", "preview:"] where trimmed.lowercased().hasPrefix(marker) {
            return (String(trimmed.dropFirst(marker.count)).trimmingCharacters(in: .whitespacesAndNewlines), true)
        }
        return (trimmed, false)
    }

    static func required(_ plan: PlanSpec, explicit: Bool, project: Project? = nil) -> Bool {
        if plan.actions.contains(where:{ $0.preset == "replay_layer_rotation" }) { return true }
        if plan.actions.contains(where:StudioPlaneTravel.isStop) { return true }
        if explicit || plan.actions.contains(where: { $0.preset == "cycle" || $0.preset == "autorig" || StudioWork.presets.contains($0.preset) }) { return true }
        // The original save_action command can also change shared action sources.
        // Never let a legacy planner silently change every use of a clip.
        guard let project, !project.actionInstanceList.isEmpty,
              plan.actions.contains(where: { $0.preset == "save_action" }) else { return false }
        let shared = Set(project.actionInstanceList.map(\.clipID))
        let names = Set(project.actionList.filter { shared.contains($0.id) }.map(\.name))
        return plan.actions.contains { $0.preset == "save_action" && names.contains($0.text.isEmpty ? "action" : $0.text) }
    }

    init?(_ prepared: PreparedPlan, original: Project, epoch: UUID, revision: Int, request: String,
          at: Double, inChat: Bool, wasPlaying: Bool) {
        guard prepared.effects.isEmpty, prepared.failure == nil, let candidate = prepared.editedProject,
              !prepared.report.items.isEmpty, prepared.report.items.count <= 8, (0...3600).contains(at),
              at <= 600 || (at <= original.duration && prepared.report.items.allSatisfy {
                  $0.action.preset == StudioVisemeTake.id || StudioRigHold.isHold($0.action) || StudioRegistry.supportsLongReel($0.action)
              }),
              let reconciled = try? candidate.reconcilingLiveRigEdit(from:original,
                  detaching:PreparedPlan.rigDetachTargets(prepared.scene,in:original)),
              (try? ProjectFile.validate(reconciled)) != nil else { return nil }
        if let stop = prepared.scene.actions.first(where:StudioPlaneTravel.isStop) {
            guard !prepared.scene.clearFirst, prepared.scene.actions == [stop],
                  prepared.report.items.map(\.action) == [stop],
                  StudioPlaneTravel.verifiesStop(stop,before:original,after:reconciled) else { return nil }
        }
        if let group = prepared.scene.actions.first(where:{ $0.preset == StudioRigGroupEdit.id }) {
            guard prepared.scene.actions == [group], StudioRigGroupEdit.verifies(group,before:original,after:reconciled) else { return nil }
        }
        if let held = prepared.scene.actions.first(where:StudioRigHold.isHold) {
            guard !prepared.scene.clearFirst, prepared.scene.actions == [held], StudioRigHold.command(request) == held,
                  prepared.report.items.count == 1, prepared.report.items[0].action == held,
                  let frame = Int(exactly:held.from), prepared.report.items[0].endTime == original.frameClock.seconds(frame),
                  candidate == reconciled else { return nil }
        }
        if let action = prepared.scene.actions.first(where:{ $0.preset == "track_motion" && !$0.side.isEmpty }) {
            // A live reference reconciliation cannot expand a selected bake
            // to other layers after the worker's initial readback.
            guard prepared.scene.actions == [action], prepared.report.items.map(\.action) == [action],
                  let selection = StudioProduction.trackingSelection(action),
                  selection.reseed == nil || StudioProduction.windowCommand(request) == action,
                  let layer = StudioActions.exactLayer(action.target,in:original),
                  MotionTracking.windowReadback(selection.window,targetID:layer.id,pair:action.moveX != 0,reseed:selection.reseed,
                                                before:original,after:reconciled) != nil else { return nil }
            if let reset = selection.reseed {
                guard let source = StudioActions.exactLayer(action.switchTo,in:original),
                      let mode = MotionTracking.Mode(rawValue:action.shape),
                      MotionTracking.matchesReseed(reset,sourceID:source.id,targetID:layer.id,
                                                   seed:Vec2(action.from,action.to),mode:mode,in:reconciled)
                else { return nil }
            }
        }
        self.original = original; self.proposed = reconciled
        self.epoch = epoch; self.revision = revision
        self.request = request; self.at = at
        self.inChat = inChat; self.wasPlaying = wasPlaying
        plan = prepared.scene; report = prepared.report
    }

    func matches(epoch: UUID, revision: Int) -> Bool {
        self.epoch == epoch && self.revision == revision
    }

    /// An unchanged time cursor isn't necessary for acceptance; an unchanged
    /// document is. Refuse stale results *before* touching undo/redo history.
    func accept(current: Project, time: Double, epoch: UUID, revision: Int,
                history: inout History) -> Project? {
        guard matches(epoch:epoch,revision:revision), current == original,
              let reconciled = try? proposed.reconcilingLiveRigEdit(from:current,
                  detaching:PreparedPlan.rigDetachTargets(plan,in:current)),
              reconciled == proposed, (try? ProjectFile.validate(reconciled)) != nil
        else { return nil }
        history.record(current: current, time: time, label: request, coalesce: 0)
        return proposed
    }

    var masterPictureRow: StudioMasterPicture.Row? {
        guard plan.actions.count == 1, let a = plan.actions.first, a.preset == StudioMasterPicture.id,
              let shot = Int(exactly:a.from) else { return nil }
        return StudioMasterPicture.Row(shot,in:proposed)
    }
    var masterSoundRow: StudioMasterPicture.Row? {
        guard plan.actions.count == 1, let a = plan.actions.first, a.preset == StudioMasterSoundTake.id,
              let shot = Int(exactly:a.from) else { return nil }
        return StudioMasterPicture.Row(shot,in:proposed)
    }
    var masterRollPair: (before:StudioMasterRoll.Boundary, after:StudioMasterRoll.Boundary)? {
        guard plan.actions.count == 1, let a = plan.actions.first, a.preset == StudioMasterRoll.id,
              let shot = Int(exactly:a.from), let before = StudioMasterRoll.Boundary(shot,in:original),
              let after = StudioMasterRoll.Boundary(shot,in:proposed) else { return nil }
        return (before,after)
    }
    var masterLiftRanges: [Range<Int>] {
        guard plan.actions.count == 1, let a = plan.actions.first, a.preset == StudioMasterLift.id,
              StudioMasterLift().valid(a) else { return [] }
        return StudioMasterLift.ranges(a) ?? []
    }
    var masterLiftRange: Range<Int>? { masterLiftRanges.first }
    var masterInsertedSpan: Range<Int>? {
        guard plan.actions.count == 1, let a = plan.actions.first, a.preset == StudioMasterInsertSpan.id,
              StudioMasterInsertSpan().valid(a) else { return nil }
        let start = Int(a.from)
        return start..<(start+Int(a.to)-Int(a.y)+1)
    }
    var masterRelocateRanges: (original:Range<Int>,destination:Range<Int>)? {
        guard plan.actions.count == 1, let a = plan.actions.first, a.preset == StudioMasterRelocate.id,
              StudioMasterRelocate().valid(a) else { return nil }
        let first = Int(a.from), last = Int(a.to), target = StudioMasterRelocate.target(first,last,Int(a.x))
        return (first..<(last+1),target..<(target+last-first+1))
    }
    var masterOverwriteRange: Range<Int>? {
        guard plan.actions.count == 1, let a = plan.actions.first, a.preset == StudioMasterOverwrite.id,
              StudioMasterOverwrite().valid(a) else { return nil }
        return Int(a.from)..<(Int(a.to)+1)
    }
    var masterExtractRange: Range<Int>? {
        guard plan.actions.count == 1, let a = plan.actions.first, a.preset == StudioMasterExtract.id,
              StudioMasterExtract().valid(a) else { return nil }
        return Int(a.from)..<(Int(a.to)+1)
    }
    var masterSlipRow: StudioMasterPicture.Row? {
        guard plan.actions.count == 1, let a = plan.actions.first, a.preset == StudioMasterSlip.id,
              let shot = Int(exactly:a.from) else { return nil }
        return StudioMasterPicture.Row(shot,in:proposed)
    }
    var masterSlideWindow: (before:StudioMasterSlide.Window, after:StudioMasterSlide.Window)? {
        guard plan.actions.count == 1, let a = plan.actions.first, a.preset == StudioMasterSlide.id,
              let shot = Int(exactly:a.from), let before = StudioMasterSlide.Window(shot,in:original),
              let after = StudioMasterSlide.Window(shot,in:proposed) else { return nil }
        return (before,after)
    }
    var initialTime: Double {
        if let stop = plan.actions.first, StudioPlaneTravel.isStop(stop), let frame = Int(exactly:stop.from) {
            return proposed.frameClock.seconds(frame)
        }
        // Both seams are unchanged. Show the largest keyed excursion.
        if let action = report.items.first?.action, action.preset == "replay_layer_rotation" {
            return action.value
        }
        // Scoped model framing verifies the destination. Open at that
        // endpoint rather than showing a half-complete pan and zoom.
        if request.hasPrefix("工具对话"), let item = report.items.last,
           item.action.preset == "camera_move", item.action.value > 0, item.endTime > at {
            return min(item.endTime,proposed.duration)
        }
        if let held = report.items.first, StudioRigHold.isHold(held.action) { return held.endTime }
        if let lift = masterLiftRange { return proposed.frameClock.seconds(lift.lowerBound+(lift.count-1)/2) }
        if let inserted = masterInsertedSpan {
            return proposed.frameClock.seconds(inserted.lowerBound+(inserted.count-1)/2)
        }
        if let moved = masterRelocateRanges {
            return proposed.frameClock.seconds(moved.destination.lowerBound)
        }
        if let range = masterOverwriteRange {
            return proposed.frameClock.seconds(range.lowerBound+(range.count-1)/2)
        }
        if let range = masterExtractRange, let master = proposed.filmMaster {
            return master.frameClock.seconds(min(range.lowerBound,master.frames-1))
        }
        if let window = masterSlideWindow {
            return proposed.frameClock.seconds(min(window.before.middle.start,window.after.middle.start))
        }
        if let pair = masterRollPair {
            return proposed.frameClock.seconds(min(pair.before.right.start,pair.after.right.start))
        }
        if let row = masterPictureRow ?? masterSoundRow ?? masterSlipRow {
            return proposed.frameClock.seconds(row.start+row.cut.count/2)
        }
        if let a = report.items.last?.action, a.preset == StudioShotFraming.id, let n = Int(exactly:a.from),
           let shot = StudioShotFraming.Shot(n,in:proposed) {
            // Start on the changed end, not an unrelated playhead frame.
            return a.shape == "pull" ? shot.begin : shot.end
        }
        if let keyed = report.items.first(where: {
            $0.action.preset == StudioPerformance.shapeFill.rawValue && $0.action.shape == "key"
        }), let frame = Int(exactly:keyed.action.to), let time = VectorSolidFillEdit.keyTime(frame,in:proposed) {
            return time
        }
        if let anchored = report.items.last(where:{$0.action.preset == "point_key" && $0.action.hint == "frame"}),
           let frame = Int(exactly:anchored.action.value) {
            return max(0,min(proposed.duration,proposed.frameClock.seconds(frame)))
        }
        let item = report.items.last { $0.endTime > at } ?? report.items.last
        guard let item else { return min(at, proposed.duration) }
        if let t = StudioBatchEdit(rawValue:item.action.preset)?.previewTime(item.action,in:proposed) { return t }
        if ["point_bend","point_noise"].contains(item.action.preset) { return min(proposed.duration,item.action.to) }
        if item.action.preset == "point_snap", let t = try? CanvasSnap.frame(item.action.from,in:proposed) { return t }
        if ["group_composite","link_place","layer_snap","rig_path"].contains(item.action.preset) { return min(proposed.duration,max(0,item.action.from)) }
        if item.action.preset == "link_live_rig", ["paste_scalar_span","paste_relative_span"].contains(item.action.shape),
           let transfer = StudioWorkspace.rigSpan(item.action) {
            // Both seams match by design; review inside the changed interval.
            let span = transfer.span
            let left = proposed.frameClock.seconds(span.destination), right = proposed.frameClock.seconds(span.placedLast)
            return min(proposed.duration,left+(right-left)*0.5)
        }
        if item.action.preset == "link_live_rig", item.action.shape == "place" {
            return min(proposed.duration,max(0,item.action.from))
        }
        if let op = StudioWorkspace(rawValue:item.action.preset),
           op.hasRigScalarFrame || op.hasRigStepFrame || op.hasRigPointFrame,
           let frame = Int(exactly:item.action.from) {
            return min(proposed.duration,proposed.frameClock.seconds(frame))
        }
        // A master proposal describes a different clock. Never display its
        // index as seconds or pretend to be viewing an external snapshot.
        if let op = StudioEditorial(rawValue:item.action.preset), op.master {
            return min(at, proposed.duration)
        }
        if item.action.preset == "gait_bake" {
            return min(proposed.duration, proposed.frameClock.seconds(Int((item.action.from + item.action.to) / 2)))
        }
        if ["lip_patch","layer_fx",StudioVisemeTake.id].contains(item.action.preset) {
            return min(proposed.duration, proposed.frameClock.seconds(Int(item.action.from)))
        }
        if StudioInk(rawValue:item.action.preset) != nil, item.action.shape == "key" {
            return min(proposed.duration, max(0,item.action.moveX))
        }
        if let time = StudioActionEdit.preview(item.action,in:proposed) { return time }
        if item.action.preset == StudioActionEdit.placement.rawValue, item.action.shape == "remove",
           let time = StudioActionEdit.preview(item.action,in:original) { return time }
        if let time = StudioTimeline.previewTime(item.action,in:proposed) { return time }
        if let time = StudioSound.previewTime(item.action,in:proposed) { return time }
        if let time = StudioDynamics.previewTime(item.action,in:proposed) { return time }
        if let time = StudioCraft.previewTime(item.action,in:proposed) { return time }
        if ["rig_turn","rig_motion","lane_note","lane_range"].contains(item.action.preset) {
            return min(proposed.duration,max(0,(item.action.from + item.action.to) * 0.5))
        }
        if item.action.preset == "rig_cut_move" { return min(proposed.duration,item.action.to) }
        if item.action.preset == "rig_cut_delete" { return min(proposed.duration,item.action.from) }
        if ["review_note","x_sheet", "copy_sheet", "expose_drawing"].contains(item.action.preset) {
            let frame = item.action.preset == "copy_sheet" ? Double(item.action.switchTo) ?? 0 : item.action.from
            return min(proposed.duration, max(0, proposed.frameClock.seconds(Int(exactly:frame) ?? 0)))
        }
        if item.action.preset == "key_label" { return min(proposed.duration, item.action.from) }
        if item.action.preset == "track_motion" {
            let keys = StudioActions.layer(item.action.target,in:proposed)?.anim.x.keys ?? []
            let firstEstimate = keys.first(where:{ $0.editorialLabel == .orange })?.time
            if let reset = StudioProduction.trackingSelection(item.action)?.reseed {
                return proposed.frameClock.seconds(reset.frame)
            }
            if let window = StudioProduction.trackingWindow(item.action) {
                // A boundary key just outside the edit is not a measurement.
                let frame = window.first + (window.last-window.first+1)/2
                return firstEstimate ?? proposed.frameClock.seconds(frame)
            }
            let midpoint = ((keys.first?.time ?? 0) + item.endTime) * 0.5
            return max(0,min(proposed.duration,firstEstimate ?? midpoint))
        }
        let begin = at + item.action.start
        let t = item.endTime > begin ? (begin + item.endTime) / 2 : item.endTime
        return max(0, min(proposed.duration, t))
    }

    var summary: [String] {
        report.items.map { item in
            let a = item.action
            if a.preset == "replay_layer_rotation" { return "跨层复用旋转表演\n" + item.status }
            if StudioRigHold.isHold(a) { return "复制动作定格\n" + item.status }
            // Exact finite rows and their source clip must remain visible.
            // The generic summary truncation hides most of a timed cue list.
            if a.preset == StudioVisemeTake.id {
                return "干声口型 · \(StudioDiscovery.label(a.target))\n" + item.status
            }
            let label: String
            switch (a.preset, a.shape) {
            case (StudioDirector.pin.rawValue, "move"): label = "移动针骨"
            case (StudioDirector.pin.rawValue, "radius"): label = "调整针骨范围"
            case (StudioDirector.pin.rawValue, "center"): label = "重设针骨中心"
            default: label = ChatPlanner.labels[a.preset] ?? a.preset
            }
            let target = a.target.isEmpty ? "" : " · " + String(a.target.prefix(80))
            let global = StudioProduction.edits + ["audio_clip", "comp_save", "comp_apply", "comp_restore", "cel_layer", "cel_move"]
            let timing: String
            if a.preset == "cycle" {
                let from = a.shape == "range" ? a.from : at + a.start
                let to = a.shape == "range" ? a.to : from + a.duration
                timing = a.shape == "whole" ? "" : String(format:" · %.3f–%.3f 秒",from,to)
            } else {
                timing = global.contains(a.preset) && !StudioProfessional.timed(a) && !(a.preset == "liquid_move" && ["key","radius","removeRadius"].contains(a.shape)) ? "" : String(format: " · %.3f 秒", at + a.start)
            }
            return "\(label)\(target)\(timing)\n\(StudioWork.detail(a, fallback: item.status))"
        }
    }
}
