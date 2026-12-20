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


extension EpisodePublicationRecoveryTests {
    private func castDrawings() -> (profile:[DirectorPart],front:[DirectorPart],mouths:[[VectorShape]]) {
        let base = DirectorFixture.drawing
        let mouths:[[VectorShape]] = [2.0,4,7,10].map { height in
            let r = Rect(minX:-11,minY:-317-height/2,maxX:11,maxY:-317+height/2)
            return [.init(fillHex:"#542238",commands:Shapes.rect(r))]
        }
        let front = base.map { part -> DirectorPart in
            guard part.joint == "头" else { return part }
            var redrawn = DirectorPart("头",0,-310,
                """
                FFCCAA M -39 -302 L -44 -339 Q -32 -363 0 -361 Q 31 -363 43 -338 L 37 -301 Z
                221100 M -24 -335 L -17 -342 L -10 -336 L -17 -330 Z
                221100 M 9 -336 L 17 -342 L 25 -334 L 16 -330 Z
                """)
            redrawn.frontMouths = mouths
            return redrawn
        }
        return (base,front,mouths)
    }
}

extension EpisodePublicationRecoveryTests {
    // Shape of the private Cast plist: no transport, approval, media bytes,
    // source paths or draft dialogue. The store must decode it independently.
    private struct CastFixture: Codable {
        struct Actor: Codable {
            let role: DirectorBoard.Role
            let parts:[DirectorPart]
            let mouths:[[VectorShape]]?
            let identity:UUID
            let facingRight:Bool
            var angles:[DirectorBoard.ActorAngle:[DirectorPart]]
            var modelParts:[DirectorPart]? = nil
            var wardrobe:[String:String]? = nil
        }
        let artDirection:String
        var actors:[Actor]
    }

    private func makeCast(actorID:UUID) throws -> CastFixture {
        let ink = castDrawings()
        try DirectorIdentityAnchor(parts:ink.profile).validateAngle(ink.front,against:ink.profile)
        try DirectorDrawing.Speaking.requireFrontMouths(true,in:ink.front)
        return .init(artDirection:"本集原画：低饱和夜景",actors:[
            .init(role:.init(name:"林舟",design:"蓝外衣"),parts:ink.profile,mouths:ink.mouths,
                  identity:actorID,facingRight:true,angles:[.front:ink.front])
        ])
    }

    func testEpisodeCastPublicationOnlyRestoresExactAcceptedPredecessor() throws {
        let root = try sandbox()
        defer { try? FileManager.default.removeItem(at:root) }
        let plan = try novel(), actorID = UUID()
        let folder = root.appendingPathComponent(plan.id.uuidString,isDirectory:true)
        try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true)
        let (project,seed) = try scene(plan.episodes[0],actorID:actorID)
        let original = DocumentLibrary(directory:root.appendingPathComponent("Projects"))
        let publication = try original.stagePublication(project)
        let encodedCast = try PropertyListEncoder().encode(makeCast(actorID:actorID))
        let receipt = try FilmEpisodeCastStore.stage(encodedCast,series:plan.id,episode:0,
                                                     publication:publication,project:project,in:folder)
        var pending = FilmSeriesProgress(plan:plan,combine:false)
        pending.pendingPublication = .init(plan:plan.id,kind:.episode,index:0,reservation:publication,seed:seed)
        pending.pendingPublication?.castReceipt = receipt
        pending.pendingPublication?.castStory = project.productionSource?.storyState
        let journal = root.appendingPathComponent("episodes.plist")
        let savedPending = try PropertyListEncoder().encode(pending)
        try savedPending.write(to:journal,options:.atomic)
        _ = try original.publish(publication)
        // Crash after the real document write. Nothing has updated the
        // user's manifest, and the next process may not pick a loose cast.
        XCTAssertEqual(try Data(contentsOf:journal),savedPending)
        var recovered = try PropertyListDecoder().decode(FilmSeriesProgress.self,from:Data(contentsOf:journal))
        let cold = DocumentLibrary(directory:root.appendingPathComponent("Projects"))
        let published = try cold.publish(try XCTUnwrap(recovered.pendingPublication?.reservation))
        XCTAssertFalse(published.inserted)
        let stagedCast = try XCTUnwrap(recovered.pendingPublication?.castReceipt)
        XCTAssertEqual(try FilmEpisodeCastStore.validatePending(stagedCast,series:plan.id,episode:0,publication:publication,
                                                                story:published.project.productionSource?.storyState,
                                                                in:folder,library:cold),encodedCast)
        try recovered.adoptPublication(published)
        XCTAssertNil(recovered.pendingPublication)
        let delivered = try XCTUnwrap(recovered.deliveries.first)
        XCTAssertEqual(delivered.document,publication.id)
        XCTAssertNotNil(delivered.castReceipt)
        try PropertyListEncoder().encode(recovered).write(to:journal,options:.atomic)
        try cold.finishPublication(publication)

