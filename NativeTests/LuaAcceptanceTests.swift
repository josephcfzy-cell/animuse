import XCTest
@testable import Animuse

/// Host-side tests cannot validate Apple's actual Swift/C linkage, app target
/// packaging or Metal. This target intentionally uses all three, with no mocks.
final class LuaAcceptanceTests: XCTestCase {
    func testLuaReviewPersistenceAndMetal() throws {
        XCTAssertEqual(LuaProgram.engine, "Lua 5.4.9")
        var scene = Project(name:"Lua Orbit")
        scene.canvasWidth = 320; scene.canvasHeight = 240; scene.fps = 24; scene.duration = 3
        scene.transparentBackground = true
        let art = VectorArt(shapes:[
            VectorShape(fillHex:"#FF0000", commands:Shapes.circle(center:Vec2(240,120),r:12))
        ])
        scene.layers = [Layer(name:"Orb",kind:.vector,art:art,pivot:art.bounds.center,bounds:art.bounds)]
        let id = UUID(), source = LuaTemplate.orbit.source
        let draft = try LuaProgram.prepare(source:source,project:scene,playhead:0,epoch:id,revision:0)
        XCTAssertEqual(draft.edits.count,98)
        XCTAssertTrue(scene.layers[0].anim.isEmpty)
        XCTAssertThrowsError(try LuaProgram.reviewed(draft,source:source,project:scene,epoch:id,revision:1))
        XCTAssertThrowsError(try LuaProgram.prepare(source:"while true do end",project:scene,playhead:0,epoch:id,revision:0))
        let approved = try LuaProgram.reviewed(draft,source:source,project:scene,epoch:id,revision:0)
        let reopened = try ProjectFile.decode(JSONEncoder().encode(approved))
        XCTAssertEqual(approved,reopened)
        XCTAssertEqual(reopened.layers[0].anim.x.keys.count,49)
        let renderer = try XCTUnwrap(Renderer.make(), "Metal unavailable")
        XCTAssertNil(renderer.setupError)
        renderer.prepare(project:reopened)
        for (frame,x,y) in [(0,240,120),(12,160,200),(24,80,120),(36,160,40),(48,240,120),(60,240,120)] {
            let bytes = try XCTUnwrap(renderer.renderBGRA(project:reopened,time:Double(frame)/24,width:320,height:240))
            guard bytes.count == 320*240*4 else { XCTFail("Invalid buffer"); return }
            let i = (320*y+x)*4
            XCTAssertGreaterThan(bytes[i+2],245,"frame \(frame)")
            XCTAssertGreaterThan(bytes[i+3],245,"frame \(frame)")
            XCTAssertLessThan(bytes[i+1],15)
            XCTAssertLessThan(bytes[(320*120+160)*4+3],6)
            if x != 240 { XCTAssertLessThan(bytes[(320*120+240)*4+3],6) }
        }
    }
}
