import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

extension StudioChatTests {
    static let qcWire = #"[{"preset":"inspect_stage","shape":"picture_qc","from":0,"to":47,"target":"12,36"}]"#

    private static func qcScene() throws -> Project {
        var p = Project(name:"晴夜 · 审片测试")
        p.canvasWidth = 160; p.canvasHeight = 90; p.duration = 2; p.fps = 24
        p.transparentBackground = true
        p.markers = [Marker(time:0,name:"1 · 午后"),Marker(time:0.5,name:"2 · private_title"),
                     Marker(time:1,name:"书签"),Marker(time:1.5,name:"3 · 晨光")]
        func plate(_ title:String,_ shapes:[VectorShape],_ frames:Set<Int>,travel:Bool=false) -> Layer {
            let art = VectorArt(shapes:shapes)
            var layer = Layer(name:title,kind:.vector,art:art,bounds:art.bounds)
            for f in 0..<48 {
                layer.anim.opacity.setKey(time:p.frameClock.seconds(f),value:frames.contains(f) ? 1:0,easing:.linear)
            }
            if travel {
                layer.anim.x.setKey(time:1.5,value:0,easing:.linear)
                layer.anim.x.setKey(time:47.0/24,value:72,easing:.linear)
            }
            return layer
        }
        let rect = Rect(minX:-2,minY:-2,maxX:162,maxY:92)
        let afternoon = Set(0..<12), night = Set((12..<30).filter { ![24,26,27].contains($0) }), day = Set(32..<48)
        let landscape = afternoon.union(night).union(day)
        for (hex,frames) in [("#DA523E",afternoon),("#123A8C",night),("#58CCB6",day),("#FFFFFF",Set([24])),("#000000",Set([26,27]))] {
            p.layers.append(plate(hex,[VectorShape(fillHex:hex,commands:Shapes.rect(rect))],frames))
        }
        let ridge = VectorShape(fillHex:"#18344B",commands:[.move(Vec2(-1,65)),.line(Vec2(13,56)),
            .line(Vec2(46,70)),.line(Vec2(108,49)),.line(Vec2(140,68)),.line(Vec2(165,52)),
            .line(Vec2(165,92)),.line(Vec2(-1,92)),.close])
        let sea = VectorShape(fillHex:"#0B1B37",commands:Shapes.rect(Rect(minX:-1,minY:77,maxX:161,maxY:92)))
        p.layers.append(plate("山海",[ridge,sea],landscape))
        let sun = VectorShape(fillHex:"#FFD870",commands:Shapes.circle(center:Vec2(32,26),r:13))
        p.layers.append(plate("日轮",[sun],afternoon.union(day),travel:true))
        let moon = VectorShape(fillHex:"#EEFAFF",commands:Shapes.circle(center:Vec2(124,30),r:10))
        p.layers.append(plate("月轮",[moon],night))
        try ProjectFile.validate(p)
        return p
    }

