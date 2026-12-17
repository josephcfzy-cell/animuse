import Foundation
#if canImport(Combine)
import Combine
#endif

/// No Project or AVAsset is retained in the queue. Source documents are read
/// one at a time by the backend, without activating an editor or touching undo.
struct BatchRenderSettings: Codable, Equatable, Sendable {
    var includeAudio = true
    var halfSize = false
    /// nil = saved project preference; 0 = one uninterrupted movie; 1...600 = override.
    var segmentSeconds: Int? = nil
}

/// A per-occurrence override, not a document preference. Repeating the same
/// document in a queue must allow a full master and a muted proxy. A row can
/// take away audio, never opt back in against the entire queue's mute.
struct BatchItemOptions: Codable, Equatable, Sendable {
    var halfSize: Bool? = nil
    var muted = false

    func resolved(_ defaults: BatchRenderSettings) -> BatchRenderSettings {
        var result = defaults
        result.halfSize = halfSize ?? defaults.halfSize
        result.includeAudio = defaults.includeAudio && !muted
        return result
    }

    func summary(_ defaults: BatchRenderSettings) -> String {
        let output = resolved(defaults)
        let size = (output.halfSize ? "半尺寸" : "原尺寸") + (halfSize == nil ? "" : "（本段）")
        let audio = muted ? "本段静音" : (output.includeAudio ? "保留已有音轨" : "队列静音")
        return size + " · " + audio
    }
}

enum BatchRenderProblem: LocalizedError {
    case checkpoint, staleAudio, retainedAudio, invalidSource, incompleteClip(Int), badMedia, incompatible, tooLong, output, unsupported
    case gridMismatch(Int, String, String)

    var errorDescription: String? {
        switch self {
        case .checkpoint: return "无法读取或保存这个队列的恢复记录。请检查可用空间、版本和工程顺序。"
        case .staleAudio: return "混音已修改，尚未发布。请在混音台应用最新混音，或关闭工程音频。"
        case .retainedAudio: return "旧片段仍带声音。请重排有声段后再静音合片，或开启队列音频。"
        case .invalidSource: return "工程不可用。请确认已保存，且没有被移除或改名。"
        case .incompleteClip(let index): return "第 \(index) 段没有完成。请先重试该段，再重试合片。"
        case .badMedia: return "片段缺失、被更改或帧时间不完整。请重新导出源工程。"
        case .incompatible: return "合片需要相同的导出尺寸、帧率和完整视频帧。请先统一工程设置。"
        case .gridMismatch(let index, let first, let other):
            return "第 \(index) 段为 \(other)，第 1 段为 \(first)。请统一输出尺寸和帧率，或去掉合片分别导出。"
        case .tooLong: return "单段或合片最多 60 分钟，请分批导出。"
        case .output: return "未能完整写入电影。请检查本机可用空间。"
        case .unsupported: return "此设备无法无损拼接这些音视频轨道。各段仍可单独分享。"
        }
    }
}

struct BatchMovieSpec: Codable, Equatable, Sendable {
    let width: Int
    let height: Int
    let fps: Int
    let frames: Int
    let hasAudio: Bool
    /// nil keeps v1 queue snapshots byte-compatible at integer rates. This
    /// struct is also compiled standalone by queue and recovery clients;
    /// keep its 1...120 validation aligned with FrameClock.editingRates.
    var frameRateDenominator: Int? = nil
    var numerator: Int { frameRateDenominator == 1001 && [24,30,60].contains(fps) ? fps * 1000 : fps }
    var denominator: Int { frameRateDenominator ?? 1 }
    var clockLabel: String { denominator == 1 ? String(fps) : "\(numerator)/\(denominator)" }
    var gridLabel: String { "\(width)×\(height) · \(clockLabel) fps" }
    var rate: Double { Double(numerator) / Double(denominator) }
    var maxFrames: Int { (3600 * numerator + denominator - 1) / denominator }
    func seconds(_ frame: Int) -> Double { Double(frame) * Double(denominator) / Double(numerator) }
    func samples(_ frame: Int) -> Int {
        // Round absolute boundaries rather than accumulating rounded deltas.
        (frame * 48_000 * denominator + numerator/2) / numerator
    }

