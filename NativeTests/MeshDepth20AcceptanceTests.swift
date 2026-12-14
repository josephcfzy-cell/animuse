import XCTest
@testable import Animuse

/// Run on an Apple host with Metal. Unlike the Linux reference computation
/// this also checks final switch visibility, PNG decoding and pass grouping.
final class MeshDepth20AcceptanceTests: XCTestCase {
    func testMeshFocusMovesOnlyOneEdgeAtATimeInMetal() throws {
        var p = Project(name:"双灯")
        p.canvasWidth = 240; p.canvasHeight = 240
        p.fps = 4; p.duration = 0.75; p.transparentBackground = true
        try Camera3DEdit.enable(true).apply(to:&p,at:0)
        try PhotographicDepthEdit.apply(.lens(focalMM:200,fNumber:1.6,sensorMM:16),in:&p)
        try PhotographicDepthEdit.apply(.iris(blades:5,angle:0,squeeze:1),in:&p)
        var card = try MeshStage.make(shape:"quad",in:p)
        card.side = 192; card.frames = 3; card.color = "#FF0000"
        card.yaw = 0; card.pitch = 0; card.light = 0; card.projectRadius = 0.24
        var far = card; far.color = "#0000FF"
        try card.appendObject(far)
        let unit = 192.0*0.24, height = unit*20.0*tan(Double.pi/6)/240.0
        // Right-hand boundaries at x=116 against the back card, x=183
        // against transparency. They must never both be in focus.
        for (i,d) in [7.0,13.0].enumerated() {
            let scale = d/(10*unit)
            let x = (i == 0 ? -21.0 : 3.0)*scale, z = (10-d)/height
            let sx = (i == 0 ? 17.0 : 60.0)*sqrt(2.0)*scale
            let sy = (i == 0 ? 68.0 : 57.0)*sqrt(2.0)*scale
            for (k,v) in [("x",x),("y",0.0),("z",z),("sx",sx),("sy",sy),("sz",1.0)] {
                try card.setSceneValue(object:i,channel:k,value:v)
            }
        }
        let id = try card.bake(name:"双灯",in:&p)
        let plan = try XCTUnwrap(StudioPhrases.plan("从7米移焦到13米 持续0.5秒；三维投影 双灯 网格景深 开启"))
        guard plan.actions.map(\.preset) == ["rack_focus","mesh_adjust"] else {
            return XCTFail("Expected ordered focus and sampling operations")
        }
        XCTAssertTrue(StudioActions.rackFocus(plan.actions[0],at:0,in:&p).hasPrefix("rack focus"))
        XCTAssertEqual(StudioSuite.apply(plan.actions[1],at:0,in:&p).status,"ok")
        let scene = try ProjectFile.decode(JSONEncoder().encode(p))
        XCTAssertEqual(scene.layer(id)?.meshStage?.projectPupil,true)
        let gpu = try XCTUnwrap(Renderer.make())
        XCTAssertNil(gpu.setupError)
        gpu.prepare(project:scene)
        func edges(_ time:Double) throws -> (near:Int,far:Int) {
            let bytes = try XCTUnwrap(gpu.renderBGRA(project:scene,time:time,width:240,height:240))
            let row = 120*240*4
            let mixed = (99..<133).filter { x in
                let i = row+4*x
                return bytes[i+2] > 30 && bytes[i] > 30 && bytes[i+3] > 245
            }
            let soft = (158..<204).filter { x in
                let alpha = bytes[row+4*x+3]
                return alpha > 4 && alpha < 251
            }
            return (mixed.count,soft.count)
        }
        let start = try edges(0), end = try edges(0.5)
        XCTAssertLessThanOrEqual(start.near,2); XCTAssertGreaterThan(start.far,7)
        XCTAssertGreaterThan(end.near,7); XCTAssertLessThanOrEqual(end.far,2)
    }
}
