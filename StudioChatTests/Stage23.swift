import Foundation

extension StudioChatTests {
    @MainActor private static func checkWorkflowGuides(_ base:Project) async {
        let index = StudioWorkflow.answer("",in:base)
        for row in StudioWorkflow.all {
            let query = StudioDiscovery.localPlan("检查制作流程 " + row.id)
            check(query?.actions.first?.target == row.id,"23 inspect " + row.id)
            let named = StudioDiscovery.localPlan("检查制作流程 " + row.title)
            check(named?.actions == query?.actions && index.contains(row.id + " " + row.title),
                  "23 shared guide title " + row.id)
        }
        for (term,code,limit) in [("虚拟摄像头","S10","不提供系统虚拟摄像头"),
                                  ("独立进程","O15","须另行确认"),
                                  ("双向无损","W06","当前工程没有 Moho 原件记录")] {
            let text = "检查制作流程 " + term
            guard let row = StudioWorkflow.all.first(where:{ $0.id == code }),
                  let plan = StudioDiscovery.localPlan(text), let a = plan.actions.first else {
                check(false,"23 missing workflow " + code); continue
            }
            check(row.matches(term) && !index.contains(term) && !row.title.contains(term),
                  "23 searchable boundary, not a capability " + code)
            check(plan.actions.count == 1 && !plan.clearFirst && StudioDiscovery.valid(a) &&
                  a.shape == "workflow" && a.target == code,"23 exact read-only alias " + code)
            let reply = StudioDiscovery.answer(a,in:base)
            check(reply.contains(limit) && reply.contains(row.prompt),"23 explains limit " + code)
            for step in row.separate {
                check(reply.contains("单独操作  " + step) && StudioDiscovery.localPlan(step)?.actions.count == 1,
                      "23 reachable single handoff " + step)
                check(StudioWorkflow.parse("制作流程：" + step)?.actions.isEmpty == true,
                      "23 guide cannot append a handoff " + step)
            }
            #if ANIMUSE_CONTROLLER_HOST
            let vm = AppModel()
            vm.project = base; vm.plannerKind = .cloud
            await vm.sendChat(text)
            if let handoff = vm.pendingStudioHandoff,case .inspection(let report) = handoff.kind {
                check(report == reply && vm.lookupCount == 0 && vm.project == base &&
                      vm.pendingStudioReview == nil,"23 no provider or mutation " + code)
                vm.finishStudioHandoff(handoff,confirm:false)
            } else { check(false,"23 expected read-only workflow " + code) }
            #endif
        }
        for extra in ["；打开面板 多人表演"," /tmp/mine.moho","；导出 MP4"," 并打开渲染队列"] {
            let bad = StudioDiscovery.localPlan("检查制作流程 虚拟摄像头" + extra)
            check(bad?.actions.isEmpty == true,"23 no compound guide handoff " + extra)
        }
    }

    @MainActor static func stage23() async throws -> Set<String> {
        var proven = Set<String>()
        var base = Project(name:"制作测试")
        base.canvasWidth = 360; base.canvasHeight = 260; base.fps = 24; base.duration = 2
        let rect = Rect(center:Vec2(100,85),size:Vec2(120,90))
        func shape(_ bounds:Rect,_ ink:Bool = false) -> VectorShape {
            VectorShape(fillHex:"#334466",strokeHex:ink ? "#445566" : nil,strokeWidth:ink ? 3 : 0,commands:Shapes.rect(bounds))
        }
        func layer(_ name:String,_ order:Int,_ shapes:[VectorShape]) -> Layer {
            let art = VectorArt(shapes:shapes)
            return Layer(name:name,kind:.vector,order:order,art:art,pivot:art.bounds.center,bounds:art.bounds)
        }
        base.layers = [layer("星",0,[shape(rect)])]
        let output = try ContourTools.texture(.init(width:1,height:1,rgba:Data([0,0,0,255])),dark:true)
        check(output == String(repeating:"3",count:64),"23 stamp luminance")
        // Independent analytic reference: the derivative on this symmetric
        // quadratic is (120,100(1-2t)), whose norm has a closed-form integral.
        let arch: PathCommand = .quad(control:Vec2(60,50),to:Vec2(120,0))
        let length = (hypot(120,100) + 144 * asinh(100.0/120)) / 2
        check(abs(ContourTools.arcLength(from:.zero,command:arch)-length) < 0.0001,"quadratic length agrees with analytic integral")
        let cusp: PathCommand = .cubic(c1:Vec2(0,80),c2:Vec2(0,80),to:.zero)
        check(abs(ContourTools.arcLength(from:.zero,command:cusp)-120) < 0.0001,"returning cubic still has positive length")
        do {
            let curved: [PathCommand] = [.move(.zero),arch,.move(Vec2(220,0)),.line(Vec2(340,0))]
            let drawing = VectorShape(fillHex:"#000000",strokeHex:"#303030",strokeWidth:2,commands:curved)
            let vm = AppModel()
            vm.project = base
            vm.project.layers = [layer("星",0,[drawing])]
            let original = vm.project
            await vm.sendChat("沿线笔压 星 0 0,20 #000000 #FFFFFF")
            if let preview = vm.pendingStudioReview {
                check(vm.project == original,"pressure preview doesn't edit the document")
                vm.finishStudioReview(preview,apply:true)
                let inked = vm.project.layers[0].art?.shapes[0]
                let stops = inked?.ink?.stops ?? []
                check(inked?.commands == curved && stops.map(\.command) == [0,1,2,3],"arc lengths preserve the original geometry and stop slots")
                let ratio = length/(length+120)
                let c = Int((ratio * 255).rounded())
                let expected = String(format:"#%02X%02X%02X",c,c,c)
                if stops.count == 4 {
                    check(abs(stops[1].width - 20*ratio) < 0.00002 && stops[2].width == stops[1].width &&
                          stops[1].hex == expected && stops[2].hex == expected,"curve uses arc rather than chord; subpath bridge has zero length")
                }
                let reopened = try ProjectFile.decode(JSONEncoder().encode(vm.project))
                check(reopened == vm.project,"arc-derived stops survive project reopen")
                vm.undo()
                check(vm.project == original,"arc-derived stroke edits undo as one unit")
            } else { check(false,"expected reviewed pressure command from composer") }
        }
        try await maskOpacity28()
        try await maskExpand28()
        try await compositedMask39()
        try await sharpStereoMatte()
        try await monoGaussianMatte()
        try await dialGaussianMatte()
        try await finitePupilMatte()
        try await jointPupilCapture()
        try await pupilPainterOrder()
        try await pupilGrowthComposer()
        try await pupilRoutedInkComposer()
        try await pupilPNGComposer()
        try await matteRevisionComposer()
        try await plateRegistrationComposer()
        try await plateOffsetComposer()
        try await monoTemporalMatte()
        try await stereoTemporalMatte()
        try await textMatteAgent()
        try await particleMatte42()
        try await curveParticleMatte420()
        try await imageStamp25(base)
        try await inkKnots25(base)
        for kind in StudioBatchEdit.allCases {
            let prompt = kind.example
            var p = base
            switch kind {
            case .switchMorph:
                var group = Layer(name:"口型",kind:.switchLayer,order:0)
                var first = layer("窄口",1,[shape(Rect(center:Vec2(50,55),size:Vec2(30,20)))])
                var second = layer("宽口",2,[shape(Rect(center:Vec2(130,55),size:Vec2(60,20)))])
                first.parentID = group.id; second.parentID = group.id
                group.childIDs = [first.id,second.id]
                group.anim.switchIndex.keys = [Keyframe(time:1,value:1)]
                p.layers = [group,first,second]
                let vm = AppModel()
                vm.project = p
                await vm.sendChat(prompt)
                guard let firstReview = vm.pendingStudioReview else { check(false,"L01 needs chat review"); continue }
                check(vm.project == p && firstReview.initialTime == 0.5,"L01 previews actual midpoint, leaves project untouched")
                vm.finishStudioReview(firstReview,apply:false)
                check(vm.project == p && !vm.history.canUndo,"L01 cancel leaves original")
                await vm.sendChat(prompt)
                guard let secondReview = vm.pendingStudioReview else { check(false,"L01 lost review"); continue }
                vm.finishStudioReview(secondReview,apply:true)
                let sampled = Pose(project:vm.project,time:0.5)
                check(sampled.switchDrawings[first.id]?.bounds.center.x == 90 &&
                      vm.lastStudioReceipt?.tools == [kind.rawValue],"L01 review changes native geometry")
                do {
                    _ = try CanvasSnap.PointStage(first,pose:sampled)
                    check(false,"L01 tween cannot be edited as one child")
                } catch CanvasSnap.PointProblem.switchTween { check(true,"L01 edit guard") }
                vm.undo()
                check(vm.project == p,"L01 restores old hold in one undo")
                await vm.sendChat("子画稿补间 口型 关闭")
                check(vm.pendingStudioReview == nil && vm.project == p,"L01 disabling unchanged mode does not create history")
            case .rail,.railEdit:
                let guide = VectorShape(fillHex:"#00000000",strokeHex:"#23557A",strokeWidth:2,
                    commands:[.move(Vec2(20,160)),.quad(control:Vec2(180,60),to:Vec2(340,160))])
                p.layers = [layer("轨迹",0,[guide]),layer("花",1,[shape(rect)]),layer("叶",2,[shape(rect)])]
                if kind == .railEdit {
                    try CurveParticles.create(guide:p.layers[0].id,artwork:p.layers.dropFirst().map(\.id),
                        recipe:.init(total:10,ordered:true,shift:1,interval:3,tangent:true),in:&p)
                }
                let vm = AppModel()
                vm.project = p
                await vm.sendChat(prompt)
                guard let first = vm.pendingStudioReview else { check(false,"L14 no review: "+prompt); continue }
                check(vm.project == p,"L14 proposal is not a mutation")
                vm.finishStudioReview(first,apply:false)
                check(vm.project == p && !vm.history.canUndo,"L14 cancel is side-effect free")
                await vm.sendChat(prompt)
                guard let second = vm.pendingStudioReview else { check(false,"L14 lost second review"); continue }
                vm.finishStudioReview(second,apply:true)
                let copies = Pose(project:vm.project,time:0.5).particleTransforms.values.reduce(0) { $0 + $1.count }
                check(copies == 12 && vm.lastStudioReceipt?.tools == [kind.rawValue],"L14 reviewed live bank")
                vm.undo()
                check(vm.project == p,"L14 one-step undo")
            case .stagger:
                for name in ["提示","提示二","提示三"] {
                    try StageLanes.apply(.note(name:name,text:"字幕",start:0,end:1),in:&p)
                }
            case .balance:
                p = MannequinFixture.project()
                if let bone = p.bones.first {
                    var first = BoneAnimation()
                    first.rotation = Track(keys: [Keyframe(time: 0, value: 0), Keyframe(time: 0.5, value: 14)])
                    var second = BoneAnimation()
                    second.rotation = Track(keys: [Keyframe(time: 0, value: 0), Keyframe(time: 0.5, value: -9)])
                    let a = ActionClip(name: "动作甲", duration: 0.5, bones: [bone.id: first], layers: [:])
                    let b = ActionClip(name: "动作乙", duration: 0.5, bones: [bone.id: second], layers: [:])
                    p.actions = [a, b]
                    p.actionInstances = [
                        ActionInstance(clipID: a.id, name: a.name, start: 0, duration: 0.5, weight: 1, repeats: 1),
                        ActionInstance(clipID: b.id, name: b.name, start: 0.25, duration: 0.5, weight: 1, repeats: 1),
                    ]
                }
            case .ink: p.layers = [layer("星",0,[shape(rect,true)])]
            case .paint:
                let left = Rect(center:Vec2(70,70),size:Vec2(50,50))
                let right = Rect(center:Vec2(135,85),size:Vec2(40,40))
                p.layers = [layer("星",0,[shape(left),shape(right)])]
            case .stamp,.alphaRig,.plates,.reuse:
                var pixels = [UInt8]()
                for y in 0..<32 {
                    for x in 0..<32 {
                        let on = (8..<24).contains(x) && (4..<28).contains(y)
                        pixels.append(contentsOf:on ? [12,23,34,255] : [0,0,0,0])
                    }
                }
                let data = APNGEncoder.encode(frames:[.init(rgba:pixels,width:32,height:32,delayNum:1,delayDen:24)])
                let asset = Asset(name:"纹理",pngBase64:data.base64EncodedString())
                p.assets = [asset]; p.layers.append(Layer(name:"纹理",kind:.image,order:1,assetID:asset.id,bounds:rect))
                if kind == .plates || kind == .reuse {
                    let batch = UUID()
                    for i in 1...3 {
                        if i > 1 { p.layers.append(Layer(name:"素材"+String(i),kind:.image,order:i,assetID:asset.id,bounds:rect)) }
                        if kind == .plates {
                            let identity = PortableMedia.fingerprint(Data([UInt8(i)]))
                            p.layers[i].psdBinding = .init(batch:batch,component:identity,sourceIndex:i-1)
                        } else {
                            p.layers[i].externalMedia = PortableMedia.fingerprint(data)
                        }
                    }
                    if kind == .reuse {
                        let token = String(repeating:"a",count:64)
                        p.layers[1].portableLeaf = token
                        check(!StudioSourceAudit.answer(p).contains(token),"23 do not expose token")
                        var conflict = p
                        conflict.layers[3].externalMedia = PortableMedia.fingerprint(Data([2]))
                        conflict.layers[3].portableLeaf = token
                        check(StudioSourceAudit.pairs(in:conflict).isEmpty,"23 conflicting sources blocked")
                        var mismatch = p
                        mismatch.layers[3].externalMedia = PortableMedia.fingerprint(Data([3]))
                        let first = mismatch
                        let proposal = StudioBatchEdit.command(prompt)!
                        _ = kind.apply(proposal,at:0,in:&mismatch)
                        check(mismatch == first,"23 reject whole batch on mismatched last source")
                    }
                }
            case .seam:
                let other = Rect(center:Vec2(154,82),size:Vec2(60,44))
                p.layers = [layer("星",0,[shape(rect),shape(other)])]
                _ = try ShapeStackEdit.configure(layerID:p.layers[0].id,at:1,operation:.blend,rounding:3,hollow:false,in:&p)
            case .blend:
                let root = Bone(name:"根",head:Vec2(12,90),length:40)
                let middle = Bone(name:"中",parentID:root.id,head:Vec2(40,0),length:40)
                let tip = Bone(name:"手尖",parentID:middle.id,head:Vec2(40,0),length:40)
                p.bones = [root,middle,tip,Bone(name:"左标",head:Vec2(60,40)),Bone(name:"右标",head:Vec2(90,70))]
                _ = try IK.configureChain(tipID:tip.id,count:3,in:&p)
            case .parent:
                p.bones = [Bone(name:"道具",head:Vec2(9,10)),Bone(name:"左手",head:Vec2(20,30)),Bone(name:"右手",head:Vec2(40,50))]
            case .effect:
                var hand = Bone(name:"手腕",head:Vec2(10,10))
                hand.anim.rotation.setKey(time:0,value:0); hand.anim.rotation.setKey(time:1,value:90)
                p.bones = [hand]
            case .matte:
                p.layers += [layer("云",1,[shape(rect)]),layer("月",2,[shape(rect)])]
            case .ramp:
                p.layers[0].anim.x.setKey(time:0.5,value:12)
            default: break
            }
            try ProjectFile.validate(p)
            guard let plan = StudioPhrases.plan(prompt), let a = plan.actions.first, plan.actions.count == 1,
                  a.preset == kind.rawValue, kind.valid(a) else { check(false,"23 phrase " + prompt); continue }
            let entry = StudioDirectory.items.first { $0.id == kind.rawValue }
            if let entry, let wire = StudioDirectory.sample(entry) {
                check(StudioBridge.literal(wire)?.actions == plan.actions,"23 JSON roundtrip " + prompt)
            } else { check(false,"23 missing JSON example " + prompt) }
            var invalid = a; invalid.svg = "<svg/>"
            check(!kind.valid(invalid),"23 canonical fields " + prompt)
            let checked = StudioActions.checkedModelPlan(plan,prompt:prompt)
            let edit = PreparedPlan.baked(checked, project: p, at: 0)
            let epoch = UUID()
            var history = History()
            guard let tx = StudioReview(edit,original:p,epoch:epoch,revision:0,request:prompt,at:0,inChat:true,wasPlaying:false),
                  let next = tx.accept(current:p,time:0,epoch:epoch,revision:0,history:&history) else {
                var scratch = p
                check(false,"23 commit " + prompt + " " + kind.apply(a,at:0,in:&scratch).status + checked.reply)
                continue
            }
            try ProjectFile.validate(next)
            let reopened = try JSONDecoder().decode(Project.self,from:JSONEncoder().encode(next))
            check(next != p && reopened == next && history.undo(current:next,time:0)?.0 == p,"23 reopen + undo " + prompt)
            switch kind {
            case .switchMorph:
                check(next.layers[0].switchChildInterpolation == true &&
                      next.layers[0].anim == p.layers[0].anim && next.layers.dropFirst() == p.layers.dropFirst(),
                      "L01 reviewed commit only changes mode")
            case .rail,.railEdit:
                let bank = next.layers.compactMap { $0.particle?.curve }
                check(bank.count == 2 && bank.allSatisfy { $0.recipe.interval == (kind == .rail ? 3 : 5) &&
                       $0.recipe.shift == (kind == .rail ? 2 : -2) && $0.recipe.ordered == (kind == .rail) },
                       "L14 both artwork tracks inherit signed delay, interval, order")
            case .reuse:
                check(next.layers.dropFirst().allSatisfy { $0.portableLeaf == p.layers[1].portableLeaf } &&
                      next.assets == p.assets,"23 fill leaves only")
            case .plates:
                let eyes = next.layerCompList.first?.visibility
                check(next.layers == p.layers && eyes?[p.layers[0].id] == true && eyes?[p.layers[1].id] == true &&
                      eyes?[p.layers[2].id] == false && eyes?[p.layers[3].id] == true,"23 isolate within the batch")
            case .stagger:
                check(next.layers.first(where:{ $0.name == "提示二" })?.stageLane?.span?.start == next.frameClock.seconds(8),"23 stagger")
            case .balance: check(next.actionInstanceList[1].weight == 0.4 && next.actionList == p.actionList,"23 preserve sources")
            case .ink: check(next.layers[0].art?.shapes[0].ink?.stops.count == 4,"23 pressure anchors")
            case .bend: check(next.layers[0].art?.shapes[0].commands.count == 33,"23 all four edges")
            case .pins: check(next.layers[0].overlayPins.count == 4,"23 overlay pins")
            case .effect: check(next.layers[0].effectSettings.key(.blur,at:1)?.radius == 12,"23 driven blur")
            case .parent: check(next.bones[0].parentCuts?.count == 3,"23 handoffs")
            case .matte: check(next.layers.prefix(2).allSatisfy { $0.maskStencils.count == 1 },"23 mask copies")
            case .notes: check(next.markersList.count == 5,"23 local marks")
            case .ramp: check(next.layers[0].anim.x.keys.first?.time == 0.75,"23 frame map")
            case .orbit:
                let mid = next.camera.multiplane?.focus.value(at:0.5) ?? 0
                check(abs(mid-7.5) < 1e-7,"23 focus in diopters")
            case .blend:
                let id = next.bones[2].ikTargetID!
                let handle = next.bone(id)!
                check(Pose(project:next,time:1).boneHead(handle).distance(to:Vec2(90,70)) < 0.001,"23 blend final target")
            case .alphaRig: check(next.layers[1].boundBoneIDs.count >= 3,"23 alpha skeleton")
            case .stamp: check((next.layers[0].art?.shapes.count ?? 0)>1,"23 baked stamp")
            case .seam: check(next.layers[0].art != p.layers[0].art,"23 radius animation")
            case .cage: check(next.layers[0].warpCage?.keys.count == 2,"23 cage source + pose")
            case .paint: check(next.layers[0].art?.shapes.map(\.fillHex) == ["#2196F3","#FFE045"],"23 two seeds")
            }
            proven.insert(kind.rawValue)
        }
        for bad in ["子画稿补间 口型","子画稿补间 口型 开启 2","子画稿补间 口型 随机","曲线粒子 轨迹 花,花 8 顺序 1 2 随向","曲线粒子 轨迹 花,叶 1 顺序 1 2 随向",
                    "粒子节拍 轨迹·粒子 12 随机 -1 0 固定","粒子节拍 轨迹·粒子 12 顺序 0 1 固定 2 0,0,nan,0,0,0",
                    "沿线笔压 星 0 1,nan #000000 #121212","网格多钉 星 2 2 2 1,1,1 1,2,3","分段变速 星 0,0 4,0 8,8","区间审片 timeline 0 45 0 空"] {
            check(StudioBatchEdit.command(bad) == nil,"23 reject " + bad)
        }
        var unchanged = base
        let broken = StudioBatchEdit.command("叠加针场 星 隔 120 60,70 5000,5000")!
        let rejected = StudioBatchEdit.pins.apply(broken,at:0,in:&unchanged)
        check(unchanged == base && rejected.status.hasPrefix("bad "),"23 late failure is atomic")
        let workflow = StudioWorkflow.parse("制作流程：细分弯曲 星 0 横 25 6；沿线笔压 星 0 2,7,2 #2145C0 #EB6454")
        check(workflow?.actions.count == 2,"23 two-step recipe")
        for bad in ["制作流程：导出 MP4","制作流程：打开面板 协作审片台","制作流程：区间审片 timeline 0 6 2 检查；撤销"] {
            check(StudioWorkflow.parse(bad)?.actions.isEmpty == true,"23 refuse mixed workflow")
        }
        await checkWorkflowGuides(base)
        let svg = SVGScene.Motion(tag:"animateTransform",attrs:["attributeName":"transform","type":"translate","calcMode":"paced","dur":"2s","values":"0 0;3 4;3 19"])
        check(svg?.times == [0,0.25,1],"23 SMIL arc timing")
        let shutter = FilmExposure(angle:180,samples:8,grain:0,profile:.triangle)
        let stamps = try FilmExposureRenderer.times(project:base,time:1,recipe:shutter)
        check(abs(stamps[0]+stamps[7]-2)<1e-9 && stamps[0] > 1-0.008,"23 inverse shutter CDF")
        let rolling = StudioWorkflow.all.first { $0.id == "R17" }!
        let rigid = StudioPhrases.plan(rolling.prompt)!.actions[0]
        var disc = base
        // Use the actual expanded artwork bounds: VectorArt includes a
        // 1 px margin even without a stroke. The hand-written 115 offset
        // put this proxy outside the canvas; the solver correctly rejected it.
        let b = disc.layers[0].bounds
        let radius = max(b.width,b.height)/2
        disc.layers[0].anim.y.setKey(time:0,value:disc.canvasHeight-b.center.y-radius-0.5)
        var frictionless = disc
        let baked = StudioDynamics.rigid.apply(rigid,at:0,in:&disc)
        var zero = rigid; zero.moveX = 0
        let unspun = StudioDynamics.rigid.apply(zero,at:0,in:&frictionless)
        check(!baked.status.hasPrefix("bad") && !unspun.status.hasPrefix("bad"), "23 both contact solves succeed")
        check(disc.layers[0].anim.rotation.value(at:1) > 1 && frictionless.layers[0].anim.rotation.value(at:1) == 0,
              "23 only the circle with friction gains positive spin")
        let cloth = StudioWorkflow.all.first { $0.id == "R18" }!
        let tear = StudioPhrases.plan(cloth.prompt)!.actions[0]
        check(StudioDynamics.Arguments(.cloth,tear)?.clothSettings?.releaseInterval == 2,"23 progressive cloth settings")
        let manifest = StudioRenderPlan.localPlan("生成批渲染清单 0到23帧 静音 每10帧 附加tiff16")!
        let jobs = try StudioRenderPlan.recipe(manifest.actions[0],in:base)
        let json = try JSONSerialization.jsonObject(with:Data(jobs.manifest().utf8)) as? [String:Any]
        let rows = json?["jobs"] as? [[String:Any]]
        check(rows?.count == 8 && rows?[4]["last"] as? Int == 23,"23 segmented manifest tail")
        let square = [Vec2(0,0),Vec2(80,0),Vec2(0,80),Vec2(80,80)]
        var shifted = square.map { $0+Vec2(12,6) }
        shifted[3] += Vec2(20,11)
        let fit = try MotionTracking.consensus(square,shifted,weights:[1,1,1,1],pixels:Vec2(1,1),at:2)
        check(fit.excluded == 3 && fit.worst < 1e-6,"23 exclude unique outlier")
        let strict = try? MotionTracking.similarity(square,shifted,weights:[1,1,1,1],pixels:Vec2(1,1),at:2)
        check(strict == nil,"23 strict fit retained")
        for command in ["导出 EXR ACEScg PIZ 范围0到12帧","导出 PNG P3 16位 范围0到12帧"] {
            guard let request = StudioSequence.plan(command)?.actions.first else { check(false,command); continue }
            var changed = request; changed.to = 11
            check(request.text == "range" && request.from == 0 && request.to == 12 &&
                  !StudioSequence.matches(changed,request),"23 sequence endpoints")
        }
        let request = StudioDiscovery.localPlan("检查来源冲突")
        check(request?.actions.first?.shape == "source_audit" && StudioSourceAudit.answer(base).contains("PSD"),"23 local preflight")
        return proven
    }
}

