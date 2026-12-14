import XCTest
@testable import Animuse

final class NestedRigAcceptanceTests: XCTestCase {
    func testLinkedAnglesFollowActualMotionAndMuteSleepingExpressions() throws {
        var p = Project(name: "Nested rig")
        p.canvasWidth = 160; p.canvasHeight = 100; p.transparentBackground = true
        p.duration = 2; p.fps = 24
        var driver = Bone(name: "Walk", head: Vec2(45, 45))
        driver.anim.x.setKey(time: 0, value: 0, easing: .linear)
        driver.anim.x.setKey(time: 1, value: 60, easing: .linear)
        driver.anim.x.setKey(time: 2, value: 0, easing: .linear)
        let right = Bone(name: "East", parentID: driver.id)
        let left = Bone(name: "West", parentID: driver.id)
        let up = Bone(name: "Eyes_open", parentID: right.id)
        let down = Bone(name: "Eyes_closed", parentID: right.id)
        p.bones = [up, down, left, right, driver]
        for (i,b) in [left, up, down].enumerated() {
            let art = VectorArt(shapes: [VectorShape(fillHex: ["#FF0000","#00FF00","#0000FF"][i],
                commands: Shapes.circle(center: Vec2(45, 45), r: 8))])
            p.layers.append(Layer(name: b.name, kind: .vector, order: i, art: art, bounds: art.bounds,
                                  boundBoneIDs: [b.id], bindingMode: .rigid))
        }
        let eyes = try p.addRigSet(name: "Eye", roots: [up.id, down.id])
        let body = try p.addRigSet(name: "Body", roots: [left.id, right.id])
        try p.setRigFacing(group: body, root: left.id, facing: .left)
        try p.setRigFacing(group: body, root: right.id, facing: .right)
        try p.switchRig(id: eyes, rootID: down.id, at: 0.5)
        try p.followRigMotion(group: body, driver: driver.id, from: 0, to: 2, threshold: 0.1)
        p = try ProjectFile.decode(JSONEncoder().encode(p))
        let renderer = try XCTUnwrap(Renderer.make())
        renderer.prepare(project: p)
        for frame in 0..<48 {
            let output = try XCTUnwrap(renderer.renderBGRA(project: p, time: Double(frame)/24, width: 160, height: 100))
            let x = 45 + Int((Double(min(frame,48-frame)) * 2.5).rounded())
            let k = (160*45+x)*4
            let channel = frame < 12 ? 1 : (frame < 24 ? 0 : 2)
            XCTAssertGreaterThan(output[k+channel], 245, "Wrong active shape on frame \(frame)")
            XCTAssertGreaterThan(output[k+3], 245)
            for other in 0...2 where other != channel { XCTAssertLessThan(output[k+other], 10) }
        }
    }
}
