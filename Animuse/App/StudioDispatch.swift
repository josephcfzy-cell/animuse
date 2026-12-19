import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// A separate, opt-in tool channel. A general planner plan, pasted JSON or
/// model reply cannot call these tools, and the tools can only request a review.
/// Only the small vocabulary below, generated slot numbers and bounded numeric
/// arguments reach the provider. Never include the project or planner context.
struct StudioDispatch {
    static let usage = "请用「智能调度：把《片头》和《片尾》按顺序拼成有声短片」或「智能调度：把《布景》中的图层《远山》作为引用」。每次只安排一件事。名称留在本机，确认后才执行。"
    static let unavailable = "智能调度需要已选好的云端工具模型。也可直接发送「批量导出 片头、片尾 合片」或「引用工程《布景》」，全程在本机办理。"
    static let rejected = "模型没有给出与要求一致的单个工具调用。本轮未执行。"
    static func claims(_ text:String) -> Bool { text.filter { !$0.isWhitespace }.contains("智能调度") }

    enum Problem: Error { case invalid }
    private static let batch = "propose_render_queue"
    private static let reference = "propose_project_reference"
    private static let vocabulary = [
        "请","帮我","麻烦","给我","我想","需要","想要","能否","可以","一下","吧","把","将","从","为","到","至","为我","放到","换到","里","中","里面","的","和","与","及","还有","以及","并","同时","按顺序","依次","分别","按这个顺序","按次序","一起","单独","只","各自","做成","生成","做","成","一个","一部","一条","一段","一支","本机","当前","工程","项目","本地","已保存","本片","画面","素材","短片","动画","视频","成片","MP4","mp4","片段","个","条","段","组","项","、","，",",","。","！","!",
        "批量","批处理","导出","输出","渲染","出片","队列","任务","开始","启动","继续","执行","运行","剩余","待处理","待渲染","重试","补跑","补渲","没跑完","还没完成","未完成","失败","失败项","整批","全部","所有","重新","再跑一次","重跑","重渲","重做","再","一次",
        "有声","带声","带上声音","保留声音","保留音轨","保留原声","保留音频","静音","无声","去掉声音","关闭声音","去掉音轨","不带声音","不带音频","半尺寸","尺寸减半","分辨率减半","缩小一半","半分辨率","原尺寸","原分辨率","全尺寸","合片","合并","合成","拼成","拼接","连成","剪成","拼在一起","串成","接在","前面","后面","之前","之后","不分段","每","分段","缓存","一段","切段",
        "跨工程","跨项目","图层","顶层","顶层组","图层组","引用","关联","链接","引入","作为","添加","建立","创建","新增","接入","刷新","同步","更新","逐级","依赖","重新关联","重新链接","替换为","改到","改成","改用","更换","指向","解除","取消关联","断开","解绑","保留副本","来源","源工程"
    ].sorted { $0.count > $1.count }

    private let names:[String]
    private let slotOrder:[Int]
    private let words:Set<String>
    private let ordinal:Int
    private let options:StudioRun.Options
    private let tool:String
    let sanitized:String

