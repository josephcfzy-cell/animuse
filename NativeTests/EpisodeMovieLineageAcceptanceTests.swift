import Foundation
import XCTest
import CoreGraphics
@preconcurrency import AVFoundation
@testable import Animuse

/// Two genuine movies, same video grid and same frozen PCM, different
/// pictures. A container or audio audit alone is not an identity check.
final class EpisodeMovieLineageAcceptanceTests:XCTestCase {
    private static func starts(_ frames:Int) -> [Int] { [0,frames/3,2*frames/3,frames] }

    private static func scene(_ swatch:String,sound:URL?,seconds:Int) -> Project {
        var project=Project(name:"动画分集恢复样片")
        project.canvasWidth=1920;project.canvasHeight=1080;project.duration=Double(seconds);project.fps=24
        project.backgroundHex="#162940";project.transparentBackground=false
        func box(_ name:String,_ color:String,_ order:Int,_ bounds:Rect) -> Layer {
            let art=VectorArt(shapes:[.init(fillHex:color,commands:Shapes.rect(bounds))])
            return Layer(name:name,kind:.vector,order:order,art:art,pivot:bounds.center,bounds:art.bounds)
        }
        let set=box("站台", "#546C85", 0,.init(minX:175,minY:360,maxX:1700,maxY:750))
        let rail=box("阴影", "#23394E", 1,.init(minX:95,minY:820,maxX:1825,maxY:900))
        var marker=box("移动信号灯", swatch, 2,.init(minX:100,minY:435,maxX:440,maxY:645))
        marker.anim.x.setKey(time:0,value:0,easing:.linear)
        marker.anim.x.setKey(time:project.duration,value:900,easing:.linear)
        project.layers=[set,rail,marker]
        if let sound { project.audio = .init(fileName:sound.lastPathComponent,displayName:"已保存声轨",duration:project.duration) }
        let starts=Self.starts(seconds*24)
        let cuts=starts.indices.dropLast().map { i in starts[i]..<starts[i+1] }
        let marks=cuts.map { Marker(time:project.frameClock.seconds($0.lowerBound),name:"镜 \($0.lowerBound)") }
        project.markers=marks
        project.productionSource = .init(text:"剧情成片：\(seconds)秒，【站台】信号灯启动。信号灯平稳右移。走向远端。",
            shots:cuts.indices.map { i in .init(marker:marks[i].id,frames:cuts[i],source:[],canReframe:false) })
        return project
    }

    private static func wav(_ file:URL,seconds:Int) throws {
        var pcm=[Float](repeating:0,count:seconds*48_000*2)
        for frame in 0..<(seconds*48_000) {
            let t=Double(frame)/48_000
            let gate=min(1,min(t,Double(seconds)-t)*18)
            pcm[2*frame]=Float(sin(2*Double.pi*t*401)*gate*0.23)
            pcm[2*frame+1]=Float(sin(2*Double.pi*t*593)*gate*0.18)
        }
        try VoiceSamples.writeWAV(file,samples:pcm,sampleRate:48_000,channels:2)
    }

    private static func render(_ package:URL,bound:String,in directory:URL,recover:Bool=false) async throws -> BatchMovie {
        var seed=Project(name:"从冻结的工程包导出")
        seed.canvasWidth=1920;seed.canvasHeight=1080;seed.fps=24
        var master=try await NativeFilmMaster.stage(url:package,project:seed,replacing:nil)
        let source=try XCTUnwrap(master.filmMaster?.sources.first)
        XCTAssertEqual(PortableMedia.fingerprint(source.pack).sha256,bound)
        try master.editFilmMaster { $0.cuts.append(.init(source:1,start:0,count:source.frames,scene:"站台")) }
        let result=try await NativeFilmMaster.render(project:master,settings:.init(includeAudio:true,halfSize:false),
                 directory:directory,recoverCuts:recover,recoveryDocument:recover ? "episode-recovery-fixture" : nil,progress:{ _ in })
        XCTAssertEqual(result.spec,.init(width:1920,height:1080,fps:24,frames:source.frames,hasAudio:true))
        try await NativeBatchReel.verify(result)
        return result
    }

