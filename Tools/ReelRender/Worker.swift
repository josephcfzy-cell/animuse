import Foundation

private extension BatchMovieSpec {
    var wireRate: String { "\(numerator)/\(denominator)" }
    // Keep existing integer outputs and caches at 1024 ticks/frame. NTSC
    // uses the numerator as its natural clock and exactly 1001 ticks/frame.
    var ticksPerFrame: Int { denominator == 1 ? 1024 : denominator }
    var videoScale: Int { denominator == 1 ? 1024 * fps : numerator }
    var movieScale: Int { denominator == 1 ? 48_000 * fps : 240_000 }
}

/// Host-only adapter. The app's queue, project decoder, shot dimensions, frame
/// clock, pose evaluation and camera exposure are not reimplemented here.
struct ReelWorker: BatchRenderWorker {
    let sources: [String: URL]
    let orderedIDs: [String]
    let ffmpeg: URL
    let ffprobe: URL


    /// Render each document from a rechecked, read-only source. The temporary
    /// document/audio are confined to the queue's private per-job directory.
    func load(_ id: String, settings: BatchRenderSettings, in scratch: URL) throws -> BatchProjectInput {
        guard let source = sources[id] else { throw BatchRenderProblem.invalidSource }
        let (data, hash) = try Self.input(source)
        guard id == hash else { throw CLIProblem("Source changed; start a new output directory.") }
        let p: Project
        if source.pathExtension.lowercased() == "animuse-pack" {
            if settings.includeAudio {
                let pack = try ProjectPack.load(data)
                p = pack.0
                if let sound = p.audio {
                    guard let audio = pack.1, !audio.isEmpty, pack.2 == sound.fileName,
                          ProjectFile.isFileName(sound.fileName) else { throw DocumentLibrary.LibraryError.missingAudio }
                    let folder = scratch.appendingPathComponent("audio")
                    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
                    try audio.write(to: folder.appendingPathComponent(sound.fileName), options: .withoutOverwriting)
                }
            } else {
                p = try ProjectPack.load(data).0
            }
        } else {
            p = try ProjectFile.decode(data)
            if settings.includeAudio, p.audio != nil {
                throw CLIProblem("Pack your audio in .animuse-pack or explicitly choose --mute. No external path is read.")
            }
        }
        try StandaloneSVG.checkRaster(p)
        let library = DocumentLibrary(directory: scratch.appendingPathComponent("project"))
        let handle = DocumentLibrary.draft(name: "clip")
        _ = try library.save(p, to: handle)
        return try BatchProjectInput(library: library, id: handle.id, audioDirectory: scratch.appendingPathComponent("audio"),
                                     settings: settings)
    }

    static func input(_ url: URL) throws -> (Data, String) {
        let ext = url.pathExtension.lowercased()
        let a = try FileManager.default.attributesOfItem(atPath: url.path)
        guard ["animuse", "animuse-pack"].contains(ext), a[.type] as? FileAttributeType == .typeRegular,
              let n = (a[.size] as? NSNumber)?.intValue, (1...320 * 1024 * 1024).contains(n)
        else { throw CLIProblem("Use local .animuse or .animuse-pack regular files ≤ 320 MiB.") }
        let bytes = try Data(contentsOf: url)
        guard bytes.count == n else { throw BatchRenderProblem.invalidSource }
        return (bytes, ext + "-" + PortableMedia.fingerprint(bytes).sha256)
    }

    /// Never invoke a shell or trust an archive filename as a command. FFmpeg
    /// writes only private scratch files, without overwrite, stdin or network IO.
    @discardableResult
    private func run(_ args: [String], probe: Bool = false, stream: FileHandle? = nil,
                     feed: ((FileHandle) throws -> Void)? = nil) async throws -> Data {
        try Task.checkCancellation()
        let child = Process()
        child.executableURL = probe ? ffprobe : ffmpeg
        child.arguments = ["-v", "error"] + (probe ? [] : ["-xerror", "-nostdin", "-n", "-filter_threads", "1"]) + args
        let sink = Pipe(), pipe = Pipe()
        if let stream { child.standardOutput = stream }
        else if probe { child.standardOutput = sink }
        else { child.standardOutput = FileHandle.nullDevice }
        if feed != nil { child.standardInput = pipe }
        else { child.standardInput = FileHandle.nullDevice }
        return try await withTaskCancellationHandler {
            try child.run()
            defer {
                // A cancellation immediately after run() can precede the feed
                // block. Close stdin before waiting, even in that narrow window.
                if feed != nil { try? pipe.fileHandleForWriting.close() }
                if child.isRunning { child.terminate() }
                child.waitUntilExit()
            }
            try Task.checkCancellation()
            if let feed {
                defer { try? pipe.fileHandleForWriting.close() }
                try feed(pipe.fileHandleForWriting)
            }
            let bytes = probe ? try sink.fileHandleForReading.readToEnd() ?? Data() : Data()
            child.waitUntilExit()
            try Task.checkCancellation()
            guard child.terminationReason == .exit, child.terminationStatus == 0 else {
                throw CLIProblem(probe ? "Could not decode the MP4 for verification." : "Encoder or audio decoder failed.")
            }
            return bytes
        } onCancel: {
            if child.isRunning { child.terminate() }
        }
    }

