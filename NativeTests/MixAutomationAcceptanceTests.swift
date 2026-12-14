import XCTest
@testable import Animuse

/// AVFoundation import, actual preview and publish destinations. Uses only
/// newly generated test files, never the microphone or a user's current mix.
final class MixAutomationAcceptanceTests: XCTestCase {
    func testAutomationPansAtExactSampleAndPreviewDoesNotPublish() async throws {
        let input = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".wav")
        defer { try? FileManager.default.removeItem(at:input) }
        try VoiceSamples.writeWAV(input,samples:[Float](repeating:0.4,count:48000),sampleRate:48000)
        let source = try Data(contentsOf:input)
        let staged = try await AudioMixFiles.stage(selected:input,master:nil,previous:nil,start:0)
        defer { if let file = staged.copied { try? FileManager.default.removeItem(at:file) } }
        var mix = staged.arrangement
        let id = try XCTUnwrap(mix.clips.first?.id)
        for (n,v) in [(0,-1.0),(24001,1.0)] {
            try mix.automate(clipID:id,lane:.pan,edit:.set(.init(sample:n,value:v,curve:.hold)))
        }
        for (n,v) in [(0,0.25),(48000,1.0)] {
            try mix.automate(clipID:id,lane:.gain,edit:.set(.init(sample:n,value:v,curve:.smooth)))
        }
        var p = Project(name:"Automation")
        p.fps = 24; p.duration = 1; p.audioArrangement = mix
        let preview = try await AudioMixFiles.render(mix,duration:p.duration,preview:true)
        defer { try? FileManager.default.removeItem(at:preview.url) }
        XCTAssertNil(p.audio)
        XCTAssertTrue(p.audioArrangement?.needsRender == true)
        let published = try await AudioMixFiles.render(mix,duration:p.duration,preview:false)
        defer { try? FileManager.default.removeItem(at:published.url) }
        XCTAssertNotEqual(preview.url,published.url)
        XCTAssertEqual(try Data(contentsOf:preview.url),try Data(contentsOf:published.url))
        let samples = try XCTUnwrap(VoiceSamples.readWAV(published.url,sampleRate:48000,channels:2))
        XCTAssertEqual(samples.count,96000)
        XCTAssertEqual(samples[0],0.1,accuracy:0.0002)
        XCTAssertEqual(samples[48000],0.25,accuracy:0.0002)
        XCTAssertEqual(samples[48001],0)
        XCTAssertEqual(samples[48002],0)
        XCTAssertEqual(samples[48003],0.25,accuracy:0.0002)
        XCTAssertEqual(samples[95999],0.4,accuracy:0.0002)
        try AudioMixEngine.publish(published.track,mix:mix,to:&p)
        XCTAssertTrue(p.audioArrangement?.isPublished(in:p) == true)
        try p.audioArrangement?.automate(clipID:id,lane:.pan,edit:.clear)
        XCTAssertEqual(p.audio,published.track)
        XCTAssertTrue(p.audioArrangement?.isPublished(in:p) == false)
        XCTAssertEqual(try Data(contentsOf:input),source)
    }
}

