import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
enum FilmRequestError: LocalizedError {
    case busy, noModel, notConfigured, unavailable, timeout, failed, stale, tooLarge, badResponse, cutOff, status(Int)

    var errorDescription: String? {
        switch self {
        case .busy: return "另一条生成任务尚未结束，请稍后再试。"
        case .tooLarge: return "分镜或美术内容过长，请只保留完整的 JSON。"
        case .badResponse: return "模型没有返回可读取的分镜或美术 JSON。"
        case .cutOff: return "服务商在模型输出上限处截断了回答。请缩短要求，或换用输出上限更高的模型。"
        case .noModel: return "请先在设置里探测或手填对话模型，并重新尝试原创分镜。"
        case .notConfigured: return "请在设置中填写有效的 HTTPS 云端地址和密钥。"
        case .unavailable: return "端侧模型暂不可用。"
        case .timeout: return "云端请求超时，未自动重试。请检查网络并重新尝试原创分镜。"
        case .failed: return "没有取得完整分镜。请精简故事后重试，并重新尝试原创分镜。"
        case .stale: return "工程或模型设置已改变，请重新生成分镜。"
        case .status(401), .status(403): return "云端认证失败，请核对密钥和模型访问权限。"
        case .status(429): return "云端请求受限，请稍后重试并重新尝试原创分镜。"
        case .status(let code): return "模型服务未能返回分镜（HTTP \(code)）。"
        }
    }
}

enum FilmCloudPlanner {
    // The response may also contain the provider's metadata and JSON string escapes.
    static let envelopeLimit = CloudWire.responseByteLimit

    enum Budget {
        case storyboard, artwork
        // A drawing is written in one piece, so nothing arrives until it is
        // finished and the idle wait has to cover the whole of it. The longest
        // of six actor drawings on 2026-12-18 took 63 seconds for 6700 tokens.
        var idle: TimeInterval { self == .artwork ? 180 : 45 }
        var total: TimeInterval { self == .artwork ? 300 : 60 }
    }

