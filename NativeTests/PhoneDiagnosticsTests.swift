import XCTest
import UIKit
import SwiftUI
@testable import Animuse

/// Return the wire effort as a marker in a synthetic answer. No live
/// provider, static state, or credentials are involved in this test.
private final class DrawingEffortProtocol: URLProtocol, @unchecked Sendable {
    // Deliberately broken separators and a literal line break. The
    // waistband starts ten units below the torso in this same response.
    static let wardrobe = """
    {"pieces":[
    {"part":"头","x":0,"y":-310,"paths":["FFCCAA M -40 -360 L 40 -360 L 40 -300 L -40 -300 Z"
    "221100 M -24 -340 L -12 -340 L -12 -330 L -24 -330 Z","221100 M 12 -340 L 24 -340 L 24 -330 L 12 -330 Z"]}
    {"part":"躯干","x":0,"y":-210,"paths":["223344 M -60 -300 L 60 -300
    L 50 -120 L -50 -120 Z","334455 M -30 -280 L 30 -280 L 30 -220 L -30 -220 Z","445566 M -40 -200 L 40 -200 L 35 -150 L -35 -150 Z"]},
    {"part":"近腿","x":25,"y":-120,"paths":["334455 M 10 -120 L 45 -120 L 45 0 L 10 0 Z"]},
    {"part":"远腿","x":-25,"y":-120,"paths":["223344 M -45 -120 L -10 -120 L -10 0 L -45 0 Z"]},
    {"part":"近臂","x":60,"y":-290,"paths":["556677 M 60 -290 L 100 -150 L 80 -150 L 50 -290 Z","556677 M 80 -150 L 100 -150 L 96 -130 L 76 -130 Z"]},
    {"part":"远臂","x":-60,"y":-290,"paths":["445566 M -60 -290 L -100 -150 L -80 -150 L -50 -290 Z","445566 M -80 -150 L -100 -150 L -96 -130 L -76 -130 Z"]},
    {"part":"裙摆"，"x":0,"y":-105,"paths":["BB2244 M -40 -110 L 40 -110 L 65 -35 L -65 -35 Z","EE4466 M -10 -100 L 10 -100 L 20 -40 L -20 -40 Z"]}]}
    """
    override class func canInit(with request:URLRequest) -> Bool { true }
    override class func canonicalRequest(for request:URLRequest) -> URLRequest { request }
    override func stopLoading() {}
    override func startLoading() {
        guard let client, let url=request.url else { return }
        do {
            let object:Any
            if let data=request.httpBody {
                object = try JSONSerialization.jsonObject(with:data)
            } else if let stream=request.httpBodyStream {
                stream.open()
                defer { stream.close() }
                object = try JSONSerialization.jsonObject(with:stream,options:[])
            } else { throw URLError(.badServerResponse) }
            guard let body=object as? [String:Any],
                  let format=body["response_format"] as? [String:String],format["type"]=="json_object"
            else { throw URLError(.badServerResponse) }
            let level=body["reasoning_effort"] as? String ?? "missing"
            let mark:[String:Any]=["part":level,"x":0,"y":0,"paths":[] as [String]]
            let drawing=try JSONSerialization.data(withJSONObject:["pieces":[mark]])
            let messages=body["messages"] as? [[String:Any]]
            let wardrobe=messages?.last?["content"] as? String == "seam-test"
            let message=["role":"assistant","content":wardrobe ? Self.wardrobe : String(decoding:drawing,as:UTF8.self)]
            let data=try JSONSerialization.data(withJSONObject:["choices":[["message":message]]])
            guard let response=HTTPURLResponse(url:url,statusCode:200,httpVersion:nil,headerFields:["Content-Type":"application/json"]) else {
                throw URLError(.badServerResponse)
            }
            client.urlProtocol(self,didReceive:response,cacheStoragePolicy:.notAllowed)
            client.urlProtocol(self,didLoad:data)
            client.urlProtocolDidFinishLoading(self)
        } catch { client.urlProtocol(self,didFailWithError:error) }
    }
}

final class PhoneDiagnosticsTests: XCTestCase {
    @MainActor
    func testGLMDrawingKeepsLowEffortOnEveryCorrection() async throws {
        let service=DirectorService(provider:.openAI,url:"https://open.bigmodel.cn/api/coding/paas/v4",
            key:"local-fixture",model:"glm-5.4",trace:ProductionTrace(),
            generation:.init(reasoning:.maximum),protocolClass:DrawingEffortProtocol.self)
        var efforts=[String]()
        _ = try await service.ask(DirectorDrawing.self,system:"test",input:"test",validate:{ drawing in
            efforts.append(drawing.pieces.first?.part ?? "absent")
            if efforts.count<3 { throw DirectionFailure("测试重绘") }
        })
        XCTAssertEqual(efforts,["low","low","low"])
        XCTAssertEqual(service.generation.reasoning,.maximum)
    }