    init?(_ text:String) {
        guard text.hasPrefix("智能调度：") || text.hasPrefix("智能调度:"), text.utf8.count <= 2048,
              text.rangeOfCharacter(from:.controlCharacters) == nil else { return nil }
        var opts = StudioRun.Options()
        var body = String(text.dropFirst(5))
        guard StudioRun.takeItemEdits(&body,into:&opts) else { return nil }
        var rest = body[...]
        var tokens = [String](), names = [String](), ordinal = 0
        while !rest.isEmpty {
            if rest.first?.isWhitespace == true { rest.removeFirst(); continue }
            guard tokens.count < 144 else { return nil }
            if rest.first == "《" {
                guard names.count < 32, let end = rest.firstIndex(of:"》"),
                      let local = StudioRun.name(String(rest[rest.startIndex...end])),
                      local.range(of:#"[\u202A-\u202E\u2066-\u2069]"#,options:.regularExpression) == nil else { return nil }
                names.append(local)
                tokens.append("SLOT_\(names.count)")
                rest = rest[rest.index(after:end)...]
                continue
            }
            let numbered = rest.first == "第"
            let number = rest.dropFirst(numbered ? 1 : 0).drop(while: { $0.isWhitespace })
            let digits = number.prefix { $0.isASCII && $0.isNumber }
            if numbered || !digits.isEmpty {
                guard digits.count <= 3, digits.first != "0", let n = Int(digits) else { return nil }
                rest = number.dropFirst(digits.count).drop(while: { $0.isWhitespace })
                if numbered {
                    guard ordinal == 0, n <= 32 else { return nil }
                    ordinal = n
                    tokens.append("第\(n)")
                } else {
                    guard rest.first == "秒", opts.seconds == nil, n <= 600,
                          tokens.last == "每" || tokens.last == "分段" else { return nil }
                    rest.removeFirst()
                    opts.seconds = n
                    tokens.append("\(n)秒")
                }
                continue
            }
            guard let word = Self.vocabulary.first(where:{ rest.hasPrefix($0) }) else { return nil }
            switch word {
            case "有声","带声","带上声音","保留声音","保留音轨","保留原声","保留音频":
                guard opts.audio == nil else { return nil }; opts.audio = true
            case "静音","无声","去掉声音","关闭声音","去掉音轨","不带声音","不带音频":
                guard opts.audio == nil else { return nil }; opts.audio = false
            case "半尺寸","尺寸减半","分辨率减半","缩小一半","半分辨率":
                guard opts.half == nil else { return nil }; opts.half = true
            case "原尺寸","原分辨率","全尺寸":
                guard opts.half == nil else { return nil }; opts.half = false
            case "不分段":
                guard opts.seconds == nil else { return nil }; opts.seconds = 0
            case "合片","合并","合成","拼成","拼接","连成","剪成","拼在一起","串成","接在":
                opts.reel = true
            default: break
            }
            tokens.append(word)
            rest.removeFirst(word.count)
        }
        let words = Set(tokens)
        func any(_ tokens:String...) -> Bool { !words.isDisjoint(with:tokens) }
        let reference = any("引用","关联","链接","引入","重新关联","重新链接","取消关联")
        let render = any("导出","输出","渲染","出片","队列","补渲","重渲","待渲染") || opts.reel
        guard reference != render else { return nil }
        var order = names.indices.map { $0+1 }
        if reference {
            guard names.count <= 2, opts == StudioRun.Options() else { return nil }
            // Two projects do not imply a whole-project and a layer. A
            // reversed mention is valid only with an explicit source marker.
            if names.count == 2 {
                guard let layer = tokens.firstIndex(where:{ ["图层","顶层","顶层组","图层组"].contains($0) }),
                      let first = tokens.firstIndex(of:"SLOT_1"), let last = tokens.firstIndex(of:"SLOT_2")
                else { return nil }
                if layer < first {
                    guard let from = tokens.firstIndex(of:"从"), from > first, from < last else { return nil }
                    order.reverse()
                }
            }
        } else {
            let positions = tokens.filter { ["前面","后面","之前","之后"].contains($0) }
            if any("接在") || !positions.isEmpty {
                // For per-row commands require an explicit forward list;
                // "A after B, mute 1" could refer to either A or B.
                guard opts.itemEdits.isEmpty, names.count == 2, positions.count == 1, tokens.filter({ $0 == "接在" }).count == 1,
                      let first = tokens.firstIndex(of:"SLOT_1"), let end = tokens.firstIndex(of:positions[0]), first < end,
                      tokens[first...end].elementsEqual(["SLOT_1","接在","SLOT_2",positions[0]])
                else { return nil }
                if any("后面","之后") { order.reverse() }
            }
            guard names.count != 1, names.count + (opts.reel ? 1 : 0) <= 32,
                  names.isEmpty || opts.itemEdits.keys.allSatisfy({ $0 <= names.count }),
                  ordinal == 0 || opts.itemEdits.keys.allSatisfy({ $0 == ordinal }),
                  !opts.reel || !any("分别","单独","各自"),
                  !any("每","分段") || (opts.seconds ?? 0) > 0 else { return nil }
        }
        self.names = order.map { names[$0-1] }
        slotOrder = order
        self.words = words
        self.ordinal = ordinal
        options = opts
        tool = reference ? Self.reference : Self.batch
        sanitized = (tokens + opts.rowTokens).joined(separator:" ")
    }

    private struct Arguments: Decodable {
        let operation:String
        let slots:[Int]
        let index:Int
        let audio:String?
        let size:String?
        let reel:Bool?
        let segment_seconds:Int?
        let row_overrides:[String]?
    }

    /// Bind only positional aliases authored in the current message. Reject
    /// an unrequested reordering, wider scope, unstated option or different
    /// operation. No input can contain paths, authority, a file ID or a URL.
    private func resolve(_ body:[String:Any]) throws -> StudioRun.Request {
        let fields = Set(["operation","slots","index"])
        var required = tool == Self.batch ? fields.union(["audio","size","reel","segment_seconds"]) : fields
        if !options.itemEdits.isEmpty { required.insert("row_overrides") }
        guard Set(body.keys) == required,
              let args = try? JSONDecoder().decode(Arguments.self,from:JSONSerialization.data(withJSONObject:body)),
              args.slots == slotOrder, args.index == ordinal,
              (args.row_overrides ?? []) == options.rowTokens else { throw Problem.invalid }
        func any(_ values:String...) -> Bool { !words.isDisjoint(with:values) }
        let all = any("整批","全部","所有")
        guard !all || ordinal == 0 else { throw Problem.invalid }
        if tool == Self.reference {
            let refresh = any("刷新","同步","更新")
            let relink = any("重新关联","重新链接","替换为","改到","改成","改用","更换","指向","换到","重新")
            let unlink = any("解除","取消关联","断开","解绑")
            let layer = any("图层","顶层","顶层组","图层组")
            guard [refresh,relink,unlink].filter({ $0 }).count <= 1, !layer || names.count == 2 else { throw Problem.invalid }
            switch args.operation {
            case "attach" where names.count == 1 && ordinal == 0 && !all && !refresh && !relink && !unlink:
                return .attach(names[0])
            case "attach_root" where names.count == 2 && ordinal == 0 && !all && !refresh && !relink && !unlink:
                return .attachRoot(names[0],names[1])
            case "relink" where names.count == 1 && ordinal > 0 && relink:
                return .relink(ordinal,names[0])
            case "unlink" where names.isEmpty && ordinal > 0 && unlink: return .unlink(ordinal)
            case "refresh" where names.isEmpty && ordinal > 0 && refresh: return .refresh(ordinal)
            case "refresh_all" where names.isEmpty && all && refresh: return .refresh(nil)
            default: throw Problem.invalid
            }
        }
        guard args.audio == (options.audio.map { $0 ? "on" : "off" } ?? "keep"),
              args.size == (options.half.map { $0 ? "half" : "full" } ?? "keep"),
              args.reel == options.reel, args.segment_seconds == (options.seconds ?? -1) else { throw Problem.invalid }
        let retry = any("重试","补跑","补渲","没跑完","还没完成","未完成","失败","失败项")
        let repeatJob = any("重新","再跑一次","重跑","重渲","重做")
        let queue = any("队列","任务","待处理","待渲染","剩余")
        switch args.operation {
        case "named" where !names.isEmpty && ordinal == 0 && !retry && !repeatJob && !all:
            return .batch(.named(names),options)
        case "pending" where names.isEmpty && ordinal == 0 && queue && !retry && !repeatJob && !all &&
            any("开始","启动","继续","执行","运行","导出","输出"):
            return .batch(.pending,options)
        case "retry" where names.isEmpty && ordinal == 0 && retry: return .batch(.retry,options)
        case "replay" where names.isEmpty && all && repeatJob && !retry: return .batch(.replay,options)
        case "redo" where names.isEmpty && ordinal > 0 && repeatJob && !retry: return .batch(.redo(ordinal),options)
        default: throw Problem.invalid
        }
    }
}

extension StudioDispatch {
    enum Wire { case completions, responses, messages }

