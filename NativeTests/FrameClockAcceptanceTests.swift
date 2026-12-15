import XCTest
@preconcurrency import AVFoundation
@testable import Animuse

/// Must run in the app host. A parse check or the FFmpeg proof is not a pass.
final class FrameClockAcceptanceTests: XCTestCase {
    @MainActor
    func testHighRateProjectAndEncodedCadence() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at:root,withIntermediateDirectories:false)
        defer { try? FileManager.default.removeItem(at:root) }
        let vm = AppModel()
        var base = AcceptanceFixture.scene()
        base.duration = 1
        base.audio = nil
        vm.project = base
        vm.setTimelineClock(try FrameClock(numerator:120,denominator:1))
        vm.scrub(to:0)
        vm.stepFrames(119)
        XCTAssertEqual(vm.currentTime,119.0/120.0,accuracy:1e-10)
        let reopened = try ProjectFile.decode(JSONEncoder().encode(vm.project))
        XCTAssertEqual(reopened.fps,120)
        var settings = ExportOptions()
        settings.fps = 120
        settings.includeAudio = false
        let movie = try await Exporter().export(project:reopened,options:settings,workingDirectory:root) { _ in }
        XCTAssertEqual(movie.frameCount,120)
        let dims = try Exporter.dimensions(project:reopened,options:settings)
        let spec = BatchMovieSpec(width:dims.0,height:dims.1,fps:120,frames:120,hasAudio:false)
        try await NativeBatchReel.verify(BatchMovie(url:movie.url,spec:spec))
    }

    @MainActor
    func testFractionalClockUndoReopenAndAudioMovie() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at:root,withIntermediateDirectories:false)
        defer { try? FileManager.default.removeItem(at:root) }
        let cue = ProjectStore.audioDirectory.appendingPathComponent(UUID().uuidString+".wav")
        try AcceptanceFixture.writeCues(cue)
        defer { try? FileManager.default.removeItem(at:cue) }

        for nominal in [24,30,60] {
            let vm = AppModel()
            var base = AcceptanceFixture.scene()
            base.fps = nominal
            base.duration = 2.002
            base.audio = AudioTrack(fileName:cue.lastPathComponent,displayName:"Clock",duration:4)
            vm.project = base
            let clock = try FrameClock(numerator:nominal*1000,denominator:1001)
            vm.setTimelineClock(clock)
            XCTAssertEqual(vm.project.frameClock,clock)
            vm.undo()
            XCTAssertEqual(vm.project,base)
            vm.redo()
            vm.scrub(to:0)
            vm.stepFrames(nominal)
            XCTAssertEqual(vm.currentTime,1.001,accuracy:1e-10)
            let reopened = try ProjectFile.decode(JSONEncoder().encode(vm.project))
            XCTAssertEqual(reopened.frameClock,clock)
            var settings = ExportOptions()
            settings.fps = nominal
            settings.includeAudio = true
            let movie = try await Exporter().export(project:reopened,options:settings,workingDirectory:root) { _ in }
            XCTAssertEqual(movie.frameCount,2*nominal)
            let dims = try Exporter.dimensions(project:reopened,options:settings)
            let spec = BatchMovieSpec(width:dims.0,height:dims.1,fps:nominal,frames:2*nominal,
                                      hasAudio:true,frameRateDenominator:1001)
            // Read every encoded display timestamp, not just nominalFrameRate.
            try await NativeBatchReel.verify(BatchMovie(url:movie.url,spec:spec))
            let tracks = try await AVURLAsset(url:movie.url).loadTracks(withMediaType:.audio)
            let audio = try XCTUnwrap(tracks.first)
            let range = try await audio.load(.timeRange)
            XCTAssertEqual(range.start.seconds,0,accuracy:1.0/48_000)
            XCTAssertEqual(range.duration.seconds,2.002,accuracy:1.0/48_000)
        }
    }
}
