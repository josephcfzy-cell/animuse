#if ANIMUSE_CONTROLLER_HOST
import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

extension StudioChatTests {
    /// Continue the real registered rankA → rankB workflow, including the
    /// renamed local art, keyed Bézier mask and timeline authored in that test.
    @MainActor static func psd21Archive(start:Project,fixtures:URL,proof:URL,session:URLSession) async throws {
        let initial = total, bad = failures.count
        func file(_ name:String) -> URL { fixtures.appendingPathComponent(name+".psd") }
        func pack(_ name:String) -> URL { proof.appendingPathComponent(name+".animuse-pack") }
        func save(_ p:Project,_ name:String) throws -> Project {
            try ProjectFile.validate(p)
            try ProjectPack.save(p,audioURL:nil,to:pack(name))
            let q = try ProjectPack.load(Data(contentsOf:pack(name))).0
            check(p == q,"L19 archive reopen "+name)
            try StandaloneSVG.encode(q,time:0).write(to:proof.appendingPathComponent(name+".svg"))
            try StandaloneSVG.encode(q,time:1).write(to:proof.appendingPathComponent(name+"-key.svg"))
            try Data(HTMExport.encode(project:q,audio:nil).utf8).write(to:proof.appendingPathComponent(name+".html"))
            return q
        }
        var original = try ProjectPack.load(Data(contentsOf:pack("rankB"))).0
        guard let ribbon = original.layers.firstIndex(where:{ $0.name == "Ribbon" }),
              let signal = original.layers.firstIndex(where:{ $0.name == "本地行星" }),
              let rig = original.bones.first, let maskID = original.layers[signal].maskLayerID,
              let batch = original.layers[signal].psdBinding?.batch else {
            check(false,"L19 missing original archive controls"); return
        }
        original.layers[ribbon].boundBoneIDs = [rig.id]
        original = try save(original,"archiveBefore")
        let command = "合并 PSD 并归档移除层 1"
        let request = StudioMedia.Request(.psdArchive,1)
        let human = "请帮我合并第1批分层 PSD 并归档源文件移除的图层"
        check(try await builtin(human,original).actions == [request.action],"L19 built-in archive plan")
        check(StudioInventory.manifest(original).contains("psdArchive") &&
              StudioDeviceBrief.make(prompt:human,context:PlannerContext(project:original))?.instructions.contains("psdArchive") == true,
              "L19 archive inventory and device brief")
        for provider in [CloudProvider.openAI,.anthropic] {
            let model = CloudPlanner(baseURL:"https://example.invalid/media11-psdArchive/v1",apiKey:"fixture",
                                     model:"unit",provider:provider,session:session)
            let plan = try await model.plan(prompt:human,context:PlannerContext(project:original))
            check(plan.actions == [request.action] && PreparedPlan.baked(plan, project: original, at: 0).effects == [request.action],
                  "L19 typed archive via simulated \(provider)")
            for other in ["请帮我更新第1批分层 PSD 的图稿","请帮我合并第1批分层 PSD 的新图层和顺序",
                          "请帮我合并第2批分层 PSD 并归档源文件移除的图层"] {
                let refusal = try await model.plan(prompt:other,context:PlannerContext(project:original))
                check(refusal.actions.isEmpty,"L19 \(provider) cannot elevate refresh, merge or substitute a slot")
            }
        }
        for raw in [#"[{"preset":"media_pick","shape":"psdArchive"}]"#,
                    #"[{"preset":"media_pick","shape":"psdArchive","value":1,"follow":true}]"#,
                    #"[{"preset":"media_pick","shape":"psdArchive","value":1,"path":"private.psd"}]"#,
                    #"[{"preset":"media_pick","shape":"psdArchive","value":1,"delete":true}]"#] {
            check((try? PlanParser.parse(raw)) == nil,"L19 archive strict payload")
        }

        let vm = AppModel()
        vm.project = original; vm.plannerKind = .cloud; vm.cloudAPIKey = "fixture"
        for unsafe in [command+" /tmp/x.psd","不要"+command,"合并 PSD 并归档移除层 2","合并 PSD 并归档移除层 0",
                       command+"；刷新 PSD 图稿 1",command+" 然后删除原图"] {
            await vm.sendChat(unsafe)
            check(vm.pendingStudioHandoff == nil && vm.project == original && vm.lookupCount == 0,"L19 no unsafe archive handoff "+unsafe)
            if let unexpected = vm.pendingStudioHandoff { vm.finishStudioHandoff(unexpected,confirm:false) }
        }
        for lower in ["刷新 PSD 图稿 1","合并 PSD 图层 1"] {
            await vm.sendChat(lower)
            guard let ticket = vm.pendingStudioHandoff else { check(false,"L19 ordinary PSD request"); return }
            let rejected = try? await vm.stageMedia(ticket,files:[file("trim")])
            check(rejected == nil && vm.project == original && !vm.history.canUndo,"L19 cannot archive through "+lower)
            vm.finishStudioHandoff(ticket,confirm:false)
        }
        await vm.sendChat(command)
        guard let first = vm.pendingStudioHandoff, case let .media(mode) = first.kind, mode == request else {
            check(false,"L19 archive handoff"); return
        }
        for blocked in ["rankB","rankC","rankPose","trimMove","trimGeometry","trimPath","trimDuplicate","trimEmpty","revA"] {
            let edit = try? await vm.stageMedia(first,files:[file(blocked)])
            check(edit == nil && vm.project == original && !vm.history.canUndo,"L19 reject ambiguous or incompatible archive "+blocked)
        }
        let proposal = try await vm.stageMedia(first,files:[file("trim")])
        check(proposal.archivedMedia.count == 7 && proposal.affectedMedia.count == 5 &&
              proposal.archivedMedia.contains(where:{ $0.contains("本地行星") }) &&
              proposal.archivedMedia.contains(where:{ $0.contains("像素蒙版") }) &&
              proposal.summary.contains("归档 7 项") && proposal.summary.contains("调序 0 项") &&
              vm.project == original && !vm.history.canUndo && vm.lookupCount == 0,"L19 exact archive disclosure without write")
        vm.finishStudioHandoff(first,confirm:false)
        check((try? vm.acceptMedia(first,review:proposal)) == nil && vm.project == original,"L19 cancelled archive inert")
        await vm.sendChat(command)
        guard let stale = vm.pendingStudioHandoff else { check(false,"L19 stale ticket missing"); return }
        let expired = try await vm.stageMedia(stale,files:[file("trim")])
        vm.scrub(to:0.125)
        check((try? vm.acceptMedia(stale,review:expired)) == nil && vm.project == original,"L19 reject stale archive playhead")
        vm.scrub(to:0); vm.revision += 1
        check((try? vm.acceptMedia(stale,review:expired)) == nil && vm.project == original,"L19 reject stale archive revision")
        vm.finishStudioHandoff(stale,confirm:false)
        await vm.sendChat(command)
        guard let commit = vm.pendingStudioHandoff else { check(false,"L19 approved ticket missing"); return }
        check((try? vm.acceptMedia(commit,review:expired)) == nil && vm.project == original,"L19 ticket substitution")
        let review = try await vm.stageMedia(commit,files:[file("trim")])
        try vm.acceptMedia(commit,review:review)
        let hidden = try save(vm.project,"archiveHidden")
        check(hidden == review.proposed && vm.history.undoStack.count == 1 && vm.mediaWatchTask == nil &&
              (try? vm.acceptMedia(commit,review:review)) == nil,"L19 single archive transaction, no implicit follow or replay")
        let folders = hidden.layers.filter { $0.psdArchive?.folder == $0.id }
        let local = hidden.layers.filter { $0.psdArchive != nil && $0.psdArchive?.folder != $0.id }
        let active = hidden.layers.filter { $0.psdBinding != nil }
        check(hidden.assets == original.assets && hidden.bones == original.bones &&
              Set(original.layers.map(\.id)) == Set((local+active).map(\.id)),"L19 retained IDs, raw artwork and rig")
        check(folders.count == 2 && folders.allSatisfy({ !$0.visible && $0.kind == .group }) &&
              folders.map(\.name) == ["归档画稿1","归档画稿2"] &&
              StudioMedia.inspect(hidden).contains("归档画稿1") && StudioMedia.psdBatches(in:hidden) == [batch] &&
              active.compactMap({ $0.psdBinding?.sourceIndex }) == Array(0..<5),"L19 two archives, one contiguous active source")
        for item in local {
            guard var old = original.layer(item.id) else { check(false,"L19 vanished local record"); continue }
            old.order = item.order; old.parentID = item.parentID
            old.psdBinding = nil; old.psdArchive = item.psdArchive
            check(old == item && item.psdArchive?.batch == batch && item.psdBinding == nil,"L19 all local data survives "+item.name)
        }
        let rid = original.layers[ribbon].id
        check(hidden.layer(rid)?.boundBoneIDs == [rig.id] && hidden.layer(rid)?.anim.x.keys.count == 2 &&
              hidden.layer(maskID)?.pointAnimation?.keys.count == 2 &&
              hidden.layer(original.layers[signal].id)?.maskLayerID == maskID,"L19 hidden rig, motion and live vector mask")
        vm.undo(); check(vm.project == original,"L19 one undo restores exact original sources, layers and order")
        let manual = AppModel()
        manual.project = original
        _ = manual.presentStudioHandoff(request.action,inChat:false)
        guard let ticket = manual.pendingStudioHandoff else { check(false,"L19 native archive handoff"); return }
        let native = try await manual.stageMedia(ticket,files:[file("trim")])
        check(native.archivedMedia == review.archivedMedia && manual.project == original && !manual.history.canUndo,
              "L19 native menu and AI share exact review")
        try manual.acceptMedia(ticket,review:native)
        let hand = try save(manual.project,"archiveNative")
        check(try StandaloneSVG.encode(hand,time:0) == StandaloneSVG.encode(hidden,time:0),"L19 native and AI output")
        manual.undo(); check(manual.project == original,"L19 native archive undo")

        // Restore by the production layer-eye command, not via direct field
        // writes. This must remain possible after saving and reopening.
        let restored = AppModel()
        restored.project = hidden
        await restored.sendChat("图层眼睛 归档画稿1 显示；图层眼睛 归档画稿2 显示")
        guard let show = restored.pendingStudioReview else { check(false,"L19 archive eye review"); return }
        check(restored.project == hidden && show.proposed.layers.filter({ $0.psdArchive?.folder == $0.id && $0.visible }).count == 2,
              "L19 visible only inside reviewed eye proposal")
        restored.finishStudioReview(show,apply:true)
        let visible = try save(restored.project,"archiveRestored")
        for t in [0.0,0.25,0.5,0.75,1.0] {
            check(try StandaloneSVG.encode(visible,time:t) == StandaloneSVG.encode(original,time:t),
                  "L19 archive restore equals animated source \(t)")
        }
        restored.undo(); check(restored.project == hidden,"L19 undo archive visibility")

        // A separate approval can reconnect the remaining pixel stream.
        // A subsequent real filesystem edit must not detach anything.
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString,isDirectory:true)
        try FileManager.default.createDirectory(at:directory,withIntermediateDirectories:false)
        let selected = directory.appendingPathComponent("PrivateArchive.psd")
        let watcher = AppModel()
        defer { watcher.endMediaWatch(); try? FileManager.default.removeItem(at:directory) }
        watcher.project = original
        try Data(contentsOf:file("trim")).write(to:selected,options:.atomic)
        await watcher.sendChat(command)
        guard let follow = watcher.pendingStudioHandoff else { check(false,"L19 follow archive handoff"); return }
        let candidate = try await watcher.stageMedia(follow,files:[selected])
        try watcher.acceptMedia(follow,review:candidate,follow:true)
        let linked = watcher.project
        let targets = Set(linked.layers.filter { $0.psdBinding != nil && $0.kind == .image }.map { PortableMedia.Target.image($0.id) })
        check(watcher.watchedMediaTargets == targets && targets.count == 3,"L19 archive membership excluded from monitoring")
        try Data(contentsOf:file("trimPixel")).write(to:selected,options:.atomic)
        for _ in 0..<200 where watcher.project == linked && watcher.mediaWatchTask != nil { try await Task.sleep(nanoseconds:25_000_000) }
        let updated = try save(watcher.project,"archivePixel")
        check(updated != linked && updated.layers.filter({ $0.psdArchive != nil }) == linked.layers.filter({ $0.psdArchive != nil }) &&
              watcher.history.undoStack.count == 2,"L19 watch updates only surviving artwork")
        try Data(contentsOf:file("trimParent")).write(to:selected,options:.atomic)
        for _ in 0..<200 where watcher.mediaWatchTask != nil { try await Task.sleep(nanoseconds:25_000_000) }
        check(watcher.mediaWatchTask == nil && watcher.project == updated && watcher.history.undoStack.count == 2,
              "L19 watcher cannot archive a second source removal")
        watcher.undo(); check(watcher.project == linked,"L19 pixel edit undo leaves archives")
        watcher.undo(); check(watcher.project == original,"L19 second undo restores the pre-archive document")