    /// Force a single audio stream from a closed allowlist of demuxers. No
    /// HLS, FFconcat, playlist protocols, or automatic media discovery.
    private func appendPCM(_ source: URL?, frames: Int, to destination: FileHandle, in folder: URL, pad: Bool = true) async throws {
        guard frames > 0 else { throw BatchRenderProblem.badMedia }
        let need = frames * 4
        var written = 0
        if let source {
            let raw = folder.appendingPathComponent(UUID().uuidString + ".s16")
            defer { try? FileManager.default.removeItem(at: raw) }
            try await run(["-protocol_whitelist","file","-format_whitelist","wav,aiff,mp3,mov,mp4,m4a,3gp,3g2,mj2,flac,aac,ogg,caf",
                "-i",source.path,"-map","0:a:0","-ac","2","-ar","48000","-af","aresample=48000,atrim=end_sample=\(frames)",
                "-c:a","pcm_s16le","-f","s16le",raw.path])
            let file = try FileHandle(forReadingFrom: raw)
            defer { try? file.close() }
            while let block = try file.read(upToCount: 262144), !block.isEmpty {
                try Task.checkCancellation()
                guard written + block.count <= need else { throw BatchRenderProblem.badMedia }
                try destination.write(contentsOf: block)
                written += block.count
            }
            guard written > 0, written % 4 == 0 else { throw BatchRenderProblem.badMedia }
        }
        while pad && written < need {
            try Task.checkCancellation()
            let n = min(need - written, 262144)
            try destination.write(contentsOf: Data(count: n))
            written += n
        }
    }

    private func create(_ url: URL) throws -> FileHandle {
        try Data().write(to: url, options: .withoutOverwriting)
        return try FileHandle(forWritingTo: url)
    }

    private func finish(_ spec: BatchMovieSpec, sound: URL, url: URL) -> [String] {
        let audio = spec.hasAudio ? [
            "-f","s16le","-ar","48000","-ac","2","-i",sound.path,
            "-map","0:v:0","-map","1:a:0","-c:a","aac","-b:a","192k","-threads:a","1"
        ] : ["-map","0:v:0","-an"]
        // Movie timebase is
        // exactly divisible by both the frame rate and the audio sample rate.
        return audio + ["-video_track_timescale","\(spec.videoScale)","-movie_timescale","\(spec.movieScale)",
                        "-map_metadata","-1","-movflags","+faststart",url.path]
    }

    private func encode(_ input: BatchProjectInput, to url: URL, span: Range<Int>? = nil, progress: @escaping @Sendable (Double) -> Void) async throws {
        let p = input.project, original = input.spec
        let range = span ?? (0..<original.frames)
        guard !range.isEmpty, range.lowerBound >= 0, range.upperBound <= original.frames else {
            throw BatchRenderProblem.invalidSource
        }
        let spec = BatchMovieSpec(width:original.width,height:original.height,fps:original.fps,frames:range.count,
                                  hasAudio:span == nil && original.hasAudio,frameRateDenominator:original.frameRateDenominator)
        let folder = url.deletingLastPathComponent()
        let pcm = folder.appendingPathComponent("mixed.s16")
        if spec.hasAudio, let sound = input.audioURL {
            let file = try create(pcm)
            defer { try? file.close() }
            try await appendPCM(sound, frames: spec.samples(spec.frames), to: file, in: folder)
        }
        var tail = finish(spec, sound: pcm, url: url)
        tail.insert(contentsOf: ["-c:v","libx264","-pix_fmt","yuv420p","-bf","0","-g","\(2 * spec.fps)",
                                 "-preset","fast","-crf","16","-threads:v","1"], at: tail.count - 1)
        try await run(["-f","rawvideo","-pix_fmt","bgra","-video_size","\(spec.width)x\(spec.height)",
                       "-framerate",spec.wireRate,"-i","pipe:0"] + tail) { handle in
            for frame in range {
                try Task.checkCancellation()
                let t = spec.seconds(frame)
                let pixels = try SVGHost.exposedPixels(p,t,spec.width,spec.height)
                guard pixels.count == spec.width * spec.height * 4 else { throw FrameDeliveryProblem.pixels }
                try pixels.withUnsafeBytes { try handle.write(contentsOf: $0) }
                progress(0.93 * Double(frame + 1 - range.lowerBound) / Double(spec.frames))
            }
        }
    }

