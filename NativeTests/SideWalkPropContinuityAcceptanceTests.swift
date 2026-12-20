import Foundation
import XCTest
@preconcurrency import AVFoundation
@testable import Animuse

/// No stock film: the same production conversation path parses, validates,
/// installs and exports these test-only original board/vector responses.
/// The reply transport intercepts every request, and fails closed on excess.
private final class SideWalkPropProtocol:URLProtocol,@unchecked Sendable {
    private static let lock=NSLock()
    private static var replies=[String]()
    private static var calls=0

    static func reset(_ queue:[String]) { lock.withLock { replies=queue; calls=0 } }
    static var count:Int { lock.withLock { calls } }
    override class func canInit(with request:URLRequest) -> Bool { true }
    override class func canonicalRequest(for request:URLRequest) -> URLRequest { request }
    override func stopLoading() {}
    override func startLoading() {
        let planned = Self.lock.withLock { () -> String? in
            defer { Self.calls += 1 }
            return Self.replies.indices.contains(Self.calls) ? Self.replies[Self.calls] : nil
        }
        guard let client,let url=request.url,url.host=="sidewalk-fixture.invalid",
              request.httpMethod=="POST",request.value(forHTTPHeaderField:"x-api-key")=="local-fixture",
              let planned,let bytes=try? JSONSerialization.data(withJSONObject:[
                "content":[["type":"text","text":planned]]
              ]),let response=HTTPURLResponse(url:url,statusCode:200,httpVersion:"HTTP/1.1",
                                             headerFields:["Content-Length":String(bytes.count)]) else {
            client?.urlProtocol(self,didFailWithError:URLError(.unsupportedURL))
            return
        }
        client.urlProtocol(self,didReceive:response,cacheStoragePolicy:.notAllowed)
        client.urlProtocol(self,didLoad:bytes)
        client.urlProtocolDidFinishLoading(self)
    }
}

final class SideWalkPropContinuityAcceptanceTests:XCTestCase {
    private static let prompt =
        "Agent：剧情成片（镜头帧数：96、96、96、96、96、96帧）：静音，【站台】林舟和阿宁并肩向右侧身走。" +
        "双人行走接切，两人继续向右侧身走。两人面对面走近，林舟拿着星星。" +
        "当面递交，林舟把星星递给阿宁。阿宁稳稳拿着星星。林舟点头，阿宁仍拿着星星。"

    private static var board:DirectorBoard {
        DirectorBoard(title:"站台的星星",setting:"站台",
            cast:[.init(name:"林舟",design:"蓝色外套"),.init(name:"阿宁",design:"红色外套")],
            shots:[
                .init(beat:"并肩侧走",lens:"全景",moves:["前行","前行"],end:[29,59],weight:1),
                .init(beat:"继续并肩侧走",lens:"双人",moves:["前行","前行"],end:[34,64],weight:1),
                .init(beat:"两人靠近，林舟持星",lens:"全景",moves:["前行","前行"],end:[41,59],weight:1,prop:"star",carry:0),
                .init(beat:"递给阿宁",lens:"全景",moves:["静候","静候"],end:[41,59],weight:1,prop:"star",carry:0,handoff:.give),
                .init(beat:"阿宁接稳",lens:"全景",moves:["静候","静候"],end:[41,59],weight:1),
                .init(beat:"林舟点头",lens:"全景",moves:["点头","静候"],end:[41,59],weight:1)
            ],propDesigns:["star":"扁平五角铜星，暖色金属边"],artDirection:"墨蓝站台、暖铜道具、两位不同外衣的侧身原创人物")
    }

