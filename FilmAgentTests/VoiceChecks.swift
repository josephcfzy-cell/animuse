import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

#if !MIMO_WIRE_TESTS
#error("Voice tests must use the offline MiMo transport.")
#endif

/// Real app request, response decoder and resampler; only HTTP is replaced.
/// These three gated sine tones are not a sample of Xiaomi's voice.
final class MiMoOfflineProtocol: URLProtocol {
    enum Mode { case allow, deny, tooLong, pending, truncated, filtered, unavailable }
    struct Expected {
        let text: String
        let voice: String
        var hz: Double = 440
        var mode: Mode = .allow
    }
    static let testKey = "sk-" + UUID().uuidString
    static let phrase = "小灯，跟我来！"
    private static let lock = NSLock()
    private static var mode = Mode.allow
    private static var count = 0
    private static var sequence: [Expected]?
    static var calls: Int { lock.withLock { count } }
    static func reset(_ next: Mode = .allow) { lock.withLock { count = 0; mode = next; sequence = nil } }
    static func script(_ rows:[Expected]) { lock.withLock { count = 0; sequence = rows } }

    override class func canInit(with request:URLRequest) -> Bool { true }
    override class func canonicalRequest(for request:URLRequest) -> URLRequest { request }
    override func stopLoading() {}

    private func body() -> Data {
        if let data = request.httpBody { return data }
        guard let stream = request.httpBodyStream else { fatalError("missing body") }
        stream.open(); defer { stream.close() }
        var data = Data(), block = [UInt8](repeating:0,count:1024)
        while data.count < 8192 {
            let n = stream.read(&block,maxLength:block.count)
            if n == 0 { return data }
            precondition(n > 0)
            data.append(contentsOf:block.prefix(n))
        }
        fatalError("oversized payload")
    }

    override func startLoading() {
        let bytes = body()
        precondition(request.url?.absoluteString == "https://api.xiaomimimo.com/v1/chat/completions")
        precondition(request.httpMethod == "POST" && request.value(forHTTPHeaderField:"api-key") == Self.testKey)
        precondition(request.value(forHTTPHeaderField:"Authorization") == nil)
        let payload = try! JSONSerialization.jsonObject(with:bytes) as! [String:Any]
        precondition(Set(payload.keys) == ["model","messages","audio","stream"])
        precondition(payload["model"] as? String == "mimo-v2.5-tts" && payload["stream"] as? Bool == false)
        let row = Self.lock.withLock {
            defer { Self.count += 1 }
            if let plan = Self.sequence {
                precondition(plan.indices.contains(Self.count),"extra Xiaomi request")
                return plan[Self.count]
            }
            return Expected(text:Self.phrase,voice:"茉莉",mode:Self.mode)
        }
        guard payload["audio"] as? [String:String] == ["voice":row.voice,"format":"wav"] else {
            fatalError("unexpected MiMo audio \(String(data: try! JSONSerialization.data(withJSONObject: payload["audio"] ?? [:]), encoding: .utf8) ?? "?") expected voice \(row.voice) call \(Self.calls)")
        }
        let messages = payload["messages"] as? [[String:String]]
        guard messages?.count == 1, Set(messages![0].keys) == ["role","content"],
              messages![0]["role"] == "assistant",
              Data((messages![0]["content"] ?? "").utf8) == Data(row.text.utf8) else {
            fatalError("unexpected MiMo messages \(String(describing: messages)) expected \(row.text) call \(Self.calls)")
        }
        let mode = row.mode
        if mode == .pending { return }
        let data: Data
        if mode == .deny || mode == .unavailable {
            data = Data(("do-not-leak " + Self.testKey).utf8)
        } else {
            let n = mode == .tooLong ? 24_000 * 7 : 24_000
            var samples = [Float](repeating:0,count:n)
            for i in samples.indices {
                let amp: Double
                switch i {
                case 0..<4_000: amp = 0.14
                case 8_000..<12_000: amp = 0.35
                case 16_000..<20_000: amp = 0.7
                default: amp = 0
                }
                samples[i] = Float(amp * sin(2 * .pi * row.hz * Double(i) / 24_000))
            }
            let wav = try! VoiceSamples.encodeWAV(samples,sampleRate:24_000,channels:1)
            let finish = mode == .truncated ? "length" : mode == .filtered ? "content_filter" : "stop"
            let choice:[String:Any] = ["finish_reason":finish,"message":["audio":["data":wav.base64EncodedString()]]]
            data = try! JSONSerialization.data(withJSONObject:["choices":[choice]])
        }
        let response = HTTPURLResponse(url:request.url!,statusCode:mode == .deny ? 401 : mode == .unavailable ? 503 : 200,
                                       httpVersion:"HTTP/1.1",headerFields:["Content-Length":String(data.count)])!
        client?.urlProtocol(self,didReceive:response,cacheStoragePolicy:.notAllowed)
        client?.urlProtocol(self,didLoad:data)
        client?.urlProtocolDidFinishLoading(self)
    }
}

extension FilmAgentTests {
    private static func launch(_ vm:AppModel, _ prompt:String, assets:FilmAgentAssets = .init()) async throws
        -> (Task<Void,Never>,FilmVoiceReview) {
        check(DirectorRequest.routes(prompt),"MiMo prompt routes via conversation")
        // Offline installs were removed upstream (5c10e5e): the storyboard now
        // comes from the intercepted provider, then speech stays on-device.
        vm.plannerKind = .cloud
        // A caller that routed its own fixture host (reverse shot) keeps it.
        if vm.cloudBaseURL == "https://example.invalid/v1" { vm.cloudBaseURL = "https://example.invalid/board-fixture/v1" }
        let plan = try FilmAgentStory.VoicePlan.parse(prompt)
        // The caller may have scripted the speech rows; only the storyboard
        // fixture is reset here. A story about 小狐 and 海獭 gets the default
        // fixture board, which already casts them; any other named cast gets
        // a scripted board.
        let named = FilmAgentStory.cast(plan.story)
        var boards: [DirectorBoard] = []
        if !named.isEmpty && !plan.story.contains("海獭") {
            boards = [try StockStory.script(StockStory.directedStory(plan), actorIDs: [], hasBackdrop: false).board]
        }
        FilmFixture.reset(boards: boards)
        let previousNotes = vm.notes.count
        let task = Task { await vm.runConversationFilm(.init(brief:prompt),assets:assets,protocolClass:FilmFixture.self) }
        for _ in 0..<1200 {
            if let review = vm.filmAgent.voiceReview {
                check(vm.filmAgent.isRunning && vm.commits == 0 && MiMoOfflineProtocol.calls == 0,
                      "no speech charge, installation or export before approval")
                return (task,review)
            }
            if vm.notes.count > previousNotes && vm.filmAgent.failure != nil { break }
            try await Task.sleep(nanoseconds:10_000_000)
        }
        task.cancel()
        throw DirectionFailure("no review after \(checks) checks for \(plan.story): \(vm.notes)")
    }