    /// No generational loss at a cut. Each clip starts at an IDR and is encoded
    /// without B frames. Reclock elementary H.264 in display order. Rebuild audio
    /// from the original project masters, never concatenate padded AAC packets.
    private func assemble(_ plan: BatchReelPlan, to url: URL, segmentedShot: BatchProjectInput? = nil,
                          progress: @escaping @Sendable (Double) -> Void) async throws {
        if let shot = segmentedShot {
            guard !plan.result.hasAudio, plan.result.frames == shot.spec.frames,
                  plan.result.wireRate == shot.spec.wireRate, plan.result.width == shot.spec.width,
                  plan.result.height == shot.spec.height else { throw BatchRenderProblem.incompatible }
        } else if plan.cuts.count != orderedIDs.count { throw BatchRenderProblem.incompatible }
        let spec = segmentedShot?.spec ?? plan.result, folder = url.deletingLastPathComponent()
        let raw = folder.appendingPathComponent("picture.h264"), pcm = folder.appendingPathComponent("sound.s16")
        let video = try create(raw), sound = try create(pcm)
        defer { try? video.close(); try? sound.close() }
        for (index, cut) in plan.cuts.enumerated() {
            try Task.checkCancellation()
            let shot = cut.movie
            try await run(["-protocol_whitelist","file","-f","mov","-i",shot.url.path,"-map","0:v:0","-c:v","copy",
                           "-bsf:v","h264_mp4toannexb","-f","h264","pipe:1"], stream: video)
            if spec.hasAudio && segmentedShot == nil {
                let a = spec.samples(cut.startFrame)
                let b = spec.samples(cut.startFrame + shot.spec.frames)
                let temp = folder.appendingPathComponent(UUID().uuidString)
                try FileManager.default.createDirectory(at: temp, withIntermediateDirectories: false)
                defer { try? FileManager.default.removeItem(at: temp) }
                let source = shot.spec.hasAudio ? try load(orderedIDs[index], settings: BatchRenderSettings(), in: temp).audioURL : nil
                guard !shot.spec.hasAudio || source != nil else { throw BatchRenderProblem.badMedia }
                try await appendPCM(source, frames: b - a, to: sound, in: temp)
            }
            progress(0.75 * Double(index + 1) / Double(plan.cuts.count))
        }
        try video.close()
        if let shot = segmentedShot, spec.hasAudio {
            guard let source = shot.audioURL else { throw BatchRenderProblem.badMedia }
            try await appendPCM(source, frames:spec.samples(spec.frames),to:sound,in:folder)
        }
        try sound.close()
        let timed = try await clocked(spec, stream: raw, in: folder, name: "timed.mp4")
        var tail = finish(spec, sound: pcm, url: url)
        tail.insert(contentsOf: ["-c:v","copy","-bsf:v",restamp(spec)], at: tail.count - 1)
        try await run(["-f","mov","-i",timed.path] + tail)
    }

    /// The elementary stream carries no timestamps, and FFmpeg reads it in a
    /// fixed fine time base, rounding each frame's length: 75 frames at 29 fps
    /// came out one tick long. Give the frames their track time base first.
    /// (`-r` as an input option is gone in FFmpeg 9, and `setts` with
    /// `time_base=` is read differently by FFmpeg 6 and 9.)
    private func clocked(_ spec: BatchMovieSpec, stream: URL, in folder: URL, name: String) async throws -> URL {
        let timed = folder.appendingPathComponent(name)
        try await run(["-framerate",spec.wireRate,"-f","h264","-i",stream.path,"-map","0:v:0","-an","-c:v","copy",
                       "-video_track_timescale","\(spec.videoScale)","-movie_timescale","\(spec.movieScale)",
                       "-map_metadata","-1",timed.path])
        return timed
    }

