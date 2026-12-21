import Foundation
import Dispatch
#if os(Linux)
import Glibc
#else
import Darwin
#endif

struct CLIProblem: LocalizedError {
    let text: String
    init(_ text: String) { self.text = text }
    var errorDescription: String? { text }
}

@main struct ReelRender {
    static let help = """
    animuse-reel --output NEW_DIRECTORY [options] first.animuse-pack second.animuse-pack ...
      --half       render at half size
      --mute       ignore project audio; loose .animuse with audio requires this option
      --clips      only render separate clips, without a final reel
      --master     render the saved master edit of ONE input with cuts and J/L audio;
                   --half and --mute allowed, not --clips/--segment-seconds
      --recover-cuts  use a private verified picture cache for a master draft;
                   resume with --master --resume and the same input/options
      --segment-seconds N  override project checkpoint interval (1…600; 0 disables)
      --resume     explicitly restore from DIRECTORY after interruption or failure
    Standard: 2…31 matching shots plus a reel, or 1…32 clips with --clips. Reuse
    requires identical input bytes, order and options. Ctrl-C / SIGTERM stops the
    current render. Completed jobs and verified spans survive restart.
    Uses the Swift project/pose engine + Cairo and FFmpeg, not iOS Metal.
    No scripts or external media links. Emits JSON lines. No MP4 is overwritten.
    """

    static func executable(_ name: String) throws -> URL {
        for dir in (ProcessInfo.processInfo.environment["PATH"] ?? "").split(separator: ":") where dir.hasPrefix("/") {
            let url = URL(fileURLWithPath: String(dir)).appendingPathComponent(name)
            if FileManager.default.isExecutableFile(atPath: url.path) { return url }
        }
        throw CLIProblem("Install \(name) in PATH.")
    }

    static func event(_ row: [String: Any]) {
        guard var data = try? JSONSerialization.data(withJSONObject: row, options: .sortedKeys) else { return }
        data.append(10)
        FileHandle.standardOutput.write(data)
    }

