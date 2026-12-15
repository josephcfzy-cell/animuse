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
