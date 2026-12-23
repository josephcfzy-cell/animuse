#if ANIMUSE_CONTROLLER_HOST
import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

extension StudioChatTests {
    private static let mediaPrompts:[(String,String,StudioMedia.Request)] = [
        ("psd","请帮我把分层 PSD 导入当前工程",.init(.psd)),
        ("svg","将动态 SVG 导入这个工程",.init(.svg)),
        ("svgArt","把静态 SVG 导入当前工程",.init(.svgArt)),
        ("sequence","导入图片序列，每张显示2帧",.init(.sequence,2)),
        ("video","导入参考视频，每3帧取一张，最多60张",.init(.video,3,60)),
        ("replace","请将第1个嵌入素材换成新图",.init(.replace,1)),
        ("compress","请把第1个嵌入素材无损压缩",.init(.compress,1))
    ]
    static func media11Reply(_ request:URLRequest) -> String {
        guard let path = request.url?.path,
              let item = (mediaPrompts + (moviePrompts + pitchPrompts21).map { ($0.0,$0.1,StudioMedia.Request(movie:$0.2)) } +
                          [("psdArchive","",StudioMedia.Request(.psdArchive,1)),("psdMerge","",StudioMedia.Request(.psdMerge,1)),("psdUpdate","",StudioMedia.Request(.psdUpdate,1)),("routeBind","",StudioMedia.Request(.routeBind)),("routeRefresh","",StudioMedia.Request(.routeRefresh))]).first(where:{ path.contains("/media11-\($0.0)/") }) else { return "[]" }
        var payload = fixtureUploadBody(request) ?? Data()
        if payload.isEmpty, let stream = request.httpBodyStream {
            stream.open(); defer { stream.close() }
            var buffer = [UInt8](repeating:0,count:4096)
            while payload.count < 1_000_000 {
                let n = stream.read(&buffer,maxLength:buffer.count)
                if n <= 0 { break }
                payload.append(contentsOf:buffer.prefix(n))
            }
        }
        let body = String(decoding:payload,as:UTF8.self)
        guard ["media_pick:","file_desk:","render_plan:","timeline_range:","score_cue:","asset_slots"].allSatisfy(body.contains),
              !body.contains("private_name"),!body.contains("iVBORw0KGgo"),
              let reply = try? JSONEncoder().encode([item.2.action]) else { return "[]" }
        return String(decoding:reply,as:UTF8.self)
    }

    // Split one IDAT into many legal pieces. A lossless recompression must
    // preserve pixels and metadata, not merely write smaller dimensions.
    private static func fragmentedPNG(_ png:Data) -> Data {
        let bytes = Array(png)
        var result = Data(bytes.prefix(8)), i = 8
        func word(_ n:Int) -> [UInt8] { [24,16,8,0].map { UInt8(truncatingIfNeeded:n >> $0) } }
        while i < bytes.count {
            let size = bytes[i..<(i+4)].reduce(0) { $0*256 + Int($1) }
            let body = bytes[(i+8)..<(i+8+size)]
            if bytes[(i+4)..<(i+8)].elementsEqual("IDAT".utf8) {
                for x in body {
                    let part = Data("IDAT".utf8) + Data([x])
                    result.append(contentsOf:word(1)); result.append(part)
                    result.append(contentsOf:word(Int(ZipCRC32.checksum(part))))
                }
            } else { result.append(contentsOf:bytes[i..<(i+12+size)]) }
            i += 12+size
        }
        return result
    }

