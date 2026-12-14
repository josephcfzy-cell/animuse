import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

// Exercise the app's complete real wire codec and film transaction together,
// while substituting HTTP transport, playback, and destination storage only.
// The independent WAV fixtures are tones, not samples of Xiaomi's actual voice.
enum ProjectStore {
    static let audioDirectory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    static func audioURL(fileName: String) -> URL? {
        let url = audioDirectory.appendingPathComponent(fileName)
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }
}

// Keep the production adapter, request and its URLSession intact. The
// compile-time MIMO_WIRE_TESTS hook routes every URL into this protocol.
final class MiMoOfflineProtocol: URLProtocol {
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        do {
            let (bytes, response) = try FixtureServer.shared.respond(request)
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: bytes)
            client?.urlProtocolDidFinishLoading(self)
        } catch {
            client?.urlProtocol(self, didFailWithError: error)
        }
    }
    override func stopLoading() {}
}

private final class FixtureServer: @unchecked Sendable {
    private let lock = NSLock()
    static let shared = FixtureServer()
    static let testKey = "sk-" + UUID().uuidString
    static let lines = ["“你听！”星星说。", "灯亮了。"]
    static let privateNote = "not-part-of-the-narration"
    private var isDenied = false
    private var calls: [String] = []

    private func payload(_ request: URLRequest) throws -> Data {
        if let data = request.httpBody { return data }
        // Darwin URLSession may present an HTTP body as a stream instead.
        guard let stream = request.httpBodyStream else { throw URLError(.badURL) }
        stream.open()
        defer { stream.close() }
        var data = Data(), buffer = [UInt8](repeating: 0, count: 1024)
        while data.count <= 64 * 1024 {
            let count = stream.read(&buffer, maxLength: buffer.count)
            if count == 0 { return data }
            guard count > 0 else { throw URLError(.cannotDecodeRawData) }
            data.append(contentsOf: buffer.prefix(count))
        }
        throw URLError(.dataLengthExceedsMaximum)
    }

    func respond(_ request: URLRequest) throws -> (Data, URLResponse) {
        let bytes = try payload(request)
        precondition(request.url?.absoluteString == "https://api.xiaomimimo.com/v1/chat/completions")
        precondition(request.httpMethod == "POST")
        precondition(request.value(forHTTPHeaderField: "api-key") == Self.testKey)
        let body = try JSONSerialization.jsonObject(with: bytes) as! [String: Any]
        precondition(body["model"] as? String == "mimo-v2.5-tts")
        precondition(body["stream"] as? Bool != true)
        let spec = body["audio"] as! [String: Any]
        precondition(spec["voice"] as? String == "茉莉" && spec["format"] as? String == "wav")
        let lines = body["messages"] as! [[String: Any]]
        let spoken = lines.filter { $0["role"] as? String == "assistant" }
        precondition(spoken.count == 1)
        let sentence = spoken[0]["content"] as! String
        precondition(Self.lines.contains(sentence))
        let serialized = String(decoding: bytes, as: UTF8.self)
        precondition(!serialized.contains(Self.privateNote) && !serialized.contains(Self.testKey))
        precondition(!serialized.contains("scoreStyle") && !serialized.contains("tension"))
        let isDenied = lock.withLock {
            calls.append(sentence)
            return self.isDenied
        }
        let response = HTTPURLResponse(url: request.url!, statusCode: isDenied ? 401 : 200,
                                       httpVersion: nil, headerFields: ["Content-Type": "application/json"])!
        if isDenied {
            let error: [String: Any] = ["error": ["message": Self.testKey + " " + Self.privateNote]]
            return (try JSONSerialization.data(withJSONObject: error), response)
        }
        let source = sentence == Self.lines[0] ? 1 : 2
        let wav = try Data(contentsOf: URL(fileURLWithPath: CommandLine.arguments[source]))
        let message: [String: Any] = ["role": "assistant", "audio": ["data": wav.base64EncodedString()]]
        let payload: [String: Any] = ["choices": [["message": message, "finish_reason": "stop", "index": 0]]]
        return (try JSONSerialization.data(withJSONObject: payload), response)
    }

    func takeCalls(andDeny deny: Bool = false) -> [String] {
        lock.withLock {
            defer { calls.removeAll(); isDenied = deny }
            return calls
        }
    }
}

@MainActor
final class AppModel {
    var documentEpoch = UUID()
    var revision = 0
    var exportTask: Task<Void, Never>?
    var speechTask: Task<Void, Never>?
    var chatBusy = false
    var isPlanning = false
    var recorder: Bool?
    var isRecording = false
    var filmInstallationInProgress = false
    var miMoConfigurationVersion = UUID()
    var miMoAPIKey = FixtureServer.testKey
    var miMoVoice = "茉莉"
    var installed: [Project] = []
    var plays = 0

    nonisolated static func renderSpeech(_ text: String, style: String, sampleRate: Double) async throws -> [Float] {
        preconditionFailure("Cloud path must not silently use the device voice")
    }

