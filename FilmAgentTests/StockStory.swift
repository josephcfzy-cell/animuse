import Foundation

// Test-side fixture replacing the stock story generator removed upstream
// (commit 876f645 replaced `FilmAgentStory.local` with a stub that only
// threw; commit 5c10e5e deleted the stub; the same commits removed
// `DirectorBoard.legend`, `DirectorBoard.settings`, `PropFactory` and the
// `.profile` stock artwork sources).
//
// Nothing here ships stock artwork: actor sources are plain geometric
// primitives in the same neutral spirit as `NativeTests/MannequinFixture.swift`,
// `NativeTests/DirectorFixture.swift` and `NativeTests/SideWalkPropContinuityAcceptanceTests.swift`.
// Boards built by `script(_:)` pass the very same `DirectorBoard.checked`
// validation, cut clock and staging plan as a model-authored board, so the
// migrated checks keep asserting real app behavior. The enum is top-level so
// the URLProtocol fixture can serve fixture scenery from any isolation context.
enum StockStory {
        /// Replaces the removed `DirectorBoard.settings` catalog (three fixed
        /// names plus the former theme list). Seven neutral names keep the
        /// over-limit preflight case meaningful; the first entry stays the
        /// fixture legend's setting.
        static let settings = ["暮色竹林", "月夜山谷", "晨雾松岭",
                               "雨夜街道", "海边日落", "灯塔湾", "天台夜景"]

        /// Replaces the removed fixed "武松打虎" legend board. Same six-shot
        /// shape the checks were authored against; two neutral cast roles and
        /// no preset IDs anywhere.
        /// reviewedBoard's validateOriginal requires a non-nil unified art
        /// direction on every cloud storyboard; fixture boards carry a plain
        /// neutral one.
        static let artDirection = "统一的测试美术指导：几何图元原画，柔和光线。"

        static let legend: DirectorBoard = {
            var board = baseLegend
            board.artDirection = artDirection
            return board
        }()
        private static let baseLegend = DirectorBoard(title: "景阳冈 · 松风", setting: settings[0], cast: [
            .init(name: "武松", design: "束发布带、靛青短褐、束腕布靴"),
            .init(name: "猛虎", design: "橙背黑纹、白颊长尾")
        ], shots: [
            .init(beat: "暮色入林，武松听见身后草响", lens: "推进", moves: ["前行", "静候"], end: [33, 82], weight: 4),
            .init(beat: "虎伏低肩背，尾尖挑起", lens: "对手", moves: ["回望", "蓄力"], end: [33, 77], weight: 3),
            .init(beat: "猛虎跃出，武松撤步让开", lens: "全景", moves: ["闪避", "扑跃"], end: [22, 51], weight: 3),
            .init(beat: "衣带急收，武松转身蓄势", lens: "主角", moves: ["蓄力", "回望"], end: [26, 54], weight: 2),
            .init(beat: "武松迎面反击，虎向后跃开", lens: "双人", moves: ["反击", "闪避"], end: [39, 69], weight: 3),
            .init(beat: "猛虎退入林中，落叶归于平静", lens: "拉远", moves: ["静候", "退场"], end: [39, 88], weight: 5)
        ])

        /// Same trigger surface as the removed `DirectorRequest.legend`:
        /// a story goal naming the hero and the tiger, outside quoted lines.
        static func isLegend(_ text: String) -> Bool {
            let s = text.lowercased()
            guard s.contains("武松") || s.contains("wu song") || s.contains("wusong") else { return false }
            let visual = FilmAgentStory.routingBrief(s)
            guard visual.contains("武松") || visual.contains("wu song") || visual.contains("wusong") else { return false }
            return visual.contains("虎") && !visual.contains("猫") && !visual.contains("壁虎")
        }

        private static let expressionWords = ["惊讶", "惊喜", "吃惊", "开心", "笑", "难过", "伤心", "担心", "生气", "皱眉",
            "眨眼", "闭眼", "睁眼", "抬眼", "垂眼", "望向", "看向", "注视", "看着", "望着", "向左看", "向右看", "向左望", "向右望"]

        /// The suite's briefs only ever request the star and the crate.
        private static let propLabels: [(prop: String, label: String)] = [("star", "星星"), ("crate", "箱子")]

