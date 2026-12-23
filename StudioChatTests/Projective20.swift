#if ANIMUSE_CONTROLLER_HOST
import Foundation

extension StudioChatTests {
    @MainActor static func projective20() async throws {
        let before = total, bad = failures.count, input = try ProjectiveFixture.source()
        let out = ProcessInfo.processInfo.environment["ANIMUSE_STAGE11_EVIDENCE"].map { URL(fileURLWithPath:$0).appendingPathComponent("D04") } ?? FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let text = ProjectiveFixture.request
        let parsed = try await builtin(text,input)
        let wire = try PlanParser.parse(#"{"actions":[{"preset":"point_perspective","shape":"key","target":"纸鸢","from":0,"start":1,"switchTo":"rect:20,20 440,220","text":"55,42 415,18 330,246 127,189"}]}"#)
        check(parsed.actions == wire.actions && parsed.actions.count == 1,"D04 typed selection matches built-in")
        guard let spec = wire.actions.first else { check(false,"D04 missing wire"); return }
        for i in 0..<7 {
            var request = spec
            switch i {
            case 0: request.switchTo = "rect:0,0 1,1" // empty hit must NOT mean all
            case 1: request.switchTo = "rect:10,0 10,20"
            case 2: request.switchTo = "rect:0,0 220,220 240,240"
            case 3: request.text = "0,0 20,20 0,20 20,0"
            case 4: request.intensity = 2
            case 5: request.target = "不存在"
            default: request.svg = "foreign"
            }
            var invalid = wire; invalid.actions = [request]
            check(PreparedPlan.baked(invalid, project: input, at: 0).editedProject == nil,"D04 rejected unsafe input \(i)")
        }
        for chat in [true,false] {
            let vm = AppModel(); vm.project = input
            func send(_ s:String) async {
                if chat { await vm.sendChat(s) } else { await vm.generateAnimation(s,inChat:false) }
            }
            await send(text)
            guard let a = vm.pendingStudioReview else { check(false,"D04 preview \(chat)"); continue }
            check(vm.project == input && !vm.history.canUndo,"D04 private preview")
            vm.finishStudioReview(a,apply:false)
            await send(text)
            guard let stale = vm.pendingStudioReview else { check(false,"D04 stale preview"); continue }
            vm.revision += 1; vm.finishStudioReview(stale,apply:true)
            check(vm.project == input && !vm.history.canUndo,"D04 cancel and stale")
            await send(text)
            guard let final = vm.pendingStudioReview else { check(false,"D04 final preview"); continue }
            vm.finishStudioReview(final,apply:true)
            guard let receipt = vm.lastStudioReceipt else { check(false,"D04 receipt"); continue }
            let label = chat ? "Chat" : "Panel"
            check(vm.project == final.proposed && vm.history.undoStack.count == 1 && receipt.tools == ["point_perspective"],"D04 one approval")
            let saved = try ProjectiveFixture.emit(vm.project,label:label,folder:out)
            try Data(receipt.json.utf8).write(to:out.appendingPathComponent(label+".receipt.json"))
            check(saved == final.proposed && saved.layers[0].pointAnimation?.keys.map(\.id) == input.layers[0].pointAnimation?.keys.map(\.id),"D04 persistent keys")
            vm.undo(); check(vm.project == input,"D04 undo restores topology")
            vm.project = try ProjectiveFixture.source(keyed:false)
            await send(ProjectiveFixture.custom)
            guard let custom = vm.pendingStudioReview else { check(false,"D04 custom pivot review"); continue }
            vm.finishStudioReview(custom,apply:true)
            let d = vm.project.layers[0].art?.shapes[0].commands[0].endPoint?.distance(to:Vec2(20,28))
            check((d ?? 1) < 1e-7 && vm.lastStudioReceipt?.tools == ["point_group"],"D04 pivot, compound transform")
        }
        if bad == failures.count { print("PASS D04 AI: \(total-before) typed, chat and advanced checks; guarded marquee, compound custom pivot, projected cubic + quad, exact pack reopen and one undo.") }
    }
}
#endif
