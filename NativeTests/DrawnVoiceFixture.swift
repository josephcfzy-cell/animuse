import Foundation
#if !ANIMUSE_FILM_HOST
@testable import Animuse
#endif

/// Original layered artwork delivered by the intercepted drawing contract.
/// No app-side actor template, no network, no prerendered frames.
enum DrawnVoiceFixture {
    static let lines = ["Is that our ship?","I see a light!","It is coming home.","We made it."]
    static let cast = ["林舟","阿洛"]
    static let prompt = "Agent：剧情成片：12秒，对白不跨镜，【灯塔湾】林舟和阿洛站在栈桥边。" +
        "林舟担心地问：“\(lines[0])”阿洛惊喜地说：“\(lines[1])”林舟微笑着回答：“\(lines[2])”" +
        "阿洛笑着说：“\(lines[3])”两人一起挥手，镜头拉远。"
    static let board = DirectorBoard(title:"归航",setting:"灯塔湾",cast:[
        .init(name:cast[0],design:"靛蓝大衣，赤红围巾，铜扣，深蓝短发"),
        .init(name:cast[1],design:"紫色短外套，湖蓝围巾，金色发夹，栗色长发")
    ],shots:[
        .init(beat:"栈桥的黄昏",lens:"全景",moves:["静候","静候"],end:[19,84],weight:3),
        .init(beat:"水面，特写",lens:"主角",moves:["表情","静候"],end:[19,84],weight:4),
        .init(beat:"灯光，特写",lens:"对手",moves:["静候","表情"],end:[19,84],weight:4),
        .init(beat:"归船，特写",lens:"主角",moves:["点头","静候"],end:[19,84],weight:4),
        .init(beat:"释然，特写",lens:"对手",moves:["静候","点头"],end:[19,84],weight:4),
        .init(beat:"两人挥手",lens:"拉远",moves:["挥手","挥手"],end:[19,84],weight:3)
    ])

    static func reply(_ body:String) -> String {
        let data = body.contains("pieces") ? drawing(left:body.contains("facing left")) : try! JSONEncoder().encode(board)
        return String(decoding:data,as:UTF8.self)
    }

    static func drawing(left:Bool, guide:Any? = [4,1]) -> Data {
        let sign = left ? -1 : 1
        let jacket = left ? "84466E" : "225377", piping = left ? "BC6791" : "4785A4"
        let scarf = left ? "15868C" : "CA4132", scarfLight = left ? "53DADE" : "FB8547"
        let hair = left ? "4B243F" : "162238", shine = left ? "964464" : "354266"
        let skin = left ? "FFD3A0" : "EDA26E", cheek = left ? "E9936F" : "CC7056"
        func path(_ line:String) -> String {
            var x = true
            return line.split(separator:" ").enumerated().map { i,t in
                guard i > 0, let v = Int(t) else { return String(t) }
                defer { x.toggle() }
                return String(x ? v*sign : v)
            }.joined(separator:" ")
        }
        func piece(_ name:String,_ x:Int,_ y:Int,_ contours:[String]) -> [String:Any] {
            ["part":name,"x":x*sign,"y":y,"paths":contours.map(path)]
        }
        let farLeg = piece("远腿",25,-171,[
            "191D34 M 2 -194 L 50 -191 L 59 -35 L 76 -22 L 72 -10 L 24 -10 Z",
            "28223B M 19 -49 L 62 -51 L 68 -25 Q 112 -22 108 0 L 18 0 Z",
            "BB784E M 20 -9 L 106 -10 L 108 0 L 18 0 Z"])
        let nearLeg = piece("近腿",-25,-165,[
            "23304A M -51 -194 L 5 -175 L -33 -28 L -70 -25 Z",
            "3C4965 M -13 -151 L -3 -154 L -31 -56 L -40 -51 Z",
            "362638 M -76 -59 L -27 -55 L -31 -25 Q 23 -20 12 0 L -80 0 Z",
            "A76548 M -75 -55 L -26 -52 L -28 -43 L -75 -47 Z",
            "E6A765 M -80 -9 L 13 -9 L 12 0 L -80 0 Z"])
        let farArm = piece("远臂",36,-286,[
            "1C2036 M 19 -287 Q 43 -332 65 -293 L 95 -180 L 61 -177 Z",
            "\(cheek) M 65 -186 L 94 -187 Q 105 -146 87 -151 L 72 -154 Z"])
        let body = piece("躯干",0,-199,[
            "1B1930 M -76 -133 L -57 -295 Q -26 -347 50 -318 L 69 -259 L 64 -152 L 55 -126 L 5 -125 L -7 -140 L -18 -124 Z",
            "\(jacket) M -69 -137 L -52 -295 Q -14 -341 47 -314 L 61 -259 L 57 -152 L 51 -134 L 7 -131 L -6 -151 L -22 -131 Z",
            "\(piping) M 8 -297 L 45 -318 L 61 -259 L 57 -152 L 46 -135 L 44 -206 L 41 -271 Z",
            "EDAB66 M 35 -268 L 40 -268 L 44 -130 L 39 -131 Z",
            "242539 M -54 -207 L 60 -211 L 60 -194 L -57 -189 Z",
            "F2B04F M 22 -215 L 52 -217 L 53 -191 L 22 -190 Z",
            "5D4048 M 26 -210 L 47 -211 L 47 -196 L 27 -195 Z",
            "\(scarf) M -52 -348 L 39 -347 L 69 -323 L 46 -278 L -58 -310 Z",
            "\(scarfLight) M -55 -334 L 44 -328 L 67 -322 L 58 -306 L -61 -319 Z"])
        let nearArm = piece("近臂",-35,-286,[
            "1A1D34 M -65 -266 Q -70 -324 -26 -306 Q -6 -295 -12 -257 L -17 -164 L -60 -163 Z",
            "\(jacket) M -59 -265 Q -67 -307 -34 -303 L -20 -266 L -23 -171 L -53 -172 Z",
            "\(piping) M -41 -300 Q -19 -306 -18 -261 L -25 -185 L -36 -185 Z",
            "FDA954 M -56 -196 L -20 -194 L -20 -183 L -58 -184 Z",
            "\(skin) M -54 -165 L -21 -165 L -13 -139 L -20 -132 L -25 -140 L -26 -124 Q -51 -110 -54 -133 Z"])
        let ribbon = piece("衣带",-37,-327,[
            "\(scarf) M -22 -342 Q -76 -316 -124 -302 Q -146 -299 -191 -337 L -179 -308 L -203 -299 Q -135 -252 -42 -305 Z",
            "\(scarfLight) M -53 -323 Q -125 -282 -180 -315 Q -129 -269 -53 -323 Z"])
        let hairpiece = left ?
            "\(hair) M -62 -475 Q -117 -462 -136 -374 L -152 -269 Q -108 -282 -92 -326 L -99 -291 Q -45 -303 -42 -361 Z" :
            "\(hair) M -42 -467 L -93 -470 L -81 -448 L -121 -430 L -95 -417 L -112 -368 L -73 -381 L -74 -351 L -17 -376 Z"
        let head = piece("头",7,-336,[
            hairpiece,
            "371D30 M -63 -467 Q 88 -511 105 -415 L 120 -389 L 106 -384 Q 102 -332 49 -332 L -16 -339 L -82 -396 Z",
            "\(cheek) M -56 -470 Q 81 -510 100 -415 L 114 -391 L 101 -387 Q 98 -334 46 -337 L -10 -342 L -75 -398 Z",
            "\(skin) M -19 -456 Q 94 -502 99 -415 L 114 -391 L 101 -387 Q 99 -343 52 -343 L 16 -350 L -22 -397 Z",
            "FFE4AB M 88 -452 L 99 -416 L 114 -391 L 101 -387 L 89 -398 Z",
            "\(cheek) M 1 -395 Q 22 -403 36 -388 Q 24 -376 0 -382 Z",
            "\(hair) M -104 -397 Q -126 -499 -41 -501 Q -7 -520 50 -492 L 86 -499 L 80 -482 L 109 -480 Q 100 -466 35 -470 L 10 -425 L 8 -446 L -22 -396 L -34 -381 L -71 -378 Z",
            "\(shine) M -94 -450 Q -76 -498 -24 -489 Q -55 -478 -94 -450 Z",
            "\(shine) M -48 -458 Q -12 -504 58 -476 Q 1 -480 -48 -458 Z",
            left ? "FFD785 M -56 -451 L -28 -440 L -31 -435 L -62 -443 Z" :
                "EC985F M 5 -495 Q 62 -473 82 -495 Q 65 -474 5 -495 Z",
            "\(cheek) M -18 -397 Q -49 -432 -54 -402 Q -53 -378 -15 -381 Z",
            "\(skin) M -25 -395 Q -45 -411 -48 -401 L -45 -391 L -22 -385 Z",
            "291B34 M 31 -413 Q 45 -436 79 -429 Q 93 -417 74 -401 Q 48 -394 31 -413 Z",
            "FFF5DF M 36 -413 Q 57 -433 78 -425 Q 86 -415 73 -403 Q 50 -401 36 -413 Z",
            "15283B M 59 -430 Q 80 -437 78 -412 Q 73 -397 59 -406 Q 53 -416 59 -430 Z",
            "FFFFEC M 66 -428 Q 73 -431 72 -422 Q 67 -416 64 -422 Z",
            "372031 M 27 -454 Q 54 -467 82 -454 L 79 -450 Q 54 -459 29 -447 Z"])
        let mouths = [
            ["532436 M 45 -368 Q 62 -365 88 -370 Q 68 -361 45 -368 Z"],
            ["502032 M 45 -369 Q 62 -374 88 -370 Q 68 -356 45 -369 Z"],
            ["401A30 M 44 -370 C 59 -380 81 -377 88 -370 Q 66 -349 44 -370 Z",
             "E36C6E M 54 -364 Q 61 -371 77 -363 Q 69 -356 54 -364 Z"],
            ["31152C M 44 -371 C 56 -387 79 -383 89 -370 Q 64 -340 44 -371 Z",
             "FFEBCB M 51 -374 Q 68 -384 82 -374 Q 65 -368 51 -374 Z",
             "EF8171 M 54 -360 Q 63 -368 78 -359 Q 65 -348 54 -360 Z"]]
        var json:[String:Any] = ["pieces":[farLeg,nearLeg,farArm,ribbon,body,nearArm,head],
                                 "mouths":mouths.map { $0.map(path) }]
        json["faceInk"] = guide
        return try! JSONSerialization.data(withJSONObject:json)
    }
}

enum ReverseShotFixture {
    static let lines = ["Who left that key?","The gatekeeper.","Can we meet her?"]
    static let control = "对话正反打，"
    static let prompt = "Agent：剧情成片：8秒，\(control)对白不跨镜，【雨夜街道】林舟和阿洛站在路灯下。" +
        "林舟担心地问：“\(lines[0])”阿洛微笑着回答：“\(lines[1])”林舟惊喜地问：“\(lines[2])”" +
        "固定机位，两人一起挥手。"
    static let board = DirectorBoard(title:"雨里的一把钥匙",setting:"雨夜街道",cast:DrawnVoiceFixture.board.cast,shots:[
        .init(beat:"路灯下，两人见面",lens:"主角",moves:["静候","静候"],end:[19,84],weight:2),
        // The draft points at the listener every time. An audio-only repair
        // would have to widen three times and lose the exchange's geometry.
        .init(beat:"担心地握紧钥匙",lens:"对手",moves:["表情","静候"],end:[19,84],weight:4),
        .init(beat:"店主给出的答案",lens:"主角",moves:["静候","表情"],end:[19,84],weight:4),
        .init(beat:"眼睛一亮",lens:"对手",moves:["表情","静候"],end:[19,84],weight:4),
        .init(beat:"固定机位，两人挥手告别",lens:"全景",moves:["挥手","挥手"],end:[19,84],weight:2)
    ])

    static func reply(_ body:String,wrongAxis:Bool) -> String {
        let data = body.contains("pieces") ? DrawnVoiceFixture.drawing(left:!wrongAxis && body.contains("facing left"))
            : try! JSONEncoder().encode(board)
        return String(decoding:data,as:UTF8.self)
    }
}

#if !ANIMUSE_FILM_HOST && canImport(XCTest)
import AVFoundation
import XCTest

/// Local protocol only. Never use a live endpoint or a stored credential.
private final class StoryReviewProtocol: URLProtocol, @unchecked Sendable {
    /// Scripted text bodies, one per request in order.
    private static let lock = NSLock()
    private static var script: [String] = []
    private static var systems: [String] = []
    static func reset(_ bodies: [String]) {
        lock.lock(); defer { lock.unlock() }
        script = bodies; systems = []
    }
    /// The "system" field of each request, in arrival order.
    static var recordedSystemPrompts: [String] {
        lock.lock(); defer { lock.unlock() }
        return systems
    }
    static var count: Int { lock.lock(); defer { lock.unlock() }; return systems.count }
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}
    override func startLoading() {
        guard let client else { return }
        guard let url = request.url, url.host == "story-review.invalid", request.httpMethod == "POST",
              request.value(forHTTPHeaderField: "x-api-key") == "local-fixture" else {
            client.urlProtocol(self, didFailWithError: URLError(.unsupportedURL))
            return
        }
        // URLProtocol moves the body into a stream; read it the same way as
        // the standalone FilmAgentTests host.
        let bytes: Data
        if let body = request.httpBody { bytes = body }
        else if let stream = request.httpBodyStream {
            stream.open(); defer { stream.close() }
            var buffer = [UInt8](repeating: 0, count: 4096), collected = Data()
            while true {
                let n = stream.read(&buffer, maxLength: buffer.count)
                guard n >= 0, collected.count+n <= 512*1024 else {
                    client.urlProtocol(self, didFailWithError: URLError(.badServerResponse))
                    return
                }
                if n == 0 { break }
                collected.append(contentsOf: buffer.prefix(n))
            }
            bytes = collected
        } else {
            client.urlProtocol(self, didFailWithError: URLError(.badServerResponse))
            return
        }
        Self.lock.lock()
        Self.systems.append((try? JSONSerialization.jsonObject(with: bytes) as? [String:Any])?["system"] as? String ?? "")
        let next = Self.script.isEmpty ? nil : Self.script.removeFirst()
        Self.lock.unlock()
        guard let next else {
            client.urlProtocol(self, didFailWithError: URLError(.unsupportedURL))
            return
        }
        let payload = try! JSONSerialization.data(withJSONObject: ["content": [["type": "text", "text": next]]])
        let response = HTTPURLResponse(url: url, statusCode: 200, httpVersion: "HTTP/1.1",
                                       headerFields: ["Content-Length": String(payload.count)])!
        client.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client.urlProtocol(self, didLoad: payload)
        client.urlProtocolDidFinishLoading(self)
    }
}

/// Director semantic review: optional per-shot localization with bounded codes.
final class DrawnVoiceStoryReviewTests: XCTestCase {
    private func decode(_ json: String) throws -> DirectorStoryReview {
        try JSONDecoder().decode(DirectorStoryReview.self, from: Data(json.utf8))
    }
    /// Passes reviewedBoard's validateOriginal: explicit first location,
    /// artDirection, no props, and uncrowded nondecreasing staging.
    private static let board = DirectorBoard(title: "归航", setting: "灯塔湾", cast: [
        .init(name: "林舟", design: "靛蓝大衣，赤红围巾"),
        .init(name: "阿洛", design: "紫色短外套，湖蓝围巾")
    ], shots: [
        .init(beat: "栈桥的黄昏", lens: "全景", moves: ["静候", "静候"], end: [30, 80], weight: 3, location: "灯塔湾"),
        .init(beat: "水面，特写", lens: "主角", moves: ["表情", "静候"], end: [30, 80], weight: 4),
        .init(beat: "灯光，特写", lens: "对手", moves: ["静候", "表情"], end: [30, 80], weight: 4),
        .init(beat: "归船，特写", lens: "主角", moves: ["点头", "静候"], end: [30, 80], weight: 4),
        .init(beat: "释然，特写", lens: "对手", moves: ["静候", "点头"], end: [30, 80], weight: 4),
        .init(beat: "两人挥手", lens: "拉远", moves: ["挥手", "挥手"], end: [30, 80], weight: 3)
    ], artDirection: "统一的水彩动画美术指导")
    /// "<board>" is replaced by the encoded fixture board in the script.
    @MainActor
    private func run(_ bodies: [String]) async throws -> DirectorBoard {
        let boardJSON = String(decoding: try JSONEncoder().encode(Self.board), as: UTF8.self)
        StoryReviewProtocol.reset(bodies.map { $0 == "<board>" ? boardJSON : $0 })
        let service = DirectorService(provider: .anthropic, url: "https://story-review.invalid/v1",
                                      key: "local-fixture", model: "fixture", trace: ProductionTrace(),
                                      generation:.init(requiredMaxTokens:64000),
                                      protocolClass: StoryReviewProtocol.self)
        return try await service.reviewedBoard(system: "director system", input: "6秒 · story", brief: "brief") { _ in }
    }

    @MainActor
    func testPreviewContinuesWithTheSameReviewedBoardAndAssets() async throws {
        try await runPreviewDelivery(voiced:false)
    }

    @MainActor
    func testThirtySecondVoicedNovelProducesVerifiedDelivery() async throws {
        try XCTSkipIf(AVSpeechSynthesisVoice(language:"en-US") == nil, "Install an offline English system voice")
        try await runPreviewDelivery(voiced:true)
    }