extension StudioChatTests {
    @MainActor private static func imageStamp25(_ base:Project) async throws {
        let data = APNGEncoder.encode(frames:[.init(rgba:[255,0,0,255,0,0,255,128],width:2,height:1,delayNum:1,delayDen:24)])
        let asset = Asset(name:"印模",pngBase64:data.base64EncodedString())
        var original = base
        original.assets = [asset]
        original.layers.append(Layer(name:"印模",kind:.image,order:1,assetID:asset.id,
                                     bounds:Rect(minX:10,minY:10,maxX:42,maxY:26)))
        let guide = StudioDeviceBrief.make(prompt:"用印模做原色印章",context:PlannerContext(project:original))
        check(guide?.instructions.contains("stamp_image:") == true && guide?.instructions.contains("color32") == true &&
              guide?.instructions.contains("alpha64") == true,
              "D10 device planner can request the full-color brush")
        let samples = ["印模 color32 96,90,1.5 原色 220,122,1",
                       "印模 alpha16 48,0,1 #1133CC 168,140,1 222.24,140,0.5",
                       "印模 dark8 48 #2266FF 168,140",
                       "印模 alpha64 96 #AABBCC 32,40"]
        for (i,text) in samples.enumerated() {
            let phrase = "图像印章 星 " + text
            let json = "工具调用 {\"request\":\"\(phrase)\",\"actions\":[{\"preset\":\"stamp_image\",\"target\":\"星\",\"text\":\"\(text)\"}]}"
            let vm = AppModel()
            vm.project = original
            await vm.sendChat(phrase)
            guard let first = vm.pendingStudioReview else { check(false,"D10 missing image brush proposal"); continue }
            check(vm.project == original && !vm.history.canUndo,"D10 must not stamp before approval")
            vm.finishStudioReview(first,apply:false)
            check(vm.project == original && !vm.history.canUndo,"D10 cancel")
            var accepted:Project?
            for prompt in [phrase,json] {
                await vm.sendChat(prompt)
                guard let review = vm.pendingStudioReview else { check(false,"D10 image stamp route: " + prompt); continue }
                vm.finishStudioReview(review,apply:true)
                let result = vm.project
                check(vm.history.undoStack.count == 1 && vm.lastStudioReceipt?.tools == ["stamp_image"],"D10 one approved edit")
                check(result.assets == original.assets && result.layers[1] == original.layers[1],"D10 source is untouched")
                let marks = Array((result.layers[0].art?.shapes ?? []).dropFirst())
                if marks.count == (i == 1 ? 4 : 2) {
                    if i == 0 {
                        check(marks.map(\.fillHex) == ["#FF0000","#0000FF"] && abs(marks[1].opacity-128.0/255) < 1e-8,"D10 source hue and opacity")
                        let top = Rect.bounding(points:marks[0].commands.compactMap(\.endPoint))
                        check(top.center.distance(to:Vec2(220,98)) < 1e-6 && abs(top.width-48) < 1e-6,"D10 preserves aspect and rotates")
                    } else if i == 1 {
                        let second = Rect.bounding(points:marks.suffix(2).flatMap { $0.commands.compactMap(\.endPoint) })
                        check(marks.allSatisfy { $0.fillHex == "#1133CC" } && abs(second.width-27.84) < 1e-6 &&
                              second.center.distance(to:Vec2(222.24,140)) < 1e-6,"D10 pressure and spacing")
                    } else if i == 3 {
                        check(review.report.items.first?.status.contains("64×32") == true &&
                              marks.allSatisfy { $0.fillHex == "#AABBCC" } &&
                              abs(marks[0].opacity-1) < 1e-8 && abs(marks[1].opacity-128.0/255) < 1e-8,
                              "D10 alpha64 preserves aspect, requested tint and source transparency")
                    } else {
                        check(abs(marks[0].opacity - 201.0/255) < 1e-8 && abs(marks[1].opacity - 119.0/255) < 1e-8,
                              "D10 alpha-weighted darkness")
                    }
                } else { check(false,"D10 wrong dab count: \(marks.count)") }
                let reopened = try ProjectFile.decode(JSONEncoder().encode(result))
                check(reopened == result,"D10 editable image dabs survive reopen")
                if let accepted { check(result == accepted,"D10 wire and chat agree") }
                else { accepted = result }
                vm.undo()
                check(vm.project == original,"D10 one-step undo")
            }
        }
        for invalid in ["color32 96 #AABBCC 32,40","alpha32 96 原色 32,40","alpha128 96 #AABBCC 32,40",
                        "color16 96 原色 1,2,0.2 3,4","alpha8 96,361,1 #AABBCC 2,2",
                        "dark16 96,10,0 #AABBCC 2,2","dark32 96 #AABBCC 3,4,nan"] {
            check(StudioBatchEdit.command("图像印章 星 印模 " + invalid) == nil,"D10 reject " + invalid)
        }
    }
}

extension StudioChatTests {
    @MainActor private static func inkKnots25(_ base:Project) async throws {
        let vm = AppModel()
        let drawing = VectorShape(fillHex:"#00000000",strokeHex:"#222222",strokeWidth:2,
                                  commands:Shapes.line(Vec2(20,120),Vec2(340,120)))
        let art = VectorArt(shapes:[drawing])
        var source = base
        source.layers = [Layer(name:"线稿",kind:.vector,art:art,bounds:art.bounds)]
        vm.project = source
        let guide = StudioDeviceBrief.make(prompt:"把线稿改成多色笔锋",context:PlannerContext(project:source))
        check(guide?.instructions.contains("ink_profile:") == true && guide?.instructions.contains("布点@12") == true,
              "D09 device planner can request the native profile")
        let first = "沿线笔压 线稿 0 布点 0,2,#110000 0.3,40,#FF660080 1,2,#000011"
        let second = "0 布点@24 0,2,#110000 0.3,8,#00FF00 1,2,#000011"
        let literal = "工具调用 {\"request\":\"沿线笔压 线稿 \(second)\",\"actions\":[{\"preset\":\"ink_profile\",\"target\":\"线稿\",\"text\":\"\(second)\"}]}"
        await vm.sendChat(first)
        guard let review = vm.pendingStudioReview else { check(false,"D09 profile proposal missing"); return }
        check(vm.project == source && !vm.history.canUndo,"D09 no early topology mutation")
        vm.finishStudioReview(review,apply:true)
        let mid = vm.project
        guard let s = mid.layers[0].art?.shapes.first, s.commands.count == 3 else {
            check(false,"D09 missing editable knot"); return
        }
        check(s.commands[1].endPoint == Vec2(116,120) && s.ink?.stop(1,on:s,at:nil).hex == "#FF660080","D09 exact peak and transparency")
        await vm.sendChat(literal)
        guard let keyed = vm.pendingStudioReview else { check(false,"D09 tool JSON key missing"); return }
        vm.finishStudioReview(keyed,apply:true)
        let result = vm.project
        let profile = result.layers[0].art?.shapes.first?.ink
        check(profile?.stops.count == 6 && profile?.stop(1,on:s,at:0.5).width == 24 &&
              profile?.stop(1,on:s,at:1).hex == "#00FF00","D09 native ink samples in two reviewed edits")
        let reopened = try ProjectFile.decode(JSONEncoder().encode(result))
        check(reopened == result && vm.history.undoStack.count == 2,"D09 reopened keyed pressure")
        vm.undo(); check(vm.project == mid,"D09 undo key only")
        vm.undo(); check(vm.project == source,"D09 undo topology")
        for bad in ["布点 0.1,2,#112233 1,2,#445566", "布点@-1 0,2,#112233 1,2,#445566",
                    "布点 0,2,#112233 0,7,#000000 1,2,#445566", "布点 0,2,#1234567 1,2,#445566"] {
            check(StudioBatchEdit.command("沿线笔压 线稿 0 "+bad) == nil,"D09 invalid pressure input")
        }
    }
}


extension StudioChatTests {
    @MainActor static func maskOpacity28() async throws {
        let vm = AppModel()
        var project = Project(name:"蒙版强度")
        let bounds = Rect(center:Vec2(100,85),size:Vec2(120,90))
        let art = VectorArt(shapes:[VectorShape(fillHex:"#334466",strokeHex:nil,strokeWidth:0,commands:Shapes.rect(bounds))])
        project.layers = ["星","云","月"].enumerated().map {
            Layer(name:$0.element,kind:.vector,order:$0.offset,art:art,pivot:art.bounds.center,bounds:art.bounds)
        }
        vm.project = project
        for value in ["-0.01","1.01","NaN","inf"] {
            check(StudioBatchEdit.command("分发蒙版 月 星,云 " + value + " normal") == nil,
                  "L09 refuse invalid opacity " + value)
        }
        for value in ["0","0.0001","1"] {
            let prompt = "分发蒙版 月 星,云 " + value + " normal"
            await vm.sendChat(prompt)
            guard let preview = vm.pendingStudioReview else {
                check(false,"L09 composer did not stage " + prompt)
                continue
            }
            check(vm.project == project,"L09 preview leaves document unchanged")
            vm.finishStudioReview(preview,apply:true)
            let reopened = try ProjectFile.decode(JSONEncoder().encode(vm.project))
            let opacity = Double(value)!
            let entry = MaskStencil(source:project.layers[2].id,opacity:opacity)
            check(reopened == vm.project && reopened.layers.prefix(2).allSatisfy { $0.maskStencils == [entry] },
                  "L09 exact opacity persisted " + value)
            check(MaskStencil.coverage([entry]) { _ in 1 } == opacity,"L09 opacity coverage " + value)
            vm.undo()
            check(vm.project == project,"L09 both masks undo in one step")
        }
    }
}