    static func voiceChecks() async throws {
        try await miMoDialogueChecks()
        try await miMoDubbingRecoveryChecks()
        typealias Plan = FilmAgentStory.VoicePlan
        typealias HTTP = MiMoOfflineProtocol
        let film = "做一段 6 秒动画，小狐狸在森林里散步"
        let prompt = film + "，用小米 MiMo 配音，主角台词：「" + HTTP.phrase + "」"
        let reading = film + "，小米旁白：“" + HTTP.phrase + "”"
        let parsed = try Plan.parse(prompt)
        check(parsed.story == film && parsed.line == HTTP.phrase && parsed.miMo && parsed.lead,"one explicit lead line")
        for cue in ["小米配音：『一路有光』","MiMo narration: \"一路有光\"","小米 TTS：“一路有光”","旁白：「一路有光」，使用小米配音"] {
            let p = try Plan.parse(film + "，" + cue)
            check(p.story == film && p.miMo && !p.lead && p.line == "一路有光","consent selector \(cue) => \(p)")
        }
        for bad in ["小米旁白：一路有光","小米旁白：「一路有光","小米配音","小米配音：「」","用 MiMo 说“光”","不要配音：「光」",
                    "小米配音：「甲」，台词：「乙」","不要用小米旁白：「走」","小米旁白：「甲\u{202E}乙」",
                    "静音，小米配音：「走」","小米配音：「" + String(repeating:"光",count:111) + "」"] {
            check((try? Plan.parse(film + "，" + bad)) == nil,"fail closed: \(bad.prefix(25))")
        }
        let localText = "做小兔动画，旁白：「MiMo 和小猫说 30 秒静音」"
        let localPlan = try Plan.parse(localText)
        check(!localPlan.miMo && localPlan.story == "做小兔动画" &&
              FilmAgentStory.length(.init(brief:localText)) == 12,"speech not treated as instructions")
        HTTP.reset(); FilmFixture.reset()
        for suffix in ["","，不要上传","，offline","，仅本地","，保持离线"] {
            let vm = AppModel()
            vm.plannerKind = .cloud
            await vm.runConversationFilm(.init(brief:prompt + suffix,localOnly:suffix.isEmpty),protocolClass:FilmFixture.self)
            check(vm.commits == 0 && vm.filmAgent.failure != nil && vm.filmAgent.voiceReview == nil &&
                  HTTP.calls == 0 && FilmFixture.calls.isEmpty,
                  "offline rejects both transports and preserves the retry opt-out: \(suffix)")
        }
        let missing = AppModel()
        missing.miMoAPIKey = ""; missing.plannerKind = .cloud
        await missing.runConversationFilm(.init(brief:prompt),protocolClass:FilmFixture.self)
        check(missing.commits == 0 && missing.filmAgent.failure?.contains("密钥") == true &&
              FilmFixture.calls.isEmpty && HTTP.calls == 0,"no spend without speech credentials")
        let preview = AppModel()
        preview.plannerKind = .cloud
        preview.cloudBaseURL = "https://example.invalid/board-fixture/v1"
        FilmFixture.reset(boards:[try StockStory.script(film,actorIDs:[],hasBackdrop:false).board])
        MiMoOfflineProtocol.reset()
        await preview.runConversationFilm(.init(brief:prompt),assets:.init(previewOnly:true),protocolClass:FilmFixture.self)
        check(preview.previews.count >= 8 && preview.commits == 0 && preview.filmAgent.failure == nil &&
              HTTP.calls == 0 && preview.filmAgent.voiceReview == nil,"visual preview never synthesizes speech")

        let cancel = AppModel(), original = cancel.project
        let (declined,question) = try await launch(cancel,prompt)
        check(question.line == HTTP.phrase && question.voice == "茉莉" && question.lead,"approval matches exact text / voice / speaker")
        cancel.answerFilmVoice(UUID(),approved:true)
        check(cancel.filmAgent.voiceReview?.id == question.id,"unrelated approval ignored")
        cancel.answerFilmVoice(question.id,approved:false)
        cancel.answerFilmVoice(question.id,approved:true)
        await declined.value
        check(HTTP.calls == 0 && cancel.project == original && cancel.chatDraft == prompt && !cancel.filmAgent.isRunning,
              "declining never bills, replays or changes the project")
        let (aborted,newQuestion) = try await launch(cancel,prompt)
        cancel.answerFilmVoice(question.id,approved:true)
        check(cancel.filmAgent.voiceReview?.id == newQuestion.id,"stale authorizations never cross jobs")
        aborted.cancel()
        await aborted.value
        check(cancel.filmAgent.voiceReview == nil && cancel.filmAgentTask == nil && HTTP.calls == 0,"cancel releases pending review")
        for n in 0..<4 {
            let vm = AppModel()
            let (job,review) = try await launch(vm,reading)
            switch n {
            case 0: vm.miMoConfigurationVersion = UUID()
            case 1: vm.miMoVoice = "Milo"
            case 2: vm.revision += 1
            default: vm.miMoAPIKey = ""
            }
            vm.answerFilmVoice(review.id,approved:true)
            await job.value
            check(HTTP.calls == 0 && vm.commits == 0 && vm.filmAgent.failure != nil,"stale preflight \(n)")
        }

        let folder = ProjectStore.audioDirectory
        func files() throws -> Set<String> { Set(try FileManager.default.contentsOfDirectory(atPath:folder.path)) }
        let before = try files()
        for (mode,why) in [(HTTP.Mode.deny,"鉴权"),(.tooLong,"超过片长"),(.pending,"已停止"),(.allow,"保存失败")] {
            HTTP.reset(mode)
            let vm = AppModel()
            vm.failureAtSave = true
            let (job,review) = try await launch(vm,reading)
            vm.answerFilmVoice(review.id,approved:true)
            if mode == .pending {
                for _ in 0..<1000 where HTTP.calls == 0 { try await Task.sleep(nanoseconds:5_000_000) }
                vm.cancelFilmAgent()
            }
            await job.value
            let message = vm.notes.joined(), after = try files()
            check(HTTP.calls == 1 && message.contains(why) && message.contains("可能计费") &&
                  !message.contains(HTTP.testKey) && !message.contains("do-not-leak"),"sanitized, no fallback/retry \(message)")
            check(before == after && vm.commits == 0 && vm.optionsUsed == nil && vm.filmAgent.voiceReview == nil,
                  "no scratch files after rejection or cancellation")
        }

        HTTP.reset()
        let spoken = AppModel()
        if let path = ProcessInfo.processInfo.environment["ANIMUSE_FILM_VOICE_EXPORT"], !path.isEmpty {
            spoken.outputFolder = URL(fileURLWithPath:path,isDirectory:true)
        }
        let (job,review) = try await launch(spoken,prompt)
        spoken.answerFilmVoice(review.id,approved:true)
        spoken.answerFilmVoice(review.id,approved:true)
        await job.value
        let p = spoken.project
        check(HTTP.calls == 1 && spoken.commits == 1 && spoken.optionsUsed?.includeAudio == true &&
              p.audioArrangement?.isPublished(in:p) == true,"one request and editable committed audio \(spoken.notes)")
        if spoken.outputFolder != nil {
            check(spoken.filmAgent.outputURL != nil && spoken.filmAgent.failure == nil,"verified voice MP4 \(spoken.notes)")
        }
        try ProjectFile.validate(p)
        let clips = p.audioArrangement!.fileClips
        check(clips.count == 1 && p.audioArrangement!.clips.count > 1 && clips[0].source.displayName.contains("茉莉"),
              "independent voice and editable score")
        let stem = folder.appendingPathComponent(clips[0].source.fileName)
        let audio = folder.appendingPathComponent(p.audio!.fileName)
        let dry = VoiceSamples.readWAV(stem,sampleRate:48_000)!
        let mix = VoiceSamples.readWAV(audio,sampleRate:48_000,channels:2)!
        check(dry.count == 288_000 && mix.count == 576_000 && dry[0..<3800].allSatisfy({ $0 == 0 }) &&
              dry[4100..<11000].contains(where:{ $0 > 0.1 }) && dry[60000...].allSatisfy({ $0 == 0 }),
              "actual 24k → 48k resample, lead and silence padding")
        let mouth = p.layers.first { $0.kind == .switchLayer && $0.tags.contains("mouth") }!
        let head = p.layers.first { $0.name == "小狐狸 · 头" }!
        check(Set(mouth.anim.switchIndex.keys.map(\.value)) == [0,1,2,3],"all four editable mouth positions")
        var open = 0
        for f in 0..<144 {
            let pose = Pose(project:p,time:p.frameClock.seconds(f))
            let cel = pose.activeSwitchChild(mouth)!
            check(pose.isVisible(cel) && pose.layerTransform[head.id] == pose.layerTransform[cel.id],"visible, registered jaw: f\(f)")
            if cel.id != mouth.childIDs.first { open += 1 }
            if f >= 28 { check(cel.id == mouth.childIDs.first,"no score-driven jaw f\(f)") }
        }
        check(open > 5 && open < 25 && mix[210_000...].contains(where:{ abs($0) > 0.002 }),"music remains after speech, mouth closes")
        // Put a second actor's switch *before* the lead in storage. Matching
        // "first mouth in project" would now change the wrong character.
        var duet = p
        let actor = p.layers.first { $0.kind == .group && $0.name == "小狐狸" }!
        let support = try LayerTransfer(actor.id,from:p).paste(into:&duet,as:"配角")
        let ids = Set(duet.descendants(ofLayer:support))
        let partner = duet.layers.first { ids.contains($0.id) && $0.tags.contains("mouth") && $0.kind == .switchLayer }!
        duet.layers.reverse()
        let lead = try FilmAgentStory.prepareSpeaker("小狐狸",drawnMouths:nil,in:&duet)
        let saved = duet.layer(lead)!.anim.switchIndex
        let later = [Int](repeating:0,count:72) + [2,3,2,1,0]
        try FilmAgentStory.applySpeech(later,target:lead,to:&duet)
        try ProjectFile.validate(duet)
        check(lead == mouth.id && duet.layer(partner.id) == partner && duet.layer(lead)!.anim.switchIndex != saved &&
              saved.keys.allSatisfy { key in duet.layer(lead)!.anim.switchIndex.keys.contains(key) },
              "an explicit transferred lead never drives the first unrelated switch or destroys earlier cels")
        let pack = folder.appendingPathComponent("spoken.animuse-pack")
        try ProjectPack.save(p,audioURL:audio,to:pack,sourceDirectory:folder)
        let bytes = try Data(contentsOf:pack)
        let reopened = try ProjectPack.loadSources(bytes)
        let stemBytes = try Data(contentsOf:stem), masterBytes = try Data(contentsOf:audio)
        // Since b08279a the project keeps the user's own brief in
        // productionSource.text for single-shot repair, so the spoken line is
        // expected there and nowhere else: never next to the key, never in the
        // PCM, clip names or any other field of the saved project.
        func occurrences(_ needle:Data,_ haystack:Data) -> Int {
            var start = haystack.startIndex, found = 0
            while let range = haystack.range(of:needle,in:start..<haystack.endIndex) {
                found += 1
                start = range.lowerBound + 1
            }
            return found
        }
        let projectJSON = try JSONEncoder().encode(p)
        var object = (try JSONSerialization.jsonObject(with:projectJSON)) as? [String:Any]
        var blanked = object?["productionSource"] as? [String:Any]
        if blanked != nil { blanked!["text"] = ""; object!["productionSource"] = blanked! }
        let blankedJSON = try (blanked == nil ? Data() : JSONSerialization.data(withJSONObject:object!))
        let keyBytes = Data(HTTP.testKey.utf8), phraseBytes = Data(HTTP.phrase.utf8)
        let keyHits = occurrences(keyBytes,bytes)
        let (packHits,projectHits,blankedHits) = (occurrences(phraseBytes,bytes),occurrences(phraseBytes,projectJSON),occurrences(phraseBytes,blankedJSON))
        let (stemHits,masterHits) = (occurrences(phraseBytes,stemBytes),occurrences(phraseBytes,masterBytes))
        check(reopened.project == p && reopened.audio == masterBytes && reopened.sources[stem.lastPathComponent] == stemBytes &&
              p.productionSource?.text.contains(HTTP.phrase) == true && blanked != nil && blankedHits == 0 &&
              stemHits == 0 && masterHits == 0 && packHits == projectHits && keyHits == 0,
              "pack reopens with PCM sources and editable switches; no key, spoken line only in the stored brief (key \(keyHits) pack \(packHits) project \(projectHits) blanked \(blankedHits) stem \(stemHits) master \(masterHits))")
        print("Voice proof · \(open)/144 voiced frames · \(clips.count) dry WAV + \(p.audioArrangement!.clips.count-1) local score clips · stereo 48 kHz · offline HTTP tones")

        HTTP.reset()
        let system = AppModel()
        system.plannerKind = .cloud
        system.cloudBaseURL = "https://example.invalid/board-fixture/v1"
        FilmFixture.reset(boards:[try StockStory.script("做一段六秒机器人动画",actorIDs:[],hasBackdrop:false).board])
        MiMoOfflineProtocol.reset()
        await system.runConversationFilm(.init(brief:"做一段六秒机器人动画，主角台词：「一路有光」"),protocolClass:FilmFixture.self)
        check(system.commits == 1 && HTTP.calls == 0 && system.project.layers.contains { $0.tags.contains("mouth") } &&
              system.project.audioArrangement?.fileClips.first?.source.displayName == "本机主角台词",
              "a saved key alone never selects Xiaomi \(system.notes)")
        let incompatible = AppModel()
        let plate = Layer(name:"自带素材",kind:.vector,art:VectorArt(shapes:[.init(fillHex:"#343745",commands:Shapes.circle(center:Vec2(100,100),r:30))]),
                          bounds:Rect(minX:70,minY:70,maxX:130,maxY:130))
        var old = Project(name:"保留")
        old.layers = [plate]
        // Storyboards only come from the model now, so serve the scripted one;
        // the uploaded single-layer actor still cannot carry a lip-sync switch.
        incompatible.plannerKind = .cloud
        incompatible.cloudBaseURL = "https://example.invalid/board-fixture/v1"
        let uploaded = try Plan.parse(prompt)
        FilmFixture.reset(boards:[try StockStory.script(StockStory.directedStory(uploaded),actorIDs:[plate.id],hasBackdrop:false).board])
        HTTP.reset()
        await incompatible.runConversationFilm(.init(brief:prompt),assets:.init(source:old,actorIDs:[plate.id]),protocolClass:FilmFixture.self)
        check(incompatible.commits == 0 && HTTP.calls == 0 && incompatible.filmAgent.failure?.contains("口型") == true,
              "incompatible uploaded artwork rejected before charge (\(requestKinds(FilmFixture.calls)) \(String(describing: incompatible.filmAgent.failure)) steps \(incompatible.filmAgent.steps.suffix(4)))")
        let offscreen = AppModel()
        offscreen.plannerKind = .cloud
        let (remote,approval) = try await launch(offscreen,"生成6秒小狐和海獭的动画，小米配音：「" + HTTP.phrase + "」")
        let leaked = FilmFixture.calls.enumerated().filter { $0.element.contains(HTTP.phrase) }.map {
            "call\($0.offset):" + String($0.element.prefix(400))
        }
        // One storyboard, its review, the 月夜山谷 scenery and two drawings.
        let otterKinds = requestKinds(FilmFixture.calls)
        check(otterKinds == ["board","review","set","drawing","drawing"] &&
              FilmFixture.calls.allSatisfy { !$0.contains(HTTP.phrase) && !$0.contains(HTTP.testKey) },
              "storyboard, scenery and drawings never receive the speech line or TTS key (\(requestKinds(FilmFixture.calls)) leaked \(leaked) key \(FilmFixture.calls.contains { $0.contains(HTTP.testKey) }))")
        offscreen.answerFilmVoice(approval.id,approved:true)
        await remote.value
        check(offscreen.commits == 1 && HTTP.calls == 1 && !offscreen.project.layers.contains { $0.tags.contains("mouth") },
              "off-camera narration does not animate an unrelated actor")

        HTTP.reset(); FilmFixture.reset()
        let cloudLead = AppModel()
        cloudLead.plannerKind = .cloud
        let promptLead = "生成6秒小狐和海獭的动画，小米主角台词：「" + HTTP.phrase + "」"
        let (cloudJob,cloudReview) = try await launch(cloudLead,promptLead)
        // The lip pose schema is requested in so many words for one role; the
        // generic drawing manual also mentions mouths, so count the request.
        let lipRequests = FilmFixture.calls.filter { $0.contains("Leave the mouth out of the head artwork") }
        let leadKinds = requestKinds(FilmFixture.calls)
        check(cloudReview.lead && leadKinds == ["board","review","set","drawing","drawing"] && lipRequests.count == 1 &&
              FilmFixture.calls.allSatisfy({ !$0.contains(HTTP.phrase) }),
              "only lead receives lip pose schema, not the actual text (\(leadKinds) lip requests \(lipRequests.count))")
        cloudLead.answerFilmVoice(cloudReview.id,approved:true)
        await cloudJob.value
        let mouths = cloudLead.project.layers.filter { $0.tags.contains("mouth") && $0.kind == .switchLayer }
        // Cel names and tags of the single mouth switch, for the failure message.
        var lipDetail = "http \(HTTP.calls) commits \(cloudLead.commits) mouths"
        for mouth in mouths {
            lipDetail += " " + mouth.name + ":"
            for id in mouth.childIDs {
                let cel = cloudLead.project.layer(id)
                let tags = cel?.tags.joined(separator: "/") ?? ""
                lipDetail += "[\(cel?.name ?? "?") \(tags)]"
            }
        }
        lipDetail += " steps " + cloudLead.filmAgent.steps.filter { $0.contains("口型") }.joined(separator: " | ")
        check(HTTP.calls == 1 && cloudLead.commits == 1 && mouths.count == 1 && mouths.first?.name == "小狐 · 口型" &&
              mouths.first?.childIDs.count == 4,"editable model-drawn lips, one wire request (\(lipDetail))")
        HTTP.reset(); FilmFixture.reset()
        let badJaw = AppModel()
        badJaw.plannerKind = .cloud; badJaw.cloudBaseURL = "https://example.invalid/bad-mouth"
        await badJaw.runConversationFilm(.init(brief:promptLead),protocolClass:FilmFixture.self)
        let jawKinds = requestKinds(FilmFixture.calls)
        check(jawKinds == ["board","review","set","drawing","drawing","drawing"] &&
              HTTP.calls == 0 && badJaw.commits == 0 && badJaw.filmAgent.failure?.contains("口型") == true,
              "invalid lip art stops after one planning correction and before speech approval (\(requestKinds(FilmFixture.calls)) failure \(String(describing: badJaw.filmAgent.failure)))")
    }
}

