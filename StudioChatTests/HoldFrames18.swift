import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

#if ANIMUSE_CONTROLLER_HOST
extension StudioChatTests {
    static let holdFrames18Wire = #"""
    {"actions":[{"preset":"curve_hold_frames","target":"纸船组","from":6,"to":30,"value":3,"x":1}]}
    """#

    @MainActor static func holdFrames18(session:URLSession) async throws {
        let initial = total, failed = failures.count
        var base = Project(name:"纸船 · 拍三校准")
        base.canvasWidth = 300; base.canvasHeight = 140; base.fps = 24
        try base.setFrameRate(numerator:24000,denominator:1001)
        let clock = base.frameClock
        base.duration = clock.seconds(48)
        for (i,name,ink) in [(0,"金船","#FFB657"),(1,"青船","#5CEACB")] {
            let center = Vec2(40, 45 + Double(i) * 45)
            let art = VectorArt(shapes:[VectorShape(fillHex:ink,commands:Shapes.rect(Rect(center:center,size:Vec2(18,14))))])
            var l = Layer(name:name,kind:.vector,order:i,art:art,pivot:center,bounds:art.bounds)
            let sign = i == 0 ? 1.0 : -0.6
            l.anim.x.keys = [(0,37.0),(6,45.0),(16,100.0),(30,175.0),(48,205.0)].map {
                Keyframe(time:clock.seconds($0.0),value:sign*$0.1 + (i == 0 ? 0 : 155),easing:.linear)
            }
            base.layers.append(l)
        }
        _ = try CurveStudio.group("纸船组",channels:["layer:金船:x","layer:青船:x"],in:&base)
        let original = base
        let prompt = "曲线组留格 纸船组 6到30帧 每3帧 相位1"
        let expected = try PlanParser.parse(holdFrames18Wire)
        let local = try await builtin(prompt,original)
        check(local.actions == expected.actions,"T10 exact offline model fields")
        check(StudioDeviceBrief.make(prompt:prompt,context:PlannerContext(project:original))?.instructions.contains("curve_hold_frames:") == true,
              "T10 registered on device")
        for provider in [CloudProvider.openAI,.anthropic] {
            let cloud = CloudPlanner(baseURL:"https://example.invalid/hold18/v1",apiKey:"fixture",model:"fixture",provider:provider,session:session)
            let result = try await cloud.plan(prompt:prompt,context:PlannerContext(project:original))
            check(result.actions == local.actions,"T10 fixture transport \(provider)")
            let blocked = try await cloud.plan(prompt:"只是把纸船的动作放慢",context:PlannerContext(project:original))
            check(blocked.actions.isEmpty,"T10 invented replacement refused \(provider)")
        }

        let editor = AppModel(); editor.project = original
        let rows = original.layers.map { TimelineChannel.layer($0.id,.x) }
        var draft = editor.startCurves(rows:rows,group:"纸船组")
        try draft.stepFrames(from:6,to:30,step:3,phase:1)
        check(editor.project == original && editor.history.undoStack.isEmpty && draft.state.selected.count == 18,
              "T10 native action creates 18 editable holds in preview")
        try editor.commitCurves(draft,visible:rows)
        let authored = editor.project

        var broken = original
        broken.layers[1].anim.x.keys.remove(at:1)
        let beforeFailure = broken
        do { _ = try CurveStudio.holdFrames(rows,from:6,to:30,step:3,phase:1,in:&broken)
            check(false,"T10 missing peer boundary must refuse")
        } catch { check(broken == beforeFailure,"T10 two-phase guard leaves both tracks unchanged") }

        let t9 = clock.seconds(9)
        var split = authored
        let inserted = TimelineEditing.freeze(.layer(split.layers[0].id),at:t9,in:&split)
        check(inserted.inserted >= 1 && split.layers[0].anim.x.key(at:t9,tolerance:1e-9)?.easing == .segmentStep,
              "T10 pose insert into step keeps stepped phase")
        for frame in 0...48 {
            let t = clock.seconds(frame)
            check(nearly(split.layers[0].anim.x.value(at:t),authored.layers[0].anim.x.value(at:t)),
                  "T10 underlying authored step survives insert \(frame)")
        }
        for inChat in [true,false] {
            let vm = AppModel(); vm.project = original
            func send(_ text:String) async {
                if inChat { await vm.sendChat(text) }
                else { await vm.generateAnimation(text,inChat:false) }
            }
            await send(prompt)
            guard let pending = vm.pendingStudioReview else { check(false,"T10 missing preview"); continue }
            check(vm.project == original && !vm.history.canUndo && pending.summary.count == 1,"T10 comparison does not commit")
            vm.finishStudioReview(pending,apply:false)
            check(vm.project == original && vm.pendingStudioReview == nil,"T10 cancel")
            await send(prompt)
            guard let stale = vm.pendingStudioReview else { check(false,"T10 stale draft missing"); continue }
            vm.revision += 1
            vm.finishStudioReview(stale,apply:true)
            check(vm.project == original && vm.lastStudioReceipt == nil,"T10 stale approval refused")
            await send(prompt)
            guard let yes = vm.pendingStudioReview else { check(false,"T10 final draft missing"); continue }
            vm.finishStudioReview(yes,apply:true)
            guard let receipt = vm.lastStudioReceipt else { check(false,"T10 no actual commit"); continue }
            let edited = vm.project
            check(receipt.tools == ["curve_hold_frames"] && vm.history.undoStack.count == 1 &&
                  vm.exportRequests.isEmpty,"T10 group single undo no export")
            let src = original.layers.map { $0.anim.x }, dst = edited.layers.map { $0.anim.x }
            for i in src.indices {
                check(dst[i].keys.first == src[i].keys.first && dst[i].keys.suffix(2) == src[i].keys.suffix(2),
                      "T10 original in neighbors and outgoing end untouched")
                check(dst[i].keys.map(\.time) == [0,6,7,10,13,16,19,22,25,28,30,48].map(clock.seconds),
                      "T10 phase yields exact rational frame keys")
                for f in 0...48 {
                    let expected: Int
                    if f < 6 || f >= 30 { expected = f }
                    else if f < 7 { expected = 6 }
                    else { expected = 7 + ((f-7)/3)*3 }
                    check(nearly(src[i].value(at:clock.seconds(expected)),dst[i].value(at:clock.seconds(f))),
                          "T10 no temporal leakage \(i) frame \(f)")
                    check(nearly(dst[i].value(at:clock.seconds(f)),authored.layers[i].anim.x.value(at:clock.seconds(f))),
                          "T10 controller matches native gesture path")
                }
            }
            let proof = performanceFolder?.appendingPathComponent("T10-Holds",isDirectory:true) ??
                FileManager.default.temporaryDirectory.appendingPathComponent("hold18-"+UUID().uuidString)
            try FileManager.default.createDirectory(at:proof,withIntermediateDirectories:true)
            defer { if performanceFolder == nil { try? FileManager.default.removeItem(at:proof) } }
            let stem = inChat ? "Chat" : "Panel"
            let pkg = proof.appendingPathComponent(stem+".animuse-pack")
            try ProjectPack.save(edited,audioURL:nil,to:pkg)
            let reopened = try ProjectPack.load(Data(contentsOf:pkg)).0
            check(reopened == edited,"T10 exact editable archive")
            if performanceFolder != nil {
                func encode(_ p:Project) -> String { HTMExport.encode(project:p,audio:nil,options:.init(fps:24,everySourceFrame:true)) }
                if inChat { try Data(encode(original).utf8).write(to:proof.appendingPathComponent("Before.html")) }
                try Data(encode(reopened).utf8).write(to:proof.appendingPathComponent(stem+".html"))
                try Data(receipt.json.utf8).write(to:proof.appendingPathComponent(stem+".receipt.json"))
                try Data(prompt.utf8).write(to:proof.appendingPathComponent("命令.txt"))
                for frame in [0,6,7,9,13,16,29,30,42] {
                    try StandaloneSVG.encode(reopened,time:clock.seconds(frame)).write(to:proof.appendingPathComponent("\(stem)-\(frame).svg"))
                }
            }
            var history = vm.history
            check(history.undo(current:edited,time:0)?.0 == original && history.redo(current:original,time:0)?.0 == edited,
                  "T10 restore each original key and edit")
        }
        try await cadence24(original)
        try await fbx24(original)
        if failures.count == failed {
            print("PASS T10 AI: \(total-initial) native and controller assertions including rational clock, preview/cancel/stale, exact pack, undo, two simulated model transports; no device execution.")
        }
    }
    @MainActor private static func fbx24(_ original:Project) async throws {
        let initial = total, failed = failures.count
        var p = original
        var bone = Bone(name:"旋转",head:Vec2(100,40),length:60)
        bone.anim.rotation.keys = [.init(time:0,value:-20),.init(time:1,value:45)]
        p.bones = [bone]; p.layers[0].boundBoneIDs = [bone.id]
        let clip = try ActionLibrary.capture(p, name:"演出", from:0, to:1)
        try p.storeAction(clip)
        for (text,tool) in [("导出 GLB 骨架动作库",StudioTool.glbRigActions), ("导出 GLB 动作库",.glbActions),
                            ("打开面板 GLB 动作库",.glbActions), ("打开 GLB 交付",.glb),
                            ("导出 GLB 矢量形状键",.glbMorphs), ("导出 GLB 矢量形状键动作库",.glbMorphActions),
                            ("导出 GLB 形状键",.glbMorphs), ("导出 GLB 形状键动作库",.glbMorphActions),
                            ("导出 FBX 骨架",StudioTool.fbx),("导出带贴图的 FBX",.fbxArt),("打开面板 FBX 贴图动画",.fbxArt)] {
            let vm = AppModel(); vm.project = p; vm.plannerKind = .cloud
            await vm.sendChat(text)
            guard let pending = vm.pendingStudioHandoff, case .tool(let proposed) = pending.kind else {
                check(false,"O12 no engine proposal " + text); continue
            }
            check(proposed == tool && vm.lookupCount == 0 && vm.exportRequests.isEmpty && vm.project == p,
                  "O12 local-only, exact output scope " + text)
            vm.finishStudioHandoff(pending,confirm:false)
            check(vm.pendingStudioHandoff == nil && vm.project == p && !vm.history.canUndo,
                  "O12 decline does not write " + text)
        }
        for text in ["导出 GLB 矢量形状键并上传","不要导出 GLB 矢量形状键动作库","导出 GLB 形状键到 /tmp/t.glb","不要导出 GLB 形状键动作库","不要导出 GLB 动作库","导出 GLB；挥手","导出 GLB 到 /tmp/t.glb","导入模型.glb","不要导出 FBX","导出 FBX；挥手","导出 FBX 到 /tmp/t.fbx","导入模型.fbx"] {
            let vm = AppModel(); vm.project = p; vm.plannerKind = .cloud
            await vm.sendChat(text)
            check(vm.lookupCount == 0 && vm.pendingStudioHandoff == nil && vm.pendingStudioReview == nil &&
                  vm.project == p && vm.exportRequests.isEmpty,"O12 ambiguous request must not export " + text)
        }
        if failures.count == failed { print("PASS O12 GLB/FBX route: \(total-initial) request, refusal and cancellation assertions; save sheet not executed.") }
    }
    @MainActor private static func cadence24(_ original:Project) async throws {
        let initial = total, failed = failures.count
        var p = original
        let clock = p.frameClock
        var accent = LayerAnimation()
        accent.y.keys = [.init(time:0,value:-8,easing:.linear),.init(time:clock.seconds(24),value:8,easing:.linear)]
        let layer = p.layers[0].id
        let clip = ActionClip(name:"起伏",duration:clock.seconds(24),bones:[:],layers:[layer:accent])
        try p.storeAction(clip)
        try p.linkAction(clipID:clip.id,name:"背景动作",start:0,duration:p.duration,repeats:2)
        p.camera.x.keys = [0,6,30,48].map { Keyframe(time:clock.seconds($0),value:150+Double($0)/4,easing:.linear) }
        p.camera.y.keys = [.init(time:0,value:70)]
        var elbow = Bone(name:"肘",head:Vec2(28,30),length:14)
        elbow.anim.rotation.keys = [0,6,30,48].map { Keyframe(time:clock.seconds($0),value:Double($0),easing:.linear) }
        p.bones.append(elbow)
        let rows:[TimelineChannel] = [.camera(.x),.bone(elbow.id,.rotation),.layer(layer,.x)]
        try CurveStudio.group("镜头组",channels:rows.map { CurveStudio.external($0,in:p) },in:&p)
        for (text,step,phase) in [("把曲线组镜头组第6到30帧，每13帧留一格",13,0),
                                 ("曲线组留格 镜头组 6到30帧 每1帧",1,0),
                                 ("曲线组留格 镜头组 6到30帧 每1000帧 相位123",1000,123),
                                 ("曲线组留格 镜头组 6到30帧 每211帧 相位17",211,17)] {
            let editor = AppModel(); editor.project = p
            var draft = editor.startCurves(rows:rows,group:"镜头组")
            try draft.stepFrames(from:6,to:30,step:step,phase:phase)
            try editor.commitCurves(draft,visible:rows)
            let vm = AppModel(); vm.project = p
            await vm.sendChat(text)
            guard let review = vm.pendingStudioReview else { check(false,"T10 missing cadence proposal " + text); continue }
            check(vm.project == p && review.plan.actions.first?.value == Double(step) &&
                  review.plan.actions.first?.x == Double(phase),"T10 parsed phase/step in dry run")
            vm.finishStudioReview(review,apply:true)
            let q = vm.project
            check(q.actionList == p.actionList && q.actionInstanceList == p.actionInstanceList &&
                  vm.lastStudioReceipt?.tools == ["curve_hold_frames"],"T10 applies without changing linked action")
            for f in 0...48 {
                let t = clock.seconds(f)
                let after = q.evaluatingActions(at:t)
                check(after.layers[0].anim.y == p.evaluatingActions(at:t).layers[0].anim.y,
                      "T10 action still evaluated on independent axis")
                for row in rows {
                    check(row.track(in:after)?.value(at:t) == row.track(in:editor.project)?.value(at:t),
                          "T10 matching camera, free FK and layer via editor/chat")
                }
            }
            var h = vm.history
            check(h.undo(current:q,time:0)?.0 == p && h.redo(current:p,time:0)?.0 == q,"T10 single undo/redo")
            if step == 13, let folder = performanceFolder?.appendingPathComponent("T10-Holds",isDirectory:true) {
                let url = folder.appendingPathComponent("Cadence24.animuse-pack")
                try ProjectPack.save(q,audioURL:nil,to:url)
                let fresh = try ProjectPack.load(Data(contentsOf:url)).0
                check(fresh == q,"T10 reopened three-channel cadence")
                let html = HTMExport.encode(project:fresh,audio:nil,options:.init(fps:24,everySourceFrame:true))
                try Data(html.utf8).write(to:folder.appendingPathComponent("Cadence24.html"))
            }
        }
        var blocked = p
        blocked.actions?[0].layers[layer]?.x = accent.y
        let vm = AppModel(); vm.project = blocked
        await vm.sendChat("曲线组留格 镜头组 6到30帧 每13帧")
        check(vm.pendingStudioReview == nil && !vm.history.canUndo && vm.project == blocked,"T10 blocked action conflict on a single track is atomic")
        for args in ["每0帧","每17帧 相位17","每9999999999帧"] {
            let vm = AppModel(); vm.project = p
            await vm.sendChat("曲线组留格 镜头组 6到30帧 " + args)
            check(vm.pendingStudioReview == nil && vm.project == p && !vm.history.canUndo,"T10 invalid cadence rejected: " + args)
        }
        if failures.count == failed {
            print("PASS T10 cadence AI: \(total-initial) controller assertions; active reference, preserved Y while camera/X/FK step, four rhythms, atomic refusal.")
        }
    }
}
#endif
