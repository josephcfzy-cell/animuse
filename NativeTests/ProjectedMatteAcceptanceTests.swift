import Foundation
#if !ANIMUSE_PROJECTED_MATTE_HOST && !ANIMUSE_CONTROLLER_HOST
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

#if !ANIMUSE_PROJECTED_MATTE_HOST && !ANIMUSE_CONTROLLER_HOST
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

#if !ANIMUSE_PROJECTED_MATTE_HOST && !ANIMUSE_CONTROLLER_HOST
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

/// Three timed receiver colors, two animated mask planes and an animated
/// camera/focus. At the hard cut all tracks jump; at 4.25 frames only the
/// receiver color changes, allowing independent linear-light color tests.
enum TemporalGaussianMatteFixture {
    static let width = GaussianMatteFixture.width, height = GaussianMatteFixture.height
    static let cut = 7
    static let moving = "画面外的深度蒙版"
    static let request = "摄影快门 360度 采样12 颗粒0 种子23 相位-0.375 三角；图层快门 " + moving + " 固定本帧"
    static let reference = FilmExposure(angle:360,samples:12,grain:0,seed:23,phase:-0.375,profile:.triangle)
    static let colorHex = ["#C04012","#164CCD","#F0A020"]

    static func make(pinhole:Bool) throws -> (project:Project,hold:UUID) {
        let setup = try GaussianMatteFixture.make(pinhole:pinhole)
        var p = setup.project
        let clock = p.frameClock
        p.markers = [.init(time:clock.seconds(cut),name:"切镜：第二机位")]
        func track(_ values:[Double]) -> Track {
            var result = Track()
            for (n,frame) in [0,6,cut,14].enumerated() {
                result.setKey(time:clock.seconds(frame),value:values[n],easing:n == 1 ? .segmentStep : .linear)
            }
            return result
        }
        p.camera.x = track([96,91.5,104,100])
        p.camera.y = Track(defaultValue:64)
        p.camera.zoom = track([1,1.08,0.96,1.05])
        p.camera.multiplane?.focus = track([7.5,10.5,5.5,11])
        let near = p.layers.firstIndex(where:{ $0.name == moving })!
        let far = p.layers.firstIndex(where:{ $0.name == "画面内的深度蒙版" })!
        let nearScale = pinhole ? 0.6 : 1
        let farScale = pinhole ? 1.9 : 1
        p.layers[near].anim.x = track([0,36,-14,12].map { $0*nearScale })
        p.layers[near].anim.opacity = track([0.8,0.61,0.74,0.88])
        p.layers[far].anim.x = track([0,66,-12,15].map { $0*farScale })
        let receiver = p.layerIndex(setup.cover)!
        let plate = p.layers[receiver]
        for c in colorHex.indices {
            var layer = plate
            if c > 0 { layer.id = UUID() }
            layer.order += c
            layer.name = "曝光接收层 " + String(c + 1)
            layer.art?.shapes[0].fillHex = colorHex[c]
            layer.anim.opacity = Track(defaultValue:c == 0 ? 0.8 : 0,isDiscrete:true)
            layer.anim.opacity.setKey(time:4.25/p.frameRate,value:c == 1 ? 0.8 : 0)
            layer.anim.opacity.setKey(time:clock.seconds(cut),value:c == 2 ? 0.8 : 0)
            if c == 0 { p.layers[receiver] = layer }
            else { p.layers.append(layer) }
        }
        return (p,p.layers[near].id)
    }

    /// Continuous reference, independent of Pose, mask atlas geometry and
    /// sampling functions. Scope: neutral focus-bearing pinhole or parallel,
    /// global shutter, this particular authored fixture.
    static func alpha(x:Int,y:Int,frame:Int,pinhole:Bool,held:Bool,
                      recipe:FilmExposure) -> Double {
        func value(_ n:Double,_ a:Double,_ b:Double,_ c:Double,_ d:Double) -> Double {
            if n < Double(cut) { return a+(b-a)*min(1,n/6) }
            return c+(d-c)*min(1,(n-Double(cut))/7)
        }
        var sum = 0.0
        let count = recipe.angle == 0 ? 1 : recipe.samples
        for i in 0..<count {
            let u = (Double(i)+0.5)/Double(count)
            let q:Double
            switch recipe.profile {
            case .triangle: q = u < 0.5 ? sqrt(u/2) : 1-sqrt((1-u)/2)
            case .sine: q = acos(1-2*u)/Double.pi
            case nil: q = u
            }
            let t = Double(frame) + (recipe.angle == 0 ? 0 : recipe.phase+(q-0.5)*recipe.angle/360)
            let n = frame < cut ? min(Double(cut).nextDown,max(0,t)) : max(Double(cut),t)
            let local = held ? Double(frame) : n
            let zoom = value(n,1,1.08,0.96,1.05), pan = value(n,96,91.5,104,100)-96
            let focus = value(n,7.5,10.5,5.5,11)
            let sigma = min(36,24*abs(10.0/16 - 10/focus))*zoom
            let den = sqrt(2.0)*sigma
            func area(_ a:Double,_ b:Double,_ at:Double) -> Double {
                (erf((b-at)/den)-erf((a-at)/den))*0.5
            }
            func coverage(_ rect:Rect,_ shift:Double,_ z:Double) -> Double {
                let move = shift - pan*(pinhole ? 10/z : 1)
                let left = 96 + (rect.minX+move-96)*zoom, right = 96 + (rect.maxX+move-96)*zoom
                let top = 64 + (rect.minY-64)*zoom, bottom = 64 + (rect.maxY-64)*zoom
                return area(left,right,Double(x)+0.5)*area(top,bottom,Double(y)+0.5)
            }
            let near = coverage(GaussianMatteFixture.exterior,value(local,0,36,-14,12),6)
            let far = coverage(GaussianMatteFixture.interior,value(n,0,66,-12,15),19)
            sum += (near*value(local,0.8,0.61,0.74,0.88)+far*0.8)*0.75*0.7*0.8*0.8*0.9
        }
        return 255*sum/Double(count)
    }
}