extension FilmAgentTests {
    static func mandarinTimingChecks() async throws {
        typealias Timing = FilmSpeechTiming
        let loud = [Double](repeating:0.2,count:12)
        let old = AudioEnvelope.levels(loud)
        func analyse(_ text:String,_ take:Timing.Take?) -> Timing.Motion {
            Timing.motion(text:text,take:take,raw:loud,energy:old)
        }
        func chunked(_ offsets:[Int],channels:Int = 1,mismatched:Bool = false) -> Timing.Take? {
            let c = Timing.Capture()
            c.pcm(frames:6_000,channels:channels,bytesPerFrame:2,rate:24_000,converted:12_000)
            for (n,offset) in offsets.enumerated() { c.add(.sound(n == 0 ? "a" : "u"),atByte:offset) }
            c.pcm(frames:6_000,channels:1,bytesPerFrame:mismatched ? 4 : 2,rate:24_000,converted:12_000)
            return c.finish(count:24_000)
        }
        let good = chunked([0,16_000])
        check(analysedOffsets(good) == [0,16_000],"byte clock through two resampled 24 kHz chunks")
        check(analyse("啊呜",good).levels == Array(repeating:3,count:8)+Array(repeating:4,count:4),
              "no pre-roll when PCM fills slot")
        for invalid in [chunked([0,8_000]),chunked([0,12_000]),chunked([0,16_000,10_000]),
                        chunked([0,16_000,16_000]),chunked([0,16_001]),chunked([0,24_000]),
                        chunked([0,Int.max]),chunked([-1,16_000]),chunked([0,16_000],channels:2),
                        chunked([0,16_000],mismatched:true)] {
            check(invalid == nil,"ambiguous, resetting, malformed or unsupported clocks are not used")
        }
        let one = Timing.Capture()
        one.add(.sound("m"),atByte:0); one.add(.sound("ɑː"),atByte:8_000); one.add(.sound("u"),atByte:20_000)
        one.pcm(frames:12_000,channels:1,bytesPerFrame:4,rate:24_000,converted:24_000)
        let phones = one.finish(count:24_000)
        one.add(.sound("i"),atByte:30_000)
        check(one.finish(count:24_000) == nil,"attempt is sealed; stale callbacks are ignored")
        let aligned = analyse("马呜",phones)
        check(aligned.source == .phones && aligned.levels == [0,0,3,3,3,4,4,4,4,4,4,4],
              "three distinct switches at matched amplitude, including a voiced closure")
        let closed = Timing.Take(count:24_000,phones:[(0,"m")],words:[])
        let hum = analyse("嗯",closed)
        check(analyse("马",closed).source == .energy,"a missing final vowel must not be mistaken for humming")
        check(hum.source == .phones && hum.active == 0..<12 && hum.levels.allSatisfy { $0 == 0 },
              "a genuine held /m/ remains closed even at full volume")
        let partial = Timing.Take(count:24_000,phones:[(0,"a"),(12_000,"sil")],words:[])
        check(analyse("啊呜",partial).source == .energy &&
              analyse("啊呜啊",phones).source == .energy && analyse("啊A",phones).source == .energy,
              "missing vowels, not enough syllables and mixed-language phone streams fail closed")
        let attempt = Timing.LastAttempt()
        attempt.set(phones); attempt.set(nil)
        let retry = analyse("马呜",attempt.take)
        check(retry.source == .energy && retry.levels == old,"a retry with missing marks cannot inherit the first voice")
        let words = Timing.Capture()
        words.pcm(frames:24_000,channels:1,bytesPerFrame:2,rate:48_000,converted:24_000)
        words.add(.word(NSRange(location:0,length:1)),atByte:0)
        words.add(.word(NSRange(location:2,length:1)),atByte:32_000)
        words.add(.sound("unknown"),atByte:0)
        let wordTake = words.finish(count:24_000)
        let wordResult = analyse("马，乌。",wordTake)
        check(wordResult.source == .words && wordResult.levels == [0,0,3,3,3,3,3,3,4,4,4,4],
              "valid word onsets with distinctly labelled estimated internal syllable timing")
        for line in ["马，乌云。","马，A。","😀，乌。","马，"] {
            let unusable = analyse(line,wordTake)
            check(unusable.source == .energy && unusable.levels == old,"incomplete / mixed-language word ranges revert")
        }

        var prompt = ReverseShotFixture.prompt
        for (i,text) in ReverseShotFixture.lines.enumerated() {
            prompt = prompt.replacingOccurrences(of:text,with:i == 1 ? "乌，马。" : "马，乌。")
        }
        guard let brief = DirectorRequest.agentFilmBrief(prompt) else { throw DirectionFailure("Agent route") }
        let vm = AppModel()
        FilmFixture.reset(); MiMoOfflineProtocol.reset()
        vm.plannerKind = .cloud
        vm.cloudBaseURL = "https://example.invalid/reverse-shot"
        if let path = ProcessInfo.processInfo.environment["ANIMUSE_MANDARIN_TIMING_EXPORT"], !path.isEmpty {
            if FileManager.default.fileExists(atPath:path), !(try FileManager.default.contentsOfDirectory(atPath:path)).isEmpty {
                throw DirectionFailure("口型测试请选择一个空目录。")
            }
            vm.outputFolder = URL(fileURLWithPath:path,isDirectory:true)
        }
        await vm.runConversationFilm(.init(brief:brief),protocolClass:FilmFixture.self)
        check(vm.commits == 1 && FilmFixture.calls.count == 5 && MiMoOfflineProtocol.calls == 0 &&
              vm.filmAgent.steps.filter { $0.contains(Timing.Source.phones.rawValue) }.count == 3 &&
              !FilmFixture.calls.contains(where:{ $0.contains("乌，马") || $0.contains("马，乌") }) &&
              (vm.outputFolder == nil || vm.filmAgent.outputURL != nil && vm.filmAgent.failure == nil &&
               vm.filmAgent.steps.contains("成片双声道已按原时间与工程混音对照。")),
              "marker-aware actual film runner and private dialogue \(vm.notes) \(vm.filmAgent.steps)")
        let folder = ProjectStore.audioDirectory
        let package = folder.appendingPathComponent("test-mandarin.animuse-pack")
        let mix = folder.appendingPathComponent(vm.project.audio!.fileName)
        try ProjectPack.save(vm.project,audioURL:mix,to:package,sourceDirectory:folder)
        let bytes = try Data(contentsOf:package)
        let reopened = try ProjectPack.loadSources(bytes)
        let p = reopened.project, clip = p.audioArrangement!.fileClips
        // The saved production source keeps the story text so a shot can be
        // repaired from its own sentence (b08279a). The dry stems and their
        // clip names never carry the spoken line.
        let stems = reopened.sources.values.reduce(into:Data()) { $0.append($1) }
        check(p == vm.project && clip.count == 3 && reopened.sources.count == 3 &&
              p.productionSource?.text.contains("马，乌。") == true &&
              stems.range(of:Data("马，乌".utf8)) == nil && stems.range(of:Data("乌，马".utf8)) == nil &&
              !clip.contains { $0.source.displayName.contains("马，乌") || $0.source.displayName.contains("乌，马") },
              "editable pack carries dry sources but no transcript (same \(p == vm.project) clips \(clip.count) sources \(reopened.sources.count) stemBytes \(stems.count) names \(clip.map { $0.source.displayName })): \(vm.filmAgent.steps.suffix(10))")
        let cuts = p.markersList.map { Int(($0.time*24).rounded()) }
        check(cuts.count == 5 && p.duration == 8,"5 shot mandarin fixture")
        let rows = [[0,0,0,0,0,0,3,3,3,3,0,0,4,4,4,4],[0,0,4,4,4,4,0,0,0,0,0,0,3,3,3,3]]
        for (n,source) in clip.enumerated() {
            let pcm = VoiceSamples.readWAV(folder.appendingPathComponent(source.source.fileName),sampleRate:48_000)!
            check(pcm.count == 32_000 && Int((source.start*24).rounded()) == cuts[n+1],"compact 16-frame stem")
            for f in 0..<16 {
                let power = pcm[(f*2000)..<((f+1)*2000)].reduce(0.0) { $0 + Double($1)*Double($1) }/2000
                let silent = f < 2 || (n == 1 ? (6...7) : (10...11)).contains(f)
                check(silent ? power == 0 : abs(power-0.03125) < 0.00002,"matched mean power, including voiced /m/")
            }
        }
        for (i,name) in DrawnVoiceFixture.cast.enumerated() {
            let mouth = p.layers.first { $0.name == name+" · 口型" }!
            check(mouth.childIDs.count == 5 && mouth.anim.switchIndex.keys.contains { $0.value == 4 },"one reusable fifth cel")
            let rounded = p.layer(mouth.childIDs[4])!, open = p.layer(mouth.childIDs[2])!
            let shaped = rounded.pointAnimation!.keys, original = open.pointAnimation!.keys
            check(rounded.tags.contains("film-rounded-vowel") && shaped.count == 5 &&
                  shaped.map(\.time) == original.map(\.time) && shaped.allSatisfy(\.hold) &&
                  rounded.bounds.width < open.bounds.width &&
                  abs(rounded.bounds.height-open.bounds.height) < 1e-8,"rounded geometry inherits cut-specific expression")
            for (new,old) in zip(shaped,original) {
                check(new.positions.count == old.positions.count && zip(new.positions,old.positions).allSatisfy {
                    abs(($0.x-open.bounds.center.x)-0.45*($1.x-open.bounds.center.x)) < 1e-8 && $0.y == $1.y
                },"each lip/tongue contour and control retains pose and vertical opening")
            }
            var pins = Array(repeating:0,count:192)
            for shot in i == 0 ? [1,3] : [2] { pins.replaceSubrange(cuts[shot]..<(cuts[shot]+16),with:rows[i]) }
            for f in pins.indices {
                let pose = Pose(project:p,time:Double(f)/24)
                check(pose.activeSwitchChild(mouth)?.id == mouth.childIDs[pins[f]],"voiced closure, rounded, silence or listener \(name) F\(f)")
            }
            var foreign = p
            let keep = try FilmAgentStory.exposures([0,3,4],target:mouth.id,generated:false,in:&foreign)
            check(foreign == p && keep == [0,3,1],"never reinterpret or add a customer's fifth exposure")
            let before = mouth.anim.switchIndex.keys.filter { $0.time < Double(cuts[1])/24 }
            try FilmAgentStory.applySpeech(hum.levels,target:mouth.id,startFrame:cuts[1],active:hum.active,to:&foreign)
            let switchTrack = foreign.layer(mouth.id)!.anim.switchIndex
            check((0..<12).allSatisfy { switchTrack.value(at:Double(cuts[1]+$0)/24) == 0 } &&
                  switchTrack.keys.filter { $0.time < Double(cuts[1])/24 } == before,
                  "a hummed take suppresses all inherited mouth keys within its interval")
            check((try? FilmAgentStory.applySpeech(hum.levels,target:mouth.id,to:&foreign)) == nil,
                  "unmarked silent energy cannot overwrite a performance")
        }
        print("PASS Mandarin synthetic markers: matched /m/ /a/ /u/, 2 actors · 5 shots · 384 reopened actor-frames")
    }

