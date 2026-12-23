import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

extension StudioChatTests {
    static let createShot = ##"""
    {"title":"华灯","actions":[
      {"preset":"vector_brush","target":"粉尘","hint":"new","shape":"chalk","size":24,"color":"#FF963D","scaleX":0.8,"to":44,"text":"90,120,0.33 160,95,0.8"},
      {"preset":"curver_key","target":"叠色","from":0,"shape":"compress","x":0,"y":0,"moveX":100,"moveY":0,"text":"0,0,1 40,30,1.4 70,0,1","start":1},
      {"preset":"patch_create","target":"肘缝","switchTo":"窗","text":"手","x":0,"y":0,"size":18,"hint":"source"},
      {"preset":"local_pin","target":"衣角","switchTo":"线稿","x":10,"y":10,"size":75},
      {"preset":"local_pin_move","target":"衣角","x":10,"y":10},
      {"preset":"local_chain","target":"尾部","text":"30,40 70,42 95,50 125,80"},
      {"preset":"shutter_set","target":"camera","rotate":180,"from":8,"value":0.15,"to":23,"x":-0.25},
      {"preset":"stereo_set","target":"camera","from":64,"to":10,"shape":"sideBySide","hint":"swap"}
    ]}
    """##
    static let reviseShot = ##"""
    {"title":"复调","actions":[
      {"preset":"patch_adjust","target":"肘缝","x":2,"y":-4,"size":20,"color":"#FDA670"},
      {"preset":"local_pin_move","target":"衣角","x":45,"y":23,"start":1},
      {"preset":"curver_key","target":"叠色","from":0,"shape":"compress","x":0,"y":0,"moveX":100,"moveY":0,"text":"0,0,1 45,-25,0.8 90,0,1","start":2},
      {"preset":"curver_dial","target":"叠色","from":0,"shape":"set","switchTo":"手","rotate":60,"text":"0,0,1 0,-20,1.5 0,0,1","ease":"linear"},
      {"preset":"ik_chain","target":"尾部·3","value":3},
      {"preset":"ik_key","target":"尾部·3","shape":"both","x":144,"y":88,"value":1,"start":1.5},
      {"preset":"stereo_set","target":"camera","from":75,"to":14,"shape":"anaglyph","hint":"normal"}
    ]}
    """##
    static let removeShot = #"""
    {"actions":[
      {"preset":"curver_remove","target":"叠色","from":0,"shape":"key","start":2},
      {"preset":"patch_remove","target":"肘缝"},
      {"preset":"stereo_clear","target":"camera"}
    ]}
    """#
    static let removeRequest = "第2秒删除曲线变形键 叠色 0；删除关节补片 肘缝；关闭立体相机"

    static func directorReply(_ request: URLRequest) -> String {
        let path = request.url?.path ?? ""
        if path.contains("/director-axis/") { return #"[{"preset":"curver_axis","target":"叠色","from":0,"start":1,"shape":"set","text":"0,0,1 50,-12,1.6 100,0,1","ease":"linear"}]"# }
        if path.contains("/director-share/") { return #"[{"preset":"curver_link","target":"叠色","from":0,"shape":"share","switchTo":"线稿"}]"# }
        if path.contains("/director-rig-group/") { return #"[{"preset":"rig_group_edit","target":"主角","shape":"add","switchTo":"背面"}]"# }
        if path.contains("/director-comp-update/") { return #"[{"preset":"comp_update","target":"验收夜景"}]"# }
        if path.contains("/director-create/") { return createShot }
        if path.contains("/director-remove/") { return removeShot }
        if path.contains("/director-follow/") {
            // Verify this is a *follow-up*: a planner with stale context gets
            // no edit. Inspect transmitted JSON, not local helper output.
            var body = fixtureUploadBody(request) ?? Data()
            if body.isEmpty, let stream = request.httpBodyStream {
                stream.open(); defer { stream.close() }
                var chunk = [UInt8](repeating:0,count:4096)
                while body.count < 300_000 {
                    let n = stream.read(&chunk,maxLength:chunk.count)
                    if n <= 0 { break }
                    body.append(contentsOf:chunk.prefix(n))
                }
            }
            let raw = String(decoding:body,as:UTF8.self)
            guard raw.contains("shutter_set: rotate=180.0"), raw.contains("stereo_set: from=64.0"),
                  raw.contains("肘缝"), raw.contains("曲线变形 叠色"), raw.contains("针骨 衣角"),
                  !raw.contains("DO_NOT_SHARE.wav"), !raw.contains("iVBOR") else {
                return #"{"actions":[],"reply":"missing confirmed edit state"}"#
            }
            return reviseShot
        }
        if path.contains("/director-detach/") { return #"[{"preset":"media_detach","target":"1"}]"# }
        return #"[{"preset":"studio_tool","shape":"media"}]"#
    }

    static func pinContracts() throws -> Project {
        var base = Project(name:"Pin center")
        base.duration = 2
        let bounds = Rect(minX:20,minY:20,maxX:180,maxY:180)
        let art = VectorArt(shapes:[VectorShape(fillHex:"#FFFFFF",commands:Shapes.rect(bounds))])
        base.layers = [Layer(name:"Art",kind:.vector,art:art,bounds:bounds)]
        let id = "local_pin"
        let metadata = try JSONSerialization.jsonObject(with:Data(StudioToolScope.detail(id,in:base).utf8)) as? [String:Any]
        let overrides = metadata?["requiredNumbersByShape"] as? [String:[String]]
        check(StudioSuite.edits.filter { $0 == id }.count == 1 &&
              StudioSuite.instructions.components(separatedBy:"- local_pin:").count == 2,
              "one pin registration and one discoverable contract")
        check(metadata?["requiredNumbers"] as? [String] == ["x","y","size"] &&
              overrides == ["create":["x","y","value"],"center":["x","y","value"],"move":["x","y"],"radius":["value"]],
              "pin metadata distinguishes legacy and owner-first wire fields")
        let legacy = #"{"preset":"local_pin","target":"Pin","switchTo":"Art","x":20,"y":20,"size":120}"#
        let create = #"{"preset":"local_pin","target":"Art","shape":"create","switchTo":"Pin","x":20,"y":20,"value":120,"hint":"overlay"}"#
        let move = #"{"preset":"local_pin","target":"Art","shape":"move","switchTo":"Pin","x":40,"y":50,"start":1}"#
        let resize = #"{"preset":"local_pin","target":"Art","shape":"radius","switchTo":"Pin","value":90}"#
        let center = #"{"preset":"local_pin","target":"Art","shape":"center","switchTo":"Pin","x":180,"y":20,"value":100}"#
        func run(_ actions:[String], in project:Project) throws -> PreparedPlan {
            let plan = try PlanParser.parse("[" + actions.joined(separator:",") + "]")
            return PreparedPlan.baked(plan, project: project, at: 0)
        }
        // Exercise the Agent's own contract read, strict action decoder,
        // receipt checks and final inspection without a network provider.
        var agent = AnimationAgent.Stage(project:base,goal:"在 Art 上创建并移动 Pin，调整半径与中心",at:0)
        let inspect = try StudioToolCall(id:"scene",name:"inspect_project",arguments:["kind":"scene","page":1])
        let describe = try StudioToolCall(id:"pin",name:"describe_tool",arguments:["id":id,"page":1])
        _ = agent.read(inspect)
        let description = agent.read(describe)
        _ = try StudioToolSession.Exchange(call:describe,output:description)
        check(description["required_numbers_by_shape"] as? [String:[String]] == overrides &&
              agent.discovered.contains(id), "Agent sees complete pin schema in its transport budget")
        for (index,action) in [create,move,resize,center].enumerated() {
            let call = try StudioToolCall(id:"edit\(index)",name:"apply_edit",arguments:["action_json":action])
            guard let plan = agent.prepare(call) else { check(false,"pin Agent decode \(index)"); break }
            let step = PreparedPlan.baked(plan, project: agent.draft, at: 0)
            check(AnimationAgent.Stage.receiving(&agent,prepared:step,requested:plan)["ok"] as? Bool == true, "pin Agent receipt \(index)")
        }
        check(agent.sealed() == nil && agent.original == base, "Agent cannot commit without its closing check")
        _ = agent.read(inspect)
        _ = agent.read(try StudioToolCall(id:"done",name:"finish_task",arguments:["outcome":"complete","note":"done"]))
        let output = agent.sealed()
        check(output?.report.items.count == 4 && output?.editedProject?.bones.first?.head == Vec2(180,20) &&
              output?.editedProject?.bones.first?.localPinRadius == 100, "pin Agent seals verified native edits")
        let old = try run([legacy],in:base).editedProject
        check(old?.bones.contains { $0.name == "Pin" && $0.localPinRadius == 120 } == true &&
              old?.layers.first?.pinOverlayCount == nil, "legacy pin still creates classic weighted art")
        let tx = try run([create,move,resize],in:base)
        guard let positioned = tx.editedProject, let pin = positioned.bones.first(where:{ $0.name == "Pin" }) else {
            check(false,"pin creation and timed move: " + (tx.failure ?? "missing pin")); return base
        }
        check(positioned.layers[0].overlayPins == [pin.id] && pin.localPinRadius == 90 &&
              Pose(project:positioned,time:1).boneHead(pin) == Vec2(40,50), "overlay owner + world move + radius")
        let byID = center.replacingOccurrences(of:"\"Pin\"",with:"\"" + pin.id.uuidString + "\"")
        let centerPlan = try run([byID],in:positioned)
        let review = StudioReview(centerPlan,original:positioned,epoch:UUID(),revision:0,
                                  request:"重设针骨中心",at:0,inChat:true,wasPlaying:false)
        check(review?.summary.first?.hasPrefix("重设针骨中心") == true &&
              review?.summary.first?.contains("保留位移键") == true, "review identifies recentering, not creation")
        guard let shifted = centerPlan.editedProject, let result = shifted.bone(pin.id) else {
            check(false,"owner-first center by UUID"); return positioned
        }
        check(result.head == Vec2(180,20) && result.anim == pin.anim && result.localPinRadius == 100 &&
              Pose(project:shifted,time:1).boneHead(result) == Vec2(200,50), "center keeps displacement keys and shifts trajectory")
        check(try ProjectFile.decode(JSONEncoder().encode(shifted)) == shifted, "pin center reopens")
        var other = positioned
        other.layers.append(Layer(name:"Other",kind:.vector,art:art,bounds:bounds))
        for bad in [move,resize,center] {
            let crossOwner = bad.replacingOccurrences(of:"\"Art\"",with:"\"Other\"")
            let rejected = try run([resize.replacingOccurrences(of:":90",with:":100"),crossOwner],in:other)
            check(rejected.editedProject == nil && rejected.failure != nil && rejected.effects.isEmpty, "wrong owner rolls back pin edit")
        }
        for invalid in [legacy.replacingOccurrences(of:"\"size\"",with:"\"value\""),
                        create.replacingOccurrences(of:"\"value\"",with:"\"size\""),
                        center.replacingOccurrences(of:",\"x\":180",with:""),
                        resize.replacingOccurrences(of:",\"value\":90",with:""),
                        move.replacingOccurrences(of:",\"y\":50",with:"")] {
            check((try? JSONDecoder().decode(ActionSpec.self,from:Data(invalid.utf8))) == nil, "reject missing required pin fields")
        }
        for bad in [center.replacingOccurrences(of:":180",with:":-9999"),
                    center.replacingOccurrences(of:":100",with:":100,\"start\":1"),
                    center.replacingOccurrences(of:":100",with:":100,\"size\":90"),
                    center.replacingOccurrences(of:":100",with:":100,\"hint\":\"remove\"")] {
            check((try? run([bad],in:positioned).editedProject) == nil, "reject invalid/reversed pin edit")
        }
        var full = positioned
        for i in 1..<512 { full.bones.append(Bone(name:"Aux\(i)",head:Vec2(20,20),length:10)) }
        let updated = try run([center],in:full).editedProject
        check(updated?.bone(pin.id)?.head == Vec2(180,20) && updated?.bones.count == 512,
              "capacity must not prevent editing a pin already on the layer")
        let extra = create.replacingOccurrences(of:"\"Pin\"",with:"\"New\"")
        check(try run([extra],in:full).editedProject == nil, "capacity still prevents a new pin")
        return positioned
    }

    static func angleGroupFixture() throws -> Project {
        var p = Project(name:"Private-angle-fixture")
        p.duration = 720; p.fps = 24; p.canvasWidth = 320; p.canvasHeight = 180
        let names = ["正面","侧面","候补","背面","眼睛开","眼睛闭"]
        for (i,name) in names.enumerated() {
            let parent:UUID? = i >= 4 ? p.bones[0].id : nil
            var bone = Bone(name:name,parentID:parent,head:Vec2(100,72),length:26)
            bone.anim.rotation.setKey(time:0,value:Double(i))
            bone.anim.rotation.setKey(time:1,value:Double(i+18))
            p.bones.append(bone)
            let nodes = [Vec2(100,72),Vec2(120,72),Vec2(112,94)]
            let art = VectorArt(shapes:[VectorShape(fillHex:"#55AB14",commands:Shapes.polygon(nodes))])
            var layer = Layer(name:"Private-drawing-\(i)",kind:.vector,order:i,art:art,pivot:art.bounds.center,bounds:art.bounds)
            layer.boundBoneIDs = [bone.id]; layer.bindingMode = .rigid
            p.layers.append(layer)
        }
        let roots = p.bones.map(\.id)
        let main = try p.addRigSet(name:"主角",roots:Array(roots[0...2]))
        let nested = try p.addRigSet(name:"表情",roots:Array(roots[4...5]))
        try p.switchRig(id:main,rootID:roots[1],at:1)
        try p.switchRig(id:main,rootID:roots[0],at:60)
        try p.switchRig(id:main,rootID:roots[1],at:710)
        try p.switchRig(id:nested,rootID:roots[5],at:0.5)
        p.markers = [Marker(time:2,name:"Private-angle-note")]
        try ProjectFile.validate(p)
        return p
    }

    static func directorAngleEdit(_ endpoint:CloudPlanner,wire:String) async throws -> Set<String> {
        let source = try angleGroupFixture(), original = source.rigSetList[0]
        var driven = source
        var rotation = BoneAnimation()
        rotation.rotation.setKey(time:0,value:45)
        let clip = ActionClip(name:"表演",duration:1,bones:[source.bones[0].id:rotation],layers:[:])
        try driven.storeAction(clip)
        try driven.linkAction(clipID:clip.id,name:"动作",start:0.5,duration:1)
        let copyPlan = try PlanParser.parse(#"[{"preset":"rig_duplicate","target":"正面","switchTo":"新造型","text":"主角"}]"#)
        let blocked = PreparedPlan.baked(copyPlan, project: driven, at: 0.5)
        check(blocked.failure?.contains("动作引用") == true && blocked.editedProject == nil && blocked.effects.isEmpty,
              "AI cannot create a replacement angle losing the live Action at its cut")
        let prompt = StudioRigGroupEdit.example
        let model = try await endpoint.plan(prompt:prompt,context:PlannerContext(project:source))
        let local = try await builtin(prompt,source)
        let prepared = await PreparedPlan.prepareForEditor(model,project:source,at:0)
        let epoch = UUID()
        var history = History()
        guard let action = StudioRigGroupEdit.command(prompt), model.actions == [action], local.actions == [action],
              let review = StudioReview(prepared,original:source,epoch:epoch,revision:1,request:prompt,at:0,inChat:true,wasPlaying:false),
              let accepted = review.accept(current:source,time:0,epoch:epoch,revision:1,history:&history),
              let receipt = StudioReceipt(review,result:accepted,revision:2) else {
            check(false,wire+" missing angle-group review: "+(prepared.failure ?? model.reply)); return []
        }
        var expected = source
        expected.rigSets?[0].rootIDs.append(source.bones[3].id)
        let reopened = try ProjectFile.decode(JSONEncoder().encode(accepted))
        let verified = receipt.tools == [StudioRigGroupEdit.id] && prepared.effects.isEmpty &&
            accepted == expected && reopened == expected && accepted.rigSetList[0].switches == original.switches &&
            history.undo(current:accepted,time:0)?.0 == source && !history.canUndo
        check(verified,wire+" one reviewed existing angle addition, including original switches, nested set, reopen and undo")
        return verified ? Set(receipt.tools) : []
    }

    static func director(session: URLSession) async throws {
        let positioned = try pinContracts()
        let shifted = try await edited("重设针骨中心 Pin 源 Art 位置180,20 半径100", positioned)
        check(shifted.bones.first?.head == Vec2(180,20) && shifted.bones.first?.anim == positioned.bones.first?.anim,
              "Chinese pin-center command preserves motion")
        let blank = SampleProject.blank()
        let base = suiteStage()
        var proven = Set<String>()
        let manifest = StudioInventory.manifest(blank)
        let parsed = try JSONSerialization.jsonObject(with:Data(manifest.utf8)) as? [String:Any]
        let ids = (parsed?["directorContracts"] as? [[String:Any]])?.compactMap { $0["id"] as? String } ?? []
        check(ids == StudioRegistry.operations.map(\.rawValue) && manifest.contains("needs_pin") && manifest.contains("needs_patch") && manifest.contains("needs_link"), "live tool catalog and concrete blockers")
        let reviewed = parsed?["reviewBeforeCommit"] as? [String] ?? []
        check(reviewed == StudioWork.presets.sorted() && !reviewed.contains("studio_tool") && !reviewed.contains("export"), "gated handoffs never counted as real edits")
        for wire in [CloudProvider.openAI,.anthropic] {
            func model(_ type: String) -> CloudPlanner {
                CloudPlanner(baseURL:"https://example.invalid/director-\(type)/v1",apiKey:"fixture",model:"unit",provider:wire,session:session)
            }
            let prompt = "先给叠色做压缩变形和粉彩尘埃，为线稿加衣角针骨，画尾部骨链、用手控制窗上的肘缝并跟随源填充。快门与双眼设置留在工程。"
            let plan = try await model("create").plan(prompt:prompt,context:PlannerContext(project:base))
            let stage = await PreparedPlan.prepareForEditor(plan,project:base,at:0)
            var history = History()
            let epoch = UUID()
            guard let review = StudioReview(stage,original:base,epoch:epoch,revision:10,request:prompt,at:0,inChat:true,wasPlaying:false),
                  review.summary.count == 8, !history.canUndo,
                  let first = review.accept(current:base,time:0,epoch:epoch,revision:10,history:&history) else {
                check(false,"\(wire) director create: \(plan.reply) \(stage.report.items.map(\.status))"); continue
            }
            check(first.camera.exposure == FilmExposure(angle:180,samples:8,grain:0.15,seed:23,phase:-0.25) &&
                  first.camera.multiplane?.stereo?.layout == .sideBySide && first.camera.multiplane?.stereo?.swapEyes == true, "\(wire) camera state committed")
            let cloth = StudioActions.exactLayer("线稿",in:first), pin = StudioActions.exactBone("衣角",in:first)
            check(cloth?.boundBoneIDs.count == 2 && cloth?.weightOverrides?.isEmpty == false && pin?.anim.x.keys.count == 1 &&
                  StudioActions.exactBone("尾部·3",in:first)?.parentID == StudioActions.exactBone("尾部·2",in:first)?.id, "\(wire) actual skin weights, bone parent, pin key")
            check(StudioActions.exactLayer("粉尘",in:first)?.art?.isEmpty == false &&
                  StudioActions.exactLayer("叠色",in:first)?.curvers?.first?.keys.last?.widths == [1,1.4,1] &&
                  StudioActions.exactLayer("肘缝",in:first)?.maskLayerID == StudioActions.exactLayer("窗",in:first)?.id, "\(wire) art, deform and source mask")
            check(StudioActions.exactLayer("肘缝",in:first)?.jointPatch?.liveFill == true &&
                  review.summary.contains(where:{ $0.contains("实时取源填充") }), "\(wire) source paint proposed and committed")
            let previewReceipt = StudioReceipt(review,result:base,revision:10)
            let committed = StudioReceipt(review,result:first,revision:11)
            check(previewReceipt == nil && committed?.tools == plan.actions.map(\.preset) && committed?.deltaBones == 5 &&
                  committed?.deltaLayers == 2 && committed?.matches(epoch,11) == true && committed?.matches(epoch,12) == false,
                  "\(wire) revision-bound committed receipt not user text")
            proven.formUnion(plan.actions.map(\.preset))
            let axis = "第1秒曲线原轴 叠色 0 线性 轴点0,0,1 50,-12,1.6 100,0,1"
            let axisProposal = try await model("axis").plan(prompt:axis,context:PlannerContext(project:first))
            let axisTx = PreparedPlan.baked(axisProposal, project: first, at: 0)
            var axisHistory = History()
            if let proposal = StudioReview(axisTx,original:first,epoch:epoch,revision:11,request:axis,at:0,inChat:true,wasPlaying:false),
               let edited = proposal.accept(current:first,time:0,epoch:epoch,revision:11,history:&axisHistory),
               let track = StudioActions.exactLayer("叠色",in:edited)?.curvers?.first,track.axisKeys?.count == 2 {
                check(track.sourceAxis(at:0.5)?.points[1] == Vec2(50,-6) &&
                      axisHistory.undo(current:edited,time:0)?.0 == first,"\(wire) curver_axis separate clock and undo")
                proven.formUnion(axisProposal.actions.map(\.preset))
            } else { check(false,"\(wire) curver_axis not committed \(axisProposal.reply) \(axisTx.report.items.map(\.status))") }
            let wrongAxis = try await model("axis").plan(prompt:axis.replacingOccurrences(of:"1.6",with:"1.3"),context:PlannerContext(project:first))
            check(wrongAxis.actions.isEmpty,"\(wire) rejects a substituted tangent gain")
            let sharing = "共享曲线 叠色 0 到 线稿"
            let linkedPlan = try await model("share").plan(prompt:sharing,context:PlannerContext(project:first))
            let linkedTx = PreparedPlan.baked(linkedPlan, project: first, at: 0)
            var independent = History()
            if let proposal = StudioReview(linkedTx,original:first,epoch:epoch,revision:11,request:sharing,at:0,inChat:true,wasPlaying:false),
               let edited = proposal.accept(current:first,time:0,epoch:epoch,revision:11,history:&independent),
               let track = StudioActions.exactLayer("叠色",in:edited)?.curvers?.first,
               let id = track.sharedID, StudioActions.exactLayer("线稿",in:edited)?.curvers?.last == track {
                check(edited.sharedCurverSlots(id).count == 2 && proposal.summary.joined().contains("共享 2 层") &&
                      independent.undo(current:edited,time:0)?.0 == first,"\(wire) curver_link two layers and one undo")
                proven.formUnion(linkedPlan.actions.map(\.preset))
            } else { check(false,"\(wire) curver_link not committed \(linkedPlan.reply) \(linkedTx.report.items.map(\.status))") }
            let different = try await model("share").plan(prompt:"共享曲线 叠色 0 到 窗",context:PlannerContext(project:first))
            check(different.actions.isEmpty,"\(wire) inferred switchTo cannot link the wrong layer")
            let follow = "用现有衣角针骨、补片、曲线和新链继续动画；给叠色曲线加手驱动的角度60°拨杆；把立体改为红青。"
            let stale = try await model("follow").plan(prompt:follow,context:PlannerContext(project:base))
            check(stale.actions.isEmpty && stale.reply == "missing confirmed edit state", "\(wire) fixture refuses stale context")
            let newPlan = try await model("follow").plan(prompt:follow,context:PlannerContext(project:first))
            let tx = PreparedPlan.baked(newPlan, project: first, at: 0)
            guard let secondView = StudioReview(tx,original:first,epoch:epoch,revision:11,request:follow,at:0,inChat:true,wasPlaying:false),
                  let second = secondView.accept(current:first,time:0,epoch:epoch,revision:11,history:&history) else {
                check(false,"\(wire) director follow-up: \(newPlan.reply) \(tx.report.items.map(\.status))"); continue
            }
            proven.formUnion(newPlan.actions.map(\.preset))
            let moved = StudioActions.exactBone("衣角",in:second), patch = StudioActions.exactLayer("肘缝",in:second)
            check(moved?.anim.x.keys.map(\.value) == [0,35] && moved?.anim.y.keys.map(\.value) == [0,13] &&
                  patch?.jointPatch?.radius == 20 && patch?.jointPatch?.liveFill == nil && patch?.jointPatch?.offset == Vec2(2,-4) &&
                  StudioActions.exactBone("尾部·3",in:second)?.ikChain?.count == 3, "\(wire) true follow-up changes previous rig and patch")
            check(StudioActions.exactLayer("叠色",in:second)?.curvers?.first?.keys.map(\.time) == [0,1,2] &&
                  second.camera.multiplane?.stereo?.layout == .anaglyph && second.camera.multiplane?.stereo?.baselineMM == 75, "\(wire) follow-up keys and stereo")
            let dial = StudioActions.exactLayer("叠色",in:second)?.curvers?.first?.dials?.first
            check(dial?.driver == StudioActions.exactBone("手",in:second)?.id &&
                  dial?.stops.first?.offsets[1] == Vec2(0,-20) && dial?.stops.first?.factors == [1,1.5,1] &&
                  dial?.stops.first?.easing == .linear, "\(wire) R11 signed control + width from model JSON")
            let restored = try ProjectFile.decode(JSONEncoder().encode(second))
            check(restored == second && history.undoStack.count == 2, "\(wire) full document round-trip")
            let erase = try await model("remove").plan(prompt:removeRequest,context:PlannerContext(project:restored))
            let cut = PreparedPlan.baked(erase, project: restored, at: 0)
            guard let thirdView = StudioReview(cut,original:restored,epoch:epoch,revision:12,request:removeRequest,at:0,inChat:true,wasPlaying:false),
                  let third = thirdView.accept(current:restored,time:0,epoch:epoch,revision:12,history:&history) else {
                check(false,"\(wire) targeted remove: \(erase.reply) \(cut.report.items.map(\.status))"); continue
            }
            proven.formUnion(erase.actions.map(\.preset))
            check(StudioActions.exactLayer("叠色",in:third)?.curvers?.first?.keys.map(\.time) == [0,1] &&
                  StudioActions.exactLayer("肘缝",in:third) == nil && StudioActions.exactLayer("窗",in:third) == StudioActions.exactLayer("窗",in:base) &&
                  third.camera.multiplane?.stereo == nil && third.camera.exposure != nil, "\(wire) remove only requested key, cap and stereo")
            check(history.undo(current:third,time:0)?.0 == second && history.undo(current:second,time:0)?.0 == first &&
                  history.undo(current:first,time:0)?.0 == base && !history.canUndo, "\(wire) three reviewed commits, exactly three document undos")
            let badRequest = try await model("remove").plan(prompt:"删除关节补片 其他",context:PlannerContext(project:restored))
            check(badRequest.actions.isEmpty, "\(wire) invented destruction blocked")
            var sound = SampleProject.blank()
            sound.audio = AudioTrack(fileName:"DO_NOT_SHARE.wav",displayName:"PRIVATE",duration:1)
            let stamp = PortableMedia.fingerprint(Data([1,2,3]))
            sound.audio?.externalMedia = stamp
            let mediaContext = PlannerContext(project:sound)
            let safe = CloudPlanner.systemPrompt(context:mediaContext)
            check(!safe.contains("DO_NOT_SHARE") && !safe.contains("PRIVATE") && !safe.contains(stamp.sha256) &&
                  safe.contains("media_detach linked slots: 1"), "\(wire) only anonymous linked slots on wire")
            let media = try await model("detach").plan(prompt:"解除媒体关联 1",context:mediaContext)
            let mediaTx = PreparedPlan.baked(media, project: sound, at: 0)
            if let mediaReview = StudioReview(mediaTx,original:sound,epoch:epoch,revision:13,request:"解除媒体关联 1",at:0,inChat:true,wasPlaying:false),
               let unlinked = mediaReview.accept(current:sound,time:0,epoch:epoch,revision:13,history:&history) {
                check(unlinked.audio?.fileName == "DO_NOT_SHARE.wav" && unlinked.audio?.externalMedia == nil && history.undo(current:unlinked,time:0)?.0 == sound, "\(wire) reversible detach, no file I/O")
                proven.formUnion(media.actions.map(\.preset))
            } else { check(false,"\(wire) missing detach review \(media.reply) \(mediaTx.failure ?? "")") }
            proven.formUnion(try await directorAngleEdit(model("rig-group"),wire:"\(wire)"))
            // Capture a real preset, then deliberately change one eye after
            // saving it. Only a reviewed native replacement can prove this ID.
            var compSource = base
            let compID = try compSource.addLayerComp(name:"验收夜景")
            let compLayerID = compSource.layers[0].id
            compSource.layers[0].visible.toggle()
            let compCommand = "更新图层组合 《验收夜景》 用当前显隐"
            let compPlan = try await model("comp-update").plan(prompt:compCommand,context:PlannerContext(project:compSource))
            let compDraft = await PreparedPlan.prepareForEditor(compPlan,project:compSource,at:0)
            var compHistory = History()
            if let compReview = StudioReview(compDraft,original:compSource,epoch:epoch,revision:14,request:compCommand,at:0,inChat:true,wasPlaying:false),
               let revised = compReview.accept(current:compSource,time:0,epoch:epoch,revision:14,history:&compHistory),
               let stored = revised.layerCompList.first(where:{ $0.id == compID }),
               let receipt = StudioReceipt(compReview,result:revised,revision:15),
               receipt.tools == [StudioLayerCompUpdate.id] {
                let reopened = try ProjectFile.decode(JSONEncoder().encode(revised))
                let rendered = try reopened.layerCompSnapshot(id:compID)
                let verified = stored.visibility[compLayerID] == compSource.layer(compLayerID)?.visible &&
                    stored.visibility[compLayerID] != compSource.layerCompList[0].visibility[compLayerID] &&
                    compDraft.effects.isEmpty && reopened == revised && rendered.layers == compSource.layers &&
                    revised.layers == compSource.layers && compHistory.undo(current:revised,time:0)?.0 == compSource
                check(verified,"\(wire) comp_update commits and reads back exact saved eyes with one undo")
                if verified { proven.formUnion(receipt.tools) }
            } else { check(false,"\(wire) comp_update not committed \(compPlan.reply) \(compDraft.report.items.map(\.status))") }
            let foreign = try await model("detach").plan(prompt:"解除媒体关联 11",context:mediaContext)
            check(foreign.actions.isEmpty, "\(wire) model cannot substitute source slot")
            let fakeTool = try await model("fake").plan(prompt:"挥手",context:mediaContext)
            check(fakeTool.actions.isEmpty, "\(wire) cannot invent media picker")
            let faster = try PlanParser.parse(#"[{"preset":"retime","from":0,"to":3,"value":2}]"#)
            if var q = PreparedPlan.baked(faster, project: restored, at: 0).editedProject {
                check(StudioActions.exactLayer("叠色",in:q)?.curvers?.first?.keys.map(\.time) == [0,0.5,1], "\(wire) retime curved geometry")
                ActionApplier.clearAnimation(&q)
                check(StudioActions.exactLayer("叠色",in:q)?.curvers?.first?.keys.map(\.time) == [0] &&
                      q.camera.exposure == restored.camera.exposure && q.camera.multiplane?.stereo == restored.camera.multiplane?.stereo,
                      "\(wire) clear preserves bind and static camera settings")
            } else { check(false,"\(wire) retime failed") }
        }
        proven.formUnion(try await stageProof(session:session))
        proven.formUnion(try await craftProof(session:session))
        proven.formUnion(try await dynamicProof(session:session))
        proven.formUnion(try await workspaceProof(session:session))
        proven.formUnion(try await editorialProof(session:session))
        proven.formUnion(try await performanceProof(session:session))
        #if ANIMUSE_CONTROLLER_HOST
        proven.formUnion(try await layerEffect21(session:session))
        #endif
        proven.formUnion(try await continuity11(session:session))
        proven.formUnion(try await timeline11(session:session))
        proven.formUnion(try await sound11(session:session))
        proven.formUnion(try await actions12(session:session))
        proven.formUnion(try await pointRig13(session:session))
        proven.formUnion(try await stage22())
        proven.formUnion(try await stage23())
        #if ANIMUSE_CONTROLLER_HOST
        try await clipInk26()
        #endif
        let expected = Set(StudioRegistry.operations.map(\.rawValue))
        // The retake repairs and the weight transfer need a posed character; NativeTests
        // (CurveStudioAcceptanceTests, VectorAuthoringAcceptanceTests) prove those.
        let nativeOnly = Set((["weight_transfer"] + [StudioDynamics.plant, .handoff, .support, .transition].map { $0.rawValue }))
        check(expected.subtracting(nativeOnly).isSubset(of:proven),
              "every registered director action committed: missing \(expected.subtracting(nativeOnly).subtracting(proven))")
        diagnostic("BEGIN directorPhrases")
        try await directorPhrases(base)
        diagnostic("END directorPhrases")
        diagnostic("BEGIN directorReject")
        try await directorReject(base)
        diagnostic("END directorReject")
        #if ANIMUSE_CONTROLLER_HOST
        diagnostic("BEGIN directorController")
        try await directorController()
        diagnostic("END directorController")
        diagnostic("BEGIN curverDialController")
        try await curverDialController()
        diagnostic("END curverDialController")
        diagnostic("BEGIN sharedCurverController")
        try await sharedCurverController()
        diagnostic("END sharedCurverController")
        #endif
    }
}

extension StudioChatTests {
    static let optics = "摄影快门 180度 采样8 颗粒0.15 种子23 相位-0.25；立体相机 基线64 会聚10 左右 交换"
    static let scanRequest = "摄影快门 270度 采样10 颗粒0 种子15 相位0 正弦 向上扫描0.75帧；图层快门 线稿 固定本帧"

    static func directorPhrases(_ p: Project) async throws {
        var agentStage = p
        agentStage.layers[p.layers.count - 1].name = "松林 · 山径"
        let agentHeld = try await edited("图层快门 松林 · 山径 固定本帧",agentStage)
        check(agentHeld.layers.last?.holdLocalShutter == true && agentHeld.camera == p.camera,
              "C12 target generated Agent layer names without changing camera settings")
        let scan = try await edited(scanRequest,p)
        check(scan.camera.exposure == FilmExposure(angle:270,samples:10,grain:0,seed:15,profile:.sine,readout:-0.75) &&
              StudioActions.exactLayer("线稿",in:scan)?.holdLocalShutter == true,
              "C12 directed scan and shutter hold, exact local command")
        let wires = try PlanParser.parse(#"[{"preset":"shutter_set","target":"camera","rotate":270,"from":10,"value":0,"to":15,"x":0,"hint":"sine","y":-0.75},{"preset":"shutter_set","target":"线稿","shape":"layer","value":0}]"#)
        let matching = StudioActions.checkedModelPlan(wires,prompt:scanRequest)
        check(PreparedPlan.baked(matching, project: p, at: 0).editedProject == scan,"C12 typed tool replay matches local command")
        let reversedScan = scanRequest.replacingOccurrences(of:"向上",with:"向下")
        check(StudioActions.checkedModelPlan(wires,prompt:reversedScan).actions.isEmpty,"C12 model cannot reverse readout")
        let released = try await edited("图层快门 线稿 跟随采样",scan)
        check(released.layers == p.layers && released.camera == scan.camera,"C12 layer release preserves global exposure")
        let positive = try await edited(reversedScan,p)
        check(positive.camera.exposure?.readout == 0.75,"C12 positive readout")
        let camera = try await edited(optics,p)
        check(camera.camera.exposure?.phase == -0.25 && camera.camera.multiplane?.stereo?.swapEyes == true,"offline optics")
        let paint = try await edited("新建矢量画笔 晚霞 融合笔 宽24 #A1723D 80,120 300,120",p)
        let erase = try await edited("矢量橡皮 晚霞 宽12 180,120",paint)
        let painted = StudioActions.exactLayer("晚霞",in:paint), erased = StudioActions.exactLayer("晚霞",in:erase)
        check(painted?.id == erased?.id && erased?.art?.isEmpty == false && painted?.art != erased?.art,"real brush and eraser preserve editable layer identity")
        for (i,tip) in VectorBrush.Tip.allCases.filter({ $0 != .eraser }).enumerated() {
            let texture = tip == .stamp ? " 纹理" + VectorBrush.sampleTexture : ""
            let head = "新建矢量画笔 飞\(i) \(tip.title) 宽24 #A1723D"
            let samples = " 80,120,0.33 160,80,0.8"
            let parameters = tip == .freehand ? "" : " 间距0.8 角度10 种子44"
            let command = head + parameters + texture + samples
            if tip == .freehand {
                let unsuitable = try await builtin(head+" 间距0.8 角度10 种子44"+samples,p)
                let refusal = PreparedPlan.baked(unsuitable, project: p, at: 0)
                check(refusal.editedProject == nil && refusal.effects.isEmpty,"centreline refuses irrelevant procedural parameters")
            }
            let added = try await edited(command,p)
            check(StudioActions.exactLayer("飞\(i)",in:added)?.art?.isEmpty == false,"pressure stroke \(tip.rawValue)")
        }
        let tape = "第1秒曲线变形 叠色 0 压缩 轴0,0到100,0 半径64 绑定-,手,- 线性 控制点0,0,1 40,30,1.4 70,0,1"
        let bent = try await edited(tape,p)
        let bound = StudioActions.exactLayer("叠色",in:bent)?.curvers?.first
        check(bound?.keys.count == 2 && bound?.keys.last?.easing == .linear && bound?.bones.compactMap({ $0 }) == [StudioActions.exactBone("手",in:p)!.id], "bone-controlled offline curver")
        let changed = try await builtin(tape.replacingOccurrences(of:"1秒",with:"2秒").replacingOccurrences(of:"半径64",with:"半径34"),bent)
        check(PreparedPlan.baked(changed, project: bent, at: 0).failure != nil,"a second key cannot silently change existing radius")
        let straight = try await edited("删除曲线变形器 叠色 0",bent)
        check(StudioActions.exactLayer("叠色",in:straight)?.curvers == nil,"whole curve removed explicitly")
        let cap = try await edited("新建关节补片 肘缝 源 窗 骨骼 手 偏移0,0 半径18 #FDA670；调整关节补片 肘缝 偏移2,-4 半径20 #FDA670",p)
        check(StudioActions.exactLayer("肘缝",in:cap)?.jointPatch?.radius == 20,"offline cap edit")
        let live = try await edited("调整关节补片 肘缝 偏移1,-3 半径22 跟随源填充",cap)
        let auto = try await edited("新建关节补片 肘缝 源 窗 骨骼 手 偏移1,-3 半径22 实时取源填充",p)
        check(StudioActions.exactLayer("肘缝",in:live)?.jointPatch?.liveFill == true &&
              StudioActions.exactLayer("肘缝",in:auto)?.jointPatch?.liveFill == true,"offline patch create and switch to source paint")
        let movedCap = try await edited("调整关节补片 肘缝 源 窗 骨骼 花 偏移2,1 半径17 跟随源填充 置于 线稿 上方",auto)
        let labels = movedCap.renderOrder.map(\.name)
        check(StudioActions.exactLayer("肘缝",in:movedCap)?.jointPatch?.bone == StudioActions.exactBone("花",in:p)?.id &&
              labels.firstIndex(of:"肘缝") == (labels.firstIndex(of:"线稿") ?? -3) + 1,
              "controlled patch source and draw position")
        let pin = try await edited("新建针骨 衣角 源 线稿 位置10,10 半径75；移动针骨 衣角 到10,10；第1秒移动针骨 衣角 到40,25；笔迹骨链 尾部 30,40 70,42 95,50 125,80；IK链 尾部·3 3节",p)
        check(StudioActions.exactBone("衣角",in:pin)?.anim.y.keys.map(\.value) == [0,15] &&
              StudioActions.exactBone("尾部·3",in:pin)?.ikChain?.count == 3,"offline rig creation then real IK")
        let clear = try await edited("关闭摄影快门与颗粒；关闭立体相机",camera)
        check(clear.camera.multiplane?.stereo == nil && clear.camera.exposure == nil,"offline settings clear")
        let data: [(String,Project,String)] = [("检查摄影设置",camera,"180.0°"),("检查针骨",pin,"衣角"),
            ("检查关节补片",live,"实时取源填充"),("检查关节补片",cap,"#FDA670"),("检查图层 肘缝",cap,"补片"),("检查曲线变形",bent,"半径 64"),
            ("检查图层 叠色",bent,"压缩"),("检查AI工具",p,"needs_patch")]
        for (query,project,needle) in data {
            let ask = try await builtin(query,project)
            check(ask.actions.first.map { StudioDiscovery.answer($0,in:project).contains(needle) } == true, "grounded \(query)")
        }
    }

    static func directorReject(_ p: Project) async throws {
        let malformed = [
            #"{"preset":"stereo_set","target":"camera","shape":"pair","hint":"normal","to":10}"#,
            #"{"preset":"shutter_set","target":"camera","rotate":180,"from":8,"value":0.12,"to":1}"#,
            #"{"preset":"shutter_set","target":"线稿","shape":"layer"}"#,
            #"{"preset":"patch_adjust","target":"肘缝","x":0,"y":0}"#,
            #"{"preset":"curver_key","target":"窗","x":0,"y":0,"moveX":100,"moveY":0}"#,
            #"{"preset":"curver_remove","target":"窗","shape":"curve"}"#,
            #"{"preset":"curver_link","target":"窗","shape":"share","switchTo":"线稿"}"#,
            #"{"preset":"curver_axis","target":"窗","shape":"set","text":"0,0,1 1,0,1 2,0,1"}"#,
            #"{"preset":"curver_dial","target":"叠色","shape":"remove","switchTo":"手","from":0}"#,
            #"{"preset":"local_pin_move","target":"衣角","y":0}"#,
            #"{"preset":"local_pin","target":"衣角","switchTo":"线稿","x":0,"y":0}"#,
            #"{"preset":"media_detach","target":"1","url":"file:///x"}"#,
            #"{"preset":"stereo_clear","path":"../x","target":"camera"}"#,
            #"{"preset":"vector_brush","target":"粉尘","shape":"star","text":"1,2"}"#
        ]
        for bad in malformed { check((try? PlanParser.parse("["+bad+"]")) == nil,"reject missing or foreign fields: \(bad)") }
        for bad in [
            #"{"preset":"stereo_set","target":"camera","shape":"pair","hint":"normal","from":-1,"to":10}"#,
            #"{"preset":"stereo_set","target":"camera","shape":"pair","hint":"normal","from":64,"to":1}"#,
            #"{"preset":"stereo_set","target":"camera","shape":"pair","hint":"normal","from":64,"to":10,"text":"file:///x"}"#,
            #"{"preset":"shutter_set","target":"camera","rotate":180,"from":8.5,"value":0.12,"to":1,"x":0}"#,
            #"{"preset":"shutter_set","target":"camera","rotate":180,"from":8,"value":0,"to":1,"x":0,"y":1.1}"#,
            #"{"preset":"shutter_set","target":"camera","rotate":0,"from":8,"value":0,"to":1,"x":0,"y":0.25}"#,
            #"{"preset":"shutter_set","target":"线稿","shape":"layer","value":0,"y":0.5}"#,
            #"{"preset":"shutter_set","target":"线稿","shape":"layer","value":0.2}"#,
            #"{"preset":"shutter_set","target":"不存在","shape":"layer","value":0}"#,
            #"{"preset":"shutter_set","target":"camera","rotate":180,"from":8,"value":0.12,"to":1e40,"x":0}"#,
            #"{"preset":"stereo_clear","target":"camera"}"#,
            #"{"preset":"patch_remove","target":"窗"}"#,
            #"{"preset":"patch_create","target":"新缝","switchTo":"线稿","text":"手","x":0,"y":0,"size":17,"hint":"source"}"#,
            #"{"preset":"patch_create","target":"新缝","switchTo":"窗","text":"手","x":0,"y":0,"size":17,"hint":"unknown"}"#,
            ##"{"preset":"patch_create","target":"新缝","switchTo":"窗","text":"手","x":0,"y":0,"size":17,"hint":"source","color":"#F57749"}"##,
            #"{"preset":"patch_adjust","target":"肘缝","x":0,"y":0,"size":17}"#,
            ##"{"preset":"patch_create","target":"窗","switchTo":"窗","text":"手","x":0,"y":0,"size":21,"color":"#FDA670"}"##,
            #"{"preset":"curver_key","target":"叠色","from":0,"shape":"compress","x":0,"y":0,"moveX":100,"moveY":0,"text":"0,0,1 40,30 70,0,1"}"#,
            #"{"preset":"curver_key","target":"叠色","from":0,"shape":"compress","x":0,"y":0,"moveX":100,"moveY":0,"text":"0,0,1 70,0,1","switchTo":"-,不存在"}"#,
            #"{"preset":"curver_remove","target":"窗","from":0,"shape":"curve"}"#,
            #"{"preset":"curver_link","target":"窗","from":0,"shape":"share","switchTo":"窗"}"#,
            #"{"preset":"curver_link","target":"窗","from":0,"shape":"local","switchTo":"线稿"}"#,
            #"{"preset":"curver_link","target":"窗","from":5,"shape":"share","switchTo":"线稿"}"#,
            #"{"preset":"curver_axis","target":"窗","from":0,"shape":"set","text":"0,0,1 1,0,1"}"#,
            #"{"preset":"curver_axis","target":"窗","from":0,"shape":"remove","text":"0,0,1 1,0,1 2,0,1"}"#,
            #"{"preset":"curver_axis","target":"窗","from":0,"shape":"set","text":"0,0,1 1,0,2.01 2,0,1"}"#,
            #"{"preset":"curver_dial","target":"叠色","shape":"set","switchTo":"手","from":0,"rotate":0,"text":"0,0,1 0,-10,1.3"}"#,
            #"{"preset":"curver_key","target":"叠色","from":0,"shape":"compress","x":0,"y":0,"moveX":100,"moveY":0,"text":"0,0,1 40,30,1 70,0,1","hint":"0,0 0,0 100,0"}"#,
            #"{"preset":"local_pin","target":"手","switchTo":"线稿","x":10,"y":10,"size":75}"#,
            #"{"preset":"local_pin_move","target":"手","x":30,"y":80}"#,
            #"{"preset":"local_chain","target":"尾部","text":"1,1 1,1 2,2"}"#,
            #"{"preset":"media_detach","target":"1"}"#,
            ##"{"preset":"vector_brush","target":"粉尘","hint":"new","shape":"chalk","size":24,"color":"#FFA543","text":"0,0,NaN 90,10,1"}"##,
            ##"{"preset":"vector_brush","target":"粉尘","hint":"new","shape":"stamp","size":24,"color":"#FFA543","text":"90,10","switchTo":"00"}"##,
            ##"{"preset":"vector_brush","target":"窗","hint":"new","shape":"blob","size":24,"color":"#FFA543","text":"0,0"}"##,
            #"{"preset":"inspect_stage","shape":"receipt","value":22}"#
        ] {
            let r = try PlanParser.parse(#"[{"preset":"camera3d","shape":"key","switchTo":"yaw","value":8},"# + bad + "]")
            let tx = PreparedPlan.baked(r, project: p, at: 0)
            check(tx.failure != nil && tx.editedProject == nil && tx.effects.isEmpty, "director transaction rollback: \(bad)")
        }
        for destructive in ["矢量橡皮 窗 宽10 12,12","删除曲线变形器 窗 0","关闭立体相机","关闭摄影快门与颗粒","删除关节补片 衣角","解除媒体关联 1"] {
            let plan = try await builtin(destructive,p)
            check(!plan.actions.isEmpty && StudioActions.checkedModelPlan(plan,prompt:"挥手").actions.isEmpty,"refuse unrelated \(destructive)")
        }
        for unsafe in ["不要重连外部媒体", "重新关联媒体 file:///x.wav", "打开立体输出并保存", "导出左右眼为 PNG","打开媒体管理；导出 MP4"] {
            let local = StudioDiscovery.localPlan(unsafe)
            check(local?.actions.isEmpty == true && local?.reply.isEmpty == false,"no file or export fallback: \(unsafe)")
        }
    }
}

#if ANIMUSE_CONTROLLER_HOST
extension StudioChatTests {
    @MainActor static func directorController() async throws {
        for inChat in [true,false] {
            let vm = AppModel(); vm.project = suiteStage()
            let base = vm.project
            func send(_ s: String) async { await vm.generateAnimation(s,inChat:inChat) }
            func read(_ s: String) async -> String {
                await send(s)
                guard let handoff = vm.pendingStudioHandoff, case .inspection(let result) = handoff.kind else { return "" }
                vm.finishStudioHandoff(handoff,confirm:false)
                return result
            }
            await send(optics)
            guard let pending = vm.pendingStudioReview else { check(false,"missing photography review \(inChat)"); continue }
            check(vm.project == base && !vm.history.canUndo && vm.lastStudioReceipt == nil,"preview is not receipt")
            vm.finishStudioReview(pending,apply:false)
            let first = await read("检查AI回执")
            check(first == StudioReceipt.none && vm.project == base,"no receipt for cancellation")
            await send(optics)
            guard let view = vm.pendingStudioReview else { check(false,"missing photography retry"); continue }
            vm.finishStudioReview(view,apply:true)
            vm.finishStudioReview(view,apply:true)
            check(vm.project == view.proposed && vm.history.undoStack.count == 1 && vm.exportRequests.isEmpty,"one camera commit without delivery")
            vm.plannerKind = .cloud; vm.cloudAPIKey = "fixture"
            let receipt = await read("检查AI回执")
            let parsed = try JSONSerialization.jsonObject(with:Data(receipt.utf8)) as? [String:Any]
            check(parsed?["tools"] as? [String] == ["shutter_set","stereo_set"] && parsed?["state"] as? String == "committed_in_document" &&
                  parsed?["fileWritten"] as? Bool == false && !receipt.contains("颗粒"), "controller supplies non-model JSON commit receipt")
            let status = await read("检查摄影设置")
            check(status.contains("180.0°") && status.contains("交换眼序") && vm.lookupCount == 0, "local committed readback independent of cloud")
            for (text,expected) in [("打开立体输出",StudioTool.stereo),("打开媒体管理",.media),("重连外部媒体",.media)] {
                await send(text)
                guard let gate = vm.pendingStudioHandoff, case .tool(let tool) = gate.kind else { check(false,"missing \(text)"); continue }
                check(tool == expected && !tool.title.isEmpty && !tool.explanation.isEmpty && vm.lookupCount == 0,"exact local handoff \(text)")
                vm.finishStudioHandoff(gate,confirm:false); vm.finishStudioHandoff(gate,confirm:true)
                check(vm.project == view.proposed && vm.imported.isEmpty && vm.exportRequests.isEmpty,"never open picker/render on model output")
            }
            vm.renderQueue.isRunning = true
            await send("打开立体输出")
            check(vm.pendingStudioHandoff == nil && vm.lookupCount == 0,"running queue blocks stereo handoff")
            vm.renderQueue.isRunning = false; vm.plannerKind = .builtin
            await send("撤销")
            let afterUndo = await read("检查AI回执")
            check(vm.project == base && !vm.history.canUndo && afterUndo == StudioReceipt.none,"receipt never survives a revision change")
            await send(scanRequest)
            guard let scanGate = vm.pendingStudioReview else { check(false,"C12 missing scan preview"); continue }
            check(vm.project == base && !vm.history.canUndo && scanGate.summary.joined().contains("固定本帧") &&
                  scanGate.summary.joined().contains("向上扫描"),"C12 show both changes before mutation")
            vm.finishStudioReview(scanGate,apply:false)
            check(vm.project == base && !vm.history.canUndo,"C12 no side effects after declining scan")
            await send(scanRequest)
            guard let commit = vm.pendingStudioReview else { check(false,"C12 missing retry"); continue }
            vm.finishStudioReview(commit,apply:true)
            let report = await read("检查摄影设置")
            check(report.contains("向上扫描 0.75") && report.contains("线稿") && report.contains("固定本帧") &&
                  vm.history.undoStack.count == 1 && vm.exportRequests.isEmpty,"C12 atomic camera and layer commit")
            let saved = try JSONEncoder().encode(vm.project)
            check(try ProjectFile.decode(saved) == vm.project,"C12 committed camera round trip")
            await send("撤销")
            check(vm.project == base && !vm.history.canUndo,"C12 undo both changes")
            let capText = "新建关节补片 肘缝 源 窗 骨骼 手 偏移0,0 半径18 跟随源填充 置于 线稿 上方"
            await send(capText)
            guard let capView = vm.pendingStudioReview else { check(false,"missing patch preview"); continue }
            check(vm.project == base && !vm.history.canUndo &&
                  capView.summary.joined().contains("实时取源填充"),"manual source fill appears in review before mutation")
            vm.finishStudioReview(capView,apply:true)
            let cap = StudioActions.exactLayer("肘缝",in:vm.project)
            let readout = await read("检查关节补片")
            check(cap?.jointPatch?.liveFill == true && readout.contains("实时取源填充") &&
                  vm.history.undoStack.count == 1,"inspected the committed source fill, both editor surfaces")
            await send("撤销")
            check(vm.project == base && !vm.history.canUndo,"undo patch and restore original draw order")
        }
    }
}
#endif

#if ANIMUSE_CONTROLLER_HOST
extension StudioChatTests {
    @MainActor static func curverDialController() async throws {
        let before = total, previousFailures = failures.count
        let bind = "曲线变形 金带 0 压缩 轴32,110到288,110 静轴32,110 160,70 288,110 线性 控制点32,110,1 160,70,1 288,110,1"
        let positive = "曲线拨杆 金带 0 骨骼 摆幅 角度60 线性 偏移0,0,1 0,36,1.5 0,0,1"
        let negative = "曲线拨杆 金带 0 骨骼 摆幅 角度-60 线性 偏移0,0,1 0,-24,0.75 0,0,1"
        let remove = "删除曲线拨杆 金带 0 骨骼 摆幅 角度-60"
        let commands = [bind,positive,negative,"智能骨转盘 摆幅 0秒 角度-60 线性","智能骨转盘 摆幅 0.5秒 角度0 线性","智能骨转盘 摆幅 1秒 角度60 线性"]
        let request = commands.joined(separator:"；")
        var p = Project(name:"R11 · 弧形飘带")
        p.canvasWidth = 320; p.canvasHeight = 192; p.fps = 24; p.duration = 1.5
        p.transparentBackground = false; p.backgroundHex = "#0B1530"
        p.bones = [Bone(name:"摆幅")]
        let xs = stride(from:32.0,through:288.0,by:4.0).map { $0 }
        func center(_ x:Double) -> Double { let t = (x-160)/128; return 70+40*t*t }
        let points = xs.map { Vec2($0,center($0)-8) } + xs.reversed().map { Vec2($0,center($0)+8) }
        let art = VectorArt(shapes:[VectorShape(fillHex:"#F4C759",commands:Shapes.polygon(points))])
        p.layers = [Layer(name:"金带",kind:.vector,art:art,pivot:art.bounds.center,bounds:art.bounds)]
        for inChat in [true,false] {
            let vm = AppModel(); vm.project = p
            func send(_ text:String) async {
                if inChat { await vm.sendChat(text) } else { await vm.generateAnimation(text,inChat:false) }
            }
            await send(request)
            guard let gate = vm.pendingStudioReview else { check(false,"missing R11 review \(inChat): \(vm.notices)"); continue }
            check(vm.project == p && !vm.history.canUndo && gate.summary.count == commands.count &&
                  gate.summary.joined().contains("静轴"), "R11 actual review before mutation")
            vm.finishStudioReview(gate,apply:false)
            check(vm.project == p && !vm.history.canUndo && vm.lastStudioReceipt == nil,"R11 cancel remains inert")
            await send(request)
            guard let review = vm.pendingStudioReview else { check(false,"R11 retry review"); continue }
            vm.finishStudioReview(review,apply:true)
            vm.finishStudioReview(review,apply:true)
            let applied = vm.project
            check(applied == review.proposed && vm.history.undoStack.count == 1 && vm.exportRequests.isEmpty &&
                  vm.lastStudioReceipt?.tools == ["curver_key","curver_dial","curver_dial","smart_driver","smart_driver","smart_driver"],
                  "R11 exactly one confirmed edit covering all six commands")
            guard let track = applied.layers.first?.curvers?.first, let bindPath = track.restPath else {
                check(false,"R11 lost rest binding"); continue
            }
            check(track.keys.count == 1 && bindPath == [Vec2(32,110),Vec2(160,70),Vec2(288,110)] &&
                  track.dials?.first?.stops.map(\.angle) == [-60,60] && applied.layers[0].art == art,
                  "R11 direct bone pose and width preserve one source frame and artwork")
            let read = try ProjectFile.decode(JSONEncoder().encode(applied))
            check(read == applied,"R11 AI project reopens")
            for f in 0...24 {
                let pose = Pose(project:read,time:Double(f)/24)
                let field = try CurverField(layer:read.layers[0],pose:pose)
                let u = Double(f-12)/12
                let y = 70 + (u < 0 ? 24 : 36)*u
                let span = 8*(1 + (u < 0 ? 0.25 : 0.5)*u)
                check(abs(field.apply(bindPath[1]).y-y) < 0.01 &&
                      abs(field.apply(Vec2(160,78)).y-y-span) < 0.02, "R11 committed center and width f\(f)")
            }
            await send("检查曲线变形")
            guard let handoff = vm.pendingStudioHandoff, case .inspection(let answer) = handoff.kind else {
                check(false,"R11 missing grounded readback"); continue
            }
            check(answer.contains("静轴") && answer.contains("曲线拨杆 摆幅") && answer.contains("-60.0°") &&
                  answer.contains("60.0°"),"R11 grounded curved rest and signed stops")
            vm.finishStudioHandoff(handoff,confirm:false)
            await send("检查曲线拨杆 金带 0 骨骼 摆幅 角度60")
            guard let detail = vm.pendingStudioHandoff, case .inspection(let values) = detail.kind else {
                check(false,"R11 missing exact-stop readback"); continue
            }
            check(values.contains("0.0,36.0,1.5") && values.contains("60.0"),"R11 exact-stop XY and factor readback")
            vm.finishStudioHandoff(detail,confirm:false)
            if let path = ProcessInfo.processInfo.environment["ANIMUSE_STAGE11_EVIDENCE"] {
                let folder = URL(fileURLWithPath:path,isDirectory:true).appendingPathComponent("R11")
                try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true)
                let prefix = inChat ? "Chat" : "Panel"
                try ProjectPack.save(read,audioURL:nil,to:folder.appendingPathComponent(prefix+".animuse-pack"))
                try Data((request+"\n"+answer+"\n"+values).utf8).write(to:folder.appendingPathComponent(prefix+".txt"))
                await send("检查AI回执")
                if let h = vm.pendingStudioHandoff, case .inspection(let text) = h.kind {
                    check(text.contains("committed_in_document") && text.contains("curver_dial"),"R11 committed receipt")
                    try Data(text.utf8).write(to:folder.appendingPathComponent(prefix+"-Receipt.json"))
                    vm.finishStudioHandoff(h,confirm:false)
                } else { check(false,"R11 missing receipt") }
                let html = HTMExport.encode(project:read,audio:nil,options:.init(fps:24))
                check(html.contains("ANIMUSE-RUNTIME-END"),"R11 committed HTML rendered")
                try Data(html.utf8).write(to:folder.appendingPathComponent(prefix+".html"))
                for f in [0,6,12,18,24] {
                    let svg = try StandaloneSVG.encode(read,time:Double(f)/24)
                    try svg.write(to:folder.appendingPathComponent("\(prefix)-\(f).svg"))
                }
            }
            let altered = bind.replacingOccurrences(of:"静轴32,110 160,70",with:"静轴32,110 160,80")
            let bad = try await builtin("第1秒"+altered,read)
            check(!bad.actions.isEmpty && PreparedPlan.baked(bad, project: read, at: 0).failure != nil,"R11 existing curved axis cannot be silently rebound")
            let deletion = try await builtin(remove,read)
            let query = StudioActions.checkedModelPlan(deletion,prompt:"检查曲线变形")
            check(!query.clearFirst && query.actions.map(\.preset) == ["inspect_stage"],
                  "R11 inspect stays read-only despite injected removal")
            check(deletion.actions.map(\.preset) == ["curver_dial"] && deletion.actions.first?.shape == "remove" &&
                  StudioActions.checkedModelPlan(deletion,prompt:"把飘带做得更柔软").actions.isEmpty,
                  "R11 no model-added removal")
            await send(remove)
            guard let deletionGate = vm.pendingStudioReview else { check(false,"R11 no removal preview"); continue }
            vm.finishStudioReview(deletionGate,apply:true)
            check(vm.project.layers[0].curvers?.first?.dials?.first?.stops.map(\.angle) == [60],"R11 remove only requested signed angle")
            await send("撤销")
            check(vm.project == applied,"R11 restore both stops")
            await send("撤销")
            check(vm.project == p && !vm.history.canUndo,"R11 restore untouched source")
        }
        if failures.count == previousFailures {
            print("PASS R11 AI \(total-before) controller checks: chat and panel, 6-action preview/cancel/confirm, 50 pose probes after reopen, exact-stop removal and undo")
        }
    }
}
#endif

#if ANIMUSE_CONTROLLER_HOST
extension StudioChatTests {
    @MainActor static func sharedCurverController() async throws {
        let before = total, initialFailures = failures.count
        var p = Project(name:"R11 · 同风异彩")
        p.canvasWidth = 320; p.canvasHeight = 384; p.fps = 24; p.duration = 1.5
        p.transparentBackground = false; p.backgroundHex = "#0B1530"
        p.bones = [Bone(name:"摆幅")]
        func center(_ x:Double) -> Double { let t = (x-160)/128; return 70+40*t*t }
        let xs = stride(from:32.0,through:288.0,by:4.0).map { $0 }
        let points = xs.map { Vec2($0,center($0)-8) } + xs.reversed().map { Vec2($0,center($0)+8) }
        func vector(_ name:String,_ color:String,_ n:Int) -> Layer {
            let art = VectorArt(shapes:[VectorShape(fillHex:color,commands:Shapes.polygon(points))])
            return Layer(name:name,kind:.vector,order:n,art:art,pivot:art.bounds.center,bounds:art.bounds)
        }
        var pixels = [UInt8]()
        for y in 0..<72 {
            for x in 0..<256 {
                let col:[UInt8] = abs(Double(y)+56.5-center(Double(x)+32.5))<8 ? [70,236,193,255] : [0,0,0,0]
                pixels.append(contentsOf:col)
            }
        }
        let png = APNGEncoder.encode(frames:[.init(rgba:pixels,width:256,height:72,delayNum:1,delayDen:24)])
        let asset = Asset(name:"碧带",pngBase64:png.base64EncodedString())
        p.assets = [asset]
        let image = Layer(name:"碧带",kind:.image,order:1,assetID:asset.id,bounds:Rect(minX:32,minY:56,maxX:288,maxY:128))
        p.layers = [vector("金带","#F4C759",0),image,vector("星带","#EF77AC",2)]
        for i in 1...2 { p.layers[i].anim.y.setKey(time:0,value:Double(i*128)) }
        let bind = "曲线变形 金带 0 压缩 轴32,110到288,110 静轴32,110 160,70 288,110 线性 控制点32,110,1 160,70,1 288,110,1"
        let attach = "共享曲线 金带 0 到 碧带", follow = "共享曲线 碧带 0 到 星带"
        let positive = "曲线拨杆 碧带 0 骨骼 摆幅 角度60 线性 偏移0,0,1 0,36,1.5 0,0,1"
        let negative = "曲线拨杆 星带 0 骨骼 摆幅 角度-60 线性 偏移0,0,1 0,-24,0.75 0,0,1"
        let release = "解除曲线共享 星带 0；删除曲线拨杆 金带 0 骨骼 摆幅 角度60"
        let remove = "删除整组曲线 碧带 0"
        let request = [bind,attach,follow,positive,negative,"智能骨转盘 摆幅 0秒 角度-60 线性",
                       "智能骨转盘 摆幅 0.5秒 角度0 线性","智能骨转盘 摆幅 1秒 角度60 线性"].joined(separator:"；")
        let brief = StudioDeviceBrief.make(prompt:attach,context:PlannerContext(project:p))
        check(brief?.instructions.contains("curver_link:") == true,"R11 sharing contract in device brief")
        let substitute = try await builtin(bind,p)
        check(StudioActions.checkedModelPlan(substitute,prompt:attach).actions.isEmpty,
              "R11 planner cannot replace sharing with an unrelated curve edit")
        let conflict = try await builtin([bind,attach,attach].joined(separator:"；"),p)
        check(conflict.actions.count == 3 && PreparedPlan.baked(conflict, project: p, at: 0).editedProject == nil,
              "R11 duplicate destination fails entire proposal")
        for inChat in [true,false] {
            let vm = AppModel(); vm.project = p
            func send(_ text:String) async {
                if inChat { await vm.sendChat(text) } else { await vm.generateAnimation(text,inChat:false) }
            }
            func save(_ title:String, _ text:String) async throws {
                guard let path = ProcessInfo.processInfo.environment["ANIMUSE_STAGE11_EVIDENCE"] else { return }
                let folder = URL(fileURLWithPath:path,isDirectory:true).appendingPathComponent("R11-Shared")
                try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true)
                let name = (inChat ? "Chat" : "Panel") + title
                let file = folder.appendingPathComponent(name+".animuse-pack")
                try ProjectPack.save(vm.project,audioURL:nil,to:file)
                let read = try ProjectPack.load(Data(contentsOf:file)).0
                check(read == vm.project,"R11 shared approved pack reopens \(name)")
                await send("检查AI回执")
                if let gate = vm.pendingStudioHandoff, case .inspection(let data) = gate.kind {
                    let operation = title == "Axis" ? "curver_axis" : "curver_link"
                    check(data.contains("committed_in_document") && data.contains(operation),"R11 shared receipt \(name)")
                    try Data(data.utf8).write(to:folder.appendingPathComponent(name+"-Receipt.json"))
                    vm.finishStudioHandoff(gate,confirm:false)
                } else { check(false,"R11 shared receipt unavailable \(name)") }
                try Data(text.utf8).write(to:folder.appendingPathComponent(name+".txt"))
                let html = HTMExport.encode(project:read,audio:nil,options:.init(fps:24))
                check(html.contains("ANIMUSE-RUNTIME-END"),"R11 shared player \(name)")
                try Data(html.utf8).write(to:folder.appendingPathComponent(name+".html"))
                for f in [0,6,12,18,24] {
                    let svg = try StandaloneSVG.encode(read,time:Double(f)/24)
                    try svg.write(to:folder.appendingPathComponent("\(name)-\(f).svg"))
                }
            }
            await send(request)
            guard let stale = vm.pendingStudioReview else { check(false,"R11 shared missing preview \(inChat) \(vm.notices)"); continue }
            check(vm.project == p && stale.summary.count == 8 && stale.summary.joined().contains("共享 3 层"),
                  "R11 all affected members visible before approval")
            vm.changed()
            vm.finishStudioReview(stale,apply:true)
            check(vm.project == p && !vm.history.canUndo,"R11 stale proposal cannot link art")
            await send(request)
            guard let gate = vm.pendingStudioReview else { check(false,"R11 shared retry"); continue }
            vm.finishStudioReview(gate,apply:true)
            vm.finishStudioReview(gate,apply:true)
            let applied = vm.project
            guard let curve = applied.layers[0].curvers?.first, let group = curve.sharedID else {
                check(false,"R11 missing group"); continue
            }
            check(applied.sharedCurverSlots(group).count == 3 && applied.layers.allSatisfy { $0.curvers?.first == curve } &&
                  curve.dials?.first?.stops.map(\.angle) == [-60,60] && curve.keys.count == 1 &&
                  vm.history.undoStack.count == 1 && vm.exportRequests.isEmpty && vm.lookupCount == 0,
                  "R11 peer-authored signed dial edits and single approved transaction")
            await send("检查曲线变形")
            guard let report = vm.pendingStudioHandoff, case .inspection(let summary) = report.kind else {
                check(false,"R11 shared readback unavailable"); continue
            }
            check(summary.contains("共享 3 层：金带 0、碧带 0、星带 0") && summary.contains("静轴") &&
                  summary.contains("摆幅"),"R11 exact members and controls returned")
            vm.finishStudioHandoff(report,confirm:false)
            try await save("",request+"\n"+summary)
            await send(release)
            guard let local = vm.pendingStudioReview else { check(false,"R11 shared unlink not prepared"); continue }
            vm.finishStudioReview(local,apply:true)
            check(vm.project.sharedCurverSlots(group).count == 2 && vm.project.layers[2].curvers?.first?.sharedID == nil &&
                  vm.project.layers[2].curvers?.first?.dials?.first?.stops.count == 2 &&
                  vm.project.layers[1].curvers?.first?.dials?.first?.stops.count == 1,"R11 detach isolated from later peer removal")
            try await save("Local",release)
            await send("撤销")
            check(vm.project == applied && vm.history.undoStack.count == 1,"R11 undo restores 3-layer source")
            let instruction = "第0.5秒曲线原轴 金带 0 线性 轴点32,110,1 160,82,1.3 288,110,1"
            let removeAxis = "第0.5秒删除曲线原轴帧 碧带 0"
            let hint = StudioDeviceBrief.make(prompt:instruction,context:PlannerContext(project:applied))
            check(hint?.instructions.contains("curver_axis:") == true,"R11 local adapter can discover the source axis")
            let proposedAxis = try await builtin(instruction,applied)
            check(StudioActions.checkedModelPlan(proposedAxis,prompt:removeAxis).actions.isEmpty &&
                  StudioActions.checkedModelPlan(substitute,prompt:instruction).actions.isEmpty &&
                  StudioActions.checkedModelPlan(substitute,prompt:"删除曲线原轴帧 金带 0").actions.isEmpty,
                  "R11 no unrelated substitution, inferred deletion time or write replacing erase")
            let badQuery = StudioDiscovery.localPlan("检查曲线原轴 金带 0 第0秒；删除整组曲线 金带 0")
            check(badQuery?.actions.isEmpty == true,"R11 source readback cannot smuggle a deletion")
            await send(instruction)
            guard let canceledAxis = vm.pendingStudioReview else { check(false,"R11 missing source draft \(vm.notices)"); continue }
            check(vm.project == applied && canceledAxis.summary.joined().contains("共享 3 层") &&
                  canceledAxis.summary.joined().contains("160,82,1.3"),"R11 every receiver and requested tangent shown before approval")
            vm.finishStudioReview(canceledAxis,apply:false)
            vm.finishStudioReview(canceledAxis,apply:true)
            check(vm.project == applied && vm.history.undoStack.count == 1,"R11 cancel and replay keep source intact")
            await send(instruction)
            guard let axisReview = vm.pendingStudioReview else { check(false,"R11 axis key preview"); continue }
            vm.finishStudioReview(axisReview,apply:true)
            let chart = vm.project
            check(chart.layers.allSatisfy({ $0.curvers?.first?.axisKeys?.count == 2 }) &&
                  vm.lastStudioReceipt?.tools == ["curver_axis"] && vm.history.undoStack.count == 2,
                  "R11 shared source frame executes")
            for layer in chart.layers {
                let field = try CurverField(layer:layer,pose:Pose(project:chart,time:0.5))
                check(abs(field.apply(Vec2(160,70)).y-58)<0.02,"R11 source frame drives vector/image")
            }
            try await save("Axis",instruction)
            vm.plannerKind = .cloud; vm.cloudAPIKey = "fixture"
            for (moment,result,kind) in [("0.25","160.0,76.0,1.15","采样值（非键）"),("0.5","160.0,82.0,1.3","原轴键")] {
                await send("检查曲线原轴 碧带 0 第"+moment+"秒")
                guard let report = vm.pendingStudioHandoff,case .inspection(let read) = report.kind else {
                    check(false,"R11 missing source readback at \(moment)"); continue
                }
                check(read.contains(result) && read.contains(kind) && read.contains("共享 3 层") &&
                      vm.project == chart && vm.lookupCount == 0,"R11 precise local readback \(moment): \(read)")
                vm.finishStudioHandoff(report,confirm:false)
            }
            vm.plannerKind = .builtin
            await send("第0.25秒曲线原轴 星带 0 第2点 切线倍率1.8")
            guard let single = vm.pendingStudioReview else { check(false,"R11 single point request"); continue }
            vm.finishStudioReview(single,apply:true)
            let keyed = vm.project.layers[0].curvers?.first
            let middle = keyed?.sourceAxis(at:0.25)
            check(keyed?.axisKeys?.count == 3 && middle?.points[1] == Vec2(160,76) &&
                  middle?.tensions == [1,1.8,1] && keyed?.keys == curve.keys && keyed?.dials == curve.dials &&
                  vm.project.layers.allSatisfy { $0.curvers?.first == keyed },"R11 one-point curvature changes only selected gain at this sample")
            await send("撤销")
            check(vm.project == chart,"R11 undo auto-sampled source key")
            await send(removeAxis)
            guard let drop = vm.pendingStudioReview else { check(false,"R11 axis key removal"); continue }
            vm.finishStudioReview(drop,apply:true)
            check(vm.project.layers.allSatisfy { $0.curvers?.first?.axisKeys?.count == 1 },"R11 axis-only removal")
            await send("撤销")
            check(vm.project == chart,"R11 deletion undo restores keyed source")
            await send("撤销")
            check(vm.project == applied,"R11 axis commit and removal restored")
            let erase = try await builtin(remove,applied)
            check(erase.actions.map(\.preset) == ["curver_link"] &&
                  StudioActions.checkedModelPlan(erase,prompt:"删除曲线变形器 碧带 0").actions.isEmpty,
                  "R11 single-layer request never authorizes group removal")
            await send(remove)
            guard let canceled = vm.pendingStudioReview else { check(false,"R11 group deletion preview"); continue }
            vm.finishStudioReview(canceled,apply:false)
            check(vm.project == applied && vm.history.undoStack.count == 1,"R11 canceled removal leaves every member intact")
            await send(remove)
            guard let deletion = vm.pendingStudioReview else { check(false,"R11 group deletion retry"); continue }
            vm.finishStudioReview(deletion,apply:true)
            check(vm.project.layers.allSatisfy { $0.curvers == nil } && vm.project.layers.map(\.art) == p.layers.map(\.art) &&
                  vm.project.assets == p.assets,"R11 remove group without artwork loss")
            await send("撤销")
            check(vm.project == applied,"R11 restore shared source")
            await send("撤销")
            check(vm.project == p && !vm.history.canUndo,"R11 full transaction undone")
        }
        if failures.count == initialFailures {
            print("PASS R11 SHARED AI \(total-before) controller checks: chat + panel, 8-action bundle, stale/cancel/replay, source-axis write and peer removal, exact and sampled readback, release, undo")
        }
    }
}
#endif