#if !ANIMUSE_PROJECTED_MATTE_HOST && !ANIMUSE_CONTROLLER_HOST
extension ProjectedMatteAcceptanceTests {
    func testMonoGaussianShutterRebuildsMatteAtEachRay() async throws {
        let w = TemporalGaussianMatteFixture.width, h = TemporalGaussianMatteFixture.height
        for pinhole in [false,true] {
            let scene = try TemporalGaussianMatteFixture.make(pinhole:pinhole)
            var p = scene.project
            let recipe = TemporalGaussianMatteFixture.reference
            try recipe.apply(to:&p)
            try FilmExposure.setHeld([scene.hold],in:&p)
            p = try ProjectFile.decode(JSONEncoder().encode(p))
            let worker = try XCTUnwrap(Renderer.make())
            worker.prepare(project:p,streamingShotAssets:true)
            var original:[UInt8]?
            for f in [0,7,4,10,0] {
                let bytes = try XCTUnwrap(worker.renderBGRA(project:p,time:p.frameClock.seconds(f),width:w,height:h))
                if f == 0 {
                    if let original { XCTAssertEqual(original,bytes,"reverse seek reused a stale matte") }
                    original = bytes
                }
                for y in stride(from:3,to:h,by:5) {
                    for x in stride(from:1,to:w,by:4) {
                        let expected = TemporalGaussianMatteFixture.alpha(x:x,y:y,frame:f,pinhole:pinhole,held:true,recipe:recipe)
                        XCTAssertEqual(Double(bytes[4*(y*w+x)+3]),expected,accuracy:6,"ray-integrated alpha f\(f) \(x),\(y)")
                    }
                }
                if f == 0 { XCTAssertGreaterThan(bytes[4*(64*w+1)+3],7,"off-canvas alpha survives temporal integration") }
            }
            let t = p.frameClock.seconds(4)
            var instant = p; instant.camera.exposure = nil
            let crisp = try XCTUnwrap(worker.renderBGRA(project:instant,time:t,width:w,height:h))
            let exposed = try XCTUnwrap(worker.renderBGRA(project:p,time:t,width:w,height:h))
            XCTAssertNotEqual(crisp,exposed)
            let preview = await ReviewPainter().image(p,at:t)
            XCTAssertNotNil(preview,"the native review path can sample the authored recipe")
        }
    }
}
#endif

enum StereoTemporalMatteFixture {
    static let baseline = 380.0, convergence = 9.0
    static let request = "立体相机 基线380 会聚9 独立 正常；" + TemporalGaussianMatteFixture.request
    static let cameraJSON = #"{"preset":"stereo_set","target":"camera","from":380,"to":9,"shape":"pair","hint":"normal"}"#
    static let shutterJSON = #"{"preset":"shutter_set","target":"camera","rotate":360,"from":12,"value":0,"to":23,"x":-0.375,"hint":"triangle"}"#
    static let holdJSON = #"{"preset":"shutter_set","target":"画面外的深度蒙版","shape":"layer","value":0}"#

    static func make(pinhole:Bool,oblique:Bool = false) throws -> (Project,UUID) {
        let fixture = try TemporalGaussianMatteFixture.make(pinhole:pinhole || oblique)
        var p = fixture.project
        if oblique { p.camera.multiplane?.camera3D?.yaw.defaultValue = -6 }
        return (p,fixture.hold)
    }

    static func author(pinhole:Bool,oblique:Bool = false) throws -> Project {
        var (p,hold) = try make(pinhole:pinhole,oblique:oblique)
        try StereoEdit.set(baselineMM:baseline,convergenceM:convergence,layout:.pair,swapEyes:false).apply(to:&p)
        try TemporalGaussianMatteFixture.reference.apply(to:&p)
        try FilmExposure.setHeld([hold],in:&p)
        return p
    }
}

#if !ANIMUSE_PROJECTED_MATTE_HOST && !ANIMUSE_CONTROLLER_HOST
extension ProjectedMatteAcceptanceTests {
    func testStereoGaussianMatteShutterKeepsIndependentEyeAndTime() throws {
        let w = GaussianMatteFixture.width,h = GaussianMatteFixture.height
        for pinhole in [false,true] {
            let p = try StereoTemporalMatteFixture.author(pinhole:pinhole,oblique:pinhole)
            let renderer = try XCTUnwrap(Renderer.make())
            renderer.prepare(project:p,streamingShotAssets:true)
            let reopened = try ProjectFile.decode(JSONEncoder().encode(p))
            let left = try reopened.stereoView(.left), right = try reopened.stereoView(.right)
            for frame in [0,4,7,10,0] {
                let time = p.frameClock.seconds(frame)
                let a = try renderer.renderStereoBGRA(project:left,time:time,width:w,height:h)
                let b = try renderer.renderStereoBGRA(project:right,time:time,width:w,height:h)
                XCTAssertNotEqual(a,b,"an eye must not reuse the other eye's temporally accumulated atlas")
                XCTAssertEqual(try renderer.renderStereoBGRA(project:left,time:time,width:w,height:h),a)
                if frame == 0 {
                    XCTAssertGreaterThan(a[4*(64*w+1)+3],8,"subframe Gaussian preserves near-crop contribution")
                }
                if frame == TemporalGaussianMatteFixture.cut {
                    var instant = left; instant.camera.exposure = nil
                    XCTAssertEqual(try renderer.renderStereoBGRA(project:instant,time:time,width:w,height:h),a,
                                   "negative-phase shutter fully held at a hard cut cannot flash the previous eye/frame")
                }
                if frame == 4 {
                    var instant = left; instant.camera.exposure = nil
                    XCTAssertNotEqual(try renderer.renderStereoBGRA(project:instant,time:time,width:w,height:h),a)
                }
            }
        }
    }
}
#endif

