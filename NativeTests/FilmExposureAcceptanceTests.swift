import XCTest
@testable import Animuse

/// This test needs the iOS app host and its Metal library. The Linux proof
/// substitutes only the scene rasterizer; it cannot count as this test.
final class FilmExposureAcceptanceTests: XCTestCase {
    func testMetalShutterGrainAndAlpha() throws {
        var p = Project(name: "Film exposure")
        p.fps = 24; p.duration = 1
        p.canvasWidth = 320; p.canvasHeight = 96; p.transparentBackground = true
        let art = VectorArt(shapes: [VectorShape(fillHex: "#808080", commands:
            Shapes.rect(Rect(minX: 0, minY: 20, maxX: 32, maxY: 76)))])
        var l = Layer(name: "Silver", kind: .vector, art: art, bounds: art.bounds)
        l.anim.x.setKey(time: 0, value: 0, easing: .linear)
        l.anim.x.setKey(time: 0.5, value: 288)
        p.layers = [l]
        let worker = try XCTUnwrap(Renderer.make())
        XCTAssertNil(worker.setupError)
        worker.prepare(project: p, streamingShotAssets: true)
        func pixels(_ scene: Project) throws -> [UInt8] {
            try XCTUnwrap(worker.renderBGRA(project: scene, time: 0.25, width: 320, height: 96))
        }
        let crisp = try pixels(p)
        let leading = (48 * 320 + 139) * 4
        XCTAssertEqual(crisp[leading + 3], 0)
        p.camera.exposure = FilmExposure(angle: 360, samples: 12, grain: 0)
        let film = try pixels(p)
        XCTAssertGreaterThan(film[leading + 3], 0)
        XCTAssertLessThan(film[leading + 3], 150)
        XCTAssertEqual(film[(48*320 + 160)*4+3], 255)
        XCTAssertEqual(film[0], 0)
        XCTAssertEqual(film[3], 0)
        p.camera.exposure?.grain = 0.65
        let grain = try pixels(p)
        XCTAssertNotEqual(film, grain)
        XCTAssertEqual(grain, try pixels(p))
        for k in stride(from: 0, to: grain.count, by: 4) {
            XCTAssertEqual(grain[k + 3], film[k + 3])
            XCTAssertLessThanOrEqual(grain[k + 2], grain[k + 3])
        }
    }
}