    private static func drawing(left:Bool) -> DirectorDrawing {
        // The signed, bent knee / ankle / toe lengths and rectangular foot
        // support are based on the native walking fixture, not wrist-only
        // proxies. Use opposite authored side views, with only one eye.
        let coat = left ? "873E63" : "315977"
        func piece(_ name:String,_ x:Int,_ y:Int,_ chunks:[String],_ limb:[Int]? = nil) -> DirectorDrawing.Piece {
            if !left { return .init(part:name,x:x,y:y,paths:chunks,limb:limb) }
            let mirrored = chunks.map { line -> String in
                var xCoordinate=true
                return line.split(separator:" ").enumerated().map { i,token in
                    guard i>0,let value = Int(token) else { return String(token) }
                    defer { xCoordinate.toggle() }
                    return String(xCoordinate ? -value : value)
                }.joined(separator:" ")
            }
            return .init(part:name,x:-x,y:y,paths:mirrored,
                         limb:limb?.enumerated().map { i,v in i.isMultiple(of:2) ? -v : v })
        }
        return DirectorDrawing(pieces:[
            piece("远腿",-25,-120,["223344 M -45 -120 L -10 -120 L -10 0 L -45 0 Z",
                                    "38445A M -44 -12 L -11 -12 L -11 -1 L -44 -1 Z"],[-40,-70,-25,-20,-25,0]),
            piece("远臂",-60,-288,["445566 M -58 -295 L -100 -150 L -80 -150 L -47 -285 Z",
                                    "B7845E M -98 -151 L -80 -151 L -78 -132 L -95 -131 Z"]),
            piece("躯干",0,-210,["223344 M -60 -300 L 60 -300 L 50 -120 L -50 -120 Z",
                                  "\(coat) M -47 -275 L 48 -275 L 45 -135 L -44 -135 Z",
                                  "445566 M -40 -200 L 40 -200 L 35 -177 L -35 -177 Z"]),
            piece("头",0,-310,["FFCCAA M -40 -352 Q -16 -376 28 -362 L 43 -350 L 62 -330 L 45 -329 L 40 -300 L -40 -300 Z",
                                 "48342F M -40 -350 Q -15 -376 30 -363 L 37 -354 L -36 -329 Z",
                                 "421E23 M 27 -349 L 36 -348 L 35 -338 L 28 -339 Z",
                                 "A7695A M 35 -313 L 42 -316 L 42 -310 Z"]),
            piece("近腿",25,-120,["334455 M 10 -120 L 45 -120 L 45 0 L 10 0 Z",
                                  "485080 M 11 -12 L 44 -12 L 44 -1 L 11 -1 Z"],[40,-70,25,-20,25,0]),
            piece("近臂",0,-265,["FA5511 M -12 -274 L 12 -274 L 12 -42 L -12 -42 Z",
                                "\(coat) M -11 -274 L 11 -274 L 11 -70 L -11 -70 Z"],[0,-165,0,-65,0,-45])
        ])
    }

    private func scenario() throws -> (DirectorBoard,String) {
        let brief = try XCTUnwrap(DirectorRequest.agentFilmBrief(Self.prompt))
        let timing = try XCTUnwrap(FilmAgentStory.ShotTiming.parse(brief))
        XCTAssertFalse(DirectorVisualConsent.split(brief).enabled)
        XCTAssertEqual(timing.frames,[96,96,96,96,96,96])
        let board = try timing.apply(Self.board)
        let walk = try board.validateContinuousWalk(brief:brief,seconds:24)
        try board.validateGestures(brief:brief,seconds:24)
        XCTAssertEqual(board.shots[2].end,[41,59])
        XCTAssertEqual(board.shots[3].end,board.shots[2].end)
        XCTAssertEqual(walk.map(\.actor),[0,1])
        XCTAssertTrue(walk.allSatisfy { $0.shots == (0...1) && $0.direction == 1 })
        XCTAssertEqual(try board.propHolders().map { $0["star"] },[nil,nil,0,1,1,1])
        let a = try Self.drawing(left:false).parts(), b = try Self.drawing(left:true).parts()
        try DirectorBoard.requirePairLegs(a)
        try DirectorBoard.requirePairLegs(b)
        try DirectorStage.requireHandshakeArm(true,in:a)
        try DirectorStage.requireHandshakeArm(true,in:b)
        return (board,brief)
    }

    private static var star:DirectorPropDrawing {
        DirectorPropDrawing(paths:[
            "FFDB73 M -95 20 L -28 -10 L 0 -80 L 34 -11 L 95 20 L 40 33 L 0 78 L -40 33 Z",
            "D28331 M -45 23 L 0 -48 L 45 23 L 0 51 Z",
            "FFE39F M -25 15 L -1 -17 L 22 15 L 0 34 Z",
            "A86133 M -18 31 L 18 31 L 0 61 Z"
        ])
    }

