import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

#if ANIMUSE_CONTROLLER_HOST
extension StudioChatTests {
    @MainActor static func scopedPaint25(session:URLSession,evidence:URL?) async throws {
        let before = total, issues = failures.count
        let dir = evidence?.appendingPathComponent("R13-Scoped") ??
            FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at:dir,withIntermediateDirectories:true)
        defer { if evidence == nil { try? FileManager.default.removeItem(at:dir) } }
        let base = ScopedFixture25.make(), context = PlannerContext(project:base)
        let prompt = ScopedFixture25.prompt
        let parsed = try PlanParser.parse(ScopedFixture25.wire)
        let local = try await builtin(prompt,base)
        check(local.actions == parsed.actions && local.actions.count == 8,"R13 scoped grammar and wire \(local.reply)")
        let device = StudioDeviceBrief.make(prompt:prompt,context:context)
        check(device?.instructions.contains("shape:2/stop:1") == true,"R13 scoped typed device contract")
        for provider in [CloudProvider.openAI,.anthropic] {
            let planner = CloudPlanner(baseURL:"https://example.invalid/craft-scoped25/v1",apiKey:"fixture",
                                       model:"fixture",provider:provider,session:session)
            let plan = try await planner.plan(prompt:prompt,context:context)
            check(plan.actions == local.actions,"R13 scoped proposed \(provider)")
            let mismatch = prompt.replacingOccurrences(of:"形状1",with:"形状2")
            let wrong = try await planner.plan(prompt:mismatch,context:context)
            check(wrong.actions.isEmpty,"R13 scope cannot silently change \(provider)")
        }
        var widened = parsed
        widened.actions[2].text = ""
        check(StudioDirector.refusal(widened,prompt:prompt) != nil,"R13 scope cannot disappear")
        for text in ["stop:1","shape:-1","shape:0.5","shape:01","shape:1/stop:","shape:1/stop:32","shape:1/stop:2/stop:0","shape:1/stop:+1","shape:1/../raw","shape:2/stop:3","shape:8"] {
            var bad = parsed; bad.actions[2].text = text
            let tx = PreparedPlan.baked(bad, project: base, at: 0)
            check(tx.editedProject == nil && tx.failure != nil && tx.effects.isEmpty,"R13 refuses entire malformed batch " + text)
        }
        let native = AppModel(); native.project = base
        try native.commitSmartDial("分色",epoch:native.documentEpoch,revision:native.revision) {
            try ScopedFixture25.record(&$0)
        }
        check(native.project.layers[0].art == base.layers[0].art && native.history.undoStack.count == 1,
              "R13 native keeps source art")
        try ProjectPack.save(base,audioURL:nil,to:dir.appendingPathComponent("Before.animuse-pack"))
        try Data(prompt.utf8).write(to:dir.appendingPathComponent("request.txt"))
        try Data(ScopedFixture25.wire.utf8).write(to:dir.appendingPathComponent("actions.json"))
        for chat in [true,false] {
            let route = chat ? "chat" : "controller"
            let vm = AppModel(); vm.project = base
            func send(_ text:String) async {
                if chat { await vm.sendChat(text) } else { await vm.generateAnimation(text,inChat:false) }
            }
            await send(prompt)
            guard let cancel = vm.pendingStudioReview else { check(false,"R13 \(route) missing proposal \(vm.notices)"); continue }
            check(vm.project == base && cancel.summary.contains(where:{ $0.contains("形状1 色标1") }) &&
                  cancel.summary.contains(where:{ $0.contains("整层") }),"R13 records distinct scopes in proposal")
            vm.finishStudioReview(cancel,apply:false); vm.finishStudioReview(cancel,apply:true)
            check(vm.project == base && !vm.history.canUndo,"R13 reviewed cancel final")
            await send(prompt)
            guard let stale = vm.pendingStudioReview else { check(false,"R13 stale preview missing"); continue }
            vm.revision += 1; vm.finishStudioReview(stale,apply:true)
            check(vm.project == base && vm.lastStudioReceipt == nil,"R13 stale review blocked")
            await send(prompt)
            guard let review = vm.pendingStudioReview else { check(false,"R13 preview missing"); continue }
            vm.finishStudioReview(review,apply:true); vm.finishStudioReview(review,apply:true)
            guard let receipt = vm.lastStudioReceipt else { check(false,"R13 scoped receipt missing"); continue }
            let edited = vm.project
            check(edited.layers == native.project.layers && edited == review.proposed && receipt.tools.count == 8
                  && vm.history.undoStack.count == 1,"R13 \(route) same layer tracks, one approval")
            let url = dir.appendingPathComponent(route+".animuse-pack")
            try ProjectPack.save(edited,audioURL:nil,to:url)
            let opened = try ProjectPack.load(Data(contentsOf:url)).0
            check(opened == edited,"R13 \(route) editable pack reopens")
            for f in 0...48 {
                let t = Double(f)/24
                let a = RenderInputs.pointFrame(layer:opened.layers[0],pose:Pose(project:opened,time:t))?.art
                let b = RenderInputs.pointFrame(layer:native.project.layers[0],pose:Pose(project:native.project,time:t))?.art
                check(a != nil && a == b,"R13 \(route) reopened render equals editor at \(f)")
            }
            await send("检查智能骨")
            guard let report = vm.pendingStudioHandoff, case .inspection(let read) = report.kind else {
                check(false,"R13 scope not inspectable"); continue
            }
            check(read.contains("形状1 色标1") && read.contains("色标×3") && read.contains("形状0") && read.contains("整层"),
                  "R13 \(route) scopes in committed readback: " + read)
            vm.finishStudioHandoff(report,confirm:false)
            if chat {
                let html = HTMExport.encode(project:opened,audio:nil,options:.init(fps:24))
                check(html.contains("ANIMUSE-RUNTIME-END"),"R13 scoped player")
                try Data(html.utf8).write(to:dir.appendingPathComponent("scoped.html"))
                for f in [0,12,24,36,48] {
                    try StandaloneSVG.encode(opened,time:Double(f)/24).write(to:dir.appendingPathComponent("scoped-\(f).svg"))
                }
                try Data(receipt.json.utf8).write(to:dir.appendingPathComponent("receipt.json"))
                try Data(review.summary.joined(separator:"\n").utf8).write(to:dir.appendingPathComponent("review.txt"))
                try Data(read.utf8).write(to:dir.appendingPathComponent("readback.txt"))
            }
            await send("智能骨转盘 潮汐 1秒 角度20；智能骨通道 海报 驱动 潮汐 角度60 形状1 色标3 填色红 增量30")
            check(vm.pendingStudioReview == nil && vm.project == edited,"R13 wrong stop rejects whole batch")
            await send("删除智能骨通道 海报 驱动 潮汐 角度60 形状1 色标1 填色红")
            guard let removal = vm.pendingStudioReview else { check(false,"R13 no scoped removal"); continue }
            check(removal.summary.first?.contains("形状1 色标1") == true,"R13 removal shows precise target")
            vm.finishStudioReview(removal,apply:true)
            let expected = edited.layers[0].smartChannels?.filter { $0.scope != SmartPaintScope(shape:1,stop:1) }
            check(vm.project.layers[0].smartChannels == expected && expected?.count == 5,"R13 other scopes preserved")
            vm.undo(); check(vm.project == edited,"R13 undo scoped stop")
            vm.undo(); check(vm.project == base && !vm.history.canUndo,"R13 atomic full undo")
        }
        if failures.count == issues {
            print("PASS R13 scoped AI: \(total-before) checks; two mock transports, local typed command, reviewed controllers, 2 native packs and 98 editor-matched samples.")
        }
    }
}
#endif
