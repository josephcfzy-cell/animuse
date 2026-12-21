import XCTest
@testable import Animuse

/// Real programmable blending, shader coordinate space and texture lifetime.
final class CompositedMatteAcceptanceTests: XCTestCase {
    func testEditableTextContributesAnimatedGlyphAlpha() async throws {
        var p = Project(name:"Editable title alpha")
        p.canvasWidth = 160; p.canvasHeight = 96; p.fps = 24; p.duration = 1
        p.transparentBackground = true
        let box = Rect(minX:0,minY:0,maxX:160,maxY:96)
        let titleBox = Rect(minX:12,minY:8,maxX:100,maxY:72)
        var title = Layer(name:"Title",kind:.text,order:0,pivot:titleBox.center,bounds:titleBox,
                          text:TextSpec(text:"HI",fontSize:56,colorHex:"#FFFFFF"))
        title.anim.x.setKey(time:0,value:0,easing:.linear)
        title.anim.x.setKey(time:0.5,value:28,easing:.linear)
        title.anim.opacity.setKey(time:0,value:0.75)
        let art = VectorArt(shapes:[VectorShape(fillHex:"#FF0000",commands:Shapes.rect(box))])
        let blank = Layer(name:"Hidden helper",kind:.vector,order:1,visible:false,art:art,bounds:box)
        let plate = Layer(name:"Red",kind:.vector,order:2,art:art,bounds:box)
        p.layers = [title,blank,plate]
        let group = try GroupCompositeEdit.create(name:"Title alpha",members:[title.id,blank.id],in:&p)
        p.layers[try XCTUnwrap(p.layerIndex(group))].visible = false
        try MaskStackEdit.apply(.set(target:plate.id,entries:[.init(source:group,composited:true)]),in:&p)
        let reopened = try ProjectFile.decode(JSONEncoder().encode(p))
        XCTAssertEqual(reopened,p)
        let renderer = try XCTUnwrap(Renderer.make())
        renderer.prepare(project:reopened,streamingShotAssets:true)
        func centroid(_ bytes:[UInt8]) -> Double {
            var moment = 0.0, sum = 0.0
            for y in 0..<96 { for x in 0..<160 {
                let i = 4*(y*160+x), a = Double(bytes[i+3])
                XCTAssertEqual(bytes[i],0); XCTAssertEqual(bytes[i+1],0)
                XCTAssertEqual(Double(bytes[i+2]),Double(bytes[i+3]),accuracy:2)
                moment += a*Double(x); sum += a
            }}
            XCTAssertGreaterThan(sum,1000)
            XCTAssertLessThan(sum,160*96*255*0.5)
            return moment/max(1,sum)
        }
        let first = try XCTUnwrap(renderer.renderBGRA(project:reopened,time:0,width:160,height:96))
        let second = try XCTUnwrap(renderer.renderBGRA(project:reopened,time:0.5,width:160,height:96))
        XCTAssertEqual(centroid(second)-centroid(first),28,accuracy:2)
        XCTAssertEqual(try XCTUnwrap(renderer.renderBGRA(project:reopened,time:0,width:160,height:96)),first)
    }