        /// Maps a prose hint to a fixture prop name; mirrors the removed
        /// `PropFactory` lookup used by the generator.
        private static func prop(named text: String) -> String? {
            for (prop, label) in propLabels where text.contains(label) { return prop }
            return text.contains("星") ? "star" : nil
        }

        private static func setting(_ text: String) -> String {
            let s = text.lowercased()
            if s.contains("雨") || s.contains("rain") { return "雨夜街道" }
            if s.contains("雪") || s.contains("snow") { return "雪原" }
            if s.contains("海") || s.contains("beach") { return "海边日落" }
            if s.contains("夜") || s.contains("月") || s.contains("night") || s.contains("moon") { return "月夜山谷" }
            if s.contains("晨") || s.contains("雾") || s.contains("fog") { return "晨雾松岭" }
            return settings[0]
        }

        /// Fixture port of the walk-edit operator filter. The app's
        /// `FilmActionMatch.flagged` (private `seats` helper) does not resolve
        /// from nested fixture types under this toolchain's actor-isolation
        /// inference, so the same two operator labels are matched here.
        private static func walkOperatorClause(_ beat: String) -> Bool {
            var text = beat
            if text.hasPrefix("【"), let end = text.firstIndex(of: "】") {
                text = String(text[text.index(after: end)...]).trimmingCharacters(in: .whitespaces)
            }
            for label in ["行走接切", "双人行走接切"] {
                if text == label || text.hasPrefix(label + "，") || text.hasPrefix(label + ",") { return true }
            }
            return false
        }

        private static func wantsWave(_ phrase: String) -> Bool {
            let cue = phrase.replacingOccurrences(
                of: #"(?:不要|不用|不再|不必|并未|没有|不)\s*(?:挥手|招手)|(?:do not|don't|without)\s+(?:wave|waving)"#,
                with: "", options: .regularExpression)
            return ["挥手", "招手", "wave", "waving"].contains(where: cue.contains)
        }

        /// Ported unchanged from the removed generator (876f645^).
        private static func moveFormation(_ positions: inout [Int], actors: [Int], displacement: Int) {
            let selected = Set(actors)
            guard !selected.isEmpty else { return }
            var lower = Int.min, upper = Int.max
            for i in actors {
                let left = i > 0 && !selected.contains(i - 1) ? positions[i - 1] + 25 : 12
                let right = i + 1 < positions.count && !selected.contains(i + 1) ? positions[i + 1] - 25 : 88
                lower = max(lower, left - positions[i])
                upper = min(upper, right - positions[i])
            }
            guard lower <= upper else { return }
            let step = min(upper, max(lower, displacement))
            for i in selected { positions[i] += step }
        }

        /// Ported unchanged from the removed generator (876f645^). The pair
        /// approach rule the `minimumGap` validator still relies on.
        static func contactApproachPositions(_ positions: [Int], gap: Int) -> [Int]? {
            guard positions.count == 2, positions.allSatisfy({ (12...88).contains($0) }),
                  positions[0] < positions[1], gap == 8 || gap == 18 else { return nil }
            guard positions[1] - positions[0] > gap else { return positions }
            let centre = (positions[0] + positions[1]) / 2
            let left = max(12, min(88 - gap, centre - gap / 2))
            return [left, left + gap]
        }

        private static func contactApproachGap(_ nextBeat: String) -> Int? {
            if FilmAgentStory.requestsHandshake(nextBeat) || FilmAgentStory.requestsSharedLift(nextBeat) ||
                FilmAgentStory.requestsSharedPushPull(nextBeat) || FilmAgentStory.requestsSharedCarry(nextBeat) { return 18 }
            return nil
        }