    private var schema:[String:Any] {
        let operations = tool == Self.batch ? ["named","pending","retry","redo","replay"] :
            ["attach","attach_root","refresh","refresh_all","relink","unlink"]
        var properties:[String:Any] = [
            "operation":["type":"string","enum":operations] as [String:Any],
            "slots":["type":"array","items":["type":"integer"],"description":"Every SLOT_N exactly once as integers. List clips in playback order (A after B is [2,1]); for a reference list project first, then layer. Use [] when none."] as [String:Any],
            "index":["type":"integer","description":"Explicit ordinal 第N only, 1..32, otherwise 0."]
        ]
        if tool == Self.batch {
            properties["audio"] = ["type":"string","enum":["keep","on","off"]] as [String:Any]
            properties["size"] = ["type":"string","enum":["keep","half","full"]] as [String:Any]
            properties["reel"] = ["type":"boolean","description":"True only for an explicit joined film."]
            properties["segment_seconds"] = ["type":"integer","description":"-1 if unspecified, 0 for 不分段 or explicit seconds 1..600."]
            if !options.itemEdits.isEmpty {
                properties["row_overrides"] = [
                    "type":"array",
                    "items":["type":"string","enum":options.rowTokens] as [String:Any],
                    "description":"Copy all ROW_N=... tokens verbatim, in order. N is a queue position, not index or SLOT_N. Never change global audio or size because of these tokens."
                ] as [String:Any]
            }
        }
        return ["type":"object","additionalProperties":false,"properties":properties,"required":properties.keys.sorted()]
    }

