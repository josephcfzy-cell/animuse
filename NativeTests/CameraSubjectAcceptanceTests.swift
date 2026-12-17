import XCTest
@testable import Animuse

final class CameraSubjectAcceptanceTests:XCTestCase {
    func testFollowKeepsMovingLayerCenteredAndRespectsOutsideCue() throws {
        var p=Project(name:"Pose camera")
        p.canvasWidth=320;p.canvasHeight=180;p.duration=3;p.fps=24;p.transparentBackground=true
        let art=VectorArt(shapes:[VectorShape(fillHex:"#FC932B",commands:Shapes.circle(center:Vec2(100,70),r:18))])
        var l=Layer(name:"Target",kind:.vector,art:art,bounds:art.bounds)
        l.anim.x.setKey(time:0,value:0,easing:.linear)
        l.anim.x.setKey(time:1,value:160,easing:.linear)
        p.layers=[l]
        let original=p
        try SubjectCameraEdit.apply(.set(id:nil,targets:[l.id],start:0.5,end:2,mode:.frame,margin:0.12,lookAhead:0,smooth:0,blend:0),in:&p)
        let gpu=try XCTUnwrap(Renderer.make())
        func frame(_ pr:Project,_ t:Double) throws -> [UInt8] {
            gpu.prepare(project:pr)
            return try XCTUnwrap(gpu.renderBGRA(project:pr,time:t,width:320,height:180))
        }
        XCTAssertEqual(try frame(original,0),try frame(p,0))
        let raw=try frame(p,1)
        let i=(90*320+160)*4
        XCTAssertGreaterThan(raw[i+2],235)
        XCTAssertEqual(raw[i+3],255)
        XCTAssertEqual(try frame(original,2),try frame(p,2))
        let reopened=try ProjectFile.decode(JSONEncoder().encode(p))
        XCTAssertEqual(try frame(reopened,1),raw)

        // Win the same test on the final Metal image, not only stage coordinates.
        var layered = original
        layered.camera.multiplane = MultiplaneCamera(enabled:true,aperture:0,perspective:1)
        layered.layers[0].planeDistance = 5
        let distant = VectorArt(shapes:[VectorShape(fillHex:"#48DBC9",commands:Shapes.circle(center:Vec2(510,105),r:35))])
        var sail = Layer(name:"Sail",kind:.vector,art:distant,bounds:distant.bounds)
        sail.planeDistance = 20
        layered.layers.append(sail)
        let locked = layered
        try SubjectCameraEdit.apply(.set(id:nil,targets:[l.id,sail.id],start:0.5,end:2,mode:.frame,
                                         margin:0.15,lookAhead:0.1,smooth:0.1,blend:0,motion:.handheld),in:&layered)
        let saved = try ProjectFile.decode(JSONEncoder().encode(layered))
        XCTAssertEqual(try frame(saved,0),try frame(locked,0))
        XCTAssertEqual(try frame(saved,2),try frame(locked,2))
        for t in [0.5,0.75,1,1.5] {
            let pixels = try frame(saved,t)
            var warm = 0, cool = 0, outside = 0
            for i in 0..<(320*180) where pixels[4*i+3] > 220 {
                let x = i % 320, y = i / 320
                if x < 48 || x >= 272 || y < 27 || y >= 153 { outside += 1 }
                if pixels[i*4+2] > 200 && pixels[i*4] < 120 { warm += 1 }
                if pixels[i*4+2] < 150 && pixels[i*4] > 160 { cool += 1 }
            }
            XCTAssertGreaterThan(warm,50); XCTAssertGreaterThan(cool,50)
            XCTAssertEqual(outside,0)
        }
    }

    func testFollowRigidImageMatchesEvaluatedBindingOffset() throws {
        var p = Project(name:"Rigid camera target")
        p.canvasWidth = 320; p.canvasHeight = 180; p.duration = 2; p.fps = 24
        let asset = Asset(name:"Plate",pngBase64:PupilPNGFixture.pigment)
        var bone = Bone(name:"Plate bone",head:Vec2(100,60),length:40)
        bone.anim.x.setKey(time:0,value:0,easing:.linear)
        bone.anim.x.setKey(time:1,value:60,easing:.linear)
        let rect = Rect(minX:40,minY:30,maxX:88,maxY:70)
        var plate = Layer(name:"Plate",kind:.image,assetID:asset.id,bounds:rect,
                          boundBoneIDs:[bone.id],bindingMode:.rigid)
        plate.rigidBindOffset = .translation(Vec2(39,-11))
        p.assets = [asset]; p.layers = [plate]; p.bones = [bone]
        let untouched = p
        try SubjectCameraEdit.apply(.set(id:nil,targets:[plate.id],start:0.25,end:1.25,mode:.frame,
                                         margin:0.15,lookAhead:0,smooth:0,blend:0),in:&p)
        let reopened = try ProjectFile.decode(JSONEncoder().encode(p))
        for frame in 6..<30 {
            let time = p.frameClock.seconds(frame)
            let pose = Pose(project:reopened,time:time)
            let box = try XCTUnwrap(EvaluatedFraming.bounds(plate.id,pose:pose))
            XCTAssertEqual(box.center.x,rect.center.x+39+60*min(time,1),accuracy:1e-7)
            XCTAssertEqual(box.center.y,rect.center.y-11,accuracy:1e-7)
            XCTAssertEqual(pose.camera.center.x,box.center.x,accuracy:1e-7)
            XCTAssertEqual(pose.camera.center.y,box.center.y,accuracy:1e-7)
            XCTAssertEqual(max(box.width/320,box.height/180)*pose.camera.zoom,0.7,accuracy:1e-7)
        }
        for frame in [5,30] {
            let t = p.frameClock.seconds(frame)
            XCTAssertEqual(Pose(project:reopened,time:t).camera,Pose(project:untouched,time:t).camera)
        }
    }

