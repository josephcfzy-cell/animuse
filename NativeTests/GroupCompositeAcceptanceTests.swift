import XCTest
@testable import Animuse

/// Exercises real Metal destination reloads, nested targets and masks.
final class GroupCompositeAcceptanceTests: XCTestCase {
    func testNestedGroupsMaskAndOpacityInMetal() throws {
        var p = Project(name:"Nested composites")
        p.canvasWidth=160;p.canvasHeight=96;p.duration=1;p.fps=24;p.transparentBackground=true
        func block(_ name:String,_ color:String,_ x:Double,_ maxX:Double,_ index:Int) -> Layer {
            let art=VectorArt(shapes:[VectorShape(fillHex:color,commands:Shapes.rect(
                Rect(minX:x,minY:0,maxX:maxX,maxY:96)))])
            return Layer(name:name,kind:.vector,order:index,art:art,bounds:art.bounds)
        }
        let red=block("red","#FF0000",0,112,1)
        let blue=block("blue","#0000FF",48,160,3)
        var moving=block("matte","#000000",32,128,0)
        moving.visible=false
        moving.anim.x.setKey(time:0,value:0,easing:.linear)
        moving.anim.x.setKey(time:0.5,value:24)
        var empty=block("hidden","#00FF00",0,160,2);empty.visible=false
        p.layers=[red,blue,moving,empty]
        let inner=try GroupCompositeEdit.create(name:"inner",members:[blue.id,empty.id],in:&p)
        let outer=try GroupCompositeEdit.create(name:"outer",members:[red.id,inner],in:&p)
        try GroupCompositeEdit.apply(target:inner,isolate:true,blend:.normal,opacity:0.5,at:0,in:&p)
        try GroupCompositeEdit.apply(target:outer,isolate:true,blend:.normal,opacity:0.5,at:0,in:&p)
        try MaskStackEdit.apply(.set(target:outer,entries:[.init(source:moving.id)]),in:&p)
        let gpu=try XCTUnwrap(Renderer.make())
        p=try ProjectFile.decode(JSONEncoder().encode(p))
        gpu.prepare(project:p)
        for t in [0.0,0.25,0.5,0.0] {
            let row=try XCTUnwrap(gpu.renderBGRA(project:p,time:t,width:160,height:96))
            for x in stride(from:4,to:160,by:8) {
                if abs(x-Int(t*48)-32)<=1 || abs(x-Int(t*48)-128)<=1 { continue }
                let sample=4*(160*48+x)
                let inside=(32..<128).contains(x-Int(t*48))
                let a = inside && x<112 ? 1.0 : 0.0
                let b = inside && x>=48 ? 0.5 : 0.0
                let want=[b,0,a*(1-b),b+a*(1-b)]
                for channel in 0..<4 {
                    XCTAssertEqual(Double(row[sample+channel]), 127.5*want[channel], accuracy:3,
                                   "t=\(t) x=\(x) band=\(channel)")
                }
            }
        }
        // Verify that the combined group, not the children, blends into the
        // existing scene and that an unrelated sibling survives resume.
        try MaskStackEdit.apply(.clear(target:outer),in:&p)
        try GroupCompositeEdit.apply(target:outer,isolate:true,blend:.multiply,opacity:1,at:0,in:&p)
        p.layers.append(block("background","#00FF00",0,160,-2))
        gpu.prepare(project:p)
        let bytes=try XCTUnwrap(gpu.renderBGRA(project:p,time:0,width:160,height:96))
        let at = 4*(160*48+80)
        XCTAssertEqual(Array(bytes[at..<(at+4)]),[0,0,0,255])
    }

