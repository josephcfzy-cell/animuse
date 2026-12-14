import XCTest
@testable import Animuse

/// Exercise the compiled Metal shader, not a Swift proxy. The PNG is black,
/// vertically asymmetric and half the authored width/height to catch RGB,
/// orientation and texture-size-as-bounds mistakes.
final class MaskStackAcceptanceTests: XCTestCase {
    // Compare against the unexpanded GPU output rather than CPU geometry:
    // at either camera zoom only the adjacent project-pixel ring may change.
    // Half-alpha guards against overdraw masquerading as dilation.
    func testPerSourceExpansionBeforeInversionAndWeight() throws {
        var p = Project(name:"Mask expansion")
        p.fps = 24; p.duration = 1; p.canvasWidth = 160; p.canvasHeight = 96; p.transparentBackground = true
        var rgba = [UInt8](repeating:0,count:160*96*4)
        for y in 30..<66 { for x in 60..<100 { rgba[(y*160+x)*4+3] = 128 } }
        let bytes = try SequencePNG.encodeStraight(rgba,width:160,height:96,color:.linearSRGB)
        let asset = Asset(name:"Matte",pngBase64:bytes.base64EncodedString())
        p.assets = [asset]
        let bounds = Rect(minX:0,minY:0,maxX:160,maxY:96)
        let png = Layer(name:"Alpha",kind:.image,order:0,visible:false,assetID:asset.id,bounds:bounds)
        let art = VectorArt(shapes:[VectorShape(fillHex:"#FF0000",commands:Shapes.rect(bounds))])
        let plate = Layer(name:"Red",kind:.vector,order:1,art:art,bounds:art.bounds)
        p.layers = [png,plate]
        let renderer = try XCTUnwrap(Renderer.make())
        for zoom in [1.0,2.0] {
            p.camera.zoom.setKey(time:0,value:zoom)
            try MaskStackEdit.apply(.set(target:plate.id,entries:[.init(source:png.id)]),in:&p)
            renderer.prepare(project:p)
            let base = try XCTUnwrap(renderer.renderBGRA(project:p,time:0,width:160,height:96))
            for inverted in [false,true] {
                let entry = MaskStencil(source:png.id,inverted:inverted,opacity:0.5,expandPixel:true)
                try MaskStackEdit.apply(.set(target:plate.id,entries:[entry]),in:&p)
                renderer.prepare(project:p)
                let grown = try XCTUnwrap(renderer.renderBGRA(project:p,time:0,width:160,height:96))
                var worst = 0.0
                for y in 2..<94 { for x in 2..<158 {
                    var alpha = 0.0
                    for j in (y-1)...(y+1) { for i in (x-1)...(x+1) {
                        alpha = max(alpha,Double(base[(160*j+i)*4+3]))
                    } }
                    let expected = 0.5 * (inverted ? 255-alpha : alpha)
                    worst = max(worst,abs(Double(grown[(160*y+x)*4+3])-expected))
                } }
                XCTAssertLessThanOrEqual(worst,2,"zoom=\(zoom), inverted=\(inverted)")
                XCTAssertEqual(Double(base[(160*48+80)*4+3]),128,accuracy:2)
            }
        }
    }

    func testMixedMatteAnimationAndBlendModes() throws {
        var p = Project(name:"Mask stack")
        p.fps = 24; p.duration = 1; p.canvasWidth = 160; p.canvasHeight = 96; p.transparentBackground = true
        var rgba = [UInt8](repeating:0,count:60*48*4)
        for y in 0..<32 { for x in 0..<40 { rgba[(y*60+x)*4+3] = x < 20 ? 255 : 128 } }
        let bytes = try SequencePNG.encodeStraight(rgba, width:60, height:48, color:.linearSRGB)
        let asset = Asset(name:"Matte",pngBase64:bytes.base64EncodedString())
        p.assets = [asset]
        var track = Bone(name:"Track",head:.zero,length:20)
        track.anim.x.setKey(time:0,value:0,easing:.linear)
        track.anim.x.setKey(time:0.5,value:16)
        p.bones = [track]
        var png = Layer(name:"PNG",kind:.image,order:0,visible:false,assetID:asset.id,
            bounds:Rect(minX:0,minY:0,maxX:120,maxY:96),boundBoneIDs:[track.id],bindingMode:.rigid)
        png.anim.opacity.setKey(time:0,value:1,easing:.linear)
        png.anim.opacity.setKey(time:0.5,value:0.5)
        func rect(_ lo:Double, _ hi:Double, _ order:Int, color:String="#130008", visible:Bool=false) -> Layer {
            let b = Rect(minX:lo,minY:0,maxX:hi,maxY:96)
            let art = VectorArt(shapes:[VectorShape(fillHex:color,commands:Shapes.rect(b))])
            return Layer(name:"L\(order)",kind:.vector,order:order,visible:visible,art:art,bounds:art.bounds)
        }
        let extra = rect(72,144,1)
        var cutter = rect(24,56,2)
        cutter.anim.x.setKey(time:0,value:0,easing:.linear); cutter.anim.x.setKey(time:0.5,value:24)
        let notch = rect(110,130,3), content = rect(0,160,4,color:"#FF0000",visible:true)
        p.layers = [png,extra,cutter,notch,content]
        try MaskStackEdit.apply(.set(target:content.id,entries:[
            .init(source:png.id),.init(source:extra.id,opacity:0.75),
            .init(source:cutter.id,operation:.subtract),.init(source:notch.id,operation:.intersect,inverted:true,opacity:0.8)
        ]),in:&p)
        let renderer = try XCTUnwrap(Renderer.make())
        renderer.prepare(project:try ProjectFile.decode(JSONEncoder().encode(p)))
        for t in [0.0,0.25,0.5,0.0] {
            let bgra = try XCTUnwrap(renderer.renderBGRA(project:p,time:t,width:160,height:96))
            for y in [16,82] {
                for x in [4,12,20,28,36,44,52,60,68,76,84,92,104,120,136,152] {
                    let local = x-Int(t*32)
                    var a = local >= 0 && y < 64 ? (local < 40 ? 1.0 : (local < 80 ? 128.0/255 : 0))*(1.0-t) : 0
                    if (72..<144).contains(x) { a = 0.75 + 0.25*a }
                    if (24..<56).contains(x-Int(t*48)) || (110..<130).contains(x) { a = 0 }
                    let i = 4*(160*y+x)
                    for c in [2,3] { XCTAssertEqual(Double(bgra[i+c]),204*a,accuracy:3,"\(t) \(x),\(y)") }
                    XCTAssertEqual(bgra[i],0); XCTAssertEqual(bgra[i+1],0)
                }
            }
        }
        let expected = [[196,82,132],[42,45,100],[208,178,226],[250,223,255],[54,82,132],[196,141,194],
                        [83,100,196],[162,91,196],[88,118,195],[234,208,255],[0,0,137],[142,59,62],
                        [167,132,125],[212,72,133],[66,137,181],[195,81,131],[55,142,195]]
        XCTAssertEqual(BlendMode.allCases.count,expected.count)
        p.layers = [rect(0,160,0,color:"#368DC2",visible:true),rect(0,160,1,color:"#C45284",visible:true)]
        for (mode,rgb) in zip(BlendMode.allCases,expected) {
            p.layers[1].blendMode = mode
            renderer.prepare(project:p)
            let texels = try XCTUnwrap(renderer.renderBGRA(project:p,time:0,width:160,height:96))
            for c in 0..<3 { XCTAssertEqual(Double(texels[4*(160*48+80)+2-c]),Double(rgb[c]),accuracy:4,mode.rawValue) }
        }
    }
}