    func validate() throws {
        guard (16...16_384).contains(width), (16...16_384).contains(height),
              width.isMultiple(of: 2), height.isMultiple(of: 2), width * height <= 67_108_864,
              (1...120).contains(fps), frames > 0 else { throw BatchRenderProblem.badMedia }
        guard frameRateDenominator == nil || (frameRateDenominator == 1001 && [24,30,60].contains(fps))
        else { throw BatchRenderProblem.badMedia }
        guard frames <= maxFrames else { throw BatchRenderProblem.tooLong }
    }
}

struct BatchMovie: Equatable, Sendable {
    let url: URL
    let spec: BatchMovieSpec
    var digest: String? = nil
}

/// All offsets are integer video frames. An absent audio track consumes its
/// entire interval too; the following dialogue never slides into the silence.
struct BatchReelPlan: Equatable, Sendable {
    struct Cut: Equatable, Sendable {
        let movie: BatchMovie
        let startFrame: Int
    }
    let cuts: [Cut]
    let result: BatchMovieSpec

    /// The preflight and final hard cut must apply identical rules, including
    /// exact 1001 clocks. Different input canvases may still fit after scaling.
    static func grid(_ specs: [BatchMovieSpec]) throws -> BatchMovieSpec {
        guard specs.count >= 2, let first = specs.first else { throw BatchRenderProblem.incompatible }
        var cursor = 0, sound = false
        for (i, spec) in specs.enumerated() {
            try spec.validate()
            guard first.width == spec.width, first.height == spec.height, first.fps == spec.fps,
                  first.frameRateDenominator == spec.frameRateDenominator else {
                throw BatchRenderProblem.gridMismatch(i + 1, first.gridLabel, spec.gridLabel)
            }
            guard cursor <= first.maxFrames - spec.frames else { throw BatchRenderProblem.tooLong }
            cursor += spec.frames
            sound = sound || spec.hasAudio
        }
        return BatchMovieSpec(width: first.width, height: first.height, fps: first.fps,
                              frames: cursor, hasAudio: sound, frameRateDenominator:first.frameRateDenominator)
    }

    init(_ movies: [BatchMovie]) throws {
        result = try Self.grid(movies.map(\.spec))
        var cursor = 0
        cuts = movies.map { movie in
            defer { cursor += movie.spec.frames }
            return Cut(movie: movie, startFrame: cursor)
        }
    }
}

enum BatchRenderRequest: Sendable {
    case document(id: String, settings: BatchRenderSettings)
    case reel(BatchReelPlan)
}

protocol BatchRenderWorker: Sendable {
    /// The backend receives only a private, fresh destination. It never chooses
    /// a final URL and cannot replace a previous batch output on retry.
    func render(_ request: BatchRenderRequest, to url: URL,
                progress: @escaping @Sendable (Double) -> Void) async throws -> BatchMovieSpec
    func render(_ request: BatchRenderRequest, to url: URL, cache: BatchSliceCache?,
                progress: @escaping @Sendable (Double) -> Void) async throws -> BatchMovieSpec
}

/// Only called after the user starts a queue. Read a single saved document
/// at a time, without creating movies, opening the editor, or decoding audio.
protocol BatchGridChecking: BatchRenderWorker {
    func plannedSpec(id: String, settings: BatchRenderSettings) async throws -> BatchMovieSpec
}

extension BatchRenderWorker {
    func render(_ request: BatchRenderRequest, to url: URL, cache: BatchSliceCache?,
                progress: @escaping @Sendable (Double) -> Void) async throws -> BatchMovieSpec {
        try await render(request, to:url, progress:progress)
    }
}

struct BatchJob: Identifiable, Equatable, Sendable {
    enum Source: Equatable, Sendable {
        case document(String)
        case reel([UUID])
    }
    enum State: Equatable, Sendable {
        case pending, rendering, cancelling, cancelled, failed(String), completed(BatchMovie)
    }
    let id: UUID
    let title: String
    let source: Source
    var itemOptions = BatchItemOptions()
    var state: State = .pending
    var progress: Double = 0
    var slices: BatchSliceCache.Event?
    var isReel: Bool { if case .reel = source { return true }; return false }
    var canRetry: Bool {
        switch state { case .failed, .cancelled: return true; default: return false }
    }
}

