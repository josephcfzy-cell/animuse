import Foundation

/// Shared, pure planning for a device-produced delivery brief and the desktop
/// renderer. Never evaluate a time by accumulating a decimal fps approximation.
struct MovieBatchPlan {
    let range: Range<Int>
    var chunk = 0
    var companion = ""
    var segments:Int { chunk > 0 ? (range.count-1)/chunk + 1 : 1 }
    let width, height: Int
    let clock: FrameClock
    let audio: Bool
    let sampleStart, sampleCount: Int
    var paddedWidth: Int { width + (width & 1) }
    var paddedHeight: Int { height + (height & 1) }

    enum Problem: LocalizedError {
        case tooLong, unpublished, noAudio, unsupported, badRequest
        var errorDescription: String? {
            switch self {
            case .tooLong: return "每段 MP4 不得超过 60 分钟，请缩短范围。"
            case .unpublished: return "混音已更改，先在混音台应用最新混音，或选择静音。"
            case .noAudio: return "有声任务需要在工程包中包含与当前音轨匹配的声音文件，不能仅使用外链。"
            case .unsupported: return "仅支持已打包的 WAV、M4A、AAC、MP3、AIFF 或 FLAC 音轨。"
            case .badRequest: return "批渲染参数无效。"
            }
        }
    }

    init(project p:Project, first:Int?, last:Int?, scale:Double, audio:Bool) throws {
        // Loose mode shares the high frame limit without imposing ZIP32.
        let recipe = FrameDeliveryRecipe(format:.tiff,sequence:true,from:first,through:last,scale:scale,directory:true)
        let plan = try recipe.plan(project:p,playhead:0)
        let clock = p.frameClock
        let maxFrames = (3600 * clock.numerator + clock.denominator - 1) / clock.denominator
        guard plan.range.count <= maxFrames else { throw Problem.tooLong }
        if p.camera.exposure?.active == true, plan.width * plan.height > FilmExposure.pixelLimit {
            throw FrameDeliveryProblem.pixels
        }
        if audio {
            if let mix = p.audioArrangement, !mix.clips.isEmpty, !mix.isPublished(in:p) { throw Problem.unpublished }
            guard let track = p.audio else { throw Problem.noAudio }
            _ = try Self.demuxer(for:track.fileName)
        }
        try StandaloneSVG.checkRaster(p)
        self.clock = clock
        self.range = plan.range
        self.width = plan.width; self.height = plan.height
        self.audio = audio
        func samples(_ frame:Int) -> Int {
            (frame * 48_000 * clock.denominator + clock.numerator / 2) / clock.numerator
        }
        self.sampleStart = samples(plan.range.lowerBound)
        self.sampleCount = samples(plan.range.upperBound) - samples(plan.range.lowerBound)
    }

    /// Explicit demuxer prevents the content from being autodetected as a
    /// playlist. The portable pack member is never interpreted as a URL.
    static func demuxer(for name:String) throws -> String {
        switch (name as NSString).pathExtension.lowercased() {
        case "wav","wave": return "wav"
        case "m4a": return "mov"
        case "aac": return "aac"
        case "mp3": return "mp3"
        case "aif","aiff","aifc": return "aiff"
        case "flac": return "flac"
        default: throw Problem.unsupported
        }
    }

    /// Include a frame-clock guard in every job: renaming the wrong version
    /// of the project to Scene.animuse-pack must not silently retime delivery.
    func manifest() throws -> String {
        let basename = "Scene.animuse-pack"
        guard !range.isEmpty, (0...65535).contains(chunk), ["","svg","tiff16"].contains(companion),
              segments * (companion.isEmpty ? 1 : 2)+2 <= 256 else { throw Problem.badRequest }
        let step = chunk > 0 ? chunk : range.count
        var jobs = [[String:Any]]()
        for start in stride(from:range.lowerBound,to:range.upperBound,by:step) {
            let last = min(range.upperBound,start+step)-1
            jobs.append(["source":basename,"format":"mp4","audio":audio,"first":start,
                         "last":last,"expectClock":clock.label])
            if !companion.isEmpty {
                guard last-start < 65535 else { throw Problem.badRequest }
                let vector = companion == "svg"
                jobs.append(["source":basename,"format":vector ? "svg" : "tiff","transparent":true,
                             "loose":true,"first":start,"last":last,"expectClock":clock.label,
                             "profile":vector ? "standard" : "tiff16-packbits"])
            }
        }
        jobs.append(["source":basename,"format":"jpg","frame":range.lowerBound,
                     "quality":92,"scale":0.5,"expectClock":clock.label])
        jobs.append(["source":basename,"format":"tiff","frame":range.upperBound-1,
                     "transparent":true,"expectClock":clock.label])
        return String(decoding:try JSONSerialization.data(withJSONObject:["version":1,"jobs":jobs],
            options:[.prettyPrinted,.sortedKeys,.withoutEscapingSlashes]),as:UTF8.self)
    }
}
