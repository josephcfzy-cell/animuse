import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

extension StudioChatTests {
    /// Two transports use the same fixed proposed JSON. The model is simulated,
    /// not the transaction, native operations, projection, document or history.
    static let craftScripts: [(id:String,prompt:String,wire:String)] = [
        ("insert","波纹插入 第12帧起 6帧",#"[{"preset":"timeline_ripple","target":"timeline","from":12,"value":6}]"#),
        ("delete","波纹删除 第12帧起 6帧",#"[{"preset":"timeline_ripple","target":"timeline","from":12,"value":-6}]"#),
        ("rig","智能骨形变 云 驱动 风 角度30 强度1 线性 节点0,0,-5 2,8,0；采样智能骨形变 云 驱动 风 角度-30 强度1 源 远云 0秒；智能骨通道 云 驱动 风 角度30 layerX 增量8；智能骨转盘 风 1秒 角度30 线性；渐变样式 云 0 朝霞 线性 0,0到1,1 色标0:#253C79 0.4:#F78464 1:#FFFFAD；关联渐变样式 远云 0 朝霞；渐变键 云 0 朝霞 1秒 线性 0,0到1,1 色标0:#536499 0.7:#FA7681 1:#FFECA8；主体跟拍 云,远云 0到2秒 构图 留边0.15 预判0.1 平滑0.12 过渡0.2",##"""
        {"actions":[
          {"preset":"smart_shape","target":"云","switchTo":"风","rotate":30,"value":1,"ease":"linear","text":"0,0,-5 2,8,0"},
          {"preset":"smart_capture","target":"云","switchTo":"风","rotate":-30,"value":1,"text":"远云","from":0},
          {"preset":"smart_channel","target":"云","switchTo":"风","rotate":30,"shape":"layerX","value":8},
          {"preset":"smart_driver","target":"风","rotate":30,"from":1,"ease":"linear"},
          {"preset":"paint_style","target":"云","from":0,"switchTo":"朝霞","shape":"linear","x":0,"y":0,"moveX":1,"moveY":1,"text":"0:#253C79 0.4:#F78464 1:#FFFFAD"},
          {"preset":"paint_link","target":"远云","from":0,"switchTo":"朝霞"},
          {"preset":"paint_key","target":"云","from":0,"switchTo":"朝霞","to":1,"shape":"linear","x":0,"y":0,"moveX":1,"moveY":1,"text":"0:#536499 0.7:#FA7681 1:#FFECA8"},
          {"preset":"subject_camera","target":"camera","switchTo":"云,远云","from":0,"to":2,"shape":"frame","size":0.15,"x":0.1,"y":0.12,"value":0.2}
        ]}
        """##),
        ("scene","添加三维对象 舞台 源 面片；三维场景 舞台 -1 focal 1.4；三维对象着色 舞台 1 #E75946；面片贴图 舞台 1 源 海报；三维顶点键 舞台 1 顶点2 帧1 偏移0.2,0,-0.1",##"""
        {"actions":[
          {"preset":"mesh_add","target":"舞台","switchTo":"面片"},
          {"preset":"mesh_scene","target":"舞台","from":-1,"shape":"focal","value":1.4},
          {"preset":"mesh_tint","target":"舞台","from":1,"color":"#E75946"},
          {"preset":"mesh_map","target":"舞台","from":1,"switchTo":"海报"},
          {"preset":"mesh_vertex","target":"舞台","from":1,"to":2,"value":1,"x":0.2,"y":0,"moveX":-0.1}
        ]}
        """##),
        ("trim","删除跟拍 0到2秒；删除智能骨形变 云 驱动 风 角度30；删除智能骨通道 云 驱动 风 角度30 layerX；删除渐变键 云 0 1秒；解除渐变样式 远云 0；清除渐变覆盖 远云 0；删除三维顶点键 舞台 1 顶点2 帧1；解除面片贴图 舞台 1",#"""
        {"actions":[
          {"preset":"subject_remove","target":"camera","from":0,"to":2},
          {"preset":"smart_shape_remove","target":"云","switchTo":"风","rotate":30},
          {"preset":"smart_channel_remove","target":"云","switchTo":"风","rotate":30,"shape":"layerX"},
          {"preset":"paint_key_remove","target":"云","from":0,"to":1},
          {"preset":"paint_detach","target":"远云","from":0},
          {"preset":"paint_clear","target":"远云","from":0},
          {"preset":"mesh_vertex_remove","target":"舞台","from":1,"to":2,"value":1},
          {"preset":"mesh_unmap","target":"舞台","from":1}
        ]}
        """#),
        ("lens","移除三维对象 舞台 1；物理景深 焦距50 光圈2.8 感光面36",#"""
        {"actions":[{"preset":"mesh_remove","target":"舞台","from":1},{"preset":"depth_lens","target":"camera","from":50,"to":2.8,"value":36}]}
        """#),
        ("legacy","恢复传统景深",#"[{"preset":"depth_legacy","target":"camera"}]"#),
        ("styles","新建共享样式 墨 线色:#334466 线宽:6 笔刷:0,0,0,1,12；关联共享样式 云 0 墨 线色,线宽,笔刷；关联共享样式 远云 0 墨 线色,线宽,笔刷；提取共享样式 远云 0 霞 填色 全部匹配；更新共享样式 墨 线色:#204A58 线宽:9 笔刷:1,0.1,0.04,11,12；更新共享样式 霞 填色:#FFBB88；共享样式改名 墨 夜墨",##"""
        {"actions":[
          {"preset":"style_new","target":"墨","text":"stroke:#334466 width:6 brush:0,0,0,1,12"},
          {"preset":"style_link","target":"云","from":0,"switchTo":"墨","text":"stroke,width,brush"},
          {"preset":"style_link","target":"远云","from":0,"switchTo":"墨","text":"stroke,width,brush"},
          {"preset":"style_capture","target":"远云","from":0,"switchTo":"霞","text":"fill","shape":"matches"},
          {"preset":"style_update","target":"墨","text":"stroke:#204A58 width:9 brush:1,0.1,0.04,11,12"},
          {"preset":"style_update","target":"霞","text":"fill:#FFBB88"},
          {"preset":"style_rename","target":"墨","switchTo":"夜墨"}
        ]}
        """##),
        ("override","解除共享样式 远云 0 线宽；更新共享样式 夜墨 线宽:3；删除共享样式 霞",#"""
        {"actions":[
          {"preset":"style_detach","target":"远云","from":0,"text":"width"},
          {"preset":"style_update","target":"夜墨","text":"width:3"},
          {"preset":"style_delete","target":"霞"}
        ]}
        """#),
        ("take","录制智能拨杆 迎风 新建 风向 角度60；录制智能拨杆 迎风 沿用 风向 角度-90；智能骨转盘 风向 0秒 角度-90 线性；智能骨转盘 风向 1秒 角度0 线性；智能骨转盘 风向 2秒 角度60 线性",#"""
        {"actions":[
          {"preset":"smart_record","target":"迎风","shape":"new","switchTo":"风向","rotate":60},
          {"preset":"smart_record","target":"迎风","shape":"existing","switchTo":"风向","rotate":-90},
          {"preset":"smart_driver","target":"风向","from":0,"rotate":-90,"ease":"linear"},
          {"preset":"smart_driver","target":"风向","from":1,"rotate":0,"ease":"linear"},
          {"preset":"smart_driver","target":"风向","from":2,"rotate":60,"ease":"linear"}
        ]}
        """#),
        ("edges","渐变样式 远云 0 暮线 线性 0,0到1,0 色标0:#102048 1:#F89040；插入渐变硬边 远云 0 暮线 色标0 到0.4；移动渐变硬边 远云 0 暮线 色标2 到0.25；渐变硬边键 远云 0 暮线 色标1 到0.75 1秒",##"""
        {"actions":[
          {"preset":"paint_style","target":"远云","from":0,"switchTo":"暮线","shape":"linear","x":0,"y":0,"moveX":1,"moveY":0,"text":"0:#102048 1:#F89040"},
          {"preset":"paint_edge","target":"远云","from":0,"switchTo":"暮线","shape":"insert","to":0,"value":0.4,"x":0},
          {"preset":"paint_edge","target":"远云","from":0,"switchTo":"暮线","shape":"move","to":2,"value":0.25,"x":0},
          {"preset":"paint_edge","target":"远云","from":0,"switchTo":"暮线","shape":"key","to":1,"value":0.75,"x":1}
        ]}
        """##)
    ]

    static func craftReply(_ request: URLRequest) -> String {
        let path = request.url?.path ?? ""
        for fixture in SmartLensFixture.allCases where path.contains("/craft-optics-" + fixture.rawValue + "/") {
            return fixture.wire
        }
        #if ANIMUSE_CONTROLLER_HOST
        if path.contains("/craft-scoped25/") { return ScopedFixture25.wire }
        #endif
        if path.contains("/craft-depthlens/") { return ProjectedShot.wire }
        if path.contains("/craft-uv16/") { return StudioUVFixture.wire }
        guard let script = craftScripts.first(where: { path.contains("/craft-" + $0.id + "/") }) else { return "[]" }
        if script.id == "scene" || script.id == "trim" {
            var body = fixtureUploadBody(request) ?? Data()
            if body.isEmpty, let stream = request.httpBodyStream {
                stream.open(); defer { stream.close() }
                var buffer = [UInt8](repeating:0,count:4096)
                while body.count < 500_000 {
                    let count = stream.read(&buffer,maxLength:buffer.count)
                    if count <= 0 { break }
                    body.append(contentsOf:buffer.prefix(count))
                }
            }
            let raw = String(decoding:body,as:UTF8.self)
            var required = ["subject_camera frame 0.0","smart_shape 云","paint_style 云 0 朝霞","smart_channel 云 layerX"]
            if script.id == "trim" { required += ["mesh_scene 舞台 objects=2","map=true vertexKeys=1"] }
            guard required.allSatisfy(raw.contains), !raw.contains("iVBOR"), !raw.contains("PRIVATE_NAME") else {
                return #"{"actions":[],"reply":"missing committed state"}"#
            }
        }
        return script.wire
    }

    static func craftFixture() throws -> Project {
        var p = Project(name:"朝霞 · 可编辑验收片段")
        p.fps = 12; p.duration = 4; p.canvasWidth = 480; p.canvasHeight = 270
        p.bones = [Bone(name:"风",head:Vec2(48,64),length:42)]
        p.addMarker(time:1,name:"镜头")
        for (name,x) in [("云",35.0),("远云",274.0)] {
            let points = [Vec2(x,85),Vec2(x+42,34),Vec2(x+128,47),Vec2(x+158,83),Vec2(x+56,96)]
            let art = VectorArt(shapes:[VectorShape(fillHex:"#FCA17F",commands:Shapes.polygon(points))])
            p.layers.append(Layer(name:name,kind:.vector,order:p.maxOrder+1,art:art,pivot:art.bounds.center,bounds:art.bounds))
        }
        var host = try MeshStage.make(shape:"cube",in:p)
        host.frames = 2; host.side = 192
        _ = try host.bake(name:"舞台",in:&p)
        var plane = try MeshStage.make(shape:"quad",in:p)
        plane.side = 192; plane.yaw = 0; plane.pitch = 0
        let source = try plane.bake(name:"面片",in:&p)
        if let i = p.layerIndex(source) { p.layers[i].visible = false }
        let poster = Asset(name:"PRIVATE_NAME",pngBase64:p.assets[0].pngBase64)
        p.assets.append(poster)
        p.layers.append(Layer(name:"海报",kind:.image,order:p.maxOrder+1,visible:false,assetID:poster.id,
                              pivot:Vec2(240,135),bounds:Rect(center:Vec2(240,135),size:Vec2(180,180))))
        try installSmartTake(on:&p)
        try ProjectFile.validate(p)
        return p
    }

    static func craftProof(session:URLSession) async throws -> Set<String> {
        let base = try craftFixture()
        let expectedIDs = Set(StudioCraft.allCases.map(\.rawValue))
        let evidence = ProcessInfo.processInfo.environment["ANIMUSE_CRAFT_EVIDENCE"].map { URL(fileURLWithPath:$0) }
        if let root = evidence {
            try FileManager.default.createDirectory(at:root,withIntermediateDirectories:true)
            try ProjectPack.save(base,audioURL:nil,to:root.appendingPathComponent("00-base.animuse-pack"))
        }
        var proven = expectedIDs
        for wire in [CloudProvider.openAI,.anthropic] {
            var p = base, history = History(), done = Set<String>(), snapshots = [base]
            let epoch = UUID()
            for (i,script) in craftScripts.enumerated() {
                let endpoint = CloudPlanner(baseURL:"https://example.invalid/craft-\(script.id)/v1",apiKey:"fixture",model:"fixture",provider:wire,session:session)
                let label = "\(wire) \(script.id)"
                if script.id == "scene" || script.id == "trim" {
                    let stale = try await endpoint.plan(prompt:script.prompt,context:PlannerContext(project:base))
                    check(stale.actions.isEmpty && stale.reply == "missing committed state",label + " rejects stale context")
                }
                let plan = try await endpoint.plan(prompt:script.prompt,context:PlannerContext(project:p))
                let local = try await builtin(script.prompt,p)
                let expected = try PlanParser.parse(script.wire)
                check(local.actions == expected.actions,label + " local grammar: \(local.reply) \(local.actions.map(\.preset))")
                check(plan.actions == expected.actions,label + " simulated reply: \(plan.reply)")
                let tx = await PreparedPlan.prepareForEditor(plan,project:p,at:0)
                guard let review = StudioReview(tx,original:p,epoch:epoch,revision:i,request:script.prompt,at:0,inChat:true,wasPlaying:false) else {
                    check(false,label + " preview: \(tx.failure ?? "") \(tx.report.items.map(\.status))"); break
                }
                check(review.summary.count == expected.actions.count && tx.effects.isEmpty && StudioReview.required(plan,explicit:false),
                      label + " full preview with no external effects")
                check(review.accept(current:p,time:0,epoch:epoch,revision:i+1,history:&history) == nil && history.undoStack.count == i &&
                      StudioReceipt(review,result:p,revision:i) == nil,label + " stale proposal rejected")
                guard let accepted = review.accept(current:p,time:0,epoch:epoch,revision:i,history:&history),
                      let receipt = StudioReceipt(review,result:accepted,revision:i+1) else { check(false,label + " commit"); break }
                p = try ProjectFile.decode(JSONEncoder().encode(accepted))
                check(p == accepted && accepted == review.proposed && receipt.tools == expected.actions.map(\.preset) &&
                      history.undoStack.count == i+1,label + " round trip and single commit")
                if script.id == "styles" || script.id == "override" {
                    let before = snapshots.last?.layers.first(where: { $0.name == "云" })?.art?.shapes.first?.paintStyle
                    let after = p.layers.first(where: { $0.name == "云" })?.art?.shapes.first?.paintStyle
                    // "trim" has already removed the 1 s key. Verify the
                    // exact surviving animation, not the original key count.
                    check(before?.keys.map(\.time) == [0] && after == before,label + " preserve complete post-trim gradient")
                }
                try craftVerify(script.id,p,base)
                snapshots.append(p); done.formUnion(receipt.tools)
                if let root = evidence, wire == .openAI {
                    let prefix = "0\(i+1)-" + script.id
                    let output = root.appendingPathComponent(prefix + ".animuse-pack")
                    try ProjectPack.save(p,audioURL:nil,to:output)
                    let loaded = try ProjectPack.load(Data(contentsOf:output))
                    check(loaded.0 == p,label + " native pack reopened")
                    try Data(receipt.json.utf8).write(to:root.appendingPathComponent(prefix + ".receipt.json"))
                    try Data(script.wire.utf8).write(to:root.appendingPathComponent(prefix + ".actions.json"))
                    try Data(script.prompt.utf8).write(to:root.appendingPathComponent(prefix + ".txt"))
                    if script.id == "scene" {
                        try Data(StudioInventory.manifest(p).utf8).write(to:root.appendingPathComponent("Catalog.json"))
                    }
                }
            }
            for prev in snapshots.dropLast().reversed() {
                check(history.undo(current:p,time:0)?.0 == prev,"\(wire) atomic project undo")
                p = prev
            }
            check(!history.canUndo && p == base && done == expectedIDs,"\(wire) missing native edits: \(expectedIDs.subtracting(done))")
            proven.formIntersection(done)
        }
        #if ANIMUSE_CONTROLLER_HOST
        try await smartActionController(evidence)
        try await smartPaintController(evidence)
        try await scopedPaint25(session:session,evidence:evidence)
        try await smartLens21(session:session)
        #endif
        try await craftReject(base)
        try await projectedShotProof(session:session,evidence:evidence)
        try await uvProof(session:session,evidence:evidence)
        return proven
    }

    static func craftVerify(_ id:String, _ p:Project, _ base:Project) throws {
        let cloud = StudioActions.exactLayer("云",in:p)!
        let mesh = StudioActions.exactLayer("舞台",in:p)!.meshStage!
        switch id {
        case "edges":
            let style = StudioActions.exactLayer("远云",in:p)?.art?.shapes.first?.paintStyle
            check(style?.name == "暮线" && style?.keys.map(\.time) == [0,1] &&
                  style?.base.stops?.map(\.offset) == [0,0.25,0.25,1] &&
                  style?.sample(at:0.5).stops?.map(\.offset) == [0,0.5,0.5,1] &&
                  style?.sample(at:1).stops?.map(\.offset) == [0,0.75,0.75,1],"paint_edge native animation")
        case "take":
            check(p.actionList == base.actionList && p.bones.count == base.bones.count + 1, "smart_record did not mutate source")
            try verifySmartTake(p)
        case "insert":
            check(p.duration == 4.5 && p.markersList.first?.time == 1.5,"ripple inserted before marker")
        case "delete":
            check(p.duration == 4 && p.markersList.first?.time == 1,"ripple rejoined marker")
        case "rig":
            let pose = Pose(project:p,time:1)
            check(cloud.smartShapes?.first?.stops.map(\.angle) == [-30,30] && pose.dialRotations[p.bones[0].id] == 30 &&
                  cloud.smartOffsets(in:cloud.art!,rotations:pose.dialRotations).count == 2,"smart point and driver evaluation")
            check(cloud.smartChannels?.first?.property == .layerX && p.camera.subjectCues?.first?.targets.count == 2,"smart and camera structure")
            check(p.paintUseCount("朝霞") == 2 && p.paintStyles.first?.sample(at:1).stops?[1].hex == "#FA7681","shared keyed colour")
        case "scene":
            let part = try mesh.sceneObject(1)
            check(part.pose.map != nil && part.pose.keys.first?.offset == SIMD3<Double>(0.2,0,-0.1) && part.color == "#E75946" &&
                  mesh.scene?.focal == 1.4 && mesh.checksums != StudioActions.exactLayer("舞台",in:base)?.meshStage?.checksums,"real texture and projection")
        case "trim":
            let part = try mesh.sceneObject(1)
            check(part.pose.map == nil && part.pose.keys.isEmpty && cloud.smartChannels == nil && cloud.smartShapes?.first?.stops.count == 1 &&
                  p.camera.subjectCues == nil && p.paintUseCount("朝霞") == 1,"selective removal preserves geometry")
        case "lens":
            check(mesh.objectCount == 1 && p.camera.multiplane?.photoDefocus?.fNumber == 2.8,"physical lens")
        case "styles","override":
            let near = cloud.art!.shapes[0], far = StudioActions.exactLayer("远云",in:p)!.art!.shapes[0]
            let style = p.sharedStyles.first(where:{ $0.name == "夜墨" })
            check(style != nil && near.styleLinks?.stroke == style?.id && near.styleLinks?.width == style?.id &&
                  far.styleLinks?.stroke == style?.id && StyleBook.counts(in:p)[style!.id] == 2, "two exact identity-based links")
            check(near.strokeWidth == (id == "styles" ? 9 : 3) && far.strokeWidth == 9 &&
                  (far.styleLinks?.width == nil) == (id == "override"),"one channel override")
            check(near.strokeHex == "#204A58" && far.ink?.seed == 11 && near.ink?.jitter == 1 &&
                  far.fillHex == "#FFBB88","brush result and independent solid fill survive")
            check((far.styleLinks?.fill == nil) == (id == "override") && p.sharedStyles.count == (id == "styles" ? 2 : 1),
                  "delete keeps last resolved fill")
            let text = StudioCraftReadback.palette(p,maxLines:16).joined(separator:" ")
            check(text.contains("style_update 夜墨") && text.contains("uses=2") && text.contains("style_link 云 0") &&
                  !text.contains("PRIVATE_NAME"),"read committed style values and use count")
        default: check(p.camera.multiplane?.photoDefocus == nil && p.camera.multiplane?.enabled == true,"legacy lens preserves mode")
        }
    }

    static func craftReject(_ p:Project) async throws {
        for script in craftScripts {
            let plan = try PlanParser.parse(script.wire)
            if plan.actions.contains(where:{ StudioCraft(rawValue:$0.preset)?.requiresExactRequest($0) == true }) {
                check(StudioActions.checkedModelPlan(plan,prompt:"请检查当前画面").actions.isEmpty,script.id + " invented deletion rejected")
            }
        }
        for script in craftScripts {
            let plan = try PlanParser.parse(script.wire)
            for a in plan.actions {
                guard let op = StudioCraft(rawValue:a.preset),
                      let obj = try JSONSerialization.jsonObject(with:JSONEncoder().encode(a)) as? [String:Any] else {
                    check(false,"missing craft data"); continue
                }
                for key in op.requiredNumbers.map(\.rawValue) + ["externalPath"] {
                    var altered = obj
                    if key == "externalPath" { altered[key] = "/tmp/not-a-source" }
                    else { altered.removeValue(forKey:key) }
                    let data = try JSONSerialization.data(withJSONObject:altered)
                    check((try? JSONDecoder().decode(ActionSpec.self,from:data)) == nil,"\(op.rawValue) missing/unknown wire field \(key)")
                }
                var extra = a; extra.svg = "external.svg"
                check(!StudioWork.valid(extra),"no unrelated payload on \(a.preset)")
            }
        }
        for query in ["检查共享样式","检查波纹编辑","检查智能骨","检查跟拍时段","检查渐变样式","检查三维场景"] {
            let read = try await builtin(query,p)
            guard let action = read.actions.first, StudioDiscovery.valid(action) else { check(false,"missing \(query)"); continue }
            let summary = StudioDiscovery.answer(action,in:p)
            check(!summary.isEmpty && !summary.contains("PRIVATE_NAME") && !summary.contains("iVBOR"),"bounded local inspection \(query)")
        }
        for request in ["导入样式库","导出样式库","打开共享样式库"] {
            let local = try await builtin(request,p)
            check(local.actions == [StudioTool.styles.action],"palette picker must be user initiated")
        }
        let blocked = try await builtin("从 /tmp/secret.json 导入样式库",p)
        check(blocked.actions.isEmpty,"never accept a model file path for styles")
        let first = try await builtin("提取共享样式 云 0 暖光 填色 全部匹配；更新共享样式 暖光 填色:#356189",p)
        let change = PreparedPlan.baked(first, project: p, at: 0)
        check(change.editedProject?.layers[0].art?.shapes[0].fillHex == "#356189" &&
              change.editedProject?.layers[1].art?.shapes[0].fillHex == "#356189","shared multi-layer capture committed through chat")
        check(StudioActions.checkedModelPlan(first,prompt:"提取共享样式 云 0 暖光 填色 仅此形状").actions.isEmpty,"no widening of capture scope")
        let failure = try await builtin("新建共享样式 墨 线宽:5；关联共享样式 云 0 墨 线宽",p)
        let rejected = PreparedPlan.baked(failure, project: p, at: 0)
        check(rejected.failure != nil && rejected.editedProject == nil && rejected.effects.isEmpty,"later invalid width without outline rolls back library creation")
        let brief = StudioDeviceBrief.make(prompt:"更新共享样式 夜墨 线宽:4",context:PlannerContext(project:p))
        check(brief?.instructions.contains("style_update:") == true && brief?.instructions.contains("style_capture:") == true,"on-device style contracts")
        let bad = [
            #"{"preset":"style_new","target":"墨","text":"width:12 width:3"}"#,
            #"{"preset":"style_new","target":"墨","text":"brush:1,0.1,0.1,3,61"}"#,
            #"{"preset":"style_new","target":"墨","text":"width:3 file:secret.json"}"#,
            #"{"preset":"style_capture","target":"云","from":0,"text":"fill,fill","switchTo":"墨","shape":"matches"}"#,
            #"{"preset":"style_capture","target":"云","from":0,"text":"fill","switchTo":"墨","shape":"all"}"#,
            #"{"preset":"style_capture","target":"云","from":0.5,"text":"fill","switchTo":"墨","shape":"single"}"#,
            #"{"preset":"style_new","target":"../../file","text":"width:6"}"#,
            #"{"preset":"mesh_scene","target":"舞台","from":1,"shape":"remove","value":1}"#,
            #"{"preset":"mesh_map","target":"面片","from":0,"switchTo":"file:///private.png"}"#,
            #"{"preset":"mesh_vertex","target":"舞台","from":0,"to":2,"value":1.5,"x":1,"y":1,"moveX":0}"#,
            #"{"preset":"timeline_ripple","target":"timeline","from":1,"value":0}"#,
            #"{"preset":"smart_record","target":"迎风","shape":"new","switchTo":"风向","rotate":0}"#,
            #"{"preset":"smart_record","target":"迎风","shape":"existing","switchTo":"风向","rotate":61}"#,
            #"{"preset":"smart_record","target":"迎风","shape":"overwrite","switchTo":"风","rotate":61}"#,
            #"{"preset":"smart_shape","target":"云","switchTo":"风","rotate":10,"value":1,"text":"0,0,1 0,0,3"}"#,
            #"{"preset":"smart_channel","target":"云","switchTo":"风","shape":"layerOpacity","rotate":10,"value":2}"#,
            #"{"preset":"smart_channel","target":"云","switchTo":"风","shape":"layerVisibility","rotate":10,"value":0.5,"ease":"linear"}"#,
            #"{"preset":"smart_channel","target":"云","switchTo":"风","shape":"layerVisibility","rotate":10,"value":0,"ease":"easeIn"}"#,
            #"{"preset":"smart_channel","target":"云","switchTo":"风","shape":"layerVisibility","rotate":10,"value":0,"ease":"linear","text":"shape:0"}"#,
            #"{"preset":"subject_camera","target":"camera","switchTo":"云,云","from":0,"to":2,"shape":"frame","size":0.15,"x":0.1,"y":0.12,"value":0.2}"#,
            #"{"preset":"depth_lens","target":"camera","from":5,"to":2.8,"value":36}"#,
            ##"{"preset":"paint_style","target":"云","from":0,"switchTo":"朝霞","shape":"linear","x":0,"y":0,"moveX":1,"moveY":1,"text":"0.8:#112233 0.5:#224466"}"##
        ]
        for item in bad {
            let plan = try PlanParser.parse("[" + item + "]")
            check(PreparedPlan.baked(plan, project: p, at: 0).editedProject == nil,"strict craft validation \(item.prefix(34))")
        }
        if let scenario = craftScripts.first(where:{ $0.id == "edges" }) {
            let edgePlan = try PlanParser.parse(scenario.wire)
            var invalid = edgePlan
            invalid.actions[2].value = 0.76
            check(StudioActions.checkedModelPlan(invalid,prompt:scenario.prompt).actions.isEmpty,"paint_edge no destination substitution")
            invalid = edgePlan; invalid.actions.removeLast()
            check(StudioActions.checkedModelPlan(invalid,prompt:scenario.prompt).actions.isEmpty,"paint_edge no dropped key")
            for (index,position) in [(1,1.0),(2,-0.01),(3,1.0)] {
                var broken = edgePlan; broken.actions[index].value = position
                let rejected = PreparedPlan.baked(broken, project: p, at: 0)
                check(rejected.editedProject == nil && rejected.effects.isEmpty,"paint_edge crossing rollback")
            }
            let descriptor = StudioDeviceBrief.make(prompt:"移动渐变硬边 远云 0 暮线 色标1 到0.3",context:PlannerContext(project:p))
            check(descriptor?.instructions.contains("paint_edge:") == true,"on-device hard-edge contract")
        }
        let insert = try PlanParser.parse(craftScripts[0].wire)
        check(StudioActions.checkedModelPlan(insert,prompt:craftScripts[1].prompt).actions.isEmpty,"reject reversed user intent")
        var mixed = insert
        mixed.actions.append(StudioTool.moho.action)
        let denied = PreparedPlan.baked(mixed, project: p, at: 0)
        check(denied.editedProject == nil && denied.effects.isEmpty,"no mixed file handoff")
        let radial = try await builtin("渐变样式 云 0 日光 径向 0.5,0.5到0.4,0.5 半径0.6 色标0:#FFFAC2 1:#FF903100",p)
        check(PreparedPlan.baked(radial, project: p, at: 0).editedProject?.paintStyles.first?.base.isRadial == true,"radial native style with alpha")
        let quad = try await builtin("新建三维投影 四角 面片",p)
        check(quad.actions.first?.shape == "quad" && quad.actions.first?.color == "#FFFFFF" && quad.actions.first?.x == 0,"flat untinted local quad")
        let invalid = try await builtin("智能骨转盘 风 1秒 角度30；三维场景 舞台 9 x 1",p)
        let tx = PreparedPlan.baked(invalid, project: p, at: 0)
        check(tx.failure != nil && tx.editedProject == nil && tx.effects.isEmpty,"later missing object rolls back first authored key")
    }
}


extension StudioChatTests {
    static func installSmartTake(on p:inout Project) throws {
        var motion = LayerAnimation()
        motion.x.keys = [.init(time:0,value:20,easing:.linear), .init(time:1,value:80)]
        motion.y.keys = [.init(time:0,value:0,easing:.easeIn), .init(time:1,value:-12)]
        motion.opacity.keys = [.init(time:0,value:1,easing:.linear), .init(time:1,value:0.6)]
        let source = ActionClip(name:"迎风",duration:1,bones:[:],layers:[p.layers[0].id:motion])
        try p.storeAction(source)
    }

    static func verifySmartTake(_ p:Project) throws {
        guard let bone = StudioActions.exactBone("风向",in:p), let layer = p.layers.first else {
            check(false,"recorded Smart Bone unavailable"); return
        }
        let tracks = (layer.smartChannels ?? []).filter { $0.driver == bone.id }
        check(tracks.count == 3 && tracks.allSatisfy { $0.stops.map(\.angle) == [-90,60] },"signed smart_record channels")
        for frame in 0...24 {
            let t = Double(frame)/12, f = abs(t-1), pose = Pose(project:p,time:t)
            let expected = layer.pivot + Vec2(60*f, -12*f*f*f)
            let actual = pose.layerTransform[layer.id]?.apply(layer.pivot)
            check((actual?.distance(to:expected) ?? 10) < 0.00001,"smart_record exact signed displacement \(frame)")
            check(abs((pose.layerOpacity[layer.id] ?? 0)-(1-0.4*f)) < 0.00001,"smart_record exact opacity \(frame)")
        }
    }

    #if ANIMUSE_CONTROLLER_HOST
    @MainActor static func smartPaintController(_ evidence:URL?) async throws {
        var base = Project(name:"光阑 · 画稿拨杆")
        base.canvasWidth = 320; base.canvasHeight = 192; base.fps = 24; base.duration = 2.25
        base.transparentBackground = false; base.backgroundHex = "#000000"
        let ramp = Gradient(stops:[.init(offset:0,hex:"#4070C0"),.init(offset:1,hex:"#A0B0E0")],
                            start:Vec2(0,0.5),end:Vec2(1,0.5))
        let tile = VectorShape(fillHex:"#406080",strokeHex:"#2060B0",strokeWidth:4,
                               commands:Shapes.rect(Rect(minX:34,minY:44,maxX:126,maxY:148)))
        let disc = VectorShape(fillHex:"#FFFFFF",strokeHex:"#2060B0",strokeWidth:4,
                               commands:Shapes.circle(center:Vec2(224,96),r:50),gradient:ramp)
        let art = VectorArt(shapes:[tile,disc])
        let dial = Bone(name:"日照",head:Vec2(24,174))
        base.bones = [dial]
        base.layers = [Layer(name:"光",kind:.vector,art:art,pivot:art.bounds.center,bounds:art.bounds)]
        let words:[(SmartProperty,Double)] = [
            (.fillR,128),(.fillG,-32),(.fillB,-64),(.fillGain,-0.25),
            (.strokeR,160),(.strokeG,32),(.strokeB,-112),(.strokeGain,-0.5),
            (.strokeWidth,16),(.rampX,0.12),(.rampY,-0.08),(.rampRotation,90),(.rampScale,0.2)
        ]
        check(Set(words.map { $0.0 }) == Set(SmartProperty.allCases.filter(\.isPaint)),"R13 all paint controls")
        let commands = words.map { pair in
            "智能骨通道 光 驱动 日照 角度60 " + pair.0.paintTitle! + " 增量" + String(pair.1) + " 线性"
        } + ["智能骨转盘 日照 0秒 角度0 线性","智能骨转盘 日照 2秒 角度60 线性"]
        let requests = [commands.prefix(8).joined(separator:"；"),commands.dropFirst(8).joined(separator:"；")]
        let brief = StudioDeviceBrief.make(prompt:requests[1],context:PlannerContext(project:base))
        check(brief?.instructions.contains("rampRotation") == true,"R13 typed device contract")
        for pair in words {
            let name = pair.0.rawValue
            let wire = #"[{"preset":"smart_channel","target":"光","switchTo":"日照","rotate":60,"shape":"\#(name)","value":\#(pair.1),"ease":"linear"}]"#
            let cloud = try PlanParser.parse(wire)
            let typed = try await builtin("智能骨通道 光 驱动 日照 角度60 \(name) 增量\(pair.1) 线性",base)
            check(cloud.actions == typed.actions && cloud.actions.first?.shape == name && PreparedPlan.baked(cloud, project: base, at: 0).editedProject?.layers.first?.smartChannels?.first?.property == pair.0,"R13 wire and local \(name)")
        }
        for chat in [true,false] {
            let vm = AppModel(); vm.project = base
            func send(_ text:String) async {
                if chat { await vm.sendChat(text) } else { await vm.generateAnimation(text,inChat:false) }
            }
            var receipts = [String](), review = [String]()
            for (i,request) in requests.enumerated() {
                let before = vm.project
                await send(request)
                guard let cancel = vm.pendingStudioReview else { check(false,"R13 no proposal \(vm.notices)"); return }
                check(cancel.summary.contains(where:{ $0.contains("整层") }) && vm.project == before,"R13 review before mutation")
                vm.finishStudioReview(cancel,apply:false); vm.finishStudioReview(cancel,apply:true)
                check(vm.project == before && vm.history.undoStack.count == i,"R13 cancel")
                await send(request)
                guard let pending = vm.pendingStudioReview else { check(false,"R13 no repeat proposal"); return }
                vm.finishStudioReview(pending,apply:true); vm.finishStudioReview(pending,apply:true)
                guard let receipt = vm.lastStudioReceipt else { check(false,"R13 missing receipt"); return }
                check(vm.project == pending.proposed && receipt.tools.count == (i == 0 ? 8 : 7) && vm.history.undoStack.count == i+1,"R13 atomic approval")
                receipts.append(receipt.json); review += pending.summary
            }
            let committed = vm.project
            check(committed.layers[0].art == art && committed.layers[0].smartChannels?.count == 13,"R13 immutable original")
            let pose = Pose(project:committed,time:2)
            let end = RenderInputs.pointFrame(layer:committed.layers[0],pose:pose)?.art
            check(end?.shapes.first?.fillHex == "#C04040BF" && end?.shapes.first?.strokeHex == "#C0804080" && end?.shapes.first?.strokeWidth == 20,"R13 final render input")
            check(abs((end?.shapes.last?.gradient?.start?.x ?? 0)-0.62) < 1e-5,"R13 transformed ramp")
            await send("检查智能骨")
            guard let request = vm.pendingStudioHandoff, case .inspection(let read) = request.kind else { check(false,"R13 no inspection"); return }
            check(words.allSatisfy { read.contains($0.0.rawValue) } && read.contains("日照"),"R13 complete readback")
            vm.finishStudioHandoff(request,confirm:false)
            if let root = evidence, chat {
                let dir = root.appendingPathComponent("R13")
                try FileManager.default.createDirectory(at:dir,withIntermediateDirectories:true)
                try ProjectPack.save(base,audioURL:nil,to:dir.appendingPathComponent("Before.animuse-pack"))
                let file = dir.appendingPathComponent("After.animuse-pack")
                try ProjectPack.save(committed,audioURL:nil,to:file)
                let opened = try ProjectPack.load(Data(contentsOf:file)).0
                check(opened == committed,"R13 chat pack reopened")
                let page = HTMExport.encode(project:opened,audio:nil,options:.init(fps:24))
                check(page.contains("ANIMUSE-RUNTIME-END"),"R13 real HTML")
                try Data(page.utf8).write(to:dir.appendingPathComponent("After.html"))
                for f in [0,12,24,36,48] {
                    let data = try StandaloneSVG.encode(opened,time:Double(f)/24)
                    try data.write(to:dir.appendingPathComponent("After-\(f).svg"))
                }
                try Data(("[" + receipts.joined(separator:",") + "]").utf8).write(to:dir.appendingPathComponent("receipts.json"))
                try Data(requests.joined(separator:"\n").utf8).write(to:dir.appendingPathComponent("request.txt"))
                try Data(review.joined(separator:"\n").utf8).write(to:dir.appendingPathComponent("review.txt"))
                try Data(read.utf8).write(to:dir.appendingPathComponent("readback.txt"))
            }
            await send("智能骨转盘 日照 1秒 角度30；智能骨通道 光 驱动 日照 角度60 填色红 增量256")
            check(vm.pendingStudioReview == nil && vm.project == committed,"R13 invalid batch rejects driver too")
            await send("删除智能骨通道 光 驱动 日照 角度60 线宽")
            guard let removal = vm.pendingStudioReview else { check(false,"R13 no removal preview"); return }
            vm.finishStudioReview(removal,apply:true)
            check(vm.project.layers[0].smartChannels?.count == 12 && vm.project.layers[0].smartChannels?.contains(where:{ $0.property == .strokeWidth }) == false,"R13 remove one")
            vm.undo(); check(vm.project == committed,"R13 undo removal")
            vm.undo(); vm.undo()
            check(vm.project == base && !vm.history.canUndo,"R13 complete two-transaction undo")
        }
    }

    @MainActor static func smartActionController(_ evidence:URL?) async throws {
        guard let script = craftScripts.first(where:{ $0.id == "take" }) else { check(false,"missing take"); return }
        var base = Project(name:"迎风 · 智能动作")
        base.canvasWidth = 320; base.canvasHeight = 192; base.fps = 12; base.duration = 2.25
        base.transparentBackground = false; base.backgroundHex = "#101C33"
        let circle = VectorShape(fillHex:"#FBBA58",commands:Shapes.circle(center:Vec2(98,88), r:22))
        let art = VectorArt(shapes:[circle])
        base.layers = [Layer(name:"云",kind:.vector,art:art,pivot:art.bounds.center,bounds:art.bounds)]
        try installSmartTake(on:&base)
        let brief = StudioDeviceBrief.make(prompt:script.prompt,context:PlannerContext(project:base))
        check(brief?.instructions.contains("smart_record:") == true, "device contract smart_record")
        for chat in [true,false] {
            let vm = AppModel(); vm.project = base
            func send(_ text:String) async {
                if chat { await vm.sendChat(text) } else { await vm.generateAnimation(text,inChat:false) }
            }
            await send(script.prompt)
            guard let cancelled = vm.pendingStudioReview else { check(false,"R15 no record proposal \(vm.notices)"); continue }
            check(cancelled.summary.contains(where:{ $0.contains("3 条变化轨") }) && vm.project == base && !vm.history.canUndo,"R15 inspect before commit")
            vm.finishStudioReview(cancelled,apply:false)
            vm.finishStudioReview(cancelled,apply:true)
            check(vm.project == base && !vm.history.canUndo,"R15 cancelled preview cannot apply")
            await send(script.prompt)
            guard let pending = vm.pendingStudioReview else { check(false,"R15 no repeat proposal"); continue }
            vm.finishStudioReview(pending,apply:true)
            vm.finishStudioReview(pending,apply:true)
            guard let receipt = vm.lastStudioReceipt else { check(false,"R15 no receipt"); continue }
            let committed = vm.project
            check(committed == pending.proposed && vm.history.undoStack.count == 1 &&
                  receipt.tools == ["smart_record","smart_record","smart_driver","smart_driver","smart_driver"],"R15 single committed proposal")
            try verifySmartTake(committed)
            if let root = evidence, chat {
                let dir = root.appendingPathComponent("R15")
                try FileManager.default.createDirectory(at:dir,withIntermediateDirectories:true)
                try ProjectPack.save(base,audioURL:nil,to:dir.appendingPathComponent("Before.animuse-pack"))
                let output = dir.appendingPathComponent("After.animuse-pack")
                try ProjectPack.save(committed,audioURL:nil,to:output)
                let opened = try ProjectPack.load(Data(contentsOf:output)).0
                check(opened == committed,"R15 actual chat pack")
                try Data(HTMExport.encode(project:opened,audio:nil,options:.init(fps:12)).utf8).write(to:dir.appendingPathComponent("After.html"))
                try Data(receipt.json.utf8).write(to:dir.appendingPathComponent("receipt.json"))
                try Data(script.prompt.utf8).write(to:dir.appendingPathComponent("request.txt"))
                try Data(pending.summary.joined(separator:"\n").utf8).write(to:dir.appendingPathComponent("review.txt"))
            }
            await send("检查智能骨")
            guard let request = vm.pendingStudioHandoff, case .inspection(let read) = request.kind else {
                check(false,"R15 no dial readback"); continue
            }
            check(read.contains("layerX") && read.contains("风向") && read.contains("layerOpacity"),"R15 readback")
            vm.finishStudioHandoff(request,confirm:false)
            await send("智能骨转盘 风向 1秒 角度20 线性；录制智能拨杆 迎风 沿用 风向 角度45")
            check(vm.pendingStudioReview == nil && vm.project == committed && vm.history.undoStack.count == 1, "R15 occupied branch rolls back previous action")
            vm.undo()
            check(vm.project == base && !vm.history.canUndo,"R15 single undo")
        }
    }
    #endif
}