    static func text(_ input: CloudWire.ChatInput, budget:Budget = .storyboard,
                     protocolClass:AnyClass? = nil, directorBoard:Bool = false,
                     artStage:String? = nil) async throws -> String {
        try Task.checkCancellation()
        guard !input.apiKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              let url = CloudWire.chatURL(provider: input.provider, baseURL: input.baseURL),
              url.scheme?.lowercased() == "https", url.host?.isEmpty == false,
              url.user == nil, url.password == nil, url.query == nil, url.fragment == nil else {
            throw FilmRequestError.notConfigured
        }
        let config = URLSessionConfiguration.ephemeral
        // Tests exercise URLSession and the real provider decoder without transmitting a story.
        if let protocolClass { config.protocolClasses = [protocolClass] }
        config.urlCache = nil
        config.httpCookieStorage = nil
        config.urlCredentialStorage = nil
        let thorough = input.generation.reasoning == .deep || input.generation.reasoning == .maximum
        // A six-shot board took 177 s to arrive as a single Messages
        // response. Allow that gateway the full artwork window to start.
        let messages = CloudWire.GLM54Messages.matches(input.provider,input.baseURL,input.model)
        #if ANIMUSE_FILM_HOST
        if GLM54LiveTest.enabled {
            guard messages,protocolClass==nil,input.reviewPNGs.isEmpty ||
                  (GLM54LiveTest.ownInk && input.reviewPNGs.count==1 &&
                   GLM54LiveTest.proofStages.contains(artStage ?? "")) else { throw FilmRequestError.notConfigured }
        }
        #endif
        // A complete nine-shot board can take the Messages gateway
        // beyond five minutes before the first byte. Extend just this
        // request, without retrying a potentially billable timeout.
        // A 16k scenery response already took 219 s on this gateway.
        // Let larger boards and sheets finish before the first byte.
        let boardWait:TimeInterval = (input.generation.maxTokens ?? 0) >= 32768 ? 600 : 420
        let wait = messages ? (directorBoard || budget == .artwork ? boardWait : Budget.artwork.total) : budget.idle
        config.timeoutIntervalForRequest = thorough ? max(wait,180) : wait
        config.timeoutIntervalForResource = thorough ? max(budget.total,600) : max(budget.total,wait)
        let session = URLSession(configuration: config)
        // Fixtures use complete JSON responses. Avoid cancelling a
        // completed URLProtocol callback while its continuation unwinds.
        defer {
            if protocolClass != nil { session.finishTasksAndInvalidate() }
            else { session.invalidateAndCancel() }
        }
        var modelInput = input
        do {
            modelInput.generation = try await CloudWire.resolveGeneration(input.generation,provider:input.provider,
                baseURL:input.baseURL,key:input.apiKey,model:input.model,session:session)
        } catch PlannerError.badStatus(let status) {
            guard let code = Int(status) else { throw FilmRequestError.badResponse }
            throw FilmRequestError.status(code)
        }
        var request = CloudWire.chatRequest(modelInput)
        guard request.url == url, request.httpBody != nil else { throw FilmRequestError.notConfigured }
        request.timeoutInterval = config.timeoutIntervalForRequest
        // The transfer itself, unchanged for each platform.
        func transfer(_ request: URLRequest) async throws -> Data {
            #if canImport(FoundationNetworking)
            // FoundationNetworking lacks AsyncBytes; the iOS path below bounds memory while downloading.
            let (body, response) = try await session.data(for: request, delegate: NoFilmRedirect())
            try validate(response)
            guard body.count <= envelopeLimit else { throw FilmRequestError.tooLarge }
            return body
            #else
            if protocolClass != nil {
                let (body,response) = try await session.data(for:request,delegate:NoFilmRedirect())
                try validate(response)
                guard body.count <= envelopeLimit else { throw FilmRequestError.tooLarge }
                return body
            } else {
                let (bytes, response) = try await session.bytes(for: request, delegate: NoFilmRedirect())
                try validate(response)
                var buffer = Data()
                for try await byte in bytes {
                    if buffer.count % 1024 == 0 { try Task.checkCancellation() }
                    guard buffer.count < envelopeLimit else { throw FilmRequestError.tooLarge }
                    buffer.append(byte)
                }
                return buffer
            }
            #endif
        }
        #if ANIMUSE_FILM_HOST
        let started=ProcessInfo.processInfo.systemUptime
        var proofText:String?
        if GLM54LiveTest.enabled,let image=input.reviewPNGs.first {
            proofText=try GLM54LiveTest.proofMessage(request.httpBody,stage:artStage,png:image)
        }
        #endif
        let data = try await transfer(request)
        #if ANIMUSE_FILM_HOST
        if GLM54LiveTest.enabled {
            let stage=GLM54LiveTest.stage(input.system,artStage:artStage)
            let ms=Int((ProcessInfo.processInfo.systemUptime-started)*1000)
            let json=request.httpBody.flatMap { try? JSONSerialization.jsonObject(with:$0) as? [String:Any] }
            let effort=(json?["output_config"] as? [String:Any])?["effort"] as? String
            let low=effort=="low"
            if messages,artStage != nil,let capacity=modelInput.generation.maxTokens {
                guard let limit=json?["max_tokens"] as? Int,limit==capacity else {
                    throw FilmRequestError.notConfigured
                }
                if modelInput.generation.modelInfo?.efforts==nil {
                    let expected:String?
                    switch input.generation.reasoning {
                    case .fast: expected="low"
                    case .standard: expected="medium"
                    case .deep: expected="high"
                    case .maximum: expected="max"
                    case nil: expected=nil
                    }
                    guard effort==expected else { throw FilmRequestError.notConfigured }
                }
                print("Online drawing budget · \(stage) · original limit \(limit) · requested \(effort ?? "default")")
            }
            print("Online transfer · \(stage) · \(ms) ms · low effort requested \(low)")
            try await GLM54LiveTest.shared.record(data,stage:stage)
            if let image=input.reviewPNGs.first {
                try await GLM54LiveTest.shared.confirmImage(image,stage:stage)
            }
            #if ANIMUSE_GLM_LIVE
            if artStage==DirectorInk.character.rawValue {
                let messages=json?["messages"] as? [[String:Any]]
                try await GLM54LiveTest.shared.confirmSurround(proofText ?? (messages?.last?["content"] as? String))
            }
            #endif
        }
        #endif
        try Task.checkCancellation()
        let content = (try? CloudWire.extractText(provider: input.provider, data: data)) ?? ""
        // Reasoning counts against the output limit. A model that spent the whole
        // limit thinking returns nothing, or half a document: report the cut-off
        // itself, not a malformed document.
        if CloudWire.stoppedAtLimit(provider: input.provider, data: data), !CloudWire.carriesObject(content) {
            throw FilmRequestError.cutOff
        }
        guard !content.isEmpty else { throw FilmRequestError.badResponse }
        return content
    }

    private static func validate(_ response: URLResponse) throws {
        guard let http = response as? HTTPURLResponse else { throw FilmRequestError.failed }
        guard (200..<300).contains(http.statusCode) else { throw FilmRequestError.status(http.statusCode) }
        guard response.expectedContentLength <= Int64(envelopeLimit) else { throw FilmRequestError.tooLarge }
    }
}

/// Only the configured endpoint may receive the story and authentication headers.
private final class NoFilmRedirect: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask,
                    willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest,
                    completionHandler: @escaping @Sendable (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}