        /// One scripted beat becomes one board shot, with per-subject moves.
        /// Faithful port of the removed generator's paragraph planner
        /// (876f645^ `FilmAgentStory.paragraphShots`), minus stock props.
        static func paragraphShots(_ brief: String, names: [String]) throws -> [DirectorBoard.Shot]? {
            guard let body = FilmAgentStory.storyBody(brief) else { return nil }
            let authored = FilmAgentStory.storyBeats(body)
            guard !authored.isEmpty, authored.count <= 24 else {
                throw DirectionFailure("本机分镜支持 1–24 句剧情。长故事请分场制作。")
            }
            let beats = FilmAgentStory.shotBeatAlignment(authored).enumerated().map { i, beat in
                beat ?? (i == 0 ? "全景入画" : "拉远，定格")
            }
            if names.isEmpty {
                return beats.enumerated().map { i, beat in
                    .init(beat: String(beat.prefix(90)), lens: i == 0 ? "全景" : beat.contains("拉远") ? "拉远" : "推进",
                          moves: [], end: [], weight: 3)
                }
            }
            let n = names.count
            var positions = n == 1 ? [34] : n == 2 ? [19, 84] : [16, 50, 84]
            // An opening pair walk starts where the stage plan puts it. The
            // ordinary two-person marks leave no room to walk, and the
            // pipeline now demands visible travel on both sides of the cut.
            if let opening = FilmWalkMatch.openingMarks(FilmAgentStory.storyBeats(FilmAgentStory.storyBody(brief) ?? ""),
                                                        cast: names.map { DirectorBoard.Role(name: $0, design: "") }) {
                positions = opening
            }
            var subject = 0
            var shots = [DirectorBoard.Shot]()
            for (i, beat) in beats.enumerated() {
                var moves = Array(repeating: "静候", count: n)
                var carry: (actor: Int, prop: String)?
                let clauses: [String] = beat.components(separatedBy: CharacterSet(charactersIn: "，,、"))
                    .filter { (clause: String) in !walkOperatorClause(clause) }
                let lensText = clauses.joined(separator: "，")
                for phrase in clauses {
                    let actors: [Int] = FilmAgentStory.cast(phrase).compactMap { (phrase0: String) in names.firstIndex(of: phrase0) }
                    if let actor = actors.first { subject = actor }
                    else if phrase.contains("主角") { subject = 0 }
                    let group = phrase.contains("一起") || phrase.contains("两人") || phrase.contains("大家")
                    let namedGroup: [Int] = FilmAgentStory.coordinatedSubjects(phrase).compactMap { (subject: String) in names.firstIndex(of: subject) }
                    let targets: [Int] = !namedGroup.isEmpty ? namedGroup : group ? Array(names.indices) : [subject]
                    let verb: String
                    if ["没有", "不再", "不要", "并未"].contains(where: phrase.contains) { continue }
                    if n == 2, beats.indices.contains(i + 1), let gap = contactApproachGap(beats[i + 1]),
                       ["走近", "靠近", "相向而行"].contains(where: phrase.contains),
                       !["不走近", "不靠近", "不用走近", "不用靠近", "拒绝靠近"].contains(where: phrase.contains),
                       FilmAgentStory.walkingDirection(phrase) == nil,
                       Set(actors + namedGroup).count == 2 || group || phrase.contains("互相") || phrase.contains("相互"),
                       moves.allSatisfy({ $0 == "静候" || $0 == "表情" }),
                       let close = contactApproachPositions(positions, gap: gap) {
                        let before = positions
                        positions = close
                        moves = before.indices.map { before[$0] == close[$0] ? "静候" : "前行" }
                        continue
                    }
                    if FilmAgentStory.requestsEmbrace(phrase) {
                        guard i > 0, n == 2, Set(actors + namedGroup).count == 2 || group || phrase.contains("互相") || phrase.contains("相互"),
                              moves.allSatisfy({ $0 == "静候" || $0 == "表情" }),
                              !["行走", "前行", "走近", "跑"].contains(where: phrase.contains) else {
                            throw DirectionFailure("拥抱需要明确两位演员、前镜走近就位，拥抱与行走分镜。")
                        }
                        moves = ["拥抱", "拥抱"]
                        continue
                    }
                    if FilmAgentStory.requestsSharedPushPull(phrase) {
                        guard i > 0, n == 2, Set(actors + namedGroup).count == 2 || group || phrase.contains("共同") || phrase.contains("合力") || phrase.contains("双人"),
                              moves.allSatisfy({ $0 == "静候" || $0 == "表情" }),
                              !["行走", "前行", "搬走", "抬起", "搬到"].contains(where: phrase.contains) else {
                            throw DirectionFailure("共同推拉需要两位演员前镜就位，原地来回推拉箱子；其他移动请分镜。")
                        }
                        moves = ["共同推拉", "共同推拉"]
                        continue
                    }
                    if FilmAgentStory.requestsSharedCarry(phrase) {
                        guard i > 0, n == 2, Set(actors + namedGroup).count == 2 || group || phrase.contains("共同") || phrase.contains("合力"),
                              moves.allSatisfy({ $0 == "静候" || $0 == "表情" }),
                              let direction = FilmAgentStory.walkingDirection(phrase) else {
                            throw DirectionFailure("共同搬运需要前镜就位，并明确两位演员一起搬运箱子向左或向右。")
                        }
                        let before = positions
                        moveFormation(&positions, actors: [0, 1], displacement: direction * (FilmAgentStory.requestsSharedCarryCut(brief) ? 2 : 5))
                        guard positions != before else { throw DirectionFailure("共同搬运方向没有剩余舞台空间。") }
                        moves = ["共同搬运", "共同搬运"]
                        continue
                    }
                    if FilmAgentStory.requestsSharedLift(phrase) {
                        guard i > 0, n == 2, Set(actors + namedGroup).count == 2 || group || phrase.contains("共同") || phrase.contains("合力"),
                              moves.allSatisfy({ $0 == "静候" || $0 == "表情" }),
                              FilmAgentStory.walkingDirection(phrase) == nil,
                              !["行走", "搬走", "前行", "搬到"].contains(where: phrase.contains) else {
                            throw DirectionFailure("共同抬举需要两位演员原地抬起箱子，请将行走或其他动作另写一镜。")
                        }
                        moves = ["共同抬举", "共同抬举"]
                        continue
                    }
                    if phrase.contains("握手") {
                        guard FilmAgentStory.requestsHandshake(phrase) else { continue }
                        guard i > 0, n == 2, Set(actors + namedGroup).count == 2 || group || phrase.contains("互相") || phrase.contains("相互") else {
                            throw DirectionFailure("请明确两位握手演员，例如林舟与阿洛握手。")
                        }
                        guard moves.allSatisfy({ $0 == "静候" || $0 == "表情" }) else {
                            throw DirectionFailure("请将握手与走近或其他动作分成独立镜头。")
                        }
                        moves = ["握手", "握手"]
                        continue
                    }
                    if phrase.contains("抛给") || phrase.contains("扔给") {
                        guard actors.count == 2 else { throw DirectionFailure("请同时写明两位角色，例如小狐狸把星星抛给小兔。") }
                        moves[actors[0]] = "抛出"; moves[actors[1]] = "接住"
                        subject = actors[1]
                        continue
                    }
                    if let holding = ["拿着", "握着", "捧着", "提着", "抱着", "手持", "带着"].compactMap({ phrase.range(of: $0) }).min(by: { $0.lowerBound < $1.lowerBound }) {
                        let object = phrase[holding.upperBound...]
                        let props: [String] = propLabels.filter { object.contains($0.label) }.map { $0.prop }
                        if !props.isEmpty {
                            guard targets.count == 1, props.count == 1 else {
                                throw DirectionFailure("每镜只指定一位持有人和一种道具，例如小狐狸拿着星星向右走。")
                            }
                            let actor = targets[0], item = props[0]
                            if let old = carry, old.actor != actor || old.prop != item {
                                throw DirectionFailure("请将两个不同的道具携带动作分开写。")
                            }
                            carry = (actor, item)
                        }
                    }
                    let walk = ["走", "跑", "奔", "前行", "靠近", "追", "散步", "迈步", "walk", "run"].contains(where: phrase.contains)
                    let wave = wantsWave(phrase)
                    if walk && wave { verb = "前行挥手" }
                    else if wave { verb = "挥手" }
                    else if phrase.contains("点头") { verb = "点头" }
                    else if phrase.contains("摇头") { verb = "摇头" }
                    else if phrase.contains("鞠躬") || phrase.contains("弯腰") { verb = "鞠躬" }
                    else if phrase.contains("跳") || phrase.contains("跃") { verb = "扑跃" }
                    else if phrase.contains("躲") || phrase.contains("闪避") { verb = "闪避" }
                    else if phrase.contains("蹲") || phrase.contains("蓄力") { verb = "蓄力" }
                    else if phrase.contains("回头") || phrase.contains("回望") { verb = "回望" }
                    else if phrase.contains("退场") || phrase.contains("离开") { verb = "退场" }
                    else if walk { verb = "前行" }
                    else if phrase.contains("开口") { verb = "点头" }
                    else if expressionWords.contains(where: phrase.contains) { verb = "表情" }
                    else { continue }
                    let direction = FilmAgentStory.walkingDirection(phrase)
                    let traveling = DirectorBoard.isWalk(verb) || verb == "扑跃"
                    func combined(_ a: Int) -> String {
                        if (verb == "挥手" && ["前行", "前行挥手"].contains(moves[a])) ||
                            (verb == "前行" && moves[a] == "挥手") { return "前行挥手" }
                        return verb
                    }
                    let distance = verb == "扑跃" ? 8 : phrase.contains("跑") ? 24 : 15
                    if traveling && targets.count > 1, let direction {
                        for a in targets { moves[a] = combined(a) }
                        moveFormation(&positions, actors: targets, displacement: direction * distance)
                        continue
                    }
                    for a in targets {
                        if (phrase.contains("开口") || verb == "表情") && moves[a] != "静候" { continue }
                        moves[a] = combined(a)
                        guard traveling else { continue }
                        let sign = direction ?? (a == 0 ? 1 : -1) * (verb == "退场" ? -1 : 1)
                        let lo = a == 0 ? 12 : positions[a - 1] + 25
                        let hi = a == n - 1 ? 88 : positions[a + 1] - 25
                        positions[a] = min(hi, max(lo, positions[a] + sign * distance))
                    }
                }
                let action = moves[subject]
                var lens: String
                if moves.contains("共同搬运") && FilmAgentStory.requestsSharedCarryCut(brief) {
                    lens = shots.last?.moves == ["共同搬运", "共同搬运"] ? "双人" : "全景"
                } else if moves.contains("握手") || moves.contains("共同抬举") || moves.contains("共同搬运") || moves.contains("共同推拉") || moves.contains("拥抱") {
                    lens = "全景"
                } else if moves.contains("抛出") || lensText.contains("全景") || i == 0 {
                    lens = "全景"
                } else if lensText.contains("推近") || lensText.contains("推进") {
                    lens = "推进"
                } else if lensText.contains("双人") {
                    lens = "双人"
                } else if lensText.contains("拉远") || (i == beats.count - 1 && !lensText.contains("特写")) {
                    lens = "拉远"
                } else if !lensText.contains("特写") && moves.filter({ $0 != "静候" }).count > 1 {
                    lens = n == 2 ? "双人" : "全景"
                } else if lensText.contains("特写") || ["挥手", "点头", "摇头", "回望", "鞠躬", "表情"].contains(action) {
                    lens = subject == 0 ? "主角" : subject == n - 1 ? "对手" : "中间角色"
                } else { lens = n == 2 ? "双人" : "推进" }
                // Both sides of a walk cut must show the whole body; a
                // requested close-up stays and is refused like any other.
                if !lensText.contains("特写"),
                   FilmWalkMatch.flagged(beat) || (beats.indices.contains(i + 1) && FilmWalkMatch.flagged(beats[i + 1])) {
                    lens = "全景"
                }
                let weight = beat.contains("开口") ? 6 : action == "扑跃" ? 2 : DirectorBoard.isWalk(action) ? 5 : 3
                let item = moves.contains("共同抬举") || moves.contains("共同搬运") || moves.contains("共同推拉")
                    ? "crate" : carry?.prop ?? propLabels.first(where: { beat.contains($0.label) })?.prop
                if moves.contains("抛出") || moves.contains("接住") {
                    guard item != nil, moves.filter({ $0 == "抛出" }).count == 1, moves.filter({ $0 == "接住" }).count == 1 else {
                        throw DirectionFailure("请把一次抛接写成独立的一句，并指定道具，例如小狐狸把星星抛给小兔。")
                    }
                }
                shots.append(.init(beat: String(beat.prefix(90)), lens: lens, moves: moves, end: positions, weight: weight,
                                   prop: item, carry: carry?.actor))
            }
            if !shots.contains(where: { $0.carry != nil || $0.moves.contains(where: { $0 != "静候" }) }) {
                throw DirectionFailure("未识别到可表演的动作。请写明走、跑、跳、挥手、点头、摇头、鞠躬或回望，或使用云端分镜。")
            }
            return shots
        }

