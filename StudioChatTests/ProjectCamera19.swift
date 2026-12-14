import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

#if ANIMUSE_CONTROLLER_HOST
extension StudioChatTests {
    @MainActor static func projectCamera19(session:URLSession) async throws {
        let initial = total, failed = failures.count
        let (base,id) = try ProjectCameraFixture.stage()
        let prompt = ProjectCameraFixture.prompt
        let expected = try PlanParser.parse(ProjectCameraFixture.wire)
        let local = try await builtin(prompt,base)
        let context = PlannerContext(project:base)
        check(local.actions == expected.actions,"C02 exact camera key and mesh sampling")
        let brief = StudioDeviceBrief.make(prompt:prompt,context:context)
        check(brief?.instructions.contains("projectcamera") == true &&
              brief?.instructions.contains("camera3d:") == true,"C02 on-device contracts")
        for provider in [CloudProvider.openAI,.anthropic] {
            let model = CloudPlanner(baseURL:"https://example.invalid/project-camera19/v1",apiKey:"fixture",
                                     model:"fixture",provider:provider,session:session)
            let plan = try await model.plan(prompt:prompt,context:context)
            check(plan.actions == expected.actions,"C02 fixture transport \(provider)")
            for bad in ["只调整模型亮度", "三维投影 双星 工程镜头 0.26", "三维投影 其他 工程镜头 0.24",
                        "不要三维投影 双星 工程镜头 0.24"] {
                let refused = try await model.plan(prompt:bad,context:context)
                check(refused.actions.isEmpty,"C02 invented snapshot refused \(provider) \(bad)")
            }
        }

        var changedPlan = expected
        changedPlan.actions.reverse()
        check(StudioActions.checkedModelPlan(changedPlan,prompt:prompt).actions.isEmpty,"C02 sampling order protected")
        changedPlan = expected; changedPlan.actions.removeLast()
        check(StudioActions.checkedModelPlan(changedPlan,prompt:prompt).actions.isEmpty,"C02 dropped projection refused")
        var authored = base
        try ProjectCameraFixture.completeOrbit(&authored)
        try MeshStage.change(id:id,channel:"projectcamera",value:0.24,in:&authored)
        let proof = performanceFolder?.appendingPathComponent("C02-Camera",isDirectory:true) ??
            FileManager.default.temporaryDirectory.appendingPathComponent("C02-"+UUID().uuidString)
        defer { if performanceFolder == nil { try? FileManager.default.removeItem(at:proof) } }
        for chat in [true,false] {
            let vm = AppModel(); vm.project = base
            func send() async {
                if chat { await vm.sendChat(prompt) }
                else { await vm.generateAnimation(prompt,inChat:false) }
            }
            await send()
            guard let preview = vm.pendingStudioReview else {
                check(false,"C02 no preview \(vm.notices)"); continue
            }
            check(vm.project == base && !vm.history.canUndo && preview.summary.count == 2,
                  "C02 comparison is not a mutation")
            vm.finishStudioReview(preview,apply:false)
            check(vm.project == base && !vm.history.canUndo && vm.pendingStudioReview == nil,"C02 cancel")
            await send()
            guard let stale = vm.pendingStudioReview else { check(false,"C02 missing stale draft"); continue }
            vm.revision += 1; vm.finishStudioReview(stale,apply:true)
            check(vm.project == base && vm.lastStudioReceipt == nil,"C02 stale camera sample refused")
            await send()
            guard let yes = vm.pendingStudioReview else { check(false,"C02 missing approval"); continue }
            vm.finishStudioReview(yes,apply:true)
            guard let receipt = vm.lastStudioReceipt else { check(false,"C02 missing receipt"); continue }
            let result = vm.project
            check(receipt.tools == ["camera3d","mesh_adjust"] && vm.history.undoStack.count == 1 &&
                  vm.lookupCount == 0 && vm.exportRequests.isEmpty,"C02 one transaction, no unrequested effects")
            check(result.layer(id)?.meshStage == authored.layer(id)?.meshStage &&
                  result.layer(id)?.childIDs == base.layer(id)?.childIDs &&
                  result.assets.map(\.pngBase64) == authored.assets.map(\.pngBase64),
                  "C02 native and AI sampled pixels identical")
            let stem = chat ? "Chat" : "Panel"
            let reopened = try ProjectCameraFixture.write(result,to:proof,name:stem)
            let sample = try ProjectCameraFixture.samples(reopened,id:id)
            check(reopened == result && sample.0 == 104 && sample.1 < 1e-8,"C02 editable archive projection")
            let inspection = try await builtin("检查三维投影",reopened)
            check(inspection.actions.first.map { StudioDiscovery.answer($0,in:reopened).contains("半径比 0.24") } == true,
                  "C02 snapshot status readback")
            if performanceFolder != nil {
                try Data(receipt.json.utf8).write(to:proof.appendingPathComponent(stem+".receipt.json"))
                try Data(prompt.utf8).write(to:proof.appendingPathComponent("命令.txt"))
            }
            var history = vm.history
            check(history.undo(current:result,time:0)?.0 == base && history.redo(current:base,time:0)?.0 == reopened,
                  "C02 exact camera keys, frame data and IDs restored")
        }
        if failures.count == failed {
            print("PASS C02 \(total-initial) controller checks; mesh project-camera snapshot via chat + advanced, matching native pixels, cancel/stale/archive/history, two fixture transports.")
        }
        try await stereoMesh26()
    }
}
#endif
