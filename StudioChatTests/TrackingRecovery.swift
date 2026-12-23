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
        #if ANIMUSE_CONTROLLER_HOST
        await trackingReseed(p)
        #endif
        let strict = "跟踪贴附 序列 0.2,0.24 + 0.5,0.44 到 星星"
        let prompt = strict + " 遮挡补间最多3张"
        let rangePrompt = prompt + " 范围1到43帧"
        let perPoint = prompt + " 半径8/17+自动 范围1到43帧"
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
            let radiiOmitted = try await rangePlanner.plan(prompt:perPoint,context:context)
            check(radiiOmitted.actions.isEmpty,"L23 \(provider) cannot drop manual radius list")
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
            vm.plannerKind = .cloud; vm.cloudAPIKey = "fixture"
            vm.animationAgentTestTransport = session.configuration.protocolClasses?.first
            vm.taskTestPlanner = CloudPlanner(baseURL:"https://example.invalid/track-window/v1",apiKey:"fixture",
                                              model:"unit",provider:.openAI,session:session)
            for bad in [perPoint.replacingOccurrences(of:"8/17+自动",with:"8/17"),prompt+" 半径8/17+自动",
                        perPoint.replacingOccurrences(of:"8/17",with:"9/25"),perPoint+"；导出视频"] {
                await send("Agent："+bad)
                check(vm.lookupCount == 0 && vm.pendingStudioReview == nil && vm.pendingStudioHandoff == nil &&
                      vm.project == p && !vm.history.canUndo && vm.conversationFilmRequests.isEmpty && vm.exportRequests.isEmpty,
                      label+" local radius refusal, no alternative")
            }
            await send("Agent："+perPoint)
            guard let sizes = vm.pendingStudioReview else { check(false,label+" missing radii review"); return }
            check(sizes.plan.actions.first?.side == "frames:1:43|r:8/17+auto" && vm.lookupCount == 0 &&
                  sizes.summary.joined().contains("1:8/17、2:自动 8/20") && sizes.summary.joined().contains("补间 6 张") &&
                  vm.project == p && vm.lastStudioReceipt == nil && !vm.history.canUndo,
                  label+" exact local Agent with provider configured")
            vm.finishStudioReview(sizes,apply:false)
            check(vm.project == p && !vm.history.canUndo,label+" radii cancel")
            await send(perPoint)
            guard let old = vm.pendingStudioReview else { check(false,label+" no stale radius proposal"); return }
            vm.revision += 1; vm.finishStudioReview(old,apply:true)
            check(vm.project == p && !vm.history.canUndo && vm.lastStudioReceipt == nil,label+" radii stale")
            await send("仅本机，Agent："+perPoint)
            guard let tuned = vm.pendingStudioReview else { check(false,label+" no tuned radius proposal"); return }
            vm.finishStudioReview(tuned,apply:true)
            let receipt = vm.lastStudioReceipt?.json ?? ""
            check(vm.lookupCount == 0 && !vm.isPlaying && vm.history.undoStack.count == 1 && vm.project == tuned.proposed &&
                  receipt.contains("requestedSearchRadius1") && !receipt.contains("requestedSearchRadius2") &&
                  !receipt.contains("星星") && !receipt.contains("0.44") && vm.project.assets == p.assets,
                  label+" radii commit and local receipt")
            vm.undo()
            check(vm.project == p && !vm.history.canUndo,label+" radii single undo")
            vm.plannerKind = .builtin; vm.cloudAPIKey = ""; vm.taskTestPlanner = nil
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

