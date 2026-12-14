#if ANIMUSE_CONTROLLER_HOST
import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

extension StudioChatTests {
    @MainActor static func webController(session:URLSession) async throws {
        try await animatedController(session:session)
        for inChat in [true,false] {
            let vm=AppModel()
            try vm.project.setFrameRate(numerator:24_000,denominator:1001)
            vm.project.duration=vm.project.frameClock.seconds(1_800)
            vm.project.audio=AudioTrack(fileName:"unread.wav",displayName:"本机配音",duration:vm.project.duration)
            let original=vm.project
            vm.plannerKind = .cloud
            vm.cloudAPIKey = "fixture"
            func send(_ query:String) async {
                if inChat { await vm.sendChat(query) } else { await vm.generateAnimation(query,inChat:false) }
            }
            let command = inChat ? "逐帧导出有声网页" : "逐帧导出无声网页"
            let local = StudioDiscovery.localPlan(command)
            check(local?.actions == [StudioWeb.action(sound:inChat)],"O06 only explicit exact request")
            var forged=PlanSpec(); forged.actions=[StudioWeb.action(sound:!inChat)]
            check(StudioActions.checkedModelPlan(forged,prompt:command).actions == local?.actions,
                  "O06 local authorization owns the audio choice")
            check(StudioActions.checkedModelPlan(forged,prompt:"检查一下").actions.isEmpty,
                  "O06 model cannot invent an exact export")
            await send("不要逐帧导出网页")
            check(vm.pendingStudioHandoff == nil && vm.exportRequests.isEmpty,"O06 negative is inert")
            await send("逐帧导出网页；分享给其他人")
            check(vm.pendingStudioHandoff == nil && vm.exportRequests.isEmpty,"O06 mixed command does not export")
            await send(command)
            guard let preview=vm.pendingStudioHandoff,case .web(let recipe,let count)=preview.kind else {
                check(false,"O06 no preview"); continue
            }
            check(count == 1_800 && recipe.fps == 24 && recipe.format == .html && recipe.htmlEverySourceFrame &&
                  recipe.includeAudio == inChat && vm.exportRequests.isEmpty && vm.lookupCount == 0,
                  "O06 actual route prepares exact bounded output without reading or cloud")
            vm.finishStudioHandoff(preview,confirm:false)
            vm.finishStudioHandoff(preview,confirm:true)
            check(vm.exportRequests.isEmpty,"O06 cancelled preview cannot replay")
            await send(command)
            guard let stale=vm.pendingStudioHandoff else { check(false,"O06 no stale preview"); continue }
            vm.revision += 1
            vm.finishStudioHandoff(stale,confirm:true)
            check(vm.exportRequests.isEmpty,"O06 stale request refused")
            await send(command)
            guard let confirmed=vm.pendingStudioHandoff else { check(false,"O06 no confirmation"); continue }
            vm.finishStudioHandoff(confirmed,confirm:true)
            vm.finishStudioHandoff(confirmed,confirm:true)
            check(vm.exportRequests == [recipe] && vm.project == original && !vm.history.canUndo,
                  "O06 confirmed recipe reaches native exporter exactly once and never mutates the document")
            vm.exportTask=nil
            vm.project.duration=vm.project.frameClock.seconds(3_601)
            await send(command)
            check(vm.pendingStudioHandoff == nil && vm.exportRequests == [recipe],"O06 high-frame refusal never silently samples")
        }
        print("PASS O06 local chat and advanced controllers: 1800 exact frames, audio choice, cancel, stale, confirmed native recipe and larger project refusal")
    }
}
#endif

