import Foundation

private actor AttachmentDecodeGate {
    private var entered = false
    private var released = false

    func hold() async {
        entered = true
        while !released { await Task.yield() }
    }

    func waitUntilEntered() async -> Bool {
        let limit = Date().addingTimeInterval(2)
        while !entered {
            if Date() >= limit { return false }
            await Task.yield()
        }
        return true
    }

    func resume() { released = true }
}

@main struct ChatAttachmentChecks {
    @MainActor static func main() async throws {
        let vm = AppModel(), draft = ChatAttachmentDraft(), root = ProjectStore.root
        let initial = vm.project, fm = FileManager.default
        var count = 0
        func check(_ ok: Bool, _ reason: String, line: Int = #line) {
            guard ok else {
                FileHandle.standardError.write(Data("Failed at \(line): \(reason); \(vm.note)\n".utf8))
                exit(1)
            }
            count += 1
        }
        func url(_ name: String) -> URL { root.appendingPathComponent(name) }
        func files() throws -> Set<String> { Set(try fm.contentsOfDirectory(atPath:ProjectStore.audioDirectory.path)) }
        func load(_ names: [String], sequence: Bool = false) async {
            draft.files(names.map(url),sequence:sequence,epoch:vm.documentEpoch,vm:vm)
            while draft.isBusy { await Task.yield() }
        }
        func send(_ prompt: String) async -> Bool {
            vm.chatDraft = prompt
            return await draft.submit(prompt,to:vm)
        }
        let picture = "secret-hero.png", video = "private-video.mp4", audio = "original.wav"
        let first = "location-2.png", second = "location-10.png"
        let film = "做一段六秒的动画短片，角色向右走过草地"
        for setting in 0..<3 {
            let gate = AttachmentDecodeGate(), base = ChatAttachmentImporter.apple
            let controlled = ChatAttachmentImporter(still:base.still,movie:{ _,request in
                await gate.hold()
                let sample = try ChatAttachmentImporter.png(Data(contentsOf:root.appendingPathComponent(first)),"scene")
                return ([sample],request.clock.seconds(1),false)
            },artwork:base.artwork,audioLength:base.audioLength,voiceLevels:base.voiceLevels,render:base.render)
            let attachment = ChatAttachmentDraft(importer:controlled)
            let cloud = AppModel()
            cloud.effectivePlannerKind = .cloud
            attachment.files([url(video)],sequence:false,epoch:cloud.documentEpoch,vm:cloud)
            while attachment.isBusy { await Task.yield() }
            guard !attachment.isEmpty else { check(false,"setting gate fixture owns a video"); return }
            let command = "Agent：做一段6秒动画短片，小猫走进森林。"
            let cloudOriginal = cloud.project
            cloud.chatDraft = command
            let submission = Task { @MainActor in await attachment.submit(command,to:cloud) }
            let started = await gate.waitUntilEntered()
            switch setting {
            case 0: cloud.chatCloudScope = UUID()
            case 1: cloud.filmConfigurationID = UUID()
            default: cloud.miMoConfigurationVersion = UUID()
            }
            await gate.resume()
            check(started,"decoder reached the settings-change barrier")
            let consumed = await submission.value
            check(consumed && cloud.note == ChatAttachment.Issue.changed.localizedDescription &&
                  cloud.films.isEmpty && cloud.briefs.isEmpty && cloud.chatMessages.isEmpty &&
                  !attachment.isEmpty && cloud.chatDraft == command && cloud.project == cloudOriginal,
                  "configuration change during decoding cannot submit old media to a new model")
        }
        check(await send("hello") == false,"text alone falls through")
        check(await draft.submit("hello",to:vm,continuing:UUID()) && vm.briefs.isEmpty,
              "missing basket on resume must not become a text-only request")
        let tablePath = url("secret-papagayo.dat")
        let table = Data("MohoSwitch1\n1 rest\n6 O\n9 rest\n".utf8)
        try table.write(to:tablePath)
        await load(["secret-papagayo.dat",picture])
        check(draft.isEmpty && vm.tableRequests.isEmpty,"switch data cannot accompany pictures")
        await load(["secret-papagayo.dat"])
        check(draft.items.first?.kind == .switchTable && vm.project == initial,"owned table pick is inert")
        check(await send(film) && !draft.isEmpty && vm.briefs.isEmpty && vm.tableRequests.isEmpty,
              "table never falls into film or arbitrary text request")
        let pickedCommand = "Agent：导入口型切换表 阿岚｜片段 UUID｜源帧率 24/1｜到干声末"
        check(await send("预演：" + pickedCommand) && draft.isEmpty && vm.project == initial &&
              vm.briefs.isEmpty && vm.pendingStudioReview != nil,"attachment bypasses asset import and reaches review input")
        check(vm.tableRequests.first?.0 == pickedCommand && vm.tableRequests.first?.1 == table &&
              !vm.chatMessages.last!.text.contains("MohoSwitch1") && !vm.chatMessages.last!.text.contains(".dat\n"),
              "review gets exact bytes, no contents or filename in transcript")
        vm.pendingStudioReview = nil
        await load(["secret-papagayo.dat"])
        vm.activeChatSessionID = UUID()
        check(await send(pickedCommand) && draft.isEmpty && vm.tableRequests.count == 1,
              "selected table is bound to its original task")
        for names in [["bad.txt"],["link.png"],["large.png"],["bad.json",first],Array(repeating:first,count:7)] {
            await load(names)
            check(draft.isEmpty && vm.project == initial && vm.briefs.isEmpty,"bad file, bad mix or oversize")
        }
        for names in [[first,first],[first,video],Array(repeating:first,count:121)] {
            await load(names,sequence:true); check(draft.isEmpty,"bad sequence input")
        }
        await load([first, picture],sequence:true)
        check(await send("") && vm.project == initial && !draft.isEmpty,"heterogeneous sequence fails atomically")
        draft.reset()
        draft.files([url(first)],sequence:false,epoch:vm.documentEpoch,vm:vm)
        draft.stop()
        check(!draft.isBusy && draft.isEmpty && vm.project == initial,"cancel stopped pending fetch")
        await load([picture,first])
        check(draft.items.count == 2 && vm.project == initial,"picking doesn't edit")
        draft.remove(draft.items[0].id)
        check(draft.items.count == 1 && vm.project == initial,"removal doesn't edit")
        vm.documentEpoch = UUID()
        check(await send(film) && draft.isEmpty && vm.briefs.isEmpty && vm.project == initial,"stale epoch refused")
        draft.files([url(first)],sequence:false,epoch:vm.documentEpoch,vm:vm)
        vm.activeChatSessionID = UUID()  // same project, new conversation before selection returns
        while draft.isBusy { await Task.yield() }
        check(draft.isEmpty && vm.project == initial,"late picker cannot populate another conversation")
        await load([picture])
        vm.activeChatSessionID = UUID()
        check(await send(film) && draft.isEmpty && vm.briefs.isEmpty && vm.project == initial,
              "staged image cannot enter another conversation, even with the same caption")
        await load([audio,"bad.png"])
        check(await send(film) && !draft.isEmpty && vm.briefs.isEmpty && vm.project == initial,"partial decode rolls back")
        check(try files().isEmpty,"no abandoned audio after decode failure")
        draft.reset()
        await load([first])
        vm.renderQueue.isRunning = true
        check(await send(film) && vm.briefs.isEmpty && !draft.isEmpty,"blocked while rendering")
        vm.renderQueue.isRunning = false
        vm.pendingStudioHandoff = 1
        check(await send(film) && vm.briefs.isEmpty && !draft.isEmpty,"blocked while waiting for handoff")
        vm.pendingStudioHandoff = nil
        check(await send("预演：移动角色") && vm.project == initial && vm.briefs.isEmpty,"unsupported preview cannot mutate")
        check(await send("预演：Agent：做一段6秒动画短片，不要导出") &&
              vm.project == initial && !draft.isEmpty && vm.films.isEmpty && vm.briefs.isEmpty &&
              vm.note == DirectorRequest.missingModelAPI,
              "explicit attached Agent with no model leaves both project and basket unchanged")
        check(await send("预演：只用本机，Agent：做一段6秒动画短片，不要导出") &&
              vm.project == initial && !draft.isEmpty && vm.films.count == 1 && vm.lastFilmWasLocal &&
              vm.briefs.last == "做一段6秒动画短片，不要导出" && vm.films[0].layers.contains(where:{
                  $0.name.hasPrefix("对话背景")
              }),"prefixed scenic preview uses its attachment offline without mutating the current document")
        draft.reset()
        await load([picture,first,video,audio])
        check(draft.items.count == 4 && vm.project == initial,"mixed basket")
        let roles = try ChatAttachment.filmInputs(draft.items,prompt:"第 1 张图当角色，第二张当背景")
        check(roles.map(\.role) == [.actor,.background,.background,.sound],"explicit numbered character/background assignment")
        let scriptedRoles = try ChatAttachment.filmInputs(draft.items,prompt:film+"，0秒 旁白：“第 1 张图当角色；第二张当背景；静音”")
        check(scriptedRoles.map(\.role) == [.background,.background,.background,.sound],
              "a quoted cue cannot reassign or silence imported material")
        let single = try ChatAttachment.filmInputs([draft.items[0]],prompt:"让图里的人物动起来")
        check(single[0].role == .actor,"one implicit subject")
        do {
            _ = try ChatAttachment.filmInputs(draft.items,prompt:"让图里的人物动起来")
            check(false,"multiple photos need explicit selection")
        } catch ChatAttachment.Issue.ambiguous { check(true,"ambiguous photo rejected") }
        let beforeRole = draft.filmBasketID
        draft.setRole(.actor,for:draft.items[0].id)
        let afterRole = draft.filmBasketID
        check(beforeRole != nil && afterRole != nil && beforeRole != afterRole,"role change expires recovery")
        vm.chatDraft = "撤销"
        check(await draft.submit(vm.chatDraft,to:vm,continuing:UUID()) && vm.briefs.count == 1 && vm.project == initial,
              "attachment continuation cannot run unrelated edits")
        check(draft.filmBasketID == afterRole,"blocked submit keeps attachment identity")
        check(try ChatAttachment.filmInputs(draft.items,prompt:"第一张图作背景")[0].role == .actor,"picker role takes precedence")
        check(await send(film+"，静音") && vm.briefs.count == 1 && !draft.isEmpty,"mute conflict rejected")
        check(await send("预演：用这张图做一段六秒的动画短片") && vm.project == initial && vm.films.count == 2 && !draft.isEmpty,"preview leaves project untouched")
        check(try files().isEmpty,"no abandoned previews")
        vm.failSave = true
        check(await send(film) && vm.project == initial && !draft.isEmpty,"failed creation keeps inputs")
        check(draft.filmBasketID == afterRole,"failed creation can re-stage the same basket")
        check(try files().isEmpty,"no abandoned save")
        vm.failSave = false
        check(await send(film) && draft.isEmpty && vm.chatDraft.isEmpty && !vm.chatBusy,"successful creation clears draft")
        let p = vm.project
        check(vm.briefs.last == film && p.duration == 6 && p.fps == 24,"native offline story uses Chinese duration")
        check(vm.chatMessages.allSatisfy { !$0.text.contains("secret") && !$0.text.contains("private-") && !$0.text.contains(root.path) },"no names/paths in chat")
        check(p.layers.allSatisfy { !$0.name.contains("secret") && !$0.name.contains("private-") },"no external names")
        let plates = p.layers.filter { $0.name.hasPrefix("对话背景") && $0.parentID == nil }.sorted { $0.order < $1.order }
        check(plates.count == 2,"photo and movie backgrounds")
        check(plates[1].childIDs.count == 24,"whole decoded movie")
        let bytes = try Data(contentsOf:url(picture)).base64EncodedString()
        check(p.assets.contains(where: { $0.pngBase64 == bytes }),"actor bytes reach editable film")
        let starts = p.markersList.map { Int(($0.time * p.frameRate).rounded()) }
        check(starts == [0,41,68,109],"uneven storyboard uses actual frame cuts")
        let cut = try ChatAttachmentStage.backdropSpans(2,in:p)[1].start
        let boundary = Int((cut * p.frameRate).rounded())
        check(boundary == 68 && starts.contains(boundary) && boundary != 72,"switch backdrop at existing camera cut, not mid-shot")
        var seen = Set<UUID>()
        for n in 0..<144 {
            let pose = Pose(project:p,time:p.frameClock.seconds(n))
            check((pose.effectiveOpacity(plates[0]) > 0.5) == (n < boundary),"still plate boundary f\(n)")
            if let child = pose.activeSwitchChild(plates[1]), pose.isVisible(child) {
                seen.insert(child.id)
                check(n >= boundary && child.id == plates[1].childIDs[(n-boundary)%24],
                      "movie starts in phase at cut, no early frame or holes f\(n)")
            } else { check(n < boundary,"no movie holes") }
        }
        check(seen.count == 24,"movie cycles all frames")
        check(try ChatAttachmentStage.backdropSpans(1,in:p) == [.init(start:0,end:6)],"single plate covers the complete film")
        let four = try ChatAttachmentStage.backdropSpans(4,in:p)
        check(four.map(\.start) == p.markersList.map(\.time) &&
              four.map(\.end) == Array(p.markersList.dropFirst().map(\.time)) + [6],
              "ordered one-to-one background and shot assignment")
        do {
            _ = try ChatAttachmentStage.backdropSpans(5,in:p)
            check(false,"extra plates must not be silently dropped")
        } catch ChatAttachment.Issue.plateCuts { check(true,"extra plates require a revised storyboard") }
        var unaligned = p
        unaligned.markers?[1].time += 1.0 / 240
        do {
            _ = try ChatAttachmentStage.backdropSpans(2,in:unaligned)
            check(false,"sub-frame cuts must not be rounded away")
        } catch ChatAttachment.Issue.plateClock { check(true,"reject off-frame cut atomically") }
        guard let master = p.audio else { fatalError("missing mix") }
        let source = ProjectStore.audioDirectory
        let mix = source.appendingPathComponent(master.fileName)
        let pack = url("Chat.animuse-pack")
        try ProjectPack.save(p,audioURL:mix,to:pack,sourceDirectory:source)
        let saved = try ProjectPack.loadSources(Data(contentsOf:pack))
        check(saved.project == p && saved.sources.count == 1 && saved.audio != nil,"native pack and mixer survive round-trip")
        let page = HTMExport.encode(project:p,audio:nil,options:.init(fps:24))
        try page.write(to:url("Chat.html"),atomically:true,encoding:.utf8)
        try JSONEncoder().encode(p).write(to:url("Chat.json"))
        try JSONEncoder().encode(initial).write(to:url("copy.animuse"))
        let before = try files()
        let stage = ChatAttachmentStage(p)
        let temp = source.appendingPathComponent(UUID().uuidString+".wav")
        try Data("superseded".utf8).write(to:temp,options:.withoutOverwriting)
        stage.own(temp)
        stage.finish(true,adopted:p)
        check(try files() == before,"discard reprinted intermediate master only")
        await load(["bad.json"])
        check(await send("") && vm.project == p && !draft.isEmpty,"reject invalid JSON")
        draft.reset()
        await load(["copy.animuse"])
        check(await send(film) && vm.project == p && !draft.isEmpty,"project import must be separate")
        check(await send("打开") && vm.project == initial && draft.isEmpty,"bare local document")
        await load(["Chat.json"])
        check(await send("") && vm.project == initial && draft.pendingSoundConsent != nil,"bare local audio requires confirmation")
        let staleConsent = draft.pendingSoundConsent
        vm.activeChatSessionID = UUID()
        check(await draft.submit("",to:vm,allowExternalAudio:staleConsent) && vm.project == initial &&
              draft.isEmpty && draft.pendingSoundConsent == nil, "audio consent cannot move to another task")
        await load(["Chat.json"])
        check(await send("") && vm.project == initial && draft.pendingSoundConsent != nil &&
              draft.pendingSoundConsent != staleConsent,"new task needs its own confirmation")
        let consent = draft.pendingSoundConsent
        check(await draft.submit("",to:vm,allowExternalAudio:UUID()) && vm.project == initial,"reject stale confirmation")
        check(await draft.submit("",to:vm,allowExternalAudio:consent) && vm.project == p && draft.isEmpty,"confirmed bare JSON project")
        await load(["Chat.animuse-pack"])
        vm.failSave = true
        check(await send("") && vm.project == p && !draft.isEmpty,"pack failed adoption")
        check(try files() == before,"pack cancellation keeps only owned preexisting sounds")
        vm.failSave = false
        check(await send("") && vm.project.layers == p.layers && vm.project.audio != master && draft.isEmpty,"pack imports independent audio copies")
        check(try files().count == before.count+2,"exactly master and source")
        let old = vm.project
        await load([second,first],sequence:true)
        check(await send("") && vm.history.undoStack.count == 1 && vm.project.layers.count == old.layers.count+3,"sequence applies in one undo")
        check(try vm.project.assets[old.assets.count].pngBase64 == Data(contentsOf:url(first)).base64EncodedString(),"numeric sort")
        check(vm.history.undo(current:vm.project,time:0)?.0 == old,"undo restores exact project")
        vm.project = initial
        await load([video])
        check(await send("视频面捕｜网格=制作目标") && vm.briefs.last == "视频面捕｜网格=制作目标","editor command sees selected movie")
        if case .layer(let id) = vm.selection {
            check(vm.project.layer(id)?.childIDs.count == Int((initial.frameRate/2).rounded()),"native direct video focus")
        } else { check(false,"no movie selection") }
        vm.project = initial
        await load([video,picture])
        let mixed = "视频面捕｜网格=对话图片 1"
        check(await send(mixed) && vm.briefs.last == mixed && draft.isEmpty,"movie + portrait submission")
        if case .layer(let id) = vm.selection {
            check(vm.project.layer(id)?.name == "对话视频 1" && vm.project.layer(id)?.mediaSamples != nil,"movie stays selected even if portrait was added last")
        } else { check(false,"mixed selection") }
        vm.project = initial
        await load([video,video])
        check(await send("视频转面捕｜隐藏参考") && vm.briefs.last == mixed && !draft.isEmpty && vm.project == initial,"multiple unqualified face sources rejected")
        draft.reset()
        let beforeNoRef = try files()
        await load([audio])
        check(await send("视频表情迁移") && vm.briefs.last == mixed && vm.project == initial,"no old-face fallback without a new source")
        check(try files() == beforeNoRef,"missing reference discards staged imported sounds")
        draft.reset()
        vm.project = initial
        vm.history.clear()
        await load([audio])
        draft.setRole(.voice,for:draft.items[0].id)
        check(await send("") && vm.project == initial && !draft.isEmpty,"voice needs a single existing mouth")
        let still = try ChatAttachmentImporter.png(Data(contentsOf:url(picture)),"Viseme")
        var talking = initial
        talking.duration = 4
        guard let sw = ImageSequence.build(project:&talking,frames:Array(repeating:still,count:4),fps:talking.fps,hold:2),
              let idx = talking.layerIndex(sw.id) else { fatalError("mouth fixture") }
        talking.layers[idx].tags.append("mouth")
        talking.layers[idx].anim.switchIndex.keys = [Keyframe(time:0,value:0,easing:.linear), Keyframe(time:3,value:1,easing:.linear)]
        vm.project = talking
        check(await send("") && draft.isEmpty && vm.project.audio != nil,"local voice drives existing mouth")
        let mouth = vm.project.layers[idx].anim.switchIndex
        check(mouth.value(at:0.5) == 3 && mouth.value(at:3.25) == 1,"energy mouth uses source interval only")
        check(vm.history.undo(current:vm.project,time:0)?.0 == talking,"mouth + mix are one undo")
        vm.project = initial
        await load([video])
        let pending = Task { @MainActor in await draft.submit("",to:vm) }
        for _ in 0..<200 where !draft.isBusy { await Task.yield() }
        check(draft.isBusy,"asynchronous stage publishes progress")
        vm.revision += 1
        check(await pending.value && vm.project == initial && !draft.isEmpty,"late commit rejected after canvas edit")
        draft.reset()
        await load([video])
        let late = Task { @MainActor in await draft.submit("",to:vm) }
        for _ in 0..<200 where !draft.isBusy { await Task.yield() }
        check(draft.isBusy, "same-document import started")
        vm.activeChatSessionID = UUID()
        let messages = vm.chatMessages.count
        check(await late.value && vm.project == initial && vm.chatMessages.count == messages,
              "switching tasks during import cannot append messages or change the canvas")
        draft.reset()
        struct ProviderIssue: LocalizedError { var errorDescription: String? { "/private/assets/secret-file.mov" } }
        draft.load(epoch:vm.documentEpoch,vm:vm) { throw ProviderIssue() }
        while draft.isBusy { await Task.yield() }
        check(!vm.note.contains("secret-file") && draft.isEmpty,"provider messages are sanitized")
        count += try await profile(root)
        count += try await studioAssets()
        count += try studioGeometry()
        count += try await storyPlates(root)
        print("Attachment entry: \(count) passed, 144 in-app Pose frames, 24 unique decoded frames, audio pack + mixed document + undo")
    }
}