    static func endpoint(provider:CloudProvider,baseURL:String,key:String,model:String) throws -> (CloudProvider,URL,String) {
        let wire = CloudProvider.resolved(provider,baseURL:baseURL)
        let base = CloudWire.trimmedBase(baseURL)
        guard !key.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty,
              key.rangeOfCharacter(from:.controlCharacters) == nil,
              !model.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty,
              let address = URL(string:base), address.scheme?.lowercased() == "https", address.host?.isEmpty == false,
              address.user == nil, address.password == nil, address.query == nil, address.fragment == nil
        else { throw PlannerError.notConfigured }
        return (wire,address,base)
    }

    static func responsesURL(_ address:URL) -> URL? {
        guard address.host?.lowercased() == "api.openai.com" || address.path.hasSuffix("/responses") else { return nil }
        let root = address.path.isEmpty || address.path == "/" ? address.appendingPathComponent("v1") : address
        return root.path.hasSuffix("/responses") ? root : root.appendingPathComponent("responses")
    }

    func makeRequest(provider:CloudProvider, baseURL:String, key:String, model:String,
                     generation:CloudWire.Generation = .init()) throws -> (URLRequest,Wire) {
        let (wire,address,base) = try Self.endpoint(provider:provider,baseURL:baseURL,key:key,model:model)
        let instructions = "Select one review proposal matching the entire request. Never claim execution. Do not invent inputs. If ambiguous or incompatible, do not call a tool."
        let description = tool == Self.batch
            ? "Propose a local MP4 batch. named: two or more projects in given order. pending: start waiting jobs. retry: only unfinished jobs. redo: one numbered clip. replay: rerun all. For audio and size use keep unless explicitly specified."
            : "Propose an editable local reference. attach: one project. attach_root: named project then its top layer or group. refresh: one numbered reference. refresh_all: all and dependencies. relink: point a numbered reference to one replacement. unlink: detach a numbered reference keeping local artwork."
        var input = CloudWire.ChatInput(provider:wire,baseURL:base,apiKey:key,model:model,system:instructions,user:sanitized)
        input.generation.requiredMaxTokens = generation.maxTokens
        var req = CloudWire.chatRequest(input)
        guard let url = CloudWire.chatURL(provider:wire,baseURL:base), req.url == url,
              let original = req.httpBody, var object = try? JSONSerialization.jsonObject(with:original) as? [String:Any]
        else { throw PlannerError.notConfigured }
        let protocolKind:Wire
        if wire == .anthropic {
            protocolKind = .messages
            object["tools"] = [["name":tool,"description":description,"input_schema":schema] as [String:Any]]
            object["tool_choice"] = ["type":"auto","disable_parallel_tool_use":true] as [String:Any]
        } else if let responses = Self.responsesURL(address) {
            protocolKind = .responses
            req.url = responses
            object = ["model":model,"instructions":AnimuseTaskManual.instructions(instructions),"input":sanitized,"store":false,
                      "parallel_tool_calls":false,"tool_choice":"auto",
                      "tools":[["type":"function","name":tool,"description":description,"parameters":schema,"strict":true] as [String:Any]]]
        } else {
            protocolKind = .completions
            let function:[String:Any] = ["name":tool,"description":description,"parameters":schema]
            object["tools"] = [["type":"function","function":function] as [String:Any]]
            object["tool_choice"] = "auto"
            object["parallel_tool_calls"] = false
        }
        try CloudWire.applyGeneration(generation,provider:wire,baseURL:base,model:model,
                                      responses:protocolKind == .responses,tools:true,to:&object)
        req.timeoutInterval = 45
        req.httpBody = try JSONSerialization.data(withJSONObject:object)
        return (req,protocolKind)
    }