    private static func drawingReply(left:Bool) throws -> String {
        // DirectorDrawing is only Decodable. Author its actual wire shape;
        // do not make the test change the production model's conformance.
        let pieces = drawing(left:left).pieces.map { piece -> [String:Any] in
            var row:[String:Any] = ["part":piece.part,"x":piece.x,"y":piece.y,"paths":piece.paths]
            if let limb=piece.limb { row["limb"]=limb }
            return row
        }
        return String(decoding:try JSONSerialization.data(withJSONObject:["pieces":pieces],options:.sortedKeys),as:UTF8.self)
    }

    private func modelReplies(board:DirectorBoard) throws -> [String] {
        let paths = (0..<4).map { i -> String in
            let x=i*440
            return "637987 M \(x) 100 L \(x+410) 100 L \(x+410) 770 L \(x) 770 Z"
        }
        let set = DirectorScenery(background:"26333D",pieces:[
            .init(name:"站房",paths:paths),.init(name:"窗墙",paths:paths),
            .init(name:"背后廊柱",paths:paths)
        ])
        _ = try set.layers()
        _ = try Self.star.art()
        let coder=JSONEncoder()
        return [
            String(decoding:try coder.encode(board),as:UTF8.self),#"{"issues":[]}"#,
            String(decoding:try coder.encode(set),as:UTF8.self),
            String(decoding:try coder.encode(Self.star),as:UTF8.self),
            try Self.drawingReply(left:false),try Self.drawingReply(left:true)
        ]
    }

    @MainActor
    func testTwentyFourSecondSideWalkAndHandoffStayEditableThroughConversation() async throws {
        let (board,brief) = try scenario()
        let vm=AppModel()
        try XCTSkipIf(vm.autoSyncCloud,"Use the isolated local document library")
        let prior = try XCTUnwrap(vm.docID), priorSession=vm.activeChatSessionID
        guard vm.newChatSession() else { throw XCTSkip("Needs a spare isolated conversation slot") }
        let fixtureSession=vm.activeChatSessionID
        XCTAssertNotEqual(fixtureSession,priorSession)
        let priorPlanner=vm.plannerKind,priorProvider=vm.cloudProvider,priorURL=vm.cloudBaseURL
        let priorKey=vm.cloudAPIKey,priorModel=vm.cloudModel,priorLimits=vm.cloudModelLimits
        defer {
            SideWalkPropProtocol.reset([])
            vm.pause()
            if let result=vm.docID,result != prior {
                vm.openDocument(id:prior)
                if vm.docID==prior { vm.deleteDocument(id:result) }
            }
            if vm.docID==prior {
                _ = vm.selectChatSession(priorSession)
                _ = vm.deleteChatSession(fixtureSession)
            }
            vm.cloudBaseURL=priorURL
            vm.cloudProvider=priorProvider
            vm.cloudAPIKey=priorKey
            vm.cloudModel=priorModel
            vm.cloudModelLimits=priorLimits
            vm.plannerKind=priorPlanner
        }
        vm.plannerKind = .cloud
        vm.cloudProvider = .anthropic
        vm.cloudBaseURL = "https://sidewalk-fixture.invalid/v1"
        vm.cloudAPIKey = "local-fixture"
        vm.cloudModel = "fixture"
        vm.cloudModelLimits["fixture"] = 64000
        XCTAssertFalse(vm.hasSavedFilmProgress,"The fixture must never adopt another task draft")
        let queue = try modelReplies(board:board)
        SideWalkPropProtocol.reset(queue)
        await vm.runConversationFilm(.init(brief:brief,requiresModelAPI:true),
                                     assets:.init(previewOnly:true),protocolClass:SideWalkPropProtocol.self)
        XCTAssertNil(vm.filmAgent.failure,vm.filmAgent.failure ?? "")
        XCTAssertTrue(vm.hasSavedFilmProgress)
        XCTAssertEqual(vm.docID,prior)
        XCTAssertEqual(SideWalkPropProtocol.count,queue.count)

        SideWalkPropProtocol.reset([])
        await vm.continueSavedFilm(protocolClass:SideWalkPropProtocol.self)
        vm.pause()
        XCTAssertNil(vm.filmAgent.failure,vm.filmAgent.failure ?? "")
        XCTAssertEqual(SideWalkPropProtocol.count,0,"Preview-to-delivery must reuse the same accepted artwork")
        let savedID=try XCTUnwrap(vm.docID)
        XCTAssertNotEqual(savedID,prior)
        let project=try ProjectStore.library.open(id:savedID).0
        XCTAssertEqual(project.productionSource?.cuts(in:project),board.cuts(24))
        XCTAssertEqual(project.frameClock.count(seconds:project.duration),576)
        try checkSeams(board,brief:brief,project:project)
        let savedCarry = try XCTUnwrap(project.productionSource?.shots[4].handoffCarry)
        XCTAssertEqual(savedCarry.preceding,288..<384)
        XCTAssertEqual(savedCarry.following,384..<480)
        XCTAssertGreaterThan(try DirectorStage.verifyHandoffCarry(savedCarry,in:project),0)
        let movie=AVURLAsset(url:try XCTUnwrap(vm.filmAgent.outputURL))
        let duration=try await movie.load(.duration)
        let video=try await movie.loadTracks(withMediaType:.video)
        XCTAssertEqual(duration.seconds,24,accuracy:1.0/24)
        XCTAssertEqual(video.count,1)
    }

