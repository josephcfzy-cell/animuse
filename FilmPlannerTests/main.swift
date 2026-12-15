import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

enum PlannerKind { case builtin, cloud, onDevice }

@MainActor
final class AppModel {
    var chatBusy = false
    var isPlanning = false
    let documentEpoch = UUID()
    var plannerKind: PlannerKind = .onDevice
    var cloudBaseURL = "https://example.invalid/v1"
    var cloudAPIKey = ""
    let cloudProvider: CloudProvider = .openAI
    let cloudModel = "test"
    let detectedModels: [String] = []
}

private final class FixtureProtocol: URLProtocol {
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}
    override func startLoading() {
        guard let url = request.url, url.host == "example.invalid",
              request.httpMethod == "POST",
              let data = request.httpBody,
              let body = try? JSONSerialization.jsonObject(with: data) as? [String:Any],
              let messages = body["messages"] as? [[String:String]], messages.count == 2,
              messages.first?["role"] == "system",
              messages.first?["content"]?.hasPrefix(AnimuseTaskManual.cloud + "Direct one original ") == true,
              messages.last?["role"] == "user",
              request.value(forHTTPHeaderField: "Authorization") == "Bearer test-fixture", let client else {
            client?.urlProtocol(self, didFailWithError: URLError(.badURL))
            return
        }
        var draft = """
        {"title":"预报","synopsis":"机器人察觉微光","duration":12,"character":"robot","continuity":"linked","scoreStyle":"tension","shots":[
          {"title":"看见","duration":4,"look":"rain_night","motion":"walk","camera":"wide","subtitle":"","narration":"","acting":"notice","actingTiming":"early"},
          {"title":"取舍","duration":4,"look":"rain_night","motion":"tilt","camera":"push","subtitle":"","narration":"","acting":"doubt"},
          {"title":"决定","duration":4,"look":"rain_night","motion":"point","camera":"pull","subtitle":"","narration":"","acting":"resolve"}]}
        """
        if url.path.hasPrefix("/invalid-acting") { draft = draft.replacingOccurrences(of: "\"notice\"", with: "\"invented\"") }
        if url.path.hasPrefix("/invalid-export") {
            draft = "{\"directExport\":true," + String(draft.dropFirst())
        }
        let envelope = try! JSONSerialization.data(withJSONObject: ["choices":[["message":["content":draft]]]])
        let reply = HTTPURLResponse(url: url, statusCode: 200, httpVersion: "HTTP/1.1",
                                    headerFields: ["Content-Type":"application/json", "Content-Length":String(envelope.count)])!
        client.urlProtocol(self, didReceive: reply, cacheStoragePolicy: .notAllowed)
        client.urlProtocol(self, didLoad: envelope)
        client.urlProtocolDidFinishLoading(self)
    }
}