    @MainActor
    func testDrawingRecoversJSONAndSkirtInOneRequest() async throws {
        var calls=0
        let service=DirectorService(provider:.openAI,url:"https://open.bigmodel.cn/api/coding/paas/v4",
            key:"local-fixture",model:"glm-5.4",trace:ProductionTrace(),
            generation:.init(reasoning:.maximum),authorize:{ calls+=1 },protocolClass:DrawingEffortProtocol.self)
        let actor=try await service.ask(DirectorDrawing.self,system:"JSON",input:"seam-test",validate:{
            _ = try $0.parts()
        })
        XCTAssertEqual(calls,1)
        let parts=try actor.parts()
        XCTAssertEqual(parts.count,7)
        let skirt=try XCTUnwrap(parts.first { $0.joint=="裙摆" })
        let torso=try XCTUnwrap(parts.first { $0.joint=="躯干" })
        XCTAssertLessThan(skirt.art.bounds.minY,torso.art.bounds.maxY-7)
        XCTAssertEqual(skirt.art.shapes.count,2)
        XCTAssertEqual(skirt.pivot.y-skirt.art.bounds.minY,6,accuracy:1)
        var pieces=actor.pieces
        XCTAssertNil(DirectorDrawing.alignSkirt(&pieces))
    }

    func testDrawingRejectsAmbiguousDataAndDetachedCostume() throws {
        let raw=DrawingEffortProtocol.wardrobe
        XCTAssertNil(DirectorDrawing.correctedJSON(Data(raw.dropLast().utf8)))
        XCTAssertNil(DirectorDrawing.correctedJSON(Data((raw+raw).utf8)))
        let fixed=try XCTUnwrap(DirectorDrawing.correctedJSON(Data(raw.utf8)))
        var actor=try JSONDecoder().decode(DirectorDrawing.self,from:fixed)
        XCTAssertThrowsError(try actor.parts())
        let last=actor.pieces.count-1
        actor.pieces[last] = .init(part:"裙摆",x:0,y:-50,paths:["998877 M -40 -60 L 40 -60 L 65 -15 L -65 -15 Z"])
        XCTAssertNil(DirectorDrawing.alignSkirt(&actor.pieces))
        actor.pieces[last] = .init(part:"裙摆",x:170,y:-95,paths:["998877 M 130 -110 L 200 -110 L 200 -15 L 130 -15 Z"])
        XCTAssertNil(DirectorDrawing.alignSkirt(&actor.pieces))
        var input=CloudWire.ChatInput(provider:.openAI,baseURL:"https://open.bigmodel.cn/api/coding/paas/v4",
            apiKey:"local-fixture",model:"glm-5.4",system:"test",user:"test")
        for i in 0...1 {
            if i==1 { input.drawingJSON=true; input.baseURL="https://other.invalid/v1" }
            let body=try XCTUnwrap(CloudWire.chatRequest(input).httpBody)
            let fields=try XCTUnwrap(JSONSerialization.jsonObject(with:body) as? [String:Any])
            XCTAssertNil(fields["response_format"])
        }
    }

    func testDrawingRepairsPreservePaintAndRequireActualContact() {
        var pieces:[DirectorDrawing.Piece] = [
            .init(part:"头",x:0,y:-310,paths:["FFCCAA M -40 -360 L 40 -360 L 40 -300 L -40 -300 Z"]),
            .init(part:"躯干",x:0,y:-210,paths:["223344 M -60 -300 L 60 -300 L 50 -120 L -50 -120 Z"]),
            .init(part:"近臂",x:-180,y:-480,paths:["556677 M 40 -290 L 70 -290 L 70 -95 L 40 -95 Z"],limb:[55,-200,55,-110]),
            .init(part:"近腿",x:20,y:-120,paths:["334455 M 10 -120 L 45 -120 L 45 0 L 10 0 Z"],limb:[25,-70,20,-20]),
            .init(part:"近袖",x:55,y:-250,paths:["112233 M 40 -275 L 70 -275 L 70 -185 L 40 -185 Z"],limb:[55,-230,55,-190])
        ]
        let paint = pieces.map(\.paths)
        XCTAssertEqual(DirectorDrawing.repairBindingHints(&pieces,groundFeet:true),3)
        XCTAssertEqual(pieces.map(\.paths),paint)
        XCTAssertTrue((40...60).contains(pieces[2].x))
        XCTAssertTrue((-290 ... -230).contains(pieces[2].y))
        XCTAssertEqual(pieces[3].limb,[25,-70,20,-20,20,0])
        XCTAssertNil(pieces[4].limb)
        XCTAssertEqual(DirectorDrawing.repairBindingHints(&pieces,groundFeet:true),0)
        pieces[2] = .init(part:"近臂",x:0,y:-420,paths:["556677 M 100 -290 L 130 -290 L 130 -95 L 100 -95 Z"])
        pieces[3].limb = [25,-70,20,-20,90,-5]
        XCTAssertEqual(DirectorDrawing.repairBindingHints(&pieces,groundFeet:true),0)
        pieces[3] = .init(part:"近腿",x:20,y:-120,
            paths:["334455 M 10 -120 L 45 -120 L 45 -1 L 10 -1 Z"],limb:[25,-70,20,-20])
        XCTAssertEqual(DirectorDrawing.repairBindingHints(&pieces,groundFeet:true),0)
        XCTAssertEqual(DirectorDrawing.moved("",by:5),"")
    }

