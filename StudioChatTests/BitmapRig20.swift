import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

#if ANIMUSE_CONTROLLER_HOST
extension StudioChatTests {
    @MainActor static func bitmapRig20(session:URLSession) async throws {
        let initial = total, failed = failures.count
        let base = BitmapRigFixture.make(), prompt = BitmapRigFixture.prompt
        let expected = try PlanParser.parse(BitmapRigFixture.wire)
        let local = try await builtin(prompt,base)
        try BitmapRigFixture.exercise(check)
        check(local.actions == expected.actions,"R06 exact mixed binding command: "+local.reply)
        let native = AppModel(); native.project = base
        let layer = base.layers[0].id
        try native.editRigidBind(.smooth(layer:layer,bones:base.bones.map(\.id),time:0.5))
        let pin = try native.editLocalRig(.pin(layer:layer,name:"袖扣",center:Vec2(160,90),radius:56))[0]
        try native.editLocalRig(.resizePin(layer:layer,id:pin,radius:42))
        try native.editLocalRig(.movePin(id:pin,time:0.5,position:Vec2(160,90)))
        try native.editLocalRig(.movePin(id:pin,time:1,position:Vec2(160,112)))
        check(native.history.undoStack.count == 5,"R06 native history")
        let reference = native.project
        for wire in [CloudProvider.openAI,.anthropic] {
            let endpoint = CloudPlanner(baseURL:"https://example.invalid/stages-bitmap20/v1",apiKey:"fixture",model:"unit",provider:wire,session:session)
            let result = try await endpoint.plan(prompt:prompt,context:PlannerContext(project:base))
            let tx = await PreparedPlan.prepareForEditor(result,project:base,at:0)
            guard let edited = tx.editedProject else {
                check(false,"R06 provider fixture \(wire) \(tx.failure ?? result.reply)"); continue
            }
            let same = try BitmapRigFixture.same(edited,reference)
            check(result.actions == expected.actions && same,"R06 \(wire) fixture resolved to editor result")
            let wrong = try await endpoint.plan(prompt:prompt.replacingOccurrences(of:"肩,肘",with:"肘,肩"),context:PlannerContext(project:base))
            check(wrong.actions.isEmpty,"R06 reject unrequested bind order")
        }
        let destination = performanceFolder ?? ProcessInfo.processInfo.environment["ANIMUSE_DYNAMICS_EVIDENCE"].map { URL(fileURLWithPath:$0) }
        let proof = destination?.appendingPathComponent("R06",isDirectory:true) ??
            FileManager.default.temporaryDirectory.appendingPathComponent("rig20-"+UUID().uuidString)
        try FileManager.default.createDirectory(at:proof,withIntermediateDirectories:true)
        defer { if destination == nil { try? FileManager.default.removeItem(at:proof) } }
        _ = try BitmapRigFixture.save(base,"Before",at:proof)
        _ = try BitmapRigFixture.save(reference,"Editor",at:proof)
        try native.editLocalRig(.removePin(layer:layer,id:pin))
        try native.editRigidBind(.clear(layer:layer))
        check(native.project == base,"R06 native clean removal")
        for chat in [true,false] {
            let vm = AppModel(); vm.project = base
            func send(_ text: String) async {
                if chat { await vm.sendChat(text) } else { await vm.generateAnimation(text,inChat:false) }
            }
            await send(prompt)
            guard let preview = vm.pendingStudioReview else { check(false,"R06 preview"); continue }
            check(vm.project == base && !vm.history.canUndo,"R06 no preview writes")
            vm.finishStudioReview(preview,apply:false)
            check(vm.project == base && !vm.history.canUndo,"R06 cancel")
            await send(prompt)
            guard let stale = vm.pendingStudioReview else { check(false,"R06 stale preview"); continue }
            vm.revision += 1
            vm.finishStudioReview(stale,apply:true)
            check(vm.project == base && vm.lastStudioReceipt == nil,"R06 stale apply rejected")
            await send(prompt)
            guard let final = vm.pendingStudioReview else { check(false,"R06 final preview"); continue }
            vm.finishStudioReview(final,apply:true)
            guard let receipt = vm.lastStudioReceipt else { check(false,"R06 receipt"); continue }
            let stem = chat ? "Chat" : "Panel"
            let reopened = try BitmapRigFixture.save(vm.project,stem,at:proof)
            let same = try BitmapRigFixture.same(reference,reopened)
            check(same && receipt.tools == expected.actions.map(\.preset) && vm.history.undoStack.count == 1 &&
                  vm.exportRequests.isEmpty && !vm.history.canRedo,"R06 \(stem) accepted five actions, exact editor result")
            if destination != nil {
                try Data(receipt.json.utf8).write(to:proof.appendingPathComponent(stem+".receipt.json"))
                try Data(prompt.utf8).write(to:proof.appendingPathComponent("命令.txt"))
                try Data(BitmapRigFixture.wire.utf8).write(to:proof.appendingPathComponent("actions.json"))
            }
            vm.plannerKind = .cloud; vm.cloudAPIKey = "fixture"
            for (query,terms) in [("检查保姿绑定",["织物","肩","肘"]), ("检查针骨",["织物","袖扣","42"])] {
                await send(query)
                guard let read = vm.pendingStudioHandoff, case let .inspection(report) = read.kind else {
                    check(false,"R06 readback \(query)"); continue
                }
                check(terms.allSatisfy(report.contains) && vm.lookupCount == 0,"R06 \(query) local readback: \(report)")
                vm.finishStudioHandoff(read,confirm:false)
            }
            vm.undo()
            var h = vm.history
            check(vm.project == base && h.redo(current:base,time:0)?.0 == reopened,"R06 undo/redo exact project")
            let erase = try await builtin("删除针骨 袖扣 源 织物；解除保姿绑定 织物",reopened)
            let erased = await PreparedPlan.prepareForEditor(erase,project:reopened,at:0)
            check(erased.editedProject == base,"R06 \(stem) released original after reopening")
        }
        if failures.count == failed {
            print("PASS R06 EDIT: PNG and vector, two inverses and overlapping pins, custom paint retained, removal, invalid edits and corrupt palette rejection.")
            print("PASS R06 REOPEN: Before, Editor, Chat and Panel editable packs; all 18 sample meshes and texture bytes match native edit.")
            print("PASS R06 AI: \(total-initial) checks; both production controllers, two mocked transports, preview/cancel/stale/commit/readback/undo, explicit deletion and release.")
        }
    }
}
#endif
