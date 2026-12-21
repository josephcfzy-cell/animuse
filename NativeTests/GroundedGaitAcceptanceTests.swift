import XCTest
@testable import Animuse

final class GroundedGaitAcceptanceTests: XCTestCase {
    func testAgentCannotSubstituteLeadOrCadence() throws {
        var p = Project(name:"步态节奏")
        p.fps = 24; p.duration = 2
        let root = Bone(name:"Walker",head:Vec2(100,100))
        let a = Bone(name:"NearThigh",parentID:root.id,length:40,restAngle:90)
        let b = Bone(name:"FarThigh",parentID:root.id,length:40,restAngle:90)
        let l = Bone(name:"NearShin",parentID:a.id,head:Vec2(40,0),length:37)
        let r = Bone(name:"FarShin",parentID:b.id,head:Vec2(40,0),length:37)
        p.bones = [root,a,b,l,r]
        let goal = "落地步态 Walker 小腿 NearShin,FarShin 脚 -,- 臂 -,- 0到48帧 4步 距离160 踝高169 抬脚12 起伏2 重叠0.1 摆臂0 先远脚 缓起缓停"
        let literal = try XCTUnwrap(StudioPhrases.plan(goal)?.actions.first)
        XCTAssertEqual(literal.hint,"farLeadEase")
        var stage = AnimationAgent.Stage(project:p,goal:goal,at:0)
        _ = stage.read(try StudioToolCall(id:"scene",name:"inspect_project",arguments:["kind":"scene","page":1]))
        let desc = stage.read(try StudioToolCall(id:"d1",name:"describe_tool",arguments:["id":"gait_bake","page":1]))
        let pages = try XCTUnwrap(desc["pages"] as? Int)
        if pages > 1 {
            for page in 2...pages {
                _ = stage.read(try StudioToolCall(id:"d"+String(page),name:"describe_tool",arguments:["id":"gait_bake","page":page]))
            }
        }
        func edit(_ hint:String) throws -> StudioToolCall {
            var fields:[String:Any] = ["preset":"gait_bake","target":"Walker","switchTo":"NearShin,FarShin,-,-,-,-",
                "from":0,"to":48,"value":4,"x":160,"y":169,"size":12,"moveY":2,"moveX":0.1,"rotate":0]
            if !hint.isEmpty { fields["hint"] = hint }
            let raw = String(decoding:try JSONSerialization.data(withJSONObject:fields),as:UTF8.self)
            return try StudioToolCall(id:"edit",name:"apply_edit",arguments:["action_json":raw])
        }
        XCTAssertNil(stage.prepare(try edit("")))
        XCTAssertNil(stage.prepare(try edit("easeTravel")))
        XCTAssertNil(stage.prepare(try edit("farLead")))
        XCTAssertEqual(stage.prepare(try edit("farLeadEase"))?.actions,[literal])
    }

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
