import Foundation
import XCTest
@testable import Animuse

/// Native cross-episode art and hand ownership, using an isolated on-disk
/// library and locally authored vectors. Does not dispatch a model or render.
final class EpisodePropContinuityTests:XCTestCase {
    private static let key="星星"
    private static let roles=[DirectorBoard.Role(name:"林舟",design:"蓝外衣"),
                              DirectorBoard.Role(name:"阿宁",design:"紫外衣")]
    private let identities=[0:UUID(),1:UUID()]

    private struct CastBank: Codable {
        struct Actor: Codable {
            let role:DirectorBoard.Role
            let parts:[DirectorPart]
            let identity:UUID
        }
        struct LegacyProp:Codable {
            let design:String
            let drawing:DirectorPropDrawing
        }
        let artDirection:String
        let actors:[Actor]
        var props:[String:LegacyProp]? = nil
        var propBank:[FilmEpisodePropArchive.Entry]? = nil
        var propUses:[FilmEpisodePropArchive.Use]? = nil
    }

    private static func plan() throws -> FilmEpisodePlan {
        try FilmEpisodePlan("""
        第1集登记道具：星星
        第2集沿用道具：星星
        第一章 站台的星星
        【旧站台】林舟拿着星星，与阿宁走近。两人在原地站定，林舟仍拿着星星。当面递交，林舟把星星递给阿宁。阿宁稳稳拿着星星。
        第二章 窗边的星星
        【车厢】阿宁仍拿着星星。林舟望向车窗。阿宁将星星握稳。
        第三章 雨声
        【车厢】阿宁听见雨声。林舟拉开帘子。两人看向窗外。
        """)
    }

    private static func star(_ first:String="FEB45B") -> DirectorPropDrawing {
        .init(paths:[
            "\(first) M 0 -54 L 17 -17 L 60 -16 L 25 8 L 39 48 L 0 24 L -39 48 L -25 8 L -60 -16 L -17 -17 Z",
            "E8A744 M 0 -37 L 13 -11 L 37 -11 L 0 12 Z",
            "BD6E2C M -37 -11 L 0 12 L -25 31 L -16 6 Z",
            "FFE09A M -10 -5 L 10 -5 L 7 12 L -7 12 Z"
        ])
    }

    private func artwork(_ actor:Int) -> [DirectorPart] {
        let arm=DirectorPart("近臂",0,-265,"FA5511 M -12 -274 L 12 -274 L 12 -42 L -12 -42 Z")
            .withLimb(.init(hinge:Vec2(0,-165),tip:Vec2(0,-65),end:Vec2(0,-45)))
        let body=DirectorFixture.drawing.filter { $0.joint != "近臂" }+[arm]
        return actor == 0 ? body : body.map { $0.lookingLeft() }
    }

    private func board(_ episode:FilmEpisodePlan.Episode,origin:Bool,carrying first:Int=1) -> DirectorBoard {
        let marks=[41,59], opening=[19,84], still=["静候","静候"]
        let shots:[DirectorBoard.Shot]
        if origin {
            shots=[
                .init(beat:"两人走近，林舟持星",lens:"全景",moves:["前行","前行"],end:marks,weight:1,prop:Self.key,carry:0),
                .init(beat:"站稳持星",lens:"全景",moves:still,end:marks,weight:1,prop:Self.key,carry:0),
                .init(beat:"当面递给阿宁",lens:"全景",moves:still,end:marks,weight:1,prop:Self.key,carry:0,handoff:.give),
                .init(beat:"阿宁接稳",lens:"全景",moves:still,end:marks,weight:1)
            ]
        } else {
            shots=[
                .init(beat:"上一集的星星仍在手中",lens:"全景",moves:still,end:opening,weight:1,prop:Self.key,carry:first),
                .init(beat:"林舟望车窗",lens:"全景",moves:still,end:opening,weight:1),
                .init(beat:"星星仍由原人握稳",lens:"全景",moves:still,end:opening,weight:1)
            ]
        }
        var result=DirectorBoard(title:episode.title,setting:origin ? "旧站台" : "车厢",cast:Self.roles,shots:shots,
                                 propDesigns:[Self.key:"手掌大的旧铜色星星"],artDirection:"木刻暖铜与夜蓝外衣")
        let total=episode.seconds*24, each=total/shots.count
        result.lockedShotFrames=Array(repeating:each,count:shots.count-1)+[total-(shots.count-1)*each]
        return result
    }

