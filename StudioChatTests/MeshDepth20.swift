import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

#if ANIMUSE_CONTROLLER_HOST
extension StudioChatTests {
    @MainActor static func meshDepth20(session:URLSession) async throws {
        let initial = total, failed = failures.count
        let (base,id) = try MeshDepthFixture.stage()
        let prompt = MeshDepthFixture.prompt
        let expected = try PlanParser.parse(MeshDepthFixture.wire)
        let local = try await builtin(prompt,base)
        let context = PlannerContext(project:base)
        check(local.actions == expected.actions,"C06 exact focus key and mesh sampling")
        let brief = StudioDeviceBrief.make(prompt:prompt,context:context)
        check(brief?.instructions.contains("projectdof") == true &&
              brief?.instructions.contains("rack_focus:") == true,"C06 on-device contracts")
        for provider in [CloudProvider.openAI,.anthropic] {
            let model = CloudPlanner(baseURL:"https://example.invalid/depth20/v1",apiKey:"fixture",
                                     model:"fixture",provider:provider,session:session)
            let plan = try await model.plan(prompt:prompt,context:context)
            check(plan.actions == expected.actions,"C06 fixture transport \(provider)")
            for bad in ["只调整模型亮度", "三维投影 双灯 网格景深 关闭", "三维投影 其他 网格景深 开启",
                        "不要三维投影 双灯 网格景深 开启"] {
                let refused = try await model.plan(prompt:bad,context:context)
                check(refused.actions.isEmpty,"C06 invented snapshot refused \(provider) \(bad)")
            }
        }

        var changedPlan = expected
        changedPlan.actions.reverse()
        check(StudioActions.checkedModelPlan(changedPlan,prompt:prompt).actions.isEmpty,"C06 sampling order protected")
        changedPlan = expected; changedPlan.actions.removeLast()
        check(StudioActions.checkedModelPlan(changedPlan,prompt:prompt).actions.isEmpty,"C06 dropped projection refused")
        var authored = base
        MeshDepthFixture.focus(&authored)
        try MeshStage.change(id:id,channel:"projectdof",value:1,in:&authored)
        let proof = performanceFolder?.appendingPathComponent("C06-Depth",isDirectory:true) ??
            FileManager.default.temporaryDirectory.appendingPathComponent("C06-"+UUID().uuidString)
        defer { if performanceFolder == nil { try? FileManager.default.removeItem(at:proof) } }
        for chat in [true,false] {
            let vm = AppModel(); vm.project = base
            func send() async {
                if chat { await vm.sendChat(prompt) }
                else { await vm.generateAnimation(prompt,inChat:false) }
            }
            await send()
            guard let preview = vm.pendingStudioReview else {
                check(false,"C06 no preview \(vm.notices)"); continue
            }
            check(vm.project == base && !vm.history.canUndo && preview.summary.count == 2,
                  "C06 comparison is not a mutation")
            vm.finishStudioReview(preview,apply:true)
            guard let receipt = vm.lastStudioReceipt else { check(false,"C06 missing receipt"); continue }
            let result = vm.project
            check(receipt.tools == ["rack_focus","mesh_adjust"] && vm.history.undoStack.count == 1 &&
                  vm.lookupCount == 0 && vm.exportRequests.isEmpty,"C06 one transaction, no unrequested effects")
            check(result.layer(id)?.meshStage == authored.layer(id)?.meshStage &&
                  result.layer(id)?.childIDs == base.layer(id)?.childIDs &&
                  result.assets.map(\.pngBase64) == authored.assets.map(\.pngBase64),
                  "C06 native and AI sampled pixels identical")
            let stem = chat ? "Chat" : "Panel"
            let reopened = try ProjectCameraFixture.write(result,to:proof,name:stem)
            let focus = reopened.camera.multiplane?.focus.keys.map(\.value)
            check(reopened == result && focus == [7,13] && reopened.layer(id)?.meshStage?.projectPupil == true,
                  "C06 reopened focus curve and pupil")
            let inspection = try await builtin("检查三维投影",reopened)
            check(inspection.actions.first.map { StudioDiscovery.answer($0,in:reopened).contains("网格景深已取样") } == true,
                  "C06 snapshot status readback")
            if performanceFolder != nil {
                try Data(receipt.json.utf8).write(to:proof.appendingPathComponent(stem+".receipt.json"))
                try Data(prompt.utf8).write(to:proof.appendingPathComponent("命令.txt"))
            }
            var history = vm.history
            check(history.undo(current:result,time:0)?.0 == base && history.redo(current:base,time:0)?.0 == reopened,
                  "C06 exact focus keys, frame data and IDs restored")
        }
        if failures.count == failed {
            print("PASS C06 \(total-initial) controller checks; mesh finite-pupil snapshot via chat + advanced, matching native pixels, archive/history, two fixture transports.")
        }
    }
}
#endif
