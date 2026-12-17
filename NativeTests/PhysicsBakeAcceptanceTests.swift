import XCTest
@testable import Animuse

/// No CPU fallback: a missing Metal renderer is an explicit failure.
final class PhysicsBakeAcceptanceTests: XCTestCase {
    private func review(_ request:String, preset:String, project p:Project) async throws -> Project {
        let plan = try XCTUnwrap(StudioPhrases.plan(request))
        XCTAssertEqual(plan.actions.map(\.preset),[preset])
        let prepared = await PreparedPlan.prepareForEditor(plan,project:p,at:0)
        let id = UUID()
        let ticket = try XCTUnwrap(StudioReview(prepared,original:p,epoch:id,revision:2,request:request,
                                                at:0,inChat:true,wasPlaying:false))
        var history = History()
        XCTAssertNil(ticket.accept(current:p,time:0,epoch:id,revision:3,history:&history))
        XCTAssertFalse(history.canUndo)
        let accepted = try XCTUnwrap(ticket.accept(current:p,time:0,epoch:id,revision:2,history:&history))
        XCTAssertEqual(accepted,ticket.proposed)
        XCTAssertEqual(history.undo(current:accepted,time:0)?.0,p)
        XCTAssertEqual(history.redo(current:p,time:0)?.0,accepted)
        let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".animuse-pack")
        defer { try? FileManager.default.removeItem(at:file) }
        try ProjectPack.save(accepted,audioURL:nil,to:file)
        let restored = try ProjectPack.load(Data(contentsOf:file)).0
        XCTAssertEqual(restored,accepted)
        return restored
    }

    func testOpenBoundaryPromptAndNativeBake() async throws {
        var p = Project(name:"Open stage")
        p.canvasWidth = 320; p.canvasHeight = 180; p.fps = 24; p.duration = 2
        let c = Vec2(290,80)
        let drawing = VectorArt(shapes:[VectorShape(fillHex:"#FF0000",commands:Shapes.circle(center:c,r:10))])
        let layer = Layer(name:"飞球",kind:.vector,art:drawing,pivot:c,bounds:drawing.bounds)
        p.layers = [layer]
        let base = "刚体碰撞 飞球 0到24帧 风0 重力0 反弹1 摩擦0 圆:1:120:0"
        let open = try XCTUnwrap(StudioPhrases.plan(base+" 边界开放舞台")?.actions.first)
        XCTAssertEqual(open.side,"open")
        XCTAssertEqual(StudioDynamics.Arguments(.rigid,open)?.rigidBoundary,.open)
        XCTAssertTrue(StudioDynamics.rigid.requiresExactRequest(open))
        var forged = open; forged.side = "unknown"
        XCTAssertNil(StudioDynamics.Arguments(.rigid,forged))
        let result = try await review(base+" 边界开放舞台",preset:"rigid_bake",project:p)
        let pose = Pose(project:result,time:1)
        XCTAssertEqual(try XCTUnwrap(pose.layerTransform[layer.id]).apply(c).x,410,accuracy:1e-6)
        let closed = try await review(base,preset:"rigid_bake",project:p)
        XCTAssertLessThan(try XCTUnwrap(Pose(project:closed,time:1).layerTransform[layer.id]).apply(c).x,310)
        let floor = try XCTUnwrap(StudioPhrases.plan(base+" 边界仅地面")?.actions.first)
        XCTAssertEqual(StudioDynamics.Arguments(.rigid,floor)?.rigidBoundary,.floor)
    }

    func testAgentCannotSubstituteRigidBoundary() throws {
        var p = Project(name:"Boundary policy")
        p.canvasWidth = 320; p.canvasHeight = 180; p.fps = 24; p.duration = 2
        let c = Vec2(290,80)
        let art = VectorArt(shapes:[VectorShape(fillHex:"#FF0000",commands:Shapes.circle(center:c,r:10))])
        p.layers = [Layer(name:"飞球",kind:.vector,art:art,pivot:c,bounds:art.bounds)]
        let request = "刚体碰撞 飞球 0到24帧 风0 重力0 反弹1 摩擦0 圆:1:120:0 边界开放舞台"
        var agent = AnimationAgent.Stage(project:p,goal:request,at:0)
        func call(_ id:String,_ name:String,_ args:[String:Any]) throws -> StudioToolCall {
            try StudioToolCall(id:id,name:name,arguments:args)
        }
        _ = agent.read(try call("inspect","inspect_project",["kind":"scene","page":1]))
        let description = agent.read(try call("describe1","describe_tool",["id":"rigid_bake","page":1]))
        let pages = try XCTUnwrap(description["pages"] as? Int)
        if pages > 1 {
            for page in 2...pages {
                _ = agent.read(try call("describe"+String(page),"describe_tool",["id":"rigid_bake","page":page]))
            }
        }
        let common:[String:Any] = ["preset":"rigid_bake","target":"飞球","from":0,"to":24,
            "x":0,"y":0,"value":1,"moveX":0,"text":"circle:1:120:0"]
        func apply(_ id:String,_ object:[String:Any]) throws -> StudioToolCall {
            let json = try JSONSerialization.data(withJSONObject:object)
            return try call(id,"apply_edit",["action_json":String(decoding:json,as:UTF8.self)])
        }
        XCTAssertNil(agent.prepare(try apply("closed",common)))
        var wrong = common; wrong["side"] = "floor"
        XCTAssertNil(agent.prepare(try apply("floor",wrong)))
        var exact = common; exact["side"] = "open"
        let accepted = try XCTUnwrap(agent.prepare(try apply("open",exact)))
        XCTAssertEqual(accepted.actions.first?.side,"open")
        XCTAssertEqual(agent.draft,p)
    }

    func testAgentJointCannotBeDroppedOrReplaced() async throws {
        var p = Project(name:"Constrained pair")
        p.canvasWidth = 320; p.canvasHeight = 180; p.fps = 24; p.duration = 2
        for i in 0...1 {
            let c = Vec2(i == 0 ? 92 : 172,90)
            let art = VectorArt(shapes:[VectorShape(fillHex:"#FF0000",commands:Shapes.circle(center:c,r:10))])
            p.layers.append(Layer(name:i == 0 ? "轻球":"重球",kind:.vector,order:i,art:art,pivot:c,bounds:art.bounds))
        }
        let prompt = "刚体碰撞 轻球,重球 0到24帧 风0 重力0 反弹0 摩擦0 圆:1:80:0 圆:3:0:0 定长杆"
        var agent = AnimationAgent.Stage(project:p,goal:prompt,at:0)
        func call(_ id:String,_ name:String,_ args:[String:Any]) throws -> StudioToolCall {
            try StudioToolCall(id:id,name:name,arguments:args)
        }
        _ = agent.read(try call("inspect","inspect_project",["kind":"scene","page":1]))
        let first = agent.read(try call("describe1","describe_tool",["id":"rigid_bake","page":1]))
        let pages = try XCTUnwrap(first["pages"] as? Int)
        if pages > 1 {
            for page in 2...pages {
                _ = agent.read(try call("describe"+String(page),"describe_tool",["id":"rigid_bake","page":page]))
            }
        }
        func apply(_ id:String,_ mode:String) throws -> StudioToolCall {
            var obj:[String:Any] = ["preset":"rigid_bake","target":"轻球","switchTo":"重球",
                "from":0,"to":24,"x":0,"y":0,"value":0,"moveX":0,"text":"circle:1:80:0 circle:3:0:0"]
            if !mode.isEmpty { obj["shape"] = mode }
            let json = try JSONSerialization.data(withJSONObject:obj)
            return try call(id,"apply_edit",["action_json":String(decoding:json,as:UTF8.self)])
        }
        XCTAssertNil(agent.prepare(try apply("dropped","")))
        XCTAssertNil(agent.prepare(try apply("substituted","rope")))
        let exact = try XCTUnwrap(agent.prepare(try apply("exact","rod")))
        XCTAssertEqual(exact.actions.first?.shape,"rod")
        XCTAssertEqual(agent.draft,p)
        let next = try await review(prompt,preset:"rigid_bake",project:p)
        for layer in next.layers {
            XCTAssertEqual(layer.anim.x.keys.count,25)
            XCTAssertEqual(layer.anim.x.value(at:1),20,accuracy:1e-6)
        }
    }

    func testCollisionPromptPackAndMetal() async throws {
        var p = Project(name:"Rigid test")
        p.canvasWidth = 320; p.canvasHeight = 180; p.fps = 24; p.duration = 2
        p.transparentBackground = true
        for i in 0...1 {
            let c = Vec2(i == 0 ? 92 : 172,90)
            let shape = VectorShape(fillHex:i == 0 ? "#FF0000" : "#0000FF",commands:Shapes.circle(center:c,r:10))
            let art = VectorArt(shapes:[shape])
            p.layers.append(Layer(name:i == 0 ? "红球":"蓝球",kind:.vector,order:i,art:art,pivot:c,bounds:art.bounds))
        }
        let gap = p.layers[1].bounds.minX - p.layers[0].bounds.maxX
        let request = "刚体碰撞 红球,蓝球 0到24帧 风0 重力0 反弹1 摩擦0 圆:1:120:0 圆:1:0:0"
        let result = try await review(request,preset:"rigid_bake",project:p)
        let renderer = try XCTUnwrap(Renderer.make())
        renderer.prepare(project:result)
        for f in 0...24 {
            let t = result.frameClock.seconds(f)
            let frame = try XCTUnwrap(renderer.renderBGRA(project:result,time:t,width:320,height:180))
            let x = [92+min(gap,t*120),172+max(0,t*120-gap)]
            for i in 0...1 {
                let k = (90*320+Int(x[i]))*4, channel = i == 0 ? 2 : 0
                XCTAssertGreaterThan(frame[k+channel],240)
                XCTAssertLessThan(frame[k+2-channel],10)
                XCTAssertGreaterThan(frame[k+3],240)
            }
        }
    }
}

