import Foundation
#if canImport(Combine)
import Combine
#else
protocol ObservableObject: AnyObject {}
@propertyWrapper struct Published<T> { var wrappedValue:T }
#endif

enum ProjectStore {
    static var root: URL { URL(fileURLWithPath:CommandLine.arguments[1]) }
    static var audioDirectory: URL { root.appendingPathComponent("audio") }
}
struct ProductionTrace { func begin(_ text: String,route: String) {} }
enum PlannerKind { case builtin, cloud }
@MainActor final class AppModel {
    enum Selection { case none, layer(UUID) }
    struct Queue { var isRunning = false }
    var project = Project(), documentEpoch = UUID(), activeChatSessionID = UUID(), currentTime = 0.0, revision = 0
    var isRecording = false, filmInstallationInProgress = false, isPlanning = false
    var pendingStudioReview: Int?, speechTask: Int?, exportTask: Int?
    var renderQueue = Queue(), inputActive = false, baking = false, drag: Int?, strokePoints = [Vec2]()
    var pendingStudioHandoff: Int?, chatDirector: DirectorRequest?
    var chatBusy = false, chatDraft = "", keyboardDismissRequest = 0, chatMessages = [ChatMessage]()
    var showReplyCard = false, effectivePlannerKind: PlannerKind = .builtin
    var waveform: Int?, audioRequestID = UUID(), speakerChanges = 0
    var selection: Selection = .none, selectedKeys = Set<TimelineKey>(), selectedPoint: Int?
    var history = History(), note = "", briefs = [String](), films = [Project]()
    var chatCloudScope = UUID(), filmConfigurationID = UUID(), miMoConfigurationVersion = UUID()
    var failSave = false
    var lastFilmWasLocal = false
    func pause() {}
    func fitView() {}
    func attachAudioPlayer() { speakerChanges += 1 }
    func changed() { revision += 1 }
    func endMediaWatch() {}
    func assistantNote(_ s: String) { chatMessages.append(.init(role:.assistant,text:s)); note = s }
    func showToast(_ s:String,error:Bool = false) { note = s }
    func createDocument(_ p: Project) -> Bool {
        guard !failSave else { return false }
        project = p; documentEpoch = UUID(); revision += 1
        return true
    }
    var tableRequests: [(String,Data)] = []
    enum TableBoundary: LocalizedError { case badCommand }
    func stageConversationSwitchTable(_ raw: String, bytes: Data) throws {
        guard raw.hasPrefix("Agent：导入口型切换表 ") else { throw TableBoundary.badCommand }
        tableRequests.append((raw,bytes)); pendingStudioReview = 1
    }
    func sendChat(_ text: String) async { briefs.append(text) }
    // No fake export or cloud call. Run the host storyboard (StockStory stands
    // in for the removed offline generator), the native layer/camera builder
    // and the submitted attachment compositor in this host.
    func runConversationFilm(_ request: DirectorRequest, assets: FilmAgentAssets) async {
        var committed = false
        defer { assets.finish?(committed) }
        briefs.append(request.brief)
        lastFilmWasLocal = request.localOnly
        do {
            let plan = try FilmAgentStory.VoicePlan.parse(request.brief)
            let seconds = try FilmAgentStory.checkedLength(request)
            var story = try StockStory.script(plan.story,actorIDs:assets.actorIDs,hasBackdrop:assets.hasBackdrop)
            if let timing = try FilmAgentStory.ShotTiming.parse(request.brief) {
                story.board = try timing.apply(story.board)
            }
            story.board = plan.paced(story.board)
            let places = try FilmAgentStory.locations(plan.story,board:story.board)
            let assignments = try FilmAgentStory.plateAssignments(plan.story,locations:places,count:assets.backdropCount)
            // A story without actors is a camera-only film. The stage draws no
            // stock scenery any more: the attachments supply the backdrop.
            var movie = try story.board.cast.isEmpty
                ? StockStory.scenic(story.board,seconds:seconds,hasBackdrop:assets.hasBackdrop,brief:plan.story)
                : DirectorStage.compile(story.board,brief:plan.story,seconds:seconds,sources:story.sources,
                                        original:assets.source ?? project,includeScenery:false)
            if let notes = try assets.decorate?(&movie,assignments), !notes.isEmpty { note = notes.joined(separator:" ") }
            films.append(movie)
            if !assets.previewOnly { committed = createDocument(movie) }
        } catch { note = error.localizedDescription }
    }
}