    /// JSONSerialization accepts duplicate keys (last value wins). Count raw
    /// members outside strings before decoding; a collapsed key is ambiguous.
    static func object(_ data:Data, envelope:Bool = false) throws -> [String:Any] {
        var members = 0, nested = 0, quoted = false, escaped = false
        guard data.count <= (envelope ? CloudWire.responseByteLimit : 65536),
              String(data:data,encoding:.utf8) != nil else { throw Problem.invalid }
        for c in data {
            if escaped { escaped = false; continue }
            if quoted && c == 92 { escaped = true; continue }
            if c == 34 { quoted.toggle(); continue }
            if !quoted {
                if c == 58 { members += 1 }
                if c == 91 || c == 123 { nested += 1 }
                if c == 93 || c == 125 { nested -= 1 }
                guard (0...24).contains(nested), members <= 512 else { throw Problem.invalid }
            }
        }
        func count(_ value:Any) -> Int {
            if let d = value as? [String:Any] { return d.values.reduce(d.count) { $0 + count($1) } }
            if let a = value as? [Any] { return a.reduce(0) { $0 + count($1) } }
            return 0
        }
        guard let object = try? JSONSerialization.jsonObject(with:data) as? [String:Any], count(object) == members
        else { throw Problem.invalid }
        return object
    }

    func decode(_ data:Data, wire:Wire) throws -> StudioRun.Request {
        let response = try Self.object(data,envelope:true)
        func fromJSON(_ call:[String:Any]) throws -> StudioRun.Request {
            guard call["name"] as? String == tool, let text = call["arguments"] as? String, text.utf8.count <= 2048
            else { throw Problem.invalid }
            return try resolve(Self.object(Data(text.utf8)))
        }
        switch wire {
        case .completions:
            guard let choices = response["choices"] as? [[String:Any]], choices.count == 1,
                  choices[0]["finish_reason"] as? String == "tool_calls",
                  let message = choices[0]["message"] as? [String:Any], message["role"] as? String == "assistant",
                  message["content"] == nil || message["content"] is NSNull || message["content"] as? String == "",
                  message["refusal"] == nil || message["refusal"] is NSNull,
                  message["function_call"] == nil || message["function_call"] is NSNull,
                  let calls = message["tool_calls"] as? [[String:Any]], calls.count == 1,
                  calls[0]["type"] as? String == "function", let function = calls[0]["function"] as? [String:Any]
            else { throw Problem.invalid }
            return try fromJSON(function)
        case .responses:
            guard response["status"] as? String == "completed", let output = response["output"] as? [[String:Any]]
            else { throw Problem.invalid }
            let calls = output.filter { $0["type"] as? String != "reasoning" }
            guard calls.count == 1, calls[0]["type"] as? String == "function_call",
                  calls[0]["status"] == nil || calls[0]["status"] as? String == "completed" else { throw Problem.invalid }
            return try fromJSON(calls[0])
        case .messages:
            let parts = Self.messageToolBlocks(response)
            guard response["stop_reason"] as? String == "tool_use", response["role"] as? String == "assistant", parts.count == 1,
                  parts[0]["type"] as? String == "tool_use", parts[0]["name"] as? String == tool,
                  let values = parts[0]["input"] as? [String:Any] else { throw Problem.invalid }
            return try resolve(values)
        }
    }

    static func messageToolBlocks(_ response:[String:Any]) -> [[String:Any]] {
        (response["content"] as? [[String:Any]] ?? []).filter {
            !["thinking","redacted_thinking"].contains($0["type"] as? String ?? "")
        }
    }