    /// Number the frames in the track time base: whole ticks from the first.
    private func restamp(_ spec: BatchMovieSpec) -> String {
        let step = spec.ticksPerFrame
        return "setts=pts=N*\(step):dts=N*\(step):duration=\(step)"
    }

    private struct StreamInfo: Decodable {
        struct Track: Decodable {
            let codec_type: String, codec_name: String
            let width: Int?, height: Int?, nb_frames: String?, time_base: String?
            let duration_ts: Int?, start_pts: Int?, channels: Int?, sample_rate: String?
        }
        let streams: [Track]
    }

    private func verify(_ spec: BatchMovieSpec, at url: URL) async throws {
        let info = try await run(["-show_entries","stream=codec_name,codec_type,width,height,time_base,start_pts,duration_ts,nb_frames,channels,sample_rate",
                                  "-of","json",url.path], probe: true)
        let streams = try JSONDecoder().decode(StreamInfo.self, from: info).streams
        guard streams.count == (spec.hasAudio ? 2 : 1), let v = streams.first,
              v.codec_type == "video", v.codec_name == "h264", v.width == spec.width, v.height == spec.height,
              v.nb_frames == String(spec.frames), v.time_base == "1/\(spec.videoScale)",
              v.start_pts == 0, v.duration_ts == spec.frames * spec.ticksPerFrame else { throw BatchRenderProblem.badMedia }
        if spec.hasAudio {
            let a = streams[1], expected = spec.samples(spec.frames)
            guard a.codec_type == "audio", a.codec_name == "aac", a.channels == 2, a.sample_rate == "48000",
                  a.start_pts == 0, a.time_base == "1/48000", let n = a.duration_ts, abs(n - expected) <= 1 else {
                throw BatchRenderProblem.badMedia
            }
        }
        // ffprobe -show_frames decodes, unlike reading packet counts or the MP4 header.
        let pts = try await run(["-threads","1","-select_streams","v:0","-show_entries","frame=pts",
                                 "-of","csv=p=0",url.path], probe: true)
        let lines = String(decoding: pts, as: UTF8.self).split(whereSeparator: \.isNewline)
        guard lines.count == spec.frames else { throw BatchRenderProblem.badMedia }
        for (i, line) in lines.enumerated() {
            guard Int(line.prefix(while: { $0 != "," })) == spec.ticksPerFrame * i else { throw BatchRenderProblem.badMedia }
        }
        if spec.hasAudio {
            try await run(["-f","mov","-i",url.path,"-map","0:a:0","-f","null","-"])
        }
    }

    func render(_ request: BatchRenderRequest, to url: URL, progress: @escaping @Sendable (Double) -> Void) async throws -> BatchMovieSpec {
        try await render(request,to:url,cache:nil,progress:progress)
    }

    func render(_ request: BatchRenderRequest, to url: URL, cache: BatchSliceCache?,
                progress: @escaping @Sendable (Double) -> Void) async throws -> BatchMovieSpec {
        let spec: BatchMovieSpec
        switch request {
        case .document(let id, let settings):
            let input = try load(id, settings: settings, in: url.deletingLastPathComponent())
            spec = input.spec
            let seconds = settings.segmentSeconds ?? input.project.renderCheckpointSeconds
            let ranges = try BatchSliceCache.spans(spec:spec,seconds:seconds)
            if let cache, let seconds, !ranges.isEmpty {
                let tracked = cache.withObserver { info in
                    ReelRender.event(["event":"span", "completed":info.completed, "total":info.total,
                                      "reused":info.reusedLast, "from":info.lastSpan.lowerBound,
                                      "until":info.lastSpan.upperBound])
                }
                let chunks = try await tracked.collect(spec:spec,seconds:seconds,source:id,
                        engine:"scene-v8-linux-svg-x264-crf16",scratch:url.deletingLastPathComponent(),
                        progress:progress) { span, chunk, dest in
                    try await encode(input,to:dest,span:span) { value in
                        progress(0.8 * (Double(span.lowerBound) + value * Double(span.count)) / Double(input.spec.frames))
                    }
                    try await verify(chunk,at:dest)
                }
                try await assemble(try BatchReelPlan(chunks),to:url,segmentedShot:input) { progress(0.8 + 0.18 * $0) }
            } else { try await encode(input, to: url, progress: progress) }
        case .reel(let plan):
            spec = plan.result
            try await assemble(plan, to: url, progress: progress)
        }
        progress(0.95)
        try await verify(spec, at: url)
        return spec
    }
}

