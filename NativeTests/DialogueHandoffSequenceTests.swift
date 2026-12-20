import Foundation
import XCTest
@testable import Animuse

/// A reproducible, editable paragraph sequence: a silent two-shot, two voices,
/// an in-place turn, an approach, a handoff and the recipient's hold. Authored
/// vector fixtures and deterministic lip levels: no model, TTS, or movie export.
final class DialogueHandoffSequenceTests: XCTestCase {
    private static let seconds = 12
    private static let stage = "站台"
    private static let cast = DrawnVoiceFixture.cast
    private static let lines = ["Is it time", "Almost"]
    private static let runs = [0..<36,36..<78,78..<120,120..<168,168..<204,204..<264,264..<288]
    private static let angle = DirectorBoard.ActorView(actor:0,angle:.front)
    private static let brief = "剧情成片：12秒，对话正反打，对白不跨镜，【站台】林舟和阿洛相对而立。" +
        "林舟问：“Is it time”。阿洛答：“Almost”。林舟连续转身到正面。" +
        "两人走近，林舟拿着星星。当面递交，林舟递给阿洛星星，阿洛的袖口遮住近手。" +
        "阿洛稳稳拿住星星。"

    private static var board:DirectorBoard {
        let wide = [19,84], close = [41,59]
        let rest = ["静候","静候"]
        var board = DirectorBoard(title:"候车的星星",setting:stage,cast:DrawnVoiceFixture.board.cast,
            shots:[
                .init(beat:"两人相对",lens:"全景",moves:rest,end:wide,weight:1),
                .init(beat:"林舟问",lens:"对手",moves:["表情","静候"],end:wide,weight:1),
                .init(beat:"阿洛答",lens:"主角",moves:["静候","表情"],end:wide,weight:1),
                .init(beat:"林舟转至正面",lens:"全景",moves:rest,end:wide,weight:1,actorView:angle,turnIntoView:true),
                .init(beat:"走近",lens:"全景",moves:["前行","前行"],end:close,weight:1,prop:"star",carry:0),
                .init(beat:"递交",lens:"全景",moves:rest,end:close,weight:1,prop:"star",carry:0,handoff:.give),
                .init(beat:"阿洛持星",lens:"全景",moves:rest,end:close,weight:1)
            ])
        board.lockedShotFrames = runs.map(\.count)
        return board
    }

    func testSequenceClockOwnershipAndUnsupportedSameShot() throws {
        let board = Self.board, brief = Self.brief, runs = Self.runs
        XCTAssertNoThrow(try board.validateClock(Self.seconds))
        XCTAssertThrowsError(try board.validateClock(Self.seconds+1))
        XCTAssertEqual(board.cuts(Self.seconds),runs)
        let places = try FilmAgentStory.locations(brief,board:board)
        XCTAssertEqual(places,Array(repeating:Self.stage,count:runs.count))
        let blocks = try FilmSceneContinuity.plan(board,brief:brief,places:places)
        XCTAssertEqual(blocks[4].start,[19,84])
        XCTAssertEqual(blocks[4].end,[41,59])
        XCTAssertEqual(blocks[5].start,blocks[5].end)
        try board.validateGestures(brief:brief,seconds:Self.seconds)
        XCTAssertTrue(FilmAgentStory.wantsShotReverseShot(brief))
        let owners:[Int?] = [nil,nil,nil,nil,0,1,1]
        XCTAssertEqual(try board.propHolders().map { $0["star"] },owners)
        let story = FilmSeriesContinuity.snapshot(board:board,locations:places,identities:[:],known:nil)
        XCTAssertEqual(FilmSeriesContinuity.knownHolders([story])["star"],Self.cast[1])
        XCTAssertEqual(try DirectorVisualReview.actingFrames(board.shots[3],cut:runs[3],index:3,repair:nil),
                       [122,132,167])
        XCTAssertEqual(try DirectorVisualReview.actingFrames(board.shots[5],cut:runs[5],index:5,repair:nil),
                       [222,234,254])

        var unsupported = board
        unsupported.shots[5].actorView = Self.angle
        unsupported.shots[5].turnIntoView = true
        // This source still authored two separate events. The validator
        // may not combine them by silently adding a turn to the plain handoff.
        XCTAssertThrowsError(try unsupported.checked(brief:brief))
        var wrongOwner = board
        wrongOwner.shots[6].prop = "star"
        wrongOwner.shots[6].carry = 0
        XCTAssertThrowsError(try wrongOwner.propHolders())
    }