    @MainActor static func run(_ args: [String]) async throws {
        var named = true, seen = Set<String>(), inputs = [URL](), folder: URL?
        var interval: Int?
        var it = args.makeIterator()
        while let arg = it.next() {
            if named && arg == "--" { named = false; continue }
            if !named || !arg.hasPrefix("-") { inputs.append(URL(fileURLWithPath: arg)); continue }
            guard seen.insert(arg).inserted else { throw CLIProblem("Repeated option \(arg)") }
            switch arg {
            case "--output":
                guard let path = it.next(), !path.isEmpty, !path.hasPrefix("--") else { throw CLIProblem("Expected directory") }
                folder = URL(fileURLWithPath: path, isDirectory: true)
            case "--segment-seconds":
                guard let value = it.next(), let seconds = Int(value), (0...600).contains(seconds) else {
                    throw CLIProblem("Use --segment-seconds 1…600, or 0 to disable.")
                }
                interval = seconds
            case "--half", "--mute", "--clips", "--resume", "--master", "--recover-cuts": break
            default: throw CLIProblem("Unknown option \(arg)")
            }
        }
        let reel = !seen.contains("--clips"), resume = seen.contains("--resume")
        let master = seen.contains("--master")
        guard let folder else { throw CLIProblem(help) }
        if master {
            guard reel, interval == nil, inputs.count == 1 else { throw CLIProblem(help) }
        } else if seen.contains("--recover-cuts") || !((reel ? 2 : 1)...(reel ? 31 : 32)).contains(inputs.count) {
            throw CLIProblem(help)
        }
        let settings = BatchRenderSettings(includeAudio: !seen.contains("--mute"), halfSize: seen.contains("--half"), segmentSeconds: interval)
        let ffmpeg = try executable("ffmpeg"), ffprobe = try executable("ffprobe")
        var ids = [String](), sources = [String:URL]()
        for source in inputs {
            try Task.checkCancellation()
            let id = try ReelWorker.input(source).1
            ids.append(id)
            sources[id] = source
        }
        let worker = ReelWorker(sources: sources, orderedIDs: ids, ffmpeg: ffmpeg, ffprobe: ffprobe)
        let fm = FileManager.default
        if !resume {
            guard !fm.fileExists(atPath: folder.path) else { throw CLIProblem("Output folder exists. Use --resume or a new folder.") }
            try fm.createDirectory(at: folder, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        }
        let lock = open(folder.path, O_RDONLY | O_DIRECTORY | O_NOFOLLOW)
        guard lock >= 0 else { throw CLIProblem("Choose a local output directory, not a symlink.") }
        defer { _ = close(lock) }
        guard flock(lock, LOCK_EX | LOCK_NB) == 0 else { throw CLIProblem("This queue is already running.") }
        if master {
            try await worker.renderMaster(id:ids[0],settings:settings,directory:folder,
                                          recovery:resume || seen.contains("--recover-cuts"),resume:resume)
            return
        }
        let checkpoint = folder.appendingPathComponent("queue.json")
        let queue = BatchRenderQueue(directory: folder, worker: worker, checkpoint: checkpoint, keepCompleted: true)
        if resume {
            try await queue.restore(from: checkpoint, expecting: ids, settings: settings, hasReel: reel)
        } else {
            for (i, id) in ids.enumerated() {
                guard queue.addDocument(id: id, title: String(format: "Shot-%03d", i + 1)) else { throw BatchRenderProblem.invalidSource }
            }
            if reel, !queue.appendReel(title: "Reel") { throw BatchRenderProblem.incompatible }
        }
        let reused = Set(queue.jobs.compactMap { job -> UUID? in
            if case .completed = job.state { return job.id }; return nil
        })
        event(["event":"queue","jobs":queue.jobs.count,"reused":reused.count,"resume":resume])
        var previous = [UUID:Int]()
        var failures = false
        try Task.checkCancellation()
        queue.start(settings: settings)
        while true {
            if Task.isCancelled { queue.cancelAll() }
            for (i, job) in queue.jobs.enumerated() where previous[job.id] != 100 {
                var row: [String:Any] = ["job":i+1, "kind":job.isReel ? "reel" : "shot"]
                switch job.state {
                case .rendering:
                    let step = Int(job.progress * 10) * 10
                    guard previous[job.id] != step else { continue }
                    previous[job.id] = step
                    row["event"] = "rendering"; row["percent"] = step
                case .completed(let movie):
                    row["event"] = reused.contains(job.id) ? "reused" : "completed"
                    row["file"] = movie.url.lastPathComponent
                    row["width"] = movie.spec.width; row["height"] = movie.spec.height
                    row["fps"] = movie.spec.rate; row["frames"] = movie.spec.frames
                    if movie.spec.denominator != 1 {
                        row["fpsNumerator"] = movie.spec.numerator
                        row["fpsDenominator"] = movie.spec.denominator
                    }
                    row["audio"] = movie.spec.hasAudio
                    previous[job.id] = 100
                case .failed(let reason):
                    row["event"] = "failed"; row["reason"] = reason
                    failures = true; previous[job.id] = 100
                case .cancelled:
                    row["event"] = "cancelled"; previous[job.id] = 100
                default: continue
                }
                event(row)
            }
            if !queue.isRunning { break }
            if Task.isCancelled {
                // Wait for child process shutdown and private scratch cleanup.
                await Task.detached { try? await Task.sleep(nanoseconds: 20_000_000) }.value
            } else { try? await Task.sleep(nanoseconds: 50_000_000) }
        }
        if let message = queue.checkpointWarning { throw CLIProblem(message) }
        try Task.checkCancellation()
        if failures { throw CLIProblem("Queue incomplete. Successful clips are retained.") }
    }

    static func main() async {
        let args = Array(CommandLine.arguments.dropFirst())
        if args == ["--help"] { print(help); return }
        signal(SIGPIPE, SIG_IGN)
        let task = Task { try await run(args) }
        let signals = [SIGINT,SIGTERM].map { number -> DispatchSourceSignal in
            signal(number, SIG_IGN)
            let handler = DispatchSource.makeSignalSource(signal: number, queue: .global())
            handler.setEventHandler { task.cancel() }
            handler.resume()
            return handler
        }
        defer { signals.forEach { $0.cancel() } }
        do { try await task.value }
        catch is CancellationError { event(["event":"stopped"]); exit(130) }
        catch { FileHandle.standardError.write(Data((error.localizedDescription + "\n").utf8)); exit(2) }
    }
}