    @MainActor static func mediaReviewCases(session:URLSession) async throws {
        let first = total, startFailures = failures.count
        let temp = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString,isDirectory:true)
        try FileManager.default.createDirectory(at:temp,withIntermediateDirectories:false)
        defer { try? FileManager.default.removeItem(at:temp) }
        let proof = performanceFolder?.appendingPathComponent("L19-L21-L22-L24",isDirectory:true)
        if let proof { try FileManager.default.createDirectory(at:proof,withIntermediateDirectories:true) }
        func save(_ data:Data,_ name:String) throws {
            if let proof { try data.write(to:proof.appendingPathComponent(name)) }
        }
        func input(_ data:Data,_ name:String) throws -> URL {
            let path = temp.appendingPathComponent(name)
            try data.write(to:path)
            return path
        }
        func image(_ rgba:[UInt8],_ side:Int = 40) throws -> Data {
            let pixels = Array(repeating:rgba,count:side*side).flatMap { $0 }
            return try SequencePNG.encodeStraight(pixels,width:side,height:side,color:.linearSRGB)
        }
        let amber = try image([249,163,35,255]), blue = try image([29,127,205,255])
        let large = fragmentedPNG(amber)
        let a = try input(amber,"private_name2.png"), b = try input(blue,"private_name10.png")
        let uneven = try input(image([20,50,31,255],24),"uneven.png")
        let text = ##"""
        <svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 160 90" width="160" height="90">
          <style>
          .slide{animation:kf_road 2s linear forwards}
          @keyframes kf_road{0%{transform:translate(0px,0px)}50%{transform:translate(60px,0px)}100%{transform:translate(20px,10px)}}
          </style>
          <g id="g-orbit" class="slide"><circle cx="42" cy="45" r="20" fill="#E55F0B"/></g>
        </svg>
        """##
        let svg = try input(Data(text.utf8),"paths.svg")
        let art = ##"<svg viewBox="0 0 160 90"><g id="orbit"><path id="arc" style="fill:#EB6010" d="M20 45A20 20 0 0 1 60 45Z"/></g></svg>"##
        let artFile = try input(Data(art.utf8),"art.svg")
        let decorated = ##"""
        <svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 180 180">
         <defs>
          <linearGradient id="wash" x1="0%" x2="100%" y1="0" y2="0">
           <stop offset="0" stop-color="#FF0000"/>
           <stop offset="50%" style="stop-color:#800080;stop-opacity:80%"/>
           <stop offset="1" stop-color="#0000FF"/>
          </linearGradient>
          <radialGradient id="flare" cx="50%" cy="50%" r="50%" fx="40%" fy="50%">
           <stop offset="0" stop-color="#FFFFFF"/>
           <stop offset="1" stop-color="#00C000"/>
          </radialGradient>
          <clipPath id="window"><circle cx="45" cy="85" r="35"/></clipPath>
         </defs>
         <g id="plate" transform="translate(5,5)" clip-path="url(#window)">
          <rect id="panel" x="5" y="45" width="80" height="80" style="fill:url(#wash)"/>
         </g>
         <circle id="orb" cx="130" cy="90" r="35" fill="url(#flare)"/>
        </svg>
        """##
        let decoratedFile = try input(Data(decorated.utf8),"gradient.svg")
        let nonlocalFill = decorated.replacingOccurrences(of:"url(#wash)",with:"url(https://example.invalid/e.svg#wash)")
        let unsafeFile = try input(Data(nonlocalFill.utf8),"external.svg")
        let smil = ##"""
        <svg viewBox="0 0 160 90"><g id="carrier">
          <animateTransform attributeName="transform" type="translate" values="0 0;80 0" dur="1s" repeatCount="2" fill="freeze"/>
          <path id="wing" d="M20 70L40 55L60 70Z" style="fill:#2080EE">
            <animate attributeName="d" values="M20 70L40 55L60 70Z;M20 70L40 15L60 70Z" dur="1s" fill="freeze"/>
            <animate attributeName="opacity" values="1;0.5" calcMode="discrete" dur="1s" fill="freeze"/>
          </path>
        </g></svg>
        """##
        let smilFile = try input(Data(smil.utf8),"declarative.svg")
        let invalidFile = try input(Data(smil.replacingOccurrences(of:"repeatCount=\"2\"",with:"repeatCount=\"99999\"").utf8),"invalid.svg")
        let folder = PSDWriter.Layer(name:"同名组",width:0,height:0,left:0,top:0,rgba:[],section:.folderOpen)
        let end = PSDWriter.Layer(name:"",width:0,height:0,left:0,top:0,rgba:[],section:.sectionEnd)
        let leaf = PSDWriter.Layer(name:"罩染",width:40,height:40,left:4,top:8,opacity:201,
                                   rgba:Array(repeating:[UInt8(240),35,83,123],count:1600).flatMap{$0})
        var hidden = leaf; hidden.visible = false; hidden.left = 48
        let layered = PSDWriter.write(layers:[end,leaf,folder,end,end,hidden,folder,folder],canvas:(100,80),depth:16)
        let psd = try input(layered,"plate.psd")
        try save(layered,"layered.psd"); try save(Data(text.utf8),"slide.svg")
        var project = Project(name:"素材预演")
        project.canvasWidth = 160; project.canvasHeight = 90; project.duration = 3
        try project.setFrameRate(numerator:24_000,denominator:1001)
        let asset = Asset(name:"private_name",pngBase64:large.base64EncodedString())
        project.assets = [asset,Asset(name:"unused",pngBase64:blue.base64EncodedString())]
        for i in 0..<2 {
            let center = Vec2(24+Double(i)*105,20), extent = Rect(center:center,size:Vec2(20,20))
            project.layers.append(Layer(name:"片\(i)",kind:.image,order:i,assetID:asset.id,pivot:center,bounds:extent))
        }
        try ProjectFile.validate(project)
        let context = PlannerContext(project:project)
        let manifest = StudioInventory.manifest(project)
        for id in [StudioFileDesk.id,StudioRenderPlan.id,StudioMedia.id] {
            check(manifest.contains(id),"manifest advertises local reviewed family \(id)")
        }
        let briefs = [("检查渲染缓存","render_plan:"),("打包当前工程","file_desk:"),("检查嵌入素材","media_pick:"),
                      ("预览区间 1到2帧","timeline_range:"),("信号映射 左杆横","signal_bind:")]
        for (prompt,rule) in briefs {
            let brief = StudioDeviceBrief.make(prompt:prompt,context:context)
            check(brief?.instructions.contains(rule) == true,"device contract \(rule)")
        }
        for (name,text,intent) in mediaPrompts {
            let local = try await builtin(text,project)
            check(local.actions == [intent.action],"media built-in grammar \(name) "+local.reply)
            check(StudioDiscovery.localPlan(text) == nil,"limited pathless free form reaches selected model \(name)")
            check(StudioDeviceBrief.make(prompt:text,context:context)?.instructions.contains("media_pick:") == true,"device media grammar \(name)")
            for provider in [CloudProvider.openAI,.anthropic] {
                func planner(_ id:String) -> CloudPlanner {
                    CloudPlanner(baseURL:"https://example.invalid/media11-\(id)/v1",apiKey:"fixture",model:"unit",provider:provider,session:session)
                }
                let answer = try await planner(name).plan(prompt:text,context:context)
                let tx = PreparedPlan.baked(answer, project: project, at: 0)
                check(answer.actions == [intent.action] && tx.effects == [intent.action] && tx.editedProject == nil,
                      "media \(provider)/\(name) exact reviewed effect "+answer.reply)
                let other = try await planner(name == "psd" ? "svg":"psd").plan(prompt:text,context:context)
                check(other.actions.isEmpty,"media \(provider)/\(name) no operation substitution")
                let injected = try await planner(name).plan(prompt:"让画面变亮",context:context)
                check(injected.actions.isEmpty,"media \(provider)/\(name) no unsolicited effect")
            }
            var mixed = local; mixed.actions.append(StudioDesk.action("view_read"))
            check(PreparedPlan.baked(mixed, project: project, at: 0).failure != nil,"reject mixed media \(name)")
            var poisoned = intent.action; poisoned.text = "/tmp/unselected"
            check(StudioMedia.decode(poisoned) == nil,"media strict payload \(name)")
        }
        for raw in [#"[{"preset":"media_pick","shape":"psd","url":"x"}]"#,
                    #"[{"preset":"media_pick","shape":"video","value":2}]"#,
                    #"[{"preset":"media_pick","shape":"sequence"}]"#] {
            check((try? PlanParser.parse(raw)) == nil,"reject path or implicit media argument")
        }
        let cases:[(String,StudioMedia.Mode,[URL])] = [
            ("导入分层 PSD",.psd,[psd]),("导入动态 SVG",.svg,[svg]),("导入静态 SVG",.svgArt,[artFile]),
            ("导入图片序列 每张2帧",.sequence,[b,a]),("替换嵌入素材 1",.replace,[b]),
            ("无损压缩素材 1",.compress,[]),("清理闲置素材",.prune,[])
        ]
        for chat in [true,false] {
            let vm = AppModel()
            vm.project = project; vm.plannerKind = .cloud; vm.cloudAPIKey = "fixture"
            func send(_ prompt:String) async {
                if chat { await vm.sendChat(prompt) }
                else { await vm.generateAnimation(prompt,inChat:false) }
            }
            for (prompt,mode,files) in cases {
                let label = "media \(chat) \(mode)"
                vm.scrub(to:0.25)
                await send(prompt)
                guard let ticket = vm.pendingStudioHandoff, case .media(let request) = ticket.kind, request.mode == mode else {
                    check(false,"\(label) missing consent"); continue
                }
                check(vm.lookupCount == 0 && !vm.history.canUndo && vm.project == project,label + " no cloud, no mutation")
                let draft:StudioMedia.Review
                do { draft = try await vm.stageMedia(ticket,files:files) }
                catch {
                    check(false,label + " failed to stage " + error.localizedDescription)
                    vm.finishStudioHandoff(ticket,confirm:false); continue
                }
                check(vm.project == project && !vm.history.canUndo && draft.proposed != project,label+" preview only")
                vm.finishStudioHandoff(ticket,confirm:false)
                check((try? vm.acceptMedia(ticket,review:draft)) == nil && vm.project == project,label+" cancelled ticket")
                await send(prompt)
                guard let current = vm.pendingStudioHandoff else { check(false,label+" no second gate"); continue }
                check((try? vm.acceptMedia(current,review:draft)) == nil,label+" no proposal substitution")
                let commit = try await vm.stageMedia(current,files:files)
                vm.scrub(to:0.375)
                check((try? vm.acceptMedia(current,review:commit)) == nil && vm.project == project,label+" stale playhead")
                vm.scrub(to:0.25)
                try vm.acceptMedia(current,review:commit)
                check(vm.history.undoStack.count == 1 && vm.project == commit.proposed && vm.pendingStudioHandoff == nil && !vm.isPlaying,
                      label+" atomic one-step commit")
                check((try? vm.acceptMedia(current,review:commit)) == nil,label+" reject replay")
                let bytes = try JSONEncoder().encode(vm.project)
                let reopened = try ProjectFile.decode(bytes)
                check(reopened == vm.project,label+" reopens")
                let image0 = try StandaloneSVG.encode(reopened,time:0), image1 = try StandaloneSVG.encode(reopened,time:1.25)
                let source = String(decoding:image0,as:UTF8.self)
                switch mode {
                case .psd:
                    let layers = reopened.layers.filter { $0.tags.contains("psd") }
                    check(layers.count == 5 && layers.filter({ $0.kind == .group }).count == 3,label+" folder IDs kept distinct")
                    check(layers.filter({ $0.kind == .image }).map(\.visible) == [true,false] &&
                          layers.filter({ $0.kind == .image }).first?.anim.opacity.defaultValue == 201.0/255,label+" visibility + opacity")
                case .svgArt:
                    let arc = reopened.layers.first(where: { $0.name == "arc" })
                    check(arc?.art?.shapes.first?.fillHex == "#EB6010" && arc?.art?.pointTopology.first?.contains("C") == true,
                          label+" elliptical path and inline style editable")
                case .svg:
                    check(reopened.layers.contains(where:{ $0.anim.x.keys.count >= 2 }) && image0 != image1,label+" CSS became changing native tracks")
                case .sequence:
                    let group = reopened.layers.first { $0.kind == .switchLayer }
                    check(group?.anim.switchIndex.keys.map(\.time) == [0,project.frameClock.seconds(2)],label+" exact fractional exposures")
                    check(source.contains(amber.base64EncodedString()) && String(decoding:image1,as:UTF8.self).contains(blue.base64EncodedString()),
                          label+" natural numeric order in output")
                case .replace:
                    check(reopened.layers.allSatisfy { $0.assetID == reopened.assets[0].id } && source.contains(blue.base64EncodedString()),label+" all shared uses changed")
                case .compress:
                    check(reopened.assets[0].pngBase64 == amber.base64EncodedString() && amber.count < large.count,label+" bit exact lossless IDAT merge")
                case .prune: check(reopened.assets == [asset],label+" only unused removed")
                case .video,.psdUpdate,.psdMerge,.psdArchive,.movie,.movieSound,.moviePitch,.videoCut,.videoSync,.videoPitch,.routeBind,.routeRefresh: break
                }
                if chat {
                    try save(bytes,mode.rawValue+".animuse")
                    try save(image0,mode.rawValue+"-0.svg"); try save(image1,mode.rawValue+"-1.svg")
                }
                vm.undo()
                check(vm.project == project && !vm.history.canUndo,label+" undo exact")
            }
            vm.scrub(to:0.25)
            await send("导入动态 SVG")
            if let ticket = vm.pendingStudioHandoff {
                for file in [invalidFile,artFile] {
                    let rejected = try? await vm.stageMedia(ticket,files:[file])
                    check(rejected == nil && vm.project == project && !vm.history.canUndo,"SMIL malformed or motionless: no partial import")
                }
                let selected = try await vm.stageMedia(ticket,files:[smilFile])
                check(vm.project == project && !vm.history.canUndo,"SMIL reviewed only")
                try vm.acceptMedia(ticket,review:selected)
                let data = try JSONEncoder().encode(vm.project)
                let reopened = try ProjectFile.decode(data)
                let carrier = reopened.layers.first { $0.name == "carrier" }
                let wing = reopened.layers.first { $0.name == "wing" }
                check(reopened == vm.project && vm.history.undoStack.count == 1 && wing?.hasPointKeys == true &&
                      wing?.anim.opacity.value(at:0.75) == 0.5 && carrier?.anim.x.value(at:1.25) == 0,
                      "SMIL group repeat, stepped opacity and point keys reopen")
                let a = try StandaloneSVG.encode(reopened,time:0.25)
                let b = try StandaloneSVG.encode(reopened,time:0.75)
                check(a != b && vm.lookupCount == 0,"SMIL changes production export without cloud")
                if chat {
                    try save(Data(smil.utf8),"smil-source.svg"); try save(data,"smil.animuse")
                    try save(a,"smil-0.svg"); try save(b,"smil-1.svg")
                }
                vm.undo()
                check(vm.project == project && !vm.history.canUndo,"SMIL single undo")
            } else { check(false,"missing SMIL consent route") }
            vm.scrub(to:0.25)
            await send("导入静态 SVG")
            if let ticket = vm.pendingStudioHandoff, case .media(let request) = ticket.kind, request.mode == .svgArt {
                for file in [unsafeFile,smilFile] {
                    let rejected = try? await vm.stageMedia(ticket,files:[file])
                    check(rejected == nil && vm.project == project && !vm.history.canUndo,"svgArt rejects external and animated paints")
                }
                let proposed = try await vm.stageMedia(ticket,files:[decoratedFile])
                check(proposed.summary.contains("2 处渐变") && proposed.summary.contains("1 个裁剪") &&
                      vm.project == project && !vm.history.canUndo,"svgArt preview counts only, no mutation")
                try vm.acceptMedia(ticket,review:proposed)
                let data = try JSONEncoder().encode(vm.project)
                let reopened = try ProjectFile.decode(data)
                let panel = reopened.layers.first { $0.name == "panel" }
                let orb = reopened.layers.first { $0.name == "orb" }
                let mask = reopened.layers.first { $0.id == panel?.maskLayerID }
                check(reopened == proposed.proposed && vm.history.undoStack.count == 1 && vm.lookupCount == 0,
                      "svgArt exact reviewed candidate, one step and no cloud")
                check(panel?.art?.shapes.first?.gradient?.stops?.count == 3 && orb?.art?.shapes.first?.gradient?.isRadial == true &&
                      mask?.visible == false && mask?.art?.pointTopology == ["MCCCCZ"],"svgArt editable stops, radial fill and independent cubic clip")
                if chat {
                    try save(data,"svgPaint.animuse")
                    try save(StandaloneSVG.encode(reopened,time:0),"svgPaint.svg")
                }
                vm.undo()
                check(vm.project == project && !vm.history.canUndo,"svgArt undo all gradient and mask layers")
            } else { check(false,"missing svgArt paint consent route") }
            await send("检查嵌入素材")
            if let t = vm.pendingStudioHandoff, case .inspection(let summary) = t.kind {
                check(summary.contains("#1 · 2 层") && !summary.contains("private_name"),"slot inventory no filenames")
                vm.finishStudioHandoff(t,confirm:false)
            } else { check(false,"missing media slots") }
            await send("导入图片序列 每张2帧")
            guard let t = vm.pendingStudioHandoff else { check(false,"no rejection test ticket"); continue }
            let corrupt = try input(Data(amber.dropLast()),"bad.png")
            for values in [[a,a],[b,uneven],[a,corrupt],[svg],[temp],[URL(string:"https://example.invalid/file.png")!],[]] {
                let proposal = try? await vm.stageMedia(t,files:values)
                check(proposal == nil && vm.project == project && vm.history.undoStack.isEmpty,"reject partial/mixed selection")
            }
            let stale = try await vm.stageMedia(t,files:[a,b])
            vm.revision += 1
            check((try? vm.acceptMedia(t,review:stale)) == nil && vm.project == project,"revision-bound media preview")
            vm.finishStudioHandoff(t,confirm:false)
            await send("导入参考视频 每3帧 最多60张")
            if let v = vm.pendingStudioHandoff, case .media(let request) = v.kind {
                check(request == StudioMedia.Request(.video,3,60) && vm.project == project,"video choice only, not AVFoundation")
                vm.finishStudioHandoff(v,confirm:false)
            } else { check(false,"no video consent route") }
            for malformed in ["导入分层 PSD /tmp/a.psd","导入动态 SVG；然后导出","清理闲置素材并保存","无损压缩素材 0","不要导入图片序列","导入参考视频 每3帧 最多999张"] {
                await send(malformed)
                check(vm.project == project && vm.lookupCount == 0 && vm.pendingStudioHandoff == nil,"blocked media input "+malformed)
            }
        }
        let log = "local and two simulated planner protocols; actual staged selected files, review, reopen, SVG output, undo. No iOS chooser or AVFoundation execution.\n"
        let summary = "Media review: \(total-first-(failures.count-startFailures))/\(total-first) checks passed."
        try save(Data((summary+"\n"+log).utf8),"result.txt"); print(summary)
        try await psd12Cases(session:session)
        try await movie13Cases(session:session)
        try await portable16Cases(session:session)
    }
    @MainActor static func portable16Cases(session:URLSession) async throws {
        let start = total, oldFailures = failures.count, fm = FileManager.default
        let dir = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString,isDirectory:true)
        try fm.createDirectory(at:dir,withIntermediateDirectories:false)
        defer { try? fm.removeItem(at:dir) }
        let output = performanceFolder?.appendingPathComponent("L17-Routes",isDirectory:true) ?? dir
        try fm.createDirectory(at:output,withIntermediateDirectories:true)
        let a = dir.appendingPathComponent("A"), b = dir.appendingPathComponent("B")
        for d in [a,b] { try fm.createDirectory(at:d,withIntermediateDirectories:false) }
        let assetURL = a.appendingPathComponent("private_name.png"), revised = b.appendingPathComponent("private_name.png")
        func png(_ c:[UInt8]) throws -> Data {
            try SequencePNG.encodeStraight(Array(repeating:c,count:400).flatMap{$0},width:20,height:20,color:.linearSRGB)
        }
        let blue = try png([21,83,244,255]), gold = try png([255,186,13,255])
        try blue.write(to:assetURL); try gold.write(to:revised)
        var source = Project(name:"映射片场")
        source.duration = 3; source.canvasWidth = 160; source.canvasHeight = 90
        let asset = Asset(name:"幕布",pngBase64:blue.base64EncodedString())
        source.assets = [asset]
        for i in 0..<2 {
            let center = Vec2(i == 0 ? 30 : 120,45), box = Rect(center:center,size:Vec2(30,30))
            var l = Layer(name:"画层\(i)",kind:.image,order:i,assetID:asset.id,pivot:center,bounds:box)
            l.anim.y.keys = [Keyframe(time:0,value:0),Keyframe(time:1,value:8)]
            l.externalMedia = PortableMedia.fingerprint(blue)
            source.layers.append(l)
        }
        let intent = StudioMedia.Request(.routeBind), refresh = StudioMedia.Request(.routeRefresh)
        let calls = [("routeBind","请为当前工程登记跨机媒体",intent),("routeRefresh","请为当前工程刷新跨机媒体",refresh)]
        let ctx = PlannerContext(project:source)
        for (kind,text,op) in calls {
            let native = try await builtin(text,source)
            check(native.actions == [op.action],"L17 grammar "+kind)
            check(StudioDeviceBrief.make(prompt:text,context:ctx)?.instructions.contains("routeRefresh") == true,
                  "L17 on-device contract "+kind)
            for provider in [CloudProvider.openAI,.anthropic] {
                let model = CloudPlanner(baseURL:"https://example.invalid/media11-\(kind)/v1",apiKey:"fixture",model:"unit",
                                         provider:provider,session:session)
                let answer = try await model.plan(prompt:text,context:ctx)
                check(answer.actions == [op.action],"L17 \(provider) correct strict tool "+kind)
                let other = try await model.plan(prompt:kind == "routeBind" ? calls[1].1 : calls[0].1,context:ctx)
                check(other.actions.isEmpty,"L17 no substituted tool "+kind)
            }
            var poisoned = op.action; poisoned.text = "file:///forbidden"
            var mixed = native; mixed.actions.append(intent.action)
            check(StudioMedia.decode(poisoned) == nil && StudioActions.checkedModelPlan(mixed,prompt:text).actions.isEmpty,
                  "L17 never use a supplied path or compound action")
        }
        for chat in [true,false] {
            let vm = AppModel()
            vm.project = source; vm.plannerKind = .cloud; vm.cloudAPIKey = "fixture"
            func send(_ prompt:String) async {
                if chat { await vm.sendChat(prompt) }
                else { await vm.generateAnimation(prompt,inChat:false) }
            }
            for unsupported in ["登记跨机媒体 /tmp/plot.png","不要刷新跨机媒体","刷新跨机媒体并且导出","刷新跨机媒体 https://example.invalid/"] {
                await send(unsupported)
                check(vm.lookupCount == 0 && vm.pendingStudioHandoff == nil && vm.project == source,"L17 refuse "+unsupported)
            }
            await send("登记跨机媒体")
            guard let t = vm.pendingStudioHandoff,case .media(let r) = t.kind,r == intent else {
                check(false,"L17 no binding ticket"); continue
            }
            let reject = try? await vm.stageMedia(t,files:[revised])
            check(reject == nil && vm.project == source,"L17 cannot register a different source")
            let candidate = try await vm.stageMedia(t,files:[assetURL])
            check(candidate.canFollow && candidate.affectedMedia.count == 2 && vm.project == source && !vm.history.canUndo,
                  "L17 registration previews both uses; zero edits")
            vm.finishStudioHandoff(t,confirm:false)
            check((try? vm.acceptMedia(t,review:candidate)) == nil && vm.project == source,"L17 cancelled registration")
            await send("登记跨机媒体")
            guard let bind = vm.pendingStudioHandoff else { check(false,"L17 cannot repeat"); continue }
            let first = try await vm.stageMedia(bind,files:[assetURL])
            try vm.acceptMedia(bind,review:first)
            let registered = try ProjectFile.decode(JSONEncoder().encode(vm.project))
            check(registered.layers.allSatisfy { $0.portableLeaf != nil } && registered.assets == source.assets &&
                  registered == vm.project && vm.history.undoStack.count == 1,"L17 two registrations, zero pixel loss, one undo")
            await send("检查媒体关联")
            guard let report = vm.pendingStudioHandoff,case .inspection(let summary) = report.kind else {
                check(false,"L17 missing readback"); continue
            }
            check(summary.contains("可跨机按同名更新") && !summary.contains("private_name") && !summary.contains(registered.layers[0].portableLeaf!),
                  "L17 anonymous status, no leaf or path")
            vm.finishStudioHandoff(report,confirm:false)
            await send("刷新跨机媒体")
            guard let u = vm.pendingStudioHandoff,case .media(let second) = u.kind, second == refresh else {
                check(false,"L17 missing update ticket"); continue
            }
            let preview = try await vm.stageMedia(u,files:[revised])
            check(vm.project == registered && preview.proposed != registered && preview.affectedMedia.count == 2,
                  "L17 both updates previewed in one candidate")
            vm.scrub(to:0.25)
            check((try? vm.acceptMedia(u,review:preview)) == nil && vm.project == registered,"L17 stale edit not applied")
            vm.scrub(to:0)
            // A provider editing the selected file after review cannot change
            // the to-be-applied transaction, nor opt in to a live watch.
            try blue.write(to:revised,options:.atomic)
            try vm.acceptMedia(u,review:preview)
            try gold.write(to:revised,options:.atomic)
            let data = try JSONEncoder().encode(vm.project), after = try ProjectFile.decode(data)
            let svg = try StandaloneSVG.encode(after,time:0.75)
            let text = String(decoding:data,as:UTF8.self)
            check(vm.lookupCount == 0 && after.layers.map(\.anim) == source.layers.map(\.anim) &&
                  after.layers.map(\.portableLeaf) == registered.layers.map(\.portableLeaf) && vm.history.undoStack.count == 2,
                  "L17 edits both uses without provider contact or key loss")
            check(!text.contains("private_name") && !text.contains(dir.path) &&
                  String(decoding:svg,as:UTF8.self).contains(gold.base64EncodedString()) &&
                  !String(decoding:svg,as:UTF8.self).contains(blue.base64EncodedString()),
                  "L17 reopened SVG includes the exact reviewed choice")
            if chat {
                try data.write(to:output.appendingPathComponent("AI-Updated.animuse"))
                try svg.write(to:output.appendingPathComponent("AI-Updated.svg"))
                try StandaloneSVG.encode(registered,time:0.75).write(to:output.appendingPathComponent("AI-Before.svg"))
                try JSONEncoder().encode(registered).write(to:output.appendingPathComponent("AI-Bound.animuse"))
            }
            vm.undo(); check(vm.project == registered,"L17 one undo restores registered pixels")
            vm.undo(); check(vm.project == source,"L17 one more undo removes mappings")
        }
        // Identical placeholders, same filename, in two production folders.
        // Deliberately reverse their target assignment. Both local entry
        // points must stage the exact reviewed mapping without planner access.
        func file(_ machine:URL,_ shot:String,_ bytes:Data) throws -> URL {
            let folder = machine.appendingPathComponent(shot).appendingPathComponent("Scene")
            try fm.createDirectory(at:folder,withIntermediateDirectories:true)
            let url = folder.appendingPathComponent("private_name.png")
            try bytes.write(to:url); return url
        }
        let green = try png([8,225,42,255])
        let x = try file(a,"Private-X",blue), y = try file(a,"Private-Y",blue)
        let y2 = try file(b,"Private-Y",gold), x2 = try file(b,"Private-X",green)
        let wrong = try file(b,"Private-Z",green)
        for chat in [true,false] {
            let vm = AppModel()
            vm.project = source; vm.plannerKind = .cloud; vm.cloudAPIKey = "fixture"
            func send(_ prompt:String) async {
                if chat { await vm.sendChat(prompt) } else { await vm.generateAnimation(prompt,inChat:false) }
            }
            await send("登记同名跨机媒体")
            guard let bind = vm.pendingStudioHandoff, case .media(let request) = bind.kind, request == intent
            else { check(false,"L17 nested: no local registration"); continue }
            var local = PortableMediaFiles.Selection()
            try local.append([x]); try local.append([y])
            check(local.labels == ["Private-X/Scene/private_name.png","Private-Y/Scene/private_name.png"],
                  "L17 nested: two directory picks have distinct labels")
            let ambiguous = try? await vm.stageMedia(bind,files:local.urls)
            check(ambiguous == nil && vm.project == source && !vm.history.canUndo,"L17 nested: no guessed target if contents match")
            let left = PortableMedia.Target.image(source.layers[0].id), right = PortableMedia.Target.image(source.layers[1].id)
            local.assignments = [left:1, right:0]
            let first = try await vm.stageMedia(bind,files:local.urls,assignments:local.assignments)
            check(first.affectedMedia.count == 2 && first.affectedMedia[0].hasPrefix("Private-Y/Scene/") &&
                  first.affectedMedia[1].hasPrefix("Private-X/Scene/") && !first.summary.contains("Private-") &&
                  vm.project == source && first.proposed.assets == source.assets,"L17 nested: local labels before consent")
            try vm.acceptMedia(bind,review:first)
            let mapped = try ProjectFile.decode(JSONEncoder().encode(vm.project))
            check(mapped.layers[0].portableLeaf != mapped.layers[1].portableLeaf && vm.history.undoStack.count == 1,
                  "L17 nested: explicit separate routes for identical originals")
            await send("刷新同名跨机媒体")
            guard let update = vm.pendingStudioHandoff, case .media(let second) = update.kind, second == refresh
            else { check(false,"L17 nested: no refresh"); continue }
            let outside = try? await vm.stageMedia(update,files:[wrong,y2])
            let override = try? await vm.stageMedia(update,files:[y2,x2],assignments:local.assignments)
            check(outside == nil && override == nil && vm.project == mapped,"L17 nested: refuse wrong suffix and refresh overrides")
            var picked = PortableMediaFiles.Selection()
            try picked.append([y2]); try picked.append([x2])
            let snapshot = try await vm.stageMedia(update,files:picked.urls)
            check(snapshot.proposed.layers.map(\.externalMedia) == [PortableMedia.fingerprint(gold),PortableMedia.fingerprint(green)] &&
                  snapshot.affectedMedia[0].hasPrefix("Private-Y/Scene/") && vm.project == mapped,
                  "L17 nested: reviewed by identity rather than selection order")
            try vm.acceptMedia(update,review:snapshot)
            let serialized = try JSONEncoder().encode(vm.project), reopened = try ProjectFile.decode(serialized)
            let svg = try StandaloneSVG.encode(reopened,time:0.75)
            let transcript = vm.chatMessages.map(\.text).joined()
            let text = String(decoding:serialized,as:UTF8.self) + transcript + String(decoding:svg,as:UTF8.self)
            check(!text.contains("Private-") && !text.contains("private_name") && !text.contains(dir.path) &&
                  !transcript.contains(mapped.layers[0].portableLeaf ?? "") && vm.lookupCount == 0,
                  "L17 nested: neither chat nor output leaks the local directory or file name")
            check(reopened.layers.map(\.anim) == source.layers.map(\.anim) &&
                  reopened.layers.map(\.portableLeaf) == mapped.layers.map(\.portableLeaf) && vm.history.undoStack.count == 2,
                  "L17 nested: preserve editable keyframes and both aliases")
            if chat {
                try JSONEncoder().encode(mapped).write(to:output.appendingPathComponent("AI-Dual-Bound.animuse"))
                try serialized.write(to:output.appendingPathComponent("AI-Dual-Updated.animuse"))
                try svg.write(to:output.appendingPathComponent("AI-Dual-Updated.svg"))
            }
            vm.undo(); check(vm.project == mapped,"L17 nested: one undo restores all appearances")
            vm.undo(); check(vm.project == source,"L17 nested: second undo removes local associations")
        }
        let result = "L17 AI: \(total-start-(failures.count-oldFailures))/\(total-start) route checks; both controllers, registered -> reviewed update -> reopen SVG -> undo; two simulated planner protocols."
        print(result)
        try Data((result+"\n").utf8).write(to:output.appendingPathComponent("result.txt"))
    }


    /// All fixtures are written by an independent PSD library. No bytes
    /// generated by PSDWriter are used here as an oracle for the decoder.
    @MainActor static func psd12Cases(session:URLSession) async throws {
        let before = total, originalFailures = failures.count
        let fixtures = URL(fileURLWithPath:"PSDImportTests/Fixtures",isDirectory:true)
        func url(_ name:String) -> URL { fixtures.appendingPathComponent(name+".psd") }
        let scratch = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString,isDirectory:true)
        try FileManager.default.createDirectory(at:scratch,withIntermediateDirectories:false)
        defer { try? FileManager.default.removeItem(at:scratch) }
        let proof = performanceFolder?.appendingPathComponent("L19-PSD",isDirectory:true) ?? scratch
        try FileManager.default.createDirectory(at:proof,withIntermediateDirectories:true)
        let source = try Data(contentsOf:url("revA"))
        let normal = try PSDParser.parse(source)
        check(normal.count == 5 && normal.map(\.sourceID) == [1,11,12,13,21],"PSD layer IDs from independent writer")
        guard normal.count == 5 else { return }
        check(normal[1].mask?.samples.count == 94*63 && normal[1].mask?.left == 32 && normal[1].mask?.top == 17,
              "PSD cropped -2 channel independent bounds")
        check(normal[1].groups.first?.mask?.samples.count == 19*41 && normal[1].groups.first?.blend == "mul ",
              "PSD late folder mask and lsct blend")
        check(normal[2].clipsToBase && normal[3].clipsToBase && !normal[1].clipsToBase,"PSD sibling clip chain")
        check(normal[4].mask?.disabled == true && Array(normal[4].rgba.prefix(4)) == [248,193,31,97],"PSD disabled mask; straight alpha")
        let deep = try PSDParser.parse(Data(contentsOf:url("depth16")))
        check(deep.count == 1 && deep.first?.name == "Glass" && deep.first?.mask?.density == 173,
              "PSD Lr16 alternate table and mask parameters")
        check(deep.first?.rgba == (0..<(10*13*4)).map { UInt8(truncatingIfNeeded:($0*811)>>8) },
              "PSD ZIP pred 16-bit full sample reconstruction")
        check(deep.first?.mask?.samples == (0..<(7*5)).map { UInt8(truncatingIfNeeded:($0*1889)>>8) },
              "PSD ZIP pred 16-bit narrow mask")
        let spaced = Data([0xab,0xcd]) + source
        check(try PSDParser.parse(spaced.dropFirst(2)) == normal,"PSD nonzero-index slice")
        for count in [1,25,32,57,208,1110] {
            check((try? PSDParser.parse(source.prefix(count))) == nil,"PSD truncated input \(count)")
        }
        var start = Project(name:"灯塔 · PSD")
        start.canvasWidth = 160; start.canvasHeight = 100; start.duration = 2; start.fps = 24
        start.transparentBackground = true
        let vm = AppModel()
        vm.project = start
        vm.plannerKind = .cloud; vm.cloudAPIKey = "fixture"
        await vm.sendChat("导入分层 PSD")
        guard let ticket = vm.pendingStudioHandoff else { check(false,"PSD missing ticket"); return }
        check(vm.lookupCount == 0 && vm.project == start && !vm.history.canUndo,"PSD consent before access")
        check((try? await vm.stageMedia(ticket,files:[url("orphan")])) == nil && vm.project == start,"PSD orphan clipping atomically refused")
        let candidate = try await vm.stageMedia(ticket,files:[url("revA")])
        check(candidate.summary.contains("2 个像素蒙版") && candidate.summary.contains("1 组剪贴") &&
              candidate.summary.contains("1 个已停用蒙版") && vm.project == start,"PSD mask disclosures before apply")
        try vm.acceptMedia(ticket,review:candidate)
        let imported = vm.project
        check(imported.layers.count == 10 && imported.assets.count == 8 && StudioMedia.psdBatches(in:imported).count == 1,"PSD native stack")
        let grouped = imported.layers.first { $0.name == "Lighthouse" }
        let clip = imported.layers.first { $0.tags.contains("psd-clip") }
        check(grouped?.isolatedGroup == true && grouped?.blendMode == .multiply && grouped?.maskStencils.count == 1,"PSD editable folder")
        check(clip?.maskStencils.count == 2 && clip?.isolatedGroup == true && clip?.parentID == grouped?.id,"PSD clip composite + mask once")
        check(imported.layers.filter { $0.tags.contains("psd-matte") && !$0.visible }.count == 3,
              "PSD mask images independently editable")
        guard let folder = grouped, let swatch = imported.layers.first(where:{ $0.name == "Swatch" }) else {
            check(false,"PSD missing opacity targets"); return
        }
        for time in [0.0,0.5,1.75] {
            let pose = Pose(project:imported,time:time)
            check(nearly(pose.compositeOpacity(folder),223.0/255) && nearly(pose.compositeOpacity(swatch),188.0/255),
                  "PSD alpha through actual pose at \(time)")
        }
        let manual = AppModel()
        manual.project = start
        try await manual.importChosenPSD(from:url("revA"),epoch:manual.documentEpoch,revision:manual.revision)
        let fromPicker = try StandaloneSVG.encode(manual.project,time:0)
        let fromChat = try StandaloneSVG.encode(imported,time:0)
        check(fromPicker == fromChat && manual.history.undoStack.count == 1,"PSD attachment and AI produce identical output")
        manual.undo()
        check(manual.project == start,"PSD attachment undoes")
        check((try? await manual.importChosenPSD(from:url("revA"),epoch:UUID(),revision:manual.revision)) == nil && manual.project == start,
              "PSD stale attachment refused")
        func save(_ p:Project,_ name:String) throws -> Project {
            let pack = proof.appendingPathComponent(name+".animuse-pack")
            try ProjectPack.save(p,audioURL:nil,to:pack)
            let restored = try ProjectPack.load(Data(contentsOf:pack)).0
            check(restored == p,"PSD reopened \(name)")
            try StandaloneSVG.encode(restored,time:0).write(to:proof.appendingPathComponent(name+".svg"))
            try Data(HTMExport.encode(project:restored,audio:nil).utf8).write(to:proof.appendingPathComponent(name+".html"))
            var plate = restored
            if let i = plate.layers.firstIndex(where:{ $0.name == "Plate" }) { plate.layers[i].visible = true }
            try StandaloneSVG.encode(plate,time:0).write(to:proof.appendingPathComponent(name+"-plate.svg"))
            return restored
        }
        var edited = try save(imported,"revA")
        guard let i = edited.layers.firstIndex(where: { $0.name == "Tower" }),
              let k = edited.layers.firstIndex(where: { $0.name == "Sky" }) else { check(false,"PSD layer names"); return }
        // User authored rig, renamed artwork and a shared asset outside this
        // import. Refreshing must not repaint the unrelated layer.
        let bone = Bone(name:"Controller",head:Vec2(10,10),length:22)
        edited.bones.append(bone)
        edited.layers[i].boundBoneIDs = [bone.id]
        edited.layers[i].name = "本地灯塔"
        edited.layers[i].anim.opacity.setKey(time:0,value:1,easing:.linear)
        edited.layers[i].anim.opacity.setKey(time:1,value:0.75,easing:.linear)
        edited.layers[i].anim.x.setKey(time:0,value:0,easing:.linear)
        edited.layers[i].anim.x.setKey(time:1,value:6,easing:.linear)
        edited.layers[k].name = "本地天空"
        let peer = Layer(name:"私有副本",kind:.image,order:edited.maxOrder+1,visible:false,
                         assetID:edited.layers[i].assetID,pivot:edited.layers[i].pivot,bounds:edited.layers[i].bounds)
        edited.layers.append(peer)
        try ProjectFile.validate(edited)
        vm.project = edited
        let intent = StudioMedia.Request(.psdUpdate,1)
        let prompt = "请帮我更新第1批分层 PSD 的图稿"
        check(StudioMedia.inspect(edited).contains("PSD 第 1 批") && !StudioMedia.inspect(edited).contains("本地灯塔"),
              "PSD slot summary without filenames")
        check(StudioInventory.manifest(edited).contains("psdUpdate"),"PSD update advertised")
        check(StudioDeviceBrief.make(prompt:prompt,context:PlannerContext(project:edited))?.instructions.contains("psdUpdate") == true,
              "PSD device contract")
        check(try await builtin(prompt,edited).actions == [intent.action],"PSD built-in slot request")
        for api in [CloudProvider.openAI,.anthropic] {
            let planner = CloudPlanner(baseURL:"https://example.invalid/media11-psdUpdate/v1",apiKey:"fixture",model:"unit",provider:api,session:session)
            let plan = try await planner.plan(prompt:prompt,context:PlannerContext(project:edited))
            check(plan.actions == [intent.action] && PreparedPlan.baked(plan, project: edited, at: 0).effects == [intent.action],
                  "PSD simulated \(api) exact reviewed update")
            let other = try await planner.plan(prompt:"请帮我更新第2批分层 PSD 的图稿",context:PlannerContext(project:edited))
            check(other.actions.isEmpty,"PSD simulated \(api) rejects slot substitution")
        }
        for sample in [#"[{"preset":"media_pick","shape":"psdUpdate"}]"#,
                       #"[{"preset":"media_pick","shape":"psdUpdate","value":1,"path":"x.psd"}]"#] {
            check((try? PlanParser.parse(sample)) == nil,"PSD strict payload")
        }
        for message in ["刷新 PSD 图稿 0","刷新 PSD 图稿 2","不要刷新 PSD 图稿 1","刷新 PSD 图稿 1 /tmp/no.psd"] {
            await vm.sendChat(message)
            check(vm.pendingStudioHandoff == nil && vm.project == edited && vm.lookupCount == 0,"PSD invalid instruction "+message)
            if let t = vm.pendingStudioHandoff { vm.finishStudioHandoff(t,confirm:false) }
        }
        await vm.sendChat("刷新 PSD 图稿 1")
        guard let update = vm.pendingStudioHandoff, case .media(let operation) = update.kind, operation == intent else {
            check(false,"PSD update missing reviewed slot"); return
        }
        for bad in ["revA","moved","depth16","orphan"] {
            let rejected = try? await vm.stageMedia(update,files:[url(bad)])
            check(rejected == nil && vm.project == edited,"PSD identical, moved, unrelated or clipped \(bad)")
        }
        let preview = try await vm.stageMedia(update,files:[url("revB")])
        check(vm.project == edited && preview.summary.contains("更新 2 个"),"PSD two changed assets staged")
        vm.finishStudioHandoff(update,confirm:false)
        check((try? vm.acceptMedia(update,review:preview)) == nil && vm.project == edited,"PSD cancelled refresh")
        let message = vm.presentStudioHandoff(intent.action,inChat:false)
        guard let confirm = vm.pendingStudioHandoff else { check(false,"PSD native menu unavailable "+message); return }
        check((try? vm.acceptMedia(confirm,review:preview)) == nil,"PSD update ticket cannot be substituted")
        let draft = try await vm.stageMedia(confirm,files:[url("revB")])
        let undoCount = vm.history.undoStack.count
        try vm.acceptMedia(confirm,review:draft)
        let updated = try save(vm.project,"revB")
        check(vm.history.undoStack.count == undoCount+1 && edited.layers.map(\.id) == updated.layers.map(\.id),"PSD all native IDs preserved")
        check(edited.layers[i].assetID != updated.layers[i].assetID && updated.layers[i].anim == edited.layers[i].anim &&
              updated.layers[i].boundBoneIDs == [bone.id] && updated.layers[k].name == "本地天空","PSD retained keys + bone + local rename")
        check(updated.assets.count == edited.assets.count+1 && updated.layers.last == peer &&
              updated.assets.contains(where:{ $0.id == peer.assetID }),"PSD kept copy sharing old image")
        let animated = try StandaloneSVG.encode(updated,time:1)
        check(animated != (try StandaloneSVG.encode(updated,time:0)),"PSD editable animation remains executable")
        try animated.write(to:proof.appendingPathComponent("revB-after-1s.svg"))
        vm.undo()
        check(vm.project == edited,"PSD update one undo")
        var tampered = edited
        if let j = tampered.assets.firstIndex(where:{ $0.id == edited.layers[i].assetID }) {
            tampered.assets[j].pngBase64 = edited.assets[0].pngBase64
        }
        let bytes = try Data(contentsOf:url("revB")), original = tampered
        check((try? StudioMedia.importPSD(bytes,into:&tampered,refresh:1)) == nil && original == tampered,"PSD local pixel conflict refuses whole update")
        var duplicate = edited
        duplicate.layers.append(edited.layers[i])
        let copy = duplicate
        check((try? StudioMedia.importPSD(bytes,into:&duplicate,refresh:1)) == nil && copy == duplicate,"PSD ambiguous duplicate refuses whole update")
        var second = edited
        _ = try StudioMedia.importPSD(source,into:&second)
        let secondOriginal = second
        _ = try StudioMedia.importPSD(bytes,into:&second,refresh:2)
        check(Array(second.layers.prefix(edited.layers.count)) == edited.layers &&
              second.layers != secondOriginal.layers && StudioMedia.psdBatches(in:second).count == 2,"PSD two imports slot isolation")
        try await psd19Vectors(start:start,proof:proof,fixtures:fixtures)
        try await psd20Merge(start:start,fixtures:fixtures,proof:proof,session:session)
        try await psd21Archive(start:start,fixtures:fixtures,proof:proof,session:session)
        let log = "PSD import + refresh: \(total-before-(failures.count-originalFailures))/\(total-before) checks passed."
        print(log)
        try Data((log+"\n").utf8).write(to:proof.appendingPathComponent("checks.txt"))
    }
    /// Photoshop vector masks are live native sources. Exercise both entry
    /// points, the follow-on point edit and the read-only refresh transaction.
    @MainActor static func psd19Vectors(start:Project,proof:URL,fixtures:URL) async throws {
        let before = total, prior = failures.count
        func file(_ label:String) -> URL { fixtures.appendingPathComponent(label+".psd") }
        func reopen(_ p:Project,_ label:String) throws -> Project {
            let target = proof.appendingPathComponent(label+".animuse-pack")
            try ProjectFile.validate(p)
            try ProjectPack.save(p,audioURL:nil,to:target)
            let q = try ProjectPack.load(Data(contentsOf:target)).0
            check(q == p,"L19 \(label) editable pack survived reopen")
            try StandaloneSVG.encode(q,time:0).write(to:proof.appendingPathComponent(label+".svg"))
            try Data(HTMExport.encode(project:q,audio:nil).utf8).write(to:proof.appendingPathComponent(label+".html"))
            return q
        }
        let source = try Data(contentsOf:file("vectorA"))
        let layers = try PSDParser.parse(source)
        guard layers.count == 3, let vm = layers.first?.vectorMask,
              let shape = vm.contours.first, let group = layers.first?.groups.first?.vectorMask,
              let first = group.contours.first?.knots.first, shape.knots.count == 4,
              let tag = source.range(of:Data("8BIMvmsk".utf8)) else {
            check(false,"L19 missing editable path data"); return
        }
        check(vm.contours.map(\.operation) == [1,2,3] && layers.last?.vectorMask?.unlinked == true &&
              layers[1].vectorMask?.disabled == true,"L19 vmsk, vsms, operations, unlink and disable flags")
        check(nearly(first.x,-4) && nearly(first.y,12) && !first.linked && shape.knots[1].linked &&
              nearly(shape.knots[1].x,129) && nearly(shape.knots[1].y,49) &&
              shape.knots[1].inY < 26 && shape.knots[1].outY > 72,
              "L19 signed 8.24 y/x, document coordinates, both handles")
        let block = tag.upperBound+4, path = block+8+26*2
        func modified(_ offset:Int,_ bytes:[UInt8]) -> Data {
            var result = source
            result.replaceSubrange(offset..<(offset+bytes.count),with:bytes)
            return result
        }
        for (index,bad) in [modified(block+3,[4]),modified(block+7,[8]),modified(path,[0,3]),
                            modified(path+2,[255,255]),modified(path+26,[0,3]),modified(path+28,[127]),
                            modified(path+5*26+4,[0,0])].enumerated() {
            var target = start
            let failure = try? StudioMedia.importPSD(bad,into:&target)
            check(failure == nil && target == start,"L19 invalid version/flags/open path/knot/extent/XOR \(index)")
        }
        var inverted = start
        _ = try StudioMedia.importPSD(modified(block+7,[1]),into:&inverted)
        guard let negative = inverted.layers.first(where:{ $0.tags.contains("psd-clip") }), negative.maskStencils.count == 5 else {
            check(false,"L19 inverted clip stack"); return
        }
        let negativePaths = Array(negative.maskStencils.prefix(3))
        for bits in 0..<8 {
            let inside = bits & 1 != 0 && bits & 2 == 0 && bits & 4 != 0
            let a = MaskStencil.coverage(negativePaths) { id in
                guard let i = negativePaths.firstIndex(where:{ $0.source == id }) else { return 0 }
                return bits & (1 << i) != 0 ? 1 : 0
            }
            check(a == (inside ? 0 : 1),"L19 invert entire clipped expression \(bits)")
        }
        let chat = AppModel()
        chat.project = start; chat.plannerKind = .cloud; chat.cloudAPIKey = "fixture"
        let request = "请导入带矢量蒙版的分层 PSD"
        await chat.sendChat(request)
        guard let cancelled = chat.pendingStudioHandoff, case .media(let media) = cancelled.kind,
              media == StudioMedia.Request(.psd) else { check(false,"L19 missing typed handoff"); return }
        let draft = try await chat.stageMedia(cancelled,files:[file("vectorA")])
        check(chat.project == start && !chat.history.canUndo && chat.lookupCount == 0 &&
              draft.summary.contains("3 个矢量蒙版") && draft.summary.contains("6 条可编辑") &&
              draft.summary.contains("1 个已停用蒙版"),"L19 reviewed path inventory, no provider access")
        chat.finishStudioHandoff(cancelled,confirm:false)
        check((try? chat.acceptMedia(cancelled,review:draft)) == nil && chat.project == start,"L19 dismissed import cannot commit")
        await chat.sendChat(request)
        guard let ticket = chat.pendingStudioHandoff else { check(false,"L19 retry handoff"); return }
        let proposed = try await chat.stageMedia(ticket,files:[file("vectorA")])
        try chat.acceptMedia(ticket,review:proposed)
        let original = try reopen(chat.project,"vectorA")
        check(chat.history.undoStack.count == 1 && original == proposed.proposed,"L19 one confirmed import")
        let paths = original.layers.filter { $0.tags.contains("psd-vector-mask") }
        check(paths.count == 6 && paths.allSatisfy { !$0.visible && $0.kind == .vector && $0.assetID == nil &&
              $0.art?.shapes.first?.commands.count == 6 },"L19 unflattened closed paths")
        guard let clip = original.layers.first(where:{ $0.tags.contains("psd-clip") }),
              let curve = paths.first(where:{ $0.name == "Sky·矢量蒙版1" }) else { check(false,"L19 missing native contour"); return }
        check(clip.maskStencils.map(\.operation) == [.add,.subtract,.intersect,.intersect,.subtract] &&
              clip.maskStencils.first?.source == curve.id && curve.parentID == clip.id,
              "L19 coverage multiplied only after the vector expression")
        let native = AppModel()
        native.project = start
        _ = native.presentStudioHandoff(StudioMedia.Request(.psd).action,inChat:false)
        guard let menu = native.pendingStudioHandoff else { check(false,"L19 native handoff"); return }
        let preview = try await native.stageMedia(menu,files:[file("vectorA")])
        check(native.project == start && !native.history.canUndo,"L19 no commit on menu choice")
        try native.acceptMedia(menu,review:preview)
        let nativeStill = try StandaloneSVG.encode(native.project,time:0)
        check(nativeStill == (try StandaloneSVG.encode(original,time:0)),"L19 menu and AI give identical image")
        native.undo()
        check(native.project == start,"L19 native undo")
        chat.plannerKind = .builtin
        let requestPoint = "第 1 秒矢量点 Sky·矢量蒙版1 0:1 锚点偏移 -15,0"
        await chat.sendChat(requestPoint)
        guard let point = chat.pendingStudioReview else { check(false,"L19 missing point_key preview \(chat.notices)"); return }
        check(chat.project == original && point.proposed.layer(curve.id)?.hasPointKeys == true,"L19 point_key preview before commit")
        chat.finishStudioReview(point,apply:true)
        let keyed = chat.project
        check(chat.lastStudioReceipt?.tools == ["point_key"] && keyed.assets == original.assets,"L19 actual AI key edit, unchanged raster")
        guard let art = keyed.layer(curve.id)?.vectorArt(at:1), let shapeKey = art.shapes.first,
              shapeKey.commands.count == 6 else { check(false,"L19 curve topology changed"); return }
        guard case .cubic(_,let incoming,let anchor) = shapeKey.commands[1],
              case .cubic(let outgoing,_,_) = shapeKey.commands[2] else { check(false,"L19 curve lost handles"); return }
        check(nearly(anchor.x,114) && nearly(incoming.x,114) && nearly(outgoing.x,114),"L19 incoming and outgoing handles follow keyed anchor")
        chat.undo()
        check(chat.project == original,"L19 point edit undo independent of PSD import")
        guard let restored = chat.history.redo(current:chat.project,time:chat.currentTime) else {
            check(false,"L19 missing point edit redo"); return
        }
        chat.project = restored.0; chat.currentTime = restored.1
        check(chat.project == keyed,"L19 point edit redo")
        await chat.sendChat("刷新 PSD 图稿 1")
        guard let refresh = chat.pendingStudioHandoff else { check(false,"L19 update handoff"); return }
        let stale = try? await chat.stageMedia(refresh,files:[file("vectorChanged")])
        check(stale == nil && chat.project == keyed,"L19 changed external path fails atomic refresh despite local matching pose")
        let update = try await chat.stageMedia(refresh,files:[file("vectorB")])
        check(chat.project == keyed && update.summary.contains("更新 1 个"),"L19 refreshed pixels await confirmation")
        try chat.acceptMedia(refresh,review:update)
        let result = try reopen(chat.project,"vectorB")
        check(result.layer(curve.id) == keyed.layer(curve.id) && result.assets != keyed.assets &&
              result.layers.map(\.id) == keyed.layers.map(\.id),"L19 animation and layer identities survive pixel refresh and save")
        let animated = try StandaloneSVG.encode(result,time:1)
        try animated.write(to:proof.appendingPathComponent("vectorB-key.svg"))
        check(animated != (try StandaloneSVG.encode(result,time:0)),"L19 saved mask changes actual SVG")
        chat.undo()
        check(chat.project == keyed,"L19 pixel refresh undo independent of point edits")
        // Simulate a real authoring application atomically replacing the PSD
        // on disk. No timer or project update may occur without explicit opt-in.
        let watcher = AppModel(); watcher.project = keyed
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString,isDirectory:true)
        try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:false)
        defer { watcher.endMediaWatch(); try? FileManager.default.removeItem(at:folder) }
        let selected = folder.appendingPathComponent("PrivateSelection.psd")
        try source.write(to:selected,options:.atomic)
        func reconnect() async throws -> Bool {
            await watcher.sendChat("刷新 PSD 图稿 1")
            guard let ticket = watcher.pendingStudioHandoff else { return false }
            let draft = try await watcher.stageMedia(ticket,files:[selected],allowPSDReconnect:true)
            check(draft.canFollow && draft.reconnectsPSD && watcher.mediaWatchTask == nil &&
                  watcher.project == keyed,"L19 reconnect no authority from AI or picker alone")
            check((try? watcher.acceptMedia(ticket,review:draft)) == nil && watcher.mediaWatchTask == nil,
                  "L19 unchanged PSD requires explicit monitor toggle")
            try watcher.acceptMedia(ticket,review:draft,follow:true)
            return watcher.mediaWatchTask != nil && !watcher.history.canUndo
        }
        check(try await reconnect(),"L19 opt-in starts window watch without synthetic edit")
        watcher.isPlaying = true
        try Data(contentsOf:file("vectorB")).write(to:selected,options:.atomic)
        try await Task.sleep(nanoseconds:95_000_000)
        check(watcher.project == keyed && !watcher.history.canUndo,"L19 no automatic import while playing")
        watcher.isPlaying = false
        for _ in 0..<200 where watcher.project == keyed && watcher.mediaWatchTask != nil {
            try await Task.sleep(nanoseconds:25_000_000)
        }
        let live = watcher.project
        check(live != keyed && live.layer(curve.id) == keyed.layer(curve.id) &&
              watcher.history.undoStack.count == 1 && watcher.mediaWatchTask != nil,"L19 real file replacement auto-refresh exactly once")
        check(try StandaloneSVG.encode(live,time:1) == animated,"L19 opt-in watcher and manual refresh identical pixels")
        watcher.undo()
        check(watcher.project == keyed && watcher.mediaWatchTask == nil,"L19 undo stops PSD authority")
        try source.write(to:selected,options:.atomic)
        check(try await reconnect(),"L19 new choice after undo")
        try Data(contentsOf:file("vectorChanged")).write(to:selected,options:.atomic)
        for _ in 0..<200 where watcher.mediaWatchTask != nil {
            try await Task.sleep(nanoseconds:25_000_000)
        }
        check(watcher.project == keyed && watcher.mediaWatchTask == nil && !watcher.history.canUndo &&
              watcher.notices.contains(where:{ $0.contains("PSD 监看已停止") }),"L19 incompatible path stops monitor atomically")
        let fabricated = #"[{"preset":"media_pick","shape":"psd","follow":true}]"#
        check((try? PlanParser.parse(fabricated)) == nil,"L19 model cannot set monitor permission")
        if failures.count == prior {
            let log = """
            L19 vector masks, reviewed refresh and live follow: \(total-before) checks passed.
            PASS L19 EDIT: native and chat import, live path control handles, isolated clipping groups, atomic refresh and opt-in disk monitoring.
            PASS L19 REOPEN: exact project-pack round trip before and after AI point-key animation and external pixel refresh.
            PASS L19 AI: reviewed media_pick import and refresh, point_key edit, denial of fabricated monitoring consent.
            """ + "\n"
            print(log,terminator:"")
            try Data(log.utf8).write(to:proof.appendingPathComponent("vector-checks.txt"))
        }
    }
    /// A real authoring tool changes painter order, grows the union of PSD
    /// rectangles, renames a source and adds two independently masked planes.
    @MainActor static func psd20Merge(start:Project,fixtures:URL,proof:URL,session:URLSession) async throws {
        let before = total, initialFailures = failures.count
        func file(_ name:String) -> URL { fixtures.appendingPathComponent(name+".psd") }
        func save(_ p:Project,_ name:String) throws -> Project {
            try ProjectFile.validate(p)
            let path = proof.appendingPathComponent(name+".animuse-pack")
            try ProjectPack.save(p,audioURL:nil,to:path)
            let q = try ProjectPack.load(Data(contentsOf:path)).0
            check(p == q,"L19 structural project reopened "+name)
            try StandaloneSVG.encode(q,time:0).write(to:proof.appendingPathComponent(name+".svg"))
            try Data(HTMExport.encode(project:q,audio:nil).utf8).write(to:proof.appendingPathComponent(name+".html"))
            return q
        }
        let source = try Data(contentsOf:file("rankA"))
        var prepared = start
        _ = try StudioMedia.importPSD(source,into:&prepared)
        guard prepared.layers.count == 5,
              let signal = prepared.layers.firstIndex(where:{ $0.name == "Signal" }),
              let ribbon = prepared.layers.firstIndex(where:{ $0.name == "Ribbon" }),
              let mask = prepared.layers.firstIndex(where:{ $0.name == "Signal·矢量蒙版1" }),
              let panel = prepared.layers.firstIndex(where:{ $0.name == "Panel" }) else {
            check(false,"L19 structural fixture missing layers"); return
        }
        let control = Bone(name:"灯塔控制",head:Vec2(0,0),length:20)
        prepared.bones.append(control)
        prepared.layers[panel].boundBoneIDs = [control.id]
        prepared.layers[signal].name = "本地行星"
        prepared.layers[signal].pivot = Vec2(48,44)
        prepared.layers[ribbon].anim.x.setKey(time:0,value:0,easing:.linear)
        prepared.layers[ribbon].anim.x.setKey(time:1,value:-7,easing:.linear)
        let ref = PointRef(shape:0,command:1,role:.anchor)
        try prepared.layers[mask].keyPoint(ref,to:Vec2(90,49),at:1)
        let original = try save(prepared,"rankA")
        let request = StudioMedia.Request(.psdMerge,1)
        let human = "请帮我合并第1批分层 PSD 的新图层和顺序"
        let command = "合并 PSD 图层 1"
        check(try await builtin(human,original).actions == [request.action],"L19 built-in structural plan")
        check(StudioInventory.manifest(original).contains("psdMerge") &&
              StudioDeviceBrief.make(prompt:human,context:PlannerContext(project:original))?.instructions.contains("psdMerge") == true,
              "L19 device and inventory discoverability")
        for provider in [CloudProvider.openAI,.anthropic] {
            let model = CloudPlanner(baseURL:"https://example.invalid/media11-psdMerge/v1",apiKey:"fixture",
                                     model:"unit",provider:provider,session:session)
            let plan = try await model.plan(prompt:human,context:PlannerContext(project:original))
            check(plan.actions == [request.action] && PreparedPlan.baked(plan, project: original, at: 0).effects == [request.action],
                  "L19 typed merge via simulated \(provider)")
            for other in ["请帮我更新第1批分层 PSD 的图稿","请帮我合并第2批分层 PSD 的新图层和顺序"] {
                let reject = try await model.plan(prompt:other,context:PlannerContext(project:original))
                check(reject.actions.isEmpty,"L19 \(provider) cannot elevate refresh or substitute a slot")
            }
        }
        for raw in [#"[{"preset":"media_pick","shape":"psdMerge"}]"#,
                    #"[{"preset":"media_pick","shape":"psdMerge","value":1,"follow":true}]"#,
                    #"[{"preset":"media_pick","shape":"psdMerge","value":1,"path":"private.psd"}]"#] {
            check((try? PlanParser.parse(raw)) == nil,"L19 reject missing slot, path or monitor permission")
        }
        let vm = AppModel()
        vm.project = original; vm.plannerKind = .cloud; vm.cloudAPIKey = "fixture"
        for unsafe in ["不要合并 PSD 图层 1","合并 PSD 图层 1 /tmp/x.psd","合并 PSD 图层 0","合并 PSD 图层 2","合并 PSD 图层 1；刷新 PSD 图稿 1"] {
            await vm.sendChat(unsafe)
            check(vm.pendingStudioHandoff == nil && vm.project == original && vm.lookupCount == 0,"L19 invalid request "+unsafe)
            if let bad = vm.pendingStudioHandoff { vm.finishStudioHandoff(bad,confirm:false) }
        }
        await vm.sendChat("刷新 PSD 图稿 1")
        guard let ordinary = vm.pendingStudioHandoff else { check(false,"L19 ordinary refresh"); return }
        let invalid = try? await vm.stageMedia(ordinary,files:[file("rankB")])
        check(invalid == nil && vm.project == original,"L19 pixel permission cannot add or reorder")
        vm.finishStudioHandoff(ordinary,confirm:false)
        await vm.sendChat(command)
        guard let first = vm.pendingStudioHandoff,case .media(let verb) = first.kind,verb == request else {
            check(false,"L19 handoff missing merge mode"); return
        }
        let draft = try await vm.stageMedia(first,files:[file("rankB")])
        check(draft.affectedMedia.count == 12 && draft.summary.contains("新增 7 项") && draft.summary.contains("换图 1 项")
              && draft.affectedMedia.contains(where:{ $0.contains("新增") && $0.contains("Arc") }) &&
              vm.project == original && vm.lookupCount == 0 && !vm.history.canUndo,"L19 reviewed topology diff, no automatic consent")
        vm.finishStudioHandoff(first,confirm:false)
        check((try? vm.acceptMedia(first,review:draft)) == nil && vm.project == original,"L19 canceled merge cannot commit")
        await vm.sendChat(command)
        guard let approved = vm.pendingStudioHandoff else { check(false,"L19 no second merge"); return }
        let preview = try await vm.stageMedia(approved,files:[file("rankB")])
        try vm.acceptMedia(approved,review:preview)
        let b = try save(vm.project,"rankB")
        check(vm.history.undoStack.count == 1 && vm.mediaWatchTask == nil && b == preview.proposed,
              "L19 one approved transaction, no monitor")
        guard let oldPlanet = b.layer(original.layers[signal].id), let oldMatte = b.layer(original.layers[mask].id),
              let oldRibbon = b.layer(original.layers[ribbon].id),let oldPanel = b.layer(original.layers[panel].id),
              let background = b.layers.first(where:{ $0.name == "Backdrop" }),
              let spark = b.layers.first(where:{ $0.name == "Spark" }) else {
            check(false,"L19 vanished retained layers or additions"); return
        }
        check(oldPlanet.name == "本地行星" && oldPlanet.assetID != original.layers[signal].assetID &&
              oldPlanet.pivot == Vec2(48,44) && oldPlanet.bounds == original.layers[signal].bounds &&
              oldPlanet.maskStencils.first?.source == oldMatte.id,"L19 source ID survives rename, selected pivot and geometry")
        check(oldMatte.pointAnimation == original.layers[mask].pointAnimation &&
              oldRibbon.anim == original.layers[ribbon].anim && oldPanel.boundBoneIDs == [control.id] &&
              b.bones == original.bones,"L19 rig, keyed point and transforms survive")
        check(background.bounds == Rect(minX:0,minY:0,maxX:160,maxY:100) && oldRibbon.order < oldPlanet.order,
              "L19 preserved original fit, not a second auto-center")
        check(b.layer(spark.parentID)?.maskStencils.count == 1 && spark.maskStencils.count == 1 &&
              b.layers.allSatisfy({ $0.psdBinding?.batch == original.layers[0].psdBinding?.batch }),
              "L19 independent new folder and raster stencils remapped")
        let keyFrame = try StandaloneSVG.encode(b,time:1)
        try keyFrame.write(to:proof.appendingPathComponent("rankPose.svg"))
        check(keyFrame != (try StandaloneSVG.encode(b,time:0)),"L19 editable motion retained")
        vm.undo(); check(vm.project == original,"L19 undo exactly restores the original scene")
        let manual = AppModel()
        manual.project = original
        _ = manual.presentStudioHandoff(request.action,inChat:false)
        guard let native = manual.pendingStudioHandoff else { check(false,"L19 native merge handoff"); return }
        let local = try await manual.stageMedia(native,files:[file("rankB")])
        check(manual.project == original && local.affectedMedia == preview.affectedMedia,"L19 menu diff and AI match")
        try manual.acceptMedia(native,review:local)
        check(try StandaloneSVG.encode(manual.project,time:1) == keyFrame,"L19 native and chat pixels agree")
        manual.undo()
        check(manual.project == original,"L19 menu merge undo")

        // Reordering without touching even one pixel still needs consent.
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString,isDirectory:true)
        try FileManager.default.createDirectory(at:dir,withIntermediateDirectories:false)
        let selected = dir.appendingPathComponent("PrivateOrder.psd")
        let watcher = AppModel()
        defer { watcher.endMediaWatch(); try? FileManager.default.removeItem(at:dir) }
        watcher.project = b
        try Data(contentsOf:file("rankB")).write(to:selected,options:.atomic)
        await watcher.sendChat("刷新 PSD 图稿 1")
        guard let watch = watcher.pendingStudioHandoff else { check(false,"L19 monitor handoff"); return }
        let same = try await watcher.stageMedia(watch,files:[selected],allowPSDReconnect:true)
        try watcher.acceptMedia(watch,review:same,follow:true)
        try Data(contentsOf:file("rankC")).write(to:selected,options:.atomic)
        for _ in 0..<200 where watcher.mediaWatchTask != nil { try await Task.sleep(nanoseconds:25_000_000) }
        check(watcher.project == b && watcher.mediaWatchTask == nil && !watcher.history.canUndo,
              "L19 approved pixel follow stops on reorder-only source")
        await watcher.sendChat(command)
        guard let rank = watcher.pendingStudioHandoff else { check(false,"L19 order-only handoff"); return }
        let deletion = try? await watcher.stageMedia(rank,files:[file("rankA")])
        check(deletion == nil && watcher.project == b,"L19 deleting previously accepted layers refused")
        let reorder = try await watcher.stageMedia(rank,files:[selected])
        check(reorder.summary.contains("新增 0 项") && reorder.summary.contains("换图 0 项") && reorder.proposed.assets == b.assets,
              "L19 reorder-only preview")
        try watcher.acceptMedia(rank,review:reorder,follow:true)
        let c = try save(watcher.project,"rankC")
        check(c.layer(oldRibbon.id)!.order > c.layer(oldPlanet.id)!.order && c.assets == b.assets,"L19 reorder-only accepted")
        try Data(contentsOf:file("rankD")).write(to:selected,options:.atomic)
        for _ in 0..<200 where watcher.project == c && watcher.mediaWatchTask != nil { try await Task.sleep(nanoseconds:25_000_000) }
        let d = try save(watcher.project,"rankD")
        check(d != c && d.layers.map(\.id) == c.layers.map(\.id) && d.layer(oldMatte.id) == c.layer(oldMatte.id) &&
              watcher.history.undoStack.count == 2,"L19 reapproved topology follows later matching pixel revision")
        watcher.undo(); check(watcher.project == c && watcher.mediaWatchTask == nil,"L19 auto-update one undo")
        watcher.undo(); check(watcher.project == b,"L19 order change one undo")
        for variant in 0..<4 {
            var local = original
            switch variant {
            case 0:
                let old = local.layers[ribbon].order
                local.layers[ribbon].order = local.layers[signal].order; local.layers[signal].order = old
            case 1:
                local.layers.append(Layer(name:"本地插画",kind:.image,order:local.layers[signal].order,visible:false,
                                          assetID:local.layers[signal].assetID,bounds:local.layers[signal].bounds))
            case 2: local.layers[signal].assetID = local.layers[panel].assetID
            default:
                for i in local.layers.indices { local.layers[i].psdBinding?.registration = nil; local.layers[i].psdBinding?.sourceIndex = nil }
            }
            let checkVM = AppModel()
            checkVM.project = local
            await checkVM.sendChat(command)
            guard let task = checkVM.pendingStudioHandoff else { check(false,"L19 local conflict ticket"); continue }
            let proposal = try? await checkVM.stageMedia(task,files:[file("rankB")])
            check(proposal == nil && checkVM.project == local && !checkVM.history.canUndo,"L19 protect local reorder, interleaving, replacement or missing alignment \(variant)")
        }
        if failures.count == initialFailures {
            let report = """
            L19 reviewed structure: \(total-before) checks passed.
            PASS L19 EDIT: reviewed additions, old and new child order, original registration, IDs, curves, keys, old pivot and rig.
            PASS L19 REOPEN: source, added layout, reorder-only and matching monitored pixel revision each reopened as a native project.
            PASS L19 AI: media_pick psdMerge isolated from psdUpdate via chat, native menu and both mocked provider adapters.
            """ + "\n"
            print(report,terminator:"")
            try Data(report.utf8).write(to:proof.appendingPathComponent("merge-checks.txt"))
        }
    }
}
#endif