    func testEditableSequenceKeepsGripAndSpeechAcrossIsolatedRetake() throws {
        let board = Self.board, cuts = Self.runs
        let words = try FilmAgentStory.VoicePlan.parse(Self.brief)
        XCTAssertEqual(words.cues.map(\.text),Self.lines)
        XCTAssertEqual(words.speakingBeats,[1,2])
        let brief = words.story
        let data = [DrawnVoiceFixture.drawing(left:false),DrawnVoiceFixture.drawing(left:true)]
        let decoder = JSONDecoder()
        let art = try data.map { try decoder.decode(DirectorDrawing.Speaking.self,from:$0).checked() }
        let grip = DirectorPart("近臂",0,-265,"FA5511 M -12 -274 L 12 -274 L 12 -42 L -12 -42 Z")
            .withLimb(.init(hinge:Vec2(0,-165),tip:Vec2(0,-65),end:Vec2(0,-45)))
        let cuff = DirectorPart("近袖口",0,-62,"84466E M -11 -86 L 11 -86 L 11 -43 L -11 -43 Z")
        let left = art[0].parts.filter { $0.joint != "近臂" }+[grip]
        let right = art[1].parts.filter { $0.joint != "近臂" }+[grip.lookingLeft(),cuff.lookingLeft()]

        // Make a second independently editable drawing with a narrowed face,
        // preserving its original palette, pose anchors, and costume parts.
        var frontJSON = try XCTUnwrap(JSONSerialization.jsonObject(with:data[0]) as? [String:Any])
        var pieces = try XCTUnwrap(frontJSON["pieces"] as? [[String:Any]])
        let h = try XCTUnwrap(pieces.firstIndex { $0["part"] as? String == "头" })
        var paths = try XCTUnwrap(pieces[h]["paths"] as? [String])
        for i in 2..<8 {
            var tokens = paths[i].split(separator:" ").map(String.init)
            var xCoordinate = true
            for j in 1..<tokens.count {
                guard let value = Int(tokens[j]) else { continue }
                if xCoordinate { tokens[j] = String(value*9/10) }
                xCoordinate.toggle()
            }
            paths[i] = tokens.joined(separator:" ")
        }
        pieces[h]["paths"] = paths
        frontJSON["pieces"] = pieces
        let front = try decoder.decode(DirectorDrawing.self,from:JSONSerialization.data(withJSONObject:frontJSON))
            .parts().filter { $0.joint != "近臂" }+[grip]
        var film = try DirectorStage.compile(board,brief:brief,seconds:Self.seconds,sources:[.drawing(left),.drawing(right)],
                                              original:Project(),includeScenery:false,actorAngles:[Self.angle:front])
        let slots:[FilmAgentStory.VoicePlan.Slot] = Self.lines.enumerated().map { i,line in
            .init(frames:cuts[i+1].lowerBound..<(cuts[i+1].lowerBound+14),actor:Self.cast[i],text:line)
        }
        let roles = [0:0,1:1]
        var mouths = [Int:UUID]()
        for actor in Self.cast.indices {
            let id = try FilmAgentStory.prepareSpeaker(Self.cast[actor],drawnMouths:art[actor].poses,actorIndex:actor,in:&film)
            mouths[actor] = id
            _ = try FilmAgentStory.performDrawing(id,for:actor,name:Self.cast[actor],guide:art[actor].guide,
                                                 cuts:cuts,slots:slots,roles:roles,shots:board.shots,in:&film)
            try FilmAgentStory.applySpeech([0,0,1,3,2,1,0],target:id,startFrame:cuts[actor+1].lowerBound,to:&film)
        }
        let places = try FilmAgentStory.locations(brief,board:board)
        let coverage = try FilmAgentStory.DialogueLens.apply(brief:brief,board:board,cuts:cuts,places:places,
                                                            actors:roles,slots:slots,mouths:mouths,into:&film)
        XCTAssertEqual(coverage,[1,2],"Only the two eligible dialogue cuts are reverse shots")
        for actor in Self.cast.indices {
            let pose = Pose(project:film,time:film.frameClock.seconds(cuts[actor+1].lowerBound+3))
            let mouthID = try XCTUnwrap(mouths[actor])
            let mouth = try XCTUnwrap(film.layer(mouthID))
            XCTAssertEqual(pose.activeSwitchChild(mouth)?.id,mouth.childIDs[3])
            let eye = try XCTUnwrap(film.layers.first { $0.name == Self.cast[actor]+" · 眼神" })
            let at = try XCTUnwrap(pose.layerTransform[eye.id]).apply(eye.bounds.center)
            let screenX = 960+(at.x-pose.camera.center.x)*pose.camera.zoom
            XCTAssertEqual(screenX,actor == 0 ? 646 : 1274,accuracy:54)
        }
        let bridge = film.layers.filter { $0.tags.contains("turn:surface") }
        XCTAssertFalse(bridge.isEmpty)
        XCTAssertTrue(bridge.allSatisfy(\.hasPointKeys))
        let primaryRoot = try XCTUnwrap(film.layers.first { $0.name == Self.cast[0] && $0.parentID == nil })
        let alternate = try XCTUnwrap(film.layers.first { $0.tags.contains("director:angle:"+Self.angle.angle.rawValue) })
        for (frame,phase) in [(122,0),(132,1),(167,2)] {
            let pose = Pose(project:film,time:film.frameClock.seconds(frame))
            XCTAssertEqual(pose.isVisible(primaryRoot),phase == 0)
            XCTAssertEqual(bridge.contains(where:pose.isVisible),phase == 1)
            XCTAssertEqual(pose.isVisible(alternate),phase == 2)
        }
        let partner = try XCTUnwrap(film.layers.first { $0.name == Self.cast[1] && $0.parentID == nil })
        let hand = try DirectorStage.transferPalm(1,board:board,in:film,failed:DirectionFailure("missing recipient grip"))
        let sleeve = try XCTUnwrap(film.layers.first { $0.name == Self.cast[1]+" · 近袖口" })
        XCTAssertEqual(sleeve.parentID,partner.id)
        XCTAssertEqual(sleeve.boundBoneIDs,hand.boundBoneIDs)
        XCTAssertGreaterThan(sleeve.order,hand.order)
        let pose = Pose(project:film,time:film.frameClock.seconds(234))
        let palm = try XCTUnwrap(FilmPropFoley.Grip.layer(hand.id).point(in:film,pose:pose))
        let matrix = try XCTUnwrap(pose.layerTransform[hand.id])
        let bone = try XCTUnwrap(hand.boundBoneIDs.last.flatMap { film.bone($0) })
        let wrist = matrix.apply(pose.boneHead(bone))
        let sleeveGeometry = try XCTUnwrap(VectorPointPose(layer:sleeve,pose:pose))
        let cover = DirectorDrawing.Retouch.paintCoverage(sleeveGeometry.posed,tolerance:0.25)
        XCTAssertTrue(pose.isVisible(sleeve))
        XCTAssertTrue(cover(sleeveGeometry.world.inverted.apply(wrist.lerp(palm,0.65))),
                      "The front cuff's posed outline must actually cover the palm segment")

        XCTAssertEqual(try DirectorStage.handoffNotes(board,seconds:Self.seconds,in:film).count,1)
        let audit = try FilmPerformanceAudit.inspect(board,cuts:cuts,project:film)
        XCTAssertEqual(audit[5].contacts.count,2)
        let props = film.layers.filter { $0.tags.contains("film-prop:star") }
        XCTAssertEqual(props.count,1)
        let item = try XCTUnwrap(props.first)
        for f in cuts[6] {
            let pose = Pose(project:film,time:film.frameClock.seconds(f))
            let grip = try XCTUnwrap(FilmPropFoley.Grip.layer(hand.id).point(in:film,pose:pose))
            let placement = try XCTUnwrap(pose.layerTransform[item.id])
            XCTAssertLessThan(placement.apply(item.pivot).distance(to:grip),1e-4)
        }

        let markers = try XCTUnwrap(film.markers)
        XCTAssertEqual(markers.count,cuts.count)
        film.productionSource = .init(text:brief,shots:cuts.enumerated().map { i,cut in
            .init(marker:markers[i].id,frames:cut,source:[],canReframe:false,
                  contacts:audit[i].contacts.isEmpty ? nil : audit[i].contacts)
        })
        let before = try ProjectFile.decode(JSONEncoder().encode(film))
        let replyCut = cuts[1]
        let roster = ShotMotionRetake.targets(in:before,cut:replyCut)
        let head = try XCTUnwrap(before.layers.first { $0.name == Self.cast[0]+" · 头" })
        let headBone = try XCTUnwrap(head.boundBoneIDs.first)
        let rotate = try XCTUnwrap(roster.firstIndex { $0.row == .bone(headBone,.rotation) })
        let edit = ShotMotionRetake(changes:[.init(channel:rotate+1,keys:[.init(frame:18,delta:5)])])
        let after = try edit.applying(to:before,cut:replyCut,roster:roster)
        XCTAssertNotEqual(after.bone(headBone),before.bone(headBone))
        XCTAssertEqual(after.layers,before.layers,"Prop, sleeve and both editable mouth channels must remain unchanged")
        XCTAssertEqual(after.camera,before.camera)
        XCTAssertEqual(after.markers,before.markers)
        XCTAssertEqual(after.productionSource?.cuts(in:after),cuts)
        XCTAssertEqual(after.productionSource?.shots[5].contacts,before.productionSource?.shots[5].contacts)
        try FilmPerformanceAudit.preserves(audit[5].contacts,cut:cuts[5],before:before,after:after)
        let restored = try FilmShotVersions.restoreLast(1,in:ProjectFile.decode(JSONEncoder().encode(after)))
        XCTAssertEqual(restored.bones,before.bones)
        XCTAssertEqual(restored.layers,before.layers)
    }
}

