import Foundation
import XCTest
@testable import Animuse

/// Cold-file handoff coverage. Every test uses a private temporary library,
/// not the application's project shelf, network, real TTS, or movie renderer.
final class EpisodePublicationRecoveryTests: XCTestCase {
    private func sandbox() throws -> URL {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("Episode-Publication-"+UUID().uuidString,isDirectory:true)
        try FileManager.default.createDirectory(at:root,withIntermediateDirectories:true)
        return root
    }

    private func novel() throws -> FilmEpisodePlan {
        let plan = try FilmEpisodePlan(
            """
            第一章 车站
            【站台】林舟走到灯柱边。林舟捡起铜钥匙。林舟将钥匙收好。
            第二章 车厢
            【车厢】林舟登上列车。林舟拿着铜钥匙寻找箱子。林舟认出锁上的花纹。
            """
        )
        XCTAssertEqual(plan.episodes.count,2)
        return plan
    }

    private func scene(_ episode:FilmEpisodePlan.Episode,actorID:UUID = UUID(),
                       carry:Bool = true) throws -> (Project,FilmEpisodeReviewSeed) {
        var p = Project(name:episode.title)
        p.fps = 24
        p.duration = Double(episode.seconds)
        let count = episode.seconds*24
        let cuts = [0..<(count/3),(count/3)..<(count*2/3),(count*2/3)..<count]
        let markers = cuts.enumerated().map { i,cut in
            Marker(time:p.frameClock.seconds(cut.lowerBound),name:"镜 \(i+1)")
        }
        p.markers = markers
        let actor = Layer(id:actorID,name:"林舟",kind:.group)
        let ink = VectorArt(shapes:[.init(fillHex:"#D7A647",commands:Shapes.rect(.init(minX:100,minY:120,maxX:142,maxY:132)))])
        var prop = Layer(name:"铜钥匙",kind:.vector,art:ink,bounds:ink.bounds,tags:["film-prop:铜钥匙"])
        prop.anim.x.setKey(time:p.frameClock.seconds(cuts[1].lowerBound+3),value:32,easing:.linear)
        p.layers = [actor,prop]
        let place = carry ? "站台" : "车厢"
        let story = Project.ProductionSource.StoryState(
            actors:[.init(id:actor.id,name:"林舟",design:"蓝外衣",endX:42)],locations:[place],
            props:[.init(name:"铜钥匙",location:place,holder:"林舟")],
            ending:["林舟收好铜钥匙"],opened:carry ? [.init(id:"lock_mark",event:"钥匙上的花纹")] : [],
            resolved:carry ? [] : ["lock_mark"])
        p.productionSource = .init(text:"小说成片：\(episode.seconds)秒，"+episode.body,shots:cuts.enumerated().map { i,cut in
            .init(marker:markers[i].id,frames:cut,source:[],canReframe:false,
                  actingFrames:i == 1 ? [cut.lowerBound+3] : nil)
        },storyState:story)
        let seed = FilmEpisodeReviewSeed(starts:cuts.map(\.lowerBound)+[count],reviewShots:[2],
                                         storyReservation:false,compareMix:false,previewFrames:[cuts[1].lowerBound+3])
        try ProjectFile.validate(p)
        return (p,seed)
    }

    private func roundTrip<T:Codable>(_ value:T) throws -> T {
        try PropertyListDecoder().decode(T.self,from:PropertyListEncoder().encode(value))
    }

    func testPublicationReopensBeforeAndAfterFirstDocumentWrite() throws {
        let root = try sandbox()
        defer { try? FileManager.default.removeItem(at:root) }
        let plan = try novel()
        let (project,_) = try scene(plan.episodes[0])
        let library = DocumentLibrary(directory:root)
        let reservation = try library.stagePublication(project)
        let journal = root.appendingPathComponent("reservation.plist")
        try PropertyListEncoder().encode(reservation).write(to:journal,options:.atomic)
        func savedReservation() throws -> DocumentLibrary.Publication {
            try PropertyListDecoder().decode(DocumentLibrary.Publication.self,from:Data(contentsOf:journal))
        }

        // Interruption immediately before writing the visible project. A
        // fresh library can finish the already staged bytes, not start a
        // second model, TTS or name-based project lookup.
        XCTAssertTrue(library.list().isEmpty)
        let afterPrewrite = DocumentLibrary(directory:root)
        let first = try afterPrewrite.publish(savedReservation())
        XCTAssertTrue(first.inserted)
        XCTAssertEqual(first.handle.id,reservation.id)
        XCTAssertEqual(first.project,project)
        XCTAssertEqual(afterPrewrite.list().map(\.id),[reservation.id])

        // Interruption after the visible save but before writing its
        // manifest receipt. Reopening the same reservation must not write
        // a second revision, regenerate the scene, or insert another doc.
        let before = try afterPrewrite.openSnapshot(id:reservation.id).2
        let afterPostwrite = DocumentLibrary(directory:root)
        let second = try afterPostwrite.publish(savedReservation())
        XCTAssertFalse(second.inserted)
        XCTAssertEqual(second.handle.id,first.handle.id)
        XCTAssertEqual(second.bytes,before)
        XCTAssertEqual(second.project.productionSource,project.productionSource)
        XCTAssertEqual(second.project.layers,project.layers)
        XCTAssertEqual(afterPostwrite.list().map(\.id),[reservation.id])
    }