        let final = try PropertyListDecoder().decode(FilmSeriesProgress.self,from:Data(contentsOf:journal))
        XCTAssertNil(try final.predecessorCast(before:0,in:folder,library:cold))
        let trusted = try XCTUnwrap(final.predecessorCast(before:1,in:folder,library:cold))
        XCTAssertEqual(trusted,encodedCast,"Restore exact accepted vector art, not a re-encoded or name-matched replacement")
        let cast = try PropertyListDecoder().decode(CastFixture.self,from:trusted)
        XCTAssertEqual(cast.actors.map(\.identity),[actorID])
        XCTAssertEqual(cast.actors.first?.role.name,"林舟")
        XCTAssertEqual(cast.actors.first?.angles[.front]?.first(where:{ $0.joint == "头" })?.frontMouths,
                       castDrawings().mouths)
        XCTAssertEqual(try cold.openSnapshot(id:publication.id).2,published.bytes)

        var old = FilmSeriesProgress(plan:plan,combine:false)
        old.deliveries = [.init(episode:0,document:publication.id,story:project.productionSource?.storyState)]
        let oldOnDisk = try roundTrip(old)
        XCTAssertNil(try oldOnDisk.predecessorCast(before:1,in:folder,library:cold),
                     "An old unbound delivery never gains reuse simply because cast art exists beside it")
        var other = FilmSeriesProgress(plan:try novel(),combine:false)
        other.deliveries = final.deliveries
        XCTAssertThrowsError(try other.predecessorCast(before:1,in:folder,library:cold))

