import XCTest
@testable import Animuse

/// No synthetic readback or capability skip. Must run on a Metal-capable
/// simulator/device; the Linux controller proof does not satisfy this gate.
final class PictureQCAcceptanceTests: XCTestCase {
    @MainActor func testChatGateRenderSeekAndInvalidate() async throws {
        let vm = AppModel()
        vm.pause()
        var p = Project(name:"Pixel QA")
        p.canvasWidth = 320; p.canvasHeight = 180; p.fps = 24; p.duration = 1
        p.transparentBackground = true
        let rect = Rect(minX:-3,minY:-3,maxX:323,maxY:183)
        for (color,frames) in [("#DE2211",Set(0..<8)),("#1455D9",Set(8..<24).subtracting([11,14,15,19])),
                               ("#FFFFFF",Set([11])),("#000000",Set([14,15]))] {
            let art = VectorArt(shapes:[VectorShape(fillHex:color,commands:Shapes.rect(rect))])
            var layer = Layer(name:color,kind:.vector,art:art,bounds:art.bounds)
            for f in 0..<24 {
                layer.anim.opacity.setKey(time:p.frameClock.seconds(f),value:frames.contains(f) ? 1:0,easing:.linear)
            }
            p.layers.append(layer)
        }
        vm.project = p
        let version = vm.revision
        await vm.sendChat("像素审片 0到23帧 切点8")
        let gate = try XCTUnwrap(vm.pendingStudioHandoff)
        XCTAssertNil(vm.currentPictureReport)
        let r = try await vm.confirmPicture(gate)
        XCTAssertEqual(r.window.width,256)
        XCTAssertEqual(r.window.height,144)
        XCTAssertEqual(r.window.length,24)
        XCTAssertEqual(vm.currentPictureReport,r)
        XCTAssertFalse(r.findings.contains { $0.first == 8 && $0.kind == .jump })
        XCTAssertTrue(r.findings.contains { $0.kind == .clear && $0.first == 19 })
        XCTAssertTrue(r.findings.contains { $0.kind == .black && $0.first == 14 && $0.last == 15 })
        let flash = try XCTUnwrap(r.findings.first { $0.kind == .flash && $0.first == 11 })
        XCTAssertTrue(vm.locatePicture(flash,ticket:gate))
        XCTAssertEqual(vm.currentTime,11.0/24,accuracy:1e-7)
        XCTAssertFalse(vm.isPlaying)
        XCTAssertEqual(vm.project,p)
        XCTAssertEqual(vm.revision,version)
        XCTAssertFalse(vm.locatePicture(flash,ticket:gate))
        await vm.sendChat("将审片结果标记到时间轴")
        let notes = try XCTUnwrap(vm.pendingStudioHandoff)
        guard case .pictureNotes(let preview) = notes.kind else { return XCTFail("Missing review-marker draft") }
        XCTAssertTrue(preview.frames.contains(14))
        XCTAssertEqual(vm.project,p)
        vm.finishStudioHandoff(notes,confirm:true)
        XCTAssertTrue(vm.project.markersList.contains { $0.time == p.frameClock.seconds(14) && $0.name.contains("近乎全黑") })
        XCTAssertNil(vm.currentPictureReport)
        let expected = try ProjectFile.decode(JSONEncoder().encode(vm.project))
        XCTAssertEqual(vm.project,expected)
        vm.undo()
        XCTAssertEqual(vm.project,p)
    }
}
