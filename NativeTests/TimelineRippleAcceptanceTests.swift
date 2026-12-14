import XCTest
@testable import Animuse

final class TimelineRippleAcceptanceTests: XCTestCase {
    func testFrameAndSampleBoundaries() throws {
        var p = Project(name: "Ripple")
        p.canvasWidth = 192; p.canvasHeight = 128
        p.duration = 2; p.fps = 12; p.transparentBackground = true
        let art = VectorArt(shapes: [VectorShape(fillHex: "#23D194", commands: Shapes.circle(center: Vec2(30, 64), r: 6))])
        var layer = Layer(name: "Dot", kind: .vector, art: art, bounds: art.bounds)
        layer.anim.x.keys = [.init(time: 0, value: 0, easing: .linear), .init(time: 2, value: 120)]
        p.layers = [layer]
        p.audio = AudioTrack(fileName: "voice.wav", displayName: "Voice", duration: 2)
        try TimelineRipple.apply(atFrame: 12, frames: 6, in: &p)
        p = try ProjectFile.decode(JSONEncoder().encode(p))
        let renderer = try XCTUnwrap(Renderer.make())
        renderer.prepare(project: p)
        for (frame, x) in [(0,30),(12,90),(15,90),(18,90),(24,120)] {
            let pixels = try XCTUnwrap(renderer.renderBGRA(project: p, time: Double(frame) / 12, width: 192, height: 128))
            XCTAssertEqual(pixels[(64 * 192 + x) * 4 + 3], 255)
            XCTAssertEqual(pixels[(64 * 192 + x + 10) * 4 + 3], 0)
        }
        let mix = try AudioMixEngine.render(XCTUnwrap(p.audioArrangement), duration: p.duration) { _, range, consume in
            try consume([Float](repeating: 0.5, count: range.count * 2))
        }
        XCTAssertEqual(mix.samples[95_999], 0.5)
        XCTAssertTrue(mix.samples[96_000..<144_000].allSatisfy { $0 == 0 })
        XCTAssertEqual(mix.samples[144_000], 0.5)
    }
}
