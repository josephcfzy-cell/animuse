import Foundation

#if ANIMUSE_CONTROLLER_HOST
extension StudioChatTests {
    @MainActor static func stereoMesh26() async throws {
        let before = total, initialFailures = failures.count
        let (base,id) = try StereoMeshFixture.stage()
        let vm = AppModel()
        vm.project = base
        await vm.sendChat(StereoMeshFixture.stereoPrompt)
        guard let draft = vm.pendingStudioReview else {
            check(false,"stereo mesh settings missing review: \(vm.notices)")
            return
        }
        check(vm.project == base && !vm.history.canUndo,"stereo mesh command only previews")
        vm.finishStudioReview(draft,apply:false)
        check(vm.project == base && !vm.history.canUndo,"stereo mesh review cancels")
        await vm.sendChat(StereoMeshFixture.stereoPrompt)
        guard let accept = vm.pendingStudioReview else { check(false,"stereo settings missing second review"); return }
        vm.finishStudioReview(accept,apply:true)
        let authored = vm.project
        check(vm.lastStudioReceipt?.tools == ["stereo_set"] && vm.history.undoStack.count == 1 &&
              authored.camera.multiplane?.stereo?.baselineMM == 400,"one stereo camera edit")
        check(authored.assets == base.assets && authored.layers == base.layers && vm.exportRequests.isEmpty,
              "enabling stereo does not flatten or write an export")
        await vm.sendChat("检查立体相机")
        // The chat bubble announces a sheet. The readback itself is on
        // studioInspect.text; "完成" must release it before the next request.
        guard let inspection = vm.pendingStudioHandoff,
              case .inspection(let text) = inspection.kind else {
            check(false,"stereo inspection did not open a read-only sheet")
            return
        }
        check(text.contains("按各眼重投影") && text.contains("基线 400"),
              "inspection shows the saved stereo baseline and mesh projection route")
        let messageCount = vm.chatMessages.count
        await vm.sendChat("打开立体输出")
        check(vm.pendingStudioHandoff?.id == inspection.id && vm.chatMessages.count == messageCount,
              "an open read-only sheet cannot be replaced by a second command")
        vm.finishStudioHandoff(inspection,confirm:false)
        check(vm.pendingStudioHandoff == nil && vm.project == authored && vm.history.undoStack.count == 1,
              "dismissing inspection leaves the saved camera and history intact")
        await vm.sendChat("打开立体输出")
        guard let gate = vm.pendingStudioHandoff, case .tool(.stereo) = gate.kind else {
            check(false,"stereo chat does not reach the native stereo monitor")
            return
        }
        vm.finishStudioHandoff(gate,confirm:false)
        check(vm.project == authored && vm.exportRequests.isEmpty && vm.lookupCount == 0,"no unsolicited media/export/network")
        for prompt in ["检查双眼视差","inspect stereo disparity"] {
            await vm.sendChat(prompt)
            guard let card = vm.pendingStudioHandoff, case .inspection(let report) = card.kind else {
                check(false,"\(prompt) did not open stereo calibration")
                return
            }
            let expected = try StereoProbe(authored,at:vm.currentTime)
            check(report == expected.summary && report.contains("眼距 400.00") && report.contains("Δx"),
                  "read-only chat calibration uses both saved camera projections")
            vm.finishStudioHandoff(card,confirm:false)
        }
        check(vm.project == authored && vm.history.undoStack.count == 1 &&
              vm.exportRequests.isEmpty && vm.lookupCount == 0, "probing writes nothing and performs no lookup")
        await vm.sendChat(StereoMeshFixture.meshPrompt)
        guard let mesh = vm.pendingStudioReview else {
            check(false,"cannot author mesh with stereo enabled: \(vm.notices)")
            return
        }
        vm.finishStudioReview(mesh,apply:true)
        check(vm.lastStudioReceipt?.tools == ["mesh_adjust"] &&
              vm.project.layer(id)?.childIDs == base.layer(id)?.childIDs &&
              vm.project.layer(id)?.meshStage?.checksums != base.layer(id)?.meshStage?.checksums,"chat regenerates centre asset IDs as one undoable edit")
        let reloaded = try ProjectFile.decode(JSONEncoder().encode(vm.project))
        let a = try StereoMeshFrame(project:reloaded.stereoView(.left),time:0)
        let b = try StereoMeshFrame(project:reloaded.stereoView(.right),time:0)
        check(a.plates.count == 1 && b.plates.count == 1 && a.plates[0].rgba != b.plates[0].rgba,
              "authored chat project reopens both actual geometry samples")
        check(reloaded == vm.project,"pack stage serializes only authored content")
        await vm.sendChat("撤销")
        check(vm.project == authored,"undo exact project stereo alone")
        await vm.sendChat("撤销")
        check(vm.project == base,"undo original mesh and camera")
        guard failures.count == initialFailures else { return }
        print("PASS C10 \(total-before) active Chat composer/review/panel/reopen/undo checks for dual-eye mesh.")
    }
}
#endif
