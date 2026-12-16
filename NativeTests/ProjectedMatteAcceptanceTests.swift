import Foundation
#if !ANIMUSE_PROJECTED_MATTE_HOST
import XCTest
@testable import Animuse
#endif

enum ProjectedMatteFixture {
    static let width = 192, height = 128
    struct Scene {
        var project: Project
        let a,b,near,far,raw,middle,cover: UUID
    }

    static func make(pinhole:Bool) throws -> Scene {
        var p = Project(name:"投影后的嵌套透明度")
        p.canvasWidth = Double(width); p.canvasHeight = Double(height)
        p.fps = 24; p.duration = 1; p.transparentBackground = true
        p.camera.multiplane = MultiplaneCamera(aperture:0,perspective:0.72)
        p.camera.multiplane?.trueDistanceSort = true
        p.camera.x.setKey(time:0,value:96,easing:.linear)
        p.camera.x.setKey(time:0.5,value:102)
        p.camera.y.setKey(time:0,value:64,easing:.linear)
        p.camera.y.setKey(time:0.5,value:61)
        p.camera.zoom.setKey(time:0,value:1,easing:.linear)
        p.camera.zoom.setKey(time:0.5,value:1.08)
        if pinhole {
            for (channel,value) in [(Camera3DEdit.Channel.yaw,8.0),(.orbitYaw,12.0),(.pitch,-5.0),(.roll,7.0)] {
                try Camera3DEdit.key(channel,0).apply(to:&p,at:0)
                try Camera3DEdit.key(channel,value).apply(to:&p,at:0.5)
                try Camera3DEdit.easing(channel,.linear).apply(to:&p,at:0)
            }
        }
        func box(_ name:String,_ i:Int,_ z:Double,_ box:Rect,_ alpha:Double,
                 _ color:String = "#00AAFF",visible:Bool = true) -> Layer {
            let art = VectorArt(shapes:[VectorShape(fillHex:color,commands:Shapes.rect(box))])
            var l = Layer(name:name,kind:.vector,order:i,visible:visible,art:art,bounds:box)
            l.anim.opacity.setKey(time:0,value:alpha)
            l.planeDistance = z
            return l
        }
        let raw = box("普通深度蒙版",0,9,.init(minX:61,minY:24,maxX:154,maxY:105),1,visible:false)
        let n = box("近景轮廓",1,6,.init(minX:62,minY:38,maxX:102,maxY:78),0.6)
        let f = box("远景轮廓",2,18,.init(minX:96,minY:47,maxX:163,maxY:103),0.4)
        let whole = Rect(minX:-180,minY:-160,maxX:372,maxY:288)
        let middle = box("第二组接收层",3,12,whole,0.9)
        let cover = box("前台接收层",19,8,whole,0.75,"#FF0000")
        p.layers = [raw,n,f,middle,cover]
        let a = try GroupCompositeEdit.create(name:"两层深度组成的 A",members:[n.id,f.id],in:&p)
        let b = try GroupCompositeEdit.create(name:"引用 A 的 B",members:[a,middle.id],in:&p)
        MultiplaneEdit.place(a,16).apply(to:&p,at:0)
        MultiplaneEdit.place(b,10).apply(to:&p,at:0)
        try GroupCompositeEdit.apply(target:a,isolate:true,blend:.normal,opacity:0.5,at:0,in:&p)
        try GroupCompositeEdit.apply(target:b,isolate:true,blend:.normal,opacity:0.8,at:0,in:&p)
        try MaskStackEdit.apply(.set(target:a,entries:[.init(source:raw.id,opacity:0.8)]),in:&p)
        try GroupCompositeEdit.routeMask(target:b,policy:MemberMask(seed:.hide,
            rules:[.init(child:a,role:.compositeAddHidden)]),in:&p)
        p.layers[p.layerIndex(a)!].visible = false
        p.layers[p.layerIndex(b)!].visible = false
        try MaskStackEdit.apply(.set(target:cover.id,entries:[.init(source:b,opacity:0.9,composited:true)]),in:&p)
        return Scene(project:p,a:a,b:b,near:n.id,far:f.id,raw:raw.id,middle:middle.id,cover:cover.id)
    }