extension ReelWorker {
    /// Cache only independently decodable silent cuts. Keep the common final
    /// A/V clock and lay back the original J/L mix once, without AAC seams.
    private func recoverMaster(_ plan:FilmMasterMedia.Plan,source:String,cache:BatchSliceCache,
                               engine:String,scratch:URL,mix:URL,to output:URL) async throws {
        let spec = plan.spec
        let ranges = try MasterCutRecovery.ranges(plan.master.cuts.map(\.count),through:spec.frames)
        let byStart = Dictionary(uniqueKeysWithValues:ranges.enumerated().map { ($0.element.lowerBound,$0.offset) })
        let watched = cache.withObserver { info in
            guard let index = byStart[info.lastSpan.lowerBound] else { return }
            let c = plan.master.cuts[index]
            ReelRender.event(["event":"master_cut","index":index,"source":c.pictureSource,"frame":info.lastSpan.lowerBound,
                              "sourceFrame":c.pictureStart,"frames":c.count,"reused":info.reusedLast])
        }
        let parts = try await watched.collect(spec:spec,ranges:ranges,source:source,engine:engine,
                          scratch:scratch,progress:{ _ in },verify:{ movie in try await verify(movie.spec,at:movie.url) }) { span,chunk,dest in
            guard let i = byStart[span.lowerBound], let shot = plan.shots[plan.master.cuts[i].pictureSource]
            else { throw FilmMaster.Problem.source }
            let start = plan.master.cuts[i].pictureStart
            var tail = finish(chunk,sound:mix,url:dest)
            tail.insert(contentsOf:["-c:v","libx264","-pix_fmt","yuv420p","-bf","0","-g","\(2*chunk.fps)",
                                    "-preset","fast","-crf","16","-threads:v","1"],at:tail.count-1)
            try await run(["-f","rawvideo","-pix_fmt","bgra","-video_size","\(chunk.width)x\(chunk.height)",
                           "-framerate",chunk.wireRate,"-i","pipe:0"] + tail) { handle in
                for f in start..<(start+span.count) {
                    try Task.checkCancellation()
                    let pixels = try SVGHost.exposedPixels(shot.picture,spec.seconds(f),spec.width,spec.height)
                    guard pixels.count == spec.width*spec.height*4 else { throw FrameDeliveryProblem.pixels }
                    try pixels.withUnsafeBytes { try handle.write(contentsOf:$0) }
                }
            }
        }
        let raw = scratch.appendingPathComponent("verified-master.h264")
        let stream = try create(raw)
        defer { try? stream.close() }
        for part in parts {
            try await run(["-protocol_whitelist","file","-f","mov","-i",part.url.path,"-map","0:v:0","-c:v","copy",
                           "-bsf:v","h264_mp4toannexb","-f","h264","pipe:1"],stream:stream)
        }
        try stream.close()
        let timed = try await clocked(spec,stream:raw,in:scratch,name:"timed-master.mp4")
        var tail = finish(spec,sound:mix,url:output)
        if spec.hasAudio { tail.replaceSubrange(0..<6,with:["-f","wav"]) }
        tail.insert(contentsOf:["-c:v","copy","-bsf:v",restamp(spec)],at:tail.count-1)
        try await run(["-f","mov","-i",timed.path] + tail)
    }

