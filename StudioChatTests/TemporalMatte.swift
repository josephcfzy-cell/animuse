import Foundation

extension StudioChatTests {
    @MainActor static func monoTemporalMatte() async throws {
        let start = total, failed = failures.count
        let goal = TemporalGaussianMatteFixture.request
        let recipe = TemporalGaussianMatteFixture.reference
        let output = ProcessInfo.processInfo.environment["ANIMUSE_TEMPORAL_MATTE_AGENT"].map { URL(fileURLWithPath:$0,isDirectory:true) }
        if let output { try FileManager.default.createDirectory(at:output,withIntermediateDirectories:true) }
        for (label,pinhole) in [("parallel",false),("pinhole",true)] {
            let fixture = try TemporalGaussianMatteFixture.make(pinhole:pinhole)
            let master = fixture.project
            let vm = AppModel(); vm.project = master; vm.currentTime = master.frameClock.seconds(4)
            await vm.sendChat(goal)
            guard let review = vm.pendingStudioReview else { check(false,"mono temporal matte did not stage: " + goal); return }
            check(vm.project == master && !vm.history.canUndo && vm.exportRequests.isEmpty,"camera and layer edit await one common approval")
            vm.finishStudioReview(review,apply:true)
            let edited = vm.project
            check(edited.camera.exposure == recipe && FilmExposure.heldIDs(in:edited) == [fixture.hold] &&
                  edited.camera.multiplane == master.camera.multiplane && edited.markers == master.markers,
                  "saved shutter and local hold leave authored optics and cut marks intact")
            check(vm.history.undoStack.count == 1 && vm.lastStudioReceipt?.tools == ["shutter_set","shutter_set"] &&
                  vm.exportRequests.isEmpty,"one transaction, no unrequested render")
            await vm.sendChat("检查摄影设置")
            if let handoff = vm.pendingStudioHandoff,case .inspection(let receipt) = handoff.kind {
                check(receipt.contains("每个快门子帧重建") && receipt.contains("高斯景深") &&
                      receipt.contains("不代表已渲染"),"human readback states order and render scope")
                vm.finishStudioHandoff(handoff,confirm:false)
            } else { check(false,"no readback handoff") }
            await vm.sendChat("物理景深 焦距50 光圈4 感光面36")
            check(vm.pendingStudioReview == nil && vm.project == edited && vm.history.undoStack.count == 1 &&
                  vm.chatMessages.last?.text.contains("摄影景深") == true,
                  "can't silently substitute photographic defocus into verified legacy shutter")
            let bitmap = FrameDeliveryRecipe(format:.tiff,sequence:true,from:0,through:12,transparent:true)
            let rasterRange = try bitmap.plan(project:edited,playhead:0).range
            check(rasterRange == 0..<13,"saved film effect has real TIFF export plan")
            let movie = try MovieBatchPlan(project:edited,first:0,last:12,scale:1,audio:false)
            check(movie.range == rasterRange && movie.clock == master.frameClock,"saved film effect keeps the MP4 frame clock")
            let svgCompanion = StudioRenderPlan.localPlan("生成批渲染清单 0到12帧 静音 附加svg")?.actions.first
            if let svgCompanion {
                do {
                    _ = try StudioRenderPlan.recipe(svgCompanion,in:edited)
                    check(false,"AI batch handoff admitted a companion that drops the shutter")
                } catch FrameDeliveryProblem.unsupported { check(true,"AI batch manifest defaults to exact compatible output") }
            } else { check(false,"batch companion parser missing") }
            let reopened = try ProjectFile.decode(JSONEncoder().encode(edited))
            check(reopened == edited,"serializing an existing nested matte does not bake it")
            if let output {
                try ProjectPack.save(reopened,audioURL:nil,to:output.appendingPathComponent(label+"-chat.animuse-pack"))
            }

            var agent = AnimationAgent.Stage(project:master,goal:goal,at:vm.currentTime)
            let scene = try StudioToolCall(id:"scene",name:"inspect_project",arguments:["kind":"scene","page":1])
            let initial = agent.read(scene)
            _ = try StudioToolSession.Exchange(call:scene,output:initial)
            check(initial["matte_exposure"] == nil,"Agent cannot claim settings it did not apply")
            var page = 1, pages = 1
            while page <= pages {
                let describe = try StudioToolCall(id:"shutter-\(page)",name:"describe_tool",arguments:["id":"shutter_set","page":page])
                let descriptor = agent.read(describe)
                _ = try StudioToolSession.Exchange(call:describe,output:descriptor)
                pages = min(6,descriptor["pages"] as? Int ?? 1); page += 1
                check(descriptor["ok"] as? Bool == true,"Agent reads the actual tool contract")
            }
            let edits = [#"{"preset":"shutter_set","target":"camera","rotate":360,"from":12,"value":0,"to":23,"x":-0.375,"hint":"triangle"}"#,
                         #"{"preset":"shutter_set","target":"画面外的深度蒙版","shape":"layer","value":0}"#]
            let finish = try StudioToolCall(id:"finish",name:"finish_task",arguments:[
                "outcome":"complete","note":"已核对单眼逐采样裁切、景深与源图层锁定；未执行导出。"])
            let generic = try StudioToolCall(id:"all-layers",name:"inspect_project",arguments:["kind":"layers","page":1])
            let layer = try StudioToolCall(id:"local-hold",name:"inspect_layer_pose",arguments:[
                "target":TemporalGaussianMatteFixture.moving,"time":vm.currentTime])
            let wrongLayer = try StudioToolCall(id:"other-layer",name:"inspect_layer_pose",arguments:[
                "target":"画面内的深度蒙版","time":vm.currentTime])
            func toCall(_ n:Int,_ json:String) throws -> StudioToolCall {
                try StudioToolCall(id:"edit-\(n)",name:"apply_edit",arguments:["action_json":json])
            }
            let local = try toCall(1,edits[1])
            let switched = try toCall(0,edits[0].replacingOccurrences(of:"-0.375",with:"0.375"))
            check(agent.prepare(local) == nil && agent.prepare(switched) == nil && agent.draft == master,
                  "an exact shutter bundle cannot start in reverse order or with a different exposure")
            for (n,json) in edits.enumerated() {
                let call = try toCall(n,json)
                guard let plan = agent.prepare(call) else { check(false,"Agent cannot call shutter tool \(n)"); return }
                let ready = await PreparedPlan.prepareForEditor(plan,project:agent.draft,at:vm.currentTime)
                let receipt = AnimationAgent.Stage.receiving(&agent,prepared:ready,requested:plan)
                _ = try StudioToolSession.Exchange(call:call,output:receipt)
                check(receipt["ok"] as? Bool == true,"Agent's exact action succeeded")
                if n == 0 {
                    check(receipt["verify_with_inspect_project"] is [String:Any],"global exposure receipt specifies scene verification")
                    check(agent.read(generic)["ok"] as? Bool == true && agent.prepare(local) == nil,
                          "unrelated generic inspection cannot verify the previous shutter write")
                } else {
                    let expected = receipt["verify_with_inspect_layer_pose"] as? [String:Any]
                    check(expected?["target"] as? String == TemporalGaussianMatteFixture.moving,
                          "local write receipt supplies the exact affected source")
                }
                let readback = agent.read(scene)
                _ = try StudioToolSession.Exchange(call:scene,output:readback)
                let observed = readback["matte_exposure"] as? [String:Any]
                check(observed?["recipe"] as? String == "sharp_projected_alpha_then_plane_gaussian_per_sample" &&
                      observed?["scope"] as? String == "configured_mono_raster_not_rendered" &&
                      observed?["angle"] as? Double == 360 && observed?["phase"] as? Double == -0.375 &&
                      observed?["mode"] as? String == "global_shutter" && observed?["readout_frames"] as? Double == 0 &&
                      observed?["held_local_layers"] as? Int == n && observed?["sources"] as? Int == 2 &&
                      observed?["samples"] as? Int == 12 && observed?["transmission"] as? String == "triangle" &&
                      observed?["seed"] as? Int == 23,
                      "Agent independently verifies precise stored parameters and pass order")
                if n == 0 {
                    check(agent.read(finish)["ok"] as? Bool == false && agent.sealed() == nil,
                          "verified first edit cannot seal a partially fulfilled request")
                } else {
                    check(agent.read(wrongLayer)["ok"] as? Bool == true &&
                          agent.read(finish)["ok"] as? Bool == false && agent.sealed() == nil,
                          "global scene data and the wrong leaf do not prove a particular layer hold")
                    let exact = agent.read(layer)
                    _ = try StudioToolSession.Exchange(call:layer,output:exact)
                    check(exact["hold_local_shutter"] as? Bool == true && exact["id"] as? String == fixture.hold.uuidString,
                          "exact post-edit local read proves the affected matte")
                }
            }
            check(agent.read(finish)["completed"] as? Bool == true && agent.sealed()?.editedProject == reopened,
                  "production Agent and composer persist the same reviewed edit")
            if let output,let scene = agent.sealed()?.editedProject {
                try ProjectPack.save(scene,audioURL:nil,to:output.appendingPathComponent(label+"-agent.animuse-pack"))
            }
            vm.undo()
            check(vm.project == master && !vm.history.canUndo,"undo restores both optical edits together")
        }
        if failures.count == failed { print("PASS mono temporal mattes: \(total-start) exact chat, Agent, export-plan and undo checks.") }
    }
}

extension StudioChatTests {
    @MainActor static func stereoTemporalMatte() async throws {
        let start = total, failed = failures.count
        let goal = "景深强度设为24；" + StereoTemporalMatteFixture.request
        let recipes = [#"{"preset":"multiplane","shape":"aperture","value":24}"#,
                       StereoTemporalMatteFixture.cameraJSON,StereoTemporalMatteFixture.shutterJSON,
                       StereoTemporalMatteFixture.holdJSON]
        let output = ProcessInfo.processInfo.environment["ANIMUSE_STEREO_MATTE_AGENT"]
            .map { URL(fileURLWithPath:$0,isDirectory:true) }
        if let output { try FileManager.default.createDirectory(at:output,withIntermediateDirectories:true) }
        for (label,pin,oblique) in [("parallel",false,false),("pinhole",true,false),("oblique",true,true)] {
            var (source,hold) = try StereoTemporalMatteFixture.make(pinhole:pin,oblique:oblique)
            source.camera.multiplane?.aperture = 0
            let vm = AppModel(); vm.project = source; vm.currentTime = source.frameClock.seconds(4)
            await vm.sendChat(goal)
            guard let review = vm.pendingStudioReview else { check(false,"no four-way optical draft"); return }
            let optical = review.proposed.camera
            check(vm.project == source && vm.history.undoStack.isEmpty &&
                  optical.multiplane?.aperture == 24 && optical.multiplane?.stereo?.baselineMM == 380 &&
                  optical.exposure == TemporalGaussianMatteFixture.reference && FilmExposure.heldIDs(in:review.proposed) == [hold],
                  "actual local composer review carries lens, independent eyes, exposure and local matte-source hold")
            vm.finishStudioReview(review,apply:true)
            let saved = try ProjectFile.decode(JSONEncoder().encode(vm.project))
            check(saved == vm.project && vm.history.undoStack.count == 1 && vm.exportRequests.isEmpty &&
                  vm.lastStudioReceipt?.tools == ["multiplane","stereo_set","shutter_set","shutter_set"],
                  "one authored optical transaction does not start delivery")
            let left = try saved.stereoView(.left),right = try saved.stereoView(.right)
            check(left.camera.multiplane?.stereo?.offsetM == -0.19 &&
                  right.camera.multiplane?.stereo?.offsetM == 0.19 &&
                  left.camera.exposure == saved.camera.exposure && right.camera.exposure == saved.camera.exposure,
                  "the saved optical recipe supplies separate, valid timed eye snapshots")
            await vm.sendChat("检查立体相机")
            if let handoff = vm.pendingStudioHandoff,case .inspection(let detail) = handoff.kind {
                check(detail.contains("双眼分别计算曝光") && detail.contains("每个快门子帧重建"),
                      "human optical readout reports the real per-eye recipe")
                vm.finishStudioHandoff(handoff,confirm:false)
            } else { check(false,"missing native stereo receipt") }
            if let output { try ProjectPack.save(saved,audioURL:nil,to:output.appendingPathComponent(label+"-chat.animuse-pack")) }

            var stage = AnimationAgent.Stage(project:source,goal:goal,at:vm.currentTime)
            func call(_ name:String,_ args:[String:Any]) throws -> StudioToolCall {
                try StudioToolCall(id:name,name:name,arguments:args)
            }
            let scene = try call("inspect_project",["kind":"scene","page":1])
            let wrong = try call("inspect_project",["kind":"bones","page":1])
            let done = try call("finish_task",["outcome":"complete","note":"已核对镜头、双眼曝光和源图层时钟。未导出。"])
            _ = stage.read(scene)
            for tool in ["multiplane","stereo_set","shutter_set"] {
                var page = 1, pages = 1
                while page <= pages {
                    let c = try call("describe_tool",["id":tool,"page":page])
                    let r = stage.read(c)
                    _ = try StudioToolSession.Exchange(call:c,output:r)
                    check(r["ok"] as? Bool == true,"camera tool describe \(tool) \(page)")
                    pages = min(7,r["pages"] as? Int ?? 1); page += 1
                }
            }
            for (i,json) in recipes.enumerated() {
                let edit = try call("apply_edit",["action_json":json])
                if i == 1 {
                    let bad = try call("apply_edit",["action_json":json.replacingOccurrences(of:"380",with:"64")])
                    check(stage.prepare(bad) == nil,"Agent cannot change the expressly requested baseline")
                }
                guard let request = stage.prepare(edit) else { check(false,"exact optical sequence step \(i) rejected"); return }
                let result = await PreparedPlan.prepareForEditor(request,project:stage.draft,at:vm.currentTime)
                let receipt = AnimationAgent.Stage.receiving(&stage,prepared:result,requested:request)
                _ = try StudioToolSession.Exchange(call:edit,output:receipt)
                check(receipt["ok"] as? Bool == true,"native applied optics beat \(i)")
                _ = stage.read(wrong)
                check(stage.read(done)["ok"] as? Bool == false && stage.sealed() == nil,
                      "a generic reading cannot authorize an edit or claim completed exact sequence")
                if i < 3 {
                    let next = try call("apply_edit",["action_json":recipes[i+1]])
                    check(stage.prepare(next) == nil,"verify the current camera beat before applying the next")
                    let read = stage.read(scene)
                    _ = try StudioToolSession.Exchange(call:scene,output:read)
                    check(read["ok"] as? Bool == true && stage.checkedAfterEdit,"required exact camera read after beat \(i)")
                } else {
                    _ = stage.read(scene)
                    check(stage.read(done)["ok"] as? Bool == false,"scene alone cannot verify local shutter hold")
                    let local = try call("inspect_layer_pose",["target":TemporalGaussianMatteFixture.moving,"time":vm.currentTime])
                    check(stage.read(local)["hold_local_shutter"] as? Bool == true,"exact source hold verified")
                }
            }
            let state = stage.read(scene)
            let stereo = state["stereo"] as? [String:Any], exposure = state["matte_exposure"] as? [String:Any]
            check(stereo?["temporal_sampling"] as? String == "independent_eyes_before_delivery_layout" &&
                  exposure?["eye_mode"] as? String == "independent_left_right" &&
                  exposure?["scope"] as? String == "configured_per_eye_raster_not_rendered" &&
                  exposure?["held_local_layers"] as? Int == 1,"Agent readback distinguishes output recipe from already rendered pixels")
            let mask = try call("inspect_mask_stack",["target":"曝光接收层 1","time":vm.currentTime,"page":1])
            let dag = stage.read(mask)
            check(dag["per_eye_projection"] as? Bool == true && dag["per_sample_projection"] as? Bool == true &&
                  dag["gaussian_after_clip"] as? Bool == true,"Agent exposure and matte readbacks agree")

            // If an invalid attempt happened immediately before finishing,
            // it remains unsealable until the requested step is fixed. The
            // failure tests above occur before a following valid edit.
            check(stage.read(done)["completed"] as? Bool == true && stage.sealed()?.editedProject == saved,
                  "Agent and native composer share the same verified saved project")
            if let output,let edited = stage.sealed()?.editedProject {
                try ProjectPack.save(edited,audioURL:nil,to:output.appendingPathComponent(label+"-agent.animuse-pack"))
            }
            vm.undo()
            check(vm.project == source && !vm.history.canUndo,"one undo restores both optics and all drawing")
        }
        if failures.count == failed { print("PASS stereo temporal mattes: \(total-start) exact composer, Agent, recipe, save/reopen, adjacent-state receipts and undo checks.") }
    }
}
