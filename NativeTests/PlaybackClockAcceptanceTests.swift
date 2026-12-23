import XCTest
@testable import Animuse

/// Playback costs that a still canvas cannot show: an empty document keeps the
/// playing state without a clock, the clock follows the content, and the
/// interface hears about whole project frames only.
final class PlaybackClockAcceptanceTests: XCTestCase {
    @MainActor
    func testEmptyDocumentWaitsForContentAndTheClockFollowsIt() {
        let vm = AppModel()
        var empty = Project(name: "Empty")
        empty.duration = 2
        vm.project = empty
        vm.play()
        defer { vm.pause() }
        XCTAssertTrue(vm.isPlaying, "the canvas stays live")
        XCTAssertFalse(vm.playbackClockRunning, "nothing on screen or in the speakers can change")

        vm.project = AcceptanceFixture.scene()
        XCTAssertTrue(vm.playbackClockRunning, "content that arrives while playing starts the clock")

        vm.project = empty
        XCTAssertFalse(vm.playbackClockRunning)
        XCTAssertTrue(vm.isPlaying)

        vm.project = AcceptanceFixture.scene()
        XCTAssertTrue(vm.playbackClockRunning)
        vm.pause()
        XCTAssertFalse(vm.playbackClockRunning)
        XCTAssertFalse(vm.isPlaying)
        vm.project = empty
        XCTAssertFalse(vm.playbackClockRunning, "a paused document never starts a clock by itself")
    }

    @MainActor
    func testPlaybackAnnouncesTheClockOncePerProjectFrame() {
        let vm = AppModel()
        vm.project = AcceptanceFixture.scene()   // 24 fps
        vm.scrub(to: 0)
        var announced = 0
        let subscription = vm.objectWillChange.sink { _ in announced += 1 }
        defer { subscription.cancel() }
        // Half a frame at a time: 48 steps cover one second, 24 frames.
        for step in 1...48 {
            vm.advanceClock(to: Double(step) / 48)
            XCTAssertEqual(vm.currentTime, Double(step) / 48, accuracy: 1e-12, "the clock keeps the exact time")
        }
        XCTAssertEqual(announced, 24)
        // A scrub still announces every change of the playhead.
        vm.scrub(to: 0.5)
        let afterScrub = announced
        XCTAssertGreaterThan(afterScrub, 24)
        vm.advanceClock(to: 0.51)
        XCTAssertEqual(announced, afterScrub, "half a frame later is still the same picture")
        vm.advanceClock(to: 0.01)
        XCTAssertEqual(announced, afterScrub + 1, "a loop restart is a new picture")
    }
}
