import Foundation
#if os(Linux)
func autoreleasepool<T>(_ work:() throws -> T) rethrows -> T { try work() }
#endif

// Actual AppModel+MixedDelivery, MixedDelivery.write, FilmMaster selection,
// FrameDelivery and ZipWriter run unchanged. Linux substitutes Cairo + FFmpeg
// for Metal + AVFoundation, not a signature or byte placeholder.
enum ProjectStore {
    static let exportsDirectory = URL(fileURLWithPath:CommandLine.arguments[2],isDirectory:true)
    static let scene = URL(fileURLWithPath:CommandLine.arguments[1])
    static func audioURL(fileName:String) -> URL? { scene }
}
struct CLIProblem: LocalizedError {
    let text:String
    init(_ text:String) { self.text = text }
    var errorDescription:String? { text }
}
enum ExportError: Error { case noRenderer, renderFailed, noAudioFile, setupFailed(String) }
enum BatchRenderProblem: Error { case badMedia }
struct StudioHandoff {
    enum Kind { case renderPlan(MovieBatchPlan), unrelated }
    var kind:Kind
    let epoch:UUID, revision:Int
    func matches(epoch:UUID, revision:Int) -> Bool { self.epoch == epoch && self.revision == revision }
}
@MainActor final class AppModel {
    struct RenderQueue { var isRunning = false }
    var renderQueue = RenderQueue()
    var pendingStudioHandoff:StudioHandoff?
    var exportTask: Task<Void, Never>?
    var speechTask: Task<Void, Never>?
    var exportEpoch = UUID(), documentEpoch = UUID(), revision = 1
    var exportProgress: Double?
    var exportResult: URL?
    var exportMessage: String?
    var isRecording = false, filmInstallationInProgress = false, inputActive = false, baking = false
    var project = Project()
    func showToast(_ message: String, error: Bool = false) {}
    func finishStudioHandoff(_ p:StudioHandoff,confirm:Bool) { pendingStudioHandoff = nil }
}

struct BatchMovie {
    struct Spec {
        let frames:Int, hasAudio:Bool, fps:Int, denominator:Int
    }
    let url:URL
    let spec:Spec
}
struct BatchRenderSettings { var includeAudio:Bool }
enum NativeFilmMaster {
    static func render(project:Project,settings:BatchRenderSettings,directory:URL,
                       progress:@escaping MixedDelivery.Progress) async throws -> BatchMovie {
        guard let m = project.filmMaster, m.cuts.count == 1, let span = m.cuts.first, span.source == 0 else {
            throw BatchRenderProblem.badMedia
        }
        let source = try FrameBatchPlan.loadSource(ProjectStore.scene)
        let spec = try MovieBatchPlan(project:source.project,first:span.start,last:span.start+span.count-1,scale:1,
                                      audio:settings.includeAudio)
        let renderer = try MovieHost(source:source,plan:spec)
        let url = directory.appendingPathComponent("Proof.mp4")
        try renderer.write(to:url)
        progress(1)
        return BatchMovie(url:url,spec:.init(frames:span.count,hasAudio:spec.audio,
                                               fps:spec.clock.nominal,denominator:spec.clock.denominator))
    }
}
final class Renderer {
    static func make() -> Renderer? { Renderer() }
    private var source:Project?
    func prepare(project:Project,streamingShotAssets:Bool) { precondition(streamingShotAssets); source = project }
    func renderBGRA(project:Project,time:Double,width:Int,height:Int) -> [UInt8]? {
        precondition(project == source)
        return try? FilmExposureRenderer.render(project:project,time:time,width:width,height:height,sample:SVGHost.pixels)
    }
}