        // MARK: - Neutral actor artwork (geometric primitives only)

        /// A plain side-view layered actor: torso, head, two arms and two
        /// three-segment legs whose toes rest on y=0. Same construction path
        /// as the native `SideWalkPropContinuityAcceptanceTests` fixture:
        /// pieces are decoded as `DirectorDrawing` and converted with
        /// `parts()`, so the app's own artwork gates stay in force.
        /// `legChains`/`armChain` leave the legs and the near arm unarticulated,
        /// the rig `FilmFixture` draws for a film without a walk exchange.
        static func drawing(_ name: String, facing: Int = 1, legChains: Bool = true,
                            armChain: Bool = true) throws -> [DirectorPart] {
            func piece(_ part: String, _ x: Int, _ y: Int, _ chunks: [String], _ limb: [Int]? = nil) -> DirectorDrawing.Piece {
                let mirror = { (line: String) -> String in
                    var x = true
                    return line.split(separator: " ").enumerated().map { i, token in
                        guard i > 0, let value = Int(token) else { return String(token) }
                        defer { x.toggle() }
                        return String(x ? value * facing : value)
                    }.joined(separator: " ")
                }
                return .init(part: part, x: x * facing, y: y, paths: chunks.map(mirror),
                             limb: limb?.enumerated().map { i, v in i.isMultiple(of: 2) ? v * facing : v })
            }
            let pieces: [DirectorDrawing.Piece] = [
                piece("远腿", -25, -120, ["223344 M -45 -120 L -10 -120 L -10 0 L -45 0 Z",
                                          "38445A M -44 -12 L -11 -12 L -11 -1 L -44 -1 Z"],
                      legChains ? [-40, -70, -25, -20, -15, 0] : nil),
                piece("远臂", -60, -288, ["445566 M -58 -295 L -100 -150 L -80 -150 L -47 -285 Z",
                                          "B7845E M -98 -151 L -80 -151 L -78 -132 L -95 -131 Z"]),
                piece("躯干", 0, -210, ["223344 M -60 -300 L 60 -300 L 50 -120 L -50 -120 Z",
                                        "4477AA M -47 -275 L 48 -275 L 45 -135 L -44 -135 Z",
                                        "445566 M -40 -200 L 40 -200 L 35 -177 L -35 -177 Z"]),
                piece("头", 0, -310, ["FFCCAA M -66 -356 Q -30 -380 34 -370 L 92 -342 L 100 -318 L 60 -304 L -60 -300 L -68 -326 Z",
                                      "FFDDBB M 58 -334 Q 98 -328 102 -310 Q 74 -300 44 -306 Z",
                                      "421E23 M -12 -350 L 2 -348 L 0 -336 L -14 -338 Z",
                                      "A7695A M 30 -310 L 40 -312 L 40 -304 Z"]),
                piece("近腿", 25, -120, ["334455 M 10 -120 L 45 -120 L 45 0 L 10 0 Z",
                                         "485080 M 11 -12 L 44 -12 L 44 -1 L 11 -1 Z"],
                      legChains ? [40, -70, 25, -20, 35, 0] : nil),
                piece("近臂", 0, -265, ["FA5511 M -12 -274 L 12 -274 L 12 -42 L -12 -42 Z",
                                        "4477AA M -11 -274 L 11 -274 L 11 -70 L -11 -70 Z"],
                      armChain ? [0, -165, 0, -65, 0, -45] : nil)
            ]
            _ = name
            // DirectorDrawing is Decodable-only; author the exact wire shape.
            let json = pieces.map { item -> [String: Any] in
                var row: [String: Any] = ["part": item.part, "x": item.x, "y": item.y, "paths": item.paths]
                if let limb = item.limb { row["limb"] = limb }
                return row
            }
            // DirectorDrawing decodes the wire shape {"pieces":[...]}; the
            // piece list itself must be wrapped in that object.
            let data = try JSONSerialization.data(withJSONObject: ["pieces": json])
            return try JSONDecoder().decode(DirectorDrawing.self, from: data).parts()
        }

