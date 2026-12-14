import XCTest
@testable import Animuse

final class CameraSubjectAcceptanceTests:XCTestCase {
    func testFollowKeepsMovingLayerCenteredAndRespectsOutsideCue() throws {
        var p=Project(name:"Pose camera")
        p.canvasWidth=320;p.canvasHeight=180;p.duration=3;p.fps=24;p.transparentBackground=true
        let art=VectorArt(shapes:[VectorShape(fillHex:"#FC932B",commands:Shapes.circle(center:Vec2(100,70),r:18))])
        var l=Layer(name:"Target",kind:.vector,art:art,bounds:art.bounds)
        l.anim.x.setKey(time:0,value:0,easing:.linear)
        l.anim.x.setKey(time:1,value:160,easing:.linear)
        p.layers=[l]
        let original=p
        try SubjectCameraEdit.apply(.set(id:nil,targets:[l.id],start:0.5,end:2,mode:.frame,margin:0.12,lookAhead:0,smooth:0,blend:0),in:&p)
        let gpu=try XCTUnwrap(Renderer.make())
        func frame(_ pr:Project,_ t:Double) throws -> [UInt8] {
            gpu.prepare(project:pr)
            return try XCTUnwrap(gpu.renderBGRA(project:pr,time:t,width:320,height:180))
        }
        XCTAssertEqual(try frame(original,0),try frame(p,0))
        let raw=try frame(p,1)
        let i=(90*320+160)*4
        XCTAssertGreaterThan(raw[i+2],235)
        XCTAssertEqual(raw[i+3],255)
        XCTAssertEqual(try frame(original,2),try frame(p,2))
        let reopened=try ProjectFile.decode(JSONEncoder().encode(p))
        XCTAssertEqual(try frame(reopened,1),raw)

        // Win the same test on the final Metal image, not only stage coordinates.
        var layered = original
        layered.camera.multiplane = MultiplaneCamera(enabled:true,aperture:0,perspective:1)
        layered.layers[0].planeDistance = 5
        let distant = VectorArt(shapes:[VectorShape(fillHex:"#48DBC9",commands:Shapes.circle(center:Vec2(510,105),r:35))])
        var sail = Layer(name:"Sail",kind:.vector,art:distant,bounds:distant.bounds)
        sail.planeDistance = 20
        layered.layers.append(sail)
        let locked = layered
        try SubjectCameraEdit.apply(.set(id:nil,targets:[l.id,sail.id],start:0.5,end:2,mode:.frame,
                                         margin:0.15,lookAhead:0.1,smooth:0.1,blend:0,motion:.handheld),in:&layered)
        let saved = try ProjectFile.decode(JSONEncoder().encode(layered))
        XCTAssertEqual(try frame(saved,0),try frame(locked,0))
        XCTAssertEqual(try frame(saved,2),try frame(locked,2))
        for t in [0.5,0.75,1,1.5] {
            let pixels = try frame(saved,t)
            var warm = 0, cool = 0, outside = 0
            for i in 0..<(320*180) where pixels[4*i+3] > 220 {
                let x = i % 320, y = i / 320
                if x < 48 || x >= 272 || y < 27 || y >= 153 { outside += 1 }
                if pixels[i*4+2] > 200 && pixels[i*4] < 120 { warm += 1 }
                if pixels[i*4+2] < 150 && pixels[i*4] > 160 { cool += 1 }
            }
            XCTAssertGreaterThan(warm,50); XCTAssertGreaterThan(cool,50)
            XCTAssertEqual(outside,0)
        }
    }

    func testPhotographicDefocusChangesActualBackgroundContrast() throws {
        var p=Project(name:"Focus chart")
        p.canvasWidth=320;p.canvasHeight=180;p.duration=2;p.fps=24;p.transparentBackground=true
        var lens=MultiplaneCamera(enabled:true,aperture:0,perspective:0)
        lens.focus.setKey(time:0,value:2,easing:.linear)
        lens.focus.setKey(time:1,value:12,easing:.linear)
        p.camera.multiplane=lens
        for (x,metres) in [(34.0,2.0),(198.0,12.0)] {
            let art=VectorArt(shapes:(0..<10).map { i in
                let a=x+Double(i)*9
                return VectorShape(fillHex:"#FFFFFF",commands:Shapes.rect(Rect(minX:a,minY:60,maxX:a+4,maxY:133)))
            })
            var chart=Layer(name:"Plane",kind:.vector,art:art,bounds:art.bounds)
            chart.planeDistance=metres;p.layers.append(chart)
        }
        try PhotographicDepthEdit.apply(.lens(focalMM:120,fNumber:1.4,sensorMM:36),in:&p)
        let gpu=try XCTUnwrap(Renderer.make())
        gpu.prepare(project:p)
        let first=try XCTUnwrap(gpu.renderBGRA(project:p,time:0,width:320,height:180))
        let last=try XCTUnwrap(gpu.renderBGRA(project:p,time:1,width:320,height:180))
        func contrast(_ pixels:[UInt8],_ x:Int)->Int {
            let a=(x..<(x+64)).map { Int(pixels[(95*320+$0)*4+3]) }
            return (a.max() ?? 0)-(a.min() ?? 0)
        }
        XCTAssertGreaterThan(contrast(first,48),240)
        XCTAssertLessThan(contrast(first,215),45)
        XCTAssertLessThan(contrast(last,48),45)
        XCTAssertGreaterThan(contrast(last,215),240)
    }

}