    private func checkSeams(_ board:DirectorBoard,brief:String,project:Project) throws {
        let p=project,clock=p.frameClock
        XCTAssertFalse(try DirectorStage.pairedWalkNotes(board,brief:brief,seconds:24,in:p).isEmpty)
        let opening=Pose(project:p,time:clock.seconds(0))
        let before=Pose(project:p,time:clock.seconds(95)), after=Pose(project:p,time:clock.seconds(96))
        for (i,role) in board.cast.enumerated() {
            let root=try XCTUnwrap(p.layers.first { $0.parentID==nil && $0.name==role.name })
            XCTAssertGreaterThan(root.anim.x.value(at:after.time)-root.anim.x.value(at:before.time),0)
            let head=try XCTUnwrap(p.layers.first { $0.parentID==root.id && $0.name==role.name+" · 头" })
            let face=try XCTUnwrap(after.layerTransform[head.id])
            let artDirection=i==0 ? 1.0 : -1.0
            let nose = face.apply(Vec2(62*artDirection,-330))
            let eye = face.apply(Vec2(28*artDirection,-339))
            XCTAssertGreaterThan(nose.x-eye.x,15,"Both authored profiles must face along travel, not slide frontally")
            var aHeldToe=false
            var neutralSoles=[Double]()
            for name in ["近腿","远腿"] {
                let layer=try XCTUnwrap(p.layers.first { $0.parentID==root.id && $0.name==role.name+" · "+name })
                let toe=try XCTUnwrap(layer.boundBoneIDs.last.flatMap { p.bone($0) })
                let soleY=try XCTUnwrap(opening.layerTransform[layer.id]).apply(opening.boneTail(toe)).y
                neutralSoles.append(soleY)
                let start=try XCTUnwrap(before.layerTransform[layer.id]).apply(before.boneTail(toe))
                let end=try XCTUnwrap(after.layerTransform[layer.id]).apply(after.boneTail(toe))
                if abs(start.y-soleY)<0.20 && abs(end.y-soleY)<0.20 {
                    XCTAssertLessThan(start.distance(to:end),0.20)
                    aHeldToe=true
                }
            }
            XCTAssertEqual(neutralSoles[0],neutralSoles[1],accuracy:0.20)
            XCTAssertTrue(aHeldToe,"At least one measured planted toe must cross the seam without slipping")
        }
        let prop=try XCTUnwrap(p.layers.first { $0.tags.contains("film-prop:star") })
        XCTAssertEqual(p.layers.filter { $0.tags.contains("film-prop:star") }.count,1)
        let receiver=try DirectorStage.transferPalm(1,board:board,in:p,failed:DirectionFailure("recipient not articulated"))
        for frame in [383,384,385,430,479,480,575] {
            let pose=Pose(project:p,time:clock.seconds(frame))
            let palm=try XCTUnwrap(FilmPropFoley.Grip.layer(receiver.id).point(in:p,pose:pose))
            let placed=try XCTUnwrap(pose.layerTransform[prop.id]).apply(prop.pivot)
            XCTAssertLessThan(placed.distance(to:palm),1e-4,"Visible item must follow receiver at F\(frame)")
        }
    }

