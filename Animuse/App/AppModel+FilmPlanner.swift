import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
#if os(iOS) && canImport(FoundationModels)
import FoundationModels
#endif

extension AppModel {
    /// Return a reviewable storyboard only. Creating a project and recording speech are separate user actions.
    func requestShortFilmDraft(brief: String, seconds: Double, offline: Bool,
                               format: String? = nil, continuity: String? = nil,
                               filmProtocolClass: AnyClass? = nil) async throws -> ShortFilmDraft {
        try Task.checkCancellation()
        let story = try ShortFilmPrompt.validateBrief(brief, seconds: seconds)
        guard !chatBusy, !isPlanning else { throw FilmRequestError.busy }
        isPlanning = true
        defer { isPlanning = false }

        let epoch = documentEpoch
        let selection = plannerKind
        if offline || selection == .builtin {
            // The UI labels this deterministic path “离线模板”. Never contact a model from here.
            let template = ShortFilmDirector.offline(brief: story, seconds: seconds, format: format, continuity: continuity)
            try Task.checkCancellation()
            return try ShortFilmPrompt.validatedDraft(template, requestedSeconds: seconds, format: format, continuity: continuity)
        }

        let draft: ShortFilmDraft
        do {
            switch selection {
            case .cloud:
                // Use only a manual choice or the model list already discovered in Settings.
                // No background model discovery, retries, or switching providers on a failed request.
                let host = cloudBaseURL, key = cloudAPIKey, provider = cloudProvider
                let manual = cloudModel.trimmingCharacters(in: .whitespacesAndNewlines)
                let model = manual.isEmpty ? CloudWire.pickModel(detectedModels) : manual
                guard let model, !model.isEmpty else { throw FilmRequestError.noModel }
                let wire = CloudProvider.resolved(provider, baseURL: host)
                let input = CloudWire.ChatInput(provider: wire, baseURL: host, apiKey: key, model: model,
                                                system: ShortFilmPrompt.system(seconds: seconds, format: format, continuity: continuity),
                                                user: ShortFilmPrompt.user(brief: story))
                draft = try await FilmCloudPlanner.request(input, seconds: seconds, format: format,
                                                           continuity: continuity, protocolClass: filmProtocolClass)
                guard cloudBaseURL == host, cloudAPIKey == key, cloudProvider == provider,
                      cloudModel.trimmingCharacters(in: .whitespacesAndNewlines) == manual,
                      !manual.isEmpty || CloudWire.pickModel(detectedModels) == model else {
                    throw FilmRequestError.stale
                }
            case .onDevice:
                #if os(iOS) && canImport(FoundationModels)
                if #available(iOS 26.0, *), OnDevicePlannerSupport.available {
                    draft = try await LocalFilmPlanner.request(story, seconds: seconds, format: format, continuity: continuity)
                } else {
                    throw FilmRequestError.unavailable
                }
                #else
                throw FilmRequestError.unavailable
                #endif
            case .builtin:
                // Handled synchronously above.
                throw FilmRequestError.stale
            }
        } catch {
            if Task.isCancelled || error is CancellationError || (error as? URLError)?.code == .cancelled {
                throw CancellationError()
            }
            if error is FilmRequestError || error is ShortFilmPrompt.Problem { throw error }
            if (error as? URLError)?.code == .timedOut { throw FilmRequestError.timeout }
            // Never surface a service error body, endpoint, or the user's prompt in diagnostics.
            throw FilmRequestError.failed
        }
        try Task.checkCancellation()
        guard documentEpoch == epoch, plannerKind == selection else { throw FilmRequestError.stale }
        return draft
    }
}

enum FilmRequestError: LocalizedError {
    case busy, noModel, notConfigured, unavailable, timeout, failed, stale, status(Int)

    var errorDescription: String? {
        switch self {
        case .busy: return "另一条生成任务尚未结束，请稍后再试。"
        case .noModel: return "请先在设置里探测或手填对话模型，或改用离线模板。"
        case .notConfigured: return "请在设置中填写有效的 HTTPS 云端地址和密钥。"
        case .unavailable: return "端侧模型暂不可用。可以选择离线模板，故事不会上传。"
        case .timeout: return "云端请求超时，未自动重试。请检查网络或改用离线模板。"
        case .failed: return "没有取得完整分镜。请精简故事后重试，或选择离线模板。"
        case .stale: return "工程或模型设置已改变，请重新生成分镜。"
        case .status(401), .status(403): return "云端认证失败，请核对密钥和模型访问权限。"
        case .status(429): return "云端请求受限，请稍后重试或选择离线模板。"
        case .status(let code): return "模型服务未能返回分镜（HTTP \(code)）。"
        }
    }
}

enum FilmCloudPlanner {
    // The response may also contain the provider's metadata and JSON string escapes.
    static let envelopeLimit = 128 * 1024