    // Match the reported call chain. Unarticulated legs return before the
    // nested Pose and DepthPlanes calculation that exhausted the worker stack.
    func testResumeDrawingThroughCoupledCrouch() async throws {
        let board = DirectorBoard(title:"站台等候",setting:"站台",cast:[.init(name:"林舟",design:"蓝衣青年")],shots:[
            .init(beat:"林舟等候",lens:"全景",moves:["静候"],end:[34],weight:1),
            .init(beat:"林舟屈膝蓄力",lens:"全景",moves:["蓄力"],end:[34],weight:1),
            .init(beat:"林舟站定",lens:"全景",moves:["静候"],end:[34],weight:1)
        ])
        let parts = DirectorFixture.drawing.filter { $0.joint != "尾" }.map { part -> DirectorPart in
            guard part.joint.hasSuffix("腿") else { return part }
            let x=part.pivot.x, bend:Double=part.joint=="近腿" ? 15 : -15
            return part.withLimb(.init(hinge:Vec2(x+bend,-70),tip:Vec2(x,-20),end:Vec2(x,0)))
        }
        let script = FilmAgentStory.Script(board:board,sources:[.drawing(parts)])
        let p = try await FilmStageCompiler().compile(script,brief:"林舟屈膝蓄力后站定。",seconds:6,
            source:Project(),hasBackdrop:true,trace:ProductionTrace())
        let prefix="director:coupled-crouch:2:"
        let tag=try XCTUnwrap(p.layers.flatMap(\.tags).first { $0.hasPrefix(prefix) })
        XCTAssertGreaterThan(try XCTUnwrap(Int(tag.dropFirst(prefix.count))),0)
        XCTAssertEqual(p.duration,6)
    }

    func testCustomCageAndAgentReadback() throws {
        var p = Project(name:"Custom cage")
        p.duration = 2
        let bounds = Rect(minX:20,minY:20,maxX:220,maxY:220)
        let art = VectorArt(shapes:[VectorShape(fillHex:"#FFFFFF",commands:Shapes.rect(bounds))])
        let layer = Layer(name:"Art",kind:.vector,art:art,bounds:bounds)
        p.layers = [layer]
        let text = "0.25,0.5 | 0,2,4 2,3,4 3,1,4 1,0,4"
        var edit = ActionSpec()
        edit.preset = "cage_topology"; edit.target = "Art"; edit.shape = "create"; edit.text = text
        XCTAssertTrue(StudioSuite.valid(edit))
        _ = StudioSuite.apply(edit,at:0,in:&p)
        let mesh = try XCTUnwrap(p.layers[0].warpCage)
        XCTAssertEqual(mesh.rest[4],Vec2(70,120))
        XCTAssertEqual(mesh.triangles.count,12)
        try p.setWarpCage(layerID:layer.id,columns:1,rows:1,vertex:4,offset:Vec2(15,10),time:1)
        var stage = AnimationAgent.Stage(project:p,goal:"检查网格",at:0)
        let call = try StudioToolCall(id:"cage",name:"inspect_cage",arguments:["target":"Art","time":1,"kind":"vertices","page":2])
        let result = stage.read(call)
        let rows = try XCTUnwrap(result["rows"] as? [[String:Any]])
        XCTAssertEqual(rows.first?["evaluated"] as? [Double],[85,130])
        XCTAssertEqual(stage.draft,p)
        let saved = p
        XCTAssertThrowsError(try p.createCustomWarpCage(layerID:layer.id,text:text))
        XCTAssertEqual(p,saved)
        XCTAssertThrowsError(try WarpCage.custom(bounds:bounds,text:"0.5,0.5 | 0,2,4 0,2,4"))
        XCTAssertEqual(try ProjectFile.decode(JSONEncoder().encode(p)),p)
    }

