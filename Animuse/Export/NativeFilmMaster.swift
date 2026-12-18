import Foundation
@preconcurrency import AVFoundation

/// Explicit native export of the saved (or currently previewed) edit. Each
/// shot is rendered using the normal Metal movie pipeline over the original
/// videoSpan. No active-project swap, intermediate keyframe rebake or retime.
private actor NativeMasterCutLease {
    static let shared = NativeMasterCutLease()
    private var active = Set<String>()
    func begin(_ path:String) -> Bool { active.insert(path).inserted }
    func end(_ path:String) { active.remove(path) }
}

enum NativeFilmMaster {
    typealias Media = FilmMasterMedia

    static func stage(url:URL, project:Project, replacing:Int?) async throws -> Project {
        guard url.isFileURL, url.pathExtension.lowercased() == "animuse-pack" else { throw FilmMaster.Problem.source }
        let access = url.startAccessingSecurityScopedResource()
        defer { if access { url.stopAccessingSecurityScopedResource() } }
        let info = try url.resourceValues(forKeys:[.isRegularFileKey,.isSymbolicLinkKey,.fileSizeKey])
        guard info.isRegularFile == true, info.isSymbolicLink != true,
              let n = info.fileSize, (1...FilmMaster.byteLimit).contains(n) else { throw FilmMaster.Problem.source }
        try Task.checkCancellation()
        let data = try Data(contentsOf:url)
        guard data.count == n else { throw FilmMaster.Problem.source }
        var draft = project
        try Media.add(data,to:&draft,replacing:replacing)
        try Task.checkCancellation()
        return draft
    }

    /// Stream a master to the common PCM representation, preserving stereo.
    /// No source is allowed to expand beyond its authored picture duration.
    static func decode(_ source:URL, limit:Int, to destination:URL, start:Int = 0) throws {
        let input = try AVAudioFile(forReading:source,commonFormat:.pcmFormatFloat32,interleaved:false)
        let format = input.processingFormat
        guard input.length > 0, start >= 0,
              start == 0 || (format.sampleRate == 48_000 && AVAudioFramePosition(start) < input.length),
              (1...2).contains(format.channelCount),
              (8000...384000).contains(format.sampleRate),
              let raw = AVAudioPCMBuffer(pcmFormat:format,frameCapacity:8192) else { throw FilmMaster.Problem.mix }
        if start > 0 { input.framePosition = AVAudioFramePosition(start) }
        try Data().write(to:destination,options:.withoutOverwriting)
        let out = try FileHandle(forWritingTo:destination)
        defer { try? out.close() }
        var remaining = limit
        func consume(_ b: AVAudioPCMBuffer) throws {
            guard let channels = b.floatChannelData else { throw FilmMaster.Problem.mix }
            let n = min(remaining,Int(b.frameLength))
            guard n > 0 else { return }
            let left = channels[0], right = channels[format.channelCount == 2 ? 1 : 0]
            var pcm = [Int16](repeating:0,count:n*2)
            func sample(_ x:Float) throws -> Int16 {
                guard x.isFinite else { throw FilmMaster.Problem.mix }
                return Int16(clamping:Int((max(-1,min(1,x))*32768).rounded())).littleEndian
            }
            for i in 0..<n { pcm[i*2] = try sample(left[i]); pcm[i*2+1] = try sample(right[i]) }
            try pcm.withUnsafeBytes { try out.write(contentsOf:$0) }
            remaining -= n
        }
        if format.sampleRate == 48_000 {
            while remaining > 0 {
                try Task.checkCancellation()
                try input.read(into:raw,frameCount:min(raw.frameCapacity,AVAudioFrameCount(remaining)))
                if raw.frameLength == 0 { break }
                try consume(raw)
            }
        } else {
            guard let target = AVAudioFormat(standardFormatWithSampleRate:48000,channels:format.channelCount),
                  let converter = AVAudioConverter(from:format,to:target),
                  let converted = AVAudioPCMBuffer(pcmFormat:target,frameCapacity:8192) else { throw FilmMaster.Problem.mix }
            converter.sampleRateConverterQuality = AVAudioQuality.max.rawValue
            while remaining > 0 {
                try Task.checkCancellation()
                converted.frameLength = 0
                var conversionError:NSError?, readError:Error?
                let state = converter.convert(to:converted,error:&conversionError) { count,status in
                    do {
                        try input.read(into:raw,frameCount:min(raw.frameCapacity,count))
                        if raw.frameLength > 0 { status.pointee = .haveData; return raw }
                    } catch { readError = error }
                    status.pointee = .endOfStream; return nil
                }
                if let readError { throw readError }
                if let conversionError { throw conversionError }
                guard state != .error else { throw FilmMaster.Problem.mix }
                try consume(converted)
                if state == .endOfStream || converted.frameLength == 0 { break }
            }
        }
        guard remaining < limit else { throw FilmMaster.Problem.mix }
        try out.close()
    }