    /// Render the explicitly selected edit, not a queue of reduced intermediate
    /// movies. Each frame is sampled directly from the unchanged source scene.
    func renderMaster(id:String,settings:BatchRenderSettings,directory:URL,
                      recovery:Bool = false,resume:Bool = false) async throws {
        typealias Media = FilmMasterMedia
        guard let source = sources[id] else { throw BatchRenderProblem.invalidSource }
        let (data, hash) = try Self.input(source)
        guard hash == id else { throw BatchRenderProblem.invalidSource }
        let fm = FileManager.default
        let scratch = directory.appendingPathComponent(".master-"+UUID().uuidString)
        try fm.createDirectory(at:scratch,withIntermediateDirectories:false,attributes:[.posixPermissions:0o700])
        defer { try? fm.removeItem(at:scratch) }
        let p: Project
        var current: URL?
        if source.pathExtension.lowercased() == "animuse-pack" {
            let (doc,bytes,name) = try ProjectPack.load(data)
            p = doc
            if settings.includeAudio, let sound = p.audio, let bytes {
                guard name == sound.fileName else { throw FilmMaster.Problem.mix }
                let url = scratch.appendingPathComponent("active.audio")
                try bytes.write(to:url,options:.withoutOverwriting)
                current = url
            }
        } else { p = try ProjectFile.decode(data) }
        let plan = try Media.Plan(project:p,currentAudio:current,scratch:scratch,settings:settings)
        for n in Set(plan.master.cuts.map(\.pictureSource)) {
            guard let shot = plan.shots[n] else { throw FilmMaster.Problem.source }
            try StandaloneSVG.checkRaster(shot.picture)
        }
        let spec = plan.spec, file = scratch.appendingPathComponent("film.mp4")
        let target = directory.appendingPathComponent("Animuse-Master.mp4")
        guard !fm.fileExists(atPath:target.path) else { throw CLIProblem("Final master already exists. Nothing was overwritten.") }
        let engine = recovery
            ? try "master-v1-linux-svg-x264-crf16|" + BatchCheckpoint.digest(ffmpeg.resolvingSymlinksInPath()) +
                    "|" + BatchCheckpoint.digest(ffprobe.resolvingSymlinksInPath())
            : ""
        let cache = recovery ? BatchSliceCache(parent:directory,job:MasterCutRecovery.cliJob) : nil
        if cache != nil {
            try MasterCutRecovery(revision:1,source:id,engine:engine,settings:settings,spec:spec)
                .open(in:directory,resume:resume)
        }
        let mix = scratch.appendingPathComponent("mix.wav")
        var rate = 0
        if spec.hasAudio {
            var files = [Int:URL]()
            for n in plan.audioSources {
                guard let shot = plan.shots[n], let sound = shot.sound else { throw FilmMaster.Problem.mix }
                let url = scratch.appendingPathComponent("audio-\(n).s16")
                let handle = try create(url)
                defer { try? handle.close() }
                let frames = try FilmMaster.sourceFrames(shot.picture)
                try await appendPCM(sound,frames:spec.samples(frames),to:handle,in:scratch,pad:false)
                files[n] = url
            }
            rate = try Media.mix(plan,pcm:files,to:mix)
        }
        if let cache {
            try await recoverMaster(plan,source:id,cache:cache,engine:engine,scratch:scratch,mix:mix,to:file)
        } else {
            var tail = finish(spec,sound:mix,url:file)
            if spec.hasAudio {
                // The common WAV carries the same PCM clock as the native muxer.
                tail.replaceSubrange(0..<6,with:["-f","wav"])
            }
            tail.insert(contentsOf:["-c:v","libx264","-pix_fmt","yuv420p","-bf","0","-g","\(2 * spec.fps)",
                                    "-preset","fast","-crf","16","-threads:v","1"],at:tail.count-1)
            try await run(["-f","rawvideo","-pix_fmt","bgra","-video_size","\(spec.width)x\(spec.height)",
                           "-framerate",spec.wireRate,"-i","pipe:0"] + tail) { handle in
                var cursor = 0
                for (index,c) in plan.master.cuts.enumerated() {
                    guard let shot = plan.shots[c.pictureSource] else { throw FilmMaster.Problem.source }
                    ReelRender.event(["event":"master_cut","index":index,"source":c.pictureSource,"frame":cursor,
                                      "sourceFrame":c.pictureStart,"frames":c.count])
                    for f in c.pictureStart..<(c.pictureStart+c.count) {
                        try Task.checkCancellation()
                        let pixels = try SVGHost.exposedPixels(shot.picture,spec.seconds(f),spec.width,spec.height)
                        guard pixels.count == spec.width * spec.height * 4 else { throw FrameDeliveryProblem.pixels }
                        try pixels.withUnsafeBytes { try handle.write(contentsOf:$0) }
                        cursor += 1
                    }
                }
                guard cursor == spec.frames else { throw FilmMaster.Problem.range }
            }
        }
        try await verify(spec,at:file)
        try Task.checkCancellation()
        try fm.moveItem(at:file,to:target)
        cache?.discard()
        ReelRender.event(["event":"completed","kind":"master","file":target.lastPathComponent,
                          "frames":spec.frames,"fps":spec.rate,"fpsNumerator":spec.numerator,"fpsDenominator":spec.denominator,"width":spec.width,"height":spec.height,
                          "audio":spec.hasAudio,"stereoSampleFrames":rate,"cuts":plan.master.cuts.count])
    }
}
