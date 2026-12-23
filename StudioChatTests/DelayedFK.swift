import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

extension StudioChatTests {
    @MainActor static func delayProof(session:URLSession) async throws {
        let prior=failures.count, p=DelayFixture.make(), command=DelayFixture.command
        let expected=try PlanParser.parse(DelayFixture.wire)
        let local=try await builtin(command,p)
        check(local.actions == expected.actions,"R16 local command + lead syntax: " + local.reply)
        let context=PlannerContext(project:p)
        let brief=StudioDeviceBrief.make(prompt:command,context:context)?.instructions ?? ""
        check(brief.contains("fk_follow:") && brief.contains("position") && brief.contains("scale"),"R16 on-device FK contract")
        let manual=AppModel()
        manual.project=p
        for edit in DelayFixture.edits(p) { try manual.editFKFollow(edit) }
        let authored=manual.project
        check(manual.history.undoStack.count==3 && authored.bones[3].anim==p.bones[3].anim,"R16 editor authoring + three undo points")
        for wire in [CloudProvider.openAI,.anthropic] {
            let model=CloudPlanner(baseURL:"https://example.invalid/stages-delays/v1",apiKey:"fixture",model:"unit",provider:wire,session:session)
            let plan=try await model.plan(prompt:command,context:context)
            let tx=await PreparedPlan.prepareForEditor(plan,project:p,at:0)
            check(plan.actions==expected.actions && tx.editedProject==authored && tx.effects.isEmpty,"R16 \(wire) fixture + production plan equals editor: "+plan.reply)
        }
        var widened=expected
        widened.actions[0].shape="all"
        check(StudioDirector.refusal(widened,prompt:command) != nil,"R16 model cannot widen explicit channel")
        let clear="解除实时跟随 风铃 平移"
        let entire=try await builtin("解除实时跟随 风铃",authored)
        check(StudioDirector.refusal(entire,prompt:clear) != nil,"R16 model cannot widen explicit release")
        let bad=try await builtin(command+"；实时跟随 风力 源 风铃 延迟1帧 混合1 缩放",p)
        let invalid=PreparedPlan.baked(bad, project: p, at: 0)
        check(bad.actions.count==4 && invalid.failure != nil && invalid.editedProject==nil,"R16 reject cross-channel cycle atomically")
        for inChat in [true,false] {
            let vm=AppModel()
            vm.project=p
            let label=inChat ? "R16 chat" : "R16 advanced"
            func send(_ text:String) async {
                if inChat { await vm.sendChat(text) } else { await vm.generateAnimation(text,inChat:false) }
            }
            await send(command)
            guard let cancelled=vm.pendingStudioReview else {check(false,label+" cancel preview");continue}
            vm.finishStudioReview(cancelled,apply:false)
            vm.finishStudioReview(cancelled,apply:true)
            check(vm.project==p && !vm.history.canUndo,label+" cancel + replay")
            await send(command)
            guard let stale=vm.pendingStudioReview else {check(false,label+" stale preview");continue}
            vm.revision+=1
            vm.finishStudioReview(stale,apply:true)
            check(vm.project==p && !vm.history.canUndo,label+" stale revision")
            await send(command)
            guard let review=vm.pendingStudioReview else {check(false,label+" missing review");continue}
            let summary=review.summary.joined(separator:"\n")
            check(vm.project==p && !vm.history.canUndo && review.plan.actions==expected.actions &&
                  ["平移","旋转","缩放","提前 2 帧"].allSatisfy(summary.contains),label+" preview shows all groups before editing: "+summary)
            vm.finishStudioReview(review,apply:true)
            guard let receipt=vm.lastStudioReceipt else {check(false,label+" no receipt");continue}
            check(vm.project==authored && receipt.tools==["fk_follow","fk_follow","fk_follow"] && vm.history.undoStack.count==1,label+" single commit equals editor")
            let status=StudioReadback.controls(vm.project).joined(separator:"\n")
            check(["position frames=4 mix=0.75","rotation frames=-2 mix=0.5","scale frames=2 mix=1"].allSatisfy(status.contains),label+" committed group inspector")
            if inChat {
                let url=FileManager.default.temporaryDirectory.appendingPathComponent("FK14.animuse-pack")
                try ProjectPack.save(vm.project,audioURL:nil,to:url)
                let bytes=try Data(contentsOf:url)
                let reopened=try ProjectPack.load(bytes).0
                check(reopened==authored,label+" committed pack reload")
                for f in 0...24 { check(DelayFixture.matches(reopened,at:f),label+" reopened coordinates at frame \(f)") }
                if let dir=performanceFolder {
                    try FileManager.default.createDirectory(at:dir,withIntermediateDirectories:true)
                    try bytes.write(to:dir.appendingPathComponent("FK14.animuse-pack"))
                }
                try performanceEvidence(command+"\n"+summary+"\n"+status,"FK14-review.txt")
                try performanceEvidence(receipt.json,"FK14.receipt.json")
                try performanceEvidence(HTMExport.encode(project:reopened,audio:nil,options:.init(fps:24)),"FK14.html")
            }
            await send(clear)
            guard let release=vm.pendingStudioReview else {check(false,label+" missing selective release review");continue}
            vm.finishStudioReview(release,apply:true)
            let current=vm.project.bones[3]
            check(current.fkFollow?.position==nil && current.fkFollow?.scale != nil && current.fkFollow?.rotation != nil &&
                  current.anim==p.bones[3].anim,label+" selective release")
            await send("撤销"); check(vm.project==authored,label+" selective release undo")
            await send("撤销"); check(vm.project==p && !vm.history.canUndo,label+" complete undo")
            check(vm.history.redo(current:p,time:0)?.0==authored,label+" redo")
        }
        if failures.count==prior {
            print("PASS R16 AI: editor = chat = advanced = 2 mock provider plans; preview/cancel/stale/commit/readback/release/undo/redo + reopened pack, 25 poses.")
        }
    }
}
