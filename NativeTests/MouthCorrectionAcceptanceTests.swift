import XCTest
@preconcurrency import AVFoundation
@testable import Animuse

/// A stereo file through the actual AVAudioFile reader, native switch, undo
/// history and Metal shader. Does not grant or test microphone/Speech access.
final class MouthCorrectionAcceptanceTests: XCTestCase {
    @MainActor
    func testStereoGateRetakeUndoAndMetal() throws {
        let url = ProjectStore.audioDirectory.appendingPathComponent(UUID().uuidString + ".wav")
        defer { try? FileManager.default.removeItem(at: url) }
        var pcm = [Float]()
        for i in 0..<48_000 {
            let sample: Float = (12_000..<36_000).contains(i) ? Float(sin(Double(i) * .pi / 50)) * 0.5 : 0
            // Opposite polarity would sum to zero in a buggy amplitude reader.
            pcm.append(sample)
            pcm.append(-sample)
        }
        try VoiceSamples.writeWAV(url, samples: pcm, sampleRate: 48_000, channels: 2)
        let rms = try LipSync.rms(url: url, fps: 24, duration: 1, smoothing: false)
        let energy = try MouthCorrection.energy(rms:rms,startFrame:0,frameCount:24,gateDB:-42)
        XCTAssertEqual(energy,"000000333333333333000000")
        var p = Project(name:"Stereo gate")
        p.canvasWidth = 96; p.canvasHeight = 96; p.fps = 24; p.duration = 1
        p.audio = AudioTrack(fileName:url.lastPathComponent,displayName:"Test",duration:1)
        var mouth = Layer(name:"口型组",kind:.switchLayer,tags:["mouth"])
        let children: [Layer] = (0..<4).map { slot in
            let shape = VectorShape(fillHex:"#F73955",commands:Shapes.circle(center:Vec2(48,48),r:5 + Double(slot) * 9))
            let art = VectorArt(shapes:[shape])
            return Layer(name:"slot_\(slot)",kind:.vector,parentID:mouth.id,order:slot,art:art,bounds:art.bounds)
        }
        mouth.childIDs = children.map(\.id)
        p.layers = [mouth] + children
        let vm = AppModel()
        vm.project = p
        let request = MouthCorrection.Command(layerID:mouth.id,startFrame:0,frameCount:24,mode:.levels,text:energy)
        XCTAssertEqual(try vm.correctMouth(request,epoch:vm.documentEpoch,revision:vm.revision),12)
        let reopened = try ProjectFile.decode(JSONEncoder().encode(vm.project))
        let renderer = try XCTUnwrap(Renderer.make())
        renderer.prepare(project:reopened)
        let closed = try XCTUnwrap(renderer.renderBGRA(project:reopened,time:5.0/24,width:96,height:96))
        let open = try XCTUnwrap(renderer.renderBGRA(project:reopened,time:6.0/24,width:96,height:96))
        let after = try XCTUnwrap(renderer.renderBGRA(project:reopened,time:18.0/24,width:96,height:96))
        XCTAssertNotEqual(closed,open)
        XCTAssertEqual(closed,after)
        vm.undo()
        XCTAssertEqual(vm.project,p)
        vm.redo()
        XCTAssertEqual(vm.project,reopened)
    }
}
