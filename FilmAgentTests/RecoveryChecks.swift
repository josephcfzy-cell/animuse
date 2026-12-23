import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// Inject only URLSession's HTTP boundary. No live model, credentials, charge
/// or Xiaomi voice. A pending request stays pending until the test cancels it.
private final class RecoveryFixture: URLProtocol {
    enum Reply { case ok, timeout, malformed, pending }
    private static let lock = NSLock()
    private static var replies: [Reply] = []
    private static var seen: [String] = []
    static var calls: [String] { lock.withLock { seen } }
    static func script(_ responses: [Reply]) {
        lock.withLock { replies = responses; seen = [] }
    }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}

    override func startLoading() {
        guard let url = request.url, let client else { fatalError("Unexpected recovery request: no url/client") }
        guard url.absoluteString == "https://example.invalid/recovery/v1/messages" else {
            fatalError("Unexpected recovery request url \(url.absoluteString)") }
        guard request.httpMethod == "POST" else { fatalError("Unexpected recovery method \(String(describing: request.httpMethod))") }
        guard request.value(forHTTPHeaderField:"x-api-key") == "token-test-only" else { fatalError("Unexpected recovery key") }
        // URLSession hands the body to a registered protocol as a stream on
        // this host; read it the way the film fixture does.
        let data: Data
        if let body = request.httpBody { data = body }
        else if let stream = request.httpBodyStream {
            stream.open(); defer { stream.close() }
            var buffer = [UInt8](repeating:0,count:4096), collected = Data()
            while true {
                let n = stream.read(&buffer,maxLength:buffer.count)
                guard n >= 0, collected.count+n <= 512*1024 else { fatalError("recovery request stream invalid or oversized") }
                if n == 0 { break }
                collected.append(contentsOf:buffer.prefix(n))
            }
            data = collected
        } else { fatalError("Unexpected recovery request: no body") }
        guard let payload = try? JSONSerialization.jsonObject(with:data) as? [String:Any] else { fatalError("Unexpected recovery payload") }
        guard let system = payload["system"] as? String, system.hasPrefix(AnimuseTaskManual.cloud) else {
            fatalError("Unexpected recovery system prefix \(String((payload["system"] as? String)?.prefix(80) ?? "nil")) manualPrefix \(AnimuseTaskManual.cloud.prefix(40))") }
        guard system.components(separatedBy: AnimuseTaskManual.heading).count == 2 else { fatalError("Unexpected recovery headings \(system.components(separatedBy: AnimuseTaskManual.heading).count)") }
        guard let messages = payload["messages"] as? [[String:String]] else { fatalError("Unexpected recovery messages") }
        guard let input = messages.first?["content"] else { fatalError("Unexpected recovery input") }
        guard payload["model"] as? String == "glm-5.4" else { fatalError("Unexpected recovery model \(String(describing: payload["model"]))") }
        for secret in ["secret-project","secret-actor","token-test-only",MiMoOfflineProtocol.testKey,MiMoOfflineProtocol.phrase,"林间有一束光。"] {
            precondition(!String(decoding:data,as:UTF8.self).contains(secret), "recovery leaked a private field")
        }
        let phase = system.contains("continuity editor") ? "review"
            : !system.contains("pieces") ? "board"
            : input.hasPrefix("Location: ") ? "scenery"
            : input.hasPrefix("小狐") ? "fox" : "otter"
        if phase == "otter" { precondition(input.hasPrefix("海獭")) }
        let response: Reply = Self.lock.withLock {
            Self.seen.append(phase)
            guard !Self.replies.isEmpty else { fatalError("unapproved retry or extra request: \(Self.seen) reply for \(phase)") }
            return Self.replies.removeFirst()
        }
        switch response {
        case .pending: return
        case .timeout: client.urlProtocol(self,didFailWithError:URLError(.timedOut)); return
        case .ok, .malformed: break
        }
        // Shot 1 is crowded. The agent must recover the already adjusted board.
        let board = """
        {"title":"小河灯","setting":"月夜山谷","artDirection":"统一的测试美术指导：扁平原画与柔和夜色。","cast":[{"name":"小狐","design":"披风和铜铃"},{"name":"海獭","design":"棕色绒毛"}],"shots":[
          {"beat":"遇见","lens":"全景","moves":["前行","静候"],"end":[40,54],"weight":3},
          {"beat":"等候","lens":"主角","moves":["回望","蓄力"],"end":[33,70],"weight":2},
          {"beat":"结伴","lens":"拉远","moves":["前行","前行"],"end":[39,64],"weight":3}]}
        """
        let color = phase == "fox" ? "DA7022" : "622645"
        // The torso reaches up into the head: a finished drawing may not
        // leave a gap at the neck, or the pipeline asks for a repair turn.
        let parts: [[String:Any]] = ["远腿","躯干","头","近腿"].enumerated().map { i, label in
            let y = [0,-100,-280,0][i], x = [0,-57,-70,-40][i]
            let height = label == "躯干" ? 200 : 131
            let paths = (0..<4).map { t in
                "\(color) M \(x+t) \(y) L \(x+110-t) \(y-70) L \(x) \(y-height) Z"
            }
            return ["part":label,"x":x,"y":y-60,"paths":paths]
        }
        var drawing: [String:Any] = ["pieces":parts]
        if system.contains("mouths") {
            drawing["mouths"] = [1,3,5,8].map { radius in
                ["752637 M -30 -350 L -18 \(-350-radius) L -5 -350 L -18 \(-350+radius) Z"]
            }
        }
        let art = String(decoding:try! JSONSerialization.data(withJSONObject:drawing),as:UTF8.self)
        // The pipeline commissions one original scenery per distinct location
        // (dc39da6) between the board and the artwork turns.
        let sceneryJSON: String
        if phase == "scenery", let range = input.range(of:"Location: ") {
            let name = String(input[range.upperBound...].prefix(while:{ !$0.isNewline }))
            sceneryJSON = String(decoding:try! JSONEncoder().encode(StockStory.scenery(name.isEmpty ? "场地" : name)),as:UTF8.self)
        } else { sceneryJSON = art }
        let content = response == .malformed ? "{}"
            : phase == "board" ? board
            : phase == "review" ? "{\"issues\":[]}" : sceneryJSON
        let bytes = try! JSONSerialization.data(withJSONObject:["content":[["type":"text","text":content]]])
        let http = HTTPURLResponse(url:url,statusCode:200,httpVersion:"HTTP/1.1",
                                   headerFields:["Content-Length":String(bytes.count)])!
        client.urlProtocol(self,didReceive:http,cacheStoragePolicy:.notAllowed)
        client.urlProtocol(self,didLoad:bytes)
        client.urlProtocolDidFinishLoading(self)
    }
}

