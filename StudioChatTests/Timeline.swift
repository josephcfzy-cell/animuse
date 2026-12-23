import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

extension StudioChatTests {
    private static let columnScripts: [PerformanceScript] = [
        ("area","预览区间 5到39帧；预览循环 关闭",#"[{"preset":"timeline_range","target":"timeline","from":5,"to":39},{"preset":"timeline_loop","target":"timeline","hint":"off"}]"#),
        ("add","新增键列 图层 晨星,暮星 12帧；新增键列 全部骨骼 12帧；新增键列 相机 12帧",
         #"[{"preset":"column_add","shape":"layer","target":"晨星,暮星","from":12},{"preset":"column_add","shape":"bones","target":"timeline","from":12},{"preset":"column_add","shape":"camera","target":"timeline","from":12}]"#),
        ("copy","复制键列 全部 12帧起 1帧 到16帧",
         #"[{"preset":"column_copy","shape":"all","target":"timeline","from":12,"value":1,"to":16}]"#),
        ("move","移动键列 全部 16帧起 1帧 到22帧",
         #"[{"preset":"column_move","shape":"all","target":"timeline","from":16,"value":1,"to":22}]"#),
        ("delete","删除键列 全部图层 22帧起 1帧；删除键列 骨骼 左翼,右翼 22帧起 1帧；删除键列 相机 22帧起 1帧",
         #"[{"preset":"column_delete","shape":"layers","target":"timeline","from":22,"value":1},{"preset":"column_delete","shape":"bone","target":"左翼,右翼","from":22,"value":1},{"preset":"column_delete","shape":"camera","target":"timeline","from":22,"value":1}]"#),
        ("full","预览全片；预览循环 开启",#"[{"preset":"timeline_full","target":"timeline"},{"preset":"timeline_loop","target":"timeline","hint":"on"}]"#)
    ] + [
        ("pose","自动冻结 开启；姿势打键 左翼 第20帧 旋转 -12；姿势打键 左翼 第40帧 缩放X 1.5",
        #"[{"preset":"auto_freeze","target":"timeline","hint":"on"},{"preset":"pose_key","target":"左翼","shape":"rotation","from":20,"value":-12},{"preset":"pose_key","target":"左翼","shape":"scaleX","from":40,"value":1.5}]"#),
        ("hold","区间定姿 左翼 24到33帧",
        #"[{"preset":"pose_hold","target":"左翼","from":24,"to":33}]"#),
        ("sequence","时间块 晨星 移动整组 4帧；时间块 晨星 隐藏 14帧；时间块 晨星 显示 20帧",
         #"[{"preset":"sequence_layer","shape":"tree","target":"晨星","from":4},{"preset":"sequence_layer","shape":"hide","target":"晨星","from":14},{"preset":"sequence_layer","shape":"show","target":"晨星","from":20}]"#),
        ("exit","自动冻结 关闭",#"[{"preset":"auto_freeze","target":"timeline","hint":"off"}]"#)
    ]
    private static let viewScripts11:[PerformanceScript] = [
        ("seek","请把播放头跳到第12帧",#"[{"preset":"editor_desk","shape":"view_seek","value":12}]"#),
        ("step","请把播放头步进 1",#"[{"preset":"editor_desk","shape":"view_step","value":1}]"#),
        ("frame","请将画布观察改为中心120,90，缩放2，旋转15度",#"[{"preset":"editor_desk","shape":"view_frame","x":120,"y":90,"size":2,"rotate":15}]"#),
        ("fit","请帮我画布回正",#"[{"preset":"editor_desk","shape":"view_fit"}]"#)
    ]

    private static let track19Jobs:[PerformanceScript] = [
        ("track-find","检索轨道 全部 第1页",#"[{"preset":"editor_desk","shape":"view_track_find","hint":"全部","value":1}]"#),
        ("track-show","筛选轨道 图层 晨星 X",#"[{"preset":"editor_desk","shape":"view_track_show","hint":"图层","target":"晨星 X","value":1}]"#),
        ("track-seek","定位轨道 图层 晨星 X 第1轨 第2处",#"[{"preset":"editor_desk","shape":"view_track_seek","hint":"图层","target":"晨星 X","value":1,"from":2}]"#),
        ("track-close","关闭轨道筛选",#"[{"preset":"editor_desk","shape":"view_track_close"}]"#)
    ]

    static let sequence16Jobs: [PerformanceScript] = [
        ("paired16","时间块 电影片段 1 移动音画 3帧",
         #"[{"preset":"sequence_layer","shape":"sync","target":"电影片段 1","from":3}]"#),
        ("linked16","时间块 镜头组 移动联动组 2帧",
         #"[{"preset":"sequence_layer","shape":"linked","target":"镜头组","from":2}]"#)
    ]

    static func timeline11Reply(_ request:URLRequest) -> String {
        guard let path = request.url?.path,
              let job = (columnScripts+viewScripts11+channels15Jobs+sequence16Jobs+track19Jobs).first(where:{ path.contains("/timeline11-"+$0.id+"/") }) else { return "[]" }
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
        let payload = String(decoding:body,as:UTF8.self)
        guard ["auto_freeze:","pose_key:","pose_hold:","timeline_range:","timeline_loop:","column_add:","column_move:","column_copy:","column_delete:",
               "view_frame","view_seek","view_column"].allSatisfy(payload.contains) else { return "[]" }
        return job.wire
    }

    static func timeline11(session:URLSession) async throws -> Set<String> {
        let beforeChecks = total
        var base = Project(name:"剪辑台")
        base.canvasWidth = 320; base.canvasHeight = 180; base.duration = 2
        try base.setFrameRate(numerator:24000,denominator:1001)
        base = try await edited("绘制几何 晨星 星形 中心60,72 尺寸36,36 填色#F4B552 描边#FFFFFF 宽1 数量6 比例0.5；绘制几何 暮星 椭圆 中心231,93 尺寸32,32 填色#5D98F1 描边- 宽0",base)
        guard base.layers.count == 2 else { check(false,"timeline art"); return [] }
        base.bones = [Bone(name:"左翼"),Bone(name:"右翼")]
        let clock = base.frameClock
        for i in base.layers.indices {
            let sign:Double = i == 0 ? 1 : -1
            base.layers[i].anim.x.keys = [Keyframe(time:0,value:0,easing:.linear),Keyframe(time:clock.seconds(40),value:80*sign)]
            base.bones[i].anim.rotation.keys = [Keyframe(time:0,value:0,easing:.linear),Keyframe(time:clock.seconds(40),value:40*sign)]
        }
        let root = ProcessInfo.processInfo.environment["ANIMUSE_TIMELINE_EVIDENCE"].map { URL(fileURLWithPath:$0) } ??
            performanceFolder?.appendingPathComponent("T01-T03-C11")
        if let root { try FileManager.default.createDirectory(at:root,withIntermediateDirectories:true) }
        let expected = Set(StudioTimeline.allCases.map(\.rawValue))
        var proven = expected
        for provider in [CloudProvider.openAI,.anthropic] {
            func reply(_ job:PerformanceScript,_ p:Project) async throws -> PlanSpec {
                let planner = CloudPlanner(baseURL:"https://example.invalid/timeline11-\(job.id)/v1",
                    apiKey:"fixture",model:"fixture",provider:provider,session:session)
                return try await planner.plan(prompt:job.prompt,context:PlannerContext(project:p))
            }
            var p = base, history = History(), states = [base], actual = Set<String>()
            let epoch = UUID()
            for (index,job) in columnScripts.enumerated() {
                let label = "\(provider)/timeline/\(job.id)"
                let local = try await builtin(job.prompt,p)
                let wire = try PlanParser.parse(job.wire)
                let model = try await reply(job,p)
                check(local.actions == wire.actions,label+" local: "+local.reply)
                check(model.actions == wire.actions,label+" adapter: "+model.reply)
                let tx = await PreparedPlan.prepareForEditor(model,project:p,at:0)
                guard let review = StudioReview(tx,original:p,epoch:epoch,revision:index,request:job.prompt,
                      at:0,inChat:true,wasPlaying:false) else {
                    check(false,label+" review: "+(tx.failure ?? "")+tx.report.items.map(\.status).joined(separator:",")); break
                }
                check(tx.effects.isEmpty && StudioReview.required(model,explicit:false),label+" review only")
                check(review.accept(current:p,time:0,epoch:epoch,revision:index+1,history:&history) == nil &&
                      history.undoStack.count == index,label+" stale writes denied")
                guard let saved = review.accept(current:p,time:0,epoch:epoch,revision:index,history:&history),
                      let receipt = StudioReceipt(review,result:saved,revision:index+1) else { check(false,label+" commit"); break }
                let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString+".animuse-pack")
                defer { try? FileManager.default.removeItem(at:file) }
                try ProjectPack.save(saved,audioURL:nil,to:file)
                let bytes = try Data(contentsOf:file), previous = p
                p = try ProjectPack.load(bytes).0
                check(saved == p && saved != previous && history.undoStack.count == index+1,label+" pack and single undo")
                check(receipt.tools == wire.actions.map(\.preset),label+" committed tool IDs")
                actual.formUnion(receipt.tools); states.append(p)
                let snapshot = try StandaloneSVG.encode(p,time:clock.seconds(22))
                let old = try StandaloneSVG.encode(previous,time:clock.seconds(22))
                func refs(_ project:Project,_ f:Int) -> Set<TimelineKey> {
                    TimelineEditing.column(in:project,rows:TimelineEditing.channels(in:project),at:clock.seconds(f))
                }
                let reading = try editorialInspection("检查时间轴键列",in:p,at:review.initialTime)
                switch job.id {
                case "area":
                    check(p.previewRange == .init(first:5,last:39) && !p.loop && snapshot == old &&
                          reading.contains("5–39 帧") && reading.contains("单次"),label+" preview no picture crop")
                case "add":
                    check(refs(p,12).count == 25 && reading.contains("共 25 个整帧键") &&
                          reading.contains("晨星.x") && reading.contains("左翼.rotation"),label+" 2 bones, 2 layers, camera")
                    check(nearly(p.layers[0].anim.x.value(at:clock.seconds(22)),44),label+" preserve motion")
                case "copy":
                    check(refs(p,12).count == 25 && refs(p,16).count == 25 && refs(p,12).isDisjoint(with:refs(p,16)),
                          label+" duplicate receives fresh identities")
                    check(snapshot != old,label+" movement affects render")
                case "move":
                    check(refs(previous,16) == refs(p,22) && refs(p,16).isEmpty && review.initialTime == clock.seconds(22),
                          label+" same IDs at new grid line")
                    check(snapshot != old && nearly(p.layers[0].anim.x.value(at:clock.seconds(22)),24),label+" new plate")
                case "delete":
                    check(refs(p,22).isEmpty && refs(p,12).count == 25 && snapshot != old,label+" remove 3 scopes")
                case "pose":
                    check(p.autoFreezePoses == true && p.bones[1] == previous.bones[1] &&
                          nearly(p.bones[0].anim.rotation.value(at:clock.seconds(20)),-12) &&
                          nearly(p.bones[0].anim.scaleX.value(at:clock.seconds(20)),1) &&
                          nearly(p.bones[0].anim.scaleX.value(at:clock.seconds(40)),1.5) &&
                          reading.contains("自动冻结：开启"),label+" exact target and verified on")
                case "hold":
                    check(review.initialTime == clock.seconds(28) && p.bones[1] == previous.bones[1],label+" interval review")
                    for f in 0...47 {
                        let first = (24...33).contains(f) ? 24 : f
                        check(nearly(p.bones[0].anim.scaleX.value(at:clock.seconds(f)),
                                     previous.bones[0].anim.scaleX.value(at:clock.seconds(first))),label+" hold/return")
                    }
                case "sequence":
                    let layer = p.layers[0]
                    check(layer.timelineBlock?.start == clock.seconds(4) && p.layers[1] == previous.layers[1],
                          label+" move one layer without moving sibling")
                    for f in 0..<48 {
                        let pose = Pose(project:p,time:clock.seconds(f))
                        check(pose.isVisible(layer) == (f >= 4 && !(14..<20).contains(f)),label+" gate")
                        if f >= 4 {
                            let old = previous.layers[0].anim.x.value(at:clock.seconds(f-4))
                            check(nearly(layer.anim.x.value(at:clock.seconds(f)),old),label+" translate actual curve")
                        }
                    }
                    let info = try editorialInspection("检查图层 晨星",in:p,at:clock.seconds(14))
                    check(info.contains("起帧 4") && info.contains("14隐、20显"),label+" readback")
                case "exit":
                    check(p.autoFreezePoses == nil && reading.contains("自动冻结：关闭") && p.bones == previous.bones,
                          label+" disable preserves authored movement")
                case "full": check(p.previewRange == nil && p.loop && p.duration == base.duration,label+" full")
                default: break
                }
                if let root, provider == .openAI {
                    let stem = "\(index+1)-\(job.id)"
                    try bytes.write(to:root.appendingPathComponent(stem+".animuse-pack"))
                    try snapshot.write(to:root.appendingPathComponent(stem+"-frame22.svg"))
                    try Data(receipt.json.utf8).write(to:root.appendingPathComponent(stem+".receipt.json"))
                    try Data((job.prompt+"\n"+review.summary.joined(separator:"\n")+"\n"+reading).utf8)
                        .write(to:root.appendingPathComponent(stem+".review.txt"))
                }
            }
            for prior in states.dropLast().reversed() {
                check(history.undo(current:p,time:0)?.0 == prior,"\(provider) timeline undo"); p = prior
            }
            for next in states.dropFirst() {
                check(history.redo(current:p,time:0)?.0 == next,"\(provider) timeline redo"); p = next
            }
            check(expected == actual,"\(provider) complete timeline commit set")
            proven.formIntersection(actual)
            for job in viewScripts11 {
                let plan = try await reply(job,p)
                let expectedPlan = try PlanParser.parse(job.wire)
                check(plan.actions == expectedPlan.actions,"\(provider) viewport natural language "+job.id)
                #if ANIMUSE_CONTROLLER_HOST
                if let action = plan.actions.first { await verifyTimelineViewport11(action,p,job.id) }
                #endif
            }
        }
        try await channels15(session)
        try timeline11Refusals(base)
        #if ANIMUSE_CONTROLLER_HOST
        try await timeline11Controller(base)
        try await trackFinder19(base,session)
        try await autoFreezeController()
        #endif
        print("Timeline11: \(total-beforeChecks) checks; committed \(proven.sorted())")
        return proven
    }

    private static func timeline11Refusals(_ base:Project) throws {
        for job in columnScripts {
            let plan = try PlanParser.parse(job.wire)
            for a in plan.actions {
                guard let op = StudioTimeline(rawValue:a.preset) else { check(false,"unknown timeline operation"); continue }
                let brief = StudioDeviceBrief.make(prompt:a.preset,context:PlannerContext(project:base))
                check(brief?.instructions.contains(a.preset + ": " + op.spec) == true,"timeline local brief "+a.preset)
                var mismatch = a; mismatch.text = "unrelated"
                check(op.valid(a) && !op.valid(mismatch),"timeline canonical "+a.preset)
                let json = try JSONSerialization.jsonObject(with:JSONEncoder().encode(a)) as! [String:Any]
                for k in op.requiredNumbers.map(\.rawValue) + ["externalPath"] {
                    var r = json
                    if k == "externalPath" { r[k] = "unrelated" } else { r.removeValue(forKey:k) }
                    let data = try JSONSerialization.data(withJSONObject:r)
                    check((try? JSONDecoder().decode(ActionSpec.self,from:data)) == nil,"strict \(a.preset).\(k)")
                }
                if op.requiresExactRequest(a) {
                    check(StudioActions.checkedModelPlan(plan,prompt:"帮我检查画面").actions.isEmpty,"reject substituted "+a.preset)
                }
            }
        }
        for text in ["时间块 晨星 隐藏 48帧","时间块 晨星 删除显隐键 9帧","时间块 缺席 移动单层 1帧","自动冻结 开启；姿势打键 缺席 第4帧 旋转 3","姿势打键 左翼 第48帧 X 80","区间定姿 左翼 2到48帧",
                     "移动键列 全部 0帧起 1帧 到40帧","删除键列 图层 晨星,缺席 0帧起 1帧",
                     "新增键列 图层 晨星,缺席 5帧","预览区间 0到48帧","复制键列 全部 0帧起 2帧 到47帧"] {
            let compound = "预览循环 关闭；" + text
            guard let plan = StudioPhrases.plan(compound), plan.actions.count == compound.components(separatedBy:"；").count else {
                check(false,"syntax "+text); continue
            }
            let tx = PreparedPlan.baked(plan, project: base, at: 0)
            check(tx.editedProject == nil && tx.failure != nil && tx.effects.isEmpty,"rollback all "+text)
        }
        for text in ["不要自动冻结 开启","区间定姿 左翼 6到2帧","姿势打键 左翼 第0帧 旋转 181",
                     "姿势打键 左翼 第2.2帧 缩放X 1.3","姿势打键 左翼 第2帧 缩放Y -1","预览区间 6到2帧","移动键列 全部 0帧起 0帧 到10帧","删除键列 图层 晨星,晨星 1帧起 2帧",
                     "新增键列 图层 晨星 1.5帧","预览循环 关闭；跳到第1帧","不要删除键列 全部 0帧起 3帧"] {
            check(StudioPhrases.plan(text)?.actions.isEmpty == true,"reject malformed "+text)
        }
        var late = base; late.duration = 1200
        let plan = StudioPhrases.plan("预览区间 24000到24047帧")!
        let tx = PreparedPlan.baked(plan, project: late, at: 990)
        check(tx.editedProject?.previewTimes?.start == 1001,"late 24000/1001 preview starts precisely at 1001 seconds")
    }
}

#if ANIMUSE_CONTROLLER_HOST
extension StudioChatTests {
    @MainActor private static func verifyTimelineViewport11(_ action:ActionSpec,_ source:Project,_ id:String) {
        let vm = AppModel(); vm.project = source
        if id == "fit" { vm.viewCenter = Vec2(80,80); vm.viewRotation = 1; vm.viewZoom = 4 }
        _ = vm.presentStudioHandoff(action,inChat:true)
        guard let item = vm.pendingStudioHandoff, case .viewport = item.kind else { check(false,"missing viewport "+id); return }
        vm.finishStudioHandoff(item,confirm:true)
        switch id {
        case "seek": check(vm.currentTime == source.frameClock.seconds(12),"model seek")
        case "step": check(vm.currentTime == source.frameClock.seconds(1),"model step")
        case "frame": check(vm.viewCenter == Vec2(120,90) && vm.viewZoom == 2 && nearly(vm.viewRotation,15*Angle.deg2rad),"model frame")
        case "fit": check(vm.viewCenter == nil && vm.viewRotation == 0 && vm.viewZoom == 1,"model fit")
        default: break
        }
        check(vm.project == source && !vm.history.canUndo,"model view never changes animation")
    }

    @MainActor private static func timeline11Controller(_ base:Project) async throws {
        for chat in [true,false] {
            let vm = AppModel(); vm.project = base
            func send(_ text:String) async {
                if chat { await vm.sendChat(text) } else { await vm.generateAnimation(text,inChat:false) }
            }
            for job in columnScripts.prefix(2) {
                let original = vm.project
                await send(job.prompt)
                guard let item = vm.pendingStudioReview else { check(false,"no controller proposal "+job.id); continue }
                check(vm.project == original,"review read-only "+job.id)
                vm.finishStudioReview(item,apply:false)
                check(vm.project == original,"decline "+job.id)
                await send(job.prompt)
                guard let accepted = vm.pendingStudioReview else { check(false,"missing retry "+job.id); continue }
                vm.finishStudioReview(accepted,apply:true)
                check(vm.project == accepted.proposed && vm.currentTime == accepted.initialTime && !vm.isPlaying,
                      "apply without unsolicited playback "+job.id)
            }
            let source = vm.project, clock = source.frameClock
            vm.plannerKind = .cloud; vm.cloudAPIKey = "fixture"
            func review(_ text:String,_ allow:Bool = true) async {
                await send(text)
                guard let sheet = vm.pendingStudioHandoff, case .viewport = sheet.kind else { check(false,"missing view "+text); return }
                vm.finishStudioHandoff(sheet,confirm:allow)
            }
            await review("跳到第5帧",false)
            check(vm.currentTime == clock.seconds(12),"cancel seek without movement")
            await review("跳到第5帧")
            await review("播放头步进 -1")
            check(vm.currentTime == clock.seconds(4),"paused step outside work area")
            await review("选中键列 12帧")
            check(vm.currentTime == clock.seconds(12) && vm.selectedKeys.count == 25,"select full column")
            await review("开始预览播放")
            check(vm.isPlaying,"confirmed start")
            await send("检查播放头")
            if let item = vm.pendingStudioHandoff, case .inspection(let text) = item.kind {
                check(text.contains("播放中") && text.contains("5–39 帧") && vm.isPlaying,"inspect live transport")
                vm.finishStudioHandoff(item,confirm:false)
            } else { check(false,"transport inspection") }
            await review("暂停预览播放")
            check(!vm.isPlaying,"confirmed pause")
            await review("画布观察 中心120,90 缩放2 旋转15")
            check(vm.viewCenter == Vec2(120,90) && vm.viewZoom == 2 && nearly(vm.viewRotation,15*Angle.deg2rad),"frame locally")
            await send("画布回正")
            if let stale = vm.pendingStudioHandoff {
                vm.viewZoom = 3
                vm.finishStudioHandoff(stale,confirm:true)
                check(vm.viewZoom == 3,"changed viewport blocks stale proposal")
            } else { check(false,"missing fit") }
            await review("画布回正")
            check(vm.viewCenter == nil && vm.viewZoom == 1 && vm.viewRotation == 0,"return to camera")
            await send("跳到第48帧")
            check(vm.pendingStudioHandoff == nil && vm.currentTime == clock.seconds(12),"reject out-of-range seek")
            await send("检查时间轴键列")
            if let item = vm.pendingStudioHandoff, case .inspection(let text) = item.kind {
                check(text.contains("25 个整帧键") && text.contains("5–39 帧"),"inspect actual selected column")
                vm.finishStudioHandoff(item,confirm:false)
            } else { check(false,"missing column inspection") }
            check(vm.project == source && vm.lookupCount == 0 && vm.history.undoStack.count == 2 &&
                  vm.exportRequests.isEmpty && vm.imported.isEmpty,"no planner, export or history for local viewport")
            vm.undo(); vm.undo()
            check(vm.project == base && !vm.history.canUndo,"two grouped project undos")
        }
    }
}
#endif

#if ANIMUSE_CONTROLLER_HOST
extension StudioChatTests {
    /// Independent marked controls. The disk exported after reopening must
    /// show a delayed arm onset, not simply a toggle or a matching key count.
    @MainActor private static func autoFreezeController() async throws {
        let start = total
        var source = Project(name:"同一角色 · 先迈步后抬手")
        source.duration = 2; source.fps = 24; source.canvasWidth = 320; source.canvasHeight = 180
        source.transparentBackground = false; source.backgroundHex = "#101722"
        let root = Bone(name:"演员",head:Vec2(145,88))
        let leg = Bone(name:"左腿",parentID:root.id,head:Vec2(-75,48))
        let hand = Bone(name:"左臂",parentID:root.id,head:Vec2(68,18))
        let other = Bone(name:"旁观者",head:Vec2(280,55))
        source.bones = [root,leg,hand,other]
        for (id,point,color,name) in [(leg.id,Vec2(70,136),"#FF6830","脚"),(hand.id,Vec2(213,106),"#41E1FF","手"),
                                      (other.id,other.head,"#F1CB51","旁观者")] {
            let art = VectorArt(shapes:[VectorShape(fillHex:color,commands:Shapes.circle(center:point,r:10))])
            source.layers.append(Layer(name:name,kind:.vector,order:source.layers.count,art:art,bounds:art.bounds,
                                       boundBoneIDs:[id],bindingMode:.rigid))
        }
        try ProjectFile.validate(source)
        let rootDir = ProcessInfo.processInfo.environment["ANIMUSE_AUTO_FREEZE_EVIDENCE"].map { URL(fileURLWithPath:$0) } ??
                      performanceFolder?.appendingPathComponent("T05")
        if let rootDir { try FileManager.default.createDirectory(at:rootDir,withIntermediateDirectories:true) }
        let prompt = "姿势打键 左腿 第20帧 X 40；姿势打键 左臂 第40帧 Y -60"
        let clock = source.frameClock
        for chat in [true,false] {
            let vm = AppModel()
            vm.project = source
            func send(_ text:String) async {
                if chat { await vm.sendChat(text) } else { await vm.generateAnimation(text,inChat:false) }
            }
            let mode = chat ? "sendChat" : "generateAnimation"
            for state in ["off","on","hold"] {
                if state == "on" { vm.project = source; vm.history = History() }
                let text = state == "off" ? prompt : (state == "on" ? "自动冻结 开启；" + prompt : "区间定姿 左臂 24到33帧")
                let previous = vm.project, before = vm.history.undoStack.count
                await send(text)
                guard let proposal = vm.pendingStudioReview else { check(false,mode+" missing pose proposal "+state); return }
                check(proposal.original == previous && vm.project == previous,mode+" pose read-only before confirmation")
                vm.finishStudioReview(proposal,apply:false)
                check(vm.history.undoStack.count == before && vm.project == previous,mode+" cancel has no mutation")
                await send(text)
                guard let item = vm.pendingStudioReview else { check(false,mode+" missing retried pose "+state); return }
                vm.finishStudioReview(item,apply:true)
                check(vm.project == item.proposed && vm.project != previous && !vm.isPlaying &&
                      vm.history.undoStack.count == before+1 && vm.project.bones.last == other,
                      mode+" confirmed and undoable; no spectator change")
                var history = vm.history
                check(history.undo(current:vm.project,time:vm.currentTime)?.0 == previous &&
                      history.redo(current:previous,time:vm.currentTime)?.0 == vm.project,mode+" grouped undo and redo")
                let tmp = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString+".animuse-pack")
                defer { try? FileManager.default.removeItem(at:tmp) }
                try ProjectPack.save(vm.project,audioURL:nil,to:tmp)
                let archive = try Data(contentsOf:tmp)
                let p = try ProjectPack.load(archive).0
                check(p == vm.project && (p.autoFreezePoses == true) == (state != "off"),mode+" roundtrip "+state)
                if let rootDir, chat {
                    try archive.write(to:rootDir.appendingPathComponent(state+".animuse-pack"))
                    let html = HTMExport.encode(project:p,audio:nil,options:.init(fps:p.fps))
                    try Data(html.utf8).write(to:rootDir.appendingPathComponent(state+".html"))
                    try Data((text+"\n"+item.summary.joined(separator:"\n")).utf8)
                        .write(to:rootDir.appendingPathComponent(state+".review.txt"))
                    if let receipt = StudioReceipt(item,result:p,revision:vm.revision) {
                        try Data(receipt.json.utf8).write(to:rootDir.appendingPathComponent(state+".receipt.json"))
                    } else { check(false,"receipt missing "+state) }
                }
                for f in 0...47 {
                    let t = clock.seconds(f), pose = Pose(project:p,time:t)
                    let sample = state == "hold" && (24...33).contains(f) ? 24 : f
                    let raise = state == "off" ? 1.5*Double(min(sample,40)) : 3*Double(min(20,max(0,sample-20)))
                    check(nearly(pose.boneHead(hand).y,106-raise) && nearly(pose.boneHead(leg).x,70+2*Double(min(f,20))),
                          mode+" leg leads, arm follows "+state+" F\(f)")
                    let svg = try StandaloneSVG.encode(p,time:t)
                    check(!svg.isEmpty,mode+" exported SVG "+state+" F\(f)")
                    if let rootDir, chat { try svg.write(to:rootDir.appendingPathComponent("\(state)-\(f).svg")) }
                }
            }
        }
        print("PASS T05 AI: \(total-start) checks; sendChat + advanced, approval/cancel, undo/redo, project pack reopen, 3 × 48 production SVG frames per route.")
    }
}
#endif

extension StudioChatTests {
    private static var channels15Jobs:[PerformanceScript] {
        [
            ("switchKeys", "第0.5秒标记图层 流光 换画关键帧为珊瑚色；静音图层 流光 换画通道",
             #"[{"preset":"key_label","shape":"layer","target":"流光","switchTo":"switchIndex","from":0.5,"hint":"coral"},{"preset":"channel_mute","shape":"layer","target":"流光","switchTo":"switchIndex","hint":"mute"}]"#),
            ("switchSource","解除静音图层 流光 画格通道；动作源轨 掠过 图层 流光 换画 静音",
             #"[{"preset":"channel_mute","shape":"layer","target":"流光","switchTo":"switchIndex","hint":"unmute"},{"preset":"source_track","target":"掠过","side":"layer","text":"流光","switchTo":"switchIndex","shape":"mute"}]"#),
            ("switchRestore","动作源轨 掠过 图层 流光 换画 恢复；第0.5秒标记图层 流光 画格关键帧清除",
             #"[{"preset":"source_track","target":"掠过","side":"layer","text":"流光","switchTo":"switchIndex","shape":"unmute"},{"preset":"key_label","shape":"layer","target":"流光","switchTo":"switchIndex","from":0.5,"hint":"clear"}]"#)
        ]
    }
    private static func channels15(_ session:URLSession) async throws {
        let first = total
        var original = Project(name:"回看")
        original.duration = 2; original.fps = 24
        let root = try CelExposure.create(name:"流光",in:&original)
        let other = try CelExposure.stamp(rootID:root,at:0.5,mode:.blank,in:&original)
        let source = try ActionLibrary.capture(original,name:"掠过",from:0,to:1)
        try original.storeAction(source)
        try original.linkAction(clipID:source.id,name:"回放",start:1,duration:1)
        for provider in [CloudProvider.openAI,.anthropic] {
            var p = original, history = History()
            for (index,job) in channels15Jobs.enumerated() {
                let local = try await builtin(job.prompt,p)
                let expected = try PlanParser.parse(job.wire)
                let planner = CloudPlanner(baseURL:"https://example.invalid/timeline11-\(job.id)/v1",
                                           apiKey:"fixture",model:"fixture",provider:provider,session:session)
                let plan = try await planner.plan(prompt:job.prompt,context:PlannerContext(project:p))
                check(local.actions == expected.actions && plan.actions == expected.actions,
                      "T11 Chinese + adapter "+job.id+": "+local.reply+" / "+plan.reply)
                let tx = await PreparedPlan.prepareForEditor(plan,project:p,at:0)
                let epoch = UUID()
                guard let review = StudioReview(tx,original:p,epoch:epoch,revision:index,request:job.prompt,
                                                at:0,inChat:true,wasPlaying:false) else {
                    check(false,"T11 preview "+job.id+" "+tx.report.items.map(\.status).joined()); return
                }
                check(tx.effects.isEmpty && review.accept(current:p,time:0,epoch:epoch,revision:index+1,history:&history) == nil,
                      "T11 stale and side effects")
                guard let result = review.accept(current:p,time:0,epoch:epoch,revision:index,history:&history) else {
                    check(false,"T11 commit "+job.id); return
                }
                p = try ProjectFile.decode(JSONEncoder().encode(result))
                check(result == p && history.undoStack.count == index+1 && p.actionInstances == original.actionInstances,
                      "T11 reopen and one transaction")
                let track = p.layer(root)!.anim.switchIndex
                check(track.isMuted == (index == 0) && track.keys.last?.editorialLabel == (index == 2 ? nil : .coral),
                      "T11 key and channel readback")
                let query = try editorialInspection("检查图层 流光",in:p,at:0.5)
                check(query.contains(index == 0 ? "已静音" : "已启用"),"T11 AI reads channel state")
                check((Pose(project:p,time:0.75).activeChild[root] == other) == (index != 0) &&
                      (Pose(project:p,time:1.25).activeChild[root] == other) == (index == 1),
                      "T11 different source vs destination playback")
            }
            check(p == original,"T11 restores exact source")
        }
        for color in Keyframe.EditorialLabel.allCases {
            let tint = try await edited("第0.5秒标记图层 流光 换画关键帧为"+color.title+"色",original)
            check(tint.layer(root)?.anim.switchIndex.keys.last?.editorialLabel == color,"T11 tint "+color.title)
        }
        let brief = StudioDeviceBrief.make(prompt:"静音图层 流光 换画通道",context:PlannerContext(project:original))
        check(brief?.instructions.contains("channel_mute:") == true && brief?.instructions.contains("switchIndex") == true,"T11 local brief")
        for text in ["静音图层 缺席 换画通道","静音骨骼 流光 换画通道","动作源轨 掠过 图层 流光 换画 平滑","静音图层 流光 换画通道"] {
            let plan = try await builtin("静音图层 流光 换画通道；"+text,original)
            let tx = PreparedPlan.baked(plan, project: original, at: 0)
            check(tx.editedProject == nil && tx.effects.isEmpty,"T11 rollback "+text)
        }
        print("T11 switch/cel: \(total-first) checks; 11 label colors, Chinese + two mocked adapters, preview, stale rejection, atomic commit, readback and source/destination playback.")
    }
}

#if ANIMUSE_CONTROLLER_HOST
extension StudioChatTests {
    @MainActor private static func trackFinder19(_ base:Project,_ session:URLSession) async throws {
        let previous = failures.count, before = total
        var source = base
        let at = source.frameClock.seconds(12) + 0.00125
        source.layers[0].anim.x.keys.insert(.init(time:at,value:36),at:1)
        let art = try StandaloneSVG.encode(source,time:at)
        let evidence = performanceFolder?.appendingPathComponent("T02")
        if let evidence { try FileManager.default.createDirectory(at:evidence,withIntermediateDirectories:true) }
        let pack = (evidence ?? FileManager.default.temporaryDirectory).appendingPathComponent("TimelineFinder19.animuse-pack")
        defer { if evidence == nil { try? FileManager.default.removeItem(at:pack) } }
        try ProjectPack.save(source,audioURL:nil,to:pack)
        let reopened = try ProjectPack.load(Data(contentsOf:pack)).0
        check(source == reopened,"T02 editable source exact round trip")
        for job in track19Jobs {
            let local = try await builtin(job.prompt,reopened)
            let wire = try PlanParser.parse(job.wire)
            check(local.actions == wire.actions && !local.actions.isEmpty,"T02 local exact "+job.id)
            for provider in [CloudProvider.openAI,.anthropic] {
                let planner = CloudPlanner(baseURL:"https://example.invalid/timeline11-\(job.id)/v1",
                    apiKey:"fixture",model:"fixture",provider:provider,session:session)
                let reply = try await planner.plan(prompt:job.prompt,context:PlannerContext(project:reopened))
                check(reply.actions == wire.actions,"T02 \(provider) fixture "+job.id)
            }
        }
        for chat in [true,false] {
            let vm = AppModel()
            vm.project = reopened; vm.plannerKind = .cloud; vm.cloudAPIKey = "fixture"
            func send(_ text:String) async {
                if chat { await vm.sendChat(text) } else { await vm.generateAnimation(text,inChat:false) }
            }
            let selection:Set<TimelineKey> = [.init(row:.layer(reopened.layers[0].id,.x),keyID:reopened.layers[0].anim.x.keys[0].id)]
            vm.selectedKeys = selection
            vm.play()
            await send(track19Jobs[0].prompt)
            guard let info = vm.pendingStudioHandoff, case .inspection(let body) = info.kind else {
                check(false,"T02 missing result list"); return
            }
            check(vm.selectedKeys == selection && vm.panel == .ai,"T02 inspect preserves editor selection and panel")
            check(body.contains("晨星") && body.contains("左翼") && vm.currentTrackBrowser == nil && vm.isPlaying,"T02 inspect while playing")
            vm.finishStudioHandoff(info,confirm:false)
            vm.pause()
            let original = vm.currentTime
            func offer(_ job:PerformanceScript,_ allow:Bool) async {
                await send(job.prompt)
                guard let item = vm.pendingStudioHandoff, case .viewport = item.kind else {
                    check(false,"T02 missing viewport "+job.id); return
                }
                vm.finishStudioHandoff(item,confirm:allow)
            }
            await offer(track19Jobs[1],false)
            check(vm.currentTrackBrowser == nil && vm.currentTime == original && vm.selectedKeys == selection,"T02 decline filter")
            await send(track19Jobs[1].prompt)
            guard let changed = vm.pendingStudioHandoff else { check(false,"T02 selection drift candidate"); return }
            vm.selectedKeys = []
            vm.finishStudioHandoff(changed,confirm:true)
            check(vm.currentTrackBrowser == nil && vm.panel == .ai,"T02 changed selection blocks stale approval")
            vm.selectedKeys = selection
            vm.deskLayout.showPanel = false
            await offer(track19Jobs[1],true)
            guard let opened = vm.currentTrackBrowser else { check(false,"T02 native filter not applied"); return }
            check(vm.selectedKeys.isEmpty,"T02 hidden destructive selection removed after approval")
            check(opened.query == .init(family:.layer,text:"晨星 X") && vm.panel == .timeline && vm.deskLayout.showPanel,"T02 installed visible timeline")
            await send(track19Jobs[2].prompt)
            guard let stale = vm.pendingStudioHandoff else { check(false,"T02 stale browser candidate"); return }
            vm.showTrackBrowser(.init(family:.bone,text:"左翼"))
            vm.finishStudioHandoff(stale,confirm:true)
            check(vm.currentTrackBrowser?.query.family == .bone && vm.currentTime == original,"T02 stale filter blocked")
            await offer(track19Jobs[2],false)
            check(vm.currentTime == original,"T02 decline seek")
            await offer(track19Jobs[2],true)
            check(vm.currentTime == at && vm.currentTrackBrowser?.event == 2 && !vm.isPlaying,"T02 exact fractional seek")
            let snapshot = try StandaloneSVG.encode(vm.project,time:vm.currentTime)
            check(snapshot == art,"T02 exact reopened evaluated pose after chat seek")
            if let evidence, chat {
                try Data(body.utf8).write(to:evidence.appendingPathComponent("matches.txt"))
                try snapshot.write(to:evidence.appendingPathComponent("located.svg"))
            }
            await send("定位轨道 图层 晨星 X 第1轨 第9处")
            check(vm.pendingStudioHandoff == nil && vm.currentTime == at,"T02 reject missing event")
            await offer(track19Jobs[3],true)
            check(vm.currentTrackBrowser == nil && vm.currentTime == at,"T02 close retains exact cursor")
            vm.showTrackBrowser(.init()); vm.documentEpoch = UUID()
            check(vm.currentTrackBrowser == nil,"T02 never carry search to another document")
            check(vm.project == source && !vm.history.canUndo && vm.lookupCount == 0 && vm.exportRequests.isEmpty,"T02 local/no history, media or provider")
        }
        let switched = try PlanParser.parse(track19Jobs[2].wire)
        check(StudioDesk.checked(switched,prompt:track19Jobs[0].prompt)?.actions.isEmpty == true,"T02 no seek disguised as lookup")
        for text in ["不要定位轨道 图层 晨星 第1轨 第1处","定位轨道 图层 第0轨 第1处","定位轨道 图层 第1轨 第0处",
                     "检索轨道 全部 第0页","检索轨道 未知","筛选轨道 全部；开始预览播放","检索轨道 音频 /tmp/demo.wav"] {
            check(StudioDesk.localPlan(text)?.actions.isEmpty == true,"T02 refusal "+text)
        }
        if failures.count == previous {
            print("PASS T02 AI: \(total-before) checks; local parser, two mocked adapters, both production chat controllers, cancel/stale/confirm, exact subframe SVG and transient filter.")
        }
    }
}
#endif
