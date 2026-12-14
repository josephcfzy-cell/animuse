#if ANIMUSE_CONTROLLER_HOST
import Foundation

extension StudioChatTests {
    @MainActor static func layerTransferController() async throws {
        let old = failures.count, before = total
        let source = try BranchFixture.source()
        let output = ProcessInfo.processInfo.environment["ANIMUSE_STAGE11_EVIDENCE"].map { URL(fileURLWithPath:$0).appendingPathComponent("L03") } ?? FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        for chat in [true,false] {
            let vm = AppModel(); vm.project = source
            let label = chat ? "Chat" : "Panel"
            func send(_ s:String) async {
                if chat { await vm.sendChat(s) } else { await vm.generateAnimation(s,inChat:false) }
            }
            let request = "镜像复制分支 灯架 改为 倒影 偏移0,0"
            let expected = try builtinSpec(request,source)
            check(expected.preset == "layer_copy" && expected.shape == "mirrorBranch" && expected.switchTo == "倒影","L03 typed command")
            var mutated = expected; mutated.text = "/private.png"
            check(!StudioEditorial.copy.valid(mutated),"L03 unexpected field")
            mutated = expected; mutated.x = 100001
            check(!StudioEditorial.copy.valid(mutated),"L03 invalid offset")
            await send(request)
            guard let cancel = vm.pendingStudioReview else { check(false,"L03 missing preview " + label); continue }
            check(vm.project == source && !vm.history.canUndo,"L03 preview isolation")
            vm.finishStudioReview(cancel,apply:false)
            await send(request)
            guard let stale = vm.pendingStudioReview else { check(false,"L03 missing stale"); continue }
            vm.revision += 1; vm.finishStudioReview(stale,apply:true)
            check(vm.project == source && !vm.history.canUndo,"L03 stale isolation")
            await send(request)
            guard let approved = vm.pendingStudioReview else { check(false,"L03 missing approval"); continue }
            vm.finishStudioReview(approved,apply:true)
            guard let receipt = vm.lastStudioReceipt else { check(false,"L03 receipt"); continue }
            check(receipt.tools == ["layer_copy"] && approved.proposed == vm.project && vm.history.undoStack.count == 1,"L03 approved")
            try Data(receipt.json.utf8).write(to:try makeReceiptURL(output,label:label))
            let reopened = try BranchFixture.output(vm.project,label:label,to:output)
            check(reopened == vm.project && reopened.layers.count == 9 && reopened.bones.count == 6 && reopened.assets.count == 2,"L03 layers and assets")
            check(reopened.rigSetList.count == 2 && reopened.actionInstanceList.count == 2 && reopened.smartBoneList.count == 2,"L03 controls")
            await send("水平镜像分支 倒影")
            guard let flip = vm.pendingStudioReview else { check(false,"L03 missing branch flip"); continue }
            vm.finishStudioReview(flip,apply:true)
            check(vm.lastStudioReceipt?.tools == ["layer_flip"] && vm.project.layers.count == 10,"L03 corrected flip")
            vm.undo(); check(vm.project == reopened,"L03 undo flip")
            vm.undo(); check(vm.project == source,"L03 undo paste")
            await send("复制分支 灯架 改为 同行 偏移-13.5,28")
            guard let copy = vm.pendingStudioReview else { check(false,"L03 missing offset"); continue }
            check(copy.proposed.layers.last?.anim.x.value(at:1) == -13.5 && copy.proposed.layers.last?.anim.y.value(at:1) == 28,"L03 signed offsets")
            vm.finishStudioReview(copy,apply:false)
            // Explicit local paste uses the immutable shelf, not the planner's
            // input. Test switching documents, invalidation and a blank target.
            vm.plannerKind = .cloud; vm.cloudAPIKey = "fixture"
            await send("暂存分支 灯架")
            check(vm.branchClipboard != nil && vm.lookupCount == 0,"L03 local capture")
            var dest = Project(name:"另一个工程"); dest.canvasWidth = 640; dest.canvasHeight = 360; dest.duration = 2; dest.fps = 24
            vm.project = dest; vm.documentEpoch = UUID(); vm.history.clear(); vm.revision += 1
            await send("镜像粘贴分支 改为 右灯 偏移0,0")
            guard let cross = vm.pendingStudioReview else { check(false,"L03 missing cross paste"); continue }
            check(vm.project == dest && !StudioEditorial.copy.valid(cross.plan.actions[0]),"L03 external replay denied")
            vm.finishStudioReview(cross,apply:true)
            check(vm.lastStudioReceipt?.tools == ["layer_copy"] && vm.project.assets.count == 1 && vm.lookupCount == 0,"L03 local cross approval")
            _ = try BranchFixture.output(vm.project,label:label+"Cross",to:output)
            vm.undo(); check(vm.project == dest,"L03 cross undo")
            await send("粘贴分支 改为 左灯")
            guard let plain = vm.pendingStudioReview else { check(false,"L03 missing plain paste"); continue }
            vm.finishStudioReview(plain,apply:true)
            check(vm.project.layers.last?.anim.scaleX.value(at:0) == 1 && vm.lookupCount == 0,"L03 nonmirrored")
            await send("清空分支剪贴板"); await send("粘贴分支 改为 空")
            check(vm.branchClipboard == nil && vm.pendingStudioReview == nil && vm.lookupCount == 0,"L03 empty clipboard")
        }

        let vm = AppModel(); vm.project = source
        vm.copyBranch(source.layers[0].id); vm.pasteBranch(mirrored:true)
        check(vm.project.layers.count == 9 && vm.history.undoStack.count == 1,"L03 native copy")
        _ = try BranchFixture.output(vm.project,label:"Native",to:output)
        vm.undo(); check(vm.project == source,"L03 native undo")
        vm.mirrorBranch(source.layers[0].id)
        check(vm.project.layers.count == 5 && vm.project.layers[1] == source.layers[1],"L03 native mirror")
        _ = try BranchFixture.output(vm.project,label:"Flip",to:output)
        if failures.count == old { print("PASS L03 AI: \(total-before) checks; chat + panel, shelf, edit, undo, reopen, typed copy and mirror") }
    }
    private static func makeReceiptURL(_ url:URL,label:String) throws -> URL {
        try FileManager.default.createDirectory(at:url,withIntermediateDirectories:true)
        return url.appendingPathComponent(label + ".receipt.json")
    }
    private static func builtinSpec(_ text:String,_ p:Project) throws -> ActionSpec {
        guard let a = StudioPhrases.plan(text)?.actions.first else { throw LayerTransfer.Problem.invalid }; return a
    }
}
#endif
