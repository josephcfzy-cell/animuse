import XCTest
@testable import Animuse

final class GroundedGaitAcceptanceTests: XCTestCase {
    /// Require the real renderer, not just FK numbers. At mid-step the
    /// planted sole must cover its fixed world mark and the other must lift.
    func testWorldSpaceFootfallsSurviveRoundTripAndMetal() throws {
        var p = Project(name: "Sole contact")
        p.duration = 2; p.fps = 24; p.canvasWidth = 360; p.canvasHeight = 220; p.transparentBackground = true
        let root = Bone(name: "Walker", head: Vec2(100, 100))
        p.bones = [root]
        var shins = [UUID](), feet = [UUID]()
        for near in [true, false] {
            let thigh = Bone(name: "Thigh", parentID: root.id, length: 40, restAngle: 90)
            let shin = Bone(name: "Shin", parentID: thigh.id, head: Vec2(40, 0), length: 37)
            let foot = Bone(name: "Foot", parentID: shin.id, head: Vec2(37, 0), length: 20, restAngle: -90)
            p.bones += [foot, shin, thigh]
            shins.append(shin.id); feet.append(foot.id)
            let path = Shapes.polygon([Vec2(95, 176), Vec2(115, 176), Vec2(115, 183), Vec2(95, 183)])
            let art = VectorArt(shapes: [.init(fillHex: near ? "#FF0000" : "#0000FF", commands: path)])
            p.layers.append(Layer(name: near ? "Red" : "Blue", kind: .vector, order: near ? 1 : 0,
                                  art: art, bounds: art.bounds, boundBoneIDs: [foot.id], bindingMode: .rigid))
        }
        let result = try p.bakeGroundedGait(root: root.id, nearShin: shins[0], farShin: shins[1],
                                           nearFoot: feet[0], farFoot: feet[1], first: 0, last: 48,
                                           distance: 160, ankleY: 169, steps: 4, lift: 12, bounce: 2)
        XCTAssertEqual(result.airborne, 0)
        XCTAssertEqual(result.doubleSupport, 5)
        // Pure phase checks complement the existing rendered walk fixture.
        var spec = GroundedGaitSpec(root:root.id,nearShin:shins[0],farShin:shins[1],
            first:0,last:48,distance:160,ankleY:169,steps:4,lift:12)
        XCTAssertEqual(spec.minimumFramesPerStep,4)
        spec.farLeads = true; spec.easedTravel = true
        XCTAssertFalse(spec.leads(near:true)); XCTAssertTrue(spec.leads(near:false))
        XCTAssertEqual(spec.minimumFramesPerStep,6)
        XCTAssertEqual(spec.phase(at:0),0)
        XCTAssertEqual(spec.phase(at:12),0.625,accuracy:1e-12)
        XCTAssertEqual(spec.phase(at:24),2,accuracy:1e-12)
        XCTAssertEqual(spec.phase(at:48),4)
        p = try ProjectFile.decode(JSONEncoder().encode(p))
        let renderer = try XCTUnwrap(Renderer.make())
        renderer.prepare(project: p)
        for f in 0..<48 {
            let data = try XCTUnwrap(renderer.renderBGRA(project: p, time: Double(f) / 24, width: 360, height: 220))
            let channel = (f / 12).isMultiple(of: 2) ? 2 : 0
            let x = 120 + 40 * (f / 12)
            for xx in (x - 3)...(x + 12) {
                let k = (360 * 172 + xx) * 4
                XCTAssertGreaterThan(data[k + channel], 245, "Contact frame \(f)")
                XCTAssertGreaterThan(data[k + 3], 245)
                XCTAssertLessThan(data[k + 2 - channel], 10)
            }
            if f % 12 == 6 {
                let count = (0..<360).reduce(into: 0) { count, xx in
                    if data[(360 * 172 + xx) * 4 + 3] > 160 { count += 1 }
                }
                XCTAssertEqual(count, 20, "Other shoe must be airborne")
            }
        }
    }
}