    func testLocalPinRecenteringPreservesDisplacementKeys() throws {
        var p = Project(name:"Pin center")
        p.duration = 2
        let art = VectorArt(shapes:[VectorShape(fillHex:"#FFFFFF",commands:Shapes.rect(Rect(minX:20,minY:20,maxX:180,maxY:180)))])
        let layer = Layer(name:"Art",kind:.vector,art:art,bounds:art.bounds)
        p.layers = [layer]
        var edit = ActionSpec()
        edit.preset = "local_pin"; edit.target = "Art"; edit.shape = "create"
        edit.switchTo = "Pin"; edit.x = 20; edit.y = 20; edit.value = 120; edit.hint = "overlay"
        XCTAssertTrue(StudioSuite.valid(edit))
        _ = StudioSuite.apply(edit,at:0,in:&p)
        let pin = try XCTUnwrap(p.bones.first(where:{ $0.name == "Pin" }))
        XCTAssertEqual(p.layers[0].overlayPins,[pin.id])
        try LocalRigTools.apply(.movePin(id:pin.id,time:1,position:Vec2(40,50)),in:&p)
        let anim = try XCTUnwrap(p.bone(pin.id)).anim
        try LocalRigTools.apply(.recenterPin(layer:layer.id,id:pin.id,center:Vec2(180,20),radius:100),in:&p)
        let moved = try XCTUnwrap(p.bone(pin.id))
        XCTAssertEqual(moved.anim,anim)
        XCTAssertEqual(moved.head,Vec2(180,20))
        XCTAssertEqual(moved.localPinRadius,100)
        XCTAssertEqual(Pose(project:p,time:1).boneHead(moved),Vec2(200,50))
        let saved = p
        XCTAssertThrowsError(try LocalRigTools.apply(.recenterPin(layer:layer.id,id:pin.id,center:Vec2(-999,-999),radius:100),in:&p))
        XCTAssertEqual(p,saved)
        XCTAssertEqual(try ProjectFile.decode(JSONEncoder().encode(p)),p)
    }

    func testAtomicParentExchangeAvoidsIntermediateCycle() throws {
        var p = Project(name:"Parent exchange")
        p.duration = 2
        let a = Bone(name:"A",head:Vec2(100,100),length:50)
        let b = Bone(name:"B",parentID:a.id,head:Vec2(50,0),length:40)
        p.bones = [a,b]
        let original = p
        XCTAssertThrowsError(try IK.parentCut(boneID:a.id,parentID:b.id,at:1,in:&p))
        XCTAssertEqual(p,original)
        let before = Pose(project:p,time:1)
        var edit = ActionSpec()
        edit.preset = "bone_parent"; edit.shape = "batch"; edit.target = a.id.uuidString
        edit.switchTo = "\(a.id.uuidString)=\(b.id.uuidString),\(b.id.uuidString)=world"
        XCTAssertTrue(StudioSuite.valid(edit))
        _ = StudioSuite.apply(edit,at:1,in:&p)
        XCTAssertEqual(p.bone(a.id)?.activeParentID(at:1),b.id)
        XCTAssertNil(p.bone(b.id)?.activeParentID(at:1))
        let after = Pose(project:p,time:1)
        for bone in [a,b] {
            XCTAssertLessThan(before.boneHead(bone).distance(to:after.boneHead(bone)),1e-6)
            XCTAssertLessThan(before.boneTail(bone).distance(to:after.boneTail(bone)),1e-6)
        }
        let saved = p
        XCTAssertThrowsError(try IK.parentCuts([.init(boneID:a.id,parentID:b.id),
                                                .init(boneID:b.id,parentID:a.id)],at:1.5,in:&p))
        XCTAssertEqual(p,saved)
        XCTAssertEqual(try ProjectFile.decode(JSONEncoder().encode(p)),p)
    }

    func testTwoLinkWeightedIKAndAgentReadback() throws {
        var p = Project(name:"Two link weighted IK")
        p.duration = 2
        let root = Bone(name:"Upper arm",head:Vec2(100,100),length:50)
        let tip = Bone(name:"Forearm",parentID:root.id,head:Vec2(50,0),length:50)
        let left = Bone(name:"Grip A",head:Vec2(170,90),isIKTarget:true)
        let right = Bone(name:"Grip B",head:Vec2(160,130),isIKTarget:true)
        p.bones = [root,tip,left,right]
        var configure = ActionSpec()
        configure.preset = "ik_chain"; configure.target = tip.name; configure.value = 2
        XCTAssertTrue(StudioProfessional.valid(configure))
        try IK.configureChain(tipID:tip.id,count:2,targetID:left.id,in:&p)
        try IK.retargetChain(tipID:tip.id,at:0.5,targets:[.init(id:left.id,weight:1),.init(id:right.id,weight:3)],
                             fade:.init(duration:0.5,curve:.linear),in:&p)
        let saved = try ProjectFile.decode(JSONEncoder().encode(p))
        XCTAssertEqual(saved,p)
        let goal = left.head*0.25 + right.head*0.75
        let pose = Pose(project:p,time:1)
        XCTAssertLessThan(pose.boneTail(tip).distance(to:goal),0.001)
        var stage = AnimationAgent.Stage(project:p,goal:"检查双骨多目标",at:0)
        let call = try StudioToolCall(id:"ik",name:"inspect_ik",arguments:["target":tip.id.uuidString,"time":1,"page":1])
        let readback = stage.read(call)
        XCTAssertEqual(readback["links"] as? Int,2)
        XCTAssertEqual(readback["total_handles"] as? Int,2)
        XCTAssertEqual(readback["goal"] as? [Double],[goal.x,goal.y])
        XCTAssertLessThan(try XCTUnwrap(readback["error_px"] as? Double),0.001)
        XCTAssertEqual(stage.draft,p)
    }

