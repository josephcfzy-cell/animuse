import XCTest
@testable import Animuse

final class PathFollowAcceptanceTests: XCTestCase {
    func testAnimatedHiddenRailChangesRealMetalPixelsAndSurvivesSeeking() throws {
        var p = Project(name: "Hidden rail")
        p.canvasWidth = 320; p.canvasHeight = 180; p.duration = 2; p.fps = 24
        p.transparentBackground = true
        func line(_ y: Double) -> VectorArt {
            VectorArt(shapes: [VectorShape(fillHex: "#306060",
                commands: [.move(Vec2(38,y)), .line(Vec2(282,y))])])
        }
        let source = line(52)
        var rail = Layer(name: "Rail", kind: .vector, visible: false, art: source, bounds: source.bounds)
        try rail.keyVectorArt(line(122), at: 2, easing: .linear)
        let bead = VectorArt(shapes: [VectorShape(fillHex: "#FA681E", commands: Shapes.circle(center: .zero, r: 10))])
        let obj = Layer(name: "Bead", kind: .vector, order: 2, art: bead, bounds: bead.bounds)
        p.layers = [obj, rail]
        try p.setPathFollow(target: obj.id, guide: rail.id, shape: 0, orientation: true, offset: 0,
                            normal: 0, start: 0, end: 2, from: 0, to: 1, ease: .linear)
        let track = try CurveStudio.motion(.layerPivot(obj.id),first:0,last:48,step:12,in:p)
        XCTAssertEqual(track.samples.map(\.frame),[0,12,24,36,48])
        let midpoint = try XCTUnwrap(track.samples[2].position)
        XCTAssertEqual(midpoint.x,160,accuracy:1e-6)
        XCTAssertEqual(midpoint.y,87,accuracy:1e-6)
        let point = try CurveStudio.motion(.vectorPoint(obj.id,shape:0,point:0),first:0,last:48,step:12,in:p)
        XCTAssertEqual(point.samples.compactMap(\.position).count,5)
        XCTAssertEqual(point.scope,"stage_deformed_vector_control_point")
        let gpu = try XCTUnwrap(Renderer.make())
        XCTAssertNil(gpu.setupError)
        let reopened = try ProjectFile.decode(JSONEncoder().encode(p))
        gpu.prepare(project: reopened)
        func image(_ time: Double) throws -> [UInt8] {
            try XCTUnwrap(gpu.renderBGRA(project: reopened,time: time,width:320,height:180))
        }
        let mid = try image(1)
        XCTAssertGreaterThan(mid[4 * (87 * 320 + 160) + 2], 225)
        XCTAssertEqual(mid[4 * (52 * 320 + 38) + 3], 0)
        XCTAssertGreaterThan(try image(0)[4 * (52 * 320 + 38) + 3], 230)
        XCTAssertEqual(try image(1), mid)
    }

    func testBentLongEdgeDoesNotStayStraightOnMetal() throws {
        var p = Project(name: "Gold arc")
        p.canvasWidth = 320; p.canvasHeight = 180; p.duration = 2; p.fps = 24; p.transparentBackground = true
        let ring = VectorArt(shapes:[VectorShape(fillHex:"#000000",commands:Shapes.circle(center:Vec2(160,90),r:60))])
        let rail = Layer(name: "Orbit", kind: .vector, visible: false, art: ring, bounds:ring.bounds)
        let card = VectorArt(shapes:[VectorShape(fillHex:"#FFC531",commands:Shapes.rect(Rect(center:.zero,size:Vec2(120,10))))])
        let ribbon = Layer(name: "Ribbon",kind:.vector,art:card,bounds:card.bounds)
        p.layers = [rail,ribbon]
        try p.setPathFollow(target:ribbon.id,guide:rail.id,shape:0,orientation:true,offset:0,normal:0,
                            start:0,end:2,from:0,to:1,ease:.linear,bend:true)
        let renderer = try XCTUnwrap(Renderer.make())
        renderer.prepare(project:p)
        let px = try XCTUnwrap(renderer.renderBGRA(project:p,time:0,width:320,height:180))
        XCTAssertGreaterThan(px[(50*320+204)*4+3],220)
        XCTAssertLessThan(px[(30*320+204)*4+3],10)
    }
}