private enum BatchOutput {
    static func grid(_ jobs: [BatchJob], defaults: BatchRenderSettings,
                     worker: any BatchRenderWorker) async throws -> [UUID:BatchMovieSpec] {
        guard let checker = worker as? any BatchGridChecking,
              let reel = jobs.last, case .reel(let ids) = reel.source,
              ids == jobs.dropLast().map(\.id) else { throw BatchRenderProblem.unsupported }
        var results = [UUID:BatchMovieSpec](), specs = [BatchMovieSpec]()
        for (index, job) in jobs.dropLast().enumerated() {
            try Task.checkCancellation()
            guard case .document(let id) = job.source else { throw BatchRenderProblem.invalidSource }
            let settings = job.itemOptions.resolved(defaults)
            let spec: BatchMovieSpec
            switch job.state {
            case .completed(let movie):
                // Never open the previous source, only its retained MP4.
                guard let digest = movie.digest, try BatchCheckpoint.digest(movie.url) == digest else {
                    throw BatchRenderProblem.badMedia
                }
                spec = movie.spec
            case .pending: spec = try await checker.plannedSpec(id:id, settings:settings)
            default: throw BatchRenderProblem.incompleteClip(index + 1)
            }
            guard settings.includeAudio || !spec.hasAudio else { throw BatchRenderProblem.retainedAudio }
            results[job.id] = spec
            specs.append(spec)
        }
        results[reel.id] = try BatchReelPlan.grid(specs)
        return results
    }

    static func name(_ text: String) -> String {
        // Bound UTF-8 size even for hostile file names and combining sequences.
        let accepted = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: " _-"))
        var value = ""
        for scalar in text.unicodeScalars.prefix(60) {
            value.unicodeScalars.append(accepted.contains(scalar) ? scalar : "-")
            if value.utf8.count >= 124 { break }
        }
        let clean = value.trimmingCharacters(in: CharacterSet(charactersIn: "-_ "))
        return "Animuse-" + (clean.isEmpty ? "Movie" : clean) + "-" + UUID().uuidString + ".mp4"
    }

    static func execute(_ request: BatchRenderRequest, title: String, directory: URL,
                        worker: any BatchRenderWorker, cache: BatchSliceCache?, expected: BatchMovieSpec?,
                        progress: @escaping @Sendable (Double) -> Void) async throws -> BatchMovie {
        try Task.checkCancellation()
        let fm = FileManager.default
        try fm.createDirectory(at: directory, withIntermediateDirectories: true)
        let scratch = directory.appendingPathComponent(".render-" + UUID().uuidString, isDirectory: true)
        try fm.createDirectory(at: scratch, withIntermediateDirectories: false)
        defer { try? fm.removeItem(at: scratch) }
        let temp = scratch.appendingPathComponent("video.mp4")
        if case .reel(let plan) = request {
            for part in plan.cuts {
                try Task.checkCancellation()
                guard let digest = part.movie.digest,
                      (try? BatchCheckpoint.digest(part.movie.url)) == digest else { throw BatchRenderProblem.badMedia }
            }
        }
        let spec = try await worker.render(request, to: temp, cache: cache, progress: progress)
        try Task.checkCancellation()
        try spec.validate()
        if let expected, expected != spec { throw BatchRenderProblem.incompatible }
        if case .document(_, let settings) = request, !settings.includeAudio && spec.hasAudio {
            throw BatchRenderProblem.badMedia
        }
        if case .reel(let plan) = request, plan.result != spec { throw BatchRenderProblem.badMedia }
        guard let attrs = try? fm.attributesOfItem(atPath: temp.path),
              attrs[.type] as? FileAttributeType == .typeRegular,
              let size = attrs[.size] as? NSNumber, size.int64Value > 0 else { throw BatchRenderProblem.output }
        let url = directory.appendingPathComponent(name(title))
        try Task.checkCancellation()
        let digest = try BatchCheckpoint.digest(temp)
        try Task.checkCancellation()
        try fm.moveItem(at: temp, to: url)
        return BatchMovie(url: url, spec: spec, digest: digest)
    }
}

/// Limit SwiftUI traffic from the encoder. A late callback from a previous
/// attempt cannot update a newly retried job (each run has its own token).
private final class BatchProgress: @unchecked Sendable {
    private let lock = NSLock()
    private var last = 0.0
    private let update: @MainActor @Sendable (Double) -> Void
    init(update: @escaping @MainActor @Sendable (Double) -> Void) { self.update = update }

    func accept(_ value: Double) {
        guard value.isFinite else { return }
        let amount = min(0.995, max(0, value))
        lock.lock()
        let forward = amount - last >= 0.005
        if forward { last = amount }
        lock.unlock()
        if forward { Task { @MainActor [update] in update(amount) } }
    }
}