    func testPhotographicDefocusChangesActualBackgroundContrast() throws {
        var p=Project(name:"Focus chart")
        p.canvasWidth=320;p.canvasHeight=180;p.duration=2;p.fps=24;p.transparentBackground=true
        var lens=MultiplaneCamera(enabled:true,aperture:0,perspective:0)
        lens.focus.setKey(time:0,value:2,easing:.linear)
        lens.focus.setKey(time:1,value:12,easing:.linear)
        p.camera.multiplane=lens
        for (x,metres) in [(34.0,2.0),(198.0,12.0)] {
            let art=VectorArt(shapes:(0..<10).map { i in
                let a=x+Double(i)*9
                return VectorShape(fillHex:"#FFFFFF",commands:Shapes.rect(Rect(minX:a,minY:60,maxX:a+4,maxY:133)))
            })
            var chart=Layer(name:"Plane",kind:.vector,art:art,bounds:art.bounds)
            chart.planeDistance=metres;p.layers.append(chart)
        }
        try PhotographicDepthEdit.apply(.lens(focalMM:120,fNumber:1.4,sensorMM:36),in:&p)
        let gpu=try XCTUnwrap(Renderer.make())
        gpu.prepare(project:p)
        let first=try XCTUnwrap(gpu.renderBGRA(project:p,time:0,width:320,height:180))
        let last=try XCTUnwrap(gpu.renderBGRA(project:p,time:1,width:320,height:180))
        func contrast(_ pixels:[UInt8],_ x:Int)->Int {
            let a=(x..<(x+64)).map { Int(pixels[(95*320+$0)*4+3]) }
            return (a.max() ?? 0)-(a.min() ?? 0)
        }
        XCTAssertGreaterThan(contrast(first,48),240)
        XCTAssertLessThan(contrast(first,215),45)
        XCTAssertLessThan(contrast(last,48),45)
        XCTAssertGreaterThan(contrast(last,215),240)
    }

}

final class PlaneTravelAcceptanceTests:XCTestCase {
    private func fixture() -> Project {
        var p = Project(name:"图层纵深")
        p.canvasWidth = 320; p.canvasHeight = 180; p.fps = 24; p.duration = 2
        p.camera.multiplane = MultiplaneCamera(aperture:0,perspective:1)
        func disk(_ name:String, _ fill:String, _ z:Double, _ order:Int) -> Layer {
            let art = VectorArt(shapes:[VectorShape(fillHex:fill,commands:Shapes.circle(center:Vec2(160,90),r:32))])
            var row = Layer(name:name,kind:.vector,order:order,art:art,pivot:Vec2(160,90),bounds:art.bounds)
            row.planeDistance = z
            return row
        }
        p.layers = [disk("云","#FF0000",14,1),disk("山","#0000FF",10,2)]
        return p
    }

