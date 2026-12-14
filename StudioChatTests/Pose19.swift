import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

#if ANIMUSE_CONTROLLER_HOST
extension StudioChatTests {
    static let pose19Wire = #"{"actions":[{"preset":"pose_reflect","target":"胸","from":12,"hint":"singleFrame","shape":"swap","switchTo":"左腕,右腕"}]}"#

    @MainActor static func pose19(session:URLSession) async throws {
        let initial = total, failed = failures.count
        let original = MirrorFixture.make(), root = original.bones[0].id
        let prompt = "单帧姿态镜像 胸 第12帧 互换 左腕,右腕"
        let local = try await builtin(prompt,original), expected = try PlanParser.parse(pose19Wire)
        try MirrorFixture.exercise(check)
        check(local.actions == expected.actions,"R24 exact frame and sides, not seconds")
        check(StudioDeviceBrief.make(prompt:prompt,context:PlannerContext(project:original))?.instructions.contains("pose_reflect:") == true,
              "R24 model discovery on device")
        for provider in [CloudProvider.openAI,.anthropic] {
            let endpoint = CloudPlanner(baseURL:"https://example.invalid/dynamic-pose19/v1",apiKey:"fixture",model:"fixture",provider:provider,session:session)
            let plan = try await endpoint.plan(prompt:prompt,context:PlannerContext(project:original))
            check(plan.actions == expected.actions,"R24 fixture transport \(provider)")
            let tx = await PreparedPlan.prepareForEditor(plan,project:original,at:0)
            let epoch = UUID()
            var history = History()
            guard let review = StudioReview(tx,original:original,epoch:epoch,revision:1,request:prompt,at:0,inChat:true,wasPlaying:false),
                  let accepted = review.accept(current:original,time:0,epoch:epoch,revision:1,history:&history) else {
                check(false,"R24 transport rejected \(provider): \(tx.failure ?? "-")"); continue
            }
            check(MirrorFixture.verify(original,accepted,frame:12) && history.undoStack.count == 1,
                  "R24 simulated \(provider) output matches both original and changed frames")
            let rejected = try await endpoint.plan(prompt:prompt.replacingOccurrences(of:"12",with:"13"),context:PlannerContext(project:original))
            check(rejected.actions.isEmpty,"R24 fixture cannot silently change frame")
        }
        var wrong = expected
        wrong.actions[0].hint = ""; wrong.actions[0].from = 0.5
        check(StudioActions.checkedModelPlan(wrong,prompt:prompt).actions.isEmpty,"R24 no silent conversion to continuous mode")
        for (axis,mode) in [("X","左到右"),("Y","右到左")] {
            let text = "单帧姿态镜像 胸 第12帧 根骨\(axis)轴 \(mode) 左腕,右腕"
            let plan = try await builtin(text,original)
            let tx = await PreparedPlan.prepareForEditor(plan,project:original,at:0)
            guard let edit = tx.editedProject else { check(false,"R24 explicit axis \(text)"); continue }
            let src = axis == "X" ? 3 : 4, dst = 7-src
            let a = Pose(project:original,time:0.5), b = Pose(project:edit,time:0.5)
            let m = a.boneWorld[root]!
            let point = m.inverted.apply(a.boneTail(original.bones[src]))
            let target = m.apply(axis == "X" ? Vec2(point.x,-point.y) : Vec2(-point.x,point.y))
            check(plan.actions.first?.text == "local"+axis && edit.bones[src] == original.bones[src] &&
                  b.boneTail(edit.bones[dst]).distance(to:target) < 1e-5,"R24 one-way \(axis)")
        }
        let native = AppModel(); native.project = original; native.currentTime = 0.519
        try native.reflectPose(root:root,pairs:[MirrorFixture.pair(original)],mode:.swap,isolated:true)
        check(native.currentTime == 0.5 && native.history.undoStack.count == 1 &&
              MirrorFixture.verify(original,native.project,frame:12),"R24 native paired command honors displayed frame")
        let quick = AppModel(); quick.project = original; quick.currentTime = 0.519
        quick.swapPoseSides()
        check(quick.history.undoStack.count == 1 && MirrorFixture.verify(original,quick.project,frame:12),
              "R24 actual quick command handles Chinese names")
        var duplicate = original.bones[3]; duplicate.id = UUID()
        let ambiguous = AppModel(); ambiguous.project = original; ambiguous.project.bones.append(duplicate)
        ambiguous.swapPoseSides()
        check(!ambiguous.history.canUndo && ambiguous.project.bones.last == duplicate,"R24 ambiguous names leave rig unchanged")
        let destination = performanceFolder ?? ProcessInfo.processInfo.environment["ANIMUSE_DYNAMICS_EVIDENCE"].map { URL(fileURLWithPath:$0) }
        let proof = destination?.appendingPathComponent("R24",isDirectory:true) ??
            FileManager.default.temporaryDirectory.appendingPathComponent("pose19-"+UUID().uuidString)
        try FileManager.default.createDirectory(at:proof,withIntermediateDirectories:true)
        defer { if destination == nil { try? FileManager.default.removeItem(at:proof) } }
        func record(_ project:Project,_ stem:String) throws -> Project {
            let package = proof.appendingPathComponent(stem+".animuse-pack")
            try ProjectPack.save(project,audioURL:nil,to:package)
            let reopened = try ProjectPack.load(Data(contentsOf:package)).0
            check(reopened == project,"R24 \(stem) editable pack reopened")
            if destination != nil {
                let html = HTMExport.encode(project:reopened,audio:nil,options:.init(fps:24,everySourceFrame:true))
                try Data(html.utf8).write(to:proof.appendingPathComponent(stem+".html"))
                for f in [0,11,12,13,47] {
                    try StandaloneSVG.encode(reopened,time:reopened.frameClock.seconds(f))
                        .write(to:proof.appendingPathComponent("\(stem)-\(f).svg"))
                }
            }
            return reopened
        }
        _ = try record(original,"Before")
        _ = try record(native.project,"Editor")
        _ = try record(quick.project,"Quick")
        for chat in [true,false] {
            let vm = AppModel(); vm.project = original
            func send(_ text: String) async {
                if chat { await vm.sendChat(text) } else { await vm.generateAnimation(text,inChat:false) }
            }
            await send(prompt)
            guard let preview = vm.pendingStudioReview else { check(false,"R24 preview"); continue }
            check(preview.initialTime == 0.5 && vm.project == original && !vm.history.canUndo &&
                  preview.summary.count == 1,"R24 compare exactly at f12 without writes")
            vm.finishStudioReview(preview,apply:false)
            check(vm.project == original && !vm.history.canUndo,"R24 cancel")
            await send(prompt)
            guard let stale = vm.pendingStudioReview else { check(false,"R24 stale preview"); continue }
            vm.revision += 1
            vm.finishStudioReview(stale,apply:true)
            check(vm.project == original && vm.lastStudioReceipt == nil,"R24 stale apply rejected")
            await send(prompt)
            guard let final = vm.pendingStudioReview else { check(false,"R24 final preview"); continue }
            vm.finishStudioReview(final,apply:true)
            guard let receipt = vm.lastStudioReceipt else { check(false,"R24 missing receipt"); continue }
            let stem = chat ? "Chat" : "Panel"
            let reopened = try record(vm.project,stem)
            check(receipt.tools == ["pose_reflect"] && vm.history.undoStack.count == 1 &&
                  vm.exportRequests.isEmpty && !vm.history.canRedo && MirrorFixture.verify(original,reopened,frame:12),
                  "R24 \(stem) one transaction, only frame 12 changed")
            if destination != nil {
                try Data(receipt.json.utf8).write(to:proof.appendingPathComponent(stem+".receipt.json"))
                try Data(prompt.utf8).write(to:proof.appendingPathComponent("命令.txt"))
                try Data(pose19Wire.utf8).write(to:proof.appendingPathComponent("actions.json"))
            }
            vm.currentTime=0.5;vm.plannerKind = .cloud;vm.cloudAPIKey="fixture"
            await send("检查姿态镜像")
            guard let read = vm.pendingStudioHandoff, case let .inspection(report) = read.kind else {
                check(false,"R24 readback"); continue
            }
            let tip = Pose(project:reopened,time:0.5).boneTail(reopened.bones[3])
            check(report.contains("tip=(\(tip.x),\(tip.y))") && report.contains("parent=支架甲") && vm.lookupCount == 0,
                  "R24 readback of solved position without cloud upload")
            vm.finishStudioHandoff(read,confirm:false)
            vm.undo()
            var h = vm.history
            check(vm.project == original && h.redo(current:original,time:0)?.0 == reopened,"R24 undo/redo exact project")
        }
        if failures.count == failed {
            print("PASS R24 EDIT: native paired and named commands use the displayed frame; 3 factory rigs, 3 clocks, first/interior/last, both copy directions, active parent offsets, angle winding and atomic rejection.")
            print("PASS R24 REOPEN: original, paired, quick, chat and panel editable packs reloaded; both controllers preserve every non-target frame and undo the complete edit.")
            print("PASS R24 AI: \(total-initial) checks: independent geometry, native quick and paired, both controller paths, two mock provider transports, preview/cancel/stale/commit/readback, pack reopen, undo/redo.")
        }
    }
}
#endif
