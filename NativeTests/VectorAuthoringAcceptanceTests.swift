import XCTest
@testable import Animuse

final class VectorAuthoringAcceptanceTests:XCTestCase {
    func testMagnetDrivesReopenedMetalPixels() throws {
        var p = Project(name:"Magnet")
        p.canvasWidth = 192; p.canvasHeight = 128; p.duration = 2; p.fps = 24
        p.transparentBackground = false; p.backgroundHex = "#07102A"
        let id = try VectorAuthoring.draw(name:"Line",points:[Vec2(20,96),Vec2(96,40),Vec2(172,96)],
            smooth:false,tolerance:0,closed:true,fill:"#F05461",stroke:nil,width:0,appendTo:nil,in:&p)
        try VectorAuthoring.apply(layerID:id,shape:0,
            operation:.magnet(samples:[Vec2(96,40),Vec2(96,76)],radius:33,strength:1,restore:false),
            time:1,keyed:true,in:&p)
        try VectorAuthoring.apply(layerID:id,shape:0,
            operation:.magnet(samples:[Vec2(45,76),Vec2(147,76)],radius:18,strength:1,restore:true),
            time:2,keyed:true,in:&p)
        let reopened = try ProjectFile.decode(JSONEncoder().encode(p))
        XCTAssertEqual(reopened,p)
        let gpu = try XCTUnwrap(Renderer.make())
        gpu.prepare(project:reopened)
        for t in [0.0,1.0,2.0,0.0] {
            let pixels = try XCTUnwrap(gpu.renderBGRA(project:reopened,time:t,width:192,height:128))
            let r = pixels[(56*192+96)*4+2]
            if t == 1 { XCTAssertLessThan(r,50) } else { XCTAssertGreaterThan(r,180) }
            XCTAssertGreaterThan(pixels[(92*192+96)*4+2],180)
        }
    }
}
