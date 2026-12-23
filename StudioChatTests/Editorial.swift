import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

extension StudioChatTests {
    static let editorialScripts:[(id:String,prompt:String,wire:String)] = [
        ("art","画布尺寸 320×180；画布底色 #102244；画布渐变 #101B32 到 #2F7EA1 角度60；绘制几何 灯 星形 中心104,51 尺寸34,34 填色#FFAC29 描边#FFFFFF 宽2 数量6 比例0.5；绘制几何 月 椭圆 中心220,38 尺寸35,35 填色#FFDCA8 描边- 宽0；绘制几何 云 椭圆 中心145,51 尺寸108,16 填色#BBDEFD55 描边- 宽0",#"""
        {"actions":[
          {"preset":"canvas_size","target":"canvas","x":320,"y":180},
          {"preset":"canvas_fill","target":"canvas","shape":"solid","color":"#102244"},
          {"preset":"canvas_gradient","target":"canvas","color":"#101B32","color2":"#2F7EA1","rotate":60},
          {"preset":"draw_geometry","target":"灯","shape":"star","x":104,"y":51,"moveX":34,"moveY":34,"color":"#FFAC29","color2":"#FFFFFF","size":2,"from":6,"value":0.5},
          {"preset":"draw_geometry","target":"月","shape":"ellipse","x":220,"y":38,"moveX":35,"moveY":35,"color":"#FFDCA8","size":0,"from":5,"value":0.45},
          {"preset":"draw_geometry","target":"云","shape":"ellipse","x":145,"y":51,"moveX":108,"moveY":16,"color":"#BBDEFD55","size":0,"from":5,"value":0.45}
        ]}
        """#),
        ("depth","图层改名 灯 改为 晨星；图层眼睛 月 隐藏；调整层序 晨星 置顶；复制画稿 月 改为 月影；水平翻稿 月影；图层晨星深度设为6米；图层云深度设为18米；新建隔离组 天光 成员 晨星,云",#"""
        {"actions":[
          {"preset":"layer_rename","target":"灯","switchTo":"晨星"},
          {"preset":"layer_eye","target":"月","shape":"hide"},
          {"preset":"layer_order","target":"晨星","shape":"front"},
          {"preset":"layer_copy","target":"月","switchTo":"月影"},
          {"preset":"layer_flip","target":"月影"},
          {"preset":"plane_depth","target":"晨星","value":6},
          {"preset":"plane_depth","target":"云","value":18},
          {"preset":"group_create","target":"天光","switchTo":"晨星,云"}
        ]}
        """#),
        ("bones","添加骨骼 主控 根 位置100,50 长60 角度0；添加骨骼 指节 父 主控 位置60,0 长12 角度20；骨骼改名 指节 改为 末梢；添加骨骼 临时 父 主控 位置55,0 长9 角度30；删除末骨 临时；隔离合成 天光 滤色 1秒 不透明度0.7",#"""
        {"actions":[
          {"preset":"bone_add","target":"主控","shape":"root","x":100,"y":50,"size":60,"rotate":0},
          {"preset":"bone_add","target":"指节","shape":"child","switchTo":"主控","x":60,"y":0,"size":12,"rotate":20},
          {"preset":"bone_rename","target":"指节","switchTo":"末梢"},
          {"preset":"bone_add","target":"临时","shape":"child","switchTo":"主控","x":55,"y":0,"size":9,"rotate":30},
          {"preset":"bone_delete","target":"临时"},
          {"preset":"group_composite","target":"天光","shape":"screen","from":1,"opacity":0.7}
        ]}
        """#),
        ("mask","蒙版堆栈 天光 月 添加:正常:0.8；分发组蒙版 天光 豁免 云",#"""
        {"actions":[
          {"preset":"mask_stack","target":"天光","switchTo":"月","text":"add:normal:0.8"},
          {"preset":"group_mask_split","target":"天光","switchTo":"云"}
        ]}
        """#),
        ("members","联动组蒙版 天光 隐藏全部 云:隐加",#"""
        {"actions":[{"preset":"group_mask_members","target":"天光","shape":"hide","switchTo":"云:addHidden"}]}
        """#),
        ("travel","指定朝向 行走 成员 左视 左侧；指定朝向 行走 成员 右视 右侧；按位移转向 行走 驱动 躯干 0到1秒 阈值0.1；切换嵌套骨架 表情 成员 微笑 2秒",#"""
        {"actions":[
          {"preset":"rig_facing","target":"行走","switchTo":"左视","shape":"left"},
          {"preset":"rig_facing","target":"行走","switchTo":"右视","shape":"right"},
          {"preset":"rig_motion","target":"行走","switchTo":"躯干","from":0,"to":1,"value":0.1},
          {"preset":"rig_path","target":"表情","switchTo":"微笑","from":2}
        ]}
        """#),
        ("assemble","母片插镜 镜1 源0 入12 长24 场次 灯亮；母片插镜 镜2 源0 入42 长12 场次 回望；母片裁镜 镜2 入40 长14；母片混音 镜1 增益0.7 先入3 延出5 淡入2 淡出4；母片复制 镜1 到镜3；母片拆镜 镜1 偏移8；母片场次 镜3 改为 风起；母片移场 镜1 后移",#"""
        {"actions":[
          {"preset":"master_insert","target":"master","from":0,"to":0,"x":12,"value":24,"text":"灯亮"},
          {"preset":"master_insert","target":"master","from":1,"to":0,"x":42,"value":12,"text":"回望"},
          {"preset":"master_trim","target":"master","from":1,"x":40,"value":14},
          {"preset":"master_audio","target":"master","from":0,"value":0.7,"x":3,"y":5,"moveX":2,"moveY":4},
          {"preset":"master_duplicate","target":"master","from":0,"to":2},
          {"preset":"master_split","target":"master","from":0,"value":8},
          {"preset":"master_scene","target":"master","from":2,"text":"风起"},
          {"preset":"master_move_scene","target":"master","from":0,"shape":"next"}
        ]}
        """#),
        ("revise","母片移镜 镜4 到镜1；母片删镜 镜4；清除朝向 行走 成员 左视",#"""
        {"actions":[
          {"preset":"master_move","target":"master","from":3,"to":0},
          {"preset":"master_remove","target":"master","from":3},
          {"preset":"rig_facing_clear","target":"行走","switchTo":"左视"}
        ]}
        """#)
    ]

    static func editorialReply(_ request:URLRequest) -> String {
        if request.url?.path.contains("/editorial-fill-masks/") == true { return fillMaskWire }
        if request.url?.path.contains("/editorial-turn-motion/") == true { return turnMotionWire }
        if request.url?.path.contains("/editorial-turn-courier/") == true { return courierMotionWire }
        guard let path = request.url?.path,
              let job = editorialScripts.first(where:{ path.contains("/editorial-" + $0.id + "/") }) else { return "[]" }
        var body = fixtureUploadBody(request) ?? Data()
        if body.isEmpty, let stream = request.httpBodyStream {
            stream.open(); defer { stream.close() }
            var bytes = [UInt8](repeating:0,count:4096)
            while body.count < 700000 {
                let n = stream.read(&bytes,maxLength:bytes.count)
                if n <= 0 { break }
                body.append(contentsOf:bytes.prefix(n))
            }
        }
        let raw = String(decoding:body,as:UTF8.self)
        if raw.contains("SECRET_STAGED") || raw.contains("LOCAL-ORIGIN") || raw.contains("iVBOR") { return "[]" }
        if job.id == "revise" {
            guard ["film_master fps=24 frames=62 cuts=4","master_cut index=0 source=0 start=40 count=14","rig_facing 行走","右视=right"].allSatisfy(raw.contains),
                !raw.contains("风起"), !raw.contains("灯亮") else { return #"{"actions":[],"reply":"missing editor state"}"# }
        }
        return job.wire
    }
    static func editorialFixture() throws -> Project {
        var p = Project(name:"晨星 · 剪辑排练")
        p.canvasWidth = 640; p.canvasHeight = 360; p.fps = 24; p.duration = 4
        var driver = Bone(name:"躯干",head:Vec2(75,119),length:18)
        driver.anim.x.setKey(time:0,value:0,easing:.linear)
        driver.anim.x.setKey(time:1,value:100,easing:.linear)
        let left = Bone(name:"左视",parentID:driver.id,length:12)
        let right = Bone(name:"右视",parentID:driver.id,length:12)
        let a = Bone(name:"沉思",parentID:right.id,length:8)
        let b = Bone(name:"微笑",parentID:right.id,length:8)
        p.bones = [driver,left,right,a,b]
        func append(_ bone:Bone,_ name:String,_ x:Double,_ y:Double,_ radius:Double,_ color:String) {
            let center = Vec2(x,y)
            let art = VectorArt(shapes:[VectorShape(fillHex:color,commands:Shapes.circle(center:center,r:radius))])
            p.layers.append(Layer(name:name,kind:.vector,order:p.maxOrder+1,art:art,pivot:center,bounds:art.bounds,
                                  boundBoneIDs:[bone.id],bindingMode:.rigid))
        }
        append(left,"左影",68,119,17,"#ED9466")
        append(right,"右影",82,119,17,"#FCDB9E")
        append(a,"右眼",88,114,3,"#152340")
        append(b,"笑眼",88,114,3,"#3A9988")
        try p.addRigSet(name:"行走",roots:[left.id,right.id])
        try p.addRigSet(name:"表情",roots:[a.id,b.id])
        try ProjectFile.validate(p)
        return p
    }
    static func editorialProof(session:URLSession) async throws -> Set<String> {
        try await motionTurnProof(session:session)
        let base = try editorialFixture()
        let out = ProcessInfo.processInfo.environment["ANIMUSE_EDITORIAL_EVIDENCE"].map { URL(fileURLWithPath:$0) }
        if let out {
            try FileManager.default.createDirectory(at:out,withIntermediateDirectories:true)
            try ProjectPack.save(base,audioURL:nil,to:out.appendingPathComponent("00-base.animuse-pack"))
        }
        let expectedTools = Set(StudioEditorial.allCases.map(\.rawValue))
        var proven = expectedTools
        for provider in [CloudProvider.openAI,.anthropic] {
            var p = base, history = History(), commits = [base], actual = Set<String>()
            let epoch = UUID()
            for (i,job) in editorialScripts.enumerated() {
                let label = "\(provider) \(job.id)"
                let http = CloudPlanner(baseURL:"https://example.invalid/editorial-\(job.id)/v1",apiKey:"fixture",model:"fixture",provider:provider,session:session)
                if job.id == "revise" {
                    let stale = try await http.plan(prompt:job.prompt,context:PlannerContext(project:base))
                    check(stale.actions.isEmpty && stale.reply == "missing editor state",label + " stale editor rejected")
                }
                let model = try await http.plan(prompt:job.prompt,context:PlannerContext(project:p))
                let local = try await builtin(job.prompt,p), expected = try PlanParser.parse(job.wire)
                check(local.actions == expected.actions,label + " local protocol \(local.actions.map(\.preset)) \(local.reply)")
                check(model.actions == expected.actions,label + " network protocol \(model.actions.map(\.preset)) \(model.reply)")
                let tx = await PreparedPlan.prepareForEditor(model,project:p,at:0)
                guard let review = StudioReview(tx,original:p,epoch:epoch,revision:i,request:job.prompt,at:0,inChat:true,wasPlaying:false)
                else { check(false,label + " preview: \(tx.report.items.map(\.status)) \(tx.failure ?? "")"); break }
                check(review.summary.count == expected.actions.count && tx.effects.isEmpty && StudioReview.required(model,explicit:false),label + " reviewed")
                check(review.accept(current:p,time:0,epoch:epoch,revision:i+1,history:&history) == nil && history.undoStack.count == i,label + " stale review rejected")
                guard let accepted = review.accept(current:p,time:0,epoch:epoch,revision:i,history:&history),
                      let receipt = StudioReceipt(review,result:accepted,revision:i+1) else { check(false,label + " commit"); break }
                let file = FileManager.default.temporaryDirectory.appendingPathComponent("editorial-\(UUID().uuidString).animuse-pack")
                defer { try? FileManager.default.removeItem(at:file) }
                try ProjectPack.save(accepted,audioURL:nil,to:file)
                let bytes = try Data(contentsOf:file)
                let previous = p
                p = try ProjectPack.load(bytes).0
                check(p == review.proposed && receipt.tools == expected.actions.map(\.preset),label + " commit/receipt/reopen")
                try editorialVerify(job.id,p,previous)
                commits.append(p); actual.formUnion(receipt.tools)
                if let out, provider == .openAI {
                    let stem = "0\(i+1)-" + job.id
                    try bytes.write(to:out.appendingPathComponent(stem + ".animuse-pack"))
                    try Data(job.prompt.utf8).write(to:out.appendingPathComponent(stem + ".txt"))
                    try Data(job.wire.utf8).write(to:out.appendingPathComponent(stem + ".actions.json"))
                    try Data(receipt.json.utf8).write(to:out.appendingPathComponent(stem + ".receipt.json"))
                    if job.id == "revise" { try Data(StudioInventory.manifest(p).utf8).write(to:out.appendingPathComponent("Catalog.json")) }
                }
            }
            for prior in commits.dropLast().reversed() {
                check(history.undo(current:p,time:0)?.0 == prior,"\(provider) undo batch")
                p = prior
            }
            for next in commits.dropFirst() {
                check(history.redo(current:p,time:0)?.0 == next,"\(provider) redo batch")
                p = next
            }
            proven.formIntersection(actual)
            check(expectedTools.isSubset(of:actual),"\(provider) missing editorial edits \(expectedTools.subtracting(actual))")
        }
        try await editorialBoundaries(base)
        #if ANIMUSE_CONTROLLER_HOST
        proven.formUnion(try await shotCameraProof())
        proven.formUnion(try await masterPictureProof())
        proven.formUnion(try await masterSoundTakeProof())
        proven.formUnion(try await masterRollProof())
        proven.formUnion(try await masterSlideProof())
        proven.formUnion(try await masterSlipProof())
        proven.formUnion(try await masterExtractProof())
        proven.formUnion(try await masterOverwriteProof())
        proven.formUnion(try await masterRelocateProof())
        proven.formUnion(try await masterInsertSpanProof())
        proven.formUnion(try await masterLiftProof())
        try await masterPairedLiftProof()
        try await masterRecoveryReadProof()
        try await editorialController(base)
        try await layerTransferController()
        try await memberMaskController()
        try await fillMaskController(session:session)
        #endif
        return proven
    }

    #if ANIMUSE_CONTROLLER_HOST
    @MainActor static func memberMaskController() async throws {
        var p = Project(name:"分层窗景")
        p.canvasWidth = 160; p.canvasHeight = 96; p.duration = 1; p.fps = 24; p.transparentBackground = true
        var folder = Layer(name:"窗景",kind:.group,order:1)
        folder.isolatedGroup = true
        func add(_ name:String, _ x:Double, _ end:Double, _ h:Double, _ color:String) {
            let r = Rect(minX:x,minY:0,maxX:end,maxY:h)
            let art = VectorArt(shapes:[VectorShape(fillHex:color,commands:Shapes.rect(r))])
            let layer = Layer(name:name,kind:.vector,parentID:folder.id,order:p.layers.count+2,visible:true,art:art,bounds:r)
            p.layers.append(layer); folder.childIDs.append(layer.id)
        }
        add("窗框",8,108,96,"#FFFFFF")
        add("云影",36,60,96,"#101023")
        add("霞光",0,160,96,"#DF354C")
        add("横梁",0,160,8,"#FFA652")
        p.layers[0].anim.x.setKey(time:0,value:0,easing:.linear)
        p.layers[0].anim.x.setKey(time:0.5,value:16)
        p.layers.append(folder)
        try ProjectFile.validate(p)
        let text = "联动组蒙版 窗景 隐藏全部 窗框:隐加,云影:隐减,横梁:豁免"
        let local = try await builtin(text,p)
        check(local.actions.count == 1 && local.actions.first?.preset == "group_mask_members","member grammar")
        for seed in ["显示全部","沿用组栈","隐藏全部","关闭"] {
            guard let a = StudioPhrases.plan("联动组蒙版 窗景 " + seed)?.actions.first else { check(false,"missing seed " + seed); return }
            check(StudioEditorial.maskMembers.valid(a),"valid seed " + seed)
        }
        for role in MemberMask.Role.allCases {
            let cmd = "联动组蒙版 窗景 显示全部 窗框:" + role.title
            check(StudioPhrases.plan(cmd)?.actions.first?.switchTo == "窗框:" + role.rawValue,"localized role " + role.title)
        }
        for cmd in ["联动组蒙版 窗景 关闭 云影:隐加","联动组蒙版 窗景 隐藏全部 窗框:隐加,窗框:豁免","联动组蒙版 窗景 隐藏全部 窗框:无效"] {
            check(StudioPhrases.plan(cmd)?.actions.isEmpty == true,"reject malformed: " + cmd)
        }
        for cmd in ["联动组蒙版 窗景 显示全部 窗框:隐加","联动组蒙版 窗景 关闭"] {
            check(StudioActions.checkedModelPlan(local,prompt:cmd).actions.isEmpty,"reject role widening: " + cmd)
        }
        // A read-only command has its own local plan and must replace
        // the proposed edit, not become an empty plan.
        let safe = StudioActions.checkedModelPlan(local,prompt:"检查蒙版")
        check(safe.actions.count == 1 && !safe.clearFirst &&
              safe.actions == StudioDiscovery.localPlan("检查蒙版")?.actions &&
              safe.actions.first?.shape == "masks","inspection displaces unrequested mask edit")
        for chat in [true,false] {
            let vm = AppModel()
            vm.project = p
            func send(_ prompt:String) async {
                if chat { await vm.sendChat(prompt) } else { await vm.generateAnimation(prompt,inChat:false) }
            }
            await send("画布底色 #113355；联动组蒙版 窗景 隐藏全部 不存在:隐加")
            check(vm.project == p && vm.pendingStudioReview == nil && !vm.history.canUndo,"atomic invalid member refusal")
            await send(text)
            guard let preview = vm.pendingStudioReview else { check(false,"missing member preview"); continue }
            check(vm.project == p && preview.proposed.layer(folder.id)?.memberMask?.rules.count == 3,"private member proposal")
            vm.finishStudioReview(preview,apply:false)
            check(vm.project == p && !vm.history.canUndo,"cancel member preview")
            await send(text)
            guard let stale = vm.pendingStudioReview else { check(false,"missing stale member proposal"); continue }
            vm.revision += 1; vm.finishStudioReview(stale,apply:true)
            check(vm.project == p && !vm.history.canUndo,"stale members blocked")
            await send(text)
            guard let approved = vm.pendingStudioReview else { check(false,"missing member approval"); continue }
            vm.finishStudioReview(approved,apply:true)
            guard let receipt = vm.lastStudioReceipt else { check(false,"missing member receipt"); continue }
            check(receipt.tools == ["group_mask_members"] && vm.project == approved.proposed && vm.history.undoStack.count == 1,"one approved link edit")
            let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".animuse-pack")
            defer { try? FileManager.default.removeItem(at:file) }
            try ProjectPack.save(vm.project,audioURL:nil,to:file)
            let bytes = try Data(contentsOf:file)
            let reopened = try ProjectPack.load(bytes).0
            check(reopened == vm.project && reopened.layers[0].visible && !reopened.renderOrder[0].visible,"restored source keeps its authored eye")
            let report = try editorialInspection("检查蒙版堆栈",in:reopened,at:0)
            check(["group_mask_members 隐藏全部","窗框:隐加","云影:隐减","霞光:接收","横梁:豁免"].allSatisfy(report.contains),"inspect actual roles: " + report)
            if chat, let root = ProcessInfo.processInfo.environment["ANIMUSE_MASK_EVIDENCE"] {
                let out = URL(fileURLWithPath:root)
                try FileManager.default.createDirectory(at:out,withIntermediateDirectories:true)
                try bytes.write(to:out.appendingPathComponent("Window.animuse-pack"))
                let html = HTMExport.encode(project:reopened,audio:nil,options:.init(fps:p.fps))
                try Data(html.utf8).write(to:out.appendingPathComponent("Window.html"))
                try Data(receipt.json.utf8).write(to:out.appendingPathComponent("Window.receipt.json"))
                try Data((text + "\n" + report).utf8).write(to:out.appendingPathComponent("Window.txt"))
                for f in [0,6,12] {
                    let bytes = try StandaloneSVG.encode(reopened,time:Double(f)/24)
                    try bytes.write(to:out.appendingPathComponent("Window-\(f).svg"))
                }
            }
            let addition = "绘制几何 新芽 矩形 中心80,60 尺寸160,12 填色#24A86F 描边- 宽0；联动组蒙版 窗景 加入 新芽"
            await send(addition)
            guard let join = vm.pendingStudioReview else { check(false,"missing add+receive"); continue }
            check(vm.project == reopened,"pending child is private")
            vm.finishStudioReview(join,apply:true)
            let added = vm.project
            let leaf = added.layers.first { $0.name == "新芽" }
            check(leaf?.parentID == folder.id && leaf?.maskStencils.isEmpty == true &&
                  added.renderOrder.first { $0.name == "新芽" }?.maskStencils.map(\.source) == [p.layers[0].id,p.layers[1].id] &&
                  vm.lastStudioReceipt?.tools == ["draw_geometry","group_mask_members"],"new art inherits rules, no mask copy")
            try ProjectPack.save(added,audioURL:nil,to:file)
            let addedBytes = try Data(contentsOf:file)
            let addedReopen = try ProjectPack.load(addedBytes).0
            check(addedReopen == added,"new child reopens")
            if chat, let root = ProcessInfo.processInfo.environment["ANIMUSE_MASK_EVIDENCE"] {
                let out = URL(fileURLWithPath:root)
                try addedBytes.write(to:out.appendingPathComponent("Added.animuse-pack"))
                let html = HTMExport.encode(project:addedReopen,audio:nil,options:.init(fps:p.fps))
                try Data(html.utf8).write(to:out.appendingPathComponent("Added.html"))
                if let receipt = vm.lastStudioReceipt {
                    try Data(receipt.json.utf8).write(to:out.appendingPathComponent("Added.receipt.json"))
                }
                try Data(addition.utf8).write(to:out.appendingPathComponent("Added.txt"))
                for f in [0,6,12] {
                    let bytes = try StandaloneSVG.encode(addedReopen,time:Double(f)/24)
                    try bytes.write(to:out.appendingPathComponent("Added-\(f).svg"))
                }
            }
            vm.undo()
            check(vm.project == reopened,"undo add+receive in one transaction")
            await send("联动组蒙版 窗景 关闭")
            guard let off = vm.pendingStudioReview else { check(false,"off needs preview"); continue }
            vm.finishStudioReview(off,apply:true)
            check(vm.project == p && vm.history.undoStack.count == 2,"disabling restores all masks and eyes")
            vm.undo()
            check(vm.project == reopened,"undo off restores policy")
            vm.undo()
            check(vm.project == p && vm.exportRequests.isEmpty && vm.imported.isEmpty,"one undo restores source")
        }
        print("PASS member masks: both controller entry points, review/cancel/stale/commit, atomic failure, readback, real pack reopen, disable and undo")
    }
    #endif
}

extension StudioChatTests {
    static func editorialInspection(_ prompt:String,in p:Project,at t:Double = 2.25) throws -> String {
        guard let a = StudioDiscovery.localPlan(prompt)?.actions.first,
              case let .inspection(result) = try StudioHandoff.resolve(a,project:p,playhead:t)
        else { check(false,"missing local inspection: " + prompt); return "" }
        return result
    }

    static func editorialVerify(_ id:String,_ p:Project,_ previous:Project) throws {
        func inspect(_ prompt:String,_ part:String) throws {
            let text = try editorialInspection(prompt,in:p)
            check(text.contains(part),"\(prompt) missing \(part): \(text.prefix(450))")
        }
        func layer(_ name:String) -> Layer? { StudioActions.exactLayer(name,in:p) }
        let group = layer("天光")
        switch id {
        case "art":
            check(p.canvasWidth == 320 && p.canvasHeight == 180 && p.backgroundGradient?.angleDeg == 60 && !p.transparentBackground,"custom canvas + gradient")
            check(layer("灯")?.art?.shapes.first?.fillHex == "#FFAC29" && layer("云")?.art?.shapes.first?.fillHex == "#BBDEFD55","star and translucent cloud are editable shapes")
            try inspect("检查画布","320×180")
        case "depth":
            check(StudioActions.exactLayer("灯",in:previous)?.id == layer("晨星")?.id && layer("月")?.visible == false,"rename identity + eye")
            check(group?.isolatedGroup == true && layer("晨星")?.parentID == group?.id && layer("云")?.parentID == group?.id,"isolated group")
            check(layer("月影")?.pivot.x == 100 && layer("月")?.pivot.x == 220 && layer("月影")?.id != layer("月")?.id,"independent mirror")
            check(p.camera.multiplane?.enabled == true && layer("晨星")?.planeDistance == 6 && layer("云")?.planeDistance == 18,"cross depth group retains planes")
            try inspect("检查组隔离","2 个景深平面")
            try inspect("检查组隔离","6.0 / 18.0")
            try inspect("检查层序","眼睛关")
        case "bones":
            let leaf = StudioActions.exactBone("末梢",in:p)
            check(leaf != nil && leaf?.parentID == StudioActions.exactBone("主控",in:p)?.id && p.bones.count == previous.bones.count+2 && !p.bones.contains(where: { $0.name == "临时" }),"root/child rename + clean leaf delete")
            check(group?.blendMode == .screen && group?.anim.opacity.value(at:1) == 0.7,"cross-depth blend + group opacity")
        case "mask":
            check(group?.isolatedGroup == true && group?.maskStencils.isEmpty == true && group?.blendMode == .screen,"mask split keeps group")
            check(layer("晨星")?.maskStencils.first?.source == layer("月")?.id && layer("云")?.maskStencils.isEmpty == true,"live mask routed to nonexempt child")
        case "members":
            check(group?.memberMask?.seed == .hide && group?.memberMask?.rules.first?.child == layer("云")?.id,"member identity")
            let leaf = p.renderOrder.first { $0.name == "晨星" }
            check(leaf?.maskStencils.count == 2 && leaf?.maskStencils.first?.source == layer("云")?.id && leaf?.maskStencils.last?.source == layer("月")?.id,"inherited mask intersects existing")
            try inspect("检查蒙版堆栈","云:隐加")
        case "travel":
            guard let left = layer("左影"), let right = layer("右影"), let eye = layer("笑眼") else { check(false,"missing facing art"); return }
            let moving = Pose(project:p,time:0.5), after = Pose(project:p,time:1.5), nested = Pose(project:p,time:2.25)
            check(moving.isVisible(right) && !moving.isVisible(left) && after.isVisible(left),"authored side activated; original branch restored")
            check(nested.isVisible(eye) && nested.isVisible(right) && !nested.isVisible(left),"select nested path revives containing right branch")
            try inspect("检查骨架朝向","右视:右侧")
            try inspect("检查骨架朝向","微笑:未标记（当前）")
            try inspect("检查动画层","右影")
        case "assemble":
            guard let m = p.filmMaster, m.cuts.count == 4 else { check(false,"missing master"); return }
            check(m.frames == 62 && m.cuts.map(\.scene) == ["风起","灯亮","灯亮","灯亮"] && m.cuts.map(\.count) == [14,8,16,24],"master scene move + split")
            check(m.cuts[1].lead == 3 && m.cuts[1].fadeIn == 2 && m.cuts[1].tail == 0 && m.cuts[2].tail == 5 && m.cuts[2].fadeOut == 4 && m.cuts[2].lead == 0,"sound continuity across split")
            try inspect("检查母时间轴","镜1 场次「风起」")
        case "revise":
            check(p.filmMaster?.frames == 46 && p.filmMaster?.cuts.map(\.count) == [24,14,8],"reorder + remove cut")
            check(StudioActions.exactBone("左视",in:p)?.rigFacing == nil && StudioActions.exactBone("右视",in:p)?.rigFacing == .right,"clear facing only on requested branch")
            try inspect("检查母片帧 24","镜2 · 源0 第 40 帧")
            try inspect("检查母时间轴 镜2","镜2 场次「风起」")
            try inspect("检查母片帧 46","不在母时间轴范围")
            try inspect("检查Moho原件","缺少原件指纹")
        default: check(false,"unverified editorial stage")
        }
    }

    static func editorialBoundaries(_ p:Project) async throws {
        for script in editorialScripts {
            let proposal = try PlanParser.parse(script.wire)
            for a in proposal.actions {
                guard let op = StudioEditorial(rawValue:a.preset) else { continue }
                check(op.valid(a),"editorial contract \(a.preset)")
                let brief = StudioDeviceBrief.make(prompt:a.preset,context:PlannerContext(project:p))
                check(brief?.instructions.contains(a.preset + ": " + op.spec) == true,"editorial device brief \(a.preset)")
                var forged = a; forged.svg = "file:///not-authorized"
                check(!op.valid(forged),"editorial rejects unrelated payload \(a.preset)")
                let values = try JSONSerialization.jsonObject(with:JSONEncoder().encode(a)) as! [String:Any]
                for k in op.requiredNumbers.map(\.rawValue) + ["pack","externalPath"] {
                    var d = values
                    if k == "pack" || k == "externalPath" { d[k] = "outside" } else { d.removeValue(forKey:k) }
                    let data = try JSONSerialization.data(withJSONObject:d)
                    check((try? JSONDecoder().decode(ActionSpec.self,from:data)) == nil,"strict editorial \(a.preset).\(k)")
                }
                if op.requiresExactRequest(a) {
                    check(StudioActions.checkedModelPlan(proposal,prompt:"检查一下").actions.isEmpty,"reject invented \(a.preset)")
                }
            }
        }
        func reject(_ text:String,_ base:Project) throws {
            guard let plan = StudioPhrases.plan(text), !plan.actions.isEmpty else { check(false,"negative syntax " + text); return }
            let tx = PreparedPlan.baked(plan, project: base, at: 0)
            check(tx.failure != nil && tx.editedProject == nil && tx.effects.isEmpty,"atomic denial " + text)
        }
        for suffix in ["母片插镜 镜1 源5 入0 长24 场次 风起","删除末骨 躯干","删除末骨 微笑","复制画稿 右影 改为 非法","调整层序 左影 下移","图层改名 左影 改为 右影","指定朝向 行走 成员 微笑 右侧","按位移转向 行走 驱动 躯干 0到1秒 阈值0.1","母片插镜 镜1 源0 入0 长24 场次 风起；母片混音 镜1 增益0.7 先入3 延出0 淡入2 淡出4"] {
            try reject("画布底色 #113355；" + suffix,p)
        }
        var late = p; late.duration = 720
        let u = try await edited("母片插镜 镜1 源0 入17000 长48 场次 夜色",late,at:710)
        check(u.filmMaster?.index(at:47)?.frame == 17047 && u.duration == 720,"absolute frame count independent of late playhead")
        for preset in CanvasFormat.presets {
            let q = try await edited("画布尺寸 \(preset.id)",p)
            check(q.layers == p.layers && q.bones == p.bones && q.canvasWidth == Double(preset.width) && q.canvasHeight == Double(preset.height),"no rescale " + preset.id)
        }
        check(!CanvasFormat.valid(8192,8192) && !CanvasFormat.valid(320.5,180) && !CanvasFormat.valid(.infinity,10),"format overflow guard")
        let gradient = try await edited("画布渐变 #102030 到 #A0B0C0 角度50",p)
        let clear = try await edited("画布底色 透明",gradient)
        let before = String(decoding:try StandaloneSVG.encode(gradient,time:0),as:UTF8.self)
        let after = String(decoding:try StandaloneSVG.encode(clear,time:0),as:UTF8.self)
        check(before.contains("url(#background)") && !after.contains("url(#background)") && clear.backgroundGradient == nil && clear.transparentBackground,"gradient → transparent clears actual SVG painting")
        var blocked = p
        _ = try StageLanes.apply(.note(name:"注记",text:"不可移动",start:0,end:1),in:&blocked)
        blocked.layers[0].order = 0; blocked.layers[1].order = 2; blocked.layers[4].order = 1
        try reject("调整层序 左影 上移",blocked)
        try reject("调整层序 左影 置顶",blocked)
        blocked.layers[4].order = 0
        try reject("调整层序 左影 上移",blocked)
        for k in GeometryPreset.Kind.allCases {
            let color = k == .spiral ? "#00000000" : "#FFAA11"
            let q = try await edited("绘制几何 图形 \(k.title) 中心200,100 尺寸120,45 填色\(color) 描边#22CCDD 宽2",p)
            check(q.layers.last?.name == "图形" && q.layers.last?.art?.shapes.isEmpty == false,"editable " + k.rawValue)
        }
        try await editorialMedia(p)
    }
    static func editorialMedia(_ p:Project) async throws {
        var q = p
        q.mohoOrigin = PortableMedia.fingerprint(Data("LOCAL-ORIGIN".utf8))
        let text = try editorialInspection("检查Moho原件 图层 左影",in:q)
        check(text.contains("已记录原件指纹") && text.contains("未读取原件") && text.contains("范围：1 层"),"scoped local source eligibility only")
        let path = FileManager.default.temporaryDirectory.appendingPathComponent("staged-\(UUID().uuidString).animuse-pack")
        defer { try? FileManager.default.removeItem(at:path) }
        try ProjectPack.save(p,audioURL:nil,to:path)
        let data = try Data(contentsOf:path)
        try q.editFilmMaster { $0.sources = [.init(name:"SECRET_STAGED",frames:96,hasAudio:false,pack:data)] }
        let staged = try await edited("母片插镜 镜1 源1 入15 长20 场次 隐私标题",q)
        let context = CloudPlanner.systemPrompt(context:PlannerContext(project:staged))
        check(staged.filmMaster?.sources.first?.pack == data && staged.filmMaster?.index(at:19)?.frame == 34 && staged.filmMaster?.index(at:19)?.source == 1,"reference only staged media")
        check(context.contains("staged source:frames:audio 1:96:false") && !context.contains("SECRET_STAGED") && !context.contains("隐私标题") && !context.contains(data.base64EncodedString()),"only editorial source numbers in remote prompt")
        let resize = try await builtin("画布尺寸 1920×1080",staged)
        check(PreparedPlan.baked(resize, project: staged, at: 0).editedProject == nil,"external canvas dimensions frozen")
        var turn = try stageFixture()
        var dot = turn.layers[0]; dot.id = UUID(); dot.name = "远耳"; dot.order = turn.maxOrder + 1
        turn.layers.append(dot)
        let command = "透视转身 正面 到 侧面 0到1秒 转角90 交接0.5"
        let strict = try await builtin(command,turn)
        check(PreparedPlan.baked(strict, project: turn, at: 0).editedProject == nil,"missing pair refuses to guess")
        let permissive = try await builtin(command + " 允许遮挡",turn)
        check(StudioActions.checkedModelPlan(permissive,prompt:command).actions.isEmpty,"provider cannot assume occlusion")
        let baked = try await edited(command + " 允许遮挡",turn)
        let art = baked.layers.filter { $0.tags.contains("turn:surface") && $0.name.contains("远耳") }
        let early = Pose(project:baked,time:0.25), late = Pose(project:baked,time:0.75)
        check(art.count == 2 && art.filter(early.isVisible).count == 1 && !art.contains(where:late.isVisible),"occlusion bakes real visibility")
    }
    #if ANIMUSE_CONTROLLER_HOST
    @MainActor static func editorialController(_ p:Project) async throws {
        for chat in [true,false] {
            let vm = AppModel()
            vm.project = p
            func send(_ text:String) async {
                if chat { await vm.sendChat(text) } else { await vm.generateAnimation(text,inChat:false) }
            }
            let text = "母片插镜 镜1 源0 入10 长30 场次 分镜；母片拆镜 镜1 偏移10"
            await send(text)
            guard let review = vm.pendingStudioReview else { check(false,"no master preview"); continue }
            check(vm.project == p && !vm.history.canUndo,"editorial preview is private")
            vm.finishStudioReview(review,apply:false)
            check(vm.project == p && !vm.history.canUndo,"editorial cancel no edit")
            await send(text)
            guard let accepted = vm.pendingStudioReview else { check(false,"no second master preview"); continue }
            vm.finishStudioReview(accepted,apply:true)
            check(vm.history.undoStack.count == 1 && vm.project == accepted.proposed && vm.lastStudioReceipt?.tools == ["master_insert","master_split"],"master commit via controller")
            vm.plannerKind = .cloud; vm.cloudAPIKey = "fixture"
            await send("检查母片帧 10")
            guard let pending = vm.pendingStudioHandoff, case let .inspection(report) = pending.kind else { check(false,"missing master frame readback"); continue }
            check(report.contains("镜2 · 源0 第 20 帧") && vm.lookupCount == 0,"local frame lookup with cloud selected")
            vm.finishStudioHandoff(pending,confirm:false)
            for (name,tool) in [("打开母时间轴",StudioTool.master),("打开Moho原件回写",.moho)] {
                await send(name)
                guard let handoff = vm.pendingStudioHandoff, case let .tool(selected) = handoff.kind else { check(false,"missing tool " + name); continue }
                check(selected == tool && vm.lookupCount == 0,"explicit local handoff " + name)
                vm.finishStudioHandoff(handoff,confirm:false)
            }
            vm.undo()
            check(!vm.history.canUndo && vm.project == p && vm.exportRequests.isEmpty && vm.imported.isEmpty,"one undo restores project with no file/device side effects")
        }
    }
    #endif
}

extension StudioChatTests {
    static let turnMotionPrompt = "透视转身 正面 到 侧面 0到1秒 转角90 交接0.5 保留动作 允许遮挡"
    static let turnMotionWire = #"{"actions":[{"preset":"rig_turn","target":"正面","switchTo":"侧面","from":0,"to":1,"rotate":90,"value":0.5,"shape":"motion","hint":"occlusion"}]}"#
    static let courierMotionPrompt = [
        "透视转身 右行 到 右望 0.5到1秒 转角-42 交接0.55 保留动作 允许遮挡",
        "透视转身 右望 到 右行 1到1.5秒 转角42 交接0.45 保留动作 允许遮挡",
        "透视转身 右行 到 正视 2到2.5秒 转角-90 交接0.55 保留动作 允许遮挡",
        "透视转身 正视 到 左行 2.5到3秒 转角-90 交接0.45 保留动作 允许遮挡",
        "透视转身 左行 到 左望 3.5到4秒 转角42 交接0.55 保留动作 允许遮挡",
        "透视转身 左望 到 左行 4到4.5秒 转角-42 交接0.45 保留动作 允许遮挡"
    ].joined(separator:"；")
    static let courierMotionWire = #"""
    {"actions":[
        {"preset":"rig_turn","target":"右行","switchTo":"右望","from":0.5,"to":1,"rotate":-42,"value":0.55,"shape":"motion","hint":"occlusion"},
        {"preset":"rig_turn","target":"右望","switchTo":"右行","from":1,"to":1.5,"rotate":42,"value":0.45,"shape":"motion","hint":"occlusion"},
        {"preset":"rig_turn","target":"右行","switchTo":"正视","from":2,"to":2.5,"rotate":-90,"value":0.55,"shape":"motion","hint":"occlusion"},
        {"preset":"rig_turn","target":"正视","switchTo":"左行","from":2.5,"to":3,"rotate":-90,"value":0.45,"shape":"motion","hint":"occlusion"},
        {"preset":"rig_turn","target":"左行","switchTo":"左望","from":3.5,"to":4,"rotate":42,"value":0.55,"shape":"motion","hint":"occlusion"},
        {"preset":"rig_turn","target":"左望","switchTo":"左行","from":4,"to":4.5,"rotate":-42,"value":0.45,"shape":"motion","hint":"occlusion"}
    ]}
    """#

    static func motionTurnProof(session: URLSession) async throws {
        var p = try stageFixture()
        for i in p.bones.indices where ["正面","侧面"].contains(p.bones[i].name) {
            for (t,rise) in [(0.0,0.0),(0.5,-19.0),(1.0,0.0)] {
                p.bones[i].anim.y.setKey(time:t,value:rise,easing:.linear)
            }
        }
        var ear = p.layers[0]; ear.id = UUID(); ear.name = "单侧耳坠"; ear.order = p.maxOrder + 1
        p.layers.append(ear)
        let dir = ProcessInfo.processInfo.environment["ANIMUSE_TURN_EVIDENCE"].map { URL(fileURLWithPath:$0) }
        for large in [false,true] {
            let prompt = large ? courierMotionPrompt : turnMotionPrompt
            let expected = try PlanParser.parse(large ? courierMotionWire : turnMotionWire)
            let before: Project
            if large {
                guard let dir else { continue }
                before = try ProjectPack.load(Data(contentsOf:dir.appendingPathComponent("Harbor-Input.animuse-pack"))).0
            } else { before = p }
            let local = try await builtin(prompt,before)
            check(local.actions == expected.actions,"turn motion Chinese routes match wire")
            if !large {
                let head = "透视转身 正面 到 侧面 0到1秒 转角90 交接0.5"
                let reversed = try await builtin(head + " 允许遮挡 保留动作",p)
                check(reversed.actions == expected.actions,"turn motion option order")
                check(StudioPhrases.plan(head + " 保留动作 保留动作")?.actions.isEmpty != false,"reject repeated motion option")
                var tampered = expected
                tampered.actions[0].shape = "infer"
                check(!StudioDirector.perspective.valid(tampered.actions[0]),"no unknown turn solver")
                check(StudioActions.checkedModelPlan(expected,prompt:head + " 保留动作").actions.isEmpty,
                      "no implicit one-sided accessories")
                let strict = try await builtin(head + " 保留动作",p)
                check(PreparedPlan.baked(strict, project: p, at: 0).editedProject == nil,"incomplete pairing is still atomic during gait")
            }
            for provider in [CloudProvider.openAI,.anthropic] {
                let url = "https://example.invalid/editorial-turn-" + (large ? "courier" : "motion") + "/v1"
                let mock = CloudPlanner(baseURL:url,apiKey:"fixture",model:"fixture",provider:provider,session:session)
                let plan = try await mock.plan(prompt:prompt,context:PlannerContext(project:before))
                check(plan.actions == expected.actions,"turn motion provider wire \(provider) \(plan.reply)")
                let tx = await PreparedPlan.prepareForEditor(plan,project:before,at:0)
                let epoch = UUID()
                guard let review = StudioReview(tx,original:before,epoch:epoch,revision:3,request:prompt,at:0,inChat:true,wasPlaying:false)
                else { check(false,"turn motion not staged: \(tx.failure ?? "") \(tx.report.items.map(\.status))"); continue }
                check(review.summary.count == expected.actions.count && review.summary.allSatisfy { $0.contains("逐帧保留双稿动作") },
                      "turn review explains motion and every transition")
                var history = History()
                check(review.accept(current:before,time:0,epoch:epoch,revision:4,history:&history) == nil && !history.canUndo,
                      "turn rejects stale acceptance")
                guard let result = review.accept(current:before,time:0,epoch:epoch,revision:3,history:&history) else {
                    check(false,"turn commit failed"); continue
                }
                let bridges = result.bones.filter { $0.tags.contains("turn:motion") }
                check(bridges.count == expected.actions.count && bridges.allSatisfy { $0.anim.x.keys.count == 13 },
                      "typed motion creates actual per-frame skeletons")
                if !large {
                    check(bridges.first?.anim.y.value(at:0.5) == -19 && review.initialTime == 0.5,
                          "mid-turn preview retains authored lift absent at both ends")
                }
                check(history.undo(current:result,time:0)?.0 == before && history.redo(current:before,time:0)?.0 == result,
                      "all turns undo and redo in one step")
            }
            #if ANIMUSE_CONTROLLER_HOST
            try await turnMotionController(before,prompt:prompt,expected:expected,dir:large ? dir : nil)
            #endif
        }
    }

    #if ANIMUSE_CONTROLLER_HOST
    @MainActor static func turnMotionController(_ before:Project,prompt:String,expected:PlanSpec,dir:URL?) async throws {
        let vm = AppModel()
        vm.project = before
        await vm.sendChat(prompt)
        guard let review = vm.pendingStudioReview else { check(false,"turn controller did not stage"); return }
        check(vm.project == before && !vm.history.canUndo && review.plan.actions == expected.actions,"motion turn awaits approval in chat")
        vm.finishStudioReview(review,apply:false)
        check(vm.project == before && !vm.history.canUndo,"motion turn cancellation leaves no edits")
        await vm.generateAnimation(prompt,inChat:false)
        guard let next = vm.pendingStudioReview else { check(false,"turn editor did not stage"); return }
        vm.finishStudioReview(next,apply:true)
        guard let receipt = vm.lastStudioReceipt else { check(false,"no turn receipt"); return }
        check(vm.project == next.proposed && vm.history.undoStack.count == 1 && receipt.tools == expected.actions.map(\.preset),
              "controller commits the exact reviewed drawing and pose")
        if let dir {
            let pack = dir.appendingPathComponent("Harbor-Reviewed.animuse-pack")
            try ProjectPack.save(vm.project,audioURL:nil,to:pack)
            let reloaded = try ProjectPack.load(Data(contentsOf:pack)).0
            check(reloaded == next.proposed,"reviewed pack round trip")
            let html = HTMExport.encode(project:reloaded,audio:nil,options:.init(fps:reloaded.fps))
            check(!html.isEmpty,"reviewed project HTML export")
            try Data(html.utf8).write(to:dir.appendingPathComponent("Harbor-Reviewed.html"))
            try Data(prompt.utf8).write(to:dir.appendingPathComponent("Harbor-Turn-Chat.txt"))
            try Data(courierMotionWire.utf8).write(to:dir.appendingPathComponent("Harbor-Turn-Actions.json"))
            try Data(receipt.json.utf8).write(to:dir.appendingPathComponent("Harbor-Turn-Receipt.json"))
            print("PASS controller staged/confirmed/reopened six turns; two mock provider protocols checked separately")
        }
        vm.undo()
        check(vm.project == before && !vm.history.canUndo && vm.lookupCount == 0 && vm.exportRequests.isEmpty,"controller undo; no side effects")
    }
    #endif
}

extension StudioChatTests {
    static let fillMaskWire = #"""
        {"actions":[
            {"preset":"mask_stack","target":"日光","switchTo":"格一,格二","text":"add:normal:0.5:fill add:normal:1"},
            {"preset":"group_mask_members","target":"双窗","shape":"hide","switchTo":"左扇:addHidden:fill,右扇:addHidden:fill"}
        ]}
        """#

    #if ANIMUSE_CONTROLLER_HOST
    @MainActor
    static func fillMaskController(session: URLSession) async throws {
        let start = total, prior = failures.count
        var p = Project(name:"灯影 · 两道窗")
        p.canvasWidth = 160; p.canvasHeight = 96; p.duration = 1; p.fps = 24; p.transparentBackground = true
        func panel(_ name:String,_ x:Double,_ right:Double,_ i:Int,_ color:String,_ pen:Bool) -> Layer {
            let area = Rect(minX:x,minY:0,maxX:right,maxY:96)
            let shape = VectorShape(fillHex:color,strokeHex:pen ? "#3ABB44" : nil,
                                    strokeWidth:pen ? 12 : 0,commands:Shapes.rect(area))
            let art = VectorArt(shapes:[shape])
            return Layer(name:name,kind:.vector,order:i,visible:i<=3,art:art,bounds:art.bounds)
        }
        var a = panel("左扇",16,60,1,"#5847FF",true)
        var b = panel("右扇",100,144,2,"#ACE5AB",true)
        let target = panel("日光",0,160,3,"#FF0000",false)
        try a.setInkKey(shape:0,time:0,widthScale:1)
        try a.setInkKey(shape:0,time:1,widthScale:2)
        a.anim.x.setKey(time:0,value:0,easing:.linear)
        a.anim.x.setKey(time:1,value:24)
        b.anim.opacity.setKey(time:0,value:0.5)
        p.layers = [a,b,target,panel("格一",12,44,4,"#000000",true),panel("格二",56,112,5,"#000000",false)]
        let folder = try GroupCompositeEdit.create(name:"双窗",members:[a.id,b.id,target.id],in:&p)
        let prompt = "蒙版堆栈 日光 格一,格二 添加:正常:0.5:排除描边 添加:正常:1；联动组蒙版 双窗 隐藏全部 左扇:隐加:排除描边,右扇:隐加:排除描边"
        let local = try await builtin(prompt,p)
        let expected = try PlanParser.parse(fillMaskWire)
        check(local.actions == expected.actions && local.actions.count == 2,"precise fill rules")
        for variant in [prompt.replacingOccurrences(of:":排除描边",with:""),prompt.replacingOccurrences(of:"格一,格二",with:"格二,格一")] {
            check(StudioActions.checkedModelPlan(expected,prompt:variant).actions.isEmpty,"cannot widen stroke exclusion")
        }
        for malformed in ["联动组蒙版 双窗 隐藏全部 左扇:豁免:排除描边","联动组蒙版 双窗 隐藏全部 左扇:隐加:全部",
                          "蒙版堆栈 日光 格一 添加:正常:1:全部","蒙版堆栈 日光 格一 添加:正常:1:排除描边:排除描边"] {
            let plan = try await builtin(malformed,p)
            check(plan.actions.isEmpty,"malformed matte request must be rejected: " + malformed)
        }
        for provider in [CloudProvider.openAI,.anthropic] {
            let client = CloudPlanner(baseURL:"https://example.invalid/editorial-fill-masks/v1",apiKey:"fixture",model:"fixture",provider:provider,session:session)
            let response = try await client.plan(prompt:prompt,context:PlannerContext(project:p))
            check(response.actions == expected.actions,"\(provider) stencil wire")
            let draft = await PreparedPlan.prepareForEditor(response,project:p,at:0)
            check(draft.editedProject?.layer(folder)?.memberMask?.rules.first?.excludeStrokes == true &&
                  draft.editedProject?.layer(target.id)?.maskStencils.first?.excludeStrokes == true,"\(provider) both expressions preserved")
        }
        for chat in [true,false] {
            let vm = AppModel()
            vm.project = p
            func send(_ message:String) async {
                if chat { await vm.sendChat(message) } else { await vm.generateAnimation(message,inChat:false) }
            }
            await send("画布底色 #113355；联动组蒙版 双窗 排除描边 左扇")
            check(vm.project == p && vm.pendingStudioReview == nil && !vm.history.canUndo,"no source role: atomic refusal")
            await send(prompt)
            guard let trial = vm.pendingStudioReview else { check(false,"fill preview missing"); continue }
            check(vm.project == p && trial.proposed != p,"unconfirmed change is private")
            vm.finishStudioReview(trial,apply:false)
            check(vm.project == p && vm.pendingStudioReview == nil && !vm.history.canUndo,"decline leaves sources untouched")
            await send(prompt)
            guard let review = vm.pendingStudioReview else { check(false,"fill commit missing"); continue }
            vm.finishStudioReview(review,apply:true)
            guard let receipt = vm.lastStudioReceipt else { check(false,"no fill mask receipt"); continue }
            check(receipt.tools == ["mask_stack","group_mask_members"] && vm.project == review.proposed &&
                  vm.history.undoStack.count == 1,"mask and folder are one transaction")
            let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".animuse-pack")
            defer { try? FileManager.default.removeItem(at:file) }
            try ProjectPack.save(vm.project,audioURL:nil,to:file)
            let bytes = try Data(contentsOf:file)
            let opened = try ProjectPack.load(bytes).0
            let entries = opened.renderOrder.first { $0.id == target.id }?.maskStencils ?? []
            check(opened == vm.project && opened.layer(a.id)?.art == a.art && entries.map(\.shaderOperation) == [0,0,3,0] &&
                  entries.map { $0.excludeStrokes == true } == [true,true,true,false],"preserve ink and both expressions after reopen")
            let report = try editorialInspection("检查蒙版堆栈",in:opened,at:0)
            check(report.contains("左扇:隐加:排除描边") && report.contains("格一:add:normal:0.5:fill"),"mask inspection includes fill-only setting")
            if chat, let root = ProcessInfo.processInfo.environment["ANIMUSE_MASK_EVIDENCE"] {
                let out = URL(fileURLWithPath:root)
                try FileManager.default.createDirectory(at:out,withIntermediateDirectories:true)
                try bytes.write(to:out.appendingPathComponent("MemberFill.animuse-pack"))
                try Data(receipt.json.utf8).write(to:out.appendingPathComponent("MemberFill.receipt.json"))
                try Data((prompt + "\n" + report).utf8).write(to:out.appendingPathComponent("MemberFill.txt"))
                let html = HTMExport.encode(project:opened,audio:nil,options:.init(fps:24))
                try Data(html.utf8).write(to:out.appendingPathComponent("MemberFill.html"))
                for f in 0..<24 {
                    let svg = try StandaloneSVG.encode(opened,time:Double(f)/24)
                    try svg.write(to:out.appendingPathComponent("MemberFill-\(f).svg"))
                }
            }
            await send("联动组蒙版 双窗 计入描边 左扇")
            guard let full = vm.pendingStudioReview else { check(false,"full mask preview"); continue }
            vm.finishStudioReview(full,apply:true)
            let changed = vm.project.layer(folder)?.memberMask?.rules
            check(changed?.first?.excludeStrokes == nil && changed?.last?.excludeStrokes == true &&
                  vm.project.layer(target.id) == opened.layer(target.id),"targeted inclusion preserves other rules")
            await send("联动组蒙版 双窗 排除描边 左扇")
            guard let fill = vm.pendingStudioReview else { check(false,"fill toggle preview"); continue }
            vm.finishStudioReview(fill,apply:true)
            check(vm.project == opened,"targeted exclusion restores exact project")
            vm.undo(); vm.undo()
            check(vm.project == opened,"undo two toggles")
            vm.undo()
            check(vm.project == p && !vm.history.canUndo && vm.exportRequests.isEmpty && vm.imported.isEmpty,"undo mask pair")
            var raw = p
            let silhouette = try GroupCompositeEdit.create(name:"叶丛",members:[a.id,b.id],in:&raw)
            let sample = "联动组蒙版 双窗 隐藏全部 叶丛:组轮廓隐加"
            let engine = AppModel()
            engine.project = raw
            if chat { await engine.sendChat(sample) } else { await engine.generateAnimation(sample,inChat:false) }
            guard let groupAction = engine.pendingStudioReview else { check(false,"no silhouette review"); continue }
            check(engine.project == raw && groupAction.proposed.layers.count == raw.layers.count,"no layer copies")
            engine.finishStudioReview(groupAction,apply:true)
            check(engine.lastStudioReceipt?.tools == ["group_mask_members"] &&
                  engine.project.layer(folder)?.memberMask?.rules.first?.child == silhouette &&
                  engine.project.renderOrder.first { $0.id == target.id }?.maskStencils.map(\.source) == [a.id,b.id],
                  "two raw masks, one group rule")
            try ProjectPack.save(engine.project,audioURL:nil,to:file)
            let groupBytes = try Data(contentsOf:file)
            let deserialized = try ProjectPack.load(groupBytes).0
            let inspection = try editorialInspection("检查蒙版堆栈",in:deserialized,at:0)
            check(deserialized == engine.project && inspection.contains("叶丛:组轮廓隐加"),"collection source readback")
            if chat, let root = ProcessInfo.processInfo.environment["ANIMUSE_MASK_EVIDENCE"],
               let groupReceipt = engine.lastStudioReceipt {
                let out = URL(fileURLWithPath:root)
                try groupBytes.write(to:out.appendingPathComponent("RawCollection.animuse-pack"))
                try Data(groupReceipt.json.utf8).write(to:out.appendingPathComponent("RawCollection.receipt.json"))
                try Data((sample + "\n" + inspection).utf8).write(to:out.appendingPathComponent("RawCollection.txt"))
                let html = HTMExport.encode(project:deserialized,audio:nil,options:.init(fps:24))
                try Data(html.utf8).write(to:out.appendingPathComponent("RawCollection.html"))
                for f in [0,6,12,18,23] {
                    let svg = try StandaloneSVG.encode(deserialized,time:Double(f)/24)
                    try svg.write(to:out.appendingPathComponent("RawCollection-\(f).svg"))
                }
            }
            engine.undo()
            check(engine.project == raw,"undo raw collection")
        }
        if failures.count == prior {
            print("L09 AI: \(total-start) checks; AppModel chat + panel, 2 mocked protocols, confirm/cancel, exact toggle, pack reopen, undo")
        }
    }
    #endif
}