extension MixAutomationAcceptanceTests {
    /// Bus routing before the first import must still stage the original
    /// project master. Soloed project-clock balance flips at sample 24001.
    func testBusFirstThenImportAndPreview() async throws {
        let input = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".wav")
        defer { try? FileManager.default.removeItem(at:input) }
        try VoiceSamples.writeWAV(input,samples:[Float](repeating:0.4,count:48000),sampleRate:48000)
        let original = try await AudioMixFiles.stage(selected:input,master:nil,previous:nil,start:0)
        defer { if let file = original.copied { try? FileManager.default.removeItem(at:file) } }
        let track = try XCTUnwrap(original.arrangement.clips.first?.source)
        var empty = AudioArrangement()
        try empty.editBus(.create(slot:2,name:"对白"))
        let bus = try XCTUnwrap(empty.bus(slot:2))
        let staged = try await AudioMixFiles.stage(selected:input,master:track,previous:empty,start:0.1)
        defer { if let file = staged.copied { try? FileManager.default.removeItem(at:file) } }
        var mix = staged.arrangement
        XCTAssertEqual(mix.clips.count,2)
        XCTAssertEqual(mix.clips.first?.source.fileName,track.fileName)
        let clip = try XCTUnwrap(mix.clips.last)
        try mix.editBus(.route(clip:clip.id,to:bus.id))
        try mix.editBus(.update(bus.id,.solo(true)))
        try mix.editBus(.update(bus.id,.gain(0.5)))
        for (n,v) in [(0,-1.0),(24001,1.0)] {
            try mix.editBus(.update(bus.id,.automate(.pan,.set(.init(sample:n,value:v,curve:.hold)))))
        }
        var p = Project(name:"Stereo bus")
        p.duration = 1; p.audio = track; p.audioArrangement = mix
        let preview = try await AudioMixFiles.render(mix,duration:p.duration,preview:true)
        defer { try? FileManager.default.removeItem(at:preview.url) }
        XCTAssertEqual(p.audio,track)
        let samples = try XCTUnwrap(VoiceSamples.readWAV(preview.url,sampleRate:48000,channels:2))
        XCTAssertEqual(samples.count,96000)
        XCTAssertTrue(samples.prefix(9600).allSatisfy { $0 == 0 })
        XCTAssertEqual(samples[48000],0.2,accuracy:0.0002)
        XCTAssertEqual(samples[48001],0)
        XCTAssertEqual(samples[48002],0)
        XCTAssertEqual(samples[48003],0.2,accuracy:0.0002)
        let published = try await AudioMixFiles.render(mix,duration:p.duration,preview:false)
        defer { try? FileManager.default.removeItem(at:published.url) }
        XCTAssertEqual(try Data(contentsOf:preview.url),try Data(contentsOf:published.url))
        try AudioMixEngine.publish(published.track,mix:mix,to:&p)
        try p.audioArrangement?.editBus(.update(bus.id,.remove))
        XCTAssertEqual(p.audio,published.track)
        XCTAssertNil(p.audioArrangement?.clips.last?.busID)
        XCTAssertTrue(p.audioArrangement?.needsRender == true)
    }
}

extension MixAutomationAcceptanceTests {
    /// Device-only: actual AVAudioFile -> expanded playback -> accepted print.
    /// No user files, cloud synthesis, microphone or audio playback required.
    func testStretchStereoFractionalClockAndReset() async throws {
        var p = Project(name:"T06")
        try p.setFrameRate(numerator:30000,denominator:1001)
        p.duration = p.frameClock.seconds(90)
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".wav")
        defer { try? FileManager.default.removeItem(at:url) }
        var pcm = [Float]()
        for i in 0..<48000 {
            let value = Float(0.3 + 0.2*sin(2*Double.pi*440*Double(i)/48000))
            pcm += [value,-value]
        }
        try VoiceSamples.writeWAV(url,samples:pcm,sampleRate:48000,channels:2)
        let original = try Data(contentsOf:url)
        let stage = try await AudioMixFiles.stage(selected:url,master:nil,previous:nil,start:p.frameClock.seconds(4))
        defer { if let copy = stage.copied { try? FileManager.default.removeItem(at:copy) } }
        p.audioArrangement = stage.arrangement
        let id = try XCTUnwrap(stage.arrangement.clips.first?.id)
        try AudioArrangement.stretch(&p,clipID:id,untilFrame:43)
        let draft = try XCTUnwrap(p.audioArrangement)
        XCTAssertEqual(draft.clips.first?.stretchedSamples,62463)
        let preview = try await AudioMixFiles.render(draft,duration:p.duration,preview:true)
        defer { try? FileManager.default.removeItem(at:preview.url) }
        let output = try XCTUnwrap(VoiceSamples.readWAV(preview.url,sampleRate:48000,channels:2))
        XCTAssertNil(p.audio)
        XCTAssertEqual(output.count,2*144144)
        XCTAssertTrue(output.prefix(2*6406).allSatisfy { $0 == 0 })
        XCTAssertTrue(output.dropFirst(2*68869).allSatisfy { $0 == 0 })
        XCTAssertTrue((6406..<68869).allSatisfy { output[2*$0] > 0.09 && output[2*$0] == -output[2*$0+1] })
        let actual = try await AudioMixFiles.render(draft,duration:p.duration,preview:false)
        defer { try? FileManager.default.removeItem(at:actual.url) }
        XCTAssertEqual(try Data(contentsOf:preview.url),try Data(contentsOf:actual.url))
        try AudioMixEngine.publish(actual.track,mix:draft,to:&p)
        try AudioArrangement.stretch(&p,clipID:id,untilFrame:nil)
        XCTAssertEqual(p.audio,actual.track)
        XCTAssertEqual(p.audioArrangement?.clips,stage.arrangement.clips)
        XCTAssertTrue(p.audioArrangement?.needsRender == true)
        XCTAssertEqual(try Data(contentsOf:url),original)
    }
}