    func testAgentInspectsLiquidBlock() throws {
        let base = VectorShape(fillHex:"#FFFF00",commands:Shapes.rect(Rect(minX:0,minY:0,maxX:100,maxY:100)))
        let art = VectorArt(shapes:[base])
        var l = Layer(name:"Base",kind:.vector,art:art,bounds:art.bounds)
        try l.appendLiquidPath("M0,0 L100,0 L100,100 L0,100 Z",fill:"#FF0000",operation:.subtract)
        var project = Project(name:"Liquid sample"); project.layers = [l]; project.duration = 2
        try project.layers[0].moveLiquidShape(at:1,by:Vec2(150,0),time:1)
        var stage = AnimationAgent.Stage(project:project,goal:"检查相减结果",at:0)
        let first = try StudioToolCall(id:"liquid0",name:"inspect_liquid",
            arguments:["target":"Base","shape":1,"time":0])
        let later = try StudioToolCall(id:"liquid1",name:"inspect_liquid",
            arguments:["target":"Base","shape":1,"time":1])
        let a = stage.read(first), b = stage.read(later)
        XCTAssertEqual(a["resolved_nonempty_shapes"] as? Int,0)
        XCTAssertEqual(b["resolved_nonempty_shapes"] as? Int,1)
        XCTAssertEqual(b["operation"] as? String,"subtract")
        XCTAssertEqual(stage.draft,project)
    }

    func testAgentCreatesCompoundLiquidPath() throws {
        var project = Project(name:"Compound clip")
        let art = VectorArt(shapes:[VectorShape(fillHex:"#FFFF00",commands:Shapes.rect(Rect(minX:0,minY:0,maxX:160,maxY:160)))])
        project.layers = [Layer(name:"Base",kind:.vector,art:art,bounds:art.bounds)]
        var a = ActionSpec()
        a.preset = "liquid_path"; a.target = "Base"; a.shape = "clip"
        a.color = "#FF0000"; a.text = "M10,10 L140,10 Q150,10,150,20 L150,140 L10,140 Z M40,40 L40,100 L100,100 L100,40 Z"
        XCTAssertTrue(StudioProduction.valid(a))
        XCTAssertNotNil(StudioToolScope.contracts[a.preset])
        _ = StudioProduction.apply(a,at:0,in:&project)
        XCTAssertEqual(project.layers[0].art?.shapes.count,2)
        XCTAssertEqual(project.layers[0].art?.shapes[1].liquidMode,.clip)
        let saved = project
        a.text = "M10,10 L20,30"
        XCTAssertFalse(StudioProduction.valid(a))
        _ = StudioProduction.apply(a,at:0,in:&project)
        XCTAssertEqual(project,saved)
        XCTAssertEqual(try ProjectFile.decode(JSONEncoder().encode(saved)),saved)
    }

    func testAgentInspectsLinkedFillAtRequestedTime() throws {
        var project = Project(name:"Live fill inspection")
        project.duration = 2
        let rim = VectorShape(fillHex:"#00000000",strokeHex:"#000000",strokeWidth:2,
                              commands:Shapes.rect(Rect(minX:20,minY:20,maxX:120,maxY:120)))
        let divider = VectorShape(fillHex:"#00000000",strokeHex:"#000000",strokeWidth:2,
                                  commands:[.move(Vec2(70,0)),.line(Vec2(70,70)),.line(Vec2(70,140))])
        let art = VectorArt(shapes:[rim,divider])
        let layer = Layer(name:"Contour",kind:.vector,art:art,bounds:art.bounds)
        project.layers = [layer]
        _ = try VectorBucket.apply(layerID:layer.id,seed:Vec2(40,70),gap:0,color:"#FF8800",mode:.linked,in:&project)
        let slot = try XCTUnwrap(project.layers[0].art?.shapes.firstIndex { $0.bucketRole == .divider })
        try project.layers[0].keyPoint(PointRef(shape:slot,command:1,role:.anchor),to:Vec2(90,70),at:1)
        var stage = AnimationAgent.Stage(project:project,goal:"检查联动色块",at:0)
        let first = try StudioToolCall(id:"bucket0",name:"inspect_bucket",
              arguments:["target":"Contour","time":0,"page":1,"x":40,"y":70])
        let firstResult = stage.read(first)
        let hit = try XCTUnwrap(firstResult["seed"] as? [String:Any])
        XCTAssertEqual(hit["solid_hit"] as? Bool,true)
        XCTAssertEqual(hit["color"] as? String,"#FF8800")
        let later = try StudioToolCall(id:"bucket1",name:"inspect_bucket",
              arguments:["target":"Contour","time":1,"page":1,"x":40,"y":70])
        let laterResult = stage.read(later)
        let slots = try XCTUnwrap(laterResult["slots"] as? [[String:Any]])
        let paint = try XCTUnwrap(slots.first(where: { ($0["generated"] as? Bool) == true }))
        XCTAssertEqual(paint["active"] as? Bool,false)
        XCTAssertEqual(paint["commands"] as? Int,0)
        XCTAssertEqual(stage.draft,project)
    }

