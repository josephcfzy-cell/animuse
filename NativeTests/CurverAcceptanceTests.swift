import XCTest
@testable import Animuse

final class CurverAcceptanceTests: XCTestCase {
    /// Exercises the real Metal vertex buffer and vector texture routes. This
    /// must pass on an Apple target; a host-side SVG is not a substitute.
    func testCurveAndImageEndpointsInMetal() throws {
        for kind in [LayerKind.vector,.image] {
            var p = Project(name:"Curver")
            p.duration = 1.5; p.fps = 24; p.canvasWidth = 320; p.canvasHeight = 192
            p.transparentBackground = false; p.backgroundHex = "#0B1530"
            let id = UUID()
            let rect = Rect(minX:32,minY:102,maxX:288,maxY:118)
            if kind == .vector {
                let art = VectorArt(shapes:[VectorShape(fillHex:"#FFD448",commands:Shapes.rect(rect))])
                p.layers = [Layer(id:id,name:"Vector",kind:kind,art:art,bounds:art.bounds)]
            } else {
                let color:[UInt8] = [255,212,72,255]
                let data = APNGEncoder.encode(frames:[.init(rgba:Array(repeating:color,count:256*16).flatMap { $0 },
                                                            width:256,height:16,delayNum:1,delayDen:24)])
                let asset = Asset(name:"Cloth",pngBase64:data.base64EncodedString())
                p.assets = [asset]
                p.layers = [Layer(id:id,name:"Image",kind:kind,assetID:asset.id,bounds:rect)]
            }
            let a = Vec2(32,110), b = Vec2(288,110)
            try p.setCurver(layerID:id,index:0,start:a,end:b,controls:[a,Vec2(160,48),b],widths:[1,1.75,1],
                            compress:true,time:1,easing:.linear)
            let restored = try ProjectFile.decode(JSONEncoder().encode(p))
            XCTAssertEqual(restored,p)
            let renderer = try XCTUnwrap(Renderer.make())
            XCTAssertNil(renderer.setupError)
            renderer.prepare(project:restored)
            for (frame,target,span) in [(0,110.0,16),(12,79.0,22),(24,48.0,28),(0,110.0,16)] {
                let bgra = try XCTUnwrap(renderer.renderBGRA(project:restored,time:Double(frame)/24,width:320,height:192))
                XCTAssertEqual(bgra.count,320*192*4)
                var rows = [Int]()
                for y in 0..<192 {
                    let offset = (y*320+160)*4
                    if bgra[offset+2] > 128 && bgra[offset+1] > 112 { rows.append(y) }
                }
                XCTAssertLessThanOrEqual(abs(rows.count-span),2)
                let center = Double(try XCTUnwrap(rows.first) + XCTUnwrap(rows.last) + 1) / 2
                XCTAssertEqual(center,target,accuracy:1.25)
            }

            // A second pass binds the original (unbent) layer to a curved
            // rest axis through its midpoint, then drives XY and thickness
            // with a signed Smart Bone, not with a second timeline key.
            var driven = restored
            try driven.removeCurver(layerID:id,index:0)
            let axis = [Vec2(32,130),Vec2(160,110),Vec2(288,130)]
            var dialBone = Bone(name:"驱动")
            dialBone.anim.rotation.keys = [Keyframe(time:0,value:-45,easing:.linear),
                                    Keyframe(time:0.5,value:0,easing:.linear),
                                    Keyframe(time:1,value:45,easing:.linear)]
            driven.bones = [dialBone]
            try driven.setCurver(layerID:id,index:0,start:axis[0],end:axis[2],controls:axis,
                                  widths:[1,1,1],compress:true,time:0,restPath:axis)
            for sign in [-1.0,1] {
                try driven.editCurverDial(layerID:id,index:0,driver:dialBone.id,angle:45*sign,
                                          offsets:[.zero,Vec2(0,sign*24),.zero],factors:[1,1+sign*0.25,1])
            }
            let angular = try ProjectFile.decode(JSONEncoder().encode(driven))
            XCTAssertEqual(angular,driven)
            renderer.prepare(project:angular)
            for (time,target,span) in [(0.0,86.0,12),(0.5,110.0,16),(1.0,134.0,20),(0.0,86.0,12)] {
                let bgra = try XCTUnwrap(renderer.renderBGRA(project:angular,time:time,width:320,height:192))
                XCTAssertEqual(bgra.count,320*192*4)
                let rows = (0..<192).filter { row in
                    let i = (row*320+160)*4
                    return bgra[i+2] > 128 && bgra[i+1] > 112
                }
                XCTAssertLessThanOrEqual(abs(rows.count-span),2)
                let first = try XCTUnwrap(rows.first), last = try XCTUnwrap(rows.last)
                XCTAssertEqual(Double(first+last+1)/2,target,accuracy:1.25)
            }
        }
    }
}

