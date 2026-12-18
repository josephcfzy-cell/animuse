import Foundation
#if canImport(CryptoKit)
import CryptoKit
#endif

/// App-private per-window journal, not a document interchange format or a job
/// description accepted from a model. The only paths on disk are output *leaf*
/// names. Never trust a saved absolute URL, a file:// link or a saved graph.
struct BatchCheckpoint: Codable, Sendable {
    struct Result: Codable, Sendable {
        let file: String
        let spec: BatchMovieSpec
        let digest: String
    }
    struct Row: Codable, Sendable {
        let id: UUID
        let document: String? // nil → a final hard-cut reel of the preceding documents
        let title: String
        let movie: Result?
        let itemOptions: BatchItemOptions?
    }

    let version: Int
    let settings: BatchRenderSettings
    let rows: [Row]
    static let byteLimit = 512 * 1024

    init(jobs: [BatchJob], settings: BatchRenderSettings) throws {
        // Uniform queues keep writing v1. A reader predating v2 must refuse
        // per-item overrides, not silently restore a muted row with sound.
        let usesOverrides = jobs.contains { $0.itemOptions != BatchItemOptions() }
        version = usesOverrides ? 2 : 1
        self.settings = settings
        rows = try jobs.map { job in
            var result: Result?
            if case .completed(let movie) = job.state {
                guard let digest = movie.digest else { throw BatchRenderProblem.checkpoint }
                result = Result(file: movie.url.lastPathComponent, spec: movie.spec, digest: digest)
            }
            var document: String?
            if case .document(let id) = job.source { document = id }
            guard document != nil || job.itemOptions == BatchItemOptions() else {
                throw BatchRenderProblem.checkpoint
            }
            return Row(id: job.id, document: document, title: job.title, movie: result,
                       itemOptions: usesOverrides && document != nil ? job.itemOptions : nil)
        }
        try validate()
    }

    static func validID(_ s: String) -> Bool {
        !s.isEmpty && s.utf8.count <= 255 && s != "." && s != ".." &&
        !s.contains("/") && !s.contains("\\") && !s.contains("\0")
    }

    private func validate() throws {
        guard (0...600).contains(settings.segmentSeconds ?? 0), (1...2).contains(version),
              (1...BatchRenderQueue.maximumJobs).contains(rows.count),
              Set(rows.map(\.id)).count == rows.count else { throw BatchRenderProblem.checkpoint }
        if version == 2, !rows.contains(where: { ($0.itemOptions ?? BatchItemOptions()) != BatchItemOptions() }) {
            throw BatchRenderProblem.checkpoint
        }
        var files = Set<String>()
        for (i, row) in rows.enumerated() {
            guard row.title.utf8.count <= 2048,
                  (row.itemOptions != nil) == (version == 2 && row.document != nil),
                  row.itemOptions?.muted != true || row.movie?.spec.hasAudio != true
            else { throw BatchRenderProblem.checkpoint }
            if let id = row.document {
                guard Self.validID(id) else { throw BatchRenderProblem.checkpoint }
            } else if i < 2 || i != rows.count - 1 { throw BatchRenderProblem.checkpoint }
            if let output = row.movie {
                let leaf = output.file
                guard Self.validID(leaf), leaf.hasPrefix("Animuse-"), leaf.hasSuffix(".mp4"),
                      UUID(uuidString: String(leaf.dropLast(4).suffix(36))) != nil,
                      files.insert(leaf).inserted, (1...128).contains(output.digest.utf8.count) else {
                    throw BatchRenderProblem.checkpoint
                }
                try output.spec.validate()
            }
        }
    }

    static func read(_ url: URL) throws -> Self {
        let attrs = try FileManager.default.attributesOfItem(atPath: url.path)
        guard attrs[.type] as? FileAttributeType == .typeRegular,
              let size = (attrs[.size] as? NSNumber)?.intValue, (1...byteLimit).contains(size) else {
            throw BatchRenderProblem.checkpoint
        }
        let data = try Data(contentsOf: url)
        guard data.count == size else { throw BatchRenderProblem.checkpoint }
        let value = try JSONDecoder().decode(Self.self, from: data)
        try value.validate()
        return value
    }

