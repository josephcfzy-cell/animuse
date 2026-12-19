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
}