    func testPublicationConflictPreservesEditedAndCorruptFiles() throws {
        let root = try sandbox()
        defer { try? FileManager.default.removeItem(at:root) }
        let plan = try novel()
        let (p,_) = try scene(plan.episodes[0])
        let library = DocumentLibrary(directory:root)
        let reservation = try roundTrip(library.stagePublication(p))
        _ = try library.publish(reservation)
        let (reopened,handle) = try library.open(id:reservation.id)
        var edited = reopened
        edited.layers[1].anim.x.setKey(time:1,value:356,easing:.linear)
        let editedBytes = try library.save(edited,to:handle)
        let url = try XCTUnwrap(library.list().first?.url)

        let next = DocumentLibrary(directory:root)
        XCTAssertThrowsError(try next.publish(reservation))
        XCTAssertEqual(try Data(contentsOf:url),editedBytes,"Never repair an old receipt by overwriting the editor's project")
        XCTAssertEqual(next.list().map(\.id),[reservation.id])

        let corrupt = Data("not a project; must remain for diagnosis".utf8)
        try corrupt.write(to:url,options:.atomic)
        XCTAssertThrowsError(try DocumentLibrary(directory:root).publish(reservation))
        XCTAssertEqual(try Data(contentsOf:url),corrupt)
        XCTAssertEqual(next.list().map(\.id),[reservation.id])
        try next.delete(id:reservation.id)
        XCTAssertThrowsError(try DocumentLibrary(directory:root).publish(reservation))
        XCTAssertTrue(next.list().isEmpty,"A previously committed file removed by the user must not be resurrected")
    }
}