    /// Separate geometric oracle: walk backwards from a pixel through the
    /// outer zoom, then each physical source/receiver plane. This does not
    /// use a group's ordering distance, pivot box or input layer mask.
    static func expected(_ s:Scene,pose:Pose,x:Int,y:Int,inverted:Bool) -> Double? {
        let pixel = Vec2(Double(x)+0.5,Double(y)+0.5)
        let raster = Vec2(Double(width)/2,Double(height)/2)
        let point = pose.camera.center + (pixel-raster)/pose.camera.zoom
        func contains(_ id:UUID) -> Bool? {
            guard let l = pose.layerAt(id), let transform = pose.layerTransform[id] else { return nil }
            let q:Vec2
            if let pin = pose.depthPlanes?[id]?.pinhole {
                guard let unprojected = pin.unproject(point) else { return false }
                q = unprojected
            } else { q = point }
            let v = transform.inverted.apply(q), b = l.bounds
            let edge = min(abs(v.x-b.minX),abs(v.x-b.maxX),abs(v.y-b.minY),abs(v.y-b.maxY))
            if edge < 2 { return nil } // away from raster/filter fringes
            return b.contains(v)
        }
        guard let near = contains(s.near), let far = contains(s.far), let raw = contains(s.raw),
              let middle = contains(s.middle), let cover = contains(s.cover) else { return nil }
        let source = 1 - (near ? 0.4 : 1)*(far ? 0.6 : 1)
        let composed = source*0.5*(raw ? 0.8 : 0)*(middle ? 0.9 : 0)*0.8
        return (cover ? 0.75 : 0)*0.9*(inverted ? 1-composed : composed)
    }
}

#if !ANIMUSE_PROJECTED_MATTE_HOST
final class ProjectedMatteAcceptanceTests:XCTestCase {
    func testSharpNestedProjectedAlphaInMetalAndReview() async throws {
        let renderer = try XCTUnwrap(Renderer.make())
        for pinhole in [false,true] {
            var scene = try ProjectedMatteFixture.make(pinhole:pinhole)
            for inverted in [false,true] {
                try MaskStackEdit.apply(.set(target:scene.cover,entries:[
                    .init(source:scene.b,inverted:inverted,opacity:0.9,composited:true)
                ]),in:&scene.project)
                scene.project = try ProjectFile.decode(JSONEncoder().encode(scene.project))
                let plan = try CompositeMaskGraph.plan(scene.project)
                XCTAssertTrue(plan.usesProjectedMattes)
                XCTAssertEqual(plan.order,[scene.a,scene.b])
                let image = await ReviewPainter().image(scene.project,at:0.5)
                XCTAssertNotNil(image,"review must keep hidden source plates and true lens")
                renderer.prepare(project:scene.project,streamingShotAssets:true)
                let w = ProjectedMatteFixture.width, h = ProjectedMatteFixture.height
                var baseline:[UInt8]?
                for f in [0,6,12,0] {
                    let t = scene.project.frameClock.seconds(f)
                    let pose = Pose(project:scene.project,time:t)
                    let rgba = try XCTUnwrap(renderer.renderBGRA(project:scene.project,time:t,width:w,height:h))
                    XCTAssertEqual(pose.depthPlanes?.frame != nil,pinhole)
                    if let baseline {
                        if f == 0 { XCTAssertEqual(baseline,rgba,"reverse seek rebuilds both projected mattes") }
                        if f == 12 { XCTAssertNotEqual(baseline,rgba,"lens/zoom changes screen alpha") }
                    } else { baseline = rgba }
                    var samples = 0, composed = 0
                    for y in stride(from:4,to:h,by:4) {
                        for x in stride(from:4,to:w,by:4) {
                            guard let oracle = ProjectedMatteFixture.expected(scene,pose:pose,x:x,y:y,inverted:inverted) else { continue }
                            let i = 4*(w*y+x), alpha = oracle*255
                            XCTAssertEqual(rgba[i],0); XCTAssertEqual(rgba[i+1],0)
                            XCTAssertEqual(Double(rgba[i+2]),alpha,accuracy:4,"f\(f): \(x),\(y)")
                            XCTAssertEqual(Double(rgba[i+3]),alpha,accuracy:4,"f\(f): \(x),\(y)")
                            samples += 1
                            if oracle > 0.005 && oracle < 0.66 { composed += 1 }
                        }
                    }
                    XCTAssertGreaterThan(samples,900)
                    XCTAssertGreaterThan(composed,20)
                }
            }
        }
    }
}
#endif

enum GaussianMatteFixture {
    static let width = 192, height = 128
    static let center = Vec2(96,64)
    static let exterior = Rect(minX:-20,minY:25,maxX:-3,maxY:101)
    static let interior = Rect(minX:60,minY:31,maxX:81,maxY:85)
    static let alpha = 0.8*0.75*0.7*0.8*0.8*0.9
    struct Scene {
        let project, equivalent, clipped: Project
        let cover:UUID
    }