@main enum Controller {
    @MainActor static func main() async throws {
        let fm = FileManager.default
        let work = ProjectStore.exportsDirectory
        try fm.createDirectory(at:work,withIntermediateDirectories:true)
        let model = AppModel()
        let source = try FrameBatchPlan.loadSource(ProjectStore.scene)
        model.project = source.project
        // Existing saved master is unrelated; keep it completely untouched.
        try model.project.masterInsert(source:0,start:20,count:2,at:0,scene:"Original")
        let baseline = model.project
        let p = try MovieBatchPlan(project:model.project,first:2,last:37,scale:1,audio:true)
        let gate = StudioHandoff(kind:.renderPlan(p),epoch:model.documentEpoch,revision:model.revision)
        model.pendingStudioHandoff = gate
        model.revision += 1
        precondition((try? model.startMixedDelivery(p)) == nil)
        model.revision -= 1
        model.isRecording = true
        precondition((try? model.startMixedDelivery(p)) == nil)
        model.isRecording = false
        model.renderQueue.isRunning = true
        precondition((try? model.startMixedDelivery(p)) == nil)
        model.renderQueue.isRunning = false
        model.pendingStudioHandoff?.kind = .unrelated
        precondition((try? model.startMixedDelivery(p)) == nil)
        model.pendingStudioHandoff = gate
        let silent = try MovieBatchPlan(project:model.project,first:2,last:37,scale:1,audio:false)
        precondition((try? model.startMixedDelivery(silent)) == nil)
        precondition(model.exportTask == nil)
        let epoch = try model.startMixedDelivery(p)
        let workItem = model.exportTask!
        precondition(model.pendingStudioHandoff == nil && model.exportEpoch == epoch)
        precondition((try? model.startMixedDelivery(p)) == nil)
        await workItem.value
        guard let zip = model.exportResult else { fatalError(model.exportMessage ?? "missing ZIP") }
        let entries = try ZipReader.read(Data(contentsOf:zip))
        precondition(entries.map(\.name) == ["Cut.mp4","First.jpg","Last.tiff","Jobs.json"])
        let manifest = try p.manifest()
        precondition(String(decoding:entries[3].data,as:UTF8.self) == manifest)
        precondition(model.project == baseline && model.exportTask == nil && model.exportProgress == nil)
        try fm.moveItem(at:zip,to:work.appendingPathComponent("Delivery.zip"))
        model.exportResult = nil
        model.pendingStudioHandoff = gate
        _ = try model.startMixedDelivery(p)
        let cancelled = model.exportTask!
        cancelled.cancel()
        await cancelled.value
        precondition(model.exportResult == nil && model.exportTask == nil)
        let contents = try fm.contentsOfDirectory(atPath:work.path)
        precondition(contents == ["Delivery.zip"])
        try await streamZip(work)
        for (kind,withAudio) in [("svg",true),("tiff16",false)] {
            var request = withAudio ? p : silent
            request.chunk = 13
            request.companion = kind
            model.pendingStudioHandoff = StudioHandoff(kind:.renderPlan(request),epoch:model.documentEpoch,revision:model.revision)
            var tampered = request
            tampered.chunk = 14
            precondition((try? model.startMixedDelivery(tampered)) == nil)
            tampered = request; tampered.companion = ""
            precondition((try? model.startMixedDelivery(tampered)) == nil)
            _ = try model.startMixedDelivery(request)
            guard let job = model.exportTask else { fatalError("No segmented job") }
            await job.value
            guard let url = model.exportResult else { fatalError(model.exportMessage ?? "missing segmented ZIP") }
            let parts = try ZipReader.read(Data(contentsOf:url))
            let manifest = try request.manifest()
            precondition(parts.count == 42 && parts.last?.name == "Jobs.json" &&
                         String(decoding:parts.last!.data,as:UTF8.self) == manifest)
            precondition(model.project == baseline && model.exportTask == nil && model.exportProgress == nil)
            try fm.moveItem(at:url,to:work.appendingPathComponent("Cuts-"+kind+".zip"))
            model.exportResult = nil
        }
        var invalid = p
        invalid.chunk = -1
        precondition((try? MixedDelivery.master(baseline,plan:invalid)) == nil)
        invalid.chunk = 3; invalid.companion = "../"
        precondition((try? MixedDelivery.master(baseline,plan:invalid)) == nil)
        // Inject a failure on cut 2, after cut 1 has already been streamed.
        // No partial ZIP or temporary file should escape the transaction.
        var replay = p; replay.chunk = 13
        var attempts = 0
        let refused = work.appendingPathComponent("Refused.zip")
        do {
            try await MixedDelivery.write(project:baseline,plan:replay,to:refused,movie:{ draft,_,folder,_ in
                attempts += 1
                if attempts == 2 { throw BatchRenderProblem.badMedia }
                let url = folder.appendingPathComponent("Partial.mp4")
                try Data("sentinel-for-rollback".utf8).write(to:url)
                return url
            },still:{ _,_,_,_ in preconditionFailure("no proofs before all cuts") },progress:{ _ in })
            preconditionFailure("expected injected failure")
        } catch BatchRenderProblem.badMedia {}
        let after = try fm.contentsOfDirectory(atPath:work.path).sorted()
        precondition(attempts == 2 && after == ["Cuts-svg.zip","Cuts-tiff16.zip","Delivery.zip"])
        print("PASS 2 segmented mixed archives, 3 MP4 cuts and 36 companion frames each, tamper guard and cut-2 rollback.")
        print("PASS mixed AppModel export: stale/busy/tampered proposal refusals, three media + JSON, EDL unchanged, replay refused, cancellation cleanup. Apple codecs replaced by production desktop Cairo/FFmpeg.")
    }

    static func streamZip(_ work:URL) async throws {
        let fm = FileManager.default
        let data = Data((0..<(1024*1024+123)).map { UInt8(truncatingIfNeeded:$0) })
        let input = work.appendingPathComponent("Large.bin")
        try data.write(to:input)
        defer { try? fm.removeItem(at:input) }
        let url = work.appendingPathComponent("Stream.zip")
        let archive = try ZipWriter(url:url)
        try archive.add(name:"Head",data:Data("head".utf8))
        var blocks = 0
        try archive.add(name:"Body",streaming:input) { _ in blocks += 1 }
        try archive.add(name:"Tail",data:Data("tail".utf8))
        try archive.finish()
        let entries = try ZipReader.read(Data(contentsOf:url))
        precondition(blocks == 5 && entries[1].data == data && entries[2].data == Data("tail".utf8))
        try fm.removeItem(at:url)
        let heartbeat = Task {
            let interrupted = try ZipWriter(url:url)
            try interrupted.add(name:"Good",data:Data("OK".utf8))
            do {
                try interrupted.add(name:"Cancelled",streaming:input) { _ in withUnsafeCurrentTask { $0?.cancel() } }
                preconditionFailure()
            } catch is CancellationError {}
            try interrupted.add(name:"Tail",data:Data("more".utf8))
            try interrupted.finish()
        }
        try await heartbeat.value
        let again = try ZipReader.read(Data(contentsOf:url))
        precondition(again.map(\.name) == ["Good","Tail"] && String(decoding:again[1].data,as:UTF8.self) == "more")
        try fm.removeItem(at:url)
        print("PASS streamed ZIP32: 1 MiB + 123 bytes, 5 chunks, CRC, cancelled member rollback, subsequent intact member.")
    }
}