    private static func pixel(_ url:URL,frame:Int) async throws -> [UInt8] {
        let generator=AVAssetImageGenerator(asset:AVURLAsset(url:url))
        generator.requestedTimeToleranceBefore = .zero;generator.requestedTimeToleranceAfter = .zero
        let image=try await generator.image(at:CMTime(value:Int64(frame),timescale:24)).image
        let crop=try XCTUnwrap(image.cropping(to:CGRect(x:330,y:540,width:1,height:1)))
        var pixel=[UInt8](repeating:0,count:4)
        try pixel.withUnsafeMutableBytes { raw in
            let c=try XCTUnwrap(CGContext(data:raw.baseAddress,width:1,height:1,bitsPerComponent:8,bytesPerRow:4,
                    space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue |
                        CGBitmapInfo.byteOrder32Big.rawValue))
            c.draw(crop,in:CGRect(x:0,y:0,width:1,height:1))
        }
        return pixel
    }

    private static func pcm(_ file:URL) async throws -> [Int16] {
        let asset=AVURLAsset(url:file), tracks=try await asset.loadTracks(withMediaType:.audio)
        XCTAssertEqual(tracks.count,1)
        let reader=try AVAssetReader(asset:asset)
        let fmt:[String:Any]=[AVFormatIDKey:kAudioFormatLinearPCM,AVLinearPCMBitDepthKey:16,
            AVLinearPCMIsFloatKey:false,AVLinearPCMIsBigEndianKey:false,AVLinearPCMIsNonInterleaved:false]
        let output=AVAssetReaderTrackOutput(track:try XCTUnwrap(tracks.first),outputSettings:fmt)
        guard reader.canAdd(output) else { throw BatchRenderProblem.badMedia }
        reader.add(output)
        guard reader.startReading() else { throw BatchRenderProblem.badMedia }
        defer { if reader.status == .reading { reader.cancelReading() } }
        var bytes=[UInt8]()
        while let sample=output.copyNextSampleBuffer() {
            try Task.checkCancellation()
            let block=try XCTUnwrap(CMSampleBufferGetDataBuffer(sample))
            let length=CMBlockBufferGetDataLength(block)
            if length==0 { continue }
            var part=[UInt8](repeating:0,count:length)
            let status=part.withUnsafeMutableBytes { buf -> OSStatus in
                guard let base=buf.baseAddress else { return -1 }
                return CMBlockBufferCopyDataBytes(block,atOffset:0,dataLength:length,destination:base)
            }
            guard status==0 else { throw BatchRenderProblem.badMedia }
            bytes.append(contentsOf:part)
        }
        guard reader.status == .completed,bytes.count.isMultiple(of:4) else { throw BatchRenderProblem.badMedia }
        return stride(from:0,to:bytes.count,by:2).map { i in
            Int16(bitPattern:UInt16(bytes[i]) | (UInt16(bytes[i+1])<<8))
        }
    }

