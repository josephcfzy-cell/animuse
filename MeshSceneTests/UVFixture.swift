import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// Two islands share the animated v3 but not its UV; face 2 uses relative
/// indices. The path-like material comments must not leave the import boundary.
enum StudioUVFixture {
    static let input = """
    mtllib PRIVATE-NOT-OPENED.mtl
    v -1 -1 0
    v 1 -1 0
    v 1 1 0
    v -1 1 0
    vt 0 0
    vt 0.44 0
    vt 0.44 1
    vt 0.56 0
    vt 1 1
    vt 0.56 1
    usemtl PRIVATE-NOT-OPENED
    f 1/1/1 2/2/1 3/3/1
    f -4/-3 -2/-2 -1/-1
    """
    static let prompt = "网格贴图 风帆 0 源 云纹；三维场景 风帆 0 tile 1；三维场景 风帆 0 uvx 0.17；三维场景 风帆 0 uscale 1.6；三维场景 风帆 0 vscale 0.9；三维场景 风帆 0 uvturn 7；三维场景 风帆 0 opacity 0.65"
    static let wire = #"""
    {"actions":[{"preset":"mesh_map","target":"风帆","from":0,"switchTo":"云纹"},
    {"preset":"mesh_scene","target":"风帆","from":0,"shape":"tile","value":1},
    {"preset":"mesh_scene","target":"风帆","from":0,"shape":"uvx","value":0.17},
    {"preset":"mesh_scene","target":"风帆","from":0,"shape":"uscale","value":1.6},
    {"preset":"mesh_scene","target":"风帆","from":0,"shape":"vscale","value":0.9},
    {"preset":"mesh_scene","target":"风帆","from":0,"shape":"uvturn","value":7},
    {"preset":"mesh_scene","target":"风帆","from":0,"shape":"opacity","value":0.65}]}
    """#
    static func source(frames: Int = 7) throws -> Project {
        var p = Project(name:"光帆 · UV 接缝")
        p.fps = 24; p.duration = 1
        p.canvasWidth = 384; p.canvasHeight = 384
        p.transparentBackground = false; p.backgroundHex = "#142239"
        var ramp = [UInt8]()
        for y in 0..<32 {
            for x in 0..<32 {
                ramp += [UInt8(x*8),UInt8(y*8),UInt8((x/4+y/4)%2 == 0 ? 32 : 217),255]
            }
        }
        let png = try SequencePNG.encodeStraight(ramp,width:32,height:32,color:.linearSRGB)
        let a = Asset(name:"PRIVATE-NOT-OPENED.png",pngBase64:png.base64EncodedString())
        p.assets = [a]
        p.layers = [Layer(name:"云纹",kind:.image,visible:false,assetID:a.id,pivot:Vec2(192,192),
                          bounds:Rect(center:Vec2(192,192),size:Vec2(192,192)))]
        var model = try MeshStage.obj(Data(input.utf8))
        model.color = "#FFFFFF"; model.side = 192; model.frames = frames
        model.yaw = -28; model.pitch = 0; model.spin = 62
        try model.setVertexKey(object:0,vertex:2,frame:frames-1,offset:.init(0,0.1,0.23))
        try model.bake(name:"风帆",in:&p)
        return p
    }

    static func edited(_ p: Project) throws -> MeshStage {
        var result = p.layers[1].meshStage!
        try result.setSurface(.snapshot(p.layers[0].id,in:p),on:0)
        for (k,v) in [("tile",1.0),("uvx",0.17),("uscale",1.6),("vscale",0.9),("uvturn",7),("opacity",0.65)] {
            try result.setSceneValue(object:0,channel:k,value:v)
        }
        return result
    }

    static func write(_ p: Project,_ dir: URL,_ name: String) throws -> Project {
        try FileManager.default.createDirectory(at:dir,withIntermediateDirectories:true)
        let url = dir.appendingPathComponent(name+".animuse-pack")
        try ProjectPack.save(p,audioURL:nil,to:url)
        let reopened = try ProjectPack.load(Data(contentsOf:url)).0
        let html = HTMExport.encode(project:reopened,audio:nil,options:.init(fps:p.fps))
        try Data(html.utf8).write(to:dir.appendingPathComponent(name+".html"))
        return reopened
    }
}

#if ANIMUSE_CONTROLLER_HOST
extension StudioChatTests {
    @MainActor static func uvProof(session:URLSession,evidence:URL?) async throws {
        let prior = failures.count
        let source = try StudioUVFixture.source(frames:2)
        let command = StudioUVFixture.prompt
        let expected = try PlanParser.parse(StudioUVFixture.wire)
        let local = try await builtin(command,source)
        check(expected.actions.count == 7 && local.actions == expected.actions,
              "C07 local request routed to all map and material controls: " + local.reply)
        var manual = source
        let target = manual.layers[1].id
        let stage = try StudioUVFixture.edited(source)
        try stage.bake(name:"风帆",replacing:target,in:&manual)
        let context = PlannerContext(project:source)
        let brief = StudioDeviceBrief.make(prompt:command,context:context)?.instructions ?? ""
        check(brief.contains("mesh_map:") && brief.contains("mesh_scene:") && brief.contains("uvturn"),"C07 on-device contract")
        let system = CloudPlanner.systemPrompt(context:context)
        check(!system.contains("PRIVATE-NOT-OPENED") && !system.contains("iVBOR"),"C07 no material or texture bytes on wire")
        for provider in [CloudProvider.openAI,.anthropic] {
            let endpoint = CloudPlanner(baseURL:"https://example.invalid/craft-uv16/v1",apiKey:"fixture",
                                        model:"fixture",provider:provider,session:session)
            let plan = try await endpoint.plan(prompt:command,context:context)
            let tx = await PreparedPlan.prepareForEditor(plan,project:source,at:0)
            check(plan.actions == expected.actions && tx.effects.isEmpty && tx.editedProject?.layer(target)?.meshStage == manual.layer(target)?.meshStage,
                  "C07 simulated provider and editor same coordinates, settings and pixels: " + (tx.failure ?? plan.reply))
        }
        for chat in [true,false] {
            let vm = AppModel()
            vm.project = source
            func send(_ text:String) async {
                if chat { await vm.sendChat(text) } else { await vm.generateAnimation(text,inChat:false) }
            }
            if chat {
                await send("网格贴图 风帆 0 源 云纹")
                guard let cancelled = vm.pendingStudioReview else { check(false,"C07 missing cancel preview"); return }
                vm.finishStudioReview(cancelled,apply:false)
                vm.finishStudioReview(cancelled,apply:true)
                check(vm.project == source && !vm.history.canUndo,"C07 cancel/nonreplay")
                await send("三维场景 风帆 0 uvturn 7")
                guard let stale = vm.pendingStudioReview else { check(false,"C07 missing stale preview"); return }
                vm.revision += 1
                vm.finishStudioReview(stale,apply:true)
                check(vm.project == source && !vm.history.canUndo,"C07 reject stale approval")
            }
            await send(command)
            guard let review = vm.pendingStudioReview else { check(false,"C07 missing controller proposal: " + vm.notices.joined()); return }
            check(review.plan.actions == expected.actions && vm.project == source && !vm.history.canUndo,"C07 preview does not edit original")
            vm.finishStudioReview(review,apply:true)
            guard let receipt = vm.lastStudioReceipt else { check(false,"C07 missing receipt"); return }
            let accepted = vm.project
            check(receipt.tools == expected.actions.map(\.preset) && vm.history.undoStack.count == 1 &&
                  accepted.layer(target)?.meshStage == manual.layer(target)?.meshStage && accepted.layers[0] == source.layers[0],
                  "C07 controller commit = manual rebake")
            await send("检查三维场景")
            guard let read = vm.pendingStudioHandoff, case .inspection(let details) = read.kind else {
                check(false,"C07 missing inspection"); return
            }
            check(["UV=obj","faces=2/2","uvx=0.17","opacity=0.65","tile=1.0"].allSatisfy(details.contains) &&
                  !details.contains("PRIVATE-NOT-OPENED") && !details.contains("iVBOR"),"C07 read actual settings: "+details)
            vm.finishStudioHandoff(read,confirm:false)
            if let folder = evidence?.appendingPathComponent("C07"),chat {
                let reopened = try StudioUVFixture.write(accepted,folder,"Accepted")
                check(reopened == accepted,"C07 verified pack")
                try Data(receipt.json.utf8).write(to:folder.appendingPathComponent("Receipt.json"))
                try Data(StudioUVFixture.wire.utf8).write(to:folder.appendingPathComponent("Actions.json"))
                try Data((command+"\n"+details).utf8).write(to:folder.appendingPathComponent("Request.txt"))
            }
            await send("解除网格贴图 风帆 0")
            guard let removal = vm.pendingStudioReview else { check(false,"C07 missing unmap"); return }
            vm.finishStudioReview(removal,apply:true)
            let primary = vm.project.layer(target)?.meshStage?.scene?.primary
            check(primary?.map == nil && primary?.atlas == stage.scene?.primary.atlas,"C07 unmap retains embedded UV")
            await send("撤销")
            check(vm.project == accepted,"C07 undo unmap")
            await send("撤销")
            check(vm.project == source && !vm.history.canUndo && vm.history.redo(current:source,time:0)?.0 == accepted,"C07 undo and redo original transaction")
        }
        for (channel,value) in [("uvx",65.0),("tile",0.5),("opacity",1.2),("uvturn",361.0)] {
            var bad = expected
            bad.actions[2].shape = channel; bad.actions[2].value = value
            let tx = PreparedPlan(bad,project:source,at:0)
            check(tx.editedProject == nil && tx.effects.isEmpty,"C07 reject invalid " + channel)
        }
        if failures.count == prior {
            print("PASS C07 AI: mesh_map + 6 mesh_scene settings in chat and advanced, compared to manual and two mock transports; preview, cancel, stale, inspect, unmap, undo and redo.")
        }
    }
}
#endif