    func testTravelAgentRequiresExactAddressAndBothStops() throws {
        var p = fixture()
        try p.setFrameRate(numerator:30000,denominator:1001)
        let initial = p, clock = p.frameClock
        let write = #"{"preset":"plane_depth","shape":"travel","target":"云","from":0,"to":24,"value":6}"#
        let erase = #"{"preset":"plane_depth","shape":"removeTravel","target":"云"}"#
        let missing = #"{"preset":"plane_depth","shape":"travel","target":"云","to":24,"value":6}"#
        XCTAssertThrowsError(try JSONDecoder().decode(ActionSpec.self,from:Data(missing.utf8)))
        let add = #"{"preset":"plane_depth","shape":"addStop","target":"云","from":12,"value":4}"#
        let change = #"{"preset":"plane_depth","shape":"editStop","target":"云","from":12,"value":8}"#
        let drop = #"{"preset":"plane_depth","shape":"dropStop","target":"云","from":12}"#
        for bad in [add.replacingOccurrences(of:#""from":12,"#,with:""),
                    drop.replacingOccurrences(of:#""from":12"#,with:#""from":12.5"#),
                    change.replacingOccurrences(of:#","value":8"#,with:"")] {
            XCTAssertThrowsError(try JSONDecoder().decode(ActionSpec.self,from:Data(bad.utf8)))
        }
        let edits:[(String,String,[Double])] = [
            ("图层纵深 云 第0至24帧 到6米",write,[14,6]),
            ("图层纵深 云 第12帧 加键到4米",add,[14,4,6]),
            ("图层纵深 云 第12帧 改键到8米",change,[14,8,6]),
            ("图层纵深 云 第12帧 删键",drop,[14,6]),
            ("移除图层纵深 云",erase,[])]
        for (goal,raw,metres) in edits {
            var stage = AnimationAgent.Stage(project:p,goal:goal,at:0.25)
            let pose = try StudioToolCall(id:"pose",name:"inspect_layer_pose",arguments:["target":"云","time":0])
            let unrelated = try StudioToolCall(id:"other",name:"inspect_layer_pose",arguments:["target":"山","time":0])
            let apply = try StudioToolCall(id:"write",name:"apply_edit",arguments:["action_json":raw])
            let finish = try StudioToolCall(id:"finish",name:"finish_task",arguments:["outcome":"complete","note":"verified"])
            _ = stage.read(unrelated)
            let first = stage.read(try StudioToolCall(id:"discover",name:"describe_tool",arguments:["id":"plane_depth","page":1]))
            let pages = try XCTUnwrap(first["pages"] as? Int)
            if pages > 1 {
                for n in 2...pages {
                    _ = stage.read(try StudioToolCall(id:"discover",name:"describe_tool",arguments:["id":"plane_depth","page":n]))
                }
            }
            XCTAssertNil(stage.prepare(apply),"wrong target before")
            XCTAssertEqual(stage.read(pose)["ok"] as? Bool,true)
            if raw == write {
                let wrong = raw.replacingOccurrences(of:"24",with:"25")
                XCTAssertNil(stage.prepare(try StudioToolCall(id:"wrong",name:"apply_edit",arguments:["action_json":wrong])))
            }
            if [add,change,drop].contains(raw) {
                let wrong = raw.replacingOccurrences(of:"12",with:"13")
                XCTAssertNil(stage.prepare(try StudioToolCall(id:"wrong",name:"apply_edit",arguments:["action_json":wrong])))
            }
            let request = try XCTUnwrap(stage.prepare(apply))
            let proposal = PreparedPlan(request,project:p,at:0.25)
            let receipt = stage.receive(proposal,requested:request)
            XCTAssertEqual(receipt["ok"] as? Bool,true)
            XCTAssertNotNil(receipt["verify_with_inspect_layer_pose"])
            _ = stage.read(unrelated)
            XCTAssertEqual(stage.read(finish)["ok"] as? Bool,false,"wrong target after")
            let info = try XCTUnwrap(stage.read(pose)["plane_travel"] as? [String:Any])
            let frames:[Int] = metres.count == 3 ? [0,12,24] : (metres.isEmpty ? [] : [0,24])
            let times = frames.map { clock.seconds($0) }
            XCTAssertEqual(info["key_seconds"] as? [Double],times)
            XCTAssertEqual(info["key_metres"] as? [Double],metres)
            XCTAssertEqual(info["sampled_metres"] as? [Double],metres)
            XCTAssertEqual(stage.read(finish)["completed"] as? Bool,true)
            p = try XCTUnwrap(stage.sealed()?.editedProject)
            XCTAssertEqual(try ProjectFile.decode(JSONEncoder().encode(p)),p)
            if raw == write {
                XCTAssertThrowsError(try PSDSequence.requireIndependentPlates(p))
                XCTAssertThrowsError(try MohoExchange.encode(p))
                XCTAssertThrowsError(try GLBExport.encode(p,raster:{ _ in
                    XCTFail("reject before asking for textures"); throw GLBExport.Problem.empty
                }))
            }
        }
        XCTAssertEqual(p,initial)
    }

    func testTravellingSheetOcclusionOnMetal() throws {
        let renderer = try XCTUnwrap(Renderer.make())
        for pinhole in [false,true] {
            var p = fixture()
            if pinhole { try Camera3DEdit.enable(true).apply(to:&p,at:0) }
            let id = p.layers[0].id
            try PlaneTravelEdit.write(id,first:0,last:24,destination:6,in:&p)
            let loaded = try ProjectFile.decode(JSONEncoder().encode(p))
            renderer.prepare(project:loaded)
            for f in [24,0,13,12,11,23,12] {
                let raw = try XCTUnwrap(renderer.renderBGRA(project:loaded,time:loaded.frameClock.seconds(f),width:320,height:180))
                let i = (90*320+160)*4
                XCTAssertGreaterThan(raw[i+(f <= 12 ? 0 : 2)],240)
                XCTAssertLessThan(raw[i+(f <= 12 ? 2 : 0)],12)
                XCTAssertEqual(raw[i+3],255)
            }
        }
    }
}
