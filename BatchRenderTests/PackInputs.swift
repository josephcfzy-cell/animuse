import Foundation

/// Real project decode, DocumentLibrary and render plan, no simulated AV claims.
/// This worker writes *receipts only* under a disposable directory. It checks
/// the ordered input/audio edit list without an Apple SDK or GPU.
private actor PackWorker: BatchRenderWorker {
    private let library: DocumentLibrary
    private let audio: URL
    private var ordered: [BatchMovieSpec] = []
    private var processedIDs: [String] = []
    private var edit: BatchReelPlan?
    private var pcmFrames: [Int?] = []

    init(library: DocumentLibrary, audio: URL) {
        self.library = library
        self.audio = audio
    }

    func render(_ request: BatchRenderRequest, to url: URL,
                progress: @escaping @Sendable (Double) -> Void) async throws -> BatchMovieSpec {
        let result: BatchMovieSpec
        switch request {
        case .document(let id, let settings):
            let clip = try BatchProjectInput(library: library, id: id, audioDirectory: audio, settings: settings)
            let p = clip.project
            result = clip.spec
            ordered.append(result)
            processedIDs.append(id)
            var pcmCount: Int?
            if let sound = clip.audioURL, let samples = VoiceSamples.readWAV(sound, sampleRate: 48_000, channels: 2) {
                pcmCount = samples.count / 2
                precondition((pcmCount ?? 0) > 0)
            }
            pcmFrames.append(pcmCount)
            let waveform = pcmCount.map { String($0) + " stereo sample frames at 48 kHz" }
                ?? (result.hasAudio ? "audio present (other encoding)" : "silent")
            print("SOURCE \(ordered.count) \(p.name) \(result.width)x\(result.height) \(result.fps)fps \(result.frames)f, \(waveform), \(p.linkedSceneList.count) saved links")
            try Data(id.utf8).write(to: url)
        case .reel(let plan):
            precondition(plan.cuts.map(\.movie.spec) == ordered)
            var cursor = 0
            for (i, cut) in plan.cuts.enumerated() {
                let restored = try String(contentsOf: cut.movie.url, encoding: .utf8)
                precondition(restored == processedIDs[i] && cut.startFrame == cursor)
                let start = Int((Double(cursor) * 48_000 / Double(plan.result.fps)).rounded())
                cursor += cut.movie.spec.frames
                let end = Int((Double(cursor) * 48_000 / Double(plan.result.fps)).rounded())
                if let count = pcmFrames[i] {
                    print("CUT \(i + 1): frame \(cut.startFrame), PCM \(start)..<\(end), pad \(max(0, end-start-count)), trim \(max(0, count-end+start))")
                }
            }
            precondition(cursor == plan.result.frames)
            result = plan.result
            edit = plan
            try Data("validated edit list, not video".utf8).write(to: url)
        }
        progress(1)
        return result
    }

    func check(_ ids: [String]) {
        precondition(processedIDs == ids)
        guard let edit else { preconditionFailure("no reel") }
        let result = edit.result
        if ProcessInfo.processInfo.environment["BATCH_VERIFY_SHOTS"] == "1" {
            let expected = BatchMovieSpec(width: 960, height: 540, fps: 24, frames: 96, hasAudio: true)
            precondition(ordered == [expected, expected])
            precondition(edit.cuts.map(\.startFrame) == [0, 96])
            precondition(result.frames == 192 && pcmFrames == [192_000, 192_000])
        }
        print("PASS ordered pack inputs \(result.frames)f / \(result.fps)fps, \(Double(result.frames)/Double(result.fps))s, audio=\(result.hasAudio). No AVFoundation encoding.")
    }
}

@MainActor
func checkPacks(_ paths: [String], in root: URL) async throws {
    precondition((2..<BatchRenderQueue.maximumJobs).contains(paths.count))
    let fm = FileManager.default
    let library = DocumentLibrary(directory: root.appendingPathComponent("library"))
    let audio = root.appendingPathComponent("audio")
    try fm.createDirectory(at: audio, withIntermediateDirectories: true)
    let worker = PackWorker(library: library, audio: audio)
    let queue = BatchRenderQueue(directory: root.appendingPathComponent("receipts"), worker: worker)
    var ids: [String] = [], unchanged: [URL: Data] = [:]
    for path in paths {
        var (p, wav, name) = try ProjectPack.load(Data(contentsOf: URL(fileURLWithPath: path)))
        if let wav, let name, p.audio != nil {
            let safe = UUID().uuidString + "-" + name
            let target = audio.appendingPathComponent(safe)
            try wav.write(to: target)
            p.audio?.fileName = safe
            unchanged[target] = wav
        }
        let handle = DocumentLibrary.draft(name: p.name)
        let saved = try library.save(p, to: handle)
        guard let url = library.list().first(where: { $0.id == handle.id })?.url else { throw BatchRenderProblem.invalidSource }
        unchanged[url] = saved
        let draft = BatchRenderSettings(includeAudio: false, halfSize: true)
        let picture = try BatchProjectInput(library: library, id: handle.id, audioDirectory: audio,
                                            settings: draft)
        precondition(!picture.spec.hasAudio && picture.audioURL == nil)
        precondition(picture.spec.width == max(16, Int(p.canvasWidth * 0.5) & ~1))
        precondition(picture.spec.height == max(16, Int(p.canvasHeight * 0.5) & ~1))
        if p.audio != nil {
            let absent = root.appendingPathComponent("absent")
            do {
                _ = try BatchProjectInput(library: library, id: handle.id, audioDirectory: absent,
                                          settings: BatchRenderSettings())
                preconditionFailure("missing audio was silently dropped")
            } catch DocumentLibrary.LibraryError.missingAudio { }
        }
        ids.append(handle.id)
        precondition(queue.addDocument(id: handle.id, title: p.name))
    }
    precondition(queue.appendReel(title: "ordered pack test"))
    queue.start(settings: BatchRenderSettings())
    for _ in 0..<6000 where queue.isRunning { try await Task.sleep(nanoseconds: 10_000_000) }
    precondition(!queue.isRunning)
    for job in queue.jobs {
        guard case .completed = job.state else { preconditionFailure("\(job.title): \(job.state)") }
    }
    for (path, data) in unchanged {
        let current = try Data(contentsOf: path)
        precondition(current == data, "rendering changed a source")
    }
    await worker.check(ids)
}