extension ChatAttachmentChecks {
    static func studioGeometry()throws->Int {
        typealias A=StudioMotionAsset
        var n=0;func ok(_ b:Bool,_ why:String)throws {guard b else{throw DirectionFailure(why)};n+=1}
        let box=Rect(minX:30,minY:30,maxX:180,maxY:180)
        var leaf=DirectorStage.vector("Coat",[.init(fillHex:"#884422",commands:Shapes.rect(box))],1)
        var mask=DirectorStage.vector("Mask",[.init(fillHex:"#FFFFFF",commands:Shapes.rect(box))],0)
        leaf.tags=["art-master","art-part:coat"];mask.tags=["art-mask"];mask.visible=false;leaf.maskLayerID=mask.id
        var src=Project();src.canvasWidth=240;src.canvasHeight=240;src.transparentBackground=true;src.layers=[mask,leaf]
        func asset(_ p:Project)throws->A {
            try A.build(p,header:.init(id:UUID(),origin:leaf.id,role:.actor,title:"Fixture",document:"frozen",task:UUID()),semantic:[leaf.id:"coat"])
        }
        func art(_ l:Layer,_ slot:Int,_ d:Vec2)->VectorArt {
            let a=l.art!;var pt=PointEditing.points(in:a).map(\.position);pt[slot]=pt[slot]+d;return a.replacingPositions(pt)!
        }
        var revised=src;let d=Vec2(-10,7)
        revised.layers[1].art=art(leaf,1,d);revised.layers[0].art=art(mask,1,Vec2(-5,3))
        let old=try asset(src),new=try asset(revised)
        var host=Project();host.canvasWidth=240;host.canvasHeight=240;host.transparentBackground=true
        let branch=try old.paste(into:&host,name:"first")
        _=try old.paste(into:&host,name:"second")
        let target=host.layers.first{$0.parentID==branch && A.tagID($0,A.slot)==leaf.id}!.id,i=host.layerIndex(target)!
        let clip=host.layers[i].maskLayerID!,pose=art(leaf,1,Vec2(3,12))
        try host.layers[i].keyVectorArt(pose,at:1)
        host.layers[i].pointAnimation!.keys[0].curveWindow=Vec2(0.12,0.84)
        host.layers[i].anim.x.setKey(time:1,value:4)
        let original=host,result=try new.geometryCandidate(from:old,leaf:target,in:host),next=result.project.layers[i]
        try ok(host==original && result.mask==clip && result.points==2 && result.keyCount==2,"geometry did not mutate originals")
        try ok(result.project.layers.filter{$0.id != target && $0.id != clip}==host.layers.filter{$0.id != target && $0.id != clip},"no change to siblings or second instance")
        try ok(next.pivot==host.layers[i].pivot && next.bounds==host.layers[i].bounds && next.anim==host.layers[i].anim && next.maskLayerID==clip,"kept original bind frame")
        for (a,b) in zip(host.layers[i].pointAnimation!.keys,next.pointAnimation!.keys) {
            var check=a;check.positions[1]=check.positions[1]+d
            try ok(check==b,"all key metadata/other coordinates preserved")
        }
        for t in [0.0,0.31,0.7,1.0] {
            let a=PointEditing.points(in:host.layers[i].vectorArt(at:t)!),b=PointEditing.points(in:next.vectorArt(at:t)!)
            try ok((b[1].position-a[1].position).distance(to:d)<1e-6,"constant rest offset through eased interpolation")
        }
        let opened=try ProjectFile.decode(JSONEncoder().encode(result.project))
        try ok(opened.layer(target)==next && opened.layer(clip)==result.project.layer(clip),"save/reopen retains live tracks and clip")
        func reject(_ dst:Project,_ revision:A)throws {
            do {_=try revision.geometryCandidate(from:old,leaf:target,in:dst);throw DirectionFailure("unsafe correspondence accepted")}
            catch is A.GeometryFault {try ok(true,"refused without mutation")}
        }
        var local=host;local.layers[i].art!.shapes[0].fillHex="#448822";try reject(local,new)
        var shared=host;let other=shared.layers.first{$0.id != target && A.tagID($0,A.slot)==leaf.id}!.id
        let otherIndex=shared.layerIndex(other)!;shared.layers[otherIndex].maskLayerID=clip;try reject(shared,new)
        var changed=src;changed.layers[1].art=art(leaf,1,Vec2(-40,0));try reject(host,try asset(changed))
        let l=Bone(name:"L",head:Vec2(40,40)),r=Bone(name:"R",head:Vec2(140,40))
        var painted=host;painted.bones=[l,r];painted.layers[i].bindingMode = .smooth;painted.layers[i].boundBoneIDs=[l.id,r.id]
        let mesh=painted.layers[i].meshSpec(),w=mesh.columns+1,h=mesh.rows+1
        var weights=[Int:[UUID:Double]]()
        for k in 0..<(w*h) {weights[k]=[l.id:0.75,r.id:0.25]}
        painted.layers[i].weightOverrides=weights
        let constant=try new.geometryCandidate(from:old,leaf:target,in:painted)
        try ok(constant.project.layers[i].weightOverrides==weights && constant.project.layers[i].boundBoneIDs==[l.id,r.id],"constant painted field retained")
        for k in 0..<(w*h) {let t=Double(k%w)/Double(mesh.columns);weights[k]=[l.id:1-t,r.id:t]}
        painted.layers[i].weightOverrides=weights;try reject(painted,new)
        var held=host;held.layers[i].pointAnimation!.keys[0].hold=true
        let kept=try new.geometryCandidate(from:old,leaf:target,in:held).project.layers[i]
        try ok(kept.pointAnimation!.keys[0].hold && kept.vectorArt(at:0.9)==kept.vectorArt(at:0),"held exposure preserved")
        var style=revised;style.layers[1].art!.shapes[0].fillHex="#449988";try reject(host,try asset(style))
        var cloth=host;cloth.layers[i].tags.append(LiveCloth.enabled);try reject(cloth,new)
        let solid=[UInt8](repeating:0,count:16*16*4);var patch=solid
        patch[8*4+3]=255;patch[9*4+3]=255
        let count=try A.protectedPixels(patch,solid,solid,solid,width:16,height:16)
        try ok(count==2,"affected opaque pixels attributed")
        do {_=try A.protectedPixels(patch,solid,patch,solid,width:16,height:16);throw DirectionFailure("changed control accepted")}
        catch A.GeometryFault.footprint {try ok(true,"damaged control refused")}
        return n
    }
    @MainActor static func studioAssets()async throws->Int {
        typealias A=StudioMotionAsset
        var n=0;func ok(_ b:Bool,_ m:String)throws {guard b else{throw DirectionFailure(m)};n+=1}
        var src=Project(name:"原画");src.canvasWidth=1600;src.canvasHeight=900;src.transparentBackground=true
        let box=Rect(minX:420,minY:190,maxX:840,maxY:680)
        var matte=DirectorStage.vector("mask",[.init(fillHex:"#FFFFFF",commands:Shapes.rect(box))],0)
        matte.visible=false
        var layer=DirectorStage.vector("stone",[.init(fillHex:"#886644",commands:Shapes.rect(box))],1)
        layer.maskLayerID=matte.id;src.layers=[matte,layer]
        let original=src,tid=UUID()
        func asset(_ p:Project,_ role:A.Role,_ edition:UUID)throws->A {
            try A.build(p,header:.init(id:edition,origin:layer.id,role:role,title:"原画",document:"original",task:tid),semantic:[layer.id:"stone"])
        }
        let bg=try asset(src,.background,UUID()),actor=try asset(src,.actor,UUID())
        let vm=AppModel(),draft=ChatAttachmentDraft()
        draft.load(epoch:vm.documentEpoch,vm:vm){[try ChatAttachment(studio:actor,bytes:2048)]}
        while draft.isBusy {await Task.yield()}
        try ok(draft.items.count==1 && !draft.items[0].opensDocument,"studio picker left unopened explicit-role attachment")
        _=await draft.submit("",to:vm)
        try ok(vm.project.layers.contains(where:{A.tagID($0,A.slot)==layer.id}) && vm.project.assets.isEmpty,"composer pasted native vectors, not bitmap/document replacement")
        let importer=ChatAttachmentImporter.apple
        let stage=try await importer.stage([ChatAttachment(studio:actor,bytes:2048),ChatAttachment(studio:bg,bytes:2048),ChatAttachment(studio:bg,bytes:2048)],project:Project(),time:0,filmSeconds:6,audioDirectory:ProjectStore.audioDirectory)
        try ok(stage.actorIDs.count==1 && stage.backdropCount==2 && stage.backdrops.isEmpty,"separate actor branch and ordered vector backdrop entries")
        var film=Project();film.fps=24;film.duration=6;film.canvasWidth=1920;film.canvasHeight=1080
        film.markers=[.init(time:0,name:"A"),.init(time:2,name:"B"),.init(time:4,name:"A again")]
        let rig=try DirectorStage.install(.branch(stage.actorIDs[0]),name:"演员",index:0,original:stage.project,into:&film)
        try ok(rig.joints.isEmpty && rig.reference==nil,"no fabricated facial/leg rig")
        _=try stage.decorate(&film,assignments:[0,1,0])
        let backgrounds=film.layers.filter{$0.name.hasPrefix("对话背景 ") && $0.parentID==nil}.sorted{$0.order<$1.order}
        try ok(backgrounds.count==2 && backgrounds[0].timelineBlock?.gates.map(\.shown)==[false,true] && film.assets.isEmpty,"A-B-A reuses the same editable vector group")
        let leaves=film.layers.filter{A.tagID($0,A.slot)==layer.id}
        try ok(leaves.count==3 && Set(leaves.map(\.id)).count==3 && leaves.allSatisfy{l in
            guard let m=l.maskLayerID,let mapped=film.layer(m) else{return false};return A.tagID(mapped,A.slot)==matte.id
        },"separate actor/set local IDs and correct hidden-mask remaps through both transfers")
        let dst=leaves.first(where:{A.tagID($0,A.edition)==bg.header.id})!.id,k=film.layerIndex(dst)!
        film.layers[k].anim.x.setKey(time:3,value:14)
        let before=film,motion=film.layers[k].anim
        var corrected=src;corrected.layers[1].art!.shapes[0].fillHex="#386850"
        let revised=try asset(corrected,.background,UUID())
        try revised.retint(from:bg,leaf:dst,in:&film)
        try ok(film.layer(dst)?.art==corrected.layers[1].art && film.layer(dst)?.anim==motion && film.layers.filter{$0.id != dst}==before.layers.filter{$0.id != dst} && original==src,"only one leaf repainted; motion/other instances/original unchanged")
        let restored=try ProjectFile.decode(JSONEncoder().encode(film))
        try ok(restored.layer(dst)?.art==film.layer(dst)?.art && A.tagID(restored.layer(dst)!,A.edition)==revised.header.id,"persistent project preserves slot and latest edition")
        var conflict=before;conflict.layers[k].art!.shapes[0].fillHex="#FFFFFF";let user=conflict
        do {try revised.retint(from:bg,leaf:dst,in:&conflict);throw DirectionFailure("unexpected local edit overwrite")}catch is A.Fault{try ok(conflict==user,"conflict rollback")}
        var crossed=before
        let alien=before.layers.first{l in A.tagID(l,A.slot)==matte.id && l.id != before.layers[k].maskLayerID}!
        crossed.layers[k].maskLayerID=alien.id;let stale=crossed
        do {try revised.retint(from:bg,leaf:dst,in:&crossed);throw DirectionFailure("unexpected cross-instance mask alias")}catch is A.Fault{try ok(crossed==stale,"cross-instance mask refusal")}
        var moved=src;moved.layers[1].art!.shapes[0].commands=Shapes.ellipse(center:box.center,rx:80,ry:60)
        let incompatible=try asset(moved,.background,UUID());var target=before
        do {try incompatible.retint(from:bg,leaf:dst,in:&target);throw DirectionFailure("unexpected topology overwrite")}catch is A.Fault{try ok(target==before,"topology rollback")}
        return n
    }
}