// This is a separate, silent four-shot fixture. Keep the earlier seven-shot
// dialogue and sleeve regression on its original story and picture clock.
extension DialogueHandoffSequenceTests {
    private func turnThenGive(_ giver:Int) -> (board:DirectorBoard,brief:String,view:DirectorBoard.ActorView) {
        let view = DirectorBoard.ActorView(actor:giver,angle:.front)
        let marks = [41,59], rest = ["静候","静候"]
        let a = Self.cast[giver], b = Self.cast[1-giver]
        let brief = "剧情成片：10秒，【站台】林舟和阿洛走近，\(a)拿着星星。两人原地站定，\(a)继续拿着星星。" +
            "\(a)先连续转身到正面，再当面递交，\(a)把星星递给\(b)。\(b)稳稳拿住星星。"
        var board = DirectorBoard(title:"转身递星",setting:Self.stage,cast:DrawnVoiceFixture.board.cast,
            shots:[
                .init(beat:"两人走近",lens:"全景",moves:["前行","前行"],end:marks,weight:1,prop:"star",carry:giver),
                .init(beat:"持物站定",lens:"全景",moves:rest,end:marks,weight:1,prop:"star",carry:giver),
                .init(beat:"先转正面再递交",lens:"全景",moves:rest,end:marks,weight:2,prop:"star",carry:giver,
                      handoff:.give,actorView:view,turnIntoView:true),
                .init(beat:"确认接手",lens:"全景",moves:rest,end:marks,weight:1)
            ])
        board.lockedShotFrames = [48,48,96,48]
        return (board,brief,view)
    }