#if ANIMUSE_CONTROLLER_HOST
extension StudioChatTests {
    @MainActor static func animatedController(session:URLSession) async throws {
        let first=total, before=failures.count
        var p = SampleProject.character(.robot)
        try p.setFrameRate(numerator:30_000,denominator:1001)
        p.duration = p.frameClock.seconds(60)
        for format in [ExportFormat.gif,.apng,.webp] {
            let name = format.rawValue
            let phrase = "导出 " + name.uppercased() + " 动图"
            var a = ActionSpec(); a.preset = "export"; a.shape = name
            let expected = try await builtin(phrase,p)
            check(expected.actions == [a] && StudioSequence.valid(a),"O04 typed " + name)
            var altered = a; altered.side = "send"
            check(!StudioSequence.valid(altered),"O04 no unreviewed fields")
            for provider in [CloudProvider.openAI,.anthropic] {
                let cloud = CloudPlanner(baseURL:"https://example.invalid/animated17/" + name + "/v1", apiKey:"fixture",
                                         model:"fixture",provider:provider,session:session)
                let result = try await cloud.plan(prompt:phrase,context:PlannerContext(project:p))
                check(result.actions == [a] && !result.clearFirst,"O04 exact wire format " + name)
                for no in ["不要导出 " + name,"导出 " + name + "；分享给同事","导出 " + name + " /tmp/sample",
                           "检查当前工程","导出 " + (format == .gif ? "APNG" : "GIF")] {
                    let mismatch = try await cloud.plan(prompt:no,context:PlannerContext(project:p))
                    check(!mismatch.actions.contains(where:{ $0.preset == "export" }),"O04 no mismatched export: " + no)
                }
            }
            for chat in [true,false] {
                let vm = AppModel(); vm.project = p
                func send(_ text:String) async {
                    if chat { await vm.sendChat(text) } else { await vm.generateAnimation(text,inChat:false) }
                }
                await send("不要" + phrase)
                await send(phrase + " 再分享")
                check(vm.pendingStudioHandoff == nil && vm.exportRequests.isEmpty,"O04 negative/mixed inert")
                await send(phrase)
                guard let preview = vm.pendingStudioHandoff, case .sequence(let recipe,let passes) = preview.kind else {
                    check(false,"O04 no review: " + name); continue
                }
                check(recipe.format == format && recipe.clock(for:p) == p.frameClock && recipe.frameCount(in:p) == 60 &&
                      !recipe.includeAudio && recipe.scale == 1 && passes == 1 && vm.exportRequests.isEmpty,
                      "O04 full size full timing before consent")
                vm.finishStudioHandoff(preview,confirm:false)
                vm.finishStudioHandoff(preview,confirm:true)
                await send(phrase)
                guard let stale = vm.pendingStudioHandoff else { check(false,"O04 no stale handoff"); continue }
                vm.revision += 1
                vm.finishStudioHandoff(stale,confirm:true)
                await send(phrase)
                guard let injected = vm.pendingStudioHandoff else { check(false,"O04 no URL handoff"); continue }
                vm.finishStudioHandoff(injected,confirm:true,selectedFile:URL(fileURLWithPath:"/tmp/unused"))
                check(vm.exportRequests.isEmpty,"O04 cancelled/stale/injected requests cannot run")
                await send(phrase)
                guard let yes = vm.pendingStudioHandoff else { check(false,"O04 no confirmation"); continue }
                vm.finishStudioHandoff(yes,confirm:true)
                vm.finishStudioHandoff(yes,confirm:true)
                check(vm.exportRequests == [recipe] && vm.project == p && !vm.history.canUndo,
                      "O04 confirmation sends unchanged recipe once")
            }
            var fast = p
            try fast.setFrameRate(numerator:60_000,denominator:1001)
            if case .sequence(let recipe,_) = try StudioHandoff.resolve(a,project:fast,playhead:0) {
                let clock = recipe.clock(for:fast)
                check(clock == (format == .gif ? FrameClock(nominal:50) : fast.frameClock),
                      "O04 59.94 restricted only for GIF")
            } else { check(false,"O04 missing 59.94 handoff") }
        }
        if failures.count == before {
            print("PASS O04 AI: \(total-first) checks, GIF/APNG/WebP via both mock model protocols, chat and advanced controllers; only confirmed original full-size recipe dispatched once, no cancelled/stale/mismatched/path-injected writes.")
        }
    }
}
#endif