    static func make(pinhole:Bool) throws -> Scene {
        var p = Project(name:"锐利组合成蒙版再做高斯景深")
        p.canvasWidth = Double(width); p.canvasHeight = Double(height)
        p.fps = 24; p.duration = 1; p.transparentBackground = true
        p.camera.multiplane = MultiplaneCamera(aperture:24,perspective:0)
        p.camera.multiplane?.focus.setKey(time:0,value:16,easing:.linear)
        p.camera.multiplane?.focus.setKey(time:0.5,value:5)
        if pinhole { try Camera3DEdit.enable(true).apply(to:&p,at:0) }

        // A neutral pinhole lens covers a different world rectangle at each
        // depth. Back-project an authored screen rectangle independently of
        // Pose or Renderer to build the analytic equivalent recipient.
        func world(_ b:Rect, at z:Double) -> Rect {
            let k = pinhole ? z/10 : 1
            return Rect(minX:center.x+(b.minX-center.x)*k,minY:center.y+(b.minY-center.y)*k,
                        maxX:center.x+(b.maxX-center.x)*k,maxY:center.y+(b.maxY-center.y)*k)
        }
        func artLayer(_ name:String,_ boxes:[Rect],_ z:Double,_ order:Int,
                      alpha:Double,color:String) -> Layer {
            let art = VectorArt(shapes:boxes.map { b in
                VectorShape(fillHex:color,commands:Shapes.rect(world(b,at:z)))
            })
            var l = Layer(name:name,kind:.vector,order:order,art:art,bounds:art.bounds)
            l.planeDistance = z
            l.anim.opacity.setKey(time:0,value:alpha)
            return l
        }
        let first = artLayer("画面外的深度蒙版",[exterior],6,1,alpha:0.8,color:"#00FF00")
        let second = artLayer("画面内的深度蒙版",[interior],19,2,alpha:0.8,color:"#0000FF")
        let fillRect = Rect(minX:-400,minY:-400,maxX:592,maxY:528)
        let middle = artLayer("中间接收层",[fillRect],9,3,alpha:0.7,color:"#FFFFFF")
        let cover = artLayer("套上蒙版后模糊的红色底",[fillRect],16,8,alpha:0.8,color:"#FF0000")
        var equivalent = p, clipped = p
        equivalent.layers = [artLayer("解出的两块实际红版",[exterior,interior],16,8,alpha:alpha,color:"#FF0000")]
        clipped.layers = [artLayer("错误地裁掉画外蒙版",[interior],16,8,alpha:alpha,color:"#FF0000")]

        p.layers = [first,second,middle,cover]
        let one = try GroupCompositeEdit.create(name:"隐藏的锐利来源",members:[first.id,second.id],in:&p)
        try GroupCompositeEdit.apply(target:one,isolate:true,blend:.normal,opacity:0.75,at:0,in:&p)
        let two = try GroupCompositeEdit.create(name:"引用前组的锐利中间层",members:[one,middle.id],in:&p)
        try GroupCompositeEdit.apply(target:two,isolate:true,blend:.normal,opacity:0.8,at:0,in:&p)
        try GroupCompositeEdit.routeMask(target:two,policy:MemberMask(seed:.hide,
            rules:[.init(child:one,role:.compositeAddHidden)]),in:&p)
        p.layers[p.layerIndex(one)!].visible = false
        p.layers[p.layerIndex(two)!].visible = false
        try MaskStackEdit.apply(.set(target:cover.id,entries:[.init(source:two,opacity:0.9,composited:true)]),in:&p)
        return Scene(project:p,equivalent:equivalent,clipped:clipped,cover:cover.id)
    }
}

