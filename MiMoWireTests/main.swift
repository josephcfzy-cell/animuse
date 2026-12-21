#if !MIMO_WIRE_TESTS
#error("Run with MiMoWireTests/run.sh to install the in-memory URL protocol. Never use a real API key.")
#endif

import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

private let origin = "https://api.xiaomimimo.com/v1/chat/completions"
private let key = "offline-test-only"
private let fixture = "这是测试。\nA \"quoted\" line 👋"
private func little(_ n: Int, _ count: Int) -> [UInt8] {
    (0..<count).map { UInt8(truncatingIfNeeded: n >> (8 * $0)) }
}
private func chunk(_ id: String, _ bytes: [UInt8]) -> [UInt8] {
    Array(id.utf8) + little(bytes.count, 4) + bytes + (bytes.count.isMultiple(of: 2) ? [] : [0])
}
private func riff(_ chunks: [UInt8]) -> Data {
    Data(Array("RIFF".utf8) + little(4 + chunks.count, 4) + Array("WAVE".utf8) + chunks)
}

private func wav(rate: Int = 24_000, stereo: Bool = false, metadata: Bool = false,
                 extensible: Bool = false, silent: Bool = false, frames: Int = 480) -> Data {
    let channels = stereo ? 2 : 1
    var fmt = little(extensible ? 0xfffe : 1, 2) + little(channels, 2)
    fmt += little(rate, 4) + little(rate * channels * 2, 4)
    fmt += little(channels * 2, 2) + little(16, 2)
    if extensible {
        fmt += little(22, 2) + little(16, 2) + little(stereo ? 3 : 4, 4)
        fmt += [1,0,0,0,0,0,16,0,128,0,0,170,0,56,155,113]
    }
    var payload = [UInt8]()
    for i in 0..<frames {
        let x = silent ? 0 : Int(16000 * sin(2 * Double.pi * 500 * Double(i) / Double(rate)))
        payload += little(x, 2)
        if stereo { payload += little(0, 2) }
    }
    let meta = metadata ? chunk("JUNK", [1, 2, 3]) + chunk("LIST", [0, 1, 2, 3]) : []
    return riff(meta + chunk("fmt ", fmt) + chunk("data", payload))
}

private func envelope(_ wav: Data, finish: String = "stop") -> Data {
    let audio = ["data": wav.base64EncodedString()]
    let message: [String: Any] = ["audio": audio, "role": "assistant", "content": ""]
    return try! JSONSerialization.data(withJSONObject: [
        "model": "mimo-v2.5-tts",
        "choices": [["message": message, "finish_reason": finish, "index": 0]]
    ])
}

private func response(_ status: Int = 200, origin url: String = origin, length: Int? = nil) -> URLResponse {
    HTTPURLResponse(url: URL(string: url)!, statusCode: status, httpVersion: "HTTP/1.1",
                    headerFields: length.map { ["Content-Length": String($0)] })!
}

/// Stubs only the last network hop. The app's actual single-shot delegate, validation,
/// cancellation gate, URLRequest, audio decoder and resampler all execute normally.
final class MiMoOfflineProtocol: URLProtocol {
    static let state = Counter()
    final class Counter: @unchecked Sendable {
        private let lock = NSLock()
        private var hits = 0
        func hit() { lock.withLock { hits += 1 } }
        var count: Int { lock.withLock { hits } }
    }
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    private func body() -> Data {
        if let data = request.httpBody { return data }
        // Darwin can present even a tiny in-memory request body as a stream to URLProtocol.
        guard let stream = request.httpBodyStream else { fatalError("Missing request body.") }
        stream.open()
        defer { stream.close() }
        var result = Data()
        var bytes = [UInt8](repeating: 0, count: 4096)
        while result.count <= 64 * 1024 {
            let n = stream.read(&bytes, maxLength: 4096)
            guard n >= 0 else { fatalError("Cannot read request body.") }
            if n == 0 { return result }
            result.append(contentsOf: bytes.prefix(n))
        }
        fatalError("Unexpected request size.")
    }

