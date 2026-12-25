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

    /// Only a speaker gets a speaker hint. Silent beats have no preset lens.
    func testSpeakingShotIsCloseAndSilentFramingIsOpen() throws {
        let voice = try plan("剧情成片：8秒，小狐狸挥手。小兔说：“你好”。小狐狸点头。")
        XCTAssertEqual(voice.beatCount, 3)
        let rows = FilmShotTable.rows(beats: FilmAgentStory.storyBeats(FilmAgentStory.storyBody(voice.story) ?? ""))
        let speaking = Set(voice.speakingBeats.compactMap { FilmShotTable.shot(ofBeat: $0, in: rows) })
        XCTAssertEqual(speaking, [1], "the second sentence is the only speaking shot")
        XCTAssertEqual(FilmShotTable.framing(1, of: rows, speaking: speaking), "主角、对手或中间角色（按说话者选择）")
        XCTAssertEqual(FilmShotTable.framing(0, of: rows, speaking: speaking), "自选")
        XCTAssertEqual(FilmShotTable.framing(2, of: rows, speaking: speaking), "自选")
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
        for hint in [text,unlocked] {
            XCTAssertEqual(hint.components(separatedBy:"| 自选 |").count-1,rows.count)
            XCTAssertFalse(hint.contains("双人或推进"))
        }
    }

    /// The local coverage check compares a board against the table's rows: a
    /// missing or extra shot is rejected, and one- or two-sentence stories keep
    /// their establishing and closing coverage (so exactly three shots is right).
    func testCoverageMatchesSentenceCountWithSyntheticShots() throws {
        for sentences in 1...6 {
            let story = (0..<sentences).map { _ in "小狐狸点头" }.joined(separator: "。")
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

/// The production receipt names the same authored line for every shot count,
/// and a visual review reports only validated codes and shot numbers.
extension DirectorShotTableTests {
    func testReceiptsUseTheSameAuthoredLineAsTheDirector() {
        for count in 1...24 {
            let rows = FilmShotTable.rows(beats: Array(repeating: "同一事件", count: count))
            for beat in 0..<count {
                let index = FilmAgentStory.authoredShotIndex(beat, count: count)
                XCTAssertNotNil(rows[index])
                XCTAssertEqual(FilmShotTable.sourceLabel(shot: index, count: count), "第 \(beat+1) 句")
            }
            for i in rows.indices where rows[i] == nil {
                XCTAssertEqual(FilmShotTable.sourceLabel(shot: i, count: count), i == 0 ? "建立" : "收尾")
            }
        }
        // A position outside the film has no line to name.
        XCTAssertEqual(FilmShotTable.sourceLabel(shot: 3, count: 1), "")
        XCTAssertEqual(FilmShotTable.sourceLabel(shot: 0, count: 0), "")
    }

    func testReviewReceiptKeepsOnlyDefectsAndShotNumbers() {
        let findings: [DirectorVisualReview.Shot] = [
            .init(shot: 1, issues: []), .init(shot: 2, issues: [.character, .prop], actors: [1]),
            .init(shot: 3, issues: [.composition])
        ]
        XCTAssertEqual(DirectorVisualReview.summary(findings), "第 2 镜 角色、道具 / 第 3 镜 构图")
        XCTAssertEqual(DirectorVisualReview.summary([.init(shot: 1, issues: [])]), "")
    }
}

/// The cast lock is a pure comparison: no request, artwork or material name
/// takes part. A re-plan keeps the approved actors only when they are the same
/// actors under the same art direction, and each kept drawing can still act
/// what the new shots ask of it.
final class DirectorCastLockTests: XCTestCase {
    private let art = "统一测试画风：扁平矢量，暖色侧光。"
    /// The approved board with its art direction, as a cloud plan returns it.
    private var approved: DirectorBoard {
        var board = DirectorBoard.fixture
        board.artDirection = art
        return board
    }
    private func castLock(_ board: DirectorBoard, drawings: [Int: [DirectorPart]] = [:],
                          branches: [Int: UUID] = [:], file: StaticString = #filePath, line: UInt = #line) throws -> DirectorCastLock {
        try XCTUnwrap(DirectorCastLock(board: board, drawings: drawings, branches: branches), file: file, line: line)
    }
    /// The same approved cast with revised shots.
    private func revised(_ edit: (inout DirectorBoard) -> Void) -> DirectorBoard {
        var board = DirectorBoard.fixture
        board.artDirection = art
        edit(&board)
        return board
    }

    /// Changing shots or the scene keeps every actor and every kept drawing.
    func testNormalShotChangeKeepsTheApprovedCast() throws {
        let lock = try castLock(approved, drawings: [0: DirectorFixture.drawing, 1: DirectorFixture.drawing],
                            branches: [1: UUID()])
        XCTAssertNoThrow(try lock.validate(revised { board in
            board.setting = "另一个测试场地"
            board.shots[2].beat = "乙跃起，甲退开再回望"
        }))
        // Nothing is locked before the first board exists.
        XCTAssertNil(DirectorCastLock(board: nil, drawings: [:], branches: [:]))
    }

    /// A renamed, redesigned, added, dropped or reordered role is another cast.
    func testChangedOrReorderedCastIsRefused() throws {
        let lock = try castLock(approved, drawings: [0: DirectorFixture.drawing])
        // A nested function, not a closure: inside a closure the compiler reads
        // the asserted `try` as the closure's own.
        func refused(_ board: DirectorBoard, _ reason: String) {
            XCTAssertThrowsError(try lock.validate(board), reason) { error in
                XCTAssertTrue((error as? DirectionFailure)?.message.contains("重新分镜时保留选角") == true, "\(error)")
            }
        }
        refused(revised { $0.cast[0].design = "换了设定的甲" }, "a redesigned role")
        refused(revised { $0.cast[0].name = "丙" }, "a renamed role")
        refused(revised { $0.cast = Array($0.cast.reversed()) }, "a reordered cast")
        refused(revised { $0.cast = [$0.cast[0]] }, "a dropped role")
        refused(revised { $0.cast.append(.init(name: "丙", design: "测试角色丙")) }, "an added role")
        // The approved artwork was drawn under one art direction.
        refused(revised { $0.artDirection = "另一种测试画风" }, "a changed art direction")
    }

    /// The kept drawing must still satisfy what the new shots ask of its actor.
    func testArtworkThatCannotActTheNewShotsIsRefusedByPosition() throws {
        // The fixture has a separate near arm but no palm landmark.
        let lock = try castLock(approved, drawings: [0: DirectorFixture.drawing])
        XCTAssertNoThrow(try lock.validate(revised { board in
            board.shots[1].moves[0] = "挥手"
            board.shots[1].gestureTiming = [.init(actor: 0, start: 0, end: 100)]
        }), "a timed wave needs the separate near arm the fixture has")
        XCTAssertThrowsError(try lock.validate(revised { $0.shots[1].handshakeBeat = 1 })) { error in
            let message = (error as? DirectionFailure)?.message ?? ""
            XCTAssertTrue(message.contains("第 1 位角色"), message)
            XCTAssertTrue(message.contains("舍弃原画") && message.contains("关闭「重新分镜时保留选角」"), message)
            XCTAssertFalse(message.contains("甲"), "a refusal names a position, never a role")
        }
        // Imported material is not original artwork; it keeps its own checks.
        let imported = try castLock(approved, drawings: [0: DirectorFixture.drawing], branches: [0: UUID()])
        XCTAssertNoThrow(try imported.validate(revised { $0.shots[1].handshakeBeat = 1 }))
        // An actor whose drawing was discarded is drawn again later. A new
        // performance asked of that actor is fine; the same request for the
        // actor whose drawing is kept needs that drawing's articulated arm.
        let curve = DirectorBoard.OriginalPerformance.Curve(
            joint: .nearShoulder, keys: [.init(at: 0, degrees: 0), .init(at: 50, degrees: -40), .init(at: 100, degrees: 0)])
        let partial = try castLock(approved, drawings: [1: DirectorFixture.drawing])
        XCTAssertNoThrow(try partial.validate(revised { $0.shots[1].originalPerformance = [.init(actor: 0, curves: [curve])] }))
        XCTAssertThrowsError(try partial.validate(revised { $0.shots[1].originalPerformance = [.init(actor: 1, curves: [curve])] }))
    }

    /// A kept entry must address one of the approved actors.
    func testEntriesOutsideTheCastAreRefused() throws {
        let drawings = try castLock(approved, drawings: [2: DirectorFixture.drawing])
        XCTAssertThrowsError(try drawings.validate(revised { _ in }))
        let branches = try castLock(approved, branches: [7: UUID()])
        XCTAssertThrowsError(try branches.validate(revised { _ in }))
    }
}
