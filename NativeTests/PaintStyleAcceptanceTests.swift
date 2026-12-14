import XCTest
@testable import Animuse

final class PaintStyleAcceptanceTests: XCTestCase {
    func testLinkedPaintPlaybackMetal() throws {
        var p = Project(name:"Linked paint")
        p.canvasWidth = 256; p.canvasHeight = 128; p.duration = 1.25; p.fps = 24
        p.transparentBackground = true
        for i in 0...1 {
            let x = Double(i) * 128
            let r = Rect(minX:x+8,minY:8,maxX:x+120,maxY:120)
            let art = VectorArt(shapes:[VectorShape(fillHex:"#00000000",commands:Shapes.rect(r))])
            p.layers.append(Layer(name:"Panel \(i)",kind:.vector,art:art,pivot:r.center,bounds:art.bounds))
        }
        let a = p.layers[0].id, b = p.layers[1].id
        func ramp(_ hex:String) -> Gradient {
            Gradient(stops:[GradientStop(offset:0,hex:"#112233"),GradientStop(offset:0.5,hex:hex),
                            GradientStop(offset:1,hex:"#00000000")],start:Vec2(0,0),end:Vec2(1,0))
        }
        try p.setPaintStyle(layerID:a,shape:0,name:"夜",gradient:ramp("#FF0000"))
        try p.linkPaintStyle(layerID:b,shape:0,name:"夜")
        try p.setPaintStyle(layerID:b,shape:0,name:"夜",gradient:ramp("#0000FF"),time:1)
        let doc = try ProjectFile.decode(JSONEncoder().encode(p))
        let renderer = try XCTUnwrap(Renderer.make())
        renderer.prepare(project:doc)
        func pixels(_ t:Double) throws -> [UInt8] {
            Array(try XCTUnwrap(renderer.renderBGRA(project:doc,time:t,width:256,height:128)))
        }
        let start = try pixels(0), mid = try pixels(0.5), end = try pixels(1)
        for x in [64,192] {
            let i = 4 * (64 * 256 + x)
            XCTAssertGreaterThan(start[i+2],235)
            XCTAssertGreaterThan(end[i],235)
            XCTAssertLessThan(abs(Int(mid[i])-Int(mid[i+2])),12)
            XCTAssertGreaterThan(mid[i],110)
            XCTAssertLessThan(end[i+4*54+3],30)
        }
        // Rewind deterministically despite a previously cached final texture.
        XCTAssertEqual(start,try pixels(0))
    }
}
