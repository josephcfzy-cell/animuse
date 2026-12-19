import XCTest
@testable import Animuse

/// Decisions behind three stops seen on a phone on 2026-12-18: a long tale
/// refused for what a short film cannot carry, a scene that never arrived
/// because the model spent its output budget on reasoning, and a first shot
/// rejected for not naming the setting it inherits.
final class StoryReviewPolicyTests: XCTestCase {
    private func review(_ json: String) throws -> DirectorStoryReview {
        try JSONDecoder().decode(DirectorStoryReview.self, from: Data(json.utf8))
    }

    /// The reviewer's word separates another story from a compressed
    /// adaptation. An answer without the word is the same story.
    func testAVerdictSeparatesAnotherStoryFromACompressedAdaptation() throws {
        XCTAssertEqual(try review(#"{"issues":[]}"#).outcome, .approved)
        XCTAssertEqual(try review(#"{"issues":[],"unrelated":false}"#).outcome, .approved)
        XCTAssertEqual(try review(#"{"issues":["ending"],"shotIssues":[{"shot":5,"issues":["ending"]}],"unrelated":false}"#).outcome, .withReservations)
        XCTAssertEqual(try review(#"{"issues":["omittedEvent"]}"#).outcome, .withReservations, "a legacy answer without the word")
        XCTAssertEqual(try review(#"{"issues":["cast","setting"],"unrelated":true}"#).outcome, .anotherStory)
    }

    /// What the production record shows: Chinese labels and shot numbers.
    func testReservationsAreSummarizedWithShotNumbersAndLabels() throws {
        XCTAssertEqual(DirectorStoryReview.summary(try review(#"{"issues":[]}"#)), "")
        let mixed = try review(#"{"issues":["ending","omittedEvent","tone"],"shotIssues":[{"shot":5,"issues":["ending"]}],"unrelated":false}"#)
        XCTAssertEqual(DirectorStoryReview.summary(mixed), "第 5 镜 结局 / 全片 省略事件、基调")
        let whole = try review(#"{"issues":["cast","eventOrder","setting","ending"],"unrelated":true}"#)
        XCTAssertEqual(DirectorStoryReview.summary(whole), "全片 角色、事件次序、场景、结局")
    }

    /// The reviewer is told what a short film may leave out, and what still
    /// must be refused.
    func testTheReviewInstructionKeepsBothHalvesOfTheRule() {
        for phrase in ["This is a short film: judge whether the storyboard is a faithful adaptation of the story for its length",
                       "Compression is faithful",
                       #""unrelated":true only when the board tells a different story than the user's"#,
                       "Do not demand detail absent from the story",
                       "Do not approve a substituted stock actor, object or unrelated story",
                       "Assess semantic plan fidelity only, not visual rendering quality",
                       "No prose or scores"] {
            XCTAssertTrue(DirectorStoryReview.instructions.contains(phrase), phrase)
        }
    }

    /// A first shot with no location has nothing to continue but the setting.
    func testAFirstShotWithoutALocationPlaysInTheSetting() {
        var board = DirectorBoard.fixture
        XCTAssertNil(board.shots.first?.location)
        board.nameFirstLocation()
        XCTAssertEqual(board.shots.first?.location, board.setting)
        XCTAssertEqual(board.shots.dropFirst().compactMap(\.location), [], "only the first shot is named")
        var written = board
        written.shots[0].location = "别处"
        written.nameFirstLocation()
        XCTAssertEqual(written.shots.first?.location, "别处", "a location the model did write is kept")
        var empty = board
        empty.shots = []
        empty.nameFirstLocation()
    }

    /// GLM reasons before answering out of the same `max_tokens`. A scene spent
    /// all 8192 tokens reasoning and returned nothing; with reasoning off the
    /// same request answered in 18 seconds.
    func testReasoningIsTurnedOffOnlyWhereItStarvesTheAnswer() {
        XCTAssertTrue(CloudWire.reasonsBeforeAnswering("glm-5.4"))
        XCTAssertTrue(CloudWire.reasonsBeforeAnswering(" GLM-4.6 "))
        XCTAssertFalse(CloudWire.reasonsBeforeAnswering("gpt-4o"))
        XCTAssertFalse(CloudWire.reasonsBeforeAnswering("claude-sonnet"))
    }

    /// The field is sent only when a caller asks, so other endpoints see the
    /// request they always saw.
    func testTheThinkingFieldIsSentOnlyWhenAskedFor() throws {
        func body(_ thinking: Bool?) throws -> [String: Any] {
            var input = CloudWire.ChatInput(provider: .openAI, baseURL: "https://api.z.ai/api/coding/paas/v4",
                                            apiKey: "test-key", model: "glm-5.4", system: "system", user: "user")
            input.thinking = thinking
            let request = CloudWire.chatRequest(input)
            return try XCTUnwrap(JSONSerialization.jsonObject(with: try XCTUnwrap(request.httpBody)) as? [String: Any])
        }
        XCTAssertNil(try body(nil)["thinking"])
        XCTAssertEqual(try body(false)["thinking"] as? [String: String], ["type": "disabled"])
        XCTAssertEqual(try body(true)["thinking"] as? [String: String], ["type": "enabled"])
        XCTAssertEqual(try body(nil)["max_tokens"] as? Int, 4096)
        XCTAssertEqual((try body(false)["messages"] as? [[String: Any]])?.count, 2)
    }

    /// A model that used the whole limit on reasoning is reported as cut off,
    /// not as the author of a malformed document.
    func testACutOffAnswerIsRecognized() {
        let cut = Data(#"{"choices":[{"finish_reason":"length","message":{"content":"","reasoning_content":"thinking"}}]}"#.utf8)
        let whole = Data(#"{"choices":[{"finish_reason":"stop","message":{"content":"{}"}}]}"#.utf8)
        XCTAssertTrue(CloudWire.stoppedAtLimit(provider: .openAI, data: cut))
        XCTAssertFalse(CloudWire.stoppedAtLimit(provider: .openAI, data: whole))
        XCTAssertFalse(CloudWire.stoppedAtLimit(provider: .openAI, data: Data("not json".utf8)))
        XCTAssertTrue(CloudWire.stoppedAtLimit(provider: .anthropic, data: Data(#"{"stop_reason":"max_tokens"}"#.utf8)))
        XCTAssertFalse(CloudWire.carriesObject(""))
        XCTAssertFalse(CloudWire.carriesObject("a scene with no braces"))
        XCTAssertFalse(CloudWire.carriesObject("}{"))
        XCTAssertTrue(CloudWire.carriesObject("Here it is: {\"pieces\":[]} done"))
        XCTAssertEqual(FilmRequestError.cutOff.errorDescription,
                       "模型的回答在输出上限处被截断，它把额度用在了推理上。请缩短要求，或换用输出上限更高的模型。")
    }

    /// Six flat layers of three contours each. Layers are, in order: far sky,
    /// middle ground, near ground, a band along the bottom whose top edge is at
    /// y = 898, a strip at the right edge and a strip at the left edge.
    private func scene(foreground: [Int]) -> DirectorScenery {
        func piece(_ name: String, _ box: (Int, Int, Int, Int)) -> DirectorScenery.Piece {
            let (x, y, w, h) = box
            let path = "3A4A6B M \(x) \(y) L \(x + w) \(y) L \(x + w) \(y + h) L \(x) \(y + h) Z"
            return .init(name: name, paths: [path, path, path])
        }
        var pieces = [piece("far", (0, 0, 1920, 200)), piece("middle", (0, 200, 1920, 300)), piece("near", (0, 500, 1920, 200)),
                      piece("band", (0, 898, 1920, 182)), piece("right", (1700, 0, 300, 1080)), piece("left", (-100, 0, 300, 1080))]
        for index in foreground { pieces[index].foreground = true }
        return DirectorScenery(background: "2B3A67", pieces: pieces)
    }

    /// A foreground layer that breaks the placement rule keeps its place among
    /// the depth layers. Two scenes in a row were refused for a band whose top
    /// edge sat two units above the line.
    func testAForegroundLayerThatBreaksTheRuleBecomesADepthLayer() throws {
        let raw = scene(foreground: [3])
        XCTAssertThrowsError(try raw.layers()) { error in
            let message = (error as? DirectionFailure)?.message ?? "\(error)"
            XCTAssertTrue(message.contains("AI 原创场景未通过图层、路径或画幅检查"), message)
            XCTAssertTrue(message.contains("第 4 层") && message.contains("foreground"), "the reason names the rule and the layer: " + message)
        }
        let settled = raw.settlingForeground()
        XCTAssertEqual(settled.demoted, [4])
        XCTAssertNil(settled.scene.pieces[3].foreground)
        let layers = try settled.scene.layers()
        XCTAssertEqual(layers.count, 7, "the ground colour and six layers")
        XCTAssertFalse(layers[4].tags.contains("film-original-foreground"), "the band is drawn behind the actors")
        XCTAssertEqual(layers[4].order, -899 + 3)
    }

    /// Strips at either side are what foreground is for; they keep it.
    func testForegroundStripsAtTheSidesAreKept() throws {
        let settled = scene(foreground: [3, 4, 5]).settlingForeground()
        XCTAssertEqual(settled.demoted, [4])
        XCTAssertEqual(settled.scene.pieces[4].foreground, true)
        XCTAssertEqual(settled.scene.pieces[5].foreground, true)
        _ = try settled.scene.layers()
    }

    /// Every other refusal says which rule it broke.
    func testASceneRefusalNamesItsRule() {
        let refused: [(json: String, reason: String)] = [
            (#"{"background":"112233","pieces":[]}"#, "pieces 需要 3–12 层"),
            (##"{"background":"#112233","pieces":[]}"##, "background 须是 6 位十六进制颜色"),
            (#"{"background":"112233","pieces":[{"name":"a","paths":[]}]}"#, "第 1 层需要 2–20 条轮廓")]
        for (json, reason) in refused {
            XCTAssertThrowsError(try JSONDecoder().decode(DirectorScenery.self, from: Data(json.utf8)).layers()) { error in
                XCTAssertTrue((error as? DirectionFailure)?.message.contains(reason) == true, "\(error)")
            }
        }
    }
}
