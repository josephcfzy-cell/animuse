import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

extension StudioChatTests {
    @MainActor static func marquee17(session:URLSession) async throws {
        let previous = failures.count
        let p = MarqueeFixture.source(), prompt = MarqueeFixture.command
        let valid = try JSONDecoder().decode(ActionSpec.self,from:Data(MarqueeFixture.json.utf8))
        let plan = try await builtin(prompt,p)
        check(plan.actions == [valid], "L06 exact Chinese marquee grammar")
        let bad = MarqueeFixture.json.replacingOccurrences(of:"\"x\":75,",with:"")
        check((try? JSONDecoder().decode(ActionSpec.self,from:Data(bad.utf8))) == nil,"L06 missing coordinate must not become zero")
        let context = PlannerContext(project:p)
        check(StudioDeviceBrief.make(prompt:prompt,context:context)?.instructions.contains("shape crossing") == true,
              "L06 on-device contract")
        for wire in [CloudProvider.openAI,.anthropic] {
            let cloud = CloudPlanner(baseURL:"https://example.invalid/suite-marquee17/v1",apiKey:"fixture",model:"unit",provider:wire,session:session)
            let answer = try await cloud.plan(prompt:prompt,context:context)
            check(answer.actions == [valid], "L06 fixture wire \(wire): \(answer.reply)")
            let preview = await PreparedPlan.prepareForEditor(answer,project:p,at:0)
            check(preview.failure == nil && preview.editedProject.map(MarqueeFixture.matches) == true,"L06 \(wire) actual transformed lights")
        }
        let altered = prompt.replacingOccurrences(of:"285",with:"225")
        check(StudioSuite.refusal(plan,prompt:altered,denied:false) != nil, "L06 reject invented rectangle on model wire")
        var extra = plan
        extra.actions.append(valid)
        check(StudioActions.checkedModelPlan(extra,prompt:prompt).actions.isEmpty,"L06 reject duplicate provider write")
        check(StudioActions.checkedModelPlan(plan,prompt:altered).actions.isEmpty,"L06 reject expanded region at adapter boundary")
        var crossing = valid
        crossing.shape = "crossing"; crossing.y = 100; crossing.to = 131
        let cross = try await builtin("第1秒相交框选图层 75,100 到 285,131 主选 暖灯 位移 48,32 旋转 90 缩放 1.25",p)
        check(cross.actions == [crossing] && PreparedPlan.baked(cross, project: p, at: 0).editedProject.map(MarqueeFixture.matches) == true,
              "L06 crossing path")
        var wrong = valid
        wrong.target = "月"
        var edited = p
        check(StudioSuite.apply(wrong,at:1,in:&edited).status.hasPrefix("bad ") && edited == p,"L06 primary not in hits")
        wrong = valid; wrong.switchTo = "月"
        check(!StudioSuite.valid(wrong),"L06 cannot append unrelated IDs")
        wrong = valid; wrong.from = wrong.x
        check(!StudioSuite.valid(wrong),"L06 degenerate marquee")
        var muted = p
        muted.layers[1].anim.x.muted = true
        let no = PreparedPlan.baked(plan, project: muted, at: 0)
        check(no.editedProject == nil && no.failure != nil && no.effects.isEmpty,"L06 protected member prevents partial mutation")

        for chat in [true,false] {
            let vm = AppModel(), route = chat ? "chat" : "advanced"
            vm.project = p
            func send(_ text:String) async {
                if chat { await vm.sendChat(text) } else { await vm.generateAnimation(text,inChat:false) }
            }
            await send("第1秒全含框选图层 75,50 到 285,185 位移 48,32")
            check(vm.pendingStudioReview == nil && vm.project == p && !vm.history.canUndo,"L06 \(route) incomplete command no legacy fallback")
            await send(prompt)
            guard let first = vm.pendingStudioReview else { check(false,"L06 \(route) missing preview"); continue }
            check(vm.project == p && !vm.history.canUndo && first.summary.first?.contains("命中 2 层") == true &&
                  first.summary.first?.contains("蓝灯") == true && first.initialTime == 1,"L06 \(route) names + playhead before mutation")
            vm.finishStudioReview(first,apply:false)
            check(vm.project == p && !vm.history.canUndo,"L06 \(route) cancel")
            await send(prompt)
            guard let review = vm.pendingStudioReview else { check(false,"L06 \(route) second preview"); continue }
            vm.finishStudioReview(review,apply:true)
            check(vm.history.undoStack.count == 1 && vm.project == review.proposed && MarqueeFixture.matches(vm.project) &&
                  vm.project.layers.dropFirst(2) == p.layers.dropFirst(2),"L06 \(route) single approved change")
            let reopened = try ProjectFile.decode(JSONEncoder().encode(vm.project))
            check(reopened == vm.project,"L06 \(route) persisted edit")
            if let dir = ProcessInfo.processInfo.environment["ANIMUSE_STAGE11_EVIDENCE"] {
                let url = URL(fileURLWithPath:dir).appendingPathComponent("L06")
                let reloaded = try MarqueeFixture.save(reopened,to:url,as:"L06-"+route)
                check(reloaded == reopened && MarqueeFixture.matches(reloaded),"L06 \(route) package")
            }
            vm.undo()
            check(vm.project == p && !vm.history.canUndo,"L06 \(route) exact undo")
        }
        if failures.count == previous {
            print("PASS L06 AI: sendChat / advanced → geometric selection → preview named UUIDs → cancel or approve → native project reopen → one undo; two mock API formats, no live endpoint.")
        }
    }
}
