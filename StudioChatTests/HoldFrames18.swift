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
        if failures.count == failed {
            print("PASS T10 AI: \(total-initial) native and controller assertions including rational clock, preview/cancel/stale, exact pack, undo, two simulated model transports; no device execution.")
        }
    }
}
#endif
