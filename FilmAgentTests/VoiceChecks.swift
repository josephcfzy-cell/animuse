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
    enum Mode { case allow, deny, tooLong, pending }
    static let testKey = "sk-" + UUID().uuidString
    static let phrase = "小灯，跟我来！"
    private static let lock = NSLock()
    private static var mode = Mode.allow
    private static var count = 0
    static var calls: Int { lock.withLock { count } }
    static func reset(_ next: Mode = .allow) { lock.withLock { count = 0; mode = next } }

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
        precondition(payload["audio"] as? [String:String] == ["voice":"茉莉","format":"wav"])
        precondition(payload["messages"] as? [[String:String]] == [["role":"assistant","content":Self.phrase]])
        let mode = Self.lock.withLock { Self.count += 1; return Self.mode }
        if mode == .pending { return }
        let data: Data
        if mode == .deny {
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
                samples[i] = Float(amp * sin(2 * .pi * 440 * Double(i) / 24_000))
            }
            let wav = try! VoiceSamples.encodeWAV(samples,sampleRate:24_000,channels:1)
            let choice:[String:Any] = ["finish_reason":"stop","message":["audio":["data":wav.base64EncodedString()]]]
            data = try! JSONSerialization.data(withJSONObject:["choices":[choice]])
        }
        let response = HTTPURLResponse(url:request.url!,statusCode:mode == .deny ? 401 : 200,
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
        throw DirectionFailure("no review after \(checks) checks: \(vm.notes)")
    }

    static func voiceChecks() async throws {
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
                  HTTP.calls == 0 && FilmFixture.calls.isEmpty && FilmAgentStory.requiresOffline(vm.chatDraft),
                  "offline rejects both transports and preserves the retry opt-out: \(suffix)")
        }
        let missing = AppModel()
        missing.miMoAPIKey = ""; missing.plannerKind = .cloud
        await missing.runConversationFilm(.init(brief:prompt),protocolClass:FilmFixture.self)
        check(missing.commits == 0 && missing.filmAgent.failure?.contains("密钥") == true &&
              FilmFixture.calls.isEmpty && HTTP.calls == 0,"no spend without speech credentials")
        let preview = AppModel()
        await preview.runConversationFilm(.init(brief:prompt),assets:.init(previewOnly:true))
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
        let lead = try FilmAgentStory.prepareSpeaker("小狐狸",localLead:false,device:false,drawnMouths:nil,in:&duet)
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
        check(reopened.project == p && reopened.audio == masterBytes && reopened.sources[stem.lastPathComponent] == stemBytes &&
              bytes.range(of:Data(HTTP.testKey.utf8)) == nil && bytes.range(of:Data(HTTP.phrase.utf8)) == nil,
              "pack reopens with PCM sources and editable switches, no key or phrase")
        print("Voice proof · \(open)/144 voiced frames · \(clips.count) dry WAV + \(p.audioArrangement!.clips.count-1) local score clips · stereo 48 kHz · offline HTTP tones")

        HTTP.reset()
        let system = AppModel()
        await system.runConversationFilm(.init(brief:"做一段六秒机器人动画，主角台词：「一路有光」"))
        check(system.commits == 1 && HTTP.calls == 0 && system.project.layers.contains { $0.tags.contains("mouth") } &&
              system.project.audioArrangement?.fileClips.first?.source.displayName == "本机主角台词",
              "a saved key alone never selects Xiaomi \(system.notes)")
        let incompatible = AppModel()
        let plate = Layer(name:"自带素材",kind:.vector,art:VectorArt(shapes:[.init(fillHex:"#343745",commands:Shapes.circle(center:Vec2(100,100),r:30))]),
                          bounds:Rect(minX:70,minY:70,maxX:130,maxY:130))
        var old = Project(name:"保留")
        old.layers = [plate]
        await incompatible.runConversationFilm(.init(brief:prompt),assets:.init(source:old,actorIDs:[plate.id]))
        check(incompatible.commits == 0 && HTTP.calls == 0 && incompatible.filmAgent.failure?.contains("口型") == true,
              "incompatible uploaded artwork rejected before charge \(incompatible.notes)")
        let offscreen = AppModel()
        offscreen.plannerKind = .cloud
        let (remote,approval) = try await launch(offscreen,"生成6秒小狐和海獭的动画，小米配音：「" + HTTP.phrase + "」")
        check(FilmFixture.calls.count == 3 && FilmFixture.calls.allSatisfy { !$0.contains(HTTP.phrase) && !$0.contains(HTTP.testKey) },
              "storyboard and drawings never receive the speech line or TTS key")
        offscreen.answerFilmVoice(approval.id,approved:true)
        await remote.value
        check(offscreen.commits == 1 && HTTP.calls == 1 && !offscreen.project.layers.contains { $0.tags.contains("mouth") },
              "off-camera narration does not animate an unrelated actor")

        HTTP.reset(); FilmFixture.reset()
        let cloudLead = AppModel()
        cloudLead.plannerKind = .cloud
        let promptLead = "生成6秒小狐和海獭的动画，小米主角台词：「" + HTTP.phrase + "」"
        let (cloudJob,cloudReview) = try await launch(cloudLead,promptLead)
        check(cloudReview.lead && FilmFixture.calls.count == 3 && FilmFixture.calls.filter({$0.contains("mouths")}).count == 1 &&
              FilmFixture.calls.allSatisfy({ !$0.contains(HTTP.phrase) }),"only lead receives lip pose schema, not the actual text")
        cloudLead.answerFilmVoice(cloudReview.id,approved:true)
        await cloudJob.value
        let mouths = cloudLead.project.layers.filter { $0.tags.contains("mouth") && $0.kind == .switchLayer }
        check(HTTP.calls == 1 && cloudLead.commits == 1 && mouths.count == 1 && mouths.first?.name == "小狐 · 口型" &&
              mouths.first?.childIDs.count == 4,"editable model-drawn lips, one wire request \(cloudLead.notes)")
        HTTP.reset(); FilmFixture.reset()
        let badJaw = AppModel()
        badJaw.plannerKind = .cloud; badJaw.cloudBaseURL = "https://example.invalid/bad-mouth"
        await badJaw.runConversationFilm(.init(brief:promptLead),protocolClass:FilmFixture.self)
        check(FilmFixture.calls.count == 3 && HTTP.calls == 0 && badJaw.commits == 0 &&
              badJaw.filmAgent.failure?.contains("口型") == true,
              "invalid lip art stops after one planning correction and before speech approval")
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
        check(vm.commits == 1 && FilmFixture.calls.count == 3 && MiMoOfflineProtocol.calls == 0 &&
              vm.filmAgent.steps.filter { $0.contains(Timing.Source.phones.rawValue) }.count == 3 &&
              !FilmFixture.calls.contains(where:{ $0.contains("乌，马") || $0.contains("马，乌") }) &&
              (vm.outputFolder == nil || vm.filmAgent.outputURL != nil && vm.filmAgent.failure == nil),
              "marker-aware actual film runner and private dialogue \(vm.notes) \(vm.filmAgent.steps)")
        let folder = ProjectStore.audioDirectory
        let package = folder.appendingPathComponent("test-mandarin.animuse-pack")
        let mix = folder.appendingPathComponent(vm.project.audio!.fileName)
        try ProjectPack.save(vm.project,audioURL:mix,to:package,sourceDirectory:folder)
        let bytes = try Data(contentsOf:package)
        let reopened = try ProjectPack.loadSources(bytes)
        let p = reopened.project, clip = p.audioArrangement!.fileClips
        check(p == vm.project && clip.count == 3 && reopened.sources.count == 3 &&
              bytes.range(of:Data("马，乌".utf8)) == nil && bytes.range(of:Data("乌，马".utf8)) == nil,
              "editable pack carries dry sources but no transcript")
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