        try await psd21ArchiveBoundaries(original:original,hidden:hidden,start:start,fixtures:fixtures,proof:proof)
        if failures.count == bad {
            let result = """
            L19 local archive: \(total-initial) checks passed.
            PASS L19 ARCHIVE: editable detached artwork, raster/vector masks and transformed keys; original identity and rig retained.
            PASS L19 CONTROLLER: local and chat confirmation, mocked provider plans, hidden and restored reopened scenes; one undo and no replay.
            PASS L19 FOLLOW: opt-in watcher changed only live pixels, then stopped at the next source deletion.
            """ + "\n"
            print(result,terminator:"")
            try Data(result.utf8).write(to:proof.appendingPathComponent("archive-checks.txt"))
        }
    }

    @MainActor private static func psd21ArchiveBoundaries(original:Project,hidden:Project,start:Project,fixtures:URL,proof:URL) async throws {
        let command = "合并 PSD 并归档移除层 1", merge = "合并 PSD 图层 1"
        func file(_ name:String) -> URL { fixtures.appendingPathComponent(name+".psd") }
        func staged(_ p:Project,_ text:String,_ name:String) async -> StudioMedia.Review? {
            let vm = AppModel()
            vm.project = p
            await vm.sendChat(text)
            guard let ticket = vm.pendingStudioHandoff else { check(false,"L19 missing staged boundary handoff: "+text); return nil }
            let draft = try? await vm.stageMedia(ticket,files:[file(name)])
            check(vm.project == p && !vm.history.canUndo,"L19 no partial mutation: "+name)
            vm.finishStudioHandoff(ticket,confirm:false)
            return draft
        }
        guard let ribbon = original.layers.firstIndex(where:{ $0.name == "Ribbon" }),
              let panel = original.layers.firstIndex(where:{ $0.name == "Panel" }) else {
            check(false,"L19 missing fixture indices"); return
        }
        for mode in 0..<6 {
            var p = original
            switch mode {
            case 0:
                p.layers[panel].installMaskStack([MaskStencil(source:p.layers[ribbon].id)])
            case 1:
                p.layers[ribbon].assetID = p.layers[panel].assetID
            case 2:
                p.layers.append(Layer(name:"本机层",kind:.group,order:p.layers[ribbon].order))
            case 3:
                p.layers[ribbon].parentID = nil
            case 4:
                p.layers[ribbon].psdBinding?.sourceIndex = 999
            default:
                p.layers[ribbon].psdBinding?.record = nil
            }
            let refusal = await staged(p,command,"trim")
            check(refusal == nil,"L19 reject local cross-mask, replacement, insertion, reparent or bad stamp \(mode)")
        }

        var old = original
        for i in old.layers.indices { old.layers[i].psdBinding?.record = nil }
        check(await staged(old,command,"trim") == nil,"L19 no archive from legacy checksum alone")
        guard let migrated = await staged(old,merge,"rankB") else { check(false,"L19 legacy approval missing"); return }
        check(migrated.proposed == original && migrated.summary.contains("补记 12 项") &&
              migrated.archivedMedia.isEmpty,"L19 approved re-registration preserves legacy state")
        let permitted = await staged(migrated.proposed,command,"trim")
        check(permitted?.archivedMedia.count == 7,"L19 upgraded source provenance permits archive")

        var named = start
        _ = try StudioMedia.importPSD(Data(contentsOf:file("trimNamedA")),into:&named)
        let ambiguous = await staged(named,command,"trimNamedBad")
        check(ambiguous == nil,"L19 no guessed rename without stable ID")
        var partial = named
        for i in partial.layers.indices {
            partial.layers[i].psdBinding?.registration = nil
            partial.layers[i].psdBinding?.sourceIndex = named.layers[i].name == "Ribbon" ? 999 : nil
        }
        let mixed = await staged(partial,command,"trimNamedB")
        check(mixed == nil, "L19 missing retained indexes must not bypass invalid source rank on removed artwork")
        let simple = await staged(named,command,"trimNamedB")
        check(simple?.archivedMedia.count == 7,"L19 unique name-only pure removal")

        guard let plus = await staged(original,command,"trimPlus"),
              let after = await staged(hidden,merge,"trimPlus"),
              let returned = await staged(hidden,merge,"rankB"),
              let cascade = await staged(hidden,command,"trimParent") else {
            check(false,"L19 next merge, returning record or nested archive missing"); return
        }
        check(plus.archivedMedia.count == 7 && plus.summary.contains("新增 1 项") &&
              plus.summary.contains("换图 1 项") && plus.proposed.layers.contains(where:{ $0.name == "Sun" }),
              "L19 atomic remove + insert + pixel transfer")
        let plusStill = try StandaloneSVG.encode(plus.proposed,time:0)
        check(try plusStill == StandaloneSVG.encode(after.proposed,time:0),
              "L19 subsequent additions preserve and respect earlier archive")
        check(returned.proposed.layer(original.layers[ribbon].id)?.psdBinding == nil &&
              returned.proposed.layers.contains(where:{ $0.name == "Ribbon" && $0.psdBinding != nil && $0.id != original.layers[ribbon].id }),
              "L19 returning ID creates a separate active layer, never rebinding local artwork")
        check(cascade.archivedMedia.count == 4 && cascade.proposed.layers.filter({ $0.psdBinding != nil }).count == 1 &&
              cascade.proposed.layers.filter({ $0.psdArchive?.folder == $0.id }).count == 3,
              "L19 explicit later archive of a parent preserves earlier nested archives")

        var unrelated = original
        _ = try StudioMedia.importPSD(Data(contentsOf:file("rankA")),into:&unrelated)
        let others = Set(unrelated.layers.dropFirst(original.layers.count).map(\.id))
        let separate = await staged(unrelated,command,"trim")
        check(separate?.proposed.layers.filter({ others.contains($0.id) }).map(\.id) == unrelated.layers.suffix(others.count).map(\.id) &&
              separate.map({ StudioMedia.psdBatches(in:$0.proposed) }) == StudioMedia.psdBatches(in:unrelated),
              "L19 preserves non-target batch slots and order")
        for (name,project) in [("archiveMixed",plus.proposed),("archiveNext",after.proposed),("archiveParent",cascade.proposed),
                               ("archiveReturn",returned.proposed)] {
            let url = proof.appendingPathComponent(name+".animuse-pack")
            try ProjectPack.save(project,audioURL:nil,to:url)
            let reopened = try ProjectPack.load(Data(contentsOf:url)).0
            check(reopened == project,"L19 reopened later source layout "+name)
            try StandaloneSVG.encode(reopened,time:0).write(to:proof.appendingPathComponent(name+".svg"))
            try Data(HTMExport.encode(project:reopened,audio:nil).utf8).write(to:proof.appendingPathComponent(name+".html"))
        }
    }
}
#endif