        // MARK: - Script fixture

        /// Replaces the removed `FilmAgentStory.local(_:actorIDs:hasBackdrop:)`
        /// at every call site. Legend briefs get the fixture legend board;
        /// other briefs get a scripted paragraph board that passes the same
        /// validation the generator used to satisfy.
        static func script(_ brief: String, actorIDs: [UUID] = [], hasBackdrop: Bool = false) throws -> FilmAgentStory.Script {
            let s = brief.lowercased()
            if isLegend(s) {
                guard actorIDs.count <= 2 else { throw DirectionFailure("武松与猛虎需要两位演员，请至多放入两份角色素材。") }
                var board = legend
                board.setting = setting(s)
                board.artDirection = artDirection
                let sources = try (0..<2).map { i throws -> DirectorStage.Source in
                    if actorIDs.indices.contains(i) { return .branch(actorIDs[i]) }
                    return .drawing(try drawing(board.cast[i].name, facing: i == 0 ? 1 : -1))
                }
                return FilmAgentStory.Script(board: board, sources: sources)
            }
            let known = actorIDs.isEmpty && requestsEmptyStage(brief) ? [] : FilmAgentStory.cast(brief)
            let n = max(known.count, actorIDs.count)
            guard n <= 3 else { throw DirectionFailure("这一版最多三位演员，请减少角色后重试。") }
            _ = hasBackdrop
            let title = FilmAgentStory.storyBody(brief).flatMap { FilmAgentStory.storyBeats($0).first }.map(setting) ?? setting(s)
            let names = (0..<n).map { known.indices.contains($0) ? known[$0] : "角色 \($0+1)" }
            let roles = names.enumerated().map { i, name in
                DirectorBoard.Role(name: name, design: actorIDs.indices.contains(i) ? "本机素材" : "测试分层原画")
            }
            let sources = try names.enumerated().map { i, name throws -> DirectorStage.Source in
                if actorIDs.indices.contains(i) { return .branch(actorIDs[i]) }
                // The pipeline draws the first actor facing right and the rest
                // facing left; the stage turns them to their direction of travel.
                return .drawing(try drawing(name, facing: i == 0 ? 1 : -1))
            }
            let walkingMove = n == 1 && wantsWave(s) &&
                ["走", "跑", "奔", "前行", "散步", "迈步", "walk", "run"].contains(where: s.contains) ? "前行挥手" : "前行"
            let reverse = n == 1 && FilmAgentStory.walkingDirection(s) == -1
            let end: [Int] = n == 1 ? [reverse ? 14 : 63] : n == 2 ? [37, 65] : n == 3 ? [25, 50, 75] : []
            let near: [Int] = n == 1 ? [reverse ? 26 : 44] : n == 2 ? [30, 74] : n == 3 ? [21, 50, 79] : []
            let leap = ["跳", "跃", "飞起", "jump", "leap"].contains(where: s.contains)
            let fast = ["跑", "追", "奔", "run", "chase"].contains(where: s.contains)
            let item = prop(named: s)
            let lens = n > 1 ? "双人" : "主角"
            let shots: [DirectorBoard.Shot] = [
                .init(beat: walkingMove == "前行挥手" ? "边走边挥手" : "循光入画", lens: "全景",
                      moves: Array(repeating: walkingMove, count: n), end: near, weight: 4),
                .init(beat: "停步，发现微光", lens: lens,
                      moves: (0..<n).map { $0 == 0 && leap ? "蓄力" : "回望" }, end: near, weight: 2, prop: item),
                .init(beat: leap ? "纵身一跃" : fast ? "追向远方" : "再向前几步", lens: "推进",
                      moves: (0..<n).map { $0 == 0 && leap ? "扑跃" : walkingMove }, end: end, weight: fast ? 2 : 4, prop: item),
                .init(beat: "回身，目送", lens: "拉远", moves: Array(repeating: "回望", count: n), end: end, weight: 3)
            ]
            let directed = try paragraphShots(brief, names: names)
            var board = DirectorBoard(title: names.first.map { $0 + " · " + title } ?? title, setting: title,
                                      cast: roles, shots: directed ?? shots)
            board.artDirection = artDirection
            let props = Set(board.shots.compactMap(\.prop))
            if !props.isEmpty {
                board.propDesigns = Dictionary(uniqueKeysWithValues: props.map { ($0, "测试原创道具设计：" + $0) })
            }
            if n > 0 { _ = try board.checked(brief: brief) }
            return FilmAgentStory.Script(board: board, sources: sources)
        }

