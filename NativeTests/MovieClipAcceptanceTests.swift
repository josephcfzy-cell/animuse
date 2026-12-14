import XCTest
@preconcurrency import AVFoundation
@testable import Animuse

/// Requires a real app host. The video is created by the app's native
/// exporter, then imported from the user-selection boundary with AVFoundation.
final class MovieClipAcceptanceTests: XCTestCase {
    @MainActor
    func testReviewedMovieReverseReopenAudioAndMetal() async throws {
        let fs = FileManager.default
        let root = fs.temporaryDirectory.appendingPathComponent(UUID().uuidString,isDirectory:true)
        try fs.createDirectory(at:root,withIntermediateDirectories:false)
        defer { try? fs.removeItem(at:root) }
        let cues = ProjectStore.audioDirectory.appendingPathComponent(UUID().uuidString+".wav")
        try AcceptanceFixture.writeCues(cues)
        defer { try? fs.removeItem(at:cues) }
        var scene = AcceptanceFixture.scene()
        scene.audio = AudioTrack(fileName:cues.lastPathComponent,displayName:"Cue",duration:4)
        var options = ExportOptions()
        options.fps = 24; options.includeAudio = true
        let source = try await Exporter().export(project:scene,options:options,workingDirectory:root) { _ in }
        let vm = AppModel()
        var p = Project(name:"L22")
        p.canvasWidth = 640; p.canvasHeight = 360; p.duration = 2; p.fps = 24
        p.transparentBackground = true
        vm.project = p; vm.scrub(to:0)
        let plan = try await BuiltInPlannerService().plan(prompt:"导入有声电影 源0到23帧 放到4帧 倒放100%",
                                                          context:PlannerContext(project:p))
        let operation = try XCTUnwrap(plan.actions.first)
        _ = vm.presentStudioHandoff(operation,inChat:false)
        let approval = try XCTUnwrap(vm.pendingStudioHandoff)
        let candidate = try await vm.stageMedia(approval,files:[source.url])
        XCTAssertEqual(vm.project,p)
        let staged = try XCTUnwrap(candidate.movieStem)
        let wav = ProjectStore.audioDirectory.appendingPathComponent(staged.name)
        XCTAssertFalse(fs.fileExists(atPath:wav.path))
        try vm.acceptMedia(approval,review:candidate)
        defer { try? fs.removeItem(at:wav) }
        let stereo = try XCTUnwrap(VoiceSamples.readWAV(wav,sampleRate:48_000,channels:2))
        XCTAssertEqual(stereo.count,96_000)
        XCTAssertLessThan(stereo.prefix(18_000).map { abs($0) }.max() ?? 1,0.04)
        XCTAssertGreaterThan(stereo[60_000..<75_000].map { abs($0) }.max() ?? 0,0.1)
        let url = root.appendingPathComponent("Cut.animuse-pack")
        try ProjectPack.save(vm.project,audioURL:nil,to:url,sourceDirectory:ProjectStore.audioDirectory)
        let opened = try ProjectPack.loadSources(Data(contentsOf:url))
        XCTAssertEqual(opened.project,vm.project)
        XCTAssertEqual(opened.sources[staged.name],staged.wav)
        let strip = try XCTUnwrap(opened.project.audioArrangement?.clips.first)
        XCTAssertEqual(strip.start,4.0/24,accuracy:1.0/48_000)
        let gpu = try XCTUnwrap(Renderer.make())
        XCTAssertNil(gpu.setupError)
        gpu.prepare(project:opened.project)
        for frame in [3,4,11,19,27,28] {
            let pixels = try XCTUnwrap(gpu.renderBGRA(project:opened.project,time:Double(frame)/24,width:640,height:360))
            let base = 4*640*180
            if !(4..<28).contains(frame) {
                XCTAssertEqual(pixels[base+4*320+3],0)
            } else {
                let hits = (0..<640).filter { x in
                    let i = base+4*x
                    return pixels[i+2] > 150 && pixels[i+1] < 125 && pixels[i] < 125
                }
                XCTAssertFalse(hits.isEmpty)
                let center = Double(hits.reduce(0,+))/Double(max(1,hits.count))+0.5
                XCTAssertEqual(center,160+AcceptanceFixture.expectedX(27-frame),accuracy:4)
            }
        }
        vm.undo()
        XCTAssertEqual(vm.project,p)
        vm.redo()
        XCTAssertEqual(vm.project,opened.project)
        XCTAssertTrue(fs.fileExists(atPath:wav.path))

        // T06: same source, same IDs. Change a reversed tape-speed cut into
        // a forwards pitch-locked edit; both views must follow the new clock.
        let typed = try await BuiltInPlannerService().plan(
            prompt:"保调音画重剪 1 源0到23帧 放到4帧 正放75%",context:PlannerContext(project:vm.project))
        let pitchEdit = try XCTUnwrap(typed.actions.first)
        XCTAssertEqual(pitchEdit.shape,"videoPitch")
        _ = vm.presentStudioHandoff(pitchEdit,inChat:false)
        let ticket = try XCTUnwrap(vm.pendingStudioHandoff)
        let proposed = try await vm.stageMedia(ticket,files:[source.url])
        let pitchStem = try XCTUnwrap(proposed.movieStem)
        XCTAssertEqual(pitchStem.id,staged.id)
        XCTAssertEqual(pitchStem.wav.count,44+48_000*4)
        XCTAssertEqual(pitchStem.audition.count,44+64_000*4)
        let retained = ProjectStore.audioDirectory.appendingPathComponent(pitchStem.name)
        XCTAssertFalse(fs.fileExists(atPath:retained.path))
        XCTAssertEqual(vm.project,opened.project)
        try vm.acceptMedia(ticket,review:proposed)
        defer { try? fs.removeItem(at:retained) }
        let pitchArchive = root.appendingPathComponent("Pitch.animuse-pack")
        try ProjectPack.save(vm.project,audioURL:nil,to:pitchArchive,sourceDirectory:ProjectStore.audioDirectory)
        let pitchOpened = try ProjectPack.loadSources(Data(contentsOf:pitchArchive))
        XCTAssertEqual(pitchOpened.sources[pitchStem.name],pitchStem.wav)
        XCTAssertEqual(try Data(contentsOf:wav),staged.wav)
        let mix = try XCTUnwrap(pitchOpened.project.audioArrangement)
        XCTAssertEqual(mix.clips.first?.stretchedSamples,64_000)
        let heard = try await AudioMixFiles.render(mix,duration:2,preview:true)
        defer { try? fs.removeItem(at:heard.url) }
        let audio = try XCTUnwrap(VoiceSamples.readWAV(heard.url,sampleRate:48_000,channels:2))
        XCTAssertEqual(audio.count,2*48_000*2)
        XCTAssertTrue(audio.prefix(2*8_000).allSatisfy { $0 == 0 })
        XCTAssertTrue(audio.dropFirst(2*72_000).allSatisfy { $0 == 0 })
        // Count positive-going zero crossings well inside the first cue.
        let rising = (18_000..<30_000).filter { k in
            audio[2*(k-1)] <= 0 && audio[2*k] > 0
        }
        XCTAssertEqual(Double(rising.count)*4,440,accuracy:8)
        gpu.prepare(project:pitchOpened.project)
        for frame in [3,4,12,20,28,35,36] {
            let pixels = try XCTUnwrap(gpu.renderBGRA(project:pitchOpened.project,time:Double(frame)/24,width:640,height:360))
            let base = 4*640*180
            if !(4..<36).contains(frame) {
                XCTAssertEqual(pixels[base+4*320+3],0)
            } else {
                let hits = (0..<640).filter { x in
                    let i = base+4*x
                    return pixels[i+2] > 150 && pixels[i+1] < 125 && pixels[i] < 125
                }
                XCTAssertFalse(hits.isEmpty)
                let center = Double(hits.reduce(0,+))/Double(max(1,hits.count))+0.5
                XCTAssertEqual(center,160+AcceptanceFixture.expectedX((frame-4)*3/4),accuracy:4)
            }
        }
        vm.undo()
        XCTAssertEqual(vm.project,opened.project)
        vm.redo()
        XCTAssertEqual(vm.project,pitchOpened.project)
    }
}
