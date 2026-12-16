import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// Xiaomi MiMo preset-voice synthesis. Deliberately independent of the story model:
/// no configurable origin, shared LLM credentials, project state, or recording upload.
/// https://mimo.mi.com/docs/zh-CN/api/audio/tts-post
enum MiMoTTS {
    static let voices = ["mimo_default", "冰糖", "茉莉", "苏打", "白桦", "Mia", "Chloe", "Milo", "Dean"]
    static let model = "mimo-v2.5-tts"
    static let endpoint = "https://api.xiaomimimo.com/v1/chat/completions"
    private static let maxEnvelope = 8 * 1024 * 1024
    private static let maxWAV = 6 * 1024 * 1024

    enum Failure: LocalizedError, Equatable {
        case key, tokenPlan, invalidVoice, invalidText, invalidRate, authentication, forbidden, quota, limited
        case unavailable, timeout, connection, redirect, tooLarge, invalidResponse, invalidAudio, truncated, filtered
        var errorDescription: String? {
            switch self {
            case .key: return "请在配音设置中填写有效的小米 MiMo API Key"
            case .tokenPlan: return "此配音接口不支持 Token Plan 密钥，请使用小米 MiMo 开放平台按量付费的 API Key"
            case .invalidVoice: return "请选择小米 MiMo 支持的预置音色"
            case .invalidText: return "请输入 1 到 600 字的配音文本"
            case .invalidRate: return "当前配音采样率不可用"
            case .authentication: return "小米 MiMo 鉴权失败，请检查是否使用了开放平台按量付费的 API Key"
            case .forbidden: return "小米 MiMo 拒绝访问，请检查当前地区是否受支持或密钥是否受限"
            case .quota: return "小米 MiMo 账户额度不足，请检查账户余额"
            case .limited: return "小米 MiMo 请求受限，请检查额度或稍后重试"
            case .unavailable: return "小米 MiMo 暂时无法完成配音，请稍后再试"
            case .timeout: return "小米 MiMo 请求超时，未自动重试"
            case .connection: return "无法连接小米 MiMo，请检查网络"
            case .redirect: return "为保护密钥，未跟随小米 MiMo 请求的重定向"
            case .tooLarge: return "小米 MiMo 返回的配音过长，请缩短台词"
            case .invalidResponse: return "小米 MiMo 未返回完整的配音数据"
            case .invalidAudio: return "小米 MiMo 音频为空、损坏或格式不支持"
            case .truncated: return "小米 MiMo 返回的台词不完整，请缩短后重试"
            case .filtered: return "小米 MiMo 未能合成这段内容，请调整台词"
            }
        }
    }

    static func checkedKey(_ apiKey:String) throws -> String {
        let key = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty, key.utf8.count <= 1024, key.utf8.allSatisfy({ (33...126).contains($0) }) else {
            throw Failure.key
        }
        let keyPrefixCheck = key.lowercased()
        guard !keyPrefixCheck.hasPrefix("tp-"), !keyPrefixCheck.hasPrefix("ttp-") else { throw Failure.tokenPlan }
        return key
    }

    typealias Authorization = @MainActor @Sendable () throws -> Void
    typealias Transport = @Sendable (URLRequest) async throws -> (Data, URLResponse)

    static func synthesize(text: String, apiKey: String, voice: String, sampleRate: Double,
                           authorize:Authorization? = nil) async throws -> [Float] {
        try await synthesize(text: text, apiKey: apiKey, voice: voice, sampleRate: sampleRate) { request in
            try await download(request,authorize:authorize)
        }
    }