@MainActor
final class BatchRenderQueue {
    nonisolated static let maximumJobs = 32
    #if canImport(Combine)
    @Published
    #endif
    private(set) var jobs: [BatchJob] = []
    #if canImport(Combine)
    @Published
    #endif
    private(set) var isRunning = false

    #if canImport(Combine)
    @Published
    #endif
    private(set) var checkingGrid = false
    private var planned = [UUID:BatchMovieSpec]()

    #if canImport(Combine)
    @Published
    #endif
    private(set) var checkpointWarning: String?
    #if canImport(Combine)
    @Published
    #endif
    private(set) var isRestoring = false
    private var checkpoint: URL?
    private var recordEnabled = false
    private let keepCompleted: Bool
    private let directory: URL
    private let worker: any BatchRenderWorker
    private var currentTask: Task<Void, Never>?
    private var onFinished: (@MainActor () -> Void)?
    private var token: UUID?
    private(set) var settings = BatchRenderSettings()

    init(directory: URL, worker: any BatchRenderWorker, checkpoint: URL? = nil, keepCompleted: Bool = false) {
        self.checkpoint = checkpoint
        self.keepCompleted = keepCompleted
        self.directory = directory
        self.worker = worker
    }

    /// A new queue does not touch the filesystem until the user starts it.
    /// A torn write leaves the previous complete snapshot, never a partial cut list.
    private func saveCheckpoint() {
        guard recordEnabled, let checkpoint else { return }
        do {
            if jobs.isEmpty || (!keepCompleted && jobs.allSatisfy({ if case .completed = $0.state { return true }; return false })) {
                if FileManager.default.fileExists(atPath: checkpoint.path) { try FileManager.default.removeItem(at: checkpoint) }
                recordEnabled = false
            } else {
                try BatchCheckpoint(jobs: jobs, settings: settings).save(to: checkpoint)
            }
            checkpointWarning = nil
        } catch { checkpointWarning = BatchRenderProblem.checkpoint.localizedDescription }
    }

    /// Caller selects the private local journal. Never enters the worker, opens
    /// a source document, or starts rendering until an explicit separate Start.
    func restore(from url: URL, expecting ids: [String]? = nil, settings expected: BatchRenderSettings? = nil,
                 hasReel expectedReel: Bool? = nil) async throws {
        guard !isRunning, !isRestoring, jobs.isEmpty else { throw BatchRenderProblem.checkpoint }
        isRestoring = true
        defer { isRestoring = false }
        let directory = self.directory
        let work = Task.detached(priority: .utility) {
            let snapshot = try BatchCheckpoint.read(url)
            if let ids, snapshot.rows.compactMap(\.document) != ids { throw BatchRenderProblem.checkpoint }
            if let expected, snapshot.settings != expected { throw BatchRenderProblem.checkpoint }
            // A CLI replay with uniform requested settings cannot silently
            // accept a native journal that also changes individual outputs.
            if expected != nil, snapshot.version != 1 { throw BatchRenderProblem.checkpoint }
            if let expectedReel, (snapshot.rows.last?.document == nil) != expectedReel { throw BatchRenderProblem.checkpoint }
            return (snapshot.settings, try snapshot.restore(in: directory))
        }
        let saved = try await withTaskCancellationHandler { try await work.value } onCancel: { work.cancel() }
        try Task.checkCancellation()
        self.checkpoint = url
        self.settings = saved.0
        self.jobs = saved.1
        recordEnabled = true
        checkpointWarning = nil
    }

    var hasRoom: Bool { !isRestoring && jobs.count < Self.maximumJobs }
    var canStart: Bool { !isRunning && jobs.contains { $0.state == .pending } }
    var hasReel: Bool { jobs.contains(where: \.isReel) }
    var canAssemble: Bool { !isRunning && !hasReel && hasRoom && jobs.count >= 2 }

    @discardableResult
    func addDocument(id: String, title: String) -> Bool {
        guard !isRunning, !hasReel, hasRoom, BatchCheckpoint.validID(id) else { return false }
        jobs.append(BatchJob(id: UUID(), title: title, source: .document(id)))
        saveCheckpoint()
        return true
    }

