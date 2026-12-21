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

    private static func drawing(left:Bool,bootToes:Bool=false) -> DirectorDrawing {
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
                                    "38445A M -44 -12 L -11 -12 L -11 -1 L -44 -1 Z"],[-40,-70,-25,-20,bootToes ? -15 : -25,0]),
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
                                  "485080 M 11 -12 L 44 -12 L 44 -1 L 11 -1 Z"],[40,-70,25,-20,bootToes ? 35 : 25,0]),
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
                if abs(start.y-soleY)<0.01 && abs(end.y-soleY)<0.01 {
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

    func testReceivingActorWalksAwayWithSameEditablePropAndNativeFeet() throws {
        let prompt = "Agent：剧情成片（镜头帧数：48、48、72、72、48帧）：静音，【站台】林舟和阿宁相对站立。" +
            "两人走近，林舟拿着星星。当面递交，林舟把星星递给阿宁。" +
            "阿宁拿着星星向右后退。阿宁停下，仍拿着同一颗星星。"
        let brief=try XCTUnwrap(DirectorRequest.agentFilmBrief(prompt))
        let timing=try XCTUnwrap(FilmAgentStory.ShotTiming.parse(brief))
        let rest=["静候","静候"], wide=[19,84], contact=[41,59], depart=[41,61]
        let cast=Self.board.cast
        let board=try timing.apply(.init(title:"接住星星后离开",setting:"站台",cast:cast,shots:[
            .init(beat:"相对站立",lens:"全景",moves:rest,end:wide,weight:1),
            .init(beat:"走近",lens:"全景",moves:["前行","前行"],end:contact,weight:1,prop:"star",carry:0),
            .init(beat:"当面递交",lens:"全景",moves:rest,end:contact,weight:1,prop:"star",carry:0,handoff:.give),
            .init(beat:"阿宁持星向右后退",lens:"双人",moves:["静候","前行"],end:depart,weight:1,prop:"star",carry:1),
            .init(beat:"阿宁停步，仍持星",lens:"全景",moves:rest,end:depart,weight:1)
        ]))
        let cuts=board.cuts(12)
        XCTAssertEqual(cuts,[0..<48,48..<96,96..<168,168..<240,240..<288])
        XCTAssertEqual(try board.propHolders().map { $0["star"] },[nil,0,1,1,1])
        let place=try FilmAgentStory.locations(brief,board:board)
        let blocking=try FilmSceneContinuity.plan(board,brief:brief,places:place)
        XCTAssertEqual(blocking[3].start,contact)
        XCTAssertEqual(blocking[3].end,depart)
        // These authored two toes extend 10 units toward the original face,
        // inside the painted boot contours. Preserve the prior gait fixture's
        // separately calibrated vertical feet in its own test.
        let parts=try [Self.drawing(left:false,bootToes:true).parts(),Self.drawing(left:true,bootToes:true).parts()]
        for actor in parts { try DirectorBoard.requirePairLegs(actor);try DirectorStage.requireHandshakeArm(true,in:actor) }
        var p=try DirectorStage.compile(board,brief:brief,seconds:12,sources:parts.map(DirectorStage.Source.drawing),
                                         original:Project(),includeScenery:false,originalProps:["star":Self.star])
        let receipts=try DirectorStage.handoffCarryNotes(board,brief:brief,seconds:12,in:p)
        let moving=try XCTUnwrap(receipts.first { $0.following == cuts[3] })
        XCTAssertEqual(moving.preceding,cuts[2]);XCTAssertEqual(moving.actor,1);XCTAssertEqual(moving.name,"star")
        XCTAssertEqual(moving.walk?.from,59);XCTAssertEqual(moving.walk?.to,61)
        let nextHold=try XCTUnwrap(receipts.first { $0.following == cuts[4] })
        XCTAssertEqual(nextHold.preceding,cuts[3])
        XCTAssertNil(nextHold.walk,"The later hold keeps the same prop but is not another walk")
        XCTAssertEqual(nextHold.owner,moving.owner)
        XCTAssertEqual(nextHold.prop,moving.prop)
        let marks=try XCTUnwrap(p.markers)
        p.productionSource = .init(text:brief,shots:cuts.indices.map { index in
            .init(marker:marks[index].id,frames:cuts[index],source:[],canReframe:false,
                  handoffCarry:receipts.first { $0.following == cuts[index] })
        })
        let saved=try ProjectFile.decode(JSONEncoder().encode(p))
        XCTAssertEqual(saved.productionSource?.cuts(in:saved),cuts)
        XCTAssertEqual(saved.productionSource?.shots[3].handoffCarry,moving)
        XCTAssertEqual(saved.productionSource?.shots[4].handoffCarry,nextHold)
        // Provider's identical storyboard and same layer IDs do not turn an
        // ordinary walk-away sentence into authority to preserve facing.
        let generalWalk=brief.replacingOccurrences(of:"向右后退",with:"向右走开")
        XCTAssertFalse(try DirectorStage.handoffCarryNotes(board,brief:generalWalk,seconds:12,in:saved)
            .contains { $0.walk != nil })
        for unrelated in ["阿宁拿着星星，林舟后退","阿宁看着林舟拿着星星后退",
                          "阿宁说：“拿着星星后退”","阿宁没拿着星星向右后退","林舟拿着星星向右后退"] {
            XCTAssertFalse(DirectorStage.authoredHandoffRetreat(unrelated,actor:"阿宁",other:"林舟"),unrelated)
        }
        let swappedItem=brief.replacingOccurrences(of:"阿宁拿着星星向右后退",with:"阿宁拿着行李向右后退")
        XCTAssertThrowsError(try DirectorStage.handoffCarryNotes(board,brief:swappedItem,seconds:12,in:saved),
                             "Naming a new object must not certify the model's old star")
        var tooFar=board
        tooFar.shots[3].end=[41,65]
        tooFar.shots[4].end=[41,65]
        XCTAssertThrowsError(try DirectorStage.handoffCarryNotes(tooFar,brief:brief,seconds:12,in:saved))
        XCTAssertGreaterThan(try DirectorStage.verifyHandoffCarry(moving,in:saved),72)
        let prop=try XCTUnwrap(saved.layer(moving.prop)),clock=saved.frameClock
        XCTAssertEqual(saved.layers.filter { $0.tags.contains("film-prop:star") }.map(\.id),[moving.prop])
        let walkRoot=try XCTUnwrap(saved.layers.first { $0.parentID == nil && $0.name == cast[1].name })
        let holdRoot=try XCTUnwrap(saved.layers.first { $0.parentID == nil && $0.name == cast[0].name })
        let start=clock.seconds(cuts[3].lowerBound),end=clock.seconds(cuts[3].upperBound-1)
        XCTAssertEqual(walkRoot.anim.x.value(at:end)-walkRoot.anim.x.value(at:start),38.4,accuracy:0.001)
        XCTAssertEqual(holdRoot.anim.x.value(at:end),holdRoot.anim.x.value(at:start),accuracy:0.001)
        let outgoing=clock.seconds(cuts[3].lowerBound-1)
        let facing=walkRoot.anim.scaleX.value(at:outgoing)
        XCTAssertEqual(walkRoot.anim.scaleX.value(at:start),facing,accuracy:1e-8)
        XCTAssertEqual(walkRoot.anim.scaleX.value(at:end),facing,accuracy:1e-8)
        let head=try XCTUnwrap(saved.layers.first { $0.parentID == walkRoot.id && $0.name.hasSuffix(" · 头") })
        let face=try XCTUnwrap(Pose.unprojected(project:saved,time:clock.seconds(204)).layerTransform[head.id])
        XCTAssertLessThan(face.apply(Vec2(-62,-330)).x-face.apply(Vec2(-28,-339)).x,-15,
                          "An explicit backstep moves right without flipping the original left-facing profile")
        var previous:Vec2?
        for frame in [167,168,169,192,216,239,240,287] {
            let pose=Pose.unprojected(project:saved,time:clock.seconds(frame))
            let palm=try XCTUnwrap(FilmPerformanceAudit.point(moving.owner,in:pose))
            let placement=try XCTUnwrap(pose.layerTransform[prop.id])
            XCTAssertTrue(pose.isVisible(prop))
            XCTAssertLessThan(placement.apply(prop.pivot).distance(to:palm),1e-4,"Wrong original palm at F\(frame)")
            if frame == 167 { previous=palm }
            if frame == 168 { XCTAssertLessThan(palm.distance(to:try XCTUnwrap(previous)),0.25) }
        }
        // The inherited centre keys can still match when the current
        // drawing's real toe has acquired a bad transform at a shutter ray.
        var misplacedToe=saved
        let foot=try XCTUnwrap(saved.layers.first { $0.parentID == walkRoot.id && $0.name.hasSuffix(" · 近腿") })
        let toe=try XCTUnwrap(foot.boundBoneIDs.last)
        let bone=try XCTUnwrap(saved.bones.firstIndex { $0.id == toe })
        let centre=clock.seconds(204),before=clock.seconds(203),after=clock.seconds(205)
        let recipe=FilmExposure(angle:180,samples:4,grain:0,profile:.sine)
        let ray=try XCTUnwrap(try FilmExposureRenderer.times(project:saved,time:centre,recipe:recipe)
            .first { $0 > centre && $0 < after })
        var toeTrack=misplacedToe.bones[bone].anim.rotation
        let baseline=toeTrack
        XCTAssertTrue(baseline.keys.contains { $0.time == ray })
        toeTrack.setKey(time:ray,value:baseline.value(at:ray)+12,easing:.linear)
        misplacedToe.bones[bone].anim.rotation=toeTrack
        for t in [before,centre,after] {
            XCTAssertEqual(toeTrack.value(at:t),baseline.value(at:t),accuracy:1e-8)
        }
        XCTAssertThrowsError(try DirectorStage.verifyHandoffCarry(moving,in:misplacedToe))
        XCTAssertThrowsError(try DirectorStage.preserveInstalledHandoffCarry(cut:cuts[3],before:saved,after:misplacedToe))
        XCTAssertEqual(saved.layers,misplacedToe.layers,"A valid prop pivot cannot substitute for verified animated foot contact")
        var flipped=saved
        let ri=try XCTUnwrap(flipped.layerIndex(walkRoot.id))
        flipped.layers[ri].anim.scaleX.setKey(time:centre,value:-facing,easing:.linear)
        XCTAssertThrowsError(try DirectorStage.verifyHandoffCarry(moving,in:flipped),
                             "A new facing, even with the same arm UUID, is not a continuous retreat")
    }

}