/// Optical calibration: a stationary 16 m receiver and fixed 8 m focus.
/// Every change in projected Gaussian support must come from the dial, not
/// a copied gain, a focus track, zoom, or a moving silhouette.
enum DialMatteFixture {
    static let request = "智能骨通道 相机 驱动 光斑 角度60 虚化强度 增量24 线性；智能骨转盘 光斑 0.5秒 角度60 线性"

    static func base(pinhole:Bool) throws -> Project {
        var p = try GaussianMatteFixture.make(pinhole:pinhole).project
        p.camera.multiplane?.aperture = 0
        p.camera.multiplane?.focus = Track(defaultValue:8)
        p.bones = [Bone(name:"光斑",head:Vec2(38,87)),Bone(name:"不相关",head:Vec2(83,74))]
        try StereoEdit.set(baselineMM:380,convergenceM:9,layout:.pair,swapEyes:false).apply(to:&p)
        return p
    }

    /// Direct document fixture kept independent of the two Agent actions.
    static func project(pinhole:Bool, closing:Bool = false) throws -> Project {
        var p = try base(pinhole:pinhole)
        p.camera.multiplane?.aperture = closing ? 24 : 0
        p.camera.smartChannels = [SmartChannelTrack(driver:p.bones[0].id,property:.cameraBlur,
            stops:[SmartChannelStop(angle:60,delta:closing ? -24 : 24,easing:.linear)])]
        p.bones[0].anim.rotation.keys = [Keyframe(time:0,value:0,easing:.linear),
                                         Keyframe(time:0.5,value:60,easing:.linear)]
        return p
    }
}

#if !ANIMUSE_PROJECTED_MATTE_HOST && !ANIMUSE_CONTROLLER_HOST
extension ProjectedMatteAcceptanceTests {
    func testSmartBlurMatteReallocatesOnZeroCrossingInMetal() throws {
        let w = GaussianMatteFixture.width, h = GaussianMatteFixture.height
        let dial = try XCTUnwrap(Renderer.make()), fixed = try XCTUnwrap(Renderer.make())
        for pinhole in [false,true] {
            for closing in [false,true] {
                let source = try DialMatteFixture.project(pinhole:pinhole,closing:closing)
                let master = try ProjectFile.decode(JSONEncoder().encode(source))
                dial.prepare(project:master,streamingShotAssets:true)
                for frame in [0,12,3,9,0] {
                    let t = master.frameClock.seconds(frame)
                    var reference = master
                    reference.camera.smartChannels = nil
                    let gain = Double(closing ? 12-frame : frame)*2
                    reference.camera.multiplane?.aperture = gain
                    fixed.prepare(project:reference,streamingShotAssets:true)
                    for side in [StereoEye.left,.right] {
                        let actual = try dial.renderStereoBGRA(project:master.stereoView(side),time:t,width:w,height:h)
                        let expected = try fixed.renderStereoBGRA(project:reference.stereoView(side),time:t,width:w,height:h)
                        XCTAssertEqual(actual,expected,"the dial must match a fresh static lens at this same eye")
                        let spill = actual[4*(64*w+1)+3]
                        if gain == 0 { XCTAssertEqual(spill,0) }
                        if gain == 24 { XCTAssertGreaterThan(spill,6) }
                    }
                }
            }
        }
    }
}
#endif

enum ProjectedPupilFixture {
    static let width = 128, height = 112
    static let referenceDepths = [2.5,8.0,14.0]
    static let rectangles = [
        Rect(minX:12,minY:14,maxX:78,maxY:90),
        Rect(minX:46,minY:36,maxX:118,maxY:108),
        Rect(minX:20,minY:11,maxX:91,maxY:98)
    ]
    static let alpha = 0.8 * 0.7 * 0.9 * 0.85
    static let goal = "有限光圈景深 焦距200mm 光圈1.3 感光面16mm 叶片3 角度27 宽高比1.65"

    static func base(pinhole:Bool) throws -> Project {
        var p = Project(name:"逐光圈组合成测试")
        p.canvasWidth = Double(width); p.canvasHeight = Double(height)
        p.transparentBackground = true; p.duration = 3.0/24; p.fps = 24
        p.camera.multiplane = MultiplaneCamera(aperture:0,perspective:0,focus:Track(defaultValue:5))
        if pinhole { p.camera.multiplane?.camera3D = Camera3D() }
        let center = Vec2(Double(width)/2,Double(height)/2)
        let labels = ["近处叶片","中间镂窗","远处红幕"]
        p.layers = rectangles.enumerated().map { i,rect in
            let z = referenceDepths[i]
            let f = pinhole ? z/10 : 1
            let lo = (Vec2(rect.minX,rect.minY)-center)*f+center
            let hi = (Vec2(rect.maxX,rect.maxY)-center)*f+center
            let box = Rect(minX:lo.x,minY:lo.y,maxX:hi.x,maxY:hi.y)
            let art = VectorArt(shapes:[VectorShape(fillHex:i == 2 ? "#FF0000" : "#FFFFFF",commands:Shapes.rect(box))])
            var l = Layer(name:labels[i],kind:.vector,order:i*2,art:art,bounds:art.bounds)
            l.planeDistance = z
            return l
        }
        let near = p.layers[0].id, middle = p.layers[1].id, receiver = p.layers[2].id
        var invisible = p.layers[0]; invisible.id = UUID(); invisible.name = "透明遮罩层"
        invisible.order = 1; invisible.anim.opacity.setKey(time:0,value:0,easing:.linear)
        p.layers.append(invisible)
        let a = try GroupCompositeEdit.create(name:"隐藏叶组",members:[near,invisible.id],in:&p)
        try GroupCompositeEdit.apply(target:a,isolate:true,blend:.normal,opacity:0.8,at:0,in:&p)
        let b = try GroupCompositeEdit.create(name:"两级窗蒙版",members:[a,middle],in:&p)
        try GroupCompositeEdit.apply(target:b,isolate:true,blend:.normal,opacity:0.7,at:0,in:&p)
        try GroupCompositeEdit.routeMask(target:b,policy:MemberMask(seed:.hide,
            rules:[.init(child:a,role:.compositeAddHidden)]),in:&p)
        p.layers[p.layerIndex(a)!].visible = false; p.layers[p.layerIndex(b)!].visible = false
        p.layers[p.layerIndex(receiver)!].anim.opacity.setKey(time:0,value:0.85,easing:.linear)
        try MaskStackEdit.apply(.set(target:receiver,entries:[.init(source:b,opacity:0.9,composited:true)]),in:&p)
        try StereoEdit.set(baselineMM:380,convergenceM:7,layout:.pair,swapEyes:false).apply(to:&p)
        return p
    }

