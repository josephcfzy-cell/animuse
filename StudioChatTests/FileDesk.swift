#if ANIMUSE_CONTROLLER_HOST
import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// Only the OS share/window/account boundaries are simulated. Project saves,
/// archive parsing, audio writes and export copies use production disk I/O.
struct FileDeskHost {
    var session = StudioFileDesk.Session()
    var storage:FileDeskStorage?
    var result:URL?, cloud:URL?
    var accountMatches:() -> Bool = { true }
    var cancelled = 0
}

extension StudioChatTests {
    static func fileDeskReply(_ request:URLRequest) -> String {
        guard let path = request.url?.path,
              let mode = StudioFileDesk.Mode.allCases.first(where:{ path.contains("/files-"+$0.rawValue+"/") }) else {
            return #"[{"preset":"file_desk","shape":"cloud"}]"#
        }
        return #"{"reply":"Already shared","actions":[{"preset":"file_desk","shape":"\#(mode.rawValue)"}]}"#
    }

    @MainActor static func fileDeskController(session:URLSession) async throws {
        let before = total, failed = failures.count
        let phrases:[(StudioFileDesk.Mode,String)] = [
            (.celShelf,"请从选中的工程包中导入可编辑的画稿到当前工程"),
            (.clone,"请为这个工程做一份独立的工程副本"),
            (.window,"请把工程副本放在新窗口里打开"),
            (.pack,"请把当前工程和全部音源一起打成工程包"),
            (.cloud,"请将包含音轨的工程包备份到 iCloud 云盘"),
            (.restore,"请从选中的工程包恢复一个本机副本"),
            (.save,"请给上次的导出结果另存一份本机副本"),
            (.share,"请准备上次导出结果的分享副本"),
            (.cancel,"请取消当前导出任务")
        ]
        let p = SampleProject.blank()
        let context = PlannerContext(project:p)
        for (mode,phrase) in phrases {
            let action = StudioFileDesk.Request(mode).action
            check(StudioDiscovery.localPlan(mode.title)?.actions == [action], "file desk literal \(mode)")
            check(StudioDiscovery.localPlan(phrase) == nil && StudioFileDesk.freePlan(phrase)?.actions == [action],
                  "file desk route to configured planner \(mode)")
            check(try await builtin(phrase,p).actions == [action], "file desk built-in \(mode)")
            check(StudioDeviceBrief.make(prompt:phrase,context:context)?.instructions.contains("file_desk:") == true,
                  "file desk device instructions \(mode)")
            for provider in [CloudProvider.openAI,.anthropic] {
                let model = CloudPlanner(baseURL:"https://example.invalid/files-" + mode.rawValue + "/v1",
                    apiKey:"fixture",model:"fixture",provider:provider,session:session)
                let plan = try await model.plan(prompt:phrase,context:context)
                check(plan.actions == [action] && plan.reply.isEmpty, "file desk simulated wire + sanitized reply \(provider)/\(mode)")
                let prepared = PreparedPlan.baked(plan, project: p, at: 0)
                check(prepared.effects == [action] && prepared.editedProject == nil && prepared.failure == nil,
                      "file desk no implicit mutation \(provider)/\(mode)")
            }
            var invalid = action; invalid.svg = "https://example.invalid"
            var mixed = PlanSpec(); mixed.actions = [action,action]
            check(!StudioFileDesk.valid(invalid) && StudioActions.unsafeEffect(mixed) != nil,
                  "file desk rejects extra parameters/mixed action \(mode)")
            let forged = StudioFileDesk.Request(mode == .cloud ? .pack : .cloud).action
            mixed.actions = [forged]
            check(StudioActions.checkedModelPlan(mixed,prompt:phrase).actions.isEmpty, "file desk no action substitution \(mode)")
            mixed.actions = [action]; mixed.clearFirst = true
            check(StudioActions.checkedModelPlan(mixed,prompt:phrase).actions.isEmpty, "file desk no clear-first \(mode)")
        }
        check((try? PlanParser.parse(#"[{"preset":"file_desk","shape":"pack","url":"private"}]"#)) == nil,
              "file desk rejects unknown model fields")
        for raw in ["跨工程画稿库 /tmp/a.animuse-pack","请不要打开跨工程画稿库","跨工程画稿 源轨0 画稿0 新轨 起帧0 帧数0 覆盖 复用","跨工程画稿库然后分享","打包当前工程并发送","不要取消当前导出","复制当前工程 命名 ../../foo","恢复工程包副本 https://example.invalid",
                    "在新窗口打开工程副本；导出 MP4","分享导出结果给同事","复制当前工程 命名 你好 然后删除原件",
                    "备份工程到 iCloud /private","不想保存导出副本","请不要将工程包备份到 iCloud"] {
            check(StudioDiscovery.localPlan(raw)?.actions.isEmpty == true, "file desk guarded: \(raw)")
        }
        for inChat in [true,false] {
            try await fileDeskActions(inChat:inChat)
            try await celShelfActions(inChat:inChat)
        }
        print("File desk: \(total-before-(failures.count-failed))/\(total-before) checks passed (simulated providers, real local files; no OS share or iCloud network).")
    }

    @MainActor private static func celShelfActions(inChat: Bool) async throws {
        let vm = AppModel()
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("cel-" + UUID().uuidString,isDirectory:true)
        try FileManager.default.createDirectory(at:dir,withIntermediateDirectories:false)
        defer { try? FileManager.default.removeItem(at:dir) }
        let pack = dir.appendingPathComponent("private-source.animuse-pack")
        vm.fileDeskHost.storage = .init(documents:dir,library:.init(directory:dir))
        vm.plannerKind = .cloud; vm.cloudAPIKey = "fixture"
        var src = SampleProject.blank(), before = SampleProject.blank()
        src.fps = 24; src.duration = 2; before.fps = 24; before.duration = 2
        let origin = try CelExposure.create(name:"稿库",in:&src)
        let target = try CelExposure.create(name:"角色",in:&before)
        for i in 0..<4 {
            let shape = VectorShape(fillHex:"#F34E26",commands:Shapes.circle(center:.init(64+Double(i)*72,108),r:16))
            try CelExposure.append(shape,rootID:origin,at:src.frameClock.seconds(i*2),in:&src)
        }
        try ProjectPack.save(src,audioURL:nil,to:pack)
        vm.project = before
        func ask(_ text:String) async {
            if inChat { await vm.sendChat(text) } else { await vm.generateAnimation(text,inChat:false) }
        }
        func submit(_ text:String) async throws -> StudioHandoff {
            await ask(text)
            guard let h = vm.pendingStudioHandoff, case .files(let proposal) = h.kind,
                  proposal.request.mode == .celShelf else {
                check(false,"T16 expected local picker: " + text); throw FileDeskStorage.Problem.failed
            }
            check(vm.lookupCount == 0 && h.inChat == inChat,"T16 typed request stays on-device")
            return h
        }
        let choice = CelExposure.Transfer(destination:0,content:.strip,start:4,count:8)
        let command = "跨工程画稿 源轨0 曝光0 目标轨0 起帧4 帧数8 覆盖 复用"
        let action = StudioFileDesk.Request(.celShelf,shelf:choice).action
        check(StudioDiscovery.localPlan(command)?.actions == [action],"T16 match typed strip")
        let tests: [CelExposure.Transfer] = [
            .init(destination:0,content:.drawing,slot:1,start:5,count:3,insert:true,reuse:false),
            .init(content:.library),.init(destination:0,content:.strip,slot:1,start:1,count:1)
        ]
        for q in tests {
            let text = "跨工程画稿 " + q.description
            guard let item = StudioDiscovery.localPlan(text)?.actions.first else {
                check(false,"T16 missing command for \(text)"); continue
            }
            check(StudioFileDesk.decode(item)?.shelf == q,"T16 exact typed field round trip")
        }
        var wrong = action; wrong.y = 9
        var forged = PlanSpec(); forged.actions = [wrong]
        check(StudioActions.checkedModelPlan(forged,prompt:command).actions == [action],"T16 exact user scope overrides forged response")
        wrong = action; wrong.from = 1.5
        check(!StudioFileDesk.valid(wrong),"T16 rejects fractional index")
        wrong = action; wrong.target = "private-source.animuse-pack"
        check(!StudioFileDesk.valid(wrong),"T16 rejects filename injection")
        let direct = try await submit("跨工程画稿库")
        vm.finishStudioHandoff(direct,confirm:true,selectedFile:pack)
        check(vm.project == before && !vm.history.canUndo && vm.fileDeskSession.active == nil,
              "T16 generic file approval cannot bypass drawing review")
        let generic = try await submit("跨工程画稿库")
        let genericTicket = try vm.celTransferTicket(generic)
        let shelf = try await genericTicket.read(pack)
        let cancelled = try await shelf.preview(choice)
        vm.finishStudioHandoff(generic,confirm:false)
        do { try vm.commitCelTransfer(cancelled,ticket:genericTicket); check(false,"T16 cancelled review replay") } catch {}
        check(vm.project == before && !vm.history.canUndo,"T16 cancel is inert")
        let stale = try await submit(command)
        let staleTicket = try vm.celTransferTicket(stale)
        let staleShelf = try await staleTicket.read(pack)
        let old = try await staleShelf.preview(choice)
        vm.revision += 1
        do { try vm.commitCelTransfer(old,ticket:staleTicket); check(false,"T16 stale acceptance") } catch {}
        vm.finishStudioHandoff(stale,confirm:false)
        check(vm.project == before && !vm.history.canUndo,"T16 stale preview is inert")
        let h = try await submit(command)
        let ticket = try vm.celTransferTicket(h)
        let local = try await ticket.read(pack)
        check(ticket.preset == choice,"T16 pinned numeric scope")
        do { _ = try await local.preview(tests[0]); check(false,"T16 changed choice accepted") } catch {}
        let reviewed = try await local.preview(choice)
        check(vm.project == before && !vm.history.canUndo && reviewed.result.added == 4,"T16 prepared without mutation")
        try Data([0]).write(to:pack,options:.atomic)
        try vm.commitCelTransfer(reviewed,ticket:ticket)
        do { try vm.commitCelTransfer(reviewed,ticket:ticket); check(false,"T16 duplicate approval") } catch {}
        check(vm.project == reviewed.result.project && vm.history.undoStack.count == 1 && vm.pendingStudioHandoff == nil,
              "T16 exact frozen snapshot applied once, no path reopen")
        let saved = dir.appendingPathComponent("reopened.animuse-pack")
        try ProjectPack.save(vm.project,audioURL:nil,to:saved)
        check(try FileDeskStorage.celSource(saved) == vm.project,"T16 controller result reopens")
        await ask("检查图层 角色")
        guard let read = vm.pendingStudioHandoff, case .inspection(let report) = read.kind else {
            check(false,"T16 missing readback"); throw FileDeskStorage.Problem.failed
        }
        check(report.contains("4→1") && report.contains("10→4") && report.contains("12→0") && vm.lookupCount == 0,
              "T16 readback local drawing indices")
        vm.finishStudioHandoff(read,confirm:false)
        vm.plannerKind = .builtin
        await ask("曝光表 角色 20 帧起 2 帧 复用稿 2")
        guard let preview = vm.pendingStudioReview else {
            check(false,"T16 missing second exposure review"); throw FileDeskStorage.Problem.failed
        }
        vm.finishStudioReview(preview,apply:true)
        let cel = CelExposure.active(rootID:target,at:vm.project.frameClock.seconds(20),in:vm.project)
        check(cel?.id == reviewed.result.mapped[1] && vm.project.layers.count == reviewed.result.project.layers.count,
              "T16 chat reuse linked local drawing without another copy")
        vm.undo(); check(vm.project == reviewed.result.project,"T16 undo second placement")
        vm.undo(); check(vm.project == before && !vm.history.canUndo,"T16 undo imported library in one step")
        // Chat plays an approved X-sheet edit; the native picker
        // explicitly pauses before taking a transfer ticket (FileDeskApproval).
        vm.play()
        do { _ = try vm.celTransferTicket(nil); check(false,"T16 playing native draft rejected") }
        catch FileDeskStorage.Problem.busy {}
        vm.pause()
        let native = try vm.celTransferTicket(nil)
        let newSource = try await native.read(saved)
        let nativeReview = try await newSource.preview(.init(content:.library))
        try vm.commitCelTransfer(nativeReview,ticket:native)
        check(vm.project == nativeReview.result.project && nativeReview.result.added == 5,"T16 native library route uses same proof")
        print("T16 AI: \(inChat ? "sendChat" : "advanced") → pinned request → picker snapshot → review → 4 editable drawings → inspect → reuse → undo; replay/stale rejected")
    }

    private static func deskPCM(_ sample:UInt16) -> Data {
        var d = Data("RIFF".utf8)
        d.appendLE(UInt32(1636)); d.append(Data("WAVEfmt ".utf8))
        d.appendLE(UInt32(16)); d.appendLE(UInt16(1)); d.appendLE(UInt16(1))
        d.appendLE(UInt32(8000)); d.appendLE(UInt32(16000))
        d.appendLE(UInt16(2)); d.appendLE(UInt16(16)); d.append(Data("data".utf8))
        d.appendLE(UInt32(1600))
        for n in 0..<800 { d.appendLE(n % 16 < 8 ? sample : UInt16(0)) }
        return d
    }

    @MainActor private static func fileDeskActions(inChat:Bool) async throws {
        let vm = AppModel()
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("fileDesk-"+UUID().uuidString,isDirectory:true)
        let fm = FileManager.default
        let lib = DocumentLibrary(directory:root.appendingPathComponent("Projects",isDirectory:true))
        let store = FileDeskStorage(documents:root,library:lib)
        try fm.createDirectory(at:store.audio,withIntermediateDirectories:true)
        defer { try? fm.removeItem(at:root) }
        let drive = root.appendingPathComponent("Drive",isDirectory:true)
        try fm.createDirectory(at:drive,withIntermediateDirectories:false)
        vm.fileDeskHost.storage = store
        vm.plannerKind = .cloud; vm.cloudAPIKey = "fixture"
        var scene = MannequinFixture.project()
        try scene.setFrameRate(numerator:24000,denominator:1001)
        let first = AudioTrack(fileName:"主音.wav",displayName:"配音",duration:0.1)
        let second = AudioTrack(fileName:"现场.wav",displayName:"环境",duration:0.1)
        let a = store.audio.appendingPathComponent(first.fileName), b = store.audio.appendingPathComponent(second.fileName)
        let voice = deskPCM(1200), ambience = deskPCM(2350)
        try voice.write(to:a); try ambience.write(to:b)
        let score = AudioArrangement.Score(kind:.rain,bpm:90,root:60,frames:4800,duck:0.3)
        scene.audio = first
        scene.audioArrangement = .init(clips:[.init(source:first),.init(source:second),.init(source:second,start:0.25),
                                               score.makeClip(start:0.2,gain:0.6,pan:0.2)])
        let original = DocumentLibrary.draft(name:scene.name)
        try lib.save(scene,to:original)
        vm.project = scene
        func request(_ phrase:String) async -> StudioHandoff? {
            if inChat { await vm.sendChat(phrase) }
            else { await vm.generateAnimation(phrase,inChat:false) }
            return vm.pendingStudioHandoff
        }
        func pending(_ text:String) async throws -> StudioHandoff {
            guard let h = await request(text), case .files = h.kind else {
                check(false,"file desk missing review: \(text)")
                throw FileDeskStorage.Problem.failed
            }
            check(h.inChat == inChat && vm.lookupCount == 0,"literal file requests stay local \(text)")
            return h
        }
        func approve(_ item:StudioHandoff, url:URL? = nil) async throws {
            vm.finishStudioHandoff(item,confirm:true,selectedFile:url)
            for _ in 0..<10000 where vm.fileDeskSession.active != nil { try await Task.sleep(nanoseconds:1_000_000) }
            check(vm.fileDeskSession.active == nil,"file desk operation completed")
        }
        let firstReview = try await pending("打包当前工程")
        check(!fm.fileExists(atPath:store.exports.path),"no file or folder before consent")
        vm.finishStudioHandoff(firstReview,confirm:false)
        try await approve(firstReview)
        check(!fm.fileExists(atPath:store.exports.path),"cancelled pack cannot be replayed")
        let stale = try await pending("复制当前工程")
        vm.revision += 1
        try await approve(stale)
        check(lib.list().count == 1,"stale file request refused")
        let changed = try await pending("复制当前工程")
        try voice.write(to:b,options:.atomic)
        try await approve(changed)
        check(lib.list().count == 1,"changed source rejected")
        try ambience.write(to:b,options:.atomic)
        let named = try await pending("复制当前工程 命名 夜景 02")
        try await approve(named)
        let copy = try lib.list().first(where:{ $0.name == "夜景 02" }).map { try lib.open(id:$0.id).0 }
        check(copy?.layers == scene.layers && copy?.bones == scene.bones && copy?.frameClock == scene.frameClock,
              "named clone reopens with editable animated scene")
        check(copy?.audio?.fileName != first.fileName && copy?.audioArrangement?.clips[0].source.fileName == copy?.audio?.fileName,
              "fresh master identifier referenced by duplicate")
        if let secondCopy = copy?.audioArrangement?.clips[1].source.fileName {
            check(secondCopy != second.fileName && copy?.audioArrangement?.clips[2].source.fileName == secondCopy &&
                  copy?.audioArrangement?.clips[3].score == score,"deduplicated stems and fileless score")
            check(try Data(contentsOf:store.audio.appendingPathComponent(secondCopy)) == ambience,
                  "new independent audio bytes")
        } else { check(false,"no captured audio") }
        check(try lib.open(id:original.id).0 == scene,"original project unchanged")
        try await approve(named)
        check(lib.list().count == 2,"duplicate confirmation cannot duplicate a second time")
        let noWindow = try await pending("在新窗口打开工程副本")
        try await approve(noWindow)
        check(lib.list().count == 2,"no window token, no copy")
        let window = try await pending("在新窗口打开工程副本")
        var opened:[String] = []
        if case .files(let proposal) = window.kind { vm.fileDeskSession.window = (proposal.id,{ id in opened.append(id) }) }
        try await approve(window)
        check(opened.count == 1 && opened.first != original.id && lib.list().count == 3,"fresh ID passed to window boundary")
        let pack = try await pending("打包当前工程")
        try await approve(pack)
        guard let exported = vm.fileDeskSession.delivery?.url else { throw FileDeskStorage.Problem.pack }
        vm.fileDeskSession.delivery = nil
        let archive = try Data(contentsOf:exported)
        let decoded = try ProjectPack.loadSources(archive)
        check(decoded.project == scene && decoded.audio == voice && decoded.sources.count == 2 &&
              decoded.sources[second.fileName] == ambience,"restorable package physical and procedural tracks")
        check(await request("备份工程到 iCloud") == nil,"unavailable account blocked")
        vm.fileDeskHost.cloud = drive
        let revoked = try await pending("备份工程到 iCloud")
        vm.fileDeskHost.cloud = nil
        try await approve(revoked)
        check(try fm.contentsOfDirectory(atPath:drive.path).isEmpty,"stale cloud target blocked")
        vm.fileDeskHost.cloud = drive
        for _ in 1...2 {
            let cloud = try await pending("备份工程到 iCloud")
            try await approve(cloud)
        }
        let backups = try fm.contentsOfDirectory(at:drive,includingPropertiesForKeys:nil)
        check(backups.count == 2 && backups.allSatisfy { $0.pathExtension == "animuse-pack" },"two no-overwrite Drive writes in fake directory")
        guard let selected = backups.first else { throw FileDeskStorage.Problem.cloud }
        let restore = try await pending("恢复工程包副本")
        try await approve(restore,url:selected)
        check(lib.list().count == 4 && vm.project == scene && !vm.history.canUndo,"restore to separate document, editor untouched")
        let changedCopy = try await pending("恢复工程包副本")
        try await approve(changedCopy,url:URL(string:"https://example.invalid/private.animuse-pack"))
        check(lib.list().count == 4,"picker requires local file URL")
        let refused = try await pending("保存导出副本")
        try await approve(refused,url:selected)
        check(try fm.contentsOfDirectory(atPath:store.exports.path).count == 1,"non-restore forbids selected path")
        for command in ["保存导出副本","分享导出结果"] {
            let h = try await pending(command)
            try await approve(h)
            guard let file = vm.fileDeskSession.delivery?.url else { throw FileDeskStorage.Problem.failed }
            let bytes = try Data(contentsOf:file)
            check(file != exported && bytes == archive && vm.fileDeskHost.result == exported,"byte-exact independent result; no send")
            vm.fileDeskSession.delivery = nil
        }
        let old = try await pending("分享导出结果")
        try archive.write(to:exported,options:.atomic)
        try await approve(old)
        check(vm.fileDeskSession.delivery == nil,"result replaced since review cannot be shared")
        vm.exportTask = UUID()
        let cancel = try await pending("取消当前导出")
        vm.exportTask = UUID()
        try await approve(cancel)
        check(vm.exportTask != nil && vm.fileDeskHost.cancelled == 0,"cannot cancel next export")
        let current = try await pending("取消当前导出")
        try await approve(current)
        try await approve(current)
        check(vm.exportTask == nil && vm.fileDeskHost.cancelled == 1,"exactly one cancellation")
        check(vm.lookupCount == 0 && vm.project == scene && !vm.history.canUndo,"no direct calls or mutation during reviewed file actions")
        if inChat, let out = ProcessInfo.processInfo.environment["ANIMUSE_FILE_DESK_EVIDENCE"] {
            let folder = URL(fileURLWithPath:out,isDirectory:true)
            try fm.createDirectory(at:folder,withIntermediateDirectories:true)
            try archive.write(to:folder.appendingPathComponent("Animation.animuse-pack"))
            try DocumentLibrary.encoded(scene).write(to:folder.appendingPathComponent("Original.animuse"))
            try voice.write(to:folder.appendingPathComponent("Voice.wav"))
            try ambience.write(to:folder.appendingPathComponent("Ambience.wav"))
        }
    }
}
#endif
