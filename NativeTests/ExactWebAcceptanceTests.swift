import XCTest
@testable import Animuse

/// The host route tests dispatch; this exercises the real iOS local file output.
final class ExactWebAcceptanceTests: XCTestCase {
    @MainActor
    func testReviewedExactWebWritesOneFileAtSourceClock() async throws {
        let vm=AppModel()
        var project=Project(name:"Exact Web")
        try project.setFrameRate(numerator:24_000,denominator:1001)
        project.duration=project.frameClock.seconds(1_800)
        vm.project=project
        let command="逐帧导出无声网页"
        await vm.sendChat(command)
        let review=try XCTUnwrap(vm.pendingStudioHandoff)
        guard case .web(let recipe,let frames)=review.kind else { return XCTFail("Missing exact export review") }
        XCTAssertTrue(recipe.htmlEverySourceFrame)
        XCTAssertFalse(recipe.includeAudio)
        XCTAssertEqual(frames,1_800)
        XCTAssertNil(vm.exportTask)
        XCTAssertNil(vm.exportResult)
        vm.finishStudioHandoff(review,confirm:true)
        let task=try XCTUnwrap(vm.exportTask)
        await task.value
        let output=try XCTUnwrap(vm.exportResult)
        defer { try? FileManager.default.removeItem(at:output) }
        let html=try String(contentsOf:output,encoding:.utf8)
        XCTAssertEqual(vm.project,project)
        XCTAssertTrue(html.contains("\"n\":1801"))
        XCTAssertTrue(html.contains("\"fpsNumerator\":24000,\"fpsDenominator\":1001"))
        XCTAssertFalse(html.contains("\"spread\":true"))
        XCTAssertFalse(html.contains("data:audio/"))
    }
}