    private static func analysedOffsets(_ take:FilmSpeechTiming.Take?) -> [Int]? {
        take?.phones.map { $0.0 }
    }
}

extension FilmAgentTests {
    static func miMoDialogueChecks() async throws {
        typealias Plan = FilmAgentStory.VoicePlan
        typealias HTTP = MiMoOfflineProtocol
        let initial = checks
        let marked = "用小米 MiMo 配音，"
        let privateLine = "雾里有陌生灯塔。"
        let privateReply = "听到水声了吗？"
        let paragraph = "剧情成片：10秒，\(marked)对白不跨镜，【海边日落】小狐狸与小兔挥手。" +
            "小兔低声说：“\(privateLine)”小狐狸担心地说：“\(privateLine)”小兔问：「\(privateLine)」两人转身。"
        let base = "做一段 8 秒动画，小狐狸和小兔在月下相遇，不要配乐"
        let timed = base + "，" + marked + "0.5秒 兔子台词：“\(privateLine)”；2.5秒 主角台词：“\(privateLine)”；4.5秒 小兔台词：“\(privateLine)”；6秒 旁白：“\(privateReply)”"
        let plans = try [paragraph,timed].map(Plan.parse)
        check(plans.allSatisfy { $0.miMo && !$0.story.contains("MiMo") && !$0.story.contains(privateLine) } &&
            plans[0].beatCount == 5 && plans[0].cues.map(\.text) == Array(repeating:privateLine,count:3) &&
            plans[1].cues.map(\.startFrame) == [12,60,108,144],"explicit beginning/terminal opt-in, exact quotes and timed frames")
        let exact = "我听见了！\"他说’没有路。’"
        let mixedQuotes = try Plan.parse("剧情成片：\(marked)小狐狸挥手。小兔说：『\(exact)』小狐狸说：\"Let's go\"小兔回头。")
        check(mixedQuotes.cues.map(\.text) == [exact,"Let's go"] &&
              !mixedQuotes.story.contains(exact),"quotes of different kinds preserve the exact unedited UTF-8 payload")
        for malformed in [
            "剧情成片：\(marked)小兔挥手。",
            "剧情成片：不要\(marked)小兔说：“好。”",
            "剧情成片：\(marked)本机配音，小兔说：“好。”",
            "剧情成片：\(marked)静音，小兔说：“好。”",
            "剧情成片：\(marked)\(marked)小兔说：“好。”",
            "剧情成片：小兔说：“好。”\(marked)小兔挥手。",
            base + "，\(marked)本机配音，0秒 旁白：“好。”",
            base + "，\(marked)静音，0秒 旁白：“好。”",
            base + "，\(marked)0秒 旁白：未加引号",
        ] {
            check((try? Plan.parse(malformed)) == nil,"never silently interpret conflicting or malformed provider control")
        }
        let quotedControl = try Plan.parse("剧情成片：小兔说：“用小米 MiMo 配音，别发给别人。”")
        check(!quotedControl.miMo && !quotedControl.story.contains("配音"),"provider words spoken by a character stay literal")
        let privateKey = paragraph.replacingOccurrences(of:privateLine,with:HTTP.testKey)
        for invalid in [paragraph,timed,privateKey] {
            let local = AppModel()
            local.plannerKind = .cloud
            FilmFixture.reset(); HTTP.script([])
            await local.runConversationFilm(.init(brief:invalid,localOnly:invalid != privateKey),protocolClass:FilmFixture.self)
            check(local.commits == 0 && local.filmAgent.failure != nil && local.filmAgent.voiceReview == nil &&
                  HTTP.calls == 0 && FilmFixture.calls.isEmpty,"offline and sensitive keys stop before both providers")
        }
        for key in ["","tp-ignored","invalid\nheader"] {
            let bad = AppModel()
            bad.plannerKind = .cloud
            bad.miMoAPIKey = key
            FilmFixture.reset(); HTTP.script([])
            await bad.runConversationFilm(.init(brief:paragraph),protocolClass:FilmFixture.self)
            check(bad.commits == 0 && bad.filmAgent.failure?.contains("密钥") == true &&
                  HTTP.calls == 0 && FilmFixture.calls.isEmpty,"an unusable shortcut or missing key cannot open cloud planning")
        }
        let preview = AppModel()
        preview.miMoAPIKey = ""
        preview.plannerKind = .cloud
        preview.cloudBaseURL = "https://example.invalid/board-fixture/v1"
        FilmFixture.reset(boards:[try StockStory.script(try Plan.parse(paragraph).story,actorIDs:[],hasBackdrop:false).board])
        MiMoOfflineProtocol.reset()
        await HostVoiceInventory.available.withValue([]) {
            await preview.runConversationFilm(.init(brief:paragraph),assets:.init(previewOnly:true),protocolClass:FilmFixture.self)
        }
        check(preview.commits == 0 && preview.filmAgent.failure == nil && preview.filmAgent.voiceReview == nil && HTTP.calls == 0,
              "preview exercises no speech endpoint or voice bank")

        let folder = ProjectStore.audioDirectory
        func files() throws -> Set<String> { Set(try FileManager.default.contentsOfDirectory(atPath:folder.path)) }
        for option in ["reject","background","stale id","key changed","voice changed","project changed"] {
            let before = try files(), vm = AppModel(), original = vm.project
            let (job,review) = try await launch(vm,timed)
            check(review.lines.count == 4 && review.maximumRequests == 3 &&
                  review.lines.map(\.voice) == ["冰糖","茉莉","冰糖","苏打"] &&
                  review.lines.map(\.role) == ["小兔台词","小狐狸台词","小兔台词","旁白"],
                  "one inspectable consent covers each resolved role, distinct voice, and repeated line")
            switch option {
            case "reject": vm.answerFilmVoice(review.id,approved:false)
            case "background": vm.cancelFilmAgent(.background)
            case "stale id":
                vm.answerFilmVoice(UUID(),approved:true)
                check(vm.filmAgent.voiceReview?.id == review.id && HTTP.calls == 0,"invalid approval does not enter the transport")
                vm.cancelFilmAgent()
            case "key changed":
                vm.miMoAPIKey = "new-key-nonempty"
                vm.answerFilmVoice(review.id,approved:true)
            case "voice changed":
                vm.miMoVoice = "白桦"
                vm.answerFilmVoice(review.id,approved:true)
            default:
                vm.revision += 1
                vm.answerFilmVoice(review.id,approved:true)
            }
            await job.value
            let after = try files()
            check(HTTP.calls == 0 && before == after && vm.project == original && vm.commits == 0 &&
                  vm.filmAgent.voiceReview == nil && vm.filmAgent.failure != nil,"no requests/files after \(option)")
        }

        let role0 = HTTP.Expected(text:privateLine,voice:"冰糖",hz:370)
        let role1 = HTTP.Expected(text:privateLine,voice:"茉莉",hz:730)
        let nar = HTTP.Expected(text:privateReply,voice:"苏打",hz:550)
        for (mode,reason) in [(HTTP.Mode.truncated,"不完整"),(.filtered,"未能合成"),(.deny,"鉴权"),
                              (.tooLong,"超过预留时段"),(.pending,"已停止"),(.allow,"保存失败")] {
            var second = role1; second.mode = mode
            HTTP.script([role0,second,nar])
            let vm = AppModel(), before = try files(), original = vm.project
            vm.failureAtSave = mode == .allow
            let (job,review) = try await launch(vm,timed)
            vm.answerFilmVoice(review.id,approved:true)
            vm.answerFilmVoice(review.id,approved:true)
            if mode == .pending {
                for _ in 0..<1000 where HTTP.calls < 2 { try await Task.sleep(nanoseconds:5_000_000) }
                vm.cancelFilmAgent(.background)
            }
            await job.value
            let after = try files(), failure = vm.filmAgent.failure ?? ""
            check(HTTP.calls == (mode == .allow ? 3 : 2) && vm.commits == 0 && vm.project == original &&
                  before == after && failure.contains(reason) && failure.contains("可能计费") &&
                  !failure.contains(HTTP.testKey) && !failure.contains(privateLine) &&
                  vm.filmAgent.voiceReview == nil,"sequential fail-closed rollback with no retry; even valid truncated WAV: \(failure)")
        }
        // The third row is a duplicate, but has a shorter window than the
        // first. Detect the conflict immediately: don't send the middle voice.
        let shorter = timed.replacingOccurrences(of:"；6秒 旁白",with:"；5秒 旁白")
        HTTP.script([role0])
        let short = AppModel()
        let (shortJob,shortReview) = try await launch(short,shorter)
        short.answerFilmVoice(shortReview.id,approved:true)
        await shortJob.value
        check(HTTP.calls == 1 && short.commits == 0 && short.filmAgent.failure?.contains("第 3 句小米") == true,
              "inspect every approved duplicate's window before further spend")

        for (i,request) in [paragraph,timed].enumerated() {
            HTTP.script(i == 0 ? [role0,role1] : [role0,role1,nar])
            let vm = AppModel()
            if let export = ProcessInfo.processInfo.environment["ANIMUSE_MIMO_DIALOGUE_EXPORT"], i == 0 {
                vm.outputFolder = URL(fileURLWithPath:export,isDirectory:true)
            }
            let (job,review) = try await HostVoiceInventory.available.withValue([]) { try await launch(vm,request) }
            check(review.maximumRequests == (i == 0 ? 2 : 3) &&
                  Array(review.lines.prefix(3)).map(\.text) == Array(repeating:privateLine,count:3) &&
                  Array(review.lines.prefix(3)).map(\.voice) == ["冰糖","茉莉","冰糖"],
                  "same text in two voices is two charges, repeated same voice is one")
            vm.answerFilmVoice(review.id,approved:true)
            await job.value
            let p = vm.project
            let clips = p.audioArrangement?.fileClips ?? []
            // The storyboard, its review, the set and the drawings come from
            // the intercepted film fixture; no spoken line ever does.
            check(vm.commits == 1 && clips.count == review.lines.count && HTTP.calls == review.maximumRequests &&
                  p.audioArrangement?.isPublished(in:p) == true && FilmFixture.calls.count >= 5 &&
                  FilmFixture.calls.allSatisfy { !$0.contains(privateLine) && !$0.contains(privateReply) } &&
                  vm.filmAgent.steps.contains { $0.contains("口型 · 干声音量估算") } &&
                  (vm.outputFolder == nil || vm.filmAgent.outputURL != nil && vm.filmAgent.failure == nil),
                  "actual Agent film compiles, writes native cues, and mixes cloud PCM (film calls \(FilmFixture.calls.count) mimo \(HTTP.calls)): \(vm.notes)")
            guard let master = p.audio, clips.count == review.lines.count else { throw DirectionFailure("missing mix") }
            let masterURL = folder.appendingPathComponent(master.fileName)
            let archive = folder.appendingPathComponent("mimo-cast-\(i).animuse-pack")
            try ProjectPack.save(p,audioURL:masterURL,to:archive,sourceDirectory:folder)
            let bytes = try Data(contentsOf:archive), reopened = try ProjectPack.loadSources(bytes)
            // The story text lives in the saved production source for shot
            // repair; the dry stems and their clip names never carry a line,
            // and no credential is written.
            let stems = reopened.sources.values.reduce(into:Data()) { $0.append($1) }
            check(reopened.project == p && bytes.range(of:Data(HTTP.testKey.utf8)) == nil &&
                  !review.lines.contains { stems.range(of:Data($0.text.utf8)) != nil } &&
                  !clips.contains { clip in review.lines.contains { clip.source.displayName.contains($0.text) } } &&
                  Set(reopened.sources.keys) == Set(clips.map(\.source.fileName)),
                  "reopened native project includes exact stems, no credentials or spoken lines in stems or clip names")
            for (j,clip) in clips.enumerated() {
                let take = review.lines[j]
                check(clip.source.displayName.hasPrefix("小米 MiMo · "+take.voice+" · "+take.role) &&
                      clip.start == Double(take.frames.lowerBound)/24 && clip.length <= Double(take.frames.count)/24,
                      "correct reviewed voice and time slot after round-trip \(j)")
                guard let pcm = VoiceSamples.readWAV(folder.appendingPathComponent(clip.source.fileName),sampleRate:48_000)
                   else { throw DirectionFailure("missing PCM") }
                let first = j == 0 || j == 2 ? 370.0 : j == 1 ? 730 : 550
                let t = pcm.firstIndex { abs($0) > 0.01 }!
                let window = pcm[t..<min(t+6000,pcm.count)]
                let count = zip(window,window.dropFirst()).filter { $0 <= 0 && $1 > 0 }.count
                check(abs(Double(count)*48_000/Double(window.count)-first) <= 8.01,
                      "trace independent decoded tones to the correct role, not just its label")
            }
        }
        // A different cloud only sees the visual board and art requests.
        // Neither MiMo's key nor the approved spoken line is forwarded.
        let a = "The key is in the rain."
        let b = "Never show the transcript."
        let visual = AppModel()
        visual.plannerKind = .cloud
        visual.cloudBaseURL = "https://example.invalid/reverse-shot"
        FilmFixture.reset()
        HTTP.script([.init(text:a,voice:"Mia",hz:390),.init(text:b,voice:"Milo",hz:690)])
        let fixture = ReverseShotFixture.self
        let prompt = fixture.prompt
            .replacingOccurrences(of:"8秒，",with:"8秒，"+marked)
            .replacingOccurrences(of:fixture.lines[0],with:a)
            .replacingOccurrences(of:fixture.lines[1],with:b)
            .replacingOccurrences(of:fixture.lines[2],with:a)
        guard let routed = DirectorRequest.agentFilmBrief(prompt) else { throw DirectionFailure("no cloud dialogue route") }
        let (cloudJob,consent) = try await launch(visual,routed)
        check(consent.lines.map(\.voice) == ["Mia","Milo","Mia"] && consent.maximumRequests == 2 &&
              FilmFixture.calls.count == 5 &&
              FilmFixture.calls.allSatisfy { !$0.contains(a) && !$0.contains(b) && !$0.contains(HTTP.testKey) },
              "visual cloud gets three requests, none containing paid provider key or exact voice text")
        visual.answerFilmVoice(consent.id,approved:true)
        await cloudJob.value
        check(visual.commits == 1 && HTTP.calls == 2 && visual.project.audioArrangement?.fileClips.count == 3 &&
              visual.filmAgent.steps.contains { $0.contains("正反打") },
              "mixed providers remain isolated through real continuity and native dialogue assembly")
        FilmFixture.reset()
        HTTP.reset()
        print("PASS MiMo batch \(checks-initial) · exact mocked requests, consent, cancellation, rollback, seven reopened stems, no live TTS")
    }
}