    static func master(pinhole:Bool,blades:Int) throws -> Project {
        var p = try base(pinhole:pinhole)
        try PhotographicDepthEdit.setLens(focal:200,aperture:1.3,sensor:16,
            iris:CineIris(blades:blades,angle:27,squeeze:1.65),in:&p)
        try PhotographicDepthEdit.apply(.apertureKey(time:0,fNumber:1.3,ease:.linear),in:&p)
        try PhotographicDepthEdit.apply(.apertureKey(time:2.0/24,fNumber:8,ease:.linear),in:&p)
        return p
    }
}

#if !ANIMUSE_PROJECTED_MATTE_HOST && !ANIMUSE_CONTROLLER_HOST
extension ProjectedMatteAcceptanceTests {
    func testFinitePupilReprojectsEachDeepMatteInMetal() throws {
        let w = ProjectedPupilFixture.width, h = ProjectedPupilFixture.height
        let renderer = try XCTUnwrap(Renderer.make())
        for pinhole in [false,true] {
            let project = try ProjectedPupilFixture.master(pinhole:pinhole,blades:3)
            let master = try ProjectFile.decode(JSONEncoder().encode(project))
            XCTAssertEqual(master,project)
            renderer.prepare(project:master,streamingShotAssets:true)
            var first:[UInt8]?
            for n in [0,2,1,0] {
                let t = master.frameClock.seconds(n)
                let l = try renderer.renderStereoBGRA(project:master.stereoView(.left),time:t,width:w,height:h)
                let r = try renderer.renderStereoBGRA(project:master.stereoView(.right),time:t,width:w,height:h)
                XCTAssertEqual(l.count,w*h*4); XCTAssertEqual(r.count,l.count)
                XCTAssertNotEqual(l,r)
                if n == 0 {
                    if let first { XCTAssertEqual(first,l) }
                    first = l
                    let proxyTexture = try XCTUnwrap(renderer.renderOffscreen(
                        project:master.stereoView(.left),time:t,width:w,height:h))
                    let proxy = try XCTUnwrap(Renderer.readBytes(from:proxyTexture))
                    let difference = stride(from:3,to:l.count,by:4).map { abs(Int(l[$0])-Int(proxy[$0])) }.max() ?? 0
                    XCTAssertGreaterThan(difference,20,
                        "post-clip proxy cannot stand in for correlated finite-pupil rays")
                }
            }
        }
    }
}
#endif

enum PupilShutterFixture {
    static let cut = 2
    static func make(pinhole:Bool,rolling:Bool,hold:Bool) throws -> Project {
        var p = try ProjectedPupilFixture.master(pinhole:pinhole,blades:3)
        p.duration = 4.0/24
        let clock = p.frameClock
        p.markers = [.init(time:clock.seconds(cut),name:"切镜：瞳孔")]
        for (depth,name,speed) in [(2.5,"近处叶片",9.0),(8.0,"中间镂窗",-4.0)] {
            guard let i = p.layers.firstIndex(where:{ $0.name == name }) else { fatalError("incomplete calibration") }
            let unit = pinhole ? depth/10 : 1
            p.layers[i].anim.x.setKey(time:0,value:0,easing:.linear)
            p.layers[i].anim.x.setKey(time:clock.seconds(4),value:4*speed*unit,easing:.linear)
            if hold && name == "中间镂窗" { p.layers[i].holdLocalShutter = true }
        }
        try FilmExposure(angle:360,samples:4,grain:0,seed:23,phase:0.125,profile:.triangle,
                         readout:rolling ? -0.625 : nil).apply(to:&p)
        return p
    }
}

#if !ANIMUSE_PROJECTED_MATTE_HOST && !ANIMUSE_CONTROLLER_HOST
extension ProjectedMatteAcceptanceTests {
    func testStereoPupilShutterPreservesEyeCutAndEditedLocalClockInMetal() throws {
        let w = ProjectedPupilFixture.width, h = ProjectedPupilFixture.height
        let renderer = try XCTUnwrap(Renderer.make())
        let master = try PupilShutterFixture.make(pinhole:true,rolling:true,hold:true)
        let scene = try ProjectFile.decode(JSONEncoder().encode(master))
        renderer.prepare(project:scene,streamingShotAssets:true)
        let t = scene.frameClock.seconds(PupilShutterFixture.cut)
        let left = try scene.stereoView(.left)
        let right = try scene.stereoView(.right)
        let a = try renderer.renderStereoBGRA(project:left,time:t,width:w,height:h)
        let b = try renderer.renderStereoBGRA(project:right,time:t,width:w,height:h)
        let mono = try XCTUnwrap(renderer.renderBGRA(project:scene,time:t,width:w,height:h))
        XCTAssertEqual(a.count,w*h*4)
        XCTAssertNotEqual(a,b); XCTAssertNotEqual(a,mono)
        try XCTAssertEqual(a,renderer.renderStereoBGRA(project:left,time:t,width:w,height:h))
        var staticLens = left
        staticLens.camera.exposure = nil
        let sharpTime = try renderer.renderStereoBGRA(project:staticLens,time:t,width:w,height:h)
        let different = zip(a,sharpTime).map { abs(Int($0)-Int($1)) }.max() ?? 0
        XCTAssertGreaterThan(different,4)
    }
}
#endif

enum PupilOrderFixture {
    static let receiver = "混合遮挡"
    static let near = "朱红近稿"
    static let far = "钴蓝远稿"
    static let axis = [ -sqrt(26.0), 3.0 ]
    static let depth = [ 8.0, 9.0 ]
    static let orderCommand = "合成组 混合遮挡 按真实距离排序"