    func testCrossPlaneIsolationOcclusionAndRackInMetal() throws {
        var p = Project(name:"Mixed plane isolation")
        p.canvasWidth=160;p.canvasHeight=96;p.duration=1;p.fps=24;p.transparentBackground=true
        p.camera.multiplane=MultiplaneCamera(aperture:0,perspective:0)
        func block(_ name:String,_ color:String,_ x:Double,_ end:Double,_ i:Int,_ d:Double) -> Layer {
            let art=VectorArt(shapes:[VectorShape(fillHex:color,commands:Shapes.rect(
                Rect(minX:x,minY:0,maxX:end,maxY:96)))])
            var layer=Layer(name:name,kind:.vector,order:i,art:art,bounds:art.bounds)
            layer.planeDistance=d
            return layer
        }
        let red=block("Near red","#FF0000",0,112,1,5)
        let blue=block("Far blue","#0000FF",48,160,2,20)
        let bar=block("Occluder","#FFFF00",16,44,0,8)
        let base=block("Background","#00FF00",0,160,8,12)
        var mask=block("Hidden matte","#FFFFFF",24,136,12,6)
        mask.visible=false
        mask.anim.x.setKey(time:0,value:0,easing:.linear)
        mask.anim.x.setKey(time:0.5,value:12)
        p.layers=[red,blue,bar,base,mask]
        let group=try GroupCompositeEdit.create(name:"Composite",members:[red.id,blue.id],in:&p)
        try GroupCompositeEdit.apply(target:group,isolate:true,blend:.normal,opacity:0.5,at:0,in:&p)
        try MaskStackEdit.apply(.set(target:group,entries:[.init(source:mask.id)]),in:&p)
        p=try ProjectFile.decode(JSONEncoder().encode(p))
        let gpu=try XCTUnwrap(Renderer.make())
        gpu.prepare(project:p)
        for frame in [0,6,12,0] {
            let pixels=try XCTUnwrap(gpu.renderBGRA(project:p,time:Double(frame)/24,width:160,height:96))
            for x in [8,28,52,80,108,120,132,139,145,155] {
                let want:[Double]
                if (16..<44).contains(x) { want=[0,255,255,255] }
                else if !(24+frame..<136+frame).contains(x) { want=[0,255,0,255] }
                else if x<112 { want=[0,128,128,255] }
                else { want=[128,128,0,255] }
                let offset=4*(160*48+x)
                for c in 0..<4 { XCTAssertEqual(Double(pixels[offset+c]),want[c],accuracy:4) }
            }
        }
        var exception=p
        let changed=try GroupCompositeEdit.distributeMask(target:group,exempt:[blue.id],in:&exception)
        XCTAssertEqual(changed,1)
        XCTAssertNil(exception.layer(group)?.maskLayerID)
        XCTAssertEqual(exception.layer(red.id)?.maskLayerID,mask.id)
        gpu.prepare(project:exception)
        let split=try XCTUnwrap(gpu.renderBGRA(project:exception,time:0,width:160,height:96))
        // The exempt blue member remains visible beyond the group-matte edge.
        let outside=4*(160*48+149)
        XCTAssertEqual(Double(split[outside]),128,accuracy:4)
        XCTAssertEqual(Double(split[outside+1]),128,accuracy:4)
        XCTAssertEqual(split[outside+2],0)
        p.camera.multiplane?.aperture=5
        p.camera.multiplane?.focus.setKey(time:0,value:5,easing:.linear)
        p.camera.multiplane?.focus.setKey(time:0.5,value:20)
        gpu.prepare(project:p)
        let sharp=try XCTUnwrap(gpu.renderBGRA(project:p,time:0,width:160,height:96))
        let soft=try XCTUnwrap(gpu.renderBGRA(project:p,time:0.5,width:160,height:96))
        let right=4*(160*48+114)+2
        XCTAssertLessThan(sharp[right],5)
        XCTAssertGreaterThan(soft[right],10)
        XCTAssertLessThan(soft[right],90)
        XCTAssertEqual(soft[4*(160*48+152)+1],255)
    }
}