extension CurverAcceptanceTests {
    /// One real vector and a separately translated PNG share an authored axis.
    /// Approve a typed app proposal, reopen it, release one layer, and render
    /// both revisions with the same renderer to catch stale geometry caches.
    func testSharedCurverEditAndDetachInMetal() throws {
        var base = Project(name:"R11 双层共享")
        base.duration = 1.5; base.fps = 24; base.canvasWidth = 320; base.canvasHeight = 384
        base.transparentBackground = false; base.backgroundHex = "#0B1530"
        let rect = Rect(minX:32,minY:102,maxX:288,maxY:118)
        let art = VectorArt(shapes:[VectorShape(fillHex:"#FFD448",commands:Shapes.rect(rect))])
        let color:[UInt8] = [70,236,193,255]
        let png = APNGEncoder.encode(frames:[.init(rgba:Array(repeating:color,count:256*16).flatMap { $0 },
                                                   width:256,height:16,delayNum:1,delayDen:24)])
        let asset = Asset(name:"碧带",pngBase64:png.base64EncodedString())
        base.assets = [asset]
        base.layers = [Layer(name:"金带",kind:.vector,art:art,bounds:art.bounds),
                       Layer(name:"碧带",kind:.image,order:1,assetID:asset.id,bounds:rect)]
        base.layers[1].anim.y.setKey(time:0,value:192)
        base.bones = [Bone(name:"摆幅")]
        var history = History()
        func approve(_ request:String, in source:Project) throws -> Project {
            let plan = try XCTUnwrap(StudioPhrases.plan(request))
            let tx = PreparedPlan(plan,project:source,at:0)
            let epoch = UUID()
            let review = try XCTUnwrap(StudioReview(tx,original:source,epoch:epoch,revision:0,request:request,
                                                     at:0,inChat:true,wasPlaying:false))
            return try XCTUnwrap(review.accept(current:source,time:0,epoch:epoch,revision:0,history:&history))
        }
        let actions = [
            "曲线变形 金带 0 压缩 轴32,130到288,130 静轴32,130 160,110 288,130 线性 控制点32,130,1 160,110,1 288,130,1",
            "共享曲线 金带 0 到 碧带",
            "曲线拨杆 碧带 0 骨骼 摆幅 角度45 线性 偏移0,0,1 0,24,1.25 0,0,1",
            "曲线拨杆 金带 0 骨骼 摆幅 角度-45 线性 偏移0,0,1 0,-24,0.75 0,0,1",
            "智能骨转盘 摆幅 0秒 角度-45 线性","智能骨转盘 摆幅 0.5秒 角度0 线性","智能骨转盘 摆幅 1秒 角度45 线性"
        ]
        let source = try approve(actions.joined(separator:"；"),in:base)
        let shared = try ProjectFile.decode(JSONEncoder().encode(source))
        XCTAssertNotNil(shared.layers[0].curvers?.first?.sharedID)
        XCTAssertEqual(shared.layers[0].curvers,shared.layers[1].curvers)
        let local = try approve("解除曲线共享 碧带 0；删除曲线拨杆 金带 0 骨骼 摆幅 角度45",in:shared)
        let restored = try XCTUnwrap(history.undo(current:local,time:0)?.0)
        XCTAssertEqual(restored,shared)
        let renderer = try XCTUnwrap(Renderer.make())
        XCTAssertNil(renderer.setupError)
        for (p,time,top,bottom) in [(shared,0.0,86.0,86.0),(shared,1.0,134.0,134.0),
                                    (local,1.0,110.0,134.0),(restored,1.0,134.0,134.0)] {
            renderer.prepare(project:p)
            let data = try XCTUnwrap(renderer.renderBGRA(project:p,time:time,width:320,height:384))
            XCTAssertEqual(data.count,320*384*4)
            for (i,target) in [top,bottom].enumerated() {
                let yy = (0..<192).filter { y in data[((i*192+y)*320+160)*4+1] > 130 }
                let start = try XCTUnwrap(yy.first), end = try XCTUnwrap(yy.last)
                XCTAssertEqual(Double(start+end+1)/2,target,accuracy:1.25)
                let width = target == 110 ? 16 : (target > 110 ? 20 : 12)
                XCTAssertLessThanOrEqual(abs(yy.count-width),2)
            }
        }
        let input = try approve("第0.5秒曲线原轴 碧带 0 线性 轴点32,130,1 160,122,1.3 288,130,1",in:restored)
        let keyed = try ProjectFile.decode(JSONEncoder().encode(input))
        XCTAssertEqual(keyed.layers[0].curvers,keyed.layers[1].curvers)
        XCTAssertEqual(keyed.layers[0].curvers?.first?.keys,shared.layers[0].curvers?.first?.keys)
        XCTAssertEqual(keyed.layers[0].curvers?.first?.axisKeys?.count,2)
        let undone = try XCTUnwrap(history.undo(current:keyed,time:0)?.0)
        XCTAssertEqual(undone,restored)
        // -45°, -22.5°, 0°, +45° dial gains combine with 0/6/12/12px
        // inward source movement. Revisit 0.5s after undo on the same device.
        for (p,time,center,width) in [(keyed,0.0,86.0,12),(keyed,0.25,92.75,14),
                                      (keyed,0.5,98.0,16),(keyed,1.0,119.0,20),(undone,0.5,110.0,16)] {
            renderer.prepare(project:p)
            let data = try XCTUnwrap(renderer.renderBGRA(project:p,time:time,width:320,height:384))
            XCTAssertEqual(data.count,320*384*4)
            for band in 0...1 {
                let yy = (0..<192).filter { y in data[((band*192+y)*320+160)*4+1] > 130 }
                let start = try XCTUnwrap(yy.first), end = try XCTUnwrap(yy.last)
                XCTAssertEqual(Double(start+end+1)/2,center,accuracy:1.25)
                XCTAssertLessThanOrEqual(abs(yy.count-width),2)
            }
        }
        XCTAssertEqual(history.undo(current:undone,time:0)?.0,base)
    }
}