extension StudioChatTests {
    @MainActor static func maskExpand28() async throws {
        var p = Project(name:"外扩")
        p.canvasWidth = 160; p.canvasHeight = 96; p.duration = 1; p.fps = 24
        let bounds = Rect(minX:40,minY:20,maxX:110,maxY:76)
        let art = VectorArt(shapes:[VectorShape(fillHex:"#334466",strokeHex:"#EEFFFF",strokeWidth:6,commands:Shapes.rect(bounds))])
        p.layers = ["月","云","日光","窗","星","夜景"].enumerated().map {
            Layer(name:$0.element,kind:.vector,order:$0.offset,art:art,pivot:art.bounds.center,bounds:art.bounds)
        }
        let source = p.layers[0], target = p.layers[2]
        let folder = try GroupCompositeEdit.create(name:"天光",members:Array(p.layers.prefix(3).map(\.id)),in:&p)
        let prompt = "蒙版堆栈 日光 窗 添加:正常:1:外扩一像素；联动组蒙版 天光 隐藏全部 月:隐加:排除描边:外扩一像素,云:豁免"
        let expected = try PlanParser.parse(#"""
        {"actions":[
            {"preset":"mask_stack","target":"日光","switchTo":"窗","text":"add:normal:1:expand"},
            {"preset":"group_mask_members","target":"天光","shape":"hide","switchTo":"月:addHidden:fill:expand,云:skip"}
        ]}
        """#)
        let local = try await builtin(prompt,p)
        check(local.actions == expected.actions && expected.actions.count == 2,"L09 mask expansion wire matches local")
        check(StudioActions.checkedModelPlan(expected,prompt:prompt).actions.count == 2,"L09 accept explicit expansion")
        let plain = prompt.replacingOccurrences(of:":外扩一像素",with:"")
        check(StudioActions.checkedModelPlan(expected,prompt:plain).actions.isEmpty,"L09 no expansion by invention")
        for bad in ["联动组蒙版 天光 隐藏全部 月:豁免:外扩一像素","联动组蒙版 天光 隐藏全部 月:组轮廓隐加:外扩一像素",
                    "蒙版堆栈 日光 窗 添加:正常:1:外扩一像素:外扩一像素","蒙版堆栈 日光 窗 添加:正常:1:外扩一像素:排除描边"] {
            let plan = try await builtin(bad,p)
            check(plan.actions.isEmpty,"L09 refuse unsupported or duplicate option " + bad)
        }
        let vm = AppModel(); vm.project = p
        await vm.sendChat(prompt)
        guard let trial = vm.pendingStudioReview else { check(false,"L09 expansion preview missing"); return }
        check(vm.project == p && trial.proposed != p,"L09 mask expansion not committed before confirmation")
        vm.finishStudioReview(trial,apply:false)
        check(vm.project == p && !vm.history.canUndo,"L09 mask expansion cancelled cleanly")
        await vm.sendChat(prompt)
        guard let review = vm.pendingStudioReview else { check(false,"L09 mask confirmation missing"); return }
        vm.finishStudioReview(review,apply:true)
        let opened = try ProjectFile.decode(JSONEncoder().encode(vm.project))
        let entries = opened.renderOrder.first { $0.id == target.id }?.maskStencils ?? []
        check(opened == vm.project && opened.layer(source.id)?.art == source.art &&
              entries.map { $0.expandPixel == true } == [true,true] &&
              entries.map { $0.excludeStrokes == true } == [true,false],"L09 both masks reopened, original art intact")
        let report = try editorialInspection("检查蒙版堆栈",in:opened,at:0)
        check(report.contains("月:隐加:排除描边:外扩一像素") && report.contains(":expand（外扩一像素）"),"L09 expansion readback")
        for intent in ["取消外扩","外扩一像素"] {
            await vm.sendChat("联动组蒙版 天光 " + intent + " 月")
            guard let toggle = vm.pendingStudioReview else { check(false,"L09 missing " + intent); return }
            vm.finishStudioReview(toggle,apply:true)
            let changed = vm.project.layer(folder)?.memberMask?.rules
            check((changed?.first?.expandPixel == true) == (intent == "外扩一像素") && changed?.first?.excludeStrokes == true &&
                  changed?.last?.role == .skip && vm.project.layer(target.id) == opened.layer(target.id),"L09 single rule toggle " + intent)
        }
        check(vm.project == opened,"L09 expansion toggle restores exact project")
        vm.undo(); vm.undo(); vm.undo()
        check(vm.project == p && !vm.history.canUndo,"L09 full compound undo")
        await vm.sendChat("分发蒙版 窗 星,夜景 0.5 invert 外扩一像素")
        guard let batch = vm.pendingStudioReview else { check(false,"L09 distribute expansion missing"); return }
        vm.finishStudioReview(batch,apply:true)
        for name in ["星","夜景"] {
            let entry = vm.project.layers.first { $0.name == name }?.maskStencils.first
            check(entry?.expandPixel == true && entry?.inverted == true && entry?.opacity == 0.5,"L09 distribute " + name)
        }
        vm.undo()
        check(vm.project == p,"L09 distribution rollback")
    }
}

extension StudioChatTests {
    @MainActor static func compositedMask39() async throws {
        var base = Project(name:"组合成蒙版")
        base.canvasWidth = 160; base.canvasHeight = 96; base.duration = 1; base.fps = 24
        let box = Rect(minX:16,minY:18,maxX:130,maxY:76)
        let art = VectorArt(shapes:[VectorShape(fillHex:"#114488",commands:Shapes.rect(box))])
        base.layers = ["左","右","背景","目标"].enumerated().map {
            Layer(name:$0.element,kind:.vector,order:$0.offset,art:art,pivot:art.bounds.center,bounds:art.bounds)
        }
        let ids = base.layers.map(\.id), target = ids[3]
        let inner = try GroupCompositeEdit.create(name:"内组",members:Array(ids.prefix(2)),in:&base)
        let outer = try GroupCompositeEdit.create(name:"外组",members:[inner,ids[2]],in:&base)
        try GroupCompositeEdit.apply(target:inner,isolate:true,blend:.normal,opacity:0.45,at:0,in:&base)
        let member = "联动组蒙版 外组 隐藏全部 内组:组合成隐加"
        let direct = "蒙版堆栈 目标 外组 添加:反相:0.6:组合成:外扩一像素"
        let prompt = member + "；" + direct
        let expected = try PlanParser.parse(#"""
        {"actions":[
            {"preset":"group_mask_members","target":"外组","shape":"hide","switchTo":"内组:compositeAddHidden"},
            {"preset":"mask_stack","target":"目标","switchTo":"外组","text":"add:invert:0.6:composite:expand"}
        ]}
        """#)
        let offline = try await builtin(prompt,base)
        check(expected.actions.count == 2 && offline.actions == expected.actions,"L09 both alpha operations have exact JSON/local tool parity")
        check(StudioActions.checkedModelPlan(expected,prompt:prompt).actions == expected.actions,"L09 strict model admission keeps explicit alpha operations")
        check(StudioActions.checkedModelPlan(expected,prompt:"帮我把背景弄好看").actions.isEmpty,"L09 provider cannot invent a composed alpha operation")
        var altered = expected
        altered.actions[1].text = "add:invert:0.6"
        check(StudioActions.checkedModelPlan(altered,prompt:prompt).actions.isEmpty,"L09 provider cannot silently replace full alpha by a raw stencil")
        altered.actions.removeFirst()
        check(StudioActions.checkedModelPlan(altered,prompt:direct).actions.isEmpty,"L09 provider cannot silently downgrade a standalone request")
        altered.actions.removeAll()
        check(StudioActions.checkedModelPlan(altered,prompt:direct).reply.contains("组合成蒙版"),"L09 provider cannot silently omit the request")
        for invalid in [member+":排除描边",direct+":排除描边",direct+":组合成"] {
            let plan = try await builtin(invalid,base)
            check(plan.actions.isEmpty,"L09 unsafe group outline option rejected: " + invalid)
        }
        let vm = AppModel(); vm.project = base
        await vm.sendChat(prompt)
        guard let first = vm.pendingStudioReview else { check(false,"L09 nested edit must reach review"); return }
        check(vm.project == base && first.proposed != base,"L09 reviewed snapshot not yet committed")
        vm.finishStudioReview(first,apply:false)
        check(vm.project == base && !vm.history.canUndo,"L09 cancel did not change either group")
        await vm.sendChat(prompt)
        guard let second = vm.pendingStudioReview else { check(false,"L09 repeat must be reviewable"); return }
        vm.finishStudioReview(second,apply:true)
        let opened = try ProjectFile.decode(JSONEncoder().encode(vm.project))
        let graph = try CompositeMaskGraph.plan(opened)
        let stencil = opened.layer(target)?.maskStencils.first
        check(opened == vm.project && graph.order == [inner,outer] &&
              opened.layer(outer)?.memberMask?.rules.first?.role == .compositeAddHidden &&
              stencil?.composited == true && stencil?.expandPixel == true &&
              stencil?.inverted == true && stencil?.opacity == 0.6,
              "L09 reviewed native result serializes both linked stages, inverted weight and expansion")
        let readback = try editorialInspection("检查蒙版堆栈",in:opened,at:0)
        check(readback.contains("组合成隐加") && readback.contains("组合成 Alpha"),"L09 inspection names both stencil forms")
        vm.undo()
        check(vm.project == base && !vm.history.canUndo,"L09 one undo restores both original authoring scopes")

        var sharp = base
        sharp.camera.multiplane = MultiplaneCamera(aperture:0,perspective:1)
        for (id,metres) in [(ids[0],6.0),(ids[1],15.0),(ids[2],9.0),(target,12.0)] {
            sharp.layers[sharp.layerIndex(id)!].planeDistance = metres
        }
        let sharpPrompt = member + "；" + "蒙版堆栈 目标 外组 添加:反相:0.6:组合成"
        vm.project = sharp
        await vm.sendChat(sharpPrompt)
        guard let projected = vm.pendingStudioReview else { check(false,"sharp projected masks should be reviewable from chat"); return }
        let projectedGraph = try CompositeMaskGraph.plan(projected.proposed)
        let projectedPose = Pose(project:projected.proposed,time:0)
        check(vm.project == sharp && projectedGraph.usesProjectedMattes &&
              projectedGraph.order == [inner,outer] &&
              projectedPose.depthPlanes?[ids[0]]?.distance == 6 &&
              projectedPose.depthPlanes?[target]?.distance == 12,
              "review uses separate physical source and target planes")
        vm.finishStudioReview(projected,apply:true)
        check(vm.project == projected.proposed && vm.history.undoStack.count == 1 &&
              vm.lastStudioReceipt?.tools == ["group_mask_members","mask_stack"],"projected nested mask commits exactly one change")
        vm.undo()
        check(vm.project == sharp && !vm.history.canUndo,"projected mask undo keeps the original camera")
        await vm.sendChat(prompt)
        check(vm.project == sharp && vm.pendingStudioReview == nil && !vm.history.canUndo,
              "pixel expansion fails closed on projected composite")
        var blur = sharp
        blur.camera.multiplane?.aperture = 8
        vm.project = blur
        await vm.sendChat(sharpPrompt)
        if let gaussian = vm.pendingStudioReview {
            let graph = try CompositeMaskGraph.plan(gaussian.proposed)
            check(graph.usesGaussianMatte && graph.order == [inner,outer] && vm.project == blur,
                  "new Gaussian depth mask chain previews without document changes")
            vm.finishStudioReview(gaussian,apply:false)
        } else { check(false,"legacy Gaussian aperture should allow a composed matte") }
        blur.camera.multiplane?.photoDefocus = PhotographicDefocus(focalMM:50,fNumber:4,sensorMM:36)
        vm.project = blur
        await vm.sendChat(sharpPrompt)
        check(vm.project == blur && vm.pendingStudioReview == nil && !vm.history.canUndo,
              "photographic aperture still fails closed before review")
    }
}

extension StudioChatTests {
    @MainActor static func particleMatte42() async throws {
        var base = Project(name:"动态粒子蒙版")
        base.canvasWidth = 160; base.canvasHeight = 96; base.duration = 1; base.fps = 24
        let ink = VectorArt(shapes:[VectorShape(fillHex:"#FF9944",commands:Shapes.circle(center:.zero,r:16),opacity:0.65)])
        var settings = ParticleSettings()
        settings.kind = "confetti"; settings.count = 2; settings.twinkle = false
        settings.areaW = 160; settings.areaH = 96; settings.spin = 0
        settings.sizeMin = 1; settings.sizeMax = 1; settings.drift = Vec2(48,0)
        settings.scatterPoints = [Vec2(38,46),Vec2(49,46)]
        var mist = Layer(name:"雾粒",kind:.particle,order:1,art:ink,bounds:ink.bounds,particle:settings)
        mist.anim.opacity.setKey(time:0,value:0.45)
        let rain = Layer(name:"雨粒",kind:.particle,order:3,art:ink,bounds:ink.bounds,particle:settings)
        let box = VectorArt(shapes:[VectorShape(fillHex:"#164189",commands:Shapes.rect(.init(minX:10,minY:10,maxX:70,maxY:70)))])
        let cut = Layer(name:"窗",kind:.vector,order:0,visible:false,art:box,bounds:box.bounds)
        let leaf = Layer(name:"陪衬",kind:.vector,order:2,visible:false,art:box,bounds:box.bounds)
        base.layers = [cut,mist,leaf,rain]
        let source = try GroupCompositeEdit.create(name:"雾源",members:[mist.id,leaf.id],in:&base)
        let prompt = "蒙版堆栈 雨粒 雾源 添加:反相:0.7:组合成；蒙版堆栈 雾粒 窗 添加:正常:1"
        let vm = AppModel(); vm.project = base
        await vm.sendChat(prompt)
        guard let review = vm.pendingStudioReview else { check(false,"particle composed target/source chat must review"); return }
        check(vm.project == base && review.proposed != base,"particle matte not committed before review")
        vm.finishStudioReview(review,apply:true)
        let copy = try ProjectFile.decode(JSONEncoder().encode(vm.project))
        let plan = try CompositeMaskGraph.plan(copy)
        check(plan.order == [source] && plan.particleLayers == Set([mist.id,rain.id]),"chat scoped both authored particle layers")
        check(copy.layer(rain.id)?.maskStencils == [.init(source:source,inverted:true,opacity:0.7,composited:true)] &&
              copy.layer(mist.id)?.maskStencils == [.init(source:cut.id)] &&
              copy.layer(mist.id)?.art == ink,"preserve authored sprite and exact group/raw alpha chain")
        var shouldStay = copy
        do {
            try MaskStackEdit.apply(.clear(target:rain.id),in:&shouldStay)
            check(false,"don't strand a sub-layer's dependent particle mask by unlinking its only consumer")
        } catch CompositeMaskGraph.Problem.particle {
            check(shouldStay == copy,"dependent particle scope abort is atomic")
        }
        try MaskStackEdit.apply(.clear(target:mist.id),in:&shouldStay)
        try MaskStackEdit.apply(.clear(target:rain.id),in:&shouldStay)
        check(shouldStay == base,"clearing inner mask first successfully returns to ordinary particles")
        vm.undo()
        check(vm.project == base && !vm.history.canUndo,"both alpha edits undo as one reviewed operation")
    }
}

extension StudioChatTests {
    @MainActor static func curveParticleMatte420() async throws {
        var base = Project(name:"曲线粒子深层蒙版")
        base.canvasWidth = 160; base.canvasHeight = 96; base.duration = 1; base.fps = 24
        func layer(_ name:String, _ order:Int, _ art:VectorArt) -> Layer {
            Layer(name:name,kind:.vector,order:order,visible:false,art:art,pivot:art.bounds.center,bounds:art.bounds)
        }
        let rail = layer("轨迹",0,VectorArt(shapes:[VectorShape(fillHex:"#00000000",strokeHex:"#A0A0A0",strokeWidth:1,
            commands:[.move(Vec2(30,64)),.quad(control:Vec2(75,10),to:Vec2(120,64))])]))
        let flower = layer("花",1,VectorArt(shapes:[VectorShape(fillHex:"#DDAA33",commands:Shapes.circle(center:.zero,r:9),opacity:0.6)]))
        let leaf = layer("叶",2,VectorArt(shapes:[VectorShape(fillHex:"#DD3300",commands:Shapes.circle(center:.zero,r:7),opacity:0.8)]))
        let block = VectorArt(shapes:[VectorShape(fillHex:"#2277CC",commands:Shapes.rect(.init(minX:12,minY:12,maxX:148,maxY:84)))])
        let raw = layer("窗",3,block)
        var target = layer("目标",4,block); target.visible = true
        base.layers = [rail,flower,leaf,raw,target]
        let vm = AppModel(); vm.project = base
        await vm.sendChat("曲线粒子 轨迹 花,叶 4 顺序 -2 3 随向 7 24,0,0,0,0,12")
        guard let creation = vm.pendingStudioReview else { check(false,"curve bank creation must review"); return }
        vm.finishStudioReview(creation,apply:true)
        let bankProject = vm.project
        guard let bank = bankProject.layers.first(where:{ $0.tags.contains(CurveParticles.groupTag) }) else {
            check(false,"created an actual editable bank"); return
        }
        let emitters = bankProject.layers.filter { $0.parentID == bank.id && $0.particle?.curve != nil }
        check(emitters.count == 2 && vm.lastStudioReceipt?.tools == ["curve_particles"],"real chat created two scheduled emitters")
        guard let first = emitters.first else { return }
        let prompt = "隔离合成 \(bank.name) 正常 0秒 不透明度0.65；蒙版堆栈 目标 \(bank.name) 添加:正常:0.8:组合成；蒙版堆栈 \(first.name) 窗 添加:正常:0.9"
        await vm.sendChat(prompt)
        guard let preview = vm.pendingStudioReview else { check(false,"bank alpha workflow must review"); return }
        check(vm.project == bankProject && preview.proposed != bankProject,"bank/outer/raw clip proposal waits for confirmation")
        vm.finishStudioReview(preview,apply:false)
        check(vm.project == bankProject,"cancel left the full bank unchanged")
        await vm.sendChat(prompt)
        guard let accepted = vm.pendingStudioReview else { check(false,"repeat bank alpha workflow must review"); return }
        vm.finishStudioReview(accepted,apply:true)
        let masked = try ProjectFile.decode(JSONEncoder().encode(vm.project))
        let plan = try CompositeMaskGraph.plan(masked)
        check(masked == vm.project && plan.order == [bank.id] && plan.particleLayers == Set(emitters.map(\.id)) &&
              masked.layer(target.id)?.maskStencils.first?.source == bank.id &&
              masked.layer(first.id)?.maskStencils.first?.source == raw.id,
              "single confirmed native edit resolves both curve emitters and their nested clips after reload")
        if let guide = masked.layers.first(where:{ $0.parentID == bank.id && $0.tags.contains(CurveParticles.guideTag) }) {
            var impossible = masked, remove = ActionSpec()
            remove.preset = "remove"; remove.target = guide.name
            let result = ActionApplier.applyScene(remove,project:&impossible,at:0)
            check(impossible == masked && result?.status.hasPrefix("bad matte removal: ") == true,
                  "AI cannot remove a guide a scoped bank still needs")
        }
        let before = Pose(project:masked,time:masked.frameClock.seconds(5)).particleTransforms
        await vm.sendChat("粒子节拍 \(bank.name) 6 随机 1 2 固定 42 0,24,0,0,0,6")
        guard let timing = vm.pendingStudioReview else { check(false,"scoped bank can still be edited using chat"); return }
        vm.finishStudioReview(timing,apply:true)
        let after = Pose(project:vm.project,time:masked.frameClock.seconds(5)).particleTransforms
        check(after.values.reduce(0){ $0+$1.count } == 6 && after != before &&
              vm.project.layer(bank.id)?.childIDs == bank.childIDs &&
              vm.project.layer(target.id)?.maskStencils == masked.layer(target.id)?.maskStencils &&
              vm.lastStudioReceipt?.tools == ["curve_particles_edit"],
              "changing held cadence and lifetime keeps the masked bank's identity and references")
        vm.undo()
        check(vm.project == masked,"one undo restores exact masked motion")
        vm.undo()
        check(vm.project == bankProject,"second undo restores original unmasked bank")
        vm.undo()
        check(vm.project == base && !vm.history.canUndo,"final undo restores original authored inputs")
    }
}

extension StudioChatTests {
    @MainActor static func textMatteAgent() async throws {
        let checksBefore = total, failuresBefore = failures.count
        let bounds = Rect(minX:12,minY:8,maxX:96,maxY:72)
        var p = Project(name:"文字蒙版工具")
        p.canvasWidth = 160; p.canvasHeight = 96; p.fps = 24; p.duration = 1; p.transparentBackground = true
        func title(_ name:String,_ text:String,_ order:Int,_ color:String) -> Layer {
            var row = Layer(name:name,kind:.text,order:order,pivot:bounds.center,bounds:bounds,
                            text:TextSpec(text:text,fontSize:56,colorHex:color))
            row.anim.x.setKey(time:0,value:0,easing:.linear)
            row.anim.x.setKey(time:0.5,value:28)
            return row
        }
        let main = title("文字来源","HI",0,"#FFFFFF")
        var helper = title("辅助文字","NO",1,"#FFFFFF")
        helper.visible = false
        let target = title("红字","HI",2,"#FF0000")
        p.layers = [main,helper,target]
        let group = try GroupCompositeEdit.create(name:"文字组",members:[main.id,helper.id],in:&p)
        p.layers[p.layerIndex(group)!].visible = false
        let base = p
        let request = "蒙版堆栈 红字 文字组 添加:正常:0.75:组合成"
        let tool = "mask_stack"
        let prepare = try StudioToolCall(id:"text-matte-edit",name:"apply_edit",arguments:[
            "action_json":#"{"preset":"mask_stack","target":"红字","switchTo":"文字组","text":"add:normal:0.75:composite"}"#])
        let inspect = try StudioToolCall(id:"text-matte-inspect",name:"inspect_mask_stack",arguments:[
            "target":target.name,"page":1,"time":0.5])
        let finish = try StudioToolCall(id:"text-matte-finish",name:"finish_task",arguments:[
            "outcome":"complete","note":"已检查可编辑文字和合成蒙版"])
        func discover(_ stage:inout AnimationAgent.Stage) throws -> ([String:Any],String) {
            let find = try StudioToolCall(id:"text-matte-find",name:"find_tools",arguments:["query":tool,"page":1])
            let result = stage.read(find)
            _ = try StudioToolSession.Exchange(call:find,output:result)
            check((result["tools"] as? [[String:String]])?.first?["id"] == tool,"Agent finds mask_stack with no vector or PNG")
            func page(_ n:Int) throws -> [String:Any] {
                let query = try StudioToolCall(id:"text-matte-details-\(n)",name:"describe_tool",arguments:["id":tool,"page":n])
                let detail = stage.read(query)
                _ = try StudioToolSession.Exchange(call:query,output:detail)
                return detail
            }
            let first = try page(1)
            var contract = first["contract"] as? String ?? ""
            if let pages = first["pages"] as? Int, (2...8).contains(pages) {
                for n in 2...pages { contract += try page(n)["contract"] as? String ?? "" }
            }
            return (first,contract)
        }
        var agent = AnimationAgent.Stage(project:p,goal:request,at:0)
        let (detail,contract) = try discover(&agent)
        check(detail["gate"] as? String == "validate_native_arguments" && agent.discovered.contains(tool) &&
              contract.contains("single-line editable text") && contract.contains("not the text layer") &&
              contract.contains("even with aperture 0"),"Agent sees the actual flat 2D text scope before applying")
        let searchReport = StudioToolFinder.report(tool,project:p)
        check(searchReport.contains("具体目标与参数由预演验证") && !searchReport.contains("needs_mask_source"),
              "chat tool directory no longer marks pure text as missing a source")
        check(agent.read(inspect)["authored_total"] as? Int == 0,"Agent sees no prior mask")
        guard let plan = agent.prepare(prepare) else { check(false,"agent rejected exact composed text intent"); return }
        let edit = await PreparedPlan.prepareForEditor(plan,project:agent.draft,at:0)
        check(AnimationAgent.Stage.receiving(&agent,prepared:edit,requested:plan)["ok"] as? Bool == true &&
              !agent.checkedAfterEdit && agent.sealed() == nil,"native apply runs privately")
        let observed = agent.read(inspect)
        let rows = observed["items"] as? [[String:Any]]
        check(observed["authored_total"] as? Int == 1 && rows?.first?["composited"] as? Bool == true &&
              rows?.first?["subtree_members"] as? Int == 3 &&
              rows?.first?["source_id"] as? String == group.uuidString,"Agent reads back the actual isolated text source")
        check(agent.read(finish)["completed"] as? Bool == true && agent.draft != p,"Agent completes verified native edit")
        guard let changed = agent.sealed()?.editedProject else { check(false,"no sealed Agent edit"); return }
        let out = ProcessInfo.processInfo.environment["ANIMUSE_TEXT_MATTE_EVIDENCE"].map {
            URL(fileURLWithPath:$0,isDirectory:true)
        }
        let scratch = out ?? FileManager.default.temporaryDirectory.appendingPathComponent("text-matte-" + UUID().uuidString)
        try FileManager.default.createDirectory(at:scratch,withIntermediateDirectories:true)
        defer { if out == nil { try? FileManager.default.removeItem(at:scratch) } }
        let pack = scratch.appendingPathComponent("text-agent.animuse-pack")
        try ProjectPack.save(changed,audioURL:nil,to:pack)
        let reopened = try ProjectPack.load(Data(contentsOf:pack)).0
        let stencil = reopened.layer(target.id)?.maskStencils.first
        check(reopened == changed && reopened.layer(main.id) == p.layer(main.id) && p == base &&
              stencil?.source == group && stencil?.opacity == 0.75 && stencil?.composited == true,
              "pure text persisted as editable data, not flattened or changed in the source")
        for frame in [0,12] {
            let svg = try StandaloneSVG.encode(reopened,time:reopened.frameClock.seconds(frame))
            let xml = String(decoding:svg,as:UTF8.self)
            check(xml.contains(">HI</text>") && xml.contains("matte0"),"pure text SVG contains real glyph and Alpha")
            if out != nil { try svg.write(to:scratch.appendingPathComponent("text-agent-\(frame).svg")) }
        }
        let html = HTMExport.encode(project:reopened,audio:nil,options:.init(everySourceFrame:true))
        check(html.contains("MatteArt") && html.contains(">HI</text>"),"HTML renders both composed Alpha and editable title")
        if out != nil { try Data(html.utf8).write(to:scratch.appendingPathComponent("text-agent.html")) }

        let vm = AppModel(); vm.project = p
        await vm.sendChat(request)
        guard let review = vm.pendingStudioReview else { check(false,"local chat did not offer text matte preview"); return }
        check(vm.project == p && review.proposed == reopened,"local chat and Agent stage the same native project")
        vm.finishStudioReview(review,apply:true)
        vm.undo()
        check(vm.project == p && !vm.history.canUndo,"one undo restores original text layers")
        let raw = "蒙版堆栈 红字 文字来源 添加:正常:1"
        await vm.sendChat(raw)
        check(vm.pendingStudioReview == nil && vm.project == p &&
              vm.chatMessages.last?.text.contains("普通蒙版源须为无特效矢量或未变形的 PNG") == true,
              "raw text still fails with native source guidance")

        var projected = p
        projected.camera.multiplane = MultiplaneCamera(aperture:0,perspective:0.95)
        projected.layers[projected.layerIndex(main.id)!].planeDistance = 7
        projected.layers[projected.layerIndex(target.id)!].planeDistance = 12
        let before = projected
        var denied = AnimationAgent.Stage(project:projected,goal:request,at:0)
        let (blocked,_) = try discover(&denied)
        check(blocked["gate"] as? String == "projected_text_matte_unsupported_use_2d_or_vector",
              "Agent distinguishes projection from an absent source")
        _ = denied.read(inspect)
        if let attempt = denied.prepare(prepare) {
            let staged = await PreparedPlan.prepareForEditor(attempt,project:denied.draft,at:0)
            let receipt = AnimationAgent.Stage.receiving(&denied,prepared:staged,requested:attempt)
            let reason = receipt["error"] as? String ?? ""
            check(receipt["ok"] as? Bool == false && reason.contains("含文字") && reason.contains("光圈为 0") &&
                  denied.draft == before && denied.sealed() == nil,"Agent returns text-specific rejection without modifying the scene")
        } else { check(false,"named projected attempt did not reach exact native refusal") }
        vm.project = projected
        await vm.sendChat(request)
        check(vm.pendingStudioReview == nil && vm.project == before && !vm.history.canUndo &&
              vm.chatMessages.last?.text.contains("请关闭多平面镜头") == true,"local chat surfaces the same refusal and repair")
        do {
            try MaskStackEdit.apply(.set(target:target.id,entries:[.init(source:group,composited:true)]),in:&projected)
            check(false,"projected title accepted by native path")
        } catch CompositeMaskGraph.Problem.projectedText {
            check(projected == before,"native exact rejection is atomic")
        }

        var orphaned = p
        orphaned.layers[orphaned.layerIndex(group)!].isolatedGroup = nil
        var noRecipient = p
        noRecipient.layers.removeAll { $0.id == target.id }
        for (label,bad) in [("no isolated group",orphaned),("no recipient outside the group",noRecipient)] {
            check(StudioDynamics.mask.prerequisite(in:bad) == "needs_mask_source","finder not misleading: " + label)
        }
        for invalid in [TextSpec(text:"A\nB"),TextSpec(text:"WRAP",boxWidth:36)] {
            var bad = p
            bad.layers[bad.layerIndex(main.id)!].text = invalid
            let untouched = bad
            check(StudioDynamics.mask.prerequisite(in:bad) == "needs_mask_source","ineligible text doesn't advertise a usable Alpha source")
            do {
                try MaskStackEdit.apply(.set(target:target.id,entries:[.init(source:group,composited:true)]),in:&bad)
                check(false,"native admitted unsupported text layout")
            } catch CompositeMaskGraph.Problem.child {
                check(bad == untouched,"ineligible text is unchanged")
            }
        }
        if failures.count == failuresBefore { print("PASS text matte: \(total-checksBefore) checks across Agent discovery/receipt, chat, native reopen and SVG/HTML.") }
    }
}

extension StudioChatTests {
    @MainActor static func sharpStereoMatte() async throws {
        let start = total, initialFailures = failures.count
        let bounds = Rect(minX:24,minY:18,maxX:130,maxY:72)
        let art = VectorArt(shapes:[VectorShape(fillHex:"#440088",commands:Shapes.rect(bounds))])
        var base = Project(name:"双眼蒙版")
        base.canvasWidth = 160; base.canvasHeight = 96; base.fps = 24; base.duration = 1
        base.camera.multiplane = MultiplaneCamera(aperture:0,perspective:0.8)
        base.layers = zip(["近层","远层","中层","接收层"],[6.0,16.0,10.0,12.0]).enumerated().map { row in
            var layer = Layer(name:row.element.0,kind:.vector,order:row.offset,art:art,bounds:bounds)
            layer.planeDistance = row.element.1
            return layer
        }
        let ids = base.layers.map(\.id), receiver = ids[3]
        let first = try GroupCompositeEdit.create(name:"内蒙版",members:[ids[0],ids[1]],in:&base)
        let second = try GroupCompositeEdit.create(name:"外蒙版",members:[first,ids[2]],in:&base)
        try GroupCompositeEdit.routeMask(target:second,policy:MemberMask(seed:.hide,rules:[.init(child:first,role:.compositeAddHidden)]),in:&base)
        try MaskStackEdit.apply(.set(target:receiver,entries:[.init(source:second,opacity:0.65,composited:true)]),in:&base)
        let request = "立体相机 基线380 会聚9 独立 正常"
        let vw = AppModel(); vw.project = base
        await vw.sendChat(request)
        guard let review = vw.pendingStudioReview else { check(false,"sharp stereo matte settings did not reach review"); return }
        check(vw.project == base && vw.exportRequests.isEmpty,"chat proposes only native camera settings")
        vw.finishStudioReview(review,apply:true)
        let master = vw.project, reopen = try ProjectFile.decode(JSONEncoder().encode(master))
        check(master == reopen && master.layers == base.layers && vw.lastStudioReceipt?.tools == ["stereo_set"] &&
              vw.history.undoStack.count == 1 && vw.exportRequests.isEmpty,"matched stereo edit and source masks persist, one undo, no export")
        let left = try master.stereoView(.left), right = try master.stereoView(.right)
        for p in [left,right] {
            let graph = try CompositeMaskGraph.plan(p)
            check(graph.usesProjectedMattes && graph.order == [first,second],"both eyes retain the full nested graph")
        }
        let centre = bounds.center
        func sample(_ id:UUID,_ view:Project) -> Vec2? { Pose(project:view,time:0).depthPlanes?[id]?.projection.apply(centre) }
        for (id,z) in zip([ids[0],ids[1],receiver],[6.0,16.0,12.0]) {
            let expected = (80*sqrt(3.0))*0.38*(1/9.0 - 1/z)
            check(abs((sample(id,right)?.x ?? 0)-(sample(id,left)?.x ?? 0)-expected) <= 1e-9,
                  "independent expected disparity at depth \(z)")
        }
        await vw.sendChat("检查立体相机")
        guard let reviewRead = vw.pendingStudioHandoff, case .inspection(let detail) = reviewRead.kind else {
            check(false,"chat optical readback missing"); return
        }
        check(detail.contains("组合成蒙版随左右眼分别求值") && detail.contains("基线 380.0"),
              "chat reports saved stereo settings and matte scope, not proof of delivered pixels")
        vw.finishStudioHandoff(reviewRead,confirm:false)
        await vw.sendChat("打开立体输出")
        if let handoff = vw.pendingStudioHandoff, case .tool(.stereo) = handoff.kind {
            check(vw.exportRequests.isEmpty && vw.project == master,"opening stereo output doesn't write files")
            vw.finishStudioHandoff(handoff,confirm:false)
        } else { check(false,"expected local stereo panel handoff") }
        vw.undo()
        check(vw.project == base,"settings undo leaves original mono matte intact")

        func call(_ id:String,_ name:String,_ arguments:[String:Any]) throws -> StudioToolCall {
            try StudioToolCall(id:id,name:name,arguments:arguments)
        }
        let edit = try call("camera-apply","apply_edit",["action_json":
            #"{"preset":"stereo_set","target":"camera","from":380,"to":9,"shape":"pair","hint":"normal"}"#])
        let read = try call("camera-inspect","inspect_project",["kind":"scene","page":1])
        let finish = try call("camera-finish","finish_task",["outcome":"complete","note":"已核对双眼设置"])
        func describe(_ session:inout AnimationAgent.Stage) throws -> String {
            var contract = ""
            var count = 1, page = 1
            while page <= count {
                let a = try call("camera-\(page)","describe_tool",["id":"stereo_set","page":page])
                let result = session.read(a)
                _ = try StudioToolSession.Exchange(call:a,output:result)
                guard result["ok"] as? Bool == true else { return "" }
                contract += result["contract"] as? String ?? ""
                count = min(6,result["pages"] as? Int ?? 1); page += 1
            }
            return contract
        }
        var session = AnimationAgent.Stage(project:base,goal:request,at:0)
        _ = session.read(read)
        let contract = try describe(&session)
        check(contract.contains("independent eye projections") && contract.contains("text in matte sources") && contract.contains("legacy Gaussian"),
              "Agent contract distinguishes supported eyes and unsupported sources")
        if let prepared = session.prepare(edit) {
            let draft = await PreparedPlan.prepareForEditor(prepared,project:session.draft,at:0)
            let result = AnimationAgent.Stage.receiving(&session,prepared:draft,requested:prepared)
            let verified = session.read(read)["stereo"] as? [String:Any]
            check(result["ok"] as? Bool == true && verified?["baseline_mm"] as? Double == 380 &&
                  verified?["convergence_m"] as? Double == 9 && verified?["layout"] as? String == "pair" &&
                  verified?["swap_eyes"] as? Bool == false && verified?["composite_matte_recipe"] as? String == "per_eye_sharp_alpha",
                  "Agent verifies exact saved settings after native edit")
            check(session.read(finish)["completed"] as? Bool == true &&
                  session.sealed()?.editedProject == master,"Agent seals same reviewed camera document")
        } else { check(false,"Agent rejected valid scoped stereo edit") }

        var gaussian = base
        gaussian.camera.multiplane?.aperture = 12
        var combined = master
        combined.camera.multiplane?.aperture = 12
        var blurAgent = AnimationAgent.Stage(project:gaussian,goal:request,at:0)
        _ = blurAgent.read(read)
        _ = try describe(&blurAgent)
        if let plan = blurAgent.prepare(edit) {
            let prepared = await PreparedPlan.prepareForEditor(plan,project:blurAgent.draft,at:0)
            let result = AnimationAgent.Stage.receiving(&blurAgent,prepared:prepared,requested:plan)
            let answer = blurAgent.read(read)
            _ = try StudioToolSession.Exchange(call:read,output:answer)
            let optics = answer["stereo"] as? [String:Any], lens = answer["multiplane"] as? [String:Any]
            check(result["ok"] as? Bool == true && lens?["legacy_blur"] as? Double == 12 &&
                  lens?["photographic"] as? Bool == false && optics?["composite_sources"] as? Int == 2 &&
                  optics?["composite_matte_recipe"] as? String == "per_eye_sharp_alpha_then_plane_gaussian",
                  "Agent reads exact stereo alpha recipe without claiming rendered pixels")
            let mask = try call("mask-inspect","inspect_mask_stack",["target":"接收层","time":0,"page":1])
            let stack = blurAgent.read(mask)
            _ = try StudioToolSession.Exchange(call:mask,output:stack)
            check(stack["per_eye_projection"] as? Bool == true && stack["gaussian_after_clip"] as? Bool == true &&
                  stack["space"] as? String == "matte_expression_not_pixel_coverage",
                  "resolved mask expression agrees with scene optics")
            check(blurAgent.read(finish)["completed"] as? Bool == true &&
                  blurAgent.sealed()?.editedProject == combined,"stereo Agent preserves aperture and entire graph")
        } else { check(false,"Agent rejected Gaussian before stereo") }

        var incompatible = gaussian
        incompatible.camera.multiplane?.enabled = false
        incompatible.camera.multiplane?.photoDefocus = PhotographicDefocus(focalMM:50,fNumber:4,sensorMM:36)
        try ProjectFile.validate(incompatible)
        vw.project = incompatible
        await vw.sendChat(request)
        check(vw.pendingStudioReview == nil && vw.project == incompatible && !vw.history.canUndo &&
              vw.chatMessages.last?.text.contains("摄影景深") == true,
              "enabling stereo rejects photographic defocus rather than clearing the camera or mask")
        var denied = AnimationAgent.Stage(project:incompatible,goal:request,at:0)
        _ = denied.read(read)
        _ = try describe(&denied)
        if let plan = denied.prepare(edit) {
            let draft = await PreparedPlan.prepareForEditor(plan,project:denied.draft,at:0)
            let rejected = AnimationAgent.Stage.receiving(&denied,prepared:draft,requested:plan)
            check(rejected["ok"] as? Bool == false && (rejected["error"] as? String)?.contains("摄影景深") == true &&
                  denied.draft == incompatible && denied.sealed() == nil,"Agent returns exact native refusal, no failed change")
        } else { check(false,"Agent didn't reach native compatibility check") }
        if failures.count == initialFailures { print("PASS sharp stereo matte: \(total-start) checks across actual chat and Agent, center save, per-eye projection and atomic refusal.") }
    }
}

extension StudioChatTests {
    @MainActor static func monoGaussianMatte() async throws {
        let start = total, failed = failures.count
        let rect = Rect(minX:31,minY:20,maxX:112,maxY:78)
        let art = VectorArt(shapes:[VectorShape(fillHex:"#AA3344",commands:Shapes.rect(rect))])
        var original = Project(name:"Gaussian scoped optical tools")
        original.canvasWidth = 160; original.canvasHeight = 96; original.fps = 24; original.duration = 1
        original.camera.multiplane = MultiplaneCamera(aperture:0,perspective:0.8)
        original.layers = [6.0,15,13].enumerated().map { row in
            var l = Layer(name:"画稿\(row.offset)",kind:.vector,order:row.offset,art:art,bounds:rect)
            l.planeDistance = row.element
            return l
        }
        let ids = original.layers.map(\.id)
        let group = try GroupCompositeEdit.create(name:"锐利源",members:Array(ids.prefix(2)),in:&original)
        try MaskStackEdit.apply(.set(target:ids[2],entries:[.init(source:group,composited:true)]),in:&original)
        let request = "景深强度设为12"
        let prompt = "仅用工具 多平面镜头：" + request
        let vm = AppModel(); vm.project = original
        await vm.sendChat(prompt)
        guard let draft = vm.pendingStudioReview else { check(false,"Gaussian camera did not stage in real chat"); return }
        let preview = try CompositeMaskGraph.plan(draft.proposed)
        check(vm.project == original && preview.usesGaussianMatte && preview.order == [group] &&
              draft.proposed.layers == original.layers,"sharp Alpha chain untouched in Gaussian proposal")
        vm.finishStudioReview(draft,apply:true)
        let authored = vm.project
        let reopened = try ProjectFile.decode(JSONEncoder().encode(authored))
        check(reopened == authored && authored.camera.multiplane?.aperture == 12 && vm.history.undoStack.count == 1 &&
              vm.lastStudioReceipt?.tools == ["multiplane"],"exact reviewed lens change persists")
        let svg = try StandaloneSVG.encode(reopened,time:0)
        let xml = String(decoding:svg,as:UTF8.self)
        check(xml.contains("feGaussianBlur") && xml.contains("matte0") && xml.contains("maskUnits=\"userSpaceOnUse\" x=\"-"),
              "pure-vector output uses enlarged masks, not a baked substitute")
        do { try HTMExport.checkMatteOutput(for:authored); check(false,"HTML prematurely admitted Gaussian matte") }
        catch ProjectedMatteOutput.Problem.webGaussianMatte { check(true,"HTML unsupported with distinct reason") }
        for (action,detail) in [("物理景深 焦距50 光圈4 感光面36","摄影景深")] {
            await vm.sendChat(action)
            check(vm.project == authored && vm.pendingStudioReview == nil && vm.history.undoStack.count == 1 &&
                  vm.chatMessages.last?.text.contains(detail) == true,"unsupported optical combination refuses atomically: " + action)
        }
        var stereo = original
        try StereoEdit.set(baselineMM:64,convergenceM:10,layout:.pair,swapEyes:false).apply(to:&stereo)
        let vm2 = AppModel(); vm2.project = stereo
        await vm2.sendChat(prompt)
        guard let second = vm2.pendingStudioReview else { check(false,"missing stereo aperture review"); return }
        check(vm2.project == stereo && !vm2.history.canUndo,"no mutation before blur approval")
        vm2.finishStudioReview(second,apply:true)
        let both = vm2.project
        let restored = try ProjectFile.decode(JSONEncoder().encode(both))
        check(restored == both && both.camera.multiplane?.stereo == stereo.camera.multiplane?.stereo &&
              both.camera.multiplane?.aperture == 12 && both.layers == original.layers && vm2.exportRequests.isEmpty,
              "stereo then Gaussian preserves eye order, all editable masks and no implicit delivery")
        await vm.sendChat("立体相机 基线64 会聚10 独立 正常")
        guard let reverse = vm.pendingStudioReview else { check(false,"missing Gaussian stereo review"); return }
        vm.finishStudioReview(reverse,apply:true)
        check(vm.project == both && vm.history.undoStack.count == 2,"both optical authoring orders agree")
        await vm.sendChat("检查立体相机")
        if let handoff = vm.pendingStudioHandoff, case .inspection(let detail) = handoff.kind {
            check(detail.contains("各眼先用清晰蒙版裁切") && detail.contains("高斯模糊"),"human stereo readback explains the actual recipe")
            vm.finishStudioHandoff(handoff,confirm:false)
        } else { check(false,"no stereo readback") }
        await vm.sendChat("物理景深 焦距50 光圈4 感光面36")
        check(vm.pendingStudioReview == nil && vm.project == both && vm.history.undoStack.count == 2 &&
              vm.chatMessages.last?.text.contains("摄影景深") == true,"stereo blur still refuses physical optics atomically")
        vm.undo(); vm2.undo()
        check(vm.project == authored && vm2.project == stereo,"undo restores either original recipe exactly")
        var unsupported = authored
        do {
            try PhotographicDepthEdit.apply(.lens(focalMM:50,fNumber:4,sensorMM:36),in:&unsupported)
            check(false,"direct photographic editor admitted masked Gaussian")
        } catch CompositeMaskGraph.Problem.depth { check(unsupported == authored,"native lens rejection preserves all state") }

        var agent = AnimationAgent.Stage(project:original,goal:request,at:0)
        let inspect = try StudioToolCall(id:"optics",name:"inspect_project",arguments:["kind":"scene","page":1])
        _ = agent.read(inspect)
        var pages = 1, n = 1
        while n <= pages {
            let describe = try StudioToolCall(id:"optic-tool\(n)",name:"describe_tool",arguments:["id":"multiplane","page":n])
            let receipt = agent.read(describe)
            _ = try StudioToolSession.Exchange(call:describe,output:receipt)
            pages = min(6,receipt["pages"] as? Int ?? 1)
            n += 1
        }
        let apply = try StudioToolCall(id:"optic-edit",name:"apply_edit",arguments:[
            "action_json":#"{"preset":"multiplane","shape":"aperture","value":12}"#])
        if let plan = agent.prepare(apply) {
            let edited = await PreparedPlan.prepareForEditor(plan,project:agent.draft,at:0)
            let result = AnimationAgent.Stage.receiving(&agent,prepared:edited,requested:plan)
            let observed = agent.read(inspect)["multiplane"] as? [String:Any]
            let done = try StudioToolCall(id:"optic-done",name:"finish_task",arguments:[
                "outcome":"complete","note":"核对传统景深、未设置摄影光圈"])
            check(result["ok"] as? Bool == true && observed?["legacy_blur"] as? Double == 12 &&
                  observed?["photographic"] as? Bool == false && agent.read(done)["completed"] as? Bool == true &&
                  agent.sealed()?.editedProject == authored,"Agent configures and verifies same native optics without export")
        } else { check(false,"Agent was unable to use explicit multiplane contract") }
        vm.undo()
        check(vm.project == original && !vm.history.canUndo,"original sharp artwork when undoing Gaussian setup")
        if failures.count == failed { print("PASS mono Gaussian matte: \(total-start) exact checks, actual chat and Agent + serialized optics and refusal.") }
    }
}

extension StudioChatTests {
    @MainActor static func dialGaussianMatte() async throws {
        let begin = total, bad = failures.count
        let goal = DialMatteFixture.request
        let dir = ProcessInfo.processInfo.environment["ANIMUSE_DIAL_MATTE_CHAT"].map { URL(fileURLWithPath:$0,isDirectory:true) }
        if let dir { try FileManager.default.createDirectory(at:dir,withIntermediateDirectories:true) }
        for (label,pinhole) in [("parallel",false),("pinhole",true)] {
            let master = try DialMatteFixture.base(pinhole:pinhole)
            let vm = AppModel(); vm.project = master
            await vm.sendChat(goal)
            guard let no = vm.pendingStudioReview else { check(false,"missing dial draft: \(vm.notices)"); return }
            vm.finishStudioReview(no,apply:false)
            check(vm.project == master && !vm.history.canUndo,"cancelled projected dial leaves project untouched")
            await vm.sendChat(goal)
            guard let yes = vm.pendingStudioReview else { check(false,"second dial proposal missing"); return }
            check(vm.project == master && !vm.history.canUndo && yes.proposed.layers == master.layers,
                  "dial preview preserves mask expression and hidden sources")
            vm.finishStudioReview(yes,apply:true)
            let chat = vm.project
            check(vm.lastStudioReceipt?.tools == ["smart_channel","smart_driver"] &&
                  vm.history.undoStack.count == 1 && chat.camera.multiplane == master.camera.multiplane &&
                  chat.layers == master.layers && vm.exportRequests.isEmpty,"one review, saved lens base unmodified, no export")
            vm.scrub(to:0.25)
            await vm.sendChat("检查智能骨")
            if let handoff = vm.pendingStudioHandoff,case .inspection(let answer) = handoff.kind {
                check(answer.contains("虚化强度=12px") && answer.contains("光斑"),"midpoint gain from live camera, not the endpoint")
                vm.finishStudioHandoff(handoff,confirm:false)
            } else { check(false,"missing authored/actual dial readback") }
            vm.undo()
            check(vm.project == master,"undo restores entire sharp stage")
            typealias Object = [String:Any]
            var agent = AnimationAgent.Stage(project:master,goal:goal,at:0)
            func query(_ name:String,_ arguments:Object) throws -> Object {
                let call = try StudioToolCall(id:"query",name:name,arguments:arguments)
                let output = agent.read(call)
                _ = try StudioToolSession.Exchange(call:call,output:output)
                return output
            }
            let scene = ["kind":"scene","page":1] as Object
            let finish = ["outcome":"complete","note":"已核对拨杆，并未渲染。"] as Object
            var script:[(String,Object)] = [("inspect_project",scene)]
            _ = try query("inspect_project",scene)
            for name in ["smart_channel","smart_driver"] {
                var i = 1, count = 1, text = ""
                while i <= count {
                    let args:Object = ["id":name,"page":i]
                    script.append(("describe_tool",args))
                    let desc = try query("describe_tool",args)
                    check(desc["ok"] as? Bool == true,"dial Agent reads paginated contract")
                    text += desc["contract"] as? String ?? ""
                    count = min(6,desc["pages"] as? Int ?? 1); i += 1
                }
                if name == "smart_channel" { check(text.contains("inspect_bone_pose"),"cameraBlur names verification contract") }
            }
            func edit(_ json:String) throws -> StudioToolCall {
                try StudioToolCall(id:"dial",name:"apply_edit",arguments:["action_json":json])
            }
            let set = #"{"preset":"smart_channel","target":"camera","switchTo":"光斑","shape":"cameraBlur","rotate":60,"value":24,"ease":"linear"}"#
            let key = #"{"preset":"smart_driver","target":"光斑","from":0.5,"rotate":60,"ease":"linear"}"#
            let wrong = try edit(set.replacingOccurrences(of:"24",with:"23"))
            let later = try edit(key)
            check(agent.prepare(later) == nil && agent.prepare(wrong) == nil && agent.draft == master,
                  "cannot substitute another gain or reorder the instructions")
            for (step,json) in [set,key].enumerated() {
                let call = try edit(json)
                guard let plan = agent.prepare(call) else { check(false,"dial step \(step) rejected"); return }
                let draft = await PreparedPlan.prepareForEditor(plan,project:agent.draft,at:0)
                let receipt = AnimationAgent.Stage.receiving(&agent,prepared:draft,requested:plan)
                _ = try StudioToolSession.Exchange(call:call,output:receipt)
                guard let lookup = receipt["verify_with_inspect_bone_pose"] as? Object else {
                    check(false,"missing dial verification address \(receipt)"); return
                }
                script.append(("apply_edit",call.arguments))
                script.append(("inspect_bone_pose",lookup))
                let time = step == 0 ? 0.0 : 0.5
                check(lookup["target"] as? String == "光斑" && lookup["time"] as? Double == time,"exact key address")
                _ = try query("inspect_project",scene)
                _ = try query("inspect_bone_pose",["target":"不相关","time":time])
                _ = try query("inspect_bone_pose",["target":"光斑","time":0.25])
                let early = try query("finish_task",finish)
                check(!agent.checkedAfterEdit && early["ok"] as? Bool == false && agent.sealed() == nil,
                      "generic, wrong-bone and wrong-time checks cannot verify the optical write")
                if step == 0 { check(agent.prepare(later) == nil,"cannot advance without optical readback") }
                let dial = try query("inspect_bone_pose",lookup)["camera_blur"] as? Object
                check(agent.checkedAfterEdit && dial?["base"] as? Double == 0 &&
                      dial?["gain"] as? Double == (step == 0 ? 0 : 24) &&
                      dial?["stop_delta"] as? Double == 24 && dial?["stop_degrees"] as? Double == 60,
                      "dial addresses the authored stop and reports current lens gain")
                if step == 0 {
                    let partial = try query("finish_task",finish)
                    check(partial["ok"] as? Bool == false && agent.sealed() == nil,"cannot finish after only setting the stop")
                } else {
                    check(dial?["key_degrees"] as? Double == 60 && dial?["key_ease"] as? String == "linear",
                          "authored angle and ease, not just sampled pose")
                }
            }
            for t in [0.0,0.25,0.5] {
                let mask = try query("inspect_mask_stack",["target":"套上蒙版后模糊的红色底","time":t,"page":1])
                check(mask["gaussian_after_clip"] as? Bool == (t > 0) && mask["per_eye_projection"] as? Bool == true,
                      "resolved gain, not base gain or only the existence of a dial")
            }
            let done = try query("finish_task",finish)
            guard done["completed"] as? Bool == true, let staged = agent.sealed()?.editedProject else {
                check(false,"unsealed valid dial proposal"); return
            }
            if pinhole {
                script.append(("finish_task",finish))
                try await dialMatteWire(master:master,expected:staged,script:script)
            }
            for (route,project) in [("chat",chat),("agent",staged)] {
                let reopened = try ProjectFile.decode(JSONEncoder().encode(project))
                check(reopened == project && reopened.layers == master.layers &&
                      reopened.camera == chat.camera && reopened.bones[1] == master.bones[1],"project reopen retains original identities")
                for frame in 0...12 {
                    let pose = Pose(project:reopened,time:reopened.frameClock.seconds(frame))
                    check(abs((pose.depthPlanes?.resolvedLens.aperture ?? -1)-Double(frame)*2) < 1e-7,
                          "editable \(route) projected dial follows source frame \(frame)")
                }
                if let dir {
                    let url = dir.appendingPathComponent(label+"-"+route+".animuse-pack")
                    try ProjectPack.save(project,audioURL:nil,to:url)
                    let decoded = try ProjectPack.load(Data(contentsOf:url)).0
                    check(decoded == project,"delivery pack reopens without baking the gain")
                }
            }
        }
        if failures.count == bad { print("PASS \(total-begin) camera-blur dial: conversation, exact Agent trajectory and deep masks.") }
    }
}

extension StudioChatTests {
    @MainActor static func finitePupilMatte() async throws {
        let start = total, failed = failures.count
        let master = try ProjectedPupilFixture.base(pinhole:true)
        let goal = ProjectedPupilFixture.goal
        let vm = AppModel(); vm.project = master
        await vm.sendChat(goal)
        guard let review = vm.pendingStudioReview else { check(false,"missing literal pupil review \(vm.chatMessages.map(\.text))"); return }
        check(vm.project == master && !vm.history.canUndo,"camera did not change before review")
        vm.finishStudioReview(review,apply:true)
        let expected = try ProjectFile.decode(JSONEncoder().encode(vm.project))
        let optics = expected.camera.multiplane?.photoDefocus
        check(optics?.fNumber == 1.3 && optics?.focalMM == 200 && optics?.sensorMM == 16 &&
              optics?.iris == CineIris(blades:3,angle:27,squeeze:1.65) && expected.layers == master.layers &&
              expected.camera.multiplane?.stereo == master.camera.multiplane?.stereo,
            "camera uses exact requested optics and preserves all authored nested masks and eyes")
        await vm.sendChat("检查摄影设置")
        if let handoff = vm.pendingStudioHandoff,case let .inspection(r) = handoff.kind {
            check(r.contains("逐光圈重算") && r.contains("3 blades") && r.contains("没有渲染"),"accurate inspection, no fabricated render claim")
            vm.finishStudioHandoff(handoff,confirm:false)
        } else { check(false,"no literal camera readback") }
        vm.undo()
        check(vm.project == master && !vm.history.canUndo,"optics reverses in one undo")

        typealias Object = [String:Any]
        let scene:Object = ["kind":"scene","page":1]
        let layers:Object = ["kind":"layers","page":1]
        let finish:Object = ["outcome":"complete","note":"镜头参数已验证，不代表渲染"]
        let json = #"{"preset":"depth_lens","target":"camera","shape":"pupil","from":200,"to":1.3,"value":16,"x":3,"rotate":27,"y":1.65}"#
        let fake = json.replacingOccurrences(of:"1.65",with:"1.64")
        var agent = AnimationAgent.Stage(project:master,goal:goal,at:0)
        func checkTool(_ tool:String,_ args:Object) throws -> Object {
            let call = try StudioToolCall(id:"pupil-\(tool)",name:tool,arguments:args)
            let result = agent.read(call)
            _ = try StudioToolSession.Exchange(call:call,output:result)
            return result
        }
        var script:[(String,Object)] = [("inspect_project",scene)]
        _ = try checkTool("inspect_project",scene)
        var count = 1, page = 1
        while page <= count {
            let args:Object = ["id":"depth_lens","page":page]
            let info = try checkTool("describe_tool",args)
            count = min(6,info["pages"] as? Int ?? 1); page += 1
            script.append(("describe_tool",args))
        }
        let altered = try StudioToolCall(id:"bad-pupil",name:"apply_edit",arguments:["action_json":fake])
        check(agent.prepare(altered) == nil && agent.draft == master,
            "cannot silently substitute another pupil")
        let provided = try StudioToolCall(id:"write-pupil",name:"apply_edit",arguments:["action_json":json])
        guard let intention = agent.prepare(provided) else { check(false,"valid pupil Agent not prepared"); return }
        let compiled = await PreparedPlan.prepareForEditor(intention,project:agent.draft,at:0)
        let receipt = AnimationAgent.Stage.receiving(&agent,prepared:compiled,requested:intention)
        check(receipt["ok"] as? Bool == true && receipt["verify_with_inspect_project"] is Object,
              "literal authorized command gives exact native verification address")
        _ = try checkTool("inspect_project",layers)
        let premature = try checkTool("finish_task",finish)
        check(premature["ok"] as? Bool == false && agent.sealed() == nil,"unrelated layer inspection cannot verify requested optics")
        let result = try checkTool("inspect_project",scene)
        let lens = result["physical_pupil"] as? Object
        check(lens?["correlated_projected_mattes"] as? Bool == true && lens?["rays"] as? Int == 27 &&
              lens?["scope"] as? String == "configured_not_rendered","numeric readback, not claimed pixels")
        let done = try checkTool("finish_task",finish)
        check(done["completed"] as? Bool == true && agent.sealed()?.editedProject == expected,
              "local composer and verified Agent converge on the same editable document")
        await pupilMatteProvider(master:master,expected:expected,
            script:script+[("apply_edit",provided.arguments),("inspect_project",scene),("finish_task",finish)])
        if failures.count == failed { print("PASS \(total-start) finite pupil dialogue, official tools, exact witness and refusal.") }
    }
}

extension StudioChatTests {
    @MainActor static func jointPupilCapture() async throws {
        let begin = total, failed = failures.count
        let master = try ProjectedPupilFixture.base(pinhole:true)
        let goal = ProjectedPupilFixture.goal +
            "；摄影快门 360度 采样4 颗粒0 种子23 相位0.125 三角 向上扫描0.625帧；图层快门 中间镂窗 固定本帧"
        let vm = AppModel(); vm.project = master
        await vm.sendChat(goal)
        guard let review = vm.pendingStudioReview else {
            check(false,"joint optics did not reach one native review \(vm.chatMessages.map(\.text))"); return
        }
        check(vm.project == master && !vm.history.canUndo &&
              review.plan.actions.map(\.preset) == ["depth_lens","shutter_set","shutter_set"],
              "ordinary composer stages exact three steps without edits or exports")
        vm.finishStudioReview(review,apply:true)
        let expected = try ProjectFile.decode(JSONEncoder().encode(vm.project))
        let e = expected.camera.exposure
        check(CompositeMaskGraph.usesSampledPupil(expected) && e?.angle == 360 &&
              e?.profile == .triangle && e?.readout == -0.625 && FilmExposure.heldIDs(in:expected).count == 1,
              "artist keeps finite pupil, temporal transmission, scan and layer clock jointly editable")
        await vm.sendChat("检查摄影设置")
        if let handoff = vm.pendingStudioHandoff,case let .inspection(answer) = handoff.kind {
            check(answer.contains("27 条入瞳光线") && answer.contains("统一曝光积分"),"optics inspection names the combined raster recipe")
            vm.finishStudioHandoff(handoff,confirm:false)
        } else { check(false,"missing combined camera readback") }
        vm.undo()
        check(vm.project == master && !vm.history.canUndo,"one reversible combined edit")

        typealias Object = [String:Any]
        let scene:Object = ["kind":"scene","page":1]
        let finish:Object = ["outcome":"complete","note":"检查已保存的两种曝光和图层局部时间，并未渲染"]
        var agent = AnimationAgent.Stage(project:master,goal:goal,at:0)
        func query(_ name:String,_ args:Object) throws -> Object {
            let call = try StudioToolCall(id:name,name:name,arguments:args)
            let r = agent.read(call)
            _ = try StudioToolSession.Exchange(call:call,output:r)
            return r
        }
        var script:[(String,Object)] = [("inspect_project",scene)]
        _ = try query("inspect_project",scene)
        for tool in ["depth_lens","shutter_set"] {
            var i = 1, pages = 1
            while i <= pages {
                let args:Object = ["id":tool,"page":i]
                script.append(("describe_tool",args))
                let r = try query("describe_tool",args)
                pages = min(6,r["pages"] as? Int ?? 1); i += 1
            }
        }
        let actions = [
            #"{"preset":"depth_lens","shape":"pupil","target":"camera","from":200,"to":1.3,"value":16,"x":3,"rotate":27,"y":1.65}"#,
            #"{"preset":"shutter_set","target":"camera","from":4,"to":23,"value":0,"x":0.125,"y":-0.625,"rotate":360,"hint":"triangle"}"#,
            #"{"preset":"shutter_set","shape":"layer","target":"中间镂窗","value":0}"#
        ]
        func edit(_ action:String) throws -> StudioToolCall {
            try .init(id:"optics",name:"apply_edit",arguments:["action_json":action])
        }
        check(agent.prepare(try edit(actions[1])) == nil,"renderer cannot replace user first optical step")
        for (i,json) in actions.enumerated() {
            let call = try edit(json)
            guard let plan = agent.prepare(call) else {
                check(false,"Agent rejected correct optics step \(i)"); return
            }
            let reply = AnimationAgent.Stage.receiving(&agent,prepared:await PreparedPlan.prepareForEditor(plan,project:agent.draft,at:0),requested:plan)
            guard reply["ok"] as? Bool == true else { check(false,"joint optics native refusal: \(reply)"); return }
            script.append(("apply_edit",call.arguments))
            if i < 2 {
                _ = try query("inspect_project",["kind":"layers","page":1])
                check(agent.prepare(try edit(actions[i+1])) == nil,"unrelated read cannot advance joint capture")
                let readback = try query("inspect_project",scene)
                script.append(("inspect_project",scene))
                let early = try query("finish_task",finish)
                check(early["ok"] as? Bool == false && agent.sealed() == nil,
                      "correct receipt does not authorize partial optical transaction")
                if i == 1 {
                    let observed = readback["matte_exposure"] as? Object
                    check(observed?["recipe"] as? String == "correlated_time_and_pupil_ray_integration" &&
                          observed?["pupil_rays_per_pose"] as? Int == 27 &&
                          observed?["scope"] as? String == "configured_per_eye_raster_not_rendered",
                          "scene receipt distinguishes settings from pixels")
                }
            } else {
                let h:Object = ["target":"中间镂窗","time":0.0]
                _ = try query("inspect_layer_pose",h)
                script.append(("inspect_layer_pose",h))
            }
        }
        let done = try query("finish_task",finish)
        check(done["completed"] as? Bool == true && agent.sealed()?.editedProject == expected,
              "verified Agent reaches exactly the composer document")
        await jointPupilWire(master:master,expected:expected,goal:goal,script:script+[("finish_task",finish)])
        if failures.count == failed { print("PASS \(total-begin) joint pupil/shutter composer and Agent transaction checks.") }
    }
}

extension StudioChatTests {
    @MainActor static func pupilPainterOrder() async throws {
        let begin = total, failed = failures.count
        let source = try PupilOrderFixture.make(pinhole:true,global:false,sort:false)
        let owner = source.layers.first { $0.name == PupilOrderFixture.receiver }!
        let goal = PupilOrderFixture.orderCommand
        let vm = AppModel(); vm.project = source
        await vm.sendChat("预演："+goal)
        guard let review = vm.pendingStudioReview else {
            check(false,"missing painter order review \(vm.chatMessages.map(\.text))"); return
        }
        check(vm.project == source && !vm.history.canUndo && review.plan.actions.first?.target == owner.name,
              "native chat names exact isolated group without touching live project")
        vm.finishStudioReview(review,apply:true)
        let expected = try ProjectFile.decode(JSONEncoder().encode(vm.project))
        check(expected.layer(owner.id)?.childPlaneOrder == .distance &&
              expected.camera == source.camera && expected.layers.filter{$0.id != owner.id} == source.layers.filter{$0.id != owner.id},
              "only the requested group is switched to per-ray distance ordering")
        await vm.sendChat("检查摄影设置")
        if let handoff = vm.pendingStudioHandoff,case .inspection(let text) = handoff.kind {
            check(text.contains("每条入瞳光线") && text.contains("组内"),"human readback explains centre preview versus offline ray order")
            vm.finishStudioHandoff(handoff,confirm:false)
        } else { check(false,"missing optical order inspection") }
        vm.undo()
        check(vm.project == source,"one native undo")
        await vm.sendChat(goal)
        check(vm.project == expected && vm.pendingStudioReview == nil,
              "ordinary exact prior command still applies directly without changing composer behavior")
        vm.undo()

        typealias Object = [String:Any]
        let scene:Object = ["kind":"scene","page":1]
        let complete:Object = ["outcome":"complete","note":"检查局部排序设置，未输出"]
        var session = AnimationAgent.Stage(project:source,goal:goal,at:0)
        func query(_ tool:String,_ args:Object) throws -> Object {
            let call = try StudioToolCall(id:"rank-read",name:tool,arguments:args)
            let r = session.read(call)
            _ = try StudioToolSession.Exchange(call:call,output:r)
            return r
        }
        var script:[(String,Object)] = [("inspect_project",scene)]
        _ = try query("inspect_project",scene)
        var i = 1, pages = 1
        while i <= pages {
            let a:Object = ["id":"multiplane","page":i]
            script.append(("describe_tool",a))
            let r = try query("describe_tool",a)
            pages = min(6,r["pages"] as? Int ?? 1); i += 1
        }
        let json = #"{"preset":"multiplane","target":"混合遮挡","shape":"distance","value":0}"#
        func edit(_ text:String) throws -> StudioToolCall {
            try .init(id:"rank-edit",name:"apply_edit",arguments:["action_json":text])
        }
        let changed = try edit(json.replacingOccurrences(of:"distance",with:"depth"))
        check(session.prepare(changed) == nil && session.draft == source,"Agent cannot replace true distance with Z-depth")
        let literal = try edit(json)
        guard let plan = session.prepare(literal) else { check(false,"exact pupil group order refused before application"); return }
        let edits = await PreparedPlan.prepareForEditor(plan,project:session.draft,at:0)
        let receive = AnimationAgent.Stage.receiving(&session,prepared:edits,requested:plan)
        guard receive["ok"] as? Bool == true, let receipt = receive["verify_with_inspect_layer_pose"] as? Object else {
            check(false,"no exact group order witness \(receive)"); return
        }
        script.append(("apply_edit",literal.arguments))
        _ = try query("inspect_project",scene)
        _ = try query("inspect_layer_pose",["target":"朱红近稿","time":0])
        _ = try query("inspect_layer_pose",["target":owner.name,"time":source.frameClock.seconds(1)])
        let early = try query("finish_task",complete)
        check(early["ok"] as? Bool == false && session.sealed() == nil,
              "generic, wrong layer and wrong time cannot verify a pupil order write")
        let r = try query("inspect_layer_pose",receipt)["child_painter_order"] as? Object
        check(r?["setting"] as? String == "distance" && r?["effective"] as? String == "distance" &&
              r?["basis"] as? String == "origin_per_raw_pupil_eye" &&
              r?["scope"] as? String == "owned_children_not_rendered",
              "typed readback is an exact native control, not reported pixels")
        let finish = try query("finish_task",complete)
        check(finish["completed"] as? Bool == true && session.sealed()?.editedProject == expected,
              "only verified pupil order edit can seal")
        script.append(("inspect_layer_pose",receipt)); script.append(("finish_task",complete))
        await pupilOrderWire(source:source,expected:expected,goal:goal,script:script)
        if failures.count == failed { print("PASS \(total-begin) mixed-depth pupil order composer/Agent rollback and optical scoped receipt.") }
    }
}

extension StudioChatTests {
    @MainActor static func pupilGrowthComposer() async throws {
        let begin = total, failed = failures.count
        let expected = try PupilGrowFixture.make("pinhole")
        let receiver = expected.layers.first { $0.name == PupilGrowFixture.growTarget }!
        var original = expected
        var smaller = receiver.maskStencils
        smaller[0].expandPixel = nil
        try MaskStackEdit.apply(.set(target:receiver.id,entries:smaller),in:&original)
        let goal = "蒙版堆栈 远处红幕 两级窗蒙版 添加:反相:0.8:组合成:外扩一像素"
        let vm = AppModel(); vm.project = original
        await vm.sendChat("预演："+goal)
        guard let r = vm.pendingStudioReview else { check(false,"native grow preview missing \(vm.chatMessages.map(\.text))"); return }
        check(r.proposed == expected && vm.project == original && !vm.history.canUndo && vm.exportRequests.isEmpty,
              "preview replaces only the explicitly addressed authored stencil and retains real linked clocks")
        vm.finishStudioReview(r,apply:true)
        let reopened = try ProjectFile.decode(JSONEncoder().encode(vm.project))
        let graph = try CompositeMaskGraph.plan(reopened)
        check(reopened == expected && graph.pupilExpansion().depth == 2,"two authored growth hops survive reopening")
        vm.undo()
        check(vm.project == original,"one exact local undo")

        typealias Object = [String:Any]
        let scene:Object = ["kind":"scene","page":1]
        let finish:Object = ["outcome":"complete","note":"核实外扩设置，不代表已出片"]
        var agent = AnimationAgent.Stage(project:original,goal:goal,at:0)
        func inspect(_ tool:String,_ args:Object) throws -> Object {
            let call = try StudioToolCall(id:"grow-state",name:tool,arguments:args)
            let result = agent.read(call)
            _ = try StudioToolSession.Exchange(call:call,output:result)
            return result
        }
        var script:[(String,Object)] = [("inspect_project",scene)]
        _ = try inspect("inspect_project",scene)
        var page = 1, count = 1, contract = ""
        while page <= count {
            let args:Object = ["id":"mask_stack","page":page]
            script.append(("describe_tool",args))
            let r = try inspect("describe_tool",args)
            contract += r["contract"] as? String ?? ""
            count = min(6,r["pages"] as? Int ?? 1); page += 1
        }
        check(contract.contains("per-pupil projected raster") && contract.contains("verify_with_inspect_mask_stack"),
              "tool discovery advertises the exact supported optical growth and witness")
        let json = #"{"preset":"mask_stack","target":"远处红幕","switchTo":"两级窗蒙版","text":"add:invert:0.8:composite:expand"}"#
        func editor(_ raw:String) throws -> StudioToolCall {
            try StudioToolCall(id:"grow-write",name:"apply_edit",arguments:["action_json":raw])
        }
        check(agent.prepare(try editor(json.replacingOccurrences(of:":expand",with:""))) == nil &&
              agent.draft == original,"cannot strip explicit edge expansion")
        let opt = try editor(json)
        guard let plan = agent.prepare(opt) else { check(false,"Agent refused exact one-source physical expansion"); return }
        let response = AnimationAgent.Stage.receiving(&agent,prepared:await PreparedPlan.prepareForEditor(plan,project:agent.draft,at:0),requested:plan)
        guard response["ok"] as? Bool == true,let receipt = response["verify_with_inspect_mask_stack"] as? Object else {
            check(false,"native grow witness not given \(response)"); return
        }
        _ = try inspect("inspect_project",scene)
        _ = try inspect("inspect_mask_stack",["target":"两级窗蒙版","time":0,"page":1])
        _ = try inspect("inspect_mask_stack",["target":"远处红幕","time":1.0/24,"page":1])
        let tooSoon = try inspect("finish_task",finish)
        check(tooSoon["ok"] as? Bool == false && agent.sealed() == nil,"unrelated source or time cannot attest recipient stack")
        let exact = try inspect("inspect_mask_stack",receipt)
        let row = (exact["items"] as? [Object])?.first
        check(exact["pupil_expansion_canvas_px"] as? Int == 2 && exact["pupil_expansion_taps"] as? Int == 9 &&
              row?["expand_pixel"] as? Bool == true && row?["inverted"] as? Bool == true &&
              exact["space"] as? String == "matte_expression_not_pixel_coverage",
              "resolved readback distinguishes per-edge nine taps, cumulative halo and actual pixels")
        let done = try inspect("finish_task",finish)
        check(done["completed"] as? Bool == true && agent.sealed()?.editedProject == expected,
              "exact Stage yields same editable optical project")
        script += [("apply_edit",opt.arguments),("inspect_mask_stack",receipt),("finish_task",finish)]
        await pupilGrowthWire(source:original,expected:expected,goal:goal,script:script)

        // An eight-entry compound stack must not be accepted on the
        // strength of a single four-entry page, even if it is repeated or
        // the receiver was inspected just before editing.
        let mixedGoal = PupilStackFixture.goal
        let source = try PupilStackFixture.base(pinhole:true)
        var result = source
        try PupilStackFixture.apply(to:&result)
        let model = AppModel(); model.project = source
        await model.sendChat("预演："+mixedGoal)
        guard let preview = model.pendingStudioReview else {
            check(false,"mixed pupil preview missing \(model.chatMessages.map(\.text))"); return
        }
        check(preview.proposed == result && model.project == source && !model.history.canUndo,
              "exact eight sources with independently editable expansion, mode and polarity")
        model.finishStudioReview(preview,apply:true)
        let saved = try ProjectFile.decode(JSONEncoder().encode(model.project))
        check(saved == result,"compound expression was not baked or reordered on reopen")
        model.undo()
        check(model.project == source,"one compound undo")
        agent = AnimationAgent.Stage(project:source,goal:mixedGoal,at:0)
        script.removeLast(3)
        for (tool,fields) in script { _ = try inspect(tool,fields) }
        _ = try inspect("inspect_mask_stack",receipt)
        let raw = #"{"preset":"mask_stack","target":"远处红幕","switchTo":"两级窗蒙版,纸边,隐藏叶组,阴影,灯光,窗框,亮斑,折痕","text":"add:invert:0.8:composite:expand subtract:normal:0.9:fill:expand add:normal:0.5:composite intersect:invert:1 add:normal:0.7 subtract:normal:1 add:normal:0.5 subtract:normal:0.8:expand"}"#
        for bad in [raw.replacingOccurrences(of:"灯光,窗框",with:"窗框,灯光"),
                    raw.replacingOccurrences(of:"0.8:expand",with:"0.8"),
                    raw.replacingOccurrences(of:":fill:expand",with:":expand"),
                    raw.replacingOccurrences(of:"0.7",with:"0.71")] {
            check(agent.prepare(try editor(bad)) == nil && agent.draft == source,
                  "no swapped sources, missing growth, lost fill-only flag or altered weight")
        }
        let call = try editor(raw)
        guard let prepared = agent.prepare(call) else { check(false,"compound preparation refused"); return }
        let got = AnimationAgent.Stage.receiving(&agent,prepared:await PreparedPlan.prepareForEditor(prepared,project:agent.draft,at:0),requested:prepared)
        guard let one = got["verify_with_inspect_mask_stack"] as? Object,
              let two = got["verify_with_inspect_mask_stack_page_2"] as? Object else {
            check(false,"missing compound receipts \(got)"); return
        }
        let second = try inspect("inspect_mask_stack",two)
        _ = try inspect("inspect_mask_stack",two)
        _ = try inspect("inspect_mask_stack",["target":"远处红幕","time":1.0/24,"page":1])
        let incomplete = try inspect("finish_task",finish)
        check(incomplete["ok"] as? Bool == false && agent.sealed() == nil,
              "pre-read, repeated or wrong-time page cannot complete a two-page witness")
        let first = try inspect("inspect_mask_stack",one)
        let items = (first["items"] as? [Object] ?? []) + (second["items"] as? [Object] ?? [])
        check(items.compactMap { $0["index"] as? Int } == Array(0..<8) &&
              items.compactMap { $0["expand_pixel"] as? Bool } == [true,true,false,false,false,false,false,true] &&
              items[1]["exclude_strokes"] as? Bool == true && items[2]["composited"] as? Bool == true,
              "all verified source flags and global indices on both pages")
        let completed = try inspect("finish_task",finish)
        check(completed["completed"] as? Bool == true && agent.sealed()?.editedProject == saved,
              "real mixed project on the exact complete witness")
        script += [("apply_edit",call.arguments),("inspect_mask_stack",one),("inspect_mask_stack",two),("finish_task",finish)]
        await pupilGrowthWire(source:source,expected:result,goal:mixedGoal,script:script)
        if let dir = ProcessInfo.processInfo.environment["ANIMUSE_PUPIL_STACK_AGENT"],
           let edited = agent.sealed()?.editedProject {
            let url = URL(fileURLWithPath:dir,isDirectory:true)
            try FileManager.default.createDirectory(at:url,withIntermediateDirectories:true)
            try JSONEncoder().encode(edited).write(to:url.appendingPathComponent("stack-pinhole.animuse"))
        }
        if failures.count == failed { print("PASS \(total-begin) projected pupil growth composer, exact Agent witness and rollback.") }
    }
}

extension StudioChatTests {
    @MainActor static func pupilRoutedInkComposer() async throws {
        let begin = total, fail = failures.count
        let original = try PupilRoutedInkFixture.make(pinhole:true)
        let goal = PupilRoutedInkFixture.goal
        var expected = original
        try PupilRoutedInkFixture.toggle(&expected,on:true)
        let vm = AppModel(); vm.project = original
        await vm.sendChat("预演："+goal)
        guard let review = vm.pendingStudioReview else {
            check(false,"Missing member-ink preview (vm.chatMessages.map(.text))"); return
        }
        check(review.proposed == expected && vm.project == original && !vm.history.canUndo,"authored only the selected group source flag")
        vm.finishStudioReview(review,apply:true)
        let reopened = try ProjectFile.decode(JSONEncoder().encode(vm.project))
        check(reopened == expected,"reopen keeps fixed source identity, free vectors and local condition")
        vm.undo()
        check(vm.project == original,"one-step undo restores group source, unaffected shots and camera")

        typealias Dict = [String:Any]
        var runner = AnimationAgent.Stage(project:original,goal:goal,at:0)
        func read(_ name:String,_ args:Dict) throws -> Dict {
            let call = try StudioToolCall(id:"routed-edits",name:name,arguments:args)
            let result = runner.read(call)
            _ = try StudioToolSession.Exchange(call:call,output:result)
            return result
        }
        let scene:Dict = ["kind":"scene","page":1], finish:Dict = ["outcome":"complete","note":"已检查联动墨线"]
        var script:[(String,Dict)] = [("inspect_project",scene)]
        _ = try read("inspect_project",scene)
        var page = 1,pages = 1
        while page <= pages {
            let args:Dict = ["id":"group_mask_members","page":page]
            script.append(("describe_tool",args))
            let response = try read("describe_tool",args)
            pages = min(6,response["pages"] as? Int ?? 1)
            page += 1
        }
        let stroke:Dict = ["target":PupilRoutedInkFixture.recipient,"time":0,"page":1]
        let prior = try read("inspect_mask_stack",stroke)
        check((prior["items"] as? [Dict])?.last?["expand_pixel"] as? Bool == false,"the previous closure did not expand raw ink")
        let json = #"{"preset":"group_mask_members","target":"两级窗蒙版","switchTo":"窗内墨线","shape":"expand"}"#
        func edit(_ body:String) throws -> StudioToolCall {
            try StudioToolCall(id:"routed-write",name:"apply_edit",arguments:["action_json":body])
        }
        let different = try edit(json.replacingOccurrences(of:"窗内墨线",with:"隐藏叶组"))
        let reverse = try edit(json.replacingOccurrences(of:"expand",with:"unexpand"))
        check(runner.prepare(different) == nil && runner.prepare(reverse) == nil,
              "Agent cannot substitute source or invert the requested flag")
        let tool = try edit(json)
        guard let plan = runner.prepare(tool) else { check(false,"literal optical member toggle declined"); return }
        let receipt = AnimationAgent.Stage.receiving(&runner,prepared:await PreparedPlan.prepareForEditor(plan,project:runner.draft,at:0),requested:plan)
        guard let address = receipt["verify_with_inspect_mask_stack"] as? Dict else {
            check(false,"no addressed recipient: (receipt)"); return
        }
        check(address["target"] as? String == PupilRoutedInkFixture.recipient,
              "receipt addresses the one actually affected sibling")
        _ = try read("inspect_mask_stack",["target":PupilRoutedInkFixture.group,"time":0,"page":1])
        _ = try read("inspect_mask_stack",["target":PupilRoutedInkFixture.recipient,"time":1.0/24,"page":1])
        let incomplete = try read("finish_task",finish)
        check(incomplete["ok"] as? Bool != true && runner.sealed() == nil,
              "old, wrong-target and wrong-time reads do not verify")
        let got = try read("inspect_mask_stack",address)
        let row = (got["items"] as? [Dict])?.last
        check(row?["operation"] as? String == "subtract" && row?["exclude_strokes"] as? Bool == true &&
              row?["expand_pixel"] as? Bool == true && row?["source_opacity"] as? Double == 0.82 &&
              got["authored_total"] as? Int == 0 && got["inherited_or_routed"] as? Bool == true,
              "checks evaluated risk-free opacity, exact raw source, and no baked recipient recipe")
        let done = try read("finish_task",finish)
        check(done["completed"] as? Bool == true && runner.sealed()?.editedProject == reopened,
              "verified route matches native reviewed result")
        script += [("apply_edit",tool.arguments),("inspect_mask_stack",address),("finish_task",finish)]
        await pupilGrowthWire(source:original,expected:reopened,goal:goal,script:script)

        var extra = original
        let existing = extra.layers.first { $0.name == PupilRoutedInkFixture.recipient }!
        var second = existing; second.name = "另一个接收者"; second.id = UUID(); second.order = extra.maxOrder+1
        extra.layers[extra.layerIndex(existing.parentID!)!].childIDs.append(second.id)
        extra.layers.append(second)
        runner = AnimationAgent.Stage(project:extra,goal:goal,at:0)
        for (name,args) in script.dropLast(3) { _ = try read(name,args) }
        guard let multi = runner.prepare(tool) else { check(false,"ungated native multi-recipient case"); return }
        let blocked = AnimationAgent.Stage.receiving(&runner,prepared:await PreparedPlan.prepareForEditor(multi,project:extra,at:0),requested:multi)
        check(blocked["ok"] as? Bool != true && runner.draft == extra,"multiple recipients require native manual review; Agent never commits only one")
        await vm.sendChat("预演："+goal)
        if let local = vm.pendingStudioReview { vm.finishStudioReview(local,apply:true) }
        await vm.sendChat("预演："+PupilRoutedInkFixture.restore)
        guard let restored = vm.pendingStudioReview else { check(false,"the explicit reverse toggle did not preview"); return }
        check(restored.proposed == original,"removing growth preserves original dark shape and raw silhouette routing")
        if let dir = ProcessInfo.processInfo.environment["ANIMUSE_PUPIL_ROUTED_AGENT"] {
            let out = URL(fileURLWithPath:dir,isDirectory:true)
            try FileManager.default.createDirectory(at:out,withIntermediateDirectories:true)
            try JSONEncoder().encode(reopened).write(to:out.appendingPathComponent("routed-pinhole.animuse"))
        }
        if fail == failures.count { print("PASS \(total-begin) projected group ink composer/Agent receipts, undo, reopening and scoped refusal.") }
    }
}

extension StudioChatTests {
    @MainActor static func pupilPNGComposer() async throws {
        let begin = total, fail = failures.count
        let source = try PupilPNGFixture.base()
        let goal = PupilPNGFixture.goal
        var expected = source
        try PupilPNGFixture.apply(to:&expected)
        let vm = AppModel()
        vm.project = source
        await vm.sendChat("预演："+goal)
        guard let r = vm.pendingStudioReview else {
            check(false,"missing bitmap mask review (vm.chatMessages.map(.text))"); return
        }
        check(r.proposed == expected && vm.project == source && !vm.history.canUndo &&
              r.proposed.assets == source.assets,"masked raster is local and original PNG unchanged; no saved state before review")
        vm.finishStudioReview(r,apply:true)
        let reopened = try ProjectFile.decode(JSONEncoder().encode(vm.project))
        check(reopened == expected,"round trip retains real PNG bytes and its stack flags")
        vm.undo()
        check(vm.project == source,"bitmap placement and eyes unchanged after undo")

        typealias Dict = [String:Any]
        var runner = AnimationAgent.Stage(project:source,goal:goal,at:0)
        func read(_ tool:String,_ args:Dict) throws -> Dict {
            let call = try StudioToolCall(id:"bitmap-matte",name:tool,arguments:args)
            let result = runner.read(call)
            _ = try StudioToolSession.Exchange(call:call,output:result)
            return result
        }
        let scene:Dict = ["kind":"scene","page":1]
        var script:[(String,Dict)] = [("inspect_project",scene)]
        _ = try read("inspect_project",scene)
        var page = 1, pages = 1, contract = ""
        while page <= pages {
            let args:Dict = ["id":"mask_stack","page":page]
            script.append(("describe_tool",args))
            let next = try read("describe_tool",args)
            contract += next["contract"] as? String ?? ""
            pages = min(6,next["pages"] as? Int ?? 1); page += 1
        }
        check(contract.contains("RGBA8 PNG") && contract.contains("never pinhole"),"Agent discovers exact alpha source scope")
        let raw = #"{"preset":"mask_stack","target":"远处红幕","switchTo":"两级窗蒙版,磨砂胶片","text":"add:normal:0.9:composite:expand subtract:normal:0.75:expand"}"#
        func edit(_ body:String) throws -> StudioToolCall {
            try StudioToolCall(id:"bitmap-edit",name:"apply_edit",arguments:["action_json":body])
        }
        let bad = try edit(raw.replacingOccurrences(of:"0.75:expand",with:"0.75:fill:expand"))
        check(runner.prepare(bad) == nil && runner.draft == source,"cannot silently apply fill-only stroke controls to a bitmap")
        let action = try edit(raw)
        guard let plan = runner.prepare(action) else { check(false,"valid raw PNG in a composed stack was refused"); return }
        let receipt = AnimationAgent.Stage.receiving(&runner,prepared:await PreparedPlan.prepareForEditor(plan,project:source,at:0),requested:plan)
        guard let witness = receipt["verify_with_inspect_mask_stack"] as? Dict else {
            check(false,"bitmap mask tool skipped its native witness (receipt)"); return
        }
        let finish:Dict = ["outcome":"complete","note":"确认已读回透明度设置"]
        _ = try read("inspect_project",scene)
        let early = try read("finish_task",finish)
        check(early["ok"] as? Bool == false && runner.sealed() == nil,"generic inspection cannot claim verified bitmap")
        let actual = try read("inspect_mask_stack",witness)
        let row = (actual["items"] as? [Dict])?.last
        check(row?["kind"] as? String == "image" && row?["expand_pixel"] as? Bool == true &&
              row?["composited"] as? Bool == false && row?["exclude_strokes"] as? Bool == false &&
              row?["source_display_gate"] as? Bool == false && row?["source_opacity"] as? Double == 0.83,
              "native receipt distinguishes hidden image alpha from isolated colour vector")
        let complete = try read("finish_task",finish)
        check(complete["completed"] as? Bool == true && runner.sealed()?.editedProject == reopened,
              "completed exactly the same local PNG-based project")
        script += [("apply_edit",action.arguments),("inspect_mask_stack",witness),("finish_task",finish)]
        await pupilGrowthWire(source:source,expected:expected,goal:goal,script:script)
        if let dir = ProcessInfo.processInfo.environment["ANIMUSE_PUPIL_PNG_AGENT"],
           let edited = runner.sealed()?.editedProject {
            let url = URL(fileURLWithPath:dir,isDirectory:true)
            try FileManager.default.createDirectory(at:url,withIntermediateDirectories:true)
            try JSONEncoder().encode(edited).write(to:url.appendingPathComponent("plate.animuse"))
        }
        if fail == failures.count { print("PASS \(total-begin) embedded PNG composer, exact Agent alpha witness and undo.") }
    }
}

extension StudioChatTests {
    @MainActor static func matteRevisionComposer() async throws {
        let start = total, fail = failures.count
        let original = try MatteRevisionFixture.base()
        for sequence in [false,true] {
            let goal = sequence ? MatteRevisionFixture.order : MatteRevisionFixture.strength
            let expected = MatteRevisionFixture.expected(original,sequence:sequence)
            let vm = AppModel(); vm.project = original
            await vm.sendChat("预演："+goal)
            guard let preview = vm.pendingStudioReview else {
                check(false,"named matte edit did not reach preview \(vm.chatMessages.map(\.text))"); return
            }
            check(preview.proposed == expected && vm.project == original &&
                  !vm.history.canUndo && vm.exportRequests.isEmpty,
                  "local preview contains only one authored change, no export")
            vm.finishStudioReview(preview,apply:true)
            let saved = try ProjectFile.decode(JSONEncoder().encode(vm.project))
            check(saved == expected,"named edit not baked or normalized on reopening")
            vm.undo()
            check(vm.project == original,"undo restores exactly the untouched document")
            typealias Obj = [String:Any]
            var stage = AnimationAgent.Stage(project:original,goal:goal,at:0)
            func inspect(_ tool:String,_ args:Obj) throws -> Obj {
                let call = try StudioToolCall(id:"matte-revise-read",name:tool,arguments:args)
                let result = stage.read(call)
                _ = try StudioToolSession.Exchange(call:call,output:result)
                return result
            }
            func write(_ raw:String) throws -> StudioToolCall {
                try StudioToolCall(id:"matte-revise-write",name:"apply_edit",arguments:["action_json":raw])
            }
            let scene:Obj = ["kind":"scene","page":1]
            let p1:Obj = ["target":MatteRevisionFixture.target,"page":1,"time":0]
            let p2:Obj = ["target":MatteRevisionFixture.target,"page":2,"time":0]
            var wire:[(String,Obj)] = [("inspect_project",scene)]
            _ = try inspect("inspect_project",scene)
            var page = 1,pages = 1, spec = ""
            while page <= pages {
                let args:Obj = ["id":"mask_stack","page":page]
                let got = try inspect("describe_tool",args)
                spec += got["contract"] as? String ?? ""
                pages = min(6,got["pages"] as? Int ?? 1)
                page += 1
                wire.append(("describe_tool",args))
            }
            check(spec.contains("shape strength") && spec.contains("Keep all other rows"),"discover native one-field/position contract")
            _ = try inspect("inspect_mask_stack",p1)
            let raw = sequence ? MatteRevisionFixture.wireOrder : MatteRevisionFixture.wireStrength
            let call = try write(raw)
            check(stage.prepare(call) == nil,"must inspect old second page before patching")
            _ = try inspect("inspect_mask_stack",["target":MatteRevisionFixture.target,"page":2,"time":1.0/24])
            check(stage.prepare(call) == nil,"wrong-time old second page does not authorize write")
            _ = try inspect("inspect_mask_stack",p2)
            wire += [("inspect_mask_stack",p1),("inspect_mask_stack",p2)]
            let malformed = sequence ? raw.replacingOccurrences(of:"隐藏叶组",with:"两级窗蒙版") :
                raw.replacingOccurrences(of:#","opacity":0.24"#,with:"")
            let wrong = try write(malformed)
            let full = try write(#"{"preset":"mask_stack","target":"远处红幕","switchTo":"窗框","text":"add:normal:0.24"}"#)
            check(stage.prepare(wrong) == nil && stage.prepare(full) == nil && stage.draft == original,
                  "changing anchor, omitting scalar or replacing stack is not authorized")
            guard let action = stage.prepare(call) else { check(false,"Agent refused exact named mask operation"); return }
            let out = AnimationAgent.Stage.receiving(&stage,prepared:await PreparedPlan.prepareForEditor(action,project:original,at:0),requested:action)
            guard let a = out["verify_with_inspect_mask_stack"] as? Obj,
                  let b = out["verify_with_inspect_mask_stack_page_2"] as? Obj else {
                check(false,"missing two post-edit receipts: \(out)"); return
            }
            let finish:Obj = ["outcome":"complete","note":"已检查整个有序蒙版"]
            let last = try inspect("inspect_mask_stack",b)
            let tooEarly = try inspect("finish_task",finish)
            check(tooEarly["ok"] as? Bool == false && stage.sealed() == nil,
                  "a before-edit read cannot stand in for first page of the new stack")
            let first = try inspect("inspect_mask_stack",a)
            let items = (first["items"] as? [Obj] ?? []) + (last["items"] as? [Obj] ?? [])
            let target = saved.layers.first { $0.name == MatteRevisionFixture.target }!
            check(items.compactMap { $0["source_id"] as? String } == target.maskStencils.map { $0.source.uuidString } &&
                  items.compactMap { $0["opacity"] as? Double } == target.maskStencils.map { $0.opacity },
                  "verified every source position and alpha strength across both pages")
            let complete = try inspect("finish_task",finish)
            check(complete["completed"] as? Bool == true && stage.sealed()?.editedProject == saved,
                  "published only the equivalent private physical mask edit")
            wire += [("apply_edit",call.arguments),("inspect_mask_stack",a),("inspect_mask_stack",b),("finish_task",finish)]
            await pupilGrowthWire(source:original,expected:expected,goal:goal,script:wire)
            if let folder = ProcessInfo.processInfo.environment["ANIMUSE_MATTE_PATCH_AGENT"],let edited = stage.sealed()?.editedProject {
                let url = URL(fileURLWithPath:folder,isDirectory:true)
                try FileManager.default.createDirectory(at:url,withIntermediateDirectories:true)
                try JSONEncoder().encode(edited).write(to:url.appendingPathComponent(sequence ? "mask-order.animuse" : "mask-strength.animuse"))
            }
        }
        if fail == failures.count { print("PASS \(total-start) named mask revision composer, exact two-page Agent before/after, reopen and undo.") }
    }
}

extension StudioChatTests {
    @MainActor static func plateRegistrationComposer() async throws {
        for (angle,mirror) in [(270,true),(90,true),(180,false)] {
            let phrase = PupilPlateRegistrationFixture.command(angle:angle,mirror:mirror)
            check(StudioDynamics.examples.contains(phrase),"keep tested native prompt registration example \(angle)")
        }
        for (suffix,angle,mirror,mirrorY) in PupilPlateRegistrationFixture.variants where suffix != "base" {
            try await checkPlateRegistration(suffix:suffix,angle:angle,mirror:mirror,mirrorY:mirrorY)
        }
    }

    @MainActor private static func checkPlateRegistration(suffix:String,angle:Int,mirror:Bool,mirrorY:Bool) async throws {
        let totalBefore = total, failedBefore = failures.count
        let original = try PupilPlateRegistrationFixture.base()
        let goal = PupilPlateRegistrationFixture.command(angle:angle,mirror:mirror,mirrorY:mirrorY)
        let expected = PupilPlateRegistrationFixture.expected(original,angle:angle,mirror:mirror,mirrorY:mirrorY)
        let local = AppModel()
        local.project = original
        await local.sendChat("预演："+goal)
        guard let review = local.pendingStudioReview else {
            check(false,"plate orientation did not preview \(local.chatMessages.map(\.text))"); return
        }
        check(review.proposed == expected && local.project == original &&
              review.proposed.assets == original.assets && local.exportRequests.isEmpty,
              "change only the native signed axes and angle; no bitmap import or render")
        local.finishStudioReview(review,apply:true)
        let reopened = try ProjectFile.decode(JSONEncoder().encode(local.project))
        check(reopened == expected,"encoded fixed angle/flip and all XY keys remain editable")
        local.undo()
        check(local.project == original,"one undo retains original raw PNG, controls and stack")
        if mirror || mirrorY {
            let reset = AppModel()
            reset.project = reopened
            await reset.sendChat("预演："+PupilPlateRegistrationFixture.command(angle:0,mirror:false))
            check(reset.pendingStudioReview?.proposed == original,
                  "reviewed 0-degree normal reset returns original bytes and XY keys")
        }

        typealias Obj = [String:Any]
        var stage = AnimationAgent.Stage(project:original,goal:goal,at:0)
        func read(_ name:String,_ fields:Obj) throws -> Obj {
            let call = try StudioToolCall(id:"pupil-plate-read",name:name,arguments:fields)
            let report = stage.read(call)
            _ = try StudioToolSession.Exchange(call:call,output:report)
            return report
        }
        func write(_ json:String) throws -> StudioToolCall {
            try StudioToolCall(id:"pupil-plate-write",name:"apply_edit",arguments:["action_json":json])
        }
        let scene:Obj = ["kind":"scene","page":1]
        let stack:Obj = ["target":PupilPlateRegistrationFixture.target,"time":0,"page":1]
        _ = try read("inspect_project",scene)
        var script:[(String,Obj)] = [("inspect_project",scene)]
        var page = 1,pages = 1, spec = ""
        while page <= pages {
            let fields:Obj = ["id":"mask_stack","page":page]
            let r = try read("describe_tool",fields)
            script.append(("describe_tool",fields))
            spec += r["contract"] as? String ?? ""
            pages = min(6,r["pages"] as? Int ?? 1); page += 1
        }
        check(spec.contains("hint normal (required)") && spec.contains("mirror for source-local X before rotation") &&
              spec.contains("vertical for Y, both for X and Y") && spec.contains("rotate required integer 0...359") &&
              spec.contains("embedded bytes unchanged"),
              "discover exact registration parameters and no destructive conversion")
        let wire = PupilPlateRegistrationFixture.wire(angle:angle,mirror:mirror,mirrorY:mirrorY)
        let intended = try write(wire)
        check(stage.prepare(intended) == nil && stage.draft == original,"read receiver before touching its hidden source")
        let gotBefore = try read("inspect_mask_stack",stack)
        let prior = (gotBefore["items"] as? [Obj])?.last
        check(prior?["plate_degrees"] as? Int == 0 && prior?["plate_mirrored"] as? Bool == false &&
              prior?["plate_mirrored_y"] as? Bool == false,
              "observe registered degrees and reflection separately from matte amount")
        script.append(("inspect_mask_stack",stack))
        let hint = PupilPlateRegistrationFixture.hint(mirror:mirror,mirrorY:mirrorY)
        let unsupported = try write(wire.replacingOccurrences(of:#""rotate":\#(angle)"#,with:#""rotate":360"#))
        let substituted = try write(wire.replacingOccurrences(of:#""rotate":\#(angle)"#,with:#""rotate":32"#))
        let fractional = try write(wire.replacingOccurrences(of:#""rotate":\#(angle)"#,with:#""rotate":89.5"#))
        let missing = try write(wire.replacingOccurrences(of:#","rotate":\#(angle)"#,with:""))
        let noDirection = try write(wire.replacingOccurrences(of:#","hint":"\#(hint)""#,with:""))
        let wrongAxis = try write(wire.replacingOccurrences(of:hint,with:"diagonal"))
        let flipped = try write(wire.replacingOccurrences(of:hint,with:hint == "normal" ? "mirror" : "normal"))
        let wrong = try write(wire.replacingOccurrences(of:"磨砂胶片",with:"两级窗蒙版"))
        check([unsupported,substituted,fractional,missing,noDirection,wrongAxis,flipped,wrong].allSatisfy { stage.prepare($0) == nil } &&
              stage.draft == original,"reject unsupported angles/axis, missing required fields, or disagreeing intent/source")
        guard let ready = stage.prepare(intended) else { check(false,"Agent rejected exact reviewed register edit"); return }
        let receipt = AnimationAgent.Stage.receiving(&stage,prepared:await PreparedPlan.prepareForEditor(ready,project:original,at:0),requested:ready)
        guard let witness = receipt["verify_with_inspect_mask_stack"] as? Obj else {
            check(false,"no addressed registration readback \(receipt)"); return
        }
        _ = try read("inspect_mask_stack",["target":"磨砂胶片","time":0,"page":1])
        _ = try read("inspect_mask_stack",["target":PupilPlateRegistrationFixture.target,"time":1.0/24,"page":1])
        let finish:Obj = ["outcome":"complete","note":"核验胶片方向"]
        let premature = try read("finish_task",finish)
        check(premature["ok"] as? Bool == false && stage.sealed() == nil,"old or wrong source/instant does not verify")
        let gotAfter = try read("inspect_mask_stack",witness)
        let edited = (gotAfter["items"] as? [Obj])?.last
        check(edited?["plate_degrees"] as? Int == angle && edited?["plate_mirrored"] as? Bool == mirror &&
              edited?["plate_mirrored_y"] as? Bool == mirrorY &&
              prior?["opacity"] as? Double == edited?["opacity"] as? Double &&
              edited?["source_display_gate"] as? Bool == false &&
              edited?["source_id"] as? String == prior?["source_id"] as? String,
              "read back actual orientation as well as unchanged source identity, optics and operand")
        let done = try read("finish_task",finish)
        check(done["completed"] as? Bool == true && stage.sealed()?.editedProject == reopened,
              "seal only the same editable local project")
        script += [("apply_edit",intended.arguments),("inspect_mask_stack",witness),("finish_task",finish)]
        await pupilGrowthWire(source:original,expected:expected,goal:goal,script:script)
        if let path = ProcessInfo.processInfo.environment["ANIMUSE_PLATE_REGISTER_AGENT"],
           let p = stage.sealed()?.editedProject {
            let url = URL(fileURLWithPath:path,isDirectory:true)
            try FileManager.default.createDirectory(at:url,withIntermediateDirectories:true)
            try JSONEncoder().encode(p).write(to:url.appendingPathComponent("register-"+suffix+".animuse"))
        }
        if failedBefore == failures.count { print("PASS \(total-totalBefore) PNG registration \(suffix) composer, Agent receipt, undo and re-opening.") }
    }
}

extension StudioChatTests {
    @MainActor static func plateOffsetComposer() async throws {
        let start = total, failed = failures.count
        for (suffix,angle,mirror,mirrorY,delta) in PupilPlateOffsetFixture.variants {
            let original = PupilPlateRegistrationFixture.expected(try PupilPlateRegistrationFixture.base(),
                angle:angle,mirror:mirror,mirrorY:mirrorY)
            let expected = PupilPlateOffsetFixture.expected(original,delta)
            let phrase = PupilPlateOffsetFixture.command(delta)
            let local = AppModel()
            local.project = original
            await local.sendChat("预演："+phrase)
            guard let review = local.pendingStudioReview else {
                check(false,"offset did not preview: \(local.chatMessages.map(\.text))"); continue
            }
            check(review.proposed == expected && local.project == original && local.exportRequests.isEmpty,
                  "composer changes only bounds/pivot inside review")
            local.finishStudioReview(review,apply:true)
            check(try ProjectFile.decode(JSONEncoder().encode(local.project)) == expected,
                  "save/reopen retains position without rewriting source pixels or animation")
            local.undo()
            check(local.project == original,"offset undo restores native frame exactly")

            typealias Obj = [String:Any]
            var stage = AnimationAgent.Stage(project:original,goal:phrase,at:0)
            func read(_ name:String,_ fields:Obj) throws -> Obj {
                let call = try StudioToolCall(id:"plate-offset-read",name:name,arguments:fields)
                let report = stage.read(call)
                _ = try StudioToolSession.Exchange(call:call,output:report)
                return report
            }
            func write(_ json:String) throws -> StudioToolCall {
                try StudioToolCall(id:"plate-offset-write",name:"apply_edit",arguments:["action_json":json])
            }
            func point(_ page:Obj) -> Vec2? {
                guard let rows = page["items"] as? [Obj],
                      let arr = rows.last?["plate_anchor"] as? [Double], arr.count == 2 else { return nil }
                return Vec2(arr[0],arr[1])
            }
            let scene:Obj = ["kind":"scene","page":1]
            let receiver = PupilPlateRegistrationFixture.target
            let stack:Obj = ["target":receiver,"time":0,"page":1]
            _ = try read("inspect_project",scene)
            var script:[(String,Obj)] = [("inspect_project",scene)]
            var page = 1,pages = 1,spec = ""
            while page <= pages {
                let fields:Obj = ["id":"mask_stack","page":page]
                let report = try read("describe_tool",fields)
                script.append(("describe_tool",fields))
                spec += report["contract"] as? String ?? ""
                pages = min(6,report["pages"] as? Int ?? 1); page += 1
            }
            check(spec.contains("shape plate_offset") && spec.contains("plate_anchor") &&
                  spec.contains("hint normal (required)") && spec.contains("Keep all other rows/options."),
                  "new bounded offset remains discoverable alongside old registration and stack edits")
            let wire = PupilPlateOffsetFixture.wire(delta)
            let intended = try write(wire)
            check(stage.prepare(intended) == nil,"exact holder must inspect the addressed authored row first")
            let before = try read("inspect_mask_stack",stack)
            script.append(("inspect_mask_stack",stack))
            let bad = [
                wire.replacingOccurrences(of:#","moveX":\#(delta.x)"#,with:""),
                wire.replacingOccurrences(of:#""moveX":\#(delta.x)"#,with:#""moveX":0.1"#),
                wire.replacingOccurrences(of:#""moveY":\#(delta.y)"#,with:#""moveY":64.25"#),
                wire.replacingOccurrences(of:#""moveY":\#(delta.y)"#,with:#""moveY":0.25"#),
                wire.replacingOccurrences(of:PupilPlateRegistrationFixture.source,with:"两级窗蒙版")
            ]
            check(try bad.allSatisfy{ stage.prepare(try write($0)) == nil } && stage.draft == original,
                  "wrong or absent axis, off-grid shift, overflow and wrong source never stage")
            guard let ready = stage.prepare(intended) else { check(false,"approved offset did not prepare"); continue }
            let receipt = AnimationAgent.Stage.receiving(&stage,prepared:await PreparedPlan.prepareForEditor(ready,project:original,at:0),requested:ready)
            guard let witness = receipt["verify_with_inspect_mask_stack"] as? Obj else {
                check(false,"offset did not return exact receiver witness: \(receipt)"); continue
            }
            let wrongTime = try read("inspect_mask_stack",["target":receiver,"time":1.0/24,"page":1])
            let wrongTarget = try read("inspect_mask_stack",["target":PupilPlateRegistrationFixture.source,"time":0,"page":1])
            let finish:Obj = ["outcome":"complete","note":"核验胶片亚像素位移"]
            let premature = try read("finish_task",finish)
            check(point(wrongTime) == nil && point(wrongTarget) == nil && premature["ok"] as? Bool == false,
                  "different receiver/time never exposes the position or seals the change")
            let after = try read("inspect_mask_stack",witness)
            if let p = point(before), let q = point(after) {
                check((q-p-delta).length < 1e-8,"read back the actual projected native plate corner and exact delta")
            } else { check(false,"missing scoped projected anchor") }
            let done = try read("finish_task",finish)
            check(done["completed"] as? Bool == true && stage.sealed()?.editedProject == expected,
                  "seal only the same editable positioned plate after sampled readback")
            script += [("apply_edit",intended.arguments),("inspect_mask_stack",witness),("finish_task",finish)]
            await pupilGrowthWire(source:original,expected:expected,goal:phrase,script:script)
            if let path = ProcessInfo.processInfo.environment["ANIMUSE_PLATE_REGISTER_AGENT"],
               let p = stage.sealed()?.editedProject {
                let url = URL(fileURLWithPath:path,isDirectory:true)
                try FileManager.default.createDirectory(at:url,withIntermediateDirectories:true)
                try JSONEncoder().encode(p).write(to:url.appendingPathComponent("register-"+suffix+".animuse"))
            }
        }
        if failed == failures.count { print("PASS \(total-start) native and Agent subpixel offset checks, old states preserved.") }
    }
}