    static func resolveGeneration(_ generation:CloudWire.Generation, provider:CloudProvider, baseURL:String,
                                  key:String, model:String, protocolClass:AnyClass?) async throws -> CloudWire.Generation {
        let (wire,_,base) = try endpoint(provider:provider,baseURL:baseURL,key:key,model:model)
        guard wire == .anthropic, generation.maxTokens == nil else { return generation }
        let config = URLSessionConfiguration.ephemeral
        if let protocolClass { config.protocolClasses = [protocolClass] }
        config.timeoutIntervalForResource = 25
        let session = URLSession(configuration:config)
        defer { session.finishTasksAndInvalidate() }
        return try await CloudWire.resolveGeneration(generation,provider:wire,baseURL:base,key:key,model:model,session:session)
    }

    func propose(provider:CloudProvider, baseURL:String, key:String, model:String,
                 generation:CloudWire.Generation = .init(),
                 protocolClass:AnyClass? = nil) async throws -> StudioRun.Request {
        try Task.checkCancellation()
        let options = try await Self.resolveGeneration(generation,provider:provider,baseURL:baseURL,key:key,
                                                       model:model,protocolClass:protocolClass)
        let (req,wire) = try makeRequest(provider:provider,baseURL:baseURL,key:key,model:model,generation:options)
        return try decode(await Self.send(req,protocolClass:protocolClass),wire:wire)
    }

    static func send(_ req:URLRequest,protocolClass:AnyClass? = nil,resourceTimeout:TimeInterval = 60) async throws -> Data {
        try Task.checkCancellation()
        let limit = CloudWire.responseByteLimit

        let config = URLSessionConfiguration.ephemeral
        if let protocolClass { config.protocolClasses = [protocolClass] }
        config.urlCache = nil
        config.httpCookieStorage = nil
        config.urlCredentialStorage = nil
        config.timeoutIntervalForResource = resourceTimeout
        let session = URLSession(configuration:config)
        // Injected URLProtocol fixtures deliver complete, bounded JSON. On
        // Darwin, AsyncBytes uses a streaming task which may change the
        // request-body representation and race a fixture's callbacks.
        // Keep the streaming memory bound for real provider requests.
        if protocolClass != nil {
            defer { session.finishTasksAndInvalidate() }
            let (data,response) = try await session.data(for:req,delegate:NoDispatchRedirect())
            guard let http = response as? HTTPURLResponse, response.expectedContentLength <= Int64(limit),
                  data.count <= limit else { throw Problem.invalid }
            guard (200..<300).contains(http.statusCode) else { throw PlannerError.badStatus(String(http.statusCode)) }
            try Task.checkCancellation()
            return data
        }
        #if canImport(FoundationNetworking)
        // data(for:) already cancels its URLSessionTask on Task.cancel().
        // Corelibs may resume the Swift continuation before its completion
        // callback unwinds. Cancelling the session there races that callback.
        defer { session.finishTasksAndInvalidate() }
        #else
        // An early stop in the bounded AsyncBytes reader must end the stream.
        defer { session.invalidateAndCancel() }
        #endif
        func validate(_ response:URLResponse) throws {
            guard let http = response as? HTTPURLResponse, response.expectedContentLength <= Int64(limit) else { throw Problem.invalid }
            guard (200..<300).contains(http.statusCode) else { throw PlannerError.badStatus(String(http.statusCode)) }
        }
        #if canImport(FoundationNetworking)
        let (data,response) = try await session.data(for:req,delegate:NoDispatchRedirect())
        try validate(response)
        guard data.count <= limit else { throw Problem.invalid }
        #else
        let (bytes,response) = try await session.bytes(for:req,delegate:NoDispatchRedirect())
        try validate(response)
        var data = Data()
        for try await byte in bytes {
            guard data.count < limit else { throw Problem.invalid }
            if data.count % 1024 == 0 { try Task.checkCancellation() }
            data.append(byte)
        }
        #endif
        try Task.checkCancellation()
        return data
    }
}

private final class NoDispatchRedirect:NSObject, URLSessionTaskDelegate {
    func urlSession(_ session:URLSession, task:URLSessionTask, willPerformHTTPRedirection response:HTTPURLResponse,
                    newRequest request:URLRequest, completionHandler:@escaping @Sendable (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}
