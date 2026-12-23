import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

#if ANIMUSE_CONTROLLER_HOST
/// Exercise real decoders with local-only wire data, never a live request.
private final class Ink21Transport: URLProtocol {
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}
    override func startLoading() {
        // The Anthropic wire reads the model listing before its first request.
        if serveFixtureModelListing() { return }
        guard let client, let url = request.url, url.host == "example.invalid", request.httpMethod == "POST",
              let data = fixtureUploadBody(request),
              let body = try? JSONSerialization.jsonObject(with:data) as? [String:Any] else {
            client?.urlProtocol(self,didFailWithError:URLError(.badURL)); return
        }
        let messages = body["messages"] as? [[String:Any]] ?? []
        let system = body["system"] as? String ?? (messages.first { $0["role"] as? String == "system" }?["content"] as? String ?? "")
        guard system.contains("alternate"), system.contains("ink_key:"), system.contains("ink_brush:"),
              system.contains("stagger"), system.contains("笔刷噪声键") else {
            client.urlProtocol(self,didFailWithError:URLError(.badServerResponse)); return
        }
        var text = InkFlowFixture.wire
        if url.path.contains("/substitute/") { text = text.replacingOccurrences(of:"alternate",with:"parallel") }
        let envelope: [String:Any] = url.path.hasSuffix("/messages") ?
            ["content":[["type":"text","text":text]]] : ["choices":[["message":["content":text]]]]
        let bytes = try! JSONSerialization.data(withJSONObject:envelope)
        let response = HTTPURLResponse(url:url,statusCode:200,httpVersion:nil,headerFields:nil)!
        client.urlProtocol(self,didReceive:response,cacheStoragePolicy:.notAllowed)
        client.urlProtocol(self,didLoad:bytes)
        client.urlProtocolDidFinishLoading(self)
    }
}