    private static func qcProbes() throws {
        func flat(_ b:UInt8, _ a:UInt8 = 255) -> [UInt8] { [b,b,b,a] }
        let frames:[UInt8] = [99,99,99,99,99,99,24,24,24,24,24,24,255,24,0,0,144]
        let w = PictureQC.Window(first:0,last:16,cuts:[6,9],width:1,height:1,rate:12)
        let result = try PictureQC.measure(w) { flat(frames[$0]) }
        check(result.findings.map(\.kind) == [.still,.missedCut,.flash,.white,.black,.jump],"QC planned cut, held span, missed cut, flash, black")
        check(result.findings.contains(.init(kind:.black,first:14,last:15,value:1000)),"QC grouped black range")
        check(!result.findings.contains(where:{$0.kind == .jump && [6,12,13].contains($0.first)}),"QC no duplicate flashes or expected cuts")
        let fade = try PictureQC.measure(w) { flat(UInt8(40+$0)) }
        check(!fade.findings.contains(where:{$0.kind == .still}),"QC slow fade is not a hold")
        let bad:[PictureQC.Window] = [
            .init(first:0,last:PictureQC.maximumFrames,cuts:[],width:1,height:1,rate:24),
            .init(first:2,last:3,cuts:[2],width:1,height:1,rate:24),
            .init(first:0,last:2,cuts:[],width:257,height:1,rate:24),
            .init(first:0,last:2,cuts:[],width:1,height:1,rate:.nan)
        ]
        for invalid in bad { check((try? PictureQC.measure(invalid){ _ in flat(0) }) == nil,"QC reject invalid window") }
        let long = PictureQC.Window(first:0,last:359,cuts:[],width:1,height:1,rate:24)
        let noisy = try PictureQC.measure(long) { flat([40,133,230][$0%3]) }
        check(noisy.findings.count == 359 && noisy.readback.contains("前 24") && noisy.plannerHints.count <= 3 &&
              noisy.plannerHints.allSatisfy({$0.utf8.count <= 120}),"QC adversarial 360-frame metrics are bounded")
        // Long sequences stay in one streaming analysis. The old 360-frame
        // boundary is inside this flash and the following continuous hold.
        let minute = PictureQC.Window(first:0,last:1439,cuts:[720],width:1,height:1,rate:24)
        var nextFrame = 0
        let whole = try PictureQC.measure(minute) { frame in
            guard frame == nextFrame else { throw PictureQC.Problem.pixels(frame) }
            nextFrame += 1
            if frame == 360 { return flat(255) }
            if (1079...1081).contains(frame) { return flat(0) }
            return flat(frame < 720 ? 100 : 180)
        }
        check(nextFrame == PictureQC.maximumFrames && whole.window.length == 1440 &&
              whole.findings.contains(where:{ $0.kind == .flash && $0.first == 360 }) &&
              whole.findings.contains(where:{ $0.kind == .still && $0.first == 361 && $0.last == 719 }) &&
              whole.findings.contains(where:{ $0.kind == .black && $0.first == 1079 && $0.last == 1081 }) &&
              !whole.findings.contains(where:{ $0.kind == .jump && $0.first == 720 }),
              "QC full minute retains temporal evidence across the former window boundary")
        check(whole.countsByKind.values.reduce(0,+) == whole.findings.count &&
              whole.countsByKind[.flash] == 1 && whole.plannerHints.count <= 3,
              "QC long report has complete local category totals and bounded model hints")
        for kind in PictureQC.Kind.allCases {
            check(whole.filteredFindings(kind).count == (whole.countsByKind[kind] ?? 0) &&
                  whole.filteredFindings(kind).allSatisfy { $0.kind == kind },
                  "QC local filtering matches full untruncated category totals")
        }
        check(whole.filteredFindings(nil) == whole.findings && whole.readback.contains("全部候选分类：") &&
              whole.plannerHints.allSatisfy { !$0.contains("全部候选分类") },
              "QC local full report totals do not expand cloud disclosure")
        do {
            _ = try PictureQC.measure(minute) { frame in frame == 1439 ? nil : flat(100) }
            check(false,"QC long sequence must reject a missing last frame")
        } catch PictureQC.Problem.pixels(let frame) {
            check(frame == 1439,"QC never reports incomplete long sequences as successful")
        }
        let clear = try PictureQC.measure(long){ _ in flat(0,0) }
        check(clear.findings == [.init(kind:.clear,first:0,last:359,value:1000)],"QC transparency is not black")
        let tiny = PictureQC.Window(first:0,last:11,cuts:[],width:20,height:20,rate:24)
        let moving = try PictureQC.measure(tiny){ f in
            var image = Array(repeating:UInt8(100),count:1600)
            image[f*4] = 60
            return image
        }
        check(moving.findings.isEmpty,"QC small moving subject is not a frozen shot")

        // A 1% local transient is invisible to the whole-frame 28% threshold.
        let patch = PictureQC.Window(first:0,last:2,cuts:[],width:40,height:40,rate:24)
        var base = Array(repeating:UInt8(100),count:40*40*4)
        for i in stride(from:3,to:base.count,by:4) { base[i] = 255 }
        var flash = base
        for i in 0..<16 { flash[i*4] = 240 }
        let local = try PictureQC.measure(patch) { $0 == 1 ? flash : base }
        check(local.findings.map(\.kind) == [.flash] && local.findings.first?.first == 1 &&
              local.findings.first?.last == 1 && local.peakChange < 280,"QC detects a local flash from actual pixels")
        let persistent = try PictureQC.measure(patch) { $0 == 0 ? base : flash }
        check(persistent.findings.isEmpty,"QC persistent local change is not a flash")
        var noise = base; noise[0] = 240
        let noisyPixel = try PictureQC.measure(patch) { $0 == 1 ? noise : base }
        check(noisyPixel.findings.isEmpty,"QC rejects isolated one-pixel noise")
        for cut in [1,2] {
            let split = PictureQC.Window(first:0,last:2,cuts:[cut],width:40,height:40,rate:24)
            let report = try PictureQC.measure(split) { $0 == 1 ? flash : base }
            check(!report.findings.contains(where:{$0.kind == .flash}),"QC local flash cannot cross planned cut")
        }
    }

