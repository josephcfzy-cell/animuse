import Foundation

#if ANIMUSE_CONTROLLER_HOST
extension StudioChatTests {
    @MainActor static func stereoMesh26() async throws {
        let before = total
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
        check(vm.chatMessages.last?.text.contains("按各眼重投影") == true,"actual Chat exposes saved mesh route")
        await vm.sendChat("打开立体输出")
        guard let gate = vm.pendingStudioHandoff, case .tool(.stereo) = gate.kind else {
            check(false,"stereo chat does not reach the native stereo monitor")
            return
        }
        vm.finishStudioHandoff(gate,confirm:false)
        check(vm.project == authored && vm.exportRequests.isEmpty && vm.lookupCount == 0,"no unsolicited media/export/network")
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
        print("PASS C10 \(total-before) active Chat composer/review/panel/reopen/undo checks for dual-eye mesh.")
    }
}
#endif
