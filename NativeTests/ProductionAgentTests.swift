import XCTest
@testable import Animuse

final class ProductionAgentTests:XCTestCase {
    func testDuelClockHasTwoSeparatedAttacksAndReservesReviewPeaks() throws {
        var shot = DirectorBoard.Shot(beat:"闪身反击",lens:"双人",moves:["闪避","反击"],end:[39,61],weight:2)
        shot.duel = .init(counter:true)
        XCTAssertTrue(shot.duelBeats(11..<46).isEmpty)
        XCTAssertTrue(shot.duelBeats(11..<252).isEmpty)
        for count in 36...240 {
            let cut = 113..<(113+count)
            let beats = shot.duelBeats(cut)
            XCTAssertEqual(beats.map(\.actor),[1,0])
            guard beats.count == 2 else { return }
            XCTAssertEqual(beats[0].end,beats[1].start)
            for beat in beats {
                XCTAssertEqual(beat.sample(beat.loaded).load,1)
                XCTAssertEqual(beat.sample(beat.peak).reach,1)
                XCTAssertEqual(beat.sample(beat.peak-1).dodge,1)
                XCTAssertEqual(beat.sample(beat.start).reach,0)
                XCTAssertEqual(beat.sample(beat.end).dodge,0)
                XCTAssertEqual(beat.sample(beat.end).reach,0)
                XCTAssertTrue((3...5).contains(beat.peak-beat.loaded))
            }
            let plan = try DirectorVisualReview.samplingPlan(shots:[shot],cuts:[cut])
            XCTAssertNil(plan[0].reference)
            XCTAssertEqual(plan[0].frames,[beats[0].loaded,beats[0].peak,beats[1].peak])
        }
        shot.duel = .init(counter:false)
        XCTAssertEqual(shot.duelBeats(40..<58).count,1)
        XCTAssertTrue(shot.duelBeats(40..<57).isEmpty)
        shot.moves = ["反击","反击"]
        XCTAssertTrue(shot.duelBeats(40..<100).isEmpty)
    }

    func testVisualConsecutiveWindowsUseNativeTransitionAndStayInsideCut() throws {
        typealias Window = DirectorVisualReview.EventWindow
        XCTAssertNil(Window(.turnExit,anchor:10,cut:10..<11))
        XCTAssertNil(Window(.turnExit,anchor:11,cut:10..<12))
        XCTAssertNil(Window(.turnExit,anchor:13,cut:10..<13))
        XCTAssertEqual(Window(.turnExit,anchor:10,cut:10..<15)?.frames,[10,11,12])
        XCTAssertEqual(Window(.turnExit,anchor:14,cut:10..<15)?.frames,[12,13,14])

        var shot = DirectorBoard.Shot(beat:"递交",lens:"双人",moves:["静候","静候"],end:[39,61],weight:2)
        shot.location = "站台"
        shot.handoff = .give
        shot.carry = 0
        shot.prop = "star"
        for n in 48...240 {
            let cut=100..<(100+n)
            let w=try XCTUnwrap(DirectorVisualReview.eventWindow(shot,cut:cut))
            XCTAssertEqual(w.event,.transfer)
            let next = 100+n/2
            XCTAssertEqual(w.frames,[next-1,next,next+1])
            XCTAssertTrue(w.frames.allSatisfy(cut.contains))
            for j in 0..<3 { XCTAssertTrue(w.caption.contains("image \(j+1) = F\(w.frames[j])")) }
            let plan=try DirectorVisualReview.samplingPlan(shots:[shot,shot],cuts:[cut,(100+n)..<(100+2*n)])
            XCTAssertTrue(plan.allSatisfy { $0.reference == nil && $0.reserved == nil })
        }
        let cut = 100..<201
        shot.handoff = .withdraw
        XCTAssertEqual(DirectorVisualReview.eventWindow(shot,cut:cut)?.frames,[167,168,169])
        XCTAssertNil(DirectorVisualReview.eventWindow(shot,cut:100..<147))
        shot.handoff = nil
        shot.carry = nil
        shot.moves = ["抛出","接住"]
        let catchBeat=try XCTUnwrap(DirectorVisualReview.eventWindow(shot,cut:cut))
        XCTAssertEqual(catchBeat.event,.catchGrip)
        XCTAssertEqual(catchBeat.anchor,DirectorStage.flightFrames(cut).arrival)

        shot.prop = nil; shot.moves = ["静候","静候"]
        shot.actorView = .init(actor:0,angle:.back)
        shot.turnIntoView = true
        let turn=try XCTUnwrap(DirectorVisualReview.eventWindow(shot,cut:cut))
        XCTAssertEqual(turn.event,.turnExit)
        XCTAssertEqual(turn.anchor,DirectorBoard.actorTurnSpan(cut).upperBound)
        XCTAssertEqual(turn.frames,[120,121,122])
        shot.actorView = nil; shot.turnIntoView = nil
        XCTAssertNil(DirectorVisualReview.eventWindow(shot,cut:cut))

        shot.listenerReaction = .init(actor:1,toward:0,timing:.init(start:36,peak:61,release:80,end:100))
        let reaction=try XCTUnwrap(DirectorVisualReview.eventWindow(shot,cut:cut))
        XCTAssertEqual(reaction.event,.reactionPeak)
        XCTAssertEqual(reaction.anchor,shot.reactionWindow(cut)?.peak)
        XCTAssertEqual(reaction.frames,[160,161,162])
        XCTAssertNotEqual(reaction.frames,try DirectorVisualReview.actingFrames(shot,cut:cut,index:0,repair:nil))
        let longer = 100..<241
        XCTAssertEqual(DirectorVisualReview.eventWindow(shot,cut:longer)?.anchor,shot.reactionWindow(longer)?.peak)
        XCTAssertNotEqual(DirectorVisualReview.eventWindow(shot,cut:longer)?.anchor,reaction.anchor)
    }

    func testTurnBeforeGiveKeepsLateContactClockAndRejectsUnapprovedCombinations() throws {
        let rest = ["静候","静候"], close = [41,59], wide = [30,70]
        let before = "两人走近至相距十八。林舟站定持星。"
        let after = "阿洛静候并继续持星。"
        let beat = "林舟先原地连续转身到正面，再当面递交，林舟把星星递给阿洛。"
        let brief = "剧情成片：" + before + beat + after
        let front = DirectorBoard.ActorView(actor:0,angle:.front)
        var board = DirectorBoard(title:"星星交接",setting:"站台",
            cast:[.init(name:"林舟",design:"棕衣"),.init(name:"阿洛",design:"蓝衣")],
            shots:[
                .init(beat:"走近",lens:"全景",moves:["前行","前行"],end:close,weight:1),
                .init(beat:"站定持星",lens:"全景",moves:rest,end:close,weight:1,prop:"star",carry:0),
                .init(beat:"转到正面后递出星星",lens:"双人",moves:rest,end:close,weight:2,prop:"star",carry:0,
                      handoff:.give,actorView:front,turnIntoView:true),
                .init(beat:"接住后的持有",lens:"全景",moves:rest,end:close,weight:1)
            ])
        board.lockedShotFrames = [36,36,70,26]
        XCTAssertNoThrow(try board.checked(brief:brief))
        XCTAssertNoThrow(try board.validateGestures(brief:brief,seconds:7))
        let cuts=board.cuts(7)
        XCTAssertEqual(cuts[2],72..<142)
        XCTAssertEqual(board.shots[2].handoffSpan(cuts[2]),94..<142)
        XCTAssertEqual(board.shots[2].handoffFirstReceiver(cuts[2]),118)
        XCTAssertEqual(try board.propHolders().map { $0["star"] },[nil,0,1,1])
        XCTAssertTrue(board.anglePalmViews.contains(front))
        XCTAssertTrue(board.needsTurnPalm(0))
        XCTAssertEqual(DirectorVisualReview.eventWindow(board.shots[2],cut:cuts[2])?.frames,[117,118,119])
        XCTAssertEqual(try DirectorVisualReview.actingFrames(board.shots[2],cut:cuts[2],index:2,repair:nil),[92,117,118])

        for body in [
            before + "林舟先当面递交，再连续转身到正面。" + after,
            before + "林舟连续转身到正面。林舟当面递交星星。" + after,
            before + "阿洛先连续转身到正面，再递给林舟星星。" + after,
            before + "林舟不要连续转身到正面，再当面递交。" + after,
            before + "林舟先连续转身到正面，再当面递交，林舟说：“拿好。”" + after
        ] {
            XCTAssertThrowsError(try board.checked(brief:"剧情成片："+body),body)
        }

        var changed=board
        changed.lockedShotFrames = [36,36,69,27]
        XCTAssertThrowsError(try changed.validateGestures(brief:brief,seconds:7))
        changed=board;changed.shots[2].handoff = .withdraw
        XCTAssertThrowsError(try changed.checked(brief:brief))
        changed=board;changed.shots[2].actorView = .init(actor:0,angle:.back)
        XCTAssertThrowsError(try changed.checked(brief:brief))
        changed=board;changed.shots[2].actorView = .init(actor:1,angle:.front)
        XCTAssertThrowsError(try changed.checked(brief:brief))
        changed=board;changed.shots[2].moves[0]="前行"
        XCTAssertThrowsError(try changed.checked(brief:brief))
        changed=board;changed.shots[2].actorView=nil;changed.shots[2].turnIntoView=nil
        XCTAssertThrowsError(try changed.checked(brief:brief)) // do not silently drop the turn
        changed=board;changed.shots[2].location="另一处"
        XCTAssertThrowsError(try changed.validateGestures(brief:brief,seconds:7))
        changed=board;changed.shots[0].end=wide
        XCTAssertThrowsError(try changed.validateGestures(brief:brief,seconds:7))
        XCTAssertThrowsError(try board.validateGestures(brief:brief,seconds:7,imported:[1]))

        typealias Slot = FilmAgentStory.VoicePlan.Slot
        let clean = Slot(frames:36..<72,actor:"林舟",text:"未进入同镜")
        let crossing = Slot(frames:36..<73,actor:"林舟",text:"跨切")
        let silentNarration = Slot(frames:72..<143,actor:nil,text:"旁白不驱动口型")
        XCTAssertNoThrow(try board.validateTurnHandoffSpeech(cuts:cuts,slots:[clean,silentNarration],lead:false))
        XCTAssertThrowsError(try board.validateTurnHandoffSpeech(cuts:cuts,slots:[crossing],lead:false))
        XCTAssertThrowsError(try board.validateTurnHandoffSpeech(cuts:cuts,slots:[],lead:true))
    }

    func testSettledReceiverVoiceRequiresExactTimedWindowAndOriginalRole() throws {
        let front=DirectorBoard.ActorView(actor:0,angle:.front)
        let still=["静候","静候"], marks=[41,59]
        let board=DirectorBoard(title:"星星交接",setting:"站台",
            cast:[.init(name:"林舟",design:"棕衣"),.init(name:"阿洛",design:"蓝衣")],
            shots:[
                .init(beat:"站定",lens:"全景",moves:still,end:marks,weight:1,prop:"star",carry:0),
                .init(beat:"转身递出",lens:"双人",moves:still,end:marks,weight:3,prop:"star",carry:0,handoff:.give,
                      actorView:front,turnIntoView:true),
                .init(beat:"持稳",lens:"全景",moves:still,end:marks,weight:1)
            ],lockedShotFrames:[36,96,36])
        let cuts=board.cuts(7)
        let safe=try XCTUnwrap(board.shots[1].turnHandoffVoiceSpan(cuts[1]))
        XCTAssertEqual(safe,96..<131)
        XCTAssertNil(board.shots[0].turnHandoffVoiceSpan(cuts[0]))
        XCTAssertTrue(board.isTurnHandoffReceiver(" 阿洛 ",shot:1))
        XCTAssertFalse(board.isTurnHandoffReceiver("主角",shot:1))
        XCTAssertFalse(board.isTurnHandoffReceiver("林舟",shot:1))

        let raw = "生成7秒动画视频，两人在站台站定，林舟持星。林舟先连续转身到正面，再当面递交给阿洛。阿洛停住。4秒 阿洛台词：“收到。”"
        let plan = try FilmAgentStory.VoicePlan.parse(raw)
        XCTAssertFalse(plan.story.contains("收到"))
        XCTAssertTrue(plan.speakingBeats.isEmpty)
        XCTAssertEqual(plan.cues.first?.startFrame,96)
        let received = try plan.scheduled(for:board,seconds:7).slots(seconds:7)
        XCTAssertEqual(received.first?.frames,safe)
        XCTAssertNoThrow(try board.validateTurnHandoffSpeech(cuts:cuts,slots:received,lead:false))

        let invalid:[FilmAgentStory.VoicePlan.Slot] = [
            .init(frames:95..<131,actor:"阿洛",text:"转身"),
            .init(frames:96..<132,actor:"阿洛",text:"切点"),
            .init(frames:125..<135,actor:"阿洛",text:"跨镜"),
            .init(frames:96..<107,actor:"阿洛",text:"太短"),
            .init(frames:96..<131,actor:"林舟",text:"错误角色"),
            .init(frames:96..<131,actor:"主角",text:"别名"),
            .init(frames:96..<131,actor:"阿洛",text:"另配动作",acting:"点头"),
            .init(frames:24..<97,actor:"阿洛",text:"提前跨镜")
        ]
        for slot in invalid { XCTAssertThrowsError(try board.validateTurnHandoffSpeech(cuts:cuts,slots:[slot],lead:false)) }
        XCTAssertThrowsError(try board.validateTurnHandoffSpeech(cuts:cuts,slots:received,lead:true))
        XCTAssertNoThrow(try board.validateTurnHandoffSpeech(cuts:cuts,
            slots:[.init(frames:12..<36,actor:"林舟",text:"上一镜对白"),
                   .init(frames:36..<140,actor:nil,text:"画外旁白")],lead:false))
    }

    func testTimedGiverAndReceiverUseDisjointSettledMouthWindowsAndOneVisualRequest() throws {
        let front=DirectorBoard.ActorView(actor:0,angle:.front), marks=[41,59], still=["静候","静候"]
        let board=DirectorBoard(title:"交接",setting:"站台",
            cast:[.init(name:"林舟",design:"棕衣"),.init(name:"阿洛",design:"蓝衣")],
            shots:[
                .init(beat:"两人走近",lens:"全景",moves:["前行","前行"],end:marks,weight:1),
                .init(beat:"站定持星",lens:"全景",moves:still,end:marks,weight:1,prop:"star",carry:0),
                .init(beat:"转稳后递出",lens:"双人",moves:still,end:marks,weight:3,prop:"star",carry:0,
                      handoff:.give,actorView:front,turnIntoView:true),
                .init(beat:"接手站稳",lens:"全景",moves:still,end:marks,weight:1)
            ],lockedShotFrames:[48,48,96,48])
        let cuts=board.cuts(10)
        XCTAssertEqual(cuts[2],96..<192)
        let shot=board.shots[2]
        XCTAssertEqual(shot.turnHandoffGiverVoiceSpan(cuts[2]),119..<154)
        XCTAssertEqual(shot.turnHandoffVoiceSpan(cuts[2]),156..<191)
        XCTAssertNil(shot.turnHandoffVoiceSpan(cuts[2],actor:2))
        XCTAssertEqual(board.turnHandoffVoicing(" 林舟 ",shot:2,cut:cuts[2])?.role,0)
        XCTAssertEqual(board.turnHandoffVoicing("阿洛",shot:2,cut:cuts[2])?.role,1)
        XCTAssertNil(board.turnHandoffVoicing("主角",shot:2,cut:cuts[2]))

        let raw="剧情成片（镜头帧数：48、48、96、48帧）：两人走近。林舟站定持星。"
            + "林舟先连续转身到正面，再当面递交给阿洛。阿洛握住星星。\n5秒 林舟台词：“拿好。”；7秒 阿洛台词：“收到了。”"
        let plan=try FilmAgentStory.VoicePlan.parse(raw)
        XCTAssertFalse(plan.story.contains("拿好"))
        XCTAssertFalse(plan.story.contains("收到了"))
        XCTAssertTrue(plan.speakingBeats.isEmpty)
        let voices=try plan.scheduled(for:board,seconds:10).slots(seconds:10)
        XCTAssertEqual(voices.map(\.frames),[120..<154,168..<191])
        XCTAssertEqual(board.turnHandoffGiverShot(voices[0],cuts:cuts),2)
        XCTAssertNil(board.turnHandoffGiverShot(voices[1],cuts:cuts))
        XCTAssertNoThrow(try board.validateTurnHandoffSpeech(cuts:cuts,slots:voices+voices,lead:false))

        typealias Slot=FilmAgentStory.VoicePlan.Slot
        let bad:[Slot] = [
            .init(frames:118..<146,actor:"林舟",text:"尚未转稳"),
            .init(frames:120..<155,actor:"林舟",text:"占用休止帧"),
            .init(frames:168..<191,actor:"林舟",text:"道具已易主"),
            .init(frames:120..<154,actor:"阿洛",text:"尚未接稳"),
            .init(frames:120..<154,actor:"林舟",text:"加入其它表演",acting:"点头")
        ]
        for slot in bad { XCTAssertThrowsError(try board.validateTurnHandoffSpeech(cuts:cuts,slots:[slot],lead:false)) }
        let overlap=Slot(frames:132..<153,actor:"林舟",text:"重叠")
        XCTAssertThrowsError(try board.validateTurnHandoffSpeech(cuts:cuts,slots:[voices[0],overlap],lead:false))

        let review=try XCTUnwrap(DirectorVisualReview.handoffSpeechImages(shot,cut:cuts[2],witnesses:[0:138,1:178]))
        XCTAssertEqual(review.frames,[138,155,178])
        XCTAssertTrue(review.caption.contains("Image 1 = F138"))
        XCTAssertTrue(review.caption.contains("Image 3 = F178"))
        XCTAssertTrue(review.caption.contains("not a dialogue sample"))
        XCTAssertEqual(DirectorVisualReview.handoffSpeechImages(shot,cut:cuts[2],witnesses:[0:119])?.frames,[119,120,121])
        XCTAssertNil(DirectorVisualReview.handoffSpeechImages(shot,cut:cuts[2],witnesses:[0:178,1:138]))
    }

    func testGuardSurvivesBothJabAndCounterHandoffs() throws {
        var shot=DirectorBoard.Shot(beat:"闪身反击",lens:"全景",moves:["反击","闪避"],end:[41,59],weight:1)
        shot.duel = .init(counter:true,strikes:2)
        let beats=shot.duelBeats(17..<71)
        XCTAssertEqual(beats.count,3)
        for (a,b) in zip(beats,beats.dropFirst()) {
            XCTAssertEqual(a.guardWeight(a.end),1)
            XCTAssertEqual(b.guardWeight(b.start),1)
            XCTAssertEqual(a.guardWeight(a.peak),0)
            XCTAssertEqual(b.guardWeight(b.loaded),0)
            for actor in 0...1 {
                let stance=DirectorStage.DuelStance(actor:actor,beats:beats)
                XCTAssertEqual(stance.compression(Double(a.end)),0.28,accuracy:1e-8)
                XCTAssertGreaterThan(stance.compression(Double(a.end)-0.5),0)
                XCTAssertGreaterThan(stance.compression(Double(a.end)+0.5),0)
            }
        }
    }

    func testSeatedRecoveryRequiresExplicitOrderedStoryAndKeepsHit() throws {
        let line="林舟一拳击中阿洛胸口，阿洛向后跌坐在地，随后重新站起。"
        XCTAssertTrue(DirectorBoard.seatedRecovery(line,attacker:"林舟"))
        XCTAssertFalse(DirectorBoard.seatedRecovery(line,attacker:"阿洛"))
        for text in ["“"+line+"”","一拳击中胸口。阿洛跌坐又起身","一拳击中胸口，他差点跌坐又站起来",
                     "一拳击中胸口，他跌坐后没能起身","一拳击中胸口，他起身后跌坐","一拳落空，阿洛跌坐后站起来"] {
            XCTAssertFalse(DirectorBoard.seatedRecovery(text))
        }
        var shot=DirectorBoard.Shot(beat:"受击后起身",lens:"全景",moves:["受击","反击"],end:[41,59],weight:1)
        shot.duel = .init(counter:false,fallAndRise:true)
        XCTAssertTrue(shot.duelBeats(17..<88).isEmpty)
        for count in 72...240 {
            let cut=17..<(17+count)
            let hit=try XCTUnwrap(shot.duelBeats(cut).first)
            let r=try XCTUnwrap(hit.recovery)
            XCTAssertEqual(r.start,hit.recoilPeak)
            XCTAssertLessThan(r.seated,r.gather)
            XCTAssertLessThan(r.gather,r.push)
            XCTAssertEqual(hit.sample(r.seated).reach,0)
            XCTAssertEqual(hit.recoil(r.seated),0)
            XCTAssertEqual(r.sample(Double(r.seated)).down,1)
            XCTAssertEqual(r.sample(Double(r.push)).lean,20)
            XCTAssertEqual(r.sample(Double(r.end)).down,0,accuracy:1e-9)
            XCTAssertEqual(try DirectorVisualReview.actingFrames(shot,cut:cut,index:0,repair:nil),[hit.peak,r.seated,r.push])
            for f in hit.peak...hit.release {
                XCTAssertEqual(hit.sample(f).reach,1)
                for actor in 0...1 {
                    let stance=DirectorStage.DuelStance(actor:actor,beats:[hit])
                    XCTAssertEqual(stance.compression(Double(f)),0)
                    XCTAssertEqual(stance.recovery == nil,actor == hit.actor)
                }
            }
        }
        shot.moves=["闪避","反击"]
        XCTAssertTrue(shot.duelBeats(0..<96).isEmpty)
        shot.duel = .init(counter:true,fallAndRise:true)
        XCTAssertFalse(try XCTUnwrap(shot.duel).valid)
    }

    func testOneHandSupportRequiresOrderedEvidenceAndAnOpenPalm() throws {
        let text="林舟一拳击中阿洛胸口，阿洛跌坐在地，一手撑住地面，重新站起。"
        XCTAssertTrue(DirectorBoard.seatedRecovery(text,attacker:"林舟",handPlant:true))
        for other in ["双手撑地","左手撑地","没用手撑地","扶着椅子","差点用手撑地","“一手撑地”","林舟一手撑地"] {
            let brief=text.replacingOccurrences(of:"一手撑住地面",with:other)
            XCTAssertFalse(DirectorBoard.seatedRecovery(brief,attacker:"林舟",handPlant:true))
        }
        XCTAssertFalse(DirectorBoard.seatedRecovery("甲一拳击中乙胸口，乙跌坐后起身，再单手撑地。",handPlant:true))
        var shot=DirectorBoard.Shot(beat:"撑地起身",lens:"全景",moves:["反击","受击"],end:[41,59],weight:1)
        shot.duel = .init(counter:false,handPlant:true)
        XCTAssertTrue(shot.duelBeats(0..<72).isEmpty)
        shot.duel = .init(counter:false,fallAndRise:true,handPlant:true)
        let copy=try JSONDecoder().decode(DirectorBoard.Shot.self,from:JSONEncoder().encode(shot))
        for count in 72...240 {
            let cut=29..<(29+count)
            let beat=try XCTUnwrap(copy.duelBeats(cut).first)
            let r=try XCTUnwrap(beat.recovery)
            XCTAssertTrue(r.seated<r.plant && r.plant<r.gather && r.gather<r.lift && r.lift<r.push)
            XCTAssertLessThan(r.sample(Double(r.lift)).down,0.94)
            XCTAssertEqual(try DirectorVisualReview.actingFrames(copy,cut:cut,index:0,repair:nil),[beat.peak,r.gather,r.push])
            for frame in [r.plant,r.gather,r.lift] {
                let palm=DirectorStage.handPose(copy,actor:1,near:true,cut:cut,frame:frame,holding:false)
                XCTAssertEqual(palm.curl,0)
                XCTAssertGreaterThan(palm.pressure,0.5)
                XCTAssertGreaterThan(palm.spread,0)
                XCTAssertEqual(DirectorStage.handPose(copy,actor:0,near:true,cut:cut,frame:frame,holding:false).pressure,0)
            }
        }
    }

    func testBothHandsNeedDistinctEvidenceAndStaggeredSupport() throws {
        let text="林舟一拳击中阿洛胸口，阿洛跌坐在地，双手撑地，重新站起。"
        for action in ["双手撑地","两手按住地板","两只手向后撑在地上","双掌撑在身后的地面"] {
            let line=text.replacingOccurrences(of:"双手撑地",with:action)
            XCTAssertTrue(DirectorBoard.seatedRecovery(line,attacker:"林舟",handPlant:true,bothHands:true))
            XCTAssertFalse(DirectorBoard.seatedRecovery(line,attacker:"林舟",handPlant:true))
        }
        for action in ["一手撑地","双手撑着椅子","没有双手撑地","双手抱膝","林舟双手撑地","“双手撑地”","双手按住地图"] {
            let line=text.replacingOccurrences(of:"双手撑地",with:action)
            XCTAssertFalse(DirectorBoard.seatedRecovery(line,attacker:"林舟",handPlant:true,bothHands:true))
        }
        var shot=DirectorBoard.Shot(beat:"双手撑地",lens:"全景",moves:["受击","反击"],end:[41,59],weight:1)
        shot.duel = .init(counter:false,fallAndRise:true,bothHands:true)
        XCTAssertTrue(shot.duelBeats(0..<72).isEmpty)
        shot.duel = .init(counter:false,fallAndRise:true,handPlant:true,bothHands:true)
        let restored=try JSONDecoder().decode(DirectorBoard.Shot.self,from:JSONEncoder().encode(shot))
        for n in 72...240 {
            let cut=23..<(23+n)
            let r=try XCTUnwrap(restored.duelBeats(cut).first?.recovery)
            let far=try XCTUnwrap(r.hold(near:false)),near=try XCTUnwrap(r.hold(near:true))
            XCTAssertGreaterThan(far.lowerBound,r.seated)
            XCTAssertLessThan(far.lowerBound,near.lowerBound)
            XCTAssertTrue(near.contains(r.gather) && far.contains(r.gather))
            XCTAssertLessThan(far.upperBound,near.upperBound)
            func pressure(_ front:Bool,_ frame:Int) -> Double {
                DirectorStage.handPose(restored,actor:0,near:front,cut:cut,frame:frame,holding:false).pressure
            }
            XCTAssertGreaterThan(pressure(false,far.lowerBound),pressure(true,far.lowerBound))
            XCTAssertGreaterThan(pressure(true,r.gather),0.5)
            XCTAssertGreaterThan(pressure(false,r.gather),0.5)
            XCTAssertLessThan(pressure(false,near.upperBound),pressure(true,near.upperBound))
        }
    }