extension FilmAgentTests {
    static func recoveryChecks() async throws {
        let start = checks
        typealias HTTP = RecoveryFixture
        let brief = "生成6秒小狐和海獭的动画"
        let voiced = brief + "，小米主角台词：「" + MiMoOfflineProtocol.phrase + "」"
        func configured() -> AppModel {
            let vm = AppModel()
            vm.plannerKind = .cloud
            vm.cloudProvider = .anthropic
            vm.cloudModel = "glm-5.4"
            vm.cloudBaseURL = "https://example.invalid/recovery"
            return vm
        }
        func run(_ vm:AppModel, _ text:String, _ assets:FilmAgentAssets = .init()) async {
            vm.chatBusy = true
            vm.chatDraft = ""
            await vm.runConversationFilm(.init(brief:text),assets:assets,protocolClass:HTTP.self)
            vm.chatBusy = false
        }
        func expect(_ vm:AppModel,basket:UUID? = nil,actor:Int = 2) throws -> UUID {
            guard let offer = vm.filmDrawingOffer(basketID:basket) else {
                throw DirectionFailure("Expected a continuation after \(vm.notes)")
            }
            // A remaining role may spend its drawing and two repairs.
            check(offer.actor == actor && offer.maximumRequests == (3-actor)*3,
                  "bounded outstanding requests (actor \(offer.actor) max \(offer.maximumRequests)): \(vm.filmAgent.steps)")
            return offer.id
        }

        MiMoOfflineProtocol.reset()
        HTTP.script([.ok,.ok,.ok,.ok,.timeout,.ok])
        let vm = configured(), prior = vm.project
        vm.isPlaying = true
        if let path = ProcessInfo.processInfo.environment["ANIMUSE_FILM_RECOVERY_EXPORT"], !path.isEmpty {
            vm.outputFolder = URL(fileURLWithPath:path,isDirectory:true)
        }
        await run(vm,voiced)
        check(vm.isPlaying && vm.project == prior && vm.commits == 0 && vm.exportTask == nil,"no partial installation")
        check(vm.chatDraft == voiced && vm.filmAgent.failure?.contains("分镜、1 位角色原画、1 套场景") == true,
              "restore brief and state (draft \(vm.chatDraft == voiced) failure \(String(describing: vm.filmAgent.failure)) calls \(HTTP.calls)): \(vm.notes) \(vm.filmAgent.steps)")
        check(vm.filmAgent.status.contains("绘制角色 2/2") && vm.filmAgent.steps.contains { $0.contains("已校正 1 镜") },
              "surface actual stage and corrected count")
        check(vm.filmAgent.voiceReview == nil && MiMoOfflineProtocol.calls == 0,"no implicit speech")
        check(HTTP.calls == ["board","review","scenery","fox","otter"],"transport failure must not auto-retry")
        let ticket = try expect(vm)
        check(vm.filmDrawingOffer(basketID:UUID()) == nil,"added attachment invalidates text resume")
        await vm.continueConversationFilm(UUID(),protocolClass:HTTP.self)
        vm.isRecording = true
        await vm.continueConversationFilm(ticket,protocolClass:HTTP.self)
        vm.isRecording = false
        check(HTTP.calls.count == 5 && vm.chatDraft == voiced,"forged and busy calls blocked")
        let job = Task { await vm.continueConversationFilm(ticket,protocolClass:HTTP.self) }
        for _ in 0..<800 where vm.filmAgent.voiceReview == nil {
            try await Task.sleep(nanoseconds:10_000_000)
        }
        guard let review = vm.filmAgent.voiceReview else { throw DirectionFailure("missing approval \(vm.notes)") }
        check(vm.chatBusy && MiMoOfflineProtocol.calls == 0 && vm.commits == 0 && review.line == MiMoOfflineProtocol.phrase,
              "recovered lips still require fresh Xiaomi consent")
        await vm.continueConversationFilm(ticket,protocolClass:HTTP.self)
        check(HTTP.calls == ["board","review","scenery","fox","otter","otter"] && vm.filmAgent.steps.contains("小狐 · 复用原画"),
              "exactly one unfinished actor, double tap blocked")
        vm.answerFilmVoice(review.id,approved:true)
        await job.value
        check(vm.commits == 1 && !vm.chatBusy && !vm.filmAgent.isRunning && MiMoOfflineProtocol.calls == 1,
              "one separate document, one approved simulated speech request \(vm.notes)")
        check(vm.filmAgent.steps.contains { $0.contains("复用分镜") && $0.contains("已校正 1 镜") },
              "saved repaired board stays repaired")
        check(vm.project.markers?.count == 3 && vm.project.layers.contains { $0.name == "海獭 · 近腿" },
              "second artwork reaches native editor")
        check(vm.project.layers.contains { $0.name == "小狐 · 口型" && $0.kind == .switchLayer && $0.childIDs.count == 4 &&
                   $0.anim.switchIndex.keys.contains { $0.value > 0 } },"recovered speaking artwork keeps mouth keys")
        check(vm.filmDrawingOffer(basketID:nil) == nil && !vm.filmAgent.hasDrawingHold,
              "no drawing retry after installation or export failure")
        await vm.continueConversationFilm(ticket,protocolClass:HTTP.self)
        check(HTTP.calls.count == 6 && MiMoOfflineProtocol.calls == 1,"no replay after completion")
        if vm.outputFolder != nil {
            check(vm.filmAgent.outputURL != nil && vm.filmAgent.failure == nil,"verified reopened film: \(vm.notes)")
        }

        // A temporary loss of an assigned voice must stop *before* any
        // more drawing requests. Newly preferred voices cannot silently
        // recast the saved board on a later explicit resume.
        let dialogue = brief + "，0秒 小狐台词：“听见了”；3秒 海獭台词：“听见了”"
        let held = configured(), original = held.project
        let a = HostVoiceInventory.a, b = HostVoiceInventory.b
        let new = FilmVoiceCasting.Voice(id:"later",name:"丙",language:.mandarin,quality:3)
        HTTP.script([.ok,.ok,.ok,.ok,.timeout,.ok])
        await HostVoiceInventory.available.withValue([b,a]) { await run(held,dialogue) }
        let firstVoice = try expect(held)
        await HostVoiceInventory.available.withValue([b,new]) {
            await held.continueConversationFilm(firstVoice,protocolClass:HTTP.self)
        }
        check(held.filmAgent.failure?.contains("恢复原音色") == true && HTTP.calls == ["board","review","scenery","fox","otter"] &&
              held.commits == 0 && original == held.project,"no paid artwork retry without the original local voice")
        let restored = try expect(held)
        await HostVoiceInventory.available.withValue([a,new,b]) {
            await held.continueConversationFilm(restored,protocolClass:HTTP.self)
        }
        let takes = held.filmAgent.steps.filter { $0.contains("本机语音 · 普通话") }
        check(held.commits == 1 && HTTP.calls == ["board","review","scenery","fox","otter","otter"] &&
              takes.count == 2 && takes[0].hasSuffix(" · 甲") && takes[1].hasSuffix(" · 乙") &&
              MiMoOfflineProtocol.calls == 1, "restore takes in their original voices, no new Xiaomi request: \(held.notes)")
        let dubbed = configured()
        let words = "林间有一束光。"
        let batch = brief + "，用小米 MiMo 配音，0秒 小狐台词：“"+words+"”；2秒 海獭台词：“"+words+"”；4秒 小狐台词：“"+words+"”"
        HTTP.script([.ok,.ok,.ok,.ok,.timeout,.ok])
        MiMoOfflineProtocol.script([.init(text:words,voice:"茉莉"),.init(text:words,voice:"冰糖")])
        await run(dubbed,batch)
        let dubbingHold = try expect(dubbed)
        check(MiMoOfflineProtocol.calls == 0 && dubbed.filmAgent.voiceReview == nil,
              "an interrupted visual job never leaks its unapproved paid dialogue")
        let continuing = Task { await dubbed.continueConversationFilm(dubbingHold,protocolClass:HTTP.self) }
        for _ in 0..<800 where dubbed.filmAgent.voiceReview == nil {
            try await Task.sleep(nanoseconds:10_000_000)
        }
        guard let approval = dubbed.filmAgent.voiceReview else { throw DirectionFailure("No batch approval after recovery \(dubbed.notes)") }
        check(approval.lines.map(\.text) == [words,words,words] && approval.lines.map(\.voice) == ["茉莉","冰糖","茉莉"] &&
              approval.maximumRequests == 2 && MiMoOfflineProtocol.calls == 0 && dubbed.commits == 0,
              "restored drawing keeps the exact jobs but binds fresh one-use batch approval")
        dubbed.answerFilmVoice(approval.id,approved:true)
        await continuing.value
        check(HTTP.calls == ["board","review","scenery","fox","otter","otter"] && MiMoOfflineProtocol.calls == 2 &&
              dubbed.project.audioArrangement?.fileClips.count == 3 && dubbed.commits == 1,
              "only the missing drawing and approved unique speech reach the respective mocked providers")
        // Stale settings, a swapped document, revision, direct uncommitted
        // project edit and draft edit→revert must never reissue a request.
        for scenario in 0..<10 {
            HTTP.script([.ok,.ok,.ok,.timeout])
            let stale = configured()
            if scenario == 8 { stale.cloudModel = ""; stale.detectedModels = ["glm-5.4"] }
            await run(stale,voiced)
            let id = try expect(stale,actor:1)
            switch scenario {
            case 0: stale.cloudAPIKey = "other"; stale.cloudAPIKey = "token-test-only"
            case 1: stale.cloudBaseURL += "/other"
            case 2: stale.cloudProvider = .openAI
            case 3: stale.cloudModel = "other"
            case 4: stale.plannerKind = .builtin
            case 5: stale.documentEpoch = UUID()
            case 6: stale.revision += 1
            case 7: stale.chatDraft += "。"; stale.chatDraft = voiced
            case 8: stale.detectedModels = ["glm-5.5"]
            default: stale.project.name += "!"
            }
            await stale.continueConversationFilm(id,protocolClass:HTTP.self)
            check(stale.filmDrawingOffer(basketID:nil) == nil && HTTP.calls.count == 4 && stale.commits == 0,"stale \(scenario)")
        }

        HTTP.script([.ok,.ok,.ok,.timeout])
        let changedSpeech = configured()
        await run(changedSpeech,voiced)
        let voiceTicket = try expect(changedSpeech,actor:1)
        changedSpeech.miMoConfigurationVersion = UUID()
        await changedSpeech.continueConversationFilm(voiceTicket,protocolClass:HTTP.self)
        check(HTTP.calls.count == 4 && changedSpeech.filmDrawingOffer(basketID:nil) == nil,"voice settings changed")

        // Parent cancellation, stop button and background are separate causes.
        for trigger in 0..<3 {
            HTTP.script([.ok,.ok,.ok,.ok,.pending,.timeout])
            let interrupted = configured()
            let t = Task { await run(interrupted,brief) }
            for _ in 0..<500 where HTTP.calls.count < 5 { try await Task.sleep(nanoseconds:10_000_000) }
            check(HTTP.calls.count == 5,"entered pending HTTP draw")
            if trigger == 0 { t.cancel() }
            else { interrupted.cancelFilmAgent(trigger == 1 ? .stop : .background) }
            await t.value
            check(interrupted.filmAgent.failure?.contains("已停止") == true && !interrupted.chatBusy &&
                  interrupted.commits == 0 && HTTP.calls.count == 5,"cancellation does not auto-resume")
            check(interrupted.filmAgent.failure?.contains("系统后台执行时间已结束") == (trigger == 2),
                  "specific cancellation attribution (trigger \(trigger)): \(String(describing: interrupted.filmAgent.failure)) \(interrupted.notes)")
            let old = try expect(interrupted)
            await interrupted.continueConversationFilm(old,protocolClass:HTTP.self)
            let fresh = try expect(interrupted)
            await interrupted.continueConversationFilm(old,protocolClass:HTTP.self)
            check(fresh != old && HTTP.calls == ["board","review","scenery","fox","otter","otter"],"single-use retry on \(trigger)")
        }

        // The client asks three times and a drawing may be repaired twice.
        HTTP.script([.malformed,.malformed,.malformed])
        let badBoard = configured()
        await run(badBoard,brief)
        check(badBoard.filmDrawingOffer(basketID:nil) == nil && HTTP.calls == ["board","board","board"],"never cache invalid board")

        HTTP.script([.ok,.ok,.ok,.malformed,.malformed,.malformed,.ok,.ok])
        let preview = configured(), previewRaw = "预演：" + voiced
        await run(preview,voiced,.init(previewOnly:true,draft:previewRaw))
        let first = try expect(preview,actor:1)
        check(HTTP.calls == ["board","review","scenery","fox","fox","fox"] && preview.chatDraft == previewRaw,"malformed drawing, preserve preview prefix")
        await preview.continueConversationFilm(first,protocolClass:HTTP.self)
        check(HTTP.calls == ["board","review","scenery","fox","fox","fox","fox","otter"] && preview.filmAgent.failure == nil &&
              preview.commits == 0 && preview.optionsUsed == nil && preview.filmAgent.voiceReview == nil,
              "retry respects preview-only; no render, speech or save")

        // Cleaned-up staged layers must be re-imported, never replay a closure
        // or an expired layer ID. A new basket cannot consume the same offer.
        HTTP.script([.ok,.ok,.ok,.timeout,.ok])
        let linked = configured(), basket = UUID()
        var finishes:[Bool] = []
        func staged(_ id: UUID, _ ticket: UUID?, _ suffix: String) -> FilmAgentAssets {
            let shape = VectorShape(fillHex:"#8ED59A",commands:Shapes.circle(center:Vec2(200,300),r:104))
            let actor = DirectorStage.vector("secret-actor-"+suffix,[shape],4)
            var source = Project(name:"secret-project")
            source.layers = [actor]
            return .init(source:source,actorIDs:[actor.id],finish:{ finishes.append($0) },
                         draft:brief,basketID:id,continuing:ticket)
        }
        await run(linked,brief,staged(basket,nil,"before"))
        let offer = try expect(linked,basket:basket)
        check(finishes == [false] && linked.filmDrawingOffer(basketID:nil) == nil && HTTP.calls == ["board","review","scenery","otter"],
              "release first stage, no text-only resume")
        await run(linked,brief,staged(UUID(),offer,"different"))
        check(finishes == [false,false] && HTTP.calls.count == 4 && linked.commits == 0,"reject changed basket")
        await run(linked,brief,staged(basket,offer,"after"))
        check(finishes == [false,false,true] && linked.commits == 1 && HTTP.calls == ["board","review","scenery","otter","otter"] &&
              linked.project.layers.contains { $0.name.contains("secret-actor-after") } &&
              !linked.project.layers.contains { $0.name.contains("secret-actor-before") },"only new staging adopted")
        MiMoOfflineProtocol.reset()
        print("PASS explicit drawing continuation: \(checks-start) checks · mocked Anthropic & MiMo, refreshed tokens, partial cast, real editable scene")
    }
}