    func testAuthoredTurnThenGiveRequiresSettledSilentFrontView() throws {
        let fixture = turnThenGive(0), board = fixture.board, brief = fixture.brief
        try board.validateGestures(brief:brief,seconds:10)
        XCTAssertEqual(board.cuts(10),[0..<48,48..<96,96..<192,192..<240])
        XCTAssertEqual(DirectorBoard.actorTurnSpan(96..<192),99..<117)
        XCTAssertEqual(board.shots[2].handoffSpan(96..<192),118..<192)
        XCTAssertEqual(board.shots[2].handoffSpan(96..<166),118..<166)
        XCTAssertEqual(board.shots[2].handoffSpan(96..<165).count,47)
        XCTAssertEqual(try DirectorVisualReview.actingFrames(board.shots[2],cut:96..<192,index:2,repair:nil),
                       [116,154,155],"Three review frames must span the morph and the later change of ownership")
        XCTAssertEqual(try board.propHolders().map { $0["star"] },[0,0,1,1])

        var short = board
        short.lockedShotFrames = [48,48,69,75]
        XCTAssertThrowsError(try short.validateGestures(brief:brief,seconds:10))
        var rear = board
        rear.shots[2].actorView = .init(actor:0,angle:.back)
        XCTAssertThrowsError(try rear.validateGestures(brief:brief,seconds:10))
        var receiverTurns = board
        receiverTurns.shots[2].actorView = .init(actor:1,angle:.front)
        XCTAssertThrowsError(try receiverTurns.validateGestures(brief:brief,seconds:10))
        var withdraw = board
        withdraw.shots[2].handoff = .withdraw
        XCTAssertThrowsError(try withdraw.validateGestures(brief:brief,seconds:10))
        var noPriorHoldingCue = board
        noPriorHoldingCue.shots[1].prop = nil
        noPriorHoldingCue.shots[1].carry = nil
        XCTAssertThrowsError(try noPriorHoldingCue.validateGestures(brief:brief,seconds:10))
        XCTAssertThrowsError(try board.validateGestures(brief:brief,seconds:10,imported:[1]))
        let speaksWhilePassing = brief.replacingOccurrences(of:"把星星递给阿洛。",with:"把星星递给阿洛，林舟说：“接住”。")
        XCTAssertThrowsError(try board.validateGestures(brief:speaksWhilePassing,seconds:10))
        let spokenVisual = try FilmAgentStory.VoicePlan.parse(speaksWhilePassing).story
        XCTAssertThrowsError(try board.validateGestures(brief:spokenVisual,seconds:10))
        let overlapping:FilmAgentStory.VoicePlan.Slot = .init(frames:90..<105,actor:Self.cast[0],text:"接住")
        XCTAssertThrowsError(try board.validateTurnHandoffSpeech(cuts:board.cuts(10),slots:[overlapping],lead:false))
        let before:FilmAgentStory.VoicePlan.Slot = .init(frames:80..<96,actor:Self.cast[0],text:"等等")
        XCTAssertNoThrow(try board.validateTurnHandoffSpeech(cuts:board.cuts(10),slots:[before],lead:false))
        let turnAfterGiving = brief.replacingOccurrences(of:"先连续转身到正面，再当面递交，林舟把星星递给阿洛",
                                                          with:"先当面递交，林舟把星星递给阿洛，再连续转身到正面")
        XCTAssertThrowsError(try board.validateGestures(brief:turnAfterGiving,seconds:10))
    }

    private func compileTurnThenGive(giver:Int,brief:String? = nil,stageFrontMouths:Bool = false,
                                     recipientSleeve:Bool = false) throws -> Project {
        let grip = DirectorPart("近臂",0,-265,"FA5511 M -12 -274 L 12 -274 L 12 -42 L -12 -42 Z")
            .withLimb(.init(hinge:Vec2(0,-165),tip:Vec2(0,-65),end:Vec2(0,-45)))
        let base = DirectorFixture.drawing.filter { $0.joint != "近臂" }+[grip]
        // A real redraw in three material contours, not a mirror or a scale
        // of the source face. The limbs and the registered palm are unchanged.
        let front = base.map { piece in
            piece.joint == "头" ? DirectorPart("头",0,-310,
                """
                FFCCAA M -39 -302 L -44 -339 Q -32 -363 0 -361 Q 31 -363 43 -338 L 37 -301 Z
                221100 M -24 -335 L -17 -342 L -10 -336 L -17 -330 Z
                221100 M 9 -336 L 17 -342 L 25 -334 L 16 -330 Z
                """) : piece
        }
        let sleeve=DirectorPart("近袖口",0,-64,"84466E M -21 -98 L 21 -98 L 21 -28 L -21 -28 Z")
        let sources:[DirectorStage.Source] = [0,1].map { actor in
            let art=base+(recipientSleeve && actor != giver ? [sleeve] : [])
            return .drawing(actor == 0 ? art : art.map { $0.lookingLeft() })
        }
        let paint:DirectorPropDrawing? = recipientSleeve ? .init(paths:[
            "FFBA46 M -52 -30 L 52 -30 L 52 30 L -52 30 Z",
            "CB6E2A M -50 15 L 50 15 L 50 29 L -50 29 Z",
            "F9D173 M -48 -29 L 48 -29 L 48 -14 L -48 -14 Z",
            "D88C36 M -29 -10 L -4 -10 L -4 -3 L -29 -3 Z"
        ]) : nil
        let fixture = turnThenGive(giver)
        var angle = giver == 0 ? front : front.map { $0.lookingLeft() }
        if stageFrontMouths {
            let head = try XCTUnwrap(angle.firstIndex { $0.joint == "头" })
            angle[head].frontMouths = Self.fixtureMouths
        }
        return try DirectorStage.compile(fixture.board,brief:brief ?? fixture.brief,seconds:10,sources:sources,
                                         original:Project(),includeScenery:false,originalProps:paint.map { ["star":$0] },
                                         actorAngles:[fixture.view:angle])
    }

