import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

extension StudioChatTests {
    static let workspaceScripts:[(id:String,prompt:String,wire:String)] = [
        ("stage","吸附图层 云,星 1秒 grid16；新建隔离组 灯光 成员 暖光,辉光；隔离合成 灯光 滤色 1秒 不透明度0.6；物理景深 焦距50 光圈2.8 感光面36；光斑光阑 6片 旋转15 宽高比1.25；制作标注 云,星 标签 夜景,前景 色标 蓝色 注释 检查月光交界；定位引用组 引用 · 主角 1秒 位移24,0 缩放0.8 旋转5 不透明度1；分段恢复 2秒",#"""
        {"actions":[
          {"preset":"layer_snap","target":"云,星","from":1,"shape":"grid16"},
          {"preset":"group_create","target":"灯光","switchTo":"暖光,辉光"},
          {"preset":"group_composite","target":"灯光","shape":"screen","from":1,"opacity":0.6},
          {"preset":"depth_lens","target":"camera","from":50,"to":2.8,"value":36},
          {"preset":"depth_iris","target":"camera","value":6,"rotate":15,"scaleX":1.25},
          {"preset":"layer_metadata","target":"云,星","shape":"blue","switchTo":"夜景,前景","text":"检查月光交界"},
          {"preset":"link_place","target":"引用 · 主角","from":1,"x":24,"y":0,"scaleX":0.8,"rotate":5,"opacity":1},
          {"preset":"render_checkpoint","target":"project","value":2}
        ]}
        """#),
        ("reel","蒙版堆栈 灯光 云 添加:正常:0.8；隔离合成 灯光 柔光 2秒 保留透明度；控制骨标牌 头 骨色 #FFA033 标牌 视线；光圈键 0秒 2.8 线性；光圈键 2秒 8 缓出；延长片长 17280帧",#"""
        {"actions":[
          {"preset":"mask_stack","target":"灯光","switchTo":"云","text":"add:normal:0.8"},
          {"preset":"group_composite","target":"灯光","shape":"soft-light","from":2,"opacity":-1},
          {"preset":"bone_label","target":"头","color":"#FFA033","text":"视线"},
          {"preset":"aperture_key","target":"camera","from":0,"value":2.8,"ease":"linear"},
          {"preset":"aperture_key","target":"camera","from":2,"value":8,"ease":"easeOut"},
          {"preset":"extend_reel","target":"project","value":17280}
        ]}
        """#),
        ("unbind","清除蒙版堆栈 灯光；恢复穿透 灯光；删除光圈键 2秒；恢复高斯散焦；清除制作标注 云,星；引用组转本地 引用 · 主角；清除分段恢复",#"""
        {"actions":[
          {"preset":"mask_clear","target":"灯光"},
          {"preset":"group_passthrough","target":"灯光"},
          {"preset":"aperture_remove","target":"camera","from":2},
          {"preset":"depth_gaussian","target":"camera"},
          {"preset":"layer_metadata_clear","target":"云,星"},
          {"preset":"link_local","target":"引用 · 主角"},
          {"preset":"render_checkpoint_clear","target":"project"}
        ]}
        """#),
        ("snap","吸附节点 云 1秒 形状0 命令0 锚点 grid16",#"""
        {"actions":[{"preset":"point_snap","target":"云","from":1,"to":0,"value":0,"shape":"anchor","switchTo":"grid16"}]}
        """#),
        ("rig-make","新建实时角色引用 《狐狸骨架》 命名《狐影》 1秒 位移42,3 缩放1 旋转0 不透明度1",#"""
        {"actions":[{"preset":"link_live_rig","target":"狐狸骨架","text":"狐影","shape":"place","from":1,"x":42,"y":3,"scaleX":1,"rotate":0,"opacity":1}]}
        """#),
        ("rig-key","角色引用骨骼键 《狐影》 原骨《前腿》 第24帧 旋转 38",#"""
        {"actions":[{"preset":"link_rig_bone_key","target":"狐影","switchTo":"前腿","shape":"rotation","from":24,"value":38}]}
        """#),
        ("rig-delete","角色引用骨骼删键 《狐影》 原骨《前腿》 第24帧 旋转",#"""
        {"actions":[{"preset":"link_rig_bone_delete","target":"狐影","switchTo":"前腿","shape":"rotation","from":24}]}
        """#),
        ("rig-follow","角色引用骨骼恢复跟随 《狐影》 原骨《前腿》 旋转",#"""
        {"actions":[{"preset":"link_rig_bone_follow","target":"狐影","switchTo":"前腿","shape":"rotation"}]}
        """#),
        ("rig-layer-key","角色引用图层键 《狐影》 原层《狐爪》 第24帧 不透明度 0.35",#"""
        {"actions":[{"preset":"link_rig_layer_key","target":"狐影","switchTo":"狐爪","shape":"opacity","from":24,"value":0.35}]}
        """#),
        ("rig-layer-delete","角色引用图层删键 《狐影》 原层《狐爪》 第24帧 不透明度",#"""
        {"actions":[{"preset":"link_rig_layer_delete","target":"狐影","switchTo":"狐爪","shape":"opacity","from":24}]}
        """#),
        ("rig-layer-follow","角色引用图层恢复跟随 《狐影》 原层《狐爪》 不透明度",#"""
        {"actions":[{"preset":"link_rig_layer_follow","target":"狐影","switchTo":"狐爪","shape":"opacity"}]}
        """#),
        ("rig-vis-key","角色引用显隐键 《狐影》 原层《狐爪》 第24帧 隐藏",#"""
        {"actions":[{"preset":"link_rig_visibility_key","target":"狐影","switchTo":"狐爪","shape":"hide","from":24}]}
        """#),
        ("rig-vis-delete","角色引用显隐删键 《狐影》 原层《狐爪》 第24帧",#"""
        {"actions":[{"preset":"link_rig_visibility_delete","target":"狐影","switchTo":"狐爪","from":24}]}
        """#),
        ("rig-vis-follow","角色引用显隐恢复跟随 《狐影》 原层《狐爪》",#"""
        {"actions":[{"preset":"link_rig_visibility_follow","target":"狐影","switchTo":"狐爪"}]}
        """#),
        ("rig-drawing-key","角色引用换画键 《狐影》 原层《嘴形》 第24帧 子稿《张嘴》",#"""
        {"actions":[{"preset":"link_rig_drawing_key","target":"狐影","switchTo":"嘴形","text":"张嘴","from":24}]}
        """#),
        ("rig-drawing-delete","角色引用换画删键 《狐影》 原层《嘴形》 第24帧",#"""
        {"actions":[{"preset":"link_rig_drawing_delete","target":"狐影","switchTo":"嘴形","from":24}]}
        """#),
        ("rig-drawing-follow","角色引用换画恢复跟随 《狐影》 原层《嘴形》",#"""
        {"actions":[{"preset":"link_rig_drawing_follow","target":"狐影","switchTo":"嘴形"}]}
        """#),
        ("rig-point-offset","角色引用节点偏移 《狐影》 原层《狐爪》 形状0 锚点1 偏移10,-4",#"""
        {"actions":[{"preset":"link_rig_point_offset","target":"狐影","switchTo":"狐爪","to":0,"value":1,"x":10,"y":-4}]}
        """#),
        ("rig-point-key","角色引用节点键 《狐影》 原层《狐爪》 形状0 锚点1 第24帧 偏移0,0",#"""
        {"actions":[{"preset":"link_rig_point_key","target":"狐影","switchTo":"狐爪","to":0,"value":1,"from":24,"x":0,"y":0}]}
        """#),
        ("rig-point-delete","角色引用节点删键 《狐影》 原层《狐爪》 形状0 锚点1 第24帧",#"""
        {"actions":[{"preset":"link_rig_point_delete","target":"狐影","switchTo":"狐爪","to":0,"value":1,"from":24}]}
        """#),
        ("rig-point-follow","角色引用节点恢复跟随 《狐影》 原层《狐爪》 形状0 锚点1",#"""
        {"actions":[{"preset":"link_rig_point_follow","target":"狐影","switchTo":"狐爪","to":0,"value":1}]}
        """#),
        ("rig-cubic-keys","角色引用节点键 《狐影》 原层《狐爪》 形状0 出柄1 第12帧 偏移8,-4；第24帧 偏移-4,8；第36帧 偏移0,0",#"""
        {"actions":[
          {"preset":"link_rig_point_key","target":"狐影","switchTo":"狐爪","to":0,"value":1,"shape":"controlOut","from":12,"x":8,"y":-4},
          {"preset":"link_rig_point_key","target":"狐影","switchTo":"狐爪","to":0,"value":1,"shape":"controlOut","from":24,"x":-4,"y":8},
          {"preset":"link_rig_point_key","target":"狐影","switchTo":"狐爪","to":0,"value":1,"shape":"controlOut","from":36,"x":0,"y":0}
        ]}
        """#),
        ("rig-cubic-follow","角色引用节点恢复跟随 《狐影》 原层《狐爪》 形状0 出柄1",#"""
        {"actions":[{"preset":"link_rig_point_follow","target":"狐影","switchTo":"狐爪","to":0,"value":1,"shape":"controlOut"}]}
        """#)
    ]
    static func workspaceReply(_ request:URLRequest) -> String {
        guard let path = request.url?.path,
              let script = workspaceScripts.first(where:{ path.contains("/workspace-" + $0.id + "/") }) else { return "[]" }
        var body = fixtureUploadBody(request) ?? Data()
        if body.isEmpty, let stream = request.httpBodyStream {
            stream.open(); defer { stream.close() }
            var buf = [UInt8](repeating:0,count:4096)
            while body.count < 600_000 {
                let n = stream.read(&buf,maxLength:buf.count)
                if n <= 0 { break }
                body.append(contentsOf:buf.prefix(n))
            }
        }
        let text = String(decoding:body,as:UTF8.self)
        guard !text.contains("SECRETSHOT"), !text.contains("LOCAL_NOTE"), !text.contains("iVBOR") else { return "[]" }
        if script.id == "reel" {
            guard ["group_composite 灯光 screen","layer_metadata 云 color=blue","render_checkpoint seconds=2","depth_iris blades=6","link_place 引用 · 主角 depth=1"].allSatisfy(text.contains),
                  !text.contains("检查月光交界") else {
                return #"{"actions":[],"reply":"missing committed stage"}"#
            }
        }
        return script.wire
    }
    static func workspaceFixture() throws -> Project {
        func project(_ name:String) -> Project {
            var p = Project(name:name)
            p.duration = 4; p.fps = 24; p.canvasWidth = 320; p.canvasHeight = 180
            p.backgroundHex = "#14274D"; p.transparentBackground = false
            return p
        }
        func circle(_ name:String,_ x:Double,_ y:Double,_ color:String,_ z:Int) -> Layer {
            let center = Vec2(x,y)
            let art = VectorArt(shapes:[VectorShape(fillHex:color,commands:Shapes.circle(center:center,r:19))])
            return Layer(name:name,kind:.vector,order:z,art:art,pivot:center,bounds:art.bounds,tags:["art"])
        }
        var mark = project("灯芯")
        mark.layers = [circle("灯芯",170,120,"#F4A65E",0)]
        var hero = project("主角")
        hero.layers = [circle("演员",185,125,"#CA5F89",0)]
        try LinkedScenes.attach(source:mark,sourceID:"SECRETSHOT-Mark",hostID:"SECRETSHOT-Hero",to:&hero)
        var p = project("海边 · 场景与合成")
        p.layers = [circle("云",37,34,"#7FDAFF",0),circle("星",75,54,"#FCCC60",1),
                    circle("暖光",115,62,"#B5485A",2),circle("辉光",133,71,"#6EC7E0",3)]
        p.bones = [Bone(name:"头",head:Vec2(123,88),length:21)]
        var leg = Bone(name:"前腿",head:Vec2(206,128),length:18)
        leg.anim.rotation.setKey(time:0,value:11)
        var fox = Layer(name:"狐狸骨架",kind:.group,order:4)
        var paw = circle("狐爪",212,137,"#EF9748",5)
        paw.parentID = fox.id; paw.boundBoneIDs = [leg.id]; paw.bindingMode = .rigid
        paw.anim.opacity.setKey(time:0,value:0.8)
        var mouth = Layer(name:"嘴形",kind:.switchLayer,parentID:fox.id,order:6)
        var closed = circle("闭嘴",206,105,"#9D6271",7)
        var opened = circle("张嘴",208,108,"#DC8298",8)
        closed.parentID = mouth.id; opened.parentID = mouth.id
        mouth.childIDs = [closed.id,opened.id]
        fox.childIDs = [paw.id,mouth.id]
        p.layers += [fox,paw,mouth,closed,opened]; p.bones.append(leg)
        p.layers[3].production = LayerProduction(tags:["LOCAL_NOTE"],note:"LOCAL_NOTE",color:nil)
        try LinkedScenes.attach(source:hero,sourceID:"SECRETSHOT-Hero",hostID:"SECRETSHOT-Host",to:&p)
        try ProjectFile.validate(p)
        return p
    }

    static func workspaceProof(session:URLSession) async throws -> Set<String> {
        let originalFailCount = failures.count
        let base = try workspaceFixture()
        let required = Set(StudioWorkspace.allCases.map(\.rawValue))
        var proven = required
        let out = ProcessInfo.processInfo.environment["ANIMUSE_WORKSPACE_EVIDENCE"].map { URL(fileURLWithPath:$0) }
        if let out {
            try FileManager.default.createDirectory(at:out,withIntermediateDirectories:true)
            try ProjectPack.save(base,audioURL:nil,to:out.appendingPathComponent("00-base.animuse-pack"))
        }
        for wire in [CloudProvider.openAI,.anthropic] {
            var p = base, history = History(), done = Set<String>(), snapshots = [base]
            let epoch = UUID()
            for (i,script) in workspaceScripts.enumerated() {
                let proofStart = failures.count
                let endpoint = CloudPlanner(baseURL:"https://example.invalid/workspace-\(script.id)/v1",apiKey:"fixture",model:"fixture",provider:wire,session:session)
                let label = "\(wire) \(script.id)"
                if script.id == "reel" {
                    let stale = try await endpoint.plan(prompt:script.prompt,context:PlannerContext(project:base))
                    check(stale.actions.isEmpty && stale.reply == "missing committed stage",label + " refuses stale input")
                }
                let expected = try PlanParser.parse(script.wire)
                let liveRig = expected.actions.first.flatMap { StudioWorkspace(rawValue:$0.preset) }?.alwaysReviewsLiveRig == true
                // Exercise real HTTP adapters for exact local commands by explicitly
                // selecting their contract; the normal composer keeps these local.
                let request = liveRig ? "仅用工具 " + expected.actions.map(\.preset).joined(separator:",") + "：" + script.prompt : script.prompt
                let plan = try await endpoint.plan(prompt:request,context:PlannerContext(project:p))
                let local = try await builtin(script.prompt,p)
                check(local.actions == expected.actions,label + " exact grammar \(local.actions.map(\.preset)) \(local.reply)")
                check(plan.actions == expected.actions,label + " transport \(plan.actions.map(\.preset)) \(plan.reply)")
                let tx = await PreparedPlan.prepareForEditor(plan,project:p,at:0)
                guard let review = StudioReview(tx,original:p,epoch:epoch,revision:i,request:script.prompt,at:0,inChat:true,wasPlaying:false) else {
                    check(false,label + " review unavailable \(tx.failure ?? "") \(tx.report.items.map(\.status))"); break
                }
                check(review.summary.count == expected.actions.count && tx.effects.isEmpty && StudioReview.required(plan,explicit:false),label + " preview all edits")
                check(review.accept(current:p,time:0,epoch:epoch,revision:i+1,history:&history) == nil &&
                      history.undoStack.count == i && StudioReceipt(review,result:p,revision:i) == nil,
                      label + " stale review blocked and original cannot issue receipt")
                guard let accepted = review.accept(current:p,time:0,epoch:epoch,revision:i,history:&history),
                      let receipt = StudioReceipt(review,result:accepted,revision:i+1),
                      receipt.tools == expected.actions.map(\.preset), receipt.matches(epoch,i+1),
                      !receipt.matches(epoch,i), !receipt.matches(UUID(),i+1) else { check(false,label + " exact revision-bound committed receipt"); break }
                let previous = p
                p = try ProjectFile.decode(JSONEncoder().encode(accepted))
                check(p == accepted && p == review.proposed && receipt.tools == expected.actions.map(\.preset),label + " exact round trip and receipt")
                try workspaceVerify(script.id,p,previous)
                snapshots.append(p)
                let file = FileManager.default.temporaryDirectory.appendingPathComponent("workspace-\(UUID().uuidString).animuse-pack")
                defer { try? FileManager.default.removeItem(at:file) }
                try ProjectPack.save(p,audioURL:nil,to:file)
                let data = try Data(contentsOf:file)
                let restored = try ProjectPack.load(data)
                check(restored.0 == p,label + " pack reopened")
                if failures.count == proofStart {
                    done.formUnion(receipt.tools)
                    if liveRig { print("PASS live-rig aggregate \(wire): \(receipt.tools.joined()) committed at revision \(receipt.revision) and reopened") }
                }
                if script.id == "snap", failures.count == originalFailCount, restored.0 == p,
                   receipt.tools == ["point_snap"] {
                    print("PASS D07 point_snap mock \(wire) + local parser · typed review, stale refusal, receipt, pack reopen and projected grid")
                }
                if let out, wire == .openAI {
                    let prefix = String(format:"%02d",i+1) + "-" + script.id
                    try data.write(to:out.appendingPathComponent(prefix + ".animuse-pack"))
                    try Data(receipt.json.utf8).write(to:out.appendingPathComponent(prefix + ".receipt.json"))
                    try Data(script.wire.utf8).write(to:out.appendingPathComponent(prefix + ".actions.json"))
                    try Data(script.prompt.utf8).write(to:out.appendingPathComponent(prefix + ".txt"))
                    if script.id == "stage" { try Data(StudioInventory.manifest(p).utf8).write(to:out.appendingPathComponent("Catalog.json")) }
                }
            }
            for prior in snapshots.dropLast().reversed() {
                check(history.undo(current:p,time:0)?.0 == prior,"\(wire) one undo for batch")
                p = prior
            }
            check(p == base && !history.canUndo && required.isSubset(of:done),"\(wire) missing workspace edits \(required.subtracting(done))")
            proven.formIntersection(done)
        }
        try workspaceRefusal(base)
        #if ANIMUSE_CONTROLLER_HOST
        try await workspaceController(base)
        #endif
        return proven
    }
    static func workspaceVerify(_ id:String,_ p:Project,_ prior:Project) throws {
        let g = StudioActions.exactLayer("灯光",in:p), cloud = StudioActions.exactLayer("云",in:p)
        switch id {
        case "rig-make","rig-key","rig-follow":
            guard p.liveRigReferences.count == 1, let link = p.liveRigReferences.first,
                  let wrapper = p.layer(link.groupID), let source = prior.layer(link.sourceLayerID),
                  let origin = link.bones.keys.first, let copy = link.bones[origin],
                  let before = prior.bone(origin), let original = p.bone(origin), let replica = p.bone(copy)
            else { check(false,"missing committed live reference or bone identity"); return }
            let frameTime = p.frameClock.seconds(24)
            check(wrapper.name == "狐影" && wrapper.anim.x.value(at:1) == 42 && wrapper.anim.y.value(at:1) == 3 &&
                  source.name == "狐狸骨架" && p.layer(source.id) == source &&
                  origin != copy && before.name == "前腿" && original == before &&
                  original.anim.rotation.value(at:frameTime) == 11,
                  "committed rig retains its separate placement and original source")
            if id == "rig-make" {
                check(prior.liveRigReferences.isEmpty && link.layers.count == 5 && link.bones.count == 1 &&
                      link.rigBoneChannelList.isEmpty && replica.anim.rotation.value(at:frameTime) == 11,
                      "creation materializes an inherited skeleton, not just a label")
            } else {
                let keyed = id == "rig-key"
                let previous = prior.liveRigReferences.first
                check(previous?.bones == link.bones && previous?.layers == link.layers && previous?.groupID == wrapper.id &&
                      previous?.rigBoneChannelList.count == (keyed ? 0 : 1) &&
                      link.rigBoneChannelList.count == (keyed ? 1 : 0) &&
                      (!keyed || (link.rigBoneChannelList.first?.source == origin &&
                                  link.rigBoneChannelList.first?.channel == .rotation)) &&
                      replica.anim.rotation.value(at:frameTime) == (keyed ? 38 : 11),
                      "same referenced bone changes just the private axis and then resumes inheritance")
            }
        case "rig-layer-key","rig-layer-follow":
            guard p.liveRigReferences.count == 1, let link = p.liveRigReferences.first,
                  let previous = prior.liveRigReferences.first,
                  let source = link.layers.keys.first(where:{ p.layer($0)?.name == "狐爪" }),
                  let copy = link.layers[source], let authored = p.layer(source), let replica = p.layer(copy),
                  let before = prior.layer(copy) else { check(false,"missing mapped original and reference artwork"); return }
            let keyed = id == "rig-layer-key"
            let t = p.frameClock.seconds(24)
            check(prior.layer(source) == authored && source != copy && previous.layers == link.layers &&
                  p.layer(link.groupID) == prior.layer(link.groupID) && previous.bones == link.bones && p.bones == prior.bones &&
                  authored.anim.opacity.value(at:t) == 0.8 && replica.art == before.art &&
                  replica.anim.x == before.anim.x && replica.anim.y == before.anim.y,
                  "live rig layer channel doesn't touch source, canvas placement, art, other channels or bones")
            check(previous.rigLayerChannelList.count == (keyed ? 0 : 1) &&
                  link.rigLayerChannelList.count == (keyed ? 1 : 0) &&
                  (!keyed || (link.rigLayerChannelList.first?.source == source &&
                              link.rigLayerChannelList.first?.channel == .opacity)) &&
                  replica.anim.opacity.value(at:t) == (keyed ? 0.35 : 0.8),
                  "only the mapped layer opacity changes and then follows the source again")
        case "rig-delete","rig-layer-delete":
            guard let link = prior.liveRigReferences.first else { check(false,"no private channels"); return }
            var manual = prior
            if id == "rig-delete", let row = link.rigBoneChannelList.first, row.track.keys.count == 2 {
                try manual.editRigReferenceChannel(link.groupID,sourceBone:row.source,channel:row.channel,
                                                   edit:.deleteKey(row.track.keys[1].id))
                check(p.liveRigReferences.first?.rigBoneChannelList.first?.track.keys == [row.track.keys[0]],
                      "only the exact second private bone key was removed")
            } else if id == "rig-layer-delete", let row = link.rigLayerChannelList.first, row.track.keys.count == 2 {
                try manual.editRigReferenceLayerChannel(link.groupID,sourceLayer:row.source,channel:row.channel,
                                                        edit:.deleteKey(row.track.keys[1].id))
                check(p.liveRigReferences.first?.rigLayerChannelList.first?.track.keys == [row.track.keys[0]],
                      "only the exact second private opacity key was removed")
            } else { check(false,"expected seeded frame zero and explicit frame 24"); return }
            check(p == manual,"scoped deletion matches the native editor and retains frame zero")
        case "rig-vis-delete":
            check(p.liveRigReferences.first?.rigVisibilityChannelList.first?.keys.count == 1,
                  "delete keeps the authoritative frame-zero visibility exposure")
        case "rig-vis-key","rig-vis-follow":
            guard let link = p.liveRigReferences.first, let old = prior.liveRigReferences.first,
                  let source = link.layers.keys.first(where:{ p.layer($0)?.name == "狐爪" }),
                  let original = p.layer(source), let replica = p.layer(link.layers[source])
            else { check(false,"missing original and private visibility target"); return }
            let keyed = id == "rig-vis-key"
            let frame = p.frameClock.seconds(24), before = p.frameClock.seconds(23)
            let pose = Pose(project:p,time:frame), lead = Pose(project:p,time:before)
            check(lead.isVisible(replica) && pose.isVisible(replica) == !keyed && pose.isVisible(original) &&
                  p.layer(source) == prior.layer(source) && p.layer(link.groupID) == prior.layer(link.groupID) &&
                  link.rigLayerChannelList == old.rigLayerChannelList && link.rigDrawingChannelList == old.rigDrawingChannelList &&
                  old.rigVisibilityChannelList.count == (keyed ? 0 : 1) &&
                  link.rigVisibilityChannelList.count == (keyed ? 1 : 0),
                  "only the mapped private layer steps off at frame 24 and resumes the original")
        case "rig-cubic-keys","rig-cubic-follow":
            let point = PointRef(shape:0,command:1,role:.controlOut)
            guard let link = p.liveRigReferences.first,
                  let source = link.layers.keys.first(where:{ p.layer($0)?.name == "狐爪" }),
                  let copy = link.layers[source], let original = p.layer(source)?.art
            else { check(false,"missing linked handle"); return }
            let keyed = id == "rig-cubic-keys"
            let nodes = LinkedScenes.liveRigPointOffsets(link.groupID,sourceLayer:source,in:p)
            check(nodes.map(\.point) == (keyed ? [point] : []) &&
                  (nodes.first?.control.keys ?? []).map(\.time) == (keyed ? [0,0.5,1,1.5] : []) &&
                  p.layer(source) == prior.layer(source) && p.bones == prior.bones,"only C1 is keyed and reset")
            let samples:[(Int,Vec2)] = [(0,.zero),(6,Vec2(4,-2)),(12,Vec2(8,-4)),(18,Vec2(2,2)),
                                        (24,Vec2(-4,8)),(30,Vec2(-2,4)),(36,.zero),(48,.zero)]
            for (frame,offset) in samples {
                let pose = p.layer(copy)?.vectorArt(at:p.frameClock.seconds(frame),samplingPaint:false)
                let points = pose.map { PointEditing.points(in:$0) } ?? []
                let start = PointEditing.points(in:original)
                check(points.count == start.count && zip(start,points).allSatisfy { a,b in
                    let delta = keyed && a.ref == point ? offset : .zero
                    return a.ref == b.ref && (a.position + delta).distance(to:b.position) < 1e-7
                },"reopened C1, C2 and endpoint geometry at frame \(frame)")
            }
        case "rig-point-key","rig-point-delete":
            let node = PointRef(shape:0,command:1,role:.anchor)
            guard let link = p.liveRigReferences.first,
                  let source = link.layers.keys.first(where:{ p.layer($0)?.name == "狐爪" }),
                  let copy = link.layers[source], let art = p.layer(source)?.art,
                  let rest = PointEditing.points(in:art).first(where:{ $0.ref == node })?.position,
                  let row = LinkedScenes.liveRigPointOffsets(link.groupID,sourceLayer:source,in:p)
                    .first(where:{ $0.point == node }), let keys = row.control.keys
            else { check(false,"missing referenced anchor timeline");return }
            let keyed = id == "rig-point-key"
            check(keys.map(\.time) == (keyed ? [0.0,1.0] : [0.0]) &&
                  keys.map(\.value) == (keyed ? [Vec2(10,-4),Vec2.zero] : [Vec2(10,-4)]) &&
                  p.layer(source) == prior.layer(source) && p.layer(link.groupID) == prior.layer(link.groupID) &&
                  p.bones == prior.bones, "key/delete retain frame-zero seed, original, wrapper and bones")
            for frame in [0,12,24,25] {
                let time=p.frameClock.seconds(frame)
                let offset=Vec2(10,-4) * (keyed ? max(0,1-time) : 1)
                let drawn=p.layer(copy)?.vectorArt(at:time,samplingPaint:false)
                    .flatMap { PointEditing.points(in:$0).first(where:{ $0.ref == node })?.position }
                check(drawn.map{ $0.distance(to:rest + offset) < 1e-8 } == true,
                      "live key/delete samples the materialized vector, not just override metadata")
            }
        case "rig-point-offset","rig-point-follow":
            let ref=PointRef(shape:0,command:1,role:.anchor)
            guard let link=p.liveRigReferences.first, let old=prior.liveRigReferences.first,
                  let source=link.layers.keys.first(where:{p.layer($0)?.name=="狐爪"}),
                  let copy=link.layers[source], let vector=p.layer(source)?.art, let replica=p.layer(copy)?.art,
                  let a=PointEditing.points(in:vector).first(where:{$0.ref==ref})?.position,
                  let b=PointEditing.points(in:replica).first(where:{$0.ref==ref})?.position
            else { check(false,"missing reviewed live rig source anchor");return }
            let offset=id=="rig-point-offset"
            check(p.layer(source)==prior.layer(source) && p.layer(link.groupID)==prior.layer(link.groupID) &&
                  LinkedScenes.liveRigPointOffset(link.groupID,sourceLayer:source,point:ref,in:p) == (offset ? Vec2(10,-4) : nil) &&
                  (a+(offset ? Vec2(10,-4) : Vec2(0,0))).distance(to:b)<1e-8 &&
                  old.rigBoneChannelList==link.rigBoneChannelList && old.rigLayerChannelList==link.rigLayerChannelList &&
                  old.rigDrawingChannelList==link.rigDrawingChannelList && old.rigVisibilityChannelList==link.rigVisibilityChannelList,
                  "only the requested anchor offset is applied or restored; prior link tracks remain intact")
        case "rig-drawing-delete":
            check(p.liveRigReferences.first?.rigDrawingChannelList.first?.keys.count == 1,
                  "delete keeps the authoritative frame-zero drawing exposure")
        case "rig-drawing-key","rig-drawing-follow":
            guard let link = p.liveRigReferences.first, let old = prior.liveRigReferences.first,
                  let source = link.layers.keys.first(where:{ p.layer($0)?.name == "嘴形" }),
                  let original = p.layer(source), original.childIDs.count == 2,
                  let replica = p.layer(link.layers[source])
            else { check(false,"missing original and private Switch group"); return }
            let keyed = id == "rig-drawing-key"
            let before = Pose(project:p,time:p.frameClock.seconds(23))
            let pose = Pose(project:p,time:p.frameClock.seconds(24))
            check(before.activeSwitchChild(replica)?.id == link.layers[original.childIDs[0]] &&
                  pose.activeSwitchChild(replica)?.id == link.layers[original.childIDs[keyed ? 1 : 0]] &&
                  pose.activeSwitchChild(original)?.id == original.childIDs[0] && original == prior.layer(source) &&
                  link.rigLayerChannelList == old.rigLayerChannelList && link.rigVisibilityChannelList == old.rigVisibilityChannelList &&
                  old.rigDrawingChannelList.count == (keyed ? 0 : 1) &&
                  link.rigDrawingChannelList.count == (keyed ? 1 : 0),
                  "only the mapped Switch changes native active drawing at frame 24 and follows the original after reset")
        case "snap":
            guard let l = cloud, let old = prior.layer(l.id) else { check(false,"missing snapped cloud"); return }
            let ref = PointRef(shape:0,command:0,role:.anchor)
            let position = try CanvasSnap.PointStage(l,pose:Pose(project:p,time:1)).location(ref)
            check(l.hasPointKeys && l.art == old.art && l.anim == old.anim && l.pointAnimation?.keys.map(\.time) == [0,1] &&
                  position.distance(to:CanvasSnap.Preset.grid16.point(position)) < 0.001,"reopened reviewed projected knot on film grid")
        case "stage":
            check(g?.isolatedGroup == true && g?.blendMode == .screen && g?.anim.opacity.value(at:1) == 0.6,"group isolation and opacity key")
            check(cloud?.anim.x.value(at:1) == -5 && cloud?.anim.y.value(at:1) == -2,"snap primary to 32,32")
            check(p.camera.multiplane?.photoDefocus?.iris?.blades == 6 && p.renderCheckpointSeconds == 2,"iris and checkpoint recipe")
            check(cloud?.production?.tags == ["夜景","前景"] && cloud?.tags == ["art"],"metadata preserves engine tags")
            check(p.linkedSceneList.first?.dependencyDepth == 1 && p.layer(p.linkedSceneList.first?.groupID)?.anim.x.value(at:1) == 24,"nested placement")
            let checks = [("检查组隔离","screen"),("检查光阑","blades=6"),("检查引用组","depth=1"),("检查分段渲染","2 秒"),("检查Moho兼容性","Moho"),("检查制作标注","夜景"),("检查图层 云","检查月光交界"),
                          ("筛选制作层 全部 标签 夜景,前景 色标 蓝色 类型 vector 显隐 可见 搜索 交界","命中 2 层"),
                          ("筛选制作层 任一 标签 夜景,黄昏 色标 - 类型 - 显隐 隐藏 搜索 -","命中 0 层")]
            for (q,part) in checks {
                guard let op = StudioDiscovery.localPlan(q)?.actions.first,
                      case let .inspection(text) = try StudioHandoff.resolve(op,project:p,playhead:1) else { check(false,"missing query \(q)"); continue }
                check(text.contains(part) && !text.contains("SECRETSHOT"),"local query \(q): \(text.prefix(120))")
            }
        case "reel":
            guard let bone = StudioActions.exactBone("头",in:p), let old = prior.bone(bone.id),
                  let action = StudioDiscovery.localPlan("检查控制骨标牌")?.actions.first,
                  case let .inspection(report) = try StudioHandoff.resolve(action,project:p,playhead:1)
            else { check(false,"bone label readback failed"); return }
            check(bone.controlLabel == "视线" && bone.colorHex == "#FFA033" && report.contains("视线") && bone.anim == old.anim && bone.tags == old.tags,"control label, color; name and rig unchanged")
            check(p.duration == 720 && p.renderCheckpointSeconds == 2 && g?.maskStencils.count == 1 && g?.blendMode == .softLight && g?.anim.opacity.keys.count == 1,"12-minute extension and masked group")
            check(p.camera.multiplane?.photoDefocus?.irisStops?.keys.count == 2 && p.camera.multiplane?.photoDefocus?.fNumber(at:1) == 5.4,"linear aperture pull")
            let late = try PlanParser.parse(#"[{"preset":"render_checkpoint","target":"project","value":60}]"#)
            let tx = PreparedPlan.baked(late, project: p, at: 710)
            let review = StudioReview(tx,original:p,epoch:UUID(),revision:0,request:"分段恢复 60秒",at:710,inChat:true,wasPlaying:false)
            check(review?.proposed.renderCheckpointSeconds == 60 && review?.proposed.duration == 720,"late playhead can review safely")
        case "unbind":
            check(p.camera.multiplane?.photoDefocus?.irisStops?.keys.count == 1 && p.camera.multiplane?.photoDefocus?.fNumber(at:2) == 2.8,"erase one stop, retain opening")
            check(g?.isolatedGroup == nil && g?.maskStencils.isEmpty == true && g?.anim.opacity.keys.count == 1,"pass-through preserves keys")
            check(p.camera.multiplane?.photoDefocus?.iris == nil && p.camera.multiplane?.photoDefocus?.focalMM == 50,"restore Gaussian retains calibration")
            check(p.linkedSceneList.isEmpty && p.layers.count == prior.layers.count && p.renderCheckpointSeconds == nil && cloud?.production == nil,"detach, retain art, clear local fields")
        default: break
        }
    }
    static func workspaceRefusal(_ p:Project) throws {
        for script in workspaceScripts {
            let proposal = try PlanParser.parse(script.wire)
            for a in proposal.actions {
                guard let op = StudioWorkspace(rawValue:a.preset) else { continue }
                check(op.valid(a),"workspace contract \(a.preset)")
                let brief = StudioDeviceBrief.make(prompt:a.preset,context:PlannerContext(project:p))
                check(brief?.instructions.contains(a.preset + ": " + op.spec) == true,"workspace device brief \(a.preset)")
                var forged = a; forged.svg = "file:///not-authorized"
                check(!op.valid(forged),"workspace rejects unrelated payload \(a.preset)")
                let values = try JSONSerialization.jsonObject(with:JSONEncoder().encode(a)) as! [String:Any]
                for k in op.requiredNumbers.map(\.rawValue) + ["sourceID","externalPath"] {
                    var d = values
                    if k == "sourceID" || k == "externalPath" { d[k] = "outside" } else { d.removeValue(forKey:k) }
                    let data = try JSONSerialization.data(withJSONObject:d)
                    check((try? JSONDecoder().decode(ActionSpec.self,from:data)) == nil,"strict workspace \(a.preset).\(k)")
                }
                if op.requiresExactRequest(a) {
                    check(StudioActions.checkedModelPlan(proposal,prompt:"检查一下").actions.isEmpty,"reject invented \(a.preset)")
                }
            }
        }
        let first = workspaceScripts[0], revised = first.prompt.replacingOccurrences(of:"检查月光交界",with:"未授权")
        let proposal = try PlanParser.parse(first.wire)
        check(StudioActions.checkedModelPlan(proposal,prompt:revised).actions.isEmpty,"do not let provider alter notes")
        for s in ["分段恢复 2秒；吸附节点 云 1秒 形状0 命令999 锚点 grid16","分段恢复 2秒；延长片长 12帧","分段恢复 2秒；定位引用组 不存在 1秒 位移1,2 缩放1 旋转1 不透明度1","分段恢复 2秒；光圈键 0秒 2.8 线性","分段恢复 2秒；制作标注 云,丢失 标签 新 色标 - 注释 -","分段恢复 2秒；新建隔离组 无效 成员 云,丢失"] {
            guard let plan = StudioPhrases.plan(s), plan.actions.count == 2 else { check(false,"negative grammar \(s)"); continue }
            let tx = PreparedPlan.baked(plan, project: p, at: 0)
            check(tx.report.items.first?.isOK == true && tx.failure != nil && tx.editedProject == nil && tx.effects.isEmpty,"workspace rollback \(s)")
        }
        for s in ["吸附节点 云 1秒 形状0 命令3 入柄 angle15 仅X","吸附节点 云 1秒 形状6000 命令3 锚点 grid16","分段恢复 601秒","光圈键 0秒 0.9 线性","光斑光阑 2片 旋转0 宽高比1","吸附图层 云,云 1秒 grid16","制作标注 云 标签 夜景 色标 蓝色 注释 file:///external"] {
            if let candidate = StudioPhrases.workspaceCommand(s), let op = StudioWorkspace(rawValue:candidate.preset) {
                check(!op.valid(candidate),"reject invalid workspace command \(s)")
            } else { check(true,"grammar denied \(s)") }
        }
    }
    #if ANIMUSE_CONTROLLER_HOST
    @MainActor static func workspaceController(_ p:Project) async throws {
        for chat in [true,false] {
            let vm = AppModel()
            vm.project = p
            func send(_ text:String) async {
                if chat { await vm.sendChat(text) } else { await vm.generateAnimation(text,inChat:false) }
            }
            let failureStart = failures.count
            var active = p
            let wingID = active.layers[0].id
            active.layers[0].boundBoneIDs = [active.bones[0].id]
            active.layers[0].planeDistance = 9
            active.bones[0].anim.rotation.setKey(time:0,value:3)
            try Camera3DEdit.key(.orbitYaw,8).apply(to:&active,at:0)
            try ProjectFile.validate(active)
            vm.project = active
            let knot = PointRef(shape:0,command:0,role:.anchor)
            let old = try CanvasSnap.PointStage(active.layers[0],pose:Pose(project:active,time:1)).location(knot)
            let snap = "吸附节点 云 1秒 形状0 命令0 锚点 grid16 仅X"
            await send(snap)
            guard let preview = vm.pendingStudioReview else { check(false,"missing point snap preview"); continue }
            check(vm.project == active && !vm.history.canUndo && preview.initialTime == 1,"point snap shows key before commit")
            vm.finishStudioReview(preview,apply:false)
            check(vm.project == active && !vm.history.canUndo,"point snap cancellation")
            await send(snap)
            guard let confirmed = vm.pendingStudioReview else { check(false,"missing second point snap preview"); continue }
            vm.finishStudioReview(confirmed,apply:true)
            check(vm.project == confirmed.proposed && vm.lastStudioReceipt?.tools == ["point_snap"] && vm.history.undoStack.count == 1,"typed point snap commit")
            let stored = try ProjectFile.decode(JSONEncoder().encode(vm.project))
            guard let wing = stored.layer(wingID) else { check(false,"point_snap target vanished"); continue }
            let actual = try CanvasSnap.PointStage(wing,pose:Pose(project:stored,time:1)).location(knot)
            check(stored == vm.project && wing.art == active.layers[0].art && wing.hasPointKeys &&
                  nearly(actual.x,(old.x/16).rounded()*16) && nearly(actual.y,old.y),"point_snap filmed x only after reopen")
            vm.undo()
            check(vm.project == active && !vm.history.canUndo,"one undo restores authored point")
            if failures.count == failureStart {
                print("PASS D07 point_snap controller \(chat ? "sendChat" : "generateAnimation") · 3D/rigger X only, preview/cancel/apply/reopen/undo")
            }
            vm.project = p
            let prompt = "制作标注 云,星 标签 夜景,前景 色标 蓝色 注释 检查月光交界；分段恢复 2秒"
            await send(prompt)
            guard let review = vm.pendingStudioReview else { check(false,"no workspace controller preview"); continue }
            check(vm.project == p && !vm.history.canUndo,"workspace preview is private")
            vm.finishStudioReview(review,apply:false)
            check(vm.project == p && !vm.history.canUndo,"workspace cancel no edit")
            await send(prompt)
            guard let accepted = vm.pendingStudioReview else { check(false,"no second workspace preview"); continue }
            vm.finishStudioReview(accepted,apply:true)
            check(vm.history.undoStack.count == 1 && vm.project == accepted.proposed && vm.lastStudioReceipt?.tools == ["layer_metadata","render_checkpoint"],"workspace commit via controller")
            vm.plannerKind = .cloud; vm.cloudAPIKey = "fixture"
            await send("筛选制作层 全部 标签 夜景,前景 色标 蓝色 类型 vector 显隐 可见 搜索 交界")
            guard let pending = vm.pendingStudioHandoff, case let .inspection(report) = pending.kind else { check(false,"no workspace controller readback"); continue }
            check(report.contains("命中 2 层") && report.contains("夜景、前景") && vm.lookupCount == 0,"workspace local search with cloud selected")
            vm.finishStudioHandoff(pending,confirm:false)
            vm.undo()
            check(!vm.history.canUndo && vm.project == p && vm.exportRequests.isEmpty && vm.imported.isEmpty,"workspace undo restores both actions with no file writes")
        }
    }
    #endif
}
