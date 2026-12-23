import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

extension StudioChatTests {
    static var actionJobs: [(String,String,String)] {
        [
            ("save","第0秒保存动作 摇摆，持续1秒；第2秒引用动作 摇摆 为 第二次，持续1秒；第4秒复制动作 摇摆", #"""
            {"actions":[
              {"preset":"save_action","text":"摇摆","duration":1},
              {"preset":"link_action","target":"摇摆","text":"第二次","start":2,"duration":1},
              {"preset":"apply_action","text":"摇摆","start":4,"duration":0}
            ]}
            """#),
            ("edit","动作源键 摇摆 骨骼 左臂 旋转 1秒 设为 80；动作源键 摇摆 骨骼 左臂 旋转 0秒 贝塞尔 0.3,0 0.7,1；动作源轨 摇摆 骨骼 左臂 X 噪声 2 种子17；动作引用 第二次 权重 0.5", #"""
            {"actions":[
              {"preset":"source_key","target":"摇摆","side":"bone","text":"左臂","switchTo":"rotation","from":1,"shape":"set","value":80},
              {"preset":"source_key","target":"摇摆","side":"bone","text":"左臂","switchTo":"rotation","from":0,"shape":"ease","ease":"bezier","cp1x":0.3,"cp1y":0,"cp2x":0.7,"cp2y":1},
              {"preset":"source_track","target":"摇摆","side":"bone","text":"左臂","switchTo":"x","shape":"noise","from":17,"value":2},
              {"preset":"instance_action","target":"第二次","shape":"weight","value":0.5}
            ]}
            """#),
            ("fork","动作引用 第二次 独立为 慢摇；重定向动作 摇摆 骨骼 左臂 到 右臂 为 右摇 按骨长；第3秒引用动作 右摇 为 右拍，持续1秒", #"""
            {"actions":[
              {"preset":"instance_action","target":"第二次","shape":"isolate","text":"慢摇"},
              {"preset":"retarget_action","target":"摇摆","text":"右摇","shape":"bone","switchTo":"左臂","hint":"右臂","side":"proportional"},
              {"preset":"link_action","target":"右摇","text":"右拍","start":3,"duration":1}
            ]}
            """#)
        ]
    }
    static func action12Reply(_ request:URLRequest) -> String {
        guard let path = request.url?.path, let job = (actionJobs + profileJobs).first(where: { path.contains("/action12-"+$0.0+"/") }) else { return "[]" }
        return job.2
    }
    static func actions12(session:URLSession) async throws -> Set<String> {
        var p = Project(name:"动作分镜")
        p.duration = 6; p.fps = 24; p.canvasWidth = 480; p.canvasHeight = 300
        p.backgroundHex = "#121C29"
        var arm = Bone(name:"左臂",head:Vec2(80,96),length:60)
        arm.anim.rotation.setKey(time:0,value:0,easing:.linear)
        arm.anim.rotation.setKey(time:1,value:40,easing:.linear)
        arm.anim.x.setKey(time:0,value:0,easing:.linear)
        arm.anim.x.setKey(time:1,value:12,easing:.linear)
        let right = Bone(name:"右臂",head:Vec2(260,96),length:120)
        p.bones = [arm,right]
        p.layers = p.bones.enumerated().map { i,bone in
            let end = bone.head + Vec2(bone.length,0)
            let art = VectorArt(shapes:[
                VectorShape(fillHex:i == 0 ? "#F97369" : "#51DDC2",commands:Shapes.capsule(from:bone.head,to:end,width:14)),
                VectorShape(fillHex:"#FDECB9",commands:Shapes.circle(center:end,r:9))])
            return Layer(name:bone.name+"稿",kind:.vector,order:i,art:art,bounds:art.bounds,boundBoneIDs:[bone.id],bindingMode:.rigid)
        }
        try ProjectFile.validate(p)
        var proven = Set(StudioActionEdit.allCases.map(\.rawValue))
        for wire in [CloudProvider.openAI,.anthropic] {
            var project = p, history = History(), receipts = Set<String>()
            let epoch = UUID()
            for (n,job) in actionJobs.enumerated() {
                let planner = CloudPlanner(baseURL:"https://example.invalid/action12-\(job.0)/v1", apiKey:"fixture", model:"test", provider:wire,session:session)
                let local = try await builtin(job.1,project)
                let cloud = try await planner.plan(prompt:job.1,context:PlannerContext(project:project))
                let expected = try PlanParser.parse(job.2)
                let label = "\(wire) action \(job.0)"
                check(local.actions == expected.actions,label + " Chinese route: " + local.reply)
                check(cloud.actions == expected.actions,label + " cloud: " + cloud.reply)
                let stage = await PreparedPlan.prepareForEditor(cloud,project:project,at:0)
                check(stage.effects.isEmpty && StudioReview.required(cloud,explicit:false),label+" reviewed")
                guard let review = StudioReview(stage,original:project,epoch:epoch,revision:n,request:job.1,at:0,inChat:true,wasPlaying:false) else {
                    check(false,label+" no proposal \(stage.report.items.map(\.status))"); continue
                }
                check(review.accept(current:project,time:0,epoch:epoch,revision:n+1,history:&history) == nil,label+" stale rejected")
                guard let accepted = review.accept(current:project,time:0,epoch:epoch,revision:n,history:&history),
                      let receipt = StudioReceipt(review,result:accepted,revision:n+1) else { check(false,label+" receipt"); continue }
                check(history.undo(current:accepted,time:0)?.0 == project && history.redo(current:project,time:0)?.0 == accepted,label+" one undo")
                project = try ProjectFile.decode(JSONEncoder().encode(accepted))
                check(project == accepted,label+" reread")
                receipts.formUnion(receipt.tools)
                if let folder = performanceFolder, wire == .openAI {
                    let directory = folder.appendingPathComponent("Actions")
                    try FileManager.default.createDirectory(at:directory,withIntermediateDirectories:true)
                    try performanceEvidence(job.1,"Actions/"+job.0+".prompt.txt")
                    try performanceEvidence(job.2,"Actions/"+job.0+".actions.json")
                    try performanceEvidence(receipt.json,"Actions/"+job.0+".receipt.json")
                    try performanceEvidence(review.summary.joined(separator:"\n"),"Actions/"+job.0+".review.txt")
                    try ProjectPack.save(project,audioURL:nil,to:directory.appendingPathComponent(job.0+".animuse-pack"))
                    try performanceEvidence(HTMExport.encode(project:project,audio:nil,options:.init(fps:24)),"Actions/"+job.0+".html")
                }
            }
            proven.formIntersection(receipts)
            check(project.actionList.count == 3 && project.actionInstanceList.count == 2,"isolated and redirected clips")
            check(nearly(Pose(project:project,time:4.5).boneWorldAngle(arm)*Angle.rad2deg,20),"copied keys unaffected")
            check(nearly(Pose(project:project,time:3.5).boneWorldAngle(right)*Angle.rad2deg,40),"retargeted source")
            let q = try await edited("动作源键 摇摆 骨骼 左臂 旋转 1秒 设为 100",project)
            check(q.actionList[0].bones[arm.id]?.rotation.keys.last?.value == 100 &&
                  q.actionList[1].bones[arm.id]?.rotation.keys.last?.value == 80,"fork isolated from later edits")
            let bad = try await builtin("动作引用 第二次 暂停；动作源键 摇摆 骨骼 左臂 旋转 0.75秒 设为 12",q)
            let refused = PreparedPlan.baked(bad, project: q, at: 0)
            check(refused.failure != nil && refused.editedProject == nil,"missing key rejects all")
        }
        #if ANIMUSE_CONTROLLER_HOST
        try await profileActions(session:session)
        #endif
        print("PASS ActionAI: offline + two mock providers · source edit, fork, proportionate retarget, independent copy, undo and receipt")
        return proven
    }
}

extension StudioChatTests {
    static var profileJobs:[(String,String,String)] {
        [
            ("profile",ActionProfileFixture.remap + "；" + ActionProfileFixture.place,#"""
            {"actions":[
              {"preset":"retarget_action","target":"呼喊","text":"侧喊","shape":"layerMap","switchTo":"原嘴,张口,闭口,圆口","hint":"侧嘴,大喊,抿唇,圆唇","side":"absolute"},
              {"preset":"link_action","target":"侧喊","text":"第一声","start":2,"duration":1},
              {"preset":"apply_action","text":"侧喊","start":4,"duration":0}
            ]}
            """#),
            ("revise",ActionProfileFixture.revise,#"""
            {"actions":[
              {"preset":"source_key","target":"侧喊","side":"layer","text":"侧嘴","switchTo":"switchIndex","from":0.5,"shape":"setDrawing","hint":"圆唇"}
            ]}
            """#)
        ]
    }

    #if ANIMUSE_CONTROLLER_HOST
    @MainActor static func profileActions(session:URLSession) async throws {
        typealias Profile = ActionProfileFixture
        let start = total
        let folder = performanceFolder?.appendingPathComponent("Profiles")
        if let folder { try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true) }
        let actor = AppModel()
        actor.project = Profile.project(both:true)
        try actor.applyActionPlacement(.capture(name:"呼喊",from:0,to:1))
        let workspace = actor.project
        if let folder { _ = try Profile.reopen(workspace,folder,"Workspace") }
        let beginning = workspace.actionList[0]
        let target = workspace.layers.first { $0.name == "侧嘴" }!
        let hints = StudioDiscovery.namedHints(for:Profile.remap,in:workspace)
        check(hints.contains { $0.contains("2:大喊") },"Switch child names grounded for planner")
        for inChat in [true,false] {
            let vm = AppModel()
            vm.project = workspace
            let route = inChat ? "Chat" : "Panel"
            func send(_ text:String) async {
                if inChat { await vm.sendChat(text) } else { await vm.generateAnimation(text,inChat:false) }
            }
            for (index,job) in profileJobs.enumerated() {
                let original = vm.project, label = route + " " + job.0
                let expected = try PlanParser.parse(job.2)
                let local = try await builtin(job.1,original)
                check(local.actions == expected.actions,label + " offline Chinese " + local.reply)
                if inChat {
                    for wire in [CloudProvider.openAI,.anthropic] {
                        let api = "https://example.invalid/action12-" + job.0 + "/v1"
                        let planner = CloudPlanner(baseURL:api,apiKey:"fixture",model:"test",provider:wire,session:session)
                        let cloud = try await planner.plan(prompt:job.1,context:PlannerContext(project:original))
                        check(cloud.actions == expected.actions,label + " mocked \(wire) " + cloud.reply)
                        let draft = await PreparedPlan.prepareForEditor(cloud,project:original,at:0)
                        check(draft.effects.isEmpty && draft.failure == nil && draft.editedProject != nil &&
                              StudioReview.required(cloud,explicit:false),label + " real model dispatch on fixtures")
                    }
                }
                await send(job.1)
                guard let staged = vm.pendingStudioReview else {
                    check(false,label + " no preview " + (vm.chatMessages.last?.text ?? vm.notices.last ?? "")); return
                }
                check(staged.plan.actions == expected.actions && vm.project == original && vm.history.undoStack.count == index,
                      label + " user approval required")
                vm.finishStudioReview(staged,apply:false)
                vm.finishStudioReview(staged,apply:true)
                check(vm.project == original && vm.history.undoStack.count == index,label + " declined and replay blocked")
                await send(job.1)
                guard let stale = vm.pendingStudioReview else { check(false,label + " missing stale trial"); return }
                vm.revision += 1
                vm.finishStudioReview(stale,apply:true)
                check(vm.project == original && vm.history.undoStack.count == index,label + " stale preview refused")
                await send(job.1)
                guard let accepted = vm.pendingStudioReview else { check(false,label + " missing final preview"); return }
                vm.finishStudioReview(accepted,apply:true)
                vm.finishStudioReview(accepted,apply:true)
                check(vm.project == accepted.proposed && vm.history.undoStack.count == index+1,label + " atomic commit")
                guard let receipt = vm.lastStudioReceipt else { check(false,label + " missing receipt"); return }
                check(receipt.tools == expected.actions.map(\.preset) && vm.exportRequests.isEmpty && vm.imported.isEmpty,
                      label + " no implicit file writes")
                let name = route + (index == 0 ? "" : "Edit")
                let reopened: Project
                if let folder {
                    reopened = try Profile.reopen(vm.project,folder,name)
                    try performanceEvidence(job.1,"Profiles/"+name+".prompt.txt")
                    try performanceEvidence(job.2,"Profiles/"+name+".actions.json")
                    try performanceEvidence(receipt.json,"Profiles/"+name+".receipt.json")
                    try performanceEvidence(accepted.summary.joined(separator:"\n"),"Profiles/"+name+".review.txt")
                } else { reopened = try ProjectFile.decode(JSONEncoder().encode(vm.project)) }
                check(reopened == vm.project && reopened.actionList.first == beginning,label + " roundtrip and immutable source")
                check(reopened.actionList.count == 2 && reopened.actionInstanceList.count == 1,label + " one source and one use")
                check(reopened.layer(target.id)?.anim.switchIndex.keys.map(\.value) == [2,0,1,0],label + " independent keys")
                for f in 0...30 {
                    check(Profile.visible(reopened,frame:60+f) == [Profile.expected(f,revised:index==1)],label+" linked \(f)")
                    check(Profile.visible(reopened,frame:120+f) == [Profile.expected(f,revised:false)],label+" copy \(f)")
                }
                vm.project = reopened
                await send("检查动作库")
                guard let report = vm.pendingStudioHandoff, case .inspection(let result) = report.kind else {
                    check(false,label + " no inspection"); return
                }
                check(result.contains("侧喊") && result.contains("第一声") && result.contains("起始保持「大喊」") &&
                      result.contains("1:圆唇") && !result.contains("名称已隐藏"),label + " source Switch names + held child")
                vm.finishStudioHandoff(report,confirm:false)
                check(vm.project == reopened && vm.history.undoStack.count == index+1,label + " read-only")
                if index == 1 {
                    vm.undo()
                    check(vm.project == original,label + " one undo")
                    check(vm.history.redo(current:vm.project,time:0)?.0 == reopened,label + " one redo")
                }
            }
            let unchanged = vm.project
            await send("动作引用 第一声 暂停；动作源键 侧喊 图层 侧嘴 换图 0.5秒 设为画稿 不存在")
            check(vm.pendingStudioReview == nil && vm.project == unchanged,route+" no partial pause on missing drawing")
            await send("动作源键 侧喊 图层 侧嘴 换图 0.3秒 插入画稿 圆唇")
            guard let insert = vm.pendingStudioReview else { check(false,route+" insert drawing missing"); return }
            vm.finishStudioReview(insert,apply:true)
            check(Profile.visible(vm.project,frame:68) == ["大喊"] && Profile.visible(vm.project,frame:69) == ["圆唇"] &&
                  Profile.visible(vm.project,frame:129) == ["大喊"],route+" named insertion at 2.3 not a frame late")
        }
        let source = Profile.project(source:true), host = Profile.project()
        let sourceVM = AppModel(); sourceVM.project = source
        try sourceVM.applyActionPlacement(.capture(name:"呼喊",from:0,to:1))
        let packet = try PortableAction.export(sourceVM.project.actionList[0],from:sourceVM.project)
        let preview = try PortableAction.prepare(packet,in:host,scaleTranslations:true,mapping:Profile.mapping(host))
        let imported = AppModel(); imported.project = host
        try imported.installPortableAction(preview,name:"侧喊")
        await imported.sendChat(Profile.place)
        guard let confirmed = imported.pendingStudioReview else { check(false,"imported action no chat review"); return }
        imported.finishStudioReview(confirmed,apply:true)
        check(imported.history.undoStack.count == 2 && imported.project.actionList.count == 1,"import to app and direct chat")
        for f in 0...30 {
            let expected = [Profile.expected(f,revised:false)]
            check(Profile.visible(imported.project,frame:60+f) == expected &&
                  Profile.visible(imported.project,frame:120+f) == expected,"imported direct chat frame \(f)")
        }
        if let folder { _ = try Profile.reopen(imported.project,folder,"ImportChat") }
        let corrupt = Profile.remap.replacingOccurrences(of:"圆口=圆唇",with:"圆口=抿唇")
        check(StudioActionEdit.command(corrupt) == nil,"duplicate mapping refuses before commit")
        let stray = try await builtin(Profile.remap.replacingOccurrences(of:"圆口=圆唇",with:"圆口=月下"),workspace)
        let no = PreparedPlan.baked(stray, project: workspace, at: 0)
        check(no.failure != nil && no.editedProject == nil,"non-child destination refused")
        print("PASS ActionProfileAI: \(total-start) checks · chat and advanced controllers, native import, approval, named edits, two fixture protocols, per-frame proof")
    }
    #endif
}