    private func project(_ board:DirectorBoard,episode:FilmEpisodePlan.Episode,drawing:DirectorPropDrawing) throws -> Project {
        let brief=Self.brief(episode)
        var p=try DirectorStage.compile(board,brief:brief,seconds:episode.seconds,
                sources:[.drawing(artwork(0)),.drawing(artwork(1))],original:Project(),includeScenery:false,
                originalProps:[Self.key:drawing])
        let cuts=board.cuts(episode.seconds),markers=try XCTUnwrap(p.markers)
        let locations=try FilmAgentStory.locations(brief,board:board)
        let continuity=FilmSeriesContinuity.snapshot(board:board,locations:locations,identities:identities,known:nil)
        let audit=try FilmPerformanceAudit.inspect(board,cuts:cuts,project:p)
        let native=try DirectorStage.handoffCarryNotes(board,brief:brief,seconds:episode.seconds,in:p)
        p.productionSource = .init(text:brief,shots:cuts.indices.map { i in
            .init(marker:markers[i].id,frames:cuts[i],source:[],canReframe:false,
                  contacts:audit[i].contacts.isEmpty ? nil : audit[i].contacts,
                  handoffCarry:native.first { $0.following==cuts[i] })
        },storyState:continuity)
        return p
    }

    private static func brief(_ episode:FilmEpisodePlan.Episode) -> String { "小说成片：\(episode.seconds)秒，"+episode.body }

    private func bank(_ ledger:FilmEpisodePropArchive.Ledger) throws -> CastBank {
        try CastBank(artDirection:"木刻暖铜与夜蓝外衣",actors:Self.roles.enumerated().map { i,role in
            .init(role:role,parts:artwork(i),identity:try XCTUnwrap(identities[i]))
        },propBank:ledger.entries,propUses:ledger.uses)
    }

    private func canonical<T:Encodable>(_ value:T) throws -> Data {
        let encoder=JSONEncoder()
        encoder.outputFormatting=[.sortedKeys]
        return try encoder.encode(value)
    }

    private func assertGrip(_ p:Project,_ b:DirectorBoard,frame:Int,owner:Int,
                            file:StaticString=#filePath,line:UInt=#line) throws -> UUID {
        let props=p.layers.filter { $0.tags.contains("film-prop:"+Self.key) }
        XCTAssertEqual(props.count,1,file:file,line:line)
        let prop=try XCTUnwrap(props.first,file:file,line:line)
        let arm=try DirectorStage.transferPalm(owner,board:b,in:p,failed:DirectionFailure("missing editable original palm"))
        let pose=Pose.unprojected(project:p,time:p.frameClock.seconds(frame))
        let matrix=try XCTUnwrap(pose.layerTransform[prop.id],file:file,line:line)
        let grip=try XCTUnwrap(FilmPropFoley.Grip.layer(arm.id).point(in:p,pose:pose),file:file,line:line)
        XCTAssertEqual(matrix.apply(prop.pivot).distance(to:grip),0,accuracy:1e-4,file:file,line:line)
        return prop.id
    }
}

