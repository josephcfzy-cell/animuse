import XCTest
@testable import Animuse

/// Alpha on two overlapping instances catches compositing the mask/opacity
/// once per particle instead of once after the ordinary emitter has rendered.
final class ParticleMatteAcceptanceTests: XCTestCase {
    func testParticleSourcesAndReceiversCompositeOnceInMetal() async throws {
        let w = 192, h = 128
        var project = Project(name:"粒子真透明度")
        project.canvasWidth = Double(w); project.canvasHeight = Double(h)
        project.fps = 24; project.duration = 1; project.transparentBackground = true

        func emitter(_ name:String,_ order:Int,_ color:String,_ alpha:Double) -> Layer {
            let art = VectorArt(shapes:[VectorShape(fillHex:color,commands:Shapes.circle(center:.zero,r:14))])
            var settings = ParticleSettings.named("confetti",canvas:Vec2(Double(w),Double(h)))
            settings.count = 3; settings.sizeMin = 1; settings.sizeMax = 1
            settings.drift = Vec2(24,0); settings.spin = 0; settings.twinkle = false
            settings.scatterPoints = [Vec2(46,40),Vec2(49,41),Vec2(120,81)]
            var layer = Layer(name:name,kind:.particle,order:order,art:art,bounds:art.bounds,particle:settings)
            layer.anim.opacity.setKey(time:0,value:alpha)
            return layer
        }
        let source = emitter("双叠加粒子",1,"#FFFFFF99",0.5)
        let hidden = Layer(name:"空白保留",kind:.vector,order:2,visible:false,
                           art:VectorArt(shapes:[VectorShape(fillHex:"#FFFFFF",commands:Shapes.circle(center:.zero,r:1))]),
                           bounds:Rect(minX:-1,minY:-1,maxX:1,maxY:1))
        let receiver = emitter("裁剪后的粒子",3,"#FF000066",0.65)
        project.layers = [source,hidden,receiver]
        let matte = try GroupCompositeEdit.create(name:"粒子合成源",members:[source.id,hidden.id],in:&project)
        try GroupCompositeEdit.apply(target:matte,isolate:true,blend:.normal,opacity:0.75,at:0,in:&project)
        project.layers[try XCTUnwrap(project.layerIndex(matte))].visible = false

        var direct = project
        try MaskStackEdit.apply(.set(target:receiver.id,entries:[.init(source:matte,opacity:0.8,composited:true)]),in:&direct)
        var routed = project
        let recipientGroup = try GroupCompositeEdit.create(name:"夹在路由规则的粒子",members:[matte,receiver.id],in:&routed)
        try GroupCompositeEdit.routeMask(target:recipientGroup,policy:MemberMask(seed:.hide,
            rules:[.init(child:matte,role:.compositeAddHidden)]),in:&routed)

        let renderer = try XCTUnwrap(Renderer.make())
        for (p,weight) in [(direct,0.8),(routed,1.0)] {
            let reopened = try ProjectFile.decode(JSONEncoder().encode(p))
            let plan = try CompositeMaskGraph.plan(reopened)
            XCTAssertEqual(plan.order,[matte])
            XCTAssertEqual(plan.particleLayers,Set([source.id,receiver.id]))
            let review = await ReviewPainter().image(reopened,at:0)
            XCTAssertNotNil(review)
            renderer.prepare(project:reopened,streamingShotAssets:true)
            var first: [UInt8]?
            for frame in [0,6,12,0] {
                let bytes = try XCTUnwrap(renderer.renderBGRA(project:reopened,time:Double(frame)/24,width:w,height:h))
                if frame == 0 {
                    if let first { XCTAssertEqual(bytes,first,"same scene after reverse seek") }
                    else { first = bytes }
                }
                for (column,y,instances) in [(48+frame,41,2),(120+frame,81,1),(75,41,0),(40,12,0)] {
                    let a = 1-pow(1-0.6,Double(instances)), b = 1-pow(1-0.4,Double(instances))
                    let wanted = a*0.5*0.75*weight*b*0.65*255
                    let i = 4*(w*y+column)
                    XCTAssertEqual(Array(bytes[i..<i+2]),[0,0],"hidden matte sprites do not leak into the scene")
                    XCTAssertEqual(Double(bytes[i+2]),wanted,accuracy:3)
                    XCTAssertEqual(Double(bytes[i+3]),wanted,accuracy:3)
                }
            }
        }

        // Removing the mask keeps the saved old per-stamp fade unchanged.
        var legacy = project
        legacy.layers = [receiver]
        renderer.prepare(project:legacy)
        let old = try XCTUnwrap(renderer.renderBGRA(project:legacy,time:0,width:w,height:h))
        let oldAlpha = (1-pow(1-0.4*0.65,2.0))*255
        XCTAssertEqual(Double(old[4*(w*41+48)+3]),oldAlpha,accuracy:3)
    }
}
