import Foundation
@preconcurrency import AVFoundation

/// Explicit native export of the saved (or currently previewed) edit. Each
/// shot is rendered using the normal Metal movie pipeline over the original
/// videoSpan. No active-project swap, intermediate keyframe rebake or retime.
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
    static func decode(_ source:URL, limit:Int, to destination:URL) throws {
        let input = try AVAudioFile(forReading:source,commonFormat:.pcmFormatFloat32,interleaved:false)
        let format = input.processingFormat
        guard input.length > 0, (1...2).contains(format.channelCount),
              (8000...384000).contains(format.sampleRate),
              let raw = AVAudioPCMBuffer(pcmFormat:format,frameCapacity:8192) else { throw FilmMaster.Problem.mix }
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

    static func render(project:Project, settings:BatchRenderSettings, directory:URL,
                       progress:@escaping @Sendable (Double)->Void) async throws -> BatchMovie {
        try Task.checkCancellation()
        let fm = FileManager.default
        try fm.createDirectory(at:directory,withIntermediateDirectories:true)
        let scratch = directory.appendingPathComponent(".master-"+UUID().uuidString)
        try fm.createDirectory(at:scratch,withIntermediateDirectories:false)
        defer { try? fm.removeItem(at:scratch) }
        let usesCurrentSound = settings.includeAudio &&
            project.filmMaster?.cuts.contains(where:{ $0.source == 0 && $0.gain > 0 }) == true
        let current = usesCurrentSound ? project.audio.flatMap { ProjectStore.audioURL(fileName:$0.fileName) } : nil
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
        var parts = [BatchMovie](), cursor = 0
        for cut in plan.master.cuts {
            try Task.checkCancellation()
            guard let input = plan.shots[cut.pictureSource] else { throw FilmMaster.Problem.source }
            let shot = input.picture, start = cursor
            let (w,h) = try Exporter.dimensions(project:shot,options:options)
            guard w == spec.width, h == spec.height else { throw FilmMaster.Problem.format }
            let output = try await Exporter().export(project:shot,options:options,workingDirectory:scratch,
                                                    videoSpan:cut.pictureStart..<(cut.pictureStart+cut.count)) { amount in
                progress(0.10 + 0.68*(Double(start) + amount * Double(cut.count))/Double(spec.frames))
            }
            guard output.frameCount == cut.count else { throw BatchRenderProblem.badMedia }
            let part = BatchMovie(url:output.url,spec:.init(width:w,height:h,fps:spec.fps,frames:cut.count,hasAudio:false,frameRateDenominator:spec.frameRateDenominator))
            try await NativeBatchReel.verify(part)
            parts.append(part); cursor += cut.count
        }
        guard cursor == spec.frames, let first = parts.first else { throw FilmMaster.Problem.empty }
        let silent:URL
        if parts.count == 1 { silent = first.url }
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
        progress(1)
        return BatchMovie(url:target,spec:spec)
    }
}