    @MainActor
    private func runPreviewDelivery(voiced:Bool) async throws {
        let vm = AppModel()
        try XCTSkipIf(vm.autoSyncCloud, "Use the isolated local document library")
        let before = try XCTUnwrap(vm.docID)
        defer {
            vm.pause()
            if let result = vm.docID, result != before {
                vm.openDocument(id:before)
                if vm.docID == before { vm.deleteDocument(id:result) }
            }
        }
        vm.plannerKind = .cloud
        vm.cloudProvider = .anthropic
        vm.cloudBaseURL = "https://story-review.invalid/v1"
        vm.cloudAPIKey = "local-fixture"
        vm.cloudModel = "fixture"
        vm.cloudModelLimits["fixture"] = 64000
        let raw = voiced
            ? "小说成片：30秒，无配乐，【灯塔湾】林舟站在栈桥。林舟说：“We are home.”【岸边】林舟望向灯塔。"
            : "小说成片：6秒，静音，【灯塔湾】林舟站在栈桥。林舟点头。林舟望向灯塔。"
        let board = DirectorBoard(title:"灯光",setting:"灯塔湾",cast:[.init(name:"林舟",design:"靛蓝大衣，赤红围巾")],
            shots:[
                .init(beat:"栈桥",lens:"全景",moves:["静候"],end:[34],weight:1,location:"灯塔湾"),
                .init(beat:voiced ? "林舟说话" : "点头",lens:"主角",moves:[voiced ? "表情" : "点头"],end:[34],weight:1),
                .init(beat:"远处灯塔",lens:"全景",moves:["静候"],end:[34],weight:1,location:voiced ? "岸边" : nil)
            ],artDirection:"深蓝海岸与暖色灯火")
        let pieces:[[String:Any]] = (0..<3).map { level in
            let paths = (0..<4).map { cell -> String in
                let x = cell*480, y = 250+level*230, right = x+480, bottom = y+240
                let color = ["405971","465876","304F60"][level]
                return "\(color) M \(x) \(y) L \(right) \(y) L \(right) \(bottom) L \(x) \(bottom) Z"
            }
            return ["name":"布景 \(level+1)","paths":paths]
        }
        let background = try JSONSerialization.data(withJSONObject:["background":"142A45","pieces":pieces])
        let scenery = String(decoding:background,as:UTF8.self)
        StoryReviewProtocol.reset([
            #"{"edits":[]}"#, String(decoding:try JSONEncoder().encode(board),as:UTF8.self), #"{"issues":[]}"#,
            scenery
        ] + (voiced ? [scenery] : []) + [String(decoding:DrawnVoiceFixture.drawing(left:false),as:UTF8.self)])
        await vm.runConversationFilm(.init(brief:raw),assets:.init(previewOnly:true),protocolClass:StoryReviewProtocol.self)
        XCTAssertNil(vm.filmAgent.failure)
        XCTAssertTrue(vm.hasSavedFilmProgress)
        XCTAssertEqual(vm.docID,before)
        XCTAssertEqual(StoryReviewProtocol.count,voiced ? 6 : 5)
        StoryReviewProtocol.reset([])
        await vm.continueSavedFilm(protocolClass:StoryReviewProtocol.self)
        XCTAssertNil(vm.filmAgent.failure)
        XCTAssertEqual(StoryReviewProtocol.count,0)
        XCTAssertNotEqual(vm.docID,before)
        let film = vm.project
        XCTAssertEqual(film.productionSource?.shots.count,3)
        let url = try XCTUnwrap(vm.filmAgent.outputURL)
        guard voiced else { return }
        let report = try XCTUnwrap(vm.lastFilmDeliveryReport())
        XCTAssertEqual(report.frames,720)
        XCTAssertGreaterThan(report.elapsed,0)
        XCTAssertGreaterThan(try XCTUnwrap(report.processPeakBytes),0)
        XCTAssertTrue(report.audioCompared)
        XCTAssertTrue(report.phases.contains { $0.name == "导出" && $0.seconds > 0 })
        XCTAssertTrue(report.phases.contains { $0.name == "成品回读" && $0.seconds > 0 })
        XCTAssertEqual(film.productionSource?.storyState?.locations,["灯塔湾","岸边"])
        XCTAssertEqual(film.productionSource?.cuts(in:film)?.last?.upperBound,720)
        XCTAssertNotNil(film.audioArrangement)
        let movie = AVURLAsset(url:url)
        let length = try await movie.load(.duration)
        let audio = try await movie.loadTracks(withMediaType:.audio)
        XCTAssertEqual(length.seconds,30,accuracy:1.0/24)
        XCTAssertEqual(audio.count,1)
        let id = try XCTUnwrap(vm.docID)
        let saved = try ProjectStore.library.open(id:id).0
        XCTAssertEqual(saved.productionSource,film.productionSource)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted,.sortedKeys]
        let evidence = XCTAttachment(string:String(decoding:try encoder.encode(report),as:UTF8.self))
        evidence.name = "30-second native delivery"
        evidence.lifetime = .keepAlways
        add(evidence)
    }

    func testContinuousStoryTurnBuildsEditableBridgeAcrossExposure() throws {
        let data = DrawnVoiceFixture.drawing(left:false)
        let decoder = JSONDecoder()
        let original = try decoder.decode(DirectorDrawing.self,from:data).parts()
        var json = try XCTUnwrap(JSONSerialization.jsonObject(with:data) as? [String:Any])
        var pieces = try XCTUnwrap(json["pieces"] as? [[String:Any]])
        let index = try XCTUnwrap(pieces.firstIndex(where:{ $0["part"] as? String == "头" }))
        var paths = try XCTUnwrap(pieces[index]["paths"] as? [String])
        for i in 2..<8 {
            var tokens = paths[i].split(separator:" ").map(String.init)
            var x = true
            for j in 1..<tokens.count {
                guard let value = Int(tokens[j]) else { continue }
                if x { tokens[j] = String(value*9/10) }
                x.toggle()
            }
            paths[i] = tokens.joined(separator:" ")
        }
        pieces[index]["paths"] = paths
        json["pieces"] = pieces
        let front = try decoder.decode(DirectorDrawing.self,from:JSONSerialization.data(withJSONObject:json)).parts()
        let view = DirectorBoard.ActorView(actor:0,angle:.front)
        let board = DirectorBoard(title:"转身",setting:"灯塔湾",cast:[.init(name:"林舟",design:"蓝色外衣")],
            shots:[
                .init(beat:"等待",lens:"全景",moves:["静候"],end:[34],weight:1),
                .init(beat:"转向正面",lens:"全景",moves:["静候"],end:[34],weight:1,actorView:view,turnIntoView:true),
                .init(beat:"结束",lens:"全景",moves:["静候"],end:[34],weight:1)
            ])
        var p = try DirectorStage.compile(board,brief:"连续转身，正面镜头",seconds:9,sources:[.drawing(original)],
                                          original:Project(),includeScenery:false,actorAngles:[view:front])
        let sample = p.layers.filter { $0.tags.contains("turn:surface") }
        XCTAssertFalse(sample.isEmpty)
        XCTAssertTrue(sample.allSatisfy(\.hasPointKeys))
        let actor = try XCTUnwrap(p.layers.first(where:{ $0.name == "林舟 · 头" }))
        let next = try XCTUnwrap(p.layers.first(where:{ $0.name == "林舟 · 正面 · 头" }))
        let cut = board.cuts(9)[1]
        for (frame,selection) in [(cut.lowerBound,0),(cut.lowerBound+10,1),(cut.lowerBound+21,2)] {
            let time = p.frameClock.seconds(frame)
            p.camera.exposureFrameTime = time
            let pose = Pose(project:p,time:time-0.1/24)
            XCTAssertEqual(pose.isVisible(actor),selection == 0)
            XCTAssertEqual(sample.contains(where:pose.isVisible),selection == 1)
            XCTAssertEqual(pose.isVisible(next),selection == 2)
        }

        var walkingShots = board.shots
        walkingShots[1] = .init(beat:"前行中转向正面",lens:"全景",moves:["前行"],end:[47],weight:1,
                                actorView:view,turnIntoView:true)
        walkingShots[2] = .init(beat:"停在新位置",lens:"全景",moves:["静候"],end:[47],weight:1)
        let walkingBoard = DirectorBoard(title:board.title,setting:board.setting,cast:board.cast,shots:walkingShots)
        let places = Array(repeating:board.setting,count:3)
        var stages = try FilmSceneContinuity.plan(walkingBoard,brief:"走动时连续转身",places:places)
        let walkingCuts = walkingBoard.cuts(9)
        XCTAssertTrue(DirectorBoard.requestsActorTurn("边走边转身"))
        XCTAssertFalse(DirectorBoard.requestsActorTurn("不要走动时连续转身"))
        XCTAssertThrowsError(try board.checked(brief:"边走边转身，正面镜头"))
        XCTAssertNoThrow(try walkingBoard.checked(brief:"边走边转身，正面镜头"))
        XCTAssertThrowsError(try walkingBoard.requireTurnLegArt(0,view:view,parts:[]))
        XCTAssertNoThrow(try walkingBoard.validateAngleStaging(cuts:walkingCuts,staging:stages,places:places))
        XCTAssertThrowsError(try walkingBoard.validateAngleStaging(cuts:walkingCuts,staging:stages,places:["海边","山顶","山顶"]))
        stages[1] = .init(start:[34],end:[34],recalled:nil,matchCamera:false,limited:false)
        XCTAssertThrowsError(try walkingBoard.validateAngleStaging(cuts:walkingCuts,staging:stages,places:places))
        let moving = try DirectorStage.compile(walkingBoard,brief:"走动时连续转身，正面镜头",seconds:9,
            sources:[.drawing(original)],original:Project(),includeScenery:false,actorAngles:[view:front])
        let bridge = try XCTUnwrap(moving.bones.first(where:{ $0.tags.contains("turn:motion") }))
        let transition = DirectorBoard.actorTurnSpan(cut)
        let start = transition.lowerBound, end = transition.upperBound
        let review = try DirectorVisualReview.samplingPlan(shots:walkingShots,cuts:walkingBoard.cuts(9))
        XCTAssertEqual(review[1].frames,[start-1,start+transition.count/2,cut.upperBound-1])
        XCTAssertNil(review[1].reference)
        let movingBase = try XCTUnwrap(moving.layers.first(where:{ $0.name == "林舟" }))
        let movingTarget = try XCTUnwrap(moving.layers.first(where:{ $0.tags.contains("director:angle:front") }))
        for frame in start...end {
            let time = moving.frameClock.seconds(frame)
            let pose = Pose(project:moving,time:time)
            let registration = try XCTUnwrap(pose.layerTransform[movingBase.id])
            let alternate = try XCTUnwrap(pose.layerTransform[movingTarget.id])
            let x = registration.apply(movingBase.pivot).x
            XCTAssertEqual(alternate.apply(movingTarget.pivot).x,x,accuracy:1e-6)
            XCTAssertEqual(pose.boneHead(bridge).x,x,accuracy:1e-6)
        }
        XCTAssertGreaterThan(bridge.anim.x.value(at:moving.frameClock.seconds(end)),10)
        let bridgeSurfaces = moving.layers.filter { $0.tags.contains("turn:surface") }
        XCTAssertTrue(bridgeSurfaces.allSatisfy { $0.pointAnimation?.keys.count == 19 })
        let saved = try ProjectFile.decode(JSONEncoder().encode(moving))
        XCTAssertEqual(saved.bone(bridge.id)?.anim.x,bridge.anim.x)

        // At a walk match the second shot starts at full gait speed.
        // Use matching toe endpoints on both drawings so the exposure
        // samples can be read back before, inside and after the bridge.
        func withShoes(_ parts:[DirectorPart]) -> [DirectorPart] {
            parts.map { part in
                if part.joint == "近腿" {
                    return part.withLimb(.init(hinge:Vec2(-12,-90),tip:Vec2(-26,-18),end:Vec2(-4,0)))
                }
                if part.joint == "远腿" {
                    return part.withLimb(.init(hinge:Vec2(38,-91),tip:Vec2(36,-17),end:Vec2(66,0)))
                }
                return part
            }
        }
        let fallback = try XCTUnwrap(DirectorStage.turnChecks(board,seconds:9,in:p).first)
        XCTAssertEqual(fallback.shot,1)
        XCTAssertNotNil(fallback.warning)
        let planted = try DirectorStage.compile(board,brief:"连续转身，正面镜头",seconds:9,
            sources:[.drawing(withShoes(original))],original:Project(),includeScenery:false,
            actorAngles:[view:withShoes(front)])
        let proof = try XCTUnwrap(DirectorStage.turnChecks(board,seconds:9,in:planted).first)
        XCTAssertNil(proof.warning)
        XCTAssertTrue(proof.note.contains("原地转身"))
        let brief = "剧情成片：林舟向右侧身走。行走接切，林舟向右边走边转身，正面全景。林舟停步。"
        var joined = walkingBoard
        joined.shots[0].moves = ["前行"]
        joined.shots[0].end = [40]
        let runs = try joined.validateContinuousWalk(brief:brief,seconds:9)
        let run = try XCTUnwrap(runs.first)
        XCTAssertEqual(run.shots,0...1)
        let staging = try FilmSceneContinuity.plan(joined,brief:brief,places:places)
        XCTAssertThrowsError(try joined.validateAngleStaging(cuts:walkingCuts,staging:staging,places:places))
        XCTAssertNoThrow(try joined.validateAngleStaging(cuts:walkingCuts,staging:staging,places:places,walks:runs))
        let reverse = brief.replacingOccurrences(of:"向右边走",with:"向左边走")
        XCTAssertThrowsError(try joined.validateContinuousWalk(brief:reverse,seconds:9))
        let continuous = try DirectorStage.compile(joined,brief:brief,seconds:9,sources:[.drawing(withShoes(original))],
            original:Project(),includeScenery:false,actorAngles:[view:withShoes(front)])
        let primary = try XCTUnwrap(continuous.layers.first { $0.name == "林舟" })
        XCTAssertTrue(continuous.layers.contains { $0.tags.contains("director:turn-grounded-shutter") })
        let seam = walkingCuts[1].lowerBound
        for sample in try DirectorStage.turnExposureSamples((seam-1)..<(seam+2),in:continuous) {
            XCTAssertEqual(primary.anim.x.value(at:sample.time),run.pose(sample.time*24).x,accuracy:1e-6)
        }
        XCTAssertGreaterThan(run.pose(seam+1).x-run.pose(seam-1).x,1)

        let first = try XCTUnwrap(run.times.first),last = try XCTUnwrap(run.times.last)
        let tag = "director:continuous-walk-pelvis:\(first):\(last):"
        let repair = try XCTUnwrap(primary.tags.first(where:{ $0.hasPrefix(tag) }))
        let amount = try XCTUnwrap(Double(repair.dropFirst(tag.count)))
        XCTAssertGreaterThan(amount,0)
        XCTAssertLessThanOrEqual(amount,4+1e-7)
        let restored = try ProjectFile.decode(JSONEncoder().encode(continuous))
        let reopenedRoot = try XCTUnwrap(restored.layer(primary.id))
        XCTAssertTrue(reopenedRoot.tags.contains(repair))
        let feet:[(Layer,Bone)] = try ["近腿","远腿"].map { name in
            let leg = try XCTUnwrap(restored.layers.first { $0.parentID == reopenedRoot.id &&
                $0.name == reopenedRoot.name+" · "+name })
            return (leg,try XCTUnwrap(restored.bone(leg.boundBoneIDs.last)))
        }
        let t0 = restored.frameClock.seconds(first)
        let neutral = Pose.unprojected(project:restored,time:t0)
        let floor = try XCTUnwrap(neutral.layerTransform[feet[0].0.id]).apply(neutral.boneTail(feet[0].1)).y
        let n = Int(ceil(run.distance/68))
        XCTAssertEqual(n,4)
        for frame in first...last {
            let t = restored.frameClock.seconds(frame),sample = run.pose(frame)
            let pose = Pose.unprojected(project:restored,time:t)
            let phase = sample.leg*Double(n)
            let phaseIndex = min(n-1,Int(phase)),u = phase-Double(phaseIndex)
            func mark(_ index:Int) -> Double {
                index <= 0 ? 0 : index >= n-1 ? run.distance : (Double(index)+0.5)*run.distance/Double(n)
            }
            for (i,foot) in feet.enumerated() {
                let remainsPlanted = (i == 0) == (phaseIndex.isMultiple(of:2))
                let dx = remainsPlanted ? mark(phaseIndex) : mark(phaseIndex-1) +
                    (mark(phaseIndex+1)-mark(phaseIndex-1))*u*u*(3-2*u)
                let dy = remainsPlanted ? 0 : -25*pow(sin(.pi*u),2)
                let localToe = neutral.restTail(foot.1)
                let matrix = try XCTUnwrap(pose.layerTransform[foot.0.id])
                let checked = matrix.apply(pose.boneTail(foot.1))
                XCTAssertEqual(checked.x,run.firstX+localToe.x+dx,accuracy:1e-5)
                XCTAssertEqual(checked.y,floor+dy,accuracy:1e-5)
                let ink = try XCTUnwrap(VectorPointPose(layer:foot.0,pose:pose))
                XCTAssertLessThanOrEqual(ink.canvas.bounds.maxY,floor+10)
            }
        }
        let sounds = try FilmFootstepFoley.plan(joined,brief:brief,seconds:9,in:restored)
        XCTAssertGreaterThanOrEqual(sounds.count,2)
        // The padding calibration is not permission to move the first
        // support frame, even if both feet remain level with each other.
        var forged = restored
        let rootIndex = try XCTUnwrap(forged.layerIndex(reopenedRoot.id))
        forged.layers[rootIndex].anim.y.setKey(time:t0,value:reopenedRoot.anim.y.value(at:t0)+0.25,easing:.linear)
        XCTAssertThrowsError(try FilmFootstepFoley.plan(joined,brief:brief,seconds:9,in:forged))
    }

    func testPairedWalkingViewsMatchToesAtTheirOwnScale() throws {
        var p = Project(name:"双视角脚底定位")
        p.fps = 24
        p.duration = 2
        func rig(_ name:String,scale:Double,y:Double,mirror:Bool = false,in project:inout Project) -> DirectorStage.Rig {
            var group = Layer(name:name,kind:.group)
            for frame in 0..<48 {
                let time = project.frameClock.seconds(frame)
                group.anim.x.setKey(time:time,value:620+Double(frame)*1.2,easing:.linear)
                group.anim.y.setKey(time:time,value:y,easing:.linear)
            }
            let sx: Double = mirror ? -scale : scale
            group.anim.scaleX = Track(defaultValue:sx)
            group.anim.scaleY = Track(defaultValue:scale)
            group.anim.scaleX.setKey(time:0,value:sx)
            group.anim.scaleY.setKey(time:0,value:scale)
            let root = Bone(name:name+"躯干",head:Vec2(0,-120),length:30,tags:["director:drawn-root"])
            project.bones.append(root)
            let base = project.layers.count
            project.layers.append(group)
            var joints = [String:Int](), chains = [String:[Int]]()
            for (joint,x) in [("近腿",-18.0),("远腿",18.0)] {
                let upper = Bone(name:name+joint+"上",parentID:root.id,head:Vec2(x,0),length:55,restAngle:72)
                let lower = Bone(name:name+joint+"下",parentID:upper.id,head:Vec2(55,0),length:55,restAngle:36)
                let foot = Bone(name:name+joint+"鞋",parentID:lower.id,head:Vec2(55,0),length:14,restAngle:-108)
                var layer = DirectorStage.vector(name+joint,[VectorShape(fillHex:"#385B78",commands:Shapes.rect(
                    Rect(minX:x-7,minY:-120,maxX:x+15,maxY:-12)))],0)
                layer.parentID = group.id
                layer.boundBoneIDs = [upper.id,lower.id,foot.id]
                layer.bindingMode = .smooth
                joints[joint] = project.layers.count
                chains[joint] = Array(project.bones.count..<(project.bones.count+3))
                project.layers[base].childIDs.append(layer.id)
                project.layers.append(layer)
                project.bones += [upper,lower,foot]
            }
            return .init(base:base,joints:joints,scale:scale,shadow:base,drawnLimbs:chains)
        }
        let original = rig("侧面",scale:1,y:860,in:&p)
        let alternate = rig("正面",scale:0.9,y:854,in:&p)
        let unchanged = p
        XCTAssertFalse(try DirectorStage.matchTurnFeet(from:original,to:alternate,cut:0..<48,
                                                      stationaryFloor:869,in:&p))
        XCTAssertEqual(p.layers,unchanged.layers)
        XCTAssertEqual(p.bones,unchanged.bones)
        XCTAssertTrue(try DirectorStage.matchTurnFeet(from:original,to:alternate,cut:0..<48,in:&p))
        XCTAssertEqual(p.layers[original.base],unchanged.layers[original.base])
        XCTAssertEqual(p.layers[alternate.base].anim.x,unchanged.layers[alternate.base].anim.x)
        for frame in 0..<48 {
            let pose = Pose(project:p,time:p.frameClock.seconds(frame))
            for joint in ["近腿","远腿"] {
                let toes = try [original,alternate].map { view -> Vec2 in
                    let layerIndex = try XCTUnwrap(view.joints[joint])
                    let footIndex = try XCTUnwrap(view.drawnLimbs[joint]?.last)
                    let world = try XCTUnwrap(pose.layerTransform[p.layers[layerIndex].id])
                    return world.apply(pose.boneTail(p.bones[footIndex]))
                }
                XCTAssertLessThan(toes[0].distance(to:toes[1]),1e-4)
            }
        }

        var reflection = Project(name:"反向行走")
        reflection.fps = 24; reflection.duration = 2
        let walker = rig("镜像原稿",scale:0.9,y:854,mirror:true,in:&reflection)
        reflection.layers[walker.base].pivot = Vec2(2,10)
        for frame in 0..<48 {
            reflection.layers[walker.base].anim.x.setKey(time:reflection.frameClock.seconds(frame),
                                                          value:620-0.7*Double(frame),easing:.linear)
        }
        let reference = reflection
        XCTAssertTrue(try DirectorStage.lockDrawnWalk(walker,cut:0..<48,in:&reflection,shutter:true))
        XCTAssertEqual(reflection.layers[walker.base].anim.scaleX,reference.layers[walker.base].anim.scaleX)
        XCTAssertEqual(reflection.layers[walker.base].anim.x,reference.layers[walker.base].anim.x)
        let legIndex = try XCTUnwrap(walker.joints["近腿"])
        let footIndex = try XCTUnwrap(walker.drawnLimbs["近腿"]?.last)
        let first = Pose(project:reflection,time:0)
        let nearID = reflection.layers[legIndex].id
        let firstMatrix = try XCTUnwrap(first.layerTransform[nearID])
        let toe = firstMatrix.apply(first.boneTail(reflection.bones[footIndex]))
        for time in [1.0/24,8.5/24,18.0/24] {
            let pose = Pose(project:reflection,time:time)
            let matrix = try XCTUnwrap(pose.layerTransform[nearID])
            XCTAssertLessThan(matrix.apply(pose.boneTail(reflection.bones[footIndex])).distance(to:toe),1e-5)
        }
    }

    func testSpeakingRearTurnKeepsOnePropAndFollowsTheSameMouthClock() throws {
        let data = DrawnVoiceFixture.drawing(left:false)
        let decoder = JSONDecoder()
        let art = try decoder.decode(DirectorDrawing.Speaking.self,from:data).checked()
        func bindHand(_ parts:[DirectorPart]) -> [DirectorPart] {
            parts.map { part in
                part.joint == "近臂"
                    ? part.withLimb(.init(hinge:Vec2(-42,-233),tip:Vec2(-38,-164),end:Vec2(-39,-131)))
                    : part
            }
        }
        let original = bindHand(art.parts)
        var json = try XCTUnwrap(JSONSerialization.jsonObject(with:data) as? [String:Any])
        var pieces = try XCTUnwrap(json["pieces"] as? [[String:Any]])
        let index = try XCTUnwrap(pieces.firstIndex(where:{ $0["part"] as? String == "头" }))
        var paths = try XCTUnwrap(pieces[index]["paths"] as? [String])
        for i in 2..<8 {
            var tokens = paths[i].split(separator:" ").map(String.init)
            var x = true
            for j in 1..<tokens.count {
                guard let value = Int(tokens[j]) else { continue }
                if x { tokens[j] = String(value*9/10) }
                x.toggle()
            }
            paths[i] = tokens.joined(separator:" ")
        }
        pieces[index]["paths"] = paths
        json["pieces"] = pieces
        let rear = try bindHand(decoder.decode(DirectorDrawing.self,from:JSONSerialization.data(withJSONObject:json)).parts())
        let view = DirectorBoard.ActorView(actor:0,angle:.back)
        let board = DirectorBoard(title:"转身",setting:"灯塔湾",cast:[.init(name:"林舟",design:"蓝色外衣")],
            shots:[
                .init(beat:"等待",lens:"全景",moves:["静候"],end:[34],weight:1,prop:"book",carry:0),
                .init(beat:"转向背面",lens:"全景",moves:["静候"],end:[34],weight:1,prop:"book",carry:0,
                      actorView:view,turnIntoView:true),
                .init(beat:"结束",lens:"全景",moves:["静候"],end:[34],weight:1)
            ])
        var p = try DirectorStage.compile(board,brief:"连续转身，背面镜头",seconds:9,sources:[.drawing(original)],
                                          original:Project(),includeScenery:false,actorAngles:[view:rear])
        let sample = p.layers.filter { $0.tags.contains("turn:surface") }
        XCTAssertFalse(sample.isEmpty)
        XCTAssertTrue(sample.allSatisfy(\.hasPointKeys))
        let actor = try XCTUnwrap(p.layers.first(where:{ $0.name == "林舟 · 头" }))
        let next = try XCTUnwrap(p.layers.first(where:{ $0.name == "林舟 · 背面 · 头" }))
        let cuts = board.cuts(9), cut = cuts[1]
        let prop = try XCTUnwrap(p.layers.first(where:{ $0.tags.contains("film-prop:book") }))
        XCTAssertEqual(p.layers.filter { $0.tags.contains("film-prop:book") }.count,1)
        for frame in (cut.lowerBound+3)..<(cut.lowerBound+21) {
            let time = p.frameClock.seconds(frame)
            let pose = Pose(project:p,time:time)
            let hand = try XCTUnwrap(DirectorStage.turnMarker("director:turn-grip",in:sample,pose:pose)?.first)
            XCTAssertEqual(prop.anim.x.value(at:time),hand.x,accuracy:0.0001)
            XCTAssertEqual(prop.anim.y.value(at:time),hand.y,accuracy:0.0001)
        }
        for (frame,selection) in [(cut.lowerBound,0),(cut.lowerBound+10,1),(cut.lowerBound+21,2)] {
            let time = p.frameClock.seconds(frame)
            p.camera.exposureFrameTime = time
            let pose = Pose(project:p,time:time-0.1/24)
            XCTAssertEqual(pose.isVisible(actor),selection == 0)
            XCTAssertEqual(sample.contains(where:pose.isVisible),selection == 1)
            XCTAssertEqual(pose.isVisible(next),selection == 2)
        }
        p.camera.exposureFrameTime = nil
        let bridge = DirectorBoard.actorTurnSpan(cut)
        let propRays = try DirectorStage.turnExposureSamples(bridge,in:p)
        XCTAssertLessThan(try XCTUnwrap(propRays.first?.time),p.frameClock.seconds(bridge.lowerBound))
        for ray in propRays {
            let pose = ray.pose(in:p)
            let hand = try XCTUnwrap(DirectorStage.turnMarker("director:turn-grip",in:sample,pose:pose)?.first)
            XCTAssertEqual(prop.anim.x.value(at:ray.time),hand.x,accuracy:1e-5)
            XCTAssertEqual(prop.anim.y.value(at:ray.time),hand.y,accuracy:1e-5)
        }
        let targetArm = try XCTUnwrap(p.layers.first {
            $0.parentID == next.parentID && $0.name.hasSuffix(" · 近臂")
        })
        for ray in try DirectorStage.turnExposureSamples(bridge.upperBound..<(bridge.upperBound+1),in:p) {
            let hand = try XCTUnwrap(FilmPropFoley.Grip.layer(targetArm.id).point(in:p,pose:ray.pose(in:p)))
            XCTAssertEqual(prop.anim.x.value(at:ray.time),hand.x,accuracy:1e-5)
            XCTAssertEqual(prop.anim.y.value(at:ray.time),hand.y,accuracy:1e-5)
        }
        let speaker = try FilmAgentStory.prepareSpeaker("林舟",drawnMouths:art.poses,in:&p)
        let sourceLevels = (0..<cut.count).map { frame in
            frame < 5 ? 0 : frame == 6 ? 4 : frame.isMultiple(of:3) ? 1 : 3
        }
        let levels = try FilmAgentStory.exposures(sourceLevels,target:speaker,generated:true,in:&p)
        try FilmAgentStory.applySpeech(levels,target:speaker,startFrame:cut.lowerBound,to:&p)
        var coverage = FilmDialogueOverlap.Coverage()
        try DirectorStage.attachRearTurnMouths([0:speaker],board:board,cuts:cuts,in:&p,coverage:&coverage)
        let spans = try XCTUnwrap(coverage.rearTurns[speaker]?.first)
        let clock = p.frameClock
        let mouth = try XCTUnwrap(p.layer(spans.mouth))
        XCTAssertEqual(mouth.childIDs.count,5)
        let front = try XCTUnwrap(p.layer(speaker))
        let rounded = try XCTUnwrap(p.layer(try XCTUnwrap(front.childIDs.last)))
        XCTAssertTrue(rounded.tags.contains("film-rounded-vowel"))
        XCTAssertFalse(rounded.boundBoneIDs.isEmpty)
        for f in spans.visible {
            let t = clock.seconds(f), pose = Pose(project:p,time:t)
            XCTAssertEqual(mouth.anim.switchIndex.value(at:t),front.anim.switchIndex.value(at:t))
            XCTAssertTrue(try XCTUnwrap(pose.activeSwitchChild(mouth)).visible)
            XCTAssertTrue(pose.isVisible(try XCTUnwrap(pose.activeSwitchChild(mouth))))
        }
        let origin = Pose(project:p,time:clock.seconds(spans.visible.lowerBound))
        func basis(_ triangle:[Vec2]) -> AffineTransform {
            let x = triangle[1]-triangle[0], y = triangle[2]-triangle[0]
            return .init(a:x.x,b:x.y,c:y.x,d:y.y,tx:triangle[0].x,ty:triangle[0].y)
        }
        let rest = basis(try XCTUnwrap(DirectorStage.turnMarker("director:turn-face",in:sample,pose:origin))).inverted
        for ray in try DirectorStage.turnExposureSamples(spans.visible,in:p) {
            let pose = ray.pose(in:p)
            let chosen = try XCTUnwrap(pose.activeSwitchChild(mouth))
            XCTAssertTrue(pose.isVisible(chosen))
            let index = try XCTUnwrap(mouth.childIDs.firstIndex(of:chosen.id))
            let sourceCel = try XCTUnwrap(p.layer(front.childIDs[index]))
            let ink = try XCTUnwrap(VectorPointPose(layer:sourceCel,pose:origin))
            let sourcePoint = try XCTUnwrap(PointEditing.points(in:ink.canvas).first?.position)
            let target = basis(try XCTUnwrap(DirectorStage.turnMarker("director:turn-face",in:sample,pose:pose)))
            let drawn = try XCTUnwrap(VectorPointPose(layer:chosen,pose:pose))
            let point = try XCTUnwrap(PointEditing.points(in:drawn.canvas).first?.position)
            XCTAssertLessThan(point.distance(to:(target*rest).apply(sourcePoint)),1e-5)
        }
        for ray in try DirectorStage.turnExposureSamples(spans.away.lowerBound..<(spans.away.lowerBound+1),in:p) {
            let pose = ray.pose(in:p)
            XCTAssertFalse(pose.isVisible(try XCTUnwrap(pose.activeSwitchChild(mouth))))
        }
        let away = Pose(project:p,time:clock.seconds(spans.away.lowerBound))
        XCTAssertFalse(away.isVisible(try XCTUnwrap(away.activeSwitchChild(mouth))))
        _ = try FilmAgentStory.frameSpeech([.init(target:speaker,frame:cut.lowerBound,levels:levels)],
            cuts:cuts.map(\.lowerBound)+[cuts.last!.upperBound],overlap:coverage,in:&p)
        var implicitGrip = board
        implicitGrip.shots[1].prop = nil
        implicitGrip.shots[1].carry = nil
        XCTAssertTrue(implicitGrip.needsTurnPalm(0))
        let continued = try DirectorStage.compile(implicitGrip,brief:"连续转身，背面镜头",seconds:9,
            sources:[.drawing(original)],original:Project(),includeScenery:false,actorAngles:[view:rear])
        let retained = try XCTUnwrap(continued.layers.first(where: { $0.tags.contains("film-prop:book") }))
        XCTAssertTrue(retained.tags.contains("director:prop-turn:"+String(cut.lowerBound+3)))
        implicitGrip.shots[1].turnIntoView = nil
        XCTAssertTrue(implicitGrip.anglePalmViews.contains(view))
        XCTAssertFalse(implicitGrip.needsTurnPalm(0))
        let cutOnly = try DirectorStage.compile(implicitGrip,brief:"拍背面镜头",seconds:9,
            sources:[.drawing(original)],original:Project(),includeScenery:false,actorAngles:[view:rear])
        let propAtCut = try XCTUnwrap(cutOnly.layers.first { $0.tags.contains("film-prop:book") })
        let rearArm = try XCTUnwrap(cutOnly.layers.first { $0.name == "林舟 · 背面 · 近臂" })
        XCTAssertTrue(propAtCut.tags.contains("director:prop-angle:"+String(cut.lowerBound)))
        for frame in cut {
            let time = clock.seconds(frame)
            let pose = Pose(project:cutOnly,time:time)
            let grip = try XCTUnwrap(FilmPropFoley.Grip.layer(rearArm.id).point(in:cutOnly,pose:pose))
            XCTAssertEqual(propAtCut.anim.x.value(at:time),grip.x,accuracy:0.0001)
            XCTAssertEqual(propAtCut.anim.y.value(at:time),grip.y,accuracy:0.0001)
        }
        let audit = try FilmPerformanceAudit.inspect(implicitGrip,cuts:cuts,project:cutOnly)
        XCTAssertTrue(audit[1].contacts.contains { $0.prop == propAtCut.id && $0.palm.layer == rearArm.id })
    }

    private func fingerDrawing(_ edit:(inout [[Int]],inout [String])->Void = { _,_ in }) throws -> [DirectorPart] {
        let data = DrawnVoiceFixture.drawing(left:false)
        var object = try XCTUnwrap(JSONSerialization.jsonObject(with:data) as? [String:Any])
        var pieces = try XCTUnwrap(object["pieces"] as? [[String:Any]])
        let arm = try XCTUnwrap(pieces.firstIndex { $0["part"] as? String == "近臂" })
        var paths = ["225377 M -16 -310 L 16 -310 L 16 -126 L -16 -126 Z",
                     "EDA26E M -15 -135 L 15 -135 L 15 -104 L -15 -104 Z"]
        var rows = [[Int]]()
        for (i,length) in [10,16,19,17,14].enumerated() {
            let x = -12+6*i,y = -108+length
            rows.append([paths.count,1,x,-108,x,y])
            paths.append("EDA26E M \(x-2) -110 L \(x+2) -110 L \(x+2) \(y-1) L \(x) \(y) L \(x-2) \(y-1) Z")
        }
        edit(&rows,&paths)
        pieces[arm] = ["part":"近臂","x":0,"y":-300,"limb":[0,-211,0,-130,0,-108],"paths":paths,"fingers":rows]
        object["pieces"] = pieces
        let updated = try JSONSerialization.data(withJSONObject:object)
        return try JSONDecoder().decode(DirectorDrawing.self,from:updated).parts()
    }

    func testRefinedOpenHandRejectsCrossingAndHollowFingerBodies() throws {
        func hand(_ parts:[DirectorPart]) throws -> DirectorPart {
            try XCTUnwrap(parts.first { $0.joint=="近臂" })
        }
        let valid=try hand(fingerDrawing())
        try DirectorDrawing.requireOpenHand(valid)
        try DirectorDrawing.requireOpenHand(valid.lookingLeft())
        let gap=try hand(fingerDrawing { _,paths in
            paths[3]="EDA26E M -8 -110 L -4 -110 L -4 -103 L -7 -103 L -7 -100 L -4 -100 L -4 -92 L -8 -92 Z"
        })
        let crossed=try hand(fingerDrawing { rows,paths in
            rows[1][4]=0
            rows[2][4] = -6
            paths[3]="EDA26E M -8 -110 L -4 -110 L 2 -92 L -2 -92 Z"
            paths[4]="EDA26E M -2 -110 L 2 -110 L -4 -89 L -8 -89 Z"
        })
        let wrongOrder=try hand(fingerDrawing { rows,_ in rows.swapAt(1,2) })
        let detached=try hand(fingerDrawing { _,paths in
            // The wrist and the five roots are individually painted, but
            // the palm stops six units short of the wrist support.
            paths[1]="EDA26E M -15 -120 L 15 -120 L 15 -104 L -15 -104 Z"
        })
        let webbed=try hand(fingerDrawing { _,paths in
            // Centre lines still have valid spacing and endpoints.
            paths.append("EDA26E M -10 -109 L 15 -109 L 15 -88 L -10 -88 Z")
        })
        for arm in [gap,crossed,wrongOrder,detached,webbed] {
            XCTAssertEqual(arm.fingers?.count,5,"The original endpoint and binding checks alone still pass")
            XCTAssertThrowsError(try DirectorDrawing.requireOpenHand(arm))
            XCTAssertThrowsError(try DirectorDrawing.requireOpenHand(arm.lookingLeft()))
        }
        let missing=DirectorDrawing.Piece(part:"近臂",x:0,y:-300,paths:[],fingers:[[1,1,0,0,0,1]])
        XCTAssertThrowsError(try DirectorDrawing.requireHandDeclarations([missing],in:[valid]))
        XCTAssertNoThrow(try DirectorDrawing.requireHandDeclarations([],in:[valid]))
    }

    func testFingerCoverageMirrorAndFallback() throws {
        let parts = try fingerDrawing()
        let arm = try XCTUnwrap(parts.first { $0.joint == "近臂" })
        let digits = try XCTUnwrap(arm.fingers),palm = try XCTUnwrap(arm.limb?.end)
        XCTAssertEqual(digits.count,5)
        let other = try XCTUnwrap(arm.lookingLeft().fingers)
        XCTAssertEqual(arm.lookingLeft().lookingLeft().fingers,digits)
        XCTAssertEqual(try JSONDecoder().decode(DirectorPart.self,from:JSONEncoder().encode(arm)).fingers,digits)
        for (i,d) in digits.enumerated() {
            let bent = DirectorStage.fingerPoint(d.tip,index:i,digits:digits,palm:palm,pose:.grip)
            let mirror = DirectorStage.fingerPoint(other[i].tip,index:i,digits:other,palm:palm,pose:.grip)
            XCTAssertEqual(mirror.x,-bent.x,accuracy:1e-8)
            XCTAssertEqual(mirror.y,bent.y,accuracy:1e-8)
            XCTAssertLessThan(bent.y,d.tip.y)
            XCTAssertEqual(DirectorStage.fingerPoint(d.base,index:i,digits:digits,palm:palm,pose:.grip),d.base)
            let dry = DirectorStage.fingerPoint(d.tip,index:i,digits:digits,palm:palm,pose:.init(curl:0.82))
            XCTAssertLessThan(bent.distance(to:d.base),dry.distance(to:d.base))
        }
        let missing = try fingerDrawing { rows,_ in rows.removeLast() }
        let duplicate = try fingerDrawing { rows,_ in rows[1] = rows[0] }
        let overflow = try fingerDrawing { rows,_ in rows[1][0] = Int.max }
        let shifted = try fingerDrawing { _,paths in paths.insert("invalid",at:0) }
        let gap = try fingerDrawing { _,paths in
            paths[1] = "EDA26E M -15 -135 L 15 -135 L 15 -104 L 8 -104 L 8 -123 L -15 -123 Z"
        }
        for invalid in [missing,duplicate,overflow,shifted,gap] {
            let fallback = try XCTUnwrap(invalid.first { $0.joint == "近臂" })
            XCTAssertNil(fallback.fingers)
            XCTAssertEqual(fallback.limb?.end,palm)
            XCTAssertThrowsError(try DirectorPart.preserveFingers(DirectorPart.fingerArms(parts),in:invalid))
        }
    }

    func testFingerAnimationSurvivesSaveWithoutMovingSleeveOrPalm() throws {
        let parts = try fingerDrawing()
        let partner = try JSONDecoder().decode(DirectorDrawing.self,from:DrawnVoiceFixture.drawing(left:true)).parts()
        let p = try DirectorStage.compile(Self.board,brief:"灯塔湾",seconds:12,
            sources:[.drawing(parts),.drawing(partner)],original:Project(),includeScenery:false)
        let saved = try ProjectFile.decode(JSONEncoder().encode(p))
        let arms = saved.layers.filter { $0.tags.contains(DirectorStage.fingerTag) }
        XCTAssertEqual(arms.count,1)
        let layer = try XCTUnwrap(arms.first)
        let art = try XCTUnwrap(layer.art),track = try XCTUnwrap(layer.pointAnimation)
        try track.validate(for:art)
        XCTAssertEqual(layer.boundBoneIDs.count,3)
        for (index,shape) in art.shapes.enumerated() {
            if index < 2 { XCTAssertNil(shape.pointRig) }
            else { XCTAssertEqual(shape.pointRig,Array(repeating:2,count:shape.commands.count)) }
        }
        let points = PointEditing.points(in:art)
        let rest = points.map(\.position)
        XCTAssertTrue(track.keys.contains { $0.positions != rest })
        for key in track.keys {
            for j in points.indices where points[j].ref.shape < 2 {
                XCTAssertEqual(key.positions[j],rest[j])
            }
        }
        for cut in Self.board.cuts(12) {
            let last = try XCTUnwrap(track.key(at:saved.frameClock.seconds(cut.upperBound-1)))
            XCTAssertTrue(last.hold)
            XCTAssertEqual(last.positions,rest)
        }
    }

    func testHandClocksForTransferFlightCarryAndMiss() throws {
        var shot = Self.board.shots[0]
        shot.carry = 0
        shot.handoff = .give
        let cut = 17..<65
        func pose(_ actor:Int,_ frame:Int,_ held:Bool = false) -> DirectorStage.HandPose {
            DirectorStage.handPose(shot,actor:actor,near:true,cut:cut,frame:frame,holding:held)
        }
        for frame in [40,41] {
            XCTAssertEqual(pose(0,frame),.grip)
            XCTAssertEqual(pose(1,frame),.grip)
        }
        XCTAssertEqual(pose(0,64),.init())
        XCTAssertEqual(pose(1,64),.grip)
        shot.handoff = .withdraw
        for f in cut {
            XCTAssertEqual(pose(0,f),.grip)
            XCTAssertEqual(pose(1,f).pressure,0)
        }
        shot.handoff = nil
        shot.carry = nil
        XCTAssertEqual(pose(1,17,true),.grip)
        shot.moves = ["抛出","接住"]
        let flight = DirectorStage.flightFrames(cut)
        XCTAssertEqual(flight.release,27)
        XCTAssertEqual(flight.arrival,54)
        XCTAssertEqual(pose(0,24),.grip)
        for frame in flight.release...flight.arrival {
            XCTAssertEqual(pose(0,frame),.init())
            XCTAssertEqual(pose(1,frame,true),.init())
        }
        XCTAssertEqual(pose(1,57),.grip)
        shot.moves = ["共同搬运","共同搬运"]
        for frame in [17,64] {
            XCTAssertEqual(DirectorStage.handPose(shot,actor:0,near:true,cut:cut,frame:frame,
                                                holding:false,carryPhase:0.5),.grip)
        }
        shot.moves = ["挥手","静候"]
        shot.gestureTiming = [.init(actor:0,start:30,end:70,strength:60)]
        XCTAssertEqual(pose(0,24).spread,0)
        XCTAssertEqual(pose(0,41).spread,0.6,accuracy:1e-8)
        XCTAssertEqual(pose(0,60).spread,0)
        shot.gestureTiming = nil
        shot.moves = ["反击","闪避"]
        shot.duel = .init(counter:true)
        for beat in shot.duelBeats(cut) {
            XCTAssertEqual(pose(beat.actor,beat.peak).curl,1)
            XCTAssertEqual(pose(beat.actor,beat.peak).pressure,0)
        }
    }

    private func emotionalDrawing() throws -> [String:Any] {
        var json=try XCTUnwrap(JSONSerialization.jsonObject(with:DrawnVoiceFixture.drawing(left:false,guide:[2,1])) as? [String:Any])
        var pieces=try XCTUnwrap(json["pieces"] as? [[String:Any]])
        let index=try XCTUnwrap(pieces.firstIndex { $0["part"] as? String=="头" })
        var paths=try XCTUnwrap(pieces[index]["paths"] as? [String])
        paths.removeLast(5)
        json["jawInk"]=[paths.count]
        paths+=["EDA26E M 0 -468 L 108 -468 L 108 -325 Q 66 -319 0 -325 Z",
                "FFF5DF M 37 -439 L 81 -439 L 81 -417 L 37 -417 Z",
                "15283B M 51 -434 L 63 -434 L 63 -422 L 51 -422 Z",
                "372031 M 33 -456 L 85 -456 L 85 -452 L 33 -452 Z"]
        pieces[index]["paths"]=paths
        json["pieces"]=pieces
        json["pupilInk"]=1
        json["expressionInk"]=[
            "cheek":"BB7056 M 16 -373 Q 21 -381 32 -381 Q 21 -377 16 -373 Z",
            "nostril":"763D30 M 90 -400 Q 96 -404 100 -400 Q 94 -401 90 -400 Z",
            "chin":"AA624B M 56 -335 Q 65 -332 76 -335 Q 65 -329 56 -335 Z",
            "tear":"FFFFED M 44 -409 Q 50 -406 55 -409 Q 50 -404 44 -409 Z",
            "unrelated":"FFFFED M 0 -409 L 5 -404 L 0 -398 Z"]
        return json
    }

    func testEmotionalInkFollowsSpeechAndKeepsTheHeadRegistered() throws {
        let json=try emotionalDrawing()
        let actor=try JSONDecoder().decode(DirectorDrawing.Speaking.self,from:JSONSerialization.data(withJSONObject:json)).checked()
        let raw=try XCTUnwrap(actor.guide)
        let guide=try JSONDecoder().decode(DirectorDrawing.Speaking.Guide.self,from:JSONEncoder().encode(raw))
        XCTAssertEqual(guide.accents?.count,4)
        XCTAssertTrue(guide.validAccents)
        let mirrored=guide.transformed(by:.scale(-1,1))
        let reflected=try XCTUnwrap(mirrored.accents?["chin"])
        XCTAssertEqual(VectorArt(shapes:[reflected.shape]).bounds.center.x,-66,accuracy:1e-6)
        var board=Self.board
        board.shots[1].faceBeat = .init(actor:0,mood:"担心",settle:"开心",peak:32,blink:true,detail:"含泪")
        let cuts=board.cuts(12),cut=cuts[1]
        let phrase=try XCTUnwrap(FilmAgentStory.FacePhrase(actor:0,shot:board.shots[1],cut:cut,cue:""))
        func staged(_ hint:DirectorDrawing.Speaking.Guide,refined:Bool) throws -> (Project,UUID) {
            var p=Project()
            p.fps=24
            p.duration=12
            _=try DirectorStage.install(.drawing(actor.parts),name:"林舟",index:0,original:Project(),into:&p)
            let mouth=try FilmAgentStory.prepareSpeaker("林舟",drawnMouths:actor.poses,in:&p)
            _=try FilmAgentStory.performDrawing(mouth,for:0,name:"林舟",guide:hint,cuts:cuts,slots:[],
                roles:[:],shots:board.shots,refined:refined,in:&p)
            return (p,mouth)
        }
        var (p,mouth)=try staged(guide,refined:true)
        let clock=p.frameClock
        let tap=cut.lowerBound+5
        let levels=[0,1,3,2,0]
        try FilmAgentStory.applySpeech(levels,target:mouth,startFrame:tap-2,to:&p)
        let before=try XCTUnwrap(p.layers.first { $0.tags.contains("film-accent-chin") })
        let switchTrack=try XCTUnwrap(p.layer(mouth)).anim.switchIndex
        FilmAgentStory.followSpeech(levels,target:mouth,startFrame:tap-2,in:&p)
        let saved=try ProjectFile.decode(JSONEncoder().encode(p))
        let owner=try XCTUnwrap(saved.layer(mouth))
        XCTAssertEqual(owner.anim.switchIndex,switchTrack)
        let face=try XCTUnwrap(saved.layer(owner.parentID))
        let head=try XCTUnwrap(saved.layer(face.childIDs.first))
        XCTAssertEqual(face.childIDs.last,mouth)
        XCTAssertFalse(saved.layers.contains { $0.tags.contains("film-accent-drop") })
        for kind in ["cheek","nostril","chin","tear"] {
            let layer=try XCTUnwrap(saved.layers.first { $0.tags.contains("film-accent-"+kind) })
            XCTAssertEqual(layer.parentID,face.id)
            XCTAssertEqual(layer.boundBoneIDs,head.boundBoneIDs)
            XCTAssertGreaterThan(layer.anim.opacity.value(at:clock.seconds(phrase.peak)),0)
            for boundary in [cut.lowerBound-1,cut.lowerBound,cut.upperBound-1,cut.upperBound] {
                XCTAssertEqual(layer.anim.opacity.value(at:clock.seconds(boundary)),0,accuracy:1e-7)
            }
            if kind=="tear" {
                let blink=try XCTUnwrap(phrase.blinkFrame)
                XCTAssertEqual(layer.anim.opacity.value(at:clock.seconds(blink)),0,accuracy:1e-7)
                XCTAssertEqual(layer.anim.opacity.value(at:clock.seconds(phrase.settle)),0,accuracy:1e-7)
            }
            if kind=="chin" {
                XCTAssertGreaterThan(layer.anim.y.value(at:clock.seconds(tap)),before.anim.y.value(at:clock.seconds(tap)))
                XCTAssertEqual(layer.anim.y.value(at:clock.seconds(tap+2)),before.anim.y.value(at:clock.seconds(tap+2)))
            }
        }
        var broken=guide
        broken.accents?["cheek"]=guide.accents?["chin"]
        let (partial,_)=try staged(broken,refined:true)
        XCTAssertFalse(partial.layers.contains { $0.tags.contains("film-accent-cheek") })
        XCTAssertTrue(partial.layers.contains { $0.tags.contains("film-accent-chin") })
        let (legacy,_)=try staged(guide,refined:false)
        XCTAssertFalse(legacy.layers.contains { $0.tags.contains("film-accent-chin") })
    }

    func testSpeechPeakRejectsNoiseClosuresAndFlatDelivery() throws {
        let levels=Array(repeating:2,count:24)
        var rms=Array(repeating:0.04,count:24)
        XCTAssertNil(FilmAgentStory.speechPeak(levels,rms:rms))
        rms[9]=0.5
        XCTAssertNil(FilmAgentStory.speechPeak(levels,rms:rms))
        rms[8]=0.27
        rms[10]=0.32
        let peak=try XCTUnwrap(FilmAgentStory.speechPeak(levels,rms:rms))
        XCTAssertEqual(peak.frame,9)
        XCTAssertGreaterThan(peak.gain,0.5)
        XCTAssertLessThanOrEqual(peak.gain,1)
        XCTAssertNil(FilmAgentStory.speechPeak(Array(repeating:0,count:24),rms:rms))
        XCTAssertNil(FilmAgentStory.speechPeak(levels,rms:Array(rms.dropLast())))
        rms[3] = .nan
        XCTAssertNil(FilmAgentStory.speechPeak(levels,rms:rms))
    }

    func testNeutralVoiceAccentsEyesAndEasesLipsAfterReopen() throws {
        let json=try emotionalDrawing()
        let actor=try JSONDecoder().decode(DirectorDrawing.Speaking.self,from:JSONSerialization.data(withJSONObject:json)).checked()
        let cuts=Self.board.cuts(12),cut=cuts[3],start=cut.lowerBound
        let line=FilmAgentStory.VoicePlan.Slot(frames:cut,actor:"林舟",text:"我就在这里",acting:"")
        var p=Project()
        p.fps=24
        p.duration=12
        _=try DirectorStage.install(.drawing(actor.parts),name:"林舟",index:0,original:Project(),into:&p)
        let mouth=try FilmAgentStory.prepareSpeaker("林舟",drawnMouths:actor.poses,in:&p)
        _=try FilmAgentStory.performDrawing(mouth,for:0,name:"林舟",guide:actor.guide,cuts:cuts,
            slots:[line],roles:[0:0],shots:Self.board.shots,refined:true,in:&p)
        let levels=try FilmAgentStory.exposures([0,2,2,4,2,3,3,0,2,2,3,2,2,2,1,1,0,0,0,0],
                                                target:mouth,generated:true,in:&p)
        var rms=Array(repeating:0.04,count:levels.count)
        rms[9]=0.31
        rms[10]=0.48
        rms[11]=0.30
        try FilmAgentStory.applySpeech(levels,target:mouth,startFrame:start,active:0..<16,to:&p)
        let owner=try XCTUnwrap(p.layer(mouth))
        let eye=try XCTUnwrap(p.layers.first { $0.tags.contains("film-eyes") })
        let brow=try XCTUnwrap(p.layers.first { $0.tags.contains("film-brow") })
        let closed=try XCTUnwrap(FilmAgentStory.FacePhrase(actor:0,shot:Self.board.shots[3],cut:cut,cue:"闭眼"))
        XCTAssertFalse(FilmAgentStory.accentSpeech(levels,rms:rms,target:mouth,cut:cut,phrase:closed,in:&p))
        XCTAssertEqual(try XCTUnwrap(p.layer(eye.id)).anim.scaleY,eye.anim.scaleY)
        FilmAgentStory.shapeSpeechTransitions(levels,target:mouth,startFrame:start,active:0..<16,in:&p)
        XCTAssertTrue(FilmAgentStory.accentSpeech(levels,rms:rms,target:mouth,cut:cut,phrase:nil,in:&p))
        let saved=try ProjectFile.decode(JSONEncoder().encode(p))
        let lid=try XCTUnwrap(saved.layer(eye.id)),lift=try XCTUnwrap(saved.layer(brow.id))
        let open=try XCTUnwrap(saved.layer(owner.childIDs[2]))
        let wide=try XCTUnwrap(saved.layer(owner.childIDs[3]))
        func time(_ offset:Int) -> Double { saved.frameClock.seconds(start+offset) }
        XCTAssertEqual(try XCTUnwrap(saved.layer(mouth)).anim.switchIndex,owner.anim.switchIndex)
        XCTAssertEqual(lid.pointAnimation,eye.pointAnimation)
        XCTAssertEqual(lift.anim.rotation,brow.anim.rotation)
        XCTAssertLessThan(lift.anim.y.value(at:time(9)),lift.anim.y.value(at:time(10)))
        XCTAssertLessThan(lid.anim.scaleY.value(at:time(10)),lid.anim.scaleY.value(at:time(9)))
        XCTAssertEqual(open.anim.scaleX.value(at:time(2)),0.82,accuracy:1e-8)
        XCTAssertEqual(wide.anim.scaleY.value(at:time(6)),0.84,accuracy:1e-8)
        for f in -1...cut.count where !(7...13).contains(f) {
            XCTAssertEqual(lid.anim.scaleY.value(at:time(f)),eye.anim.scaleY.value(at:time(f)),accuracy:1e-8)
            XCTAssertEqual(lift.anim.y.value(at:time(f)),brow.anim.y.value(at:time(f)),accuracy:1e-8)
        }
    }

    func testJawMeshFollowsNeutralSpeechAndPreservesHairKeys() throws {
        var json=try emotionalDrawing()
        func decode() throws -> DirectorDrawing.Speaking {
            try JSONDecoder().decode(DirectorDrawing.Speaking.self,from:JSONSerialization.data(withJSONObject:json))
        }
        let actor=try decode().checked()
        let guide=try XCTUnwrap(actor.guide)
        let slot=try XCTUnwrap(guide.jawInk?.first)
        let cuts=Self.board.cuts(12),cut=cuts[1]
        let line=FilmAgentStory.VoicePlan.Slot(frames:cut,actor:"林舟",text:"你回来了",acting:"")
        var p=Project()
        p.fps=24
        p.duration=12
        let rig=try DirectorStage.install(.drawing(actor.parts),name:"林舟",index:0,original:Project(),into:&p)
        let h=try XCTUnwrap(rig.joints["头"])
        let full=try XCTUnwrap(p.layers[h].art)
        let rest=PointEditing.points(in:full).map(\.position)
        let clock=p.frameClock
        var hair=VectorPointAnimation(art:full)
        let tap=cut.lowerBound+6
        for f in [cut.lowerBound,tap,cut.upperBound-1] {
            var positions=rest
            if f==tap { positions[0]=positions[0]+Vec2(2,0) }
            hair.keys.append(.init(time:clock.seconds(f),positions:positions,easing:.linear,hold:f==cut.upperBound-1))
        }
        p.layers[h].pointAnimation=hair
        p.layers[h].tags.append(DirectorStage.hairTag)
        let mouth=try FilmAgentStory.prepareSpeaker("林舟",drawnMouths:actor.poses,in:&p)
        _=try FilmAgentStory.performDrawing(mouth,for:0,name:"林舟",guide:guide,cuts:cuts,
            slots:[line],roles:[0:0],shots:Self.board.shots,refined:true,in:&p)
        let ink=try XCTUnwrap(p.layers[h].art)
        let refs=PointEditing.points(in:ink)
        XCTAssertTrue(p.layers[h].tags.contains("film-jaw-mesh"))
        XCTAssertFalse(p.layers.contains { $0.tags.contains("film-accent-chin") })
        let levels=[0,1,3,2,0]
        try FilmAgentStory.applySpeech(levels,target:mouth,startFrame:tap-2,to:&p)
        let control=try XCTUnwrap(p.layer(mouth)).anim.switchIndex
        FilmAgentStory.followSpeech(levels,target:mouth,startFrame:tap-2,guide:guide,withAccent:false,in:&p)
        let saved=try ProjectFile.decode(JSONEncoder().encode(p))
        let head=try XCTUnwrap(saved.layer(p.layers[h].id))
        let track=try XCTUnwrap(head.pointAnimation)
        try track.validate(for:ink)
        XCTAssertEqual(try XCTUnwrap(saved.layer(mouth)).anim.switchIndex,control)
        XCTAssertEqual(head.art,ink)
        XCTAssertEqual(head.boundBoneIDs,p.layers[h].boundBoneIDs)
        let moved=try XCTUnwrap(track.positions(at:clock.seconds(tap)))
        XCTAssertTrue(refs.indices.contains { refs[$0].ref.shape==slot && moved[$0].y>rest[$0].y+1 })
        for f in cut {
            let time=clock.seconds(f)
            let pose=try XCTUnwrap(track.positions(at:time)),baseline=try XCTUnwrap(hair.positions(at:time))
            for i in refs.indices {
                XCTAssertEqual(pose[i].x,baseline[i].x,accuracy:1e-7)
                if refs[i].ref.shape != slot || abs(f-tap)>=2 || rest[i].y < -380 {
                    XCTAssertEqual(pose[i].y,baseline[i].y,accuracy:1e-7)
                }
            }
        }
        for bad in [[slot,slot],[-1],[Int.max],[slot+1]] {
            json["jawInk"]=bad
            XCTAssertNil(try decode().checked().guide?.jawInk)
        }
        XCTAssertFalse(DirectorDrawing.jawSupport([0],art:ink,eye:Rect(minX:36,minY:-440,maxX:82,maxY:-416),
                                                  lip:Rect(minX:43,minY:-388,maxX:90,maxY:-339)))
    }

    func testFallingTearAndStrainStayOnTheAuthoredShot() throws {
        var json=try emotionalDrawing()
        var accents=try XCTUnwrap(json["expressionInk"] as? [String:String])
        accents["strain"]="773922 M 16 -374 L 22 -381 L 31 -380 L 22 -378 Z"
        json["expressionInk"]=accents
        let actor=try JSONDecoder().decode(DirectorDrawing.Speaking.self,from:JSONSerialization.data(withJSONObject:json)).checked()
        var board=Self.board
        board.shots[1].faceBeat = .init(actor:0,mood:"担心",peak:32,blink:true,detail:"落泪")
        board.shots[3].faceBeat = .init(actor:0,mood:"生气",peak:32,detail:"爆发")
        let cuts=board.cuts(12)
        var p=Project()
        p.fps=24
        p.duration=12
        _=try DirectorStage.install(.drawing(actor.parts),name:"林舟",index:0,original:Project(),into:&p)
        let mouth=try FilmAgentStory.prepareSpeaker("林舟",drawnMouths:actor.poses,in:&p)
        _=try FilmAgentStory.performDrawing(mouth,for:0,name:"林舟",guide:actor.guide,cuts:cuts,slots:[],
            roles:[:],shots:board.shots,refined:true,in:&p)
        let saved=try ProjectFile.decode(JSONEncoder().encode(p))
        func mark(_ tag:String) throws -> Layer {
            try XCTUnwrap(saved.layers.first { $0.tags.contains("film-accent-"+tag) })
        }
        let drop=try mark("drop"),tear=try mark("tear"),strain=try mark("strain"),cheek=try mark("cheek")
        XCTAssertEqual(drop.boundBoneIDs,tear.boundBoneIDs)
        let cry=try XCTUnwrap(FilmAgentStory.FacePhrase(actor:0,shot:board.shots[1],cut:cuts[1],cue:""))
        let blink=try XCTUnwrap(cry.blinkFrame)
        let angry=try XCTUnwrap(FilmAgentStory.FacePhrase(actor:0,shot:board.shots[3],cut:cuts[3],cue:""))
        let clock=saved.frameClock
        XCTAssertGreaterThan(strain.anim.opacity.value(at:clock.seconds(angry.peak)),0.5)
        var travel=[Double]()
        let end=try XCTUnwrap(cuts.last).upperBound
        for frame in 0..<end {
            for phase in [0.0,0.5] {
                let time=clock.seconds(frame)+clock.seconds(1)*phase
                if drop.anim.opacity.value(at:time)>0 {
                    XCTAssertTrue(cuts[1].contains(frame) && frame>blink)
                    travel.append(drop.anim.y.value(at:time))
                }
                if strain.anim.opacity.value(at:time)>0 {
                    XCTAssertTrue(cuts[3].contains(frame))
                    XCTAssertEqual(cheek.anim.opacity.value(at:time),0,accuracy:1e-8)
                }
            }
        }
        XCTAssertGreaterThan(travel.count,8)
        XCTAssertEqual(travel,travel.sorted())
        XCTAssertGreaterThan(try XCTUnwrap(travel.last),5)
    }

    func testStrongExpressionsRespectExplicitDeliveryAndBlink() throws {
        var shot=Self.board.shots[1]
        let cut=31..<127
        for (mood,detail) in [("担心","含泪"),("担心","强忍"),("生气","爆发")] {
            shot.faceBeat = .init(actor:0,mood:mood,settle:"平静",peak:32,blink:true,detail:detail)
            let phrase=try XCTUnwrap(FilmAgentStory.FacePhrase(actor:0,shot:shot,cut:cut,cue:""))
            XCTAssertEqual(phrase.emphasis,detail)
            XCTAssertEqual(phrase.emphasisWeight(phrase.peak),1)
            XCTAssertEqual(phrase.emphasisWeight(phrase.settle),0)
            let blink=try XCTUnwrap(phrase.blinkFrame)
            XCTAssertEqual(phrase.sample(blink,facing:1).height,0.08,accuracy:1e-9)
            let override=try XCTUnwrap(FilmAgentStory.FacePhrase(actor:0,shot:shot,cut:cut,cue:"开心"))
            XCTAssertNil(override.emphasis)
            shot.faceBeat?.detail=nil
            let plain=try XCTUnwrap(FilmAgentStory.FacePhrase(actor:0,shot:shot,cut:cut,cue:""))
            XCTAssertLessThan(phrase.sample(phrase.peak,facing:1).height,plain.sample(plain.peak,facing:1).height)
        }
        shot.faceBeat = .init(actor:0,mood:"开心",detail:"爆发")
        XCTAssertFalse(try XCTUnwrap(shot.faceBeat).valid)
        let old=try JSONDecoder().decode(DirectorDrawing.Speaking.Guide.self,from:Data(#"{"eyes":2,"brows":1}"#.utf8))
        XCTAssertNil(old.accents)
    }

    func testFaceAccentFollowsGazeAndProtectsDirectedEyes() throws {
        var shot=Self.board.shots[1]
        shot.faceBeat = .init(actor:0,mood:"生气",settle:"开心",peak:32)
        let cut=31..<151
        func make(_ cue:String) throws -> FilmAgentStory.FacePhrase {
            try XCTUnwrap(FilmAgentStory.FacePhrase(actor:0,shot:shot,cut:cut,cue:cue))
        }
        let phrase=try make("")
        let glance=phrase.sample(phrase.peak-6,facing:1).gaze
        XCTAssertLessThan(glance.x,1)
        XCTAssertGreaterThan(glance.y,0)
        XCTAssertEqual(phrase.sample(phrase.peak-6,facing:-1).gaze.x,-glance.x,accuracy:1e-9)
        XCTAssertEqual(phrase.sample(phrase.peak,facing:1).gaze,Vec2(1,0))
        let up=try make("抬眼"),down=try make("垂眼"),closed=try make("抬眼闭眼")
        let frame=phrase.peak-6
        XCTAssertEqual(up.sample(frame,facing:1).gaze,Vec2(0,-1))
        XCTAssertEqual(down.sample(frame,facing:1).gaze,Vec2(0,1))
        XCTAssertGreaterThan(up.sample(frame,facing:1).height,down.sample(frame,facing:1).height)
        XCTAssertGreaterThan(up.sample(frame,facing:1).lift,down.sample(frame,facing:1).lift)
        XCTAssertEqual(closed.sample(phrase.hold,facing:1).height,0.08,accuracy:1e-9)
        // A horizontal lock isolates the eyelid accent from vertical tracking.
        shot.faceBeat = .init(actor:0,mood:"生气",settle:"开心",peak:32,toward:1)
        let locked=try make("")
        let hit=locked.sample(locked.hold,facing:1)
        XCTAssertEqual(hit.height,0.66-0.085,accuracy:1e-9)
        XCTAssertGreaterThan(locked.sample(locked.hold+1,facing:1).lift,hit.lift)
        for f in cut {
            let pose=phrase.sample(f,facing:1)
            XCTAssertLessThanOrEqual(pose.gaze.length,1.000001)
            XCTAssertTrue((0.08...1.35).contains(pose.height))
        }
    }

    func testCurvedLipCornersAndSpeechBoundariesSurviveReopen() throws {
        let lip=Rect(minX:-20,minY:-10,maxX:20,maxY:10)
        let space=Rect(minX:-25,minY:-14,maxX:25,maxY:13)
        for side in [-1.0,1.0] {
            for mood in [FilmAgentStory.DrawnMood.happy,.angry,.worried] {
                let pose=mood.transform(mouth:lip,in:space,facing:side,curved:true)
                XCTAssertEqual(pose.apply(.zero,in:lip),.zero)
                for x in [-20.0,20.0] {
                    let corner=pose.apply(Vec2(x,0),in:lip)
                    XCTAssertTrue(mood == .happy ? corner.y<0 : corner.y>0)
                    let upper=pose.apply(Vec2(x,-10),in:lip),lower=pose.apply(Vec2(x,10),in:lip)
                    XCTAssertTrue(space.contains(upper) && space.contains(lower))
                    XCTAssertLessThan(upper.y,lower.y)
                }
            }
        }
        var board=Self.board
        board.shots[1].faceBeat = .init(actor:0,mood:"开心",peak:32)
        let cuts=board.cuts(12),start=cuts[1].lowerBound
        let actor=try JSONDecoder().decode(DirectorDrawing.Speaking.self,
            from:DrawnVoiceFixture.drawing(left:false)).checked()
        var p=Project()
        p.fps=24
        p.duration=12
        _=try DirectorStage.install(.drawing(actor.parts),name:"林舟",index:0,original:Project(),into:&p)
        let mouth=try FilmAgentStory.prepareSpeaker("林舟",drawnMouths:actor.poses,in:&p)
        _=try FilmAgentStory.performDrawing(mouth,for:0,name:"林舟",guide:actor.guide,cuts:cuts,
            slots:[],roles:[:],shots:board.shots,refined:true,in:&p)
        let levels=try FilmAgentStory.exposures([0,2,2,4,2,3,3,0,3,0],target:mouth,generated:true,in:&p)
        try FilmAgentStory.applySpeech(levels,target:mouth,startFrame:start,active:levels.indices,to:&p)
        let control=try XCTUnwrap(p.layer(mouth)).anim.switchIndex
        FilmAgentStory.shapeSpeechTransitions(levels,target:mouth,startFrame:start,active:levels.indices,in:&p)
        let saved=try ProjectFile.decode(JSONEncoder().encode(p))
        let owner=try XCTUnwrap(saved.layer(mouth))
        XCTAssertEqual(owner.anim.switchIndex,control)
        XCTAssertEqual(owner.childIDs.count,5)
        guard owner.childIDs.count==5 else { return }
        let open=try XCTUnwrap(saved.layer(owner.childIDs[2]))
        let wide=try XCTUnwrap(saved.layer(owner.childIDs[3]))
        func time(_ i:Int) -> Double { saved.frameClock.seconds(start+i) }
        XCTAssertEqual(open.anim.scaleX.value(at:time(2)),0.82,accuracy:1e-8)
        XCTAssertEqual(open.anim.scaleX.value(at:time(4)),0.90,accuracy:1e-8)
        XCTAssertEqual(wide.anim.scaleY.value(at:time(6)),0.84,accuracy:1e-8)
        XCTAssertEqual(wide.anim.scaleY.value(at:time(8)),1,accuracy:1e-8)
        for i in [-1,0,9,10] {
            XCTAssertEqual(open.anim.scaleX.value(at:time(i)),1,accuracy:1e-8)
            XCTAssertEqual(wide.anim.scaleY.value(at:time(i)),1,accuracy:1e-8)
        }
        for i in [0,4] {
            let cel=try XCTUnwrap(saved.layer(owner.childIDs[i]))
            XCTAssertTrue(cel.anim.scaleX.isEmpty && cel.anim.scaleY.isEmpty)
        }
    }

    func testRefinedFaceBeatFollowsPictureClockAndPreservesVowelSwitch() throws {
        var board=Self.board
        board.originalLook = .init(key:.upperLeft,shadow:"#172639",mid:"#66809B",light:"#EADCC5",
                                   accent:"#E8A05F",air:"#324A66",motif:"雨棚拱窗和铜色袖扣")
        board.shots[1].faceBeat = .init(actor:0,mood:"惊讶",settle:"开心",peak:30)
        let decoded=try JSONDecoder().decode(DirectorBoard.self,from:JSONEncoder().encode(board))
        XCTAssertEqual(decoded.shots[1].faceBeat,board.shots[1].faceBeat)
        let cuts=board.cuts(12),cut=cuts[1]
        let phrase=try XCTUnwrap(FilmAgentStory.FacePhrase(actor:0,shot:board.shots[1],cut:cut,cue:""))
        XCTAssertNil(FilmAgentStory.FacePhrase(actor:1,shot:board.shots[1],cut:cut,cue:""))
        XCTAssertNil(FilmAgentStory.FacePhrase(actor:0,shot:board.shots[1],cut:0..<11,cue:""))
        var blocked=board.shots[1]
        blocked.listenerReaction = .init(actor:0,toward:1)
        XCTAssertNil(FilmAgentStory.FacePhrase(actor:0,shot:blocked,cut:cut,cue:"笑"))
        let override=try XCTUnwrap(FilmAgentStory.FacePhrase(actor:0,shot:board.shots[1],cut:cut,cue:"生气地眨眼"))
        XCTAssertEqual(override.first,.angry)
        XCTAssertEqual(override.last,.angry)
        XCTAssertEqual(override.sample(override.hold,facing:1).height,0.08,accuracy:1e-6)
        let pick=try DirectorVisualReview.samplingPlan(shots:board.shots,cuts:cuts)
        XCTAssertEqual(pick[1].frames,[cut.lowerBound+(phrase.peak-cut.lowerBound)/2,phrase.peak,phrase.settle])
        XCTAssertNil(pick[1].reference)
        XCTAssertNil(pick[1].reserved)
        let actor=try JSONDecoder().decode(DirectorDrawing.Speaking.self,
                                           from:DrawnVoiceFixture.drawing(left:false)).checked()
        var p=Project()
        p.fps=24
        p.duration=12
        _=try DirectorStage.install(.drawing(actor.parts),name:"林舟",index:0,original:Project(),into:&p)
        let mouth=try FilmAgentStory.prepareSpeaker("林舟",drawnMouths:actor.poses,in:&p)
        let control=try XCTUnwrap(p.layer(mouth)?.anim.switchIndex)
        let spoken=FilmAgentStory.VoicePlan.Slot(frames:cut,actor:"林舟",text:"生气地闭眼",acting:"")
        _=try FilmAgentStory.performDrawing(mouth,for:0,name:"林舟",guide:actor.guide,cuts:cuts,
            slots:[spoken],roles:[0:0],shots:board.shots,refined:true,in:&p)
        XCTAssertEqual(try FilmAgentStory.exposures([0,4,2],target:mouth,generated:true,in:&p),[0,4,2])
        let saved=try ProjectFile.decode(JSONEncoder().encode(p))
        let owner=try XCTUnwrap(saved.layer(mouth))
        XCTAssertEqual(owner.anim.switchIndex,control)
        XCTAssertEqual(owner.childIDs.count,5)
        let eyes=try XCTUnwrap(saved.layers.first { $0.tags.contains("film-eyes") })
        let brow=try XCTUnwrap(saved.layers.first { $0.tags.contains("film-brow") })
        let clock=saved.frameClock
        XCTAssertGreaterThan(eyes.anim.scaleY.value(at:clock.seconds(phrase.peak)),1)
        XCTAssertLessThan(eyes.anim.scaleY.value(at:clock.seconds(phrase.settle)),1)
        XCTAssertLessThan(brow.anim.y.value(at:clock.seconds(phrase.peak-1)),0)
        for id in owner.childIDs {
            let cel=try XCTUnwrap(saved.layer(id))
            let art=try XCTUnwrap(cel.art)
            let track=try XCTUnwrap(cel.pointAnimation)
            try track.validate(for:art)
            let keys=track.keys.filter { $0.time>=clock.seconds(cut.lowerBound) && $0.time<clock.seconds(cut.upperBound) }
            XCTAssertEqual(keys.map(\.time),phrase.mouthFrames.map { clock.seconds($0) })
            XCTAssertEqual(keys.map(\.hold),[false,false,false,false,true])
            XCTAssertEqual(keys.first?.positions,keys.last?.positions)
            XCTAssertEqual(Set(keys.map(\.positions)).count,3)
            XCTAssertTrue(cel.tags.contains("film-face-phrase"))
        }
    }

    func testFaceBeatFixationSurvivesMirrorsAndRetimedBlinks() throws {
        var shot=Self.board.shots[1]
        shot.faceBeat = .init(actor:0,mood:"惊讶",settle:"开心",peak:32,toward:1,blink:true)
        let beat=try XCTUnwrap(shot.faceBeat)
        XCTAssertEqual(beat.gazeSide(in:shot),1)
        var swapped=shot
        swapped.end=[80,30]
        XCTAssertEqual(beat.gazeSide(in:swapped),-1)
        swapped.end=[30,30]
        XCTAssertNil(beat.gazeSide(in:swapped))
        swapped.end=[30,80]
        swapped.moves[1]="走路"
        XCTAssertNil(beat.gazeSide(in:swapped))
        let legacy=try JSONDecoder().decode(DirectorBoard.Shot.FaceBeat.self,
            from:Data(#"{"actor":0,"mood":"开心","peak":32}"#.utf8))
        XCTAssertNil(legacy.toward)
        XCTAssertNil(legacy.blink)
        for count in [12,23,24,25,48,120,1440] {
            let cut=37..<(37+count)
            let phrase=try XCTUnwrap(FilmAgentStory.FacePhrase(actor:0,shot:shot,cut:cut,cue:""))
            XCTAssertEqual(phrase.sample(cut.lowerBound,facing:1).gaze,.zero)
            XCTAssertEqual(phrase.sample(cut.upperBound-1,facing:1).gaze,.zero)
            for frame in (cut.lowerBound+3)...(cut.upperBound-4) {
                let gaze=phrase.sample(frame,facing:1).gaze
                XCTAssertEqual(gaze.x,0.76,accuracy:1e-8)
                XCTAssertEqual(phrase.sample(frame,facing:1,mirrored:true).gaze.x,-gaze.x,accuracy:1e-8)
            }
            if count>=24 {
                let blink=try XCTUnwrap(phrase.blinkFrame)
                XCTAssertGreaterThan(blink,phrase.peak)
                XCTAssertLessThan(blink,phrase.settle)
                XCTAssertEqual(phrase.sample(blink,facing:1).height,0.08,accuracy:1e-8)
                XCTAssertGreaterThan(phrase.sample(phrase.peak,facing:1).height,1)
                XCTAssertGreaterThan(phrase.sample(phrase.settle,facing:1).height,0.4)
            } else { XCTAssertNil(phrase.blinkFrame) }
            let raised=try XCTUnwrap(FilmAgentStory.FacePhrase(actor:0,shot:shot,cut:cut,cue:"抬眼"))
            XCTAssertEqual(raised.sample(raised.peak,facing:1).gaze,Vec2(0,-1))
            let shut=try XCTUnwrap(FilmAgentStory.FacePhrase(actor:0,shot:shot,cut:cut,cue:"闭眼"))
            XCTAssertNil(shut.blinkFrame)
            XCTAssertEqual(shut.sample(shut.settle,facing:1).height,0.08,accuracy:1e-8)
        }
    }

    func testFrontFaceBeatRequiresSameStationaryView() throws {
        var board=Self.board
        board.originalLook = .init(key:.upperLeft,shadow:"#172639",mid:"#66809B",light:"#EADCC5",
                                   accent:"#E8A05F",air:"#324A66",motif:"雨棚拱窗和铜色袖扣")
        board.shots[1].lens="全景"
        board.shots[1].actorView = .init(actor:0,angle:.front)
        board.shots[1].faceBeat = .init(actor:0,mood:"担心",settle:"开心",peak:32,toward:1,blink:true)
        let brief="拍正面镜头和背面镜头"
        _=try board.checked(brief:brief)
        let shot=board.shots[1]
        XCTAssertNil(FilmAgentStory.FacePhrase(actor:0,shot:shot,cut:0..<72,cue:""))
        XCTAssertNotNil(FilmAgentStory.FacePhrase(actor:0,shot:shot,cut:0..<72,cue:"",frontDrawing:true))
        for i in 0..<4 {
            var invalid=shot
            switch i {
            case 0: invalid.actorView = .init(actor:1,angle:.front)
            case 1: invalid.actorView = .init(actor:0,angle:.back)
            case 2: invalid.turnIntoView=true
            default: invalid.moves[1]="走路"
            }
            board.shots[1]=invalid
            XCTAssertThrowsError(try board.checked(brief:brief))
            XCTAssertNil(FilmAgentStory.FacePhrase(actor:0,shot:invalid,cut:0..<72,cue:"",frontDrawing:true))
        }
    }

    func testPairedEyesShareTravelAndBlinkWithDifferentApertures() throws {
        var json=try XCTUnwrap(JSONSerialization.jsonObject(with:DrawnVoiceFixture.drawing(left:false)) as? [String:Any])
        var pieces=try XCTUnwrap(json["pieces"] as? [[String:Any]])
        let h=try XCTUnwrap(pieces.firstIndex { $0["part"] as? String=="头" })
        var paths=try XCTUnwrap(pieces[h]["paths"] as? [String])
        paths.removeLast(5)
        let first=paths.count
        paths+=["FFF5DF M -45 -430 L -5 -430 L -5 -402 L -45 -402 Z",
                "15283B M -30 -422 L -20 -422 L -20 -410 L -30 -410 Z",
                "FFFFEC M -29 -421 L -26 -421 L -26 -418 L -29 -418 Z",
                "372031 M -49 -449 L -1 -449 L -1 -443 L -49 -443 Z",
                "FFF5DF M 15 -430 L 55 -430 L 55 -402 L 15 -402 Z",
                "15283B M 28 -426 L 42 -426 L 42 -406 L 28 -406 Z",
                "FFFFEC M 29 -425 L 32 -425 L 32 -422 L 29 -422 Z",
                "372031 M 11 -449 L 59 -449 L 59 -443 L 11 -443 Z"]
        pieces[h]["paths"]=paths
        pieces[h]["eyeGroups"]=[[first+4,3,1,2],[first,3,1,2]]
        json["pieces"]=pieces
        let parts=try JSONDecoder().decode(DirectorDrawing.self,from:JSONSerialization.data(withJSONObject:json)).parts()
        let head=try XCTUnwrap(parts.first { $0.joint=="头" })
        let groups=try XCTUnwrap(head.eyeGroups)
        XCTAssertEqual(groups.map(\.pupil),[2,2])
        guard groups.count==2 else { return }
        var board=Self.board
        board.originalLook = .init(key:.upperLeft,shadow:"#172639",mid:"#66809B",light:"#EADCC5",
                                   accent:"#E8A05F",air:"#324A66",motif:"雨棚拱窗和铜色袖扣")
        board.shots[1].lens="全景"
        board.shots[1].actorView = .init(actor:0,angle:.front)
        board.shots[1].faceBeat = .init(actor:0,mood:"担心",settle:"开心",peak:32,toward:1,blink:true)
        let cuts=board.cuts(12),cut=cuts[1]
        let phrase=try XCTUnwrap(FilmAgentStory.FacePhrase(actor:0,shot:board.shots[1],cut:cut,cue:"",frontDrawing:true))
        let blink=try XCTUnwrap(phrase.blinkFrame)
        let points=PointEditing.points(in:head.art)
        let rest=points.map(\.position)
        var project=Project()
        project.duration=12
        project.fps=24
        let clock=project.frameClock
        func baked(_ part:DirectorPart,sign:Double) throws -> VectorPointAnimation {
            var body=Layer(name:"林舟",kind:.group)
            body.anim.scaleX.setKey(time:0,value:sign)
            var ink=DirectorStage.vector("正面",part.art.shapes,0)
            try DirectorStage.bakeEyes(part,body:body,head:&ink,actor:0,board:board,cuts:cuts,clock:clock)
            let track=try XCTUnwrap(ink.pointAnimation)
            try track.validate(for:part.art)
            return track
        }
        func box(_ values:[Vec2],_ path:Int) -> Rect {
            Rect.bounding(points:points.indices.filter { points[$0].ref.shape==first+path }.map { values[$0] })
        }
        for sign in [1.0,-1.0] {
            let track=try baked(head,sign:sign)
            let peak=try XCTUnwrap(track.positions(at:clock.seconds(phrase.peak)))
            let closed=try XCTUnwrap(track.positions(at:clock.seconds(blink)))
            XCTAssertGreaterThan(sign*(box(peak,4).height-box(peak,0).height),0)
            XCTAssertLessThan(sign*(box(peak,7).center.y-box(peak,3).center.y),0)
            let dx=box(peak,1).center.x-box(rest,1).center.x
            XCTAssertGreaterThan(sign*dx,0)
            for shape in [1,2,5,6] {
                XCTAssertEqual(box(peak,shape).center.x-box(rest,shape).center.x,dx,accuracy:1e-7)
            }
            for shape in [0,4] {
                XCTAssertEqual(box(closed,shape).height,box(rest,shape).height*0.08,accuracy:1e-7)
                XCTAssertGreaterThan(box(closed,shape).center.y,box(rest,shape).center.y)
            }
            XCTAssertEqual(track.positions(at:clock.seconds(cut.upperBound-1)),rest)
            let sorted=try baked(head.withEyes(Array(groups.reversed())),sign:sign)
            XCTAssertEqual(sorted.keys.map(\.time),track.keys.map(\.time))
            XCTAssertEqual(sorted.keys.map(\.positions),track.keys.map(\.positions))
        }
        let fixed=DirectorPart.EyeGroup(first:first,eye:3,brow:1,pupil:0)
        let track=try baked(head.withEyes([groups[0],fixed]),sign:1)
        let peak=try XCTUnwrap(track.positions(at:clock.seconds(phrase.peak)))
        XCTAssertEqual(box(peak,5).center.x,box(rest,5).center.x,accuracy:1e-7)
    }

    func testSpeakingAndSilentFixationsSharePupilPositions() throws {
        var object=try XCTUnwrap(JSONSerialization.jsonObject(with:DrawnVoiceFixture.drawing(left:false)) as? [String:Any])
        var pieces=try XCTUnwrap(object["pieces"] as? [[String:Any]])
        let h=try XCTUnwrap(pieces.firstIndex { $0["part"] as? String=="头" })
        var paths=try XCTUnwrap(pieces[h]["paths"] as? [String])
        paths.removeLast(5)
        let first=paths.count
        paths+=["FFF5DF M 35 -430 L 75 -430 L 75 -402 L 35 -402 Z",
                "15283B M 50 -422 L 60 -422 L 60 -410 L 50 -410 Z",
                "372031 M 31 -449 L 79 -449 L 79 -443 L 31 -443 Z"]
        pieces[h]["paths"]=paths
        pieces[h]["eyeGroups"]=[[first,2,1,1]]
        object["pieces"]=pieces
        object["faceInk"]=[2,1]
        object["pupilInk"]=1
        let data=try JSONSerialization.data(withJSONObject:object)
        let speaker=try JSONDecoder().decode(DirectorDrawing.Speaking.self,from:data).checked()
        let silent=try JSONDecoder().decode(DirectorDrawing.self,from:data).parts()
        let head=try XCTUnwrap(silent.first { $0.joint=="头" })
        XCTAssertEqual(speaker.guide?.pupilInk,1)
        var board=Self.board
        board.originalLook = .init(key:.upperLeft,shadow:"#172639",mid:"#66809B",light:"#EADCC5",
                                   accent:"#E8A05F",air:"#324A66",motif:"雨棚拱窗和铜色袖扣")
        board.shots[1].faceBeat = .init(actor:0,mood:"惊讶",settle:"开心",peak:32,toward:1,blink:true)
        let cuts=board.cuts(12),cut=cuts[1]
        let slot=FilmAgentStory.VoicePlan.Slot(frames:cut,actor:"林舟",text:"闭眼垂眼",acting:"")
        for sign in [1.0,-1.0] {
            var p=Project()
            p.fps=24
            p.duration=12
            let rig=try DirectorStage.install(.drawing(speaker.parts),name:"林舟",index:0,original:Project(),into:&p)
            p.layers[rig.base].anim.scaleX.setKey(time:0,value:sign)
            let body=p.layers[rig.base],clock=p.frameClock
            var plain=DirectorStage.vector("原画头",head.art.shapes,0)
            try DirectorStage.bakeEyes(head,body:body,head:&plain,actor:0,board:board,cuts:cuts,clock:clock)
            let mouth=try FilmAgentStory.prepareSpeaker("林舟",drawnMouths:speaker.poses,in:&p)
            let control=try XCTUnwrap(p.layer(mouth)).anim.switchIndex
            _=try FilmAgentStory.performDrawing(mouth,for:0,name:"林舟",guide:speaker.guide,cuts:cuts,
                slots:[slot],roles:[0:0],shots:board.shots,refined:true,in:&p)
            let saved=try ProjectFile.decode(JSONEncoder().encode(p))
            XCTAssertEqual(try XCTUnwrap(saved.layer(mouth)).anim.switchIndex,control)
            let eye=try XCTUnwrap(saved.layers.first { $0.tags.contains("film-pupil") })
            let spoken=try XCTUnwrap(eye.pointAnimation)
            let quiet=try XCTUnwrap(plain.pointAnimation)
            let eyeArt=try XCTUnwrap(eye.art)
            let i=try XCTUnwrap(PointEditing.points(in:eyeArt).firstIndex { $0.ref.shape==1 })
            let j=try XCTUnwrap(PointEditing.points(in:head.art).firstIndex { $0.ref.shape==first+1 })
            for frame in cut {
                let time=clock.seconds(frame)
                let a=try XCTUnwrap(spoken.positions(at:time))[i]
                let b=try XCTUnwrap(quiet.positions(at:time))[j]
                XCTAssertEqual(a.x,b.x,accuracy:1e-6)
                let y=eye.pivot.y+(a.y-eye.pivot.y)*eye.anim.scaleY.value(at:time)+eye.anim.y.value(at:time)
                XCTAssertEqual(y,b.y,accuracy:1e-6)
                if frame==cut.lowerBound+3 { XCTAssertGreaterThan(sign*(a.x-50),0) }
            }
        }
    }

    func testSilentEyesShareHairKeysWithoutChangingOtherInk() throws {
        var object = try XCTUnwrap(JSONSerialization.jsonObject(with:DrawnVoiceFixture.drawing(left:false)) as? [String:Any])
        var pieces = try XCTUnwrap(object["pieces"] as? [[String:Any]])
        let h = try XCTUnwrap(pieces.firstIndex { $0["part"] as? String == "头" })
        var paths = try XCTUnwrap(pieces[h]["paths"] as? [String])
        paths.removeLast(5)
        let first = paths.count
        paths += ["FFF5DF M 35 -430 L 75 -430 L 75 -402 L 35 -402 Z",
                  "15283B M 50 -422 L 60 -422 L 60 -410 L 50 -410 Z",
                  "372031 M 31 -449 L 79 -449 L 79 -443 L 31 -443 Z"]
        pieces[h]["paths"] = paths
        pieces[h]["hair"] = [[0,1,-70,-457,-72,-355,90]]
        pieces[h]["eyeGroups"] = [[first,2,1,1]]
        object["pieces"] = pieces
        object["faceInk"] = [2,1]
        let data = try JSONSerialization.data(withJSONObject:object)
        let decoder = JSONDecoder()
        let speaking = try decoder.decode(DirectorDrawing.Speaking.self,from:data).checked()
        let profile = try XCTUnwrap(speaking.parts.first { $0.joint == "头" })
        XCTAssertNil(profile.eyeGroups)
        XCTAssertNotNil(profile.eyeLine)
        XCTAssertNotNil(profile.lookingLeft().withArt(profile.lookingLeft().art).eyeLine)
        let parts = try decoder.decode(DirectorDrawing.self,from:data).parts()
        let head = try XCTUnwrap(parts.first { $0.joint == "头" })
        let group = try XCTUnwrap(head.eyeGroups?.first)
        XCTAssertEqual(group.pupil,1)
        XCTAssertEqual(head.lookingLeft().eyeGroups,[group])
        XCTAssertEqual(head.withArt(head.art).eyeGroups,[group])
        XCTAssertEqual(try decoder.decode(DirectorPart.self,from:JSONEncoder().encode(head)).eyeGroups,[group])
        XCTAssertNil(head.withEyes([group,group]).eyeGroups)
        XCTAssertNil(head.withEyes([.init(first:Int.max,eye:2,brow:1,pupil:1)]).eyeGroups)
        XCTAssertThrowsError(try DirectorPart.preserveEyes(parts,in:[head.withEyes(nil)]))
        let partner = try decoder.decode(DirectorDrawing.self,from:DrawnVoiceFixture.drawing(left:true)).parts()
        func film(_ actor:[DirectorPart]) throws -> Project {
            try DirectorStage.compile(Self.board,brief:"灯塔湾",seconds:12,sources:[.drawing(actor),.drawing(partner)],
                                      original:Project(),includeScenery:false)
        }
        let reference = try film(parts.map { $0.withEyes(nil) })
        let saved = try ProjectFile.decode(JSONEncoder().encode(film(parts)))
        let layer = try XCTUnwrap(saved.layers.first { $0.tags.contains(DirectorStage.eyeTag) })
        XCTAssertTrue(layer.tags.contains(DirectorStage.hairTag))
        let original = try XCTUnwrap(reference.layers.first { $0.tags.contains(DirectorStage.hairTag) }?.pointAnimation)
        let track = try XCTUnwrap(layer.pointAnimation)
        try track.validate(for:head.art)
        let points = PointEditing.points(in:head.art)
        let rest = points.map(\.position)
        var blink = false
        for key in track.keys {
            let old = try XCTUnwrap(original.positions(at:key.time))
            for j in points.indices {
                if points[j].ref.shape < first { XCTAssertEqual(key.positions[j],old[j]) }
                else if points[j].ref.shape == first && key.positions[j] != rest[j] { blink = true }
            }
        }
        XCTAssertTrue(blink)
        for cut in Self.board.cuts(12) {
            let last = try XCTUnwrap(track.key(at:saved.frameClock.seconds(cut.upperBound-1)))
            XCTAssertTrue(last.hold)
            XCTAssertEqual(last.positions,rest)
        }
        // Reuse the animated head with both independent blink and hair
        // motion. Only the lock's command stream belongs in either plate.
        var draft=Project()
        let rig=try DirectorStage.install(.drawing(parts),name:"发束",index:0,original:Project(),into:&draft)
        draft.duration=saved.duration
        draft.fps=saved.fps
        let index=try XCTUnwrap(rig.joints["头"])
        draft.layers[index].pointAnimation=track
        let look=DirectorBoard.OriginalLook(key:.upperRight,shadow:"#172639",mid:"#66809B",light:"#EADCC5",
            accent:"#E8A05F",air:"#324A66",motif:"雨棚拱窗和铜色袖扣")
        try DirectorStage.installCharacterLight(look,rig:rig,actor:0,parts:parts,angles:[:],
            cuts:Self.board.cuts(12),allowOverlays:true,in:&draft)
        let lit=try ProjectFile.decode(JSONEncoder().encode(draft))
        let cast=try XCTUnwrap(lit.layers.first { $0.name.hasSuffix(" · 发束投影") })
        let matte=try XCTUnwrap(lit.layers.first { $0.name.hasSuffix(" · 发束遮片") })
        XCTAssertFalse(matte.visible)
        XCTAssertEqual(cast.maskStencils,[MaskStencil(source:lit.layers[index].id,excludeStrokes:true),
                                           MaskStencil(source:matte.id,operation:.subtract)])
        let indices=points.indices.filter { points[$0].ref.shape==0 }
        for plate in [matte,cast] {
            let motion=try XCTUnwrap(plate.pointAnimation)
            XCTAssertEqual(motion.keys.count,track.keys.count)
            for (a,b) in zip(motion.keys,track.keys) {
                XCTAssertEqual(a.positions,indices.map { b.positions[$0] })
                XCTAssertEqual(a.time,b.time)
                XCTAssertEqual(a.hold,b.hold)
                XCTAssertEqual(a.easing,b.easing)
                XCTAssertEqual(a.curveWindow,b.curveWindow)
            }
        }
    }

    func testDuelFocusAndPunchDepthPreserveFingerKeys() throws {
        var shot = Self.board.shots[0]
        shot.moves = ["反击","闪避"]
        shot.duel = .init(counter:true)
        let cut = 12..<84,beats = shot.duelBeats(cut)
        XCTAssertEqual(beats.count,2)
        for beat in beats {
            let focus = try XCTUnwrap(DirectorStage.duelEyes(beats,actor:beat.actor,frame:beat.peak,mirrored:false))
            let dodge = try XCTUnwrap(DirectorStage.duelEyes(beats,actor:1-beat.actor,frame:beat.peak,mirrored:false))
            let mirror = try XCTUnwrap(DirectorStage.duelEyes(beats,actor:beat.actor,frame:beat.peak,mirrored:true))
            XCTAssertLessThan(focus.height,1)
            XCTAssertGreaterThan(dodge.height,1)
            XCTAssertEqual(focus.gaze,-dodge.gaze)
            XCTAssertEqual(mirror.gaze,-focus.gaze)
        }
        let beat = try XCTUnwrap(beats.first)
        let board = DirectorBoard(title:"试招",setting:"庭院",cast:Self.board.cast,shots:[shot])
        let parts = try fingerDrawing()
        let arm = try XCTUnwrap(parts.first { $0.joint == "近臂" })
        let limb = try XCTUnwrap(arm.limb)
        var p = Project()
        let rig = try DirectorStage.install(.drawing(parts),name:"林舟",index:0,original:Project(),into:&p)
        let index = try XCTUnwrap(rig.joints["近臂"])
        let clock = p.frameClock
        var layer = p.layers[index]
        try DirectorStage.bakeFingers(arm,layer:&layer,board:board,actor:0,cuts:[cut],owners:[[:]],
                                      carryRun:nil,matches:[:],walks:[],clock:clock)
        let original = try XCTUnwrap(layer.pointAnimation)
        try DirectorStage.bakePunch(beat,gain:1,elbow:limb.hinge,wrist:limb.tip,layer:&layer,clock:clock)
        let depth = try XCTUnwrap(layer.pointAnimation)
        XCTAssertTrue(layer.tags.contains(DirectorStage.punchTag))
        XCTAssertTrue(layer.hasPointRig)
        try depth.validate(for:arm.art)
        for frame in [beat.start,beat.loaded,beat.end,cut.upperBound-1] {
            XCTAssertEqual(depth.positions(at:clock.seconds(frame)),original.positions(at:clock.seconds(frame)))
        }
        let time = clock.seconds(beat.peak)
        let fist = try XCTUnwrap(original.positions(at:time))
        let projected = try XCTUnwrap(depth.positions(at:time))
        XCTAssertNotEqual(projected,fist)
        for j in fist.indices {
            let expected = DirectorStage.punchPoint(fist[j],elbow:limb.hinge,wrist:limb.tip,amount:1)
            XCTAssertEqual(projected[j],expected)
        }
    }

    func testHairFollowsStagedMotionButLeavesFacialAnimationIndependent() throws {
        let json = DrawnVoiceFixture.drawing(left:false)
        var payload = try XCTUnwrap(JSONSerialization.jsonObject(with:json) as? [String:Any])
        var pieces = try XCTUnwrap(payload["pieces"] as? [[String:Any]])
        let i = try XCTUnwrap(pieces.firstIndex { $0["part"] as? String == "头" })
        let hair = [0,1,-70,-457,-72,-355,90]
        let eye = [12,1,31,-414,90,-414,70]
        pieces[i]["hair"] = [hair,eye]
        payload["pieces"] = pieces
        let decoder = JSONDecoder()
        let drawing = try decoder.decode(DirectorDrawing.Speaking.self,from:JSONSerialization.data(withJSONObject:payload)).checked()
        let head = try XCTUnwrap(drawing.parts.first { $0.joint == "头" })
        let lock = try XCTUnwrap(head.hair?.first)
        XCTAssertEqual(head.hair?.count,1)
        XCTAssertEqual(lock.root,Vec2(-70,-457))
        XCTAssertEqual(head.lookingLeft().hair?.first?.tip,Vec2(72,-355))
        XCTAssertEqual(head.lookingLeft().lookingLeft().hair,head.hair)
        XCTAssertEqual(try decoder.decode(DirectorPart.self,from:JSONEncoder().encode(head)).hair,head.hair)
        XCTAssertNil(head.withHair([lock,lock]).hair)
        let reflected = try XCTUnwrap(head.lookingLeft().hair?.first)
        let bent = DirectorStage.bendHair(lock.tip,lock:lock,angle:0.27)
        let mirror = DirectorStage.bendHair(reflected.tip,lock:reflected,angle:-0.27)
        XCTAssertEqual(mirror.x,-bent.x,accuracy:1e-8)
        XCTAssertEqual(mirror.y,bent.y,accuracy:1e-8)
        XCTAssertEqual(DirectorStage.bendHair(lock.root,lock:lock,angle:0.27),lock.root)
        let partner = try decoder.decode(DirectorDrawing.self,from:DrawnVoiceFixture.drawing(left:true)).parts()
        let board = Self.board,cuts = board.cuts(12)
        var p = try DirectorStage.compile(board,brief:"灯塔湾",seconds:12,
            sources:[.drawing(drawing.parts),.drawing(partner)],original:Project(),includeScenery:false)
        let layer = try XCTUnwrap(p.layers.first { $0.tags.contains(DirectorStage.hairTag) })
        let keys = try XCTUnwrap(layer.pointAnimation)
        let slots = PointEditing.points(in:head.art)
        let rest = slots.map(\.position)
        XCTAssertTrue(keys.keys.contains { $0.positions != rest })
        for key in keys.keys {
            for j in slots.indices where slots[j].ref.shape != 0 {
                XCTAssertEqual(key.positions[j],rest[j])
            }
        }
        for cut in cuts {
            XCTAssertEqual(keys.key(at:p.frameClock.seconds(cut.lowerBound))?.positions,rest)
            let end = try XCTUnwrap(keys.key(at:p.frameClock.seconds(cut.upperBound-1)))
            XCTAssertTrue(end.hold)
            XCTAssertEqual(end.positions,rest)
        }
        let target = try FilmAgentStory.prepareSpeaker("林舟",drawnMouths:drawing.poses,in:&p)
        _ = try FilmAgentStory.performDrawing(target,for:0,name:"林舟",guide:drawing.guide,cuts:cuts,
                                               slots:[],roles:[:],shots:board.shots,in:&p)
        let saved = try ProjectFile.decode(JSONEncoder().encode(p))
        let split = try XCTUnwrap(saved.layer(layer.id))
        let track = try XCTUnwrap(split.pointAnimation)
        let ink = try XCTUnwrap(split.art)
        try track.validate(for:ink)
        XCTAssertEqual(track.keys.map(\.id),keys.keys.map(\.id))
        XCTAssertEqual(track.keys.map(\.time),keys.keys.map(\.time))
        XCTAssertEqual(ink.shapes.count,head.art.shapes.count-5)
        XCTAssertEqual(split.boundBoneIDs,layer.boundBoneIDs)
        XCTAssertTrue(saved.layers.contains { $0.tags.contains("film-eyes") })
    }

    func testHairHintValidationAndStationaryHead() throws {
        let decoder = JSONDecoder()
        let data = DrawnVoiceFixture.drawing(left:false)
        var payload = try XCTUnwrap(JSONSerialization.jsonObject(with:data) as? [String:Any])
        var pieces = try XCTUnwrap(payload["pieces"] as? [[String:Any]])
        let i = try XCTUnwrap(pieces.firstIndex { $0["part"] as? String == "头" })
        func read(_ hint:[[Int]]) throws -> DirectorPart {
            pieces[i]["hair"] = hint
            payload["pieces"] = pieces
            let parts = try decoder.decode(DirectorDrawing.self,from:JSONSerialization.data(withJSONObject:payload)).parts()
            return try XCTUnwrap(parts.first { $0.joint == "头" })
        }
        let hint = [0,1,-70,-457,-72,-355,90]
        for invalid in [[0],[Int.max,1,-70,-457,-72,-355,50],[0,1,-70,-457,-70,-457,40],
                        [0,1,-70,-457,-72,-355,101],[0,30,-70,-457,-72,-355,60]] {
            XCTAssertNil(try read([invalid]).hair)
        }
        let part = try read([hint])
        let body = Layer(name:"角色",kind:.group)
        var layer = DirectorStage.vector("头",part.art.shapes,1)
        try DirectorStage.bakeHair(part,body:body,head:&layer,cuts:[0..<36],clock:Project().frameClock)
        XCTAssertNil(layer.pointAnimation)
        var paths = try XCTUnwrap(pieces[i]["paths"] as? [String])
        paths.insert("invalid",at:0)
        pieces[i]["paths"] = paths
        XCTAssertNil(try read([hint]).hair)
    }

    func testSpeakingArtKeepsMouthAndFaceRegistrationDuringCleanup() throws {
        let data = DrawnVoiceFixture.drawing(left:false)
        let decoder = JSONDecoder()
        let original = try decoder.decode(DirectorDrawing.Speaking.self,from:data).checked()
        var json = try XCTUnwrap(JSONSerialization.jsonObject(with:data) as? [String:Any])
        var pieces = try XCTUnwrap(json["pieces"] as? [[String:Any]])
        let head = try XCTUnwrap(pieces.firstIndex(where:{ $0["part"] as? String == "头" }))
        for i in pieces.indices {
            pieces[i]["y"] = try XCTUnwrap(pieces[i]["y"] as? Int)-10
            let paths = try XCTUnwrap(pieces[i]["paths"] as? [String])
            pieces[i]["paths"] = paths.map { DirectorDrawing.moved($0,by:-10) }
        }
        var headPaths = try XCTUnwrap(pieces[head]["paths"] as? [String])
        pieces[head]["hair"] = [[0,1,-70,-467,-72,-365,80]]
        let crown = try XCTUnwrap(headPaths.firstIndex(where: { $0.contains("-530") }))
        headPaths[crown] = String(headPaths[crown].dropLast(2))
        pieces[head]["paths"] = headPaths
        json["pieces"] = pieces
        let mouths = try XCTUnwrap(json["mouths"] as? [[String]])
        json["mouths"] = mouths.map { $0.map { DirectorDrawing.moved($0,by:-10) } }
        let fixed = try decoder.decode(DirectorDrawing.Speaking.self,from:JSONSerialization.data(withJSONObject:json)).checked()
        XCTAssertEqual(fixed.poses,original.poses)
        XCTAssertEqual(fixed.parts.first { $0.joint == "头" }?.hair?.first?.root,Vec2(-70,-457))
        XCTAssertEqual(fixed.parts.first(where:{ $0.joint == "头" })?.pivot,
                       original.parts.first(where:{ $0.joint == "头" })?.pivot)
        XCTAssertNotNil(fixed.guide)
        headPaths[headPaths.count-1] = "unreadable"
        pieces[head]["paths"] = headPaths
        json["pieces"] = pieces
        let missingBrow = try decoder.decode(DirectorDrawing.Speaking.self,from:JSONSerialization.data(withJSONObject:json)).checked()
        XCTAssertEqual(missingBrow.poses,original.poses)
        XCTAssertNil(missingBrow.guide)
    }

    func testWholePoseCorrectionPreservesKeysPaintAndBindReference() throws {
        let art = VectorArt(shapes:[VectorShape(fillHex:"E86249",strokeHex:"221100",strokeWidth:3,
            commands:Shapes.rect(Rect(minX:10,minY:10,maxX:100,maxY:80)))])
        let bone = UUID()
        var layer = Layer(name:"袖口",kind:.vector,art:art,bounds:art.bounds,boundBoneIDs:[bone],bindingMode:.rigid)
        let ref = try XCTUnwrap(PointEditing.points(in:art).first?.ref)
        try layer.capturePointKey(at:0)
        let start = try XCTUnwrap(PointEditing.points(in:art).first?.position)
        try layer.keyPoint(ref,to:start+Vec2(4,-8),at:1)
        let previous = try XCTUnwrap(layer.pointAnimation)
        try layer.correctAllPointPoses(ref,to:start+Vec2(16,-8),at:1)
        let corrected = try XCTUnwrap(layer.pointAnimation)
        XCTAssertEqual(corrected.keys.map(\.id),previous.keys.map(\.id))
        XCTAssertEqual(corrected.keys.map(\.time),previous.keys.map(\.time))
        XCTAssertEqual(corrected.keys[0].positions[0],previous.keys[0].positions[0]+Vec2(12,0))
        XCTAssertEqual(corrected.keys[1].positions[0],previous.keys[1].positions[0]+Vec2(12,0))
        XCTAssertEqual(layer.art?.shapes.first?.strokeWidth,3)
        XCTAssertEqual(layer.boundBoneIDs,[bone])
        XCTAssertEqual(layer.bounds,art.bounds)
    }

    func testStoryDepthRackPreservesActorRegistration() throws {
        var p = Project(name:"分层推镜")
        p.fps = 24
        p.duration = 9
        let board = Self.board
        let cuts = board.cuts(9)
        let name = board.setting
        let ink = [VectorShape(fillHex:"CC8877",commands:Shapes.rect(Rect(minX:5,minY:6,maxX:100,maxY:80)))]
        p.layers = [DirectorStage.vector("远景",ink,-800),DirectorStage.vector("前景",ink,400),
                    DirectorStage.vector("角色",ink,30)]
        p.layers[0].tags = ["film-set:"+name]
        p.layers[1].tags = ["film-set:"+name,"film-original-foreground"]
        let actor = p.layers[2].id
        let before = Pose(project:p,time:0).layerTransform[actor]
        let places = Array(repeating:name,count:cuts.count)
        XCTAssertEqual(DirectorStage.foregroundFocusLocations("前景移焦，分层视差",board:board,places:places),[name])
        XCTAssertTrue(DirectorStage.foregroundFocusLocations("分层视差",board:board,places:places).isEmpty)
        let cues = try XCTUnwrap(DirectorStage.applyStageDepth("前景移焦，分层视差",board:board,cuts:cuts,places:places,in:&p))
        let shot = try XCTUnwrap(cues.first?.shot)
        let start = p.frameClock.seconds(cuts[shot].lowerBound)
        let end = p.frameClock.seconds(cuts[shot].upperBound-1)
        let lens = try XCTUnwrap(p.camera.multiplane)
        XCTAssertEqual(lens.focusDistance(at:start),7)
        XCTAssertEqual(lens.focusDistance(at:end),10)
        XCTAssertEqual(Pose(project:p,time:0).layerTransform[actor],before)
        XCTAssertEqual(Pose(project:p,time:end).depthPlanes?[p.layers[1].id]?.distance,7)
        XCTAssertGreaterThan(lens.sigma(at:7,focusDistance:10),0)
        // Typed here: Xcode 26.3's module-only pass reads these two as [Any]
        // otherwise, and the simulator acceptance stops before any test runs.
        let black:[UInt8] = Array(repeating:[UInt8(0),0,0,255],count:FilmShotPictureAudit.byteCount/4).flatMap { $0 }
        let gray:[UInt8] = Array(repeating:[UInt8(30),30,30,255],count:FilmShotPictureAudit.byteCount/4).flatMap { $0 }
        XCTAssertFalse(FilmShotPictureAudit.previewDifference(black,black))
        XCTAssertTrue(FilmShotPictureAudit.previewDifference(black,gray))
    }

    func testMultiLocationRacksKeepEditableForegroundCutoutsRegistered() throws {
        let brief = "分层视差，前景移焦"
        let board = DirectorBoard(title:"两处移焦",setting:"灯塔湾",cast:[.init(name:"林舟",design:"蓝色外衣")],shots:[
            .init(beat:"焦点从人物移到前景",lens:"全景",moves:["静候"],end:[34],weight:1),
            .init(beat:"停留",lens:"全景",moves:["静候"],end:[34],weight:1),
            .init(beat:"从前景向人物移焦",lens:"全景",moves:["静候"],end:[34],weight:1)
        ])
        let panel = "AAAAAA M 20 100 L 220 100 L 220 700 L 20 700 Z"
        let opening = "000000 M 70 200 L 160 200 L 160 400 L 70 400 Z"
        let scenery = DirectorScenery(background:"334455",pieces:[
            .init(name:"远景",paths:Array(repeating:panel,count:4)),
            .init(name:"中景",paths:Array(repeating:panel,count:4)),
            .init(name:"窗框",paths:Array(repeating:panel,count:4),foreground:true,cutouts:[opening],opacity:40)
        ])
        let places = ["东岸","东岸","西岸"]
        let cuts = board.cuts(9)
        var p = Project(name:"两处移焦")
        p.fps = 24
        p.duration = 9
        for place in Set(places).sorted() {
            for var layer in try scenery.layers(requiresFocusForeground:true) {
                layer.tags.append("film-set:"+place)
                p.layers.append(layer)
            }
        }
        XCTAssertEqual(DirectorStage.foregroundFocusLocations(brief,board:board,places:places),Set(places))
        let cues = try DirectorStage.applyStageDepth(brief,board:board,cuts:cuts,places:places,in:&p)
        XCTAssertEqual(cues,[.init(shot:0,from:.actor,to:.foreground),.init(shot:2,from:.foreground,to:.actor)])
        let saved = try ProjectFile.decode(JSONEncoder().encode(p))
        let lens = try XCTUnwrap(saved.camera.multiplane)
        let witness: [(Int,Double)] = [(0,10),(cuts[0].upperBound-1,7),(cuts[1].lowerBound,10),
                                      (cuts[2].lowerBound,7),(cuts[2].upperBound-1,10)]
        for (frame,depth) in witness {
            XCTAssertEqual(lens.focusDistance(at:saved.frameClock.seconds(frame)),depth,accuracy:1e-8)
        }
        for layer in saved.layers where layer.tags.contains("film-original-foreground") {
            let edge = try XCTUnwrap(layer.maskStencils.first)
            let matte = try XCTUnwrap(saved.layer(edge.source))
            XCTAssertEqual(edge.operation,.subtract)
            XCTAssertFalse(matte.visible)
            let pose = Pose(project:saved,time:saved.frameClock.seconds(cuts[2].lowerBound))
            XCTAssertEqual(pose.effectiveOpacity(layer),0.4,accuracy:1e-8)
            XCTAssertEqual(matte.planeDistance,layer.planeDistance)
            XCTAssertEqual(MaskStencil.coverage(layer.maskStencils) { $0 == matte.id ? 1 : 0 },0)
        }
    }

    func testRackFromForegroundToBackgroundUsesTheActualSceneryPlane() throws {
        let brief = "焦点从前景移到背景"
        let timing = DirectorBoard.CameraTiming(start:60,end:90,curve:.linear)
        let board = DirectorBoard(title:"远景移焦",setting:"灯塔湾",cast:[.init(name:"林舟",design:"蓝色外衣")],shots:[
            .init(beat:brief,lens:"全景",moves:["静候"],end:[34],weight:1,focusTiming:timing),
            .init(beat:"等待",lens:"全景",moves:["静候"],end:[34],weight:1),
            .init(beat:"收尾",lens:"全景",moves:["静候"],end:[34],weight:1)
        ])
        var p = Project(name:"远景移焦")
        p.fps = 24
        p.duration = 9
        let ink = [VectorShape(fillHex:"#336699",commands:Shapes.rect(Rect(minX:12,minY:12,maxX:98,maxY:100)))]
        p.layers = [DirectorStage.vector("底色",ink,-900),DirectorStage.vector("灯塔",ink,-899),
                    DirectorStage.vector("窗框",ink,400)]
        p.layers[0].tags = ["film-set:"+board.setting]
        p.layers[1].tags = ["film-set:"+board.setting,"film-original-set"]
        p.layers[2].tags = ["film-set:"+board.setting,"film-original-foreground"]
        let cuts = board.cuts(9), places = Array(repeating:board.setting,count:3)
        let cues = try DirectorStage.applyStageDepth(brief,board:board,cuts:cuts,places:places,in:&p)
        XCTAssertEqual(cues,[.init(shot:0,from:.foreground,to:.background,timing:timing)])
        let ramp = try XCTUnwrap(cues?.first?.window(cuts[0]))
        XCTAssertEqual(ramp,try XCTUnwrap(timing.window(cuts[0])))
        XCTAssertGreaterThan(ramp.lowerBound,cuts[0].count/2)

        let lens = try XCTUnwrap(p.camera.multiplane)
        let depth = try XCTUnwrap(p.layers[1].planeDistance)
        XCTAssertGreaterThan(depth,MultiplaneCamera.reference)
        XCTAssertEqual(lens.focusDistance(at:0),7)
        let start = p.frameClock.seconds(ramp.lowerBound), end = p.frameClock.seconds(ramp.upperBound)
        XCTAssertEqual(lens.focusDistance(at:start),7)
        XCTAssertEqual(lens.focusDistance(at:(start+end)/2),(7+depth)/2,accuracy:1e-8)
        XCTAssertEqual(lens.focusDistance(at:end),depth,accuracy:1e-8)
        XCTAssertEqual(lens.focusDistance(at:p.frameClock.seconds(cuts[0].upperBound-1)),depth,accuracy:1e-8)
        XCTAssertEqual(lens.focusDistance(at:p.frameClock.seconds(cuts[1].lowerBound)),MultiplaneCamera.reference)
    }

    func testNamedRackSelectsTheRequestedSheetsAndCarriesOpening() throws {
        let brief = "景深镜头 85mm f/2 至 f/5.6 6叶，焦点从前景「窗框」移到背景「灯塔」"
        let board = DirectorBoard(title:"海湾",setting:"港口",cast:[.init(name:"林舟",design:"蓝色外衣")],shots:[
            .init(beat:"焦点从前景移到背景",lens:"全景",moves:["静候"],end:[34],weight:1),
            .init(beat:"等待",lens:"全景",moves:["静候"],end:[34],weight:1),
            .init(beat:"收尾",lens:"全景",moves:["静候"],end:[34],weight:1)
        ])
        let places = Array(repeating:board.setting,count:3),cuts = board.cuts(9)
        let required = try XCTUnwrap(DirectorStage.focusRequirements(brief,board:board,places:places)[board.setting])
        XCTAssertEqual(required.foreground,["窗框"])
        XCTAssertEqual(required.background,["灯塔"])
        let panel = Array(repeating:"AAAAAA M 20 100 L 220 100 L 220 700 L 20 700 Z",count:3)
        let set = DirectorScenery(background:"334455",pieces:[
            .init(name:"天边",paths:panel),.init(name:"灯塔",paths:panel),
            .init(name:"树叶",paths:panel,foreground:true),
            .init(name:"窗框",paths:panel,foreground:true,cutouts:["000000 M 70 200 L 160 200 L 160 400 L 70 400 Z"])
        ])
        XCTAssertNoThrow(try set.layers(requiresFocusForeground:true,focus:required))
        XCTAssertThrowsError(try set.layers(focus:.init(foreground:["灯塔"])))
        var p = Project(name:"指定换焦层")
        p.duration = 9
        p.fps = 24
        try DirectorStage.stageLocations(places,cuts:cuts,in:&p,originalSets:[board.setting:set])
        let before = p
        let wrong = "焦点从前景「窗框」移到背景「山顶」"
        XCTAssertThrowsError(try DirectorStage.applyStageDepth(wrong,board:board,cuts:cuts,places:places,in:&p))
        XCTAssertEqual(p,before)
        _ = try DirectorStage.applyStageDepth(brief,board:board,cuts:cuts,places:places,in:&p)
        let saved = try ProjectFile.decode(JSONEncoder().encode(p))
        let lens = try XCTUnwrap(saved.camera.multiplane)
        let optics = try XCTUnwrap(lens.photoDefocus)
        XCTAssertEqual(optics.iris?.blades,6)
        XCTAssertEqual(optics.focalMM,85)
        XCTAssertEqual(optics.sensorMM,36)
        XCTAssertEqual(optics.fNumber(at:0),2,accuracy:1e-7)
        XCTAssertEqual(optics.fNumber(at:saved.frameClock.seconds(cuts[0].upperBound-1)),5.6,accuracy:1e-7)
        XCTAssertEqual(optics.fNumber(at:saved.frameClock.seconds(cuts[1].lowerBound)),2,accuracy:1e-7)
        XCTAssertThrowsError(try DirectorStage.stageOptics("景深镜头 85mm f/0.7"))
        XCTAssertThrowsError(try DirectorStage.stageOptics("景深镜头 85mm f/2 到 f/5.6"))
        XCTAssertNil(try DirectorStage.stageOptics("关闭景深，景深镜头 85mm f/4"))
        let frame = try XCTUnwrap(saved.layers.first { $0.name == "港口 · 窗框" })
        let opening = try XCTUnwrap(frame.maskStencils.first)
        XCTAssertEqual(saved.layer(opening.source)?.planeDistance,frame.planeDistance)
        XCTAssertEqual(lens.focusDistance(at:0),6,accuracy:1e-8)
        let tower = try XCTUnwrap(saved.layers.first { $0.name == "港口 · 灯塔" }?.planeDistance)
        XCTAssertEqual(lens.focusDistance(at:saved.frameClock.seconds(cuts[0].upperBound-1)),tower,accuracy:1e-8)
        XCTAssertNotEqual(saved.layers.first { $0.name == "港口 · 天边" }?.planeDistance,tower)
    }

    func testTimedCameraAndRackFocusShareTheSameShot() throws {
        let drawing = try JSONDecoder().decode(DirectorDrawing.self,from:DrawnVoiceFixture.drawing(left:false)).parts()
        let board = DirectorBoard(title:"移焦推镜",setting:"灯塔湾",cast:[.init(name:"林舟",design:"蓝色外衣")],shots:[
            .init(beat:"从窗框移焦并推进",lens:"推进",moves:["表情"],end:[34],weight:1,
                  cameraTiming:.init(start:25,end:75,curve:.easeInOut)),
            .init(beat:"等待",lens:"全景",moves:["静候"],end:[34],weight:1),
            .init(beat:"收尾",lens:"全景",moves:["静候"],end:[34],weight:1)
        ])
        let brief = "定时推进，前景移焦"
        let places = try FilmAgentStory.locations(brief,board:board)
        let cuts = board.cuts(9)
        var p = try DirectorStage.compile(board,brief:brief,seconds:9,sources:[.drawing(drawing)],
                                          original:Project(),includeScenery:false)
        let note = try DirectorStage.timedLensNotes(board,brief:brief,seconds:9,in:p)
        XCTAssertEqual(note.count,1)
        let shape = VectorShape(fillHex:"778899",commands:Shapes.rect(Rect(minX:20,minY:20,maxX:125,maxY:160)))
        var foreground = DirectorStage.vector("窗框",[shape],400)
        foreground.tags = ["film-set:"+board.setting,"film-original-foreground"]
        p.layers.append(foreground)
        let actor = try XCTUnwrap(p.layers.first { $0.name == "林舟 · 头" })
        let before = p
        XCTAssertEqual(try DirectorStage.applyStageDepth(brief,board:board,cuts:cuts,places:places,in:&p),
                       [.init(shot:0,from:.foreground,to:.actor)])
        XCTAssertEqual(try DirectorStage.timedLensNotes(board,brief:brief,seconds:9,in:p),note)
        XCTAssertEqual(p.camera.zoom,before.camera.zoom)
        XCTAssertEqual(p.camera.x,before.camera.x)
        XCTAssertEqual(p.camera.y,before.camera.y)
        for frame in 0..<cuts[0].upperBound {
            let time = p.frameClock.seconds(frame)
            let a = Pose(project:before,time:time), b = Pose(project:p,time:time)
            XCTAssertEqual(a.layerTransform[actor.id],b.layerTransform[actor.id])
            XCTAssertEqual(a.camera.zoom,b.camera.zoom)
        }
        let lens = try XCTUnwrap(p.camera.multiplane)
        XCTAssertEqual(lens.focusDistance(at:0),7)
        XCTAssertEqual(lens.focusDistance(at:p.frameClock.seconds(cuts[0].upperBound-1)),10)
    }

    func testActorAngleCutUsesOneEditableDrawingAcrossShutter() throws {
        let data = DrawnVoiceFixture.drawing(left:false)
        let decoder = JSONDecoder()
        let original = try decoder.decode(DirectorDrawing.self,from:data).parts()
        func changedHead(_ offset:Int) throws -> [DirectorPart] {
            var json = try XCTUnwrap(JSONSerialization.jsonObject(with:data) as? [String:Any])
            var pieces = try XCTUnwrap(json["pieces"] as? [[String:Any]])
            let head = try XCTUnwrap(pieces.firstIndex(where:{ $0["part"] as? String == "头" }))
            var paths = try XCTUnwrap(pieces[head]["paths"] as? [String])
            if offset == 0 {
                paths = [
                    "162238 M -92 -410 Q -111 -512 6 -510 Q 117 -512 96 -406 L 75 -355 L -78 -355 Z",
                    "EDA26E M -76 -424 Q 0 -499 76 -424 Q 65 -335 7 -331 Q -67 -335 -76 -424 Z",
                    "162238 M -86 -414 Q -79 -499 4 -487 L 87 -424 L 4 -445 L -12 -417 L -22 -440 Z",
                    "162238 M -50 -411 Q -29 -427 -15 -408 Q -31 -400 -50 -411 Z",
                    "162238 M -50 -434 L -14 -433 L -16 -430 L -43 -430 Z",
                    "162238 M 50 -411 Q 29 -427 15 -408 Q 31 -400 50 -411 Z",
                    "162238 M 50 -434 L 14 -433 L 16 -430 L 43 -430 Z",
                    "CC7056 M -13 -365 Q 0 -359 13 -365 Q 1 -354 -13 -365 Z"]
            } else if offset > 0 {
                paths = [
                    "162238 M -95 -413 Q -86 -513 0 -510 Q 94 -514 98 -427 L 71 -342 L 42 -363 L 14 -325 L -31 -351 L -48 -331 Z",
                    "354266 M -73 -452 Q -44 -501 -9 -490 L -32 -479 L -27 -471 Z",
                    "354266 M 42 -465 Q 72 -454 80 -421 L 67 -433 Z",
                    "1C2036 M -48 -392 L 3 -339 L -27 -350 Z",
                    "1C2036 M 31 -374 L 65 -399 L 45 -355 Z"]
            } else {
                // Extra small marks on an unchanged profile are not a new view.
                for i in 0..<6 {
                    let x = 20+5*i
                    paths.append("FFD3A0 M \(x) -370 L \(x+9) -370 L \(x+4) -362 Z")
                }
            }
            if offset == 0 { pieces[head]["eyeGroups"] = [[3,1,1,0],[5,1,1,0]] }
            pieces[head]["paths"] = paths
            json["pieces"] = pieces
            return try decoder.decode(DirectorDrawing.self,from:JSONSerialization.data(withJSONObject:json)).parts()
        }
        let anchor = try DirectorIdentityAnchor(parts:original)
        XCTAssertThrowsError(try anchor.validateAngle(original,against:original))
        XCTAssertThrowsError(try anchor.validateAngle(changedHead(-1),against:original))
        let copied = try changedHead(0)
        XCTAssertThrowsError(try DirectorIdentityAnchor.checkOtherView(copied,other:copied))
        let profile = try XCTUnwrap(original.first { $0.joint == "头" }).art
        let translated = profile.transformed(by:.translation(Vec2(6,-3)))
        XCTAssertFalse(DirectorIdentityAnchor.distinctPortrait(translated,from:profile))
        XCTAssertFalse(DirectorIdentityAnchor.distinctPortrait(profile.transformed(by:.scale(-0.9,1.1)),from:profile))
        XCTAssertThrowsError(try anchor.validateAngle(original.map { $0.lookingLeft() },against:original))
        let front = DirectorBoard.ActorView(actor:0,angle:.front)
        let back = DirectorBoard.ActorView(actor:0,angle:.back)
        let board = DirectorBoard(title:"前后角度",setting:"灯塔湾",cast:[.init(name:"林舟",design:"蓝色外衣")],
            shots:[nil,front,back,nil].enumerated().map { i,view in
                .init(beat:"原地第 \(i+1) 镜",lens:"全景",moves:["静候"],end:[34],weight:1,actorView:view)
            })
        let source = Project(name:"原始")
        let brief = "拍正面镜头和背面镜头"
        XCTAssertThrowsError(try DirectorStage.compile(board,brief:brief,seconds:8,sources:[.drawing(original)],original:source,includeScenery:false))
        let film = try DirectorStage.compile(board,brief:brief,seconds:8,sources:[.drawing(original)],original:source,includeScenery:false,
                                             actorAngles:[front:changedHead(0),back:changedHead(3)])
        var p = try decoder.decode(Project.self,from:JSONEncoder().encode(film))
        let base = try XCTUnwrap(p.layers.first(where:{ $0.name == "林舟" }))
        let a = try XCTUnwrap(p.layers.first(where:{ $0.tags.contains("director:angle:front") }))
        let b = try XCTUnwrap(p.layers.first(where:{ $0.tags.contains("director:angle:back") }))
        XCTAssertTrue(a.tags.contains("director:angle-owner:"+base.id.uuidString))
        let ink = try [base,a,b].map { group in
            try XCTUnwrap(p.layers.first(where:{ $0.parentID == group.id && $0.name.hasSuffix(" · 头") }))
        }
        XCTAssertEqual(ink.map { $0.tags.contains(DirectorStage.eyeTag) },[false,true,false])
        let face = try XCTUnwrap(ink[1].pointAnimation)
        let art = try XCTUnwrap(ink[1].art)
        try face.validate(for:art)
        let rest = PointEditing.points(in:art)
        for shape in [3,5] {
            XCTAssertTrue(face.keys.contains { key in
                rest.indices.contains { rest[$0].ref.shape == shape && rest[$0].position != key.positions[$0] }
            })
        }
        XCTAssertTrue(ink.allSatisfy { !$0.boundBoneIDs.isEmpty })
        let cuts = board.cuts(8)
        for (shot,expected) in [0,1,2,0].enumerated() {
            let time = p.frameClock.seconds(cuts[shot].lowerBound)
            p.camera.exposureFrameTime = time
            for offset in [-0.25,0.0,0.25] {
                let pose = Pose(project:p,time:max(0,time+offset/24))
                XCTAssertEqual(ink.indices.filter { pose.isVisible(ink[$0]) },[expected])
            }
        }
    }

    func testMotionReadbackRequiresTheIntendedJointAndStableFeet() throws {
        var before = Project(name:"姿态")
        before.fps = 24
        before.duration = 3
        let tag = "director:actor:0"
        var group = Layer(name:"林舟",kind:.group,order:0,tags:["animuse:branch-transform"])
        let root = Bone(name:"躯干",head:Vec2(400,300),length:40,tags:[tag,"director:drawn-root"])
        let upper = Bone(name:"上臂",parentID:root.id,head:Vec2(20,0),length:40,restAngle:90,tags:[tag])
        let lower = Bone(name:"前臂",parentID:upper.id,head:Vec2(40,0),length:40,tags:[tag])
        let palm = Bone(name:"手掌",parentID:lower.id,head:Vec2(40,0),length:20,tags:[tag,"director:hand"])
        let feet = (0..<2).map { i in
            Bone(name:"脚 \(i)",head:Vec2(380+Double(i)*40,550),length:20,tags:[tag,"director:foot"])
        }
        before.bones = [root,upper,lower,palm]+feet
        let bound: [(String,[UUID])] = [("躯干",[root.id]),("头",[root.id]),("手",[upper.id,lower.id,palm.id])]+feet.map { ($0.name,[$0.id]) }
        let ink = bound.enumerated().map { i, item -> Layer in
            var layer = DirectorStage.vector("林舟 · "+item.0,[VectorShape(
                fillHex:"555555",commands:Shapes.ellipse(center:Vec2(400,300),rx:24,ry:30))],i+1)
            layer.parentID = group.id
            layer.boundBoneIDs = item.1
            return layer
        }
        group.childIDs = ink.map(\.id)
        before.layers = [group]+ink
        let cut = 24..<48
        let time = before.frameClock.seconds(29)
        var candidate = before
        candidate.bones[1].anim.rotation.setKey(time:time,value:-120)
        XCTAssertNotNil(try FilmPerformanceAudit.verifies(.raiseHand,actor:0,before:before,after:candidate,cut:cut))
        XCTAssertNil(try FilmPerformanceAudit.verifies(.raiseHand,actor:0,before:before,after:before,cut:cut))
        candidate = before
        candidate.layers[1].anim.y.setKey(time:time,value:40)
        XCTAssertNotNil(try FilmPerformanceAudit.verifies(.crouch,actor:0,before:before,after:candidate,cut:cut))
        candidate.layers[0].anim.y.setKey(time:time,value:30)
        XCTAssertNil(try FilmPerformanceAudit.verifies(.crouch,actor:0,before:before,after:candidate,cut:cut))
        candidate = before
        candidate.layers[2].anim.rotation.setKey(time:time,value:12)
        XCTAssertNotNil(try FilmPerformanceAudit.verifies(.nod,actor:0,before:before,after:candidate,cut:cut))
        XCTAssertNil(try FilmPerformanceAudit.verifies(.shakeHead,actor:0,before:before,after:candidate,cut:cut))
        var speaking = before
        let headID = speaking.layers[2].id
        let mouthParent = Layer(name:"林舟 · 面部",kind:.group,parentID:group.id,childIDs:[headID])
        speaking.layers[0].childIDs[1] = mouthParent.id
        speaking.layers[2].parentID = mouthParent.id
        speaking.layers.append(mouthParent)
        var shake = speaking
        let face = try XCTUnwrap(shake.layerIndex(mouthParent.id))
        shake.layers[face].anim.rotation.setKey(time:speaking.frameClock.seconds(26),value:12,easing:.segmentStep)
        shake.layers[face].anim.rotation.setKey(time:speaking.frameClock.seconds(35),value:-13,easing:.segmentStep)
        XCTAssertNotNil(try FilmPerformanceAudit.verifies(.shakeHead,actor:0,before:speaking,after:shake,cut:cut))
        XCTAssertFalse(FilmPerformanceAudit.Motion.shakeHead.requested(in:"别摇头"))
        XCTAssertFalse(FilmPerformanceAudit.Motion.raiseHand.requested(in:"不要抬手"))
        XCTAssertFalse(FilmPerformanceAudit.Motion.nod.requested(in:"点头幅度小一点"))
        XCTAssertTrue(FilmPerformanceAudit.Motion.raiseHand.requested(in:"让林舟抬起右手，然后收回"))
    }

    func testListenerReactionWritesOnlyTheNamedHead() throws {
        var board = Self.board
        let decode = JSONDecoder()
        let first = try decode.decode(DirectorDrawing.self,from:DrawnVoiceFixture.drawing(left:false)).parts()
        let second = try decode.decode(DirectorDrawing.self,from:DrawnVoiceFixture.drawing(left:true)).parts()
        let input = Project(name:"原画反应")
        let sources: [DirectorStage.Source] = [.drawing(first),.drawing(second)]
        let base = try DirectorStage.compile(board,brief:"灯塔湾",seconds:12,sources:sources,original:input,includeScenery:false)
        board.shots[1].listenerReaction = .init(actor:0,toward:1)
        let edit = try DirectorStage.compile(board,brief:"灯塔湾",seconds:12,sources:sources,original:input,includeScenery:false)
        func head(_ p:Project,_ name:String) throws -> Layer {
            try XCTUnwrap(p.layers.first { $0.name == name+" · 头" })
        }
        let cut = board.cuts(12)[1]
        let t = edit.frameClock.seconds(cut.lowerBound+cut.count/2)
        let a = try head(base,"林舟"), b = try head(edit,"林舟")
        XCTAssertEqual(b.anim.rotation.value(at:t)-a.anim.rotation.value(at:t),12,accuracy:0.15)
        for f in [cut.lowerBound,cut.upperBound-1] {
            let s = edit.frameClock.seconds(f)
            XCTAssertEqual(b.anim.rotation.value(at:s),a.anim.rotation.value(at:s),accuracy:0.001)
        }
        // Fresh production assigns fresh key IDs. All curve parameters must
        // match after aligning IDs by key index.
        func aligned<T>(_ animation:T, with reference:T, tracks:[WritableKeyPath<T,Track>]) -> T {
            var copy = animation
            for path in tracks {
                var track = copy[keyPath:path]
                let other = reference[keyPath:path]
                for i in track.keys.indices where other.keys.indices.contains(i) {
                    track.keys[i].id = other.keys[i].id
                }
                copy[keyPath:path] = track
            }
            return copy
        }
        let other = try head(base,"阿洛").anim
        XCTAssertEqual(aligned(try head(edit,"阿洛").anim,with:other,
                               tracks:[\.x,\.y,\.rotation,\.scaleX,\.scaleY,\.opacity,\.switchIndex]),other)
        XCTAssertEqual(aligned(edit.camera,with:base.camera,tracks:[\.zoom,\.x,\.y]),base.camera)
        let finding = DirectorVisualReview.Shot(shot:2,issues:[.action],gestures:[.init(actor:0,gain:.softer)])
        let repair = try DirectorShotRepair.plan([finding],board:board,brief:"灯塔湾")
        var repaired = try DirectorStage.compile(board,brief:"灯塔湾",seconds:12,sources:sources,
            original:input,includeScenery:false,shotRepair:repair)
        let revised = try head(repaired,"林舟")
        XCTAssertEqual(revised.anim.rotation.value(at:t)-a.anim.rotation.value(at:t),8.4,accuracy:0.15)
        XCTAssertThrowsError(try DirectorStage.gestureNotes(board,seconds:12,in:repaired))
        let drawing = try decode.decode(DirectorDrawing.Speaking.self,from:DrawnVoiceFixture.drawing(left:false)).checked()
        let target = try FilmAgentStory.prepareSpeaker("林舟",drawnMouths:drawing.poses,in:&repaired)
        board.shots[1].listenerReaction?.expression = "开心"
        _ = try FilmAgentStory.performDrawing(target,for:0,name:"林舟",guide:drawing.guide,cuts:board.cuts(12),
            slots:[],roles:[:],shots:board.shots,repair:repair,in:&repaired)
        let eyes = try XCTUnwrap(repaired.layers.first { $0.name == "林舟 · 眼神" })
        XCTAssertEqual(eyes.anim.scaleY.value(at:t),1-0.48*0.7,accuracy:0.001)
        XCTAssertNoThrow(try DirectorStage.gestureNotes(board,seconds:12,repair:repair,in:repaired))
        XCTAssertThrowsError(try DirectorShotRepair(gestures:[1:[1:.stronger]]).validate(board:board,brief:"灯塔湾"))
        XCTAssertThrowsError(try DirectorShotRepair(gestures:[1:[0:.earlier]]).validate(board:board,brief:"灯塔湾"))
        board.shots[1].listenerReaction?.timing = .init(start:5,peak:40,release:70,end:95)
        XCTAssertThrowsError(try DirectorShotRepair.plan([finding],board:board,brief:"灯塔湾"))
        board.shots[1].listenerReaction = .init(actor:0,toward:0)
        XCTAssertThrowsError(try board.checked(brief:"灯塔湾"))
    }

    func testTimedPartnerAndListenerSurviveNativeStaging() throws {
        var board = Self.board
        board.shots[1].lens = "全景"
        board.shots[1].moves = ["表情","点头"]
        board.shots[1].gestureTiming = [.init(actor:1,start:0,end:56,strength:80)]
        let decode = JSONDecoder()
        let a = try decode.decode(DirectorDrawing.self,from:DrawnVoiceFixture.drawing(left:false)).parts()
        let b = try decode.decode(DirectorDrawing.self,from:DrawnVoiceFixture.drawing(left:true)).parts()
        func staged(_ value:DirectorBoard) throws -> Project {
            try DirectorStage.compile(value,brief:"灯塔湾",seconds:12,sources:[.drawing(a),.drawing(b)],
                                      original:Project(name:"双人反应"),includeScenery:false)
        }
        let base = try staged(board)
        board.shots[1].listenerReaction = .init(actor:0,toward:1,
            timing:.init(start:34,peak:54,release:71,end:95,strength:65))
        let cut = board.cuts(12)[1]
        let window = try XCTUnwrap(board.shots[1].reactionWindow(cut))
        let edit = try staged(board)
        let notes = try DirectorStage.gestureNotes(board,seconds:12,in:edit)
        XCTAssertTrue(notes.contains { $0.contains("林舟 → 阿洛") })
        XCTAssertTrue(notes.contains { $0.contains("阿洛 · 点头") })
        for name in ["林舟","阿洛"] {
            let before = try XCTUnwrap(base.layers.first { $0.name == name+" · 头" })
            let after = try XCTUnwrap(edit.layers.first { $0.name == name+" · 头" })
            for frame in cut {
                let t = edit.frameClock.seconds(frame)
                let delta = after.anim.rotation.value(at:t)-before.anim.rotation.value(at:t)
                XCTAssertEqual(delta,name == "林舟" ? window.tilt(frame) : 0,accuracy:1e-6)
            }
        }
        var corrupt = edit
        let head = try XCTUnwrap(corrupt.layers.firstIndex { $0.name == "林舟 · 头" })
        corrupt.layers[head].anim.rotation.setKey(time:edit.frameClock.seconds(window.hold),value:0,easing:.linear)
        XCTAssertThrowsError(try DirectorStage.gestureNotes(board,seconds:12,in:corrupt))
        XCTAssertThrowsError(try board.validateGestures(brief:"灯塔湾",seconds:12,imported:[0]))
        board.shots[1].lens = "对手"
        XCTAssertThrowsError(try board.checked(brief:"灯塔湾"))
    }

    func testRetakePreservesMeasuredHandContact() throws {
        var p = Project(name:"双人手部接触")
        for i in 0...1 {
            let bone = Bone(name:"手 \(i)",head:Vec2(Double(i)*4,0),length:20,
                            tags:["director:actor:\(i)","director:hand"])
            p.bones.append(bone)
            var ink = DirectorStage.vector("手部原画 \(i)",[VectorShape(
                fillHex:"E8C39A",commands:Shapes.ellipse(center:Vec2(20,0),rx:10,ry:10))],i)
            ink.boundBoneIDs = [bone.id]
            p.layers.append(ink)
        }
        let cut = 24..<48
        let contact = try XCTUnwrap(FilmPerformanceAudit.confirmedHandshake(in:p,cut:cut))
        XCTAssertEqual(contact.frames,24..<27)
        var candidate = p
        let frames = contact.frames
        candidate.layers[1].anim.x.setKey(time:p.frameClock.seconds(frames.lowerBound+1),value:40)
        XCTAssertThrowsError(try FilmPerformanceAudit.preserves([contact],cut:cut,before:p,after:candidate))
        XCTAssertNoThrow(try FilmPerformanceAudit.preserves([contact],cut:cut,before:p,after:p))
    }

    func testSeriesContinuityRestoresOldAssetsAndRejectsReopenedThreads() throws {
        var first = Self.board
        first.shots[0].prop = "铜钥匙"
        first.shots[0].carry = 0
        first.plotThreads = [.init(id:"locked_door",shot:1,outcome:.open)]
        let identity = UUID()
        let empty = Set<String>()
        let places = Array(repeating:"灯塔湾",count:first.shots.count)
        let initial = FilmSeriesContinuity.snapshot(board:first,locations:places,identities:[0:identity],known:empty)
        let restored = try JSONDecoder().decode(FilmSeriesContinuity.State.self,from:JSONEncoder().encode(initial))
        XCTAssertEqual(restored.actors[0].id,identity)
        XCTAssertEqual(restored.props.first?.holder,"林舟")
        var insert=first
        insert.shots[1].prop="铜钥匙"
        var moved=places
        moved[moved.count-1]="雨巷"
        let recap=FilmSeriesContinuity.snapshot(board:insert,locations:moved,identities:[:],known:empty)
        XCTAssertEqual(recap.props.first?.holder,"林舟")
        XCTAssertEqual(recap.props.first?.location,"雨巷")
        let owners=FilmSeriesContinuity.knownHolders([restored,recap])
        XCTAssertTrue(FilmSeriesContinuity.handoffWarnings(first,prior:owners).isEmpty)
        insert.shots[0].carry=1
        XCTAssertEqual(FilmSeriesContinuity.handoffWarnings(insert,prior:owners)[0]?.count,1)
        let unrelated = FilmSeriesContinuity.snapshot(board:Self.board,locations:places,identities:[:],known:empty)
        let prior = [restored,unrelated]
        let known = Set(FilmSeriesContinuity.openThreads(prior).keys)
        XCTAssertEqual(known,["locked_door"])
        XCTAssertTrue(FilmSeriesContinuity.context(prior,upcoming:"铜钥匙").contains("Prop 铜钥匙: place 灯塔湾, holder 林舟"))
        var last = Self.board
        last.plotThreads = [.init(id:"another_door",shot:1,outcome:.resolve)]
        XCTAssertThrowsError(try FilmSeriesContinuity.validate(last,known:known))
        last.plotThreads = [.init(id:"locked_door",shot:1,outcome:.resolve)]
        try FilmSeriesContinuity.validate(last,known:known)
        let final = FilmSeriesContinuity.snapshot(board:last,locations:places,identities:[0:identity],known:known)
        XCTAssertTrue(FilmSeriesContinuity.openThreads(prior+[final]).isEmpty)
        XCTAssertThrowsError(try FilmSeriesContinuity.validate(first,known:empty,used:known))
    }

    func testDuelRetakeChangesOnlyRequestedStrikeAndPreservesFeet() throws {
        let places = [39,61]
        var exchange = DirectorBoard.Shot(beat:"林舟出拳，阿洛闪避后还击",lens:"双人",moves:["反击","闪避"],end:places,weight:1)
        exchange.duel = .init(counter:true)
        var board = DirectorBoard(title:"试招",setting:"庭院",cast:Self.board.cast,shots:[
            .init(beat:"两人走近",lens:"全景",moves:["前行","前行"],end:places,weight:1),
            exchange,.init(beat:"两人收势",lens:"全景",moves:["静候","静候"],end:places,weight:1)])
        let brief = "庭院里两人走近，林舟出拳，阿洛闪避后还击，林舟躲开。"
        let sources:[DirectorStage.Source] = try [false,true].map { left in
            let parts = try JSONDecoder().decode(DirectorDrawing.self,from:DrawnVoiceFixture.drawing(left:left)).parts()
            return .drawing(parts)
        }
        func render(_ repair:DirectorShotRepair?) throws -> Project {
            try DirectorStage.compile(board,brief:brief,seconds:6,sources:sources,original:Project(),
                                      includeScenery:false,shotRepair:repair)
        }
        let original = try render(nil)
        let repair = DirectorShotRepair(gestures:[1:[0:.softer]])
        let revised = try render(repair)
        let cut = board.cuts(6)[1]
        let beats = exchange.duelBeats(cut)
        XCTAssertEqual(DirectorStage.duelNotes(board,seconds:6,in:revised).count,2)
        func rotation(_ project:Project,_ actor:Int,_ frame:Int) throws -> Double {
            let name = board.cast[actor].name+" · 躯干"
            let torso = try XCTUnwrap(project.layers.first { $0.name == name })
            return torso.anim.rotation.value(at:project.frameClock.seconds(frame))
        }
        for beat in beats {
            let before = try rotation(original,beat.actor,beat.peak)
            let after = try rotation(revised,beat.actor,beat.peak)
            XCTAssertGreaterThan(abs(before),5)
            XCTAssertEqual(after,before*(beat.actor == 0 ? 0.7 : 1),accuracy:1e-6)
            XCTAssertEqual(try rotation(revised,beat.actor,beat.end),0,accuracy:1e-6)
        }
        for (i,role) in board.cast.enumerated() {
            let root = try XCTUnwrap(revised.layers.first { $0.name == role.name })
            for frame in cut {
                let time = revised.frameClock.seconds(frame)
                XCTAssertEqual(root.anim.x.value(at:time),Double(places[i])*19.2,accuracy:1e-6)
                XCTAssertEqual(root.anim.y.value(at:time),root.anim.y.value(at:revised.frameClock.seconds(cut.lowerBound)),accuracy:1e-6)
            }
        }
        XCTAssertThrowsError(try board.validateGestures(brief:brief,seconds:6,imported:[0]))
        XCTAssertThrowsError(try DirectorShotRepair(gestures:[1:[0:.later]]).validate(board:board,brief:brief))
        board.shots[1].duel = .init(counter:false)
        XCTAssertThrowsError(try DirectorShotRepair(gestures:[1:[1:.softer]]).validate(board:board,brief:brief))
        board.shots[1].end = [38,62]
        XCTAssertThrowsError(try board.validateGestures(brief:brief,seconds:6))
    }

    func testLocalPopsStayInsideTheShotAndProvideScrubFrames() throws {
        typealias Audit = FilmShotPictureAudit
        let audit = try FilmDeliveryAudit(duration:1)
        func image(_ tiles:Set<Int>) -> [UInt8] {
            var bytes = [UInt8]()
            for y in 0..<36 {
                for x in 0..<64 {
                    let shade:UInt8 = tiles.contains((y/4)*16+x/4) ? 220 : (x<32 ? 30 : 80)
                    bytes += [shade,shade,shade,255]
                }
            }
            return bytes
        }
        let base = image([])
        func inspect(_ changed:Set<Int>,_ range:Range<Int>,cuts:[Int] = [0,24]) throws -> [Audit.Finding] {
            let outlier = image(changed)
            let frames = (0..<24).map { range.contains($0) ? outlier : base }
            let saved = Dictionary(uniqueKeysWithValues:try audit.samples(starts:cuts).map { ($0,frames[$0]) })
            let results = try Audit.review(audit:audit,starts:cuts,pictures:saved,
                allSolids:frames.map(Audit.solid),motion:frames.map(Audit.MotionSignature.make))
            return results.filter { $0.kind == .localPop }
        }
        let cluster:Set<Int> = [33,34,49,50]
        let pops = try inspect(cluster,7..<9)
        XCTAssertEqual(pops,[.init(shot:1,first:7,last:8,kind:.localPop,sampled:false,region:"画面左侧")])
        let check = Audit.checkpoints(pops,starts:[0,24])
        XCTAssertEqual(check[1],[6,7,8,9])
        var report = FilmDeliveryReport(frames:24,elapsed:1,phases:[],processPeakBytes:nil,
            audioCompared:false,visualSamples:nil,dialogueSamples:nil,previewCompared:nil,perShot:[:])
        let legacy = try JSONDecoder().decode(FilmDeliveryReport.self,from:JSONEncoder().encode(report))
        XCTAssertTrue(legacy.pictureFrames(shot:1,cut:0..<24,total:24).isEmpty)
        report.pictureChecks = check
        let saved = try JSONDecoder().decode(FilmDeliveryReport.self,from:JSONEncoder().encode(report))
        XCTAssertEqual(saved.pictureFrames(shot:1,cut:0..<24,total:24),[6,7,8,9])
        XCTAssertTrue(saved.pictureFrames(shot:1,cut:0..<8,total:24).isEmpty)
        XCTAssertTrue(saved.pictureFrames(shot:1,cut:0..<24,total:48).isEmpty)
        XCTAssertEqual(try inspect(cluster,7..<8).count,1)
        XCTAssertTrue(try inspect(cluster,7..<10).isEmpty)
        XCTAssertTrue(try inspect(cluster,7..<9,cuts:[0,8,24]).isEmpty)
        XCTAssertTrue(try inspect([15,16,31,32],7..<8).isEmpty)
        XCTAssertTrue(try inspect([5,33,55,68],7..<8).isEmpty)
        XCTAssertTrue(try inspect(Set(0..<144),7..<8).isEmpty)
    }

    func testDecodedPictureAuditFlagsDetailedFlashWithinShot() throws {
        let audit = try FilmDeliveryAudit(duration:1)
        func picture(_ offset:Int) -> [UInt8] {
            (0..<(FilmShotPictureAudit.byteCount/4)).flatMap { i -> [UInt8] in
                let shade = UInt8((i % FilmShotPictureAudit.width < 32 ? 30 : 80)+offset)
                return [shade,shade,shade,255]
            }
        }
        let ordinary = picture(0), outlier = picture(100)
        let frames = (0..<24).map { $0 == 5 ? outlier : ordinary }
        let samples = try audit.samples(starts:[0,24])
        let pictures = Dictionary(uniqueKeysWithValues:samples.map { ($0,frames[$0]) })
        let findings = try FilmShotPictureAudit.review(audit:audit,starts:[0,24],pictures:pictures,
            allSolids:frames.map(FilmShotPictureAudit.solid),motion:frames.map(FilmShotPictureAudit.MotionSignature.make))
        XCTAssertEqual(findings.filter { $0.kind == .flash },
                       [.init(shot:1,first:5,last:5,kind:.flash,sampled:false)])
    }

    func testNovelAdaptationRetainsWordsAndReportsOriginalRanges() throws {
        let raw = "小说成片：12秒，【车站】林舟站住，接近窗边。灯光熄灭。雨停了。"
        let source = try DirectorNovelAdaptation.Source(raw)
        let changes = DirectorNovelAdaptation(edits:[
            .init(event:1,operation:.split,clause:1), .init(event:2,operation:.mergeNext,clause:nil)
        ])
        let result = try source.apply(changes)
        XCTAssertEqual(result.text,"小说成片：12秒，【车站】林舟站住。接近窗边。灯光熄灭，雨停了。")
        let original = raw as NSString
        XCTAssertEqual(result.source.map { group in group.map {
            original.substring(with:NSRange(location:$0.start,length:$0.length))
        } }, [["12秒，【车站】林舟站住"],["接近窗边"],["灯光熄灭","雨停了"]])
        XCTAssertThrowsError(try source.apply(.init(edits:[
            .init(event:1,operation:.mergeNext,clause:nil), .init(event:2,operation:.split,clause:1)
        ])))
    }

    func testLongNovelKeepsChapterOrderAndCompleteDialogue() throws {
        let first = "第一章 夜船\n" + Array(repeating:"林舟望向海面。",count:19).joined()
        let second = "第二章 岸边\n阿洛说：“你来了。请坐。”林舟点头。\n林舟拾起一盏灯。"
        let plan = try FilmEpisodePlan(first+"\n"+second)
        XCTAssertEqual(plan.episodes.count,3)
        XCTAssertEqual(plan.episodes.map(\.heading),["第一章 夜船","第一章 夜船","第二章 岸边"])
        XCTAssertEqual(plan.episodes.map(\.body).joined(),Array(repeating:"林舟望向海面。",count:19).joined()
            + "阿洛说：“你来了。请坐。”林舟点头。\n林舟拾起一盏灯。")
        for episode in plan.episodes {
            XCTAssertLessThanOrEqual(episode.body.utf8.count,2500)
            XCTAssertTrue((8...60).contains(episode.seconds))
            let voice = try FilmAgentStory.VoicePlan.parse("小说成片："+episode.body)
            XCTAssertLessThanOrEqual(voice.beatCount,13)
        }
        XCTAssertThrowsError(try FilmEpisodePlan("闭合之前的台词：“"+String(repeating:"等待",count:600)))
    }

    func testShotMotionRetakePreservesNonlinearCurvesOutsideCut() throws {
        var p = Project(name:"三镜")
        p.fps = 24; p.duration = 3
        var bone = Bone(name:"手腕",head:Vec2(220,400),length:60)
        bone.anim.rotation.setKey(time:0,value:5,easing:.easeInOut)
        bone.anim.rotation.setKey(time:3,value:60,easing:.linear)
        p.bones = [bone]
        let shape = VectorShape(fillHex:"#FF4422",commands:Shapes.rect(Rect(minX:220,minY:400,maxX:275,maxY:430)))
        let art = VectorArt(shapes:[shape])
        p.layers = [Layer(name:"手",kind:.vector,art:art,bounds:art.bounds,boundBoneIDs:[bone.id],bindingMode:.rigid)]
        let markers = (0..<3).map { Marker(time:Double($0),name:"镜 \($0+1)") }
        p.markers = markers
        p.productionSource = .init(text:"三镜",shots:markers.enumerated().map {
            .init(marker:$0.element.id,frames:($0.offset*24)..<(($0.offset+1)*24),source:[],canReframe:false)
        })
        let cut = 24..<48
        let roster = ShotMotionRetake.targets(in:p,cut:cut)
        let rotation = try XCTUnwrap(roster.firstIndex { $0.row == .bone(bone.id,.rotation) })
        let edit = ShotMotionRetake(changes:[.init(channel:rotation+1,keys:[.init(frame:12,delta:30)])])
        let repaired = try edit.applying(to:p,cut:cut,roster:roster)
        XCTAssertEqual(repaired.layers,p.layers)
        XCTAssertEqual(repaired.markers,p.markers)
        XCTAssertEqual(repaired.audioArrangement,p.audioArrangement)
        for step in 0...144 {
            let time = Double(step)/48
            if time <= 1 || time >= 47.0/24 {
                XCTAssertEqual(repaired.bones[0].anim.rotation.value(at:time),
                               p.bones[0].anim.rotation.value(at:time),accuracy:1e-7)
            }
        }
        XCTAssertNotEqual(repaired.bones[0].anim.rotation.value(at:1.5),p.bones[0].anim.rotation.value(at:1.5))
        var reopened = try ProjectFile.decode(JSONEncoder().encode(repaired))
        XCTAssertEqual(reopened.productionSource?.shots[1].motionVersions?.count,1)
        // An edit on a separate track after the shot was reviewed survives the restore.
        reopened.layers[0].anim.opacity.setKey(time:2.5,value:0.5)
        let restored = try FilmShotVersions.restoreLast(1,in:reopened)
        XCTAssertEqual(restored.bones,p.bones)
        XCTAssertEqual(restored.layers,reopened.layers)
        XCTAssertNil(restored.productionSource?.shots[1].motionVersions)
        let restoredOnDisk = try ProjectFile.decode(JSONEncoder().encode(restored))
        let redone = try FilmShotVersions.redoLast(1,in:restoredOnDisk)
        XCTAssertEqual(redone.bones,repaired.bones)
        XCTAssertEqual(redone.layers,reopened.layers)
        XCTAssertNil(redone.productionSource?.shots[1].undoneMotionVersions)
        var sameShotEdit = reopened
        sameShotEdit.bones[0].anim.rotation.setKey(time:1.6,value:31)
        XCTAssertThrowsError(try FilmShotVersions.restoreLast(1,in:sameShotEdit))
        var manual = restoredOnDisk
        manual.bones[0].anim.rotation.setKey(time:1.6,value:20)
        XCTAssertThrowsError(try FilmShotVersions.redoLast(1,in:manual))
        let invalid = ShotMotionRetake(changes:[.init(channel:rotation+1,keys:[.init(frame:23,delta:30)])])
        XCTAssertThrowsError(try invalid.applying(to:p,cut:cut,roster:roster))
    }

    func testRetakeRefusesLiveWardrobeLeakAfterAnOtherwiseExactCut() throws {
        var p = Project(name:"三镜连续披风")
        p.fps = 24; p.duration = 3
        let clock = p.frameClock
        let bone = Bone(name:"披风钉点",head:Vec2(100,100),length:20)
        var root = Layer(name:"林舟",kind:.group)
        root.tags = ["director:drawn-rig"]
        let art = VectorArt(shapes:[VectorShape(fillHex:"884422",
            commands:Shapes.rect(Rect(minX:100,minY:100,maxX:170,maxY:300)))])
        var cape = Layer(name:"林舟的披风",kind:.vector,parentID:root.id,art:art,
                         bounds:art.bounds,boundBoneIDs:[bone.id],bindingMode:.rigid)
        root.childIDs = [cape.id]
        cape.tags = [LiveCloth.enabled,LiveCloth.role+"披风",LiveCloth.floorTag+"900"]
        let rest = PointEditing.points(in:art).map(\.position)
        var poses = VectorPointAnimation(art:art)
        poses.keys = (0..<72).map { VectorPointKey(time:clock.seconds($0),positions:rest,easing:.linear,hold:$0==47) }
        cape.pointAnimation = poses
        p.bones = [bone]; p.layers = [root,cape]
        let markers = (0..<3).map { Marker(time:Double($0),name:"\($0+1) · 连续镜") }
        p.markers = markers
        p.productionSource = .init(text:"三镜连续披风",shots:markers.enumerated().map {
            .init(marker:$0.element.id,frames:($0.offset*24)..<(($0.offset+1)*24),source:[],canReframe:false)
        })
        p.camera.exposure = FilmExposure(angle:360,samples:4,grain:0,profile:.sine,readout:1)
        let cut = 24..<48
        let roster = ShotMotionRetake.targets(in:p,cut:cut)
        let slot = try XCTUnwrap(roster.firstIndex { $0.row == .layer(root.id,.x) })
        let edit = ShotMotionRetake(changes:[.init(channel:slot+1,keys:[.init(frame:19,delta:55)])])
        let safe = try edit.applying(to:p,cut:cut,roster:roster)
        XCTAssertEqual(safe.layers[1],p.layers[1])
        XCTAssertEqual(safe.camera.exposure,p.camera.exposure)
        XCTAssertEqual(safe.markers,p.markers)

        // A later wardrobe edit joins the cuts. The version still has every
        // expected stored key, and no outside track/pivot moves at frame 49.
        // The live vector geometry DOES move in shot 3.
        var original = p, changed = safe
        original.layers[1].pointAnimation?.keys[47].hold = false
        changed.layers[1].pointAnimation?.keys[47].hold = false
        let a = Pose(project:original,time:clock.seconds(48)), b = Pose(project:changed,time:clock.seconds(48))
        XCTAssertEqual(a.layerTransform[cape.id],b.layerTransform[cape.id])
        let u = try XCTUnwrap(VectorPointPose(layer:original.layers[1],pose:a)?.local)
        let v = try XCTUnwrap(VectorPointPose(layer:changed.layers[1],pose:b)?.local)
        XCTAssertNotEqual(u,v)
        XCTAssertThrowsError(try edit.applying(to:original,cut:cut,roster:roster)) {
            XCTAssertTrue($0.localizedDescription.contains("服饰随动会变化"))
        }
        XCTAssertThrowsError(try FilmShotVersions.restoreLast(1,in:changed)) {
            XCTAssertTrue($0.localizedDescription.contains("服饰随动会变化"))
        }
        var restored = try FilmShotVersions.restoreLast(1,in:safe)
        restored.layers[1].pointAnimation?.keys[47].hold = false
        XCTAssertThrowsError(try FilmShotVersions.redoLast(1,in:restored)) {
            XCTAssertTrue($0.localizedDescription.contains("服饰随动会变化"))
        }
        let early = ShotMotionRetake(changes:[.init(channel:slot+1,keys:[
            .init(frame:6,delta:55),.init(frame:10,delta:0)
        ])])
        let isolated = try early.applying(to:original,cut:cut,roster:roster)
        XCTAssertEqual(isolated.layers[1],original.layers[1])
        XCTAssertEqual(isolated.camera.exposure,original.camera.exposure)
        XCTAssertEqual(isolated.productionSource?.shots[1].motionVersions?.count,1)
    }

    func testWorldIKRetakeReachesExactCanvasPointAndRestoresBothAxes() throws {
        var p = Project(name:"三镜手势")
        p.fps = 24; p.duration = 3
        let upper = Bone(name:"上臂",head:Vec2(100,120),length:85)
        var tip = Bone(name:"前臂",parentID:upper.id,head:Vec2(85,0),length:80)
        var handle = Bone(name:"手掌手柄",head:Vec2(233,176),length:14)
        handle.isIKTarget = true
        tip.ikTargetID = handle.id
        p.bones = [upper,tip,handle]
        let art = VectorArt(shapes:[VectorShape(fillHex:"#EE7733",
            commands:Shapes.rect(Rect(minX:145,minY:110,maxX:252,maxY:135)))])
        p.layers = [Layer(name:"袖口",kind:.vector,art:art,bounds:art.bounds,
                          boundBoneIDs:[tip.id],bindingMode:.rigid)]
        let markers = (0..<3).map { Marker(time:Double($0),name:"镜 \($0+1)") }
        p.markers = markers
        p.productionSource = .init(text:"三镜手势",shots:markers.enumerated().map {
            .init(marker:$0.element.id,frames:($0.offset*24)..<(($0.offset+1)*24),source:[],canReframe:false)
        })
        let cut = 24..<48
        let roster = ShotMotionRetake.targets(in:p,cut:cut)
        let x = try XCTUnwrap(roster.firstIndex { $0.row == .bone(handle.id,.x) })
        let y = try XCTUnwrap(roster.firstIndex { $0.row == .bone(handle.id,.y) })
        XCTAssertTrue(ShotMotionRetake.input("伸手",cut:cut,roster:roster,project:p).contains("WORLD IK"))
        let knot = ShotMotionRetake.Knot(frame:12,curve:.linear,world:.init(x:195,y:210))
        let plan = ShotMotionRetake(changes:[.init(channel:x+1,keys:[knot])])
        let edited = try plan.applying(to:p,cut:cut,roster:roster)
        let peak = Pose(project:edited,time:edited.frameClock.seconds(36))
        XCTAssertLessThan(peak.boneTail(tip).distance(to:Vec2(195,210)),1e-5)
        let reloaded = try ProjectFile.decode(JSONEncoder().encode(edited))
        let undone = try FilmShotVersions.restoreLast(1,in:reloaded)
        XCTAssertEqual(undone.bones,p.bones)
        let redone = try FilmShotVersions.redoLast(1,in:undone)
        XCTAssertEqual(redone.bones,edited.bones)
        let conflict = ShotMotionRetake(changes:[.init(channel:x+1,keys:[knot]),.init(channel:y+1,keys:[.init(frame:12,delta:5)])])
        XCTAssertThrowsError(try conflict.applying(to:p,cut:cut,roster:roster))
        let unreachable = ShotMotionRetake(changes:[.init(channel:x+1,keys:[.init(frame:12,world:.init(x:390,y:200))])])
        XCTAssertThrowsError(try unreachable.applying(to:p,cut:cut,roster:roster))

        // The live chain switches away from its fallback before this shot.
        // The chosen target has its own motion under the requested hold.
        var chainProject = p
        let shoulder = Bone(name:"肩胛",head:Vec2(70,120),length:30)
        var live = Bone(name:"当前手掌",head:Vec2(212,182),length:12)
        live.isIKTarget = true
        live.anim.x.setKey(time:1,value:0,easing:.linear)
        live.anim.x.setKey(time:2,value:18,easing:.linear)
        var chain = IKChain(count:3)
        chain.cuts = [.init(time:0.9,targetID:live.id),.init(time:2,targetID:handle.id)]
        chainProject.bones[0].parentID = shoulder.id
        chainProject.bones[0].head = Vec2(30,0)
        chainProject.bones[1].ikChain = chain
        chainProject.bones += [shoulder,live]
        let targets = ShotMotionRetake.targets(in:chainProject,cut:cut)
        let chosen = try XCTUnwrap(targets.firstIndex { $0.row == .bone(live.id,.x) })
        XCTAssertTrue(ShotMotionRetake.input("手停住",cut:cut,roster:targets,project:chainProject).contains("WORLD IK joints=3"))
        let pin = ShotMotionRetake(changes:[.init(channel:chosen+1,keys:[
            .init(frame:6,holdUntil:15,world:.init(x:195,y:210))
        ])])
        let held = try pin.applying(to:chainProject,cut:cut,roster:targets)
        let driven = try XCTUnwrap(held.bone(tip.id))
        for f in 30...39 {
            let pose = Pose.unprojected(project:held,time:held.frameClock.seconds(f))
            XCTAssertLessThan(pose.boneHead(live).distance(to:Vec2(195,210)),1e-5)
            XCTAssertLessThan(pose.boneTail(driven).distance(to:Vec2(195,210)),2)
        }
        XCTAssertEqual(try FilmShotVersions.restoreLast(1,in:held).bones,chainProject.bones)
        var mixed = chainProject
        var blend = chain
        blend.cuts[0] = .init(time:0.9,targets:[.init(id:live.id,weight:3),.init(id:handle.id)],fade:nil)
        mixed.bones[1].ikChain = blend
        let group = ShotMotionRetake.targets(in:mixed,cut:cut)
        let anchor = try XCTUnwrap(group.firstIndex { $0.row == .bone(live.id,.x) })
        let other = try XCTUnwrap(group.firstIndex { $0.row == .bone(handle.id,.x) })
        let prompt = ShotMotionRetake.input("保持手势",cut:cut,roster:group,project:mixed)
        XCTAssertTrue(prompt.contains("WORLD IK joints=3 handles=2"))
        let groupEdit = ShotMotionRetake.Change(channel:anchor+1,keys:pin.changes[0].keys)
        let together = try ShotMotionRetake(changes:[groupEdit]).applying(to:mixed,cut:cut,roster:group)
        let atStart = Pose.unprojected(project:mixed,time:1.25)
        let offset = atStart.boneHead(live)-atStart.boneHead(handle)
        for f in 30...39 {
            let pose = Pose.unprojected(project:together,time:together.frameClock.seconds(f))
            let a = pose.boneHead(live),b = pose.boneHead(handle)
            XCTAssertLessThan((a-b).distance(to:offset),1e-6)
            XCTAssertLessThan((a*0.75+b*0.25).distance(to:Vec2(195,210)),1e-6)
            XCTAssertLessThan(pose.boneTail(driven).distance(to:Vec2(195,210)),2)
        }
        XCTAssertEqual(together.bones[1].ikChain,blend)
        XCTAssertEqual(together.productionSource?.shots[1].motionVersions?.last?.changes.count,4)
        let stored = try ProjectFile.decode(JSONEncoder().encode(together))
        let restored = try FilmShotVersions.restoreLast(1,in:stored)
        XCTAssertEqual(restored.bones,mixed.bones)
        XCTAssertEqual(try FilmShotVersions.redoLast(1,in:restored).bones,together.bones)
        let duplicate = ShotMotionRetake(changes:[groupEdit,.init(channel:other+1,keys:[.init(frame:8,delta:4)])])
        XCTAssertThrowsError(try duplicate.applying(to:mixed,cut:cut,roster:group))
        mixed.bones[1].ikChain?.cuts[0].fade = .init(duration:0.5,curve:.smooth)
        XCTAssertThrowsError(try ShotMotionRetake(changes:[groupEdit]).applying(to:mixed,cut:cut,roster:group))
        var missed = chainProject
        missed.bones[3].anim.x.setKey(time:1.25,value:0,easing:.linear)
        missed.bones[3].anim.x.setKey(time:1.5,value:440,easing:.linear)
        missed.bones[3].anim.x.setKey(time:1.625,value:0,easing:.linear)
        XCTAssertThrowsError(try pin.applying(to:missed,cut:cut,roster:targets))
        chain.cuts.insert(.init(time:1.38,targets:[.init(id:live.id),.init(id:handle.id)],fade:nil),at:1)
        chain.cuts.insert(.init(time:1.39,targetID:live.id),at:2)
        chainProject.bones[1].ikChain = chain
        XCTAssertThrowsError(try pin.applying(to:chainProject,cut:cut,roster:targets))
        XCTAssertFalse(ShotMotionRetake.input("手停住",cut:cut,roster:targets,project:chainProject).contains("WORLD IK"))
    }

    func testRetakeCanSetAnExactPoseWithAuthoredTiming() throws {
        var p = Project(name:"定点动作")
        p.fps = 24
        p.duration = 3
        let bone = Bone(name:"手腕",head:Vec2(100,100),length:30)
        p.bones = [bone]
        let art = VectorArt(shapes:[VectorShape(fillHex:"#AABBCC",
            commands:Shapes.rect(Rect(minX:100,minY:90,maxX:140,maxY:110)))])
        p.layers = [Layer(name:"袖口",kind:.vector,art:art,bounds:art.bounds,
                          boundBoneIDs:[bone.id],bindingMode:.rigid),
                    Layer(name:"烟雾",kind:.vector,art:art,bounds:art.bounds)]
        let cut = 24..<48
        let roster = ShotMotionRetake.targets(in:p,cut:cut)
        let index = try XCTUnwrap(roster.firstIndex(where:{ $0.row == .bone(bone.id,.rotation) }))
        let fade = try XCTUnwrap(roster.firstIndex(where:{ $0.row == .layer(p.layers[1].id,.opacity) }))
        let plan = ShotMotionRetake(changes:[
            .init(channel:index+1,keys:[.init(frame:12,value:60,curve:.linear)]),
            .init(channel:fade+1,keys:[.init(frame:12,value:0.35,curve:.easeIn)])
        ])
        let result = try plan.applying(to:p,cut:cut,roster:roster)
        let track = result.bones[0].anim.rotation
        XCTAssertEqual(track.value(at:p.frameClock.seconds(27)),15,accuracy:1e-7)
        XCTAssertEqual(track.value(at:p.frameClock.seconds(36)),60,accuracy:1e-7)
        XCTAssertEqual(track.value(at:p.frameClock.seconds(47)),0,accuracy:1e-7)
        let peak = Pose(project:result,time:p.frameClock.seconds(36))
        XCTAssertEqual(peak.effectiveOpacity(result.layers[1]),0.35,accuracy:1e-7)
        let outside = Pose(project:result,time:p.frameClock.seconds(48))
        XCTAssertEqual(outside.effectiveOpacity(result.layers[1]),1,accuracy:1e-7)
        let bad = ShotMotionRetake(changes:[.init(channel:index+1,keys:[.init(frame:12,delta:12,value:60)])])
        XCTAssertThrowsError(try bad.applying(to:p,cut:cut,roster:roster))

        var moving = p
        moving.bones[0].anim.rotation.setKey(time:0,value:5,easing:.easeInOut)
        moving.bones[0].anim.rotation.setKey(time:3,value:22,easing:.linear)
        let hold = ShotMotionRetake(changes:[
            .init(channel:index+1,keys:[.init(frame:12,value:60,curve:.linear,holdUntil:18)])
        ])
        let held = try hold.applying(to:moving,cut:cut,roster:roster)
        for time in [36.0/24,38.5/24,42.0/24] {
            XCTAssertEqual(held.bones[0].anim.rotation.value(at:time),60,accuracy:1e-7)
        }
        for frame in [12,24,47,62] {
            let time = p.frameClock.seconds(frame)
            XCTAssertEqual(held.bones[0].anim.rotation.value(at:time),
                           moving.bones[0].anim.rotation.value(at:time),accuracy:1e-7)
        }
        let overlap = ShotMotionRetake(changes:[
            .init(channel:index+1,keys:[.init(frame:12,value:60,holdUntil:18),.init(frame:17,value:55)])
        ])
        XCTAssertThrowsError(try overlap.applying(to:moving,cut:cut,roster:roster))
    }

    func testHeldDrawingRetakeSurvivesReopenUndoAndRedoWithoutTouchingMouth() throws {
        var p = Project(name:"三镜")
        p.fps = 24
        p.duration = 3
        func drawingSwitch(_ name:String,tag:String? = nil) -> [Layer] {
            var selector = Layer(name:name,kind:.switchLayer)
            var children = (0..<2).map { index -> Layer in
                let b = Rect(minX:Double(20+index*10),minY:20,maxX:60,maxY:55)
                var layer = DirectorStage.vector("画稿 \(index)",[VectorShape(fillHex:"#AACCFF",commands:Shapes.rect(b))],index)
                layer.parentID = selector.id
                if let tag { layer.tags = [tag] }
                return layer
            }
            selector.childIDs = children.map(\.id)
            selector.anim.switchIndex.setKey(time:1.5,value:0,easing:.segmentStep)
            children.insert(selector,at:0)
            return children
        }
        let hands = drawingSwitch("手形")
        let mouth = drawingSwitch("口形",tag:"director:viseme")
        p.layers = hands+mouth
        let markers = (0..<3).map { Marker(time:Double($0),name:"镜 \($0+1)") }
        p.markers = markers
        p.productionSource = .init(text:"三镜",shots:markers.enumerated().map {
            .init(marker:$0.element.id,frames:($0.offset*24)..<(($0.offset+1)*24),source:[],canReframe:false)
        })
        let cut = 24..<48
        let roster = ShotMotionRetake.targets(in:p,cut:cut)
        let hand = try XCTUnwrap(roster.firstIndex { $0.row == .switchLayer(hands[0].id) })
        XCTAssertFalse(roster.contains { $0.row == .switchLayer(mouth[0].id) })
        let edit = ShotMotionRetake(changes:[.init(channel:hand+1,keys:[.init(frame:6,cel:1)])])
        let take = try edit.applying(to:p,cut:cut,roster:roster)
        for frame in 0..<72 {
            let pose = Pose(project:take,time:p.frameClock.seconds(frame))
            XCTAssertEqual(pose.activeChild[hands[0].id],hands[(30..<47).contains(frame) ? 2 : 1].id)
            XCTAssertEqual(pose.activeChild[mouth[0].id],mouth[1].id)
        }
        let saved = try ProjectFile.decode(JSONEncoder().encode(take))
        let undo = try FilmShotVersions.restoreLast(1,in:saved)
        XCTAssertEqual(undo.layers,p.layers)
        let redo = try FilmShotVersions.redoLast(1,in:undo)
        XCTAssertEqual(redo.layers,take.layers)
    }

    /// Legacy shape and construction are unchanged.
    func testLegacyResponseStillDecodesApprovesAndRejects() throws {
        let ok = try decode(#"{"issues":[]}"#)
        XCTAssertNoThrow(try ok.checked())
        XCTAssertNoThrow(try ok.checked(shotCount: 6))
        XCTAssertTrue(ok.isApproved)
        XCTAssertNoThrow(try decode(#"{"issues":[],"shotIssues":[]}"#).checked(shotCount: 6))
        let whole = try decode(#"{"issues":["cast","eventOrder"]}"#)
        XCTAssertNoThrow(try whole.checked())
        XCTAssertNoThrow(try whole.checked(shotCount: 6))
        XCTAssertFalse(whole.isApproved)
        XCTAssertEqual(whole.issues, [.cast, .eventOrder])
        // A localized response is rejected by the shape-only legacy entry point.
        XCTAssertThrowsError(try decode(#"{"issues":["eventOrder"],"shotIssues":[{"shot":2,"issues":["eventOrder"]}]}"#).checked())
        XCTAssertThrowsError(try decode(#"{"issues":["arbitrary instruction"]}"#))
        XCTAssertThrowsError(try decode(#"{"issues":["cast","cast"]}"#).checked(shotCount: 6))
    }

    func testLocalizedIssuesValidateAgainstRealShotCount() throws {
        let good = try decode(#"{"issues":["eventOrder","prop"],"shotIssues":[{"shot":2,"issues":["eventOrder"]},{"shot":5,"issues":["prop","eventOrder"]}]}"#)
        XCTAssertNoThrow(try good.checked(shotCount: 6))
        XCTAssertFalse(good.isApproved)
        XCTAssertTrue(good.localizedOnly)
        var revised = Self.board
        revised.shots[1].beat = "核对道具"
        XCTAssertNoThrow(try good.checkRevision(revised, of: Self.board))
        revised.shots[1].weight += 1
        XCTAssertThrowsError(try good.checkRevision(revised, of: Self.board))
        revised = Self.board
        revised.shots[0].beat = "误改开场"
        XCTAssertThrowsError(try good.checkRevision(revised, of: Self.board))
        revised = Self.board
        revised.setting = "误改主场景"
        XCTAssertThrowsError(try good.checkRevision(revised, of: Self.board))
        var inherited = Self.board
        inherited.shots[2].location = nil
        revised = inherited
        revised.shots[1].location = "意外延续到第三镜"
        XCTAssertThrowsError(try good.checkRevision(revised, of: inherited))
        let mixed = try decode(#"{"issues":["cast","prop"],"shotIssues":[{"shot":2,"issues":["prop"]}]}"#)
        XCTAssertFalse(mixed.localizedOnly)
        // Out of range: zero, past the last shot, and exactly the count boundary.
        XCTAssertThrowsError(try decode(#"{"issues":["eventOrder"],"shotIssues":[{"shot":0,"issues":["eventOrder"]}]}"#).checked(shotCount: 6))
        XCTAssertThrowsError(try decode(#"{"issues":["eventOrder"],"shotIssues":[{"shot":7,"issues":["eventOrder"]}]}"#).checked(shotCount: 6))
        XCTAssertNoThrow(try decode(#"{"issues":["eventOrder"],"shotIssues":[{"shot":6,"issues":["eventOrder"]}]}"#).checked(shotCount: 6))
        // Duplicate shot numbers.
        XCTAssertThrowsError(try decode(#"{"issues":["eventOrder"],"shotIssues":[{"shot":2,"issues":["eventOrder"]},{"shot":2,"issues":["eventOrder"]}]}"#).checked(shotCount: 6))
        // Empty localized list: no finding, not an approval, not a valid entry.
        XCTAssertThrowsError(try decode(#"{"issues":["eventOrder"],"shotIssues":[{"shot":2,"issues":[]}]}"#).checked(shotCount: 6))
        XCTAssertThrowsError(try decode(#"{"issues":["eventOrder"],"shotIssues":[{"shot":2,"issues":["eventOrder","eventOrder"]}]}"#).checked(shotCount: 6))
        // A localized code that the whole-story list does not carry.
        XCTAssertThrowsError(try decode(#"{"issues":["eventOrder"],"shotIssues":[{"shot":2,"issues":["cast"]}]}"#).checked(shotCount: 6))
        // More localized entries than real shots.
        XCTAssertThrowsError(try decode(#"{"issues":["eventOrder"],"shotIssues":[{"shot":1,"issues":["eventOrder"]},{"shot":2,"issues":["eventOrder"]},{"shot":3,"issues":["eventOrder"]},{"shot":4,"issues":["eventOrder"]}]}"#).checked(shotCount: 3))
        // Unknown enum inside a shot entry fails at decode.
        XCTAssertThrowsError(try decode(#"{"issues":["eventOrder"],"shotIssues":[{"shot":2,"issues":["rewrite everything"]}]}"#))
    }

    /// A localized problem must never read as approval, even with an empty
    /// whole-story list.
    func testLocalizedProblemIsNeverApproval() throws {
        let localOnly = try decode(#"{"issues":[],"shotIssues":[{"shot":2,"issues":["eventOrder"]}]}"#)
        XCTAssertFalse(localOnly.isApproved)
        // It is inconsistent (localized code missing from the whole list).
        XCTAssertThrowsError(try localOnly.checked(shotCount: 6))
    }

    @MainActor
    func testReviewedBoardKeepsRepairedSpacingOnBothAttempts() async throws {
        var crowded = Self.board
        crowded.shots[1].end = [45,55]
        let proposed = String(decoding:try JSONEncoder().encode(crowded),as:UTF8.self)
        let approved = #"{"issues":[]}"#
        let revision = #"{"issues":["tone"]}"#
        for replies in [[proposed,approved],["<board>",revision,proposed,approved]] {
            let result = try await run(replies)
            XCTAssertEqual(result.shots[1].end,[41,59])
            XCTAssertEqual(StoryReviewProtocol.count,replies.count)
            XCTAssertNoThrow(try result.checked(brief:"brief"))
        }
    }

    @MainActor
    func testReviewRequestsCarryOnlyBoundedShotAndCodes() async throws {
        // First review localizes; the revision is approved. Same request count
        // as the whole-story path: board, review, revision, review.
        let localized = #"{"issues":["eventOrder"],"shotIssues":[{"shot":2,"issues":["eventOrder"]}]}"#
        let result = try await run(["<board>", localized, "<board>", #"{"issues":[]}"#])
        XCTAssertEqual(result, Self.board)
        XCTAssertEqual(StoryReviewProtocol.count, 4)
        let prompts = StoryReviewProtocol.recordedSystemPrompts
        guard prompts.count == 4 else { return XCTFail("Expected four requests") }
        // The wire prepends the shared task manual to every system prompt.
        XCTAssertEqual(prompts[0], AnimuseTaskManual.instructions("director system"))
        XCTAssertTrue(prompts[1].contains(DirectorStoryReview.instructions))
        XCTAssertFalse(prompts[1].contains("Repair these continuity"))
        // Revision: bounded shot numbers and enum codes, plus the guards.
        XCTAssertTrue(prompts[2].contains("Repair these continuity issue codes: eventOrder."))
        XCTAssertTrue(prompts[2].contains("Shot-specific issues (one-based shot: codes): 2:eventOrder."))
        XCTAssertTrue(prompts[2].contains("Keep every other shot"))
        XCTAssertTrue(prompts[2].contains("shot duration unchanged"))
        XCTAssertTrue(prompts[3].contains(DirectorStoryReview.instructions))
    }

    @MainActor
    func testLegacyWholeStoryRevisionHintIsUnchanged() async throws {
        _ = try await run(["<board>", #"{"issues":["cast","tone"]}"#, "<board>", #"{"issues":[]}"#])
        let revision = try XCTUnwrap(StoryReviewProtocol.recordedSystemPrompts.dropFirst(2).first)
        XCTAssertTrue(revision.contains("Repair these continuity issue codes: cast,tone."))
        XCTAssertFalse(revision.contains("Shot-specific issues"))
        XCTAssertEqual(StoryReviewProtocol.count, 4)
    }

    @MainActor
    func testInvalidLocalizedReviewFailsThroughExistingErrorPath() async throws {
        // Out-of-range shot is a validation failure: one bounded retry, then stop.
        let outOfRange = #"{"issues":["eventOrder"],"shotIssues":[{"shot":7,"issues":["eventOrder"]}]}"#
        do {
            _ = try await run(["<board>", outOfRange, outOfRange])
            XCTFail("out-of-range localized review was accepted")
        } catch let problem as DirectionFailure {
            XCTAssertTrue(problem.message.contains("分镜语义审查镜号无效"))
        }
        XCTAssertEqual(StoryReviewProtocol.count, 3, "board + two review attempts, no revision request")
        // A localized problem after revision is still not an approval.
        do {
            _ = try await run(["<board>",
                               #"{"issues":["eventOrder"],"shotIssues":[{"shot":2,"issues":["eventOrder"]}]}"#,
                               "<board>",
                               #"{"issues":["eventOrder"],"shotIssues":[{"shot":3,"issues":["eventOrder"]}]}"#])
            XCTFail("localized problem after revision was treated as approval")
        } catch let problem as DirectionFailure {
            XCTAssertTrue(problem.message.contains("返修后仍未通过语义审查"))
        }
        XCTAssertEqual(StoryReviewProtocol.count, 4)
    }
}

/// Same-actor guard: a repair may redraw, but the actor must survive it.
final class DirectorIdentityAnchorTests: XCTestCase {
    private static let trusted = ["远腿","远臂","尾","躯干","头","近腿","近臂","衣带","饰物"]
    private static func box(_ ink:String,_ x:Int,_ y:Int,_ w:Int,_ h:Int) -> String {
        "\(ink) M \(x) \(y) L \(x+w) \(y) L \(x+w) \(y+h) L \(x) \(y+h) Z"
    }
    /// A seven-piece, 23-contour actor; every argument is a repair dial.
    private func actor(_ ink:[String:String] = [:], headWidth:Int = 90, headHeight:Int = 90, headX:Int = 0, pivotY:Double = -440, tail:Bool = true) -> [DirectorPart] {
        let c = { (key:String, fallback:String) in ink[key] ?? fallback }
        let x = headX-headWidth/2
        var parts = [
            DirectorPart("头",Double(headX),pivotY,[Self.box(c("skin","F0C8A0"),x,-500,headWidth,headHeight),
                Self.box(c("hair","2B1B17"),x,-500,headWidth,headHeight*3/7), Self.box(c("eye","FFFFFF"),headX-24,-448,10,8),
                Self.box(c("eye","FFFFFF"),headX+14,-448,10,8), Self.box(c("glint","FFFFFF"),headX+21,-446,3,2)].joined(separator:"\n")),
            DirectorPart("躯干",0,-300,[Self.box(c("coat","2E4A7D"),-70,-420,140,170), Self.box(c("belt","1A1A1A"),-70,-300,140,14),
                Self.box(c("shirt","E8E4DC"),-14,-420,28,40), Self.box(c("buckle","D4AF37"),-4,-297,8,8)].joined(separator:"\n")),
            DirectorPart("近臂",75,-405,[Self.box(c("coat","2E4A7D"),70,-415,30,100), Self.box(c("shirt","E8E4DC"),70,-320,30,8),
                Self.box(c("skin","F0C8A0"),70,-312,30,14)].joined(separator:"\n")),
            DirectorPart("远臂",-75,-405,[Self.box("22345A",-100,-415,30,100), Self.box("1A1A1A",-100,-320,30,8),
                Self.box("8A6A50",-100,-312,30,14)].joined(separator:"\n")),
            DirectorPart("近腿",32,-240,[Self.box(c("trousers","3A3F4A"),5,-255,55,220), Self.box("1A1A1A",5,-35,55,35),
                Self.box("D4AF37",30,-250,3,60)].joined(separator:"\n")),
            DirectorPart("远腿",-32,-240,[Self.box(c("trousers","3A3F4A"),-60,-255,55,220), Self.box("1A1A1A",-60,-35,55,35),
                Self.box("D4AF37",-33,-250,3,60)].joined(separator:"\n"))
        ]
        if tail { parts.append(DirectorPart("尾",75,-290,[Self.box(c("tail","C84A2B"),75,-300,65,40), Self.box("F2E6D8",130,-300,10,40)].joined(separator:"\n"))) }
        return parts
    }
    private func accepts(_ anchor:DirectorIdentityAnchor,_ revised:[DirectorPart], file:StaticString = #filePath, line:UInt = #line) {
        XCTAssertNoThrow(try anchor.validate(revised), file:file, line:line)
    }
    private func refuses(_ anchor:DirectorIdentityAnchor,_ revised:[DirectorPart],_ reason:String, file:StaticString = #filePath, line:UInt = #line) {
        XCTAssertThrowsError(try anchor.validate(revised), file:file, line:line) { error in
            XCTAssertTrue((error as? DirectionFailure)?.message.contains(reason) == true, "\(error)")
        }
    }

    func testDetailReviewRespectsIntentionalSilhouettesAndFloatingHeads() throws {
        let plain = [DirectorPart("头",0,-460,Self.box("224477",-45,-505,90,90)),
                     DirectorPart("躯干",0,-280,Self.box("224477",-60,-350,120,160))]
        XCTAssertTrue(DirectorDrawing.detailNotes(actor(),style:"动画").isEmpty)
        XCTAssertEqual(DirectorDrawing.detailNotes(plain,style:"动画").count,3)
        XCTAssertEqual(DirectorDrawing.detailNotes(plain,style:"悬浮机器人").count,2)
        XCTAssertTrue(DirectorDrawing.detailNotes(plain,style:"剪影").isEmpty)
    }

    func testLayeredCostumeSurvivesSpeechAndRetouchesOnlyTheCuff() throws {
        let decoder = JSONDecoder()
        let data = DrawnVoiceFixture.drawing(left:false)
        var json = try XCTUnwrap(JSONSerialization.jsonObject(with:data) as? [String:Any])
        var pieces = try XCTUnwrap(json["pieces"] as? [[String:Any]])
        let arm = try XCTUnwrap(pieces.firstIndex { $0["part"] as? String == "近臂" })
        pieces[arm]["limb"] = [-38,-225,-36,-161,-36,-132]
        func patch(_ label:String,_ x:Int,_ y:Int) -> [String:Any] {
            ["part":label,"x":x,"y":y,"paths":[Self.box("E8AD44",x-6,y-6,12,12)]]
        }
        pieces += [patch("尾",0,-180),patch("饰物",0,-250)]
        let centers = ["头":(-25,-420),"躯干":(0,-259),"远臂":(62,-244),
                       "近臂":(-38,-225),"远腿":(32,-97),"近腿":(-31,-97)]
        for group in DirectorPartLayout.groups {
            let (x,y) = try XCTUnwrap(centers[group.owner])
            for label in group.details {
                pieces.insert(patch(label,x,label == "近袖口" ? -185 : y),at:0)
            }
        }
        json["pieces"] = pieces
        let result = try decoder.decode(DirectorDrawing.Speaking.self,from:JSONSerialization.data(withJSONObject:json)).checked()
        let parts = result.parts
        XCTAssertEqual(parts.count,24)
        let palette = try DirectorIdentityAnchor(parts:parts)
        let repair = try DirectorDrawing.Retouch(original:parts,targets:["近袖口"],paired:false)
        XCTAssertTrue(repair.sheet.contains("inherits 近臂"))
        let cuff = DirectorDrawing.Piece(part:"近袖口",x:-38,y:-185,paths:[Self.box("E8AD44",-44,-191,13,12)])
        let updated = try repair.apply([cuff],matching:palette)
        for (before,after) in zip(parts,updated) {
            if before.joint == "近袖口" { XCTAssertNotEqual(before.art,after.art) }
            else { XCTAssertEqual(before.art,after.art) }
        }
        let note = #"{"shots":[{"shot":1,"issues":["character"],"actors":[0],"artNotes":[{"actor":0,"details":["近袖口"]}]}]}"#
        let review = try decoder.decode(DirectorVisualReview.self,from:Data(note.utf8))
        try review.checked(expected:[1],castCount:1,editable:DirectorVisualReview.editable([.drawing(updated)]))
        XCTAssertThrowsError(try review.checked(expected:[1],castCount:1,editable:[0:["近臂"]]))
        let partner = try decoder.decode(DirectorDrawing.self,from:DrawnVoiceFixture.drawing(left:true)).parts()
        var film = try DirectorStage.compile(DrawnVoiceFixture.board,brief:"灯塔湾",seconds:12,
            sources:[.drawing(updated),.drawing(partner)],original:Project(),includeScenery:false)
        let root = try XCTUnwrap(film.layers.first { $0.name == "林舟" })
        XCTAssertEqual(root.childIDs.count,24)
        let hair = try XCTUnwrap(film.layers.first { $0.name == "林舟 · 后发" })
        let head = try XCTUnwrap(film.layers.first { $0.name == "林舟 · 头" })
        XCTAssertEqual(hair.boundBoneIDs,head.boundBoneIDs)
        XCTAssertLessThan(hair.order,head.order)
        XCTAssertFalse(head.anim.rotation.keys.isEmpty)
        XCTAssertEqual(hair.anim.rotation.keys.map(\.value),head.anim.rotation.keys.map(\.value))
        XCTAssertNotEqual(hair.anim.rotation.keys.first?.id,head.anim.rotation.keys.first?.id)
        let sleeve = try XCTUnwrap(film.layers.first { $0.name == "林舟 · 近袖" })
        XCTAssertEqual(sleeve.boundBoneIDs.count,3)
        XCTAssertEqual(sleeve.boundBoneIDs,film.layers.first { $0.name == "林舟 · 近臂" }?.boundBoneIDs)
        XCTAssertFalse(try XCTUnwrap(sleeve.weightOverrides).isEmpty)
        _ = try FilmAgentStory.prepareSpeaker("林舟",drawnMouths:result.poses,in:&film)
        var saved = try ProjectFile.decode(JSONEncoder().encode(film))
        let actor = try XCTUnwrap(saved.layer(root.id))
        XCTAssertEqual(try DirectorStage.detailNotes(updated,root:actor,in:saved).count,1)
        let i = try XCTUnwrap(saved.layers.firstIndex { $0.id == sleeve.id })
        saved.layers[i].weightOverrides = nil
        XCTAssertThrowsError(try DirectorStage.detailNotes(updated,root:actor,in:saved))
    }

    func testOriginalArmAndHeadPhrasingSurvivesNativeProjectRoundTrip() throws {
        typealias P = DirectorBoard.OriginalPerformance
        let parts = actor(tail:false).map { part in
            part.joint == "近臂" ? part.withLimb(.init(hinge:Vec2(85,-357),tip:Vec2(85,-313),end:Vec2(85,-301))) : part
        }
        var film = Project()
        film.fps = 24
        film.duration = 3
        let rig = try DirectorStage.install(.drawing(parts),name:"林舟",index:0,original:Project(),into:&film)
        let chain = try XCTUnwrap(rig.drawnLimbs["近臂"])
        let head = try XCTUnwrap(rig.joints["头"])
        let keys:[P.Key] = [.init(at:0,degrees:0),.init(at:50,degrees:24),.init(at:100,degrees:0)]
        let joints:[P.Joint] = [.nearShoulder,.nearElbow,.nearWrist]
        var curves = joints.map { P.Curve(joint:$0,keys:keys,phrasing:.fluid) }
        curves.append(.init(joint:.head,keys:keys,phrasing:.accented))
        let perf = P(actor:0,curves:curves)
        let clock = film.frameClock
        let cut = 12..<61
        let before = film.layers[rig.base].anim.rotation
        let n = try DirectorStage.applyOriginalPerformance(perf,rig:rig,cut:cut,in:&film,shot:1)
        XCTAssertGreaterThan(n,cut.count)
        let saved = try ProjectFile.decode(JSONEncoder().encode(film))
        XCTAssertEqual(saved.layers[rig.base].anim.rotation,before)
        XCTAssertTrue(saved.layers[rig.base].tags.contains("director:joint-phrasing:1:4:2"))
        let nod = saved.layers[head].anim.rotation
        XCTAssertEqual(nod.value(at:clock.seconds(18)),-2.4,accuracy:1e-6)
        XCTAssertEqual(nod.value(at:clock.seconds(36)),24,accuracy:1e-6)
        XCTAssertEqual(nod.value(at:clock.seconds(54)),-1.56,accuracy:1e-6)
        let angles = chain.map { saved.bones[$0].anim.rotation.value(at:clock.seconds(24)) }
        guard angles.count == 3 else { return XCTFail("缺少肩肘腕骨链") }
        XCTAssertGreaterThan(angles[0],angles[1])
        XCTAssertGreaterThan(angles[1],angles[2])
        for index in chain {
            let track = saved.bones[index].anim.rotation
            XCTAssertEqual(track.keys.count,3)
            XCTAssertEqual(track.keys.first?.easing,.bezier)
            XCTAssertEqual(track.value(at:clock.seconds(36)),24,accuracy:1e-6)
            XCTAssertEqual(track.value(at:clock.seconds(60)),0,accuracy:1e-6)
        }
    }

    func testDrapesFollowActorAcrossWalkButIgnoreCameraAndResetAtCuts() throws {
        let parts = actor(tail:false) + [
            DirectorPart("披风",-45,-394,Self.box("713141",-131,-409,182,327)),
            DirectorPart("裙摆",0,-274,Self.box("492155",-92,-280,184,203)),
            DirectorPart("后发",-30,-449,Self.box("221833",-94,-480,65,245))]
        var film = Project()
        film.fps = 24
        film.duration = 3
        let rig = try DirectorStage.install(.drawing(parts),name:"林舟",index:0,original:Project(),into:&film)
        let cuts = [0..<24,24..<48,48..<72]
        let clock = film.frameClock
        let spans = DirectorStage.drapeSpans(cuts,joining:[1])
        XCTAssertEqual(spans,[0..<48,48..<72])
        XCTAssertEqual(DirectorStage.drapeSpans([0..<24,24..<24,48..<72],joining:[1,2]),[0..<24,48..<72])
        var idle = film
        idle.camera.x.setKey(time:0,value:0)
        idle.camera.x.setKey(time:2,value:580)
        try DirectorStage.bakeDrapes(rig,actor:0,cuts:cuts,in:&idle)
        XCTAssertTrue(try DirectorStage.drapeNotes(in:idle).isEmpty)
        for frame in 0..<72 {
            let u = Double(frame%48)/47
            DirectorStage.act(rig,"点头",0,23+u*24,u,clock.seconds(frame),&film)
        }
        try DirectorStage.syncDetails(rig,in:&film)
        try DirectorStage.bakeDrapes(rig,actor:0,cuts:cuts,joining:[1],in:&film)
        var saved = try ProjectFile.decode(JSONEncoder().encode(film))
        XCTAssertEqual(try DirectorStage.drapeNotes(in:saved).count,3)
        for label in DirectorStage.Drape.labels {
            let original = film.layers[try XCTUnwrap(rig.joints[label])]
            let layer = try XCTUnwrap(saved.layer(original.id))
            let art = try XCTUnwrap(layer.art)
            let rest = PointEditing.points(in:art).map(\.position)
            let track = try XCTUnwrap(layer.pointAnimation)
            XCTAssertEqual(track.keys.count,72)
            XCTAssertEqual(track.keys[0].positions,rest)
            XCTAssertNotEqual(track.keys[23].positions,rest)
            XCTAssertFalse(track.keys[23].hold)
            XCTAssertEqual(track.keys[47].positions,rest)
            XCTAssertTrue(track.keys[47].hold)
            XCTAssertEqual(track.keys[48].positions,rest)
            XCTAssertEqual(track.keys[71].positions,rest)
            XCTAssertTrue(track.keys.allSatisfy { $0.positions.first == rest.first })
            XCTAssertEqual(layer.boundBoneIDs,original.boundBoneIDs)
        }
        let head = film.layers[try XCTUnwrap(rig.joints["头"])]
        let hair = film.layers[try XCTUnwrap(rig.joints["后发"])]
        XCTAssertTrue(DirectorStage.nodChannels(head:head.id,in:saved).contains(.layer(hair.id,.rotation)))
        let i = try XCTUnwrap(saved.layerIndex(hair.id))
        saved.layers[i].anim.rotation.keys[3].value += 1
        XCTAssertFalse(DirectorStage.nodChannels(head:head.id,in:saved).contains(.layer(hair.id,.rotation)))
        let before = saved.layers[i].pointAnimation
        saved.layers[i].pointAnimation?.keys[3].time += 0.01
        XCTAssertThrowsError(try DirectorStage.drapeNotes(in:saved))
        saved.layers[i].pointAnimation = before
        saved.layers[i].pointAnimation?.keys[4].positions[0].x += 1
        XCTAssertThrowsError(try DirectorStage.drapeNotes(in:saved))
    }

    func testDrapeContactAndReflection() {
        let column = DirectorStage.Drape.Capsule(a:Vec2(0,-150),b:Vec2(0,-50),radius:20)
        XCTAssertEqual(column.fraction(Vec2(-40,-100),Vec2(80,0)),0.25,accuracy:1e-9)
        XCTAssertEqual(column.fraction(Vec2(40,-100),Vec2(-80,0)),0.25,accuracy:1e-9)
        XCTAssertEqual(column.fraction(Vec2(0,-100),Vec2(12,0)),1)
        XCTAssertEqual(DirectorStage.Drape.clearance(Vec2(45,-2),Vec2(3,10),floor:0,obstacles:[column]),0.2,accuracy:1e-9)
        var a = DirectorStage.Drape.Motion(),b = DirectorStage.Drape.Motion()
        var peak = 0.0
        for frame in 0..<90 {
            let x = Double(min(12,frame))*11
            let left = a.advance(.translation(Vec2(x,0)),sample:.zero,dt:1.0/24,frequency:14,limit:26)
            let right = b.advance(.translation(Vec2(-x,0)),sample:.zero,dt:1.0/24,frequency:14,limit:26)
            XCTAssertEqual(left.1,-right.1,accuracy:1e-8)
            peak = max(peak,abs(left.1))
            if frame == 89 { XCTAssertLessThan(abs(left.1),0.01) }
        }
        XCTAssertGreaterThan(peak,1)
    }

    func testClothEdgesCannotCrossEachOtherOrTunnelThroughWrist() throws {
        let ring = [Vec2(0,0),Vec2(40,0),Vec2(40,12),Vec2(0,12)]
        let folded = [ring[0],ring[1],Vec2(40,-10),Vec2(0,-10)]
        let gain = LiveCloth.selfLimit(ring,folded)
        XCTAssertGreaterThan(gain,0)
        XCTAssertLessThan(gain,1)
        XCTAssertGreaterThanOrEqual(ring[2].lerp(folded[2],gain).y,1.49)
        XCTAssertEqual(LiveCloth.selfLimit(ring,ring.map { $0+Vec2(120,42) }),1)
        let strips = DirectorPart("裙摆",0,0,[Self.box("123456",-60,-200,30,90),
                                            Self.box("123456",0,-200,30,90)].joined(separator:"\n")).art
        var shifted = strips
        shifted.shapes[1] = VectorArt(shapes:[strips.shapes[1]]).transformed(by:.translation(Vec2(-42,0))).shapes[0]
        let cap = LiveCloth.surfaceLimit(strips,shifted,matrix:.identity,obstacles:[])
        XCTAssertGreaterThan(cap,0)
        XCTAssertLessThan(cap,30.0/42)
        let wrist = LiveCloth.Capsule(a:Vec2(20,3),b:Vec2(20,7),radius:2)
        XCTAssertEqual(wrist.edge(ring[0],ring[1],ring[3],ring[2]),1.0/12,accuracy:1e-7)
        XCTAssertEqual(wrist.edge(ring[0],ring[1],ring[0],ring[1]),1)
    }

    func testDrapeGuardsDiagonalAndConcavePaintIslandsButAllowsAuthoredOverlap() {
        func shape(_ p:[Vec2]) -> VectorShape {
            VectorShape(fillHex:"#784166",commands:[.move(p[0])]+p.dropFirst().map { .line($0) }+[.close])
        }
        func cap(_ p:[Vec2],_ q:[Vec2],_ u:Vec2,_ v:Vec2) -> Double {
            let base = VectorArt(shapes:[shape(p),shape(q)])
            let to = VectorArt(shapes:[shape(p.map { $0+u }),shape(q.map { $0+v })])
            return LiveCloth.surfaceLimit(base,to,matrix:.identity,obstacles:[])
        }
        // Positive distance but strongly overlapping AABBs. Both ends of
        // the full step are disjoint; the second ribbon tunnels in between.
        let a = [Vec2(0,0),Vec2(40,40),Vec2(40,44),Vec2(0,4)]
        let b = a.map { $0+Vec2(0,12) }
        let fall = Vec2(0,-24)
        let g = cap(a,b,.zero,fall)
        XCTAssertGreaterThan(g,0.1)
        XCTAssertLessThan(g,8.0/24)
        XCTAssertGreaterThanOrEqual((8-24*g)/sqrt(2.0),1.41)
        XCTAssertEqual(g,cap(b,a,fall,.zero),accuracy:1e-8)
        XCTAssertEqual(g,cap(a,b,Vec2(19,21),Vec2(19,-3)),accuracy:1e-8)
        XCTAssertEqual(cap(a,b,fall,fall),1)
        XCTAssertEqual(cap(a,b,.zero,-fall),1)
        // The tab sits in the empty notch, NOT inside U's filled interior.
        let u = [Vec2(0,0),Vec2(40,0),Vec2(40,40),Vec2(32,40),
                 Vec2(32,8),Vec2(8,8),Vec2(8,40),Vec2(0,40)]
        let tab = [Vec2(14,18),Vec2(22,18),Vec2(22,25),Vec2(14,25)]
        let stop = cap(u,tab,.zero,Vec2(30,0))
        XCTAssertGreaterThan(stop,0)
        XCTAssertLessThan(stop,10.0/30)
        // Highlights intentionally inside a base, authored touching paint,
        // and crossing shapes with all corners outside must remain separate
        // paint operations, not be pushed apart by the wardrobe simulation.
        let outer = [Vec2(-10,-10),Vec2(50,-10),Vec2(50,50),Vec2(-10,50)]
        XCTAssertEqual(cap(outer,tab,.zero,Vec2(80,0)),1)
        XCTAssertEqual(cap(a,a.map { $0+Vec2(0,4) },.zero,fall),1)
        let h = [Vec2(-8,-1),Vec2(8,-1),Vec2(8,1),Vec2(-8,1)]
        let v = [Vec2(-1,-8),Vec2(1,-8),Vec2(1,8),Vec2(-1,8)]
        XCTAssertEqual(cap(h,v,.zero,fall),1)
    }

    func testLiveDrapeIsSeekableAndUsesEditedMotionWithoutRebaking() throws {
        let cape = DirectorPart("披风",-42,-386,Self.box("713141",-137,-397,250,350))
        var film = Project()
        film.fps = 24
        film.duration = 2
        let rig = try DirectorStage.install(.drawing([cape]+actor(tail:false)),name:"林舟",index:0,
                                            original:Project(),into:&film)
        try DirectorStage.bakeDrapes(rig,actor:0,cuts:[0..<24,24..<48],in:&film)
        let i = try XCTUnwrap(rig.joints["披风"])
        let layer = film.layers[i]
        XCTAssertTrue(layer.tags.contains(LiveCloth.enabled))
        let rest = try XCTUnwrap(layer.art)
        film.layers[rig.base].anim.x.setKey(time:0,value:0,easing:.linear)
        film.layers[rig.base].anim.x.setKey(time:2,value:500,easing:.linear)
        func art(_ frame:Int,_ project:Project) throws -> VectorArt {
            let pose = Pose(project:project,time:project.frameClock.seconds(frame))
            return try XCTUnwrap(VectorPointPose(layer:project.layers[i],pose:pose)).local
        }
        let moving = try art(14,film)
        XCTAssertNotEqual(moving,rest)
        XCTAssertEqual(try art(24,film),rest)
        XCTAssertEqual(try art(14,film),moving)
        let pose = Pose(project:film,time:0.5)
        let report = try XCTUnwrap(DirectorStage.originalCollisionSample(rig,pose:pose,in:film))
        XCTAssertNotNil(report.scores["head:近臂:2"])
        XCTAssertNotNil(report.scores["head:远腿:1"])
        XCTAssertGreaterThanOrEqual(LiveCloth.colliders(film.layers,pose:pose).count,10)
        let restored = try ProjectFile.decode(JSONEncoder().encode(film))
        XCTAssertEqual(try art(14,restored),moving)
        film.layers[i].tags.append(LiveCloth.paused)
        XCTAssertEqual(try art(14,film),rest)
        XCTAssertEqual(film.layers[i].pointAnimation,layer.pointAnimation)
    }

    func testOcclusionCompletesOnlyAnOpaqueSameColourGapAndChangesRank() throws {
        let body = DirectorPart("躯干",0,-300,[Self.box("214364",-50,-405,100,56),
                                           Self.box("214364",-50,-315,100,70)].joined(separator:"\n"))
        let coat = DirectorPart("外衣",0,-332,Self.box("721344",-51,-362,102,61))
        let cape = DirectorPart("披风",0,-390,Self.box("671211",-75,-400,150,300))
        let parts = actor(tail:false).filter { $0.joint != "躯干" }+[body,coat,cape]
        var supplied = body
        supplied.hiddenInk = DirectorPart("补绘",0,-332,Self.box("214364",-36,-352,72,40)).art
        let hint = Self.box("214364",-36,-352,72,40)
        let payload = try JSONSerialization.data(withJSONObject:["part":"躯干","x":0,"y":-300,
            "paths":[Self.box("214364",-50,-405,100,56)],"underpaint":[hint]] as [String:Any])
        XCTAssertEqual(try JSONDecoder().decode(DirectorDrawing.Piece.self,from:payload).underpaint,[hint])
        let clean = DirectorPartLayout.underpaint(supplied,behind:[coat])
        XCTAssertEqual(clean,supplied.hiddenInk?.shapes)
        XCTAssertEqual(supplied.lookingLeft().hiddenInk,supplied.hiddenInk?.transformed(by:.scale(-1,1)))
        supplied.hiddenInk = DirectorPart("补绘",0,-332,Self.box("214364",-36,-390,72,80)).art
        XCTAssertNotEqual(DirectorPartLayout.underpaint(supplied,behind:[coat]),supplied.hiddenInk?.shapes)
        let patch = DirectorPartLayout.underpaint(body,behind:[coat])
        XCTAssertFalse(patch.isEmpty)
        XCTAssertTrue(DirectorDrawing.Retouch.paintCoverage(VectorArt(shapes:patch))(Vec2(0,-332)))
        XCTAssertTrue(DirectorPartLayout.underpaint(body,behind:[]).isEmpty)
        let mixed = DirectorPart("躯干",0,-300,[Self.box("214364",-50,-405,100,56),
                                             Self.box("AA3131",-50,-315,100,70)].joined(separator:"\n"))
        XCTAssertTrue(DirectorPartLayout.underpaint(mixed,behind:[coat]).isEmpty)
        var p = Project()
        let rig = try DirectorStage.install(.drawing(parts),name:"甲",index:0,original:Project(),into:&p)
        let torso = p.layers[try XCTUnwrap(rig.joints["躯干"])]
        let fill = try XCTUnwrap(p.layers.first { $0.tags.contains("director:underpaint") })
        XCTAssertEqual(fill.boundBoneIDs,torso.boundBoneIDs)
        XCTAssertLessThan(fill.order,torso.order)
        let back = DirectorPartLayout.stack(parts,angle:.back).map(\.name)
        let front = DirectorPartLayout.stack(parts,angle:.front).map(\.name)
        XCTAssertLessThan(try XCTUnwrap(front.firstIndex(of:"披风")),try XCTUnwrap(front.firstIndex(of:"躯干")))
        XCTAssertGreaterThan(try XCTUnwrap(back.firstIndex(of:"披风")),try XCTUnwrap(back.firstIndex(of:"躯干")))
    }

    func testViewRegistrationRejectsBeltMovedToCollar() throws {
        let source = actor()+[DirectorPart("腰封",0,-278,Self.box("AC5123",-65,-290,130,24))]
        let moved = actor()+[DirectorPart("腰封",0,-388,Self.box("AC5123",-65,-400,130,24))]
        let anchor = try DirectorIdentityAnchor(parts:source)
        XCTAssertTrue(anchor.modelSheet.contains("腰封 on 躯干"))
        XCTAssertThrowsError(try anchor.validateAngle(moved,against:source)) {
            XCTAssertTrue($0.localizedDescription.contains("腰封"))
        }
    }

    func testRejectsInvalidDetailBeforeInstallingAnyLayer() throws {
        let base = actor()
        let lost = DirectorPart("近袖口",-180,-30,Self.box("AABBCC",-190,-40,20,20))
        var film = Project()
        let count = film.layers.count
        XCTAssertThrowsError(try DirectorStage.install(.drawing(base+[lost]),name:"演员",index:0,original:Project(),into:&film))
        XCTAssertEqual(film.layers.count,count)
        let labels = ["头","躯干","远腿","近腿"]
        XCTAssertFalse(DirectorPartLayout.accepts(labels+["近袖口"]))
        XCTAssertFalse(DirectorPartLayout.accepts(labels+["前发","前发"]))
        XCTAssertFalse(DirectorPartLayout.accepts(labels+["未知部件"]))
        XCTAssertFalse(DirectorPartLayout.accepts(["头","躯干","前发","衣领"]))
        let bad = DirectorPart("前发",0,-456,Self.box("112233",-20,-480,40,60))
            .withLimb(.init(hinge:Vec2(0,-446),tip:Vec2(0,-434)))
        XCTAssertThrowsError(try DirectorPartLayout.check(base+[bad]))
    }

    func testArtNotesRejectUnknownMissingOrMisroutedTargets() throws {
        func checked(_ notes:String) throws -> DirectorVisualReview {
            let json = #"{"shots":[{"shot":1,"issues":["character"],"actors":[0],"artNotes":["# + notes + "]}]}"
            let review = try JSONDecoder().decode(DirectorVisualReview.self,from:Data(json.utf8))
            try review.checked(expected:[1],castCount:2,editable:[0:["头","近臂"],1:["头"]])
            return review
        }
        let note = #"{"actor":0,"details":["eyes","hair","nearHand"]}"#
        let review = try checked(note)
        XCTAssertTrue(DirectorVisualReview.summary(review.shots).contains("近臂"))
        XCTAssertThrowsError(try checked(note+","+note))
        for bad in [#"{"actor":0,"details":[]}"#,#"{"actor":1,"details":["hair"]}"#,
                    #"{"actor":0,"details":["hair","hair"]}"#,#"{"actor":0,"details":["nearFoot"]}"#,
                    #"{"actor":0,"details":["freeform"]}"#] { XCTAssertThrowsError(try checked(bad)) }
        var board = DrawnVoiceFixture.board
        board.shots[1].actorView = .init(actor:0,angle:.back)
        XCTAssertTrue(DirectorVisualReview.recheck(review.shots,at:1,board:board).isEmpty)
        XCTAssertTrue(DirectorVisualReview.recheck(review.shots,at:2,board:board).contains("eyes,hair,nearHand"))
    }

    func testRetouchPreservesRigAndRejectsHollowLimbsAndUnrequestedChanges() throws {
        let original = actor().map { part in
            part.joint == "近臂" ? part.withLimb(.init(hinge:Vec2(85,-357),tip:Vec2(85,-313),end:Vec2(85,-301))) : part
        }
        let palette = try DirectorIdentityAnchor(parts:original)
        let repair = try DirectorDrawing.Retouch(original:original,targets:["近臂"],paired:false)
        XCTAssertTrue(repair.sheet.contains("85,-357"))
        XCTAssertFalse(repair.sheet.contains(" M "))
        XCTAssertFalse(repair.sheet.contains("远臂"))
        func arm(_ x:Int = 75,hollow:Bool = false) -> DirectorDrawing.Piece {
            let base = hollow ? "2E4A7D M 70 -415 L 100 -415 L 100 -390 L 73 -390 L 73 -315 L 70 -315 Z"
                              : Self.box("304C7F",70,-415,30,100)
            return .init(part:"近臂",x:x,y:-405,paths:[base,Self.box("E8E4DC",70,-320,30,8),
                Self.box("F0C8A0",70,-312,30,14),Self.box("D4AF37",76,-328,6,4)])
        }
        let patched = try repair.apply([arm()],matching:palette)
        try palette.validate(patched)
        XCTAssertEqual(patched.map(\.joint),original.map(\.joint))
        for i in original.indices where original[i].joint != "近臂" {
            XCTAssertEqual(patched[i].art,original[i].art)
        }
        let piece = try XCTUnwrap(patched.first { $0.joint == "近臂" })
        XCTAssertEqual(piece.art.shapes.count,4)
        XCTAssertEqual(piece.art.shapes[0].fillHex,"#2E4A7D")
        XCTAssertEqual(piece.limb?.end,Vec2(85,-301))
        XCTAssertThrowsError(try repair.apply([arm(hollow:true)],matching:palette))
        XCTAssertThrowsError(try repair.apply([arm(82)],matching:palette))
        XCTAssertThrowsError(try repair.apply([arm(),arm()],matching:palette))
        XCTAssertThrowsError(try repair.apply([.init(part:"头",x:0,y:-440,paths:[])],matching:palette))
        let turn = try DirectorDrawing.Retouch(original:original,targets:["近臂"],paired:true)
        XCTAssertThrowsError(try turn.apply([arm()],matching:palette))
    }

    func testTurnRetouchRejectsSwappedPaintAndRestoresOmittedCel() throws {
        let original = actor().map { part in
            part.joint == "近臂" ? DirectorCelPaint.apply([0,120,65,20],to:part) : part
        }
        let palette = try DirectorIdentityAnchor(parts:original)
        let patch = try DirectorDrawing.Retouch(original:original,targets:["近臂"],paired:true)
        let paths = [Self.box("304C7F",70,-415,29,100),Self.box("E8E4DC",70,-320,30,8),
                     Self.box("F0C8A0",70,-312,30,14)]
        let changed = try patch.apply([.init(part:"近臂",x:75,y:-405,paths:paths)],matching:palette)
        let arm = try XCTUnwrap(changed.first { $0.joint == "近臂" })
        XCTAssertEqual(arm.art.shapes[0].gradient?.toHex,"#253B64")
        XCTAssertThrowsError(try patch.apply([.init(part:"近臂",x:75,y:-405,
            paths:[paths[1],paths[0],paths[2]])],matching:palette))
    }

    func testHeadOnlyRetouchKeepsWorldCoordinatesAndRequiresEditableEyes() throws {
        let data = DrawnVoiceFixture.drawing(left:false)
        let original = try JSONDecoder().decode(DirectorDrawing.Speaking.self,from:data).checked()
        var json = try XCTUnwrap(JSONSerialization.jsonObject(with:data) as? [String:Any])
        let pieces = try XCTUnwrap(json["pieces"] as? [[String:Any]])
        json["pieces"] = pieces.filter { $0["part"] as? String == "头" }
        let reply = try JSONDecoder().decode(DirectorDrawing.Speaking.self,from:JSONSerialization.data(withJSONObject:json))
        let patch = try DirectorDrawing.Retouch(original:original.parts,targets:["头"],paired:false)
        let parts = try patch.apply(reply.pieces,matching:DirectorIdentityAnchor(parts:original.parts))
        let result = try reply.checkedFace(parts:parts,offset:0)
        XCTAssertEqual(result.poses,original.poses)
        XCTAssertEqual(result.parts.map(\.art),original.parts.map(\.art))
        let guide = try XCTUnwrap(original.guide)
        XCTAssertNoThrow(try DirectorDrawing.Speaking.preserveGuide(guide,in:parts,replacement:result.guide))
        XCTAssertThrowsError(try DirectorDrawing.Speaking.preserveGuide(guide,in:parts,replacement:nil))
    }

    @MainActor
    func testRetouchUsesOneRequestPerViewAndKeepsSpeechWithArmOnlyEdits() async throws {
        let service = DirectorService(provider:.anthropic,url:"https://story-review.invalid/v1",
            key:"local-fixture",model:"fixture",trace:ProductionTrace(),generation:.init(requiredMaxTokens:64000),
            protocolClass:StoryReviewProtocol.self)
        var board = DrawnVoiceFixture.board
        board.shots[2].actorView = .init(actor:0,angle:.front)
        let findings:[DirectorVisualReview.Shot] = [
            .init(shot:1,issues:[.character],actors:[0],artNotes:[.init(actor:0,details:[.hair])]),
            .init(shot:2,issues:[.character],actors:[0],artNotes:[.init(actor:0,details:[.eyes,.torso])]),
            .init(shot:3,issues:[.character],actors:[0],artNotes:[.init(actor:0,details:[.nearHand])])]
        var jobs = [DirectorVisualReview.ArtScope]()
        _ = try await service.repairVisualAssets(findings,brief:"灯塔湾",board:board,sets:[:],props:[:],
            redrawActor:{ _,_,scope in jobs.append(scope) })
        XCTAssertEqual(jobs.map(\.joints),[Set(["头","躯干"]),Set(["近臂"])])
        var wide = try XCTUnwrap(jobs.first)
        wide.include(nil)
        XCTAssertTrue(wide.joints.isEmpty)

        let data = DrawnVoiceFixture.drawing(left:false)
        let original = try JSONDecoder().decode(DirectorDrawing.Speaking.self,from:data).checked()
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with:data) as? [String:Any])
        let pieces = try XCTUnwrap(json["pieces"] as? [[String:Any]])
        var arm = try XCTUnwrap(pieces.first { $0["part"] as? String == "近臂" })
        var paths = try XCTUnwrap(arm["paths"] as? [String])
        paths.append(Self.box("EDAB66",-49,-191,7,4))
        arm["paths"] = paths
        let body = try JSONSerialization.data(withJSONObject:["pieces":[arm]])
        StoryReviewProtocol.reset([String(decoding:body,as:UTF8.self)])
        let result = try await service.redrawOriginalActor(0,board:DrawnVoiceFixture.board,speaking:true,
            original:.drawing(original.parts),scope:try XCTUnwrap(jobs.last),
            retainedMouths:original.poses,retainedGuide:original.guide)
        XCTAssertEqual(StoryReviewProtocol.count,1)
        XCTAssertEqual(result.mouths,original.poses)
        XCTAssertEqual(result.guide?.eyes,original.guide?.eyes)
        XCTAssertEqual(result.parts.first { $0.joint == "近臂" }?.art.shapes.count,paths.count)
        XCTAssertEqual(result.parts.first { $0.joint == "头" }?.art,original.parts.first { $0.joint == "头" }?.art)
    }

    func testWardrobeAndHairBandsAreBoundToTheNamedPiece() throws {
        let original = actor()
        let anchor = try DirectorIdentityAnchor(parts:original)
        refuses(anchor,actor(["trousers":"BC1F7D"]),"主要配色")
        refuses(anchor,actor(["tail":"4264F2"]),"主要配色")
        let swapped = actor(["skin":"2B1B17","hair":"F0C8A0"])
        refuses(anchor,swapped,"色块位置")
        let shifted = actor(["coat":"304C7F","trousers":"3C434C","eye":"EAF2F4"])
        let matched = try anchor.matchedPaint(shifted)
        XCTAssertEqual(matched.map(\.pivot),shifted.map(\.pivot))
        XCTAssertEqual(matched.map { $0.art.pointTopology },shifted.map { $0.art.pointTopology })
        for (i,part) in matched.enumerated() where part.joint != "头" {
            XCTAssertEqual(part.art.shapes.first?.fillHex,original[i].art.shapes.first?.fillHex)
        }
        let head = try XCTUnwrap(matched.first { $0.joint == "头" })
        XCTAssertEqual(head.art.shapes[2].fillHex,"#EAF2F4")
        XCTAssertEqual(try DirectorIdentityAnchor(parts:original.reversed()).modelSheet,anchor.modelSheet)
        XCTAssertTrue(anchor.modelSheet.contains("2E4A7D@"))
        XCTAssertFalse(anchor.modelSheet.contains(" M "))
    }

    func testCelPaintKeepsTheOriginalContourAndEditableRig() throws {
        let part = try XCTUnwrap(actor().first { $0.joint == "躯干" })
        let cel = DirectorCelPaint.apply([0,120,65,20],to:part)
        XCTAssertEqual(cel.art.pointTopology,part.art.pointTopology)
        XCTAssertEqual(cel.art.bounds,part.art.bounds)
        XCTAssertEqual(cel.art.shapes.map(\.commands),part.art.shapes.map(\.commands))
        let g = try XCTUnwrap(cel.art.shapes.first?.gradient)
        try PaintStyle.check(g)
        XCTAssertEqual(g.stops?.count,4)
        XCTAssertEqual(g.fromHex,"#2E4A7D")
        XCTAssertEqual(g.toHex,"#253B64")
        let mirror = try XCTUnwrap(cel.lookingLeft().art.shapes.first?.gradient)
        XCTAssertEqual(try XCTUnwrap(mirror.start).x,1-(try XCTUnwrap(g.start).x),accuracy:1e-8)
        let relit = DirectorCelPaint.match(cel.art.shapes[0],to:"304C7F")
        XCTAssertEqual(relit.gradient?.fromHex,"#304C7F")
        XCTAssertEqual(relit.gradient?.toHex,"#273D66")
        for hint in [[0,90,25,20],[0,-1,50,10],[0,0,70,99],[3,120,65,20],[99,80,70,20],[1]] {
            XCTAssertEqual(DirectorCelPaint.apply(hint,to:part).art,part.art)
        }
        let saved = try JSONDecoder().decode(DirectorPart.self,from:JSONEncoder().encode(cel))
        XCTAssertEqual(saved.art,cel.art)
    }

    func testCelHintDoesNotShiftToADifferentPathAfterCleanup() throws {
        let decoder = JSONDecoder()
        let data = DrawnVoiceFixture.drawing(left:false)
        var json = try XCTUnwrap(JSONSerialization.jsonObject(with:data) as? [String:Any])
        var pieces = try XCTUnwrap(json["pieces"] as? [[String:Any]])
        let body = try XCTUnwrap(pieces.firstIndex { $0["part"] as? String == "躯干" })
        func read(_ pieces:[[String:Any]]) throws -> DirectorPart {
            json["pieces"] = pieces
            let ink = try decoder.decode(DirectorDrawing.self,from:JSONSerialization.data(withJSONObject:json)).parts()
            return try XCTUnwrap(ink.first { $0.joint == "躯干" })
        }
        pieces[body]["cel"] = [1,115,68,20]
        XCTAssertNotNil(try read(pieces).art.shapes[1].gradient)
        var paths = try XCTUnwrap(pieces[body]["paths"] as? [String])
        paths.insert("not a path",at:0)
        pieces[body]["paths"] = paths
        XCTAssertTrue(try read(pieces).art.shapes.allSatisfy { $0.gradient == nil })
    }

    func testAddingSpeechRetainsAllExistingBodyArtAndLimbChains() throws {
        let art = try JSONDecoder().decode(DirectorDrawing.Speaking.self,from:DrawnVoiceFixture.drawing(left:false)).checked()
        let original = art.parts.map { part in
            part.joint == "近臂" ? part.withLimb(.init(hinge:Vec2(-42,-233),tip:Vec2(-38,-164))) : part
        }
        let head = try XCTUnwrap(original.first { $0.joint == "头" })
        let incoming = art.parts.map { part in
            part.joint == "头" ? part : part.lookingLeft()
        }
        let fitted = try DirectorIdentityAnchor.fittingSpeech(incoming,mouths:art.poses,onto:original)
        XCTAssertEqual(fitted.parts.map(\.joint),original.map(\.joint))
        XCTAssertEqual(fitted.parts.map(\.art),original.map(\.art))
        XCTAssertEqual(fitted.parts.first { $0.joint == "近臂" }?.limb?.tip,Vec2(-38,-164))
        XCTAssertEqual(fitted.parts.first { $0.joint == "头" }?.pivot,head.pivot)
        XCTAssertEqual(fitted.mouths,art.poses)
        XCTAssertThrowsError(try DirectorIdentityAnchor.fittingSpeech(incoming,mouths:[],onto:original))
        let invalid = art.poses.map { VectorArt(shapes:$0).transformed(by:.translation(Vec2(0,240))).shapes }
        XCTAssertThrowsError(try DirectorIdentityAnchor.fittingSpeech(incoming,mouths:invalid,onto:original))
    }

    func testPromptCarriesOnlyTrustedPartsNumbersAndColours() throws {
        let anchor = try DirectorIdentityAnchor(parts:actor())
        let fixed:Set<String> = ["parts","head/torso-height","head-height/total-height","total-height","total-width"]
        let tokens = anchor.prompt.split(whereSeparator:{ $0 == " " || $0 == "\n" }).map(String.init)
        XCTAssertGreaterThanOrEqual(tokens.count, 20)
        for token in tokens {
            XCTAssertTrue(fixed.contains(token) || Self.trusted.contains(token) ||
                          token.range(of:#"^[WH]?\d+$|^[0-9A-F]{6}$"#,options:.regularExpression) != nil, token)
        }
    }

    func testSameActorSurvivesRepairs() throws {
        let anchor = try DirectorIdentityAnchor(parts:actor())
        accepts(anchor, actor().reversed())
        accepts(anchor, actor().map { $0.lookingLeft() })
        accepts(anchor, actor(pivotY:-470))
        accepts(anchor, actor(["skin":"F2CAA2","coat":"304C7F"], headWidth:96, headHeight:96))
        accepts(anchor, actor(["glint":"FFD27F","eye":"3B6FB0"]))
    }

    func testAnotherActorIsRefusedWithAReason() throws {
        let bare = try DirectorIdentityAnchor(parts:actor(tail:false)), tailed = try DirectorIdentityAnchor(parts:actor())
        refuses(bare, actor(), "部件"); refuses(tailed, actor(tail:false), "部件")
        refuses(tailed, actor(["skin":"7FB34A"]), "主色"); refuses(tailed, actor(["hair":"E8C070"]), "主色"); refuses(tailed, actor(["coat":"A23B3B"]), "主色")
        refuses(tailed, actor(headWidth:150), "头部宽度"); refuses(tailed, actor(headHeight:140), "头部高度"); refuses(tailed, actor(headX:60), "相对位置")
    }

    func testOnlyLegitimateModelArtIsAnchored() throws {
        XCTAssertThrowsError(try DirectorIdentityAnchor(parts:Array(actor().prefix(3))))
        XCTAssertThrowsError(try DirectorIdentityAnchor(parts:actor()+[DirectorPart("饰物",90,-280,Self.box("D4AF37",100,-290,20,20))]))
        let anchor = try DirectorIdentityAnchor(parts:actor())
        XCTAssertThrowsError(try anchor.validate(Array(actor().prefix(3))))
    }

    /// The anchor admits the art the drawing validator admits. Both legs of
    /// the fixture stand on the ground line, whose bounds reach past y = 0 by
    /// half a stroke, and a part drawn only as flat line work still anchors.
    func testArtTheDrawingValidatorAdmitsIsAnchored() throws {
        let flat = "D4AF37 M 100 -470 L 130 -470 L 100 -470 Z"
        let anchored = try DirectorIdentityAnchor(parts:actor()+[DirectorPart("饰物",110,-470,flat)])
        XCTAssertTrue(anchored.prompt.hasPrefix("parts 远腿 远臂 尾 躯干 头 近腿 近臂 饰物"))
        accepts(anchored, actor()+[DirectorPart("饰物",110,-470,flat)])
        // Beyond the stage the drawing validator would have refused it.
        let wide = DirectorPart("尾",75,-290,Self.box("C84A2B",75,-300,260,40))
        XCTAssertThrowsError(try DirectorIdentityAnchor(parts:actor().map { $0.joint == "尾" ? wide : $0 }))
    }
}
#endif
