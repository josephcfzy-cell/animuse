import Foundation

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