    func testTurnHandoffRetakeRejectsChangedLocalSleeveInkNotUnrelatedCamera() throws {
        let fixture=turnThenGive(0),board=fixture.board,cuts=board.cuts(10),cut=cuts[2]
        var film=try compileTurnThenGive(giver:0,recipientSleeve:true)
        let contacts=try FilmPerformanceAudit.inspect(board,cuts:cuts,project:film)[2].contacts
        // The accepted terminal receiver picture is one of the production
        // guard's bounded grip-paint sampling landmarks.
        let witness=cut.upperBound-1
        XCTAssertTrue(contacts.contains { $0.prop != nil && $0.frames.contains(witness) })
        let marks=try XCTUnwrap(film.markers)
        film.productionSource = .init(text:fixture.brief,shots:cuts.indices.map { i in
            .init(marker:marks[i].id,frames:cuts[i],source:[],canReframe:false,contacts:i == 2 ? contacts : nil)
        })
        let saved=try ProjectFile.decode(JSONEncoder().encode(film))
        let hand=try DirectorStage.transferPalm(1,board:board,in:saved,failed:DirectionFailure("Fixture recipient arm missing"))
        let sleeve=try XCTUnwrap(saved.layers.first { $0.parentID == hand.parentID && $0.name.hasSuffix(" · 近袖口") })
        let prop=try XCTUnwrap(saved.layers.first { $0.tags.contains("film-prop:star") })
        let stamp=DirectorStage.TurnExposureSample(frame:witness,time:saved.frameClock.seconds(witness))
        let sample=stamp.pose(in:saved)
        let grip=try XCTUnwrap(FilmPropFoley.Grip.layer(hand.id).point(in:saved,pose:sample))
        let order=saved.renderOrder.map(\.id)
        let armOrder=try XCTUnwrap(order.firstIndex(of:hand.id)),sleeveOrder=try XCTUnwrap(order.firstIndex(of:sleeve.id))
        XCTAssertLessThan(armOrder,sleeveOrder)
        XCTAssertLessThan(sleeveOrder,try XCTUnwrap(order.firstIndex(of:prop.id)))
        XCTAssertEqual(DirectorStage.gripPaintState(arm:hand,prop:prop,grip:grip,pose:sample,stack:saved.renderOrder),.sleeveCover)
        XCTAssertNoThrow(try FilmPerformanceAudit.preserves(contacts,cut:cut,before:saved,after:saved))
        var cameraOnly=saved
        let panTime=saved.frameClock.seconds(witness)
        cameraOnly.camera.y.setKey(time:panTime,value:420,easing:.segmentStep)
        cameraOnly.camera.zoom.setKey(time:panTime,value:2.4,easing:.segmentStep)
        let crop=stamp.pose(in:cameraOnly).camera
        XCTAssertGreaterThan((grip.y-crop.center.y)*crop.zoom,saved.canvasHeight/2,
                             "The approved ink remains on stage even if this test camera excludes the grip")
        XCTAssertNotEqual(cameraOnly.camera,saved.camera)
        XCTAssertNoThrow(try FilmPerformanceAudit.preserves(contacts,cut:cut,before:saved,after:cameraOnly),
                         "The local contour witness is independent of camera framing")
        var changed=saved
        let si=try XCTUnwrap(changed.layerIndex(sleeve.id))
        var ink=try XCTUnwrap(changed.layers[si].art)
        ink.shapes[0].fillHex="#345C8E"
        changed.layers[si].art=ink
        XCTAssertEqual(changed.bones,saved.bones)
        XCTAssertEqual(changed.layer(prop.id),saved.layer(prop.id))
        let changedPose=stamp.pose(in:changed)
        XCTAssertEqual(FilmPropFoley.Grip.layer(hand.id).point(in:changed,pose:changedPose),grip,
                       "Known coordinates alone would miss a retake modifying approved sleeve pigment")
        XCTAssertThrowsError(try FilmPerformanceAudit.preserves(contacts,cut:cut,before:saved,after:changed))
    }

    func testSameShotTurnThenGiveReopensWithOnePropAndVerifiedPalms() throws {
        for giver in Self.cast.indices {
            let receiver = 1-giver, board = turnThenGive(giver).board, cuts = board.cuts(10)
            let film = try compileTurnThenGive(giver:giver)
            let p = try ProjectFile.decode(JSONEncoder().encode(film))
            let failed = DirectionFailure("Fixture needs the two real, articulated palms")
            let giverHand = try DirectorStage.transferPalm(giver,board:board,in:p,failed:failed)
            let recipient = try DirectorStage.transferPalm(receiver,board:board,in:p,failed:failed)
            let oldRoot = try XCTUnwrap(giverHand.parentID.flatMap { p.layer($0) })
            let newRoot = try XCTUnwrap(p.layers.first {
                $0.tags.contains("director:angle:front") && $0.tags.contains("director:angle-owner:"+oldRoot.id.uuidString)
            })
            let newHand = try XCTUnwrap(p.layers.first { $0.parentID == newRoot.id && $0.name.hasSuffix(" · 近臂") })
            XCTAssertNotEqual(giverHand.boundBoneIDs,newHand.boundBoneIDs)
            XCTAssertEqual(newHand.boundBoneIDs.count,3)
            let surfaces = p.layers.filter { $0.tags.contains("turn:surface") }
            XCTAssertFalse(surfaces.isEmpty)
            XCTAssertTrue(surfaces.allSatisfy(\.hasPointKeys))
            let props = p.layers.filter { $0.tags.contains("film-prop:star") }
            XCTAssertEqual(props.count,1)
            let prop = try XCTUnwrap(props.first)
            XCTAssertTrue(prop.anim.rotation.keys.isEmpty)
            XCTAssertFalse(prop.tags.contains { $0.hasPrefix("film-catch:") })

            func check(_ pose:Pose,to target:Vec2,frame:Int,file:StaticString = #filePath,line:UInt = #line) throws {
                XCTAssertTrue(pose.isVisible(prop),file:file,line:line)
                let matrix = try XCTUnwrap(pose.layerTransform[prop.id],file:file,line:line)
                XCTAssertLessThan(matrix.apply(prop.pivot).distance(to:target),1e-4,
                                  "wrong owner or a contact jump at F\(frame), giver \(giver)",file:file,line:line)
            }

            for ray in try DirectorStage.turnExposureSamples(99..<117,in:p) {
                let pose = ray.pose(in:p)
                XCTAssertFalse(pose.isVisible(oldRoot))
                XCTAssertFalse(pose.isVisible(newRoot))
                let marker = try XCTUnwrap(DirectorStage.turnMarker("director:turn-grip",in:surfaces,pose:pose)?.first)
                let waiting = try XCTUnwrap(FilmPropFoley.Grip.layer(recipient.id).point(in:p,pose:pose))
                XCTAssertGreaterThan(marker.distance(to:waiting),30,"The waiting recipient must not touch during the morph")
                try check(pose,to:marker,frame:ray.frame)
            }
            for frame in Array(96..<99)+Array(117..<240) {
                let pose = Pose(project:p,time:p.frameClock.seconds(frame))
                let holdingHand = frame < 99 ? giverHand : (frame < 155 ? newHand : recipient)
                let target = try XCTUnwrap(FilmPropFoley.Grip.layer(holdingHand.id).point(in:p,pose:pose))
                try check(pose,to:target,frame:frame)
                XCTAssertEqual(pose.isVisible(oldRoot),frame < 99 || frame >= 192)
                XCTAssertEqual(pose.isVisible(newRoot),(117..<192).contains(frame))
            }
            // A finite, real dual grip, not a midpoint teleport or a throw.
            let together = Pose(project:p,time:p.frameClock.seconds(155))
            let a = try XCTUnwrap(FilmPropFoley.Grip.layer(newHand.id).point(in:p,pose:together))
            let b = try XCTUnwrap(FilmPropFoley.Grip.layer(recipient.id).point(in:p,pose:together))
            XCTAssertLessThan(a.distance(to:b),1e-4)
            let notes = try DirectorStage.handoffNotes(board,seconds:10,in:p)
            XCTAssertTrue(notes.contains { $0.contains(Self.cast[receiver]+" 持有") })
            let report = try FilmPerformanceAudit.inspect(board,cuts:cuts,project:p)
            let contacts = report[2].contacts.filter { $0.prop == prop.id }
            XCTAssertTrue(contacts.contains { $0.palm.layer == recipient.id && $0.frames.contains(155) })
            XCTAssertTrue(contacts.contains { $0.palm.layer == newHand.id && $0.frames.contains(155) })
            XCTAssertTrue(contacts.allSatisfy { !$0.frames.overlaps(99..<117) },
                          "The bridge marker is an editable witness, not an exposed source palm bone")
            for frame in [108,155] {
                var broken = p
                let pi = try XCTUnwrap(broken.layerIndex(prop.id))
                let t = broken.frameClock.seconds(frame)
                let x = broken.layers[pi].anim.x.value(at:t)
                broken.layers[pi].anim.x.setKey(time:t,value:x+25,easing:.linear)
                XCTAssertThrowsError(try DirectorStage.handoffNotes(board,seconds:10,in:broken),
                                     "Recheck must refuse a slipped prop at F\(frame)")
                XCTAssertEqual(p.layer(prop.id),prop)
            }
        }
    }
}

