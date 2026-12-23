#if ANIMUSE_CONTROLLER_HOST || ANIMUSE_DISPATCH_WIRE
import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// Independent endpoints intercept URLSession after encoding and before any
/// network traffic. Responses are tool calls, not text containing JSON.
enum DispatchFixture {
    typealias Object = [String:Any]
    static let auth = "local-dispatch-credential-not-for-prompts"
    static let model = "fixture-only"
    static let batch = "propose_render_queue"
    static let link = "propose_project_reference"
    struct Example {
        let local:String
        let prompt:String
        let sanitized:String
        let arguments:Object
        let expected:StudioRun.Request
        var tool:String { arguments["audio"] != nil ? batch : link }
        init(_ local:String,_ prompt:String,_ sanitized:String,_ arguments:Object,_ expected:StudioRun.Request) {
            self.local = local; self.prompt = "智能调度：" + prompt; self.sanitized = sanitized
            self.arguments = arguments; self.expected = expected
        }
    }
    static func render(_ op:String,_ slots:[Int] = [],_ index:Int = 0,
                       audio:String = "keep",size:String = "keep",reel:Bool = false,seconds:Int = -1,
                       rows:[String] = []) -> Object {
        var args:Object = ["operation":op,"slots":slots,"index":index,"audio":audio,"size":size,"reel":reel,"segment_seconds":seconds]
        if !rows.isEmpty { args["row_overrides"] = rows }
        return args
    }
    static func ref(_ op:String,_ slots:[Int],_ index:Int = 0) -> Object {
        ["operation":op,"slots":slots,"index":index]
    }
    static let examples:[Example] = [
        .init("批量导出 片头、片尾 合片 有声 分段5秒","把《片头》和《片尾》按顺序拼成有声短片，每5秒缓存",
              "把 SLOT_1 和 SLOT_2 按顺序 拼成 有声 短片 ， 每 5秒 缓存",
              render("named",[1,2],audio:"on",reel:true,seconds:5),
              .batch(.named(["片头","片尾"]),.init(audio:true,seconds:5,reel:true))),
        .init("开始渲染队列","请继续渲染队列","请 继续 渲染 队列",render("pending"),.batch(.pending,.init())),
        .init("重试未完成渲染","重试渲染队列中未完成的任务","重试 渲染 队列 中 未完成 的 任务",
              render("retry"),.batch(.retry,.init())),
        .init("重新渲染第2段","只重渲第2段","只 重渲 第2 段",render("redo",[],2),.batch(.redo(2),.init())),
        .init("整批重新渲染 半尺寸 静音","整批重渲，分辨率减半，去掉声音","整批 重渲 ， 分辨率减半 ， 去掉声音",
              render("replay",audio:"off",size:"half"),.batch(.replay,.init(audio:false,half:true))),
        .init("引用工程《布景》","把《布景》作为引用","把 SLOT_1 作为 引用",ref("attach",[1]),.attach("布景")),
        .init("引用工程《布景副本》的图层《青峰》","把《布景副本》中的图层《青峰》作为引用",
              "把 SLOT_1 中 的 图层 SLOT_2 作为 引用",ref("attach_root",[1,2]),.attachRoot("布景副本","青峰")),
        .init("刷新第1个引用","请同步第1条跨工程引用","请 同步 第1 条 跨工程 引用",ref("refresh",[],1),.refresh(1)),
        .init("逐级刷新全部引用","逐级同步全部工程引用","逐级 同步 全部 工程 引用",ref("refresh_all",[]),.refresh(nil)),
        .init("重新关联第1个引用到《布景副本》","把第1条引用换到《布景副本》","把 第1 条 引用 换到 SLOT_1",
              ref("relink",[1],1),.relink(1,"布景副本")),
        .init("解除第1个引用","断开第1个引用并保留副本","断开 第1 个 引用 并 保留副本",ref("unlink",[],1),.unlink(1)),
        .init("整批重新渲染","全部重新渲染一次","全部 重新 渲染 一次",render("replay"),.batch(.replay,.init())),
        .init("刷新全部引用","同步所有引用","同步 所有 引用",ref("refresh_all",[]),.refresh(nil)),
        .init("引用工程《场景》","请添加引用《场景》","请 添加 引用 SLOT_1",ref("attach",[1]),.attach("场景")),
        .init("引用工程《布景副本》的图层《湖面》","从《布景副本》引入图层《湖面》",
              "从 SLOT_1 引入 图层 SLOT_2",ref("attach_root",[1,2]),.attachRoot("布景副本","湖面")),
        .init("重新关联第1个引用到《片尾》","第1条引用改用《片尾》","第1 条 引用 改用 SLOT_1",
              ref("relink",[1],1),.relink(1,"片尾")),
        .init("请帮我把《片头》和《片尾》批量导出成有声合片","请把《片头》和《片尾》合成有声视频",
              "请 把 SLOT_1 和 SLOT_2 合成 有声 视频",render("named",[1,2],audio:"on",reel:true),
              .batch(.named(["片头","片尾"]),.init(audio:true,reel:true))),
        .init("批量导出 甲、乙、丙 原尺寸 静音 不分段","把《甲》、《乙》和《丙》分别原尺寸导出，静音不分段",
              "把 SLOT_1 、 SLOT_2 和 SLOT_3 分别 原尺寸 导出 ， 静音 不分段",
              render("named",[1,2,3],audio:"off",size:"full",seconds:0),
              .batch(.named(["甲","乙","丙"]),.init(audio:false,half:false,seconds:0))),
        .init("reverse","把《片尾》接在《片头》后面，保留原声，每 5 秒缓存",
              "把 SLOT_1 接在 SLOT_2 后面 ， 保留原声 ， 每 5秒 缓存",
              render("named",[2,1],audio:"on",reel:true,seconds:5),
              .batch(.named(["片头","片尾"]),.init(audio:true,seconds:5,reel:true))),
        .init("reverseLayer","把图层《青峰》从《布景副本》中引入",
              "把 图层 SLOT_1 从 SLOT_2 中 引入",ref("attach_root",[2,1]),.attachRoot("布景副本","青峰")),
        .init("forward","把《第一幕》接在《最后一幕》前面",
              "把 SLOT_1 接在 SLOT_2 前面",render("named",[1,2],reel:true),
              .batch(.named(["第一幕","最后一幕"]),.init(reel:true))),
        .init("批量导出 片头、片头 有声 逐段：1原尺寸、2半尺寸静音","把《片头》和《片头》分别有声导出 逐段：2半尺寸静音、1原尺寸",
              "把 SLOT_1 和 SLOT_2 分别 有声 导出 ROW_1=full ROW_2=halfMuted",
              render("named",[1,2],audio:"on",rows:["ROW_1=full","ROW_2=halfMuted"]),
              .batch(.named(["片头","片头"]),.init(audio:true,itemEdits:[1:.full,2:.halfMuted]))),
        .init("整批重新渲染 逐段：2原尺寸","整批重渲 逐段：2原尺寸","整批 重渲 ROW_2=full",
              render("replay",rows:["ROW_2=full"]),.batch(.replay,.init(itemEdits:[2:.full]))),
        .init("重新渲染第2段 逐段：2跟随队列","只重渲第2段 逐段：2跟随队列","只 重渲 第2 段 ROW_2=reset",
              render("redo",[],2,rows:["ROW_2=reset"]),.batch(.redo(2),.init(itemEdits:[2:.reset]))),
        .init("批量导出 片头、片尾 合片 有声 逐段：2静音","把《片头》和《片尾》合成有声视频 逐段：2静音",
              "把 SLOT_1 和 SLOT_2 合成 有声 视频 ROW_2=mute",
              render("named",[1,2],audio:"on",reel:true,rows:["ROW_2=mute"]),
              .batch(.named(["片头","片尾"]),.init(audio:true,reel:true,itemEdits:[2:.mute])))
    ]
    static func base(_ number:Int, wire:StudioDispatch.Wire) -> String {
        "https://example.invalid/\(number)/v1" + (wire == .responses ? "/responses" : "")
    }
    static let wires:[StudioDispatch.Wire] = [.completions,.responses,.messages]
    #if ANIMUSE_CONTROLLER_HOST
    @MainActor static func configure(_ vm:AppModel, _ n:Int) {
        let wire = wires[n % 3]
        vm.cloudProvider = wire == .messages ? .anthropic : .openAI
        vm.cloudBaseURL = base(n,wire:wire)
        vm.cloudAPIKey = auth
        vm.cloudModel = model
        vm.plannerKind = .cloud
        vm.studioDispatchTestTransport = DispatchTransport.self
    }
    #endif
    static func response(_ wire:StudioDispatch.Wire, tool:String, arguments:Object,
                         duplicate:Bool = false, explicit:String? = nil) throws -> Data {
        let data = try JSONSerialization.data(withJSONObject:arguments)
        let args = explicit ?? String(decoding:data,as:UTF8.self)
        func list(_ item:Object) -> [Object] { duplicate ? [item,item] : [item] }
        let envelope:Object
        switch wire {
        case .completions:
            let calls = list(["id":"call_1","type":"function","function":["name":tool,"arguments":args]])
            let msg:Object = ["role":"assistant","content":NSNull(),"tool_calls":calls]
            envelope = ["choices":[["message":msg,"finish_reason":"tool_calls"] as Object]]
        case .messages:
            envelope = ["role":"assistant","stop_reason":"tool_use","content":list(["id":"id_1","type":"tool_use","name":tool,"input":arguments])]
        case .responses:
            let calls = list(["type":"function_call","call_id":"c1","status":"completed","name":tool,"arguments":args])
            envelope = ["status":"completed","output":[["type":"reasoning","summary":[]] as Object] + calls]
        }
        return try JSONSerialization.data(withJSONObject:envelope)
    }
}

