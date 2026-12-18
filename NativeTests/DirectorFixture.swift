import Foundation
import XCTest
@testable import Animuse

/// Test-only storyboard and vector drawings. The app ships no stock story or
/// actor, so native tests build a neutral two-actor board from plain numbers.
/// The board is an ordinary `DirectorBoard`: it passes the same validation,
/// cut clock and music planning as a model-authored one.
extension DirectorBoard {
    static var fixture: DirectorBoard {
        DirectorBoard(title: "双人测试", setting: "测试场地", cast: [
            .init(name: "甲", design: "测试角色甲"),
            .init(name: "乙", design: "测试角色乙")
        ], shots: [
            .init(beat: "甲走入画面", lens: "推进", moves: ["前行", "静候"], end: [33, 82], weight: 4),
            .init(beat: "乙回头看向甲", lens: "对手", moves: ["回望", "蓄力"], end: [33, 77], weight: 3),
            .init(beat: "乙跃起，甲退开", lens: "全景", moves: ["闪避", "扑跃"], end: [22, 51], weight: 3),
            .init(beat: "甲转身准备", lens: "主角", moves: ["蓄力", "回望"], end: [26, 54], weight: 2),
            .init(beat: "甲伸手，乙退开", lens: "双人", moves: ["反击", "闪避"], end: [39, 69], weight: 3),
            .init(beat: "两人离开画面", lens: "拉远", moves: ["静候", "退场"], end: [39, 88], weight: 5)
        ])
    }
}

/// Minimal articulated vector drawings for the director tests. Each actor has
/// six body parts (torso, head, two arms, two legs) plus a flexible tail strip,
/// with valid contour syntax, in-bounds pivots and a total height of 360 units
/// above the ground line.
enum DirectorFixture {
    private static let torso: [String] = [
        "223344 M -60 -300 L 60 -300 L 50 -120 L -50 -120 Z",
        "334455 M -30 -280 L 30 -280 L 30 -220 L -30 -220 Z",
        "445566 M -40 -200 L 40 -200 L 35 -150 L -35 -150 Z"
    ]
    private static let head: [String] = [
        "FFCCAA M -40 -360 L 40 -360 L 40 -300 L -40 -300 Z",
        "221100 M -24 -340 L -12 -340 L -12 -330 L -24 -330 Z",
        "221100 M 12 -340 L 24 -340 L 24 -330 L 12 -330 Z"
    ]
    private static let nearArm: [String] = [
        "556677 M 60 -290 L 100 -150 L 80 -150 L 50 -290 Z",
        "556677 M 80 -150 L 100 -150 L 96 -130 L 76 -130 Z"
    ]
    private static let farArm: [String] = [
        "445566 M -60 -290 L -100 -150 L -80 -150 L -50 -290 Z",
        "445566 M -80 -150 L -100 -150 L -96 -130 L -76 -130 Z"
    ]
    private static let nearLeg: [String] = [
        "334455 M 10 -120 L 45 -120 L 45 0 L 10 0 Z"
    ]
    private static let farLeg: [String] = [
        "223344 M -45 -120 L -10 -120 L -10 0 L -45 0 Z"
    ]
    private static let tail: [String] = [
        "CC8844 M -60 -170 L -130 -150 L -170 -110 L -150 -100 L -110 -130 L -55 -145 Z"
    ]

    /// Seven parts in painter order: far leg, far arm, tail, torso, head, near leg, near arm.
    static var drawing: [DirectorPart] {
        [
            DirectorPart("远腿", -25, -120, farLeg.joined(separator: "\n")),
            DirectorPart("远臂", -60, -290, farArm.joined(separator: "\n")),
            DirectorPart("尾", -60, -160, tail.joined(separator: "\n")),
            DirectorPart("躯干", 0, -210, torso.joined(separator: "\n")),
            DirectorPart("头", 0, -310, head.joined(separator: "\n")),
            DirectorPart("近腿", 25, -120, nearLeg.joined(separator: "\n")),
            DirectorPart("近臂", 60, -290, nearArm.joined(separator: "\n"))
        ]
    }
}

/// The paragraph film director turns each story sentence into one explicit
/// storyboard row. These checks use only the local parsers and fixtures: no
/// model, network, credential or render is involved.
final class DirectorShotTableTests: XCTestCase {
    private func plan(_ raw: String) throws -> FilmAgentStory.VoicePlan {
        try FilmAgentStory.VoicePlan.parse(raw)
    }