extension PhysicsBakeAcceptanceTests {
    func testDelayedSpringPromptPackAndMetal() async throws {
        var p = Project(name:"Spring test")
        p.canvasWidth = 320; p.canvasHeight = 180; p.fps = 24; p.duration = 2
        p.transparentBackground = true
        var a = Bone(name:"主动",head:Vec2(48,40),length:40)
        let b = Bone(name:"浮标",head:Vec2(48,118),length:40)
        a.anim.x.keys = [.init(time:0,value:0,easing:.linear),.init(time:0.5,value:96,easing:.linear)]
        a.anim.rotation.keys = [.init(time:0,value:0,easing:.linear),.init(time:0.5,value:15,easing:.linear)]
        a.anim.scaleX.keys = [.init(time:0,value:1,easing:.linear),.init(time:0.5,value:1.4,easing:.linear)]
        p.bones = [a,b]
        let shape = VectorShape(fillHex:"#FF0000",commands:Shapes.rect(Rect(center:Vec2(68,118),size:Vec2(40,14))))
        let drawing = VectorArt(shapes:[shape])
        p.layers = [Layer(name:"标记",kind:.vector,art:drawing,bounds:drawing.bounds,boundBoneIDs:[b.id],bindingMode:.rigid)]
        let request = "骨骼弹性 浮标 源 主动 全部 0到24帧 错帧2 增益1 质量1 刚度144 阻尼0.6 风0 重力120"
        let result = try await review(request,preset:"spring_bake",project:p)
        let renderer = try XCTUnwrap(Renderer.make())
        renderer.prepare(project:result)
        for f in 0...24 {
            let t = result.frameClock.seconds(f)
            let expected = try XCTUnwrap(Pose(project:result,time:t).boneWorld[b.id]).apply(Vec2(20,0))
            let frame = try XCTUnwrap(renderer.renderBGRA(project:result,time:t,width:320,height:180))
            let coords = [Int(expected.x),Int(expected.y)]
            guard (0..<320).contains(coords[0]), (0..<180).contains(coords[1]) else { XCTFail("Unexpected position"); return }
            let k = (coords[1]*320+coords[0])*4
            XCTAssertGreaterThan(frame[k+2],240)
            XCTAssertGreaterThan(frame[k+3],240)
            if f == 24 {
                XCTAssertGreaterThan(expected.x,155)
                XCTAssertLessThan(frame[(118*320+68)*4+3],10)
            }
        }
    }
}