    enum Budget {
        case storyboard, artwork
        var idle: TimeInterval { self == .artwork ? 90 : 45 }
        var total: TimeInterval { self == .artwork ? 120 : 60 }
    }

    static func request(_ input: CloudWire.ChatInput, seconds: Double, format: String?,
                        continuity: String?, protocolClass: AnyClass?) async throws -> ShortFilmDraft {
        let content = try await text(input,protocolClass:protocolClass)
        return try ShortFilmPrompt.parse(content, requestedSeconds: seconds, format: format, continuity: continuity)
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
        let data: Data
        #if canImport(FoundationNetworking)
        // FoundationNetworking lacks AsyncBytes; the iOS path below bounds memory while downloading.
        let (body, response) = try await session.data(for: request, delegate: NoFilmRedirect())
        try validate(response)
        guard body.count <= envelopeLimit else { throw ShortFilmPrompt.Problem.tooLarge }
        data = body
        #else
        if protocolClass != nil {
            let (body,response) = try await session.data(for:request,delegate:NoFilmRedirect())
            try validate(response)
            guard body.count <= envelopeLimit else { throw ShortFilmPrompt.Problem.tooLarge }
            data = body
        } else {
            let (bytes, response) = try await session.bytes(for: request, delegate: NoFilmRedirect())
            try validate(response)
            var buffer = Data()
            for try await byte in bytes {
                if buffer.count % 1024 == 0 { try Task.checkCancellation() }
                guard buffer.count < envelopeLimit else { throw ShortFilmPrompt.Problem.tooLarge }
                buffer.append(byte)
            }
            data = buffer
        }
        #endif
        try Task.checkCancellation()
        guard let content = try? CloudWire.extractText(provider: input.provider, data: data) else {
            throw ShortFilmPrompt.Problem.invalidDraft
        }
        return content
    }

    private static func validate(_ response: URLResponse) throws {
        guard let http = response as? HTTPURLResponse else { throw FilmRequestError.failed }
        guard (200..<300).contains(http.statusCode) else { throw FilmRequestError.status(http.statusCode) }
        guard response.expectedContentLength <= Int64(envelopeLimit) else { throw ShortFilmPrompt.Problem.tooLarge }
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

#if os(iOS) && canImport(FoundationModels)
@available(iOS 26.0, *)
@Generable
private struct LocalFilmShot {
    var title: String
    var duration: Double
    @Guide(.anyOf(ShortFilmDirector.looks)) var look: String
    @Guide(.anyOf(ShortFilmDirector.motions)) var motion: String
    @Guide(.anyOf(ShortFilmDirector.cameras)) var camera: String
    var subtitle: String
    var narration: String
    @Guide(.anyOf(ShortFilmDirector.framings)) var framing: String
    @Guide(.anyOf(ShortFilmDirector.blockings)) var blocking: String
    @Guide(.anyOf(ShortFilmDirector.characterViews)) var characterView: String
    @Guide(.anyOf(ShortFilmDirector.actings)) var acting: String
    @Guide(.anyOf(ShortFilmDirector.actingTimings)) var actingTiming: String
}

@available(iOS 26.0, *)
@Generable
private struct LocalFilmStoryboard {
    var title: String
    var synopsis: String
    var duration: Double
    @Guide(.anyOf(ShortFilmDirector.characters)) var character: String
    @Guide(.anyOf(ShortFilmDirector.continuities)) var continuity: String
    @Guide(.anyOf(ShortFilmDirector.scoreStyles)) var scoreStyle: String
    @Guide(description: "Three to six shots, ordered from opening to payoff.")
    var shots: [LocalFilmShot]
}

@available(iOS 26.0, *)
enum LocalFilmPlanner {
    static func request(_ story: String, seconds: Double, format: String?, continuity: String?) async throws -> ShortFilmDraft {
        try Task.checkCancellation()
        let instructions = AnimuseTaskManual.device + ShortFilmPrompt.system(seconds: seconds, format: format, continuity: continuity)
        let session = LanguageModelSession(instructions: Instructions(instructions))
        let result = try await session.respond(to: ShortFilmPrompt.user(brief: story),
                                               generating: LocalFilmStoryboard.self).content
        try Task.checkCancellation()
        let shots = result.shots.map {
            ShortFilmShot(title: $0.title, duration: $0.duration, look: $0.look, motion: $0.motion,
                          camera: $0.camera, subtitle: $0.subtitle, narration: $0.narration,
                          framing: $0.framing, blocking: $0.blocking, characterView: $0.characterView,
                          acting: $0.acting, actingTiming: $0.actingTiming)
        }
        let draft = ShortFilmDraft(title: result.title, synopsis: result.synopsis, duration: result.duration,
                                   character: result.character, shots: shots, continuity: result.continuity,
                                   scoreStyle: result.scoreStyle)
        return try ShortFilmPrompt.validatedDraft(draft, requestedSeconds: seconds, format: format, continuity: continuity)
    }
}
#endif