    func testAgentBrushUsesNativePressureGeometry() throws {
        var p = Project(name:"Pressure stroke")
        p.duration = 2
        var action = ActionSpec()
        action.preset = "brush_stroke"; action.shape = "freehand"; action.text = "30,40,0.2 70,40,1 110,60,0.4"
        action.size = 20; action.value = 1; action.color = "#335577"; action.from = 1
        XCTAssertTrue(StudioProfessional.valid(action))
        XCTAssertNotNil(StudioToolScope.contracts["brush_stroke"])
        let expected = try VectorBrush.footprint(tip:.freehand,points:[Vec2(30,40),Vec2(70,40),Vec2(110,60)],
                                                pressure:[0.2,1,0.4],width:20,color:"#335577",seed:1)
        _ = StudioProfessional.apply(action,at:0,in:&p)
        XCTAssertEqual(p.layers.count,1)
        XCTAssertEqual(p.layers.first?.art,expected)
        let saved = p
        action.text = "30,40,2"
        XCTAssertFalse(StudioProfessional.valid(action))
        _ = StudioProfessional.apply(action,at:0,in:&p)
        XCTAssertEqual(p,saved)
        action.text = "30,40,0.5"; action.target = "missing"
        _ = StudioProfessional.apply(action,at:0,in:&p)
        XCTAssertEqual(p,saved)
    }

    func testAgentInspectsInkAtRequestedTime() throws {
        var project = Project(name:"Animated ink")
        project.duration = 2
        let art = VectorArt(shapes:[VectorShape(fillHex:"#00000000",strokeHex:"#000000",strokeWidth:2,commands:[.move(Vec2(0,0)),.line(Vec2(100,0))])])
        let layer = Layer(name:"Stroke",kind:.vector,art:art,bounds:art.bounds)
        project.layers = [layer]
        try project.layers[0].setInkStop(shape:0,command:1,width:4,hex:"#FF0000")
        try project.layers[0].setInkStop(shape:0,command:1,width:12,hex:"#0000FF",time:1)
        try project.layers[0].setInkEdge(shape:0,command:1,hidden:true)
        var stage = AnimationAgent.Stage(project:project,goal:"检查 Stroke 的笔锋",at:0)
        let call = try StudioToolCall(id:"ink",name:"inspect_ink",arguments:["target":"Stroke","shape":0,"page":1,"time":0.5])
        let result = stage.read(call)
        let rows = try XCTUnwrap(result["stops"] as? [[String:Any]])
        XCTAssertEqual(rows.last?["width"] as? Double,8)
        XCTAssertEqual(rows.last?["color"] as? String,"#800080")
        XCTAssertEqual(rows.last?["hidden_edge"] as? Bool,true)
        XCTAssertEqual(stage.draft,project)
    }

    func testAIIndexedCrossShapeTransform() throws {
        var p = Project(name:"AI cross-shape")
        let art = VectorArt(shapes:[
            VectorShape(fillHex:"#FFFFFF",commands:Shapes.rect(Rect(minX:10,minY:20,maxX:50,maxY:60))),
            VectorShape(fillHex:"#FFFFFF",commands:Shapes.rect(Rect(minX:80,minY:90,maxX:120,maxY:130)))
        ])
        let layer = Layer(name:"Character",kind:.vector,art:art,bounds:art.bounds)
        p.layers = [layer]; p.duration = 2
        var edit = ActionSpec()
        edit.preset = "point_group"; edit.target = "Character"; edit.shape = "key"
        edit.from = -2; edit.switchTo = "0:0,1:1"; edit.moveX = 5; edit.moveY = -3
        XCTAssertTrue(StudioProfessional.valid(edit))
        let original = p
        _ = StudioProfessional.apply(edit,at:1,in:&p)
        XCTAssertNotEqual(p,original)
        let sampled = try XCTUnwrap(p.layers[0].vectorArt(at:1))
        let prior = PointEditing.points(in:art)
        let after = PointEditing.points(in:sampled)
        for (x,y) in zip(prior,after) {
            let selected = (x.ref.shape == 0 && x.ref.command == 0) ||
                (x.ref.shape == 1 && x.ref.command == 1)
            XCTAssertEqual(y.position,selected ? x.position + Vec2(5,-3) : x.position)
        }
        let saved = p
        for invalid in ["","0:0,0:0","0:0,","-1:1","0:bad"] {
            edit.switchTo = invalid
            XCTAssertFalse(StudioProfessional.valid(edit))
            _ = StudioProfessional.apply(edit,at:1,in:&p)
            XCTAssertEqual(p,saved)
        }
        edit.switchTo = "0:0,9:999"
        _ = StudioProfessional.apply(edit,at:1,in:&p)
        XCTAssertEqual(p,saved)
    }