    func save(to url: URL) throws {
        let data = try JSONEncoder().encode(self)
        guard data.count <= Self.byteLimit else { throw BatchRenderProblem.checkpoint }
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: url, options: .atomic)
    }

    /// Compute on the worker, not on the main actor. Use bounded buffers even
    /// when an export is several gigabytes. iOS and macOS use CryptoKit.
    static func digest(_ url: URL) throws -> String {
        let attrs = try FileManager.default.attributesOfItem(atPath: url.path)
        guard attrs[.type] as? FileAttributeType == .typeRegular,
              let size = (attrs[.size] as? NSNumber)?.int64Value, size > 0 else {
            throw BatchRenderProblem.badMedia
        }
        let file = try FileHandle(forReadingFrom: url)
        defer { try? file.close() }
        var count: Int64 = 0
        #if canImport(CryptoKit)
        var sha = SHA256()
        #elseif ANIMUSE_REEL_CLI
        // Same bounded storage as the application's Linux SHA-256 adapter;
        // a chain of fixed-size chunk hashes, *not* a file SHA-256 string.
        var chunks = Data()
        #else
        // Minimal host-only queue state tests, built without CryptoKit or Core.
        var checksum: UInt64 = 14695981039346656037
        #endif
        while let block = try file.read(upToCount: 1 << 20), !block.isEmpty {
            try Task.checkCancellation()
            count += Int64(block.count)
            guard count <= size else { throw BatchRenderProblem.badMedia }
            #if canImport(CryptoKit)
            sha.update(data: block)
            #elseif ANIMUSE_REEL_CLI
            chunks.append(contentsOf: PortableMedia.fingerprint(block).sha256.utf8)
            #else
            for byte in block { checksum = (checksum ^ UInt64(byte)) &* 1099511628211 }
            #endif
        }
        guard count == size else { throw BatchRenderProblem.badMedia }
        #if canImport(CryptoKit)
        return sha.finalize().map { String(format: "%02x", $0) }.joined()
        #elseif ANIMUSE_REEL_CLI
        return "tree1:" + PortableMedia.fingerprint(chunks).sha256
        #else
        return "test:" + String(checksum, radix: 16)
        #endif
    }

    /// Only intact completed files survive. If a part changed, its dependent
    /// reel also becomes pending; all originals remain on disk. No work starts.
    func restore(in directory: URL) throws -> [BatchJob] {
        var result = [BatchJob]()
        for row in rows {
            try Task.checkCancellation()
            let source: BatchJob.Source = row.document.map(BatchJob.Source.document)
                ?? .reel(result.map(\.id))
            var job = BatchJob(id: row.id, title: row.title, source: source,
                               itemOptions: row.itemOptions ?? BatchItemOptions())
            if let output = row.movie {
                let url = directory.appendingPathComponent(output.file)
                let parts = result.compactMap { item -> BatchMovie? in
                    if case .completed(let movie) = item.state { return movie }
                    return nil
                }
                let eligible = !job.isReel || (parts.count == result.count &&
                    (try? BatchReelPlan(parts).result) == output.spec)
                if eligible, (try? Self.digest(url)) == output.digest {
                    job.state = .completed(BatchMovie(url: url, spec: output.spec, digest: output.digest))
                    job.progress = 1
                }
            }
            result.append(job)
        }
        try Task.checkCancellation()
        return result
    }
}

/// Independently verifiable *silent* H.264 spans. Audio is never cached as AAC
/// here: the published master is laid back once, after the picture is complete.
/// Only the enclosing queue selects the cache directory; record data can never
/// supply a filesystem path. One writer per job via the shelf/CLI queue lease.
struct BatchSliceCache: Sendable {
    private struct Stamp: Codable, Hashable {
        let revision: Int
        let engine: String
        let source: String
        let full: BatchMovieSpec
        let lower: Int
        let upper: Int
    }
    private struct Receipt: Codable {
        let stamp: Stamp
        let digest: String
    }
    struct PictureSpan {
        let source: String
        let first: Int
    }

    struct Event: Equatable, Sendable {
        let completed: Int
        let total: Int
        let reused: Int
        let lastSpan: Range<Int>
        let reusedLast: Bool
    }
    let folder: URL
    let report: @Sendable (Event) -> Void