#if !ANIMUSE_PROJECTED_MATTE_HOST
extension ProjectedMatteAcceptanceTests {
    func testPerEyeGaussianMatteRetainsExteriorAndFocusInMetal() throws {
        let w = GaussianMatteFixture.width, h = GaussianMatteFixture.height
        let renderer = try XCTUnwrap(Renderer.make())
        for pinhole in [false,true] {
            var master = try GaussianMatteFixture.make(pinhole:pinhole).project
            try StereoEdit.set(baselineMM:380,convergenceM:9,layout:.pair,swapEyes:false).apply(to:&master)
            let reopened = try ProjectFile.decode(JSONEncoder().encode(master))
            XCTAssertEqual(reopened,master)
            renderer.prepare(project:reopened,streamingShotAssets:true)
            var original:[UInt8]?
            for frame in [0,12,6,0] {
                let time = reopened.frameClock.seconds(frame)
                func read(_ side:StereoEye) throws -> [UInt8] {
                    let eye = try reopened.stereoView(side)
                    let pixels = try renderer.renderStereoBGRA(project:eye,time:time,width:w,height:h)
                    XCTAssertEqual(pixels.count,4*w*h)
                    return pixels
                }
                let left = try read(.left), right = try read(.right)
                XCTAssertEqual(try read(.left),left,"opposite-eye atlas was not cleared")
                let exterior = 4*(64*w+1)+3
                if frame == 0 {
                    if let original { XCTAssertEqual(original,left,"focus seek retained an old atlas") }
                    original = left
                    XCTAssertEqual(left[exterior],0); XCTAssertEqual(right[exterior],0)
                    XCTAssertGreaterThan(Int(left[4*(64*w+59)+3])-Int(right[4*(64*w+59)+3]),30)
                    continue
                }
                // For these neutral sheets the center-eye silhouette is
                // precisely known; each source's own depth sets its shift.
                let focus = 16 - 11*Double(frame)/12
                let sigma = 24 * abs(10.0/16 - 10/focus)
                for (side,pixels) in [(StereoEye.left,left),(.right,right)] {
                    func volume(_ low:Double,_ high:Double,_ p:Double) -> Double {
                        let d = sqrt(2.0)*sigma
                        return (erf((high-p)/d) - erf((low-p)/d))/2
                    }
                    func alpha(_ x:Int,_ y:Int,_ z:Double,_ box:Rect) -> Double {
                        let shift = 96.0 * sqrt(3.0) * Double(side.rawValue) * 0.19 * (1/9.0 - 1/z)
                        let across = volume(box.minX,box.maxX,Double(x)+0.5-shift)
                        return across * volume(box.minY,box.maxY,Double(y)+0.5)
                    }
                    for y in stride(from:1,to:h,by:5) {
                        for x in stride(from:1,to:w,by:3) {
                            let a = alpha(x,y,6,GaussianMatteFixture.exterior)
                            let b = alpha(x,y,19,GaussianMatteFixture.interior)
                            let offset = 4*(y*w+x)
                            XCTAssertEqual(Double(pixels[offset+3]),255*GaussianMatteFixture.alpha*(a+b),accuracy:6)
                            XCTAssertEqual(Double(pixels[offset+2]),Double(pixels[offset+3]),accuracy:1)
                            XCTAssertEqual(pixels[offset],0); XCTAssertEqual(pixels[offset+1],0)
                        }
                    }
                    XCTAssertGreaterThan(pixels[exterior],5,"overscan must include artwork beyond the final crop")
                }
                if frame == 6 {
                    XCTAssertGreaterThan(Int(left[exterior])-Int(right[exterior]),3,"independent near-plane disparity")
                }
            }
        }
    }

    func testSharpMatteOverscanAffectsReceiverGaussianOnly() throws {
        let w = GaussianMatteFixture.width, h = GaussianMatteFixture.height
        for pinhole in [false,true] {
            let scene = try GaussianMatteFixture.make(pinhole:pinhole)
            let reopened = try ProjectFile.decode(JSONEncoder().encode(scene.project))
            XCTAssertTrue(try CompositeMaskGraph.plan(reopened).usesGaussianMatte)
            let actual = try XCTUnwrap(Renderer.make())
            let oracle = try XCTUnwrap(Renderer.make())
            let bad = try XCTUnwrap(Renderer.make())
            actual.prepare(project:reopened,streamingShotAssets:true)
            oracle.prepare(project:scene.equivalent)
            bad.prepare(project:scene.clipped)
            var original:[UInt8]?
            for f in [0,12,6,0] {
                let t = reopened.frameClock.seconds(f)
                let matte = try XCTUnwrap(actual.renderBGRA(project:reopened,time:t,width:w,height:h))
                let reference = try XCTUnwrap(oracle.renderBGRA(project:scene.equivalent,time:t,width:w,height:h))
                let noExterior = try XCTUnwrap(bad.renderBGRA(project:scene.clipped,time:t,width:w,height:h))
                var peak = 0
                for y in stride(from:1,to:h-1,by:2) {
                    for x in stride(from:1,to:w-1,by:2) {
                        let i = 4*(w*y+x)
                        peak = max(peak,abs(Int(matte[i+3])-Int(reference[i+3])))
                        XCTAssertEqual(matte[i],0); XCTAssertEqual(matte[i+1],0)
                        XCTAssertEqual(Double(matte[i+2]),Double(matte[i+3]),accuracy:1)
                    }
                }
                XCTAssertLessThanOrEqual(peak,4,"nested sharp alpha + physical Gaussian must match the authored equivalent")
                let spill = 4*(w*64+1)+3
                if f == 0 {
                    XCTAssertEqual(matte[spill],0,"the off-canvas source is absent until its recipient is blurred")
                    if let original { XCTAssertEqual(matte,original,"cache state cannot alter a reverse seek") }
                    else { original = matte }
                }
                if f == 12 {
                    XCTAssertGreaterThan(Int(matte[spill])-Int(noExterior[spill]),4,
                                         "padded alpha catches real Gaussian contribution from material outside the canvas")
                }
            }
        }
    }
}
#endif
