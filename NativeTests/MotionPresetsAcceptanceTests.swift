import XCTest
@testable import Animuse

/// The app draws its own characters, and AutoRigger gives each limb a single
/// bone. A motion preset has to run on that rig: until 2026-12-18 `kick`
/// demanded a shin under the thigh, so no character the app drew could kick.
final class MotionPresetsAcceptanceTests: XCTestCase {
    /// A standing figure in stage units, feet on y = 0: head and torso on the
    /// axis, one arm and one leg either side.
    private func figure() -> [Layer] {
        func part(_ name: String, _ center: Vec2, _ size: Vec2) -> Layer {
            let bounds = Rect(center: center, size: size)
            return Layer(name: name, kind: .vector, pivot: center, bounds: bounds, bindingMode: .rigid, tags: [name])
        }
        return [part("head", Vec2(0, -360), Vec2(80, 80)), part("torso", Vec2(0, -230), Vec2(120, 170)),
                part("arm-l", Vec2(-80, -240), Vec2(30, 130)), part("arm-r", Vec2(80, -240), Vec2(30, 130)),
                part("leg-l", Vec2(-30, -70), Vec2(50, 140)), part("leg-r", Vec2(30, -70), Vec2(50, 140))]
    }

    /// One bone per leg, as AutoRigger builds it, is enough for a kick.
    func testKickRunsOnAnAutoRiggedCharacter() throws {
        let rig = AutoRigger.rig(parts: figure())
        let legs = rig.bones.filter { $0.tags.contains("leg") && $0.tags.contains("thigh") }
        XCTAssertEqual(legs.count, 2)
        XCTAssertTrue(legs.allSatisfy { leg in !rig.bones.contains { $0.parentID == leg.id } }, "one bone per leg")
        var project = Project()
        project.bones = rig.bones
        let right = try XCTUnwrap(legs.first { $0.tags.contains("right") })
        let left = try XCTUnwrap(legs.first { $0.tags.contains("left") })
        let end = MotionLibrary.apply(MotionRequest(preset: "kick", start: 0.5, duration: 0.8, hint: "right"), to: &project)
        XCTAssertEqual(end, 1.3, accuracy: 1e-9, "the kick is not refused for want of a shin")
        let thigh = try XCTUnwrap(project.bone(right.id)).anim.rotation
        XCTAssertEqual(thigh.value(at: 1.2), 70, accuracy: 1e-6, "the leg swings out and holds")
        XCTAssertEqual(thigh.value(at: 1.3), 0, accuracy: 1e-6, "and is back by the end")
        XCTAssertTrue(try XCTUnwrap(project.bone(left.id)).anim.rotation.keys.isEmpty, "the other leg stays still")
    }

    /// A rig that does carry a shin bends it as well.
    func testKickStillBendsAShinWhenTheRigHasOne() throws {
        var project = Project()
        let hips = Bone(name: "hips", parentID: nil, head: Vec2(0, 0), length: 60, restAngle: -90, colorHex: "#FF9F0A", tags: ["root", "hips"])
        let thigh = Bone(name: "leg_r_thigh_1", parentID: hips.id, head: Vec2(20, 60), length: 80, restAngle: 0, colorHex: "#BF5AF2", tags: ["leg", "thigh", "right"])
        let shin = Bone(name: "leg_r_shin_1", parentID: thigh.id, head: Vec2(0, 80), length: 70, restAngle: 0, colorHex: "#BF5AF2", tags: ["leg", "shin", "right"])
        project.bones = [hips, thigh, shin]
        XCTAssertEqual(MotionLibrary.apply(MotionRequest(preset: "kick", start: 0, duration: 0.8), to: &project), 0.8, accuracy: 1e-9)
        XCTAssertEqual(try XCTUnwrap(project.bone(thigh.id)).anim.rotation.value(at: 0.7), 70, accuracy: 1e-6)
        XCTAssertEqual(try XCTUnwrap(project.bone(shin.id)).anim.rotation.value(at: 0.7), -5, accuracy: 1e-6)
    }
}