    /// Audition at most eight seconds including adjoining J/L cues. Use the
    /// exact reference mixer. Already-48 kHz material seeks directly to the
    /// needed window; a bounded prefix preserves resampling phase otherwise.
    static func audition(project:Project, near frame:Int) async throws -> Data {
        let work = Task.detached(priority:.userInitiated) {
            let fm = FileManager.default
            let scratch = fm.temporaryDirectory.appendingPathComponent("master-audition-"+UUID().uuidString)
            try fm.createDirectory(at:scratch,withIntermediateDirectories:false,attributes:[.posixPermissions:0o700])
            defer { try? fm.removeItem(at:scratch) }
            let current = project.audio.flatMap { ProjectStore.audioURL(fileName:$0.fileName) }
            let plan = try Media.Plan(project:project,currentAudio:current,scratch:scratch,settings:.init())
            let window = Media.auditionWindow(plan.spec,near:frame)
            var spans = [Int:Media.PCMSpan]()
            let cues = plan.cues.filter { $0.begin < window.upperBound && $0.end > window.lowerBound }
            for id in Set(cues.map(\.source)).sorted() {
                try Task.checkCancellation()
                guard let input = plan.shots[id], let sound = input.sound else { throw FilmMaster.Problem.mix }
                let own = cues.filter { $0.source == id }
                let lo = max(0,own.map { max($0.begin,window.lowerBound)+$0.offset }.min() ?? 0)
                let hi = min(plan.spec.samples(try FilmMaster.sourceFrames(input.picture)),
                             own.map { min($0.end,window.upperBound)+$0.offset }.max() ?? 0)
                let file = try AVAudioFile(forReading:sound)
                let direct = file.processingFormat.sampleRate == 48_000
                // A legacy compressed source may be intentionally short. In
                // that case the same mixer pads with silence, not a new take.
                let origin = direct ? min(lo,max(0,Int(file.length)-1)) : 0
                let limit = hi-origin
                guard limit > 0, limit <= 120*48_000 else { throw FilmMaster.Problem.mix }
                let target = scratch.appendingPathComponent("span-\(id).s16")
                try decode(sound,limit:limit,to:target,start:origin)
                spans[id] = .init(file:target,start:origin)
            }
            let wave = scratch.appendingPathComponent("mix.wav")
            try Media.mixWindow(plan,pcm:spans,samples:window,to:wave)
            try Task.checkCancellation()
            return try Data(contentsOf:wave)
        }
        return try await withTaskCancellationHandler(operation:{ try await work.value },onCancel:{ work.cancel() })
    }

    private struct CutResume {
        let cache: BatchSliceCache
        let scope: String
        let inputPin: URL
        let engine: String
        let audioDigest: String?
    }

