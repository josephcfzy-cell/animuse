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
        case .cutOff: return "模型的回答在输出上限处被截断，它把额度用在了推理上。请缩短要求，或换用输出上限更高的模型。"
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
    static let envelopeLimit = 128 * 1024

    enum Budget {
        case storyboard, artwork
        // A drawing is written in one piece, so nothing arrives until it is
        // finished and the idle wait has to cover the whole of it. The longest
        // of six actor drawings on 2026-12-18 took 63 seconds for 6700 tokens.
        var idle: TimeInterval { self == .artwork ? 180 : 45 }
        var total: TimeInterval { self == .artwork ? 300 : 60 }
    }

    static func text(_ input: CloudWire.ChatInput, budget:Budget = .storyboard,
                     protocolClass:AnyClass? = nil) async throws -> String {
        try Task.checkCancellation()
        guard !input.apiKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              let url = CloudWire.chatURL(provider: input.provider, baseURL: input.baseURL),
              url.scheme?.lowercased() == "https", url.host?.isEmpty == false,
              url.user == nil, url.password == nil, url.query == nil, url.fragment == nil else {
            throw FilmRequestError.notConfigured
        }
        var request = CloudWire.chatRequest(input)
        guard request.url == url, request.httpBody != nil else { throw FilmRequestError.notConfigured }
        request.timeoutInterval = budget.idle
        let config = URLSessionConfiguration.ephemeral
        // Tests exercise URLSession and the real provider decoder without transmitting a story.
        if let protocolClass { config.protocolClasses = [protocolClass] }
        config.urlCache = nil
        config.httpCookieStorage = nil
        config.urlCredentialStorage = nil
        config.timeoutIntervalForRequest = budget.idle
        config.timeoutIntervalForResource = budget.total
        let session = URLSession(configuration: config)
        // Fixtures use complete JSON responses. Avoid cancelling a
        // completed URLProtocol callback while its continuation unwinds.
        defer {
            if protocolClass != nil { session.finishTasksAndInvalidate() }
            else { session.invalidateAndCancel() }
        }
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
        let data: Data
        do {
            data = try await transfer(request)
        } catch FilmRequestError.status(let code) where input.thinking != nil && [400, 422].contains(code) {
            // The endpoint does not know the thinking field and refused the whole
            // request. Resend once without it, so a gateway that merely proxies a
            // GLM model still gets its answer.
            var plain = input
            plain.thinking = nil
            // …nor a limit above the one every endpoint has taken so far.
            plain.maxTokens = min(plain.maxTokens, 8192)
            var again = CloudWire.chatRequest(plain)
            guard again.url == url, again.httpBody != nil else {
                throw FilmRequestError.notConfigured
            }
            again.timeoutInterval = budget.idle
            data = try await transfer(again)
        }
        try Task.checkCancellation()
        let content = (try? CloudWire.extractText(provider: input.provider, data: data)) ?? ""
        // Reasoning counts against the output limit. A model that spent the whole
        // limit thinking returns nothing, or half a document: report the cut-off
        // itself, not a malformed document.
        if CloudWire.stoppedAtLimit(provider: input.provider, data: data), !CloudWire.carriesObject(content) {
            throw FilmRequestError.cutOff
        }
        guard !content.isEmpty, let read = try? CloudWire.extractText(provider: input.provider, data: data) else {
            throw FilmRequestError.badResponse
        }
        return read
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