/// Replace Apple codecs only. Test movies are decoded by FFmpeg from the
/// exact private temp copy passed by the production importer.
extension ChatAttachmentImporter {
    static func png(_ file:Data,_ name:String) throws -> Frame {
        guard file.count > 40, file.prefix(8) == Data([137,80,78,71,13,10,26,10]) else { throw Issue.decode }
        let w = file[16..<20].reduce(0) { $0*256+Int($1) }, h = file[20..<24].reduce(0) { $0*256+Int($1) }
        return Frame(name:name,pngBase64:file.base64EncodedString(),width:Double(w),height:Double(h))
    }
    /// Read the actual video time base, not a six-digit decimal or the
    /// container duration (which can include an audio-only tail).
    private static func videoDuration(_ url:URL) throws -> Double {
        struct Probe:Decodable {
            struct Stream:Decodable { let duration_ts:Int64; let time_base:String }
            let streams:[Stream]
        }
        let run = Process(), pipe = Pipe()
        run.executableURL = URL(fileURLWithPath:"/usr/bin/env")
        run.arguments = ["ffprobe","-v","error","-protocol_whitelist","file","-select_streams","v:0",
                         "-show_entries","stream=duration_ts,time_base","-of","json",url.path]
        run.standardOutput = pipe
        try run.run()
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        run.waitUntilExit()
        guard run.terminationStatus == 0,
              let entry = try JSONDecoder().decode(Probe.self,from:data).streams.first else { throw Issue.decode }
        let parts = entry.time_base.split(separator:"/")
        guard parts.count == 2, let n = Double(parts[0]), let d = Double(parts[1]), n > 0, d > 0
        else { throw Issue.decode }
        return Double(entry.duration_ts) * n / d
    }

    static let apple = Self(still:{ data,name,_ in try png(data,name) },movie:{ url,request in
        let duration = try videoDuration(url)
        let plan = try request.sampling(duration:duration)
        let clock = request.clock, step = plan.hold, limit = plan.limit
        try Task.checkCancellation()
        let target = ProjectStore.root.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at:target,withIntermediateDirectories:false)
        defer { try? FileManager.default.removeItem(at:target) }
        let run = Process()
        run.executableURL = URL(fileURLWithPath:"/usr/bin/env")
        run.arguments = ["ffmpeg","-nostdin","-v","error","-threads","1","-protocol_whitelist","file","-i",url.path,
                         "-vf","fps=\(clock.numerator)/\(clock.denominator * step):round=up",
                         "-frames:v",String(limit),"-threads","1",target.appendingPathComponent("%03d.png").path]
        try run.run(); run.waitUntilExit()
        guard run.terminationStatus == 0 else { throw Issue.decode }
        let frames = try FileManager.default.contentsOfDirectory(at:target,includingPropertiesForKeys:nil)
            .sorted { $0.path < $1.path }.map { try png(Data(contentsOf:$0),"视频") }
        return (frames,duration,duration * clock.rate > Double(limit * step) + 1e-8)
    },artwork:{ _,_,_,_,_ in throw Issue.unsupported }, audioLength:{ file in
        guard let samples = VoiceSamples.readWAV(file,sampleRate:48000,channels:2) else { throw Issue.audio }
        return Double(samples.count)/96000
    },voiceLevels:{ file,clock,duration in
        guard let samples = VoiceSamples.readWAV(file,sampleRate:48000,channels:2),
              var envelope = AudioEnvelope(sampleCount:min(samples.count/2,Int(duration*48000)),sampleRate:48000,fps:clock.rate)
        else { throw Issue.audio }
        for frame in 0..<(samples.count/2) {
            let l = Double(samples[2*frame]), r = Double(samples[2*frame+1])
            envelope.add(power:(l*l+r*r)/2,at:frame)
        }
        return AudioEnvelope.levels(envelope.rms(smoothing:true))
    },render:{ mix,length in
        let output = try AudioMixEngine.render(mix,duration:length) { track,window,feed in
            let file = ProjectStore.audioDirectory.appendingPathComponent(track.fileName)
            guard let samples = VoiceSamples.readWAV(file,sampleRate:48000,channels:2) else { throw Issue.audio }
            try feed(Array(samples[(2*window.lowerBound)..<(2*window.upperBound)]))
        }
        let dest = ProjectStore.audioDirectory.appendingPathComponent(UUID().uuidString + ".wav")
        try output.write(to:dest)
        return (dest,AudioTrack(fileName:dest.lastPathComponent,displayName:"成片",duration:length))
    })
}