    /// The MP4 path has bytes before its manifest receipt is committed.
    /// Reopen only the on-disk manifest and drive the same route decision as
    /// the app, then exercise the real local frozen-package renderer.
    func testValidUnboundEpisodeMovieRequiresFrozenRenderEvenWithSameDecodedSound() async throws {
        let fm=FileManager.default
        let root=fm.temporaryDirectory.appendingPathComponent("Episode-MP4-Recovery-"+UUID().uuidString,isDirectory:true)
        try fm.createDirectory(at:root,withIntermediateDirectories:true)
        defer { try? fm.removeItem(at:root) }
        let plan=try FilmEpisodePlan("第一章 夜站\n信号灯亮起。信号灯右移。车站恢复平静。")
        let episode=try XCTUnwrap(plan.episodes.first), frames=episode.seconds*24
        let wav=root.appendingPathComponent("same-frozen-audio.wav")
        try Self.wav(wav,seconds:episode.seconds)
        var state=FilmSeriesProgress(plan:plan,combine:false)
        let manifest=root.appendingPathComponent("episode.plist"), folder=state.folder(in:manifest)
        try fm.createDirectory(at:folder,withIntermediateDirectories:true)
        let shelf=folder.appendingPathComponent("Projects",isDirectory:true), library=DocumentLibrary(directory:shelf)
        let source=Self.scene("#EA343D",sound:wav,seconds:episode.seconds)
        let impostor=Self.scene("#20CE41",sound:wav,seconds:episode.seconds)
        let handle=DocumentLibrary.draft(name:source.name)
        let originalDocument=try library.save(source,to:handle)
        let frozen=folder.appendingPathComponent(state.fileName(0,movie:false))
        let other=root.appendingPathComponent("other-valid-picture.animuse-pack")
        try ProjectPack.save(source,audioURL:wav,to:frozen,sourceDirectory:root)
        try ProjectPack.save(impostor,audioURL:wav,to:other,sourceDirectory:root)
        let frozenDigest=try BatchCheckpoint.digest(frozen), otherDigest=try BatchCheckpoint.digest(other)
        let frozenBytes=try Data(contentsOf:frozen)
        let alien=try await Self.render(other,bound:otherDigest,in:folder)
        let destination=folder.appendingPathComponent(state.fileName(0,movie:true))
        try fm.copyItem(at:alien.url,to:destination)
        let alienDigest=try BatchCheckpoint.digest(destination)
        let disguised=BatchMovie(url:destination,spec:alien.spec)
        try await NativeBatchReel.verify(disguised)
        let wrongPixel=try await Self.pixel(destination,frame:12)
        XCTAssertGreaterThan(wrongPixel[1],150);XCTAssertLessThan(wrongPixel[0],105)
        let wrongLater=try await Self.pixel(destination,frame:frames-17)
        XCTAssertNotEqual(wrongLater,wrongPixel,"The substitute is real moving picture, not a solid or unreadable file")
        let alienPCM=try await Self.pcm(destination)

        // Crash after the local file copy but before ever binding the MP4.
        var row=FilmSeriesProgress.Delivery(episode:0,document:handle.id)
        row.documentIdentity=PortableMedia.fingerprint(originalDocument)
        row.packageDigest=frozenDigest
        row.seed = .init(starts:Self.starts(frames),reviewShots:[],storyReservation:false,compareMix:true,previewFrames:[])
        XCTAssertNil(row.movieDigest);XCTAssertNil(row.hasAudio)
        state.deliveries=[row]
        try PropertyListEncoder().encode(state).write(to:manifest,options:.atomic)
        let pendingBytes=try Data(contentsOf:manifest)
        let restarted=try PropertyListDecoder().decode(FilmSeriesProgress.self,from:pendingBytes)
        let pending=try XCTUnwrap(restarted.deliveries.first)
        XCTAssertFalse(pending.ready);XCTAssertNil(pending.movieDigest)
        XCTAssertEqual(FilmEpisodeMovieLineage.choose(packageWasBound:pending.packageDigest != nil,
            recorded:pending.sourceBoundMovieDigest,onDisk:alienDigest,reviewed:pending.matchesReview(alienDigest),fresh:nil),.render)
        XCTAssertEqual(try BatchCheckpoint.digest(destination),alienDigest,"The decision itself cannot overwrite the candidate")

        // A user then removed the live document's sound. That unrelated edit
        // is not an input to this previously frozen package or its audio test.
        var edited=source;edited.audio=nil
        let editedBytes=try library.save(edited,to:handle)
        XCTAssertNotEqual(originalDocument,editedBytes)
        XCTAssertNil(try DocumentLibrary(directory:shelf).open(id:handle.id).0.audio)
        let frozenSpec=try FilmSeriesPackageReceipt.movieSpec(for:pending,package:frozen,seconds:episode.seconds)
        XCTAssertEqual(frozenSpec,disguised.spec)
        XCTAssertTrue(frozenSpec.hasAudio)
        XCTAssertThrowsError(try FilmSeriesPackageReceipt.movieSpec(for:pending,package:other,seconds:episode.seconds),
                             "A same-grid package containing the same sound is not the frozen package")
        let repaired=try await Self.render(frozen,bound:frozenDigest,in:folder,recover:true)
        XCTAssertEqual(repaired.spec,disguised.spec)
        let properPixel=try await Self.pixel(repaired.url,frame:12)
        XCTAssertGreaterThan(properPixel[0],160);XCTAssertLessThan(properPixel[1],105)
        XCTAssertNotEqual(properPixel,wrongPixel)
        let properPCM=try await Self.pcm(repaired.url)
        XCTAssertEqual(properPCM.count,alienPCM.count)
        XCTAssertGreaterThan(properPCM.count,550_000)
        let sound=properPCM.reduce(0.0) { $0+Double($1)*Double($1) }
        let difference=zip(properPCM,alienPCM).reduce(0.0) { sum,pair in
            let d=Double(pair.0)-Double(pair.1);return sum+d*d
        }
        XCTAssertGreaterThan(sound,1e10,"The matching audio must actually be audible")
        XCTAssertLessThan(difference/max(1,sound),0.0001,"Independent decoded PCM must match, not merely have a track")
        let actualDigest=try BatchCheckpoint.digest(repaired.url)
        XCTAssertNotEqual(actualDigest,alienDigest)
        XCTAssertEqual(try Data(contentsOf:frozen),frozenBytes)
        XCTAssertEqual(try Data(contentsOf:manifest),pendingBytes)
        XCTAssertEqual(try DocumentLibrary(directory:shelf).openSnapshot(id:handle.id).2,editedBytes)
        try Data(contentsOf:repaired.url).write(to:destination,options:.atomic)
        XCTAssertEqual(try BatchCheckpoint.digest(destination),actualDigest)
        XCTAssertEqual(try Data(contentsOf:manifest),pendingBytes)

        // Losing the receipt after copying even the correct replacement is
        // still an interruption, not license to infer provable provenance.
        XCTAssertEqual(FilmEpisodeMovieLineage.choose(packageWasBound:true,recorded:nil,
            onDisk:actualDigest,reviewed:false,fresh:nil),.render)
        XCTAssertEqual(FilmEpisodeMovieLineage.choose(packageWasBound:true,recorded:actualDigest,
            onDisk:actualDigest,reviewed:false,fresh:nil),.existing(digest:actualDigest,reviewed:false))
        XCTAssertEqual(FilmEpisodeMovieLineage.choose(packageWasBound:true,recorded:actualDigest,
            onDisk:actualDigest,reviewed:true,fresh:nil),.existing(digest:actualDigest,reviewed:true))
        XCTAssertEqual(FilmEpisodeMovieLineage.choose(packageWasBound:false,recorded:actualDigest,
            onDisk:actualDigest,reviewed:true,fresh:nil),.render)
        XCTAssertEqual(FilmEpisodeMovieLineage.choose(packageWasBound:true,recorded:actualDigest,
            onDisk:alienDigest,reviewed:true,fresh:nil),.render)
        let identity=try XCTUnwrap(pending.documentIdentity)
        let report=FilmDeliveryReport(frames:frames,elapsed:1,phases:[],processPeakBytes:nil,audioCompared:true,
                    visualSamples:nil,dialogueSamples:nil,previewCompared:nil,perShot:[:],
                    episodeOrigin:.init(document:handle.id,identity:identity),verifiedMovieDigest:actualDigest)
        let fresh=report.episodeDigest(document:handle.id,identity:identity,frames:frames)
        XCTAssertEqual(fresh,actualDigest)
        XCTAssertNil(report.episodeDigest(document:handle.id,identity:PortableMedia.fingerprint(editedBytes),frames:frames))
        XCTAssertNil(report.episodeDigest(document:"other-episode",identity:identity,frames:frames))
        XCTAssertNil(report.episodeDigest(document:handle.id,identity:identity,frames:frames+1))
        XCTAssertEqual(FilmEpisodeMovieLineage.choose(packageWasBound:true,recorded:nil,
            onDisk:nil,reviewed:false,fresh:fresh),.fresh(digest:actualDigest))

        // Legacy rows can look fully accepted while retaining no movie-to-
        // package lineage. Decoding preserves the old receipt without trusting it.
        var unbound=pending
        unbound.ready=true;unbound.movieDigest=actualDigest;unbound.reviewShots=[];unbound.needsReview=false
        let legacy=try PropertyListDecoder().decode(FilmSeriesProgress.Delivery.self,
                      from:PropertyListEncoder().encode(unbound))
        XCTAssertEqual(legacy.movieDigest,actualDigest)
        XCTAssertNil(legacy.movieSourceDigest);XCTAssertNil(legacy.sourceBoundMovieDigest)
        XCTAssertTrue(legacy.reviewPending)
        XCTAssertEqual(FilmEpisodeMovieLineage.choose(packageWasBound:true,recorded:legacy.sourceBoundMovieDigest,
            onDisk:actualDigest,reviewed:legacy.matchesReview(actualDigest),fresh:nil),.render)
        var bound=legacy
        bound.record(digest:actualDigest,shots:[],needsReview:false,note:nil)
        bound.ready=true
        XCTAssertEqual(bound.movieSourceDigest,frozenDigest);XCTAssertEqual(bound.sourceBoundMovieDigest,actualDigest)
        XCTAssertTrue(bound.matchesReview(actualDigest))
        bound.packageDigest=otherDigest
        XCTAssertNil(bound.sourceBoundMovieDigest)
        XCTAssertTrue(bound.reviewPending)

        let garbage=folder.appendingPathComponent("nonempty-but-not-movie.mp4")
        try Data("not a movie".utf8).write(to:garbage,options:.atomic)
        XCTAssertTrue(FilmSeriesProgress.isArtifact(garbage))
        do {
            try await NativeBatchReel.verify(BatchMovie(url:garbage,spec:alien.spec))
            XCTFail("A nonempty corrupt file is different from the verified substitute and has no candidate digest")
        } catch is CancellationError { throw CancellationError() } catch { /* native rejection */ }
        XCTAssertEqual(FilmEpisodeMovieLineage.choose(packageWasBound:true,recorded:actualDigest,
            onDisk:nil,reviewed:true,fresh:nil),.render)
    }
}