    init(parent: URL, job: UUID, report: @escaping @Sendable (Event) -> Void = { _ in }) {
        folder = parent.appendingPathComponent(".animuse-slices-" + job.uuidString, isDirectory: true)
        self.report = report
    }

    private init(folder:URL, observer:@escaping @Sendable (Event) -> Void) {
        self.folder = folder; self.report = observer
    }

    func withObserver(_ extra:@escaping @Sendable (Event) -> Void) -> Self {
        Self(folder:folder) { value in report(value); extra(value) }
    }

    static func spans(spec: BatchMovieSpec, seconds: Int?) throws -> [Range<Int>] {
        try spec.validate()
        guard let seconds, seconds != 0 else { return [] }
        guard (1...600).contains(seconds) else { throw BatchRenderProblem.checkpoint }
        let n = Int((spec.rate * Double(seconds)).rounded())
        guard n < spec.frames else { return [] }
        return stride(from: 0, to: spec.frames, by: n).map { $0..<min($0 + n, spec.frames) }
    }

    private func ensureFolder() throws {
        let fm = FileManager.default
        if !fm.fileExists(atPath: folder.path) {
            try fm.createDirectory(at: folder, withIntermediateDirectories: false, attributes: [.posixPermissions:0o700])
        }
        guard try fm.attributesOfItem(atPath: folder.path)[.type] as? FileAttributeType == .typeDirectory else {
            throw BatchRenderProblem.checkpoint
        }
        #if os(iOS)
        var local = folder
        var flags = URLResourceValues()
        flags.isExcludedFromBackup = true
        try local.setResourceValues(flags)
        #endif
    }

    /// Never follow symlinks or remove an unrecognized path. Retire the private
    /// namespace synchronously so an immediate retry cannot lose a new piece.
    func discard() {
        let fm = FileManager.default
        guard let attrs = try? fm.attributesOfItem(atPath:folder.path),
              attrs[.type] as? FileAttributeType == .typeDirectory else { return }
        let old = folder.deletingLastPathComponent().appendingPathComponent(".animuse-retired-" + UUID().uuidString)
        guard (try? fm.moveItem(at:folder,to:old)) != nil else { return }
        let retire: @Sendable () -> Void = {
            let fs = FileManager.default
            guard let paths = try? fs.contentsOfDirectory(at:old,includingPropertiesForKeys:nil) else { return }
            for path in paths {
                guard ["mp4","json"].contains(path.pathExtension),
                      let n = Int(path.deletingPathExtension().lastPathComponent),
                      (0..<3600).contains(n), String(n) == path.deletingPathExtension().lastPathComponent,
                      let attrs = try? fs.attributesOfItem(atPath:path.path),
                      attrs[.type] as? FileAttributeType == .typeRegular else { continue }
                try? fs.removeItem(at:path)
            }
            if (try? fs.contentsOfDirectory(atPath:old.path).isEmpty) == true { try? fs.removeItem(at:old) }
        }
        #if ANIMUSE_REEL_CLI
        retire() // Process may exit immediately at end of the last clip.
        #else
        Task.detached(priority:.utility) { retire() }
        #endif
    }

    private func regularOrMissing(_ path: URL) throws -> Bool {
        do {
            let attrs = try FileManager.default.attributesOfItem(atPath: path.path)
            guard attrs[.type] as? FileAttributeType == .typeRegular else { throw BatchRenderProblem.checkpoint }
            return true
        } catch let e as CocoaError where e.code == .fileNoSuchFile || e.code == .fileReadNoSuchFile { return false }
    }

    private func matching(_ stamp: Stamp, metadata: URL, video: URL) throws -> String? {
        guard try regularOrMissing(video), try regularOrMissing(metadata),
              let attrs = try? FileManager.default.attributesOfItem(atPath: metadata.path),
              let size = (attrs[.size] as? NSNumber)?.intValue, (1...4096).contains(size),
              let data = try? Data(contentsOf: metadata), data.count == size,
              let receipt = try? JSONDecoder().decode(Receipt.self, from: data), receipt.stamp == stamp,
              (try? BatchCheckpoint.digest(video)) == receipt.digest else { return nil }
        return receipt.digest
    }

