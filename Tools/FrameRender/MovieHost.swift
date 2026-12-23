import Foundation
#if os(Linux)
import Glibc
#else
import Darwin
#endif

/// The desktop front end renders project poses itself. The encoder receives
/// only our raw frames and (optionally) the exact, verified pack soundtrack.
/// Never spawn a shell or use executable/argument strings from the manifest.
struct MovieHost {
    let source: FrameBatchPlan.Source
    let plan: MovieBatchPlan
    let ffmpeg: URL
    let ffprobe: URL
    private let format: String?

    /// The first `name` on the caller's PATH, else the usual install roots.
    private static func binary(_ name:String) throws -> URL {
        let path = ProcessInfo.processInfo.environment["PATH"] ?? ""
        let roots = path.split(separator:":",omittingEmptySubsequences:true).map(String.init) +
            ["/usr/bin","/opt/homebrew/bin","/usr/local/bin"]
        for root in roots {
            let url = URL(fileURLWithPath:root).appendingPathComponent(name)
            if FileManager.default.isExecutableFile(atPath:url.path) { return url }
        }
        throw CLIProblem("Install ffmpeg (libx264, AAC) and ffprobe for H.264 output.")
    }

    init(source:FrameBatchPlan.Source,plan:MovieBatchPlan) throws {
        guard SVGHost.canRenderBitmaps else { throw CLIProblem("MP4 requires the librsvg/Cairo renderer.") }
        self.source = source; self.plan = plan
        self.ffmpeg = try Self.binary("ffmpeg")
        self.ffprobe = try Self.binary("ffprobe")
        if plan.audio {
            guard let name = source.audioName, name == source.project.audio?.fileName,
                  let bytes = source.audio, (12...ProjectPack.mixerByteLimit).contains(bytes.count) else {
                throw MovieBatchPlan.Problem.noAudio
            }
            let demuxer = try MovieBatchPlan.demuxer(for:name)
            let b = Array(bytes.prefix(12))
            let signature = String(decoding:b.prefix(4),as:UTF8.self)
            let magic: Bool
            switch demuxer {
            case "wav": magic = ["RIFF","RF64"].contains(signature) && b.suffix(4).elementsEqual("WAVE".utf8)
            case "aiff": magic = signature == "FORM" && ["AIFF","AIFC"].contains(String(decoding:b.suffix(4),as:UTF8.self))
            case "flac": magic = signature == "fLaC"
            case "mov": magic = b[4..<8].elementsEqual("ftyp".utf8)
            case "mp3","aac": magic = b.prefix(3).elementsEqual("ID3".utf8) || (b[0] == 255 && b[1] & 0xe0 == 0xe0)
            default: magic = false
            }
            guard magic else { throw CLIProblem("Embedded audio signature does not match its declared format.") }
            format = demuxer
        } else { format = nil }
    }

    func receipt(input:String,output:String,dryRun:Bool) -> [String:Any] {
        var info:[String:Any] = [
            "ok":true,"input":input,"output":output,"format":"mp4",
            "mode":dryRun ? "preflight" : "verified",
            "video":"h264","frames":plan.range.count,"first":plan.range.lowerBound,"last":plan.range.upperBound-1,
            "frameClock":plan.clock.label,"fps":plan.clock.rate,"width":plan.paddedWidth,"height":plan.paddedHeight,
            "audio":plan.audio, "backend":"librsvg+cairo+ffmpeg"
        ]
        if plan.audio {
            info["audioCodec"] = "aac"; info["sampleRate"] = 48000
            info["sourceSample"] = plan.sampleStart; info["samples"] = plan.sampleCount
        }
        return info
    }