    static func make(pinhole:Bool,global:Bool,sort:Bool) throws -> Project {
        var p = try PupilShutterFixture.make(pinhole:pinhole,rolling:pinhole,hold:pinhole)
        let i = p.layers.firstIndex { $0.name == "远处红幕" }!
        let masks = p.layers[i].maskStencils
        let id = p.layers[i].id
        try MaskStackEdit.apply(.clear(target:id),in:&p)
        let center = Vec2(p.canvasWidth/2,p.canvasHeight/2)
        let units = 2*10.0*tan(Double.pi/6)/p.canvasWidth
        func makeArt(depth z:Double,color:String) -> VectorArt {
            // The colored windows cover the cropped viewport at every
            // calibrated ray. Origins are independent of paint bounds.
            let bound = Rect(center:center,size:Vec2(630,560)*(pinhole ? z/10 : 1))
            return VectorArt(shapes:[VectorShape(fillHex:color,commands:Shapes.rect(bound))])
        }
        let bold = makeArt(depth:depth[0],color:"#FF0000")
        p.layers[i].name = near
        p.layers[i].art = bold; p.layers[i].bounds = bold.bounds; p.layers[i].planeDistance = depth[0]
        p.layers[i].pivot = center+Vec2(axis[0]/units,0)
        p.layers[i].anim.opacity = Track(defaultValue:1)
        p.layers[i].anim.x.setKey(time:0,value:0,easing:.linear)
        p.layers[i].anim.x.setKey(time:p.frameClock.seconds(4),value:4.8,easing:.linear)
        let blue = makeArt(depth:depth[1],color:"#0000FF")
        var rear = Layer(name:far,kind:.vector,order:p.layers[i].order+1,art:blue,bounds:blue.bounds)
        rear.pivot = center+Vec2(axis[1]/units,0)
        rear.planeDistance = depth[1]
        p.layers.append(rear)
        let group = try GroupCompositeEdit.create(name:receiver,members:[id,rear.id],in:&p)
        try GroupCompositeEdit.apply(target:group,isolate:true,blend:.normal,opacity:0.85,at:0,in:&p)
        try MaskStackEdit.apply(.set(target:group,entries:masks),in:&p)
        if sort {
            if global { MultiplaneEdit.sortByDistance(true).apply(to:&p,at:0) }
            else { MultiplaneEdit.sortChildren(group,.distance).apply(to:&p,at:0) }
        }
        return p
    }
}

#if !ANIMUSE_PROJECTED_MATTE_HOST && !ANIMUSE_CONTROLLER_HOST
extension ProjectedMatteAcceptanceTests {
    func testPupilDistanceOrderRecomputesForEveryEyeInMetal() throws {
        let w = ProjectedPupilFixture.width, h = ProjectedPupilFixture.height
        let renderer = try XCTUnwrap(Renderer.make())
        let ordered = try PupilOrderFixture.make(pinhole:true,global:false,sort:true)
        let project = try ProjectFile.decode(JSONEncoder().encode(ordered))
        let depthOrder = try PupilOrderFixture.make(pinhole:true,global:false,sort:false)
        let instant = project.frameClock.seconds(1)
        renderer.prepare(project:project,streamingShotAssets:true)
        let l = try renderer.renderStereoBGRA(project:project.stereoView(.left),time:instant,width:w,height:h)
        let r = try renderer.renderStereoBGRA(project:project.stereoView(.right),time:instant,width:w,height:h)
        XCTAssertNotEqual(l,r)
        let mixed = stride(from:0,to:l.count,by:4).filter { l[$0] > 16 && l[$0+2] > 16 }
        XCTAssertGreaterThan(mixed.count,64,"different pupil positions put different sheets in front")
        renderer.prepare(project:depthOrder,streamingShotAssets:true)
        let control = try renderer.renderStereoBGRA(project:depthOrder.stereoView(.left),time:instant,width:w,height:h)
        let discrepancy = zip(l,control).map { abs(Int($0)-Int($1)) }.max() ?? 0
        XCTAssertGreaterThan(discrepancy,32,"centre/Z-ordered image is not a finite-pupil distance-sorted image")
    }
}
#endif

enum PupilGrowFixture {
    static let growTarget = "远处红幕"
    static let growSource = "两级窗蒙版"

    /// The offscreen branch has an edge at -1.15 canvas pixels. Two
    /// expansions must expose part of the very first column.
    static func make(_ name:String,expanded:Bool = true) throws -> Project {
        let pinhole = name != "parallel"
        let offscreen = name == "outside"
        var p = offscreen ? try ProjectedPupilFixture.master(pinhole:true,blades:3) :
            try PupilShutterFixture.make(pinhole:pinhole,rolling:pinhole,hold:pinhole)
        let center = Vec2(p.canvasWidth/2,p.canvasHeight/2)
        func art(_ name:String,_ z:Double,_ boxes:[Rect],_ color:String) {
            let i = p.layers.firstIndex { $0.name == name }!
            let k = pinhole ? z/10 : 1
            let payload = VectorArt(shapes:boxes.map { b in
                let world = Rect(center:center+(b.center-center)*k,size:b.size*k)
                return VectorShape(fillHex:color,commands:Shapes.rect(world))
            })
            p.layers[i].art = payload
            p.layers[i].bounds = payload.bounds
        }
        let exterior = Rect(minX:-19.8,minY:24.3,maxX:offscreen ? -1.15 : -2.1,maxY:97.8)
        let inner = Rect(minX:26.2,minY:17.3,maxX:76.1,maxY:86.7)
        art("近处叶片",2.5,offscreen ? [exterior] : [exterior,inner],"#FFFFFF")
        art("中间镂窗",8,[Rect(minX:-18,minY:26.5,maxX:52.3,maxY:99.8)],"#FFFFFF")
        art(growTarget,14,[Rect(minX:-32,minY:4.6,maxX:107.3,maxY:105.8)],"#FF0000")
        if offscreen {
            try StereoEdit.set(baselineMM:0,convergenceM:7,layout:.pair,swapEyes:false).apply(to:&p)
            p.camera.multiplane?.photoDefocus?.irisStops = nil
            try PhotographicDepthEdit.setLens(focal:18,aperture:22,sensor:70,
                iris:CineIris(blades:3,angle:27,squeeze:1.65),in:&p)
        }
        let b = p.layers.first { $0.name == growSource }!
        var policy = b.memberMask!
        policy.rules[0].expandPixel = expanded ? true : nil
        try GroupCompositeEdit.routeMask(target:b.id,policy:policy,in:&p)
        let r = p.layers.first { $0.name == growTarget }!
        var e = r.maskStencils[0]
        e.expandPixel = expanded ? true : nil
        e.inverted = name == "pinhole"
        if e.inverted { e.opacity = 0.8 }
        try MaskStackEdit.apply(.set(target:r.id,entries:[e]),in:&p)
        return p
    }
}