    func testComboAndImpactUseDistinctExposureClocks() throws {
        var shot = DirectorBoard.Shot(beat:"连击",lens:"双人",moves:["反击","闪避"],end:[41,59],weight:1)
        let cut = 24..<96
        shot.duel = .init(counter:true,strikes:2)
        let beats = shot.duelBeats(cut)
        XCTAssertEqual(beats.map(\.actor),[0,0,1])
        XCTAssertEqual(try DirectorVisualReview.actingFrames(shot,cut:cut,index:0,repair:nil),beats.map(\.peak))
        XCTAssertTrue(beats.allSatisfy { $0.recoil($0.recoilPeak) == 0 })
        shot.duel = .init(counter:true,strikes:3)
        XCTAssertTrue(shot.duelBeats(cut).isEmpty)
        shot.moves = ["反击","受击"]
        shot.duel = .init(counter:false)
        let hit = try XCTUnwrap(shot.duelBeats(cut).first)
        XCTAssertTrue(hit.impact)
        for f in hit.peak...hit.release {
            XCTAssertEqual(hit.sample(f).reach,1)
            XCTAssertEqual(hit.sample(f).dodge,0)
            XCTAssertEqual(hit.recoil(f),0)
        }
        XCTAssertEqual(hit.recoil(hit.recoilPeak),1)
        XCTAssertEqual(hit.recoil(hit.end),0)
        XCTAssertTrue(DirectorBoard.torsoStrike("林舟一拳击中阿洛胸口"))
        XCTAssertFalse(DirectorBoard.torsoStrike("他说：“一拳击中阿洛胸口。”"))
        XCTAssertFalse(DirectorBoard.torsoStrike("一拳没能击中胸口"))
        let arm=DirectorPart("近臂",0,0,"FFEECC M 0 0 L 70 0 L 70 20 L 0 20 Z").art
        let body=DirectorPart("躯干",60,5,"EEAA44 M 60 0 L 100 0 L 100 80 L 60 80 Z").art
        let head=Rect(minX:50,minY:-30,maxX:95,maxY:-5)
        XCTAssertTrue(DirectorStage.torsoContact(arm:arm,torso:body,head:head,palm:Vec2(65,10),radius:8))
        XCTAssertFalse(DirectorStage.torsoContact(arm:arm,torso:body,head:head,palm:Vec2(30,10),radius:8))
        XCTAssertFalse(DirectorStage.torsoContact(arm:arm,torso:body,head:body.bounds,palm:Vec2(65,10),radius:8))
        let fabric = DirectorStage.duelFabric(cut.map { 32*hit.sample($0).reach },segments:3,flex:90)
        XCTAssertEqual(fabric.first,[0,0,0])
        XCTAssertEqual(fabric.last,[0,0,0])
        XCTAssertTrue(fabric.contains { abs($0[2]) > 0.1 })
    }

    func testSmartHingeUsesOnlyBlendedAnchorsAndKeepsNeutralArtwork() throws {
        let limb = DirectorPart.Limb(hinge:Vec2(0,50),tip:Vec2(0,100))
        let shape = VectorShape(fillHex:"#336699",commands:[
            .move(Vec2(-10,0)),.line(Vec2(10,0)),.line(Vec2(10,50)),
            .line(Vec2(10,100)),.line(Vec2(-10,100)),.line(Vec2(-10,50)),.close])
        var layer = DirectorStage.vector("近臂",[shape],1)
        let ids = [UUID(),UUID()]
        layer.pivot = .zero
        layer.boundBoneIDs = ids
        layer.bindingMode = .smooth
        let grid = layer.meshSpec()
        let vertices = MeshBuilder.grid(bounds:grid.bounds,columns:grid.columns,rows:grid.rows).positions
        layer.weightOverrides = Dictionary(uniqueKeysWithValues:vertices.enumerated().map { i,v in
            (i,Dictionary(uniqueKeysWithValues:zip(ids,limb.weights(at:v,from:.zero))))
        })
        let art = try XCTUnwrap(layer.art)
        DirectorStage.bindHingeCorrection(limb,to:&layer)
        let track = try XCTUnwrap(layer.smartShapes?.first)
        XCTAssertEqual(track.driver,ids[1])
        XCTAssertEqual(track.stops.count,8)
        XCTAssertTrue(track.stops.allSatisfy { $0.indices == [2,5] })
        try layer.validateSmartShapes(bones:Set(ids))
        XCTAssertTrue(layer.smartOffsets(in:art,rotations:[ids[1]:0]).isEmpty)
        let bend = layer.smartOffsets(in:art,rotations:[ids[1]:90])
        XCTAssertEqual(bend,layer.smartOffsets(in:art,rotations:[ids[1]:-90]))
        XCTAssertEqual(bend.count,2)
        XCTAssertTrue(bend.values.allSatisfy { $0.length > 0 && $0.length <= 1.401 })
        let installed = layer
        DirectorStage.bindHingeCorrection(limb,to:&layer)
        XCTAssertEqual(layer,installed)
        XCTAssertEqual(DirectorStage.hingeGain(weight:0.5,degrees:60),0.14,accuracy:1e-8)
        XCTAssertEqual(DirectorStage.hingeGain(weight:1,degrees:90),0)
    }

    func testListenerUsesPicturePartnerReflectionAndExplicitCue() throws {
        var shot = DirectorBoard.Shot(beat:"回头看",lens:"全景",moves:["静候","静候","静候"],end:[20,50,80],weight:1)
        let slots:[FilmAgentStory.VoicePlan.Slot] = [
            .init(frames:0..<30,actor:"甲",text:"来"),.init(frames:30..<72,actor:"丙",text:"好")]
        func gaze(_ mirrored:Bool = false) -> FilmAgentStory.Listening? {
            FilmAgentStory.listening(1,shot:shot,cut:24..<72,slots:slots,roles:[0:0,1:2],mirrored:mirrored)
        }
        XCTAssertEqual(gaze()?.localX,1)
        XCTAssertEqual(gaze(true)?.localX,-1)
        shot.listenerReaction = .init(actor:1,toward:0,expression:"担心")
        XCTAssertEqual(gaze()?.localX,-1)
        XCTAssertEqual(gaze()?.expression,"担心")
        XCTAssertNotNil(gaze()?.window)
        shot.listenerReaction?.expression = "未知"
        XCTAssertNil(gaze()?.expression)
        XCTAssertNil(FilmAgentStory.listening(1,shot:shot,cut:24..<72,slots:slots,roles:[0:0,1:1],mirrored:false))
    }

    func testSeriesDeliveryKeepsOldJobsAndNamesTheJoinedMovie() throws {
        let single = try FilmEpisodePlan("林舟回家。")
        let old = FilmSeriesProgress(plan:single)
        let reopened = try PropertyListDecoder().decode(FilmSeriesProgress.self,from:PropertyListEncoder().encode(old))
        XCTAssertNil(reopened.combine)
        XCTAssertNil(reopened.combined)
        let folder = FileManager.default.temporaryDirectory
        XCTAssertEqual(reopened.combinedURL(in:folder).lastPathComponent,"Episode-001.mp4")
        let multiple = try FilmEpisodePlan("第一章 风\n林舟回家。\n第二章 雨\n林舟又出门。")
        XCTAssertEqual(multiple.episodes.count,2)
        let selection = FilmSeriesProgress(plan:multiple,combine:true)
        XCTAssertEqual(selection.combinedURL(in:folder).lastPathComponent,"Full-Film.mp4")
        XCTAssertNotEqual(selection.fileName(0,movie:true),selection.combinedURL(in:folder).lastPathComponent)
    }

    func testReviewIsBoundToOneDeliveredMovieAndSurvivesRelaunch() throws {
        var item = FilmSeriesProgress.Delivery(episode:0,document:"test")
        item.ready = true
        XCTAssertTrue(item.reviewPending)
        XCTAssertTrue(item.requiresAttention)
        XCTAssertFalse(item.matchesReview(nil))
        let seed = FilmEpisodeReviewSeed(starts:[0,48,96,144],reviewShots:[2],
                                         storyReservation:false,compareMix:true,previewFrames:[10,24,35])
        item.seed = seed
        item.record(digest:"old",shots:[2,1,2],needsReview:false,note:nil)
        XCTAssertTrue(item.reviewPending) // old MP4-only review cannot approve the editable package
        XCTAssertFalse(item.matchesReview("old"))
        item.packageDigest="frozen-package"
        XCTAssertEqual(item.reviewShots,[1,2])
        XCTAssertTrue(item.requiresAttention)
        XCTAssertNil(item.sourceBoundMovieDigest)
        XCTAssertFalse(item.matchesReview("old"),"A legacy movie digest cannot prove that the frozen package was rendered")
        item.record(digest:"rendered",shots:[2,1,2],needsReview:false,note:nil)
        XCTAssertEqual(item.movieSourceDigest,"frozen-package")
        XCTAssertTrue(item.matchesReview("rendered"))
        XCTAssertFalse(item.matchesReview("different"))
        item.invalidateReview()
        let data = try PropertyListEncoder().encode(item)
        var restored = try PropertyListDecoder().decode(FilmSeriesProgress.Delivery.self,from:data)
        XCTAssertTrue(restored.reviewPending)
        XCTAssertEqual(restored.packageDigest,"frozen-package")
        XCTAssertEqual(restored.seed?.starts,[0,48,96,144])
        XCTAssertEqual(restored.seed?.previewFrames,[10,24,35])
        XCTAssertFalse(restored.matchesReview("rendered"))
        XCTAssertEqual(restored.sourceBoundMovieDigest,"rendered","Invalidating a review must retain the exact replay source")
        restored.packageDigest="different-package"
        XCTAssertNil(restored.sourceBoundMovieDigest)
        restored.packageDigest="frozen-package"
        restored.record(digest:"new",shots:[],needsReview:false,note:"复核移焦")
        restored.ready = true
        XCTAssertTrue(restored.requiresAttention)
        restored.record(digest:"new",shots:[],needsReview:false,note:nil)
        XCTAssertFalse(restored.requiresAttention)
        XCTAssertTrue(restored.matchesReview("new"))
    }

    func testSeriesEditablePackageBindingAndLegacyMigration() throws {
        let fm=FileManager.default, folder=fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try fm.createDirectory(at:folder,withIntermediateDirectories:true)
        defer { try? fm.removeItem(at:folder) }
        let file=folder.appendingPathComponent("Episode-001.animuse-pack")
        let audio=folder.appendingPathComponent("voice.wav"), clip=Data([0,1,2,3,4,5])
        try clip.write(to:audio)
        var film=Project(name:"原集")
        film.audio = .init(fileName:audio.lastPathComponent,displayName:"旁白",duration:1)
        var delivery=FilmSeriesProgress.Delivery(episode:0,document:"author-library-document")
        func resolve(_ item:FilmSeriesProgress.Delivery, _ get:() throws -> Project) throws -> String {
            try FilmSeriesPackageReceipt.resolve(file:file,delivery:item,sourceDirectory:folder,source:get)
        }
        let published=try resolve(delivery) { film }
        let bytes=try Data(contentsOf:file)
        XCTAssertEqual(try FilmSeriesPackageReceipt.boundData(file,digest:published),bytes)
        let shareCache = folder.appendingPathComponent("share")
        let shared = try FilmSeriesPackageReceipt.shareSnapshot(file,digest:published,in:shareCache)
        XCTAssertNotEqual(shared,file)
        XCTAssertEqual(try Data(contentsOf:shared),bytes)
        delivery.ready=true // old receipt, no package ID yet
        XCTAssertEqual(try resolve(delivery) { film },published)
        var other=film; other.name="另集"
        XCTAssertThrowsError(try resolve(delivery) { other })
        XCTAssertEqual(try Data(contentsOf:file),bytes)
        // Identical serialized project, different soundtrack with identical length.
        try Data([5,4,3,2,1,0]).write(to:audio)
        XCTAssertThrowsError(try resolve(delivery) { film })
        XCTAssertEqual(try Data(contentsOf:file),bytes)
        try clip.write(to:audio)

        delivery.packageDigest=published
        func noSource() throws -> Project { XCTFail("a frozen delivery must not access a mutable document"); return film }
        XCTAssertEqual(try resolve(delivery,noSource),published)
        try ProjectPack.save(other,audioURL:audio,to:file,sourceDirectory:folder)
        let otherBytes=try Data(contentsOf:file)
        XCTAssertThrowsError(try FilmSeriesPackageReceipt.shareSnapshot(file,digest:published,in:shareCache))
        XCTAssertEqual(try Data(contentsOf:shared),bytes) // a previously approved transfer is immutable
        XCTAssertThrowsError(try resolve(delivery,noSource))
        XCTAssertThrowsError(try FilmSeriesPackageReceipt.boundData(file,digest:published))
        XCTAssertEqual(try Data(contentsOf:file),otherBytes)
        let truncated=Data(bytes.prefix(40)); try truncated.write(to:file)
        XCTAssertThrowsError(try resolve(delivery,noSource))
        delivery.packageDigest=nil
        XCTAssertThrowsError(try resolve(delivery) { film })
        XCTAssertEqual(try Data(contentsOf:file),truncated)
        try fm.removeItem(at:file)
        XCTAssertThrowsError(try resolve(delivery,noSource)) // missing already-published legacy file
        delivery.ready=false; delivery.packageHold=true
        XCTAssertThrowsError(try resolve(delivery,noSource)) // also after invalidation/reopen
        XCTAssertFalse(fm.fileExists(atPath:file.path))
        try fm.createSymbolicLink(at:file,withDestinationURL:audio)
        XCTAssertThrowsError(try resolve(delivery,noSource))
        try fm.removeItem(at:file)
        try bytes.write(to:file)
        XCTAssertEqual(try resolve(delivery) { film },published)
    }

    func testBriefAndNoSubstitution() throws {
        XCTAssertTrue(DirectorRequest.routes("生成一段武松打虎的动画视频，影视级"))
        XCTAssertTrue(DirectorRequest.routes("帮我生成一段动画视频，14秒"))
        XCTAssertFalse(DirectorRequest.routes("导出当前工程的武松打虎视频"))
        XCTAssertFalse(DirectorRequest.routes("把武松打虎导出成 MP4"))
        XCTAssertThrowsError(try DirectorBoard.fixture.verifyCast(["李逵"]))
        XCTAssertNoThrow(try DirectorBoard.fixture.verifyCast(["甲","乙"]))
        XCTAssertFalse(DirectorRequest.routes("制作流程：移动武松打虎"))
        XCTAssertEqual(DirectorRequest.length("做一段18秒动画"),18)
        var b = DirectorBoard.fixture
        b.cast[1].name = ""
        XCTAssertThrowsError(try b.checked(brief:"武松打虎"))
        for unknown in ["tiger","location","猫头鹰","熊猫",""] {
            var p = Project()
            var spec = ActionSpec()
            spec.preset = "character"
            spec.shape = unknown
            var plan = PlanSpec()
            plan.actions = [spec]
            let report = ActionApplier.apply(plan,to:&p,at:0)
            XCTAssertTrue(report.items.first?.status.contains("unknown preset") == true)
            XCTAssertTrue(p.layers.isEmpty)
        }
    }

    func testManualDirectorUsesOriginalAndCurrentLocalPolicy() throws {
        let story = "剧情成片：小兔在海边走。小兔挥手。小兔回家。"
        for raw in ["只用本机，"+story, "预演：Agent：仅本机，"+story, "预览：离线，Agent："+story,
                    story+"不上云。", story+"不要上传。", "offline: make a short film", "make a short film without internet"] {
            let request = DirectorDraftPrivacy.manualRequest(raw)
            XCTAssertEqual(request.brief,raw)
            XCTAssertTrue(request.localOnly,raw)
            var gate = DirectorDraftPrivacy()
            gate.observe(raw)
            gate.observe("已经改过要求")
            XCTAssertTrue(gate.locked)
            XCTAssertThrowsError(try gate.check([story],remote:true))
            XCTAssertNoThrow(try gate.check([story],remote:false))
        }
        let gate = DirectorDraftPrivacy()
        let safe = DirectorDraftPrivacy.fields(brief:story,requiredNames:"小兔",notes:"第二镜推近",board:.fixture)
        XCTAssertNoThrow(try gate.check(safe,remote:true))
        XCTAssertFalse(DirectorDraftPrivacy.manualRequest(story).localOnly)
        XCTAssertFalse(DirectorRequest.requestsLocalOnly("剧情成片：小兔说：“不要上传，只用本机。”。小兔走了。"))
        for index in safe.indices {
            for blocked in ["仅本机，第二镜推近","第三镜不要上传","旁白：“私密内容”","改为小兔说：“私密内容”",
                            "配音：未加引号","小米旁白：『未闭合","token: demo","当前凭据"] {
                var draft = safe
                draft[index] = blocked
                XCTAssertThrowsError(try gate.check(draft,remote:true,keys:["当前凭据"])) { error in
                    XCTAssertFalse(error.localizedDescription.contains("私密内容"))
                    XCTAssertFalse(error.localizedDescription.contains("当前凭据"))
                }
            }
        }
        XCTAssertEqual(safe.count,4 + 2*DirectorBoard.fixture.cast.count + DirectorBoard.fixture.shots.count)
        XCTAssertTrue(safe.contains(DirectorBoard.fixture.shots[0].beat))
        XCTAssertTrue(safe.contains(DirectorBoard.fixture.cast[0].design))
        XCTAssertTrue(safe.contains(DirectorBoard.fixture.title))
    }

    func testManualDirectorNeverStripsOrForwardsSpeech() throws {
        let regular = "做一段 8 秒小兔短片"
        let voices = [regular+"，旁白：“请等等。”", regular+"，小米旁白：『请等等。』",
                      regular+"，0秒 小兔台词：“请等等。”", "剧情成片：小兔走来。小兔说：“请等等。”。小兔挥手。",
                      "剧情成片（镜头时长：2、3、3秒）：小兔走来。小兔说：“请等等。”。小兔挥手。"]
        for raw in voices {
            let voice = try FilmAgentStory.VoicePlan.parse(raw)
            XCTAssertEqual(voice.line ?? voice.cues.first?.text,"请等等。")
            XCTAssertFalse(voice.story.contains("请等等"))
            XCTAssertTrue(FilmAgentStory.needsSpeechPreview(raw))
            for remote in [false,true] {
                XCTAssertThrowsError(try DirectorDraftPrivacy().check(["预演：Agent："+raw],remote:remote))
            }
        }
        XCTAssertFalse(FilmAgentStory.needsSpeechPreview(regular))
        XCTAssertFalse(FilmAgentStory.needsSpeechPreview("剧情成片（镜头时长：2、3、3秒）：小兔走来。小兔停下。小兔挥手。"))
        XCTAssertTrue(FilmAgentStory.needsSpeechPreview(regular+"，旁白：“没结束"))
        XCTAssertTrue(FilmAgentStory.needsSpeechPreview(regular+"，小兔说：“别传给画师。”"))
    }

    func testNaturalStoryDeliveryRouting() throws {
        let body = "小狐狸走来。小兔说：“不要导出，等我回来！”。小狐狸挥手。"
        for prefix in ["根据以下剧情生成视频：", "帮我把这段故事制作成影视级动画短片：",
                       "将下面剧本拍成电影级动画：", "只用本机 根据这段剧情文字直接输出成片:"] {
            let raw = prefix + body
            XCTAssertEqual(FilmAgentStory.storyBody(raw),body)
            XCTAssertTrue(DirectorRequest.routes(raw))
            let plan = try FilmAgentStory.VoicePlan.parse(raw)
            XCTAssertEqual(plan.cues.first?.text,"不要导出，等我回来！")
            XCTAssertTrue(plan.story.hasPrefix("剧情成片："))
            XCTAssertFalse(DirectorRequest.requestsPreviewOnly(raw))
        }
        let goal = "根据以下剧情生成视频：" + body
        XCTAssertEqual(DirectorRequest.agentFilmBrief("Agent：" + goal),goal)
        XCTAssertTrue(DirectorRequest.routes("Agent：" + goal))
        XCTAssertTrue(DirectorRequest.requestsLocalOnly("Agent：只用本机 " + goal))
        XCTAssertTrue(DirectorRequest.routes("根据以下剧情生成视频："))
        XCTAssertThrowsError(try FilmAgentStory.VoicePlan.parse("根据以下剧情生成视频："))
        for request in ["根据以下剧情生成分镜：小兔回家", "如何根据以下剧情生成视频：小兔回家",
                        "把这段故事做成角色：小兔", "小狐狸走来。小兔回家。"] {
            XCTAssertNil(FilmAgentStory.storyBody(request))
        }
        XCTAssertTrue(DirectorRequest.requestsPreviewOnly("制作动画分镜：小兔回家"))
        XCTAssertTrue(DirectorRequest.requestsPreviewOnly("生成一份短片分镜脚本：小兔回家"))
        XCTAssertTrue(DirectorRequest.requestsPreviewOnly("create a storyboard for a short film"))
        XCTAssertFalse(DirectorRequest.requestsPreviewOnly("制作一段动画视频，包含分镜变化"))
    }

    func testFilmButtonsParseTheSamePostCreditAndProtectExplicitScope() throws {
        let prose = "夜色渐深，林舟推开门。“谁？”阿远问。林舟笑了。"
        let direct = ChatStoryAction.movie(prose)
        let preview = StudioReview.request(ChatStoryAction.novelPreview(prose))
        XCTAssertEqual(preview.prompt,direct)
        XCTAssertTrue(preview.preview)
        let plan = try FilmAgentStory.VoicePlan.parse(direct)
        XCTAssertEqual(plan.cues.first?.actor,"阿远")
        XCTAssertEqual(plan.cues.first?.text,"谁？")
        XCTAssertEqual(plan.speakingBeats,[1])
        let long = String(repeating:"雨停了。",count:28)
        XCTAssertTrue(ChatStoryAction.offerSeries(long,request:ChatStoryAction.movie(long)))
        for scoped in ["仅本机，"+long,"预演："+long,"剧情成片："+long,"Agent："+long] {
            XCTAssertFalse(ChatStoryAction.offerSeries(scoped,request:ChatStoryAction.movie(scoped)))
        }
    }

    func testChatStoryButtonsKeepExplicitRequestAndRouteNovelPreview() throws {
        let prose = "小兔在海边走。小兔挥手。"
        let timed = "剧情成片（镜头时长：3、4、5秒）：小兔向右走。小兔说：“等我10秒！”。小兔挥手。"
        let wrapped = "预演：仅本机，Agent：剧情成片：8秒，" + prose
        // Delivery and preview share the same novel parser and local-only scope.
        XCTAssertEqual(ChatStoryAction.movie(prose),"小说成片：" + prose)
        XCTAssertEqual(ChatStoryAction.movie("仅本机，"+prose),"仅本机，小说成片：" + prose)
        XCTAssertEqual(ChatStoryAction.movie("预演："+prose),"预演：小说成片：" + prose)
        // A request the router already reads keeps its locked timing, Agent
        // prefix, preview and local-only wording instead of being rebuilt.
        for raw in [timed, wrapped, "仅本机，剧情成片：8秒，"+prose] {
            XCTAssertEqual(ChatStoryAction.movie(raw),raw,raw)
            XCTAssertTrue(DirectorRequest.routes(StudioReview.request(raw).prompt),raw)
        }
        XCTAssertEqual(try FilmAgentStory.ShotTiming.parse(ChatStoryAction.movie(timed))?.frames,[72,96,120])
        let input = StudioReview.request(ChatStoryAction.movie(wrapped))
        XCTAssertTrue(input.preview)
        XCTAssertTrue(DirectorRequest.requestsLocalOnly(input.prompt))
        let goal = try XCTUnwrap(DirectorRequest.explicitAgentGoal(input.prompt))
        XCTAssertEqual(try FilmAgentStory.declaredStorySeconds(goal),8)
        let novel = "小说成片：8秒，" + prose
        XCTAssertEqual(ChatStoryAction.movie(novel),novel)
        XCTAssertEqual(ChatStoryAction.novelPreview(prose),"预演：小说成片：" + prose)
        XCTAssertEqual(ChatStoryAction.novelPreview("仅本机，"+prose),"预演：仅本机，小说成片：" + prose)
        XCTAssertEqual(ChatStoryAction.novelPreview(novel),"预演："+novel)
        for raw in [timed,wrapped,"仅本机，Agent："+novel,"预演："+novel,"剧情成片："+prose+"不要导出。"] {
            let text = ChatStoryAction.novelPreview(raw)
            let request = StudioReview.request(text)
            XCTAssertTrue(request.preview,raw)
            XCTAssertEqual(request.prompt,StudioReview.request(raw).prompt)
            XCTAssertTrue(DirectorRequest.routes(request.prompt),raw)
            XCTAssertFalse(DirectorVisualConsent.split(text).enabled)
            let brief = DirectorRequest.explicitAgentGoal(request.prompt) ?? request.prompt
            XCTAssertFalse(try FilmAgentStory.VoicePlan.parse(brief).miMo)
        }
    }

    func testLockedStoryShotTiming() throws {
        let raw = "剧情成片（镜头时长：3、4、5秒）：小兔向右走。小兔说：“等我10秒！”。小兔挥手。"
        let timing = try XCTUnwrap(FilmAgentStory.ShotTiming.parse(raw))
        XCTAssertEqual(timing.frames,[72,96,120])
        XCTAssertEqual(FilmAgentStory.length(DirectorRequest(brief:raw)),12)
        XCTAssertTrue(DirectorRequest.routes(raw))
        XCTAssertEqual(DirectorRequest.agentFilmBrief("Agent："+raw),raw)
        let voice = try FilmAgentStory.VoicePlan.parse(raw)
        XCTAssertEqual(voice.beatCount,3)
        XCTAssertEqual(voice.cues.first?.text,"等我10秒！")
        let local = DirectorBoard(title: "小兔", setting: "测试场地", cast: [.init(name: "小兔", design: "测试角色")], shots: [
            .init(beat: "小兔向右走", lens: "全景", moves: ["前行"], end: [33], weight: 1),
            .init(beat: "小兔说话", lens: "主角", moves: ["静候"], end: [33], weight: 1),
            .init(beat: "小兔挥手", lens: "全景", moves: ["挥手"], end: [33], weight: 1)
        ])
        let sources: [DirectorStage.Source] = [.drawing(DirectorFixture.drawing)]
        let board = try timing.apply(local)
        let paced = voice.paced(board)
        XCTAssertEqual(paced.cuts(12),[0..<72,72..<168,168..<288])
        XCTAssertNoThrow(try paced.validateClock(12))
        XCTAssertThrowsError(try paced.validateClock(11))
        XCTAssertThrowsError(try paced.music(11))
        XCTAssertThrowsError(try voice.scheduled(for:paced,seconds:11))
        XCTAssertThrowsError(try DirectorStage.compile(paced,brief:voice.story,seconds:11,sources:sources,original:Project()))
        XCTAssertEqual(try voice.scheduled(for:paced,seconds:12).cues.first?.startFrame,72)
        let mix = try paced.music(12)
        XCTAssertEqual(mix.clips.dropFirst().map { $0.score?.frames },[144000,192000,240000])
        let project = try DirectorStage.compile(paced,brief:voice.story,seconds:12,sources:sources,original:Project())
        XCTAssertEqual(project.markersList.map(\.time),[0,3,7])
        let restored = try JSONDecoder().decode(DirectorBoard.self,from:JSONEncoder().encode(paced))
        XCTAssertEqual(restored.cuts(12),paced.cuts(12))
        for durations in ["3、4秒","0、4、5秒","3、4、60秒","3.5、4、5秒","3、、5秒","3、4、5"] {
            let malformed = "剧情成片（镜头时长："+durations+"）：小兔走。小兔点头。小兔挥手。"
            XCTAssertTrue(DirectorRequest.routes(malformed))
            XCTAssertThrowsError(try FilmAgentStory.VoicePlan.parse(malformed))
        }
        XCTAssertThrowsError(try FilmAgentStory.VoicePlan.parse("剧情成片（镜头时长：3、4、5秒）：小兔走。小兔挥手。"))
        XCTAssertThrowsError(try timing.apply(DirectorBoard.fixture))
    }

