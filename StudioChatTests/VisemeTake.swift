import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

#if ANIMUSE_CONTROLLER_HOST
private final class VisemeTransport: URLProtocol {
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() { fatalError("literal viseme data must not reach a model request") }
    override func stopLoading() {}
}

extension StudioChatTests {
    @MainActor static func visemeTakeChat() async throws {
        let priorTotal = total, priorFailures = failures.count
        var p = Project(name:"Timecoded dialogue")
        p.duration = 2; p.canvasWidth = 120; p.canvasHeight = 80
        try p.setFrameRate(numerator:24_000,denominator:1001)
        let clock = p.frameClock
        func actor(_ name: String, x: Double) -> [Layer] {
            var mouth = Layer(name:name,kind:.switchLayer,order:Int(x),tags:["mouth"])
            let children = ["闭口","轻开","张口","咧嘴","圆唇"].enumerated().map { i, n in
                let s = VectorShape(fillHex:i == 4 ? "#2468FA" : i == 2 ? "#FA6824" : "#111111",
                                    commands:Shapes.circle(center:Vec2(x,40),r:3+2*Double(i)))
                let art = VectorArt(shapes:[s])
                return Layer(name:n,kind:.vector,parentID:mouth.id,order:i,art:art,bounds:art.bounds)
            }
            mouth.childIDs = children.map(\.id)
            mouth.anim.switchIndex.defaultValue = 1
            for (f,v): (Int,Double) in [(2,3), (5,0), (15,1), (30,2)] {
                mouth.anim.switchIndex.setKey(time:clock.seconds(f),value:v,easing:.linear)
            }
            return [mouth]+children
        }
        let a = actor("阿岚口型",x:30), b = actor("阿河口型",x:90)
        p.layers = a+b
        var mix = AudioArrangement()
        let clip = AudioArrangement.Clip(source:AudioTrack(fileName:"al.wav",displayName:"第 1 句",duration:1),
                  start:5203.0/48000,trimIn:2401.0/48000,length:30001.0/48000)
        let other = AudioArrangement.Clip(source:AudioTrack(fileName:"river.wav",displayName:"第 1 句",duration:1),
                   start:41_000.0/48000)
        mix.clips = [clip,other]
        p.audioArrangement = mix
        p.audio = AudioTrack(fileName:"master.wav",displayName:"母带",duration:2)
        try ProjectFile.validate(p)

        let vm = AppModel()
        vm.project = p
        vm.plannerKind = .cloud
        vm.cloudAPIKey = "fixture-key"; vm.cloudModel = "fixture"; vm.cloudBaseURL = "https://example.invalid/v1"
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [VisemeTransport.self]
        let session = URLSession(configuration:config)
        defer { session.invalidateAndCancel() }
        vm.taskTestPlanner = CloudPlanner(baseURL:vm.cloudBaseURL,apiKey:vm.cloudAPIKey,model:vm.cloudModel,
                                          provider:.openAI,session:session)
        let binding = "导入干声口型 阿岚口型｜片段 " + clip.id.uuidString + "｜"
        let literal = binding + "3204-11212:4,11212-19221:2,19221-27228:0"
        func samples(_ p: Project, _ mouth: Layer, range: Range<Int> = 0..<48) -> [Int] {
            range.map { Int(p.layer(mouth.id)!.anim.switchIndex.value(at:p.frameClock.seconds($0))) }
        }
        func idle(_ note: String, _ source: Project) {
            check(vm.pendingStudioReview == nil && vm.project == source && vm.lookupCount == 0 && vm.exportRequests.isEmpty,note)
        }
        await vm.sendChat("Agent：检查干声口型")
        let readout = vm.chatMessages.last?.text ?? ""
        check(readout.contains(clip.id.uuidString) && readout.contains(other.id.uuidString) &&
              readout.contains("[2401,32402)") && readout.contains("4=圆唇") &&
              !readout.contains(".wav"),"dry-take inspection resolves duplicate labels by ID, no path")
        for bad in [
            binding+"2400-11212:4",            // outside original trim
            binding+"3204-11212:5",            // invalid native slot
            binding+"3204-11212:4,11211-27228:0", // overlap
            binding+"3204-11212:4,11213-27228:0", // omitted silence/gap
            binding+"3204-3205:4,3205-3206:2", // no sample frame for second cue
            binding+"03204-11212:4",          // non-canonical integer
            binding+"3204-11212:4；导出视频",   // no second operation
            "Agent：导入干声口型 不能出网",
            "制作流程：大纲；" + literal,
            literal.replacingOccurrences(of:clip.id.uuidString,with:UUID().uuidString),
            literal.replacingOccurrences(of:"阿岚口型",with:"阿兰口型")
        ] {
            await vm.sendChat(bad)
            idle("rejected dry-take request stays local: " + bad,p)
        }
        await vm.sendChat("预演：Agent：" + literal)
        guard let cancelled = vm.pendingStudioReview else { return check(false,"missing viseme review") }
        check(vm.project == p && cancelled.summary.joined().contains(clip.id.uuidString) &&
              cancelled.summary.joined().contains("[11212,19221) → 帧 [7,12)") &&
              cancelled.summary.joined().contains("[19221,27228) → 帧 [12,15)") &&
              cancelled.initialTime == clock.seconds(3),"review binds exact source, mouth, dry sample ranges and display frame")
        vm.finishStudioReview(cancelled,apply:false)
        idle("cancelled review has no effects",p)
        await vm.sendChat(literal)
        guard let stale = vm.pendingStudioReview else { return check(false,"missing review for stale test") }
        vm.changed()
        vm.finishStudioReview(stale,apply:true)
        idle("stale revision failed closed",p)
        await vm.sendChat("Agent：" + literal)
        guard let review = vm.pendingStudioReview else { return check(false,"missing final viseme review") }
        vm.finishStudioReview(review,apply:true)
        vm.finishStudioReview(review,apply:true)
        let expected = samples(p,a[0]).enumerated().map { frame, old in
            (3..<7).contains(frame) ? 4 : (7..<12).contains(frame) ? 2 : (12..<15).contains(frame) ? 0 : old
        }
        check(samples(vm.project,a[0]) == expected,"all 48 emitted frame samples, exact rational cut boundaries")
        check(samples(vm.project,b[0]) == samples(p,b[0]),"second actor never modified")
        check(vm.project.audioArrangement == p.audioArrangement && vm.project.audio == p.audio,"dry tracks and master are untouched")
        check(!vm.isPlaying && vm.currentTime == clock.seconds(3) && vm.lookupCount == 0,"review seeks changed picture without transport or cloud")
        let opened = try ProjectFile.decode(JSONEncoder().encode(vm.project))
        check(samples(opened,a[0]) == expected && samples(opened,b[0]) == samples(p,b[0]),"reopened editable Switch holds")
        check(opened.layer(a[0].id)?.anim.switchIndex.keys.first(where:{ $0.time == clock.seconds(15) }) ==
              a[0].anim.switchIndex.keys.first(where:{ $0.time == clock.seconds(15) }),"right-edge legacy key identity survives")
        let once = vm.revision
        await vm.sendChat(literal)
        idle("same import is no-op",opened)
        check(vm.revision == once,"no second undo entry")
        vm.undo()
        idle("single undo restores exact project and sound references",p)

        // New review does not use the other voice solely because its label is
        // identical. Change the project through one ordinary conflicting edit.
        var stretched = p
        stretched.audioArrangement?.clips[0].stretchedSamples = 40_000
        vm.project = stretched
        await vm.sendChat(literal)
        idle("stretched take cannot be treated as unwarped source",stretched)
        for why in ["muted","interpolation"] {
            var blocked = p
            if why == "muted" { blocked.layers[0].anim.switchIndex.muted = true }
            else { blocked.layers[0].switchChildInterpolation = true }
            vm.project = blocked
            await vm.sendChat(literal)
            idle("does not alter non-hold mouth channel: " + why,blocked)
        }
        let bad = StudioVisemeTake.id
        check(!StudioWork.presets.contains(bad) && !StudioProduction.edits.contains(bad) &&
              !StudioSuite.edits.contains(bad),"private timed import absent from all cloud edit registries")
        if let path = ProcessInfo.processInfo.environment["ANIMUSE_VISEME_TAKE_EVIDENCE"] {
            let dir = URL(fileURLWithPath:path,isDirectory:true)
            try FileManager.default.createDirectory(at:dir,withIntermediateDirectories:true)
            try JSONEncoder().encode(opened).write(to:dir.appendingPathComponent("Edited.animuse"))
            try JSONEncoder().encode(p).write(to:dir.appendingPathComponent("Before.animuse"))

            // Synthetic stereo-safe dry tones; independent visual fixtures
            // carry editorial timing labels, not made-up phonetic inference.
            var tones: [String:[Float]] = [:]
            for (file,hz) in [("al.wav",431.0),("river.wav",557.0)] {
                let wave = (0..<48_000).map { Float(0.15*sin(2*Double.pi*hz*Double($0)/48_000)) }
                tones[file] = wave
                try VoiceSamples.writeWAV(dir.appendingPathComponent(file),samples:wave,sampleRate:48_000)
            }
            let mastered = try AudioMixEngine.render(mix,duration:opened.duration) { track,range,put in
                let rendered = range.flatMap { [tones[track.fileName]![$0],tones[track.fileName]![$0]] }
                try put(rendered)
            }
            let master = dir.appendingPathComponent("master.wav")
            try mastered.write(to:master)
            let pack = dir.appendingPathComponent("Edited.animuse-pack")
            try ProjectPack.save(opened,audioURL:master,to:pack)
            let revisedArchive = try ProjectPack.loadSources(Data(contentsOf:pack))
            check(revisedArchive.project == opened && revisedArchive.sources.count == 2 &&
                  revisedArchive.audio == (try? Data(contentsOf:master)),"native pack retains exact dry stem and published PCM")
            for (filename,project) in [("Before.html",p),("Edited.html",revisedArchive.project)] {
                let html = HTMExport.encode(project:project,audio:revisedArchive.audio,audioMime:"audio/wav",
                                            options:.init(everySourceFrame:true))
                try html.write(to:dir.appendingPathComponent(filename),atomically:true,encoding:.utf8)
            }
        }
        print("Dubbing viseme take: \(total-priorTotal) checks, \(failures.count-priorFailures) failures")
    }
}
#endif