extension DialogueHandoffSequenceTests {
    private func pinnedVoicePrompt(_ brief:String,footer:String) -> String {
        brief.replacingOccurrences(of:"剧情成片：10秒，",
                                   with:"剧情成片（镜头帧数：48、48、96、48帧）：",options:.anchored)
            + "\n" + footer
    }

    private static var fixtureMouths:[[VectorShape]] {
        [2.0,4,7,10].map { height in
            let r = Rect(minX:-11,minY:-317-height/2,maxX:11,maxY:-317+height/2)
            return [.init(fillHex:"#542238",commands:Shapes.rect(r))]
        }
    }

    func testSettledRecipientVoicePreservesReopenedPropAndPalms() throws {
        let giver = 0, receiver = 1
        let fixture = turnThenGive(giver), board = fixture.board, cuts = board.cuts(10)
        let cut = cuts[2]
        XCTAssertEqual(board.shots[2].turnHandoffVoiceSpan(cut),156..<191)
        let prompt = pinnedVoicePrompt(fixture.brief,footer:"7秒 阿洛台词：“收到了”")
        let voice = try FilmAgentStory.VoicePlan.parse(prompt)
        XCTAssertEqual(try FilmAgentStory.ShotTiming.parse(prompt)?.frames,[48,48,96,48])
        XCTAssertEqual(voice.beatCount,4)
        XCTAssertTrue(voice.speakingBeats.isEmpty,"The footer must not masquerade as a visual beat")
        XCTAssertFalse(voice.story.contains("收到了"),"Actual spoken words stay out of the visual brief")
        XCTAssertEqual(voice.cues.first?.startFrame,168)
        let schedule = try voice.scheduled(for:board,seconds:10).slots(seconds:10)
        XCTAssertEqual(schedule.count,1)
        let live = try XCTUnwrap(schedule.first)
        XCTAssertEqual(live.frames,168..<191,"Preserve the explicit start; cap only the available tail room")
        XCTAssertEqual(live.text,"收到了")
        XCTAssertNoThrow(try board.validateTurnHandoffSpeech(cuts:cuts,slots:schedule,lead:false))
        var late = voice
        late.cues = [.init(startFrame:180,actor:Self.cast[receiver],text:"收到了")]
        XCTAssertThrowsError(try late.scheduled(for:board,seconds:10),"Eleven available frames are not enough")
        let unapproved:[FilmAgentStory.VoicePlan.Slot] = [
            .init(frames:168..<185,actor:Self.cast[giver],text:"收到了"),
            .init(frames:101..<114,actor:Self.cast[receiver],text:"收到了"),
            .init(frames:154..<165,actor:Self.cast[receiver],text:"收到了"),
            .init(frames:182..<193,actor:Self.cast[receiver],text:"收到了")
        ]
        for slot in unapproved {
            XCTAssertThrowsError(try board.validateTurnHandoffSpeech(cuts:cuts,slots:[slot],lead:false),
                                 "Invalid dialogue window \(slot.frames) or receiver identity")
        }
        XCTAssertThrowsError(try board.validateTurnHandoffSpeech(cuts:cuts,slots:[live],lead:true))

        let compiled = try compileTurnThenGive(giver:giver,brief:voice.story)
        let head = try XCTUnwrap(compiled.layers.first { $0.name == Self.cast[receiver]+" · 头" })
        let articulations = Self.fixtureMouths
        var prepared = compiled
        let mouth = try FilmAgentStory.prepareSpeaker(Self.cast[receiver],drawnMouths:articulations,
                                                      actorIndex:receiver,atFrame:live.frames.lowerBound,in:&prepared)
        let mouthMap = [receiver:mouth]
        _ = try FilmAgentStory.performDrawing(mouth,for:receiver,name:Self.cast[receiver],guide:nil,
                                              cuts:cuts,slots:[live],roles:[0:receiver],shots:board.shots,in:&prepared)
        let lock = try FilmAgentStory.requireTurnHandoffSpeech(board,cuts:cuts,slots:[live],roles:[0:receiver],
                                                               mouths:mouthMap,in:prepared)
        XCTAssertEqual(lock,Set([2]))
        var mislabeled = prepared
        let otherMouth = try FilmAgentStory.prepareSpeaker(Self.cast[giver],drawnMouths:articulations,
                                                           actorIndex:giver,in:&mislabeled)
        XCTAssertThrowsError(try FilmAgentStory.requireTurnHandoffSpeech(board,cuts:cuts,slots:[live],roles:[0:receiver],
                                                                        mouths:[receiver:otherMouth],in:mislabeled))
        let levels = [0,1,2,3,2,1,0]
        var early = prepared
        let earlyTake = FilmAgentStory.Phonation(target:mouth,frame:108,levels:levels)
        try FilmAgentStory.applySpeech(levels,target:mouth,startFrame:earlyTake.frame,to:&early)
        XCTAssertThrowsError(try FilmAgentStory.verifyTurnHandoffSpeech([earlyTake],board:board,cuts:cuts,in:early))
        let take = FilmAgentStory.Phonation(target:mouth,frame:live.frames.lowerBound,levels:levels)
        var voiced = prepared
        try FilmAgentStory.applySpeech(levels,target:mouth,startFrame:take.frame,to:&voiced)
        let p = try ProjectFile.decode(JSONEncoder().encode(voiced))
        try FilmAgentStory.verifyTurnHandoffSpeech([take],board:board,cuts:cuts,in:p)
        let speaker = try XCTUnwrap(p.layer(mouth))
        let face = try XCTUnwrap(speaker.parentID.flatMap { p.layer($0) })
        let root = try XCTUnwrap(face.parentID.flatMap { p.layer($0) })
        XCTAssertEqual(root.name,Self.cast[receiver])
        XCTAssertEqual(speaker.childIDs.count,4)
        for (i,level) in levels.enumerated() {
            let f = take.frame+i
            let pose = Pose(project:p,time:p.frameClock.seconds(f))
            let cel = try XCTUnwrap(pose.activeSwitchChild(speaker))
            XCTAssertEqual(cel.id,speaker.childIDs[level])
            XCTAssertTrue(pose.isVisible(cel))
            XCTAssertEqual(cel.boundBoneIDs,head.boundBoneIDs)
        }
        for f in [108,155,167,175,191,192] {
            let pose = Pose(project:p,time:p.frameClock.seconds(f))
            XCTAssertEqual(pose.activeSwitchChild(speaker)?.id,speaker.childIDs.first)
        }
        XCTAssertEqual(p.layers.filter { $0.id != mouth },prepared.layers.filter { $0.id != mouth })
        XCTAssertEqual(p.bones,compiled.bones)
        XCTAssertEqual(p.camera,compiled.camera)
        XCTAssertEqual(p.markers,compiled.markers)
        let physical = try FilmPerformanceAudit.inspect(board,cuts:cuts,project:compiled)
        let afterSpeech = try FilmPerformanceAudit.inspect(board,cuts:cuts,project:p)
        XCTAssertEqual(afterSpeech[2].contacts,physical[2].contacts)
        XCTAssertEqual(try DirectorStage.handoffNotes(board,seconds:10,in:p),
                       try DirectorStage.handoffNotes(board,seconds:10,in:compiled))
        let item = try XCTUnwrap(p.layers.first { $0.tags.contains("film-prop:star") })
        XCTAssertEqual(compiled.layer(item.id),item)
        let hand = try DirectorStage.transferPalm(receiver,board:board,in:p,failed:DirectionFailure("missing receiver palm"))
        for f in live.frames {
            let pose = Pose(project:p,time:p.frameClock.seconds(f))
            let palm = try XCTUnwrap(FilmPropFoley.Grip.layer(hand.id).point(in:p,pose:pose))
            let world = try XCTUnwrap(pose.layerTransform[item.id])
            XCTAssertLessThan(world.apply(item.pivot).distance(to:palm),1e-4)
        }
    }
}

