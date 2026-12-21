import XCTest
@preconcurrency import AVFoundation
@testable import Animuse

/// No alternate renderer on a device lacking Metal or H.264 support.
final class FilmMasterAcceptanceTests: XCTestCase {
    typealias Fixture = AcceptanceFixture

    func testPictureSpanCacheReusesUntouchedAndMovedCuts() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString,isDirectory:true)
        try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:false)
        defer { try? FileManager.default.removeItem(at:folder) }
        let cache = BatchSliceCache(parent:folder,job:UUID())
        let spec = BatchMovieSpec(width:64,height:64,fps:24,frames:72,hasAudio:true)
        let spans = [0..<24,24..<48,48..<72]
        let input: [BatchSliceCache.PictureSpan] = [
            .init(source:"A",first:0),.init(source:"B",first:24),.init(source:"C",first:48)
        ]
        var firstRenders = [Int]()
        _ = try await cache.collect(spec:spec,ranges:spans,source:"fixture",engine:"native",
            scratch:folder,progress:{ _ in },pictureSpans:input) { range,_,url in
                firstRenders.append(range.lowerBound)
                try Data(String(range.lowerBound).utf8).write(to:url)
            }
        XCTAssertEqual(firstRenders,[0,24,48])
        var nextRenders = [Int]()
        let changed: [BatchSliceCache.PictureSpan] = [input[1],.init(source:"new",first:24),input[0]]
        let result = try await cache.collect(spec:spec,ranges:spans,source:"fixture",engine:"native",
            scratch:folder,progress:{ _ in },pictureSpans:changed) { range,_,url in
                nextRenders.append(range.lowerBound)
                try Data("new".utf8).write(to:url)
            }
        XCTAssertEqual(nextRenders,[24])
        XCTAssertEqual(try result.map { String(decoding:try Data(contentsOf:$0.url),as:UTF8.self) },["24","new","0"])
    }

    @MainActor
    func testMasterEditUndoReopenAndRender() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at:root,withIntermediateDirectories:false)
        defer { try? FileManager.default.removeItem(at:root) }
        let tone = ProjectStore.audioDirectory.appendingPathComponent(UUID().uuidString+".wav")
        try Fixture.writeCues(tone)
        defer { try? FileManager.default.removeItem(at:tone) }
        var p = Fixture.scene()
        p.audio = AudioTrack(fileName:tone.lastPathComponent,displayName:"QA",duration:4)
        let bin = root.appendingPathComponent("shot.animuse-pack")
        try ProjectPack.save(p,audioURL:tone,to:bin)
        let vm = AppModel(); vm.project = p
        let epoch = vm.documentEpoch, revision = vm.revision
        var draft = try await NativeFilmMaster.stage(url:bin,project:p,replacing:nil)
        try draft.masterInsert(source:0,start:0,count:24,at:0,scene:"A")
        try draft.masterInsert(source:1,start:72,count:24,at:1,scene:"B")
        try draft.masterMove(from:1,to:0)
        try draft.masterInsert(source:0,start:24,count:24,at:2,scene:"A")
        try draft.masterSplit(at:1,offset:9)
        try draft.masterSound(at:0,gain:0.75,lead:0,tail:0,fadeIn:0,fadeOut:2)
        try vm.commitFilmMaster(draft.filmMaster,epoch:epoch,revision:revision)
        XCTAssertThrowsError(try vm.commitFilmMaster(nil,epoch:epoch,revision:revision))
        XCTAssertEqual(vm.project,draft)
        vm.undo(); XCTAssertEqual(vm.project,p)
        vm.redo(); XCTAssertEqual(vm.project,draft)
        vm.plannerKind = .builtin
        await vm.sendChat("母片换画面 镜1 源0 入70帧")
        let take = try XCTUnwrap(vm.pendingStudioReview)
        XCTAssertEqual(take.initialTime,12/24.0)
        XCTAssertEqual(vm.project,draft)
        XCTAssertEqual(take.proposed.filmMaster?.cuts[0].pictureSource,0)
        XCTAssertEqual(take.proposed.filmMaster?.cuts[0].source,1)
        var onlyPicture = take.proposed
        onlyPicture.filmMaster?.cuts[0].pictureTake = nil
        XCTAssertEqual(onlyPicture,draft)
        vm.finishStudioReview(take,apply:true)
        let changedTake = vm.project
        vm.undo(); XCTAssertEqual(vm.project,draft)
        vm.redo(); XCTAssertEqual(vm.project,changedTake)
        let pack = root.appendingPathComponent("Master.animuse-pack")
        try ProjectPack.save(vm.project,audioURL:tone,to:pack)
        let reopened = try ProjectPack.load(Data(contentsOf:pack)).0
        XCTAssertEqual(reopened,changedTake)
        let movie = try await NativeFilmMaster.render(project:reopened,settings:.init(),directory:root) { _ in }
        XCTAssertEqual(movie.spec.frames,72); XCTAssertTrue(movie.spec.hasAudio)
        try await NativeBatchReel.verify(movie)
        let asset = AVURLAsset(url:movie.url)
        let tracks = try await asset.loadTracks(withMediaType:.video)
        let reader = try AVAssetReader(asset:asset)
        let out = AVAssetReaderTrackOutput(track:try XCTUnwrap(tracks.first),
            outputSettings:[kCVPixelBufferPixelFormatTypeKey as String:kCVPixelFormatType_32BGRA])
        guard reader.canAdd(out) else { throw Fixture.Failure.decoding }
        reader.add(out)
        guard reader.startReading() else { throw Fixture.Failure.decoding }
        defer { if reader.status == .reading { reader.cancelReading() } }
        var index = 0
        while let sample = out.copyNextSampleBuffer() {
            let expected = index < 24 ? 70 + index : index - 24
            let buffer = try XCTUnwrap(CMSampleBufferGetImageBuffer(sample))
            guard CVPixelBufferLockBaseAddress(buffer,.readOnly) == kCVReturnSuccess else { throw Fixture.Failure.decoding }
            defer { CVPixelBufferUnlockBaseAddress(buffer,.readOnly) }
            let start = try XCTUnwrap(CVPixelBufferGetBaseAddress(buffer))
            let stride = CVPixelBufferGetBytesPerRow(buffer)
            _ = try Fixture.inspectBGRA(UnsafeRawBufferPointer(start:start,count:stride*CVPixelBufferGetHeight(buffer)),
                                        stride:stride,frame:expected)
            index += 1
        }
        XCTAssertEqual(index,72); XCTAssertEqual(reader.status,.completed)
        let sounds = try await asset.loadTracks(withMediaType:.audio)
        try Self.verifyAudio(asset:asset,track:XCTUnwrap(sounds.first))
    }

    @MainActor
    func testSoundOnlyRetakeReviewAuditionAndUndo() async throws {
        let home = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at:home,withIntermediateDirectories:false)
        defer { try? FileManager.default.removeItem(at:home) }
        let track = ProjectStore.audioDirectory.appendingPathComponent(UUID().uuidString+".wav")
        try Fixture.writeCues(track)
        defer { try? FileManager.default.removeItem(at:track) }
        var project = Fixture.scene()
        project.audio = .init(fileName:track.lastPathComponent,displayName:"Original",duration:4)
        let candidate = home.appendingPathComponent("Alt.animuse-pack")
        var replacement = project
        replacement.backgroundHex = "#266398"
        try ProjectPack.save(replacement,audioURL:track,to:candidate)
        project = try await NativeFilmMaster.stage(url:candidate,project:project,replacing:nil)
        try project.masterInsert(source:0,start:2,count:12,at:0,scene:"A")
        try project.masterInsert(source:0,start:17,count:22,at:1,scene:"B")
        try project.masterInsert(source:0,start:44,count:30,at:2,scene:"C")
        try project.masterSound(at:1,gain:0.8,lead:2,tail:4,fadeIn:3,fadeOut:5)
        let vm = AppModel(); vm.project = project; vm.plannerKind = .builtin
        await vm.sendChat("母片换声音 镜2 源1 入69帧")
        let review = try XCTUnwrap(vm.pendingStudioReview)
        XCTAssertEqual(vm.project,project)
        var comparison = review.proposed
        comparison.filmMaster?.cuts[1].soundTake = nil
        XCTAssertEqual(comparison,project)
        let start = try await NativeFilmMaster.audition(project:project,near:23)
        let end = try await NativeFilmMaster.audition(project:review.proposed,near:23)
        XCTAssertEqual(start.count,end.count)
        XCTAssertEqual(start.prefix(44),end.prefix(44))
        XCTAssertNotEqual(start,end)
        vm.finishStudioReview(review,apply:true)
        XCTAssertEqual(vm.project,review.proposed)
        let output = home.appendingPathComponent("SoundRetake.animuse-pack")
        try ProjectPack.save(vm.project,audioURL:track,to:output)
        let saved = try ProjectPack.load(Data(contentsOf:output)).0
        XCTAssertEqual(saved,review.proposed)
        for f in 0..<74 {
            let a = try FilmMaster.picture(project:project,frame:f), b = try FilmMaster.picture(project:saved,frame:f)
            XCTAssertEqual(a.project,b.project)
            XCTAssertEqual(a.time,b.time)
        }
        vm.undo(); XCTAssertEqual(vm.project,project)
    }

    @MainActor
    func testMasterRollMovesSharedCutAndPreservesBothTakes() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at:root,withIntermediateDirectories:false)
        defer { try? FileManager.default.removeItem(at:root) }
        let voice = ProjectStore.audioDirectory.appendingPathComponent(UUID().uuidString+".wav")
        try Fixture.writeCues(voice)
        defer { try? FileManager.default.removeItem(at:voice) }
        var p = Fixture.scene()
        p.audio = .init(fileName:voice.lastPathComponent,displayName:"Master roll source",duration:4)
        var alternative = p
        alternative.backgroundHex = "#245780"
        let candidate = root.appendingPathComponent("staged.animuse-pack")
        try ProjectPack.save(alternative,audioURL:voice,to:candidate)
        p = try await NativeFilmMaster.stage(url:candidate,project:p,replacing:nil)
        try p.masterInsert(source:0,start:8,count:22,at:0,scene:"A")
        try p.masterInsert(source:0,start:43,count:24,at:1,scene:"B")
        try p.masterInsert(source:0,start:72,count:14,at:2,scene:"C")
        try p.masterReplacePicture(at:0,source:1,start:15)
        try p.masterReplaceSound(at:1,source:1,start:5,limit:try FilmMaster.soundCapacity(1,in:p))
        try p.masterSound(at:0,gain:0.7,lead:0,tail:3,fadeIn:0,fadeOut:3)
        try p.masterSound(at:1,gain:0.75,lead:3,tail:2,fadeIn:3,fadeOut:2)
        let vm = AppModel(); vm.project = p; vm.plannerKind = .builtin
        await vm.sendChat("母片滚动切点 镜1 后移5帧")
        let review = try XCTUnwrap(vm.pendingStudioReview)
        let pair = try XCTUnwrap(review.masterRollPair)
        XCTAssertEqual(pair.before.right.start,22)
        XCTAssertEqual(pair.after.right.start,27)
        XCTAssertEqual(pair.before.left.cut.pictureTake,pair.after.left.cut.pictureTake)
        XCTAssertEqual(pair.before.right.cut.soundTake,pair.after.right.cut.soundTake)
        XCTAssertEqual(vm.project,p)
        let a = try await NativeFilmMaster.audition(project:p,near:22)
        let b = try await NativeFilmMaster.audition(project:review.proposed,near:22)
        XCTAssertEqual(a.prefix(44),b.prefix(44))
        XCTAssertNotEqual(a,b)
        vm.finishStudioReview(review,apply:true)
        let archive = root.appendingPathComponent("Rolled.animuse-pack")
        try ProjectPack.save(vm.project,audioURL:voice,to:archive)
        let q = try ProjectPack.load(Data(contentsOf:archive)).0
        XCTAssertEqual(q,review.proposed)
        let frames = try XCTUnwrap(q.filmMaster?.frames)
        XCTAssertEqual(frames,60)
        for f in 0..<frames {
            let old = try XCTUnwrap(p.filmMaster?.index(at:f)), new = try XCTUnwrap(q.filmMaster?.index(at:f))
            if (22..<27).contains(f) {
                XCTAssertEqual(new.source,1)
                XCTAssertEqual(new.frame,15+f)
            } else {
                XCTAssertEqual(old.source,new.source)
                XCTAssertEqual(old.frame,new.frame)
            }
        }
        vm.undo(); XCTAssertEqual(vm.project,p)
    }

    @MainActor
    func testMasterSlideMovesWholeCenterAndReviewsBothEdges() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at:root,withIntermediateDirectories:false)
        defer { try? FileManager.default.removeItem(at:root) }
        let voice = ProjectStore.audioDirectory.appendingPathComponent(UUID().uuidString+".wav")
        try Fixture.writeCues(voice)
        defer { try? FileManager.default.removeItem(at:voice) }
        var p = Fixture.scene()
        p.audio = .init(fileName:voice.lastPathComponent, displayName:"Audition",duration:4)
        var q = p; q.backgroundHex = "#7DA03F"
        let staged = root.appendingPathComponent("stage-slide.animuse-pack")
        try ProjectPack.save(q,audioURL:voice,to:staged)
        p = try await NativeFilmMaster.stage(url:staged,project:p,replacing:nil)
        try p.masterInsert(source:0,start:8,count:22,at:0,scene:"A")
        try p.masterInsert(source:0,start:43,count:24,at:1,scene:"B")
        try p.masterInsert(source:0,start:72,count:14,at:2,scene:"C")
        try p.masterReplacePicture(at:1,source:1,start:14)
        try p.masterReplaceSound(at:1,source:1,start:5,limit:try FilmMaster.soundCapacity(1,in:p))
        try p.masterSound(at:1,gain:0.75,lead:3,tail:2,fadeIn:3,fadeOut:2)
        let vm = AppModel(); vm.project = p; vm.plannerKind = .builtin
        await vm.sendChat("母片滑移镜头 镜2 后移5帧")
        let review = try XCTUnwrap(vm.pendingStudioReview)
        let slide = try XCTUnwrap(review.masterSlideWindow)
        XCTAssertEqual(slide.before.middle.cut,slide.after.middle.cut)
        XCTAssertEqual(slide.before.middle.start,22)
        XCTAssertEqual(slide.after.middle.start,27)
        XCTAssertEqual(slide.before.right.start,46)
        XCTAssertEqual(slide.after.right.start,51)
        XCTAssertEqual(vm.project,p)
        let a = try await NativeFilmMaster.audition(project:p,near:22)
        let b = try await NativeFilmMaster.audition(project:review.proposed,near:22)
        XCTAssertEqual(a.prefix(44),b.prefix(44))
        XCTAssertNotEqual(a,b)
        vm.finishStudioReview(review,apply:true)
        let output = root.appendingPathComponent("Slid.animuse-pack")
        try ProjectPack.save(vm.project,audioURL:voice,to:output)
        let reopened = try ProjectPack.load(Data(contentsOf:output)).0
        XCTAssertEqual(reopened,review.proposed)
        let m = try XCTUnwrap(reopened.filmMaster)
        XCTAssertEqual(m.frames,60)
        for frame in 27..<51 {
            let at = try XCTUnwrap(m.index(at:frame))
            XCTAssertEqual(at.source,1)
            XCTAssertEqual(at.frame,14+frame-27)
        }
        vm.undo(); XCTAssertEqual(vm.project,p)
    }

    @MainActor
    func testMasterSlipAdvancesSourceOnlyAndAuditionsBothHandles() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at:root,withIntermediateDirectories:false)
        defer { try? FileManager.default.removeItem(at:root) }
        let voice = ProjectStore.audioDirectory.appendingPathComponent(UUID().uuidString+".wav")
        try Fixture.writeCues(voice)
        defer { try? FileManager.default.removeItem(at:voice) }
        var p = Fixture.scene()
        p.audio = .init(fileName:voice.lastPathComponent, displayName:"Audition",duration:4)
        var q = p; q.backgroundHex = "#7DA03F"
        let staged = root.appendingPathComponent("stage-slip.animuse-pack")
        try ProjectPack.save(q,audioURL:voice,to:staged)
        p = try await NativeFilmMaster.stage(url:staged,project:p,replacing:nil)
        try p.masterInsert(source:0,start:8,count:22,at:0,scene:"A")
        try p.masterInsert(source:0,start:43,count:24,at:1,scene:"B")
        try p.masterInsert(source:0,start:72,count:14,at:2,scene:"C")
        try p.masterReplacePicture(at:1,source:1,start:14)
        try p.masterReplaceSound(at:1,source:1,start:5,limit:try FilmMaster.soundCapacity(1,in:p))
        try p.masterSound(at:1,gain:0.75,lead:3,tail:2,fadeIn:3,fadeOut:2)
        let vm = AppModel(); vm.project = p; vm.plannerKind = .builtin
        await vm.sendChat("母片滑动素材 镜2 后移5帧")
        let review = try XCTUnwrap(vm.pendingStudioReview)
        let edited = try XCTUnwrap(review.masterSlipRow)
        XCTAssertEqual(edited.start,22)
        XCTAssertEqual(edited.cut.count,24)
        XCTAssertEqual(edited.cut.pictureStart,19)
        XCTAssertEqual(edited.cut.soundStart,10)
        var expected = p
        expected.filmMaster?.cuts[1].start += 5
        XCTAssertEqual(review.proposed,expected)
        XCTAssertEqual(vm.project,p)
        let a = try await NativeFilmMaster.audition(project:p,near:22)
        let b = try await NativeFilmMaster.audition(project:review.proposed,near:22)
        XCTAssertEqual(a.prefix(44),b.prefix(44))
        XCTAssertNotEqual(a,b)
        vm.finishStudioReview(review,apply:true)
        let output = root.appendingPathComponent("Slipped.animuse-pack")
        try ProjectPack.save(vm.project,audioURL:voice,to:output)
        let reopened = try ProjectPack.load(Data(contentsOf:output)).0
        XCTAssertEqual(reopened,review.proposed)
        let m = try XCTUnwrap(reopened.filmMaster)
        XCTAssertEqual(m.frames,60)
        for frame in 22..<46 {
            let at = try XCTUnwrap(m.index(at:frame))
            XCTAssertEqual(at.source,1)
            XCTAssertEqual(at.frame,19+frame-22)
        }
        vm.undo(); XCTAssertEqual(vm.project,p)
    }

    @MainActor
    func testMasterExtractReviewsBothRetainedEdgesAndPreservesPCM() async throws {
        let voice = ProjectStore.audioDirectory.appendingPathComponent(UUID().uuidString+".wav")
        try Fixture.writeCues(voice)
        defer { try? FileManager.default.removeItem(at:voice) }
        var p = Fixture.scene()
        p.audio = .init(fileName:voice.lastPathComponent,displayName:"Native audition",duration:4)
        try p.masterInsert(source:0,start:0,count:40,at:0,scene:"A")
        try p.masterInsert(source:0,start:44,count:52,at:1,scene:"B")
        let vm = AppModel(); vm.project = p; vm.plannerKind = .builtin
        await vm.sendChat("母片波纹删除 30–49帧")
        let proposal = try XCTUnwrap(vm.pendingStudioReview)
        XCTAssertEqual(proposal.masterExtractRange,30..<50)
        XCTAssertEqual(proposal.proposed.filmMaster?.frames,72)
        XCTAssertEqual(proposal.initialTime,p.frameClock.seconds(30))
        let before = try await NativeFilmMaster.audition(project:p,near:30)
        let after = try await NativeFilmMaster.audition(project:proposal.proposed,near:30)
        let sampleWidth = 48_000/Fixture.fps*4
        let lo = 44 + 30*sampleWidth
        let hi = 44 + 50*sampleWidth
        XCTAssertEqual(after.dropFirst(44),before[44..<lo]+before[hi...])
        XCTAssertEqual(vm.project,p)
        vm.finishStudioReview(proposal,apply:true)
        let reopened = try ProjectFile.decode(JSONEncoder().encode(vm.project))
        XCTAssertEqual(reopened,proposal.proposed)
        XCTAssertEqual(reopened.filmMaster?.index(at:29)?.frame,29)
        XCTAssertEqual(reopened.filmMaster?.index(at:30)?.frame,54)
        vm.undo(); XCTAssertEqual(vm.project,p)
    }

    @MainActor
    func testMasterOverwriteKeepsDurationAndUnselectedPCM() async throws {
        let voice = ProjectStore.audioDirectory.appendingPathComponent(UUID().uuidString+".wav")
        try Fixture.writeCues(voice)
        defer { try? FileManager.default.removeItem(at:voice) }
        var p = Fixture.scene()
        p.audio = .init(fileName:voice.lastPathComponent,displayName:"Native audition",duration:4)
        try p.masterInsert(source:0,start:0,count:40,at:0,scene:"A")
        try p.masterInsert(source:0,start:44,count:52,at:1,scene:"B")
        let vm = AppModel(); vm.project = p; vm.plannerKind = .builtin
        await vm.sendChat("母片覆盖声画 30–49帧 源0 入6帧")
        let reviewed = try XCTUnwrap(vm.pendingStudioReview)
        XCTAssertEqual(reviewed.masterOverwriteRange,30..<50)
        XCTAssertEqual(reviewed.proposed.filmMaster?.frames,92)
        XCTAssertEqual(reviewed.initialTime,p.frameClock.seconds(39))
        let old = try await NativeFilmMaster.audition(project:p,near:30)
        let new = try await NativeFilmMaster.audition(project:reviewed.proposed,near:30)
        let width = 48_000/Fixture.fps*4
        let lo = 44 + 30*width, hi = 44 + 50*width
        XCTAssertEqual(old.count,new.count)
        XCTAssertEqual(old.prefix(lo),new.prefix(lo))
        XCTAssertEqual(old.suffix(old.count-hi),new.suffix(new.count-hi))
        XCTAssertNotEqual(old[lo..<hi],new[lo..<hi])
        XCTAssertEqual(vm.project,p)
        vm.finishStudioReview(reviewed,apply:true)
        let reopened = try ProjectFile.decode(JSONEncoder().encode(vm.project))
        XCTAssertEqual(reopened.filmMaster?.index(at:29)?.frame,29)
        XCTAssertEqual(reopened.filmMaster?.index(at:30)?.frame,6)
        XCTAssertEqual(reopened.filmMaster?.index(at:49)?.frame,25)
        XCTAssertEqual(reopened.filmMaster?.index(at:50)?.frame,54)
        vm.undo(); XCTAssertEqual(vm.project,p)
    }

    @MainActor
    func testMasterRelocatePermutesEditablePictureAndStereoPCM() async throws {
        let voice = ProjectStore.audioDirectory.appendingPathComponent(UUID().uuidString+".wav")
        // Spelt out: Xcode 26.3 gives up type-checking this in one expression.
        let pulse = (0..<(4*48_000)).flatMap { k -> [Float] in
            let t: Double = Double(k)/48_000
            let low: Double = sin(2*Double.pi*(220*t+16*t*t))*0.23
            let high: Double = sin(2*Double.pi*(440*t+12*t*t))*0.16
            return [Float(low), Float(high)]
        }
        try VoiceSamples.writeWAV(voice,samples:pulse,sampleRate:48_000,channels:2)
        defer { try? FileManager.default.removeItem(at:voice) }
        var p = Fixture.scene()
        p.audio = .init(fileName:voice.lastPathComponent,displayName:"Native audition",duration:4)
        try p.masterInsert(source:0,start:0,count:40,at:0,scene:"A")
        try p.masterInsert(source:0,start:44,count:52,at:1,scene:"B")
        let vm = AppModel(); vm.project = p; vm.plannerKind = .builtin
        await vm.sendChat("母片移段 28–44帧 到第72帧前")
        let r = try XCTUnwrap(vm.pendingStudioReview)
        XCTAssertEqual(r.masterRelocateRanges?.original,28..<45)
        XCTAssertEqual(r.masterRelocateRanges?.destination,55..<72)
        XCTAssertEqual(r.proposed.filmMaster?.frames,92)
        XCTAssertEqual(r.initialTime,p.frameClock.seconds(55))
        let old = try await NativeFilmMaster.audition(project:p,near:28)
        let new = try await NativeFilmMaster.audition(project:r.proposed,near:55)
        func sample(_ frame:Int) -> Int { 44+frame*48_000/Fixture.fps*4 }
        let reordered = old[44..<sample(28)] + old[sample(45)..<sample(72)] +
                        old[sample(28)..<sample(45)] + old[sample(72)...]
        XCTAssertEqual(new.dropFirst(44),reordered)
        XCTAssertNotEqual(new,old)
        XCTAssertEqual(vm.project,p)
        vm.finishStudioReview(r,apply:true)
        let reopened = try ProjectFile.decode(JSONEncoder().encode(vm.project))
        XCTAssertEqual(reopened.filmMaster?.index(at:27)?.frame,27)
        XCTAssertEqual(reopened.filmMaster?.index(at:28)?.frame,49)
        XCTAssertEqual(reopened.filmMaster?.index(at:55)?.frame,28)
        XCTAssertEqual(reopened.filmMaster?.index(at:71)?.frame,48)
        vm.undo(); XCTAssertEqual(vm.project,p)
    }

    @MainActor
    func testMasterInsertSpanPreservesEveryOriginalFrameAndUsesDecodedSourcePCM() async throws {
        let voice = ProjectStore.audioDirectory.appendingPathComponent(UUID().uuidString+".wav")
        try Fixture.writeCues(voice)
        defer { try? FileManager.default.removeItem(at:voice) }
        var p = Fixture.scene()
        p.audio = .init(fileName:voice.lastPathComponent,displayName:"Native audition",duration:4)
        try p.masterInsert(source:0,start:0,count:40,at:0,scene:"A")
        try p.masterInsert(source:0,start:44,count:52,at:1,scene:"B")
        let vm = AppModel(); vm.project = p; vm.plannerKind = .builtin
        await vm.sendChat("母片插入声画 第30帧前 源0 第6–25帧")
        let reviewed = try XCTUnwrap(vm.pendingStudioReview)
        XCTAssertEqual(reviewed.masterInsertedSpan,30..<50)
        XCTAssertEqual(reviewed.proposed.filmMaster?.frames,112)
        XCTAssertEqual(reviewed.initialTime,p.frameClock.seconds(39))
        let old = try await NativeFilmMaster.audition(project:p,near:30)
        let inserted = try await NativeFilmMaster.audition(project:reviewed.proposed,near:39)
        let source = try Data(contentsOf:voice)
        func sample(_ frame:Int) -> Int { 44+frame*48_000/Fixture.fps*4 }
        let reference = old[44..<sample(30)] + source[sample(6)..<sample(26)] + old[sample(30)...]
        XCTAssertEqual(inserted.dropFirst(44),reference)
        XCTAssertEqual(vm.project,p)
        vm.finishStudioReview(reviewed,apply:true)
        let reopened = try ProjectFile.decode(JSONEncoder().encode(vm.project))
        XCTAssertEqual(reopened.filmMaster?.index(at:29)?.frame,29)
        XCTAssertEqual(reopened.filmMaster?.index(at:30)?.frame,6)
        XCTAssertEqual(reopened.filmMaster?.index(at:49)?.frame,25)
        XCTAssertEqual(reopened.filmMaster?.index(at:50)?.frame,30)
        XCTAssertEqual(reopened.filmMaster?.index(at:60)?.frame,44)
        vm.undo(); XCTAssertEqual(vm.project,p)
    }

    @MainActor
    func testMasterLiftLeavesBlackSilentGapWithoutRipple() async throws {
        let voice = ProjectStore.audioDirectory.appendingPathComponent(UUID().uuidString+".wav")
        try Fixture.writeCues(voice)
        defer { try? FileManager.default.removeItem(at:voice) }
        var p = Fixture.scene()
        p.audio = .init(fileName:voice.lastPathComponent,displayName:"Native audition",duration:4)
        try p.masterInsert(source:0,start:0,count:40,at:0,scene:"A")
        try p.masterInsert(source:0,start:44,count:52,at:1,scene:"B")
        let vm = AppModel(); vm.project = p; vm.plannerKind = .builtin
        await vm.sendChat("母片提取留黑 6–17帧")
        let reviewed = try XCTUnwrap(vm.pendingStudioReview)
        XCTAssertEqual(reviewed.masterLiftRange,6..<18)
        XCTAssertEqual(reviewed.proposed.filmMaster?.frames,92)
        let old = try await NativeFilmMaster.audition(project:p,near:12)
        let lifted = try await NativeFilmMaster.audition(project:reviewed.proposed,near:12)
        func pcm(_ frame:Int) -> Int { 44+frame*48_000/Fixture.fps*4 }
        let a = pcm(6), b = pcm(18)
        XCTAssertEqual(lifted.count,old.count)
        XCTAssertEqual(old.prefix(a),lifted.prefix(a)); XCTAssertEqual(old.suffix(old.count-b),lifted.suffix(lifted.count-b))
        XCTAssertTrue(lifted[a..<b].allSatisfy { $0 == 0 })
        XCTAssertFalse(old[a..<b].allSatisfy { $0 == 0 })
        let picture = try FilmMaster.picture(project:reviewed.proposed,frame:12).project
        XCTAssertTrue(picture.layers.isEmpty)
        XCTAssertEqual(picture.backgroundHex,"#000000")
        XCTAssertFalse(picture.transparentBackground)
        XCTAssertEqual(vm.project,p)
        vm.finishStudioReview(reviewed,apply:true)
        let reopened = try ProjectFile.decode(JSONEncoder().encode(vm.project))
        XCTAssertEqual(reopened,reviewed.proposed)
        vm.undo(); XCTAssertEqual(vm.project,p)
    }

    private static func verifyAudio(asset:AVAsset,track:AVAssetTrack) throws {
        let reader = try AVAssetReader(asset:asset)
        let options:[String:Any] = [AVFormatIDKey:kAudioFormatLinearPCM,AVLinearPCMBitDepthKey:16,
                                    AVLinearPCMIsFloatKey:false,AVLinearPCMIsBigEndianKey:false,
                                    AVLinearPCMIsNonInterleaved:false]
        let out = AVAssetReaderTrackOutput(track:track,outputSettings:options)
        guard reader.canAdd(out) else { throw Fixture.Failure.sound }
        reader.add(out)
        guard reader.startReading() else { throw Fixture.Failure.sound }
        defer { if reader.status == .reading { reader.cancelReading() } }
        var peaks = [0,0,0], counts = [0,0,0]
        while let sample = out.copyNextSampleBuffer() {
            let time = CMSampleBufferGetPresentationTimeStamp(sample).seconds
            let count = CMSampleBufferGetNumSamples(sample)
            guard count > 0, time.isFinite, let desc = CMSampleBufferGetFormatDescription(sample),
                  let format = CMAudioFormatDescriptionGetStreamBasicDescription(desc)?.pointee,
                  format.mSampleRate > 0, format.mChannelsPerFrame == 2,
                  let raw = CMSampleBufferGetDataBuffer(sample), CMBlockBufferGetDataLength(raw) == count*4 else {
                throw Fixture.Failure.sound
            }
            var values = [Int16](repeating:0,count:count*2)
            let code = values.withUnsafeMutableBytes { bytes in
                CMBlockBufferCopyDataBytes(raw,atOffset:0,dataLength:bytes.count,destination:bytes.baseAddress!)
            }
            guard code == noErr else { throw Fixture.Failure.sound }
            for n in 0..<count {
                let t = time + Double(n)/format.mSampleRate
                let i:Int
                if (0.6..<0.8).contains(t) { i = 0 }
                else if (1.2..<1.4).contains(t) { i = 1 }
                else if (2.1..<2.9).contains(t) { i = 2 }
                else { continue }
                counts[i] += 1
                peaks[i] = max(peaks[i],abs(Int(values[n*2])))
            }
        }
        XCTAssertEqual(reader.status,.completed)
        XCTAssertTrue(counts.allSatisfy { $0 > 1000 })
        XCTAssertGreaterThan(peaks[0],2000); XCTAssertGreaterThan(peaks[1],2000); XCTAssertLessThan(peaks[2],250)
    }
}
