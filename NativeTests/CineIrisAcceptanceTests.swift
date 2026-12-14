import XCTest
@testable import Animuse

/// Requires the actual app's default metallib. This cannot pass with a
/// fallback Gaussian, a blank frame or two identical focus positions.
final class CineIrisAcceptanceTests: XCTestCase {
    func testShapedIrisDecodesAndRacksThroughMetal() throws {
        var p = Project(name:"Finite iris • acceptance")
        p.canvasWidth = 384; p.canvasHeight = 216
        p.fps = 24; p.duration = 1.25; p.transparentBackground = true
        let b = Rect(center:Vec2(192,108),size:Vec2(16,16))
        let art = VectorArt(shapes:[VectorShape(fillHex:"#FF0000",commands:Shapes.rect(b))])
        var source = Layer(name:"Light",kind:.vector,order:0,art:art,bounds:b)
        source.planeDistance = 20
        p.layers = [source]
        p.camera.multiplane = MultiplaneCamera(aperture:0,perspective:0)
        p.camera.multiplane?.focus.setKey(time:0,value:2,easing:.linear)
        p.camera.multiplane?.focus.setKey(time:1,value:20,easing:.linear)
        try PhotographicDepthEdit.apply(.lens(focalMM:150,fNumber:2,sensorMM:36),in:&p)
        let renderer = try XCTUnwrap(Renderer.make())
        for degrees in [0.0,90.0] {
            try PhotographicDepthEdit.apply(.iris(blades:0,angle:degrees,squeeze:2),in:&p)
            let saved = try ProjectFile.decode(JSONEncoder().encode(p))
            renderer.prepare(project:saved)
            var first:[UInt8]?
            for t in [0.0,1.0,0.0] {
                let bgra = try XCTUnwrap(renderer.renderBGRA(project:saved,time:t,width:384,height:216))
                if t == 0 {
                    if let first { XCTAssertTrue(first == bgra) }
                    else { first = bgra }
                }
                var mass=0.0, xx=0.0, yy=0.0
                for y in 0..<216 {
                    for x in 0..<384 {
                        let i = 4*(384*y+x)
                        let a = Double(bgra[i+3])/255.0
                        let u=Double(x)-191.5, v=Double(y)-107.5
                        mass += a; xx += a*u*u; yy += a*v*v
                    }
                }
                XCTAssertEqual(mass,256,accuracy:40)
                let m=max(1,mass)
                if t == 1 {
                    XCTAssertLessThan(xx/m,28)
                    XCTAssertLessThan(yy/m,28)
                } else {
                    let wide = (degrees == 0 ? xx : yy)/m
                    let tight = (degrees == 0 ? yy : xx)/m
                    XCTAssertGreaterThan(wide,300)
                    XCTAssertGreaterThan(wide,2.5*tight)
                    XCTAssertTrue((70...170).contains(tight))
                }
            }
        }
    }
}
