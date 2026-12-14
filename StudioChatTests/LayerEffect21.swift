import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

extension StudioChatTests {
    #if ANIMUSE_CONTROLLER_HOST
    @MainActor static func layerEffect21(session:URLSession) async throws -> Set<String> {
        let before = total, initial = failures.count
        let p = LayerEffectFixture.source(), prompt = LayerEffectFixture.phrase
        let local = try await builtin(prompt,p), expected = try PlanParser.parse(LayerEffectFixture.wire)
        check(local.actions == expected.actions && expected.actions.count == 8,"L11 exact grouped commands")
        check(StudioToolScope.contracts["layer_fx"] != nil && StudioInventory.manifest(p).contains("layer_fx"),
              "L11 findable contract")
        for provider in [CloudProvider.openAI,.anthropic] {
            let model = CloudPlanner(baseURL:"https://example.invalid/effect21/v1",apiKey:"fixture",
                                     model:"fixture",provider:provider,session:session)
            let plan = try await model.plan(prompt:prompt,context:PlannerContext(project:p))
            check(plan.actions == expected.actions,"L11 mock \(provider) precise frames and offsets")
            let prep = await PreparedPlan.prepareForEditor(plan,project:p,at:0)
            check(prep.editedProject.map(LayerEffectFixture.verify) == true,"L11 mock four render tracks")
        }
        var altered = expected
        altered.actions[0].x = 0
        check(StudioActions.checkedModelPlan(altered,prompt:prompt).actions.isEmpty,"L11 altered offset refused")
        let badWire = LayerEffectFixture.wire.replacingOccurrences(of:"\"x\":-24,",with:"")
        check((try? PlanParser.parse(badWire)) == nil,"L11 require explicit zero-capable numeric fields")
        var invalid = expected
        invalid.actions[7].from = 30
        let rejected = await PreparedPlan.prepareForEditor(invalid,project:p,at:0)
        check(rejected.editedProject == nil && rejected.failure != nil,"L11 no partial project after last invalid frame")
        for bad in ["图层效果键 影 0帧 阴影 2 #FF0000 线性","图层效果键 光 2帧 发光 65 #22FF44 保持",
                    "图层效果键 边 0帧 描边 6 #123456 偏移2,3 线性","图层效果键 雾 10帧 模糊 4 #123456 线性"] {
            check(StudioPhrases.plan(bad)?.actions.isEmpty == true,"L11 reject malformed input: \(bad)")
        }
        let root = ProcessInfo.processInfo.environment["ANIMUSE_STAGE11_EVIDENCE"].map { URL(fileURLWithPath:$0,isDirectory:true) } ?? performanceFolder
        let folder = root?.appendingPathComponent("L11",isDirectory:true) ??
            FileManager.default.temporaryDirectory.appendingPathComponent("L11-"+UUID().uuidString)
        defer { if root == nil { try? FileManager.default.removeItem(at:folder) } }
        var acceptedTools = Set<String>()
        for chat in [true,false] {
            let vm = AppModel(); vm.project = p
            func send() async {
                if chat { await vm.sendChat(prompt) } else { await vm.generateAnimation(prompt,inChat:false) }
            }
            await send()
            guard let preview = vm.pendingStudioReview else { check(false,"L11 no preview \(vm.notices)"); continue }
            check(vm.project == p && !vm.history.canUndo && preview.summary.count == 8,"L11 staged only")
            vm.finishStudioReview(preview,apply:false)
            check(vm.project == p && !vm.history.canUndo,"L11 cancellation")
            await send()
            guard let review = vm.pendingStudioReview else { check(false,"L11 no review"); continue }
            vm.finishStudioReview(review,apply:true)
            let project = vm.project
            check(project == review.proposed && LayerEffectFixture.verify(project) &&
                  vm.lastStudioReceipt?.tools == expected.actions.map(\.preset) && vm.history.undoStack.count == 1,
                  "L11 exact accepted tracks in one transaction")
            let label = chat ? "Chat" : "Panel"
            let saved = try LayerEffectFixture.write(project,folder:folder,label:label)
            check(saved == project && LayerEffectFixture.verify(saved),"L11 editable reopen and frame readback")
            if let receipt = vm.lastStudioReceipt {
                acceptedTools.formUnion(receipt.tools)
                try Data(receipt.json.utf8).write(to:folder.appendingPathComponent(label + ".receipt.json"))
            }
            try prompt.write(to:folder.appendingPathComponent("命令.txt"),atomically:true,encoding:.utf8)
            if let query = StudioDiscovery.localPlan("检查图层效果")?.actions.first {
                let result = StudioDiscovery.answer(query,in:saved,at:0.5)
                check(result.contains("#FF8000") && result.contains("第 12 帧"),"L11 actual playhead readback")
            } else { check(false,"L11 inspection not found") }
            vm.undo()
            check(vm.project == p && !vm.history.canUndo,"L11 full undo")
        }
        let off = "图层效果键 影 12帧 阴影 关闭"
        let remove = "图层效果键 影 12帧 阴影 删除"
        if let close = StudioPhrases.plan(off), let erase = StudioPhrases.plan(remove) {
            check(StudioActions.checkedModelPlan(erase,prompt:off).actions.isEmpty,"L11 no silent erase")
            var draft = p
            for (i,action) in (close.actions + erase.actions).enumerated() {
                _ = StudioLayerEffect.key.apply(action,at:0,in:&draft)
                check((i == 0) == (draft != p),"L11 distinct switch and delete")
            }
            check(draft == p && close.actions.count == 1 && erase.actions.count == 1,"L11 delete last key restores unkeyed layer")
        } else { check(false,"L11 missing disable/delete path") }
        if failures.count == initial {
            print("PASS L11 AI: \(total-before) checks, eight reviewed keys via both controllers and two mock transports, local inspection, cancel, atomic undo and editable reopen.")
        }
        return failures.count == initial ? acceptedTools : []
    }
    #endif
}