    func testAgentReadsActualVectorGeometry() throws {
        var project = Project(name:"Geometry")
        let art = VectorArt(shapes:[VectorShape(fillHex:"#FFFFFF",commands:Shapes.rect(Rect(minX:10,minY:20,maxX:30,maxY:50)))])
        let layer = Layer(name:"Tile",kind:.vector,art:art,bounds:art.bounds)
        project.layers = [layer]
        project.duration = 2
        try PointGroupEdit.apply(layerID:layer.id,shape:0,anchors:[],operation:.affine(scale:Vec2(1,1),rotation:0,shear:.zero,offset:Vec2(20,10)),time:1,keyed:true,in:&project)
        var stage = AnimationAgent.Stage(project:project,goal:"修改 Tile 的点",at:0)
        let list = try StudioToolCall(id:"list",name:"inspect_geometry",arguments:["target":layer.id.uuidString,"shape":-1,"page":1,"time":0])
        XCTAssertEqual(stage.read(list)["total"] as? Int,1)
        let pointCall = try StudioToolCall(id:"points",name:"inspect_geometry",arguments:["target":"Tile","shape":0,"page":1,"time":0])
        let result = stage.read(pointCall)
        let points = try XCTUnwrap(result["points"] as? [[String:Any]])
        XCTAssertEqual(points.first?["command"] as? Int,0)
        XCTAssertEqual(points.first?["x"] as? Double,10)
        XCTAssertEqual(points.first?["y"] as? Double,20)
        let later = try StudioToolCall(id:"later",name:"inspect_geometry",arguments:["target":"Tile","shape":0,"page":1,"time":1])
        let laterPoints = try XCTUnwrap(stage.read(later)["points"] as? [[String:Any]])
        XCTAssertEqual(laterPoints.first?["x"] as? Double,30)
        XCTAssertEqual(laterPoints.first?["y"] as? Double,30)
        let keys = try StudioToolCall(id:"keys",name:"inspect_geometry",arguments:["target":"Tile","shape":-2,"page":1,"time":0])
        let keyRows = try XCTUnwrap(stage.read(keys)["keys"] as? [[String:Any]])
        XCTAssertEqual(keyRows.compactMap { $0["time"] as? Double },[0,1])
        let outside = try StudioToolCall(id:"outside",name:"inspect_geometry",arguments:["target":"Tile","shape":0,"page":1,"time":3])
        XCTAssertEqual(stage.read(outside)["ok"] as? Bool,false)
        XCTAssertEqual(stage.draft,project)
        let missing = try StudioToolCall(id:"bad",name:"inspect_geometry",arguments:["target":"Tile","shape":8,"page":1,"time":0])
        XCTAssertEqual(stage.read(missing)["ok"] as? Bool,false)
    }

