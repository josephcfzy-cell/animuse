import Foundation
import XCTest
@testable import Animuse

/// Scene provenance starts from the same saved episode documents and scoped
/// cast banks used by the series queue. No live provider or renderer is used.
final class EpisodeSceneContinuityTests: XCTestCase {
    private let a = "旧站台"
    private let b = "车厢"
    private let c = "河岸"
    private let role = DirectorBoard.Role(name:"林舟",design:"蓝外衣")
    private let actorID = UUID()

    private struct CastBank: Codable {
        struct Actor: Codable {
            let role:DirectorBoard.Role
            let identity:UUID
            let parts:[DirectorPart]
        }
        let artDirection:String
        let actors:[Actor]
        let sets:[String:DirectorScenery]?
        var locationBank:[FilmEpisodeSetArchive.Entry]? = nil
    }

    private func plan() throws -> FilmEpisodePlan {
        let value = try FilmEpisodePlan(
            """
            第一章 旧站
            【旧站台】林舟走到灯柱旁。林舟捡起铜钥匙。林舟等车。
            第二章 登车
            【车厢】林舟登车。林舟望着车窗。林舟坐下。
            第三章 回站
            【旧站台】林舟回到灯柱旁。【河岸】林舟走到河岸。【旧站台】林舟回看灯柱。
            """
        )
        XCTAssertEqual(value.episodes.count,3)
        return value
    }

    private func newRoot() throws -> URL {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("Episode-Sets-"+UUID().uuidString)
        try FileManager.default.createDirectory(at:root,withIntermediateDirectories:true)
        return root
    }

    private func plate(_ label:String,tint:String,offset:Int = 0,foreground:Bool = true) throws -> DirectorScenery {
        func rect(_ ink:String,_ x:Int,_ y:Int,_ width:Int,_ height:Int) -> String {
            "\(ink) M \(x) \(y) L \(x+width) \(y) L \(x+width) \(y+height) L \(x) \(y+height) Z"
        }
        let scenery = DirectorScenery(background:tint,pieces:[
            .init(name:label+"远墙",paths:(0..<4).map { rect("596A7C",160+$0*320+offset,210,225,312) }),
            .init(name:label+"灯柱",paths:(0..<4).map { rect("BA8464",130+$0*390+offset,430,28,285) },
                  lights:[.init(path:1,to:"EAB182",angle:28)]),
            .init(name:label+"遮片",paths:(0..<4).map { rect("334152",25+$0*65,111,60,710) },
                  foreground:foreground,cutouts:foreground ? [rect("000000",90,240,85,243)] : nil,
                  opacity:60)
        ])
        _ = try scenery.layers(requiresFocusForeground:foreground)
        return scenery
    }

    /// Build the actual editable color/mask layers, not only a JSON name.
    /// The archive may deliberately include an unused, rolling bank entry
    /// so a same-name proposal is not mistaken for a plotted scene.
    private func archive(_ run:inout FilmSeriesProgress,index:Int,place:String,sets:[String:DirectorScenery]?,
                         bank:[FilmEpisodeSetArchive.Entry]? = nil,legacyBank:[String:DirectorScenery]? = nil,
                         manifest:URL,library:DocumentLibrary) throws {
        let folder = run.folder(in:manifest), episode = run.plan.episodes[index]
        try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true)
        var p = Project(name:episode.title)
        p.fps = 24
        p.duration = Double(episode.seconds)
        let end = episode.seconds*24
        let cuts = [0..<(end/3),(end/3)..<(2*end/3),(2*end/3)..<end]
        let markers = cuts.enumerated().map { i,cut in
            Marker(time:p.frameClock.seconds(cut.lowerBound),name:"镜 \(i+1)")
        }
        p.markers = markers
        if let used = sets?[place] {
            try DirectorStage.stageLocations([place,place,place],cuts:cuts,in:&p,originalSets:[place:used])
        }
        let continuity = Project.ProductionSource.StoryState(
            actors:[.init(id:actorID,name:role.name,design:role.design,endX:32)],
            locations:[place],props:[],ending:["林舟留在这里"])
        p.productionSource = .init(text:"小说成片：\(episode.seconds)秒，"+episode.body,shots:cuts.enumerated().map { i,cut in
            .init(marker:markers[i].id,frames:cut,source:[],canReframe:false)
        },storyState:continuity)
        let reservation = try library.stagePublication(p)
        let seed = FilmEpisodeReviewSeed(starts:cuts.map(\.lowerBound)+[end],reviewShots:[],
                                         storyReservation:false,compareMix:false,previewFrames:[])
        run.pendingPublication = .init(plan:run.plan.id,kind:.episode,index:index,reservation:reservation,seed:seed)
        if sets != nil {
            let data = try PropertyListEncoder().encode(CastBank(artDirection:"同书：钢蓝夜色",
                actors:[.init(role:role,identity:actorID,parts:DirectorFixture.drawing)],sets:legacyBank,locationBank:bank))
            let receipt = try FilmEpisodeCastStore.stage(data,series:run.plan.id,episode:index,
                                                         publication:reservation,project:p,in:folder)
            run.pendingPublication?.castReceipt = receipt
            run.pendingPublication?.castStory = continuity
            let sealed = try FilmEpisodeCastStore.validatePending(receipt,series:run.plan.id,episode:index,
                                                                 publication:reservation,story:continuity,in:folder,library:library)
            if let following = try FilmEpisodeSetArchive.recorded(in:sealed) {
                let prior = try run.predecessorCast(before:index,in:folder,library:library)
                let inherited = try prior.map { try FilmEpisodeSetArchive.entries(in:$0) } ?? []
                try FilmEpisodeSetArchive.requireSuccessor(following,of:inherited,episode:index)
            }
        }
        try PropertyListEncoder().encode(run).write(to:manifest,options:.atomic)
        try run.adoptPublication(library.publish(reservation))
        try PropertyListEncoder().encode(run).write(to:manifest,options:.atomic)
        try library.finishPublication(reservation)
    }
}