    /// Span timestamps start at zero in the MP4, but the render closure receives
    /// the absolute scene frame window. This is crucial for constraints, camera
    /// exposure and grain; neither time nor the scene is sliced/remapped.
    func collect(spec: BatchMovieSpec, seconds: Int, source: String, engine: String, scratch: URL,
                 progress: @escaping @Sendable (Double) -> Void,
                 make: (Range<Int>, BatchMovieSpec, URL) async throws -> Void) async throws -> [BatchMovie] {
        let ranges = try Self.spans(spec:spec,seconds:seconds)
        guard ranges.count >= 2 else { throw BatchRenderProblem.checkpoint }
        return try await collect(spec:spec,ranges:ranges,source:source,engine:engine,scratch:scratch,
                                 progress:progress,make:make)
    }

    /// Also support prevalidated native master cuts of unequal durations. A
    /// reused silent part is decoded with the caller's backend before reuse.
    func collect(spec:BatchMovieSpec,ranges:[Range<Int>],source:String,engine:String,scratch:URL,
                 progress: @escaping @Sendable (Double) -> Void,
                 verify: ((BatchMovie) async throws -> Void)? = nil,
                 pictureSpans: [PictureSpan]? = nil,
                 make: (Range<Int>, BatchMovieSpec, URL) async throws -> Void) async throws -> [BatchMovie] {
        try spec.validate()
        guard pictureSpans.map({ $0.count == ranges.count }) ?? true else { throw BatchRenderProblem.checkpoint }
        guard (1...3600).contains(ranges.count), !source.isEmpty, source.utf8.count <= 512,
              !engine.isEmpty, engine.utf8.count <= 256 else { throw BatchRenderProblem.checkpoint }
        var edge = 0
        for range in ranges {
            guard !range.isEmpty, range.lowerBound == edge, range.upperBound <= spec.frames
            else { throw BatchRenderProblem.checkpoint }
            edge = range.upperBound
        }
        guard edge == spec.frames else { throw BatchRenderProblem.checkpoint }
        try ensureFolder()
        let stamps: [(BatchMovieSpec,Stamp)] = try ranges.enumerated().map { i,range in
            let chunk = BatchMovieSpec(width:spec.width,height:spec.height,fps:spec.fps,frames:range.count,hasAudio:false,
                                       frameRateDenominator:spec.frameRateDenominator)
            let stamp: Stamp
            if let picture = pictureSpans?[i] {
                guard !picture.source.isEmpty,picture.source.utf8.count <= 512,
                      (0..<(Int.max-range.count)).contains(picture.first) else { throw BatchRenderProblem.checkpoint }
                // A master cut is already encoded on the source shot's
                // original clock. A shifted position in the reel or a new mix
                // does not change those silent frames.
                stamp = Stamp(revision:2,engine:engine,source:picture.source,full:chunk,
                              lower:picture.first,upper:picture.first+range.count)
            } else {
                stamp = Stamp(revision:1,engine:engine,source:source,full:spec,
                              lower:range.lowerBound,upper:range.upperBound)
            }
            return (chunk,stamp)
        }
        let imports: [Int:URL] = try pictureSpans == nil ? [:] : stagedMatches(stamps.map { $0.1 },scratch:scratch)
        defer { for url in imports.values { try? FileManager.default.removeItem(at:url) } }
        var movies: [BatchMovie] = [], reused = 0
        for (i, range) in ranges.enumerated() {
            try Task.checkCancellation()
            let video = folder.appendingPathComponent("\(i).mp4"), meta = folder.appendingPathComponent("\(i).json")
            let (chunk,stamp) = stamps[i]
            let digest: String
            let hit: Bool
            let candidate = try matching(stamp,metadata:meta,video:video)
            // A digest mismatch is an invalid local part. A decoder error on
            // intact bytes can be environmental; stop and preserve that part.
            if let saved = candidate, let verify {
                try await verify(BatchMovie(url:video,spec:chunk,digest:saved))
            }
            if let saved = candidate {
                digest = saved
                reused += 1
                hit = true
            } else {
                try Task.checkCancellation()
                let imported = imports[i]
                let pending = imported ?? scratch.appendingPathComponent("span-" + UUID().uuidString + ".mp4")
                defer { try? FileManager.default.removeItem(at:pending) }
                if imported == nil { try await make(range,chunk,pending) }
                if let verify { try await verify(BatchMovie(url:pending,spec:chunk)) }
                try Task.checkCancellation()
                digest = try BatchCheckpoint.digest(pending)
                let receipt = try JSONEncoder().encode(Receipt(stamp:stamp,digest:digest))
                guard receipt.count <= 4096 else { throw BatchRenderProblem.checkpoint }
                // A power loss after either operation leaves a missing or
                // mismatched receipt, never a false successful resume.
                _ = try regularOrMissing(meta)
                if try regularOrMissing(video) { try FileManager.default.removeItem(at:video) }
                try FileManager.default.moveItem(at:pending,to:video)
                try receipt.write(to:meta,options:.atomic)
                hit = imported != nil
                if hit { reused += 1 }
            }
            movies.append(BatchMovie(url:video,spec:chunk,digest:digest))
            report(Event(completed:i+1,total:ranges.count,reused:reused,lastSpan:range,reusedLast:hit))
            progress(0.8 * Double(range.upperBound) / Double(spec.frames))
        }
        // A previously validated early span could have changed during the rest
        // of a long render. A final audit precedes stream copy on both backends.
        for movie in movies {
            try Task.checkCancellation()
            guard try BatchCheckpoint.digest(movie.url) == movie.digest else { throw BatchRenderProblem.badMedia }
        }
        if pictureSpans != nil {
            // This workspace retains only one silent part per active slot.
            for url in try FileManager.default.contentsOfDirectory(at:folder,includingPropertiesForKeys:nil) {
                guard ["mp4","json"].contains(url.pathExtension),
                      let n = Int(url.deletingPathExtension().lastPathComponent),n >= ranges.count,n < 3600,
                      String(n) == url.deletingPathExtension().lastPathComponent,
                      (try? regularOrMissing(url)) == true else { continue }
                try? FileManager.default.removeItem(at:url)
            }
        }
        return movies
    }