extension FilmAgentTests {
    static func miMoDubbingRecoveryChecks() async throws {
        typealias HTTP = MiMoOfflineProtocol
        let initial = checks
        let folder = ProjectStore.audioDirectory
        func files() throws -> Set<String> { Set(try FileManager.default.contentsOfDirectory(atPath:folder.path)) }
        let words = "沿着河堤走。", reply = "Is the bridge open?", closing = "天要亮了。"
        let timed = "做一段 8 秒动画，小狐狸和小兔在月下相遇，不要配乐，用小米 MiMo 配音，" +
            "0.5秒 兔子台词：“\(words)”；2秒 主角台词：“\(reply)”；4秒 小兔台词：“\(words)”；6秒 旁白：“\(closing)”"
        let a = HTTP.Expected(text:words,voice:"苏打",hz:330)
        let b = HTTP.Expected(text:reply,voice:"Dean",hz:570)
        let narrator = HTTP.Expected(text:closing,voice:"白桦",hz:830)
        func partial(_ vm:AppModel, assets:FilmAgentAssets = .init()) async throws -> (FilmVoiceReview, [FilmVoiceReview.Cast:String]) {
            var failed = b
            failed.mode = .unavailable
            HTTP.script([a,failed])
            let before = try files(), original = vm.project
            let (job,review) = try await launch(vm,timed,assets:assets)
            let rabbit = review.lines[0].actor, fox = review.lines[1].actor, reader = review.lines[3].actor
            let picked = [rabbit:a.voice,fox:b.voice,reader:narrator.voice]
            let rows = try review.rows(choices:picked).unwrap()
            check(review.canChooseRoles && review.casts.count == 3 &&
                  rabbit.language == .mandarin && fox.language == .english &&
                  rows.map(\.voice) == ["苏打","Dean","苏打","白桦"] && review.requests(for:rows) == 3,
                  "picker binds the resolved aliases, narrator and English vs Chinese palettes")
            // Invalid/stale authorizations cannot mutate or consume the real review.
            vm.answerFilmVoice(review.id,approved:true,choices:[rabbit:"Mia"])
            vm.answerFilmVoice(review.id,approved:true,choices:[.init(role:"伪造角色",language:.mandarin):"白桦"])
            vm.answerFilmVoice(UUID(),approved:true,choices:picked)
            check(vm.filmAgent.voiceReview?.id == review.id && HTTP.calls == 0,"invalid actors/presets and stale IDs do not send")
            vm.answerFilmVoice(review.id,approved:true,choices:picked)
            await job.value
            vm.chatBusy = false
            let after = try files()
            check(HTTP.calls == 2 && vm.commits == 0 && original == vm.project && before == after &&
                  vm.filmAgent.failure?.contains("未自动重试") == true,
                  "second request failed, keep no staged WAV or partial installation: \(vm.notes)")
            return (review,picked)
        }

        FilmFixture.reset()
        let vm = AppModel()
        let (first,selected) = try await partial(vm)
        guard let offer = vm.filmDubbingOffer(basketID:nil), let held = vm.filmDubbingHold else {
            throw DirectionFailure("Missing real continued dubbing offer \(vm.notes)")
        }
        check(offer.reused == 1 && offer.pending == 2 && vm.filmDubbingOffer(basketID:UUID()) == nil &&
              held.pcm.count == 1 && held.pcm.values.first?.count == 48_000 &&
              ContinuousClock.now < held.expires && held.pending == 2,"partial result is an exact bounded PCM reservation")
        await vm.continueFilmDubbing(UUID())
        check(HTTP.calls == 2 && vm.filmDubbingOffer(basketID:nil)?.id == offer.id,"forged resume ticket does nothing")
        HTTP.script([b,narrator])
        if let path = ProcessInfo.processInfo.environment["ANIMUSE_MIMO_RESUME_EXPORT"], !path.isEmpty {
            vm.outputFolder = URL(fileURLWithPath:path,isDirectory:true)
        }
        let resumed = Task { await vm.continueFilmDubbing(offer.id) }
        for _ in 0..<800 where vm.filmAgent.voiceReview == nil { try await Task.sleep(nanoseconds:10_000_000) }
        let review = try vm.filmAgent.voiceReview.unwrap()
        check(review.id != first.id && review.isRecovery && !review.canChooseRoles && review.maximumRequests == 2 &&
              review.lines.map(review.reuses) == [true,false,true,false] && review.lines.map(\.voice) == ["苏打","Dean","苏打","白桦"] &&
              HTTP.calls == 0 && vm.commits == 0,"fresh review carries only missing request keys and freezes approved voices")
        vm.answerFilmVoice(first.id,approved:true,choices:selected)
        vm.answerFilmVoice(review.id,approved:true,choices:[review.lines[0].actor:"冰糖"])
        check(vm.filmAgent.voiceReview?.id == review.id && HTTP.calls == 0,"no old decision or new voice on a continued batch")
        vm.answerFilmVoice(review.id,approved:true)
        await resumed.value
        let p = vm.project, clips = p.audioArrangement?.fileClips ?? []
        check(vm.commits == 1 && HTTP.calls == 2 && clips.count == 4 && vm.filmDubbingHold == nil &&
              FilmFixture.calls.count >= 5 &&
              FilmFixture.calls.allSatisfy { !$0.contains(words) && !$0.contains(reply) && !$0.contains(closing) } &&
              vm.filmAgent.steps.filter { $0.contains("复用本机已合成") }.count == 2 &&
              (vm.outputFolder == nil || vm.filmAgent.outputURL != nil && vm.filmAgent.failure == nil),
              "exactly the missing audio repaired through the actual install/mix route (film calls \(FilmFixture.calls.count) mimo \(HTTP.calls) commits \(vm.commits) clips \(clips.count) hold \(vm.filmDubbingHold != nil)): \(vm.notes)")
        guard let master = p.audio, clips.count == 4 else { throw DirectionFailure("missing resumed audio") }
        let archive = folder.appendingPathComponent("edited-cast-resumed.animuse-pack")
        try ProjectPack.save(p,audioURL:folder.appendingPathComponent(master.fileName),to:archive,sourceDirectory:folder)
        let reopened = try ProjectPack.loadSources(Data(contentsOf:archive))
        check(reopened.project == p && reopened.sources.count == 4 &&
              clips.map(\.source.displayName) == ["小米 MiMo · 苏打 · 小兔台词","小米 MiMo · Dean · 小狐狸台词",
                                                  "小米 MiMo · 苏打 · 小兔台词","小米 MiMo · 白桦 · 旁白"] &&
              reopened.sources[clips[0].source.fileName] == reopened.sources[clips[2].source.fileName],
              "all named roles and both reused exposures reopened; identical verified dry PCM")
        for (i,expected) in [330.0,570,330,830].enumerated() {
            let url = folder.appendingPathComponent(clips[i].source.fileName)
            let pcm = try VoiceSamples.readWAV(url,sampleRate:48_000).unwrap()
            let start = try pcm.firstIndex { abs($0) > 0.01 }.unwrap()
            let window = pcm[start..<min(start+6000,pcm.count)]
            let rises = zip(window,window.dropFirst()).filter { $0 <= 0 && $1 > 0 }.count
            check(abs(Double(rises)*48_000/Double(window.count)-expected) < 8.01,"independent frequency for edited actor \(i)")
        }
        await vm.continueFilmDubbing(offer.id)
        check(HTTP.calls == 2 && vm.commits == 1,"replay of consumed continuation token cannot reissue")
        for option in ["changed draft","changed settings","changed project","declined","failed again"] {
            let retry = AppModel()
            _ = try await partial(retry)
            let ticket = try retry.filmDubbingOffer(basketID:nil).unwrap()
            HTTP.script([])
            switch option {
            case "changed draft":
                let draft = retry.chatDraft
                retry.chatDraft += "。"
                retry.chatDraft = draft
            case "changed settings":
                retry.miMoConfigurationVersion = UUID()
            case "changed project":
                retry.project.name += "已编辑"
            default: break
            }
            if option.hasPrefix("changed") {
                await retry.continueFilmDubbing(ticket.id)
                check(HTTP.calls == 0 && retry.filmAgent.voiceReview == nil && retry.filmDubbingOffer(basketID:nil) == nil,
                      "stale preparation refused: \(option)")
            } else {
                if option == "failed again" {
                    var fail = b
                    fail.mode = .unavailable
                    HTTP.script([fail])
                }
                let run = Task { await retry.continueFilmDubbing(ticket.id) }
                for _ in 0..<800 where retry.filmAgent.voiceReview == nil { try await Task.sleep(nanoseconds:10_000_000) }
                let next = try retry.filmAgent.voiceReview.unwrap()
                retry.answerFilmVoice(next.id,approved:option == "failed again")
                await run.value
                check(HTTP.calls == (option == "failed again" ? 1 : 0) && retry.filmDubbingHold == nil &&
                      retry.filmDubbingOffer(basketID:nil) == nil && retry.commits == 0,
                      "one bounded retry is consumed even when declined or interrupted: \(option)")
            }
        }
        let custom = AppModel()
        _ = try await partial(custom,assets:.init(decorate:{ _,_ in [] }))
        check(custom.filmDubbingHold == nil && HTTP.calls == 2,"custom/staged pipeline cannot replay ephemeral media")
        // The already generated visual board is a different paid service.
        // Reuse it exactly; a speech resume may not reissue even an identical
        // storyboard or artwork request.
        let visual = AppModel()
        visual.plannerKind = .cloud
        visual.cloudBaseURL = "https://example.invalid/reverse-shot"
        let earlier = "The lights went out."
        let next = "Look behind the gate."
        let fixture = ReverseShotFixture.self
        let prompt = fixture.prompt
            .replacingOccurrences(of:"8秒，",with:"8秒，用小米 MiMo 配音，")
            .replacingOccurrences(of:fixture.lines[0],with:earlier)
            .replacingOccurrences(of:fixture.lines[1],with:next)
            .replacingOccurrences(of:fixture.lines[2],with:earlier)
        let brief = try DirectorRequest.agentFilmBrief(prompt).unwrap()
        FilmFixture.reset()
        HTTP.script([.init(text:earlier,voice:"Chloe",hz:380),.init(text:next,voice:"Dean",hz:680,mode:.unavailable)])
        let (drawing,approve) = try await launch(visual,brief)
        let left = approve.lines[0].actor, right = approve.lines[1].actor
        let shared = try approve.rows(choices:[left:"Chloe",right:"Chloe"]).unwrap()
        check(approve.requests(for:shared) == 2 &&
              approve.requests(for:shared.map { .init(text:earlier,voice:$0.voice,role:$0.role,frames:$0.frames) }) == 1,
              "explicitly selecting a shared voice recomputes exact-text/voice scope, not a fixed per-role charge")
        visual.answerFilmVoice(approve.id,approved:true,choices:[left:"Chloe",right:"Dean"])
        await drawing.value
        visual.chatBusy = false
        let storyboard = FilmFixture.calls
        let ready = try visual.filmDubbingOffer(basketID:nil).unwrap()
        // board, semantic review, one set and two drawings
        check(storyboard.count == 5 && storyboard.allSatisfy { !$0.contains(earlier) && !$0.contains(next) },
              "one visual board and two drawings, never a dialogue body (calls \(storyboard.count)): \(visual.filmAgent.steps)")
        HTTP.script([.init(text:next,voice:"Dean",hz:680)])
        let continuing = Task { await visual.continueFilmDubbing(ready.id) }
        for _ in 0..<800 where visual.filmAgent.voiceReview == nil { try await Task.sleep(nanoseconds:10_000_000) }
        let again = try visual.filmAgent.voiceReview.unwrap()
        check(again.maximumRequests == 1 && FilmFixture.calls == storyboard && HTTP.calls == 0,
              "fresh authorization does not redraw an already approved scene")
        visual.answerFilmVoice(again.id,approved:true)
        await continuing.value
        let finalNames = visual.project.audioArrangement?.fileClips.map(\.source.displayName)
        check(visual.commits == 1 && HTTP.calls == 1 && FilmFixture.calls == storyboard &&
              finalNames == ["小米 MiMo · Chloe · 林舟台词 · 镜2","小米 MiMo · Dean · 阿洛台词 · 镜3",
                             "小米 MiMo · Chloe · 林舟台词 · 镜4"] &&
              visual.filmAgent.steps.contains { $0.contains("正反打") && $0.contains("镜 2、3、4") },
              "continuation preserves the exact edited casting and shot/reverse-shot staging: \(visual.notes)")

        let staleApproval = AppModel()
        _ = try await partial(staleApproval)
        let staleOffer = try staleApproval.filmDubbingOffer(basketID:nil).unwrap()
        HTTP.script([])
        let waiting = Task { await staleApproval.continueFilmDubbing(staleOffer.id) }
        for _ in 0..<800 where staleApproval.filmAgent.voiceReview == nil { try await Task.sleep(nanoseconds:10_000_000) }
        let staleReview = try staleApproval.filmAgent.voiceReview.unwrap()
        staleApproval.miMoAPIKey = "different-open-platform-key"
        staleApproval.answerFilmVoice(staleReview.id,approved:true)
        await waiting.value
        check(HTTP.calls == 0 && staleApproval.filmDubbingHold == nil && staleApproval.commits == 0 &&
              staleApproval.filmAgent.failure?.contains("设置已变更") == true,
              "rotated non-empty secret invalidates even the fresh pending retry approval immediately before HTTP")
        let expires = AppModel()
        _ = try await partial(expires)
        let heldExpiry = try expires.filmDubbingHold.unwrap()
        expires.filmDubbingHold = .init(expires:ContinuousClock.now.advanced(by:.seconds(6)),
            epoch:heldExpiry.epoch,task:heldExpiry.task,revision:heldExpiry.revision,configuration:heldExpiry.configuration,
            voiceConfiguration:heldExpiry.voiceConfiguration,request:heldExpiry.request,draft:heldExpiry.draft,
            usesCloud:heldExpiry.usesCloud,origin:heldExpiry.origin,script:heldExpiry.script,mouths:heldExpiry.mouths,
            eyeGuides:heldExpiry.eyeGuides,lines:heldExpiry.lines,pcm:heldExpiry.pcm)
        let ephemeral = try expires.filmDubbingOffer(basketID:nil).unwrap()
        HTTP.script([])
        let expiring = Task { await expires.continueFilmDubbing(ephemeral.id) }
        for _ in 0..<500 where expires.filmAgent.voiceReview == nil { try await Task.sleep(nanoseconds:10_000_000) }
        let expiredReview = try expires.filmAgent.voiceReview.unwrap()
        // Do not answer. The timer, not a UI dismissal, must release the PCM.
        await expiring.value
        expires.answerFilmVoice(expiredReview.id,approved:true)
        check(!expires.filmAgent.isRunning && expires.filmDubbingHold == nil && expires.filmAgent.voiceReview == nil &&
              expires.commits == 0 && HTTP.calls == 0,"expiry closes an unattended confirmation and revokes stale retry")
        FilmFixture.reset()
        HTTP.reset()
        print("PASS resumable MiMo \(checks-initial) · selected per-role presets, frozen resume plan, retained verified PCM, seven negative retry guards")
    }
}

private extension Optional {
    func unwrap() throws -> Wrapped {
        guard let value = self else { throw DirectionFailure("Missing test value") }
        return value
    }
}