        let manifest = try PropertyListSerialization.propertyList(from:Data(contentsOf:journal),options:[],format:nil)
        let top = try XCTUnwrap(manifest as? [String:Any])
        let rows = try XCTUnwrap(top["deliveries"] as? [[String:Any]])
        let binding = try XCTUnwrap(rows.first?["castReceipt"] as? [String:Any])
        let allowed = Set(["series","episode","document","documentIdentity","token","castIdentity"])
        XCTAssertEqual(Set(binding.keys),allowed,"Only scoped identity data enters the manifest, never actor art, paths or media")
    }

    func testEpisodeCastRefusesSwapsAndInvisibleFrontMouthsWithoutOverwriting() throws {
        let root = try sandbox()
        defer { try? FileManager.default.removeItem(at:root) }
        let plan = try novel(), actorID = UUID(), library = DocumentLibrary(directory:root.appendingPathComponent("Projects"))
        let folder = root.appendingPathComponent(plan.id.uuidString,isDirectory:true)
        try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true)
        let (project,_) = try scene(plan.episodes[0],actorID:actorID)
        let publication = try library.stagePublication(project)
        let accepted = try makeCast(actorID:actorID)
        let bytes = try PropertyListEncoder().encode(accepted)
        let receipt = try FilmEpisodeCastStore.stage(bytes,series:plan.id,episode:0,publication:publication,project:project,in:folder)
        let stored = try library.publish(publication)
        let story = project.productionSource?.storyState
        func restore(series:UUID,episode:Int,document:String) throws -> Data {
            try FilmEpisodeCastStore.restore(receipt,series:series,preceding:episode,document:document,
                                            story:story,in:folder,library:library)
        }
        XCTAssertEqual(try restore(series:plan.id,episode:1,document:publication.id),bytes)
        XCTAssertThrowsError(try restore(series:UUID(),episode:1,document:publication.id))
        XCTAssertThrowsError(try restore(series:plan.id,episode:2,document:publication.id))
        XCTAssertThrowsError(try restore(series:plan.id,episode:1,document:"Unrelated-Document"))

        var hidden = accepted
        var front = try XCTUnwrap(hidden.actors[0].angles[.front])
        let head = try XCTUnwrap(front.firstIndex { $0.joint == "头" })
        var transparent = try XCTUnwrap(front[head].frontMouths)
        transparent[2][0].opacity = 0
        front[head].frontMouths = transparent
        hidden.actors[0].angles[.front] = front
        XCTAssertThrowsError(try DirectorDrawing.Speaking.requireFrontMouths(true,in:front))
        XCTAssertThrowsError(try FilmEpisodeCastStore.stage(PropertyListEncoder().encode(hidden),series:plan.id,
                                                             episode:0,publication:publication,project:project,in:folder))
        XCTAssertEqual(try restore(series:plan.id,episode:1,document:publication.id),bytes)

        let container = try PropertyListSerialization.propertyList(from:bytes,options:[],format:nil)
        var smuggled = try XCTUnwrap(container as? [String:Any])
        var actors = try XCTUnwrap(smuggled["actors"] as? [[String:Any]])
        var role = try XCTUnwrap(actors[0]["role"] as? [String:Any])
        role["rawSpeech"] = Data([0x01,0x02,0x03])
        actors[0]["role"] = role
        smuggled["actors"] = actors
        let withBinary = try PropertyListSerialization.data(fromPropertyList:smuggled,format:.binary,options:0)
        XCTAssertThrowsError(try FilmEpisodeCastStore.stage(withBinary,series:plan.id,episode:0,
                                                             publication:publication,project:project,in:folder))

        func castFile(_ receipt:FilmEpisodeCastStore.Receipt,in folder:URL) throws -> URL {
            let matching = try FileManager.default.contentsOfDirectory(at:folder.appendingPathComponent(".episode-cast"),
                                                                       includingPropertiesForKeys:nil)
            let token = receipt.token.uuidString.lowercased()
            return try XCTUnwrap(matching.first { $0.lastPathComponent.lowercased().contains(token) })
        }

        // A second valid archive with the same project and role metadata is
        // not the accepted one. Preserve either substituted or corrupt bytes.
        let frozen = try castFile(receipt,in:folder)
        let originalFrozen = try Data(contentsOf:frozen)
        let decoyFolder = root.appendingPathComponent("Another-Cast",isDirectory:true)
            .appendingPathComponent(plan.id.uuidString,isDirectory:true)
        try FileManager.default.createDirectory(at:decoyFolder,withIntermediateDirectories:true)
        let other = CastFixture(artDirection:"另一个有效调色版本",actors:accepted.actors)
        let otherBytes = try PropertyListEncoder().encode(other)
        let decoy = try FilmEpisodeCastStore.stage(otherBytes,series:plan.id,episode:0,publication:publication,
                                                   project:project,in:decoyFolder)
        XCTAssertEqual(try FilmEpisodeCastStore.restore(decoy,series:plan.id,preceding:1,document:publication.id,
                                                        story:story,in:decoyFolder,library:library),otherBytes)
        let switched = try Data(contentsOf:castFile(decoy,in:decoyFolder))
        for substitute in [switched,originalFrozen + Data([0x00])] {
            try substitute.write(to:frozen,options:.atomic)
            XCTAssertThrowsError(try restore(series:plan.id,episode:1,document:publication.id))
            XCTAssertEqual(try Data(contentsOf:frozen),substitute,"Do not overwrite mismatched archive bytes")
        }
        try originalFrozen.write(to:frozen,options:.atomic)
        XCTAssertEqual(try restore(series:plan.id,episode:1,document:publication.id),bytes)

        var edited = project
        edited.layers[1].anim.x.setKey(time:1,value:340,easing:.linear)
        let editedBytes = try library.save(edited,to:stored.handle)
        XCTAssertThrowsError(try restore(series:plan.id,episode:1,document:publication.id))
        XCTAssertEqual(try library.openSnapshot(id:publication.id).2,editedBytes)
        XCTAssertEqual(try Data(contentsOf:frozen),originalFrozen)
    }
}

extension EpisodePublicationRecoveryTests {
    private func wardrobePlan(withHeader:Bool) throws -> FilmEpisodePlan {
        let script = """
            第一章 站台
            【站台】林舟靠近灯柱。林舟捡起钥匙。林舟等车。
            第二章 车厢
            【车厢】林舟登车。林舟望向车窗。林舟继续拿着钥匙。
            第三章 岸边
            【岸边】林舟下车。林舟去找箱子。林舟注意到水声。
            """
        let header = "第2集换装：林舟｜外衣 #AABBCC → #445566\n"
        return try FilmEpisodePlan((withHeader ? header : "")+script)
    }

