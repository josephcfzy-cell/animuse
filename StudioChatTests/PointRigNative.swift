import Foundation

// Opt-in integration for the fingerprint-pinned external course fixtures.
// These files and all derivatives stay inside the ephemeral host test. Chat
// receives neither paths nor file-writing authority. Never run embedded code.
#if ANIMUSE_POINT_RIG_BRIDGE
extension StudioChatTests {
    @MainActor static func pointRigNativeBridge() async throws {
        let env = ProcessInfo.processInfo.environment
        let course = URL(fileURLWithPath:env["MOHO_COURSE_FIXTURES"]!,isDirectory:true)
        let scratch = URL(fileURLWithPath:env["TMPDIR"]!,isDirectory:true)
        try await mohoOrderAndEnd(course:course,scratch:scratch)
        try await inheritedWidthInChat(course:course,scratch:scratch)
        try await selectedOutlineInChat(course:course,scratch:scratch)
        try await repeatedOutlineInChat(source:scratch.appendingPathComponent("Private-Moho-SelectedWidth-Chat.moho"),scratch:scratch)
        try await isolatedStrokeInChat(source:course.appendingPathComponent("Kusi.moho"),scratch:scratch)
        try await localSolidFillInChat(source:course.appendingPathComponent("Kusi.moho"),scratch:scratch)
        try await unstyledPenInChat(source:course.appendingPathComponent("Cans.moho"),scratch:scratch)
        try await combinedPressurePenInChat(source:course.appendingPathComponent("Kusi.moho"),scratch:scratch)
        try await mohoExposureInChat(source:course.appendingPathComponent("Kusi.moho"),scratch:scratch)
        try await mohoVisibilityInChat(source:course.appendingPathComponent("Kusi.moho"),scratch:scratch)
        try await mohoFillKeysInChat(source:course.appendingPathComponent("Cans.moho"),scratch:scratch)
        try await mohoInkEdgeInChat(source:course.appendingPathComponent("Kusi.moho"),scratch:scratch)
        try await mohoSmartPositionInChat(source:course.appendingPathComponent("combi.moho"),scratch:scratch)
        try await mohoSparseActionInChat(source:course.appendingPathComponent("Kusi.moho"),scratch:scratch)
        try await mohoCyclicRotationInChat(source:course.appendingPathComponent("combi.moho"),scratch:scratch)
        if let fixtures = env["MOHO_FIXTURES"] {
            let source = URL(fileURLWithPath:fixtures,isDirectory:true).appendingPathComponent("virus.moho")
            try await mohoCyclicPositionInChat(source:source)
        }
        try await deformInChat(scratch:scratch)
        for (name, target, pin, flex, index, palette) in [
            ("Kusi", "hand 1", "B25", "B26,B27", 24, [25,26]),
            ("combi", "combi#2", "B5", "B3,B1", 4, [2,0])
        ] {
            let count = failures.count
            let source = course.appendingPathComponent(name+".moho")
            let original = try MohoExchange.load(source).project
            let originalBytes = try MohoExchange.readSource(source)
            if name == "combi" {
                let viewer = AppModel()
                viewer.project = original
                viewer.plannerKind = .builtin
                for query in ["检查Moho兼容性", "检查Moho原件"] {
                    await viewer.sendChat(query)
                    guard let ticket = viewer.pendingStudioHandoff,
                          case .inspection(let text) = ticket.kind else {
                        check(false, "missing local Moho preflight"); continue
                    }
                    check(text.contains("顶层样式 12、粒子层 1、网格层 2")
                          && text.contains("未读取子树中的网格层 ×1")
                          && !text.contains("重建副本回读")
                          && !text.contains(original.mohoOrigin!.sha256)
                          && !text.contains(name), "W06 recorded scope, no path or predicted style loss")
                    viewer.finishStudioHandoff(ticket,confirm:false)
                }
                check(viewer.project == original && !viewer.history.canUndo && viewer.lookupCount == 0
                      && viewer.exportRequests.isEmpty && viewer.imported.isEmpty, "W06 preflight has no external side effects")
            }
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

    @MainActor private static func inheritedWidthInChat(course:URL,scratch:URL) async throws {
        let count = failures.count
        let source = course.appendingPathComponent("Kusi.moho")
        let bytes = try MohoExchange.readSource(source)
        let original = try MohoExchange.load(source).project
        guard let style = original.sharedStyles.first, style.name == "Line1" else {
            check(false,"W06 missing imported UUID style"); return
        }
        let vm = AppModel()
        vm.project = original
        vm.plannerKind = .cloud
        let prompt = "更新共享样式 Line1 线宽:6.75"
        await vm.sendChat(prompt)
        guard let first = vm.pendingStudioReview else { check(false,"W06 style review missing"); return }
        check(first.plan.actions.map(\.preset) == ["style_update"] && vm.project == original &&
              !vm.history.canUndo && vm.lookupCount == 0,"W06 style request stages only")
        vm.finishStudioReview(first,apply:false)
        check(vm.project == original && !vm.history.canUndo && vm.exportRequests.isEmpty,"W06 style cancel is atomic")
        await vm.sendChat(prompt)
        guard let second = vm.pendingStudioReview else { check(false,"W06 style re-review missing"); return }
        vm.finishStudioReview(second,apply:true)
        let changed = vm.project
        check(changed.sharedStyles.first?.values.width == 6.75 && StyleBook.counts(in:changed)[style.id] == 48 &&
              vm.history.undoStack.count == 1 && vm.lastStudioReceipt?.tools == ["style_update"] &&
              vm.lookupCount == 0 && vm.exportRequests.isEmpty && vm.imported.isEmpty,
              "W06 one scoped shared width update, without file access")
        await vm.sendChat("撤销")
        check(vm.project == original && !vm.history.canUndo,"W06 shared width single-step undo")
        let pack = scratch.appendingPathComponent("Private-Line1-Chat.animuse-pack")
        try ProjectPack.save(changed,audioURL:nil,to:pack)
        let reopened = try ProjectPack.load(Data(contentsOf:pack)).0
        check(reopened == changed,"W06 style pack roundtrip")
        let output = try MohoOverlay.preview(reopened,original:source)
        check(output.receipt.changedValues == 1 && output.output.preview.project.sharedStyles.first?.values.width == 6.75,
              "W06 confirmed line width handoff changes only a native scalar")
        let retained = try MohoExchange.readSource(source)
        check(bytes == retained,"W06 original remains read-only")
        if failures.count == count { print("PASS W06 style_update chat → review → cancel/commit → undo → native pack → original scalar overlay (48 linked outlines)") }
        // Protect one pressure-sensitive contour, update all remaining
        // outlines and rename in a single reviewed, undoable transaction.
        let label = "W06 local width override"
        guard let nose = StudioActions.exactLayer("nose",in:original), let noseShape = nose.art?.shapes.first,
              noseShape.ink?.stops.count == 3 else { check(false,label+" missing pressure fixture"); return }
        let batch = "解除共享样式 nose 0 线宽；更新共享样式 Line1 线宽:6.75；共享样式改名 Line1 雨墨"
        let tools = ["style_detach","style_update","style_rename"]
        await vm.sendChat(batch)
        guard let decline = vm.pendingStudioReview else { check(false,label+" review missing"); return }
        check(decline.plan.actions.map(\.preset) == tools && vm.project == original && vm.lookupCount == 0,
              label+" review has no effect")
        vm.finishStudioReview(decline,apply:false)
        check(!vm.history.canUndo && vm.project == original,label+" cancellation")
        await vm.sendChat(batch)
        guard let edit = vm.pendingStudioReview else { check(false,label+" repeated review missing"); return }
        vm.finishStudioReview(edit,apply:true)
        let protected = vm.project
        check(vm.lastStudioReceipt?.tools == tools && vm.history.undoStack.count == 1
              && vm.lookupCount == 0 && vm.exportRequests.isEmpty && vm.imported.isEmpty,
              label+" one transaction, no model or files")
        check(protected.sharedStyles.first?.name == "雨墨" && protected.sharedStyles.first?.id == style.id
              && protected.sharedStyles.first?.values.width == 6.75 && StyleBook.counts(in:protected)[style.id] == 47,
              label+" exact style + use count")
        check(protected.layer(nose.id)?.art?.shapes.first?.ink == noseShape.ink
              && protected.layer(nose.id)?.art?.shapes.first?.strokeWidth == noseShape.strokeWidth
              && protected.layer(nose.id)?.art?.shapes.first?.styleLinks?.width == nil,label+" pressure protected")
        let palette = StudioCraftReadback.palette(protected,maxLines:96)
        check(palette.contains(where:{ $0.contains("雨墨") && $0.contains("width:6.75") && $0.contains("uses=47") })
              && !palette.contains(where:{ $0.contains("style_link nose 0") }),label+" exact readback")
        await vm.sendChat("撤销")
        check(vm.project == original && !vm.history.canUndo,label+" single undo")
        let packed = scratch.appendingPathComponent("Private-Override-Chat.animuse-pack")
        try ProjectPack.save(protected,audioURL:nil,to:packed)
        let unpacked = try ProjectPack.load(Data(contentsOf:packed)).0
        check(protected == unpacked,label+" reopen pack")
        let held = try MohoOverlay.preview(unpacked,original:source)
        check(held.receipt.changedValues == 4 && held.output.preview.project.sharedStyles.first?.name == "雨墨"
              && held.output.preview.project.layer(nose.id)?.art?.shapes.first?.ink == noseShape.ink,
              label+" protected output")
        let selected = scratch.appendingPathComponent("Private-Override-Chat.moho")
        try held.output.bytes.write(to:selected)
        let stored = try MohoExchange.load(selected).project
        let restore = AppModel()
        restore.project = stored
        restore.plannerKind = .cloud
        await restore.sendChat("关联共享样式 nose 0 雨墨 线宽")
        guard let again = restore.pendingStudioReview else { check(false,label+" relink review missing"); return }
        check(again.plan.actions.map(\.preset) == ["style_link"] && restore.project == stored,label+" relink staged")
        restore.finishStudioReview(again,apply:true)
        let restored = restore.project
        check(restored.layer(nose.id)?.art?.shapes.first?.strokeWidth == 6.75 &&
              restored.layer(nose.id)?.art?.shapes.first?.styleLinks?.width == style.id &&
              StyleBook.counts(in:restored)[style.id] == 48 && restore.lookupCount == 0,label+" same UUID restored")
        let returned = try MohoOverlay.preview(restored,original:selected)
        check(returned.receipt.changedValues == 1 &&
              returned.output.preview.project.layer(nose.id)?.art?.shapes.first?.strokeWidth == 6.75,
              label+" only the local flag changed")
        await restore.sendChat("撤销")
        check(restore.project == stored && !restore.history.canUndo,label+" relink undo")
        if failures.count == count { print("PASS W06 sendChat style_detach + update + rename → 47 linked + 1 protected → undo → pack → .moho → style_link → 48 → one flag → undo") }

    }


    @MainActor static func selectedOutlineInChat(course:URL,scratch:URL) async throws {
        let first = failures.count
        let source = course.appendingPathComponent("Kusi.moho")
        let original = try MohoExchange.load(source).project
        let fileBytes = try MohoExchange.readSource(source)
        guard let nose = StudioActions.exactLayer("nose",in:original), let drawing = nose.art?.shapes.first,
              drawing.ink?.stops.count == 3, let owner = drawing.styleLinks?.width else {
            check(false,"Kusi outline: pinned fixture missing"); return
        }
        let native = AppModel()
        native.project = original
        let epoch = native.documentEpoch, revision = native.revision
        try native.editVectorOutline(layer:nose.id,shape:0,colorHex:drawing.strokeHex,strokeWidth:13.5,
                                     epoch:epoch,revision:revision)
        let expected = native.project
        check(native.history.undoStack.count == 1 && expected.layer(nose.id)?.art?.shapes.first?.strokeWidth == 13.5 &&
              expected.sharedStyles == original.sharedStyles && StyleBook.counts(in:expected)[owner] == 47,
              "Kusi outline: actual manual inspector command writes only selected width")
        do {
            try native.editVectorOutline(layer:nose.id,shape:0,colorHex:nil,strokeWidth:3,
                                         epoch:epoch,revision:revision)
            check(false,"Kusi outline: stale inspector applied")
        } catch VectorOutlineEdit.Failure.stale {}
        check(native.project == expected,"Kusi outline: deferred panel cannot overwrite")
        native.undo()
        check(native.project == original && !native.history.canUndo,"Kusi outline: manual undo")

        let vm = AppModel()
        vm.project = original
        vm.plannerKind = .cloud
        for value in [0,0.009] {
            await vm.sendChat("调整轮廓 nose 形状0 描边保留 宽\(value)")
            check(vm.project == original && vm.pendingStudioReview == nil && !vm.history.canUndo
                  && vm.lookupCount == 0 && vm.imported.isEmpty && vm.exportRequests.isEmpty,
                  "Kusi outline: bad pressure-producing width blocked without model access")
        }
        let goal = "调整轮廓 nose 形状0 描边保留 宽13.5"
        for apply in [false,true] {
            await vm.sendChat(goal)
            guard let review = vm.pendingStudioReview else {
                check(false,"Kusi outline: no selected width approval"); return
            }
            check(vm.project == original && !vm.history.canUndo && vm.lookupCount == 0
                  && review.plan.actions.map(\.preset) == ["shape_outline"] && review.proposed == expected
                  && review.summary.first?.contains("保留压力比例") == true,
                  "Kusi outline: exact local preview and visible pressure result")
            vm.finishStudioReview(review,apply:apply)
            check(vm.project == (apply ? expected : original) && vm.history.undoStack.count == (apply ? 1 : 0)
                  && vm.imported.isEmpty && vm.exportRequests.isEmpty,"Kusi outline: exact apply/decline")
        }
        let path = scratch.appendingPathComponent("Private-Moho-SelectedWidth-Chat.animuse-pack")
        try ProjectPack.save(vm.project,audioURL:nil,to:path)
        let reopened = try ProjectPack.load(Data(contentsOf:path)).0
        check(reopened == expected,"Kusi outline: approved edit reopens byte-safe native pack")
        let proof = try MohoOverlay.preview(reopened,original:source)
        check(proof.receipt.changedValues == 2 && proof.output.preview.project.sharedStyles == original.sharedStyles,
              "Kusi outline: original .moho only two values, shared width does not move")
        try proof.output.bytes.write(to:scratch.appendingPathComponent("Private-Moho-SelectedWidth-Chat.moho"))
        await vm.sendChat("撤销")
        let retained = try MohoExchange.readSource(source)
        check(vm.project == original && !vm.history.canUndo && retained == fileBytes,"Kusi outline: original safe and single undo")
        try await selectedOutlineAgent(original:original,expected:expected,source:source,scratch:scratch)
        if failures.count == first { print("PASS Kusi selected outline 13.5 px: native inspector + local chat + three Agent protocols → source proof, undo, private pack") }
    }


    @MainActor static func repeatedOutlineInChat(source:URL,scratch:URL) async throws {
        let first = failures.count
        let original = try MohoExchange.load(source).project
        guard let nose = StudioActions.exactLayer("nose",in:original), let drawing = nose.art?.shapes.first,
              drawing.strokeWidth == 13.5, drawing.styleLinks == nil, drawing.ink?.stops.count == 3 else {
            check(false,"Kusi repeated width: local override fixture missing"); return
        }
        let native = AppModel(); native.project = original
        try native.editVectorOutline(layer:nose.id,shape:0,colorHex:drawing.strokeHex,strokeWidth:3.375,
                                     preservingPressureRatio:true,epoch:native.documentEpoch,revision:native.revision)
        let expected = native.project
        let scaled = expected.layer(nose.id)!.art!.shapes[0]
        check(scaled.strokeWidth == 3.375 && scaled.styleLinks == nil
              && zip(scaled.ink!.stops,drawing.ink!.stops).allSatisfy { $0.width == $1.width/4 },
              "Kusi repeated width: explicit inspector ratio keeps every node and changes only base")
        native.undo()
        check(native.project == original && !native.history.canUndo,"Kusi repeated width: manual undo")
        let vm = AppModel(); vm.project = original; vm.plannerKind = .cloud
        let exact = "调整轮廓 nose 形状0 描边保留 宽3.375 保持压力比例"
        check(StudioPhrases.plan(exact)?.actions.first?.hint == "relative","Kusi repeated width: literal contract")
        for bad in ["调整轮廓 nose 形状0 描边#AABBCC 宽3.375 保持压力比例",
                    "调整轮廓 nose 形状0 描边保留 宽0 保持压力比例"] {
            check(StudioPhrases.plan(bad)?.actions.isEmpty != false,"Kusi repeated width: invalid literal gets empty review")
            await vm.sendChat(bad)
            check(vm.project == original && !vm.history.canUndo && vm.pendingStudioReview == nil && vm.lookupCount == 0,
                  "Kusi repeated width: ratio action cannot replace color or disable stroke")
        }
        for apply in [false,true] {
            await vm.sendChat(exact)
            guard let review = vm.pendingStudioReview else { check(false,"Kusi repeated width missing review: \(vm.chatMessages.map(\.text))"); return }
            check(vm.project == original && vm.lookupCount == 0 && !vm.history.canUndo &&
                  review.proposed == expected && review.plan.actions.first?.hint == "relative" &&
                  review.summary.first?.contains("压力节点按比例") == true,"Kusi repeated width: staging only")
            vm.finishStudioReview(review,apply:apply)
            check(vm.project == (apply ? expected : original) && vm.history.undoStack.count == (apply ? 1 : 0) &&
                  vm.imported.isEmpty && vm.exportRequests.isEmpty,"Kusi repeated width: one cancel/accept")
        }
        let pack = scratch.appendingPathComponent("Private-Moho-RepeatedWidth-Chat.animuse-pack")
        try ProjectPack.save(vm.project,audioURL:nil,to:pack)
        let reopened = try ProjectPack.load(Data(contentsOf:pack)).0
        check(reopened == expected,"Kusi repeated width: native pack reopens exactly")
        let output = try MohoOverlay.preview(reopened,original:source)
        check(output.receipt.changedValues == 1 && output.output.preview.project.sharedStyles == original.sharedStyles,
              "Kusi repeated width: exactly one existing source scalar")
        try output.output.bytes.write(to:scratch.appendingPathComponent("Private-Moho-RepeatedWidth-Chat.moho"))
        await vm.sendChat("撤销")
        check(vm.project == original && !vm.history.canUndo,"Kusi repeated width: exact chat undo")
        try await selectedOutlineAgent(original:original,expected:expected,source:source,scratch:scratch,repeated:true)
        if failures.count == first { print("PASS local width re-edit: inspector opt-in + local chat + three Agent protocols, 13.5→3.375 proportional, save/reopen and undo") }
    }


    @MainActor static func isolatedStrokeInChat(source:URL,scratch:URL) async throws {
        let first = failures.count
        let original = try MohoExchange.load(source).project
        guard let nose = StudioActions.exactLayer("nose",in:original), let drawing = nose.art?.shapes.first,
              drawing.strokeHex == "#000000", let style = drawing.styleLinks?.width,
              drawing.ink?.stops.count == 3 else { check(false,"Kusi color fixture missing"); return }
        let native = AppModel(); native.project = original
        try native.editVectorOutline(layer:nose.id,shape:0,colorHex:"#FF0000",strokeWidth:drawing.strokeWidth,
                                     epoch:native.documentEpoch,revision:native.revision)
        let expected = native.project
        let sh = expected.layer(nose.id)!.art!.shapes[0]
        check(sh.strokeHex == "#FF0000" && sh.strokeWidth == drawing.strokeWidth &&
              sh.styleLinks == drawing.styleLinks && sh.fillHex == drawing.fillHex && sh.commands == drawing.commands &&
              sh.ink?.stops.map(\.hex) == ["#FF0000","#FF0000","#FF0000"] &&
              sh.ink?.stops.map(\.width) == drawing.ink?.stops.map(\.width) &&
              StyleBook.counts(in:expected)[style] == 48,"Kusi color: manual swatch keeps pressure and inherited width")
        native.undo()
        check(native.project == original && !native.history.canUndo,"Kusi color: manual undo")
        let vm = AppModel(); vm.project = original; vm.plannerKind = .cloud
        let exact = "调整轮廓 nose 形状0 描边#FF0000 宽保留"
        for use in [false,true] {
            await vm.sendChat(exact)
            guard let review = vm.pendingStudioReview else {
                check(false,"Kusi color: review missing \(vm.chatMessages.map(\.text))"); return
            }
            check(vm.project == original && vm.lookupCount == 0 && !vm.history.canUndo &&
                  review.plan.actions.first?.shape == "color" && review.proposed == expected &&
                  review.summary.first?.contains("继承线宽和压力宽度不变") == true,"Kusi color: scoped staged review")
            vm.finishStudioReview(review,apply:use)
            check(vm.project == (use ? expected : original) && vm.history.undoStack.count == (use ? 1 : 0) &&
                  vm.imported.isEmpty && vm.exportRequests.isEmpty,"Kusi color: one cancel/accept")
        }
        let pack = scratch.appendingPathComponent("Private-Moho-StrokeColor-Chat.animuse-pack")
        try ProjectPack.save(vm.project,audioURL:nil,to:pack)
        let reopened = try ProjectPack.load(Data(contentsOf:pack)).0
        check(reopened == expected,"Kusi color: native pack reopens color and original width")
        let result = try MohoOverlay.preview(reopened,original:source)
        check(result.receipt.changedValues == 2 && result.output.preview.project.sharedStyles == original.sharedStyles,
              "Kusi color: exact local override flag and native red component")
        try result.output.bytes.write(to:scratch.appendingPathComponent("Private-Moho-StrokeColor-Chat.moho"))
        await vm.sendChat("撤销")
        check(vm.project == original && !vm.history.canUndo,"Kusi color: single undo")
        try await selectedOutlineAgent(original:original,expected:expected,source:source,scratch:scratch,colored:true)
        if failures.count == first { print("PASS Kusi local stroke color: native inspector, local chat and three Agent protocols, no shared width or pressure change") }
    }


    @MainActor static func localSolidFillInChat(source:URL,scratch:URL) async throws {
        let first = failures.count
        let original = try MohoExchange.load(source).project
        guard let nose = StudioActions.exactLayer("nose",in:original), let drawing = nose.art?.shapes.first,
              let width = drawing.styleLinks?.width, drawing.fillHex == "#A56957", drawing.ink?.stops.count == 3,
              VectorSolidFillEdit.eligible(drawing) else { check(false,"Kusi solid-fill fixture missing"); return }
        let color = "#A56900"
        let native = AppModel(); native.project = original
        let epoch = native.documentEpoch, revision = native.revision
        try native.editVectorSolidFill(layer:nose.id,shape:0,colorHex:color,epoch:epoch,revision:revision)
        let expected = native.project
        var known = drawing; known.fillHex = color
        check(expected.layer(nose.id)?.art?.shapes[0] == known &&
              StyleBook.counts(in:expected)[width] == 48 && native.history.undoStack.count == 1,
              "Kusi fill: manual inspector changes only existing fill")
        do {
            try native.editVectorSolidFill(layer:nose.id,shape:0,colorHex:"#FFFF55",epoch:epoch,revision:revision)
            check(false,"Kusi fill: stale inspector was allowed")
        } catch VectorSolidFillEdit.Failure.stale {}
        check(native.project == expected,"Kusi fill: stale inspector never changes drawing")
        native.undo()
        check(native.project == original && !native.history.canUndo,"Kusi fill: manual undo")
        let vm = AppModel(); vm.project = original; vm.plannerKind = .cloud
        for bad in ["调整填色 nose 形状0 #FFFFFF00","调整填色 nose 形状44 #A56900"] {
            await vm.sendChat(bad)
            check(vm.project == original && !vm.history.canUndo && vm.pendingStudioReview == nil && vm.lookupCount == 0,
                  "Kusi fill: empty alpha or unavailable shape blocked locally")
        }
        let prompt = "调整填色 nose 形状0 #A56900"
        for apply in [false,true] {
            await vm.sendChat(prompt)
            guard let review = vm.pendingStudioReview else {
                check(false,"Kusi fill: review missing \(vm.chatMessages.map(\.text))"); return
            }
            check(vm.project == original && !vm.history.canUndo && vm.lookupCount == 0 &&
                  review.plan.actions.map(\.preset) == ["shape_fill"] && review.proposed == expected &&
                  review.summary.first?.contains("只改填色") == true,"Kusi fill: scoped local review")
            vm.finishStudioReview(review,apply:apply)
            check(vm.project == (apply ? expected : original) && vm.history.undoStack.count == (apply ? 1 : 0) &&
                  vm.exportRequests.isEmpty && vm.imported.isEmpty,"Kusi fill: one atomic cancellation/approval")
        }
        let packed = scratch.appendingPathComponent("Private-Moho-SolidFill-Chat.animuse-pack")
        try ProjectPack.save(vm.project,audioURL:nil,to:packed)
        let reopened = try ProjectPack.load(Data(contentsOf:packed)).0
        check(reopened == expected,"Kusi fill: private pack reopens with the same width/pressure")
        let overlay = try MohoOverlay.preview(reopened,original:source)
        check(overlay.receipt.changedValues == 2 && overlay.output.preview.project.layer(nose.id)?.art?.shapes[0] == known,
              "Kusi fill: raw flag and blue component, no other effective changes")
        try overlay.output.bytes.write(to:scratch.appendingPathComponent("Private-Moho-SolidFill-Chat.moho"))
        await vm.sendChat("撤销")
        check(vm.project == original && !vm.history.canUndo,"Kusi fill: exact one-step undo")
        try await solidFillAgent(original:original,expected:expected,nose:nose,source:source,scratch:scratch)
        if failures.count == first {
            print("PASS Kusi solid fill user paths: native inspector, exact chat and three Agent protocols, scoped color/ink inspection, pack and one-step undo")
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

    @MainActor private static func deformInChat(scratch: URL) async throws {
        let count = failures.count
        var source = Project(name:"帆绘")
        source.canvasWidth = 160; source.canvasHeight = 100
        try source.setFrameRate(numerator:30_000,denominator:1001)
        source.duration = source.frameClock.seconds(72)
        let shape = VectorShape(fillHex:"#33B8AB",strokeHex:"#144F66",strokeWidth:2,commands:[
            .move(Vec2(20,60)),.cubic(c1:Vec2(50,16),c2:Vec2(102,20),to:Vec2(137,60)),
            // Three independent anchors: with only two, native chord bisectors
            // collapse and the clean writer legitimately falls back to lines.
            .cubic(c1:Vec2(126,84),c2:Vec2(95,92),to:Vec2(78,86)),
            .cubic(c1:Vec2(63,89),c2:Vec2(36,89),to:Vec2(20,60)),.close
        ])
        let art = VectorArt(shapes:[shape])
        let layer = Layer(name:"蓝帆 · 前片",kind:.vector,art:art,pivot:art.bounds.center,bounds:art.bounds)
        source.layers = [layer]
        let seed = try MohoExchange.encode(source)
        var raw = try MohoExchange.prepared(seed.bytes).1
        var settings = raw["project_data"] as! MohoExchange.Object
        settings["start_frame"] = 7; raw["project_data"] = settings
        raw["producer_value"] = "PRESERVE_THIS_DECIMAL"
        let data = String(decoding:try JSONSerialization.data(withJSONObject:raw),as:UTF8.self)
            .replacingOccurrences(of:"\"PRESERVE_THIS_DECIMAL\"",with:"0.12345678901234567890123456789")
        let originalURL = scratch.appendingPathComponent("SailOriginal.mohoproj")
        try Data(data.utf8).write(to:originalURL)
        let original = try MohoExchange.load(originalURL).project
        check(original.layers.first?.art?.pointTopology == ["MCCCZ"],"W06 fixture retains genuine native cubic segments")
        let vm = AppModel()
        vm.project = original
        vm.currentTime = source.frameClock.seconds(41)
        let request = "第24帧 矢量点 蓝帆 · 前片 0:1 入柄 偏移 -7,18；延长片长 78帧"
        let wire = #"工具调用 {"request":"第24帧 矢量点 蓝帆 · 前片 0:1 入柄 偏移 -7,18；延长片长 78帧","actions":[{"preset":"point_key","target":"蓝帆 · 前片","from":0,"to":1,"shape":"controlIn","moveX":-7,"moveY":18,"hint":"frame","value":24},{"preset":"extend_reel","target":"project","value":78}]}"#
        for bad in ["第66帧 矢量点 蓝帆 · 前片 0:1 入柄 偏移 -7,18",
                    "第24.2帧 矢量点 蓝帆 · 前片 0:1 入柄 偏移 -7,18",
                    #"工具调用 {"request":"指定帧和入柄","actions":[{"preset":"point_key","target":"蓝帆 · 前片","shape":"controlIn","moveX":-7,"moveY":18,"hint":"frame","value":24}]}"#] {
            await vm.sendChat(bad)
            check(vm.pendingStudioReview == nil && vm.project == original,"W06 invalid frame or missing raw indices stays unchanged")
        }
        await vm.sendChat(wire)
        guard let planned = vm.pendingStudioReview else { check(false,"W06 typed frame review"); return }
        vm.finishStudioReview(planned,apply:false)
        check(vm.project == original && !vm.history.canUndo,"W06 typed review declined")
        await vm.sendChat(request)
        guard let accepted = vm.pendingStudioReview else { check(false,"W06 Chinese frame review"); return }
        check(accepted.plan.actions == planned.plan.actions && vm.project == original,
              "W06 same explicit two actions, no precommit")
        check(accepted.initialTime == source.frameClock.seconds(24),"W06 preview opens at the edited frame")
        vm.finishStudioReview(accepted,apply:true)
        let project = vm.project
        let t = source.frameClock.seconds(24)
        check(project.layers[0].pointAnimation?.key(at:t) != nil && project.duration == source.frameClock.seconds(78),
              "W06 1001 exact authored frame and total length")
        if case .cubic(let c1,let c2,let anchor) = project.layers[0].vectorArt(at:t)?.shapes[0].commands[1],
           case .cubic(let a,let b,let c) = original.layers[0].art?.shapes[0].commands[1] {
            check(a.distance(to:c1)<1e-7 && b.distance(to:c2-Vec2(-7,18))<1e-7 && c.distance(to:anchor)<1e-7,
                  "W06 only the requested incoming control is moved")
        } else { check(false,"W06 original and edited cubic topology") }
        check(vm.history.undoStack.count == 1 && vm.exportRequests.isEmpty && vm.imported.isEmpty && vm.lookupCount == 0,
              "W06 local approval writes no files; one editor undo")
        await vm.sendChat("撤销")
        check(vm.project == original && !vm.history.canUndo,"W06 exact undo")
        guard let restored = vm.history.redo(current:vm.project,time:0)?.0 else { check(false,"W06 redo"); return }
        check(restored == project,"W06 exact redo")
        let pack = scratch.appendingPathComponent("SailEdited.animuse-pack")
        try ProjectPack.save(restored,audioURL:nil,to:pack)
        let saved = try ProjectPack.load(Data(contentsOf:pack)).0
        check(saved == project,"W06 saved editable keys")
        let patch = try MohoOverlay.preview(saved,original:originalURL)
        let output = scratch.appendingPathComponent("SailPatched.moho")
        try patch.output.bytes.write(to:output)
        let reopened = try MohoExchange.load(output).project
        check(reopened.layers[0].id == layer.id && reopened.duration == project.duration
              && reopened.frameClock == source.frameClock && patch.receipt.changedValues == 7,
              "W06 source identity, native clock and changed leaves")
        for frame in 0..<78 {
            let t = source.frameClock.seconds(frame)
            let target = PointEditing.points(in:project.layers[0].vectorArt(at:t)!).map(\.position)
            let back = PointEditing.points(in:reopened.layers[0].vectorArt(at:t)!).map(\.position)
            check(target.count == back.count && zip(back,target).allSatisfy({ $0.distance(to:$1)<1e-6 }),
                  "W06 native pose matches on source frame \(frame+7)")
        }
        let originalBytes = try Data(contentsOf:originalURL)
        check(originalBytes == Data(data.utf8),"W06 original document is unchanged")
        for (name,p) in [("SailBefore",original),("SailTarget",saved),("SailCopy",reopened)] {
            let html = HTMExport.encode(project:p,audio:nil,options:.init(fps:p.fps))
            try Data(html.utf8).write(to:scratch.appendingPathComponent(name+".html"))
        }
        let receipt = try JSONEncoder().encode(patch.receipt)
        try receipt.write(to:scratch.appendingPathComponent("SailReceipt.json"))
        if failures.count == count {
            print("PASS W06 Chinese and JSON frame controls: real sendChat → decline/accept → undo/redo → pack → native source handles + end_frame → 78 matching poses")
        }
    }

}
#endif