extension SideWalkPropContinuityAcceptanceTests {
    /// A real native cut after an ordinary two-palm transfer. Distinguishes
    /// stage-space ownership, a crop chosen by the story, and an explicit
    /// promise that the complete held prop and palm stay in the picture.
    func testRecipientCloseUpKeepsOffscreenGripAndRejectsFalseInFrameProofThroughRetake() throws {
        let prompt = "Agent：剧情成片（镜头帧数：48、48、72、48、24帧）：静音，【站台】林舟和阿宁相对站立。" +
            "两人走近，林舟拿着星星。当面递交，林舟把星星递给阿宁。" +
            "阿宁拿着星星，给阿宁特写。给林舟特写。"
        let brief=try XCTUnwrap(DirectorRequest.agentFilmBrief(prompt))
        let timer=try XCTUnwrap(FilmAgentStory.ShotTiming.parse(brief))
        let ready=[19,84], transfer=[41,59], hold=["静候","静候"]
        let cast=Self.board.cast
        let board=try timer.apply(.init(title:"反应特写",setting:"站台",cast:cast,shots:[
            .init(beat:"站定",lens:"全景",moves:hold,end:ready,weight:1),
            .init(beat:"带星走近",lens:"全景",moves:["前行","前行"],end:transfer,weight:1,prop:"star",carry:0),
            .init(beat:"当面递交",lens:"全景",moves:hold,end:transfer,weight:1,prop:"star",carry:0,handoff:.give),
            .init(beat:"阿宁反应特写",lens:"对手",moves:hold,end:transfer,weight:1),
            .init(beat:"林舟特写",lens:"主角",moves:hold,end:transfer,weight:1)
        ]))
        let parts=try [Self.drawing(left:false).parts(),Self.drawing(left:true).parts()]
        func compile(_ b:DirectorBoard,_ text:String) throws -> Project {
            try DirectorStage.compile(b,brief:text,seconds:10,sources:parts.map(DirectorStage.Source.drawing),
                                      original:Project(),includeScenery:false,originalProps:["star":Self.star])
        }
        let cuts=board.cuts(10), close=cuts[3]
        XCTAssertEqual(cuts,[0..<48,48..<96,96..<168,168..<216,216..<240])
        var project=try compile(board,brief)
        let receipts=try DirectorStage.handoffCarryNotes(board,brief:brief,seconds:10,in:project)
        XCTAssertEqual(receipts.map(\.following),[close],"The donor's later close-up has no receipt")
        let kept=try XCTUnwrap(receipts.first)
        XCTAssertEqual(kept.preceding,cuts[2]);XCTAssertEqual(kept.actor,1)
        XCTAssertEqual(kept.closeUp,.stageOnly);XCTAssertNil(kept.walk)
        let markers=try XCTUnwrap(project.markers)
        func install(_ crop:Project.ProductionSource.HandoffCarry,text:String,in p:inout Project) {
            p.productionSource = .init(text:text,shots:cuts.indices.map { i in
                .init(marker:markers[i].id,frames:cuts[i],source:[],canReframe:false,
                      handoffCarry:i == 3 ? crop : nil)
            })
        }
        install(kept,text:brief,in:&project)
        let directory=FileManager.default.temporaryDirectory.appendingPathComponent("Animuse-Reaction-"+UUID().uuidString,isDirectory:true)
        try FileManager.default.createDirectory(at:directory,withIntermediateDirectories:true)
        defer { try? FileManager.default.removeItem(at:directory) }
        let library=DocumentLibrary(directory:directory)
        let handle=DocumentLibrary.draft(name:project.name)
        let bytes=try library.save(project,to:handle)
        let (cold,coldHandle,persisted)=try DocumentLibrary(directory:directory).openSnapshot(id:handle.id)
        XCTAssertEqual(bytes,persisted)
        XCTAssertEqual(cold.productionSource?.shots[3].handoffCarry,kept)
        XCTAssertNil(cold.productionSource?.shots[4].handoffCarry)
        XCTAssertEqual(cold.productionSource?.cuts(in:cold),cuts)
        XCTAssertGreaterThan(try DirectorStage.verifyHandoffCarry(kept,in:cold),close.count)
        let prop=try XCTUnwrap(cold.layer(kept.prop))
        let arm=try XCTUnwrap(cold.layer(kept.owner.layer))
        let root=try XCTUnwrap(arm.parentID.flatMap { cold.layer($0) })
        let head=try XCTUnwrap(cold.layers.first { $0.parentID == root.id && $0.name.hasSuffix(" · 头") })
        let bone=try XCTUnwrap(head.boundBoneIDs.first)
        func picture(_ point:Vec2,at pose:Pose) -> Vec2 {
            (point-pose.camera.center)*pose.camera.zoom+Vec2(cold.canvasWidth/2,cold.canvasHeight/2)
        }
        func pictureBounds(_ layer:Layer,in pose:Pose) throws -> Rect {
            let m=try XCTUnwrap(pose.layerTransform[layer.id]), b=layer.bounds
            return Rect.bounding(points:[Vec2(b.minX,b.minY),Vec2(b.maxX,b.minY),Vec2(b.minX,b.maxY),Vec2(b.maxX,b.maxY)]
                .map { picture(m.apply($0),at:pose) })
        }
        for frame in [167,168,192,215] {
            let pose=Pose.unprojected(project:cold,time:cold.frameClock.seconds(frame))
            let palm=try XCTUnwrap(FilmPerformanceAudit.point(kept.owner,in:pose))
            let placement=try XCTUnwrap(pose.layerTransform[prop.id])
            XCTAssertTrue(pose.isVisible(prop),"Visibility of the stage layer is not camera visibility")
            XCTAssertLessThan(placement.apply(prop.pivot).distance(to:palm),1e-4)
            let ink=try pictureBounds(prop,in:pose)
            if close.contains(frame) {
                XCTAssertGreaterThan(ink.minY,cold.canvasHeight,"The entire held prop is intentionally cropped")
                XCTAssertGreaterThan(picture(palm,at:pose).y,cold.canvasHeight)
                let face=try pictureBounds(head,in:pose)
                XCTAssertGreaterThan(face.minY,0);XCTAssertLessThan(face.maxY,cold.canvasHeight)
            } else {
                XCTAssertLessThan(ink.maxY,cold.canvasHeight,"Outgoing wide shot still shows the grip")
            }
        }

        let roster=ShotMotionRetake.targets(in:cold,cut:close)
        let headChannel=try XCTUnwrap(roster.firstIndex { $0.row == .bone(bone,.rotation) })
        let headEdit=ShotMotionRetake(changes:[.init(channel:headChannel+1,keys:[.init(frame:19,delta:6)])])
        let edited=try headEdit.applying(to:cold,cut:close,roster:roster)
        XCTAssertNotEqual(edited.bone(bone),cold.bone(bone))
        XCTAssertEqual(edited.layers,cold.layers);XCTAssertEqual(edited.camera,cold.camera)
        XCTAssertEqual(edited.productionSource?.shots[3].handoffCarry,kept)
        let writer=DocumentLibrary(directory:directory)
        _ = try writer.save(edited,to:coldHandle)
        let (versioned,restoreHandle,beforeBadEdit)=try DocumentLibrary(directory:directory).openSnapshot(id:handle.id)
        XCTAssertEqual(versioned.productionSource?.shots[3].motionVersions?.count,1)
        let wristChannel=try XCTUnwrap(roster.firstIndex { $0.row == .bone(kept.owner.bone,.rotation) })
        let wristEdit=ShotMotionRetake(changes:[.init(channel:wristChannel+1,keys:[.init(frame:19,delta:10)])])
        XCTAssertThrowsError(try wristEdit.applying(to:versioned,cut:close,roster:roster),
                             "A cropped hand remains protected even though no public picture can see it")
        XCTAssertEqual(try writer.openSnapshot(id:handle.id).2,beforeBadEdit)
        let restored=try FilmShotVersions.restoreLast(3,in:versioned)
        XCTAssertEqual(restored.layers,cold.layers);XCTAssertEqual(restored.bones,cold.bones)
        XCTAssertEqual(restored.camera,cold.camera)
        _ = try writer.save(restored,to:restoreHandle)
        XCTAssertEqual(try DocumentLibrary(directory:directory).open(id:handle.id).0.productionSource?.shots[3].handoffCarry,kept)

        let quoted=brief.replacingOccurrences(of:"给阿宁特写。",with:"给阿宁特写，『手和道具全程入镜』。")
        XCTAssertTrue(DirectorStage.authoredHandoffGripShots(quoted).isEmpty,"Quoted words are not a camera instruction")
        let requireShown=brief.replacingOccurrences(of:"给阿宁特写。",with:"给阿宁特写，手和道具全程入镜。")
        XCTAssertEqual(DirectorStage.authoredHandoffGripShots(requireShown),[3])
        XCTAssertThrowsError(try DirectorStage.handoffCarryNotes(board,brief:requireShown,seconds:10,in:cold),
                             "The same close-up may not be certified as on-camera when the user requires it")
        var reframed=cold
        // This changes the user's separate picture copy, not the approved
        // stage track. The guard must never invent this adjustment itself.
        for frame in close {
            let t=cold.frameClock.seconds(frame), e:Easing=frame == close.upperBound-1 ? .segmentStep : .linear
            reframed.camera.x.setKey(time:t,value:59*19.2,easing:e)
            reframed.camera.y.setKey(time:t,value:680,easing:e)
            reframed.camera.zoom.setKey(time:t,value:1.5,easing:e)
        }
        XCTAssertEqual(reframed.layers,cold.layers);XCTAssertEqual(reframed.bones,cold.bones)
        let shown=try XCTUnwrap(try DirectorStage.handoffCarryNotes(board,brief:requireShown,seconds:10,in:reframed).first)
        XCTAssertEqual(shown.closeUp,.gripInFrame);XCTAssertEqual(shown.prop,kept.prop);XCTAssertEqual(shown.owner,kept.owner)
        for frame in [168,192,215] {
            let pose=Pose.unprojected(project:reframed,time:cold.frameClock.seconds(frame))
            let ink=try pictureBounds(prop,in:pose)
            XCTAssertGreaterThan(ink.minX,1);XCTAssertLessThan(ink.maxX,cold.canvasWidth-1)
            XCTAssertGreaterThan(ink.minY,1);XCTAssertLessThan(ink.maxY,cold.canvasHeight-1)
        }
        install(shown,text:requireShown,in:&reframed)
        XCTAssertGreaterThan(try DirectorStage.verifyHandoffCarry(shown,in:reframed),close.count)
        var reCropped=reframed
        reCropped.camera=cold.camera
        XCTAssertThrowsError(try DirectorStage.preserveInstalledHandoffCarry(cut:close,before:reframed,after:reCropped))
        XCTAssertEqual(reframed.layers,reCropped.layers,"Picture-proof failure is not a world-space continuity failure")

        var donor=board
        donor.shots[3].lens="主角";donor.shots[3].beat="林舟接续特写"
        let donorText=brief.replacingOccurrences(of:"阿宁拿着星星，给阿宁特写",with:"给林舟特写，阿宁画外持星")
        let donorCut=try compile(donor,donorText)
        XCTAssertTrue(try DirectorStage.handoffCarryNotes(donor,brief:donorText,seconds:10,in:donorCut).isEmpty,
                      "A cut on another character does not get the recipient's crop exemption")
        XCTAssertThrowsError(try DirectorStage.handoffCarryNotes(donor,brief:requireShown,seconds:10,in:donorCut),
                             "The storyboard may not move the recipient's explicit proof to the donor lens")
    }
}