extension StudioChatTests {
    @MainActor static func inkFlow21() async throws {
        let before = total, initial = failures.count
        let original = try InkFlowFixture.initial(), expected = try InkFlowFixture.edit(original)
        let phrase = InkFlowFixture.phrase, wire = try PlanParser.parse(InkFlowFixture.wire)
        let operations = ["ink_key","ink_key","ink_brush","ink_brush"]
        let ordered = "仅用工具 " + operations.joined(separator:",") + "：" + phrase
        let context = PlannerContext(project:original)
        for prompt in [phrase, ordered] {
            let local: PlanSpec
            if case .selected(let scope) = StudioToolScope.parse(prompt) {
                local = scope.checked(try await builtin(scope.body,original))
            } else { local = try await builtin(prompt,original) }
            check(local.actions == wire.actions && local.actions.allSatisfy(StudioWork.valid),"ink21 exact ordered phrase")
            let brief = StudioDeviceBrief.make(prompt:prompt,context:context)
            check(brief?.instructions.contains("alternate") == true && brief?.instructions.contains("笔刷噪声键") == true,"ink21 device contract")
        }
        let config = URLSessionConfiguration.ephemeral; config.protocolClasses = [Ink21Transport.self]
        let session = URLSession(configuration:config)
        defer { session.invalidateAndCancel() }
        for provider in [CloudProvider.openAI,.anthropic] {
            for path in ["valid","substitute"] {
                let planner = CloudPlanner(baseURL:"https://example.invalid/\(path)/v1",apiKey:"fixture",model:"unit",provider:provider,session:session)
                let plan = try await planner.plan(prompt:ordered,context:context)
                if path == "valid" {
                    check(plan.actions == wire.actions,"ink21 \(provider) exact modes")
                    let result = await PreparedPlan.prepareForEditor(plan,project:original,at:0)
                    check(result.editedProject?.layers == expected.layers && result.effects.isEmpty && result.failure == nil,"ink21 \(provider) exact editable engine")
                } else {
                    check(!plan.clearFirst && plan.actions.isEmpty,"ink21 \(provider) no substituted direction")
                }
            }
        }
        for i in 0..<6 {
            var changed = wire
            switch i {
            case 0: changed.actions[0].value = 0
            case 1: changed.actions[1].target = "其他"
            case 2: changed.actions.removeLast()
            case 3: changed.clearFirst = true
            case 4: changed.actions[2].shape = ""
            default: changed.actions[3].start = 0.4
            }
            let no = StudioActions.checkedModelPlan(changed,prompt:phrase)
            check(no.actions.isEmpty && !no.clearFirst,"ink21 refuse mismatch \(i)")
        }
        for bad in [
            #"{"preset":"ink_key","target":"潮汐","from":0,"x":0,"y":1,"scaleX":1,"shape":"alternate"}"#,
            #"{"preset":"ink_brush","target":"潮汐","from":1,"x":0,"shape":"key","size":3}"#,
            #"{"preset":"ink_key","target":"潮汐","from":0,"x":0,"y":1,"scaleX":1,"shape":"reverse","value":0.4}"#,
            #"{"preset":"ink_key","target":"潮汐","from":0,"x":0,"y":1,"scaleX":1,"shape":"parallel","value":1}"#,
            #"{"preset":"ink_brush","target":"潮汐","from":1,"x":0,"y":0.4,"shape":"key","size":3,"to":99}"#,
            #"{"preset":"ink_delete","target":"潮汐","from":1,"shape":"brush","to":2}"#
        ] {
            let a = (try? JSONDecoder().decode(ActionSpec.self,from:Data(bad.utf8)))
            check(a.map(StudioWork.valid) != true,"ink21 refuse incomplete or incompatible numbers")
        }
        for flow in InkFlow.allCases {
            let one = try await builtin("第0.5秒描边进度 潮汐 0 0.1到0.7 线宽 1.5 "+flow.label,original)
            let draft = await PreparedPlan.prepareForEditor(one,project:original,at:0)
            let k = draft.editedProject?.layers.first?.art?.shapes.first?.ink?.keys.first
            check(k?.time == 0.5 && k?.route == flow && k?.widthScale == 1.5 && k?.start == 0.1 && k?.end == 0.7,"ink21 "+flow.label)
        }
        for (rule,to) in [("每1帧",1),("每2帧",2),("每4帧",4),("随动",0),("按秒",-1)] {
            let prompt = "笔刷噪声节拍 潮汐 1 "+rule
            let one = try await builtin(prompt,original)
            let exact = StudioActions.checkedModelPlan(one,prompt:prompt)
            check(exact.actions.first?.shape == "clock" && exact.actions.first?.to == Double(to) &&
                  exact.actions.allSatisfy(StudioWork.valid),"D11 exact clock: "+rule)
            let state = try InkFlowFixture.boiling(original,every:to == -1 ? 2 : nil)
            var expectedClock = state
            try expectedClock.layers[0].setInkRedraw(shape:1,everyFrames:to < 0 ? nil : to)
            let draft = await PreparedPlan.prepareForEditor(exact,project:state,at:0)
            check(draft.editedProject?.layers == expectedClock.layers,"D11 timebase: "+rule)
        }
        let query = StudioDiscovery.localPlan("检查图层 潮汐")?.actions.first
        let read = query.map { StudioDiscovery.answer($0,in:expected,at:0.5) } ?? ""
        check(read.contains("分笔交替") && read.contains("错峰 0.5") && read.contains("手绘强度键 2") && read.contains("抖动 3.0"),"ink21 editable readback")
        for chat in [true,false] {
            let vm = AppModel(); vm.project = original
            func send(_ text: String) async {
                if chat { await vm.sendChat(text) }
                else { await vm.generateAnimation(text,inChat:false) }
            }
            let command = chat ? phrase : ordered
            await send(command)
            guard let cancel = vm.pendingStudioReview else { check(false,"ink21 no proposal \(vm.notices)"); continue }
            check(vm.project == original && !vm.history.canUndo && cancel.proposed.layers == expected.layers,"ink21 no premature commit")
            vm.finishStudioReview(cancel,apply:false)
            check(vm.project == original && !vm.history.canUndo,"ink21 cancellation")
            await send(command)
            guard let review = vm.pendingStudioReview else { check(false,"ink21 no repeat"); continue }
            vm.finishStudioReview(review,apply:true)
            let project = vm.project
            check(project.layers == expected.layers && vm.history.undoStack.count == 1 && vm.lastStudioReceipt?.tools == operations,"ink21 one review, four edits")
            if let root = ProcessInfo.processInfo.environment["ANIMUSE_STAGE11_EVIDENCE"] {
                let folder = URL(fileURLWithPath:root,isDirectory:true).appendingPathComponent("D11-D18")
                let name = chat ? "Chat" : "Panel"
                let saved = try InkFlowFixture.save(project,name,folder)
                check(saved.layers == expected.layers,"ink21 saved source paths and keys")
                if let receipt = vm.lastStudioReceipt {
                    try Data(receipt.json.utf8).write(to:folder.appendingPathComponent(name+".receipt.json"))
                }
                try command.write(to:folder.appendingPathComponent(name+".txt"),atomically:true,encoding:.utf8)
                if chat {
                    try InkFlowFixture.save(expected,"Native",folder)
                    try read.write(to:folder.appendingPathComponent("readback.txt"),atomically:true,encoding:.utf8)
                }
            }
            await send("第1秒删除笔刷噪声键 潮汐 1")
            if let deletion = vm.pendingStudioReview {
                vm.finishStudioReview(deletion,apply:true)
                var reduced = expected
                try reduced.layers[0].removeInkBrushKey(shape:1,time:1)
                check(vm.project.layers == reduced.layers,"D11 only requested strength key removed")
                vm.undo()
                check(vm.project == project,"D11 deletion undo")
            } else { check(false,"D11 no deletion proposal \(vm.notices)") }
            vm.undo(); check(vm.project == original && !vm.history.canUndo,"ink21 entire edit undo")
            let moving = try InkFlowFixture.boiling(original,every:0)
            var still = moving
            try still.layers[0].setInkRedraw(shape:1,everyFrames:nil)
            vm.project = still
            await send("笔刷噪声节拍 潮汐 1 随动")
            guard let clock = vm.pendingStudioReview else { check(false,"D11 no clock proposal"); continue }
            check(vm.project == still && clock.proposed.layers == moving.layers,"D11 preview motion-only")
            vm.finishStudioReview(clock,apply:true)
            check(vm.project.layers == moving.layers && vm.lastStudioReceipt?.tools == ["ink_brush"],"D11 motion-only commit")
            if let root = ProcessInfo.processInfo.environment["ANIMUSE_STAGE11_EVIDENCE"] {
                let folder = URL(fileURLWithPath:root,isDirectory:true).appendingPathComponent("D11-D18")
                let name = chat ? "ChatMotion" : "PanelMotion"
                try InkFlowFixture.save(vm.project,name,folder)
                if let receipt = vm.lastStudioReceipt {
                    try Data(receipt.json.utf8).write(to:folder.appendingPathComponent(name+".receipt.json"))
                }
            }
            vm.undo(); check(vm.project == still,"D11 clock undo")
        }
        if failures.count == initial {
            print("PASS D18 AI: direct chat + ordered advanced controller, all five directions, mocked adapters, approval, undo and reopened paths.")
            print("PASS D11 AI: timed intensity, exact inspection and deletion, scoped adapters; \(total-before) shared D11/D18 checks.")
        }
    }
}
#endif
