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

    func testSwitchChildMorphAndEndpointsInMetal() throws {
        var p = Project(name:"Vector Switch")
        p.canvasWidth = 192; p.canvasHeight = 128; p.duration = 2; p.fps = 24
        p.backgroundHex = "#FFFFFF"; p.transparentBackground = false
        var group = Layer(name:"Mouth",kind:.switchLayer,order:0)
        func put(_ x:Double,_ name:String,_ order:Int,_ color:String) -> Layer {
            let art = VectorArt(shapes:[VectorShape(fillHex:color,
                commands:Shapes.circle(center:Vec2(x,60),r:17))])
            return Layer(name:name,kind:.vector,parentID:group.id,order:order,art:art,bounds:art.bounds)
        }
        let left = put(52,"A",1,"#F05461"), right = put(140,"O",2,"#2446F0")
        group.childIDs = [left.id,right.id]
        group.anim.switchIndex.keys = [Keyframe(time:1,value:1)]
        p.layers = [group,left,right]
        let legacy = p
        try VectorSwitchInterpolation.set(group.id,enabled:true,in:&p)
        let reopened = try ProjectFile.decode(JSONEncoder().encode(p))
        let oldRenderer = try XCTUnwrap(Renderer.make()), gpu = try XCTUnwrap(Renderer.make())
        oldRenderer.prepare(project:legacy); gpu.prepare(project:reopened)
        func capture(_ renderer:Renderer,_ project:Project,_ t:Double) throws -> [UInt8] {
            try XCTUnwrap(renderer.renderBGRA(project:project,time:t,width:192,height:128))
        }
        func color(_ image:[UInt8],_ x:Int) -> [UInt8] {
            Array(image[(60*192+x)*4..<(60*192+x)*4+3])
        }
        let first = try capture(gpu,reopened,0)
        XCTAssertEqual(first,try capture(oldRenderer,legacy,0))
        let hold = try capture(oldRenderer,legacy,0.5)
        let mid = try capture(gpu,reopened,0.5)
        XCTAssertEqual(color(hold,96),[255,255,255])
        XCTAssertEqual(color(mid,52),[255,255,255])
        XCTAssertGreaterThan(Int(color(mid,96)[2])-Int(color(mid,96)[0]),100)
        XCTAssertEqual(try capture(gpu,reopened,1),try capture(oldRenderer,legacy,1))
        XCTAssertEqual(try capture(gpu,reopened,0),first)
        XCTAssertEqual(try capture(gpu,reopened,0.5),mid)
    }
}