    func write(to destination:URL) throws {
        try Task.checkCancellation()
        let fm = FileManager.default
        let work = destination.deletingLastPathComponent().appendingPathComponent(".movie-" + UUID().uuidString,isDirectory:true)
        try fm.createDirectory(at:work,withIntermediateDirectories:false,attributes:[.posixPermissions:0o700])
        defer { try? fm.removeItem(at:work) }
        let movie = work.appendingPathComponent("movie.mp4")
        var args = ["-hide_banner","-nostdin","-v","error","-xerror","-n","-filter_threads","1",
                    "-f","rawvideo","-pixel_format","bgra","-video_size","\(plan.width)x\(plan.height)",
                    "-framerate",plan.clock.label,"-protocol_whitelist","pipe","-i","pipe:0"]
        if let format, let bytes = source.audio {
            let sound = work.appendingPathComponent("sound.bin")
            try bytes.write(to:sound,options:.withoutOverwriting)
            args += ["-protocol_whitelist","file","-f",format]
            if format == "mov" { args += ["-enable_drefs","0","-use_absolute_path","0"] }
            args += ["-i",sound.path]
        }
        args += ["-map","0:v:0","-map_metadata","-1","-map_chapters","-1","-sn","-dn",
                 "-vf","pad=\(plan.paddedWidth):\(plan.paddedHeight):0:0:color=white,format=yuv420p",
                 "-c:v","libx264","-threads:v","2","-preset","fast","-crf","16","-bf","0",
                 "-video_track_timescale",String(plan.clock.numerator),"-movie_timescale","48000"]
        if plan.audio {
            let end = plan.sampleStart + plan.sampleCount
            // Resample the complete source clock before cutting. Round absolute
            // frame boundaries; individual fractional frames can differ by one
            // sample. Pad short tracks before trimming (including silent tails).
            let mix = "aresample=48000,apad=whole_len=\(end),atrim=start_sample=\(plan.sampleStart):end_sample=\(end),asetpts=N/SR/TB"
            args += ["-map","1:a:0","-af",mix,"-c:a","aac","-b:a","192k","-ac","2","-ar","48000"]
        } else { args += ["-an"] }
        args += ["-movflags","+faststart","-f","mp4",movie.path]
        let process = Process(), input = Pipe()
        process.executableURL = ffmpeg
        process.arguments = args
        process.standardInput = input
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.standardError
        try Task.checkCancellation()
        try process.run()
        let writer = input.fileHandleForWriting
        defer {
            try? writer.close()
            if process.isRunning { process.terminate() }
            process.waitUntilExit()
        }
        for frame in plan.range {
            try Task.checkCancellation()
            var pixels = try SVGHost.exposedPixels(source.project,plan.clock.seconds(frame),plan.width,plan.height)
            guard pixels.count == plan.width * plan.height * 4 else { throw FrameDeliveryProblem.pixels }
            // Cairo returns premultiplied BGRA; the delivery matte is white.
            if source.project.transparentBackground {
                for i in stride(from:0,to:pixels.count,by:4) {
                    let white = 255 - Int(pixels[i+3])
                    if white > 0 {
                        for channel in 0..<3 { pixels[i+channel] = UInt8(clamping:Int(pixels[i+channel]) + white) }
                        pixels[i+3] = 255
                    }
                }
            }
            try Task.checkCancellation()
            try pixels.withUnsafeBytes { (buf:UnsafeRawBufferPointer) in
                let data = Data(bytesNoCopy:UnsafeMutableRawPointer(mutating:buf.baseAddress!),count:buf.count,deallocator:.none)
                try writer.write(contentsOf:data)
            }
        }
        try writer.close()
        process.waitUntilExit()
        try Task.checkCancellation()
        guard process.terminationStatus == 0 else { throw CLIProblem("Movie encoder failed; no final file was published.") }
        try verify(movie)
        try Task.checkCancellation()
        // Atomic publication with no replacement, even in a race against
        // another tool ignoring the advisory directory lock.
        guard link(movie.path,destination.path) == 0 else { throw FrameDeliveryProblem.destination }
    }

    /// Require true media metadata before publishing the completed movie.
    /// These are generated files with no user strings in stream selectors.
    private func verify(_ file:URL) throws {
        let probe = Process(), pipe = Pipe()
        probe.executableURL = ffprobe
        probe.arguments = ["-v","error","-protocol_whitelist","file","-f","mov","-enable_drefs","0","-use_absolute_path","0",
                           "-show_entries","stream=codec_type,codec_name,width,height,pix_fmt,nb_frames,time_base,duration_ts,sample_rate,start_pts",
                           "-of","json",file.path]
        probe.standardInput = FileHandle.nullDevice
        probe.standardOutput = pipe
        probe.standardError = FileHandle.standardError
        try probe.run()
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        probe.waitUntilExit()
        let error = CLIProblem("Encoded movie did not match the requested picture or sound clock.")
        guard probe.terminationStatus == 0,
              let result = try JSONSerialization.jsonObject(with:data) as? [String:Any],
              let streams = result["streams"] as? [[String:Any]],
              streams.count == (plan.audio ? 2 : 1),
              let video = streams.first(where:{ $0["codec_type"] as? String == "video" }),
              video["codec_name"] as? String == "h264", video["pix_fmt"] as? String == "yuv420p",
              video["nb_frames"] as? String == String(plan.range.count),
              video["width"] as? Int == plan.paddedWidth, video["height"] as? Int == plan.paddedHeight,
              video["time_base"] as? String == "1/\(plan.clock.numerator)",
              video["start_pts"] as? Int == 0,
              video["duration_ts"] as? Int == plan.range.count * plan.clock.denominator else { throw error }
        if plan.audio {
            guard let audio = streams.first(where:{ $0["codec_type"] as? String == "audio" }),
                  audio["codec_name"] as? String == "aac",
                  audio["sample_rate"] as? String == "48000", audio["time_base"] as? String == "1/48000",
                  audio["start_pts"] as? Int == 0,
                  let samples = audio["duration_ts"] as? Int, abs(samples - plan.sampleCount) <= 1 else { throw error }
        }
    }
}