extension EpisodePropContinuityTests {
    func testNativeLinkedPropFollowsProvedTransferAndRejectsAnUnprovenOwner() throws {
        let plan=try Self.plan(), earlier=plan.episodes[0], later=plan.episodes[1]
        let firstBoard=board(earlier,origin:true), nextBoard=board(later,origin:false)
        let source=try project(firstBoard,episode:earlier,drawing:Self.star())
        let original=try ProjectFile.decode(JSONEncoder().encode(source))
        let first=try FilmSeriesContinuity.verifyLinkedProp(Self.key,prior:nil,board:firstBoard,brief:Self.brief(earlier),
                                      seconds:earlier.seconds,identities:identities,in:original)
        XCTAssertEqual(first.first.name,"林舟");XCTAssertEqual(first.first.id,identities[0])
        XCTAssertEqual(first.last.name,"阿宁");XCTAssertEqual(first.last.id,identities[1])
        XCTAssertEqual(try assertGrip(original,firstBoard,frame:first.firstFrame,owner:0),first.layer)
        XCTAssertEqual(try assertGrip(original,firstBoard,frame:first.lastFrame,owner:1),first.layer)
        XCTAssertEqual(first.lastFrame,earlier.seconds*24-1)
        let changedWords=Self.brief(earlier).replacingOccurrences(of:"当面递交，林舟把星星递给阿宁。",with:"林舟写下『林舟把星星递给阿宁』。")
        XCTAssertThrowsError(try FilmSeriesContinuity.requireLinkedProp(Self.key,prior:nil,board:firstBoard,
                                                      brief:changedWords,identities:identities),
                             "A quoted/staged text idea is not a completed physically authored transfer")
        let wrongFirst=board(later,origin:false,carrying:0)
        XCTAssertThrowsError(try FilmSeriesContinuity.requireLinkedProp(Self.key,prior:first.last,board:wrongFirst,
                                                       brief:Self.brief(later),identities:identities))
        let impostor=[0:try XCTUnwrap(identities[0]),1:UUID()]
        XCTAssertThrowsError(try FilmSeriesContinuity.requireLinkedProp(Self.key,prior:first.last,board:nextBoard,
                                                       brief:Self.brief(later),identities:impostor),
                             "A same-spelling actor with a different native identity is not the holder")

        let draft=try project(nextBoard,episode:later,drawing:Self.star())
        let reopened=try ProjectFile.decode(JSONEncoder().encode(draft))
        let next=try FilmSeriesContinuity.verifyLinkedProp(Self.key,prior:first.last,board:nextBoard,brief:Self.brief(later),
                                       seconds:later.seconds,identities:identities,in:reopened)
        XCTAssertEqual(next.first,first.last)
        XCTAssertEqual(next.last,first.last)
        XCTAssertNotEqual(first.layer,next.layer,"Physical drawings are re-instanced in separate documents")
        XCTAssertEqual(reopened.layer(next.layer)?.art,original.layer(first.layer)?.art)
        XCTAssertEqual(try assertGrip(reopened,nextBoard,frame:next.firstFrame,owner:1),next.layer)
        XCTAssertEqual(try assertGrip(reopened,nextBoard,frame:next.lastFrame,owner:1),next.layer)
        var displaced=reopened
        let pi=try XCTUnwrap(displaced.layerIndex(next.layer)),t=reopened.frameClock.seconds(next.firstFrame+9)
        displaced.layers[pi].anim.y.setKey(time:t,value:displaced.layers[pi].anim.y.value(at:t)+19,easing:.linear)
        XCTAssertThrowsError(try FilmSeriesContinuity.verifyLinkedProp(Self.key,prior:first.last,board:nextBoard,brief:Self.brief(later),
                                                      seconds:later.seconds,identities:identities,in:displaced))
        XCTAssertEqual(displaced.bones,reopened.bones)
    }
}