extension EpisodePublicationRecoveryTests {
    func testSeriesManifestAdoptsTwoEpisodesWithoutRestagingOrLosingContinuity() throws {
        let root = try sandbox()
        defer { try? FileManager.default.removeItem(at:root) }
        let plan = try novel()
        let docs = root.appendingPathComponent("Projects",isDirectory:true)
        let manifest = root.appendingPathComponent("episodes.plist")
        let packages = root.appendingPathComponent("Packages",isDirectory:true)
        try FileManager.default.createDirectory(at:packages,withIntermediateDirectories:true)
        var progress = FilmSeriesProgress(plan:plan,combine:false)

        func save(_ value:FilmSeriesProgress) throws {
            try PropertyListEncoder().encode(value).write(to:manifest,options:.atomic)
        }
        func reload() throws -> FilmSeriesProgress {
            try PropertyListDecoder().decode(FilmSeriesProgress.self,from:Data(contentsOf:manifest))
        }
        func remaining(_ value:FilmSeriesProgress) -> Set<Int> {
            Set(value.plan.episodes.indices).subtracting(value.deliveries.map(\.episode))
        }

        let actorID = UUID()
        for index in plan.episodes.indices {
            let original = DocumentLibrary(directory:docs)
            let (project,seed) = try scene(plan.episodes[index],actorID:actorID,carry:index == 0)
            let reservation = try original.stagePublication(project)
            progress.pendingPublication = .init(plan:plan.id,kind:.episode,index:index,
                                                reservation:reservation,seed:seed)
            try save(progress)
            let pendingBytes = try Data(contentsOf:manifest)

            if index == 0 {
                // The actual document write succeeded. Simulate a stop
                // before saving its manifest completion, not a failed render.
                XCTAssertTrue(try original.publish(reservation).inserted)
                XCTAssertEqual(try Data(contentsOf:manifest),pendingBytes)
            }

            var recovered = try reload()
            XCTAssertEqual(recovered.deliveries.count,index)
            let pending = try XCTUnwrap(recovered.pendingPublication)
            let restarted = DocumentLibrary(directory:docs)
            let stored = try restarted.publish(pending.reservation)
            XCTAssertEqual(stored.inserted,index == 1,"Only the pre-write stop should create the reserved project")
            XCTAssertEqual(stored.handle.id,reservation.id)
            XCTAssertEqual(stored.project,project)

            // A real same-library receipt for other bytes has no right to
            // adopt this pending episode, even if its display name matches.
            var wrong = recovered
            let wrongRoot = root.appendingPathComponent("Wrong-\(index)",isDirectory:true)
            let other = DocumentLibrary(directory:wrongRoot)
            var alternate = project
            alternate.layers[1].anim.x.setKey(time:1,value:121,easing:.linear)
            let foreign = try other.publish(other.stagePublication(alternate))
            XCTAssertThrowsError(try wrong.adoptPublication(foreign))
            let sameIDWrongBytes = DocumentLibrary.PublishedDocument(project:foreign.project,handle:stored.handle,
                                                                      bytes:foreign.bytes,inserted:false)
            XCTAssertThrowsError(try wrong.adoptPublication(sameIDWrongBytes))
            XCTAssertEqual(wrong.deliveries.count,index)
            XCTAssertEqual(wrong.pendingPublication?.reservation.id,reservation.id)
            XCTAssertEqual(try Data(contentsOf:manifest),pendingBytes)
            XCTAssertEqual(try restarted.openSnapshot(id:reservation.id).2,stored.bytes)

            var wrongPlan = recovered
            wrongPlan.pendingPublication = .init(plan:UUID(),kind:.episode,index:index,
                                                 reservation:reservation,seed:seed)
            XCTAssertThrowsError(try wrongPlan.adoptPublication(stored))
            XCTAssertEqual(wrongPlan.deliveries.count,index)
            XCTAssertEqual(try Data(contentsOf:manifest),pendingBytes)

            var wrongCuts = recovered
            let drifted = FilmEpisodeReviewSeed(starts:[0,seed.starts[1]+1,seed.starts[2],seed.starts[3]],
                                                reviewShots:seed.reviewShots,storyReservation:false,compareMix:false,
                                                previewFrames:seed.previewFrames)
            wrongCuts.pendingPublication = .init(plan:plan.id,kind:.episode,index:index,
                                                 reservation:reservation,seed:drifted)
            XCTAssertThrowsError(try wrongCuts.adoptPublication(stored))
            XCTAssertEqual(wrongCuts.deliveries.count,index)

            try recovered.adoptPublication(stored)
            XCTAssertNil(recovered.pendingPublication)
            XCTAssertThrowsError(try recovered.adoptPublication(stored),"A completed reservation cannot be adopted twice")
            XCTAssertEqual(recovered.deliveries.map(\.episode),Array(0...index))
            let episode = try XCTUnwrap(recovered.deliveries.last)
            XCTAssertEqual(episode.document,reservation.id)
            XCTAssertEqual(episode.documentIdentity,reservation.identity)
            XCTAssertEqual(episode.story,project.productionSource?.storyState)
            XCTAssertEqual(episode.seed?.starts,seed.starts)
            XCTAssertEqual(episode.seed?.previewFrames,seed.previewFrames)
            XCTAssertEqual(episode.seed?.reviewShots,seed.reviewShots)
            XCTAssertEqual(episode.seed?.compareMix,seed.compareMix)
            XCTAssertTrue(episode.reviewPending,"An editable save is not approval of the final picture or sound")
            XCTAssertNil(episode.movieDigest)
            XCTAssertFalse(remaining(recovered).contains(index))

            try save(recovered)
            try restarted.finishPublication(pending.reservation)
            progress = try reload()
            XCTAssertEqual(Set(restarted.list().map(\.id)),Set(progress.deliveries.map(\.document)))

            // Freezing the exact trusted document is local work; no model
            // or synthesis is called to recreate its saved tracks or seeds.
            let file = packages.appendingPathComponent(progress.fileName(index,movie:false))
            let digest = try FilmSeriesPackageReceipt.resolve(file:file,delivery:episode,sourceDirectory:packages) {
                try restarted.open(id:episode.document).0
            }
            let pack = try ProjectPack.loadSources(FilmSeriesPackageReceipt.boundData(file,digest:digest))
            XCTAssertEqual(pack.project,project)
            XCTAssertEqual(pack.project.layers[1].anim.x,project.layers[1].anim.x)
            XCTAssertEqual(pack.project.productionSource?.cuts(in:pack.project),project.productionSource?.cuts(in:project))
        }

        let states = progress.deliveries.compactMap(\.story)
        XCTAssertEqual(states.count,2)
        XCTAssertEqual(states.compactMap { $0.actors.first?.id },[actorID,actorID])
        XCTAssertEqual(FilmSeriesContinuity.knownHolders(states),["铜钥匙":"林舟"])
        XCTAssertEqual(FilmSeriesContinuity.openThreads(Array(states.prefix(1))),["lock_mark":"钥匙上的花纹"])
        XCTAssertTrue(FilmSeriesContinuity.openThreads(states).isEmpty)
        XCTAssertTrue(remaining(progress).isEmpty,"No persisted episode may enter the model or TTS branch again")
        XCTAssertFalse(progress.finished,"The recovered series still needs local export and media review")
    }
}