#if !ANIMUSE_PROJECTED_MATTE_HOST && !ANIMUSE_CONTROLLER_HOST
extension ProjectedMatteAcceptanceTests {
    func testPupilMaskExpansionSamplesOutsideCanvasInMetal() throws {
        let w = ProjectedPupilFixture.width, h = ProjectedPupilFixture.height
        let render = try XCTUnwrap(Renderer.make())
        let p = try PupilGrowFixture.make("outside")
        let sharp = try PupilGrowFixture.make("outside",expanded:false)
        render.prepare(project:p,streamingShotAssets:true)
        let l = try render.renderStereoBGRA(project:p.stereoView(.left),time:0,width:w,height:h)
        let r = try render.renderStereoBGRA(project:p.stereoView(.right),time:0,width:w,height:h)
        XCTAssertEqual(l,r,"zero eye baseline reveals the same offscreen margin")
        XCTAssertGreaterThan(l[(55*w)*4+3],75,"two-pixel dependency halo reaches into the delivered canvas")
        XCTAssertEqual(l[(55*w+2)*4+3],0)
        render.prepare(project:sharp,streamingShotAssets:true)
        let control = try render.renderStereoBGRA(project:sharp.stereoView(.left),time:0,width:w,height:h)
        XCTAssertEqual(control[(55*w)*4+3],0)
    }
}
#endif

/// Two detached groups and six independently projected ink stencils. The
/// companion bands deliberately cover disjoint parts of the receiver so a
/// lost second page, swapped rows or missing expansion has an observable cost.
enum PupilStackFixture {
    static let goal = "蒙版堆栈 远处红幕 两级窗蒙版,纸边,隐藏叶组,阴影,灯光,窗框,亮斑,折痕 添加:反相:0.8:组合成:外扩一像素 减去:正常:0.9:排除描边:外扩一像素 添加:正常:0.5:组合成 相交:反相:1 添加:正常:0.7 减去:正常:1 添加:正常:0.5 减去:正常:0.8:外扩一像素"
    static func base(pinhole:Bool) throws -> Project {
        var p = try PupilGrowFixture.make(pinhole ? "pinhole" : "parallel")
        let center = Vec2(p.canvasWidth/2,p.canvasHeight/2)
        let bands:[(String,Double,Double,Double)] = [
            ("纸边",4,14.25,34.75),("阴影",6,93.25,98.75),("灯光",7,7.25,17.75),
            ("窗框",9,73.25,79.75),("亮斑",11,48.25,56.75),("折痕",13,83.25,87.75)]
        for (label,z,l,r) in bands {
            let box = Rect(minX:l,minY:21.25,maxX:r,maxY:88.75)
            let k = pinhole ? z/10 : 1
            let path = Rect(center:center+(box.center-center)*k,size:box.size*k)
            let art = VectorArt(shapes:[VectorShape(fillHex:"#FFFFFF",commands:Shapes.rect(path))])
            var stencil = Layer(name:label,kind:.vector,order:100+p.layers.count,art:art,bounds:art.bounds)
            stencil.visible = false
            stencil.planeDistance = z
            p.layers.append(stencil)
        }
        return p
    }

    static func apply(to p:inout Project) throws {
        func id(_ name:String) -> UUID { p.layers.first { $0.name == name }!.id }
        let edges:[MaskStencil] = [
            .init(source:id(PupilGrowFixture.growSource),inverted:true,opacity:0.8,expandPixel:true,composited:true),
            .init(source:id("纸边"),operation:.subtract,opacity:0.9,excludeStrokes:true,expandPixel:true),
            .init(source:id("隐藏叶组"),opacity:0.5,composited:true),
            .init(source:id("阴影"),operation:.intersect,inverted:true),
            .init(source:id("灯光"),opacity:0.7),
            .init(source:id("窗框"),operation:.subtract),
            .init(source:id("亮斑"),opacity:0.5),
            .init(source:id("折痕"),operation:.subtract,opacity:0.8,expandPixel:true)]
        let receiver = id(PupilGrowFixture.growTarget)
        try MaskStackEdit.apply(.set(target:receiver,entries:edges),in:&p)
    }
}

#if !ANIMUSE_PROJECTED_MATTE_HOST && !ANIMUSE_CONTROLLER_HOST
extension ProjectedMatteAcceptanceTests {
    func testPupilMixedInkStackPreservesEyeAndBothPagesInMetal() throws {
        let renderer = try XCTUnwrap(Renderer.make())
        let w = ProjectedPupilFixture.width, h = ProjectedPupilFixture.height
        var p = try PupilStackFixture.base(pinhole:true)
        try PupilStackFixture.apply(to:&p)
        let master = try ProjectFile.decode(JSONEncoder().encode(p))
        let target = try XCTUnwrap(master.layers.first { $0.name == PupilGrowFixture.growTarget })
        func pixels(_ project:Project,_ side:StereoEye) throws -> [UInt8] {
            renderer.prepare(project:project,streamingShotAssets:true)
            return try renderer.renderStereoBGRA(project:project.stereoView(side),
                time:project.frameClock.seconds(2),width:w,height:h)
        }
        let left = try pixels(master,.left)
        let right = try pixels(master,.right)
        XCTAssertNotEqual(left,right)
        for i in [1,7] {
            var edited = master, rows = target.maskStencils
            rows[i].expandPixel = nil
            try MaskStackEdit.apply(.set(target:target.id,entries:rows),in:&edited)
            let other = try pixels(edited,.left)
            let error = stride(from:3,to:left.count,by:4).map { abs(Int(left[$0])-Int(other[$0])) }.max() ?? 0
            XCTAssertGreaterThan(error,12,"both raw vector halos must affect the receiver")
        }
        let restored = try pixels(master,.left)
        XCTAssertEqual(restored,left,"switching eyes or dropping a row's halo must not poison later frames")
    }
}
#endif