    /// One authored sentence owns the middle shot, with establishing and
    /// closing coverage on either side.
    func testSingleSentenceOwnsTheMiddleShotWithCoverage() throws {
        let voice = try plan("剧情成片：8秒，【雨夜街道】小狐狸说：“出发吧。”")
        XCTAssertEqual(voice.beatCount, 1)
        let rows = FilmShotTable.rows(beats: FilmAgentStory.storyBeats(FilmAgentStory.storyBody(voice.story) ?? ""))
        XCTAssertEqual(rows.count, 3)
        XCTAssertNil(rows[0], "leading coverage has no authored action")
        XCTAssertEqual(rows[1], FilmAgentStory.storyBeats(FilmAgentStory.storyBody(voice.story) ?? "").first)
        XCTAssertNil(rows[2], "closing coverage has no authored action")
        XCTAssertEqual(FilmShotTable.shot(ofBeat: 0, in: rows), 1, "the sentence sits in the middle shot")
        let text = FilmShotTable.instruction(beats: FilmAgentStory.storyBeats(FilmAgentStory.storyBody(voice.story) ?? ""),
                                             seconds: 8, frames: nil, speaking: voice.speakingBeats)
        XCTAssertTrue(text.contains("exactly 3 shots"))
        XCTAssertTrue(text.contains("1 | 建立 | 全景"), text)
        XCTAssertTrue(text.contains("2 | 第 1 句 | 主角、对手或中间角色（按说话者选择）"), text)
        XCTAssertTrue(text.contains("3 | 收尾 | 全景"), text)
        // The story and its dialogue travel only in the existing story field.
        XCTAssertFalse(text.contains("出发吧"), "the table must never repeat dialogue")
        XCTAssertFalse(text.contains("小狐狸"), "the table must never repeat the story")
    }

    /// Two sentences only add closing coverage; three or more map one to one.
    func testTwoAndThreeSentencesAlignWithoutShifting() throws {
        let two = FilmShotTable.rows(beats: ["【森林】小狐狸点头", "【海边日落】小狐狸挥手"])
        XCTAssertEqual(two.count, 3)
        XCTAssertNotNil(two[0]); XCTAssertNotNil(two[1]); XCTAssertNil(two[2])
        XCTAssertEqual(FilmShotTable.shot(ofBeat: 0, in: two), 0)
        XCTAssertEqual(FilmShotTable.shot(ofBeat: 1, in: two), 1)
        XCTAssertEqual(FilmShotTable.shot(ofBeat: 2, in: two), nil, "no third authored sentence")
        let three = FilmShotTable.rows(beats: ["小狐狸走来", "小狐狸点头", "小狐狸挥手"])
        XCTAssertEqual(three.count, 3)
        XCTAssertEqual(FilmShotTable.shot(ofBeat: 2, in: three), 2, "three or more keep a one-to-one mapping")
        XCTAssertTrue(FilmShotTable.rows(beats: []).isEmpty)
    }

    /// The speaking shot is close on the named speaker; neighbours alternate.
    func testSpeakingShotIsCloseAndNeighboursAlternate() throws {
        let voice = try plan("剧情成片：8秒，小狐狸挥手。小兔说：“你好”。小狐狸点头。")
        XCTAssertEqual(voice.beatCount, 3)
        let rows = FilmShotTable.rows(beats: FilmAgentStory.storyBeats(FilmAgentStory.storyBody(voice.story) ?? ""))
        let speaking = Set(voice.speakingBeats.compactMap { FilmShotTable.shot(ofBeat: $0, in: rows) })
        XCTAssertEqual(speaking, [1], "the second sentence is the only speaking shot")
        XCTAssertEqual(FilmShotTable.size(1, of: rows, speaking: speaking), 3, "a speaking shot is close")
        XCTAssertNotEqual(FilmShotTable.size(0, of: rows, speaking: speaking),
                           FilmShotTable.size(1, of: rows, speaking: speaking), "neighbours differ in size")
        let text = FilmShotTable.instruction(beats: FilmAgentStory.storyBeats(FilmAgentStory.storyBody(voice.story) ?? ""),
                                             seconds: 8, frames: nil, speaking: voice.speakingBeats)
        XCTAssertTrue(text.contains("开口镜"), text)
        XCTAssertTrue(text.contains("轴线"), text)
        XCTAssertTrue(text.contains("连续性"), text)
        XCTAssertTrue(text.contains("总片长 8 秒"), text)
    }

    /// A locked shot clock names the exact frame count of every row.
    func testLockedFramesAreNamedPerRow() throws {
        let rows = ["小狐狸点头", "小狐狸挥手", "小狐狸鞠躬"]
        let text = FilmShotTable.instruction(beats: rows, seconds: 6, frames: [48, 48, 48], speaking: [])
        XCTAssertTrue(text.contains("| 48 帧 |"), text)
        XCTAssertTrue(text.contains("exactly 3 shots"), text)
        let unlocked = FilmShotTable.instruction(beats: rows, seconds: 6, frames: nil, speaking: [])
        XCTAssertTrue(unlocked.contains("| 按 weight |"), unlocked)
    }

    /// The local coverage check compares a board against the table's rows: a
    /// missing or extra shot is rejected, and one- or two-sentence stories keep
    /// their establishing and closing coverage (so exactly three shots is right).
    func testCoverageMatchesSentenceCountWithSyntheticShots() throws {
        for sentences in 1...6 {
            let story = (0..<sentences).map { "小狐狸点头" }.joined(separator: "。")
            let rows = FilmShotTable.rows(beats: FilmAgentStory.storyBeats(story))
            let expected = max(3, sentences)
            XCTAssertEqual(rows.count, expected, "\(sentences) sentence(s) → \(expected) shots")
            // Every authored sentence maps to exactly one distinct shot.
            let mapped = (0..<sentences).compactMap { FilmShotTable.shot(ofBeat: $0, in: rows) }
            XCTAssertEqual(mapped.count, sentences)
            XCTAssertEqual(Set(mapped).count, sentences, "no two sentences share a shot")
            XCTAssertTrue(mapped.allSatisfy { rows[$0] != nil }, "a sentence never lands on coverage")
        }
    }
}
