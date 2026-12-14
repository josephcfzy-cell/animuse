import XCTest
import Metal
import MetalPerformanceShaders
@testable import Animuse

/// Optional app-hosted iOS unit test. Not compiled into the editor or UI runner.
final class MetalDepthTests: XCTestCase {
    @MainActor
    func testRenderedFocusAndLegacyPixels() throws {
        guard let gpu = MTLCreateSystemDefaultDevice(), MPSSupportsMTLDevice(gpu) else {
            throw XCTSkip("Run on an iOS device with Metal Performance Shaders")
        }
        let renderer = try XCTUnwrap(Renderer.make())
        XCTAssertNil(renderer.setupError)
        func bars(_ name: String, _ x: Double, _ order: Int) -> Layer {
            let shapes = (0..<10).map { i -> VectorShape in
                let u = x + 10 * Double(i)
                let r = Rect(minX: u, minY: 62, maxX: u + 5, maxY: 144)
                return VectorShape(fillHex: "#FFFFFF", commands: Shapes.rect(r))
            }
            let art = VectorArt(shapes: shapes)
            return Layer(name: name, kind: .vector, order: order, art: art, bounds: art.bounds)
        }
        var project = Project(name: "Metal DOF test")
        project.canvasWidth = 384; project.canvasHeight = 216
        project.transparentBackground = true
        project.layers = [bars("near", 40, 0), bars("far", 244, 1)]
        renderer.prepare(project: project)
        let old = try XCTUnwrap(renderer.renderBGRA(project: project, time: 0, width: 384, height: 216))
        project.layers[0].planeDistance = 5
        project.layers[1].planeDistance = 20
        var lens = MultiplaneCamera(enabled: false, aperture: 4, perspective: 0)
        lens.focus.setKey(time: 0, value: 5)
        lens.focus.setKey(time: 1, value: 20)
        project.camera.multiplane = lens
        renderer.prepare(project: project)
        let bypass = try XCTUnwrap(renderer.renderBGRA(project: project, time: 0, width: 384, height: 216))
        XCTAssertTrue(old == bypass, "Depth bypass changed at least one color or alpha byte")
        project.camera.multiplane?.enabled = true
        renderer.prepare(project: project)
        let start = try XCTUnwrap(renderer.renderBGRA(project: project, time: 0, width: 384, height: 216))
        let end = try XCTUnwrap(renderer.renderBGRA(project: project, time: 1, width: 384, height: 216))
        func signal(_ frame: [UInt8], _ base: Int) -> Int {
            let alpha = (15..<85).map { Int(frame[4 * (384 * 106 + base + $0) + 3]) }
            return (alpha.max() ?? 0) - (alpha.min() ?? 0)
        }
        XCTAssertGreaterThan(signal(start, 40), 175)
        XCTAssertLessThan(signal(start, 244), 65)
        XCTAssertLessThan(signal(end, 40), 65)
        XCTAssertGreaterThan(signal(end, 244), 175)
        XCTAssertNil(renderer.setupError)
    }
}