    override func startLoading() {
        Self.state.hit()
        precondition(request.url?.absoluteString == origin)
        let json = try! JSONSerialization.jsonObject(with: body()) as! [String: Any]
        let msg = (json["messages"] as! [[String: String]]).last!["content"]!
        guard msg != "hold" else { return }
        let code = Int(msg) ?? 200
        let length: Int? = msg == "huge" ? 9 * 1024 * 1024 : nil
        client?.urlProtocol(self, didReceive: response(code, length: length), cacheStoragePolicy: .notAllowed)
        if msg == "overflow" {
            let block = Data(repeating: 65, count: 1 << 20)
            for _ in 0...8 { client?.urlProtocol(self, didLoad: block) }
        } else {
            let data = envelope(wav())
            client?.urlProtocol(self, didLoad: data.prefix(55))
            client?.urlProtocol(self, didLoad: data.dropFirst(55))
        }
        client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() {}
}

@main
private enum Tests {
    static func require(_ expected: MiMoTTS.Failure, _ task: () async throws -> [Float]) async {
        do {
            _ = try await task()
            fatalError("Expected \(expected)")
        } catch let error as MiMoTTS.Failure {
            precondition(error == expected, "Expected \(expected), got \(error)")
            precondition(!error.localizedDescription.contains(key) && !error.localizedDescription.contains(fixture))
        } catch {
            fatalError("Unmapped error: \(error)")
        }
    }

