import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

private final class OrderedTools20Transport: URLProtocol {
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}
    override func startLoading() {
        // The Anthropic wire reads the model listing before its first request.
        if serveFixtureModelListing() { return }
        guard let client, let url = request.url, url.host == "example.invalid",
              let bytes = fixtureUploadBody(request), let requestData = try? JSONSerialization.jsonObject(with:bytes) as? [String: Any] else {
            client?.urlProtocol(self,didFailWithError:URLError(.badURL)); return
        }
        let msg = requestData["messages"] as? [[String:Any]] ?? []
        let system = (requestData["system"] as? String) ??
            (msg.first { $0["role"] as? String == "system" }?["content"] as? String ?? "")
        let user = msg.first { $0["role"] as? String == "user" }?["content"] as? String ?? ""
        guard system.contains("ordered sequence of action IDs is authorized: style_new, style_link"),
              system.contains("style_new:"), system.contains("style_link:"), !system.contains("style_delete:"),
              !system.contains("private/folder"), !system.contains("SECRET_STATE"),
              user == StudioChatTests.orderedTools20Body else {
            client.urlProtocol(self,didFailWithError:URLError(.badServerResponse)); return
        }
        let start = #"{"preset":"style_new","target":"黄昏","text":"fill:#FA7534"}"#
        let end = #"{"preset":"style_link","target":"窗口","from":0,"switchTo":"黄昏","text":"fill"}"#
        let actions: String
        if url.path.contains("/reverse/") { actions = #"{"actions":["# + end + "," + start + "]}" }
        else if url.path.contains("/clear/") { actions = #"{"clearFirst":true,"actions":["# + start + "," + end + "]}" }
        else if url.path.contains("/extra/") { actions = #"{"actions":["# + start + "," + end + #",{"preset":"export","shape":"mp4"}]}"# }
        else if url.path.contains("/dropped/") { actions = #"{"actions":["# + start + "]}" }
        else { actions = #"{"actions":["# + start + "," + end + "]}" }
        let envelope: [String:Any] = url.path.hasSuffix("/messages") ?
            ["content":[["type":"text","text":actions]]] : ["choices":[["message":["content":actions]]]]
        let data = try! JSONSerialization.data(withJSONObject:envelope)
        let response = HTTPURLResponse(url:url,statusCode:200,httpVersion:nil,headerFields:nil)!
        client.urlProtocol(self,didReceive:response,cacheStoragePolicy:.notAllowed)
        client.urlProtocol(self,didLoad:data)
        client.urlProtocolDidFinishLoading(self)
    }
}

extension StudioChatTests {
    static let orderedTools20Body = "请先创建暖色填充样式黄昏（#FA7534），再把窗口0号形状的填色关联到该样式。"
    @MainActor static func orderedTools20() async throws {
        let before = total, first = failures.count
        var project = Project(name:"窗光")
        project.canvasWidth = 320; project.canvasHeight = 180; project.duration = 2; project.fps = 24
        let r = Rect(center:Vec2(100,85),size:Vec2(120,90))
        let art = VectorArt(shapes:[VectorShape(fillHex:"#23354C",commands:Shapes.rect(r))])
        project.layers = [Layer(name:"窗口",kind:.vector,art:art,pivot:r.center,bounds:art.bounds)]
        let ids = "style_new,style_link"
        let request = "仅用工具 " + ids + "：" + orderedTools20Body
        let localRequest = "仅用工具 " + ids + "：新建共享样式 黄昏 填色:#FA7534；关联共享样式 窗口 0 黄昏 填色"
        var context = PlannerContext(project:project)
        context.layerNames.append("private/folder")
        context.studioHints.insert("SECRET_STATE",at:0)
        let explicit = StudioToolScope.contracts
        for op in StudioRegistry.operations {
            check(explicit[op.rawValue] == "- " + op.rawValue + ": " + op.spec,"A05 contract from live registry: " + op.rawValue)
        }
        let missing = Set(StudioWork.presets).subtracting(explicit.keys)
        check(missing.isEmpty,"A05 missing published contracts \(missing.sorted())")
        check(explicit.keys.allSatisfy { !ActionApplier.appPresets.contains($0) },"A05 excludes file, device and app operations")
        for input in [
            "仅用工具 export：导出", "仅用工具 style_new,export：导出", "仅用工具 style_new：", "仅用工具style_new：名字",
            "仅用工具 style_new,：名字","仅用工具 style_new,style_new,style_new,style_new,style_new：名字",
            "仅用工具 style_delete;style_new：名字", "仅用工具 ../style_new：名字"
        ] {
            if case .invalid = StudioToolScope.parse(input) { check(true,"A05 local refusal " + input) }
            else { check(false,"A05 not refused locally " + input) }
        }
        let brief = StudioDeviceBrief.make(prompt:request,context:context)
        check(brief?.request == ("User request: " + orderedTools20Body) &&
              brief?.instructions.contains("style_new:") == true &&
              brief?.instructions.contains("style_link:") == true &&
              brief?.instructions.contains("style_delete:") == false,"A05 compact ordered contract")
        check(StudioDiscovery.localPlan("检查AI工具 style_new")?.actions.first?.shape == "tool_contract","A05 local tool contract")
        let config = URLSessionConfiguration.ephemeral; config.protocolClasses = [OrderedTools20Transport.self]
        let session = URLSession(configuration:config)
        defer { session.invalidateAndCancel() }
        for provider in [CloudProvider.openAI,.anthropic] {
            for path in ["valid","reverse","extra","clear","dropped"] {
                let planner = CloudPlanner(baseURL:"https://example.invalid/\(path)/v1",apiKey:"fixture",model:"test",provider:provider,session:session)
                let wirePrompt = provider == .anthropic ? "仅用工具 新建共享样式,关联共享样式：" + orderedTools20Body : request
                let plan = try await planner.plan(prompt:wirePrompt,context:context)
                if path == "valid" {
                    check(plan.actions.map(\.preset) == ids.components(separatedBy:","),"A05 ordered \(provider)")
                    let draft = await PreparedPlan.prepareForEditor(plan,project:project,at:0)
                    check(draft.failure == nil && draft.effects.isEmpty && draft.editedProject != nil,"A05 native draft \(provider) \(draft.failure ?? "-")")
                } else {
                    check(plan.actions.isEmpty && !plan.clearFirst && plan.reply == StudioToolScope.refused,"A05 no partial commit \(provider) \(path)")
                }
            }
        }
        #if ANIMUSE_CONTROLLER_HOST
        for inChat in [true,false] {
            let vm = AppModel(); vm.project = project
            func send(_ s: String) async {
                if inChat { await vm.sendChat(s) } else { await vm.generateAnimation(s,inChat:false) }
            }
            vm.plannerKind = .cloud
            await send("检查AI工具 style_new")
            if let pending = vm.pendingStudioHandoff, case .inspection(let response) = pending.kind {
                check(response.contains("style_new") && vm.lookupCount == 0,"A05 local contract never calls provider")
                vm.finishStudioHandoff(pending,confirm:false)
            } else { check(false,"A05 local inspection handoff") }
            await send(request)
            check(vm.pendingStudioReview == nil && vm.lookupCount == 0 && vm.project == project,"A05 no missing-key fallback")
            vm.plannerKind = .builtin
            await send("仅用工具 style_link,style_new：" + localRequest.components(separatedBy:"：")[1])
            check(vm.pendingStudioReview == nil && vm.project == project,"A05 built-in out-of-order refused")
            await send(localRequest)
            guard let review = vm.pendingStudioReview else { check(false,"A05 no actual draft: \(vm.notices) \(vm.chatMessages.last?.text ?? "")"); continue }
            check(vm.project == project && vm.history.undoStack.isEmpty,"A05 no edit before approval")
            vm.finishStudioReview(review,apply:false)
            check(vm.project == project && vm.history.undoStack.isEmpty,"A05 cancel preserves document")
            await send(localRequest)
            guard let again = vm.pendingStudioReview else { check(false,"A05 no second draft"); continue }
            vm.finishStudioReview(again,apply:true)
            let changed = vm.project
            check(vm.lastStudioReceipt?.tools == ["style_new","style_link"] && changed == again.proposed,"A05 single accepted proposal")
            let folder = ProcessInfo.processInfo.environment["ANIMUSE_STAGE11_EVIDENCE"].map { URL(fileURLWithPath:$0).appendingPathComponent("A05-OrderedTools") }
            if let folder {
                try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true)
                let stem = inChat ? "Chat" : "Panel"
                let path = folder.appendingPathComponent(stem + ".animuse-pack")
                try ProjectPack.save(changed,audioURL:nil,to:path)
                let reopened = try ProjectPack.load(Data(contentsOf:path)).0
                check(reopened == changed,"A05 native project pack reopen")
                let svg = try StandaloneSVG.encode(reopened,time:0)
                check(String(decoding:svg,as:UTF8.self).lowercased().contains("fa7534"),"A05 true exported paint")
                try svg.write(to:folder.appendingPathComponent(stem + ".svg"))
            }
            vm.undo()
            check(vm.project == project && !vm.history.canUndo,"A05 one atomic undo")
        }
        #endif
        if failures.count == first { print("PASS A05 ordered tools: \(total-before) checks across exact contracts, two mocked wire formats, both controller entries, preview, cancellation, re-open, SVG and undo.") }
    }
}
