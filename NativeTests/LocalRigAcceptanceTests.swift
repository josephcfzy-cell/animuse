import XCTest
@testable import Animuse

final class LocalRigAcceptanceTests: XCTestCase {
    func testPinMovesNearArtworkAndLeavesFarArtworkExact() throws {
        var p = Project(name:"Local pin")
        p.canvasWidth = 300; p.canvasHeight = 180
        p.fps = 24; p.duration = 2; p.transparentBackground = true
        let art = VectorArt(shapes:[
            VectorShape(fillHex:"#52DCBE",commands:Shapes.circle(center:Vec2(72,80),r:17)),
            VectorShape(fillHex:"#B180EF",commands:Shapes.circle(center:Vec2(240,78),r:18))
        ])
        let layer = Layer(name:"Near and far",kind:.vector,art:art,bounds:art.bounds)
        p.layers = [layer]
        let ids = try LocalRigTools.apply(.pin(layer:layer.id,name:"Pin",center:Vec2(72,80),radius:82),in:&p)
        try LocalRigTools.apply(.movePin(id:ids[0],time:1,position:Vec2(72,119)),in:&p)
        p = try ProjectFile.decode(JSONEncoder().encode(p))
        let renderer = try XCTUnwrap(Renderer.make())
        renderer.prepare(project:p)
        let first = try XCTUnwrap(renderer.renderBGRA(project:p,time:0,width:300,height:180))
        let end = try XCTUnwrap(renderer.renderBGRA(project:p,time:1,width:300,height:180))
        func pixel(_ bytes:[UInt8],_ x:Int,_ y:Int) -> [UInt8] {
            let i = 4*(y*300+x)
            return Array(bytes[i..<i+4])
        }
        XCTAssertGreaterThan(pixel(first,72,80)[3],250)
        XCTAssertLessThan(pixel(end,72,80)[3],2)
        XCTAssertGreaterThan(pixel(end,72,110)[3],250)
        XCTAssertEqual(pixel(first,240,78),pixel(end,240,78))
        XCTAssertGreaterThan(pixel(end,240,78)[3],250)
    }
}