    func testHiddenNestedMatteUsesChildEffectsAndIndependentAlpha() async throws {
        var project = Project(name:"已合成的透明源")
        project.canvasWidth = 160; project.canvasHeight = 96
        project.fps = 24; project.duration = 1; project.transparentBackground = true

        func rect(_ name:String, _ color:String, _ order:Int, _ box:Rect,
                  _ opacity:Double = 1, visible:Bool = true) -> Layer {
            let art = VectorArt(shapes:[VectorShape(fillHex:color,commands:Shapes.rect(box))])
            var layer = Layer(name:name,kind:.vector,order:order,visible:visible,art:art,bounds:art.bounds)
            layer.anim.opacity.setKey(time:0,value:opacity)
            return layer
        }
        let bounds = Rect(minX:0,minY:0,maxX:160,maxY:96)
        let rawA = rect("裁掉右下角","#000000",0,.init(minX:16,minY:8,maxX:140,maxY:72),visible:false)
        let rawB = rect("裁掉顶端","#000000",1,.init(minX:10,minY:24,maxX:147,maxY:88),visible:false)
        var left = rect("会动的半透明轮廓","#33FF99",2,.init(minX:20,minY:16,maxX:78,maxY:66),0.6)
        left.anim.x.setKey(time:0,value:0,easing:.linear)
        left.anim.x.setKey(time:0.5,value:16)
        let right = rect("另一半透明轮廓","#0000FF",3,.init(minX:48,minY:32,maxX:104,maxY:82),0.4)
        var fx = rect("只有阴影覆盖指定像素","#33FF99",4,.init(minX:113,minY:30,maxX:121,maxY:50))
        var shadow = LayerEffects()
        shadow.shadow = true; shadow.shadowBlur = 0
        shadow.shadowOffset = Vec2(14,0); shadow.shadowColorHex = "#000000FF"
        fx.effects = shadow
        let middle = rect("第二组合成接收层","#0070FF",5,bounds,0.9)
        let cover = rect("只有这层应发光","#FF0000",9,bounds,0.75)
        project.layers = [rawA,rawB,left,right,fx,middle,cover]
        let first = try GroupCompositeEdit.create(name:"半透明合成 A",members:[left.id,right.id,fx.id],in:&project)
        let second = try GroupCompositeEdit.create(name:"使用 A 后再合成的 B",members:[first,middle.id],in:&project)
        try GroupCompositeEdit.apply(target:first,isolate:true,blend:.multiply,opacity:0.5,at:0,in:&project)
        try GroupCompositeEdit.apply(target:second,isolate:true,blend:.overlay,opacity:0.8,at:0,in:&project)
        try MaskStackEdit.apply(.set(target:first,entries:[.init(source:rawA.id,opacity:0.8)]),in:&project)
        try MaskStackEdit.apply(.set(target:second,entries:[.init(source:rawB.id,opacity:0.75)]),in:&project)
        try GroupCompositeEdit.routeMask(target:second,policy:MemberMask(seed:.hide,rules:[
            .init(child:first,role:.compositeAddHidden)
        ]),in:&project)
        // Both groups are hidden in the scene. Matte source alpha remains
        // meaningful; neither the ancestor eye nor its attenuation gets
        // applied early to a nested source.
        project.layers[try XCTUnwrap(project.layerIndex(first))].visible = false
        project.layers[try XCTUnwrap(project.layerIndex(second))].visible = false

        let renderer = try XCTUnwrap(Renderer.make())
        for invert in [false,true] {
            var entry = MaskStencil(source:second,inverted:invert,opacity:0.9)
            entry.composited = true
            try MaskStackEdit.apply(.set(target:cover.id,entries:[entry]),in:&project)
            let reopened = try ProjectFile.decode(JSONEncoder().encode(project))
            XCTAssertEqual(try CompositeMaskGraph.plan(reopened).order,[first,second])
            XCTAssertThrowsError(try PSDSequence.requireIndependentPlates(reopened))
            let review = await ReviewPainter().image(reopened,at:0.25)
            XCTAssertNotNil(review,"AI edit review must retain texture sources from a hidden matte")
            renderer.prepare(project:reopened,streamingShotAssets:true)
            var original:[UInt8]?
            for f in [0,6,12,0] {
                let pixels = try XCTUnwrap(renderer.renderBGRA(project:reopened,time:Double(f)/24,width:160,height:96))
                if f == 0 {
                    if let original { XCTAssertEqual(pixels,original,"Seeking back clears the old matte") }
                    else { original = pixels }
                }
                for y in [12,27,38,60,70,78,90] {
                    for x in [8,27,42,55,69,84,95,109,131,151] {
                        let fromA = (20+4*f/3..<78+4*f/3).contains(x) && (16..<66).contains(y) ? 0.6 : 0
                        let fromB = (48..<104).contains(x) && (32..<82).contains(y) ? 0.4 : 0
                        let fromEffect = (127..<135).contains(x) && (30..<50).contains(y) ? 1.0 : 0
                        let union = 1 - (1-fromA)*(1-fromB)*(1-fromEffect)
                        let rawMaskA = (16..<140).contains(x) && (8..<72).contains(y) ? 0.8 : 0
                        let rawMaskB = (10..<147).contains(x) && (24..<88).contains(y) ? 0.75 : 0
                        let resolved = union * 0.5 * rawMaskA * 0.9 * 0.8 * rawMaskB
                        let expected = (invert ? 1-resolved : resolved) * 0.9 * 0.75 * 255
                        let i = 4*(160*y+x)
                        XCTAssertEqual(pixels[i],0,"no blue from matte sources")
                        XCTAssertEqual(pixels[i+1],0,"no green from matte sources")
                        XCTAssertEqual(Double(pixels[i+2]),expected,accuracy:4,"f \(f), x \(x), y \(y), invert \(invert)")
                        XCTAssertEqual(Double(pixels[i+3]),expected,accuracy:4,"f \(f), x \(x), y \(y), invert \(invert)")
                    }
                }
            }
        }
    }
}