enum PupilRoutedInkFixture {
    static let group = "两级窗蒙版", ink = "窗内墨线", recipient = "中间镂窗"
    static let goal = "联动组蒙版 两级窗蒙版 外扩一像素 窗内墨线"
    static let restore = "联动组蒙版 两级窗蒙版 取消外扩 窗内墨线"

    static func make(pinhole:Bool) throws -> Project {
        var p = try PupilGrowFixture.make(pinhole ? "pinhole" : "parallel")
        let center = Vec2(p.canvasWidth/2,p.canvasHeight/2), z = 6.5
        let box = Rect(minX:31.3,minY:29.25,maxX:38.7,maxY:84.75), k = pinhole ? z/10 : 1
        let path = Rect(center:center+(box.center-center)*k,size:box.size*k)
        let art = VectorArt(shapes:[VectorShape(fillHex:"#000000",strokeHex:"#000000",strokeWidth:3,
                                                 commands:Shapes.rect(path))])
        let outer = p.layers.firstIndex { $0.name == group }!, dst = p.layers.firstIndex { $0.name == recipient }!
        let middle = p.layers[dst].order
        // Allocate a distinct authored slot immediately before the only
        // recipient, leaving the existing near-group reset earlier.
        p.layers = p.layers.map { row in var r = row; if r.order >= middle { r.order += 1 }; return r }
        var source = Layer(name:ink,kind:.vector,parentID:p.layers[outer].id,order:middle,art:art,bounds:art.bounds)
        source.planeDistance = z
        source.anim.opacity.setKey(time:0,value:0.82,easing:.linear)
        p.layers[outer].childIDs.insert(source.id,at:1)
        p.layers.append(source)
        var policy = p.layers[outer].memberMask!
        policy.rules.append(.init(child:source.id,role:.subtract,excludeStrokes:true))
        try GroupCompositeEdit.routeMask(target:p.layers[outer].id,policy:policy,in:&p)
        return p
    }

    static func toggle(_ p:inout Project,on:Bool) throws {
        let row = p.layers.first { $0.name == group }!
        var policy = row.memberMask!
        let id = p.layers.first { $0.name == ink }!.id
        let i = policy.rules.firstIndex { $0.child == id }!
        policy.rules[i].expandPixel = on ? true : nil
        try GroupCompositeEdit.routeMask(target:row.id,policy:policy,in:&p)
    }
}


enum PupilPNGFixture {
    static let name = "磨砂胶片"
    static let goal = "蒙版堆栈 远处红幕 两级窗蒙版,磨砂胶片 添加:正常:0.9:组合成:外扩一像素 减去:正常:0.75:外扩一像素"
    static let pigment = "iVBORw0KGgoAAAANSUhEUgAAADAAAAAoCAYAAAC4h3lxAAAAsklEQVR4nO2YsQ7CIBRFwXTEb2CQvaubP2Sc7Rdod3/Iras7Q/kHd1ybNBDIq7mhuWcjLzfhhMdydYxGtcwBfQEpzQt0knBw14skb/3rLckrtYMXaF5gtUJafz/l8Wd2Op/ut+obVSL6AyVY/zinp7lZiuO4PDW/QhRAQwE0FEBDATQUQEMBNBRAQwE0FEBDATQUQEMBNKtmLkbTl4al7fQW/L1aDG6YUjPW64oCeCiA5ge5aBYq/H3JIgAAAABJRU5ErkJggg=="
    static let swapped = "iVBORw0KGgoAAAANSUhEUgAAADAAAAAoCAYAAAC4h3lxAAAAsklEQVR4nO2YMQ6DMBAEz1FK/uAU9Gnp+FBEnbwA6POhdLT0UPgNpjdtJGRkdEErRzuddVrJI5+bNSJecuaCvoCW7AWumrCd3rUm78rHR5MX+YMXyF5gs0IhFGN6/Lk7vc1dc/hGB1H9gRRc+ari071ZDN9/n7JfIQqgoQAaCqChABoKoKEAGgqgoQAaCqChABoKoKEAmk0zZ8xyTw1r2+lfcHq1aKd2iM1YrwsF8FAAzQpsjRXl56KbxQAAAABJRU5ErkJggg=="

    static func base(swapped:Bool = false,pinhole:Bool = false) throws -> Project {
        var p = try PupilGrowFixture.make(pinhole ? "pinhole" : "parallel")
        let asset = Asset(name:name,pngBase64:swapped ? Self.swapped : pigment)
        p.assets.append(asset)
        var plate = Layer(name:name,kind:.image,order:p.maxOrder+1,assetID:asset.id,
                          bounds:Rect(minX:19,minY:28,maxX:67,maxY:68))
        plate.visible = false; plate.planeDistance = 6.7
        plate.anim.opacity.setKey(time:0,value:0.83,easing:.linear)
        p.layers.append(plate)
        return p
    }

    static func apply(to p:inout Project) throws {
        let receiver = p.layers.first { $0.name == PupilGrowFixture.growTarget }!
        let plate = p.layers.first { $0.name == name }!
        let group = receiver.maskStencils[0].source
        try MaskStackEdit.apply(.set(target:receiver.id,entries:[
            .init(source:group,opacity:0.9,expandPixel:true,composited:true),
            .init(source:plate.id,operation:.subtract,opacity:0.75,expandPixel:true)]),in:&p)
    }
}