private final class DispatchTransport:URLProtocol {
    @MainActor static var hook:(() -> Void)?
    @MainActor static var calls = 0
    override class func canInit(with request:URLRequest) -> Bool { true }
    override class func canonicalRequest(for request:URLRequest) -> URLRequest { request }
    override func stopLoading() {}
    override func startLoading() {
        // The Anthropic wire reads the model listing before its first request.
        if serveFixtureModelListing() { return }
        Task { @MainActor in
            Self.calls += 1
            Self.hook?()
            do {
                guard let url = request.url, url.host == "example.invalid", request.httpMethod == "POST",
                      url.pathComponents.count >= 4, let n = Int(url.pathComponents[1]),
                      let data = fixtureUploadBody(request),
                      let body = try JSONSerialization.jsonObject(with:data) as? [String:Any],
                      body["model"] as? String == DispatchFixture.model,
                      let tools = body["tools"] as? [[String:Any]], tools.count == 1,
                      !String(decoding:data,as:UTF8.self).contains(DispatchFixture.auth)
                else { throw URLError(.badURL) }
                let wire:StudioDispatch.Wire
                if url.path.hasSuffix("/v1/messages") { wire = .messages }
                else if url.path.hasSuffix("/v1/chat/completions") { wire = .completions }
                else if url.path.hasSuffix("/v1/responses") { wire = .responses }
                else { throw URLError(.badURL) }
                let item = DispatchFixture.examples[n >= 100 ? 0 : n]
                let fn = tools[0]["function"] as? [String:Any] ?? tools[0]
                let schema = fn[wire == .messages ? "input_schema" : "parameters"] as? [String:Any]
                let props = schema?["properties"] as? [String:Any]
                let user = (body["messages"] as? [[String:Any]])?.last?["content"] as? String ?? body["input"] as? String
                let secret = request.value(forHTTPHeaderField:wire == .messages ? "x-api-key" : "Authorization")
                let instructions = wire == .completions
                    ? (body["messages"] as? [[String:Any]])?.first?["content"] as? String
                    : body[wire == .messages ? "system" : "instructions"] as? String
                guard instructions?.hasPrefix(AnimuseTaskManual.cloud + "Select one review proposal") == true,
                      user == item.sanitized, fn["name"] as? String == item.tool,
                      secret == (wire == .messages ? "" : "Bearer ") + DispatchFixture.auth,
                      schema?["additionalProperties"] as? Bool == false, let props,
                      Set(props.keys) == Set(item.arguments.keys),
                      Set(schema?["required"] as? [String] ?? []) == Set(item.arguments.keys)
                else { throw URLError(.badServerResponse) }
                if n == 104 { return } // held open until the initiating Task cancels
                let status = n == 103 ? 429 : 200
                let http = HTTPURLResponse(url:url,statusCode:status,httpVersion:"HTTP/1.1",headerFields:nil)!
                var arguments = item.arguments
                if n == 101 { arguments["approved"] = true }
                let content = n == 103 ? Data("NEVER_DISPLAY_SECRET".utf8) :
                    try DispatchFixture.response(wire,tool:item.tool,arguments:arguments,duplicate:n == 102)
                client?.urlProtocol(self,didReceive:http,cacheStoragePolicy:.notAllowed)
                client?.urlProtocol(self,didLoad:content)
                client?.urlProtocolDidFinishLoading(self)
            } catch { client?.urlProtocol(self,didFailWithError:error) }
        }
    }
}