extension EpisodeSceneContinuityTests {
    private func canonical(_ art:DirectorScenery) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return try encoder.encode(art)
    }

    func testSeriesRevisitUsesAcceptedSetAndOnlyUnseenPlaceGetsNewArt() throws {
        let root = try newRoot()
        defer { try? FileManager.default.removeItem(at:root) }
        let story = try plan(), manifest = root.appendingPathComponent("episodes.plist")
        let library = DocumentLibrary(directory:root.appendingPathComponent("Projects"))
        var progress = FilmSeriesProgress(plan:story,combine:false)
        let folder = progress.folder(in:manifest)
        let oldA = try plate("钟楼",tint:"213857")
        let newB = try plate("车门",tint:"615145")
        let newC = try plate("渡口",tint:"273B45",offset:11)
        let fakeA = try plate("错版钟楼",tint:"8A374B",offset:29)

        let markedA = try FilmEpisodeSetArchive.authored(in:"小说成片："+story.episodes[0].body)
        let bankA = try FilmEpisodeSetArchive.freeze(episode:0,authored:markedA,places:[a,a,a],
                                                      current:[a:oldA],inherited:[])
        XCTAssertEqual(bankA.map(\.name),[a])
        XCTAssertEqual(bankA.map(\.originEpisode),[0])
        try archive(&progress,index:0,place:a,sets:[a:oldA],bank:bankA,manifest:manifest,library:library)

        // Episode 2 has an actually new set, not a return to episode 1.
        let markedB = try FilmEpisodeSetArchive.authored(in:"小说成片："+story.episodes[1].body)
        let inheritedFromA = try XCTUnwrap(progress.predecessorCast(before:1,in:folder,library:library))
        let firstBank = try FilmEpisodeSetArchive.entries(in:inheritedFromA)
        XCTAssertTrue(try FilmEpisodeSetArchive.reuse(authored:markedB,places:[b],inherited:firstBank).isEmpty)
        let bankAB = try FilmEpisodeSetArchive.freeze(episode:1,authored:markedB,places:[b,b,b],
                                                       current:[b:newB],inherited:firstBank)
        XCTAssertEqual(Dictionary(uniqueKeysWithValues:bankAB.map { ($0.name,$0.originEpisode) }),[a:0,b:1])
        try archive(&progress,index:1,place:b,sets:[b:newB],bank:bankAB,legacyBank:[a:fakeA,b:newB],
                    manifest:manifest,library:library)

        // The real series queue starts from the exact previous accepted
        // document/Cast receipt, not a title search or loose sets map.
        let cold = try PropertyListDecoder().decode(FilmSeriesProgress.self,from:Data(contentsOf:manifest))
        let incoming = try XCTUnwrap(cold.predecessorCast(before:2,in:folder,library:library))
        let second = try PropertyListDecoder().decode(CastBank.self,from:incoming)
        let routed = try FilmEpisodeSetArchive.entries(in:incoming)
        XCTAssertNotEqual(try canonical(XCTUnwrap(second.sets?[a])),try canonical(oldA))
        let markedAC = try FilmEpisodeSetArchive.authored(in:"小说成片："+story.episodes[2].body)
        XCTAssertEqual(Set(markedAC),Set([a,c]))
        let selected = try FilmEpisodeSetArchive.reuse(authored:markedAC,places:[a,c,a],inherited:routed)
        XCTAssertEqual(Set(selected.keys),Set([a]))
        XCTAssertEqual(try canonical(XCTUnwrap(selected[a])),try canonical(oldA))
        XCTAssertNil(selected[c])
        try FilmEpisodeSetArchive.requireCurrent(selected,current:[a:oldA,c:newC])
        XCTAssertThrowsError(try FilmEpisodeSetArchive.requireCurrent(selected,current:[a:fakeA,c:newC]))
        XCTAssertThrowsError(try FilmEpisodeSetArchive.requireCurrent(selected,current:[c:newC]))
        let modelOnly = try FilmEpisodeSetArchive.freeze(episode:2,authored:[],places:[a],
                                                          current:[a:fakeA],inherited:routed)
        XCTAssertEqual(modelOnly.map(\.identity),routed.map(\.identity),
                       "An untagged model-inferred title cannot replace the authentic historical entry")
        XCTAssertThrowsError(try FilmEpisodeSetArchive.reuse(authored:markedAC,places:[a,c,a],inherited:routed,
                                                               requirements:[a:.init(foreground:["不存在的楼梯"])]))
        XCTAssertThrowsError(try FilmEpisodeSetArchive.freeze(episode:2,authored:markedAC,places:[a,c,a],
                                                                 current:[a:fakeA,c:newC],inherited:routed),
                             "A newly drafted substitute must not replace already accepted scene art")

        let accepted = selected.merging([c:newC]) { kept,_ in kept }
        let bankABC = try FilmEpisodeSetArchive.freeze(episode:2,authored:markedAC,places:[a,c,a],
                                                        current:accepted,inherited:routed)
        XCTAssertEqual(Dictionary(uniqueKeysWithValues:bankABC.map { ($0.name,$0.originEpisode) }),[a:0,b:1,c:2])
        try FilmEpisodeSetArchive.requireSuccessor(bankABC,of:routed,episode:2)
        XCTAssertThrowsError(try FilmEpisodeSetArchive.requireSuccessor(bankABC.filter { $0.name != a },
                                                                         of:routed,episode:2))
        let mistaken = FilmEpisodeSetArchive.Entry(name:a,originEpisode:0,drawing:fakeA,
                                                     identity:try FilmEpisodeSetArchive.fingerprint(fakeA))
        XCTAssertThrowsError(try FilmEpisodeSetArchive.requireSuccessor([mistaken]+bankABC.filter { $0.name != a },
                                                                         of:routed,episode:2))
        XCTAssertThrowsError(try FilmEpisodeSetArchive.reuse(authored:[a],places:[b,c],inherited:routed),
                             "The planner must not silently drop a literal authored place")

        // Check editable layers and the actual A/C/A exposure gates, not
        // an image caption claiming that the station was reused.
        var p = Project(name:"跨集返回原站台")
        p.fps = 24; p.duration = 6
        try DirectorStage.stageLocations([a,c,a],cuts:[0..<48,48..<96,96..<144],in:&p,originalSets:accepted)
        let final = try ProjectFile.decode(JSONEncoder().encode(p))
        let station = try XCTUnwrap(final.layers.first { $0.name == a+" · 钟楼遮片" })
        let shore = try XCTUnwrap(final.layers.first { $0.name == c+" · 渡口遮片" })
        let sourceStation = try XCTUnwrap(try oldA.layers().first { $0.name == "钟楼遮片" })
        XCTAssertEqual(station.art,sourceStation.art)
        XCTAssertEqual(station.maskStencils.count,1)
        let cutout = try XCTUnwrap(station.maskStencils.first)
        XCTAssertEqual(cutout.operation,.subtract)
        XCTAssertNotNil(final.layer(cutout.source)?.art)
        for (f,showsStation) in [(0,true),(47,true),(48,false),(95,false),(96,true),(143,true)] {
            let pose = Pose(project:final,time:final.frameClock.seconds(f))
            XCTAssertEqual(pose.isVisible(station),showsStation,"F\(f)")
            XCTAssertEqual(pose.isVisible(shore),!showsStation,"F\(f)")
        }
    }

    func testSeriesSetPredecessorFailsClosedOnMissingOrForeignArchive() throws {
        let root = try newRoot()
        defer { try? FileManager.default.removeItem(at:root) }
        let story = try plan(), manifest = root.appendingPathComponent("episodes.plist")
        let library = DocumentLibrary(directory:root.appendingPathComponent("Projects"))
        var progress = FilmSeriesProgress(plan:story,combine:false)
        let folder = progress.folder(in:manifest)
        let oldA = try plate("钟楼",tint:"213857"), nextB = try plate("车门",tint:"615145")
        let bankA = try FilmEpisodeSetArchive.freeze(episode:0,authored:[a],places:[a],
                                                      current:[a:oldA],inherited:[])
        try archive(&progress,index:0,place:a,sets:[a:oldA],bank:bankA,manifest:manifest,library:library)
        let bankAB = try FilmEpisodeSetArchive.freeze(episode:1,authored:[b],places:[b],
                                                       current:[b:nextB],inherited:bankA)
        try archive(&progress,index:1,place:b,sets:[b:nextB],bank:bankAB,manifest:manifest,library:library)
        let prior = try XCTUnwrap(progress.deliveries.first)
        let previous = try XCTUnwrap(progress.deliveries.last)
        let bytes = try XCTUnwrap(progress.predecessorCast(before:2,in:folder,library:library))

        // Both books use exactly the same headings and sets: the old archive
        // still cannot cross its author-created series identity.
        let otherStory = try plan()
        XCTAssertEqual(otherStory.episodes.map(\.title),story.episodes.map(\.title))
        XCTAssertNotEqual(otherStory.id,story.id)
        var foreign = FilmSeriesProgress(plan:otherStory,combine:false)
        foreign.deliveries = progress.deliveries
        XCTAssertThrowsError(try foreign.predecessorCast(before:2,in:folder,library:library))
        var wrongEpisode = progress
        wrongEpisode.deliveries[1] = .init(episode:1,document:prior.document,
                                           documentIdentity:prior.documentIdentity,castReceipt:prior.castReceipt,
                                           story:prior.story)
        XCTAssertThrowsError(try wrongEpisode.predecessorCast(before:2,in:folder,library:library))

        // Quoted location labels are not authored scene markers. A
        // legacy rolling same-name map cannot authorize reuse either.
        let spoken = try FilmAgentStory.VoicePlan.parse("小说成片：林舟说：“【旧站台】”。")
        XCTAssertTrue(try FilmEpisodeSetArchive.authored(in:spoken.story).isEmpty)
        let typed = try FilmEpisodeSetArchive.entries(in:bytes)
        XCTAssertTrue(try FilmEpisodeSetArchive.reuse(authored:[],places:[a],inherited:typed).isEmpty)
        let legacy = CastBank(artDirection:"旧档",actors:[.init(role:role,identity:actorID,parts:DirectorFixture.drawing)],
                              sets:[a:oldA])
        let unbound = try FilmEpisodeSetArchive.entries(in:PropertyListEncoder().encode(legacy))
        XCTAssertTrue(unbound.isEmpty)
        XCTAssertTrue(try FilmEpisodeSetArchive.reuse(authored:[a],places:[a],inherited:unbound).isEmpty)
        let firstA = try XCTUnwrap(typed.first { $0.name == a })
        let badHash = FilmEpisodeSetArchive.Entry(name:a,originEpisode:firstA.originEpisode,
                                                  drawing:nextB,identity:firstA.identity)
        XCTAssertThrowsError(try FilmEpisodeSetArchive.reuse(authored:[a],places:[a],inherited:[badHash]))
        let wrongOrigin = FilmEpisodeSetArchive.Entry(name:a,originEpisode:2,drawing:firstA.drawing,identity:firstA.identity)
        XCTAssertThrowsError(try FilmEpisodeSetArchive.freeze(episode:2,authored:[a],places:[a],current:[a:oldA],
                                                                 inherited:[wrongOrigin]))
        let source = try XCTUnwrap(library.list().first { $0.id == previous.document }?.url)
        let missingSource = root.appendingPathComponent("Original-Source.animuse")
        try FileManager.default.moveItem(at:source,to:missingSource)
        XCTAssertThrowsError(try progress.predecessorCast(before:2,in:folder,library:library),
                             "Correct archived art cannot authorize reuse after its accepted source document disappears")
        try FileManager.default.moveItem(at:missingSource,to:source)
        XCTAssertEqual(try progress.predecessorCast(before:2,in:folder,library:library),bytes)

        let receipt = try XCTUnwrap(previous.castReceipt)
        let dir = folder.appendingPathComponent(".episode-cast")
        let candidates = try FileManager.default.contentsOfDirectory(at:dir,includingPropertiesForKeys:nil)
        let file = try XCTUnwrap(candidates.first { $0.lastPathComponent.lowercased().contains(receipt.token.uuidString.lowercased()) })
        let backup = root.appendingPathComponent("Interrupted-Cast.bin")
        let original = try Data(contentsOf:file), manifestBytes = try Data(contentsOf:manifest)
        try FileManager.default.moveItem(at:file,to:backup)
        XCTAssertThrowsError(try progress.predecessorCast(before:2,in:folder,library:library))
        XCTAssertEqual(try Data(contentsOf:backup),original)
        XCTAssertEqual(try Data(contentsOf:manifest),manifestBytes,"No fallback publication should rewrite accepted receipts")
        XCTAssertEqual(library.list().count,2)
    }
}
