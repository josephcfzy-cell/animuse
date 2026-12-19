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

    private struct Key: CodingKey {
        let stringValue: String
        var intValue: Int? { nil }
        init(_ stringValue: String) { self.stringValue = stringValue }
        init?(stringValue: String) { self.stringValue = stringValue }
        init?(intValue: Int) { nil }
    }

    /// A storyboard written at the lowest thinking level slips on details that
    /// have one reading. On 2026-12-19 two of three were refused twice in a row
    /// over these. They are repaired where they stand; the rest is refused by name.
    func testAStoryboardAnswerIsRepairedWhereItHasOneReading() throws {
        let json = #"{"title":"三打白骨精","setting":"原文场景名","cast":[{"name":"孙悟空","design":"金毛猴脸"},{"name":"白骨精","design":"素白"}],"propDesigns":{"金箍棒":"乌铁棒身","没人用的道具":"多余"},"shots":[{"beat":"悟空前行","lens":"全景","moves":["前行"],"end":[64,30],"weight":2,"location":"荒山古道","prop":"金箍棒"},{"beat":"对峙","lens":"双人","moves":["表情","静候","挥手"],"end":[30,70],"weight":2,"prop":"白骨符"}]}"#
        var board = try JSONDecoder().decode(DirectorBoard.self, from: Data(json.utf8))
        XCTAssertEqual(board.settleAnswer(), ["主场景", "道具设计", "动作数", "站位顺序"])
        XCTAssertEqual(board.setting, "荒山古道", "the instruction's own placeholder gives way to the first named shot")
        XCTAssertEqual(board.propDesigns, ["金箍棒": "乌铁棒身", "白骨符": "白骨符"])
        XCTAssertEqual(board.shots[0].moves, ["前行", "静候"], "an actor with no move of its own waits")
        XCTAssertEqual(board.shots[1].moves, ["表情", "静候"])
        XCTAssertEqual(board.shots[0].end, [30, 64], "marks are read from left to right")
        XCTAssertEqual(board.settleAnswer(), [], "a second pass has nothing to do")
        XCTAssertEqual(try JSONDecoder().decode(DirectorBoard.self, from: JSONEncoder().encode(board)).propDesigns?["白骨符"], "白骨符",
                       "what is repaired can be saved and read back")
        // A field left out is read, and then refused by name instead of as a
        // decoding failure.
        let bare = #"{"title":"石猴","cast":[{"name":"孙悟空","design":"金毛"}],"shots":[]}"#
        let empty = try JSONDecoder().decode(DirectorBoard.self, from: Data(bare.utf8))
        XCTAssertEqual(empty.setting, "")
        XCTAssertNil(empty.artDirection)
        XCTAssertThrowsError(try empty.checked(brief: "测试场地里两人对峙")) { error in
            XCTAssertTrue((error as? DirectionFailure)?.message.contains("分镜缺少主场景 setting") == true, "\(error)")
        }
        // The correction hint names the field and what was wrong with it.
        let context = DecodingError.Context(codingPath: [], debugDescription: "")
        XCTAssertEqual(DirectorService.unreadable(DecodingError.keyNotFound(Key("setting"), context)), "返回的 JSON 缺少必需的字段 \"setting\"。")
        let inside = DecodingError.Context(codingPath: [Key("shots")], debugDescription: "")
        XCTAssertEqual(DirectorService.unreadable(DecodingError.keyNotFound(Key("moves"), inside)), "返回的 JSON 缺少必需的字段 \"moves\"（字段 \"shots\" 里）。")
        XCTAssertEqual(DirectorService.unreadable(DecodingError.typeMismatch([Any].self, inside)), "返回的 JSON 里字段 \"shots\"的类型不对，应为数组。")
        let whole = DecodingError.Context(codingPath: [], debugDescription: "The given data was not valid JSON.")
        XCTAssertEqual(DirectorService.unreadable(DecodingError.dataCorrupted(whole)), "返回的不是合法的 JSON（检查逗号、引号和括号）。")
        XCTAssertEqual(DirectorService.unreadable(DirectionFailure("x")), "x", "a validation's own words are kept")
        XCTAssertEqual(DirectorService.unreadable(URLError(.timedOut)), "返回格式不符合分镜或美术规范。")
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

    func testReasoningUsesProviderSettingsWithoutAnAppOutputCap() throws {
        func body(_ model: String, _ address: String, _ effort: CloudReasoning) throws -> [String:Any] {
            var input = CloudWire.ChatInput(provider:.openAI,baseURL:address,apiKey:"fixture",model:model,system:"",user:"shot")
            input.generation.reasoning = effort
            let data = try XCTUnwrap(CloudWire.chatRequest(input).httpBody)
            return try XCTUnwrap(JSONSerialization.jsonObject(with:data) as? [String:Any])
        }
        var efforts: [String] = []
        for effort in CloudReasoning.allCases {
            let openAI = try body("gpt-6.3-astra","https://api.openai.com/v1",effort)
            efforts.append(try XCTUnwrap(openAI["reasoning_effort"] as? String))
            XCTAssertNil(openAI["max_tokens"])
            XCTAssertNil(openAI["max_completion_tokens"])
        }
        XCTAssertEqual(efforts,["low","medium","high","xhigh"])
        let glm = try body("glm-5.3-flash","https://open.bigmodel.cn/api/coding/paas/v4",.maximum)
        XCTAssertEqual(glm["reasoning_effort"] as? String,"max")
        XCTAssertEqual(glm["thinking"] as? [String:String],["type":"enabled"])
        XCTAssertNil(glm["max_tokens"])
        XCTAssertNil(try body("glm-5.3-flash","https://gateway.invalid",.deep)["thinking"])
        XCTAssertNil(try body("gpt-4o","https://api.openai.com/v1",.deep)["reasoning_effort"])
    }

    func testAnthropicUsesAdvertisedModelOutputAndEffort() throws {
        let data = Data(#"{"data":[{"id":"claude-test","max_tokens":64512,"capabilities":{"effort":{"low":{"supported":true},"high":{"supported":true},"max":{"supported":false}},"thinking":{"types":{"adaptive":{"supported":true}}}}}]}"#.utf8)
        let info = try XCTUnwrap(CloudWire.listedModelInfo(data)["claude-test"])
        var input = CloudWire.ChatInput(provider:.anthropic,baseURL:"https://api.anthropic.com",apiKey:"fixture",
                                        model:"claude-test",system:"",user:"shot")
        XCTAssertNil(CloudWire.chatRequest(input).httpBody)
        input.generation = .init(reasoning:.maximum,modelInfo:info,requiredMaxTokens:256)
        let request = CloudWire.chatRequest(input)
        let body = try XCTUnwrap(JSONSerialization.jsonObject(with:try XCTUnwrap(request.httpBody)) as? [String:Any])
        XCTAssertEqual(body["max_tokens"] as? Int,64512)
        XCTAssertEqual(body["output_config"] as? [String:String],["effort":"high"])
        XCTAssertEqual(body["thinking"] as? [String:String],["type":"adaptive"])
    }

    func testServiceProfilesRetainLegacySettingsAndSeparateCredentialSlots() throws {
        let name = "animuse.services.test.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName:name))
        defer { defaults.removePersistentDomain(forName:name) }
        defaults.set("https://old.example/v1",forKey:"cloud.baseURL")
        defaults.set("old-model",forKey:"cloud.model")
        defaults.set(["old-model","alternate"],forKey:"cloud.models")
        let scope = UUID()
        defaults.set(scope.uuidString,forKey:"chat.cloud.scope")
        let old = try XCTUnwrap(CloudServiceProfile.read(defaults).first)
        XCTAssertEqual(old.credentialKey,"cloud.apiKey")
        XCTAssertEqual(old.scope,scope)
        XCTAssertEqual(old.address,"https://old.example/v1")
        XCTAssertEqual(old.models,["old-model","alternate"])
        let added = CloudServiceProfile(id:UUID().uuidString,name:"Second",provider:.anthropic,
            address:"https://api.anthropic.com",model:"claude-model",reasoning:.deep)
        XCTAssertNotEqual(added.credentialKey,old.credentialKey)
        let data = try JSONEncoder().encode([old,added])
        defaults.set(data,forKey:CloudServiceProfile.storeKey)
        let saved = CloudServiceProfile.read(defaults)
        XCTAssertEqual(saved.map(\.model),["old-model","claude-model"])
        XCTAssertEqual(saved.map(\.reasoning),[.standard,.deep])
        let objects = try XCTUnwrap(JSONSerialization.jsonObject(with:data) as? [[String:Any]])
        XCTAssertTrue(objects.allSatisfy{ $0["apiKey"] == nil && $0["credentialKey"] == nil })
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
                       "服务商在模型输出上限处截断了回答。请缩短要求，或换用输出上限更高的模型。")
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
        let settled = raw.settled()
        XCTAssertEqual(settled.report, "前景 第 4 层")
        XCTAssertNil(settled.scene.pieces[3].foreground)
        let layers = try settled.scene.layers()
        XCTAssertEqual(layers.count, 7, "the ground colour and six layers")
        XCTAssertFalse(layers[4].tags.contains("film-original-foreground"), "the band is drawn behind the actors")
        XCTAssertEqual(layers[4].order, -899 + 3)
    }

    /// Strips at either side are what foreground is for; they keep it.
    func testForegroundStripsAtTheSidesAreKept() throws {
        let settled = scene(foreground: [3, 4, 5]).settled()
        XCTAssertEqual(settled.report, "前景 第 4 层")
        XCTAssertEqual(settled.scene.pieces[4].foreground, true)
        XCTAssertEqual(settled.scene.pieces[5].foreground, true)
        _ = try settled.scene.layers()
    }

    /// Every other refusal says which rule it broke.
    func testASceneRefusalNamesItsRule() {
        let refused: [(json: String, reason: String)] = [
            (#"{"background":"112233","pieces":[]}"#, "pieces 需要 3–16 层，当前 0 层"),
            (##"{"background":"#112233","pieces":[]}"##, "background 须是 6 位十六进制颜色")]
        for (json, reason) in refused {
            XCTAssertThrowsError(try JSONDecoder().decode(DirectorScenery.self, from: Data(json.utf8)).layers()) { error in
                XCTAssertTrue((error as? DirectionFailure)?.message.contains(reason) == true, "\(error)")
            }
        }
        // Enough contours in all, but one layer has none of its own.
        let contour = "3A4A6B M 0 0 L 9 0 L 9 9 L 0 9 Z"
        let thin = DirectorScenery(background: "112233", pieces: [.init(name: "a", paths: []),
            .init(name: "b", paths: Array(repeating: contour, count: 12)), .init(name: "c", paths: [contour, contour])])
        XCTAssertThrowsError(try thin.layers()) { error in
            XCTAssertTrue((error as? DirectionFailure)?.message.contains("第 1 层需要 1–40 条轮廓，当前 0 条") == true, "\(error)")
        }
        // A layer the cleanup emptied leaves too few to make a scene.
        let few = DirectorScenery(background: "112233", pieces: [.init(name: "a", paths: [contour]), .init(name: "b", paths: ["x"]),
            .init(name: "c", paths: [contour])])
        XCTAssertThrowsError(try few.settled().scene.layers()) { error in
            XCTAssertTrue((error as? DirectionFailure)?.message.contains("pieces 需要 3–16 层，当前 2 层") == true, "\(error)")
        }
    }

    /// A single contour is a layer, as the instruction's own example draws one.
    func testALayerOfOneContourIsALayer() throws {
        let path = "3A4A6B M 0 0 L 1920 0 L 1920 200 L 0 200 Z"
        let flat = DirectorScenery(background: "2B3A67", pieces: (0..<12).map { .init(name: "layer \($0)", paths: [path]) })
        XCTAssertEqual(try flat.layers().count, 13)
        XCTAssertEqual(flat.settled().report, "", "nothing to clean")
    }

    /// Contours, lights and layers the model got wrong are dropped, and the
    /// report says what went. Two scenes in a row were refused for one contour
    /// that did not start with M and for layers drawn as a single contour.
    func testBrokenContoursLightsAndEmptyLayersAreDropped() throws {
        let good = "3A4A6B M 0 0 L 1920 0 L 1920 200 L 0 200 Z"
        let stray = "E8A15C Q 300 120 900 150 L 1920 0 L 0 0 Z"
        var pieces = [DirectorScenery.Piece(name: "sky", paths: [good, good, stray, good], lights: [.init(path: 1, to: "334455", angle: 90), .init(path: 9, to: "334455", angle: 90), .init(path: 1, to: "112233", angle: 90), .init(path: 0, to: "zz", angle: 90)]),
                      DirectorScenery.Piece(name: "stray only", paths: [stray]),
                      DirectorScenery.Piece(name: "ground", paths: [good, good, good])]
        pieces += (0..<3).map { DirectorScenery.Piece(name: "filler \($0)", paths: [good, good, good]) }
        let scene = DirectorScenery(background: "2B3A67", pieces: pieces)
        XCTAssertThrowsError(try scene.layers(), "the raw answer is not usable as it stands")
        let settled = scene.settled()
        XCTAssertEqual(settled.report, "轮廓 2 条、灯光 3 条、整层 1 个")
        XCTAssertEqual(settled.scene.pieces.count, 5, "the layer that was left with nothing is gone")
        XCTAssertEqual(settled.scene.pieces[0].paths.count, 3)
        XCTAssertEqual(settled.scene.pieces[0].lights?.count, 1, "one light per contour, and only well-formed ones")
        XCTAssertNoThrow(try settled.scene.layers())
    }

    /// A layer with no usable name, or two with the same one, is listed by its
    /// number, and a colour written the usual way is still the colour.
    func testLayerNamesAndTheBackgroundColourAreRepaired() throws {
        let good = "3A4A6B M 0 0 L 1920 0 L 1920 200 L 0 200 Z"
        let scene = DirectorScenery(background: " #2B3A67", pieces: [
            .init(name: "sky", paths: [good, good, good]), .init(name: " sky ", paths: [good, good, good]),
            .init(name: "", paths: [good, good, good]), .init(name: String(repeating: "x", count: 60), paths: [good, good, good])])
        XCTAssertThrowsError(try scene.layers())
        let settled = scene.settled()
        XCTAssertEqual(settled.report, "底色、层名 3 个")
        XCTAssertEqual(settled.scene.background, "2B3A67")
        XCTAssertEqual(try settled.scene.layers().dropFirst().map(\.name), ["sky", "第 2 层", "第 3 层", "第 4 层"])
    }

    /// One actor as a model really writes it, in the JSON grammar of the
    /// drawing instruction. The neck sits under the chin, a tail is a strip,
    /// and every limb is a separate piece.
    private enum ActorJSON {
        static func box(_ ink: String, _ x: Int, _ y: Int, _ w: Int, _ h: Int) -> String {
            "\(ink) M \(x) \(y) L \(x + w) \(y) L \(x + w) \(y + h) L \(x) \(y + h) Z"
        }
        static func paths(_ ink: String, _ x: Int, _ y: Int, _ w: Int, _ h: Int) -> [String] {
            [box(ink, x, y, w, h), box("1A1A1A", x + 2, y + 2, w - 4, 6), box("FFFFFF", x + 4, y + h / 2, 6, 4)]
        }
        static func piece(_ part: String, _ x: Int, _ y: Int, _ paths: [String], extra: String = "") -> String {
            let list = paths.map { "\"\($0)\"" }.joined(separator: ",")
            return #"{"part":"\#(part)","x":\#(x),"y":\#(y),"paths":[\#(list)]\#(extra)}"#
        }
        static func drawing(_ pieces: [String]) throws -> [DirectorPart] {
            try JSONDecoder().decode(DirectorDrawing.self, from: Data(#"{"pieces":[\#(pieces.joined(separator: ","))]}"#.utf8)).parts()
        }
        static let torso = piece("躯干", 0, -300, paths("2E4A7D", -70, -420, 140, 170))
        static let farArm = piece("远臂", -75, -405, paths("223344", -100, -415, 50, 115))
        static let nearArm = piece("近臂", 75, -405, paths("2E4A7D", 50, -415, 50, 115))
        static let nearLeg = piece("近腿", 32, -240, paths("3A3F4A", 5, -255, 55, 220))
        static let farLeg = piece("远腿", -32, -240, paths("223344", -60, -255, 55, 220))
        static func head(_ joint: (Int, Int)) -> String {
            piece("头", joint.0, joint.1, paths("F0C8A0", -45, -500, 90, 90))
        }
        static let tail = piece("尾", 60, -290, [box("C84A2B", 60, -300, 65, 40)], extra: #","trail":[80,-290,135,-290]"#)
        static let ornament = piece("饰物", 90, -280, [box("D4AF37", 100, -290, 20, 20)])
        static func arm(_ limb: String) -> String {
            piece("近臂", 75, -405, paths("2E4A7D", 50, -415, 50, 115), extra: #","limb":[\#(limb)]"#)
        }
        static func leg(_ limb: String) -> String {
            piece("近腿", 32, -240, paths("3A3F4A", 5, -255, 55, 220), extra: #","limb":[\#(limb)]"#)
        }
    }

    /// Four actor drawings in a row were refused whole, each for one detail:
    /// a joint two units under an ornament, a trail written as a bare array, a
    /// toe past the foot, one contour that did not parse. The detail gives;
    /// the actor stands.
    func testAnActorIsKeptWhenOnlyItsDetailsAreWrong() throws {
        let stray = "1A1A1A Q -10 -300 -5 -295 -10 -290 Z"
        let torso = ActorJSON.piece("躯干", 0, -300, ActorJSON.paths("2E4A7D", -70, -420, 140, 170) + [stray])
        let nonsense = ActorJSON.piece("远臂", -75, -405, ActorJSON.paths("223344", -100, -415, 50, 115), extra: #","limb":[0,0,1,1]"#)
        let parts = try ActorJSON.drawing([ActorJSON.head((0, -404)), torso, ActorJSON.nearArm, nonsense, ActorJSON.nearLeg,
                                           ActorJSON.farLeg, ActorJSON.tail, ActorJSON.ornament])
        XCTAssertEqual(parts.map(\.joint), ["头", "躯干", "近臂", "远臂", "近腿", "远腿", "尾", "饰物"])
        // Artwork bounds carry a unit and a half of outline beyond the contours.
        XCTAssertEqual(parts[0].pivot, Vec2(0, -408.5), "the neck sits on the edge of the head, where the model meant it")
        XCTAssertEqual(parts[1].art.shapes.count, 3, "the contour that did not parse is gone, and only it")
        XCTAssertNil(parts[3].limb, "an arm with a chain that is nonsense bends as one piece")
        XCTAssertEqual(parts[6].trail?.flex, 60, "a trail written as its points alone is a trail")
        XCTAssertEqual(parts[6].trail?.chain.tip, Vec2(126.5, -290), "its tip is moved back onto the tail")
        XCTAssertEqual(parts[7].pivot, Vec2(98.5, -280), "an ornament's joint is moved onto the ornament")
    }

    /// A three-bone leg keeps its knee and ankle when only the toe fails, and
    /// a toe a little past the foot is pulled back onto it.
    func testALegKeepsWhatStillBends() throws {
        let far = try ActorJSON.drawing([ActorJSON.head((0, -440)), ActorJSON.torso, ActorJSON.nearArm, ActorJSON.farArm,
                                         ActorJSON.leg("32,-150,36,-50,100,-40"), ActorJSON.farLeg])
        XCTAssertNil(far[4].limb?.end)
        XCTAssertEqual(far[4].limb?.hinge, Vec2(32, -150))
        XCTAssertEqual(far[4].limb?.tip, Vec2(36, -50))
        let near = try ActorJSON.drawing([ActorJSON.head((0, -440)), ActorJSON.torso, ActorJSON.nearArm, ActorJSON.farArm,
                                          ActorJSON.leg("32,-150,36,-50,70,-40"), ActorJSON.farLeg])
        XCTAssertEqual(near[4].limb?.end, Vec2(61.5, -40), "the toe is pulled back onto the foot")
    }

    /// Two scene answers in a row wrapped every layer in a list of its own, or
    /// wrote each contour as an object. Both are the same scene; a layer that
    /// holds nothing readable goes like any other empty layer.
    func testASceneWrittenInAnotherShapeIsRead() throws {
        func path(_ top: Int) -> String { "3A4A6B M 0 \(top) L 1920 \(top) L 1920 \(top + 200) L 0 \(top + 200) Z" }
        let far = path(0), near = path(200), low = path(400)
        let nested = #"{"background":"2B3A67","pieces":[[{"name":"far","paths":["\#(far)","\#(far)","\#(far)","\#(far)"]}],[{"name":"near","paths":[{"path":"\#(near)"},{"path":"\#(near)"},{"path":"\#(near)"},{"path":"\#(near)"}]}],[{"name":"low","paths":["\#(low)","\#(low)","\#(low)","\#(low)"],"foreground":true,"lights":[{"path":0,"to":"334455","angle":90}]}]]}"#
        let scene = try JSONDecoder().decode(DirectorScenery.self, from: Data(nested.utf8))
        XCTAssertEqual(scene.pieces.map(\.name), ["far", "near", "low"])
        XCTAssertEqual(scene.pieces[1].paths, [near, near, near, near])
        XCTAssertEqual(scene.pieces[2].lights?.count, 1)
        XCTAssertEqual(try JSONDecoder().decode(DirectorScenery.self, from: JSONEncoder().encode(scene)).pieces.map(\.name), ["far", "near", "low"],
                       "what is read can be saved and read back")
        XCTAssertThrowsError(try scene.layers(), "a band in front of the actors is still refused before the cleanup")
        XCTAssertEqual(scene.settled().report, "前景 第 3 层")
        XCTAssertEqual(try scene.settled().scene.layers().count, 4)
        let stray = #"{"background":"2B3A67","pieces":[{"name":"far","paths":["\#(far)","\#(far)","\#(far)","\#(far)"]},{"name":7,"paths":"not a list"},{"name":"near","paths":[{"path":"\#(near)"},{"path":"\#(near)"},{"path":"\#(near)"},{"path":"\#(near)"}]},{"name":"low","paths":["\#(low)","\#(low)","\#(low)","\#(low)"]}]}"#
        let settled = try JSONDecoder().decode(DirectorScenery.self, from: Data(stray.utf8)).settled()
        XCTAssertEqual(settled.scene.pieces.map(\.name), ["far", "near", "low"], "the layer that holds nothing is gone")
        XCTAssertEqual(try settled.scene.layers().count, 4)
    }

    func testSceneCleanupKeepsGradientTargetsAndRequiresVisibleFocusForeground() throws {
        func edge(_ x: Int) -> String { "3A4A6B M \(x) 100 L \(x+80) 100 L \(x+80) 800 L \(x) 800 Z" }
        let main = edge(20), shade = edge(110), offscreen = edge(-240), unsafe = edge(500)
        let json = #"{"background":"2B3A67","pieces":[{"name":"far","paths":["\#(unsafe)","\#(unsafe)","\#(unsafe)","\#(unsafe)"]},{"name":"near","paths":[17,"invalid",{"path":"\#(main)"},"\#(shade)","\#(main)","\#(shade)"],"foreground":true,"lights":[{"path":-1,"to":"332211","angle":90},{"path":0,"to":"331122","angle":45},{"path":1,"to":"001122","angle":45},{"path":2,"to":"ABCD12","angle":120},{"path":3,"to":"DEF012","angle":50}]},{"name":"outside","paths":["\#(offscreen)","\#(offscreen)","\#(offscreen)","\#(offscreen)"],"foreground":true}]}"#
        let scene = try JSONDecoder().decode(DirectorScenery.self,from:Data(json.utf8)).settled().scene
        let layers = try scene.layers(requiresFocusForeground:true)
        let near = try XCTUnwrap(layers.first(where:{ $0.name == "near" })?.art)
        XCTAssertEqual(near.shapes[0].gradient?.toHex,"#ABCD12")
        XCTAssertEqual(near.shapes[1].gradient?.toHex,"#DEF012")
        XCTAssertNil(near.shapes[2].gradient)
        XCTAssertNil(near.shapes[3].gradient)
        let demoted = try JSONDecoder().decode(DirectorScenery.self,
            from:Data(json.replacingOccurrences(of:main,with:unsafe).utf8)).settled().scene
        XCTAssertNoThrow(try demoted.layers())
        XCTAssertThrowsError(try demoted.layers(requiresFocusForeground:true))
    }

    /// One scene answer in three began most of its contours with a curve
    /// instead of a move. The first control point is where the shape starts,
    /// so the move is written in and the scene keeps those contours.
    func testAContourWrittenWithoutItsMoveOrCloseIsRead() throws {
        let curve = "FFE9A8 C 430 120 560 130 570 240 C 580 350 470 400 380 380"
        XCTAssertEqual(contoursAsWritten(curve), ["FFE9A8 M 430 120 C 430 120 560 130 570 240 C 580 350 470 400 380 380 Z"])
        XCTAssertEqual(contoursAsWritten("3A4A6B M 0 0 L 9 0 L 9 9 L 0 9 Z"), ["3A4A6B M 0 0 L 9 0 L 9 9 L 0 9 Z"])
        // Two shapes of one colour packed into one string are two contours.
        XCTAssertEqual(contoursAsWritten("3A4A6B M 0 0 L 9 0 L 9 9 Z M 20 20 L 29 20 L 29 29"),
                       ["3A4A6B M 0 0 L 9 0 L 9 9 Z", "3A4A6B M 20 20 L 29 20 L 29 29 Z"])
        let packed = ActorJSON.piece("远腿", -32, -240, [ActorJSON.box("223344", -60, -255, 55, 220) + " M -30 -100 L -12 -100 L -12 -60 L -30 -60"])
        let whole = try ActorJSON.drawing([ActorJSON.head((0, -440)), ActorJSON.torso, ActorJSON.nearArm, packed,
                                           ActorJSON.leg("32,-150,36,-50,50,-40")])
        XCTAssertEqual(whole[3].art.shapes.count, 2, "both shapes of the packed contour stay with the leg")
        XCTAssertEqual(whole[3].pivot, Vec2(-32, -240), "so its joint is still inside it")
        let scene = DirectorScenery(background: "112233", pieces: (0..<3).map { .init(name: "layer \($0)", paths: [curve, curve, curve, curve]) })
        XCTAssertThrowsError(try scene.layers())
        let settled = scene.settled()
        XCTAssertEqual(settled.report, "", "nothing is dropped")
        XCTAssertEqual(try settled.scene.layers().count, 4, "the ground colour and three layers")
        let head = ActorJSON.piece("头", 0, -440, ["F0C8A0 C -45 -500 0 -510 45 -500 L 45 -410 L -45 -410",
                                                   ActorJSON.box("1A1A1A", -30, -480, 12, 6), ActorJSON.box("FFFFFF", 10, -480, 6, 4)])
        let parts = try ActorJSON.drawing([head, ActorJSON.torso, ActorJSON.nearArm, ActorJSON.farArm, ActorJSON.nearLeg, ActorJSON.farLeg])
        XCTAssertEqual(parts[0].art.shapes.count, 3, "the contour that began with a curve is kept")
    }

    /// A crown drawn eight units above the top of the stage is the whole actor
    /// standing eight units too high. The drawing moves down with its crown,
    /// its joints and its chains; only the contours that cannot be read go.
    func testADrawingThatOvershootsTheStageMovesDownIntact() throws {
        let crown = ActorJSON.piece("头", 0, -440, ActorJSON.paths("F0C8A0", -45, -492, 90, 82) + [ActorJSON.box("FFD24A", -20, -528, 40, 36)])
        let leg = ActorJSON.leg("32,-150,36,-50,50,-40")
        let parts = try ActorJSON.drawing([crown, ActorJSON.torso, ActorJSON.nearArm, ActorJSON.farArm, leg, ActorJSON.farLeg])
        XCTAssertEqual(parts.count, 6)
        XCTAssertEqual(parts[0].art.shapes.count, 4, "the crown stays on the head")
        XCTAssertEqual(parts[0].art.bounds.minY, -521.5, "its top is now the top of the stage")
        XCTAssertEqual(parts[0].pivot, Vec2(0, -432), "the neck moved with it")
        XCTAssertEqual(parts[4].pivot, Vec2(32, -232))
        XCTAssertEqual(parts[4].limb?.end, Vec2(50, -32), "and so did the toe")
        XCTAssertEqual(parts[5].art.bounds.maxY, -25.5, "the feet end eight units above the floor")
        XCTAssertEqual(DirectorDrawing.stageOffset([ActorJSON.box("F0C8A0", -45, -500, 90, 90)]), 0)
        XCTAssertEqual(DirectorDrawing.stageOffset([ActorJSON.box("F0C8A0", -45, -540, 90, 120)]), 20)
        XCTAssertEqual(DirectorDrawing.stageOffset([ActorJSON.box("F0C8A0", -45, -600, 90, 610)]), 0, "taller than the stage: it stays")
    }

    /// What is still refused, by name: a head whose joint is nowhere near it,
    /// and a drawing without enough contours. An ornament that far off is left
    /// out, since the actor does not need it.
    func testAnActorIsStillRefusedWithoutItsOwnAnatomy() throws {
        XCTAssertThrowsError(try ActorJSON.drawing([ActorJSON.head((0, -200)), ActorJSON.torso, ActorJSON.nearArm, ActorJSON.farArm,
                                                    ActorJSON.nearLeg, ActorJSON.farLeg])) { error in
            XCTAssertTrue((error as? DirectionFailure)?.message.contains("角色部件「头」的旋转轴不在该部件原画范围内") == true, "\(error)")
        }
        let astray = ActorJSON.piece("饰物", -200, -100, [ActorJSON.box("D4AF37", 100, -290, 20, 20)])
        XCTAssertEqual(try ActorJSON.drawing([ActorJSON.head((0, -440)), ActorJSON.torso, ActorJSON.nearArm, ActorJSON.farArm,
                                              ActorJSON.nearLeg, ActorJSON.farLeg, astray]).count, 6)
        func single(_ part: String, _ x: Int, _ y: Int, _ ink: String, _ bx: Int, _ by: Int, _ w: Int, _ h: Int) -> String {
            ActorJSON.piece(part, x, y, [ActorJSON.box(ink, bx, by, w, h)])
        }
        let bare = [single("头", 0, -440, "F0C8A0", -45, -500, 90, 90), single("躯干", 0, -300, "2E4A7D", -70, -420, 140, 170),
                    single("近臂", 75, -405, "2E4A7D", 50, -415, 50, 115), single("远臂", -75, -405, "223344", -100, -415, 50, 115),
                    single("近腿", 32, -240, "3A3F4A", 5, -255, 55, 220), single("远腿", -32, -240, "223344", -60, -255, 55, 220)]
        XCTAssertThrowsError(try ActorJSON.drawing(bare)) { error in
            XCTAssertTrue((error as? DirectionFailure)?.message.contains("至少 14 条有效轮廓") == true, "\(error)")
        }
    }

    /// A curve for an arm the finished drawing never articulated leaves its
    /// shot. The shot keeps its moves. An arm that bends keeps the curve.
    func testAPerformanceTheDrawingCannotPlayLeavesItsShot() throws {
        let curve = #"{"actor":0,"curves":[{"joint":"nearShoulder","keys":[{"at":0,"degrees":0},{"at":30,"degrees":-65},{"at":65,"degrees":-35},{"at":100,"degrees":0}]}]}"#
        let performance = try JSONDecoder().decode(DirectorBoard.OriginalPerformance.self, from: Data(curve.utf8))
        var board = DirectorBoard.fixture
        board.shots[0].originalPerformance = [performance]
        let rigid = try ActorJSON.drawing([ActorJSON.head((0, -440)), ActorJSON.torso, ActorJSON.nearArm, ActorJSON.farArm,
                                           ActorJSON.nearLeg, ActorJSON.farLeg])
        let settled = board.omittingUnsupportedPerformances(actor: 0, parts: rigid)
        XCTAssertEqual(settled.curves, [1])
        XCTAssertNil(settled.board.shots[0].originalPerformance)
        XCTAssertEqual(settled.board.shots[0].moves, board.shots[0].moves)
        let bending = try ActorJSON.drawing([ActorJSON.head((0, -440)), ActorJSON.torso, ActorJSON.arm("62,-400,88,-330,96,-310"),
                                             ActorJSON.farArm, ActorJSON.nearLeg, ActorJSON.farLeg])
        XCTAssertEqual(bending[2].limb?.end, Vec2(96, -310))
        XCTAssertEqual(board.omittingUnsupportedPerformances(actor: 0, parts: bending).curves, [])

        // Rigid legs cannot play a weight shift, but the arm can still act.
        var full = performance
        full.body = [.init(at:0,x:0,y:0,lean:0), .init(at:50,x:0,y:12,lean:-3), .init(at:100,x:0,y:0,lean:0)]
        board.shots[0].moves[0] = "表情"
        board.shots[0].originalPerformance = [full]
        let fallback = board.omittingUnsupportedPerformances(actor:0,parts:bending)
        XCTAssertEqual(fallback.curves,[1])
        XCTAssertEqual(fallback.board.shots[0].originalPerformance,[performance])
        XCTAssertEqual(board.shots[0].originalPerformance,[full])
    }
}