@main
enum FilmPlannerRegression {
    @MainActor
    static func main() async throws {
        let model = AppModel()
        let brief = "雨夜里，一只迷路的小星星和机器人一起找灯塔。"
        let cinematic = try await model.requestShortFilmDraft(brief: brief, seconds: 20, offline: true, format: "cinema", continuity: "linked")
        precondition(cinematic.format == "cinema" && cinematic.continuity == "linked" && !model.isPlanning)
        let wide = try ShortFilmDirector.project(from: cinematic)
        precondition(wide.canvasWidth == 1920 && wide.canvasHeight == 1080 && wide.fps == 24)

        model.plannerKind = .builtin
        let previous = try await model.requestShortFilmDraft(brief: brief, seconds: 20, offline: false)
        let portrait = try ShortFilmDirector.project(from: previous)
        precondition(portrait.canvasWidth == 1080 && portrait.canvasHeight == 1920 && portrait.fps == 30)
        precondition(!model.isPlanning)

        model.chatBusy = true
        do {
            _ = try await model.requestShortFilmDraft(brief: brief, seconds: 20, offline: true, format: "cinema")
            fatalError("Busy app should not begin another request.")
        } catch {
            precondition(!model.isPlanning)
        }
        model.chatBusy = false

        model.plannerKind = .cloud
        do {
            _ = try await model.requestShortFilmDraft(brief: brief, seconds: 20, offline: false, format: "cinema")
            fatalError("A missing key must not start a cloud request.")
        } catch {
            precondition(error.localizedDescription.contains("HTTPS") && !model.isPlanning)
        }
        let json = String(decoding: try JSONEncoder().encode(previous), as: UTF8.self)
        let upgraded = try ShortFilmPrompt.parse(json, requestedSeconds: previous.duration, format: "cinema")
        precondition(upgraded.format == "cinema")
        var authored = upgraded
        authored.continuity = "independent"
        authored.shots[0].characterView = "profile"
        let authoredJSON = String(decoding: try JSONEncoder().encode(authored), as: UTF8.self)
        let reloaded = try ShortFilmPrompt.parse(authoredJSON, requestedSeconds: authored.duration, format: "cinema")
        precondition(reloaded.continuity == "independent" && reloaded.shots[0].characterView == "profile")
        let relinked = try ShortFilmPrompt.parse(authoredJSON, requestedSeconds: authored.duration,
                                                 format: "cinema", continuity: "linked")
        precondition(relinked.continuity == "linked" && relinked.shots[0].characterView == "profile")
        let guide = ShortFilmPrompt.externalInstructions(brief: brief, requestedSeconds: 20, format: "cinema")
        precondition(guide.hasPrefix(AnimuseTaskManual.cloud + "Direct one original "))
        precondition(guide.contains("16:9") && guide.contains("24 fps") && guide.contains(brief))
        precondition(guide.contains("actingTiming") && guide.contains("scoreStyle"))
        model.cloudAPIKey = "test-fixture"
        let direct = try await model.requestShortFilmDraft(brief: brief, seconds: 12, offline: false, format: "cinema",
                                                           filmProtocolClass: FixtureProtocol.self)
        precondition(direct.scoreStyle == "tension" && direct.shots[0].acting == "notice" && direct.shots[0].actingTiming == "early")
        precondition(direct.shots[1].acting == "doubt" && direct.shots[1].actingTiming == nil)
        let directed = try ShortFilmDirector.project(from: direct)
        precondition(directed.fps == 24 && directed.duration == 12 && !model.isPlanning)
        for path in ["invalid-acting", "invalid-export"] {
            model.cloudBaseURL = "https://example.invalid/\(path)"
            do {
                _ = try await model.requestShortFilmDraft(brief: brief, seconds: 12, offline: false,
                                                         filmProtocolClass: FixtureProtocol.self)
                fatalError("Unexpected fields or invented enum values should be refused.")
            } catch ShortFilmPrompt.Problem.invalidDraft {
                precondition(!model.isPlanning)
            }
        }
        var editorial = direct
        editorial.shots[0].framing = "detail"
        editorial.shots[0].characterView = "front"
        editorial.shots[0].duration = 2
        editorial.shots[0].narration = "机器人推开门听到脚步下定决心"
        editorial.shots[0].blocking = "left"
        editorial.shots[1].motion = "walk"
        editorial.shots[1].blocking = "right"
        let preflight = ShortFilmPreflight.check(editorial, narrating: true)
        precondition(preflight == [.init(shot: 0, concern: .croppedTravel), .init(shot: 0, concern: .onCameraTravel),
                                   .init(shot: 0, concern: .denseNarration), .init(shot: 1, concern: .directionChange)])
        precondition(!ShortFilmPreflight.check(editorial, narrating: false).contains { $0.concern == .denseNarration })
        for i in editorial.shots.indices {
            editorial.shots[i].framing = "medium"
            editorial.shots[i].camera = "push"
        }
        precondition(ShortFilmPreflight.check(editorial, narrating: true).contains(.init(shot: 2, concern: .repeatedCoverage)))
        print("Film planner: offline, mock-provider and non-destructive preflight scenarios passed.")
    }
}