    func testMusicCueFollowsFinalDialogueClock() throws {
        let raw = "剧情成片：小兔向右走。小兔说：“等一等，别走得太快。”。小兔挥手。"
        let voice = try FilmAgentStory.VoicePlan.parse(raw)
        var board = DirectorBoard(title: "小兔", setting: "测试场地", cast: [.init(name: "小兔", design: "测试角色")], shots: [
            .init(beat: "小兔向右走", lens: "全景", moves: ["前行"], end: [33], weight: 1),
            .init(beat: "小兔说话", lens: "主角", moves: ["静候"], end: [33], weight: 1),
            .init(beat: "小兔挥手", lens: "全景", moves: ["挥手"], end: [33], weight: 1)
        ])
        XCTAssertEqual(board.shots.count,3)
        for i in board.shots.indices { board.shots[i].weight = 1 }
        board.shots[0].cue = .bed
        board.shots[1].cue = .pulse
        board.shots[1].cueAt = 25
        board.shots[2].cue = .bed
        let paced = voice.paced(board)
        let span = paced.cuts(12)[1]
        XCTAssertNotEqual(span,board.cuts(12)[1])
        let plan = try paced.musicPlan(12)
        XCTAssertEqual(plan.mix.clips.count,2)
        let actual = try XCTUnwrap(plan.mix.clips.last)
        let first = span.lowerBound + Int((Double(span.count)/4).rounded())
        XCTAssertEqual(actual.start,Double(first)/24,accuracy:1e-9)
        XCTAssertEqual(actual.playbackFrames,(span.upperBound-first)*2_000)
        XCTAssertEqual(try voice.scheduled(for:paced,seconds:12).cues.first?.startFrame,span.lowerBound)
        var locked = paced
        locked.lockedShotFrames = [72,98,118]
        let saved = try JSONDecoder().decode(DirectorBoard.self,from:JSONEncoder().encode(locked))
        XCTAssertEqual(saved,locked)
        let cue = try XCTUnwrap(saved.music(12).clips.last)
        XCTAssertEqual(cue.start,97.0/24,accuracy:1e-9)
        XCTAssertEqual(cue.playbackFrames,146_000)
        for off in ["无配乐","静音","不要音乐","不加背景音乐","without background music"] {
            XCTAssertFalse(FilmAgentStory.music(off))
        }
        let spoken = try FilmAgentStory.VoicePlan.parse("剧情成片：小兔说：“不要音乐”。")
        XCTAssertTrue(FilmAgentStory.music(spoken.story))
    }

    func testColourRelayIsOptInAndSharesTheLockedShotClock() throws {
        var board = DirectorBoard.fixture
        board.lockedShotFrames = [61,40,40,50,48,49]
        let original = "武松打虎"
        let request = "武松打虎，光色接力，先暖后冷，末镜还原"
        let sources:[DirectorStage.Source] = [.drawing(DirectorFixture.drawing),.drawing(DirectorFixture.drawing)]
        let first = try DirectorStage.compile(board,brief:original,seconds:12,sources:sources,original:Project())
        let prior = try JSONEncoder().encode(board)
        XCTAssertFalse(String(decoding:prior,as:UTF8.self).contains("lightCue"))
        XCTAssertThrowsError(try board.checked(brief:request))
        XCTAssertTrue(DirectorBoard.lightRequested("剧情成片：光色接力，阿若挥手。"))
        XCTAssertTrue(DirectorBoard.lightRequested("剧情成片（镜头时长：1、2、3秒）：光色接力，小兔点头。小兔挥手。小兔点头。"))
        XCTAssertFalse(DirectorBoard.lightRequested("剧情成片：阿若说：“先走，光色接力，回家。”。"))
        XCTAssertFalse(DirectorBoard.lightRequested("生成短片，不要光色接力，保持原色"))
        XCTAssertFalse(DirectorBoard.lightRequested("拍一个名为「春天，光色接力，秋天」的短片"))
        XCTAssertThrowsError(try JSONDecoder().decode(DirectorBoard.LightCue.self,from:Data("\"red\"".utf8)))
        board.shots[0].lightCue = .amber
        board.shots[2].lightCue = .cool
        board.shots[5].lightCue = .neutral
        XCTAssertThrowsError(try board.checked(brief:original))
        let copy = try JSONDecoder().decode(DirectorBoard.self,from:JSONEncoder().encode(board))
        XCTAssertEqual(copy,board)
        let film = try DirectorStage.compile(copy,brief:request,seconds:12,sources:sources,original:Project())
        let p = try JSONDecoder().decode(Project.self,from:JSONEncoder().encode(film))
        try ProjectFile.validate(p)
        let notes = try DirectorStage.lightNotes(copy,brief:request,seconds:12,in:p)
        XCTAssertEqual(notes,["镜 1 · 光色接力 · 原色→暖琥珀 · F0→F60",
                              "镜 3 · 光色接力 · 暖琥珀→冷月蓝 · F101→F140",
                              "镜 6 · 光色接力 · 冷月蓝→原色 · F239→F287"])
        XCTAssertEqual(first.layers.count+2,p.layers.count)
        XCTAssertEqual(first.markersList.map(\.time),p.markersList.map(\.time))
        for (a,b) in [(first.camera.x,p.camera.x),(first.camera.y,p.camera.y),(first.camera.zoom,p.camera.zoom)] {
            XCTAssertEqual(a.keys.map(\.time),b.keys.map(\.time))
            XCTAssertEqual(a.keys.map(\.value),b.keys.map(\.value))
        }
        let warm = try XCTUnwrap(p.layers.first { $0.tags.contains("director:colour-relay:amber") })
        let cool = try XCTUnwrap(p.layers.first { $0.tags.contains("director:colour-relay:cool") })
        XCTAssertEqual(warm.art?.shapes.first?.gradient?.stops?.count,3)
        XCTAssertEqual(warm.anim.opacity.keys.count,12)
        for f in [0.0,30,60,60.5,85,100.875,101,120.5,140,175,239,263,287] {
            let pose = Pose(project:p,time:f/24)
            let a = pose.effectiveOpacity(warm), b = pose.effectiveOpacity(cool)
            if f == 0 || f == 287 { XCTAssertEqual(a+b,0,accuracy:1e-8) }
            else if f == 30 || f == 263 { XCTAssertEqual(a+b,0.06,accuracy:1e-8) }
            else { XCTAssertEqual(a+b,0.12,accuracy:1e-8) }
            if f == 120.5 { XCTAssertEqual(a,b,accuracy:1e-8) }
            let m = try XCTUnwrap(pose.layerTransform[warm.id])
            let lo = m.apply(Vec2(480,270)), hi = m.apply(Vec2(1440,810))
            XCTAssertLessThanOrEqual(lo.x,pose.camera.center.x-960/pose.camera.zoom)
            XCTAssertGreaterThanOrEqual(hi.x,pose.camera.center.x+960/pose.camera.zoom)
            XCTAssertLessThanOrEqual(lo.y,pose.camera.center.y-540/pose.camera.zoom)
            XCTAssertGreaterThanOrEqual(hi.y,pose.camera.center.y+540/pose.camera.zoom)
        }
        var damaged = p
        let i = try XCTUnwrap(p.layers.firstIndex { $0.id == warm.id })
        damaged.layers[i].anim.opacity.muted = true
        XCTAssertThrowsError(try DirectorStage.lightNotes(copy,brief:request,seconds:12,in:damaged))
        damaged = p
        damaged.layers[i].visible = false
        XCTAssertThrowsError(try DirectorStage.lightNotes(copy,brief:request,seconds:12,in:damaged))
        damaged = p
        damaged.markers?[1].time = 60.0/24
        XCTAssertThrowsError(try DirectorStage.lightNotes(copy,brief:request,seconds:12,in:damaged))
        board.shots[2].lightCue = nil
        let single = try DirectorStage.compile(board,brief:request,seconds:12,sources:sources,original:Project())
        XCTAssertEqual(single.layers.count,first.layers.count+1)

        // Dialogue can redistribute an unlocked board after API validation.
        // The relay must inherit the paced picture clock, not initial weights.
        let voice = try FilmAgentStory.VoicePlan.parse("剧情成片：光色接力，武松入林。武松说：“等一下，别急着走。”。猛虎跃出。武松转身。武松反击。猛虎退走。")
        board.lockedShotFrames = nil
        board.shots[1].lightCue = .cool
        let paced = voice.paced(board)
        let after = paced.cuts(12)[1]
        XCTAssertNotEqual(after,board.cuts(12)[1])
        let retimed = try DirectorStage.compile(paced,brief:voice.story,seconds:12,sources:sources,original:Project())
        let moon = try XCTUnwrap(retimed.layers.first { $0.tags.contains("director:colour-relay:cool") })
        XCTAssertEqual(moon.anim.opacity.keys[2].time,Double(after.lowerBound)/24,accuracy:1e-8)
        XCTAssertEqual(moon.anim.opacity.keys[3].time,Double(after.upperBound-1)/24,accuracy:1e-8)
        XCTAssertThrowsError(try DirectorStage.lightNotes(board,brief:voice.story,seconds:12,in:retimed))
    }

    func testStationaryGestureTimingKeepsShotCameraAndPartnerClock() throws {
        var board = DirectorBoard.fixture
        board.lockedShotFrames = [61,40,40,50,48,49]
        board.shots[1].lens = "双人"
        board.shots[1].moves = ["挥手","蓄力"]
        let sources:[DirectorStage.Source] = [.drawing(DirectorFixture.drawing),.drawing(DirectorFixture.drawing)]
        let brief = "武松打虎"
        let original = try DirectorStage.compile(board,brief:brief,seconds:12,sources:sources,original:Project())
        let legacy = try JSONEncoder().encode(board)
        XCTAssertFalse(String(decoding:legacy,as:UTF8.self).contains("gestureTiming"))
        let timing = DirectorBoard.GestureTiming(actor:0,start:25,end:75,strength:80)
        board.shots[1].gestureTiming = [timing]
        let copy = try JSONDecoder().decode(DirectorBoard.self,from:JSONEncoder().encode(board))
        XCTAssertEqual(copy,board)
        let p = try DirectorStage.compile(copy,brief:brief,seconds:12,sources:sources,original:Project())
        XCTAssertEqual(try DirectorStage.gestureNotes(copy,seconds:12,in:p),["镜 2 · 甲 · 挥手 F71→F90 · 强度 80%"])
        let arm = try XCTUnwrap(p.layers.first { $0.name == "甲 · 近臂" }).anim.rotation
        XCTAssertEqual(arm.value(at:69.0/24),0,accuracy:1e-8)
        XCTAssertLessThan(arm.value(at:81.0/24),-55)
        XCTAssertEqual(arm.value(at:95.0/24),0,accuracy:1e-8)
        XCTAssertEqual(p.markersList.map(\.time),original.markersList.map(\.time))
        let before = try XCTUnwrap(original.layers.first { $0.name == "乙 · 尾" }).anim.rotation
        let after = try XCTUnwrap(p.layers.first { $0.name == "乙 · 尾" }).anim.rotation
        for (a,b) in [(before,after),(original.camera.zoom,p.camera.zoom),(original.camera.x,p.camera.x)] {
            XCTAssertEqual(a.keys.map(\.time),b.keys.map(\.time))
            XCTAssertEqual(a.keys.map(\.value),b.keys.map(\.value))
        }
        XCTAssertThrowsError(try board.validateGestures(brief:brief,seconds:12,imported:[0]))
        var bad = board
        bad.shots[1].end[0] += 1
        XCTAssertThrowsError(try bad.validateGestures(brief:brief,seconds:12))
        let rejected:[[DirectorBoard.GestureTiming]] = [[timing,timing],[],[.init(actor:Int.max,start:0,end:100)],
                [.init(actor:0,start:Int.min,end:Int.max)],[.init(actor:0,start:10,end:100,strength:39)],
                [.init(actor:0,start:50,end:100,strength:101)],[.init(actor:1,start:0,end:100)]]
        for cues in rejected {
            bad = board
            bad.shots[1].gestureTiming = cues
            XCTAssertThrowsError(try bad.checked(brief:brief))
        }
        XCTAssertNil(DirectorBoard.GestureTiming(actor:0,start:0,end:25).window(0..<24))
        bad = board
        bad.shots[1].moves[0] = "鞠躬"
        var bow = try DirectorStage.compile(bad,brief:brief,seconds:12,sources:sources,original:Project())
        let root = try XCTUnwrap(bow.layers.firstIndex { $0.name == "甲" })
        bow.layers[root].anim.rotation.setKey(time:81.0/24,value:0,easing:.linear)
        XCTAssertThrowsError(try DirectorStage.gestureNotes(bad,seconds:12,in:bow))
    }

    func testTimedLensUsesExposureEndpointsWithoutRetimingActors() throws {
        var board = DirectorBoard.fixture
        board.lockedShotFrames = [61,40,40,50,48,49]
        let sources:[DirectorStage.Source] = [.drawing(DirectorFixture.drawing),.drawing(DirectorFixture.drawing)]
        let brief = "武松打虎"
        let original = try DirectorStage.compile(board,brief:brief,seconds:12,sources:sources,original:Project())
        let encoded = try JSONEncoder().encode(board)
        XCTAssertFalse(String(decoding:encoded,as:UTF8.self).contains("cameraTiming"))
        let timing = DirectorBoard.CameraTiming(start:25,end:75,curve:.easeInOut)
        board.shots[0].cameraTiming = timing
        board.shots[5].cameraTiming = .init(start:0,end:100,curve:.easeIn)
        let decoded = try JSONDecoder().decode(DirectorBoard.self,from:JSONEncoder().encode(board))
        XCTAssertEqual(decoded,board)
        let p = try DirectorStage.compile(decoded,brief:brief,seconds:12,sources:sources,original:Project())
        XCTAssertEqual(try DirectorStage.timedLensNotes(decoded,brief:brief,seconds:12,in:p),
                       ["镜 1 · 推进 · F15→F45 · 缓入缓出","镜 6 · 拉远 · F239→F287 · 渐快"])
        XCTAssertEqual(p.camera.zoom.keys.filter { $0.time < 61.0/24 }.map(\.time),[0,15,45,60].map{Double($0)/24})
        XCTAssertEqual(p.camera.zoom.keys.filter { $0.time >= 239.0/24 }.count,2)
        XCTAssertEqual(p.markersList.map(\.time),original.markersList.map(\.time))
        for label in ["甲 · 近臂","乙 · 尾"] {
            let before = try XCTUnwrap(original.layers.first { $0.name == label }).anim.rotation
            let after = try XCTUnwrap(p.layers.first { $0.name == label }).anim.rotation
            XCTAssertEqual(before.keys.map(\.time),after.keys.map(\.time))
            XCTAssertEqual(before.keys.map(\.value),after.keys.map(\.value))
        }
        for (start,end,curve) in [(Int.min,Int.max,Easing.linear),(76,100,.easeIn),(35,59,.easeOut),
                                  (0,101,.linear),(25,80,.segmentStep),(0,100,.easeOutBack)] {
            var bad = board
            bad.shots[0].cameraTiming = .init(start:start,end:end,curve:curve)
            XCTAssertThrowsError(try bad.checked(brief:brief))
        }
        var wrong = board
        wrong.shots[0].lens = "双人"
        XCTAssertThrowsError(try wrong.checked(brief:brief))
        wrong = board
        wrong.shots[0].beat = "固定机位"
        XCTAssertThrowsError(try wrong.checked(brief:brief))
    }

    func testLegendAndCuts() throws {
        let b = DirectorBoard.fixture
        for seconds in 6...30 {
            let cuts = b.cuts(seconds)
            XCTAssertEqual(cuts.flatMap { Array($0) },Array(0..<(seconds*24)))
            XCTAssertTrue(cuts.allSatisfy { $0.count >= 12 })
        }
        let p = try DirectorStage.compile(b,brief:"武松打虎",seconds:12,
            sources:[.drawing(DirectorFixture.drawing),.drawing(DirectorFixture.drawing)],original:Project())
        XCTAssertEqual(p.markersList.count,6)
        XCTAssertEqual(p.fps,24)
        XCTAssertEqual(p.layers.filter { $0.kind == .group }.count,2)
        XCTAssertFalse(p.layers.contains { $0.name.contains("猫") })
        XCTAssertGreaterThan(try XCTUnwrap(p.layers.first { $0.name == "乙 · 尾" }).anim.rotation.keys.count,60)
        XCTAssertGreaterThan(try XCTUnwrap(p.layers.first { $0.name == "甲 · 近臂" }).anim.rotation.keys.count,60)
        XCTAssertGreaterThan(p.camera.zoom.keys.count,60)
        let reread = try JSONDecoder().decode(Project.self,from:JSONEncoder().encode(p))
        try ProjectFile.validate(reread)
        let tail = try XCTUnwrap(reread.layers.first { $0.name == "乙 · 尾" })
        for cut in b.cuts(12).dropLast() {
            let final = Double(cut.upperBound-1)/24
            let next = Double(cut.upperBound)/24
            for channel in [reread.camera.x,reread.camera.y,reread.camera.zoom,tail.anim.rotation] {
                let expected = channel.value(at:final)
                XCTAssertEqual(channel.value(at:final+0.75/24),expected,accuracy:1e-9)
                let incoming = try XCTUnwrap(channel.keys.first { $0.time == next })
                XCTAssertEqual(channel.value(at:next),incoming.value,accuracy:1e-9)
            }
        }
    }

    func testScoreFollowsExactFrames() throws {
        let b = DirectorBoard.fixture
        for seconds in [6,12,30] {
            let mix = try b.music(seconds)
            XCTAssertEqual(mix.clips.count,1+b.shots.count)
            for (i,range) in b.cuts(seconds).enumerated() {
                let cue = mix.clips[i+1]
                XCTAssertEqual(cue.score?.frames,range.count*2000)
                XCTAssertEqual(cue.start,Double(range.lowerBound)/24,accuracy:0.00001)
            }
        }
    }

    func testLogPersistenceAndReset() throws {
        let path = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at:path) }
        let log = DiagLog(fileURL:path)
        for i in 0..<500 { log.add("制作","镜号 \(i)") }
        log.flush()
        XCTAssertFalse(log.writeFailed)
        let copy = DiagLog(fileURL:path)
        copy.loadFromDisk()
        XCTAssertEqual(copy.lines.count,400)
        XCTAssertEqual(copy.lines.first?.message,"镜号 100")
        log.clear()
        log.add("制作","第一行\n第二行")
        log.flush()
        let latest = DiagLog(fileURL:path)
        latest.loadFromDisk()
        XCTAssertEqual(latest.lines.map(\.message),["第一行 第二行"])
    }

    func testBadBoardAndDiagnostics() {
        var b = DirectorBoard.fixture
        b.shots[2].end = [32,33]
        XCTAssertThrowsError(try b.checked(brief:"武松打虎"))
        b = .fixture
        b.shots[0].moves.removeLast()
        XCTAssertThrowsError(try b.checked(brief:"武松打虎"))
        for value in ["密钥：private1234","Authorization: Bearer private1234","\"apiKey\":\"private1234\""] {
            XCTAssertFalse(DiagLog.redacted(value).contains("private1234"))
        }
    }
}


extension ProductionAgentTests {
    func testOriginalPropValidation() throws {
        let paths = [
            "764A22 M -100 -60 L 100 -60 L 100 60 L -100 60 Z",
            "A77845 M -90 -50 L 90 -50 L 90 -15 L -90 -15 Z",
            "CFAC78 M -80 -10 L 80 -10 L 80 20 L -80 20 Z",
            "4B301E M -95 30 L 95 30 L 95 55 L -95 55 Z"
        ]
        let drawing = DirectorPropDrawing(paths:paths)
        let art = try drawing.art()
        XCTAssertEqual(art.shapes.count,4)
        XCTAssertGreaterThan(art.bounds.width,100)
        XCTAssertThrowsError(try DirectorPropDrawing(paths:Array(paths.prefix(3))).art())
        var invalid = paths
        invalid[0] = "764A22 M -241 -60 L 100 -60 L 100 60 L -100 60 Z"
        XCTAssertThrowsError(try DirectorPropDrawing(paths:invalid).art())
        invalid[0] = "<script>bad</script>"
        XCTAssertThrowsError(try DirectorPropDrawing(paths:invalid).art())
    }

    func testOriginalLocationReuseAndMissingSetRejection() throws {
        var board = DirectorBoard.fixture
        board.setting = "云端悬浮车站"
        board.shots[0].location = board.setting
        board.shots[1].location = "地下机械大厅"
        board.shots[2].location = board.setting
        XCTAssertEqual(Array(try FilmAgentStory.locations("甲与乙",board:board).prefix(3)),
                       ["云端悬浮车站","地下机械大厅","云端悬浮车站"])
        var project = Project()
        project.canvasWidth = 1920; project.canvasHeight = 1080
        XCTAssertThrowsError(try DirectorStage.stageLocations(["云端悬浮车站"],cuts:[0..<24],in:&project,originalSets:[:]))
        XCTAssertTrue(project.layers.isEmpty)
    }