    private func wardrobeCast(actorID:UUID) throws -> CastFixture.Actor {
        let illustrated = try XCTUnwrap(try makeCast(actorID:actorID).actors.first)
        // Only the authored wardrobe overlay is eligible. The SAME swatch
        // on the near arm is deliberately a trap for global palette edits.
        let arm = DirectorPart("近臂",0,-265,"AABBCC M -12 -274 L 12 -274 L 12 -42 L -12 -42 Z")
            .withLimb(.init(hinge:Vec2(0,-165),tip:Vec2(0,-65),end:Vec2(0,-45)))
        let outer = DirectorPart("外衣",0,-225,
            """
            AABBCC M -53 -266 L -2 -268 L -5 -134 L -48 -142 Z
            AABBCC M 2 -268 L 52 -263 L 48 -135 L 7 -139 Z
            """)
        func dressed(_ parts:[DirectorPart]) -> [DirectorPart] {
            parts.map { $0.joint == "近臂" ? arm : $0 }+[outer]
        }
        let main = dressed(illustrated.parts)
        let views = illustrated.angles.mapValues(dressed)
        try DirectorPartLayout.check(main)
        return .init(role:illustrated.role,parts:main,mouths:illustrated.mouths,identity:actorID,
                     facingRight:illustrated.facingRight,angles:views,modelParts:main)
    }

    func testExplicitWardrobeAcrossEpisodesPreservesRigArtAndAcceptedArchive() throws {
        let root = try sandbox()
        defer { try? FileManager.default.removeItem(at:root) }
        let plan = try wardrobePlan(withHeader:true)
        XCTAssertEqual(plan.episodes.count,3)
        XCTAssertNil(plan.episodes[0].wardrobe)
        XCTAssertNil(plan.episodes[2].wardrobe)
        let cue = try XCTUnwrap(plan.episodes[1].wardrobe)
        XCTAssertEqual(cue.actor,"林舟")
        XCTAssertFalse(plan.episodes.contains { $0.body.contains("#AABBCC") || $0.body.contains("换装：") },
                       "Locally authored palette controls are not screenplay or planner input")
        let actorID = UUID(), original = try wardrobeCast(actorID:actorID)
        XCTAssertEqual(cue.actor,original.role.name)
        let library = DocumentLibrary(directory:root.appendingPathComponent("Projects"))
        let manifest = root.appendingPathComponent("episodes.plist")
        var run = FilmSeriesProgress(plan:plan,combine:false)
        let folder = run.folder(in:manifest)
        try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true)

        func archive(_ actor:CastFixture.Actor,index:Int) throws -> (bytes:Data,project:Project,rig:DirectorStage.Rig) {
            var (p,seed) = try scene(plan.episodes[index],actorID:actorID,carry:index == 0)
            p.layers.removeAll { $0.id == actorID }
            let rig = try DirectorStage.install(.drawing(actor.parts),name:actor.role.name,index:0,
                                                original:Project(),into:&p)
            let wardrobeProof:FilmEpisodeWardrobeProof?
            if let requested = plan.episodes[index].wardrobe {
                let prior = try XCTUnwrap(run.deliveries.last?.castReceipt)
                let proof = FilmEpisodeWardrobeProof(cue:requested,actorIdentity:actor.identity,
                                                     predecessor:prior.castIdentity)
                _ = try proof.requireRole(in:[actor.role])
                _ = try proof.requireStory(p.productionSource?.storyState)
                XCTAssertThrowsError(try proof.requireRole(in:[.init(name:"阿远",design:actor.role.design)]))
                let (imposter,_) = try scene(plan.episodes[index],actorID:UUID(),carry:false)
                XCTAssertThrowsError(try proof.requireStory(imposter.productionSource?.storyState))
                wardrobeProof = proof
            } else { wardrobeProof = nil }
            let cast = try PropertyListEncoder().encode(CastFixture(artDirection:"原画：夜灯下的车站",actors:[actor]))
            let publication = try library.stagePublication(p)
            let receipt = try FilmEpisodeCastStore.stage(cast,series:plan.id,episode:index,publication:publication,
                                                         project:p,in:folder)
            run.pendingPublication = .init(plan:plan.id,kind:.episode,index:index,reservation:publication,seed:seed)
            run.pendingPublication?.castReceipt = receipt
            run.pendingPublication?.castStory = p.productionSource?.storyState
            run.pendingPublication?.wardrobeProof = wardrobeProof
            if let proof = wardrobeProof {
                var wrongPredecessor = run
                wrongPredecessor.pendingPublication?.wardrobeProof = .init(cue:proof.cue,actorIdentity:proof.actorIdentity,
                                                                           predecessor:receipt.castIdentity)
                XCTAssertThrowsError(try wrongPredecessor.checkedPendingPublication())
            }
            try PropertyListEncoder().encode(run).write(to:manifest,options:.atomic)
            _ = try FilmEpisodeCastStore.validatePending(receipt,series:plan.id,episode:index,publication:publication,
                                                         story:p.productionSource?.storyState,in:folder,library:library)
            try run.adoptPublication(library.publish(publication))
            try PropertyListEncoder().encode(run).write(to:manifest,options:.atomic)
            try library.finishPublication(publication)
            return (cast,p,rig)
        }

