#if ANIMUSE_CONTROLLER_HOST
import Foundation

extension StudioChatTests {
    @MainActor static func pictureNotesProof(_ project:Project, report:PictureQC.Report, destination:URL?) async throws {
        let entered=total, errors=failures.count
        let phrase="将审片结果标记到时间轴"
        let scan="像素审片 0到47帧 切点12,36"
        var p=project
        p.markers=(p.markers ?? [])+[Marker(time:p.frameClock.seconds(24),name:"用户：保留这格",colorHex:"#445566")]
        let vm=AppModel()
        vm.project=p; vm.plannerKind = .cloud; vm.cloudAPIKey="fixture"
        let expected=StudioPictureQC.localPlan(phrase)
        check(expected?.actions == [PictureQCNotes.command] && StudioDiscovery.valid(PictureQCNotes.command),"QC marks local command")
        var injected=PlanSpec(); injected.actions=[PictureQCNotes.command]
        check(StudioActions.checkedModelPlan(injected,prompt:"把画面改亮").actions.isEmpty,"QC marks no forged provider permission")
        await vm.sendChat(phrase)
        check(vm.pendingStudioHandoff == nil && vm.project == p,"QC marks requires current result")
        await vm.sendChat("不要将审片结果标记到时间轴")
        await vm.sendChat(phrase+"；导出视频")
        check(vm.pendingStudioHandoff == nil && vm.lookupCount == 0 && vm.exportRequests.isEmpty,"QC marks negative and compound inert")
        await vm.sendChat(scan)
        guard let scanTicket=vm.pendingStudioHandoff else { check(false,"QC marks fresh scan"); return }
        _ = try await vm.measurePicture(scanTicket) { snapshot,w in
            check(snapshot == p && report.window == w,"QC marks inherited actual frame report")
            return report
        }
        let inline=try vm.preparePictureNotes(from:scanTicket)
        check(inline.frames.contains(24) && inline.frames.contains(26) && inline.before == p.markersList && vm.project == p,
              "QC marks inline preview includes measured flash + black")
        vm.finishStudioHandoff(scanTicket,confirm:false)
        await vm.sendChat(phrase)
        guard let stopped=vm.pendingStudioHandoff,case .pictureNotes(let cancelDraft)=stopped.kind else {
            check(false,"QC marks chat approval");return
        }
        check(cancelDraft.frames==inline.frames && vm.project==p && !vm.history.canUndo,"QC marks preview no write")
        vm.finishStudioHandoff(stopped,confirm:false)
        vm.finishStudioHandoff(stopped,confirm:true)
        check(vm.project==p && !vm.history.canUndo,"QC marks cancel and replay")
        await vm.sendChat(phrase)
        guard let refused=vm.pendingStudioHandoff else { check(false,"QC marks file refusal gate");return }
        vm.finishStudioHandoff(refused,confirm:true,selectedFile:URL(fileURLWithPath:"/tmp/not-opened"))
        check(vm.project==p && !vm.history.canUndo,"QC marks no file input")
        await vm.sendChat(phrase)
        guard let stale=vm.pendingStudioHandoff else { check(false,"QC marks stale gate");return }
        vm.changed()
        vm.finishStudioHandoff(stale,confirm:true)
        check(vm.project==p && !vm.history.canUndo,"QC marks stale approval refused")
        await vm.sendChat(scan)
        guard let refreshed=vm.pendingStudioHandoff else { check(false,"QC marks rescan");return }
        _ = try await vm.measurePicture(refreshed) { _,_ in report }
        vm.finishStudioHandoff(refreshed,confirm:false)
        await vm.generateAnimation(phrase,inChat:false)
        guard let ok=vm.pendingStudioHandoff,case .pictureNotes(let draft)=ok.kind else {
            check(false,"QC marks advanced gate");return
        }
        vm.finishStudioHandoff(ok,confirm:true)
        vm.finishStudioHandoff(ok,confirm:true)
        let stamped=vm.project
        var after=p; after.markers=p.markersList+draft.additions
        check(stamped==after && vm.history.undoStack.count==1 && vm.currentPictureReport == nil,
              "QC marks one atomic undo; only marks changed")
        check(draft.additions.allSatisfy { $0.name.hasPrefix(ReviewDraftNote.prefix) } &&
              stamped.markersList.prefix(p.markersList.count).elementsEqual(p.markersList) &&
              Set(draft.frames).count==draft.additions.count &&
              draft.frames==draft.frames.sorted(),"QC human notes, cuts, and stable order")
        let original=HTMExport.encode(project:p,audio:nil,options:.init(fps:p.fps))
        let stampedPage=HTMExport.encode(project:stamped,audio:nil,options:.init(fps:p.fps))
        check(original==stampedPage,"QC notes don't alter actual playback")
        if let dir=destination {
            let out=dir.appendingPathComponent("QCNotes",isDirectory:true)
            try FileManager.default.createDirectory(at:out,withIntermediateDirectories:true)
            let file=out.appendingPathComponent("Review-Marked.animuse-pack")
            try ProjectPack.save(stamped,audioURL:nil,to:file)
            check(try ProjectPack.load(Data(contentsOf:file)).0==stamped,"QC notes project package preserves exact edits")
            try Data(stampedPage.utf8).write(to:out.appendingPathComponent("Review-Marked.html"))
            let records:[[String:Any]]=zip(draft.frames,draft.additions).map { f, m in
                ["frame":f,"time":m.time,"label":m.name]
            }
            try JSONSerialization.data(withJSONObject:records,options:[.prettyPrinted,.sortedKeys]).write(to:out.appendingPathComponent("Review-Marks.json"))
            try ProjectPack.save(p,audioURL:nil,to:out.appendingPathComponent("Review-Input.animuse-pack"))
        }
        await vm.sendChat(scan)
        if let repeatScan=vm.pendingStudioHandoff {
            _ = try await vm.measurePicture(repeatScan) { _,_ in report }
            vm.finishStudioHandoff(repeatScan,confirm:false)
            await vm.sendChat(phrase)
            check(vm.pendingStudioHandoff == nil && vm.project == stamped && vm.history.undoStack.count == 1,
                  "QC repeated scan does not duplicate existing marks")
        } else { check(false,"QC repeated scan") }
        vm.undo()
        check(vm.project==p && !vm.history.canUndo,"QC one undo restores exact original")
        await vm.sendChat(scan)
        if let inlineAgain=vm.pendingStudioHandoff {
            _ = try await vm.measurePicture(inlineAgain) { _,_ in report }
            let preview=try vm.preparePictureNotes(from:inlineAgain)
            try vm.applyPictureNotes(preview,from:inlineAgain)
            check(vm.pendingStudioHandoff==nil && vm.project.markersList.count==stamped.markersList.count,
                  "QC same engine through native sheet")
        } else { check(false,"QC inline native preview") }
        if failures.count==errors {
            print("PASS A08 review bookmarks: \(total-entered) checks, actual report -> chat + advanced + in-sheet -> cancel/stale/undo, same-frame marks preserved, \(draft.frames.count) bookmarks, package reopened and HTML bytes unchanged.")
        }
    }
}
#endif