    func testAgentDiscoveryAndCommitGate() throws {
        XCTAssertEqual(AnimationAgent.goal("Agent：画一只猫"), "画一只猫")
        XCTAssertEqual(AnimationAgent.goal("全自动: 跳舞"), "跳舞")
        XCTAssertNil(AnimationAgent.goal("普通对话"))
        var stage = AnimationAgent.Stage(project:Project(name:"Agent"),goal:"设置红色背景",at:0)
        let action = try StudioToolCall(id:"a",name:"apply_edit",arguments:["action_json":##"{"preset":"background","color":"#FF0000"}"##])
        XCTAssertNil(stage.prepare(action))
        let inspect = try StudioToolCall(id:"b",name:"inspect_project",arguments:["kind":"scene","page":1])
        XCTAssertEqual(stage.read(inspect)["ok"] as? Bool,true)
        XCTAssertNil(stage.prepare(action), "Discovery is required before an edit.")
        let describe = try StudioToolCall(id:"c",name:"describe_tool",arguments:["id":"background","page":1])
        XCTAssertEqual(stage.read(describe)["ok"] as? Bool,true)
        let plan = try XCTUnwrap(stage.prepare(action))
        let prepared = PreparedPlan(plan,project:stage.draft,at:0)
        XCTAssertEqual(stage.receive(prepared,requested:plan)["ok"] as? Bool,true)
        XCTAssertNil(stage.sealed())
        let finish = try StudioToolCall(id:"d",name:"finish_task",arguments:["outcome":"complete","note":"done"])
        XCTAssertEqual(stage.read(finish)["ok"] as? Bool,false)
        _ = stage.read(inspect)
        XCTAssertEqual(stage.read(finish)["ok"] as? Bool,true)
        let result = try XCTUnwrap(stage.sealed()?.editedProject)
        XCTAssertEqual(result.backgroundHex,"#FF0000")
        XCTAssertNotEqual(stage.original,result)
    }

    func testImmediateCanvasCommands() {
        XCTAssertEqual(ImmediateEditorCommand.parse("清空画布。"), .clearCanvas)
        XCTAssertEqual(ImmediateEditorCommand.parse("清空背景"), .clearBackground)
        XCTAssertEqual(ImmediateEditorCommand.parse("清空动画"), .clearAnimation)
        XCTAssertEqual(ImmediateEditorCommand.parse("撤销"), .undo)
        XCTAssertNil(ImmediateEditorCommand.parse("不要清空画布"))
        XCTAssertNil(ImmediateEditorCommand.parse("删除工程文件"))
        XCTAssertNil(ImmediateEditorCommand.parse("2"))
        let question = ChatMessage(role: .assistant, text: "清空范围：1) 只清空时间轴关键帧（保留角色）；2) 删除舞台上全部角色与图层；3) 指定图层。")
        let previous = [ChatMessage(role: .user, text: "清空画布"), question]
        XCTAssertEqual(ImmediateEditorCommand.parse("全部清空啊", previous: previous), .clearCanvas)
        XCTAssertEqual(ImmediateEditorCommand.parse("2", previous: previous), .clearCanvas)
        XCTAssertEqual(ImmediateEditorCommand.parse("1", previous: previous), .clearAnimation)
        XCTAssertNil(ImmediateEditorCommand.parse("3", previous: previous))
    }

    func testAppearanceModes() {
        XCTAssertEqual(AnimuseAppearance.dark.colorScheme, .dark)
        XCTAssertEqual(AnimuseAppearance.light.colorScheme, .light)
        XCTAssertNil(AnimuseAppearance.system.colorScheme)
        XCTAssertEqual(AnimuseAppearance.allCases.count, 3)
    }

    func testMonochromeInterfaceAccent() throws {
        for hex in ["#5AC8FA", "#FF9F0A", "#000000", "#FFFFFF"] {
            let color = UIColor(Theme.monochromeAccent(hex))
            for style in [UIUserInterfaceStyle.dark, .light] {
                let resolved = color.resolvedColor(with: UITraitCollection(userInterfaceStyle: style))
                var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
                XCTAssertTrue(resolved.getRed(&r, green: &g, blue: &b, alpha: &a))
                XCTAssertEqual(r, g, accuracy: 0.002)
                XCTAssertEqual(g, b, accuracy: 0.002)
                if style == .dark { XCTAssertGreaterThanOrEqual(r, 0.718) }
                else { XCTAssertLessThanOrEqual(r, 0.282) }
                XCTAssertEqual(a, 1, accuracy: 0.002)
            }
        }
    }

    func testConfigValidation() throws {
        let sample = try PhoneLiveConfig.decode(Data(PhoneLiveConfig.sample.utf8))
        XCTAssertEqual(sample.brushWidth, 16)
        XCTAssertEqual(sample.onionOpacity, 0.35)
        XCTAssertEqual(try PhoneLiveConfig.decode(JSONEncoder().encode(sample)), sample)
        for bad in [
            #"{"schemaVersion":2}"#,
            #"{"schemaVersion":1,"apiKey":"secret"}"#,
            #"{"schemaVersion":1,"cloudBaseURL":"https://example.com"}"#,
            #"{"schemaVersion":1,"onionOpacity":2}"#,
            #"{"schemaVersion":1,"brushWidth":0}"#,
            #"{"schemaVersion":1,"accentHex":"red"}"#,
            #"{"schemaVersion":1,"suggestions":[]}"#
        ] { XCTAssertThrowsError(try PhoneLiveConfig.decode(Data(bad.utf8))) }
        XCTAssertThrowsError(try PhoneLiveConfig.decode(Data(repeating: 0, count: PhoneLiveConfig.maximumBytes + 1)))
        XCTAssertNoThrow(try PhoneLiveConfig.approvedURL("https://example.com/config.json"))
        XCTAssertThrowsError(try PhoneLiveConfig.approvedURL("http://example.com/config"))
        XCTAssertThrowsError(try PhoneLiveConfig.approvedURL("https://user:pass@example.com/config"))
        XCTAssertThrowsError(try PhoneLiveConfig.approvedURL("https://example.com/config?key=secret"))
    }

    func testCrashJournalRecoveryAndRetention() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let journal = PhoneCrashJournal(directory: dir)
        try journal.recoverPrevious()
        try journal.markActive()
        try journal.markInactive()
        try journal.recoverPrevious()
        XCTAssertTrue(try journal.reports().isEmpty)
        try journal.markActive()
        let next = PhoneCrashJournal(directory: dir)
        try next.recoverPrevious()
        XCTAssertEqual(try next.reports().map(\.lastPathComponent), ["previous-session.txt"])
        for _ in 0..<7 { try next.recordDiagnostic(Data("{}".utf8)) }
        XCTAssertEqual(try next.reports().count, 6)
        try next.clearReports()
        XCTAssertTrue(try next.reports().isEmpty)
    }
}
