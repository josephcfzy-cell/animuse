import XCTest
@preconcurrency import AVFoundation
import CoreVideo
@testable import Animuse

final class ProResAudioAcceptanceTests: XCTestCase {
    @MainActor
    func testVoicedMovieRetainsEncodedAlphaAndExactPCM() async throws {
        let dir = try scratch()
        defer { try? FileManager.default.removeItem(at:dir) }
        var project = scene()
        try project.setFrameRate(numerator:30_000,denominator:1_001)
        let a = try mixedAudio(in:&project)
        defer { try? FileManager.default.removeItem(at:a) }
        var opt = ExportOptions()
        opt.format = .proRes; opt.fps = project.fps
        XCTAssertFalse(opt.includeProResAudio)
        let original = try await Exporter().export(project:project,options:opt,workingDirectory:dir) { _ in }
        let silent = AVURLAsset(url:original.url)
        let absent = try await silent.loadTracks(withMediaType:.audio)
        XCTAssertTrue(absent.isEmpty)
        let plan = try ProResSoundtrack(clock:project.frameClock,frames:original.frameCount,duration:project.duration)
        let sound = try ProResAudioMovie.stage(source:a,plan:plan,in:dir)
        let target = dir.appendingPathComponent("with-sound.mov")
        try await ProResAudioMovie.mux(video:original.url,sound:sound,clock:project.frameClock,
                                      frames:original.frameCount,samples:plan.count,to:target)
        let mixed = AVURLAsset(url:target)
        let sourceFrames = try await packets(silent,media:.video)
        let voicedFrames = try await packets(mixed,media:.video)
        XCTAssertEqual(sourceFrames,voicedFrames,"Every compressed ProRes access unit, including alpha, is unchanged")
        XCTAssertEqual(voicedFrames.count,original.frameCount)
        let expected = try Data(contentsOf:sound).dropFirst(44)
        let samples = try await packets(mixed,media:.audio).reduce(into:Data()) { $0.append($1) }
        XCTAssertEqual(samples,Data(expected))
        XCTAssertEqual(samples.count,4*plan.count)
        XCTAssertEqual(expected.suffix(4*(plan.count-plan.audibleLimit)),Data(count:4*(plan.count-plan.audibleLimit)))
        try await inspectAlpha(mixed)

        // Exercise normal Exporter invocation as well as the isolated remux.
        opt.includeProResAudio = true
        let movie = try await Exporter().export(project:project,options:opt,workingDirectory:dir) { _ in }
        let result = AVURLAsset(url:movie.url)
        let actual = try await packets(result,media:.audio).reduce(into:Data()) { $0.append($1) }
        XCTAssertEqual(actual,samples)
        try await inspectAlpha(result)
        XCTAssertEqual(movie.frameCount,original.frameCount)
    }

    @MainActor
    func testChatConfirmationAndStaleMasterDoNotExport() async throws {
        let vm = AppModel()
        vm.plannerKind = .builtin
        var p = scene()
        let a = try mixedAudio(in:&p)
        defer { try? FileManager.default.removeItem(at:a) }
        vm.project = p
        await vm.sendChat("导出有声 ProRes")
        let draft = try XCTUnwrap(vm.pendingStudioHandoff)
        guard case let .proResMovie(o,_) = draft.kind else { return XCTFail("missing ProRes review") }
        XCTAssertTrue(o.includeProResAudio); XCTAssertNil(vm.exportTask)
        vm.finishStudioHandoff(draft,confirm:false)
        XCTAssertNil(vm.exportTask); XCTAssertNil(vm.exportResult); XCTAssertEqual(vm.project,p)
        await vm.sendChat("导出有声 ProRes")
        let stale = try XCTUnwrap(vm.pendingStudioHandoff)
        vm.mutate { $0.audioArrangement?.needsRender = true }
        vm.finishStudioHandoff(stale,confirm:true)
        XCTAssertNil(vm.exportTask); XCTAssertNil(vm.exportResult)
        XCTAssertThrowsError(try ProResSoundtrack.source(in:vm.project))
        vm.mutate {
            $0.audioArrangement?.clips = []
            $0.audioArrangement?.needsRender = true
        }
        await vm.sendChat("导出有声 ProRes")
        XCTAssertNil(vm.pendingStudioHandoff, "removing all stems cannot restore the previous voice")
        XCTAssertNil(vm.exportTask)
        await vm.sendChat("导出无声 ProRes")
        let muted = try XCTUnwrap(vm.pendingStudioHandoff)
        guard case let .proResMovie(silent,_) = muted.kind else { return XCTFail("missing muted review") }
        XCTAssertFalse(silent.includeProResAudio)
        vm.finishStudioHandoff(muted,confirm:false)
        XCTAssertNil(vm.exportTask); XCTAssertNil(vm.exportResult)
    }