        static func requestsEmptyStage(_ brief: String) -> Bool {
            let text = brief.lowercased()
            return ["空镜", "无人风景", "不要角色", "不要人物", "仅镜头", "只推镜头", "只做运镜", "无人物", "不加人物",
                    "no characters", "no people", "camera only", "pan only"].contains(where: text.contains)
        }

        /// The story a storyboard is written for. The pipeline consumes the
        /// head options that only steer the sound (对白优先混音, 接住拟音, …)
        /// before it asks for a board; the scripted turn must see that text.
        static func directedStory(_ plan: FilmAgentStory.VoicePlan) -> String {
            let duck = FilmDialogueMix.directive(plan.story)
            let room = FilmAtmosphereBridge.directive(duck.0)
            return FilmFoleyRequest(room.story).story
        }

        // MARK: - Neutral scenery fixture

        /// A minimal valid `DirectorScenery` built from rectangles. 3 layers,
        /// 12 contours, floor kept clear — passes `layers()` validation.
        static func scenery(_ place: String) -> DirectorScenery {
            func band(_ name: String, _ index: Int, y: Int, height: Int, color: String) -> DirectorScenery.Piece {
                var paths = [String]()
                for k in 0..<4 {
                    let offset = y + k * 2
                    paths.append("\(color) M \(index * 400) \(offset) L \(index * 400 + 380) \(offset) L \(index * 400 + 380) \(offset + height) L \(index * 400) \(offset + height) Z")
                }
                return .init(name: name, paths: paths)
            }
            func sky(_ name: String, color: String) -> DirectorScenery.Piece {
                .init(name: name, paths: [
                    "\(color) M 0 0 L 1920 0 L 1920 300 L 0 300 Z",
                    "\(color) M 0 300 L 960 260 L 1920 300 L 1920 340 L 0 340 Z",
                    "\(color) M 0 340 L 480 320 L 960 348 L 1440 320 L 1920 348 L 1920 400 L 0 400 Z",
                    "\(color) M 0 400 L 640 380 L 1280 408 L 1920 388 L 1920 440 L 0 440 Z"
                ])
            }
            func ground(_ name: String, color: String) -> DirectorScenery.Piece {
                .init(name: name, paths: [
                    "\(color) M 0 790 L 1920 790 L 1920 1080 L 0 1080 Z",
                    "\(color) M 0 830 L 640 824 L 1280 834 L 1920 828 L 1920 870 L 0 870 Z",
                    "\(color) M 0 900 L 480 894 L 960 904 L 1440 896 L 1920 902 L 1920 950 L 0 950 Z",
                    "\(color) M 0 990 L 700 984 L 1300 994 L 1920 988 L 1920 1040 L 0 1040 Z"
                ])
            }
            func detail(_ name: String, _ index: Int, y: Int, color: String) -> DirectorScenery.Piece {
                var paths = [String]()
                for k in 0..<4 {
                    let x = index * 300 + k * 60
                    paths.append("\(color) M \(x) \(y) L \(x + 40) \(y) L \(x + 40) \(y + 90) L \(x) \(y + 90) Z")
                }
                return .init(name: name, paths: paths)
            }
            let tones = ["223344", "2C4056", "364D66", "41597A", "4C668E", "566F97"]
            let seed = Int(place.unicodeScalars.reduce(0) { $0 &+ $1.value } % 97) % tones.count
            func tone(_ i: Int) -> String { tones[(seed + i) % tones.count] }
            return DirectorScenery(background: tone(0), pieces: [
                sky(place + " · 天空", color: tone(1)),
                band(place + " · 远山", 0, y: 420, height: 220, color: tone(2)),
                band(place + " · 中景", 2, y: 560, height: 160, color: tone(3)),
                detail(place + " · 细节", 1, y: 620, color: tone(4)),
                ground(place + " · 地面", color: tone(5))
            ])
        }

        static func scenery(_ places: [String]) -> [String: DirectorScenery] {
            Dictionary(places.map { ($0, scenery($0)) }, uniquingKeysWith: { a, _ in a })
        }

        /// `DirectorStage.compile` now requires model-authored scenery for
        /// every location; fixture boards get the neutral fixture sets.
        static func compile(_ board: DirectorBoard, brief: String, seconds: Int,
                            sources: [DirectorStage.Source], original: Project = Project()) throws -> Project {
            let places = try FilmAgentStory.locations(brief, board: board)
            return try DirectorStage.compile(board, brief: brief, seconds: seconds, sources: sources,
                                             original: original, originalSets: scenery(places))
        }
    }
