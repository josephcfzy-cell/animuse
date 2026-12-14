import XCTest
@testable import Animuse

/// Hosted test, intentionally fails rather than replacing Metal with a CPU mock.
final class MeshStageAcceptanceTests: XCTestCase {
    func testOBJDepthAndSwitchFramesReachMetal() throws {
        var p = Project()
        p.canvasWidth = 480; p.canvasHeight = 480; p.fps = 24
        p.transparentBackground = true
        var m = try MeshStage.obj(Data("""
        v -1 -1 0.8
        v 1 -1 -0.8
        v 0 1 0
        v -1 -1 -0.8
        v 1 -1 0.8
        v 0 1 0
        f 1 2 3
        f 4 5 6
        """.utf8))
        m.frames = 5; m.spin = 35; m.yaw = 0; m.pitch = 0; m.color = "#FFFFFF"
        try m.bake(name:"Depth",in:&p)
        let opened = try ProjectFile.decode(JSONEncoder().encode(p))
        let gpu = try XCTUnwrap(Renderer.make())
        XCTAssertNil(gpu.setupError)
        gpu.prepare(project:opened)
        let first = try XCTUnwrap(gpu.renderBGRA(project:opened,time:0,width:480,height:480))
        let last = try XCTUnwrap(gpu.renderBGRA(project:opened,time:4.0/24,width:480,height:480))
        let held = try XCTUnwrap(gpu.renderBGRA(project:opened,time:8.0/24,width:480,height:480))
        XCTAssertEqual(first.count,480*480*4)
        let left = (240*480+213)*4, right = (240*480+267)*4
        XCTAssertGreaterThan(Int(first[right])-Int(first[left]),45)
        XCTAssertEqual(first[right+3],255)
        XCTAssertEqual(first[3],0)
        XCTAssertTrue(first != last)
        XCTAssertTrue(last == held)
    }
}