    private func scene() -> Project {
        var project = Project(name:"透明音轨")
        project.canvasWidth = 128; project.canvasHeight = 96
        project.duration = 0.48
        let bounds = Rect(minX:20,minY:35,maxX:54,maxY:65)
        let art = VectorArt(shapes:[VectorShape(fillHex:"#EB3238",commands:Shapes.rect(bounds),opacity:0.45)])
        var panel = Layer(name:"半透明",kind:.vector,art:art,pivot:bounds.center,bounds:bounds)
        panel.anim.x.setKey(time:0,value:0,easing:.linear)
        panel.anim.x.setKey(time:project.duration,value:50,easing:.linear)
        project.layers = [panel]
        return project
    }

    private func scratch() throws -> URL {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at:dir,withIntermediateDirectories:false)
        return dir
    }

    private func mixedAudio(in p:inout Project) throws -> URL {
        let original = AudioTrack(fileName:"fake-source.wav",displayName:"上层",duration:1)
        var mix = AudioArrangement()
        var clip = AudioArrangement.Clip(source:original,start:0.08)
        clip.length = 0.32; clip.gain = 0.4; clip.pan = 0.25
        var muted = AudioArrangement.Clip(source:AudioTrack(fileName:"muted.wav",displayName:"静音",duration:1))
        muted.muted = true
        mix.clips = [clip,muted]
        p.audioArrangement = mix
        let output = try AudioMixEngine.render(mix,duration:p.duration) { source, range, consume in
            XCTAssertEqual(source.fileName,original.fileName)
            try consume(range.flatMap { i -> [Float] in
                let t = Double(i)/48_000
                return [Float(sin(2 * .pi * 419 * t)),Float(sin(2 * .pi * 823 * t))]
            })
        }
        let url = ProjectStore.audioDirectory.appendingPathComponent("test-ProRes-"+UUID().uuidString+".wav")
        try output.write(to:url)
        try AudioMixEngine.publish(AudioTrack(fileName:url.lastPathComponent,displayName:"原生混音",duration:output.duration),mix:mix,to:&p)
        return url
    }

    private func packets(_ asset:AVURLAsset,media:AVMediaType) async throws -> [Data] {
        let tracks = try await asset.loadTracks(withMediaType:media)
        let track = try XCTUnwrap(tracks.first)
        let reader = try AVAssetReader(asset:asset)
        let packets = AVAssetReaderTrackOutput(track:track,outputSettings:nil)
        guard reader.canAdd(packets) else { throw AcceptanceFixture.Failure.decoding }
        reader.add(packets)
        guard reader.startReading() else { throw AcceptanceFixture.Failure.decoding }
        var result = [Data]()
        while let unit = packets.copyNextSampleBuffer() {
            let buffer = try XCTUnwrap(CMSampleBufferGetDataBuffer(unit))
            var bytes = Data(count:CMBlockBufferGetDataLength(buffer))
            let status = bytes.withUnsafeMutableBytes { (pointer:UnsafeMutableRawBufferPointer) in
                CMBlockBufferCopyDataBytes(buffer,atOffset:0,dataLength:pointer.count,destination:pointer.baseAddress!)
            }
            XCTAssertEqual(status,kCMBlockBufferNoErr)
            result.append(bytes)
        }
        XCTAssertEqual(reader.status,.completed)
        return result
    }

    private func inspectAlpha(_ asset:AVURLAsset) async throws {
        let tracks = try await asset.loadTracks(withMediaType:.video)
        let track = try XCTUnwrap(tracks.first)
        let reader = try AVAssetReader(asset:asset)
        let output = AVAssetReaderTrackOutput(track:track,outputSettings:[
            kCVPixelBufferPixelFormatTypeKey as String:kCVPixelFormatType_32BGRA])
        guard reader.canAdd(output) else { throw AcceptanceFixture.Failure.decoding }
        reader.add(output)
        guard reader.startReading() else { throw AcceptanceFixture.Failure.decoding }
        var positions = [Int]()
        while let sample = output.copyNextSampleBuffer() {
            let buffer = try XCTUnwrap(CMSampleBufferGetImageBuffer(sample))
            CVPixelBufferLockBaseAddress(buffer,.readOnly)
            defer { CVPixelBufferUnlockBaseAddress(buffer,.readOnly) }
            let data = try XCTUnwrap(CVPixelBufferGetBaseAddress(buffer)).assumingMemoryBound(to:UInt8.self)
            let row = CVPixelBufferGetBytesPerRow(buffer)
            XCTAssertLessThan(data[3],2)
            let mask = (0..<128).filter { (113...117).contains(data[row*48 + $0*4+3]) }
            XCTAssertGreaterThan(mask.count,25)
            positions.append(try XCTUnwrap(mask.first))
        }
        XCTAssertEqual(reader.status,.completed)
        if let head = positions.first, let tail = positions.last { XCTAssertGreaterThan(tail-head,30) }
        else { XCTFail("missing alpha pictures") }
    }
}
