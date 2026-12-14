import Foundation

// Opt-in integration for the two fingerprint-pinned external course fixtures.
// These files and all derivatives stay inside the ephemeral host test. Chat
// receives neither paths nor file-writing authority. Never run embedded code.
#if ANIMUSE_POINT_RIG_BRIDGE
extension StudioChatTests {
    @MainActor static func pointRigNativeBridge() async throws {
        let env = ProcessInfo.processInfo.environment
        let course = URL(fileURLWithPath:env["MOHO_COURSE_FIXTURES"]!,isDirectory:true)
        let scratch = URL(fileURLWithPath:env["TMPDIR"]!,isDirectory:true)
        try await mohoOrderAndEnd(course:course,scratch:scratch)
        for (name, target, pin, flex, index, palette) in [
            ("Kusi", "hand 1", "B25", "B26,B27", 24, [25,26]),
            ("combi", "combi#2", "B5", "B3,B1", 4, [2,0])
        ] {
            let count = failures.count
            let source = course.appendingPathComponent(name+".moho")
            let original = try MohoExchange.load(source).project
            let originalBytes = try MohoExchange.readSource(source)
            let label = "W06 controller \(name)"
            guard let layer = StudioActions.exactLayer(target,in:original), layer.kind == .vector else {
                check(false,label+" eligible unique layer"); continue
            }
            let vm = AppModel()
            vm.project = original
            if name == "combi" {
                await vm.sendChat("逐点绑定 combi 形状0 节点1 到 B5")
                check(vm.pendingStudioReview == nil && vm.project == original,label+" ambiguous layer refused")
            }
            let request = "逐点绑定 \(target) 形状0 节点1 到 \(pin)；逐点释放 \(target) 形状0 节点2；柔性骨组 \(target) 仅用 \(flex)"
            await vm.sendChat(request)
            guard let review = vm.pendingStudioReview else {
                check(false,label+" review missing"); continue
            }
            check(vm.project == original && !vm.history.canUndo && review.plan.actions.count == 3,label+" read-only review")
            vm.finishStudioReview(review,apply:true)
            guard let receipt = vm.lastStudioReceipt else { check(false,label+" no receipt"); continue }
            check(receipt.tools == ["point_bind","point_bind","flexi_set"] &&
                  receipt.matches(vm.documentEpoch,vm.revision) && vm.history.undoStack.count == 1,label+" receipt")
            check(vm.exportRequests.isEmpty && vm.imported.isEmpty && !vm.isPlaying && vm.lookupCount == 0,label+" no external effects")
            let edited = vm.project
            await vm.sendChat("撤销")
            check(vm.project == original && !vm.history.canUndo,label+" undo")
            guard let redone = vm.history.redo(current:vm.project,time:0)?.0, redone == edited else {
                check(false,label+" redo"); continue
            }
            let pack = scratch.appendingPathComponent("Private-"+name+".animuse-pack")
            try ProjectPack.save(redone,audioURL:nil,to:pack)
            let reopened = try ProjectPack.load(Data(contentsOf:pack)).0
            check(reopened == edited,label+" save and reopen")
            let checked = try MohoOverlay.preview(reopened,original:source)
            check(checked.receipt.changedValues == 3 && checked.receipt.changes.count == 1,label+" isolated edits")
            let url = scratch.appendingPathComponent("Private-"+name+"-bridge.moho")
            try checked.output.bytes.write(to:url,options:.withoutOverwriting)
            let copy = try MohoExchange.load(url).project
            guard let result = copy.layer(layer.id) else { check(false,label+" missing original layer UUID"); continue }
            check(PointRigEdit.binding(result,shape:0,anchor:1) == .pin(copy.bones[index].id),label+" native pin")
            check(PointRigEdit.binding(result,shape:0,anchor:2) == .free,label+" native detach")
            check(PointRigEdit.flexibleIDs(result) == palette.map { copy.bones[$0].id },label+" native Flexi subset")
            check(try MohoExchange.readSource(source) == originalBytes,label+" source unchanged")
            if failures.count == count {
                print("PASS W06 AI→native \(name): sendChat → review → commit → undo/redo → pack → original overlay → .moho reopen; 2 parents + Flexi, no model file access")
            }
        }
    }

    /// Keep the existing exact command grammars. The model stages project
    /// edits only; the human-selected original is supplied after approval.
    @MainActor private static func mohoOrderAndEnd(course:URL,scratch:URL) async throws {
        let count = failures.count
        let source = course.appendingPathComponent("Kusi.moho")
        let original = try MohoExchange.load(source).project
        let bytes = try MohoExchange.readSource(source)
        let label = "W06 Kusi layer order + tail"
        let vm = AppModel()
        vm.project = original
        let request = "调整层序 nose 下移；延长片长 264帧"
        await vm.sendChat(request)
        guard let initial = vm.pendingStudioReview else { check(false,label+" missing review"); return }
        check(initial.plan.actions.map(\.preset) == ["layer_order","extend_reel"], label+" exact tools")
        check(vm.project == original && !vm.history.canUndo,label+" only previewed")
        vm.finishStudioReview(initial,apply:false)
        check(vm.project == original && !vm.history.canUndo,label+" cancelled")
        await vm.sendChat(request)
        guard let approved = vm.pendingStudioReview else { check(false,label+" no second review"); return }
        vm.finishStudioReview(approved,apply:true)
        let edited = vm.project
        let eyes = original.layers.first { $0.name == "eyes" }!
        let nose = original.layers.first { $0.name == "nose" }!
        check(edited.layer(nose.id)?.order == eyes.order && edited.layer(eyes.id)?.order == nose.order,
              label+" exact same-parent swap")
        check(edited.duration == 11 && vm.history.undoStack.count == 1,label+" one atomic commit")
        check(vm.lastStudioReceipt?.tools == ["layer_order","extend_reel"],label+" receipt")
        check(vm.exportRequests.isEmpty && vm.imported.isEmpty && vm.lookupCount == 0,
              label+" no file or network side effects")
        await vm.sendChat("撤销")
        check(vm.project == original && !vm.history.canUndo,label+" undo")
        guard let redone = vm.history.redo(current:vm.project,time:0)?.0, redone == edited else {
            check(false,label+" redo"); return
        }
        let pack = scratch.appendingPathComponent("Private-Kusi-order.animuse-pack")
        try ProjectPack.save(redone,audioURL:nil,to:pack)
        let reopened = try ProjectPack.load(Data(contentsOf:pack)).0
        check(reopened == edited,label+" pack round-trip")
        let preview = try MohoOverlay.preview(reopened,original:source)
        check(preview.receipt.changedValues == 2 && preview.receipt.changes.count == 2,label+" two exact edits")
        let url = scratch.appendingPathComponent("Private-Kusi-order.moho")
        try preview.output.bytes.write(to:url,options:.withoutOverwriting)
        let copy = try MohoExchange.load(url).project
        check(copy.duration == 11 && copy.layer(nose.id)?.order == eyes.order &&
              copy.layer(eyes.id)?.order == nose.order,label+" native readback")
        check(try MohoExchange.readSource(source) == bytes,label+" original unchanged")
        if failures.count == count {
            print("PASS W06 Kusi: sendChat → decline → sendChat → approve one swap + 240→264 frames → undo/redo → pack → verified .moho copy")
        }
    }
}
#endif