    func testWalkAndAcceptedPropCarryDetectSeparateCalibratedDefects() throws {
        let (board,brief) = try scenario()
        let p=try DirectorStage.compile(board,brief:brief,seconds:24,
            sources:[.drawing(try Self.drawing(left:false).parts()),.drawing(try Self.drawing(left:true).parts())],
            original:Project(),includeScenery:false,originalProps:["star":Self.star])
        let saved=try ProjectFile.decode(JSONEncoder().encode(p))
        try checkSeams(board,brief:brief,project:saved)
        let records=try DirectorStage.handoffCarryNotes(board,brief:brief,seconds:24,in:saved)
        XCTAssertEqual(records.map(\.preceding),[288..<384,384..<480])
        XCTAssertEqual(records.map(\.following),[384..<480,480..<576])
        let carry=try XCTUnwrap(records.first)
        XCTAssertEqual(carry.preceding,288..<384)
        XCTAssertEqual(carry.following,384..<480)
        let sampleCount=try DirectorStage.verifyHandoffCarry(carry,in:saved)
        XCTAssertGreaterThan(sampleCount,0)
        let newScene=brief.replacingOccurrences(of:"阿宁稳稳拿着星星。",with:"【候车室】阿宁稳稳拿着星星。")
        XCTAssertTrue(try DirectorStage.handoffCarryNotes(board,brief:newScene,seconds:24,in:saved).isEmpty,
                      "The same-place proof must not silently certify a different set")

        var cameraOnly=saved
        let panTime=saved.frameClock.seconds(405)
        cameraOnly.camera.x.setKey(time:panTime,value:saved.camera.x.value(at:panTime)+32,easing:.linear)
        XCTAssertNotEqual(cameraOnly.camera,saved.camera)
        XCTAssertEqual(cameraOnly.layers,saved.layers)
        XCTAssertEqual(cameraOnly.bones,saved.bones)
        XCTAssertEqual(try DirectorStage.verifyHandoffCarry(carry,in:cameraOnly),sampleCount,
                       "Camera reframe may shift the screen, not the accepted stage-space grip")

        var slip=saved
        let foot=try XCTUnwrap(slip.layers.first { $0.name=="阿宁 · 近腿" })
        let toe=try XCTUnwrap(foot.boundBoneIDs.last)
        let index=try XCTUnwrap(slip.bones.firstIndex(where:{ $0.id==toe }))
        let t=slip.frameClock.seconds(96),base=slip.bones[index].anim.rotation.value(at:t)
        slip.bones[index].anim.rotation.setKey(time:t,value:base+8,easing:.linear)
        XCTAssertThrowsError(try DirectorStage.pairedWalkNotes(board,brief:brief,seconds:24,in:slip))

        let clock=saved.frameClock
        let left=clock.seconds(430),right=clock.seconds(431)
        let propIndex=try XCTUnwrap(saved.layerIndex(carry.prop))
        let recipe=FilmExposure(angle:180,samples:4,grain:0,profile:.sine)
        let ray=try XCTUnwrap(try FilmExposureRenderer.times(project:saved,time:left,recipe:recipe)
            .first { $0 > left && $0 < right })
        for wrong in [(left+right)*0.5,ray] {
            var jump=saved
            // Alter an existing sampled translation without moving either
            // picture centre. Keeping exact keys still leaves a bad grip.
            let x=jump.layers[propIndex].anim.x
            XCTAssertTrue(x.keys.contains { $0.time==wrong })
            jump.layers[propIndex].anim.x.setKey(time:wrong,value:x.value(at:wrong)+25,easing:.linear)
            for time in [left,right] {
                XCTAssertEqual(jump.layers[propIndex].anim.x.value(at:time),x.value(at:time),accuracy:1e-8)
            }
            XCTAssertEqual(try DirectorStage.handoffNotes(board,seconds:24,in:jump),
                           try DirectorStage.handoffNotes(board,seconds:24,in:saved),
                           "The old handoff-only check never covered this later cut")
            XCTAssertThrowsError(try DirectorStage.verifyHandoffCarry(carry,in:jump))
        }
    }
}
