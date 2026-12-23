import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

#if ANIMUSE_CONTROLLER_HOST
extension StudioChatTests {
    @MainActor static func liveIK26(session:URLSession) async throws {
        let initial = total, problems = failures.count
        let base = try LiveTargetFixture.make(), context = PlannerContext(project:base)
        let prompt = LiveTargetFixture.prompt, tip = base.bones[3]
        let local = try await builtin(prompt,base)
        let wire = try PlanParser.parse(LiveTargetFixture.wire)
        check(local.actions == wire.actions && wire.actions.count == 4,"R04 exact local grammar \(local.reply)")
        let device = StudioDeviceBrief.make(prompt:prompt,context:context)
        check(device?.instructions.contains("shape=mix") == true && device?.instructions.contains("positive relative weights") == true,
              "R04 scoped device schema")
        for engine in [CloudProvider.openAI,.anthropic] {
            let planner = CloudPlanner(baseURL:"https://example.invalid/craft-r04-live26/v1",apiKey:"fixture",
                                       model:"fixture",provider:engine,session:session)
            let ok = try await planner.plan(prompt:prompt,context:context)
            check(ok.actions == wire.actions,"R04 typed \(engine) provider")
            let mismatch = prompt.replacingOccurrences(of:"北灯:1,红门:3",with:"北灯:1,红门:8")
            check(try await planner.plan(prompt:mismatch,context:context).actions.isEmpty,"R04 reject changed target weights \(engine)")
            let timing = prompt.replacingOccurrences(of:"过渡0.5秒 平滑",with:"过渡0.45秒 平滑")
            check(try await planner.plan(prompt:timing,context:context).actions.isEmpty,"R04 reject changed duration \(engine)")
        }
        for text in ["北灯:0","北灯:nan","北灯:-1","北灯:1001","北灯:1,北灯:2","北灯:1,","北灯:1e2","北灯:1,,红门:1",
                     "北灯:1,不存在:3","北灯:1,云台末端:2","../x:1","文件;命令:1"] {
            var bad = wire; bad.actions[1].text = text
            let draft = PreparedPlan.baked(bad, project: base, at: 0)
            check(draft.editedProject == nil && draft.failure != nil && draft.effects.isEmpty,"R04 atomic bad target \(text)")
        }
        let bad = #"{"actions":[{"preset":"ik_retarget","target":"云台末端","shape":"mix","text":"北灯:1"}]}"#
        check((try? PlanParser.parse(bad)) == nil,"R04 requires explicit fade duration, zero allowed")
        let reference = AppModel(); reference.project = base
        let moves = LiveTargetFixture.moves(base)
        reference.scrub(to:0.25)
        try reference.applyChainEdit(.liveTargets(tip:tip.id,targets:moves[0],fade:.init(duration:0.5,curve:.smooth)))
        reference.scrub(to:1)
        try reference.applyChainEdit(.liveTargets(tip:tip.id,targets:moves[1],fade:.init(duration:0.5,curve:.linear)))
        reference.scrub(to:1.75)
        try reference.applyChainEdit(.retarget(tip:tip.id,handle:moves[2][0].id))
        reference.scrub(to:LiveTargetFixture.editTime)
        try reference.applyChainEdit(.key(tip:tip.id,position:LiveTargetFixture.edited,influence:nil,handle:moves[0][1].id))
        let evidence = ProcessInfo.processInfo.environment["ANIMUSE_CRAFT_EVIDENCE"].map { URL(fileURLWithPath:$0) }
        for chat in [true,false] {
            let route = chat ? "chat" : "controller", vm = AppModel()
            vm.project = base
            func send(_ text:String) async {
                if chat { await vm.sendChat(text) } else { await vm.generateAnimation(text,inChat:false) }
            }
            await send(prompt)
            guard let cancel = vm.pendingStudioReview else { check(false,"R04 \(route) missing preview \(vm.notices)"); continue }
            let preview = cancel.summary.joined(separator:"\n")
            check(vm.project == base && preview.contains("红门 75.00%") && preview.contains("平滑过渡") && preview.contains("线性过渡") &&
                  preview.contains("手柄 红门 · 世界坐标"),"R04 \(route) review shows weights, easing and exact target \(preview)")
            vm.finishStudioReview(cancel,apply:false); vm.finishStudioReview(cancel,apply:true)
            check(vm.project == base && !vm.history.canUndo,"R04 \(route) cancelled transaction")
            await send(prompt)
            guard let stale = vm.pendingStudioReview else { check(false,"R04 stale proposal missing"); continue }
            vm.revision += 1; vm.finishStudioReview(stale,apply:true)
            check(vm.project == base && vm.lastStudioReceipt == nil,"R04 \(route) stale revision denied")
            await send(prompt)
            guard let review = vm.pendingStudioReview else { check(false,"R04 review unavailable"); continue }
            vm.finishStudioReview(review,apply:true); vm.finishStudioReview(review,apply:true)
            let final = vm.project
            check(final == review.proposed && final.layers == base.layers && final.bones[3].ikChain == reference.project.bones[3].ikChain &&
                  vm.lastStudioReceipt?.tools.count == 4 && vm.history.undoStack.count == 1,"R04 \(route) one exact installation")
            if chat, let dir = evidence?.appendingPathComponent("R04-Live") {
                try LiveTargetFixture.publish(final,to:dir)
                try ProjectPack.save(base,audioURL:nil,to:dir.appendingPathComponent("Before.animuse-pack"))
                try Data(preview.utf8).write(to:dir.appendingPathComponent("review.txt"))
                try Data(LiveTargetFixture.wire.utf8).write(to:dir.appendingPathComponent("actions.json"))
                try Data((vm.lastStudioReceipt?.json ?? "").utf8).write(to:dir.appendingPathComponent("receipt.json"))
            }
            let reopened = try ProjectFile.decode(JSONEncoder().encode(final))
            check(reopened == final,"R04 \(route) load")
            for i in 0...48 {
                let time = Double(i)/24, p = Pose(project:reopened,time:time), native = Pose(project:reference.project,time:time)
                let from = p.boneTail(reopened.bones[3])
                check(from.distance(to:LiveTargetFixture.expected(time)) < 0.00003 &&
                      from.distance(to:native.boneTail(reference.project.bones[3])) < 1e-10,"R04 \(route) pixel driver \(i)")
            }
            vm.scrub(to:1.25)
            await send("检查IK链")
            guard let handoff = vm.pendingStudioHandoff, case .inspection(let readback) = handoff.kind else {
                check(false,"R04 readback \(route) missing \(vm.notices)"); continue
            }
            check(readback.contains("播放头实时牵引") && readback.contains("红门 75.00%") &&
                  readback.contains("0.5s 平滑过渡") && readback.contains("0.5s 线性过渡"),"R04 committed weights \(route)")
            vm.finishStudioHandoff(handoff,confirm:false)
            if chat, let dir = evidence?.appendingPathComponent("R04-Live") {
                try Data(readback.utf8).write(to:dir.appendingPathComponent("readback.txt"))
            }
            vm.scrub(to:0)
            await send("第1.25秒IK链 云台末端 位置 200,100")
            check(vm.pendingStudioReview == nil && vm.project == final,"R04 refuses implicit choice of one mixed handle")
            await send("第1.25秒删除IK链 云台末端 手柄 红门 位置关键帧")
            guard let remove = vm.pendingStudioReview else { check(false,"R04 named removal missing"); continue }
            vm.finishStudioReview(remove,apply:true)
            let undone = vm.project
            check(undone.bones[5] == base.bones[5] && undone.bones[3].ikChain == final.bones[3].ikChain,
                  "R04 named removal only alters one source")
            vm.undo(); check(vm.project == final,"R04 exact undo one named key")
            vm.undo(); check(vm.project == base && !vm.history.canUndo,"R04 full undo")
        }
        if failures.count == problems {
            print("PASS R04 LIVE AI: \(total-initial) checks; both production controllers, two simulated providers, native equivalence, cancellation, exact readback and undo.")
        }
    }
}
#endif