    static func resolve(_ body: Data, rate: Double = 48_000, http: URLResponse = response()) async throws -> [Float] {
        try await MiMoTTS.synthesize(text: fixture, apiKey: key, voice: "冰糖", sampleRate: rate) { _ in (body, http) }
    }
    static func liveEntry(_ text: String) async throws -> [Float] {
        try await MiMoTTS.synthesize(text: text, apiKey: key, voice: "白桦", sampleRate: 48_000)
    }
    static func main() async throws {
        precondition(MiMoTTS.voices == ["mimo_default", "冰糖", "茉莉", "苏打", "白桦", "Mia", "Chloe", "Milo", "Dean"])
        for voice in MiMoTTS.voices {
            let audio = try await MiMoTTS.synthesize(text: fixture, apiKey: key, voice: voice, sampleRate: 48_000) { req in
                precondition(req.httpMethod == "POST" && req.url?.absoluteString == origin)
                precondition(req.value(forHTTPHeaderField: "api-key") == key)
                precondition(req.value(forHTTPHeaderField: "Authorization") == nil)
                precondition(req.value(forHTTPHeaderField: "Content-Type") == "application/json")
                precondition(!req.httpShouldHandleCookies && req.timeoutInterval <= 60)
                let data = req.httpBody!
                let payload = try JSONSerialization.jsonObject(with: data) as! [String: Any]
                precondition(payload["model"] as? String == "mimo-v2.5-tts" && payload["stream"] as? Bool == false)
                precondition(payload["messages"] as? [[String: String]] == [["role": "assistant", "content": fixture]])
                precondition(payload["audio"] as? [String: String] == ["voice": voice, "format": "wav"])
                precondition(!String(decoding: data, as: UTF8.self).contains(key))
                return (envelope(wav(metadata: true)), response())
            }
            precondition(audio.count == 960 && audio.allSatisfy { $0.isFinite && abs($0) <= 1 })
            precondition(abs(audio[24] - 16000.0 / 32768) < 1e-5)
        }
        print("PASS all 9 preset voices, exact request contract, Unicode, RIFF metadata and 24 kHz → 48 kHz")

        let stereo = try await resolve(envelope(wav(stereo: true, extensible: true)), rate: 24000)
        precondition(stereo.count == 480 && abs(stereo[12] - 8000.0 / 32768) < 1e-5)
        let edited = try await resolve(envelope(wav(rate: 48000, metadata: true, frames: 4800)), rate: 22050)
        precondition(edited.count == 2205 && edited.allSatisfy { $0.isFinite })
        print("PASS stereo downmix, extensible PCM16 and project rate conversion")

        let noNetwork: MiMoTTS.Transport = { _ in fatalError("No request allowed") }
        for invalidKey in ["", "    ", "a\r\nx-test:injection", "keys with spaces", String(repeating: "x", count: 1025)] {
            await require(.key) {
                try await MiMoTTS.synthesize(text: fixture, apiKey: invalidKey, voice: "Mia", sampleRate: 48000, transport: noNetwork)
            }
        }
        for wrongPlan in ["tp-test-only", " TP-test-only\n", "ttp-team-test-only", " TTP-team-test-only\n"] {
            await require(.tokenPlan) {
                try await MiMoTTS.synthesize(text: fixture, apiKey: wrongPlan, voice: "Mia", sampleRate: 48000, transport: noNetwork)
            }
        }
        for invalid in ["", "  \t\n", String(repeating: "字", count: 601)] {
            await require(.invalidText) {
                try await MiMoTTS.synthesize(text: invalid, apiKey: key, voice: "Mia", sampleRate: 48000, transport: noNetwork)
            }
        }
        for invalid in [Double.nan, .infinity, -1, 96001, 48000.5] {
            await require(.invalidRate) {
                try await MiMoTTS.synthesize(text: fixture, apiKey: key, voice: "Mia", sampleRate: invalid, transport: noNetwork)
            }
        }
        await require(.invalidVoice) {
            try await MiMoTTS.synthesize(text: fixture, apiKey: key, voice: "data:audio/wav;base64,AAAA", sampleRate: 48000, transport: noNetwork)
        }
        print("PASS invalid keys, unknown voice, invalid rate and oversized/empty text rejected before transport")

        let body = envelope(wav())
        let errors: [(Int, MiMoTTS.Failure)] = [
            (302, .redirect), (401, .authentication), (403, .forbidden), (402, .quota),
            (413, .tooLarge), (421, .filtered), (429, .limited), (500, .unavailable), (503, .unavailable)
        ]
        for (code, error) in errors {
            await require(error) { try await resolve(Data((key + fixture).utf8), http: response(code)) }
        }
        await require(.redirect) { try await resolve(body, http: response(origin: "https://example.invalid/")) }
        await require(.tooLarge) { try await resolve(body, http: response(length: 8 * 1024 * 1024 + 1)) }
        await require(.tooLarge) { try await resolve(Data(repeating: 0, count: 8 * 1024 * 1024 + 1)) }
        await require(.truncated) { try await resolve(envelope(wav(), finish: "length")) }
        await require(.filtered) { try await resolve(envelope(wav(), finish: "content_filter")) }
        for invalid in ["{}", "not-json", "{\"choices\":[]}", "{\"choices\":[{\"message\":{\"audio\":{\"data\":\"???\"}}}]}"] {
            await require(.invalidResponse) { try await resolve(Data(invalid.utf8)) }
        }
        await require(.connection) {
            try await MiMoTTS.synthesize(text: fixture, apiKey: key, voice: "Mia", sampleRate: 48000) { _ in
                throw NSError(domain: key, code: 1, userInfo: [NSLocalizedDescriptionKey: fixture])
            }
        }
        await require(.timeout) {
            try await MiMoTTS.synthesize(text: fixture, apiKey: key, voice: "Mia", sampleRate: 48000) { _ in throw URLError(.timedOut) }
        }
        print("PASS HTTP, timeout, filtering, truncation, oversized transport, sanitized failures and malformed JSON")

        var malformed = [wav(silent: true), wav(rate: 4000), wav(frames: 0), Data([1,2,3])]
        for offset in [0, 4, 8, 12, 16, 20, 22, 28, 32, 34, 36, 40] {
            var invalid = wav()
            invalid[offset] ^= 0xff
            malformed.append(invalid)
        }
        var wrongFormat = wav(extensible: true)
        wrongFormat[44] ^= 0xff
        malformed.append(wrongFormat)
        malformed.append(riff(Array(wav().dropFirst(12)) + chunk("data", [3, 5])))
        malformed.append(riff(Array(wav().dropFirst(12)) + Array("JUNK".utf8) + [1,0,0,0,42]))
        for invalid in malformed { await require(.invalidAudio) { try await resolve(envelope(invalid)) } }
        print("PASS \(malformed.count) invalid, ambiguous, silent or truncated WAV fixtures rejected")

        let mock = try await liveEntry("正常配音")
        precondition(mock.count == 960)
        await require(.authentication) { try await liveEntry("401") }
        await require(.tooLarge) { try await liveEntry("huge") }
        await require(.tooLarge) { try await liveEntry("overflow") }
        let pending = Task { try await liveEntry("hold") }
        for _ in 0..<5000 where MiMoOfflineProtocol.state.count < 5 {
            try await Task.sleep(nanoseconds: 1_000_000)
        }
        precondition(MiMoOfflineProtocol.state.count == 5)
        pending.cancel()
        do { _ = try await pending.value; fatalError("Expected cancellation") } catch is CancellationError {}
        precondition(MiMoOfflineProtocol.state.count == 5)
        await require(.forbidden) {
            try await MiMoTTS.synthesize(text:fixture,apiKey:key,voice:"茉莉",sampleRate:48_000,authorize:{
                throw MiMoTTS.Failure.forbidden
            })
        }
        precondition(MiMoOfflineProtocol.state.count == 5,"a rejected just-in-time approval must not invoke URLProtocol")
        print("PASS production URLSession path on in-memory URLProtocol: one-use authorization at resume, two-chunk success, 401, size caps, cancellation; no retries")
    }
}