#if ANIMUSE_CONTROLLER_HOST
private final class ReseedTransport: URLProtocol {
    @MainActor static var packets = [String]()
    @MainActor static var replacement = 4
    @MainActor static var whileSending: (() -> Void)?
    override class func canInit(with request:URLRequest) -> Bool { true }
    override class func canonicalRequest(for request:URLRequest) -> URLRequest { request }
    override func stopLoading() {}
    override func startLoading() {
        // The Anthropic wire reads the model listing before its first request.
        if serveFixtureModelListing() { return }
        Task { @MainActor in
            guard let url = request.url, url.host == "example.invalid", let body = fixtureUploadBody(request),
                  let response = HTTPURLResponse(url:url,statusCode:200,httpVersion:nil,headerFields:nil)
            else { client?.urlProtocol(self,didFailWithError:URLError(.badURL)); return }
            Self.packets.append(String(decoding:body,as:UTF8.self))
            Self.whileSending?()
            let args:[String:Any] = ["mode":"pin","first_frame":0,"reseed_frame":Self.replacement,"last_frame":7]
            let json = String(decoding:try! JSONSerialization.data(withJSONObject:args),as:UTF8.self)
            let result:[String:Any]
            if url.path.hasSuffix("/messages") {
                let item:[String:Any] = ["id":"a1","type":"tool_use","name":"track_motion","input":args]
                result = ["role":"assistant","stop_reason":"tool_use","content":[item]]
            } else if url.path.hasSuffix("/responses") {
                let item = ["type":"function_call","call_id":"a1","name":"track_motion","arguments":json]
                result = ["status":"completed","output":[item]]
            } else {
                let call:[String:Any] = ["id":"a1","type":"function","function":["name":"track_motion","arguments":json]]
                let message:[String:Any] = ["role":"assistant","tool_calls":[call]]
                let choice:[String:Any] = ["finish_reason":"tool_calls","message":message]
                result = ["choices":[choice]]
            }
            client?.urlProtocol(self,didReceive:response,cacheStoragePolicy:.notAllowed)
            client?.urlProtocol(self,didLoad:try! JSONSerialization.data(withJSONObject:result))
            client?.urlProtocolDidFinishLoading(self)
        }
    }
}

extension StudioChatTests {
    @MainActor static func trackingReseed(_ p:Project) async {
        let request = "跟踪贴附 序列 0.2,0.24 到 星星 重选第4帧 0.2375,0.26 范围0到7帧"
        let agent = "Agent：" + request
        let endpoints:[(CloudProvider,String)] = [(.openAI,"/v1"),(.anthropic,"/v1"),(.openAI,"/v1/responses")]
        for (provider,path) in endpoints {
            let vm = AppModel()
            vm.project = p; vm.plannerKind = .cloud; vm.cloudProvider = provider
            vm.cloudBaseURL = "https://example.invalid"+path; vm.cloudModel = "tracking-fixture"
            vm.cloudAPIKey = "fixture-credential"
            vm.animationAgentTestTransport = ReseedTransport.self
            ReseedTransport.packets = []
            await vm.sendChat(("Agent：请"+request).replacingOccurrences(of:"第4帧",with:"第5帧"))
            check(vm.pendingStudioReview == nil && ReseedTransport.packets.isEmpty,"hold not sent")
            await vm.sendChat("只用本机，"+agent)
            guard let local = vm.pendingStudioReview else { check(false,"no local reseed"); return }
            check(ReseedTransport.packets.isEmpty && vm.project == p,"local no API")
            vm.finishStudioReview(local,apply:false)
            ReseedTransport.replacement = 2
            await vm.sendChat(agent)
            check(vm.pendingStudioReview == nil && vm.project == p && !vm.history.canUndo,"reject substituted frame")
            ReseedTransport.replacement = 4
            ReseedTransport.whileSending = { vm.chatCloudScope = UUID() }
            await vm.sendChat(agent)
            ReseedTransport.whileSending = nil
            check(vm.pendingStudioReview == nil && vm.project == p,"reject changed provider scope")
            await vm.sendChat("Agent：请帮我"+request)
            guard let review = vm.pendingStudioReview else { check(false,"no inspected reseed"); return }
            check(ReseedTransport.packets.count == 3 && ReseedTransport.packets.allSatisfy {
                $0.contains("track_motion") && !$0.contains("星星") && !$0.contains("0.2375") &&
                !$0.contains("fixture-credential") && !$0.contains("iVBORw0")
            },"three scoped calls without assets, names, keys or taps")
            check(review.plan.actions == local.plan.actions && review.initialTime == p.frameClock.seconds(4) &&
                  vm.project == p && !vm.history.canUndo,"same editable preview")
            vm.finishStudioReview(review,apply:true)
            check(vm.project == review.proposed && vm.lastStudioReceipt?.json.contains("reseedFrame") == true,
                  "review committed with readback")
            vm.undo()
            check(vm.project == p && !vm.history.canUndo,"reseed single undo")
        }
    }
}
#endif
