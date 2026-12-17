import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

extension StudioChatTests {
    /// Reuse the *unmodified*, blank-key input pack made by MotionTrackingTests.
    /// No expected coordinates, keyframes or confidence enter the image decoder.
    @MainActor static func recovery14(session: URLSession, input: String) async throws {
        let first = total, prior = failures.count
        let p = try ProjectPack.load(Data(contentsOf:URL(fileURLWithPath:input))).0
        let strict = "跟踪贴附 序列 0.2,0.24 + 0.5,0.44 到 星星"
        let prompt = strict + " 遮挡补间最多3张"
        let rangePrompt = prompt + " 范围1到43帧"
        let context = PlannerContext(project:p)
        let local = try await builtin(prompt,p)
        let rangeLocal = try await builtin(rangePrompt,p)
        check(rangeLocal.actions.first?.side == "frames:1:43","bounded recovery, held first frame")
        check(local.actions.first?.value == 3 && local.actions.first?.shape == "pin","L23 local action")
        let brief = StudioDeviceBrief.make(prompt:prompt,context:context)
        check(brief?.instructions.contains("遮挡补间最多N张") == true && brief?.instructions.contains("track_motion:") == true,
              "L23 discoverable device contract")
        for provider in [CloudProvider.openAI,.anthropic] {
            let planner = CloudPlanner(baseURL:"https://example.invalid/track14/v1",apiKey:"fixture",model:"unit",
                                       provider:provider,session:session)
            let model = try await planner.plan(prompt:prompt,context:context)
            check(model.actions == local.actions,"L23 mocked \(provider) exact parameters")
            let rangePlanner = CloudPlanner(baseURL:"https://example.invalid/track-window/v1",apiKey:"fixture",
                                            model:"unit",provider:provider,session:session)
            let rangeModel = try await rangePlanner.plan(prompt:rangePrompt,context:context)
            check(rangeModel.actions == rangeLocal.actions,"L23 \(provider) exact range + recovery")
            let omitted = try await planner.plan(prompt:rangePrompt,context:context)
            check(omitted.actions.isEmpty,"L23 \(provider) no fallback to whole track")
            for mismatch in [prompt,prompt+" 范围0到43帧",strict+" 范围1到43帧",rangePrompt+"；导出视频"] {
                let denied = try await rangePlanner.plan(prompt:mismatch,context:context)
                check(denied.actions.isEmpty,"L23 \(provider) no changed scope \(mismatch)")
            }
            let staged = await PreparedPlan.prepareForEditor(model,project:p,at:0)
            check(staged.editedProject?.layers.last?.anim.rotation.keys.count == 47 &&
                  staged.effects.isEmpty && staged.failure == nil,"L23 mocked \(provider) actually ran solver")
            for bad in [strict,strict+" 遮挡补间最多2张",prompt.replacingOccurrences(of:"星星",with:"另一层"),
                        prompt.replacingOccurrences(of:"0.44",with:"0.42"),"不要"+prompt] {
                let reply = try await planner.plan(prompt:bad,context:context)
                check(reply.actions.isEmpty,"L23 mocked \(provider) rejected substitution: \(bad)")
            }
        }
        for inChat in [true,false] {
            let vm = AppModel()
            vm.project = p
            let label = inChat ? "L23 direct chat" : "L23 AI panel"
            func send(_ text: String) async {
                if inChat { await vm.sendChat(text) } else { await vm.generateAnimation(text,inChat:false) }
            }
            await send(rangePrompt)
            guard let range = vm.pendingStudioReview else { check(false,label+" no range preview"); return }
            check(vm.project == p && range.plan.actions == rangeLocal.actions && nearly(range.initialTime,8.0/24) &&
                  range.summary.joined().contains("工程帧 1–43") && range.summary.joined().contains("补间 6 张"),
                  label+" bounded estimate and review")
            if let anim = range.proposed.layers.last?.anim {
                check(anim.x.keys.count == 45 && anim.x.value(at:44.0/24) == 0 &&
                      anim.scaleX.value(at:44.0/24) == 1 && anim.rotation.value(at:44.0/24) == 0,
                      label+" paired rest at next tick")
            } else { check(false,label+" missing target") }
            vm.finishStudioReview(range,apply:false)
            check(vm.project == p && !vm.history.canUndo,label+" canceled window")
            await send(strict)
            check(vm.pendingStudioReview == nil && vm.project == p && !vm.history.canUndo,label+" strict refuses")
            await send(strict+" 遮挡补间最多2张")
            check(vm.pendingStudioReview == nil && vm.project == p && !vm.history.canUndo,label+" no silent expansion")
            await send(prompt)
            guard let draft = vm.pendingStudioReview else {
                check(false,label+" no preview: "+(vm.chatMessages.last?.text ?? vm.notices.last ?? "")); return
            }
            check(vm.project == p && !vm.history.canUndo && draft.plan.actions == local.actions &&
                  draft.summary.joined().contains("补间 6 张") && nearly(draft.initialTime,8.0/24),label+" visible preflight")
            vm.finishStudioReview(draft,apply:false)
            vm.finishStudioReview(draft,apply:true)
            check(vm.project == p && !vm.history.canUndo,label+" cancel/replay rejected")
            await send(prompt)
            guard let stale = vm.pendingStudioReview else { check(false,label+" stale missing"); return }
            vm.revision += 1
            vm.finishStudioReview(stale,apply:true)
            check(vm.project == p && !vm.history.canUndo,label+" stale refused")
            await send(prompt)
            guard let final = vm.pendingStudioReview else { check(false,label+" final missing"); return }
            vm.finishStudioReview(final,apply:true)
            vm.finishStudioReview(final,apply:true)
            check(vm.project == final.proposed && vm.history.undoStack.count == 1 && vm.pendingStudioReview == nil &&
                  vm.exportRequests.isEmpty && vm.lookupCount == 0,label+" reviewed proposal applied once")
            let restored = try ProjectFile.decode(JSONEncoder().encode(vm.project))
            check(restored == vm.project && restored.assets == p.assets,label+" exact restored project")
            let target = restored.layers.last!
            check(target.anim.x.keys.filter { $0.editorialLabel == .orange }.count == 12,label+" six held estimates")
            for f in 0..<48 {
                let pose = Pose(project:restored,time:Double(f)/24)
                let tr = pose.layerTransform[target.id]!, i = f/2
                let a = Vec2(Double(112+3*i),Double(64+i+(i == 12 ? 3 : 0)))
                let b = Vec2(Double(160+3*i),Double(84+2*i-(i == 5 ? 3 : 0)))
                check(tr.apply(Vec2(112,64)).distance(to:a) < 0.5 && tr.apply(Vec2(160,84)).distance(to:b) < 0.5,
                      label+" recovered two anchors F\(f)")
            }
            vm.undo()
            check(vm.project == p && vm.history.redo(current:p,time:0)?.0 == restored,label+" undo and redo")
        }
        print("L23 recovery chat: \(total-first) checks, \(failures.count-prior) failures; host PNG, actual chat + panel, 2 mocked providers.")
    }
}
