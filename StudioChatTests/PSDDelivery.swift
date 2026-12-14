import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

extension StudioChatTests {
    @MainActor static func psdDelivery(session:URLSession) async throws {
        let firstCheck=total, firstFailure=failures.count
        var p = SampleProject.character(.robot)
        p.duration = 2; p.fps = 24
        let context = PlannerContext(project:p)
        let phrase = "导出分层 PSD 序列 2 到 5 帧 16位"
        let expected = try await builtin(phrase,p)
        guard let a = expected.actions.first else { check(false,"PSD builtin"); return }
        check(a.preset == "export" && a.shape == "psd" && a.text == "range" &&
            a.from == 2 && a.to == 5 && a.hint == "psd16","PSD source-frame contract")
        check(StudioDeviceBrief.make(prompt:phrase,context:context)?.instructions.contains("psd16") == true,
              "PSD device planner hint")
        for provider in [CloudProvider.openAI,.anthropic] {
            let plugin = CloudPlanner(baseURL:"https://example.invalid/psd14/v1",apiKey:"fixture",
                                      model:"fixture",provider:provider,session:session)
            let result = try await plugin.plan(prompt:phrase,context:context)
            check(result.actions == [a] && !result.clearFirst,"\(provider) PSD understood inclusive scope")
            for invalid in ["不要导出 PSD","导出分层 PSD 序列 3 到 5 帧 16位","导出分层 PSD 序列 2 到 5 帧",
                "导出第 4 帧 PSD","导出 PNG","让角色挥挥手","导出 PSD 序列并删除工程"] {
                let altered = try await plugin.plan(prompt:invalid,context:context)
                check(altered.actions.isEmpty,"\(provider) refuse wrong PSD proposal: " + invalid)
            }
        }
        for invalid in [#"[{"preset":"export","shape":"psd","text":"range","to":5}]"#,
                        #"[{"preset":"export","shape":"psd","text":"frame","from":0}]"#,
                        #"[{"preset":"export","shape":"psd","text":"sequence","url":"never"}]"#] {
            do { _ = try PlanParser.parse(invalid); check(false,"missing/injected PSD wire field") }
            catch { check(true,"strict PSD wire") }
        }
        for wire in [true,false] {
            let vm = AppModel(); vm.project = p
            func send(_ s:String) async {
                if wire { await vm.sendChat(s) } else { await vm.generateAnimation(s,inChat:false) }
            }
            for (text,frames,archive) in [("导出 PSD",nil as Range<Int>?,false),("导出第 0 帧 PSD",0..<1,false),
                                          ("导出 PSD 序列",0..<48,true),("导出 PSD 序列 3 到 3 帧",3..<4,true)] {
                await send(text)
                guard let item = vm.pendingStudioHandoff,case .sequence(let recipe,let passes) = item.kind else {
                    check(false,"PSD review missing: " + text); continue
                }
                check(recipe.format == .psd && recipe.psdFrames == frames && recipe.psdArchive == archive &&
                      !recipe.includeAudio && passes == 1,"PSD review accurate: " + text)
                vm.finishStudioHandoff(item,confirm:false)
                vm.finishStudioHandoff(item,confirm:true)
                check(vm.exportRequests.isEmpty && vm.project == p && !vm.history.canUndo,"PSD cancelled without edits")
            }
            await send("导出 PSD 序列 2 到 48 帧")
            check(vm.pendingStudioHandoff == nil && vm.exportRequests.isEmpty,"PSD outside duration")
            await send(phrase)
            guard let stale = vm.pendingStudioHandoff else { check(false,"PSD stale proposal missing"); continue }
            vm.revision += 1
            vm.finishStudioHandoff(stale,confirm:true)
            check(vm.exportRequests.isEmpty,"PSD stale revision")
            await send(phrase)
            guard let badURL = vm.pendingStudioHandoff else { check(false,"PSD URL guard missing"); continue }
            vm.finishStudioHandoff(badURL,confirm:true,selectedFile:URL(fileURLWithPath:"/tmp/never.psd"))
            check(vm.exportRequests.isEmpty,"PSD cannot supply URL")
            await send(phrase)
            guard let item = vm.pendingStudioHandoff,case .sequence(let recipe,_) = item.kind else {
                check(false,"PSD final proposal missing"); continue
            }
            check(vm.exportRequests.isEmpty && recipe.psdArchive && recipe.psd16 && recipe.psdFrames == 2..<6,
                  "PSD before approval")
            vm.finishStudioHandoff(item,confirm:true); vm.finishStudioHandoff(item,confirm:true)
            check(vm.exportRequests == [recipe] && vm.project == p && !vm.history.canUndo,
                  "PSD sends one unchanged recipe after approval")
        }
        if failures.count == firstFailure {
            print("PASS O05 request and approval: \(total-firstCheck) checks, local and 2 mock-provider plans, chat + advanced confirmed one exact unchanged PSD recipe.")
        }
    }
}
