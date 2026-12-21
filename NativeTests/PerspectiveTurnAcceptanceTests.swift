import XCTest
@testable import Animuse

final class PerspectiveTurnAcceptanceTests: XCTestCase {
    func testTurnRendersBothSidesAndIntermediateOcclusion() throws {
        var p = Project(name: "Turn visibility")
        p.fps = 24; p.duration = 2
        p.canvasWidth = 240; p.canvasHeight = 160; p.transparentBackground = true
        let first = Bone(name: "Front", head: Vec2(120,80))
        let last = Bone(name: "Profile", head: Vec2(120,80))
        p.bones = [first, last]
        for (i, branch) in p.bones.enumerated() {
            for (j, color) in ["#ED4A22", "#1EAECE", "#FFE879"].enumerated() {
                let center = j == 2 ? Vec2(i == 0 ? 120 : 190, 35) : Vec2(120,100)
                let art = VectorArt(shapes: [VectorShape(fillHex: color,
                    commands: Shapes.circle(center: center, r: j == 2 ? 6 : 25))])
                p.layers.append(Layer(name: "Surface \(j)", kind: .vector, order: i == 1 && j < 2 ? 1-j : j,
                                      art: art, bounds: art.bounds, boundBoneIDs: [branch.id], bindingMode: .rigid))
            }
        }
        try p.addRigSet(name: "Hero", roots: [first.id, last.id])
        try checkPreservedMotion(p, from: first, to: last)
        try p.bakePerspectiveTurn(fromRoot: first.id, toRoot: last.id, start: 0.25, end: 1.25)
        p = try ProjectFile.decode(JSONEncoder().encode(p))
        let renderer = try XCTUnwrap(Renderer.make())
        renderer.prepare(project: p)
        for f in [0, 6, 17, 18, 19, 30, 36] {
            let bytes = try XCTUnwrap(renderer.renderBGRA(project: p, time: Double(f)/24, width: 240, height: 160))
            func pixel(_ x: Int, _ y: Int) -> [UInt8] {
                let k = (240*y+x)*4
                return Array(bytes[k..<k+4])
            }
            let center = pixel(120,100)
            XCTAssertEqual(center[3], 255, "No missing or translucent handoff at \(f)")
            if f < 18 { XCTAssertGreaterThan(center[0], center[2]) }
            else { XCTAssertGreaterThan(center[2], center[0]) }
            if f == 18 {
                XCTAssertGreaterThan(pixel(170,35)[3], 240)
                XCTAssertLessThan(pixel(155,35)[3], 5, "Not a linear slide")
                XCTAssertLessThan(pixel(120,35)[3], 5, "No remaining original")
                XCTAssertLessThan(pixel(190,35)[3], 5, "No early target")
            }
        }
    }

    func testMovingTurnKeepsAnExplicitSubframeContactSample() throws {
        var p = Project(name:"亚帧转身")
        p.fps = 24; p.duration = 2
        let clock = p.frameClock
        let entry = clock.seconds(6), early = entry-0.125/24
        let sample = clock.seconds(8)+0.25/24
        var first = Bone(name:"侧面",head:Vec2(300,350))
        first.anim.x.setKey(time:0,value:0,easing:.linear)
        first.anim.x.setKey(time:early,value:7,easing:.linear)
        first.anim.x.setKey(time:sample,value:22,easing:.linear)
        first.anim.x.setKey(time:1,value:0,easing:.linear)
        var second = Bone(name:"正面",head:first.head)
        second.anim = first.anim
        p.bones = [first,second]
        for bone in p.bones {
            let art = VectorArt(shapes:[VectorShape(fillHex:"#AA5533",
                commands:Shapes.circle(center:Vec2(300,350),r:20))])
            p.layers.append(Layer(name:"袖口",kind:.vector,art:art,bounds:art.bounds,
                                  boundBoneIDs:[bone.id],bindingMode:.rigid))
        }
        try p.addRigSet(name:"视角",roots:[first.id,second.id])
        let source = p
        let times = ((6...24).map(clock.seconds)+[early,sample]).sorted()
        let bridge = try p.bakePerspectiveTurn(fromRoot:first.id,toRoot:second.id,start:entry,end:1,
                                               followMotion:true,motionTimes:times)
        let restored = try ProjectFile.decode(JSONEncoder().encode(p))
        let bone = try XCTUnwrap(restored.bone(bridge))
        XCTAssertEqual(bone.head.x,307,accuracy:1e-8)
        XCTAssertEqual(bone.head.x+bone.anim.x.value(at:sample),322,accuracy:1e-8)
        XCTAssertEqual(bone.anim.x.keys.map(\.time),times)
        let surface = try XCTUnwrap(restored.layers.first(where:{ $0.tags.contains("turn:surface") }))
        XCTAssertEqual(surface.pointAnimation?.keys.map(\.time),times)
        var invalid = source
        XCTAssertThrowsError(try invalid.bakePerspectiveTurn(fromRoot:first.id,toRoot:second.id,start:entry,end:1,
                                                              followMotion:true,motionTimes:[early,entry,sample,1]))
        XCTAssertEqual(invalid,source)
    }

    private func checkPreservedMotion(_ seed: Project, from a: Bone, to b: Bone) throws {
        var p = seed
        for i in p.bones.indices {
            p.bones[i].anim.y.keys = [Keyframe(time:0,value:0,easing:.linear),
                                      Keyframe(time:0.5,value:-40,easing:.linear),
                                      Keyframe(time:1,value:0,easing:.linear)]
        }
        let art = VectorArt(shapes: [VectorShape(fillHex:"#90F044",commands:Shapes.circle(center:Vec2(62,107),r:7))])
        p.layers.append(Layer(name:"Ear",kind:.vector,order:8,art:art,bounds:art.bounds,
                              boundBoneIDs:[a.id],bindingMode:.rigid))
        try p.bakePerspectiveTurn(fromRoot:a.id,toRoot:b.id,start:0,end:1,allowOcclusion:true,followMotion:true)
        p = try ProjectFile.decode(JSONEncoder().encode(p))
        let renderer = try XCTUnwrap(Renderer.make())
        renderer.prepare(project:p)
        for f in 0...24 {
            let data = try XCTUnwrap(renderer.renderBGRA(project:p,time:p.frameClock.seconds(f),width:240,height:160))
            let y = 100 - Int((40 * Double(min(f,24-f)) / 12).rounded())
            let center = (y * 240 + 120)*4
            XCTAssertGreaterThan(data[center+3],245,"moving silhouette \(f)")
            XCTAssertEqual(data[((y+7)*240+62)*4+3] > 200,f < 12,"one-sided detail \(f)")
            if f == 12 { XCTAssertLessThan(data[(100*240+120)*4+3],5,"no frozen silhouette") }
        }
    }
}