    @MainActor static func pictureQCProof(session:URLSession) async throws {
        let entered = total, beforeFailures = failures.count
        try qcProbes()
        let local = "像素审片 0到47帧 切点12,36"
        let natural = "请帮我检查第0到47帧有没有黑帧或跳变，切点12,36"
        let expected = try PlanParser.parse(qcWire)
        let command = expected.actions[0]
        let p = try qcScene()
        for prompt in [local, natural, "picture qc 0 through 47 cuts 12,36", "检查画面 第0帧至第47帧，切点12、36"] {
            let plan = try await builtin(prompt,p)
            check(plan.actions == expected.actions,"QC local grammar "+prompt)
        }
        check(StudioDiscovery.localPlan(natural) == nil,"QC natural command reaches provider")
        let automatic = try StudioPictureQC.Request(first:0,last:47,explicitCuts:nil).window(p)
        check(automatic.cuts == [12,36] && automatic.width == 160 && automatic.height == 90,"QC Director markers, no ordinary bookmarks")
        var padded = p
        padded.markers = [Marker(time:0,name:"01 · Start"),Marker(time:0.5,name:"02 · Cut"),
                          Marker(time:1,name:"00 · Not a shot"),Marker(time:1.25,name:"+3 · Not a shot"),
                          Marker(time:1.5,name:"03 · Cut")]
        let paddedWindow = try StudioPictureQC.Request(first:0,last:47,explicitCuts:nil).window(padded)
        check(paddedWindow.cuts == [12,36],"QC recognizes zero-padded numbered director markers without accepting zero or signed labels")
        for invalid in [[12,12],[36,12]] {
            check((try? StudioPictureQC.Request(first:0,last:47,explicitCuts:invalid).window(p)) == nil,
                  "QC direct request rejects unordered or duplicate explicit cuts")
        }
        var longer = p; longer.duration = longer.frameClock.seconds(1440)
        let longRequest = try StudioPictureQC.Request(first:0,last:1439,explicitCuts:[]).window(longer)
        check(longRequest.length == 1440,"QC native request accepts full minute")
        let longPlan = try await builtin("像素审片 0到1439帧 无切点",longer)
        check(longPlan.actions.count == 1 && StudioPictureQC.decode(longPlan.actions[0])?.last == 1439,
              "QC explicit chat command reaches the same expanded native limit")
        var fractional = p; try fractional.setFrameRate(numerator:30_000,denominator:1001)
        fractional.canvasWidth = 1920; fractional.canvasHeight = 1080
        let sub = try StudioPictureQC.Request(first:14,last:51,explicitCuts:nil).window(fractional)
        check(sub.cuts == [15,45] && sub.width == 256 && sub.height == 144 && nearly(sub.rate,30000.0/1001),"QC fractional project and bounded aspect")
        for wire in [CloudProvider.openAI,.anthropic] {
            let provider = CloudPlanner(baseURL:"https://example.invalid/qc14/v1",apiKey:"fixture",model:"unit",provider:wire,session:session)
            let proposed = try await provider.plan(prompt:natural,context:PlannerContext(project:p))
            let tx = PreparedPlan.baked(proposed, project: p, at: 0)
            check(tx.effects == expected.actions && tx.editedProject == nil && proposed.actions == expected.actions,"QC \(wire) typed, uncommitted handoff")
            let host = AppModel(); host.project = p
            _ = host.performChatEffects(tx.effects)
            if let ticket = host.pendingStudioHandoff, case .picture(let req) = ticket.kind {
                check(req.explicitCuts == [12,36] && host.lastPictureResult == nil,"QC \(wire) awaiting confirmation")
                host.finishStudioHandoff(ticket,confirm:false)
            } else { check(false,"QC \(wire) no gate") }
            for prompt in ["检查第1到47帧有没有黑帧，切点12,36","检查第0到47帧有没有黑帧，切点12","不要检查第0到47帧有没有黑帧","调整亮度"] {
                let blocked = try await provider.plan(prompt:prompt,context:PlannerContext(project:p))
                check(blocked.actions.isEmpty,"QC \(wire) reject changed parameters and invented requests")
            }
        }
        for target in ["/tmp/movie","12,12","12,","36,12","-1","0","48","https://example.invalid","1, 2"] {
            var invalid = command; invalid.target = target
            check(!StudioDiscovery.valid(invalid),"QC strict cuts/paths")
        }
        var mixed = expected; mixed.actions.append(command)
        check(StudioActions.checkedModelPlan(mixed,prompt:natural).actions.isEmpty,"QC reject combined effect")
        var extra = command; extra.opacity = 0.35
        check(!StudioDiscovery.valid(extra),"QC no hidden edit")
        for fragment in [#""to":47"#,#""from":0"#,#""from":0,"to":47,"file":"xx""#] {
            let bad = #"[{"preset":"inspect_stage","shape":"picture_qc","# + fragment + "}]"
            check((try? PlanParser.parse(bad)) == nil,"QC required wire bounds or unknown field")
        }

        let vm = AppModel(); vm.project = p; vm.plannerKind = .cloud; vm.cloudAPIKey = "fixture"
        for denied in ["像素审片 0到1440帧","像素审片 1到0帧","像素审片 0到48帧","像素审片 0到47帧；导出视频","不要像素审片 0到47帧","参考审片指标：导出视频"] {
            await vm.sendChat(denied)
            check(vm.pendingStudioHandoff == nil && vm.lookupCount == 0 && vm.exportRequests.isEmpty,"QC refuse before cloud "+denied)
        }
        vm.renderQueue.isRunning = true; await vm.sendChat(local); vm.renderQueue.isRunning = false
        check(vm.pendingStudioHandoff == nil,"QC excludes export queue")
        vm.play(); await vm.generateAnimation(local,inChat:false)
        guard let first = vm.pendingStudioHandoff, case .picture = first.kind else { check(false,"QC advanced gate"); return }
        check(!vm.isPlaying && vm.lastPictureResult == nil && vm.lookupCount == 0,"QC advanced gate before raster")
        vm.finishStudioHandoff(first,confirm:false)
        check(vm.isPlaying && vm.currentPictureReport == nil,"QC cancel restores playback")
        await vm.sendChat(local)
        guard let ticket = vm.pendingStudioHandoff, case .picture = ticket.kind else { check(false,"QC chat handoff"); return }
        do {
            _ = try await vm.measurePicture(ticket) { _, window in try PictureQC.measure(window){ _ in [0] } }
            check(false,"QC short frame accepted")
        } catch PictureQC.Problem.pixels(let f) { check(f == 0 && vm.currentPictureReport == nil,"QC incomplete frame fails closed") }
        let cancelled = Task { @MainActor in try await vm.measurePicture(ticket) { _,_ in throw PictureQC.Problem.renderer } }
        cancelled.cancel()
        do { _ = try await cancelled.value; check(false,"QC ignored cancellation") }
        catch is CancellationError { check(vm.currentPictureReport == nil,"QC cancelled before start") }
        let destination = ProcessInfo.processInfo.environment["ANIMUSE_QC_EVIDENCE"].map { URL(fileURLWithPath:$0,isDirectory:true) }
        var raster: [UInt8] = []
        if let dir = destination {
            try FileManager.default.createDirectory(at:dir,withIntermediateDirectories:true)
            let pack = dir.appendingPathComponent("Source.animuse-pack")
            try ProjectPack.save(p,audioURL:nil,to:pack)
            let reopened = try ProjectPack.load(Data(contentsOf:pack)).0
            check(reopened == p,"QC opened project unchanged")
            let html = HTMExport.encode(project:reopened,audio:nil,options:.init(fps:p.fps))
            try Data(html.utf8).write(to:dir.appendingPathComponent("Source.html"))
            let process = Process(); process.executableURL = URL(fileURLWithPath:"/usr/bin/env")
            process.arguments = ["python3","-B","StudioChatTests/picture_qc_renderer.py",dir.path]
            try process.run(); process.waitUntilExit()
            guard process.terminationStatus == 0 else { throw PictureQC.Problem.renderer }
            let raw = dir.appendingPathComponent("stream.bgra")
            raster = [UInt8](try Data(contentsOf:raw))
            check(raster.count == 48*160*90*4,"QC real HTML raster size")
        }
        let frameBytes = 160*90*4
        let report = try await vm.measurePicture(ticket) { snapshot, w in
            check(snapshot == p && w == automatic,"QC snapshot and pixel window")
            return try PictureQC.measure(w) { f in
                if !raster.isEmpty { return Array(raster[f*frameBytes..<(f+1)*frameBytes]) }
                let shade:UInt8 = [24:255,26:0,27:0,30:0,31:0][f] ?? (f < 12 ? 210 : (f < 32 ? 55:175))
                var x = [UInt8](repeating:shade,count:frameBytes)
                for i in stride(from:3,to:frameBytes,by:4) { x[i] = (30...31).contains(f) ? 0:255 }
                return x
            }
        }
        let findings = report.findings
        for (kind,a,b) in [(PictureQC.Kind.still,0,11),(.still,12,23),(.flash,24,24),(.white,24,24),(.black,26,27),(.clear,30,31),(.jump,32,32),(.missedCut,36,36)] {
            check(findings.contains { $0.kind == kind && $0.first == a && $0.last == b },"QC \(kind) F\(a)-\(b)")
        }
        check(!findings.contains { $0.kind == .jump && $0.first == 12 },"QC valid cut not reported")
        if let dir = destination {
            check(!findings.contains{ $0.kind == .still && $0.first >= 36 },"QC moving sun verified from render")
            try Data(report.readback.utf8).write(to:dir.appendingPathComponent("Findings.txt"))
            let encoder = JSONEncoder(); encoder.outputFormatting = [.sortedKeys,.prettyPrinted]
            try encoder.encode(findings).write(to:dir.appendingPathComponent("Findings.json"))
            try encoder.encode(report.plannerHints).write(to:dir.appendingPathComponent("OptInMetrics.json"))
        }
        var context = PlannerContext(project:p)
        vm.addPictureHints(to:&context,followUp:nil)
        check(!context.studioHints.contains { $0.hasPrefix("QC14") },"QC no opt-in, no provider metrics")
        vm.addPictureHints(to:&context,followUp:StudioPictureQC.followUp("参考审片指标：分析第24帧"))
        let hints = context.studioHints.prefix(3).joined()
        check(hints.contains("flash:24-24") && !hints.contains("private_title") && !hints.contains("base64") &&
              PlannerPrompts.shared(context,compact:true).contains("flash:24-24"),"QC numeric-only scoped model input")
        var wireAudit = [[String:String]]()
        for provider in [CloudProvider.openAI,.anthropic] {
            for optIn in [false,true] {
                var draft = PlannerContext(project:p)
                vm.addPictureHints(to:&draft,followUp:optIn ? "看看第24帧":nil)
                var input = CloudWire.ChatInput(provider:provider,baseURL:"https://example.invalid/qc14/v1",
                    apiKey:"fixture",model:"unit",system:CloudPlanner.systemPrompt(context:draft),user:"看看第24帧",feedback:[])
                input.generation.requiredMaxTokens = 64000
                let request = CloudWire.chatRequest(input)
                guard let body = request.httpBody, let json = try JSONSerialization.jsonObject(with:body) as? [String:Any],
                      let messages = json["messages"] as? [[String:String]] else { check(false,"QC wire serialization"); continue }
                let sys = (json["system"] as? String) ?? messages.first(where:{$0["role"] == "system"})?["content"] ?? ""
                let roleText = messages.allSatisfy { Set($0.keys) == ["role","content"] }
                let media = ["data:image/","image_url","\"type\":\"image\"","iVBORw0KGgo"].contains(where:{sys.contains($0)})
                let match = sys.contains("flash:24-24") && sys.contains("QC14 candidates")
                check(roleText && !media && match == optIn,"QC \(provider) text-only model wire; metrics=\(optIn)")
                wireAudit.append(["provider":String(describing:provider),"consent":String(optIn),
                    "textMessagesOnly":String(roleText),"imagesPresent":String(media),"metricsPresent":String(match)])
            }
        }
        if let dir = destination {
            let bytes = try JSONSerialization.data(withJSONObject:wireAudit,options:[.prettyPrinted,.sortedKeys])
            try bytes.write(to:dir.appendingPathComponent("WireAudit.json"))
        }
        check(vm.project == p && vm.history.undoStack.isEmpty && vm.exportRequests.isEmpty && !vm.isPlaying && vm.currentTime == 0,"QC actual controller is read-only")
        let fabricated = PictureQC.Finding(kind:.still,first:40,last:40,value:777)
        check(!vm.locatePicture(fabricated,ticket:ticket),"QC reject fabricated seek")
        guard let flash = findings.first(where:{$0.kind == .flash}) else { check(false,"QC flash seek fixture"); return }
        check(vm.locatePicture(flash,ticket:ticket) && vm.pendingStudioHandoff == nil && !vm.isPlaying && vm.currentTime == 1,"QC explicit seek to flash")
        await vm.sendChat("检查审片结果")
        if let query = vm.pendingStudioHandoff, case .inspection(let readback) = query.kind {
            check(readback.contains("F26–27") && vm.lookupCount == 0 && !readback.contains("private_title"),"QC fresh local metrics")
            vm.finishStudioHandoff(query,confirm:false)
        } else { check(false,"QC fresh readback") }
        vm.plannerKind = .builtin
        await vm.sendChat("参考审片指标：绘制几何 色块 矩形 中心45,30 尺寸30,20 填色#0088FF 描边- 宽0")
        if let review = vm.pendingStudioReview {
            check(vm.project == p && !vm.history.canUndo,"QC follow-up requires review")
            vm.finishStudioReview(review,apply:false)
        } else { check(false,"QC follow-up no preview") }
        vm.changed()
        await vm.sendChat("检查审片结果")
        if let query = vm.pendingStudioHandoff, case .inspection(let text) = query.kind {
            check(text == StudioPictureQC.missing,"QC stale readback")
            vm.finishStudioHandoff(query,confirm:false)
        } else { check(false,"QC stale query") }
        await vm.sendChat(local)
        if let ticket = vm.pendingStudioHandoff {
            do {
                _ = try await vm.measurePicture(ticket) { _,_ in vm.documentEpoch = UUID(); return report }
                check(false,"QC stale admission")
            } catch PictureQC.Problem.stale { check(vm.currentPictureReport == nil,"QC epoch changed during render") }
        } else { check(false,"QC missing stale gate") }
        try await pictureNotesProof(p,report:report,destination:destination)
        print("PictureQC: \(total-entered) checks / \(failures.count-beforeFailures) failures · \(raster.isEmpty ? "unit BGRA":"HTML-raster BGRA") · \(report.summary)")
    }
}