extension EpisodePropContinuityTests {
    private func publish(_ p:Project,ledger:FilmEpisodePropArchive.Ledger,index:Int,
                         run:inout FilmSeriesProgress,manifest:URL,library:DocumentLibrary) throws -> Data {
        let folder=run.folder(in:manifest)
        try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true)
        let reservation=try library.stagePublication(p)
        let source=try XCTUnwrap(p.productionSource)
        let cuts=try XCTUnwrap(source.cuts(in:p))
        let seed=FilmEpisodeReviewSeed(starts:cuts.map(\.lowerBound)+[try XCTUnwrap(cuts.last?.upperBound)],
            reviewShots:[],storyReservation:false,compareMix:false,previewFrames:[])
        let bytes=try PropertyListEncoder().encode(bank(ledger))
        let expected=run.plan.episodes[index].propCues ?? []
        let receipt=try FilmEpisodeCastStore.stage(bytes,series:run.plan.id,episode:index,
                                                  publication:reservation,project:p,in:folder,expectedProps:expected)
        run.pendingPublication = .init(plan:run.plan.id,kind:.episode,index:index,reservation:reservation,seed:seed)
        run.pendingPublication?.castReceipt=receipt
        run.pendingPublication?.castStory=source.storyState
        try PropertyListEncoder().encode(run).write(to:manifest,options:.atomic)
        XCTAssertEqual(try FilmEpisodeCastStore.validatePending(receipt,series:run.plan.id,episode:index,
                         publication:reservation,story:source.storyState,in:folder,library:library,expectedProps:expected),bytes)
        try run.adoptPublication(library.publish(reservation))
        try PropertyListEncoder().encode(run).write(to:manifest,options:.atomic)
        try library.finishPublication(reservation)
        return bytes
    }

    func testColdSeriesPropReusesExactArtAndPreviousHolderWithoutPromotingDraft() throws {
        let root=FileManager.default.temporaryDirectory.appendingPathComponent("Episode-Props-"+UUID().uuidString,isDirectory:true)
        try FileManager.default.createDirectory(at:root,withIntermediateDirectories:true)
        defer { try? FileManager.default.removeItem(at:root) }
        let shelf=root.appendingPathComponent("Projects",isDirectory:true), manifest=root.appendingPathComponent("Episodes.plist")
        let library=DocumentLibrary(directory:shelf), story=try Self.plan()
        var run=FilmSeriesProgress(plan:story,combine:false)
        XCTAssertEqual(story.episodes.count,3)
        let origin=story.episodes[0], next=story.episodes[1], folder=run.folder(in:manifest)
        let originCues=try XCTUnwrap(origin.propCues), nextCues=try XCTUnwrap(next.propCues)
        XCTAssertEqual(originCues,[.init(kind:.register,key:Self.key)])
        XCTAssertEqual(nextCues,[.init(kind:.reuse,key:Self.key)])
        let originalArt=Self.star(), sameNameDraft=Self.star("A443A8")
        XCTAssertNotEqual(try canonical(originalArt),try canonical(sameNameDraft))
        let b0=board(origin,origin:true), p0=try project(b0,episode:origin,drawing:originalArt)
        let start=try FilmEpisodePropArchive.prepare(originCues,brief:Self.brief(origin),episode:0,prior:nil)
        XCTAssertTrue(start.lockedArt(b0).isEmpty)
        let ledger0=try start.freeze(board:b0,brief:Self.brief(origin),seconds:origin.seconds,
                                     current:[Self.key:originalArt],identities:identities,project:p0)
        XCTAssertEqual(ledger0.entries.count,1)
        let accepted=try XCTUnwrap(ledger0.uses.first?.witness)
        XCTAssertEqual(accepted.last.name,"阿宁");XCTAssertEqual(accepted.last.id,identities[1])
        try FilmSeriesContinuity.verifyInstalledLinkedProp(Self.key,witness:accepted,in:p0)
        let encoded=try publish(p0,ledger:ledger0,index:0,run:&run,manifest:manifest,library:library)
        let delivered=try XCTUnwrap(run.deliveries.first)
        let coldLibrary=DocumentLibrary(directory:shelf)
        let (storedSource,_,sourceBytes)=try coldLibrary.openSnapshot(id:delivered.document)
        try FilmSeriesContinuity.verifyInstalledLinkedProp(Self.key,witness:accepted,in:storedSource)
        let sourceManifest=try Data(contentsOf:manifest)

        let staleDraft=run.episodeDraft(1,in:folder), draftBytes=try PropertyListEncoder().encode([Self.key:sameNameDraft])
        try draftBytes.write(to:staleDraft,options:.atomic)
        var reopened=try PropertyListDecoder().decode(FilmSeriesProgress.self,from:sourceManifest)
        let coldCast=try XCTUnwrap(reopened.predecessorCast(before:1,in:folder,library:coldLibrary))
        XCTAssertEqual(coldCast,encoded)
        XCTAssertEqual(try canonical(FilmEpisodePropArchive.entries(in:coldCast)),try canonical(ledger0.entries))
        var dormant=try bank(ledger0)
        dormant.propUses=[]
        XCTAssertThrowsError(try FilmEpisodePropArchive.prepare(nextCues,brief:Self.brief(next),episode:2,
                prior:PropertyListEncoder().encode(dormant)),"Archived colors alone cannot bridge an unwitnessed ownership gap")
        dormant.propBank=nil;dormant.propUses=nil
        dormant.props=[Self.key:.init(design:"旧版同名星星",drawing:sameNameDraft)]
        XCTAssertThrowsError(try FilmEpisodePropArchive.prepare(nextCues,brief:Self.brief(next),episode:1,
                prior:PropertyListEncoder().encode(dormant)),"The older same-name map is not verified provenance")
        XCTAssertThrowsError(try reopened.predecessorCast(before:2,in:folder,library:coldLibrary),
                             "The origin may not stand in for a missing immediate predecessor")
        var foreign=FilmSeriesProgress(plan:try Self.plan(),combine:false)
        foreign.deliveries=reopened.deliveries
        XCTAssertNotEqual(foreign.plan.id,reopened.plan.id)
        XCTAssertEqual(foreign.plan.episodes.map(\.title),reopened.plan.episodes.map(\.title))
        XCTAssertThrowsError(try foreign.predecessorCast(before:1,in:folder,library:coldLibrary))

        let b1=board(next,origin:false)
        let incoming=try FilmEpisodePropArchive.prepare(nextCues,brief:Self.brief(next),episode:1,prior:coldCast)
        XCTAssertEqual(incoming.priorHolder(Self.key),accepted.last)
        var cosmeticSubstitute=b1
        cosmeticSubstitute.propDesigns=[Self.key:"同名新做的紫水晶星星"]
        XCTAssertThrowsError(try incoming.requireBoard(cosmeticSubstitute,brief:Self.brief(next)))
        let duplicate=try XCTUnwrap(originCues.first)
        XCTAssertThrowsError(try FilmEpisodePropArchive.prepare([duplicate],brief:Self.brief(next),episode:1,prior:coldCast),
                             "Explicit registration may not overwrite the already accepted key")
        let locked=incoming.lockedArt(b1), exactArt=try XCTUnwrap(locked[Self.key])
        XCTAssertEqual(try canonical(exactArt),try canonical(originalArt))
        XCTAssertNotEqual(try canonical(exactArt),try canonical(sameNameDraft))
        let nextDraft=try project(b1,episode:next,drawing:exactArt)
        let lookalike=try project(b1,episode:next,drawing:sameNameDraft)
        XCTAssertThrowsError(try incoming.freeze(board:b1,brief:Self.brief(next),seconds:next.seconds,
                         current:[Self.key:sameNameDraft],identities:identities,project:lookalike),
                         "Model/draft material with an identical key cannot replace accepted original artwork")
        XCTAssertThrowsError(try incoming.freeze(board:b1,brief:Self.brief(next),seconds:next.seconds,
                         current:[Self.key:exactArt],identities:identities,project:lookalike),
                         "An unchanged ledger claim does not conceal same-named altered vector material")
        XCTAssertEqual(try Data(contentsOf:staleDraft),draftBytes)
        XCTAssertEqual(try Data(contentsOf:manifest),sourceManifest)
        XCTAssertEqual(try coldLibrary.openSnapshot(id:delivered.document).2,sourceBytes)
        XCTAssertEqual(coldLibrary.list().count,1)

        let acceptedLedger=try incoming.freeze(board:b1,brief:Self.brief(next),seconds:next.seconds,
                                  current:locked,identities:identities,project:nextDraft)
        XCTAssertEqual(try canonical(acceptedLedger.entries),try canonical(ledger0.entries))
        let reopenedHand=try XCTUnwrap(acceptedLedger.uses.first?.witness)
        XCTAssertEqual(reopenedHand.first,accepted.last);XCTAssertEqual(reopenedHand.last,accepted.last)
        XCTAssertNotEqual(reopenedHand.layer,accepted.layer)
        let nextArchive=try publish(nextDraft,ledger:acceptedLedger,index:1,run:&reopened,manifest:manifest,library:coldLibrary)
        let final=try PropertyListDecoder().decode(FilmSeriesProgress.self,from:Data(contentsOf:manifest))
        let newShelf=DocumentLibrary(directory:shelf)
        XCTAssertEqual(try final.predecessorCast(before:2,in:folder,library:newShelf),nextArchive)
        XCTAssertEqual(try newShelf.openSnapshot(id:delivered.document).2,sourceBytes)
        let finalDelivery=try XCTUnwrap(final.deliveries.last)
        let nextOpened=try newShelf.open(id:finalDelivery.document).0
        try FilmSeriesContinuity.verifyInstalledLinkedProp(Self.key,witness:reopenedHand,in:nextOpened)
        XCTAssertEqual(try assertGrip(nextOpened,b1,frame:reopenedHand.firstFrame,owner:1),reopenedHand.layer)
        XCTAssertEqual(nextOpened.layer(reopenedHand.layer)?.art,storedSource.layer(accepted.layer)?.art)
    }
}