    /// Editing a finished movie's metadata would misrepresent existing files.
    /// Require a separate redo/retry before allowing changes to a row.
    @discardableResult
    func setItemOptions(_ options: BatchItemOptions, for id: UUID) -> Bool {
        guard !isRunning, !isRestoring, let i = jobs.firstIndex(where: { $0.id == id }),
              !jobs[i].isReel, jobs[i].state == .pending else { return false }
        guard jobs[i].itemOptions != options else { return true }
        jobs[i].itemOptions = options
        jobs[i].slices = nil
        // Only identically stamped slices (including dimensions, audio flag,
        // source digest and engine) can still be reused.
        saveCheckpoint()
        return true
    }

    /// Freeze the complete cut list, not just successful renders. Missing
    /// segments block the reel instead of generating a shortened movie.
    @discardableResult
    func appendReel(title: String) -> Bool {
        guard canAssemble else { return false }
        let clean = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let source = BatchJob.Source.reel(jobs.map(\.id))
        jobs.append(BatchJob(id: UUID(), title: clean.isEmpty ? "合片" : String(clean.prefix(56)), source: source))
        saveCheckpoint()
        return true
    }

    func move(_ id: UUID, by delta: Int) {
        guard !isRunning, !hasReel, delta == 1 || delta == -1,
              let i = jobs.firstIndex(where: { $0.id == id }), jobs.indices.contains(i + delta) else { return }
        jobs.swapAt(i, i + delta)
        saveCheckpoint()
    }

    private func discardSlices(_ id: UUID) {
        guard let checkpoint else { return }
        BatchSliceCache(parent:checkpoint.deletingLastPathComponent(),job:id).discard()
    }

    func remove(_ id: UUID) {
        guard !isRunning, let i = jobs.firstIndex(where: { $0.id == id }),
              !hasReel || jobs[i].isReel else { return }
        discardSlices(id)
        jobs.remove(at: i)
        saveCheckpoint()
    }

    func clear() {
        guard !isRunning && !isRestoring else { return }
        for job in jobs { discardSlices(job.id) }
        jobs = []; saveCheckpoint()
    }

    func prepareAgain() {
        guard !isRunning else { return }
        for job in jobs { discardSlices(job.id) }
        jobs = jobs.map { BatchJob(id: $0.id, title: $0.title, source: $0.source, itemOptions: $0.itemOptions) }
        saveCheckpoint()
    }

    func retry(_ id: UUID) {
        guard !isRunning, let i = jobs.firstIndex(where: { $0.id == id }), jobs[i].canRetry else { return }
        jobs[i].state = .pending
        jobs[i].progress = 0
        saveCheckpoint()
    }

    /// Replacing a source invalidates its finished hard-cut reel. Previously
    /// shared MP4s stay intact; no additional file is written until Start.
    func redoDocument(_ id: UUID) {
        guard !isRunning, !isRestoring, let i = jobs.firstIndex(where: { $0.id == id }),
              !jobs[i].isReel, case .completed = jobs[i].state else { return }
        jobs[i].state = .pending
        jobs[i].progress = 0
        if let reel = jobs.firstIndex(where: \.isReel) {
            jobs[reel].state = .pending
            jobs[reel].progress = 0
        }
        saveCheckpoint()
    }

    func retryUnfinished() {
        guard !isRunning, !isRestoring else { return }
        for i in jobs.indices where jobs[i].canRetry {
            jobs[i].state = .pending
            jobs[i].progress = 0
        }
        saveCheckpoint()
    }

    func start(settings: BatchRenderSettings, onFinished: (@MainActor () -> Void)? = nil) {
        guard canStart else { return }
        self.onFinished = onFinished
        self.settings = settings
        isRunning = true
        recordEnabled = true
        saveCheckpoint()
        // The native queue checks every joined run (including redo with
        // retained clips). Never silently skip a check for a per-item reel on
        // another backend. Ordinary CLI queues keep their v1 behavior.
        if jobs.last?.isReel == true, jobs.last?.state == .pending,
           worker is any BatchGridChecking || jobs.contains(where: { $0.itemOptions != BatchItemOptions() }) {
            checkingGrid = true
            let snapshot = jobs, backend = worker
            currentTask = Task { @MainActor [weak self] in
                do {
                    let specs = try await BatchOutput.grid(snapshot, defaults:settings, worker:backend)
                    try Task.checkCancellation()
                    guard let self else { return }
                    guard self.jobs == snapshot else { throw CancellationError() }
                    self.planned = specs
                } catch {
                    guard let self else { return }
                    let cancelled = Task.isCancelled || error is CancellationError
                    // This reason can appear in chat. Do not echo a file URL
                    // or document data from an underlying filesystem error.
                    let reason = (error as? BatchRenderProblem)?.errorDescription ??
                        "无法核对已保存工程、音轨或复用片段，请检查本机文件。"
                    for i in self.jobs.indices where self.jobs[i].state == .pending {
                        self.jobs[i].state = cancelled ? .cancelled : .failed("合片预检：" + reason)
                    }
                    self.saveCheckpoint()
                }
                self?.checkingGrid = false
                self?.next()
            }
            return
        }
        next()
    }