    func createDocument(_ candidate: Project) -> Bool {
        installed.append(candidate)
        documentEpoch = UUID()
        return true
    }

    func play() { plays += 1 }
}

@main
struct MiMoFilmIntegration {
    @MainActor static func main() async throws {
        let fm = FileManager.default
        let root = ProjectStore.audioDirectory
        try fm.createDirectory(at: root, withIntermediateDirectories: false)
        defer { try? fm.removeItem(at: root) }
        let json = try String(contentsOfFile: CommandLine.arguments[3], encoding: .utf8)
        var draft = try ShortFilmPrompt.parse(json, requestedSeconds: 20, format: "cinema")
        let words = FixtureServer.lines
        draft.synopsis = FixtureServer.privateNote
        draft.scoreStyle = "tension"
        draft.shots[0].narration = words[0]
        draft.shots[1].narration = "   "
        draft.shots[2].narration = words[1]
        draft.shots[3].narration = words[0]
        draft.shots[4].narration = ""
        let model = AppModel()
        try await model.installShortFilm(draft, narrate: true, score: false, useMiMo: true)
        let requests = FixtureServer.shared.takeCalls()
        precondition(requests == words && model.installed.count == 1 && model.plays == 1)
        let dry = model.installed[0]
        precondition(!dry.audio!.displayName.contains("悬念脉冲"))
        let mono = VoiceSamples.readWAV(ProjectStore.audioURL(fileName: dry.audio!.fileName)!, sampleRate: 48000)!
        precondition(mono.count == 960_000)
        let lineSize = 24_000
        let first = mono.firstIndex(where: { abs($0) > 0.001 })!
        precondition(first > 0 && first < 6_000)
        let word = Array(mono[(first - 1)..<(first - 1 + lineSize)])
        let crossings = zip(word, word.dropFirst()).filter { $0.0 <= 0 && $0.1 > 0 }.count
        precondition((219...221).contains(crossings))
        precondition(mono[(48_000 * 5)..<(48_000 * 8)].allSatisfy { $0 == 0 })
        let second = 8 * 48_000 + first - 1
        let other = Array(mono[second..<(second + lineSize / 2)])
        let secondCrossings = zip(other, other.dropFirst()).filter { $0.0 <= 0 && $0.1 > 0 }.count
        precondition((164...166).contains(secondCrossings))
        precondition(mono[(second + lineSize / 2)..<(12 * 48_000)].allSatisfy { $0 == 0 })
        let repeatAt = 12 * 48_000 + first - 1
        precondition(Array(mono[repeatAt..<(repeatAt + lineSize)]) == word)
        print("PASS intercepted HTTP request → independent 24 kHz PCM16 → time-aligned 48 kHz track, 2 calls for 3 lines")

        try await model.installShortFilm(draft, narrate: true, score: true, useMiMo: true)
        let replay = FixtureServer.shared.takeCalls(andDeny: true)
        precondition(replay == words && model.installed.count == 2)
        let project = model.installed[1]
        precondition(project.audio!.displayName.contains("悬念脉冲"))
        let rendered = ProjectStore.audioURL(fileName: project.audio!.fileName)!
        let stereo = VoiceSamples.readWAV(rendered, sampleRate: 48000, channels: 2)!
        precondition(stereo.count == 1_920_000)
        precondition(stride(from: 0, to: stereo.count, by: 2).contains { abs(stereo[$0] - stereo[$0 + 1]) > 0.002 })
        let pack = root.appendingPathComponent("sample.animuse-pack")
        try ProjectPack.save(project, audioURL: rendered, to: pack)
        let bytes = try Data(contentsOf: pack)
        let (roundtrip, wav, _) = try ProjectPack.load(bytes)
        let actual = try Data(contentsOf: rendered)
        precondition(roundtrip == project && wav == actual)
        precondition(bytes.range(of: Data(FixtureServer.testKey.utf8)) == nil)
        let html = HTMExport.encode(project: roundtrip, audio: wav, audioMime: "audio/wav",
                                    options: .init(fps: 4, loops: false))
        precondition(!html.contains(FixtureServer.testKey) && html.contains(actual.base64EncodedString()))
        print("PASS local tension score + MiMo fixture → stereo → project pack and HTML carry the same audio, no API key")

        let fileList = try fm.contentsOfDirectory(atPath: root.path).sorted()
        do {
            try await model.installShortFilm(draft, narrate: true, score: true, useMiMo: true)
            preconditionFailure("401 must not create a film")
        } catch {
            let text = error.localizedDescription
            precondition(text.contains(MiMoTTS.Failure.authentication.localizedDescription))
            precondition(!text.contains(FixtureServer.testKey) && !text.contains(FixtureServer.privateNote))
        }
        let failed = FixtureServer.shared.takeCalls()
        let filesAfterFailure = try fm.contentsOfDirectory(atPath: root.path).sorted()
        precondition(failed == [words[0]] && fileList == filesAfterFailure)
        precondition(model.installed.count == 2 && !model.filmInstallationInProgress)
        print("PASS rejected service response: no new file, retry, credential leak, or hidden fallback")
    }
}
