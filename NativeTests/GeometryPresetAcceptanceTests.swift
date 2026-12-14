import XCTest
@testable import Animuse

final class GeometryPresetAcceptanceTests: XCTestCase {
    func testReopensEditableGeometryAndReadsMetalPixels() throws {
        var p = Project(name: "Geometry shapes")
        p.canvasWidth = 96; p.canvasHeight = 72; p.duration = 1
        p.transparentBackground = true
        let shape = GeometryPreset.Spec(kind: .ellipse, center: Vec2(48, 36), width: 44, height: 22,
                                        fillHex: "#E93C55", strokeHex: nil)
        let id = try GeometryPreset.insert(shape, into: &p)
        let file = try JSONEncoder().encode(p)
        let opened = try ProjectFile.decode(file)
        let layer = try XCTUnwrap(opened.layer(id))
        XCTAssertEqual(PointEditing.points(in: try XCTUnwrap(layer.art)).filter { $0.ref.role == .anchor }.count, 5)
        let renderer = try XCTUnwrap(Renderer.make())
        renderer.prepare(project: opened)
        let pixels = try XCTUnwrap(renderer.renderBGRA(project: opened, time: 0, width: 96, height: 72))
        let mid = (36 * 96 + 48) * 4
        XCTAssertGreaterThan(pixels[mid+3], 240)
        XCTAssertGreaterThan(pixels[mid+2], 190)
        XCTAssertLessThan(pixels[(22 * 96 + 48)*4+3], 6)
        XCTAssertLessThan(pixels[(36 * 96 + 10)*4+3], 6)
    }
}