    static func render(project:Project,settings:BatchRenderSettings,directory:URL,recoverCuts:Bool = false,recoveryDocument:String? = nil,
                       onCut:@escaping @Sendable (BatchSliceCache.Event)->Void = { _ in },
                       progress:@escaping @Sendable (Double)->Void) async throws -> BatchMovie {
        guard recoverCuts else {
            return try await render(project:project,settings:settings,directory:directory,resume:nil,progress:progress)
        }
        try Task.checkCancellation()
        try FileManager.default.createDirectory(at:directory,withIntermediateDirectories:true)
        let hasLive = settings.includeAudio && project.filmMaster?.cuts.contains(where:{ $0.soundSource == 0 && $0.gain > 0 }) == true
        let audio = hasLive ? project.audio.flatMap { ProjectStore.audioURL(fileName:$0.fileName) } : nil
        let audioDigest = try audio.map(BatchCheckpoint.digest)
        let os = ProcessInfo.processInfo.operatingSystemVersion
        let app = Bundle.main.infoDictionary ?? [:]
        let version = [app["CFBundleShortVersionString"],app["CFBundleVersion"]].map { $0 as? String ?? "unknown" }.joined(separator:".")
        let engine = "master-v3-apple-metal-\(os.majorVersion).\(os.minorVersion).\(os.patchVersion)-\(version)"
        let scope = [recoveryDocument ?? UUID().uuidString,engine,
                     settings.halfSize ? "half" : "full",settings.includeAudio ? "sound" : "mute"]
        let namespace = PortableMedia.fingerprint(Data(scope.joined(separator:"|").utf8)).sha256
        let pin = directory.appendingPathComponent(".animuse-master-picture-"+namespace+".json")
        let claim = pin.standardizedFileURL.path
        guard await NativeMasterCutLease.shared.begin(claim) else { throw BatchRenderProblem.checkpoint }
        do {
            try ProjectFile.validate(project)
            let cache = BatchSliceCache(parent:directory,job:try MasterCutRecovery.job(namespace),report:onCut)
            let result = try await render(project:project,settings:settings,directory:directory,
                resume:.init(cache:cache,scope:namespace,inputPin:pin,engine:engine,audioDigest:audioDigest),progress:progress)
            await NativeMasterCutLease.shared.end(claim)
            return result
        } catch {
            await NativeMasterCutLease.shared.end(claim)
            throw error
        }
    }

