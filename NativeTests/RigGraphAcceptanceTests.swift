import XCTest
@testable import Animuse

/// Real built-in language -> review -> undo -> reopen -> hosted renderer.
/// No network, remote credentials, static substitute or software renderer.
final class RigGraphAcceptanceTests: XCTestCase {
    func testReviewedParentSwitchAndJointLockInMetal() async throws {
        var base = Project(name: "Signal")
        base.canvasWidth = 320; base.canvasHeight = 200; base.backgroundHex = "#101020"
        base.fps = 24; base.duration = 1
        let root = Bone(name: "Root", head: Vec2(40, 96), length: 48)
        let arm = Bone(name: "Arm", parentID: root.id, head: Vec2(48, 0), length: 34)
        var wrist = Bone(name: "Wrist", parentID: arm.id, head: Vec2(34, 0), length: 26)
        wrist.anim.rotation.setKey(time: 0, value: 12)
        let orb = Bone(name: "Signal", parentID: wrist.id, head: Vec2(26, 0), length: 10)
        var receiver = Bone(name: "Receiver", head: Vec2(180, 80))
        for (t, x) in [(0.0,0.0), (0.5,0), (0.75,72), (1,30)] {
            IK.setChainKey(x, at: t, on: &receiver.anim.x)
        }
        base.bones = [root, arm, wrist, orb, receiver]
        try IK.configureChain(tipID: wrist.id, count: 3, in: &base)
        for (t, p) in [(0.0, Vec2(112,90)), (0.5, Vec2(135,108)), (1, Vec2(110,120))] {
            try IK.keyChain(tipID: wrist.id, at: t, position: p, influence: 1, in: &base)
        }
        let art = VectorArt(shapes: [
            VectorShape(fillHex: "#FF0000", commands: Shapes.circle(center: Vec2(148,96), r: 10))
        ])
        base.layers = [Layer(name: "Marker", kind: .vector, art: art, bounds: art.bounds,
                             boundBoneIDs: [orb.id], bindingMode: .rigid)]
        let prompt = "锁定 IK 关节 Wrist；第0.5秒切换父骨 Signal 到 Receiver；第0.75秒脱离父骨 Signal"
        let plan = try await BuiltInPlannerService().plan(prompt: prompt, context: PlannerContext(project: base))
        XCTAssertEqual(plan.actions.map(\.preset), ["ik_lock","bone_parent","bone_parent"])
        XCTAssertTrue(StudioReview.required(plan, explicit: false, project: base))
        let staged = await PreparedPlan.prepareForEditor(plan, project: base, at: 0)
        let epoch = UUID()
        let review = try XCTUnwrap(StudioReview(staged, original: base, epoch: epoch, revision: 17,
                                                request: prompt, at: 0, inChat: true, wasPlaying: false))
        var history = History()
        let edited = try XCTUnwrap(review.accept(current: base, time: 0, epoch: epoch, revision: 17, history: &history))
        XCTAssertEqual(history.undo(current: edited, time: 0)?.0, base)
        let reopened = try ProjectFile.decode(JSONEncoder().encode(edited))
        XCTAssertEqual(reopened.bone(wrist.id)?.ikLocked, true)
        XCTAssertEqual(reopened.bone(orb.id)?.parentCuts?.count, 2)
        XCTAssertEqual(reopened.bone(orb.id)?.activeParentID(at: 0.5), receiver.id)
        XCTAssertNil(reopened.bone(orb.id)?.activeParentID(at: 0.75))
        let renderer = try XCTUnwrap(Renderer.make())
        XCTAssertNil(renderer.setupError)
        renderer.prepare(project: reopened)
        // Independent targets, not derived from the scene's evaluated matrices.
        for (frame, expected) in [(0, Vec2(112,90)), (12, Vec2(135,108)), (15, Vec2(171,108)),
                                  (18, Vec2(207,108)), (24, Vec2(207,108))] {
            let time = Double(frame) / 24
            let pose = Pose(project: reopened, time: time)
            XCTAssertEqual(try XCTUnwrap(pose.chainRotations[wrist.id]), 12, accuracy: 1e-7)
            let data = try XCTUnwrap(renderer.renderBGRA(project: reopened, time: time, width: 320, height: 200))
            XCTAssertEqual(data.count, 320 * 200 * 4)
            var sum = Vec2.zero, count = 0
            for n in 0..<(data.count / 4) {
                let i = 4*n
                if data[i + 2] > 200 && data[i + 1] < 45 && data[i] < 45 && data[i + 3] > 245 {
                    sum += Vec2(Double(n % 320) + 0.5, Double(n / 320) + 0.5)
                    count += 1
                }
            }
            XCTAssertTrue((190...390).contains(count))
            let observed = sum / Double(max(1, count))
            XCTAssertLessThan(observed.distance(to: expected), 2, "f\(frame): \(observed) vs \(expected)")
        }
    }
}
