import XCTest
@testable import Animuse

/// Hosted acceptance case: requires the iOS application, Metal and its real
/// shader library. A missing renderer is a failure, never a skip or CPU mock.
final class ChainIKAcceptanceTests: XCTestCase {
    func testReviewedChainCutAndBakedFKRenderInMetal() async throws {
        var base = Project(name: "IK test")
        base.canvasWidth = 320
        base.canvasHeight = 200
        base.backgroundHex = "#101020"
        base.fps = 24
        base.duration = 1
        let root = Bone(name: "Root", head: Vec2(76, 100), length: 40)
        let arm = Bone(name: "Arm", parentID: root.id, head: Vec2(40, 0), length: 36)
        let wrist = Bone(name: "Wrist", parentID: arm.id, head: Vec2(36, 0), length: 32)
        let tip = Bone(name: "Tip", parentID: wrist.id, head: Vec2(32, 0), length: 30)
        base.bones = [root, arm, wrist, tip]
        let art = VectorArt(shapes: [
            VectorShape(fillHex: "#FF0000", commands: Shapes.circle(center: Vec2(214, 100), r: 10))
        ])
        base.layers = [Layer(name: "Marker", kind: .vector, art: art, bounds: art.bounds,
                             boundBoneIDs: [tip.id], bindingMode: .rigid)]
        let prompt = "IK链 Tip 4节；第0秒IK链 Tip 位置 191,85；第0.5秒IK链 Tip 新建手柄；第0.5秒IK链 Tip 位置 140,135 权重 1；第1秒IK链 Tip 权重 0"
        let plan = try await BuiltInPlannerService().plan(prompt: prompt, context: PlannerContext(project: base))
        XCTAssertEqual(plan.actions.map(\.preset), ["ik_chain","ik_key","ik_retarget","ik_key","ik_key"])
        XCTAssertTrue(StudioReview.required(plan, explicit: false, project: base))
        let staged = await PreparedPlan.prepareForEditor(plan, project: base, at: 0)
        let epoch = UUID()
        let review = try XCTUnwrap(StudioReview(staged, original: base, epoch: epoch, revision: 4,
                                                request: prompt, at: 0, inChat: true, wasPlaying: false))
        var history = History()
        let proposed = try XCTUnwrap(review.accept(current: base, time: 0, epoch: epoch, revision: 4, history: &history))
        XCTAssertEqual(history.undo(current: proposed, time: 0)?.0, base)
        let p = try ProjectFile.decode(JSONEncoder().encode(proposed))
        XCTAssertEqual(p.bone(tip.id)?.ikChain?.count, 4)
        var baked = p
        XCTAssertEqual(try IK.bakeChain(tipID: tip.id, in: &baked), 25)
        XCTAssertNil(baked.bone(tip.id)?.ikChain)
        let renderer = try XCTUnwrap(Renderer.make())
        XCTAssertNil(renderer.setupError)
        for project in [p, baked] {
            renderer.prepare(project: project)
            for (frame, expected) in [(0, Vec2(191, 85)), (11, Vec2(191, 85)),
                                      (12, Vec2(140, 135)), (24, Vec2(214, 100))] {
                let t = Double(frame) / 24
                let bgra = try XCTUnwrap(renderer.renderBGRA(project: project, time: t, width: 320, height: 200))
                XCTAssertEqual(bgra.count, 320 * 200 * 4)
                var sum = Vec2.zero, pixels = 0
                for n in 0..<(bgra.count / 4) {
                    let i = 4 * n
                    if bgra[i + 2] > 200 && bgra[i + 1] < 45 && bgra[i] < 45 && bgra[i + 3] > 245 {
                        sum += Vec2(Double(n % 320) + 0.5, Double(n / 320) + 0.5)
                        pixels += 1
                    }
                }
                XCTAssertTrue((190...390).contains(pixels), "Frame \(frame), pixels: \(pixels)")
                let measured = sum / Double(max(1, pixels))
                XCTAssertLessThan(measured.distance(to: expected), 2, "Frame \(frame): \(measured) vs \(expected)")
            }
        }
    }
}