extension GroupCompositeAcceptanceTests {
    /// Judge the post-archive, streaming Metal path at several times and
    /// return to the first frame to reveal stale textures or draw ordering.
    func testLiveGroupMaskFutureReceiverInMetal() throws {
        var p = Project(name:"联动蒙版")
        p.canvasWidth = 160; p.canvasHeight = 96; p.duration = 1; p.fps = 24
        p.transparentBackground = true
        func block(_ name:String,_ color:String,_ x:Double,_ right:Double,_ order:Int) -> Layer {
            let bounds = Rect(minX:x,minY:0,maxX:right,maxY:96)
            let art = VectorArt(shapes:[VectorShape(fillHex:color,commands:Shapes.rect(bounds))])
            return Layer(name:name,kind:.vector,order:order,visible:true,art:art,bounds:art.bounds)
        }
        var frame = block("游动窗口","#FFFFFF",8,108,1)
        frame.anim.x.setKey(time:0,value:0,easing:.linear)
        frame.anim.x.setKey(time:0.5,value:16)
        let gap = block("剪口","#FFFFFF",36,60,2)
        let exempt = block("例外","#0000FF",132,152,3)
        let red = block("后加画稿","#FF0000",0,160,4)
        p.layers = [frame,gap,exempt,red]
        let group = try GroupCompositeEdit.create(name:"窗景",members:[frame.id,gap.id,exempt.id],in:&p)
        let policy = MemberMask(seed:.hide,rules:[
            .init(child:frame.id,role:.addHidden),
            .init(child:gap.id,role:.subtract),
            .init(child:exempt.id,role:.skip)
        ])
        try GroupCompositeEdit.routeMask(target:group,policy:policy,in:&p)
        try GroupCompositeEdit.appendReceiver(red.id,target:group,in:&p)
        p = try ProjectFile.decode(JSONEncoder().encode(p))
        XCTAssertTrue(try XCTUnwrap(p.layer(red.id)).maskStencils.isEmpty)
        XCTAssertTrue(try XCTUnwrap(p.layer(frame.id)).visible)
        let gpu = try XCTUnwrap(Renderer.make())
        gpu.prepare(project:p,streamingShotAssets:true)
        for f in [0,6,12,0] {
            let bytes = try XCTUnwrap(gpu.renderBGRA(project:p,time:Double(f)/24,width:160,height:96))
            for x in stride(from:2,to:160,by:4) {
                let shift = f*4/3
                let expected:[Double]
                if (132..<152).contains(x) { expected = [255,0,0,255] }
                else if (8+shift..<108+shift).contains(x) && !(36..<60).contains(x) { expected = [0,0,255,255] }
                else { expected = [0,0,0,0] }
                let pos = 4*(160*48+x)
                for i in 0..<4 {
                    XCTAssertEqual(Double(bytes[pos+i]),expected[i],accuracy:3,"frame \(f), column \(x), channel \(i)")
                }
            }
        }
    }
}

extension GroupCompositeAcceptanceTests {
    func testFillOnlyAndExpressionProductInMetal() throws {
        var p = Project(name:"双窗")
        p.canvasWidth = 160; p.canvasHeight = 96; p.duration = 1; p.fps = 24; p.transparentBackground = true
        func panel(_ x:Double,_ end:Double,_ order:Int,_ color:String,_ ink:Bool) -> Layer {
            let r = Rect(minX:x,minY:0,maxX:end,maxY:96)
            let art = VectorArt(shapes:[VectorShape(fillHex:color,strokeHex:ink ? "#33BA44" : nil,
                                                      strokeWidth:ink ? 12 : 0,commands:Shapes.rect(r))])
            return Layer(name:"p\(order)",kind:.vector,order:order,visible:order<=3,art:art,bounds:art.bounds)
        }
        var a = panel(16,60,1,"#FFFFFF",true)
        var b = panel(100,144,2,"#FFFFFF",true)
        let target = panel(0,160,3,"#FF0000",false)
        let c = panel(12,44,4,"#FFFFFF",true)
        let d = panel(56,112,5,"#FFFFFF",false)
        try a.setInkKey(shape:0,time:0,widthScale:1)
        try a.setInkKey(shape:0,time:1,widthScale:2)
        a.anim.x.setKey(time:0,value:0,easing:.linear)
        a.anim.x.setKey(time:1,value:24)
        b.anim.opacity.setKey(time:0,value:0.5)
        p.layers = [a,b,target,c,d]
        let folder = try GroupCompositeEdit.create(name:"窗",members:[a.id,b.id,target.id],in:&p)
        try MaskStackEdit.apply(.set(target:target.id,entries:[
            .init(source:c.id,opacity:0.5,excludeStrokes:true),.init(source:d.id)]),in:&p)
        let policy = MemberMask(seed:.hide,rules:[.init(child:a.id,role:.addHidden,excludeStrokes:true),
                                                .init(child:b.id,role:.addHidden,excludeStrokes:true)])
        try GroupCompositeEdit.routeMask(target:folder,policy:policy,in:&p)
        p = try ProjectFile.decode(JSONEncoder().encode(p))
        let gpu = try XCTUnwrap(Renderer.make())
        gpu.prepare(project:p,streamingShotAssets:true)
        for f in [0,6,12,18,0] {
            let bytes = try XCTUnwrap(gpu.renderBGRA(project:p,time:Double(f)/24,width:160,height:96))
            for x in stride(from:1,to:160,by:2) {
                let left = (16+f..<60+f).contains(x) ? 1.0 : 0.0
                let right = (100..<144).contains(x) ? 0.5 : 0.0
                let local = (12..<44).contains(x) ? 0.5 : ((56..<112).contains(x) ? 1.0 : 0)
                let v = 255 * max(left,right) * local
                let index = 4*(160*44+x)
                for (i,value) in [0.0,0.0,v,v].enumerated() {
                    XCTAssertEqual(Double(bytes[index+i]),value,accuracy:4,"f\(f) x\(x) c\(i)")
                }
            }
        }
    }
}
