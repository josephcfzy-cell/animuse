import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

#if ANIMUSE_CONTROLLER_HOST
extension StudioChatTests {
    @MainActor static func smartLens21(session:URLSession) async throws {
        let before = total, failed = failures.count
        let folder = performanceFolder?.appendingPathComponent("R13-Lens") ??
            FileManager.default.temporaryDirectory.appendingPathComponent("R13-"+UUID().uuidString)
        try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true)
        defer { if performanceFolder == nil { try? FileManager.default.removeItem(at:folder) } }
        for fixture in SmartLensFixture.allCases {
            let base = fixture.base()
            let context = PlannerContext(project:base)
            let label = "R13 " + fixture.rawValue + " "
            let request = fixture.prompt
            let expected = try PlanParser.parse(fixture.wire)
            let built = try await builtin(request,base)
            check(built.actions == expected.actions && built.actions.count == fixture.rows.count+1,label+"Chinese exact actions")
            let brief = StudioDeviceBrief.make(prompt:request,context:context)
            for (key,_) in fixture.rows {
                check(brief?.instructions.contains(key.rawValue) == true,label+"typed device contract " + key.rawValue)
            }
            for provider in [CloudProvider.openAI,.anthropic] {
                let endpoint = "https://example.invalid/craft-optics-" + fixture.rawValue + "/v1"
                let planner = CloudPlanner(baseURL:endpoint,apiKey:"fixture",model:"fixture",provider:provider,session:session)
                let proposal = try await planner.plan(prompt:request,context:context)
                check(proposal.actions == expected.actions,label+"fixture transport \(provider)")
                let mismatch = request.replacingOccurrences(of:"角度60",with:"角度50")
                let blocked = try await planner.plan(prompt:mismatch,context:context)
                check(blocked.actions.isEmpty,label+"different requested angle rejected \(provider)")
            }
            let native = AppModel(); native.project = base
            try native.commitSmartDial("运镜",epoch:native.documentEpoch,revision:native.revision) {
                try fixture.record(&$0)
            }
            check(native.history.undoStack.count == 1 && native.project.camera.multiplane == base.camera.multiplane,
                  label+"editor preserves keyed camera")
            let edited = try fixture.save(native.project,route:"editor",dir:folder)
            check(edited == native.project,label+"manual edit pack equality")
            let name = fixture.rawValue
            try ProjectPack.save(base,audioURL:nil,to:folder.appendingPathComponent("before-"+name+".animuse-pack"))
            try Data(request.utf8).write(to:folder.appendingPathComponent(name+".txt"))
            try Data(fixture.wire.utf8).write(to:folder.appendingPathComponent(name+".actions.json"))
            for inChat in [true,false] {
                let route = inChat ? "chat" : "advanced"
                let vm = AppModel()
                vm.project = base
                func send(_ text:String) async {
                    if inChat { await vm.sendChat(text) } else { await vm.generateAnimation(text,inChat:false) }
                }
                await send(request)
                guard let cancel = vm.pendingStudioReview else {
                    check(false,label+route+" missing proposal \(vm.notices)"); continue
                }
                check(vm.project == base && !vm.history.canUndo && cancel.summary.count == expected.actions.count,label+route+" draft only")
                check(fixture.rows.allSatisfy { row in cancel.summary.contains { $0.contains(row.0.rawValue) } },
                      label+route+" shows all camera channels")
                vm.finishStudioReview(cancel,apply:false)
                vm.finishStudioReview(cancel,apply:true)
                check(vm.project == base && vm.pendingStudioReview == nil && !vm.history.canUndo,label+route+" cancel final")
                await send(request)
                guard let stale = vm.pendingStudioReview else { check(false,label+route+" stale missing"); continue }
                vm.revision += 1
                vm.finishStudioReview(stale,apply:true)
                check(vm.project == base && vm.lastStudioReceipt == nil && !vm.history.canUndo,label+route+" stale")
                await send(request)
                guard let offer = vm.pendingStudioReview else { check(false,label+route+" confirmation missing"); continue }
                vm.finishStudioReview(offer,apply:true); vm.finishStudioReview(offer,apply:true)
                guard let receipt = vm.lastStudioReceipt else { check(false,label+route+" receipt missing"); continue }
                let result = vm.project
                check(result == offer.proposed && result.camera == edited.camera && result.layers == base.layers &&
                      receipt.tools == expected.actions.map(\.preset) && vm.history.undoStack.count == 1 &&
                      vm.lookupCount == 0 && vm.exportRequests.isEmpty,label+route+" reviewed and applied once, no side effect")
                let opened = try fixture.save(result,route:route,dir:folder)
                check(opened == result,label+route+" editable pack reopen")
                let prefix = folder.appendingPathComponent(route+"-"+name)
                try Data(receipt.json.utf8).write(to:prefix.appendingPathExtension("receipt.json"))
                try Data(offer.summary.joined(separator:"\n").utf8).write(to:prefix.appendingPathExtension("review.txt"))
                for frame in 0...48 {
                    let t = Double(frame)/24
                    let target = Pose(project:edited,time:t).depthPlanes
                    let actual = Pose(project:opened,time:t).depthPlanes
                    check(actual?.resolvedLens == target?.resolvedLens && target != nil,label+route+" final lens \(frame)")
                }
                vm.scrub(to:2)
                await send("检查智能骨")
                guard let inspect = vm.pendingStudioHandoff, case .inspection(let response) = inspect.kind else {
                    check(false,label+route+" no readback"); continue
                }
                check(fixture.rows.allSatisfy { response.contains($0.0.rawValue) } && response.contains("运镜") &&
                      response.contains("启用"),label+route+" readback")
                let metric = fixture == .orbit ? "水平环绕=15°" : (fixture == .iris ? "光圈值=2.5" : "对焦距离=15m")
                check(response.contains("合成镜头 @2.000s") && response.contains(metric),label+route+" playhead measurement: " + response)
                try Data(response.utf8).write(to:prefix.appendingPathExtension("readback.txt"))
                vm.finishStudioHandoff(inspect,confirm:false)
                let property = fixture.rows[0].0
                await send("删除智能骨通道 相机 驱动 运镜 角度60 " + property.optic!.title)
                guard let deletion = vm.pendingStudioReview else { check(false,label+route+" no deletion"); continue }
                vm.finishStudioReview(deletion,apply:true)
                check(vm.project.camera.smartChannels == result.camera.smartChannels?.filter { $0.property != property },
                      label+route+" deletes only named stop")
                vm.undo()
                check(vm.project == result,label+route+" undo one stop")
                var history = vm.history
                check(history.undo(current:result,time:0)?.0 == base && history.redo(current:base,time:0)?.0 == opened,
                      label+route+" exact batch undo and redo")
            }
            if fixture == .parallel {
                let player = AppModel(); player.project = edited
                await player.sendChat("预演：从7米移焦到图层中标，持续2秒")
                guard let rack = player.pendingStudioReview else { check(false,label+" missing rack"); continue }
                player.finishStudioReview(rack,apply:true)
                let refocused = player.project
                check(refocused.camera.multiplane?.focusDistance(at:2) == 3 &&
                      Pose(project:refocused,time:2).depthPlanes?.focus == 10 &&
                      refocused.camera.smartChannels == edited.camera.smartChannels,label+" compensates smart focus offset")
                await player.sendChat("预演：从7米移焦到3米，持续2秒")
                check(player.pendingStudioReview == nil && player.project == refocused,label+" refuses unreachable rack")
                player.undo(); check(player.project == edited,label+" rack undo preserves smart channels")
            }
            var malformed = expected
            malformed.actions[1].value = 2000
            var tx = PreparedPlan.baked(malformed, project: base, at: 0)
            check(tx.editedProject == nil && tx.failure != nil && tx.effects.isEmpty,label+" range error aborts batch")
            malformed = expected; malformed.actions[1].target = base.layers[0].name
            tx = PreparedPlan.baked(malformed, project: base, at: 0)
            check(tx.editedProject == nil && tx.failure != nil && tx.effects.isEmpty,label+" non-camera destination denied")
            var asleep = base; asleep.camera.multiplane?.enabled = false
            tx = PreparedPlan.baked(expected, project: asleep, at: 0)
            check(tx.editedProject == nil && tx.failure != nil && tx.effects.isEmpty,label+" no silent activation")
        }
        if failures.count == failed {
            print("PASS R13 EDIT: 13 Smart Bone lens outputs edited with production commitSmartDial, checked against both controllers.")
            print("PASS R13 REOPEN: 3 editor and 6 controller archives reopened and compared at 49 samples apiece.")
            print("PASS R13 AI: \(total-before) checks; exact Chinese and two simulated transports, chat + advanced, cancel, stale, approval, readback, delete, undo and redo.")
        }
    }
}
#endif