    /// Pin moved parts before the destination slots can be overwritten. The
    /// final collection still verifies and commits the same bytes as a retry.
    private func stagedMatches(_ stamps:[Stamp],scratch:URL) throws -> [Int:URL] {
        let fm = FileManager.default
        var receipts: [Stamp:[Int]] = [:]
        for url in try fm.contentsOfDirectory(at:folder,includingPropertiesForKeys:nil) {
            guard url.pathExtension == "json",
                  let n = Int(url.deletingPathExtension().lastPathComponent),(0..<3600).contains(n),
                  String(n) == url.deletingPathExtension().lastPathComponent,
                  (try? regularOrMissing(url)) == true,
                  let attrs = try? fm.attributesOfItem(atPath:url.path),
                  let size = (attrs[.size] as? NSNumber)?.intValue,(1...4096).contains(size),
                  let bytes = try? Data(contentsOf:url),bytes.count == size,
                  let receipt = try? JSONDecoder().decode(Receipt.self,from:bytes),receipt.stamp.revision == 2
            else { continue }
            receipts[receipt.stamp,default:[]].append(n)
        }
        var result: [Int:URL] = [:]
        var succeeded = false
        defer { if !succeeded { for url in result.values { try? fm.removeItem(at:url) } } }
        for (i,stamp) in stamps.enumerated() {
            try Task.checkCancellation()
            guard let candidates = receipts[stamp],!candidates.contains(i) else { continue }
            for n in candidates {
                let movie = folder.appendingPathComponent("\(n).mp4")
                let meta = folder.appendingPathComponent("\(n).json")
                guard let digest = try matching(stamp,metadata:meta,video:movie) else { continue }
                let copy = scratch.appendingPathComponent("reuse-"+UUID().uuidString+".mp4")
                guard (try? fm.linkItem(at:movie,to:copy)) != nil else { continue }
                guard (try? BatchCheckpoint.digest(copy)) == digest else {
                    try? fm.removeItem(at:copy)
                    continue
                }
                result[i] = copy
                break
            }
        }
        succeeded = true
        return result
    }
}


/// Recovery identifies a fixed master snapshot, backend and options. No
/// arbitrary paths, media or commands enter through its small private journal.
struct MasterCutRecovery: Codable, Equatable, Sendable {
    let revision: Int
    let source: String
    let engine: String
    let settings: BatchRenderSettings
    let spec: BatchMovieSpec