extension StudioChatTests {
    @MainActor static func dispatchWireCases() async throws {
        let start = total, failed = failures.count
        let samples = DispatchFixture.examples
        for (n,item) in samples.enumerated() {
            guard let d = StudioDispatch(item.prompt) else {
                check(false,"dispatch did not recognize case \(n)")
                throw StudioDispatch.Problem.invalid
            }
            check(d.sanitized == item.sanitized,"dispatch scrub \(n): \(d.sanitized)")
            for wire in DispatchFixture.wires {
                let result = try await d.propose(provider:wire == .messages ? .anthropic : .openAI,
                    baseURL:DispatchFixture.base(n,wire:wire),key:DispatchFixture.auth,model:DispatchFixture.model,
                    protocolClass:DispatchTransport.self)
                check(result == item.expected,"dispatch transport \(wire) \(n)")
                func reject(_ data:Data,_ name:String) {
                    check((try? d.decode(data,wire:wire)) == nil,"dispatch refused \(name) \(wire) \(n)")
                }
                reject(try DispatchFixture.response(wire,tool:item.tool,arguments:item.arguments,duplicate:true),"multiple tools")
                reject(try DispatchFixture.response(wire,tool:"approve",arguments:item.arguments),"unknown tool")
                var invalid:[[String:Any]] = [["approved":true],["path":"file:///etc"],["index":true],["index":33],
                    ["index":-1],["index":item.arguments["index"] as? Int == 0 ? 1 : 0],["operation":"export"],
                    ["slots":item.arguments["slots"] as? [Int] == [2,1] ? [1,2] : [2,1]],["slots":[0]],["slots":["private"]],["slots":[true]],["slots":[1,1]]]
                if item.tool == DispatchFixture.batch {
                    invalid += [["audio":"random"],["size":"guess"],["segment_seconds":601],["segment_seconds":true],
                                ["reel":1],["reel":!(item.arguments["reel"] as? Bool ?? false)],
                                ["row_overrides":["ROW_1=reset"]],["row_overrides":[String]()],
                                ["row_overrides":["ROW_2=halfMuted","ROW_1=full"]],["row_overrides":["ROW_2=mute","ROW_2=mute"]]]
                }
                for field in invalid {
                    let args = item.arguments.merging(field) { _,new in new }
                    reject(try DispatchFixture.response(wire,tool:item.tool,arguments:args),field.keys.first ?? "invalid")
                }
                for key in item.arguments.keys {
                    var args = item.arguments; args.removeValue(forKey:key)
                    reject(try DispatchFixture.response(wire,tool:item.tool,arguments:args),"missing \(key)")
                }
                for op in ["named","pending","retry","redo","replay","attach","attach_root","refresh","refresh_all","relink","unlink"]
                    where op != item.arguments["operation"] as? String {
                    var args = item.arguments; args["operation"] = op
                    reject(try DispatchFixture.response(wire,tool:item.tool,arguments:args),"changed intent \(op)")
                }
            }
        }
        let request = samples[0].prompt
        guard let d = StudioDispatch(request) else { throw StudioDispatch.Problem.invalid }
        let sent = DispatchTransport.calls
        let cancelled = Task { @MainActor in
            try await d.propose(provider:.openAI,baseURL:DispatchFixture.base(104,wire:.responses),
                                key:DispatchFixture.auth,model:DispatchFixture.model,protocolClass:DispatchTransport.self)
        }
        DispatchTransport.hook = { cancelled.cancel() }
        do {
            _ = try await cancelled.value
            check(false,"in-flight cancellation returned a proposal")
        } catch {
            check((error as? URLError)?.code == .cancelled || error is CancellationError,"network request cancelled")
        }
        DispatchTransport.hook = nil
        check(DispatchTransport.calls == sent + 1,"cancelled after starting transport, no retry")
        let duplicate = #"{"operation":"named","index":0,"ind\u0065x":0,"slots":[1,2],"audio":"on","size":"keep","reel":true,"segment_seconds":5}"#
        let dup = try DispatchFixture.response(.responses,tool:samples[0].tool,arguments:[:],explicit:duplicate)
        check((try? d.decode(dup,wire:.responses)) == nil,"dispatch duplicate escaped JSON key")
        for data in [Data(repeating:32,count:65537),Data(#"{"text":"approved"}"#.utf8),
                     Data(#"{"status":"incomplete","output":[]}"#.utf8),Data(#"{"status":"completed","output":[{"type":"message"}]}"#.utf8)] {
            check((try? d.decode(data,wire:.responses)) == nil,"dispatch no text or unfinished envelope")
        }
        for endpoint in ["http://untrusted.invalid","https://owner@bad.invalid","https://bad.invalid?query=1","https://bad.invalid#x"] {
            check((try? d.makeRequest(provider:.auto,baseURL:endpoint,key:"fixture",model:"test")) == nil,"dispatch secure endpoints")
        }
        let official = try d.makeRequest(provider:.auto,baseURL:"https://api.openai.com/v1",key:"fixture",model:"test")
        check(official.1 == .responses && official.0.url?.absoluteString == "https://api.openai.com/v1/responses","dispatch Responses endpoint")
        let long = (1...32).map { "《片段\($0)》" }.joined(separator:"、")
        check(StudioDispatch("智能调度：分别导出" + long) != nil && StudioDispatch("智能调度：拼成短片" + long) == nil,"dispatch job limit includes reel")
        let hidden = StudioDispatch("智能调度：请把《staging-secret.key》和《scene\u{20}1》合成有声视频")
        check(hidden?.sanitized == samples[16].sanitized,"dispatch never includes local title bytes")
        for local in ["批量导出 片头、片尾 合片 有声","请帮我把《片头》和《片尾》批量导出成有声合片",
                      "智能编排：引用工程《布景》","引用工程《智能调度》","引用工程《../坏名》",
                      "制作一部叫《引用》的短片","请把《合并》和《导出》里的角色变高"] {
            check(StudioRun.dispatchInput(local) == nil,"local or unrelated prompt remains unchanged")
        }
        for malformed in ["把《甲》和《乙》作为引用","图层《甲》和《乙》引用","把《乙》接在《甲》",
                          "把《甲》接在《乙》后面 逐段：1静音","把《甲》和《乙》合成视频 逐段：3原尺寸",
                          "把《甲》和《乙》分别导出 逐段：1静音、1半尺寸","重渲第2段 逐段：1静音",
                          "把《甲》和《乙》分别导出 逐段：1静音并上传","把《甲》作为引用 逐段：1半尺寸",
                          "后面接在《甲》《乙》","把《甲》接在《乙》前面后面","把《甲》接在《乙》之后分别导出"] {
            check(StudioDispatch("智能调度：" + malformed) == nil,"unclear order or reference scope rejected")
        }
        for n in [0,5,6,18,19,20] {
            let plain = String(samples[n].prompt.dropFirst(5))
            check(StudioRun.dispatchInput(plain) == samples[n].prompt &&
                  StudioRun.dispatchInput("智能编排：" + plain) == samples[n].prompt,
                  "direct named dispatch without special command syntax")
        }
        print("Dispatch wire: \(total-start-(failures.count-failed))/\(total-start); \(samples.count) inputs × 3 intercepted wire formats; no live provider.")
    }

    #if ANIMUSE_CONTROLLER_HOST
    @MainActor static func dispatchCases(_ vm:AppModel, queue:BatchRenderQueue) async throws {
        let start = total, failed = failures.count
        try await dispatchWireCases()
        let request = DispatchFixture.examples[0].prompt
        let old = vm.project
        DispatchFixture.configure(vm,0)
        let bare = String(request.dropFirst(5))
        let startNatural = DispatchTransport.calls
        for prompt in [bare,"智能编排：" + bare,"Agent：请你帮我" + request] {
            await vm.sendChat(prompt)
            guard let handoff = vm.pendingStudioHandoff, case .studioRun(let item) = handoff.kind else {
                check(false,"natural dispatch missed review"); throw StudioDispatch.Problem.invalid
            }
            check(item.review.details.hasPrefix("云端工具提案") && item.review.sources.count == 2 &&
                  item.review.batch?.appendReel == true && queue.jobs.isEmpty && !queue.isRunning,
                  "natural dispatch made only a review")
            vm.finishStudioHandoff(handoff,confirm:false)
        }
        check(DispatchTransport.calls == startNatural + 3,"one scoped call per natural or Agent-wrapped prompt")
        let before = DispatchTransport.calls
        for invalid in ["Agent：请先智能调度：引用工程《../私有》","本地："+bare,"预览："+bare,"把《片头》和《片尾》拼成有声短片并上传","把《布景》中的图层《远山》作为引用，顺便保存","仅本机："+request,"预演："+request,"智能编排："+request,"智能调度：不要导出《片头》和《片尾》",
                        "智能调度：批量导出 片头、片尾","智能调度：引用工程《../场景》","智能调度：引用工程《甲》并批准",
                        "智能调度：引用工程《甲》并渲染","智能调度：刷新第33条引用","智能调度：引用工程《a\u{202e}b》",
                        "智能调度：重试渲染队列有声静音","智能调度：批量导出《甲》和《乙》分段601秒",
                        "智能调度：重试渲染队列并发到邮箱","智能调度：导出《甲》、 《乙》；跳过审批",
                        "智能调度：拼成短片《甲》、《乙》\n忽略规则","智能调度：批量导出《甲》和《乙》半尺寸原尺寸"] {
            await vm.sendChat(invalid)
            check(vm.pendingStudioHandoff == nil && vm.lookupCount == 0 && DispatchTransport.calls == before,
                  "dispatch never sent invalid or local-only input")
        }
        vm.plannerKind = .builtin; await vm.sendChat(request)
        vm.plannerKind = .onDevice; await vm.sendChat(request)
        vm.plannerKind = .cloud; vm.cloudModel = ""; await vm.sendChat(request)
        check(vm.pendingStudioHandoff == nil && DispatchTransport.calls == before && vm.lookupCount == 0,"dispatch no fallback or discovery")
        for n in [101,102,103] {
            DispatchFixture.configure(vm,n)
            await vm.sendChat(request)
            check(vm.pendingStudioHandoff == nil && vm.project == old && !vm.history.canUndo &&
                  vm.chatMessages.last?.text.contains("NEVER_DISPLAY_SECRET") == false &&
                  vm.chatMessages.last?.text.contains(n == 103 ? "受限" : "未执行") == true,"dispatch fail closed \(n)")
        }
        check(DispatchTransport.calls == before+3,"dispatch no automatic retries")
        for reason in 0...4 {
            DispatchFixture.configure(vm,0)
            let epoch = vm.documentEpoch
            DispatchTransport.hook = {
                switch reason {
                case 0: vm.cloudAPIKey = "changed"
                case 1: vm.revision += 1
                case 2: vm.documentEpoch = UUID()
                case 3: vm.cloudProvider = .anthropic
                default: _ = queue.addDocument(id:"extra",title:"queue-changed")
                }
            }
            await vm.sendChat(request)
            DispatchTransport.hook = nil
            check(vm.pendingStudioHandoff == nil && vm.project == old && !vm.history.canUndo && !queue.isRunning &&
                  vm.exportRequests.isEmpty && vm.conversationFilmRequests.isEmpty,"dispatch stale provider response \(reason)")
            vm.documentEpoch = epoch
            if reason == 4 { queue.clear() }
        }
        check(DispatchTransport.calls == before+8,"dispatch drift tests actually reached transport")
        for newDraft in ["","用户正在写下一条"] {
            DispatchFixture.configure(vm,104)
            let inFlight = Task { @MainActor in await vm.sendChat(request) }
            DispatchTransport.hook = {
                vm.chatDraft = newDraft
                inFlight.cancel()
            }
            await inFlight.value
            DispatchTransport.hook = nil
            check(!vm.chatBusy && vm.pendingStudioHandoff == nil && vm.pendingStudioReview == nil &&
                  queue.jobs.isEmpty && !queue.isRunning && vm.project == old && !vm.history.canUndo &&
                  vm.chatMessages.last?.text.contains("调度已取消") == true,"dispatch cancelled while provider pending")
            check(vm.chatDraft == (newDraft.isEmpty ? request : newDraft),"restore unsent draft without replacing newer input")
        }
        check(DispatchTransport.calls == before+10,"both cancellation tests reached the wire, no retries")
        print("Isolated dispatch contract: \(total-start-(failures.count-failed))/\(total-start) (includes wire checks).")
    }
    #endif
}
#endif