    func cancel(_ id: UUID) {
        guard let i = jobs.firstIndex(where: { $0.id == id }) else { return }
        switch jobs[i].state {
        case .pending:
            jobs[i].state = .cancelled
            if checkingGrid { currentTask?.cancel() }
        case .rendering:
            jobs[i].state = .cancelling
            currentTask?.cancel()
        default: return
        }
    }

    func cancelAll() {
        guard isRunning else { return }
        for id in jobs.map(\.id) { cancel(id) }
    }

    private func request(for job: BatchJob) throws -> BatchRenderRequest {
        switch job.source {
        case .document(let id): return .document(id: id, settings: job.itemOptions.resolved(settings))
        case .reel(let ids):
            let movies = try ids.enumerated().map { position, id -> BatchMovie in
                guard let job = jobs.first(where: { $0.id == id }),
                      case .completed(let movie) = job.state else {
                    throw BatchRenderProblem.incompleteClip(position + 1)
                }
                return movie
            }
            // Native partial retries may have retained an earlier audible
            // clip. Never publish it inside a newly requested silent reel.
            guard settings.includeAudio || !movies.contains(where: { $0.spec.hasAudio }) else {
                throw BatchRenderProblem.retainedAudio
            }
            return .reel(try BatchReelPlan(movies))
        }
    }

    private func next() {
        guard let i = jobs.firstIndex(where: { $0.state == .pending }) else {
            token = nil
            currentTask = nil
            planned = [:]
            isRunning = false
            let completion = onFinished
            onFinished = nil
            completion?()
            return
        }
        let job = jobs[i]
        let input: BatchRenderRequest
        do { input = try request(for: job) }
        catch {
            jobs[i].state = .failed(error.localizedDescription)
            saveCheckpoint()
            next()
            return
        }
        let cycle = UUID()
        token = cycle
        jobs[i].state = .rendering
        jobs[i].slices = nil
        var sliceCache: BatchSliceCache?
        if !job.isReel, let checkpoint {
            sliceCache = BatchSliceCache(parent: checkpoint.deletingLastPathComponent(), job:job.id) { [weak self] event in
                Task { @MainActor [weak self] in
                    guard let self, self.token == cycle, self.jobs[i].state == .rendering,
                          event.completed > (self.jobs[i].slices?.completed ?? 0) else { return }
                    self.jobs[i].slices = event
                }
            }
        }
        let cache = sliceCache
        let relay = BatchProgress { [weak self] amount in
            guard let self, self.token == cycle, self.jobs[i].state == .rendering,
                  amount > self.jobs[i].progress else { return }
            self.jobs[i].progress = amount
        }
        let directory = self.directory, worker = self.worker, expected = planned[job.id]
        currentTask = Task { @MainActor [weak self] in
            do {
                let movie = try await BatchOutput.execute(input, title: job.title, directory: directory,
                                                          worker: worker, cache:cache, expected:expected,
                                                          progress: { relay.accept($0) })
                // Only this completion owns this fresh file. Cancellation after
                // the atomic move but before publication must not leave it behind.
                guard let self, self.token == cycle, !Task.isCancelled else {
                    try? FileManager.default.removeItem(at: movie.url)
                    self?.finish(cycle, index: i, result: .cancelled)
                    return
                }
                self.finish(cycle, index: i, result: .completed(movie))
            } catch {
                let cancelled = Task.isCancelled || error is CancellationError
                self?.finish(cycle, index: i, result: cancelled ? .cancelled : .failed(error.localizedDescription))
            }
        }
    }

    private func finish(_ cycle: UUID, index: Int, result: BatchJob.State) {
        guard token == cycle else { return }
        token = nil
        currentTask = nil
        if case .completed = result { jobs[index].progress = 1 }
        jobs[index].state = result
        saveCheckpoint()
        if case .completed = result, checkpointWarning == nil { discardSlices(jobs[index].id) }
        next()
    }
}

#if canImport(Combine)
extension BatchRenderQueue: ObservableObject {}
#endif