    func testSemanticReviewRejectsDuplicateAndUnknownIssueCodes() throws {
        let decoder = JSONDecoder()
        let ok = try decoder.decode(DirectorStoryReview.self,from:Data(#"{"issues":[]}"#.utf8))
        XCTAssertNoThrow(try ok.checked())
        let duplicate = try decoder.decode(DirectorStoryReview.self,from:Data(#"{"issues":["cast","cast"]}"#.utf8))
        XCTAssertThrowsError(try duplicate.checked())
        XCTAssertThrowsError(try decoder.decode(DirectorStoryReview.self,from:Data(#"{"issues":["arbitrary instruction"]}"#.utf8)))
    }
}


extension ProductionAgentTests {
    func testExplicitVisualReviewMarkerAndExactCoverage() throws {
        XCTAssertFalse(DirectorVisualConsent.split("角色说【云端视觉审片】").enabled)
        let request = DirectorVisualConsent.split("制作原创动画\n【云端视觉审片】")
        XCTAssertTrue(request.enabled)
        XCTAssertEqual(request.story,"制作原创动画")
        let valid = try JSONDecoder().decode(DirectorVisualReview.self,from:Data(#"{"shots":[{"shot":2,"issues":["scene"]},{"shot":3,"issues":[]}]}"#.utf8))
        XCTAssertNoThrow(try valid.checked(expected:[2,3]))
        XCTAssertThrowsError(try valid.checked(expected:[1,2]))
        let duplicate = try JSONDecoder().decode(DirectorVisualReview.self,from:Data(#"{"shots":[{"shot":1,"issues":["prop","prop"]}]}"#.utf8))
        XCTAssertThrowsError(try duplicate.checked(expected:[1]))
    }
    func testVisionWireRejectsNonPNGAndSupportsTextOnly() throws {
        var input = CloudWire.ChatInput(provider:.anthropic,baseURL:"https://example.invalid",apiKey:"test",model:"vision",system:"review",user:"shot")
        input.generation.requiredMaxTokens = 64000
        XCTAssertNotNil(CloudWire.chatRequest(input).httpBody)
        input.reviewPNGs = [Data([1,2,3])]
        XCTAssertNil(CloudWire.chatRequest(input).httpBody)
        input.reviewPNGs = [Data([137,80,78,71,13,10,26,10])]
        let body = try XCTUnwrap(CloudWire.chatRequest(input).httpBody)
        let json = try XCTUnwrap(try JSONSerialization.jsonObject(with:body) as? [String:Any])
        let messages = try XCTUnwrap(json["messages"] as? [[String:Any]])
        let parts = try XCTUnwrap(messages.first?["content"] as? [[String:Any]])
        XCTAssertEqual(parts.count,2)
        XCTAssertEqual(parts.last?["type"] as? String,"image")
    }
}


extension ProductionAgentTests {
    func testCoupledSupportIntersectsBothLegs() throws {
        XCTAssertEqual(DirectorStage.coupledSupportDrop([0...40,8...26],desired:35,limit:48),26)
        XCTAssertEqual(DirectorStage.coupledSupportDrop([0...40,8...26],desired:2,limit:48),8)
        XCTAssertNil(DirectorStage.coupledSupportDrop([0...4,8...26],desired:10,limit:48))
        XCTAssertNil(DirectorStage.coupledSupportDrop([0...40],desired:20,limit:48))
    }
    func testCharacterReviewRequiresExplicitCastIndex() throws {
        let decode = JSONDecoder()
        let good = try decode.decode(DirectorVisualReview.self,from:Data(#"{"shots":[{"shot":1,"issues":["character"],"actors":[1]}]}"#.utf8))
        XCTAssertNoThrow(try good.checked(expected:[1],castCount:2))
        XCTAssertThrowsError(try good.checked(expected:[1],castCount:1))
        let missing = try decode.decode(DirectorVisualReview.self,from:Data(#"{"shots":[{"shot":1,"issues":["character"]}]}"#.utf8))
        XCTAssertThrowsError(try missing.checked(expected:[1],castCount:2))
    }
}


extension ProductionAgentTests {
    func testVisualSequenceUsesOrderedInteriorSamples() {
        XCTAssertEqual(DirectorVisualReview.reviewFrames(100..<125),[106,112,118])
        XCTAssertEqual(DirectorVisualReview.reviewFrames(4..<5),[4])
        XCTAssertEqual(DirectorVisualReview.reviewFrames(0..<0),[])
    }
}


extension ProductionAgentTests {
    func testVisualShotRepairRejectsUnsupportedAndPreservesIntent() throws {
        let board=DirectorBoard(title:"告别",setting:"车站",cast:[.init(name:"林舟",design:"原创青年")],
            shots:[.init(beat:"站定",lens:"全景",moves:["静候"],end:[34],weight:1),
                   .init(beat:"挥手道别",lens:"全景",moves:["挥手"],end:[34],weight:1),
                   .init(beat:"离别",lens:"全景",moves:["静候"],end:[34],weight:1)])
        let review=try JSONDecoder().decode(DirectorVisualReview.self,from:Data(#"{"shots":[{"shot":2,"issues":["composition","action"],"gestures":[{"actor":0,"gain":"softer"}]}]}"#.utf8))
        try review.checked(expected:[2],castCount:1)
        let repair=try DirectorShotRepair.plan(review.shots,board:board,brief:"林舟在车站告别")
        XCTAssertEqual(repair.camera,[1])
        XCTAssertEqual(repair.gestures[1]?[0]?.rawValue,"softer")
        XCTAssertThrowsError(try repair.validate(board:board,brief:"林舟在车站告别，固定机位"))
        var protected=board
        protected.shots[1].gestureTiming=[.init(actor:0,start:25,end:75)]
        XCTAssertThrowsError(try repair.validate(board:protected,brief:"林舟在车站告别"))
        protected=board
        protected.shots[1].moves=["扑跃"]
        XCTAssertThrowsError(try repair.validate(board:protected,brief:"林舟在车站告别"))
        let missing=try JSONDecoder().decode(DirectorVisualReview.self,from:Data(#"{"shots":[{"shot":2,"issues":["action"]}]}"#.utf8))
        XCTAssertThrowsError(try DirectorShotRepair.plan(missing.shots,board:board,brief:"林舟在车站告别"))
    }

    func testVisualGestureEnvelopeUsesBoundedGain() throws {
        let base=try XCTUnwrap(DirectorStage.visualGestureExpected("挥手",actor:0,u:0.5,gain:1))
        let softer=try XCTUnwrap(DirectorStage.visualGestureExpected("挥手",actor:0,u:0.5,gain:0.7))
        XCTAssertLessThan(abs(softer),abs(base))
        XCTAssertEqual(try XCTUnwrap(DirectorStage.visualGestureExpected("挥手",actor:0,u:0,gain:1.1)),0,accuracy:1e-7)
        XCTAssertNil(DirectorStage.visualGestureExpected("扑跃",actor:0,u:0.5,gain:1.1))
        XCTAssertNil(DirectorStage.visualGestureExpected("挥手",actor:0,u:0.5,gain:2))
    }
}


extension ProductionAgentTests {
    func testBallisticLeapHasPlantedPreparationAndLanding() throws {
        let flight=try XCTUnwrap(DirectorStage.LeapEnvelope(2))
        XCTAssertEqual(flight.sample(0).height,0)
        XCTAssertEqual(flight.sample(flight.launch).height,0,accuracy:1e-8)
        XCTAssertEqual(flight.sample(flight.landing).height,0,accuracy:1e-8)
        XCTAssertEqual(flight.sample(2).compression,0,accuracy:1e-8)
        XCTAssertEqual(flight.sample(flight.loaded).compression,0.85,accuracy:1e-8)
        XCTAssertEqual(flight.sample(flight.absorbed).compression,1,accuracy:1e-8)
        let epsilon=1e-6
        let speed=DirectorStage.LeapEnvelope.gravity*(flight.landing-flight.launch)/2
        XCTAssertEqual(flight.sample(flight.launch-epsilon).compression*40/epsilon,speed,accuracy:0.02)
        XCTAssertEqual(flight.sample(flight.landing+epsilon).compression*40/epsilon,speed,accuracy:0.02)
        let apex=(flight.launch+flight.landing)/2
        let height=flight.sample(apex).height
        XCTAssertGreaterThan(height,100)
        XCTAssertEqual(flight.sample(apex-0.1).height,flight.sample(apex+0.1).height,accuracy:1e-8)
        let dt=0.01
        let acceleration=(flight.sample(apex+dt).height-2*height+flight.sample(apex-dt).height)/(dt*dt)
        XCTAssertEqual(acceleration,-DirectorStage.LeapEnvelope.gravity,accuracy:1e-6)
        XCTAssertNil(DirectorStage.LeapEnvelope(0.5))
    }
}


extension ProductionAgentTests {
    func testSupportProjectionDistinguishesMarginAndAcceleration() throws {
        XCTAssertEqual(try XCTUnwrap(DirectorStage.supportMargin(5,low:0,high:10)),5,accuracy:1e-8)
        XCTAssertEqual(try XCTUnwrap(DirectorStage.supportMargin(12,low:0,high:10)),-2,accuracy:1e-8)
        XCTAssertNil(DirectorStage.supportMargin(0,low:2,high:1))
        XCTAssertEqual(try XCTUnwrap(DirectorStage.projectedSupportX(centreX:100,height:200,acceleration:0)),100,accuracy:1e-8)
        XCTAssertEqual(try XCTUnwrap(DirectorStage.projectedSupportX(centreX:100,height:200,acceleration:95)),80,accuracy:1e-8)
        XCTAssertNil(DirectorStage.projectedSupportX(centreX:0,height:0,acceleration:5))
    }
}


extension ProductionAgentTests {
    func testOriginalPerformanceCurveRequiresNeutralEndsAndBoundedSpeed() throws {
        typealias Curve=DirectorBoard.OriginalPerformance.Curve
        let curve=Curve(joint:.nearShoulder,keys:[.init(at:0,degrees:0),.init(at:40,degrees:-65),.init(at:100,degrees:0)])
        XCTAssertTrue(curve.valid)
        let frames=try curve.frames(48..<97)
        XCTAssertEqual(frames.map(\.frame),[48,67,96])
        XCTAssertThrowsError(try curve.frames(0..<12))
        let bad=Curve(joint:.nearWrist,keys:[.init(at:0,degrees:0),.init(at:50,degrees:56),.init(at:100,degrees:0)])
        XCTAssertFalse(bad.valid)
        let seam=Curve(joint:.head,keys:[.init(at:0,degrees:0),.init(at:50,degrees:20),.init(at:100,degrees:5)])
        XCTAssertFalse(seam.valid)
    }
}


extension ProductionAgentTests {
    func testJointPhrasingSurvivesRepairsAndSelectsActualSecondaryPoses() throws {
        typealias P = DirectorBoard.OriginalPerformance
        let raw = #"{"joint":"nearShoulder","keys":[{"at":0,"degrees":0},{"at":50,"degrees":-60},{"at":100,"degrees":0}]}"#
        let legacy = try JSONDecoder().decode(P.Curve.self,from:Data(raw.utf8))
        XCTAssertNil(legacy.phrasing)
        let cut = 48..<97
        let smooth = try legacy.motion(cut)
        XCTAssertEqual(smooth.map(\.frame),[48,72,96])
        XCTAssertNotNil(smooth[0].outgoing)
        var cue = legacy
        cue.phrasing = .precise
        let literal = try cue.motion(cut)
        XCTAssertEqual(literal.map(\.angle),[0,-60,0])
        XCTAssertTrue(literal.allSatisfy { $0.outgoing == nil })
        cue.phrasing = .accented
        let motion = try cue.motion(cut)
        XCTAssertEqual(motion.map(\.frame),[48,54,72,90,96])
        XCTAssertEqual(motion.filter(\.secondary).map(\.frame),[54,90])
        XCTAssertEqual(motion[1].angle,6,accuracy:1e-8)
        XCTAssertEqual(motion[3].angle,3.9,accuracy:1e-8)
        XCTAssertEqual(try cue.motion(0..<13).count,3)
        let perf = P(avoidSelfOverlap:true,allowOverlapRepair:true,actor:0,curves:[cue])
        XCTAssertEqual(try DirectorVisualReview.reviewFrames(cut,performances:[perf]),[54,72,90])
        XCTAssertEqual(try JSONDecoder().decode(P.self,from:JSONEncoder().encode(perf)),perf)
        let variants = try [perf.scaled(0.8),perf.revised(.earlier),perf.revised(.armsSofter),perf.avoidingOverlap(percent:90)]
        for variant in variants { XCTAssertEqual(variant.curves.first?.phrasing,.accented) }
    }

    func testJointPhrasingPreservesHoldsAndContinuousPassThrough() throws {
        typealias P = DirectorBoard.OriginalPerformance
        let curve = P.Curve(joint:.nearElbow,keys:[
            .init(at:0,degrees:0),.init(at:20,degrees:12),.init(at:50,degrees:48),
            .init(at:70,degrees:48),.init(at:100,degrees:0)],phrasing:.accented)
        let points = try curve.motion(0..<101)
        XCTAssertEqual(points.map(\.angle),[0,12,48,48,0])
        let a = try XCTUnwrap(points[0].outgoing)
        let b = try XCTUnwrap(points[1].outgoing)
        let incoming = 0.6*(1-a.cp2.y)/(1-a.cp2.x)
        XCTAssertGreaterThan(incoming,0)
        XCTAssertEqual(incoming,1.2*b.cp1.y/b.cp1.x,accuracy:1e-9)
        XCTAssertEqual(b.cp2.y,1)
        XCTAssertNil(points[2].outgoing)
        XCTAssertEqual(points[3].outgoing?.cp1.y,0)
    }

    func testJointSpeedCeilingAndStaggerInsideTheAuthoredBeat() throws {
        typealias P = DirectorBoard.OriginalPerformance
        func first(_ joint:P.Joint,_ degrees:Int) throws -> P.MotionKey {
            let curve = P.Curve(joint:joint,keys:[.init(at:0,degrees:0),.init(at:50,degrees:degrees),
                                                  .init(at:100,degrees:0)],phrasing:.fluid)
            return try curve.motion(0..<13)[0]
        }
        let shoulder = try XCTUnwrap(first(.nearShoulder,30).outgoing)
        let elbow = try XCTUnwrap(first(.nearElbow,30).outgoing)
        let wrist = try XCTUnwrap(first(.nearWrist,30).outgoing)
        XCTAssertGreaterThan(shoulder.value(x:0.5),elbow.value(x:0.5))
        XCTAssertGreaterThan(elbow.value(x:0.5),wrist.value(x:0.5))
        XCTAssertNil(try first(.nearShoulder,90).outgoing)
        XCTAssertThrowsError(try first(.nearShoulder,91))
        let fast = try XCTUnwrap(first(.nearShoulder,-89).outgoing)
        for i in 0...1000 {
            let t = Double(i)/1000, u = 1-t
            func derivative(_ a:Double,_ b:Double) -> Double {
                u*u*a + 2*t*u*(b-a) + t*t*(1-b)
            }
            let dx = derivative(fast.cp1.x,fast.cp2.x)
            let dy = derivative(fast.cp1.y,fast.cp2.y)
            XCTAssertGreaterThan(dx,0)
            XCTAssertGreaterThanOrEqual(dy,0)
            XCTAssertLessThanOrEqual(89*dy,90*dx+1e-9)
        }
    }

    func testOriginalPerformanceRepairRetainsJointAndTimeIdentity() throws {
        typealias Perf=DirectorBoard.OriginalPerformance
        let original=Perf(actor:0,curves:[.init(joint:.nearElbow,keys:[.init(at:0,degrees:0),.init(at:50,degrees:60),.init(at:100,degrees:0)])])
        let softer=try original.scaled(0.70)
        XCTAssertEqual(softer.actor,0)
        XCTAssertEqual(softer.curves[0].joint,.nearElbow)
        XCTAssertEqual(softer.curves[0].keys.map(\.at),[0,50,100])
        XCTAssertEqual(softer.curves[0].keys.map(\.degrees),[0,42,0])
        let limit=Perf(actor:0,curves:[.init(joint:.nearElbow,keys:[.init(at:0,degrees:0),.init(at:50,degrees:100),.init(at:100,degrees:0)])])
        XCTAssertThrowsError(try limit.scaled(1.10))
        XCTAssertThrowsError(try original.scaled(1))
    }
}


extension ProductionAgentTests {
    func testBodyPassesThroughWeightShiftWithoutBobbingOrStoppingHorizontalMotion() throws {
        typealias P = DirectorBoard.OriginalPerformance
        let keys:[P.BodyKey] = [.init(at:0,x:0,y:0,lean:0),.init(at:20,x:12,y:16,lean:4),
                                .init(at:55,x:30,y:16,lean:-4),.init(at:100,x:0,y:0,lean:0)]
        let frames = try P.bodyFrames(keys,cut:0..<101)
        func at(_ frame:Double) throws -> P.BodySample {
            try XCTUnwrap(P.bodySample(keys,frames:frames,frame:frame))
        }
        let before = try at(19.999), pose = try at(20), after = try at(20.001)
        XCTAssertGreaterThan(after.x-pose.x,0.0005)
        XCTAssertEqual(pose.x-before.x,after.x-pose.x,accuracy:1e-7)
        XCTAssertEqual(try at(38).y,16)
        XCTAssertLessThan(after.lean,4)
        XCTAssertLessThan(before.lean,4)
        for i in 1...400 {
            let p = try at(Double(i-1)/4), q = try at(Double(i)/4)
            XCTAssertLessThanOrEqual(hypot(p.x-q.x,p.y-q.y)*96,120.00001)
            XCTAssertLessThanOrEqual(abs(p.lean-q.lean)*96,90.00001)
        }
    }

    func testOriginalBodyCurvesAreBoundedAndNeutral() throws {
        typealias P=DirectorBoard.OriginalPerformance
        let keys:[P.BodyKey]=[.init(at:0,x:0,y:0,lean:0),.init(at:50,x:16,y:20,lean:-6),.init(at:100,x:0,y:0,lean:0)]
        XCTAssertTrue(P.validBody(keys))
        let frames=try P.bodyFrames(keys,cut:0..<49)
        XCTAssertEqual(frames,[0,24,48])
        let middle=try XCTUnwrap(P.bodySample(keys,frames:frames,frame:24))
        XCTAssertEqual(middle.x,16);XCTAssertEqual(middle.y,20);XCTAssertEqual(middle.lean,-6)
        let quarter=try XCTUnwrap(P.bodySample(keys,frames:frames,frame:12))
        XCTAssertEqual(quarter.y,10,accuracy:1e-7)
        XCTAssertThrowsError(try P.bodyFrames(keys,cut:0..<12))
        var body=P(actor:0,curves:[])
        body.body=keys
        XCTAssertTrue(body.valid)
        XCTAssertEqual(try body.scaled(0.7).body?[1].y,14)
        body.body=[keys[0],.init(at:50,x:37,y:0,lean:0),keys[2]]
        XCTAssertFalse(body.valid)
    }
}


extension ProductionAgentTests {
    func testOriginalBodyRejectsMissingSupportReceipt() throws {
        var perf=DirectorBoard.OriginalPerformance(actor:0,curves:[])
        perf.body=[.init(at:0,x:0,y:0,lean:0),.init(at:50,x:0,y:18,lean:0),.init(at:100,x:0,y:0,lean:0)]
        var shot=DirectorBoard.Shot(beat:"屈身",lens:"全景",moves:["表情"],end:[34],weight:1)
        shot.originalPerformance=[perf]
        let board=DirectorBoard(title:"测试",setting:"庭院",cast:[.init(name:"林舟",design:"原创角色")],shots:[shot])
        var project=Project()
        var layer=Layer(name:"林舟",kind:.group,order:30,tags:["director:original-performance:1:0:48"])
        project.layers=[layer]
        XCTAssertThrowsError(try DirectorStage.originalPerformanceNotes(board,in:project))
        layer.tags.append("director:original-body-support:1:48")
        project.layers=[layer]
        XCTAssertEqual(try DirectorStage.originalPerformanceNotes(board,in:project).count,1)
    }
}


extension ProductionAgentTests {
    func testOriginalStepSchedulePreservesSupportAndReturnsToOrigin() throws {
        typealias P=DirectorBoard.OriginalPerformance
        let steps:[P.Step]=[.init(foot:.near,start:12,end:38,x:24,lift:16),
                            .init(foot:.near,start:62,end:88,x:0,lift:16)]
        XCTAssertTrue(P.validSteps(steps))
        let spans=try P.stepFrames(steps,cut:0..<121)
        let swing=try XCTUnwrap(P.footSample(steps,spans:spans,foot:.near,frame:30))
        XCTAssertFalse(swing.planted)
        XCTAssertLessThan(swing.y,0)
        let support=try XCTUnwrap(P.footSample(steps,spans:spans,foot:.far,frame:30))
        XCTAssertTrue(support.planted);XCTAssertEqual(support.x,0)
        let hold=try XCTUnwrap(P.footSample(steps,spans:spans,foot:.near,frame:60))
        XCTAssertTrue(hold.planted);XCTAssertEqual(hold.x,24)
        XCTAssertEqual(try XCTUnwrap(P.footSample(steps,spans:spans,foot:.near,frame:120)).x,0)
        XCTAssertThrowsError(try P.stepFrames(steps,cut:0..<24))
        XCTAssertFalse(P.validSteps([steps[0],.init(foot:.far,start:30,end:56,x:24,lift:16)]))
        XCTAssertFalse(P.validSteps([steps[0],.init(foot:.near,start:62,end:88,x:12,lift:16)]))
    }
}


extension ProductionAgentTests {
    func testOriginalFootOrderProtectsDistinctFootPlacement() {
        XCTAssertTrue(DirectorStage.originalFootOrder(18,6))
        XCTAssertFalse(DirectorStage.originalFootOrder(18,-6))
        XCTAssertFalse(DirectorStage.originalFootOrder(-18,-2))
        XCTAssertTrue(DirectorStage.originalFootOrder(0,-5))
        XCTAssertFalse(DirectorStage.originalFootOrder(18,.infinity))
    }
    func testOriginalStepLandingBoundaryIsNotAnAirborneContact() throws {
        typealias P=DirectorBoard.OriginalPerformance
        let steps:[P.Step]=[.init(foot:.near,start:12,end:38,x:24,lift:16),.init(foot:.near,start:62,end:88,x:0,lift:16)]
        let spans=try P.stepFrames(steps,cut:0..<121)
        let f=Double(spans[0].upperBound)
        XCTAssertTrue(try XCTUnwrap(P.footSample(steps,spans:spans,foot:.near,frame:f-1e-10)).planted)
        XCTAssertFalse(try XCTUnwrap(P.footSample(steps,spans:spans,foot:.near,frame:f-0.25)).planted)
        XCTAssertEqual(try XCTUnwrap(P.footSample(steps,spans:spans,foot:.near,frame:f)).x,24)
    }
}


extension ProductionAgentTests {
    func testSelectiveOriginalMotionRepairPreservesUntargetedChannels() throws {
        typealias P=DirectorBoard.OriginalPerformance
        let curve=P.Curve(joint:.head,keys:[.init(at:0,degrees:0),.init(at:50,degrees:20),.init(at:100,degrees:0)])
        let body:[P.BodyKey]=[.init(at:0,x:0,y:0,lean:0),.init(at:50,x:10,y:20,lean:0),.init(at:100,x:0,y:0,lean:0)]
        let steps:[P.Step]=[.init(foot:.near,start:12,end:38,x:24,lift:20),.init(foot:.near,start:62,end:88,x:0,lift:20)]
        let original=P(body:body,steps:steps,actor:0,curves:[curve])
        let full=try original.revised(.softer)
        XCTAssertEqual(full.steps?.map(\.x),[24,0])
        XCTAssertEqual(full.steps?.map(\.lift),[14,14])
        var invalid=original
        invalid.allowPelvisFit=true
        XCTAssertFalse(invalid.valid)
        let lifted=try original.revised(.stepsHigher)
        XCTAssertEqual(lifted.body,body);XCTAssertEqual(lifted.curves,[curve])
        XCTAssertEqual(lifted.steps?.map(\.x),[24,0])
        XCTAssertEqual(lifted.steps?.map(\.lift),[22,22])
        let softer=try original.revised(.armsSofter)
        XCTAssertEqual(softer.steps,steps);XCTAssertEqual(softer.body,body)
        XCTAssertEqual(softer.curves[0].keys[1].degrees,14)
        let earlier=try original.revised(.earlier)
        XCTAssertEqual(earlier.curves[0].keys[1].at,42)
        XCTAssertEqual(earlier.body?[1].at,42)
        XCTAssertEqual(earlier.steps?.map(\.x),[24,0])
        XCTAssertEqual(earlier.curves[0].keys.map(\.degrees),[0,20,0])
        try earlier.validateTiming(0..<121)
        XCTAssertThrowsError(try earlier.validateTiming(0..<12))
        XCTAssertThrowsError(try P(actor:0,curves:[curve]).revised(.stepsHigher))
    }
}


extension ProductionAgentTests {
    func testReviewSamplesAuthoredSwingAndLandingRatherThanOnlyQuartiles() throws {
        typealias P=DirectorBoard.OriginalPerformance
        let body:[P.BodyKey]=[.init(at:0,x:0,y:0,lean:0),.init(at:50,x:10,y:20,lean:0),.init(at:100,x:0,y:0,lean:0)]
        let steps:[P.Step]=[.init(foot:.near,start:12,end:38,x:24,lift:20),.init(foot:.near,start:62,end:88,x:0,lift:20)]
        let perf=P(body:body,steps:steps,actor:0,curves:[])
        let cut=0..<121
        let spans=try P.stepFrames(steps,cut:cut)
        let expected=[spans[0].lowerBound+spans[0].count/2,spans[0].upperBound+1,spans[1].lowerBound+spans[1].count/2].sorted()
        XCTAssertEqual(try DirectorVisualReview.reviewFrames(cut,performances:[perf]),expected)
        let early=try perf.revised(.earlier)
        let revised=try DirectorVisualReview.reviewFrames(cut,performances:[early])
        XCTAssertEqual(revised.count,3)
        XCTAssertNotEqual(revised,expected)
        XCTAssertEqual(try DirectorVisualReview.reviewFrames(cut,performances:[]),DirectorVisualReview.reviewFrames(cut))
    }
}


extension ProductionAgentTests {
    func testCutContinuitySamplingPlanReservesEachTailOnceForAdjacentOrdinarySameSceneShots() throws {
        typealias S=DirectorBoard.Shot
        typealias P=DirectorBoard.OriginalPerformance
        func shot(_ location:String? = nil) -> S { S(beat:"b",lens:"全景",moves:[],end:[0,0],weight:1,location:location) }
        let cuts:[Range<Int>] = [0..<24,24..<48,48..<96]
        let pair:[Range<Int>] = [0..<24,24..<48]
        // A named scene continued by omission: each cut reuses the preceding reserved tail.
        var plan=try DirectorVisualReview.samplingPlan(shots:[shot("客厅"),shot(),shot()],cuts:cuts)
        XCTAssertEqual(plan[0].reference,nil);XCTAssertEqual(plan[0].reserved,23);XCTAssertEqual(plan[0].frames?.count,2)
        XCTAssertEqual(plan[1].reference,23);XCTAssertEqual(plan[1].reserved,47)
        XCTAssertEqual(plan[2].reference,47);XCTAssertEqual(plan[2].reserved,nil)
        let requests=plan.map(DirectorVisualReview.requestFrames)
        // One reference just past the cut edge, one interior still, the reserved tail last.
        XCTAssertEqual(requests,[[2,11],[23,26,35],[47,53,71]])
        // Every request stays chronological, unique and within three images.
        XCTAssertTrue(requests.allSatisfy { (1...3).contains($0.count) && $0 == Set($0).sorted() })
        // Whole-round dedup: no still is transmitted twice and no shot sources more than three.
        let sent=requests.flatMap { $0 }
        XCTAssertEqual(sent.count,Set(sent).count)
        XCTAssertEqual(sent.filter { cuts[0].contains($0) }.count,3)
        XCTAssertEqual(sent.filter { cuts[1].contains($0) }.count,3)
        for i in cuts.indices { XCTAssertTrue(try XCTUnwrap(plan[i].frames).allSatisfy { cuts[i].contains($0) }) }
        // Key actions keep their own review: never a reference, never a reservation, the original selection.
        let key:[S]=[S(beat:"b",lens:"全景",moves:[],end:[0,0],weight:1,location:"客厅",originalPerformance:[P(actor:0,curves:[])]),
                     S(beat:"b",lens:"全景",moves:[],end:[0,0],weight:1,location:"客厅",gestureTiming:[.init(actor:0,start:0,end:50)]),
                     S(beat:"b",lens:"全景",moves:[],end:[0,0],weight:1,location:"客厅",throwArc:.high),
                     S(beat:"b",lens:"全景",moves:[],end:[0,0],weight:1,location:"客厅",handshakeBeat:1),
                     S(beat:"b",lens:"全景",moves:[],end:[0,0],weight:1,location:"客厅",carry:0),
                     S(beat:"b",lens:"全景",moves:[],end:[0,0],weight:1,location:"客厅",lightCue:.amber)]
        for (i,_) in key.enumerated() {
            let before=try DirectorVisualReview.samplingPlan(shots:[key[i],shot()],cuts:pair)
            XCTAssertNil(before[0].frames,"\(i)");XCTAssertNil(before[0].reserved,"\(i)");XCTAssertNil(before[1].reference,"\(i)")
            XCTAssertEqual(before[1].frames,DirectorVisualReview.reviewFrames(24..<48))
            let after=try DirectorVisualReview.samplingPlan(shots:[shot("客厅"),key[i]],cuts:pair)
            XCTAssertEqual(after[0].frames,DirectorVisualReview.reviewFrames(0..<24));XCTAssertNil(after[0].reserved,"\(i)");XCTAssertNil(after[1].reference)
        }
        // A named scene change is a normal cut: the original three stills, no reference either way.
        plan=try DirectorVisualReview.samplingPlan(shots:[shot("客厅"),shot("厨房")],cuts:pair)
        XCTAssertEqual(plan[0].frames,DirectorVisualReview.reviewFrames(0..<24));XCTAssertNil(plan[0].reserved)
        XCTAssertEqual(plan[1].frames,DirectorVisualReview.reviewFrames(24..<48));XCTAssertNil(plan[1].reference)
        // A scene the board never names cannot be confirmed: original three-frame strategy.
        plan=try DirectorVisualReview.samplingPlan(shots:[shot(),shot()],cuts:pair)
        XCTAssertEqual(plan[0].frames,DirectorVisualReview.reviewFrames(0..<24));XCTAssertNil(plan[0].reserved);XCTAssertNil(plan[1].reference)
        // A shot awaiting a gesture repair is not ordinary, on either side of the
        // cut. It keeps the authored-motion selection of `inspectVisual`, so the
        // plan names no stills of its own.
        plan=try DirectorVisualReview.samplingPlan(shots:[shot("客厅"),shot()],cuts:pair,repaired:[1])
        XCTAssertNil(plan[0].reserved);XCTAssertNil(plan[1].reference);XCTAssertNil(plan[1].frames)
        plan=try DirectorVisualReview.samplingPlan(shots:[shot("客厅"),shot()],cuts:pair,repaired:[0])
        XCTAssertNil(plan[0].frames);XCTAssertNil(plan[0].reserved);XCTAssertNil(plan[1].reference)
        // A cut too short for distinct stills pairs nothing.
        plan=try DirectorVisualReview.samplingPlan(shots:[shot("客厅"),shot()],cuts:[0..<24,24..<27])
        XCTAssertNil(plan[0].reserved);XCTAssertNil(plan[1].reference);XCTAssertEqual(plan[1].frames,DirectorVisualReview.reviewFrames(24..<27))
        // The shortest paired cut still keeps three distinct stills per shot.
        plan=try DirectorVisualReview.samplingPlan(shots:[shot("客厅"),shot()],cuts:[0..<4,4..<8])
        XCTAssertEqual(plan[0].frames,[1,2]);XCTAssertEqual(plan[0].reserved,3)
        XCTAssertEqual(plan[1].reference,3);XCTAssertEqual(plan[1].frames,[5,6]);XCTAssertNil(plan[1].reserved)
        // An empty board reviews nothing; a clock that cannot be aligned stops safely.
        XCTAssertEqual(try DirectorVisualReview.samplingPlan(shots:[],cuts:[]),[])
        XCTAssertThrowsError(try DirectorVisualReview.samplingPlan(shots:[shot("客厅")],cuts:pair))
        XCTAssertThrowsError(try DirectorVisualReview.samplingPlan(shots:[shot("客厅"),shot()],cuts:[0..<24,25..<48]))
        XCTAssertThrowsError(try DirectorVisualReview.samplingPlan(shots:[shot("客厅"),shot()],cuts:[0..<24,23..<48]))
    }
}


extension ProductionAgentTests {
    func testCutReferenceGroupingNamesThePrecedingTailAsReferenceOnly() {
        // Without a reference the caption is unchanged from the original single-shot wording.
        let plain=DirectorVisualReview.imageGrouping([5,9,20],reference:nil,shot:2)
        XCTAssertEqual(plain,"\nAll images belong to this SAME shot. Frame indices in chronological order: 5,9,20")
        let paired=DirectorVisualReview.imageGrouping([23,26,35],reference:23,shot:2)
        XCTAssertTrue(paired.contains("LAST exposed frame of the preceding shot 1"))
        XCTAssertTrue(paired.contains("reference for the cut point"))
        XCTAssertTrue(paired.contains("SAME shot 2"))
        XCTAssertTrue(paired.hasSuffix("Frame indices in chronological order: 23,26,35"))
        // The override limits the answer to the current shot and tolerates normal cuts.
        let override=DirectorVisualReview.cutReference
        XCTAssertTrue(override.contains("only the CURRENT shot number"))
        XCTAssertTrue(override.contains("Never report, score or repair the preceding shot"))
        XCTAssertTrue(override.contains("viewpoint or camera angle"))
        XCTAssertTrue(override.contains("are not defects"))
        XCTAssertTrue(override.contains("do not infer unseen content"))
        XCTAssertFalse(override.contains("shot 1"))
    }
}


extension ProductionAgentTests {
    func testOriginalTravelUsesExactStageGridAndPreservesDestination() throws {
        typealias P=DirectorBoard.OriginalPerformance
        let steps:[P.Step]=[.init(foot:.far,start:12,end:38,x:38,lift:20),.init(foot:.near,start:62,end:88,x:38,lift:20)]
        let body:[P.BodyKey]=[.init(at:0,x:0,y:0,lean:0),.init(at:50,x:19,y:20,lean:0),.init(at:100,x:38,y:0,lean:0)]
        let perf=P(body:body,steps:steps,travel:2,actor:0,curves:[])
        XCTAssertTrue(perf.valid)
        XCTAssertFalse(P.validSteps(steps))
        let cut=0..<121
        try perf.validateTiming(cut)
        let spans=try P.stepFrames(steps,cut:cut,travel:2)
        for foot in [P.Foot.near,.far] {
            let endpoint=try XCTUnwrap(P.footSample(steps,spans:spans,foot:foot,frame:120,travel:2))
            XCTAssertEqual(endpoint.x,38.4,accuracy:1e-8);XCTAssertTrue(endpoint.planted)
        }
        let frames=try P.bodyFrames(body,cut:cut,travel:2)
        XCTAssertEqual(try XCTUnwrap(P.bodySample(body,frames:frames,frame:120,travel:2)).x,38.4,accuracy:1e-8)
        XCTAssertThrowsError(try perf.revised(.softer))
        XCTAssertThrowsError(try perf.revised(.bodyStronger))
        XCTAssertEqual(try perf.revised(.stepsHigher).steps?.map(\.x),[38,38])
        XCTAssertEqual(try perf.revised(.earlier).travel,2)
    }
}


extension ProductionAgentTests {
    func testOriginalTravelBoardRejectsMismatchedBlocking() throws {
        typealias P=DirectorBoard.OriginalPerformance
        let body:[P.BodyKey]=[.init(at:0,x:0,y:0,lean:0),.init(at:50,x:19,y:20,lean:0),.init(at:100,x:38,y:0,lean:0)]
        let steps:[P.Step]=[.init(foot:.far,start:12,end:38,x:38,lift:20),.init(foot:.near,start:62,end:88,x:38,lift:20)]
        var walk=DirectorBoard.Shot(beat:"向右小步行走",lens:"全景",moves:["前行"],end:[36],weight:4)
        walk.originalPerformance=[P(body:body,steps:steps,travel:2,actor:0,curves:[])]
        let hold=DirectorBoard.Shot(beat:"停住",lens:"全景",moves:["静候"],end:[36],weight:1)
        var board=DirectorBoard(title:"测试",setting:"庭院",cast:[.init(name:"林舟",design:"原创角色")],shots:[walk,hold,hold])
        _ = try board.checked(brief:"角色向右小步行走，然后停下。")
        board.shots[0].end=[37]
        XCTAssertThrowsError(try board.checked(brief:"角色向右小步行走，然后停下。"))
    }
}


extension ProductionAgentTests {
    func testOriginalProjectedOverlapUsesPairSpecificRestBaseline() throws {
        typealias S=DirectorStage.OriginalCollisionSegment
        let a=S(a:Vec2(0,0),b:Vec2(20,0),radius:3)
        let cross=S(a:Vec2(10,-10),b:Vec2(10,10),radius:3)
        let apart=S(a:Vec2(0,20),b:Vec2(20,20),radius:3)
        XCTAssertEqual(DirectorStage.originalOverlap(a,cross),6,accuracy:1e-8)
        XCTAssertEqual(DirectorStage.originalOverlap(a,apart),0,accuracy:1e-8)
        XCTAssertEqual(try XCTUnwrap(DirectorStage.originalOverlapDelta(["a":0,"b":6],baseline:["a":6,"b":0])),6)
        XCTAssertEqual(try XCTUnwrap(DirectorStage.originalOverlapDelta(["a":6],baseline:["a":6])),0)
        XCTAssertNil(DirectorStage.originalOverlapDelta(["a":6],baseline:["b":6]))
    }
    func testOriginalSeparationRequirementSurvivesRepair() throws {
        typealias P=DirectorBoard.OriginalPerformance
        let curve=P.Curve(joint:.head,keys:[.init(at:0,degrees:0),.init(at:50,degrees:20),.init(at:100,degrees:0)])
        let original=P(avoidSelfOverlap:true,actor:0,curves:[curve])
        XCTAssertEqual(try original.revised(.armsSofter).avoidSelfOverlap,true)
        XCTAssertEqual(try original.revised(.earlier).avoidSelfOverlap,true)
        XCTAssertEqual(try original.revised(.softer).avoidSelfOverlap,true)
    }
}


extension ProductionAgentTests {
    func testOriginalOverlapReviewDoesNotClaimUnavailableAuditPassed() throws {
        typealias P=DirectorBoard.OriginalPerformance
        let curve=P.Curve(joint:.head,keys:[.init(at:0,degrees:0),.init(at:50,degrees:20),.init(at:100,degrees:0)])
        var shot=DirectorBoard.Shot(beat:"点头",lens:"全景",moves:["表情"],end:[34],weight:1)
        shot.originalPerformance=[P(actor:0,curves:[curve])]
        let board=DirectorBoard(title:"测试",setting:"庭院",cast:[.init(name:"林舟",design:"原创角色")],shots:[shot])
        var project=Project()
        var layer=Layer(name:"林舟",kind:.group,order:30,tags:["director:original-overlap:1:unavailable"])
        project.layers=[layer]
        XCTAssertTrue(DirectorStage.originalOverlapReview(board,in:project,shot:0).contains("unavailable"))
        layer.tags=["director:original-overlap:1:48:5:7.0","director:original-overlap-pair:1:fold:近臂"]
        project.layers=[layer]
        let result=DirectorStage.originalOverlapReview(board,in:project,shot:0)
        XCTAssertTrue(result.contains("5/48"))
        XCTAssertTrue(result.contains("fold:近臂"))
        XCTAssertEqual(DirectorStage.originalOverlapReview(board,in:project,shot:1),"")
    }
}


extension ProductionAgentTests {
    func testOriginalActorOverlapMeasuresAbsoluteSeparation() throws {
        typealias S=DirectorStage.OriginalCollisionSegment
        typealias G=DirectorStage.OriginalCollisionGeometry
        let a=S(a:Vec2(0,0),b:Vec2(20,0),radius:3)
        let b=S(a:Vec2(10,-10),b:Vec2(10,10),radius:3)
        let far=S(a:Vec2(0,40),b:Vec2(20,40),radius:3)
        let c=Rect.bounding(points:[Vec2(100,100),Vec2(120,120)])
        let d=Rect.bounding(points:[Vec2(200,200),Vec2(220,220)])
        let e=Rect.bounding(points:[Vec2(115,115),Vec2(135,135)])
        XCTAssertEqual(DirectorStage.originalCoreOverlap(c,e),5,accuracy:1e-8)
        XCTAssertEqual(DirectorStage.originalCoreOverlap(c,d),0,accuracy:1e-8)
        XCTAssertEqual(try XCTUnwrap(DirectorStage.originalActorOverlap(G(core:c,segments:[[a]]),G(core:d,segments:[[b]]))),6,accuracy:1e-8)
        XCTAssertEqual(try XCTUnwrap(DirectorStage.originalActorOverlap(G(core:c,segments:[[a]]),G(core:d,segments:[[far]]))),0,accuracy:1e-8)
    }
}


extension ProductionAgentTests {
    func testContinuousWalkRunInterpolatesSubframesAcrossCut() {
        let run=FilmWalkMatch.Run(actor:0,shots:0...1,times:[0,48,95],travel:[0,96,192],
                                  tangents:[0,2,0],firstX:500,direction:1,alternateCadence:false)
        XCTAssertEqual(run.pose(48).x,596,accuracy:1e-8)
        XCTAssertGreaterThan(run.pose(48.25).x,run.pose(48).x)
        XCTAssertLessThan(run.pose(47.75).x,run.pose(48).x)
        XCTAssertEqual(run.pose(95).leg,1,accuracy:1e-8)
        XCTAssertEqual(run.pose(0).leg,0,accuracy:1e-8)
    }
}


extension ProductionAgentTests {
    func testInterActorOverlapEvidenceUsesBoundedActorPairs() throws {
        let curve=DirectorBoard.OriginalPerformance.Curve(joint:.head,keys:[.init(at:0,degrees:0),.init(at:50,degrees:20),.init(at:100,degrees:0)])
        var shot=DirectorBoard.Shot(beat:"两人分开站立",lens:"全景",moves:["表情","静候"],end:[19,84],weight:1)
        shot.originalPerformance=[.init(actor:0,curves:[curve])]
        shot.avoidActorOverlap=true
        let board=DirectorBoard(title:"测试",setting:"庭院",cast:[.init(name:"林舟",design:"原创角色"),.init(name:"阿远",design:"原创角色")],shots:[shot])
        var project=Project()
        project.layers=[Layer(name:"林舟",kind:.group,order:30,tags:["director:actor-overlap:1:48:3:6.0","director:actor-overlap-pair:1:1-2","director:actor-overlap-pair:1:invalid"])]
        let evidence=DirectorStage.originalOverlapReview(board,in:project,shot:0)
        XCTAssertTrue(evidence.contains("3/48"))
        XCTAssertTrue(evidence.contains("1-2"))
        XCTAssertFalse(evidence.contains("invalid"))
        XCTAssertThrowsError(try DirectorStage.originalPerformanceNotes(board,in:project))
    }
}


extension ProductionAgentTests {
    func testNativeArmAvoidancePreservesHeadBodyFeetAndTime() throws {
        typealias P=DirectorBoard.OriginalPerformance
        let arm=P.Curve(joint:.nearShoulder,keys:[.init(at:0,degrees:0),.init(at:50,degrees:60),.init(at:100,degrees:0)])
        let head=P.Curve(joint:.head,keys:[.init(at:0,degrees:0),.init(at:50,degrees:20),.init(at:100,degrees:0)])
        let body:[P.BodyKey]=[.init(at:0,x:0,y:0,lean:0),.init(at:50,x:10,y:20,lean:0),.init(at:100,x:0,y:0,lean:0)]
        let original=P(body:body,avoidSelfOverlap:true,allowOverlapRepair:true,actor:0,curves:[arm,head])
        let revised=try original.avoidingOverlap(percent:90)
        XCTAssertEqual(revised.curves[0].keys.map(\.degrees),[0,54,0])
        XCTAssertEqual(revised.curves[0].keys.map(\.at),[0,50,100])
        XCTAssertEqual(revised.curves[1],head)
        XCTAssertEqual(revised.body,body)
        XCTAssertEqual(revised.steps,original.steps)
        XCTAssertEqual(revised.travel,original.travel)
        XCTAssertThrowsError(try original.avoidingOverlap(percent:60))
        XCTAssertThrowsError(try P(avoidSelfOverlap:true,actor:0,curves:[arm]).avoidingOverlap(percent:90))
    }
}


extension ProductionAgentTests {
    /// Curves sound in percent, with a 50 % peak: they fit any ordinary cut.
    private var standingCurve: DirectorBoard.OriginalPerformance.Curve {
        .init(joint: .nearShoulder, keys: [.init(at: 0, degrees: 0), .init(at: 50, degrees: -40), .init(at: 100, degrees: 0)])
    }
    /// A peak 8 % into the shot: sound in percent, too fast for a 12-frame cut.
    private var briskCurve: DirectorBoard.OriginalPerformance.Curve {
        .init(joint: .nearShoulder, keys: [.init(at: 0, degrees: 0), .init(at: 8, degrees: 40), .init(at: 100, degrees: 0)])
    }
    private func cuts(_ counts: [Int]) -> [Range<Int>] {
        var cursor = 0
        return counts.map { count in defer { cursor += count }; return cursor..<(cursor + count) }
    }
    /// The neutral two-actor board with a standing performance for 甲 in shot 2.
    private func performingBoard() -> DirectorBoard {
        var board = DirectorBoard.fixture
        board.shots[1].lens = "全景"
        board.shots[1].moves = ["表情", "静候"]
        board.shots[1].originalPerformance = [.init(actor: 0, curves: [standingCurve])]
        return board
    }
    /// A one-actor board whose first shot is an original walk.
    private func walkingBoard() -> DirectorBoard {
        typealias P = DirectorBoard.OriginalPerformance
        let body:[P.BodyKey] = [.init(at:0,x:0,y:0,lean:0), .init(at:50,x:19,y:20,lean:0), .init(at:100,x:38,y:0,lean:0)]
        let steps:[P.Step] = [.init(foot:.far,start:12,end:38,x:38,lift:20), .init(foot:.near,start:62,end:88,x:38,lift:20)]
        var walk = DirectorBoard.Shot(beat:"向右小步行走", lens:"全景", moves:["前行"], end:[36], weight:4)
        walk.originalPerformance = [P(body:body, steps:steps, travel:2, actor:0, curves:[])]
        let hold = DirectorBoard.Shot(beat:"停住", lens:"全景", moves:["静候"], end:[36], weight:1)
        return DirectorBoard(title:"测试", setting:"庭院", cast:[.init(name:"林舟", design:"原创角色")], shots:[walk, hold, hold])
    }
    private var stroll: String { "角色向右小步行走，然后停下。" }

    private func trialBiped(knee:Double,toeY:Double = -1) -> [DirectorPart] {
        DirectorFixture.drawing.filter { $0.joint != "尾" }.map { part in
            guard part.joint.hasSuffix("腿") else { return part }
            let x = part.pivot.x
            let offset = part.joint == "近腿" ? knee : -knee
            return part.withLimb(.init(hinge:Vec2(x+offset,-70),tip:Vec2(x,-20),end:Vec2(x,toeY)))
        }
    }

    func testSeatedPoseLocksBothFeetAndReturnsToStandingAfterSave() throws {
        let cut=0..<72
        var shot=DirectorBoard.Shot(beat:"跌坐再起",lens:"全景",moves:["受击","反击"],end:[41,59],weight:1)
        shot.duel = .init(counter:false,fallAndRise:true)
        let beats=shot.duelBeats(cut),stance=DirectorStage.DuelStance(actor:0,beats:beats)
        let hit=try XCTUnwrap(beats.first),r=try XCTUnwrap(stance.recovery)
        for valid in [false,true] {
            let parts=trialBiped(knee:10,toeY:0).map { part -> DirectorPart in
                guard valid,part.joint=="远腿" else { return part }
                let x=part.pivot.x
                return part.withLimb(.init(hinge:Vec2(x+10,-70),tip:Vec2(x,-20),end:Vec2(x,0)))
            }
            var film=Project()
            film.fps=24
            film.duration=3
            let rig=try DirectorStage.install(.drawing(parts),name:"甲",index:0,original:Project(),into:&film)
            let clock=film.frameClock
            for frame in cut {
                DirectorStage.act(rig,"静候",0,41,Double(frame)/71,clock.seconds(frame),&film)
            }
            try DirectorStage.poseDuel([rig],beat:hit,gain:1,in:&film)
            let original=film.layers[rig.base].anim
            let n=try DirectorStage.lockDrawnCrouch(rig,cut:cut,in:&film,duel:stance)
            if !valid {
                XCTAssertNil(n)
                XCTAssertEqual(film.layers[rig.base].anim.x,original.x)
                XCTAssertEqual(film.layers[rig.base].anim.y,original.y)
                continue
            }
            XCTAssertGreaterThan(try XCTUnwrap(n),cut.count)
            let saved=try ProjectFile.decode(JSONEncoder().encode(film))
            let root=saved.layers[rig.base].anim
            XCTAssertLessThan(root.x.value(at:clock.seconds(r.seated)),original.x.value(at:0)-50)
            XCTAssertEqual(root.y.value(at:clock.seconds(r.end)),original.y.value(at:0),accuracy:1e-6)
            let rest=Pose(project:saved,time:0)
            let torso=saved.layers[try XCTUnwrap(rig.joints["躯干"])]
            for f in r.gather..<r.end {
                XCTAssertLessThanOrEqual(root.y.value(at:clock.seconds(f+1)),root.y.value(at:clock.seconds(f))+1e-5)
            }
            for frame in [hit.peak,hit.release,r.seated,r.gather,r.push,r.end] {
                let t=clock.seconds(frame),pose=Pose(project:saved,time:t)
                if frame==r.seated || frame==r.gather {
                    let ink=try XCTUnwrap(VectorPointPose(layer:torso,pose:pose))
                    XCTAssertEqual(ink.canvas.bounds.maxY,original.y.value(at:0),accuracy:3)
                }
                for part in ["近腿","远腿"] {
                    let foot=saved.bones[try XCTUnwrap(rig.drawnLimbs[part]?.last)]
                    let id=saved.layers[try XCTUnwrap(rig.joints[part])].id
                    let start=try XCTUnwrap(rest.layerTransform[id]).apply(rest.boneTail(foot))
                    let toe=try XCTUnwrap(pose.layerTransform[id]).apply(pose.boneTail(foot))
                    XCTAssertLessThan(toe.distance(to:start),1e-4)
                }
            }
        }
    }

    func testRecoveryPlantReplaysPaintAndBothAnchorsWithoutMovingFeet() throws {
        try checkPlantedRecovery(both:false)
        try checkPlantedRecovery(both:true)
    }

    private func checkPlantedRecovery(both:Bool) throws {
        let cut=12..<84
        var shot=DirectorBoard.Shot(beat:both ? "双手撑地" : "单手撑地",lens:"全景",moves:["受击","反击"],end:[41,59],weight:1)
        shot.duel = .init(counter:false,fallAndRise:true,handPlant:true,bothHands:both)
        let beats=shot.duelBeats(cut),stance=DirectorStage.DuelStance(actor:0,beats:beats)
        let hit=try XCTUnwrap(beats.first),r=try XCTUnwrap(hit.recovery)
        for valid in [false,true] {
            let parts=trialBiped(knee:10,toeY:0).map { part -> DirectorPart in
                if part.joint=="远腿" {
                    let x=part.pivot.x
                    return part.withLimb(.init(hinge:Vec2(x+10,-70),tip:Vec2(x,-20),end:Vec2(x,0)))
                }
                if part.joint=="远臂",both {
                    let arm=DirectorPart("远臂",25,-290,
                        "EEBB88 M 18 -290 L 32 -290 L 32 -195 L 32 -100 L 32 -75 L 18 -75 L 18 -100 L 18 -195 Z")
                    return arm.withLimb(.init(hinge:Vec2(25,-195),tip:Vec2(25,-100),end:Vec2(25,-75)))
                }
                guard part.joint=="近臂",valid else { return part }
                let arm=DirectorPart("近臂",-45,-290,
                    "EEBB88 M -52 -290 L -38 -290 L -38 -195 L -38 -100 L -38 -75 L -52 -75 L -52 -100 L -52 -195 Z")
                return arm.withLimb(.init(hinge:Vec2(-45,-195),tip:Vec2(-45,-100),end:Vec2(-45,-75)))
            }
            var film=Project()
            film.fps=24
            film.duration=4
            let rig=try DirectorStage.install(.drawing(parts),name:"甲",index:0,original:Project(),into:&film)
            let clock=film.frameClock
            for f in cut {
                DirectorStage.act(rig,"静候",0,41,Double(f-cut.lowerBound)/71,clock.seconds(f),&film)
            }
            try DirectorStage.poseDuel([rig],beat:hit,gain:1,in:&film)
            let before=film.layers[rig.base].anim
            let rotations=film.bones.map { $0.anim.rotation }
            let count=try DirectorStage.lockDrawnCrouch(rig,cut:cut,in:&film,duel:stance)
            if !valid {
                XCTAssertNil(count)
                XCTAssertEqual(film.bones.map { $0.anim.rotation },rotations)
                XCTAssertFalse(film.layers[rig.base].tags.contains { $0.hasPrefix("director:dual-plant:") })
                XCTAssertEqual(film.layers[rig.base].anim.x,before.x)
                XCTAssertEqual(film.layers[rig.base].anim.y,before.y)
                XCTAssertFalse(film.layers[rig.base].tags.contains { $0.hasPrefix("director:palm-plant:") })
                continue
            }
            XCTAssertNotNil(count)
            let saved=try ProjectFile.decode(JSONEncoder().encode(film))
            XCTAssertEqual(saved.layers[rig.base].tags.contains { $0.hasPrefix("director:dual-plant:") },both)
            let arm=saved.layers[try XCTUnwrap(rig.joints["近臂"])]
            let hand=saved.bones[try XCTUnwrap(rig.drawnLimbs["近臂"]?.last)]
            let anchor=Pose.unprojected(project:saved,time:clock.seconds(r.plant))
            let transform=try XCTUnwrap(anchor.layerTransform[arm.id])
            let toeRest=Pose.unprojected(project:saved,time:clock.seconds(hit.start))
            let times=try DirectorStage.drawnWalkSampleTimes(cut,in:saved,shutter:true)
            let floor=before.y.value(at:clock.seconds(hit.start))
            for t in times where t>=clock.seconds(r.plant) && t<=clock.seconds(r.lift) {
                let pose=Pose.unprojected(project:saved,time:t)
                let m=try XCTUnwrap(pose.layerTransform[arm.id])
                let tip=m.apply(pose.boneTail(hand)),wrist=m.apply(pose.boneHead(hand))
                XCTAssertLessThan(tip.distance(to:transform.apply(anchor.boneTail(hand))),1e-4)
                XCTAssertLessThan(wrist.distance(to:transform.apply(anchor.boneHead(hand))),1e-4)
                let ink=try XCTUnwrap(VectorPointPose(layer:arm,pose:pose)).canvas
                XCTAssertTrue(DirectorStage.palmTouchesFloor(ink,wrist:wrist,tip:tip,floorY:floor))
                XCTAssertFalse(DirectorStage.palmTouchesFloor(ink,wrist:wrist,tip:tip,floorY:floor+30))
                if let far=r.hold(near:false),t<=clock.seconds(far.upperBound) {
                    let other=saved.layers[try XCTUnwrap(rig.joints["远臂"])]
                    let palm=saved.bones[try XCTUnwrap(rig.drawnLimbs["远臂"]?.last)]
                    let bind=try XCTUnwrap(anchor.layerTransform[other.id])
                    let current=try XCTUnwrap(pose.layerTransform[other.id])
                    let end=current.apply(pose.boneTail(palm)),joint=current.apply(pose.boneHead(palm))
                    XCTAssertLessThan(end.distance(to:bind.apply(anchor.boneTail(palm))),1e-4)
                    XCTAssertLessThan(joint.distance(to:bind.apply(anchor.boneHead(palm))),1e-4)
                    XCTAssertGreaterThanOrEqual(end.x-wrist.x,8-1e-4)
                    let paint=try XCTUnwrap(VectorPointPose(layer:other,pose:pose)).canvas
                    XCTAssertTrue(DirectorStage.palmTouchesFloor(paint,wrist:joint,tip:end,floorY:floor))
                }
                for part in ["近腿","远腿"] {
                    let foot=saved.bones[try XCTUnwrap(rig.drawnLimbs[part]?.last)]
                    let id=saved.layers[try XCTUnwrap(rig.joints[part])].id
                    let a=try XCTUnwrap(toeRest.layerTransform[id]).apply(toeRest.boneTail(foot))
                    let b=try XCTUnwrap(pose.layerTransform[id]).apply(pose.boneTail(foot))
                    XCTAssertLessThan(a.distance(to:b),1e-4)
                }
            }
        }
    }

    func testForwardCatchNeedsOrderedEvidenceAndFullShot() throws {
        let line="林舟失足向前扑倒，双手撑住地面，屈肘缓冲后重新站起。"
        XCTAssertTrue(DirectorBoard.forwardCatchRequested(line))
        for other in ["“"+line+"”","林舟差点向前扑倒，双手撑地起身","林舟向前扑倒，单手撑地起身",
                      "双手撑地起身再向前扑倒","林舟向前扑倒，双手撑地。后来他起身。"] {
            XCTAssertFalse(DirectorBoard.forwardCatchRequested(other))
        }
        typealias Catch=DirectorStage.ForwardCatch
        XCTAssertNil(Catch(0..<51))
        XCTAssertNil(Catch(0..<121))
        let shot=DirectorBoard.Shot(beat:"失足撑地",lens:"全景",moves:["前扑撑起"],end:[34],weight:3)
        for n in 52...120 {
            let cut=17..<(17+n)
            let clock=try XCTUnwrap(Catch(cut))
            XCTAssertTrue(clock.hold(near:false).contains(clock.absorbed))
            XCTAssertTrue(clock.hold(near:true).contains(clock.absorbed))
            XCTAssertEqual(clock.sample(Double(cut.lowerBound)).lean,0)
            XCTAssertEqual(clock.sample(Double(cut.upperBound-1)).drop,0,accuracy:1e-8)
            XCTAssertEqual(DirectorVisualReview.interactionFrames(shot,cut:cut),[clock.contact,clock.absorbed,clock.release])
            XCTAssertFalse(DirectorVisualReview.cutReferenceEligible(shot))
            for near in [false,true] {
                XCTAssertGreaterThan(DirectorStage.handPose(shot,actor:0,near:near,cut:cut,frame:clock.absorbed,holding:false).pressure,0.5)
            }
        }
    }

    func testDiveRequiresExplicitFlightAndKeepsContactOrder() throws {
        let line="林舟纵身向前扑去，双手先撑住地面，再重新站起。"
        XCTAssertTrue(DirectorBoard.forwardCatchRequested(line,dive:true))
        XCTAssertFalse(DirectorBoard.forwardCatchRequested(line))
        for other in ["林舟向前扑倒，双手撑地再起身。","林舟飞扑，单手撑地起身。","“"+line+"”",
                      "林舟差点腾空前扑，双手撑地起身。","林舟飞扑，双手撑地。后来他起身。"] {
            XCTAssertFalse(DirectorBoard.forwardCatchRequested(other,dive:true))
        }
        let shot=DirectorBoard.Shot(beat:"飞扑撑地",lens:"全景",moves:["腾空前扑"],end:[42],weight:3)
        XCTAssertNil(shot.catchClock(0..<63))
        XCTAssertNil(shot.catchClock(0..<121))
        for length in 64...120 {
            let cut=27..<(27+length)
            let clock=try XCTUnwrap(shot.catchClock(cut))
            XCTAssertTrue(clock.accepts(96) && clock.accepts(192))
            XCTAssertTrue(clock.accepts(-96) && clock.accepts(-192))
            XCTAssertFalse(clock.accepts(0) || clock.accepts(193) || clock.accepts(-95) || clock.accepts(-193))
            XCTAssertEqual(clock.progress(Double(clock.takeoff)),0)
            XCTAssertEqual(clock.progress(Double(clock.contact)),1)
            XCTAssertGreaterThan(clock.lift(Double(clock.apex)),0.3)
            XCTAssertEqual(clock.lift(Double(clock.contact-1)),0)
            XCTAssertGreaterThan(clock.tuck(Double(clock.contact),near:true).y,0)
            XCTAssertEqual(clock.tuck(Double(clock.feetDown-1),near:true),.zero)
            XCTAssertGreaterThan(clock.tuck(Double(clock.feetDown-1),near:false).y,0)
            XCTAssertEqual(clock.tuck(Double(clock.feetDown),near:false),.zero)
            XCTAssertLessThan(clock.feetDown,clock.absorbed)
            XCTAssertEqual(DirectorVisualReview.interactionFrames(shot,cut:cut),[clock.apex,clock.contact,clock.absorbed])
            XCTAssertFalse(DirectorVisualReview.cutReferenceEligible(shot))
        }
    }

    func testDiveDirectionFollowsLaunchAndActualBlocking() throws {
        let landing="，双手撑地后重新站起。"
        for verb in ["向左飞扑","纵身向左扑去","朝左前方飞扑","往左腾空扑去","飞扑向左","向左腾空前扑","向左纵身一扑"] {
            let line="林舟"+verb+landing
            XCTAssertTrue(DirectorBoard.forwardCatchRequested(line,dive:true,direction:-1))
            XCTAssertFalse(DirectorBoard.forwardCatchRequested(line,dive:true,direction:1))
        }
        for verb in ["向右飞扑","向左看，接着向前飞扑","镜头向左横移，林舟飞扑"] {
            XCTAssertTrue(DirectorBoard.forwardCatchRequested(verb+landing,dive:true,direction:1))
            XCTAssertFalse(DirectorBoard.forwardCatchRequested(verb+landing,dive:true,direction:-1))
        }
        for verb in ["差点向左飞扑","向左扑倒","向左飞扑又向右飞扑","向左飞扑向右","“向左飞扑”"] {
            XCTAssertFalse(DirectorBoard.forwardCatchRequested(verb+landing,dive:true))
        }
        let line="林舟向左飞扑"+landing
        var board=DirectorBoard(title:"前扑",setting:"站台",cast:[.init(name:"林舟",design:"蓝衣青年")],shots:[
            .init(beat:"林舟站好",lens:"全景",moves:["静候"],end:[34],weight:1),
            .init(beat:"林舟向左飞扑撑地起身",lens:"全景",moves:["腾空前扑"],end:[26],weight:3),
            .init(beat:"林舟站稳",lens:"全景",moves:["静候"],end:[26],weight:1)])
        try board.validateGestures(brief:line,seconds:6)
        let places=Array(repeating:"站台",count:3)
        let marks=try FilmSceneContinuity.plan(board,brief:line,places:places)
        let facing=DirectorStage.sprintFacings(board,staging:marks,places:places)
        for i in 0...2 { XCTAssertEqual(facing[i]?[0],-1) }
        board.shots[1].end=[42]
        board.shots[2].end=[42]
        XCTAssertThrowsError(try board.validateGestures(brief:line,seconds:6))
        try board.validateGestures(brief:"林舟向右飞扑"+landing,seconds:6)
    }

    func testCatchRhythmComesFromStoryAndSurvivesPacing() throws {
        typealias Timing=DirectorBoard.CatchPerformance
        let board=DirectorBoard(title:"试撑",setting:"站台",cast:[.init(name:"林舟",design:"蓝衣青年")],shots:[
            .init(beat:"站好",lens:"全景",moves:["静候"],end:[34],weight:1),
            .init(beat:"飞扑后立即起身",lens:"全景",moves:["腾空前扑"],end:[26],weight:4),
            .init(beat:"站稳",lens:"全景",moves:["静候"],end:[26],weight:1)])
        let source="林舟向左飞扑，双手撑地，停了一秒，撑到一半又落下，终于缓缓站起来。"
        let connected="林舟向左飞扑，双手撑地，停了一秒，然后慢慢站起来"
        XCTAssertEqual(FilmAgentStory.storyBeats(connected+"，随后向前走。"),[connected,"随后向前走"])
        XCTAssertEqual(FilmAgentStory.storyBeats("林舟向左飞扑，双手撑地。然后慢慢站起来。").count,2)
        XCTAssertEqual(FilmAgentStory.storyBeats("林舟站在门边，然后向左走，最后挥手。").count,3)
        let aligned=board.withCatchTiming(brief:"剧情成片："+connected+"。")
        XCTAssertEqual(aligned.shots[1].catchPerformance,Timing(rise:.slow,pause:24))
        let marked=board.withCatchTiming(brief:source)
        XCTAssertEqual(marked.shots[1].catchPerformance,Timing(rise:.retry,pause:24))
        XCTAssertEqual(marked,marked.withCatchTiming(brief:source))
        let saved=try JSONDecoder().decode(DirectorBoard.self,from:JSONEncoder().encode(marked))
        XCTAssertEqual(saved.shots[1].catchPerformance,marked.shots[1].catchPerformance)
        try saved.validateGestures(brief:source,seconds:8)
        XCTAssertThrowsError(try saved.validateGestures(brief:source,seconds:6))
        XCTAssertThrowsError(try saved.checked(brief:"林舟向左飞扑，双手撑地，立即站起来。"))
        let cut=saved.cuts(8)[1]
        let shot=saved.shots[1]
        let clock=try XCTUnwrap(shot.catchClock(cut))
        let attempt=try XCTUnwrap(clock.attempt)
        XCTAssertEqual(attempt-5-clock.absorbed,24)
        XCTAssertEqual(DirectorVisualReview.interactionFrames(shot,cut:cut),[attempt,attempt+6,clock.release-1])
        for near in [false,true] {
            XCTAssertTrue(clock.hold(near:near).contains(attempt+6))
            let light=DirectorStage.handPose(shot,actor:0,near:near,cut:cut,frame:attempt,holding:false)
            let heavy=DirectorStage.handPose(shot,actor:0,near:near,cut:cut,frame:attempt+6,holding:false)
            XCTAssertGreaterThan(heavy.pressure,light.pressure)
        }
        for (word,pause) in [("半秒",12),("一秒",24),("一秒半",36),("两秒",48)] {
            let brief="林舟向左飞扑，双掌撑地，停顿"+word+"，慢慢起身。"
            let row=board.withCatchTiming(brief:brief).shots[1]
            XCTAssertEqual(row.catchPerformance,Timing(rise:.slow,pause:pause))
            let minFrames=DirectorStage.ForwardCatch.minimumFrames(dive:true,performance:row.catchPerformance)
            XCTAssertNil(row.catchClock(0..<(minFrames-1)))
            for frames in minFrames...144 {
                let c=try XCTUnwrap(row.catchClock(17..<(17+frames)))
                XCTAssertEqual(c.pauseFrames,pause)
                XCTAssertLessThan(c.stand,c.cut.upperBound)
                XCTAssertEqual(c.sample(Double(c.stand)).lean,0,accuracy:1e-7)
            }
        }
        let quick=board.withCatchTiming(brief:"林舟缓缓向左飞扑，双手撑地，立刻起身。")
        XCTAssertEqual(quick.shots[1].catchPerformance,Timing(rise:.quick))
        XCTAssertEqual(quick.shots[1].catchClock(0..<120)?.pauseFrames,2)
        let ordinary=marked.withCatchTiming(brief:"林舟向左飞扑，双手撑地，起身后停了一秒。")
        XCTAssertNil(ordinary.shots[1].catchPerformance)
        XCTAssertFalse(DirectorBoard.forwardCatchRequested("林舟向左飞扑，双手撑地，停了三秒，缓缓站起身。",dive:true))
    }

    func testTwoKneeSupportUsesExplicitOrderAndClock() throws {
        typealias Catch=DirectorStage.ForwardCatch
        let action="林舟向左飞扑，双手撑地，随后双膝着地，停了一秒，然后缓缓站起来"
        XCTAssertEqual(FilmAgentStory.storyBeats(action+"，最后挥手。"),[action,"最后挥手"])
        let base=DirectorBoard(title:"落膝",setting:"站台",cast:[.init(name:"林舟",design:"蓝衣青年")],shots:[
            .init(beat:"站好",lens:"全景",moves:["静候"],end:[34],weight:1),
            .init(beat:"飞扑落膝",lens:"全景",moves:["腾空前扑"],end:[26],weight:4),
            .init(beat:"站稳",lens:"全景",moves:["静候"],end:[26],weight:1)])
        let brief="剧情成片："+action+"。"
        let board=base.withCatchTiming(brief:brief)
        let shot=board.shots[1]
        XCTAssertEqual(shot.catchPerformance,DirectorBoard.CatchPerformance(rise:.slow,pause:24,knees:true))
        let quick=base.withCatchTiming(brief:"林舟向左飞扑，双手撑地，双膝缓缓着地，立即站起来。")
        XCTAssertEqual(quick.shots[1].catchPerformance?.rise,.quick)
        try board.validateGestures(brief:brief,seconds:8)
        XCTAssertThrowsError(try board.validateGestures(brief:brief,seconds:6))
        let restored=try JSONDecoder().decode(DirectorBoard.self,from:JSONEncoder().encode(board))
        XCTAssertEqual(restored.shots[1],shot)
        for bad in ["双膝先着地，双掌撑地","双手撑地，单膝跪地","双掌撑地，双膝没有着地"] {
            XCTAssertFalse(DirectorBoard.forwardCatchRequested("向左飞扑，"+bad+"，起身。",dive:true))
        }
        for dive in [true,false] {
            for mode in [DirectorBoard.CatchPerformance.Rise.normal,.slow,.quick,.retry] {
                let timing=DirectorBoard.CatchPerformance(rise:mode,pause:48,knees:true)
                let minimum=Catch.minimumFrames(dive:dive,performance:timing)
                XCTAssertNil(Catch(0..<(minimum-1),dive:dive,performance:timing))
                for count in minimum...144 {
                    let clock=try XCTUnwrap(Catch(31..<(31+count),dive:dive,performance:timing))
                    let hold=try XCTUnwrap(clock.kneeHold)
                    XCTAssertEqual(clock.pauseFrames,48)
                    XCTAssertGreaterThan(hold.lowerBound,clock.feetDown)
                    XCTAssertLessThan(hold.upperBound+4,clock.release-1)
                    XCTAssertLessThan(clock.stand,clock.cut.upperBound)
                    XCTAssertEqual(clock.kneeLoad(Double(clock.contact)),0)
                    XCTAssertEqual(clock.kneeLoad(Double(clock.release)),0)
                    for f in hold {
                        let s=clock.sample(Double(f),kneeDrop:0.61)
                        XCTAssertEqual(s.shift,0.52,accuracy:1e-8)
                        XCTAssertEqual(s.drop,0.61,accuracy:1e-8)
                    }
                }
            }
        }
        let cut=board.cuts(8)[1]
        let clock=try XCTUnwrap(shot.catchClock(cut))
        let hold=try XCTUnwrap(clock.kneeHold)
        XCTAssertEqual(DirectorVisualReview.interactionFrames(shot,cut:cut),[clock.contact,hold.lowerBound,hold.upperBound])
    }

    func testKneeContactRequiresInkIndependentOfFoot() throws {
        let sole=DirectorPart("近腿",0,-120,"123456 M -9 -20 L 9 -20 L 9 0 L -9 0 Z")
        let knee=DirectorPart("近腿",0,-120,"123456 M 40 -18 L 60 -18 L 60 0 L 40 0 Z")
        let center=Vec2(50,-10),ankle=Vec2(0,-20)
        XCTAssertNil(DirectorStage.kneeContact(sole.art,knee:center,ankle:ankle,floor:0,height:100))
        XCTAssertNil(DirectorStage.kneeContact(sole.art,knee:Vec2(0,-10),ankle:ankle,floor:0,height:100))
        let anchor=try XCTUnwrap(DirectorStage.kneeContact(knee.art,knee:center,ankle:ankle,floor:0,height:100))
        XCTAssertNil(DirectorStage.kneeContact(knee.art,knee:center,ankle:ankle,floor:0,height:100,anchor:anchor+Vec2(20,0)))
    }

    func testForwardCatchGroundAndElbowReadback() throws {
        try checkForwardCatch(travel:0)
        try checkForwardCatch(travel:96)
        try checkForwardCatch(travel:192)
        try checkForwardCatch(travel:-96)
        try checkForwardCatch(travel:-192)
        try checkForwardCatch(travel:-144,performance:.init(rise:.retry,pause:24))
        try checkForwardCatch(travel:0,performance:.init(rise:.slow,pause:12))
        try checkForwardCatch(travel:144,performance:.init(rise:.quick))
        try checkForwardCatch(travel:0,performance:.init(rise:.slow,pause:12,knees:true))
        try checkForwardCatch(travel:-144,performance:.init(rise:.retry,pause:24,knees:true))
    }

    private func checkForwardCatch(travel:Double,performance:DirectorBoard.CatchPerformance? = nil) throws {
        let cut=12..<(performance==nil ? 84 : 132)
        let clock=try XCTUnwrap(DirectorStage.ForwardCatch(cut,dive:travel != 0,performance:performance))
        for valid in [false,true] {
            let parts=trialBiped(knee:10,toeY:0).map { part -> DirectorPart in
                if clock.kneeHold != nil,part.joint.hasSuffix("腿") {
                    let x=part.pivot.x
                    let outline="223344 M \(x-10) -120 L \(x+10) -120 L \(x+19) -82 L \(x+22) -70 L \(x+19) -60 L \(x+6) -20 L \(x+6) 0 L \(x-6) 0 L \(x-6) -20 L \(x-2) -70 Z"
                    let leg=DirectorPart(part.joint,x,-120,outline)
                    return leg.withLimb(.init(hinge:Vec2(x+10,-70),tip:Vec2(x,-20),end:Vec2(x,0)))
                }
                if part.joint=="远腿" {
                    let x=part.pivot.x
                    return part.withLimb(.init(hinge:Vec2(x+10,-70),tip:Vec2(x,-20),end:Vec2(x,0)))
                }
                if part.joint=="远臂" {
                    let arm=DirectorPart("远臂",25,-290,
                        "EEBB88 M 18 -290 L 32 -290 L 32 -195 L 32 -100 L 32 -75 L 18 -75 L 18 -100 L 18 -195 Z")
                    return arm.withLimb(.init(hinge:Vec2(25,-195),tip:Vec2(25,-100),end:Vec2(25,-75)))
                }
                guard part.joint=="近臂",valid else { return part }
                let arm=DirectorPart("近臂",-25,-290,
                    "EEBB88 M -32 -290 L -18 -290 L -18 -195 L -18 -100 L -18 -75 L -32 -75 L -32 -100 L -32 -195 Z")
                return arm.withLimb(.init(hinge:Vec2(-25,-195),tip:Vec2(-25,-100),end:Vec2(-25,-75)))
            }
            var film=Project()
            film.fps=24
            film.duration=6
            let rig=try DirectorStage.install(.drawing(parts),name:"甲",index:0,original:Project(),into:&film)
            film.canvasWidth=1920
            film.canvasHeight=1080
            let fc=film.frameClock
            let sign:Double=travel<0 ? -1 : 1
            for f in cut {
                let x=34+travel*clock.progress(Double(f))/19.2
                DirectorStage.act(rig,"静候",0,x,Double(f-cut.lowerBound)/Double(cut.count-1),fc.seconds(f),&film,
                                  sprintFacing:clock.dive ? sign : nil)
            }
            let original=film.layers[rig.base].anim
            if clock.dive {
                XCTAssertNil(try DirectorStage.stageForwardCatch(rig,clock:clock,travel:0,in:&film))
                XCTAssertEqual(original.x,film.layers[rig.base].anim.x)
            }
            let count=try DirectorStage.stageForwardCatch(rig,clock:clock,travel:travel,in:&film)
            if !valid {
                XCTAssertNil(count)
                XCTAssertEqual(original.x,film.layers[rig.base].anim.x)
                XCTAssertEqual(original.y,film.layers[rig.base].anim.y)
                continue
            }
            XCTAssertGreaterThan(try XCTUnwrap(count),cut.count)
            let saved=try ProjectFile.decode(JSONEncoder().encode(film))
            let start=Pose.unprojected(project:saved,time:fc.seconds(clock.contact))
            let stance=Pose.unprojected(project:saved,time:fc.seconds(cut.lowerBound))
            let floor=original.y.value(at:fc.seconds(cut.lowerBound))
            let contact=fc.seconds(clock.contact)
            let root=saved.layers[rig.base].anim
            let shadow=saved.layers[rig.shadow].anim
            let mark=34*19.2+travel
            XCTAssertEqual(root.scaleX.value(at:contact),sign,accuracy:1e-6)
            XCTAssertGreaterThan((root.x.value(at:contact)-mark)*sign,0)
            XCTAssertEqual(shadow.x.value(at:contact),(mark+root.x.value(at:contact))/2,accuracy:1e-5)
            for name in ["近臂","远臂"] {
                let chain=try XCTUnwrap(rig.drawnLimbs[name])
                let elbow=saved.bones[chain[1]]
                func flex(_ frame:Int) -> Double {
                    abs(elbow.restAngle+elbow.anim.rotation.value(at:fc.seconds(frame)))
                }
                XCTAssertGreaterThan(flex(clock.absorbed),max(flex(clock.contact),flex(clock.release-1))+4)
                if let f=clock.attempt {
                    XCTAssertGreaterThan(min(flex(f-5),flex(f+6)),flex(f)+2)
                    XCTAssertGreaterThan(flex(f),flex(clock.release-1)+1)
                }
            }
            var knees=[String:Vec2]()
            if let hold=clock.kneeHold {
                let tag="director:knee-support:\(hold.lowerBound):\(hold.upperBound):"
                XCTAssertTrue(saved.layers[rig.base].tags.contains(where:{ $0.hasPrefix(tag) }))
            }
            let times=try DirectorStage.drawnWalkSampleTimes(cut,in:saved,shutter:true)
            for t in times {
                let pose=Pose.unprojected(project:saved,time:t)
                for name in ["近臂","远臂","近腿","远腿"] {
                    if name.hasSuffix("臂") {
                        let hold=clock.hold(near:name=="近臂")
                        if t<fc.seconds(hold.lowerBound) || t>fc.seconds(hold.upperBound) { continue }
                    }
                    let layer=saved.layers[try XCTUnwrap(rig.joints[name])]
                    let tip=saved.bones[try XCTUnwrap(rig.drawnLimbs[name]?.last)]
                    let reference=name.hasSuffix("腿") ? stance : start
                    let a=try XCTUnwrap(reference.layerTransform[layer.id]).apply(reference.boneTail(tip))
                    let b=try XCTUnwrap(pose.layerTransform[layer.id]).apply(pose.boneTail(tip))
                    if name.hasSuffix("腿"),let hold=clock.kneeHold,
                       t>=fc.seconds(hold.lowerBound),t<=fc.seconds(hold.upperBound) {
                        let shin=saved.bones[try XCTUnwrap(rig.drawnLimbs[name]?[1])]
                        let m=try XCTUnwrap(pose.layerTransform[layer.id])
                        let joint=m.apply(pose.boneHead(shin))
                        let ink=try XCTUnwrap(VectorPointPose(layer:layer,pose:pose))
                        XCTAssertNotNil(DirectorStage.kneeContact(ink.canvas,knee:joint,ankle:m.apply(pose.boneTail(shin)),floor:floor,height:100))
                        if let first=knees[name] { XCTAssertLessThan(first.distance(to:joint),1e-4) }
                        else { knees[name]=joint }
                    }
                    if name.hasSuffix("腿"),clock.dive {
                        if t<=fc.seconds(clock.takeoff) { XCTAssertLessThan(a.distance(to:b),1e-4) }
                        if t>=fc.seconds(clock.feetDown) { XCTAssertLessThan((a+Vec2(travel,0)).distance(to:b),1e-4) }
                        if t>=fc.seconds(clock.apex),t<=fc.seconds(clock.contact) {
                            XCTAssertLessThan(b.y,floor-8)
                        }
                        XCTAssertLessThanOrEqual(b.y,floor+1e-4)
                    } else { XCTAssertLessThan(a.distance(to:b),1e-4) }
                }
                let head=saved.layers[try XCTUnwrap(rig.joints["头"])]
                let ink=try XCTUnwrap(VectorPointPose(layer:head,pose:pose))
                XCTAssertLessThan(ink.canvas.bounds.maxY,floor-5)
            }
        }
    }

    func testSprintWorldAnchorsAirtimeAndBraking() throws {
        typealias Clock=DirectorStage.SprintClock
        let cut=24..<73
        XCTAssertNil(Clock(action:"前行",cut:cut))
        XCTAssertNil(Clock(action:"奔跑",cut:0..<23))
        XCTAssertNil(Clock(action:"助跑起跳",cut:0..<41))
        let slow=try XCTUnwrap(Clock(action:"奔跑",cut:cut))
        let fast=try XCTUnwrap(Clock(action:"奔跑急停",cut:cut))
        XCTAssertLessThan(fast.brake,slow.brake)
        XCTAssertLessThan(fast.progress(0.05)-fast.progress(0),fast.progress(0.25)-fast.progress(0.20))
        XCTAssertGreaterThan(fast.sample(fast.witnesses[2],distance:300,depth:28,nearFirst:true).bodyRise,
                             slow.sample(slow.witnesses[2],distance:300,depth:28,nearFirst:true).bodyRise)
        for action in ["奔跑","奔跑急停","助跑起跳"] {
            let clock=try XCTUnwrap(Clock(action:action,cut:cut))
            XCTAssertTrue(clock.accepts(-300))
            XCTAssertFalse(clock.accepts(10))
            XCTAssertFalse(clock.accepts(1700))
            for nearFirst in [true,false] {
                for i in 0..<clock.steps {
                    let near=(i%2==0)==nearFirst
                    let center=Double(i)*clock.period
                    let x=300*clock.progress(center)
                    for f in [0.0,0.12,0.31] {
                        let time=center+f*clock.period
                        let pose=clock.sample(time,distance:300,depth:28,nearFirst:nearFirst)
                        let foot=near ? pose.near : pose.far
                        XCTAssertEqual(foot.lift,0,accuracy:1e-7)
                        XCTAssertEqual(300*clock.progress(time)+foot.offset,x,accuracy:1e-7)
                    }
                    let air=clock.sample(center+clock.period/2,distance:300,depth:28,nearFirst:nearFirst)
                    XCTAssertGreaterThan(min(air.near.lift,air.far.lift),0.01)
                }
                let rest=clock.sample(2,distance:300,depth:28,nearFirst:nearFirst)
                XCTAssertEqual(rest.bodyRise,0,accuracy:1e-7)
                XCTAssertEqual(rest.near.lift+rest.far.lift,0,accuracy:1e-7)
                XCTAssertEqual(rest.nearArm.shoulder,0,accuracy:1e-7)
            }
            if let jump=clock.leap {
                let t=clock.runEnd
                XCTAssertEqual(clock.progress(t)-clock.progress(t-0.01),clock.progress(t+0.01)-clock.progress(t),accuracy:1e-9)
                let apex=clock.sample(clock.origin+jump.apex,distance:300,depth:28,nearFirst:true)
                XCTAssertLessThan(apex.bodyRise,-40)
                XCTAssertGreaterThan(apex.near.lift,apex.far.lift)
                XCTAssertEqual(clock.progress(clock.finish),1)
            }
        }
    }

    func testSprintPlanAndSavedNativeTracks() throws {
        let brief="林舟向右奔跑，然后急停。"
        let board=DirectorBoard(title:"急停",setting:"站台",cast:[.init(name:"林舟",design:"蓝衣青年")],shots:[
            .init(beat:"林舟站好",lens:"全景",moves:["静候"],end:[34],weight:1),
            .init(beat:"林舟向右奔跑急停",lens:"全景",moves:["奔跑急停"],end:[49],weight:1),
            .init(beat:"林舟停稳",lens:"全景",moves:["静候"],end:[49],weight:1)])
        try board.validateGestures(brief:brief,seconds:6)
        XCTAssertThrowsError(try board.validateGestures(brief:brief,seconds:6,imported:[0]))
        let cut=board.cuts(6)[1]
        let clock=try XCTUnwrap(DirectorStage.SprintClock(action:"奔跑急停",cut:cut))
        let selected=try DirectorVisualReview.actingFrames(board.shots[1],cut:cut,index:1,repair:nil)
        XCTAssertEqual(selected,clock.witnesses.map { cut.lowerBound+Int(($0*24).rounded()) })
        for bound in [false,true] {
            let parts=bound ? trialBiped(knee:15,toeY:0) : DirectorFixture.drawing
            let film=try DirectorStage.compile(board,brief:brief,seconds:6,sources:[.drawing(parts)],
                                               original:Project(),includeScenery:false)
            let saved=try ProjectFile.decode(JSONEncoder().encode(film))
            let root=try XCTUnwrap(saved.layers.first(where:{ $0.parentID==nil && $0.name=="林舟" }))
            let expected=bound ? "shutter" : "fallback"
            XCTAssertTrue(root.tags.contains("director:sprint:2:奔跑急停:\(clock.steps):"+expected))
            XCTAssertFalse(root.tags.contains(where:{ $0.hasPrefix("director:drawn-foot-lock:2:") }))
            for frame in cut {
                let t=saved.frameClock.seconds(frame)
                let u=clock.progress(Double(frame-cut.lowerBound)/24)
                XCTAssertEqual(root.anim.x.value(at:t),(34+15*u)*19.2,accuracy:1e-5)
            }
        }
        let front=DirectorBoard.ActorView(actor:0,angle:.front)
        var turn=board
        turn.shots[2].actorView=front
        turn.shots[2].turnIntoView=true
        XCTAssertTrue(turn.turnsAfterSprint(2,actor:0))
        XCTAssertTrue(turn.needsSprintTurnFeet(0,view:front))
        let places=Array(repeating:"站台",count:3)
        var reverse=turn
        reverse.shots[1].end=[19]
        reverse.shots[2].end=[19]
        let left=try FilmSceneContinuity.plan(reverse,brief:"林舟向左奔跑急停后转身",places:places)
        let facing=DirectorStage.sprintFacings(reverse,staging:left,places:places)
        for shot in 0...2 { XCTAssertEqual(facing[shot]?[0],-1) }
        XCTAssertNil(DirectorStage.sprintFacings(reverse,staging:left,places:["庭院","站台","站台"])[0])
        let marks=try FilmSceneContinuity.plan(turn,brief:brief,places:places)
        try turn.validateAngleStaging(cuts:turn.cuts(6),staging:marks,places:places)
        turn.shots[2].moves=["前行"]
        XCTAssertFalse(turn.turnsAfterSprint(2,actor:0))
        XCTAssertThrowsError(try turn.validateAngleStaging(cuts:turn.cuts(6),staging:marks,places:places))
    }

    func testTravellingLeapKeepsToeTargetsOnBothSidesOfFlight() throws {
        let parts=trialBiped(knee:15,toeY:0)
        let cut=12..<61
        let flight=try XCTUnwrap(DirectorStage.LeapEnvelope(2))
        for travel in [-192.0,0,192.0] {
            var film=Project()
            film.fps=24
            film.duration=3
            let rig=try DirectorStage.install(.drawing(parts),name:"甲",index:0,original:Project(),into:&film)
            let clock=film.frameClock, first=clock.seconds(cut.lowerBound)
            for frame in cut {
                let u=Double(frame-cut.lowerBound)/48
                DirectorStage.act(rig,"扑跃",0,50+u*travel/19.2,u,clock.seconds(frame),&film,travel:travel)
            }
            let before=film.layers[rig.base].anim.x
            XCTAssertNil(try DirectorStage.lockDrawnCrouch(rig,cut:cut,in:&film,leap:true,travel:travel+1))
            XCTAssertEqual(before,film.layers[rig.base].anim.x)
            let n=try XCTUnwrap(DirectorStage.lockDrawnCrouch(rig,cut:cut,in:&film,leap:true,travel:travel))
            XCTAssertGreaterThan(n,cut.count)
            let saved=try ProjectFile.decode(JSONEncoder().encode(film))
            let rest=Pose(project:saved,time:first)
            for name in ["近腿","远腿"] {
                let layer=saved.layers[try XCTUnwrap(rig.joints[name])]
                let foot=saved.bones[try XCTUnwrap(rig.drawnLimbs[name]?.last)]
                let origin=try XCTUnwrap(rest.layerTransform[layer.id]).apply(rest.boneTail(foot))
                for t in try DirectorStage.drawnWalkSampleTimes(cut,in:saved,shutter:true) {
                    let local=t-first
                    let pose=Pose(project:saved,time:t)
                    let toe=try XCTUnwrap(pose.layerTransform[layer.id]).apply(pose.boneTail(foot))
                    let dx=travel*flight.progress(local)
                    XCTAssertEqual(toe.x,origin.x+dx,accuracy:0.0001)
                    XCTAssertEqual(saved.layers[rig.shadow].anim.x.value(at:t),960+dx,accuracy:0.0001)
                    if local<=flight.launch || local>=flight.landing {
                        XCTAssertEqual(toe.y,origin.y,accuracy:0.0001)
                    } else if abs(local-flight.apex)<0.025 {
                        XCTAssertLessThan(toe.y,origin.y-flight.sample(local).height-5)
                    }
                }
            }
        }
    }

    func testLeapBoardBakesTravelOnlyWithValidatedToeChains() throws {
        let board=DirectorBoard(title:"越过水坑",setting:"庭院",cast:[.init(name:"林舟",design:"蓝衣青年")],shots:[
            .init(beat:"林舟站在水坑旁",lens:"全景",moves:["静候"],end:[34],weight:1),
            .init(beat:"林舟向右跳过水坑",lens:"全景",moves:["扑跃"],end:[44],weight:1),
            .init(beat:"林舟落稳",lens:"全景",moves:["静候"],end:[44],weight:1)])
        let cut=board.cuts(6)[1]
        let flight=try XCTUnwrap(DirectorStage.LeapEnvelope(Double(cut.count-1)/24))
        for bound in [true,false] {
            let parts=bound ? trialBiped(knee:15,toeY:0) : DirectorFixture.drawing
            let film=try DirectorStage.compile(board,brief:"林舟站在水坑旁，向右跳过水坑，落稳。",seconds:6,
                                               sources:[.drawing(parts)],original:Project(),includeScenery:false)
            let root=try XCTUnwrap(film.layers.first(where:{ $0.parentID==nil && $0.name=="林舟" }))
            let prefix="director:ballistic-leap:2:"
            let tag=try XCTUnwrap(root.tags.first(where:{ $0.hasPrefix(prefix) }))
            if !bound {
                XCTAssertEqual(tag,prefix+"unavailable")
                continue
            }
            XCTAssertGreaterThan(try XCTUnwrap(Int(tag.dropFirst(prefix.count))),cut.count)
            let t=film.frameClock.seconds(cut.lowerBound)
            XCTAssertEqual(root.anim.x.value(at:t+flight.loaded),34*19.2,accuracy:1e-5)
            XCTAssertEqual(root.anim.x.value(at:t+flight.apex),39*19.2,accuracy:1e-5)
            XCTAssertEqual(root.anim.x.value(at:t+flight.absorbed),44*19.2,accuracy:1e-5)
            let arm=try XCTUnwrap(film.layers.first(where:{ $0.parentID==root.id && $0.name.hasSuffix("近臂") }))
            XCTAssertGreaterThan(arm.anim.rotation.value(at:t+flight.loaded),0)
            XCTAssertLessThan(arm.anim.rotation.value(at:t+flight.apex),0)
        }
    }

    func testLeapReviewUsesMotionClockInsteadOfCutQuartiles() throws {
        let shot=DirectorBoard.Shot(beat:"甲跃过水坑",lens:"全景",moves:["扑跃"],end:[44],weight:2)
        let cut=24..<169
        let flight=try XCTUnwrap(DirectorStage.LeapEnvelope(6))
        let expected=[flight.loaded,flight.apex,flight.absorbed].map { 24+Int(($0*24).rounded()) }
        XCTAssertEqual(try DirectorVisualReview.actingFrames(shot,cut:cut,index:0,repair:nil),expected)
        XCTAssertFalse(DirectorVisualReview.cutReferenceEligible(shot))
        XCTAssertNil(DirectorVisualReview.interactionFrames(shot,cut:0..<14))
        XCTAssertEqual(flight.sample(1).compression,0)
        XCTAssertEqual(flight.sample(5).compression,0)
        XCTAssertGreaterThan(flight.tuck(flight.apex,near:true,depth:30),flight.tuck(flight.apex,near:false,depth:30))
        for near in [false,true] {
            XCTAssertLessThan(flight.swing(flight.loaded,near:near).shoulder,0)
            XCTAssertGreaterThan(flight.swing(flight.apex,near:near).shoulder,0)
            XCTAssertEqual(flight.swing(6,near:near).elbow,0,accuracy:1e-7)
        }
    }

    func testNamedPairWalkKeepsGaitAcrossCutAndDetectsShift() throws {
        let parts = trialBiped(knee:15,toeY:0)
        XCTAssertThrowsError(try DirectorBoard.requirePairLegs(trialBiped(knee:15)))
        try DirectorBoard.requirePairLegs(parts)
        for d in [-1,1] {
            let direction = d == 1 ? "向右" : "向左"
            let first = "林舟和阿宁一起\(direction)侧身走"
            let second = "双人行走接切，两人继续\(direction)侧身走"
            let brief = "剧情成片：\(first)。\(second)。两人停步。"
            let start = d == 1 ? [24,54] : [46,76]
            let mid = start.map { $0+5*d }, last = start.map { $0+10*d }
            let board = DirectorBoard(title:"同行",setting:"站台",
                cast:[.init(name:"林舟",design:"蓝衣"),.init(name:"阿宁",design:"红衣")],
                shots:[.init(beat:first,lens:"全景",moves:["前行","前行"],end:mid,weight:1),
                       .init(beat:second,lens:"双人",moves:["前行","前行"],end:last,weight:1),
                       .init(beat:"两人停步",lens:"全景",moves:["静候","静候"],end:last,weight:1)])
            let runs = try board.validateContinuousWalk(brief:brief,seconds:9)
            XCTAssertEqual(runs.map(\.actor),[0,1])
            XCTAssertEqual(runs.map(\.alternateCadence),[false,true])
            XCTAssertEqual(runs.map(\.firstX),start.map { Double($0)*19.2 })
            let plain = brief.replacingOccurrences(of:"双人行走接切，",with:"")
            let inferred = try board.validateContinuousWalk(brief:plain,seconds:9)
            XCTAssertEqual(inferred.map(\.travel),runs.map(\.travel))
            XCTAssertEqual(inferred.map(\.times),runs.map(\.times))
            XCTAssertThrowsError(try board.validateContinuousWalk(brief:brief,seconds:9,imported:[1]))
            let reverse = d == 1 ? "向左" : "向右"
            for bad in ["两人继续\(reverse)侧身走","“两人继续\(direction)侧身走”","阿宁继续\(direction)侧身走"] {
                let changed = brief.replacingOccurrences(of:"两人继续\(direction)侧身走",with:bad)
                XCTAssertThrowsError(try board.validateContinuousWalk(brief:changed,seconds:9))
            }
            let film = try DirectorStage.compile(board,brief:brief,seconds:9,
                sources:[.drawing(parts),.drawing(parts.map { $0.lookingLeft() })],
                original:Project(),includeScenery:false)
            var reopened = try ProjectFile.decode(JSONEncoder().encode(film))
            let notes = try DirectorStage.pairedWalkNotes(board,brief:brief,seconds:9,in:reopened)
            XCTAssertEqual(notes.count,1)
            let seam = board.cuts(9)[1].lowerBound
            let clock = reopened.frameClock
            for (i,role) in board.cast.enumerated() {
                let root = try XCTUnwrap(reopened.layers.first { $0.name == role.name && $0.parentID == nil })
                let move = root.anim.x.value(at:clock.seconds(seam+1))-root.anim.x.value(at:clock.seconds(seam-1))
                XCTAssertGreaterThan(move*Double(d),0)
                for f in [seam,board.cuts(9)[2].lowerBound] {
                    XCTAssertEqual(root.anim.scaleX.value(at:clock.seconds(f)),Double(i == 0 ? d : -d),accuracy:1e-6)
                }
            }
            let leg = try XCTUnwrap(reopened.layers.first { $0.name == "阿宁 · 近腿" })
            let foot = try XCTUnwrap(reopened.bones.firstIndex { $0.id == leg.boundBoneIDs.last })
            let t = clock.seconds(seam)
            let angle = reopened.bones[foot].anim.rotation.value(at:t)
            reopened.bones[foot].anim.rotation.setKey(time:t,value:angle+8,easing:.linear)
            XCTAssertThrowsError(try DirectorStage.pairedWalkNotes(board,brief:brief,seconds:9,in:reopened))
        }
    }

    func testPlainDuetWalkNeedsAnUnambiguousContinuation() throws {
        let first = "林舟和阿宁并肩向右走"
        let next = "两人继续向右走"
        let original = [first,next,next,"两人停下"]
        let directed = FilmWalkMatch.continuityBeats(original)
        XCTAssertEqual(directed,[first,"双人行走接切，"+next,"双人行走接切，"+next,"两人停下"])
        XCTAssertEqual(FilmWalkMatch.continuityBeats(directed),directed)
        XCTAssertTrue(FilmWalkMatch.requestsPair("剧情成片："+original.joined(separator:"。")))
        for ambiguous in [[first,"两人向右走"],[first,"两人继续向左走"],[first,"【桥边】"+next],
                          [first,"“"+next+"”"],["林舟和阿宁没有一起向右走",next],
                          ["甲和乙和丙一起向右走",next],[first,next,next,next,next]] {
            XCTAssertEqual(FilmWalkMatch.continuityBeats(ambiguous),ambiguous)
        }
    }

    func testWalkingExchangeUsesStoryRolesAndFinalClock() throws {
        let first = "林舟和阿宁并肩向右走，林舟轻轻点头"
        let second = "两人继续向右走，阿宁摇头回应"
        let brief = "剧情成片：\(first)。\(second)。两人停下。"
        let plain = "剧情成片：林舟和阿宁并肩向右走。两人继续向右走。两人停下。"
        var board = DirectorBoard(title:"同行",setting:"站台",
            cast:[.init(name:"林舟",design:"蓝衣"),.init(name:"阿宁",design:"红衣")],
            shots:[.init(beat:first,lens:"全景",moves:["前行","前行"],end:[29,59],weight:1),
                   .init(beat:second,lens:"双人",moves:["前行","前行"],end:[34,64],weight:1),
                   .init(beat:"停下",lens:"全景",moves:["静候","静候"],end:[34,64],weight:1)])
        XCTAssertTrue(FilmWalkMatch.requestsPair(brief))
        let novel = try DirectorNovelAdaptation.Source(brief.replacingOccurrences(of:"剧情成片",with:"小说成片"))
        XCTAssertThrowsError(try novel.apply(.init(edits:[.init(event:1,operation:.split,clause:1)])))
        XCTAssertThrowsError(try novel.apply(.init(edits:[.init(event:1,operation:.mergeNext,clause:nil)])))
        let automatic = try XCTUnwrap(FilmWalkMatch.exchanges(board,brief:brief,seconds:9).first)
        XCTAssertEqual(automatic.signal.strength,55)
        XCTAssertEqual(automatic.reply.start,board.cuts(9)[1].lowerBound+4)
        for bad in ["林舟摇头回应","阿远摇头回应","阿宁没有摇头回应","“阿宁摇头回应”"] {
            let changed = brief.replacingOccurrences(of:"阿宁摇头回应",with:bad)
            XCTAssertFalse(FilmWalkMatch.requestsPair(changed))
        }
        let swapped = brief.replacingOccurrences(of:"林舟轻轻点头",with:"阿宁摇头")
            .replacingOccurrences(of:"阿宁摇头回应",with:"林舟点头回应")
        let other = try XCTUnwrap(FilmWalkMatch.exchanges(board,brief:swapped,seconds:9).first)
        XCTAssertEqual(other.signal.actor,1)
        XCTAssertEqual(other.reply.actor,0)
        board.shots[1].walkExchange = .init(delay:9)
        XCTAssertThrowsError(try board.validateContinuousWalk(brief:brief,seconds:9))
        board.shots[1].walkExchange = .init(delay:6,strength:80,replyStrength:75)
        XCTAssertThrowsError(try board.validateContinuousWalk(brief:plain,seconds:9))
        board.lockedShotFrames = [51,69,96]
        let copy = try JSONDecoder().decode(DirectorBoard.self,from:JSONEncoder().encode(board))
        XCTAssertEqual(copy.shots[1].walkExchange,board.shots[1].walkExchange)
        let cue = try XCTUnwrap(FilmWalkMatch.exchanges(copy,brief:brief,seconds:9).first)
        XCTAssertEqual(cue.signal.actor,0)
        XCTAssertEqual(cue.signal.offset(51).rotation,10.4,accuracy:1e-8)
        XCTAssertEqual(cue.reply.start,57)
        XCTAssertEqual(cue.reply.offset(57).x,0)
        let review = cue.frames(in:51..<120,voice:80)
        XCTAssertEqual(review.count,3)
        XCTAssertTrue(review.contains(80))
        XCTAssertTrue(review.contains(where:{ abs(cue.reply.offset($0).x) > 5 }))

        let art = trialBiped(knee:15,toeY:0)
        var film = try DirectorStage.compile(copy,brief:brief,seconds:9,
            sources:[.drawing(art),.drawing(art.map { $0.lookingLeft() })],
            original:Project(),includeScenery:false)
        let mouth = VectorShape(fillHex:"#CC8899",commands:Shapes.ellipse(center:Vec2(-10,-312),rx:6,ry:2))
        _ = try FilmAgentStory.prepareSpeaker("阿宁",drawnMouths:Array(repeating:[mouth],count:4),
                                              actorIndex:1,in:&film)
        var reopened = try ProjectFile.decode(JSONEncoder().encode(film))
        let notes = try DirectorStage.pairedWalkNotes(copy,brief:brief,seconds:9,in:reopened)
        XCTAssertTrue(notes.contains(where:{ $0.contains("阿宁摇头 F57") }))
        let face = try XCTUnwrap(reopened.layers.firstIndex { $0.name == "阿宁 · 面部" })
        let t = reopened.frameClock.seconds(63)
        XCTAssertEqual(reopened.layers[face].anim.x.value(at:t),4.875,accuracy:1e-6)
        reopened.layers[face].anim.x.setKey(time:t,value:0,easing:.linear)
        XCTAssertThrowsError(try DirectorStage.pairedWalkNotes(copy,brief:brief,seconds:9,in:reopened))
    }

    func testPairGapCanDipBetweenValidMarks() throws {
        let gap = 18*19.2
        let left = FilmWalkMatch.Run(actor:0,shots:0...1,times:[0,48,96],travel:[0,100,200],
                                     tangents:[0,2,0],firstX:400,direction:1,alternateCadence:false)
        let right = FilmWalkMatch.Run(actor:1,shots:0...1,times:[0,48,96],travel:[0,100,400],
                                      tangents:[0,3,0],firstX:400+gap,direction:1,alternateCadence:true)
        let actual = try XCTUnwrap(FilmWalkMatch.minimumGap(left,right))
        XCTAssertEqual(actual,gap-48*4/27,accuracy:1e-8)
        XCTAssertLessThan(actual,gap)
    }

    func testTravelOnlyWalkDecodingClockAndReview() throws {
        typealias P = DirectorBoard.OriginalPerformance
        let raw = Data(#"{"actor":0,"travel":-3}"#.utf8)
        var walk = try JSONDecoder().decode(P.self,from:raw)
        XCTAssertTrue(walk.valid && walk.automaticWalk)
        XCTAssertEqual(walk.curves,[])
        XCTAssertThrowsError(try walk.validateTiming(0..<20))
        XCTAssertThrowsError(try walk.validateTiming(0..<241))
        XCTAssertThrowsError(try JSONDecoder().decode(P.self,from:Data(#"{"actor":0,"travel":2,"curves":false}"#.utf8)))
        walk.stride = .init(start:10,plant:40,resume:60,end:90)
        walk.curves = [standingCurve]
        let cut = 48..<149
        try walk.validateTiming(cut)
        let window = try walk.strideFrames(cut)
        XCTAssertEqual(window.progress(50.5),0)
        XCTAssertEqual(window.progress(91.25),0.5)
        XCTAssertEqual(window.progress(123),0.75,accuracy:1e-8)
        XCTAssertEqual(window.progress(139),1)
        XCTAssertEqual(try DirectorVisualReview.reviewFrames(cut,performances:[walk]),[73,98,123])
        XCTAssertEqual(try walk.revised(.armsSofter).stride,walk.stride)
        XCTAssertThrowsError(try walk.revised(.earlier))
        XCTAssertEqual(try JSONDecoder().decode(P.self,from:JSONEncoder().encode(walk)),walk)
        walk.stride = .init(start:10,plant:40,resume:41,end:90)
        XCTAssertThrowsError(try walk.validateTiming(cut))
        walk.stride = .init(start:10,plant:70,resume:60,end:90)
        XCTAssertFalse(walk.valid)
        let manual = try XCTUnwrap(walkingBoard().shots[0].originalPerformance?.first)
        XCTAssertFalse(manual.automaticWalk)
        walk.stride = nil
        walk.steps = manual.steps
        XCTAssertFalse(walk.valid)
        walk.steps = nil
        walk.body = manual.body
        walk.travel = 2
        XCTAssertFalse(walk.valid)
        walk.steps = manual.steps
        XCTAssertTrue(walk.valid)
        walk.stride = .init(start:0,plant:50,resume:50,end:100)
        XCTAssertFalse(walk.valid)
    }

    func testAutomaticWalkHoldsBothFeetAndRecoversAuthoredHeadOnReopen() throws {
        typealias P = DirectorBoard.OriginalPerformance
        let head = P.Curve(joint:.head,keys:[.init(at:0,degrees:0),.init(at:50,degrees:8),.init(at:100,degrees:0)])
        for travel in [-2,2] {
            var board = walkingBoard()
            var walk = P(travel:travel,actor:0,curves:[head])
            walk.stride = .init(start:10,plant:40,resume:60,end:90)
            board.shots[0].originalPerformance = [walk]
            for i in board.shots.indices { board.shots[i].end = [34+travel] }
            board.lockedShotFrames = [101,43,48]
            let clock = board.cuts(8)
            XCTAssertTrue(board.omitUnusablePerformances(brief:stroll,cuts:clock).isEmpty)
            let parts = trialBiped(knee:15)
            let trial = DirectorStage.SupportTrial(cuts:clock,brief:stroll)
            try board.requirePerformanceArt(0,parts:parts,trial:trial)
            let lostLeg = board.omittingUnsupportedPerformances(actor:0,parts:DirectorFixture.drawing,trial:trial)
            XCTAssertEqual(lostLeg.curves,[1])
            XCTAssertEqual(lostLeg.board.shots[0].end,[34+travel])
            let film = try DirectorStage.compile(board,brief:stroll,seconds:8,sources:[.drawing(parts)],
                                                 original:Project(),includeScenery:false)
            var reopened = try ProjectFile.decode(JSONEncoder().encode(film))
            let notes = try DirectorStage.strideNotes(board,seconds:8,in:reopened)
            XCTAssertTrue(notes.first?.contains("停顿 20 帧") == true)
            let root = try XCTUnwrap(reopened.layers.first { $0.name == "林舟" })
            let t = reopened.frameClock.seconds(50)
            XCTAssertEqual(root.anim.x.value(at:t),(34+Double(travel)/2)*19.2,accuracy:1e-5)
            let face = try XCTUnwrap(reopened.layers.first { $0.name == "林舟 · 头" })
            XCTAssertEqual(face.anim.rotation.value(at:t),8,accuracy:1e-5)
            let layer = try XCTUnwrap(reopened.layers.first { $0.name == "林舟 · 近腿" })
            let foot = try XCTUnwrap(reopened.bones.firstIndex { $0.id == layer.boundBoneIDs.last })
            let angle = reopened.bones[foot].anim.rotation.value(at:t)
            reopened.bones[foot].anim.rotation.setKey(time:t,value:angle+8,easing:.linear)
            XCTAssertThrowsError(try DirectorStage.strideNotes(board,seconds:8,in:reopened))
        }
    }

    func testSupportTrialUsesActualCutAndPreservesIndependentHeadCurve() throws {
        typealias P = DirectorBoard.OriginalPerformance
        let head = P.Curve(joint:.head,keys:[.init(at:0,degrees:0),.init(at:50,degrees:8),.init(at:100,degrees:0)])
        let keys:[P.BodyKey] = [.init(at:0,x:0,y:0,lean:0),.init(at:50,x:0,y:-4,lean:0),.init(at:100,x:0,y:0,lean:0)]
        var motion = P(body:keys,actor:0,curves:[head])
        var board = performingBoard()
        board.shots[1].originalPerformance = [motion]
        let clock = cuts([12,97,36,36,36,36])
        let trial = DirectorStage.SupportTrial(cuts:clock,brief:"抬头")
        let straight = trialBiped(knee:0), bent = trialBiped(knee:15)
        XCTAssertTrue(board.performanceArtInstruction(0).contains("body rises 4 px"))
        XCTAssertFalse(board.performanceArtInstruction(1).contains("body rises"))
        XCTAssertNoThrow(try board.requirePerformanceArt(0,parts:straight))
        XCTAssertThrowsError(try board.requirePerformanceArt(0,parts:straight,trial:trial)) { error in
            XCTAssertTrue((error as? DirectionFailure)?.message.contains("镜头 2") == true)
        }
        XCTAssertNoThrow(try board.requirePerformanceArt(0,parts:bent,trial:trial))
        let fallback = board.omittingUnsupportedPerformances(actor:0,parts:straight,trial:trial)
        XCTAssertEqual(fallback.curves,[2])
        let kept = try XCTUnwrap(fallback.board.shots[1].originalPerformance?.first)
        XCTAssertNil(kept.body)
        XCTAssertEqual(kept.curves,[head])
        motion.allowPelvisFit = true
        board.shots[1].originalPerformance = [motion]
        XCTAssertNoThrow(try board.requirePerformanceArt(0,parts:straight,trial:trial))
        let locked = DirectorStage.SupportTrial(cuts:clock,brief:"精确抬高4像素")
        XCTAssertThrowsError(try board.requirePerformanceArt(0,parts:straight,trial:locked))
        XCTAssertTrue(board.omittingUnsupportedPerformances(actor:0,parts:straight,trial:trial).curves.isEmpty)
    }

    func testSupportTrialChecksSwingBetweenNeutralEndpoints() throws {
        typealias P = DirectorBoard.OriginalPerformance
        var board = walkingBoard()
        let trial = DirectorStage.SupportTrial(cuts:cuts([121,48,48]),brief:stroll)
        let straight = trialBiped(knee:0)
        XCTAssertNoThrow(try board.requirePerformanceArt(0,parts:straight,trial:trial))
        var walk = try XCTUnwrap(board.shots[0].originalPerformance?.first)
        walk.body = [P.BodyKey(at:0,x:0,y:0,lean:0),.init(at:50,x:19,y:0,lean:0),.init(at:100,x:38,y:0,lean:0)]
        board.shots[0].originalPerformance = [walk]
        XCTAssertThrowsError(try board.requirePerformanceArt(0,parts:straight,trial:trial))
        let fallback = board.omittingUnsupportedPerformances(actor:0,parts:straight,trial:trial)
        XCTAssertEqual(fallback.curves,[1])
        XCTAssertNil(fallback.board.shots[0].originalPerformance)
        XCTAssertEqual(fallback.board.shots[0].end,[36])
        XCTAssertEqual(fallback.board.shots[0].moves,["前行"])
    }

    func testRecallAndActionCutKeepIndependentActing() throws {
        let recalled = "剧情成片：【车站】甲欲言又止。【车厢】乙在看窗外。切回【车站】甲低头。"
        let matched = "剧情成片：甲欲言又止。甲挥手。动作接切，甲继续挥手。"
        let motion = DirectorBoard.OriginalPerformance(actor:0,curves:[standingCurve])
        var shot = DirectorBoard.Shot(beat:"甲犹豫",lens:"全景",moves:["表情"],end:[34],weight:1)
        shot.originalPerformance = [motion]
        var board = DirectorBoard(title:"送别",setting:"车站",cast:[.init(name:"甲",design:"蓝衣旅客")],
                                  shots:[shot,shot,shot])
        let ranges = cuts([72,72,72])
        XCTAssertEqual(FilmSceneContinuity.recalledShots(recalled),Set([2]))
        XCTAssertEqual(FilmActionMatch.reservedShots(matched),Set([1,2]))
        XCTAssertEqual(board.omitUnusablePerformances(brief:recalled,cuts:ranges),[3])
        XCTAssertEqual(board.shots[0].originalPerformance,[motion])
        XCTAssertEqual(board.shots[1].originalPerformance,[motion])
        board.shots[2].moves = ["点头"]
        _ = try board.checked(brief:recalled)
        let staging = try FilmSceneContinuity.plan(board,brief:recalled,places:["车站","车厢","车站"])
        XCTAssertEqual(FilmSceneContinuity.cameraLocks(staging),Set([0,2]))
        board.shots = [shot,shot,shot]
        XCTAssertEqual(board.omitUnusablePerformances(brief:matched,cuts:ranges),[2,3])
        board.shots[1].moves = ["挥手"]
        board.shots[2].moves = ["挥手"]
        _ = try board.checked(brief:matched)
        XCTAssertEqual(board.shots[0].originalPerformance,[motion])
        XCTAssertTrue(FilmActionMatch.reservedShots("剧情成片：甲低头。乙点头。甲挥手。").isEmpty)
    }

    func testListenerFollowsAuthoredPartnerWithoutLosingTheCurve() throws {
        var board = performingBoard()
        board.shots[1].end = board.shots[0].end
        board.shots[1].listenerReaction = .init(actor:1,toward:0)
        try board.validateGestures(brief:"测试场地",seconds:12)
        let ranges = cuts(Array(repeating:101,count:board.shots.count))
        XCTAssertTrue(board.omitUnusablePerformances(brief:"测试场地",cuts:ranges).isEmpty)
        XCTAssertEqual(board.shots[1].originalPerformance?.first?.curves,[standingCurve])
        let shot = board.shots[1], cut = ranges[1]
        let reaction = try XCTUnwrap(shot.reactionWindow(cut))
        XCTAssertEqual(shot.partnerAccent(cut),151)
        XCTAssertGreaterThan(reaction.start,151)
        XCTAssertEqual(reaction.tilt(reaction.hold),12,accuracy:0.001)
        let frames = try DirectorVisualReview.actingFrames(shot,cut:cut,index:1,repair:nil)
        XCTAssertEqual(frames,[151,reaction.hold,reaction.end])
        let plan = try DirectorVisualReview.samplingPlan(shots:board.shots,cuts:ranges)
        XCTAssertEqual(plan[1].frames,frames)
        XCTAssertNil(plan[1].reference)
        XCTAssertNil(plan[1].reserved)
        let saved = Project.ProductionSource.Shot(marker:UUID(),frames:cut,source:[],canReframe:false,actingFrames:frames)
        var restored = try JSONDecoder().decode(Project.ProductionSource.Shot.self,from:JSONEncoder().encode(saved))
        XCTAssertEqual(restored.reviewLandmarks,frames)
        restored.actingFrames = [cut.upperBound]
        XCTAssertTrue(restored.reviewLandmarks.isEmpty)
        restored.actingFrames = nil
        XCTAssertTrue(restored.reviewLandmarks.isEmpty)
    }

    func testReactionWindowEnforcesFinalFrameGapsAndRejectsConflicts() throws {
        typealias Cue = DirectorBoard.Shot.ListenerReaction
        var shot = DirectorBoard.Shot(beat:"甲点头，乙迟疑",lens:"双人",moves:["点头","表情"],end:[19,84],weight:1)
        shot.gestureTiming = [.init(actor:0,start:0,end:55)]
        shot.listenerReaction = .init(actor:1,toward:0)
        let cut = 42..<143
        let auto = try XCTUnwrap(shot.reactionWindow(cut))
        XCTAssertGreaterThan(auto.start,try XCTUnwrap(shot.partnerAccent(cut)))
        XCTAssertNil(shot.reactionWindow(0..<23))
        shot.listenerReaction?.timing = .init(start:30,peak:40,release:45,end:55,strength:40)
        XCTAssertNil(shot.reactionWindow(0..<24))
        let explicit = try XCTUnwrap(shot.reactionWindow(cut))
        XCTAssertEqual([explicit.start,explicit.peak,explicit.release,explicit.end],[72,82,87,97])
        XCTAssertEqual(explicit.tilt(82),4.8,accuracy:0.001)
        XCTAssertEqual(explicit.tilt(97),0)
        XCTAssertFalse(Cue.Timing(start:30,peak:29,release:60,end:80).valid)
        XCTAssertFalse(Cue.Timing(start:10,peak:40,release:60,end:80,strength:101).valid)
        let quiet = try JSONDecoder().decode(Cue.self,from:Data(#"{"actor":1,"toward":0}"#.utf8))
        XCTAssertNil(quiet.timing)
        var board = performingBoard()
        board.shots[1].listenerReaction = .init(actor:0,toward:1)
        XCTAssertThrowsError(try board.checked(brief:"测试场地"))
    }

    func testMissingWristDoesNotEraseHeadMotion() throws {
        typealias Motion = DirectorBoard.OriginalPerformance
        var board = performingBoard()
        let head = Motion.Curve(joint:.head,keys:[.init(at:0,degrees:0),.init(at:45,degrees:16),.init(at:100,degrees:0)])
        let wrist = Motion.Curve(joint:.nearWrist,keys:head.keys)
        board.shots[1].originalPerformance = [.init(actor:0,curves:[head,wrist])]
        let result = board.omittingUnsupportedPerformances(actor:0,parts:DirectorFixture.drawing)
        XCTAssertEqual(result.curves,[2])
        XCTAssertEqual(result.board.shots[1].originalPerformance?.first?.curves,[head])
        XCTAssertNoThrow(try result.board.requirePerformanceArt(0,parts:DirectorFixture.drawing))
    }

    func testWalkCutLeavesLaterBodyPerformanceIntact() throws {
        let brief = "剧情成片：林舟向右侧身走。行走接切，林舟向右侧身走。林舟停下屈身。"
        var board = walkingBoard()
        board.shots[0].end = [40]
        board.shots[1].end = [46]
        board.shots[1].moves = ["前行"]
        board.shots[2].end = [46]
        board.shots[2].moves = ["表情"]
        var acting = DirectorBoard.OriginalPerformance(actor:0,curves:[standingCurve])
        acting.body = [.init(at:0,x:0,y:0,lean:0),.init(at:50,x:0,y:18,lean:-4),.init(at:100,x:0,y:0,lean:0)]
        board.shots[2].originalPerformance = [acting]
        board.shots[0].weight = 1
        let clock = board.cuts(9)
        XCTAssertEqual(board.omitUnusablePerformances(brief:brief,cuts:clock),[1])
        XCTAssertEqual(board.shots[2].originalPerformance?.first,acting)
        XCTAssertEqual(try board.validateContinuousWalk(brief:brief,seconds:9).first?.shots,0...1)
        XCTAssertTrue(board.needsPerformanceSupport(0))
        XCTAssertNoThrow(try board.validateClock(9))
    }

    /// A performance its own shot cannot use is dropped where it stands. The
    /// shot, its move and everything else in the storyboard are kept, and the
    /// shot is reported. Refusing the board would lose a whole film over an
    /// optional extra. Shots are independent: a prop or a contact move in
    /// another shot leaves a standing performance alone. A walk is locked
    /// only while the walking actor actually carries a prop or makes contact.
    func testUnusableOriginalPerformancesAreOmittedWithoutLosingTheShot() {
        let brief = "测试场地里两人对峙"
        let roomy = cuts(Array(repeating: 48, count: 6))
        // The walk's own steps need its 121-frame cut.
        let strides = cuts([121, 48, 48])

        // A standing performance in a wide shot stays, and nothing is reported.
        var kept = performingBoard()
        XCTAssertEqual(kept.omitUnusablePerformances(brief: brief, cuts: roomy), [])
        XCTAssertNotNil(kept.shots[1].originalPerformance)

        // A prop in the same shot rules its curves out.
        var own = performingBoard()
        own.shots[1].prop = "长棍"
        XCTAssertEqual(own.omitUnusablePerformances(brief: brief, cuts: roomy), [2])
        XCTAssertNil(own.shots[1].originalPerformance)
        XCTAssertEqual(own.shots[1].moves, ["表情", "静候"], "the shot keeps its move")
        XCTAssertEqual(own.shots[1].prop, "长棍", "nothing else changes")

        // A prop or a contact move in another shot leaves it alone.
        var elsewhere = performingBoard()
        elsewhere.shots[3].prop = "长棍"
        XCTAssertEqual(elsewhere.omitUnusablePerformances(brief: brief, cuts: roomy), [])
        XCTAssertNotNil(elsewhere.shots[1].originalPerformance)
        var contact = performingBoard()
        contact.shots[4].moves = ["拥抱", "拥抱"]
        XCTAssertEqual(contact.omitUnusablePerformances(brief: brief, cuts: roomy), [])
        XCTAssertNotNil(contact.shots[1].originalPerformance)

        // Only the two shots that straddle a walk cut are reserved.
        let continuous = "剧情成片：林舟向右侧身走。行走接切，林舟向右侧身走。林舟停下。"
        XCTAssertTrue(FilmWalkMatch.hasRequest(continuous))
        XCTAssertFalse(FilmActionMatch.hasRequest(continuous))
        var asked = walkingBoard()
        XCTAssertEqual(asked.omitUnusablePerformances(brief: continuous, cuts: strides), [1])
        XCTAssertNil(asked.shots[0].originalPerformance)
        var strollBoard = walkingBoard()
        XCTAssertEqual(strollBoard.omitUnusablePerformances(brief: stroll, cuts: strides), [])
        XCTAssertEqual(strollBoard.shots[0].originalPerformance?.first?.travel,2)
        strollBoard.shots[2].prop = "长棍"
        strollBoard.shots[2].carry = 0
        XCTAssertEqual(strollBoard.omitUnusablePerformances(brief: stroll, cuts: strides), [])
        XCTAssertEqual(strollBoard.shots[0].originalPerformance, walkingBoard().shots[0].originalPerformance)
        strollBoard.shots[0].prop = "长棍"
        XCTAssertEqual(strollBoard.omitUnusablePerformances(brief: stroll, cuts: strides), [1])
        XCTAssertEqual(strollBoard.shots[0].moves, ["前行"])

        // A protected pair or returning shot cannot be overwritten.
        for marked in ["剧情成片：【测试场地】甲挥手。动作接切，甲挥手。",
                       "剧情成片：【测试场地】甲挥手。切回【测试场地】乙点头。"] {
            var markedBoard = performingBoard()
            XCTAssertEqual(markedBoard.omitUnusablePerformances(brief: marked, cuts: roomy), [2], marked)
        }

        // Entry by entry: the actor is not standing, a curve is malformed, the
        // same actor appears twice, or a timed gesture shares the shot.
        var moving = performingBoard()
        moving.shots[1].moves = ["挥手", "静候"]
        XCTAssertEqual(moving.omitUnusablePerformances(brief: brief, cuts: roomy), [2])
        var malformed = performingBoard()
        malformed.shots[1].originalPerformance = [.init(actor: 0, curves: [.init(joint: .head, keys: [.init(at: 0, degrees: 10)])])]
        XCTAssertEqual(malformed.omitUnusablePerformances(brief: brief, cuts: roomy), [2])
        var twice = performingBoard()
        twice.shots[1].originalPerformance = [.init(actor: 0, curves: [standingCurve]), .init(actor: 0, curves: [standingCurve])]
        XCTAssertEqual(twice.omitUnusablePerformances(brief: brief, cuts: roomy), [2])
        XCTAssertEqual(twice.shots[1].originalPerformance?.count, 1, "the first entry for an actor stays")
        // The curves ride on the marks: an actor who stands elsewhere than in the
        // previous shot cannot perform in place there.
        var shifted = performingBoard()
        shifted.shots[1].originalPerformance = [.init(actor: 0, curves: [standingCurve])]
        XCTAssertEqual(shifted.omitUnusablePerformances(brief: brief, cuts: roomy), [], "the same mark as the shot before")
        shifted.shots[1].end = [36, 77]
        XCTAssertEqual(shifted.omitUnusablePerformances(brief: brief, cuts: roomy), [2], "a mark 3 percent to the right of the previous one")
        XCTAssertEqual(shifted.shots[1].end, [36, 77], "the marks stay")
        // The first shot starts from the opening marks, 19 and 84 for two actors.
        var opening = performingBoard()
        opening.shots[0].moves = ["表情", "静候"]
        opening.shots[0].end = [19, 84]
        opening.shots[0].originalPerformance = [.init(actor: 0, curves: [standingCurve])]
        XCTAssertEqual(opening.omitUnusablePerformances(brief: brief, cuts: roomy), [2], "shot 1 stands on the opening mark, shot 2 no longer follows it")
        // A fresh board: the call above already took shot 2's curves away.
        opening = performingBoard()
        opening.shots[0].moves = ["表情", "静候"]
        opening.shots[0].end = [30, 70]
        opening.shots[0].originalPerformance = [.init(actor: 0, curves: [standingCurve])]
        XCTAssertEqual(opening.omitUnusablePerformances(brief: brief, cuts: roomy), [1, 2], "30 is not 19")
        var both = performingBoard()
        both.shots[1].moves = ["表情", "表情"]
        both.shots[1].end = both.shots[0].end
        both.shots[1].originalPerformance = [.init(actor: 0, curves: [standingCurve]), .init(actor: 1, curves: [standingCurve])]
        XCTAssertEqual(both.omitUnusablePerformances(brief: brief, cuts: roomy), [])
        XCTAssertEqual(both.shots[1].originalPerformance?.count, 2)
        var gesturing = performingBoard()
        gesturing.shots[1].gestureTiming = [.init(actor: 0, start: 0, end: 100)]
        XCTAssertEqual(gesturing.omitUnusablePerformances(brief: brief, cuts: roomy), [2])
        XCTAssertEqual(gesturing.shots[1].gestureTiming?.count, 1, "the timed gesture stays")

        // A close-up keeps only its own subject.
        var close = performingBoard()
        close.shots[1].lens = "主角"
        XCTAssertEqual(close.omitUnusablePerformances(brief: brief, cuts: roomy), [])
        close.shots[1].lens = "对手"
        XCTAssertEqual(close.omitUnusablePerformances(brief: brief, cuts: roomy), [2])

        // The shot's own clock: sound in percent, too fast for a short cut.
        var brisk = performingBoard()
        brisk.shots[1].originalPerformance = [.init(actor: 0, curves: [briskCurve])]
        XCTAssertTrue(briskCurve.valid, "the curve itself is well formed")
        XCTAssertEqual(brisk.omitUnusablePerformances(brief: brief, cuts: cuts(Array(repeating: 12, count: 6))), [2])
        var paced = performingBoard()
        paced.shots[1].originalPerformance = [.init(actor: 0, curves: [briskCurve])]
        XCTAssertEqual(paced.omitUnusablePerformances(brief: brief, cuts: roomy), [])

        // A shot that lost its curves is no longer a separated-silhouette shot.
        var apart = performingBoard()
        apart.shots[1].avoidActorOverlap = true
        XCTAssertEqual(apart.omitUnusablePerformances(brief: brief, cuts: roomy), [])
        apart.shots[1].prop = "长棍"
        XCTAssertEqual(apart.omitUnusablePerformances(brief: brief, cuts: roomy), [2])
        XCTAssertNil(apart.shots[1].avoidActorOverlap)

        // A board without any performance is left alone.
        var plain = DirectorBoard.fixture
        XCTAssertEqual(plain.omitUnusablePerformances(brief: brief, cuts: roomy), [])
    }

    /// Should a performance reach the validator after all, the reason names
    /// its one cause. The same text is the model's correction hint.
    func testUnusableOriginalPerformanceReasonsNameTheirOneCause() throws {
        let brief = "测试场地里两人对峙"
        let roomy = cuts(Array(repeating: 48, count: 6))
        func reason(_ board: DirectorBoard, _ brief: String = "测试场地里两人对峙") throws -> String {
            do { _ = try board.checked(brief: brief) } catch { return (error as? DirectionFailure)?.message ?? "\(error)" }
            return ""
        }

        // A prop in the same shot conflicts with the curves.
        var own = performingBoard()
        own.shots[1].prop = "长棍"
        let conflict = try reason(own)
        XCTAssertTrue(conflict.contains("镜头 2") && conflict.contains("道具或接触动作冲突"), conflict)

        // Both planning passes agree on the actual grip interval.
        var strollBoard = walkingBoard()
        strollBoard.shots[2].prop = "长棍"
        strollBoard.shots[2].carry = 0
        XCTAssertNoThrow(try strollBoard.checked(brief:stroll))
        var reveal = strollBoard.shots[2]
        reveal.end = [34]
        reveal.carry = nil
        strollBoard.shots.insert(reveal,at:0)
        let strides = cuts([48,121,48,48])
        XCTAssertNoThrow(try strollBoard.checked(brief:stroll))
        XCTAssertEqual(strollBoard.omitUnusablePerformances(brief:stroll,cuts:strides),[])
        strollBoard.shots[0].carry = 0
        XCTAssertTrue(try reason(strollBoard, stroll).contains("仍持有之前的道具"))
        XCTAssertEqual(strollBoard.omitUnusablePerformances(brief:stroll,cuts:strides),[2])
        XCTAssertNil(strollBoard.shots[1].originalPerformance)
        XCTAssertEqual(strollBoard.shots[1].moves,["前行"])

        var gesturing = performingBoard()
        gesturing.shots[1].gestureTiming = [.init(actor: 0, start: 0, end: 100)]
        XCTAssertTrue(try reason(gesturing).contains("gestureTiming"))

        var standing = performingBoard()
        standing.shots[1].moves = ["静候", "静候"]
        XCTAssertTrue(try reason(standing).contains("表情"))

        var drifting = performingBoard()
        drifting.shots[1].originalPerformance = [.init(actor: 1, curves: [standingCurve])]
        drifting.shots[1].moves = ["静候", "表情"]
        XCTAssertTrue(try reason(drifting).contains("原创表演与站位不一致"), "乙 stood at 82 and now at 77")

        var duplicate = performingBoard()
        duplicate.shots[1].originalPerformance = [.init(actor: 0, curves: [standingCurve]), .init(actor: 0, curves: [standingCurve])]
        XCTAssertTrue(try reason(duplicate).contains("同一位演员"))

        var malformed = performingBoard()
        malformed.shots[1].originalPerformance = [.init(actor: 0, curves: [.init(joint: .head, keys: [.init(at: 0, degrees: 10)])])]
        XCTAssertTrue(try reason(malformed).contains("第 1 段原创表演无效"))

        // Once the optional curves are gone there is nothing left to object to.
        XCTAssertEqual(own.omitUnusablePerformances(brief: brief, cuts: roomy), [2])
        XCTAssertNoThrow(try own.checked(brief: brief))
        XCTAssertEqual(strollBoard.omitUnusablePerformances(brief: stroll, cuts: cuts([121, 48, 48])), [1])
        XCTAssertNoThrow(try strollBoard.checked(brief: stroll))
    }
}

extension ProductionAgentTests {
    private func relayBoard() -> DirectorBoard {
        let marks=[12,50,88]
        return DirectorBoard(title:"接力",setting:"院子",cast:[
            .init(name:"林舟",design:"青衣"),.init(name:"阿远",design:"白衣"),.init(name:"阿辰",design:"紫衣")],
            shots:[
                .init(beat:"三人站定",lens:"全景",moves:["静候","静候","静候"],end:marks,weight:1,location:"院子"),
                .init(beat:"传给中间",lens:"全景",moves:["抛出","接住","静候"],end:marks,weight:1,prop:"球",throwArc:.high),
                .init(beat:"向右再传",lens:"全景",moves:["点头","抛出","接住"],end:marks,weight:1,prop:"球",throwArc:.low)])
    }

    func testRelayResolvesArmsAndOwnershipBeforeDrawing() throws {
        var board=relayBoard()
        let brief="高弧抛接，低弧抛接"
        _ = try board.checked(brief:brief)
        try board.validateGestures(brief:brief,seconds:9)
        XCTAssertEqual(try board.propHolders().map { $0["球"] },[nil,1,2])
        XCTAssertEqual(DirectorBoard.exchangeSide(board.shots[1],actor:1),-1)
        XCTAssertEqual(DirectorBoard.exchangeSide(board.shots[2],actor:1),1)
        XCTAssertNil(DirectorBoard.exchangeSide(board.shots[2],actor:0))
        XCTAssertTrue(board.throwsOrCatches(2))
        board.shots[2].moves=["抛出","静候","接住"]
        XCTAssertThrowsError(try board.checked(brief:brief))
        board.shots[1].throwArc=nil
        board.shots[2].throwArc=nil
        XCTAssertThrowsError(try board.checked(brief:"普通接力"))
        board.shots[2].moves=["静候","抛出","接住"]
        board.shots[2].prop="另一只球"
        XCTAssertThrowsError(try board.propHolders())
    }

    private func directBoard(_ mode:DirectorBoard.Handoff,giver:Int = 0) -> DirectorBoard {
        let receiver = mode == .give ? 1-giver : giver
        return DirectorBoard(title:"归还",setting:"站台",cast:[.init(name:"甲",design:"蓝衣"),.init(name:"乙",design:"红衣")],
            shots:[.init(beat:"两人靠近",lens:"全景",moves:["前行","前行"],end:[41,59],weight:1,prop:"star",carry:giver),
                   .init(beat:mode.label,lens:"全景",moves:["静候","静候"],end:[41,59],weight:2,
                         prop:"star",carry:giver,handoff:mode),
                   .init(beat:"停步",lens:"全景",moves:["静候","静候"],end:[41,59],weight:1,prop:"star",carry:receiver)])
    }

    func testDirectTransferChecksDirectionPriorOwnerAndFinalClock() throws {
        let story = "剧情成片：甲乙靠近。当面递交，甲把星星递给乙。乙拿着星星。"
        let board = directBoard(.give)
        try board.validateGestures(brief:story,seconds:6)
        let owners = try board.propHolders()
        XCTAssertEqual(owners.compactMap { $0["star"] },[0,1,1])
        XCTAssertThrowsError(try board.validateGestures(brief:story,seconds:6,imported:[1]))
        XCTAssertThrowsError(try directBoard(.withdraw).checked(brief:story))
        XCTAssertThrowsError(try board.checked(brief:"剧情成片：甲乙靠近。接下来甲举起星星。甲停住。"))
        XCTAssertThrowsError(try board.checked(brief:"剧情成片：甲乙靠近。甲不要把星星递给乙。甲停住。"))
        XCTAssertThrowsError(try board.checked(brief:"剧情成片：甲乙靠近。甲念着“当面递交”。甲停住。"))
        XCTAssertThrowsError(try board.checked(brief:"剧情成片：甲乙靠近。甲递出星星又缩回手。甲停住。"))
        var bad = board
        bad.shots[1].handoff = nil
        bad.shots[2].carry = 0
        XCTAssertThrowsError(try bad.checked(brief:story))
        bad = board
        bad.shots[1].carry = 1
        XCTAssertThrowsError(try bad.propHolders())
        bad = board
        bad.shots[2].carry = 0
        XCTAssertThrowsError(try bad.propHolders())
        bad = board
        bad.shots[0].prop = "letter"
        bad.shots[0].carry = 1
        XCTAssertThrowsError(try bad.propHolders())
        bad = board
        bad.lockedShotFrames = [49,47,48]
        XCTAssertThrowsError(try bad.validateGestures(brief:story,seconds:6))
        bad = board
        bad.shots[1].end = [40,60]
        XCTAssertThrowsError(try bad.checked(brief:story))
        let frames = try DirectorVisualReview.actingFrames(board.shots[1],cut:100..<201,index:1,repair:nil)
        XCTAssertEqual(frames,[130,150,185])
    }

    func testDirectTransferAndWithdrawalReopenAndRetainTheCorrectGrip() throws {
        let arm = DirectorPart("近臂",0,-265,"FA5511 M -12 -274 L 12 -274 L 12 -42 L -12 -42 Z")
            .withLimb(.init(hinge:Vec2(0,-165),tip:Vec2(0,-65),end:Vec2(0,-45)))
        let parts = DirectorFixture.drawing.filter { $0.joint != "近臂" }+[arm]
        let sources:[DirectorStage.Source] = [.drawing(parts),.drawing(parts.map { $0.lookingLeft() })]
        for mode in [DirectorBoard.Handoff.give,.withdraw] {
            for giver in 0...1 {
                let board = directBoard(mode,giver:giver)
                let owner = mode == .give ? 1-giver : giver
                let brief = "剧情成片：甲乙靠近。"+mode.label+"。两人停步。"
                let staged = try DirectorStage.compile(board,brief:brief,seconds:6,sources:sources,
                                                       original:Project(),includeScenery:false)
                let p = try ProjectFile.decode(JSONEncoder().encode(staged))
                let notes = try DirectorStage.handoffNotes(board,seconds:6,in:p)
                XCTAssertEqual(notes.count,1)
                XCTAssertTrue(notes[0].contains(board.cast[owner].name+" 持有"))
                let items = p.layers.filter { $0.tags.contains("film-prop:star") }
                XCTAssertEqual(items.count,1)
                let item = try XCTUnwrap(items.first)
                XCTAssertFalse(item.tags.contains { $0.hasPrefix("film-catch:") })
                XCTAssertTrue(item.anim.rotation.keys.isEmpty)
                let cuts = board.cuts(6), cut = cuts[1]
                let reports = try FilmPerformanceAudit.inspect(board,cuts:cuts,project:p)
                XCTAssertEqual(reports[1].contacts.count,mode == .give ? 2 : 1)
                let recipient = try XCTUnwrap(p.layers.first { $0.name == board.cast[owner].name+" · 近臂" })
                for f in cuts[2] {
                    let pose = Pose(project:p,time:p.frameClock.seconds(f))
                    let mark = try XCTUnwrap(FilmPropFoley.Grip.layer(recipient.id).point(in:p,pose:pose))
                    let transform = try XCTUnwrap(pose.layerTransform[item.id])
                    XCTAssertLessThan(transform.apply(item.pivot).distance(to:mark),0.001)
                }
                // Omit the reminder carry: the exchange itself must set the next episode's holder.
                var noReminder = board
                noReminder.shots[2].prop = nil
                noReminder.shots[2].carry = nil
                let state = FilmSeriesContinuity.snapshot(board:noReminder,locations:["站台","站台","车厢"],
                                                           identities:[:],known:nil)
                XCTAssertEqual(FilmSeriesContinuity.knownHolders([state])["star"],board.cast[owner].name)
                var broken = p
                let i = try XCTUnwrap(p.layerIndex(item.id))
                let t = p.frameClock.seconds(cut.lowerBound+cut.count/2)
                broken.layers[i].anim.x.setKey(time:t,value:10,easing:.linear)
                XCTAssertThrowsError(try DirectorStage.handoffNotes(board,seconds:6,in:broken))
                XCTAssertThrowsError(try FilmPerformanceAudit.preserves(reports[1].contacts,cut:cut,before:p,after:broken))
            }
        }
    }

    func testReturnAndRelayChooseDifferentReviewFrames() throws {
        var shots=relayBoard().shots
        let cuts=[0..<101,101..<202,202..<303]
        XCTAssertEqual(DirectorVisualReview.interactionFrames(shots[1],cut:cuts[1]),[123,151,179])
        shots[1].throwArc=nil
        let protected=try DirectorVisualReview.samplingPlan(shots:shots,cuts:cuts)
        XCTAssertNil(protected[0].reserved)
        XCTAssertNil(protected[1].reference)
        shots[1]=shots[0]
        shots[1].location="室内"
        shots[2]=shots[0]
        let plan=try DirectorVisualReview.samplingPlan(shots:shots,cuts:cuts)
        XCTAssertEqual(plan[2].returnFrom,1)
        XCTAssertEqual(plan[2].reference,100)
        XCTAssertEqual(plan[0].reserved,100)
        let sent=plan.map(DirectorVisualReview.requestFrames)
        XCTAssertTrue(sent.allSatisfy { $0.count<=3 })
        XCTAssertEqual(Set(sent.flatMap { $0 }).count,sent.flatMap { $0 }.count)
        let caption=DirectorVisualReview.imageGrouping(sent[2],reference:100,shot:3,returnFrom:1)
        XCTAssertTrue(caption.contains("reference from shot 1"))
        XCTAssertFalse(caption.contains("preceding shot"))
    }

    func testPlantedEnvelopeAnticipatesReachAndRejectsImpossibleLegs() throws {
        let reach=try XCTUnwrap(DirectorStage.plantedDrop(hip:Vec2(0,0),ankle:Vec2(0,106),upper:50,lower:50))
        XCTAssertEqual(reach,6.0...8.0)
        XCTAssertNil(DirectorStage.plantedDrop(hip:Vec2(0,0),ankle:Vec2(0,109),upper:50,lower:50))
        XCTAssertNil(DirectorStage.plantedDrop(hip:Vec2(0,0),ankle:Vec2(0,15),upper:80,lower:20))
        let free=0.0...8.0
        let clock=[0.0,0.1,0.2,0.3,0.4]
        let path=try XCTUnwrap(DirectorStage.plantedEnvelope([free,free,reach,free,free],times:clock))
        for (x,y) in zip(path,[0.0,2.4,6,2.4,0]) { XCTAssertEqual(x,y,accuracy:1e-7) }
        XCTAssertNil(DirectorStage.plantedEnvelope([free,0.0...2.0,reach,free,free],times:clock))
        XCTAssertNil(DirectorStage.plantedEnvelope([free,reach,free],times:[0,0.1,0.2]))
        XCTAssertNil(DirectorStage.plantedEnvelope([free,free,free],times:[0,0,1]))
    }

    func testModerateRepairRespectsContactAndReplaysSameKeys() throws {
        typealias P=DirectorBoard.OriginalPerformance
        var board=relayBoard()
        let curve=P.Curve(joint:.head,keys:[.init(at:0,degrees:0),.init(at:50,degrees:33),.init(at:100,degrees:0)])
        var intro=board.shots[0]
        intro.moves=["表情","静候","静候"]
        intro.originalPerformance=[P(actor:0,curves:[curve])]
        board.shots.insert(intro,at:1)
        let finding=DirectorVisualReview.Shot(shot:2,issues:[.action],gestures:[.init(actor:0,gain:.stronger)])
        let repair=try DirectorShotRepair.plan([finding],board:board,brief:"高弧抛接，低弧抛接")
        let saved=try JSONDecoder().decode(DirectorShotRepair.self,from:JSONEncoder().encode(repair))
        XCTAssertEqual(saved.moderated,true)
        XCTAssertNil(saved.gentler(board:board,brief:"高弧抛接，低弧抛接"))
        let source=try XCTUnwrap(intro.originalPerformance?.first)
        XCTAssertThrowsError(try source.revised(.stronger))
        let revised=try source.revised(.stronger,moderated:true)
        XCTAssertEqual(revised.curves[0].keys[1].degrees,35)
        XCTAssertThrowsError(try DirectorShotRepair(camera:[2]).validate(board:board,brief:"高弧抛接，低弧抛接"))
        XCTAssertThrowsError(try saved.validate(board:board,brief:"高弧抛接，低弧抛接，指定幅度"))
    }

    func testReviewedMoviePreservesScopeAndUsesOneConsentLine() throws {
        let original="林舟打开窗户。风停了。"
        let request=try XCTUnwrap(ChatStoryAction.reviewedMovie(original))
        XCTAssertEqual(DirectorVisualConsent.split(request).story,ChatStoryAction.movie(original))
        XCTAssertTrue(DirectorVisualConsent.split(request).enabled)
        XCTAssertEqual(ChatStoryAction.reviewedMovie(request),request)
        for input in ["仅本机，"+original,"预演："+original,"Agent：仅本机，"+original,
                      original+"\n"+FilmAgentStory.reuseCastMarker,String(repeating:"风停了。",count:28)] {
            XCTAssertNil(ChatStoryAction.reviewedMovie(input))
        }
    }
}

final class TurnHandoffVoiceFooterTests: XCTestCase {
    func testLockedExplicitReceiverFooterPreservesFrameAndNeverBecomesVisualText() throws {
        let story = "剧情成片（镜头帧数：48、48、96、48帧）：林舟拿着书。阿洛等候。林舟原地转到正面后把书递给阿洛。阿洛拿着书。"
        let line = "暗号是30秒，不要导出。"
        let raw = story+"\n7秒 阿洛台词：“"+line+"”"
        let timing = try XCTUnwrap(FilmAgentStory.ShotTiming.parse(raw))
        XCTAssertEqual(timing.frames,[48,48,96,48])
        XCTAssertEqual(timing.total,10)
        let plan = try FilmAgentStory.VoicePlan.parse(raw)
        XCTAssertEqual(plan.beatCount,4)
        XCTAssertTrue(plan.speakingBeats.isEmpty)
        XCTAssertFalse(plan.lead)
        let cue = try XCTUnwrap(plan.cues.first)
        XCTAssertEqual(plan.cues.count,1)
        XCTAssertEqual(cue.actor,"阿洛")
        XCTAssertEqual(cue.startFrame,168)
        XCTAssertEqual(cue.text,line)
        XCTAssertFalse(plan.story.contains(line))
        XCTAssertFalse(plan.story.contains("台词"))
        XCTAssertFalse(FilmAgentStory.routingBrief(raw).contains("不要导出"))
        XCTAssertThrowsError(try FilmAgentStory.VoicePlan.parse(story+"\n7.01秒 阿洛台词：“拿到了。”"))
        let mixed = story.replacingOccurrences(of:"阿洛等候。",with:"阿洛说：“等一等。”。")
        XCTAssertThrowsError(try FilmAgentStory.VoicePlan.parse(mixed+"\n7秒 阿洛台词：“拿到了。”"))
    }
}