    /// The same request preparation, response validation, decoder and resampler are exercised in offline tests.
    static func synthesize(text: String, apiKey: String, voice: String, sampleRate: Double,
                           transport: Transport) async throws -> [Float] {
        try Task.checkCancellation()
        guard sampleRate.isFinite, sampleRate.rounded() == sampleRate, (8000...96000).contains(sampleRate) else {
            throw Failure.invalidRate
        }
        guard voices.contains(voice) else { throw Failure.invalidVoice }
        guard text.utf8.count <= 8192 else { throw Failure.invalidText }
        let words = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !words.isEmpty, words.count <= 600 else { throw Failure.invalidText }
        let key = try checkedKey(apiKey)
        guard let url = URL(string: endpoint) else { throw Failure.unavailable }
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 45)
        request.httpMethod = "POST"
        request.httpShouldHandleCookies = false
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue(key, forHTTPHeaderField: "api-key")
        let payload: [String: Any] = [
            "model": model,
            "stream": false,
            "messages": [["role": "assistant", "content": words]],
            "audio": ["format": "wav", "voice": voice]
        ]
        guard let body = try? JSONSerialization.data(withJSONObject: payload) else { throw Failure.invalidText }
        request.httpBody = body
        do {
            try Task.checkCancellation()
            let (data, response) = try await transport(request)
            try Task.checkCancellation()
            try validate(response)
            guard data.count <= maxEnvelope else { throw Failure.tooLarge }
            guard let result = try? JSONDecoder().decode(Envelope.self, from: data),
                  result.model == nil || result.model == model, result.choices.count == 1,
                  let choice = result.choices.first else { throw Failure.invalidResponse }
            switch choice.finish_reason {
            case "length": throw Failure.truncated
            case "content_filter": throw Failure.filtered
            case "stop", nil: break
            default: throw Failure.invalidResponse
            }
            guard let encoded = choice.message?.audio?.data, !encoded.isEmpty,
                  let wav = Data(base64Encoded: encoded), !wav.isEmpty else { throw Failure.invalidResponse }
            guard wav.count <= maxWAV else { throw Failure.tooLarge }
            try Task.checkCancellation()
            let samples = try decode(wav, target: Int(sampleRate))
            try Task.checkCancellation()
            return samples
        } catch {
            if error is CancellationError || (error as? URLError)?.code == .cancelled || Task.isCancelled {
                throw CancellationError()
            }
            if let failure = error as? Failure { throw failure }
            if (error as? URLError)?.code == .timedOut { throw Failure.timeout }
            // Never copy service, URL, transport or JSON errors into logs or a user-visible toast.
            throw Failure.connection
        }
    }

    private struct Envelope: Decodable {
        struct Choice: Decodable {
            struct Message: Decodable {
                struct Audio: Decodable { let data: String }
                let audio: Audio?
            }
            let finish_reason: String?
            let message: Message?
        }
        let choices: [Choice]
        let model: String?
    }

    private static func validate(_ response: URLResponse) throws {
        guard let http = response as? HTTPURLResponse else { throw Failure.invalidResponse }
        guard http.url?.absoluteString == endpoint else { throw Failure.redirect }
        switch http.statusCode {
        case 200: break
        case 300...399: throw Failure.redirect
        case 401: throw Failure.authentication
        case 403: throw Failure.forbidden
        case 402: throw Failure.quota
        case 413: throw Failure.tooLarge
        case 421: throw Failure.filtered
        case 429: throw Failure.limited
        default: throw Failure.unavailable
        }
        guard http.expectedContentLength <= Int64(maxEnvelope) else { throw Failure.tooLarge }
    }

    // MARK: One ephemeral, bounded request. A redirect must never receive the api-key header.

    @MainActor
    private static func download(_ request: URLRequest, authorize:Authorization?) async throws -> (Data, URLResponse) {
        let configuration = URLSessionConfiguration.ephemeral
        #if MIMO_WIRE_TESTS
        // The offline test executable substitutes an in-memory protocol for all URLs.
        configuration.protocolClasses = [MiMoOfflineProtocol.self]
        #endif
        configuration.httpShouldSetCookies = false
        configuration.httpCookieStorage = nil
        configuration.urlCredentialStorage = nil
        configuration.urlCache = nil
        configuration.timeoutIntervalForResource = 60
        let receiver = Receiver()
        let session = URLSession(configuration: configuration, delegate: receiver, delegateQueue: nil)
        defer { session.invalidateAndCancel() }
        let slot = TaskSlot()
        return try await withTaskCancellationHandler {
            try Task.checkCancellation()
            return try await withCheckedThrowingContinuation { continuation in
                // No suspension between revalidating the window/settings
                // and resuming the HTTP task. This MainActor hop only gates I/O.
                do { try authorize?() }
                catch { continuation.resume(throwing:error); return }
                // The cancellation path never touches delegate-owned data or the continuation.
                let started = slot.start {
                    receiver.continuation = continuation
                    return session.dataTask(with: request)
                }
                if !started { continuation.resume(throwing: CancellationError()) }
            }
        } onCancel: {
            slot.cancel()
        }
    }

    private final class TaskSlot: @unchecked Sendable {
        private let lock = NSLock()
        private var task: URLSessionDataTask?
        private var cancelled = false

        func start(_ build: () -> URLSessionDataTask) -> Bool {
            lock.withLock {
                guard !cancelled else { return false }
                let request = build()
                task = request
                request.resume()
                return true
            }
        }
        func cancel() {
            let request = lock.withLock {
                cancelled = true
                return task
            }
            request?.cancel()
        }
    }

    /// nil delegateQueue gives each session a serial queue. Only this queue mutates
    /// response data after the continuation is installed and the task is resumed.
    private final class Receiver: NSObject, URLSessionDataDelegate, @unchecked Sendable {
        var continuation: CheckedContinuation<(Data, URLResponse), Error>?
        private var received = Data()
        private var response: URLResponse?
        private var failure: Failure?

        func urlSession(_ session: URLSession, task: URLSessionTask,
                        willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest,
                        completionHandler: @escaping @Sendable (URLRequest?) -> Void) {
            failure = .redirect
            completionHandler(nil)
        }

        func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive response: URLResponse,
                        completionHandler: @escaping @Sendable (URLSession.ResponseDisposition) -> Void) {
            do {
                try MiMoTTS.validate(response)
                self.response = response
                completionHandler(.allow)
            } catch {
                failure = (error as? Failure) ?? .invalidResponse
                completionHandler(.cancel)
            }
        }

        func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
            guard failure == nil else { return }
            guard data.count <= MiMoTTS.maxEnvelope - received.count else {
                failure = .tooLarge
                dataTask.cancel()
                return
            }
            received.append(data)
        }

        func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
            guard let pending = continuation else { return }
            continuation = nil
            if let failure { pending.resume(throwing: failure) }
            else if let error { pending.resume(throwing: error) }
            else if let response { pending.resume(returning: (received, response)) }
            else { pending.resume(throwing: Failure.invalidResponse) }
        }
    }

    // MARK: Non-streaming WAV → mono Float

    /// RIFF is chunked: do not assume the audio begins at byte 44. Reject truncation,
    /// multiple payloads, ambiguous formats and oversized expansion before allocating PCM.
    private static func decode(_ wav: Data, target: Int) throws -> [Float] {
        let (mono, rate) = try wav.withUnsafeBytes { (bytes: UnsafeRawBufferPointer) -> ([Float], Int) in
            func matches(_ offset: Int, _ ascii: String) -> Bool {
                bytes[offset..<(offset + 4)].elementsEqual(ascii.utf8)
            }
            func u16(_ offset: Int) -> Int { Int(bytes[offset]) | (Int(bytes[offset + 1]) << 8) }
            func u32(_ offset: Int) -> Int { u16(offset) | (u16(offset + 2) << 16) }
            guard bytes.count >= 44, matches(0, "RIFF"), matches(8, "WAVE"),
                  u32(4) == bytes.count - 8 else { throw Failure.invalidAudio }
            var offset = 12, channels = 0, rate = 0, chunkCount = 0
            var pcm: Range<Int>?
            while offset < bytes.count {
                try Task.checkCancellation()
                chunkCount += 1
                guard chunkCount <= 256, bytes.count - offset >= 8 else { throw Failure.invalidAudio }
                let count = u32(offset + 4), body = offset + 8
                guard count <= bytes.count - body else { throw Failure.invalidAudio }
                if matches(offset, "fmt ") {
                    guard rate == 0, count >= 16 else { throw Failure.invalidAudio }
                    channels = u16(body + 2)
                    rate = u32(body + 4)
                    let kind = u16(body)
                    guard (1...2).contains(channels), (8000...96000).contains(rate),
                          u16(body + 14) == 16, u16(body + 12) == channels * 2,
                          u32(body + 8) == rate * channels * 2 else { throw Failure.invalidAudio }
                    if kind == 0xFFFE {
                        // WAVEFORMATEXTENSIBLE: accept only signed 16-bit integer PCM.
                        let guid: [UInt8] = [1,0,0,0,0,0,16,0,128,0,0,170,0,56,155,113]
                        guard count == 40, u16(body + 16) == 22, u16(body + 18) == 16,
                              bytes[(body + 24)..<(body + 40)].elementsEqual(guid) else { throw Failure.invalidAudio }
                    } else {
                        guard kind == 1, count == 16 || (count == 18 && u16(body + 16) == 0) else {
                            throw Failure.invalidAudio
                        }
                    }
                } else if matches(offset, "data") {
                    guard pcm == nil, rate > 0, count > 0, count.isMultiple(of: 2 * channels) else {
                        throw Failure.invalidAudio
                    }
                    pcm = body..<(body + count)
                }
                offset = body + count + count % 2
            }
            guard offset == bytes.count, let pcm, rate > 0 else { throw Failure.invalidAudio }
            let frames = pcm.count / (2 * channels)
            guard frames <= 60 * rate else { throw Failure.tooLarge }
            var out = [Float](repeating: 0, count: frames)
            var audible = false
            for i in out.indices {
                if i.isMultiple(of: 4096) { try Task.checkCancellation() }
                let p = pcm.lowerBound + 2 * channels * i
                func read(_ j: Int) -> Float { Float(Int16(bitPattern: UInt16(u16(j)))) / 32768 }
                out[i] = channels == 1 ? read(p) : (read(p) + read(p + 2)) * 0.5
                if abs(out[i]) >= 1.0 / 32768 { audible = true }
            }
            guard audible else { throw Failure.invalidAudio }
            return (out, rate)
        }
        if rate == target { return mono }
        // A polyphase low-pass interpolation avoids the imaging produced by
        // repeating 24 kHz model samples on the editor's 48 kHz film timeline.
        let resultCount = max(1, Int((Double(mono.count) * Double(target) / Double(rate)).rounded()))
        let cutoff = min(1.0, Double(target) / Double(rate))
        let phases = 128, radius = 12
        let coefficients: [[Float]] = (0...phases).map { phase in
            let fraction = Double(phase) / Double(phases)
            let kernel: [Double] = ((1-radius)...radius).map { tap in
                let t = Double(tap) - fraction
                let x = Double.pi * t
                let sinc = abs(x) < 1e-10 ? cutoff : sin(x * cutoff) / x
                return sinc * (0.5 + 0.5 * cos(x / Double(radius)))
            }
            let sum = kernel.reduce(0, +)
            return kernel.map { Float($0 / sum) }
        }
        var result = [Float](repeating: 0, count: resultCount)
        for i in result.indices {
            if i.isMultiple(of: 4096) { try Task.checkCancellation() }
            let position = i * rate
            let index = position / target
            let phase = ((position % target) * phases + target / 2) / target
            let kernel = coefficients[phase]
            var sample: Float = 0
            for k in kernel.indices {
                let source = min(mono.count - 1, max(0, index + 1 - radius + k))
                sample += kernel[k] * mono[source]
            }
            result[i] = min(1, max(-1, sample))
        }
        return result
    }
}
