import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

private final class DirectorWireFixture: URLProtocol {
    struct Visit: Equatable {
        let route: String
        let timeout: TimeInterval
        let isAnthropic: Bool
    }
    private static let lock = NSLock()
    private static var visits: [Visit] = []
    static var recorded: [Visit] {
        lock.lock(); defer { lock.unlock() }
        return visits
    }
    static func reset() {
        lock.lock(); defer { lock.unlock() }
        visits.removeAll()
    }
    static let sensitive = "example-secret-do-not-display"
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}
    override func startLoading() {
        guard let client, let url = request.url, url.host == "director.invalid",
              url.scheme == "https", request.httpMethod == "POST" else { fatalError("unexpected outbound request") }
        let route = url.path.split(separator: "/").first.map(String.init) ?? ""
        let anthropic = url.lastPathComponent == "messages"
        precondition(request.value(forHTTPHeaderField: anthropic ? "x-api-key" : "Authorization")
                         == (anthropic ? Self.sensitive : "Bearer " + Self.sensitive))
        Self.lock.lock()
        Self.visits.append(.init(route: route, timeout: request.timeoutInterval, isAnthropic: anthropic))
        Self.lock.unlock()
        let error: URLError.Code?
        switch route {
        case "timeout": error = .timedOut
        case "cancelled": error = .cancelled
        case "connection": error = .networkConnectionLost
        case "tls": error = .serverCertificateUntrusted
        default: error = nil
        }
        if let error {
            client.urlProtocol(self, didFailWithError: URLError(error, userInfo: [NSLocalizedDescriptionKey: Self.sensitive]))
            return
        }
        let status = Int(route) ?? 200
        let response = HTTPURLResponse(url: url, statusCode: status, httpVersion: "HTTP/1.1", headerFields: nil)!
        client.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        let body = route == "valid" ? #"{"content":[{"type":"text","text":"{\"foo\":1}"}]}"# : Self.sensitive
        client.urlProtocol(self, didLoad: Data(body.utf8))
        client.urlProtocolDidFinishLoading(self)
    }
}

extension FilmAgentTests {
    @MainActor
    static func directorWireChecks() async {
        func service(_ route: String, _ provider: CloudProvider) -> DirectorService {
            .init(provider: provider, url: "https://director.invalid/\(route)/v1", key: DirectorWireFixture.sensitive,
                  model: "fixture-model", trace: ProductionTrace(), generation:.init(requiredMaxTokens:64000),
                  protocolClass: DirectorWireFixture.self)
        }
        func assertFailure<T: Decodable>(_ type: T.Type, _ route: String, _ expected: String,
                                         provider: CloudProvider, budget: TimeInterval) async {
            DirectorWireFixture.reset()
            let client = service(route, provider)
            do {
                _ = try await client.ask(type, system: "wire fixture", input: "fiction") { _ in }
                check(false, "unexpected transport success")
            } catch {
                let text = (error as? DirectionFailure)?.message ?? ""
                check(text.contains(expected), "classification for \(route): \(text)")
                check(!text.contains(DirectorWireFixture.sensitive) && !text.contains("director.invalid"), "safe diagnostic")
            }
            let calls = DirectorWireFixture.recorded
            check(calls == [.init(route: route, timeout: budget, isAnthropic: provider == .anthropic)],
                  "wrong budget, provider or retry count: \(calls)")
        }
        check(FilmCloudPlanner.Budget.storyboard.total == 60 && FilmCloudPlanner.Budget.artwork.total == 300, "resource limits")
        await assertFailure(DirectorDrawing.self, "timeout", "角色绘制等不到云端响应", provider: .anthropic, budget: 180)
        await assertFailure(DirectorDrawing.Speaking.self, "timeout", "角色绘制等不到云端响应", provider: .openAI, budget: 180)
        await assertFailure(DirectorBoard.self, "timeout", "分镜等不到云端响应", provider: .anthropic, budget: 45)
        await assertFailure(DirectorDrawing.self, "cancelled", "连接已中断", provider: .anthropic, budget: 180)
        await assertFailure(DirectorDrawing.self, "connection", "未能连接模型服务", provider: .anthropic, budget: 180)
        await assertFailure(DirectorDrawing.self, "tls", "HTTPS 配置", provider: .anthropic, budget: 180)
        await assertFailure(DirectorDrawing.self, "401", "密钥与模型权限", provider: .anthropic, budget: 180)
        await assertFailure(DirectorDrawing.self, "429", "限流或额度", provider: .anthropic, budget: 180)
        await assertFailure(DirectorDrawing.self, "504", "HTTP 504", provider: .anthropic, budget: 180)
        await assertFailure(DirectorDrawing.self, "malformed", "不符合所选模型协议", provider: .anthropic, budget: 180)
        DirectorWireFixture.reset()
        let cancelled = Task { @MainActor in
            _ = try await service("timeout", .anthropic).ask(DirectorDrawing.self, system: "", input: "") { _ in }
        }
        cancelled.cancel()
        do {
            try await cancelled.value
            check(false, "cancelled task returned")
        } catch {
            check(error is CancellationError && DirectorWireFixture.recorded.isEmpty, "cancel before request")
        }
        do {
            _ = try await service("valid", .anthropic).ask([String:Int].self, system:"", input:"") { value in
                check(value == ["foo":1], "validated decoded provider text")
                throw CancellationError()
            }
            check(false, "cancelled validation returned")
        } catch {
            check(error is CancellationError && DirectorWireFixture.recorded.count == 1, "cancelled validation never retries")
        }
    }
}