    private static func render(project:Project,settings:BatchRenderSettings,directory:URL,resume:CutResume?,
                               progress:@escaping @Sendable (Double)->Void) async throws -> BatchMovie {
        try Task.checkCancellation()
        let fm = FileManager.default
        try fm.createDirectory(at:directory,withIntermediateDirectories:true)
        let scratch = directory.appendingPathComponent(".master-"+UUID().uuidString)
        try fm.createDirectory(at:scratch,withIntermediateDirectories:false)
        defer { try? fm.removeItem(at:scratch) }
        let usesCurrentSound = settings.includeAudio &&
            project.filmMaster?.cuts.contains(where:{ $0.soundSource == 0 && $0.gain > 0 }) == true
        var current = usesCurrentSound ? project.audio.flatMap { ProjectStore.audioURL(fileName:$0.fileName) } : nil
        if let resume, let original = current {
            let ext = original.pathExtension.lowercased()
            guard (1...12).contains(ext.utf8.count), ext.utf8.allSatisfy({ (48...57).contains($0) || (97...122).contains($0) })
            else { throw FilmMaster.Problem.mix }
            let pinned = scratch.appendingPathComponent("recover-audio."+ext)
            try fm.copyItem(at:original,to:pinned)
            guard try BatchCheckpoint.digest(pinned) == resume.audioDigest else { throw FilmMaster.Problem.mix }
            current = pinned
        }
        let plan = try Media.Plan(project:project,currentAudio:current,scratch:scratch,settings:settings)
        let spec = plan.spec
        let mix = scratch.appendingPathComponent("master.wav")
        if spec.hasAudio {
            var pcm = [Int:URL]()
            for id in plan.audioSources {
                try Task.checkCancellation()
                guard let input = plan.shots[id], let audio = input.sound else { throw FilmMaster.Problem.mix }
                let target = scratch.appendingPathComponent("sound-\(id).s16")
                let n = try FilmMaster.sourceFrames(input.picture)
                try decode(audio,limit:spec.samples(n),to:target)
                pcm[id] = target
            }
            try Media.mix(plan,pcm:pcm,to:mix) { progress(0.1*$0) }
            for file in pcm.values { try? fm.removeItem(at:file) }
        }
        var options = ExportOptions()
        options.fps = spec.fps; options.scale = settings.halfSize ? 0.5 : 1
        options.includeAudio = false; options.completeLastFrame = true; options.highQualityMP4 = true
        let ranges = try MasterCutRecovery.ranges(plan.master.cuts.map(\.count),through:spec.frames)
        let byStart = Dictionary(uniqueKeysWithValues:ranges.enumerated().map { ($0.element.lowerBound,$0.offset) })
        func make(_ span:Range<Int>,_ chunk:BatchMovieSpec) async throws -> BatchMovie {
            guard let index = byStart[span.lowerBound] else { throw FilmMaster.Problem.range }
            let cut = plan.master.cuts[index]
            guard let input = plan.shots[cut.pictureSource] else { throw FilmMaster.Problem.source }
            let (w,h) = try Exporter.dimensions(project:input.picture,options:options)
            guard w == spec.width, h == spec.height else { throw FilmMaster.Problem.format }
            let output = try await Exporter().export(project:input.picture,options:options,workingDirectory:scratch,
                                                    videoSpan:cut.pictureStart..<(cut.pictureStart+cut.count)) { amount in
                progress(0.10+0.68*(Double(span.lowerBound)+amount*Double(cut.count))/Double(spec.frames))
            }
            guard output.frameCount == cut.count else { throw BatchRenderProblem.badMedia }
            return BatchMovie(url:output.url,spec:chunk)
        }
        let parts:[BatchMovie]
        if let resume {
            var sourceKeys = [Int:String]()
            for id in Set(plan.master.cuts.map(\.pictureSource)) {
                try Task.checkCancellation()
                if id == 0 {
                    guard var live = plan.shots[0]?.picture else { throw FilmMaster.Problem.source }
                    // Neither track is read by the silent picture exporter.
                    live.audio = nil
                    live.audioArrangement = nil
                    var pin = resume.inputPin
                    let stamp = try MasterCutSnapshot.pin(live,input:"silent-picture",at:pin) {
                        PortableMedia.fingerprint($0).sha256
                    }
                    var flags = URLResourceValues()
                    flags.isExcludedFromBackup = true
                    try pin.setResourceValues(flags)
                    sourceKeys[id] = stamp.current
                } else {
                    sourceKeys[id] = PortableMedia.fingerprint(plan.master.sources[id-1].pack).sha256
                }
            }
            let spans = try plan.master.cuts.map { cut in
                guard let key = sourceKeys[cut.pictureSource] else { throw FilmMaster.Problem.source }
                return BatchSliceCache.PictureSpan(source:key,first:cut.pictureStart)
            }
            parts = try await resume.cache.collect(spec:spec,ranges:ranges,source:resume.scope,engine:resume.engine,
                  scratch:scratch,progress:{ progress(0.10+0.85*$0) },
                  verify:{ try await NativeBatchReel.verify($0) },pictureSpans:spans) { span,chunk,dest in
                let output = try await make(span,chunk)
                try fm.moveItem(at:output.url,to:dest)
            }
        } else {
            var movies = [BatchMovie]()
            for range in ranges {
                try Task.checkCancellation()
                let chunk = BatchMovieSpec(width:spec.width,height:spec.height,fps:spec.fps,frames:range.count,
                                           hasAudio:false,frameRateDenominator:spec.frameRateDenominator)
                let movie = try await make(range,chunk)
                try await NativeBatchReel.verify(movie)
                movies.append(movie)
            }
            parts = movies
        }
        guard let first = parts.first else { throw FilmMaster.Problem.empty }
        let silent:URL
        if parts.count == 1, resume != nil, !spec.hasAudio {
            // Commit via a scratch file, not by consuming the only saved part.
            silent = scratch.appendingPathComponent("single-master.mp4")
            try fm.copyItem(at:first.url,to:silent)
        } else if parts.count == 1 { silent = first.url }
        else {
            silent = scratch.appendingPathComponent("assembly.mp4")
            try await NativeBatchReel.assembleSlices(parts,to:silent) { progress(0.78+0.11*$0) }
        }
        try Task.checkCancellation()
        let staged:URL
        if spec.hasAudio {
            staged = scratch.appendingPathComponent("master.mp4")
            try await Exporter.mux(video:silent,audio:mix,duration:spec.seconds(spec.frames),to:staged)
        } else { staged = silent }
        progress(0.95)
        try await NativeBatchReel.verify(.init(url:staged,spec:spec))
        try Task.checkCancellation()
        let target = directory.appendingPathComponent("Animuse-Master-"+UUID().uuidString+".mp4")
        try fm.moveItem(at:staged,to:target)
        resume?.cache.discard()
        progress(1)
        return BatchMovie(url:target,spec:spec)
    }
}
