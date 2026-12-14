import XCTest
@testable import Animuse

final class VectorBrushAcceptanceTests: XCTestCase {
    func testEditablePressureAndErasureMetal() throws {
        var p = Project(name:"pressure brush")
        p.canvasWidth = 256; p.canvasHeight = 128; p.duration = 1; p.fps = 24
        p.transparentBackground = true
        let id = try VectorBrush.apply(layerID:nil,tip:.blob,points:[Vec2(28,64),Vec2(205,64)],
                                       pressure:[0.15,1],width:54,color:"#F5582D",in:&p)
        let renderer = try XCTUnwrap(Renderer.make())
        func pixels(_ p:Project) throws -> [UInt8] {
            renderer.prepare(project:p)
            return Array(try XCTUnwrap(renderer.renderBGRA(project:p,time:0,width:256,height:128)))
        }
        let before = try pixels(p)
        let start = 4*(78*256 + 36), ink = 4*(78*256 + 196), hole = 4*(64*256 + 126)
        XCTAssertLessThan(before[start+3],4)
        XCTAssertGreaterThan(before[ink+3],245)
        XCTAssertGreaterThan(before[hole+2],232)
        try VectorBrush.apply(layerID:id,tip:.eraser,points:[Vec2(126,64)],width:20,in:&p)
        let restored = try ProjectFile.decode(JSONEncoder().encode(p))
        let stroke = try XCTUnwrap(restored.layer(id)?.art)
        XCTAssertEqual(stroke.shapes.count,1)
        XCTAssertGreaterThan(PointEditing.points(in:stroke).count,10)
        let after = try pixels(restored)
        XCTAssertLessThan(after[hole+3],4)
        XCTAssertGreaterThan(after[ink+3],245)
        XCTAssertEqual(after[ink+2],before[ink+2])
    }
}

extension VectorBrushAcceptanceTests {
    @MainActor func testOrdinaryFreehandPressureReopensAndRendersMetal() throws {
        let app = AppModel()
        var p = Project(name:"Ordinary editable pressure")
        p.canvasWidth = 512; p.canvasHeight = 384; p.duration = 2; p.fps = 24; p.transparentBackground = true
        app.project = p; app.tool = .draw; app.useVectorBrush = false
        app.brushFill = false; app.brushWidth = 40; app.brushColor = "#457AFC"
        let points = [Vec2(40,110),Vec2(132,110),Vec2(226,110),Vec2(324,110),Vec2(420,110)]
        let powers = [0.2,0.2,1.0,0.35,0.35]
        let screen = CGSize(width:512,height:384)
        let state = app.viewState(pose:app.pose,size:screen)
        app.toolBegan(at:state.screen(fromWorld:points[0]),size:screen,force:powers[0])
        for i in 1..<points.count {
            app.toolChanged(at:state.screen(fromWorld:points[i]),size:screen,force:powers[i])
        }
        XCTAssertEqual(app.project,p)
        app.toolEnded()
        let reopen = try ProjectFile.decode(JSONEncoder().encode(app.project))
        XCTAssertEqual(reopen.layers.first?.art?.shapes.first?.ink?.stops.count,5)
        XCTAssertEqual(app.history.undoStack.count,1)
        let renderer = try XCTUnwrap(Renderer.make())
        renderer.prepare(project:reopen)
        let pixels = try XCTUnwrap(renderer.renderBGRA(project:reopen,time:0,width:512,height:384))
        XCTAssertLessThan(pixels[(122*512+132)*4+3],4)
        XCTAssertGreaterThan(pixels[(122*512+226)*4+3],230)
        app.undo(); XCTAssertEqual(app.project,p)
    }
}
