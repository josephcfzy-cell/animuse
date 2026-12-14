import XCTest
@testable import Animuse

final class StageLaneAcceptanceTests: XCTestCase {
    func testNativeRigGateEditorialNotesAndMixer() throws {
        var p = Project(name: "Stage lane native probe")
        p.canvasWidth = 192; p.canvasHeight = 128
        p.duration = 2; p.fps = 12; p.transparentBackground = true
        let root = Bone(name: "Root", head: Vec2(28, 64))
        let joint = Bone(name: "Follower", parentID: root.id, head: Vec2(26, 0))
        p.bones = [root, joint]
        let art = VectorArt(shapes: [VectorShape(fillHex: "#23D194", commands: Shapes.circle(center: Vec2(54, 64), r: 14))])
        p.layers = [Layer(name: "Dot", kind: .vector, art: art, bounds: art.bounds,
                          boundBoneIDs: [joint.id], bindingMode: .rigid)]
        let source = AudioTrack(fileName: "beep.wav", displayName: "Beep", duration: 2)
        p.audioArrangement = AudioArrangement(clips: [.init(source: source)])
        let lane = try StageLanes.apply(.bone(name: "Skeleton", root: root.id), in: &p)
        let audio = try StageLanes.apply(.audio(name: "Cue", clip: 0), in: &p)
        let note = try StageLanes.apply(.note(name: "Comment", text: "Hold", start: 0.75, end: 1.25), in: &p)
        for id in [lane, audio] {
            try StageLanes.apply(.range(layer: id, start: 0.5, end: 1.5), in: &p)
        }
        p = try ProjectFile.decode(JSONEncoder().encode(p))
        let renderer = try XCTUnwrap(Renderer.make())
        renderer.prepare(project: p)
        let offset = 4 * (64 * 192 + 54)
        for t in [0.0, 0.5, 1.0, 1.5] {
            let bgra = try XCTUnwrap(renderer.renderBGRA(project: p, time: t, width: 192, height: 128))
            XCTAssertEqual(bgra[offset + 3], (0.5..<1.5).contains(t) ? 255 : 0)
            let notes = StageLanes.notes(in: Pose(project: p, time: t))
            XCTAssertEqual(notes.map(\.id), t == 1 ? [note] : [])
        }
        let mix = try AudioMixEngine.render(XCTUnwrap(p.audioArrangement), duration: p.duration) { _, positions, consume in
            try consume([Float](repeating: 0.5, count: positions.count * 2))
        }
        XCTAssertEqual(mix.samples[47_999], 0)
        XCTAssertEqual(mix.samples[48_000], 0.5)
        XCTAssertEqual(mix.samples[143_999], 0.5)
        XCTAssertEqual(mix.samples[144_000], 0)
    }
}