    // The CLI holds an exclusive output-directory lease.
    static let cliJob = UUID(uuid:(0x41,0x4e,0x49,0x4d,0x55,0x53,0x45,0x2d,0x4d,0x41,0x53,0x54,0x45,0x52,0,1))
    static func ranges(_ cuts:[Int],through total:Int) throws -> [Range<Int>] {
        guard !cuts.isEmpty, cuts.count <= 2048, total > 0 else { throw BatchRenderProblem.checkpoint }
        var head = 0, result = [Range<Int>]()
        for cut in cuts {
            guard cut > 0, cut <= total-head else { throw BatchRenderProblem.checkpoint }
            result.append(head..<(head+cut)); head += cut
        }
        guard head == total else { throw BatchRenderProblem.checkpoint }
        return result
    }

    static func job(_ key:String) throws -> UUID {
        let chars = Array(key.prefix(32))
        guard chars.count == 32 else { throw BatchRenderProblem.checkpoint }
        let bytes = stride(from:0,to:32,by:2).compactMap {
            UInt8(String(chars[$0...($0+1)]),radix:16)
        }
        guard bytes.count == 16 else { throw BatchRenderProblem.checkpoint }
        return UUID(uuid:(bytes[0],bytes[1],bytes[2],bytes[3],bytes[4],bytes[5],bytes[6],bytes[7],
                          bytes[8],bytes[9],bytes[10],bytes[11],bytes[12],bytes[13],bytes[14],bytes[15]))
    }

    func open(in folder:URL,resume:Bool) throws {
        let url = folder.appendingPathComponent("master-recovery.json")
        if resume {
            let attrs = try FileManager.default.attributesOfItem(atPath:url.path)
            guard attrs[.type] as? FileAttributeType == .typeRegular,
                  let size = attrs[.size] as? NSNumber, (1...4096).contains(size.intValue) else {
                throw BatchRenderProblem.checkpoint
            }
            let data = try Data(contentsOf:url)
            guard data.count == size.intValue, try JSONDecoder().decode(Self.self,from:data) == self else {
                throw BatchRenderProblem.checkpoint
            }
        } else {
            let data = try JSONEncoder().encode(self)
            guard data.count <= 4096 else { throw BatchRenderProblem.checkpoint }
            try data.write(to:url,options:.withoutOverwriting)
        }
    }
}

/// A bounded, one-slot workspace pin. Structural Codable equality, not the
/// order a process happens to encode its UUID-keyed dictionaries/sets in,
/// decides whether a reopened draft owns the same immutable picture parts.
enum MasterCutSnapshot {
    private struct Record<T:Codable & Equatable>:Codable,Equatable {
        let version:Int
        let input:String
        let value:T
    }

    static func pin<T:Codable & Equatable>(_ value:T,input:String,at path:URL,
        limit:Int = 192*1024*1024,fingerprint:(Data)->String) throws -> (current:String,superseded:String?) {
        let stamp = Record(version:1,input:input,value:value)
        var old:String?
        do {
            let attrs = try FileManager.default.attributesOfItem(atPath:path.path)
            guard attrs[.type] as? FileAttributeType == .typeRegular,
                  let size = (attrs[.size] as? NSNumber)?.intValue, (1...limit).contains(size)
            else { throw BatchRenderProblem.checkpoint }
            let data = try Data(contentsOf:path,options:.mappedIfSafe)
            guard data.count == size else { throw BatchRenderProblem.checkpoint }
            let previous = try JSONDecoder().decode(Record<T>.self,from:data)
            guard previous.version == 1 else { throw BatchRenderProblem.checkpoint }
            if previous == stamp { return (fingerprint(data),nil) }
            old = fingerprint(data)
        } catch let error as CocoaError where [.fileNoSuchFile,.fileReadNoSuchFile].contains(error.code) {}
        try Task.checkCancellation()
        let data = try JSONEncoder().encode(stamp)
        guard (1...limit).contains(data.count), try JSONDecoder().decode(Record<T>.self,from:data) == stamp
        else { throw BatchRenderProblem.checkpoint }
        let digest = fingerprint(data)
        try data.write(to:path,options:.atomic)
        return (digest,old)
    }
}