extension DialogueHandoffSequenceTests {
    func testTimedGiverAndRecipientSpeakOnTheirOwnVisibleFaces() throws {
        let giver = 0, receiver = 1
        let fixture = turnThenGive(giver), board = fixture.board, cuts = board.cuts(10), cut = cuts[2]
        let prompt = pinnedVoicePrompt(fixture.brief,
                                      footer:"5秒 林舟台词：“给你。”；7秒 阿洛台词：“收到了。”")
        let voice = try FilmAgentStory.VoicePlan.parse(prompt)
        XCTAssertEqual(voice.beatCount,4)
        XCTAssertEqual(voice.cues.map(\.startFrame),[120,168])
        XCTAssertFalse(voice.story.contains("给你。"))
        XCTAssertFalse(voice.story.contains("收到了。"))
        XCTAssertEqual(board.shots[2].turnHandoffGiverVoiceSpan(cut),119..<154)
        XCTAssertEqual(board.shots[2].turnHandoffVoiceSpan(cut),156..<191)
        let slots = try voice.scheduled(for:board,seconds:10).slots(seconds:10)
        XCTAssertEqual(slots.map(\.frames),[120..<154,168..<191])
        let speakers:[String?] = [Self.cast[giver],Self.cast[receiver]]
        XCTAssertEqual(slots.map(\.actor),speakers)
        try board.validateTurnHandoffSpeech(cuts:cuts,slots:slots,lead:false)
        // The caller validates both audio and picture copies of each cue.
        try board.validateTurnHandoffSpeech(cuts:cuts,slots:slots+slots,lead:false)

        for (actor,frames) in [(giver,101..<114),(giver,145..<157),(receiver,132..<146),(receiver,182..<194)] {
            let wrong:FilmAgentStory.VoicePlan.Slot = .init(frames:frames,actor:Self.cast[actor],text:"不合时序")
            XCTAssertThrowsError(try board.validateTurnHandoffSpeech(cuts:cuts,slots:[wrong],lead:false))
        }
        let overlapping:[FilmAgentStory.VoicePlan.Slot] = [
            .init(frames:120..<154,actor:Self.cast[giver],text:"第一句"),
            .init(frames:132..<153,actor:Self.cast[giver],text:"重叠的一句")
        ]
        XCTAssertThrowsError(try board.validateTurnHandoffSpeech(cuts:cuts,slots:overlapping,lead:false))

        let compiled = try compileTurnThenGive(giver:giver,brief:voice.story,stageFrontMouths:true)
        let old = try XCTUnwrap(compiled.layers.first { $0.parentID == nil && $0.name == Self.cast[giver] })
        let front = try XCTUnwrap(compiled.layers.first {
            $0.tags.contains("director:angle:front") && $0.tags.contains("director:angle-owner:"+old.id.uuidString)
        })
        let frontMouth = try FilmAgentStory.turnHandoffGiverMouth(board,shot:2,cut:cut,in:compiled)
        XCTAssertTrue(compiled.descendants(ofLayer:front.id).contains(frontMouth))
        XCTAssertFalse(compiled.descendants(ofLayer:old.id).contains(frontMouth))

        var silent = compiled
        let receiverMouth = try FilmAgentStory.prepareSpeaker(Self.cast[receiver],drawnMouths:Self.fixtureMouths,
                                                              actorIndex:receiver,atFrame:168,in:&silent)
        let roles = [0:giver,1:receiver], mouths = [receiver:receiverMouth], slotMouths = [0:frontMouth]
        let locks = try FilmAgentStory.requireTurnHandoffSpeech(board,cuts:cuts,slots:slots,roles:roles,
                                                                mouths:mouths,slotMouths:slotMouths,in:silent)
        XCTAssertEqual(locks,Set([2]))
        var wrongFace = silent
        let oldMouth = try FilmAgentStory.prepareSpeaker(Self.cast[giver],drawnMouths:Self.fixtureMouths,
                                                        actorIndex:giver,in:&wrongFace)
        XCTAssertThrowsError(try FilmAgentStory.requireTurnHandoffSpeech(board,cuts:cuts,slots:slots,roles:roles,
                                                                        mouths:mouths,slotMouths:[0:oldMouth],in:wrongFace))
        var obscured = silent
        let fi = try XCTUnwrap(obscured.layerIndex(front.id))
        obscured.layers[fi].anim.opacity.setKey(time:obscured.frameClock.seconds(120),value:0,easing:.segmentStep)
        XCTAssertThrowsError(try FilmAgentStory.requireTurnHandoffSpeech(board,cuts:cuts,slots:slots,roles:roles,
                                                                        mouths:mouths,slotMouths:slotMouths,in:obscured))

        let levels = [0,1,2,3,2,1,0]
        let takes = [FilmAgentStory.Phonation(target:frontMouth,frame:120,levels:levels),
                     FilmAgentStory.Phonation(target:receiverMouth,frame:168,levels:levels)]
        var voiced = silent
        for take in takes {
            try FilmAgentStory.applySpeech(take.levels,target:take.target,startFrame:take.frame,to:&voiced)
        }
        let p = try ProjectFile.decode(JSONEncoder().encode(voiced))
        try FilmAgentStory.verifyTurnHandoffSpeech(takes,board:board,cuts:cuts,in:p)
        for (speaker,take) in takes.enumerated() {
            let mouth = try XCTUnwrap(p.layer(take.target))
            let other = try XCTUnwrap(p.layer(takes[1-speaker].target))
            XCTAssertEqual(mouth.childIDs.count,4)
            for (step,level) in levels.enumerated() {
                let pose = Pose(project:p,time:p.frameClock.seconds(take.frame+step))
                let visible = try XCTUnwrap(pose.activeSwitchChild(mouth))
                XCTAssertEqual(visible.id,mouth.childIDs[level])
                XCTAssertTrue(pose.isVisible(visible))
                XCTAssertEqual(pose.activeSwitchChild(other)?.id,other.childIDs.first)
            }
        }
        for frame in [118,154,155,191] {
            let pose = Pose(project:p,time:p.frameClock.seconds(frame))
            for take in takes {
                let mouth = try XCTUnwrap(p.layer(take.target))
                XCTAssertEqual(pose.activeSwitchChild(mouth)?.id,mouth.childIDs.first,
                               "Both mouths must remain closed on guard F\(frame)")
            }
        }
        let mouthIDs = Set(takes.map(\.target))
        XCTAssertEqual(p.layers.filter { !mouthIDs.contains($0.id) },silent.layers.filter { !mouthIDs.contains($0.id) })
        XCTAssertEqual(p.bones,compiled.bones)
        XCTAssertEqual(p.camera,compiled.camera)
        XCTAssertEqual(p.markers,compiled.markers)
        let props = p.layers.filter { $0.tags.contains("film-prop:star") }
        XCTAssertEqual(props.count,1)
        let prop = try XCTUnwrap(props.first)
        XCTAssertEqual(p.layer(prop.id),compiled.layer(prop.id))
        let before = try FilmPerformanceAudit.inspect(board,cuts:cuts,project:compiled)
        let after = try FilmPerformanceAudit.inspect(board,cuts:cuts,project:p)
        XCTAssertEqual(after[2].contacts,before[2].contacts)
        try FilmPerformanceAudit.preserves(before[2].contacts,cut:cut,before:compiled,after:p)

        var slipped = p
        let pi = try XCTUnwrap(slipped.layerIndex(prop.id))
        let when = p.frameClock.seconds(123), x = prop.anim.x.value(at:when)
        slipped.layers[pi].anim.x.setKey(time:when,value:x+25,easing:.linear)
        XCTAssertThrowsError(try FilmAgentStory.verifyTurnHandoffSpeech(takes,board:board,cuts:cuts,in:slipped))
    }
}
