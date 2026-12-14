import Foundation

extension StudioChatTests {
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
        for kind in StudioBatchEdit.allCases {
            let prompt = kind.example
            var p = base
            switch kind {
            case .stagger:
                for name in ["提示","提示二","提示三"] {
                    try StageLanes.apply(.note(name:name,text:"字幕",start:0,end:1),in:&p)
                }
            case .balance: p = try LiveCast.example().project
            case .ensemble: p.layers = []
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
            let edit = PreparedPlan(checked,project:p,at:0)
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
            case .reuse:
                check(next.layers.dropFirst().allSatisfy { $0.portableLeaf == p.layers[1].portableLeaf } &&
                      next.assets == p.assets,"23 fill leaves only")
            case .plates:
                let eyes = next.layerCompList.first?.visibility
                check(next.layers == p.layers && eyes?[p.layers[0].id] == true && eyes?[p.layers[1].id] == true &&
                      eyes?[p.layers[2].id] == false && eyes?[p.layers[3].id] == true,"23 isolate within the batch")
            case .stagger:
                check(next.layers.first(where:{ $0.name == "提示二" })?.stageLane?.span?.start == next.frameClock.seconds(8),"23 stagger")
            case .ensemble: check(LiveCast.heads(in:next).count == 2 && next.actionInstanceList.count == 2,"23 two roles")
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
        for bad in ["沿线笔压 星 0 1,nan #000000 #121212","网格多钉 星 2 2 2 1,1,1 1,2,3","分段变速 星 0,0 4,0 8,8","区间审片 timeline 0 45 0 空"] {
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
        for row in StudioWorkflow.all {
            let query = StudioDiscovery.localPlan("检查制作流程 " + row.id)
            check(query?.actions.first?.target == row.id,"23 inspect " + row.id)
        }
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