        let before = try archive(original,index:0)
        let beforeDelivery = try XCTUnwrap(run.deliveries.first)
        let beforeDocument = try library.openSnapshot(id:beforeDelivery.document).2
        let loaded = try XCTUnwrap(run.predecessorCast(before:1,in:folder,library:library))
        XCTAssertEqual(loaded,before.bytes)
        let accepted = try XCTUnwrap(PropertyListDecoder().decode(CastFixture.self,from:loaded).actors.first)
        let change = try DirectorWardrobe.apply([cue.recolor],to:accepted.parts,angles:accepted.angles)
        XCTAssertEqual(change.changedShapes,4,"Two coat contours in each of the two registered views")
        let savedModel = try XCTUnwrap(accepted.modelParts)
        let recoloredModel = try DirectorWardrobe.apply([cue.recolor],to:savedModel).parts
        let updated = CastFixture.Actor(role:accepted.role,parts:change.parts,mouths:accepted.mouths,
                                        identity:accepted.identity,facingRight:accepted.facingRight,
                                        angles:change.angles,modelParts:recoloredModel,
                                        wardrobe:[cue.recolor.part:cue.recolor.to])
        XCTAssertEqual(updated.identity,actorID)
        XCTAssertEqual(updated.role,original.role)
        XCTAssertEqual(updated.mouths,original.mouths)
        XCTAssertEqual(Set(updated.angles.keys),Set(original.angles.keys))

        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        func checkParts(_ source:[DirectorPart],_ changed:[DirectorPart]) throws {
            XCTAssertEqual(source.map(\.joint),changed.map(\.joint))
            for (a,b) in zip(source,changed) {
                if a.joint == "外衣" {
                    XCTAssertEqual(a.pivot,b.pivot)
                    XCTAssertEqual(a.art.shapes.map(\.commands),b.art.shapes.map(\.commands))
                    XCTAssertEqual(b.art.shapes.count,2)
                    XCTAssertTrue(b.art.shapes.allSatisfy { $0.fillHex.uppercased() == "#445566" })
                } else {
                    XCTAssertEqual(try encoder.encode(a),try encoder.encode(b),
                                   "Part \(a.joint), including skin, paths, anchors and any mouth bank, must not change")
                }
            }
        }
        try checkParts(original.parts,updated.parts)
        for view in original.angles.keys {
            try checkParts(XCTUnwrap(original.angles[view]),XCTUnwrap(updated.angles[view]))
        }
        try checkParts(savedModel,recoloredModel)
        try DirectorDrawing.Speaking.requireFrontMouths(true,in:XCTUnwrap(updated.angles[.front]))

        let next = try archive(updated,index:1)
        let a = before.project, b = next.project
        XCTAssertEqual(a.bones.map(\.head),b.bones.map(\.head))
        XCTAssertEqual(a.bones.map(\.length),b.bones.map(\.length))
        XCTAssertEqual(a.bones.map(\.restAngle),b.bones.map(\.restAngle))
        func boneIndex(_ id:UUID,_ p:Project) -> Int? { p.bones.firstIndex { $0.id == id } }
        // Independent installations allocate fresh bone UUIDs. Compare their
        // parent topology and the editable layer's binding addresses, not UUID equality.
        XCTAssertEqual(a.bones.map { $0.parentID.flatMap { boneIndex($0,a) } },
                       b.bones.map { $0.parentID.flatMap { boneIndex($0,b) } })
        let aArm = try XCTUnwrap(before.rig.joints["近臂"]), bArm = try XCTUnwrap(next.rig.joints["近臂"])
        let aCoat = try XCTUnwrap(before.rig.joints["外衣"]), bCoat = try XCTUnwrap(next.rig.joints["外衣"])
        XCTAssertEqual(a.layers[aArm].boundBoneIDs.count,3)
        XCTAssertEqual(b.layers[bArm].boundBoneIDs.count,3)
        XCTAssertEqual(a.layers[aArm].art,b.layers[bArm].art)
        XCTAssertEqual(a.layers[aCoat].boundBoneIDs.count,b.layers[bCoat].boundBoneIDs.count)
        XCTAssertEqual(a.layers[aArm].boundBoneIDs.compactMap { boneIndex($0,a) },
                       b.layers[bArm].boundBoneIDs.compactMap { boneIndex($0,b) })
        XCTAssertEqual(a.layers[aCoat].boundBoneIDs.compactMap { boneIndex($0,a) },
                       b.layers[bCoat].boundBoneIDs.compactMap { boneIndex($0,b) })
        XCTAssertEqual(a.layers[aCoat].art?.shapes.map(\.commands),b.layers[bCoat].art?.shapes.map(\.commands))
        XCTAssertNotEqual(a.layers[aCoat].art,b.layers[bCoat].art)