enum MatteRevisionFixture {
    static let target = PupilGrowFixture.growTarget
    static let strength = "蒙版权重 远处红幕 折痕 0.24"
    static let order = "蒙版顺序 远处红幕 窗框 移到 隐藏叶组 之前"
    static let wireStrength = #"{"preset":"mask_stack","target":"远处红幕","switchTo":"折痕","shape":"strength","opacity":0.24}"#
    static let wireOrder = #"{"preset":"mask_stack","target":"远处红幕","switchTo":"窗框","shape":"before","text":"隐藏叶组"}"#

    static func base(pinhole:Bool = true) throws -> Project {
        var p = try PupilStackFixture.base(pinhole:pinhole)
        try PupilStackFixture.apply(to:&p)
        return p
    }

    /// Independent authored reference, not a call to revise() or the Agent.
    static func expected(_ input:Project,sequence:Bool) -> Project {
        var p = input
        let receiver = p.layers.firstIndex { $0.name == target }!
        var rows = p.layers[receiver].maskStencils
        precondition(rows.count == 8)
        if sequence {
            let frame = rows.remove(at:5)
            rows.insert(frame,at:2)
        } else { rows[7].opacity = 0.24 }
        p.layers[receiver].installMaskStack(rows)
        return p
    }
}

enum PupilPlateRegistrationFixture {
    static let target = PupilGrowFixture.growTarget
    static let source = PupilPNGFixture.name
    static let variants:[(String,Int,Bool,Bool)] = [
        ("base",0,false,false),("three-quarter",270,false,false),
        ("mirror",0,true,false),("mirror-three-quarter",270,true,false),
        ("vertical",0,false,true),("vertical-three-quarter",270,false,true),
        ("both",0,true,true),("both-three-quarter",270,true,true),
        ("quarter",90,false,false),("half",180,false,false),
        ("mirror-quarter",90,true,false),("mirror-half",180,true,false),
        ("vertical-quarter",90,false,true),("vertical-half",180,false,true),
        ("both-quarter",90,true,true),("both-half",180,true,true),
        ("diagonal",45,false,false),("oblique",37,true,false),
        ("fine",359,false,true),("both-oblique",131,true,true)
    ]
    static func hint(mirror:Bool,mirrorY:Bool) -> String {
        mirrorY ? (mirror ? "both" : "vertical") : (mirror ? "mirror" : "normal")
    }
    static func command(angle:Int,mirror:Bool,mirrorY:Bool = false) -> String {
        let mode = mirrorY ? (mirror ? "双轴镜像" : "垂直镜像") : (mirror ? "镜像" : "正常")
        return "蒙版胶片 \(target) \(source) 旋转\(angle)度 \(mode)"
    }

    static func wire(angle:Int,mirror:Bool,mirrorY:Bool = false) -> String {
        let mode = hint(mirror:mirror,mirrorY:mirrorY)
        return #"{"preset":"mask_stack","target":"\#(target)","switchTo":"\#(source)","shape":"plate","rotate":\#(angle),"hint":"\#(mode)"}"#
    }

    static func base() throws -> Project {
        var p = try PupilPNGFixture.base()
        try PupilPNGFixture.apply(to:&p)
        let i = p.layers.firstIndex { $0.name == source }!
        p.layers[i].pivot = Vec2(43,48)
        p.layers[i].anim.x.setKey(time:0,value:0,easing:.linear)
        p.layers[i].anim.x.setKey(time:4.0/24,value:8,easing:.linear)
        p.layers[i].anim.y.setKey(time:0,value:0,easing:.linear)
        p.layers[i].anim.y.setKey(time:4.0/24,value:-4,easing:.linear)
        return p
    }

    /// Independent authored result, no chat/controller calls and no new
    /// bitmap. Geometry has an asymmetric 48×40 source and a stable pivot.
    static func expected(_ original:Project,angle:Int,mirror:Bool,mirrorY:Bool = false) -> Project {
        var next = original
        let i = next.layers.firstIndex { $0.name == source }!
        next.layers[i].anim.rotation = Track(defaultValue:Double(angle))
        next.layers[i].anim.scaleX = Track(defaultValue:mirror ? -1 : 1)
        next.layers[i].anim.scaleY = Track(defaultValue:mirrorY ? -1 : 1)
        return next
    }
}

enum PupilPlateOffsetFixture {
    static let variants:[(String,Int,Bool,Bool,Vec2)] = [
        ("offset-flat",0,false,false,Vec2(0.5,-0.75)),
        ("offset-mirror",90,true,false,Vec2(-1.25,0.75)),
        ("offset-both",270,true,true,Vec2(0.75,1.25)),
        ("offset-oblique",37,true,false,Vec2(-0.75,1.5))
    ]
    static func command(_ delta:Vec2) -> String {
        "蒙版胶片偏移 \(PupilPlateRegistrationFixture.target) \(PupilPlateRegistrationFixture.source) X \(delta.x) Y \(delta.y)"
    }
    static func wire(_ delta:Vec2) -> String {
        #"{"preset":"mask_stack","target":"\#(PupilPlateRegistrationFixture.target)","switchTo":"\#(PupilPlateRegistrationFixture.source)","shape":"plate_offset","moveX":\#(delta.x),"moveY":\#(delta.y)}"#
    }
    static func expected(_ original:Project,_ delta:Vec2) -> Project {
        var next = original
        let i = next.layers.firstIndex { $0.name == PupilPlateRegistrationFixture.source }!
        let bounds = next.layers[i].bounds, pivot = next.layers[i].pivot
        next.layers[i].bounds = Rect(minX:bounds.minX+delta.x,minY:bounds.minY+delta.y,
                                    maxX:bounds.maxX+delta.x,maxY:bounds.maxY+delta.y)
        next.layers[i].pivot = Vec2(pivot.x+delta.x,pivot.y+delta.y)
        return next
    }
}