        let reopened = try PropertyListDecoder().decode(FilmSeriesProgress.self,from:Data(contentsOf:manifest))
        XCTAssertEqual(try reopened.predecessorCast(before:1,in:folder,library:library),before.bytes)
        let inherited = try XCTUnwrap(reopened.predecessorCast(before:2,in:folder,library:library))
        XCTAssertEqual(inherited,next.bytes)
        let inheritedActor = try XCTUnwrap(PropertyListDecoder().decode(CastFixture.self,from:inherited).actors.first)
        XCTAssertEqual(inheritedActor.wardrobe,["外衣":"#445566"])
        try DirectorWardrobe.requirePalette(XCTUnwrap(inheritedActor.wardrobe),in:inheritedActor.parts)
        XCTAssertEqual(reopened.deliveries[1].wardrobeProof?.actorIdentity,actorID)
        XCTAssertEqual(reopened.deliveries[1].wardrobeProof?.predecessor,beforeDelivery.castReceipt?.castIdentity)
        XCTAssertEqual(try library.openSnapshot(id:beforeDelivery.document).2,beforeDocument)
    }

    func testWardrobeRejectsStaleSwatchAndNonGarmentWithoutChangingAcceptedArt() throws {
        let id = UUID(), actor = try wardrobeCast(actorID:id)
        let old = try PropertyListEncoder().encode(CastFixture(artDirection:"原画",actors:[actor]))
        let show = try wardrobePlan(withHeader:false)
        XCTAssertTrue(show.episodes.allSatisfy { $0.wardrobe == nil },"Ordinary screenplay never authorizes a recolor")
        let quoted = try FilmEpisodePlan("第一章 站台\n【站台】林舟说：“第2集换装：林舟｜外衣 #AABBCC → #445566”。\n第二章 海边\n林舟走向海边。")
        XCTAssertTrue(quoted.episodes.allSatisfy { $0.wardrobe == nil },"Quoted text is dialogue, not wardrobe permission")
        let clean = DirectorWardrobe.Recolor(part:"外衣",from:"#AABBCC",to:"#445566")
        let skin = DirectorWardrobe.Recolor(part:"近臂",from:"#AABBCC",to:"#445566")
        XCTAssertThrowsError(try DirectorWardrobe.header("第2集换装：林舟｜头 #AABBCC → #445566"))
        XCTAssertThrowsError(try DirectorWardrobe.header("第1集换装：林舟｜外衣 #AABBCC → #445566"))
        XCTAssertThrowsError(try DirectorWardrobe.header("第2集换装：林舟｜外衣 #AABBCC → #AABBCC"))
        XCTAssertThrowsError(try DirectorWardrobe.apply([skin],to:actor.parts,angles:actor.angles))
        var front = try XCTUnwrap(actor.angles[.front])
        let coat = try XCTUnwrap(front.firstIndex { $0.joint == "外衣" })
        front[coat] = DirectorPart("外衣",0,-225,
            """
            778899 M -53 -266 L -2 -268 L -5 -134 L -48 -142 Z
            AABBCC M 2 -268 L 52 -263 L 48 -135 L 7 -139 Z
            """)
        XCTAssertThrowsError(try DirectorWardrobe.apply([clean],to:actor.parts,angles:[.front:front]),
                             "Reject the entire transition rather than recoloring only one registered view")
        let a = try PropertyListDecoder().decode(CastFixture.self,from:old)
        XCTAssertEqual(a.actors.first?.identity,id)
        XCTAssertEqual(a.actors.first?.parts.first(where:{ $0.joint == "外衣" })?.art,
                       actor.parts.first(where:{ $0.joint == "外衣" })?.art)
    }
}
