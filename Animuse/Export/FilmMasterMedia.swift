import Foundation

/// Frozen shots, current source and audio use exactly one editorial clock on
/// iOS and in animuse-reel. This layer has no dependency on AVFoundation.
enum FilmMasterMedia {
    typealias Problem = FilmMaster.Problem
    static func unpack(_ data:Data,in host:Project) throws -> (Project,Data?) {
        try FilmMaster.unpack(data,in:host)
    }

    /// The only entry for newly selected sources. The model receives a numeric
    /// slot, never a URL or the embedded bytes. Existing placements stay live
    /// when the user replaces a source with a compatible revision.
    @discardableResult
    static func add(_ data: Data, to p: inout Project, replacing index: Int? = nil) throws -> Int {
        let (shot, _) = try unpack(data,in:p)
        let slot = index ?? ((p.filmMaster?.sources.count ?? 0) + 1)
        let label = String(shot.name.trimmingCharacters(in:.whitespacesAndNewlines).prefix(50))
        let source = FilmMaster.Source(name:FilmMaster.nameOK(label) ? label : "镜头源 \(slot)",
                                       frames:try FilmMaster.sourceFrames(shot),hasAudio:shot.audio != nil,pack:data)
        let host = p
        try p.editFilmMaster { m in
            if index != nil {
                guard slot > 0, slot <= m.sources.count,
                      !FilmMaster.isLiftGap(m.sources[slot-1],in:host) else { throw Problem.source }
                if m.cuts.contains(where:{ $0.soundTake?.source == slot }) {
                    let capacity = try FilmMaster.audibleFrames(shot)
                    for i in m.cuts.indices where m.cuts[i].soundTake?.source == slot {
                        m.cuts[i].soundTake?.limit = capacity
                    }
                }
                m.sources[slot-1] = source
            } else { m.sources.append(source) }
        }
        return slot
    }

    struct Source {
        var picture: Project
        let sound: URL?
    }

    struct Plan {
        let master: FilmMaster
        let shots: [Int:Source]
        let spec: BatchMovieSpec
        let cues: [Cue]
        var audioSources: [Int] { Set(cues.map(\.source)).sorted() }

        /// Sources 1…64 always resolve from the EDL. The caller may supply
        /// exactly one active audio URL for source 0 from the user's open
        /// project. An untrusted imported audio filename never becomes a URL.
        init(project: Project, currentAudio: URL?, scratch: URL, settings: BatchRenderSettings) throws {
            guard let m = project.filmMaster, !m.cuts.isEmpty else { throw Problem.empty }
            try m.validate(in:project)
            let needsAudio = Set(m.cuts.lazy.filter { $0.gain > 0 && settings.includeAudio }.map(\.soundSource))
            var inputs = [Int:Source]()
            for id in Set(m.cuts.map(\.pictureSource)).union(needsAudio).sorted() {
                try Task.checkCancellation()
                if id == 0 {
                    var live = project; live.filmMaster = nil
                    let heard = needsAudio.contains(0)
                    if heard, let mix = live.audioArrangement, !mix.clips.isEmpty, !mix.isPublished(in:live) { throw Problem.mix }
                    if heard, live.audio != nil, currentAudio == nil { throw Problem.mix }
                    inputs[id] = Source(picture:live,sound:heard && live.audio != nil ? currentAudio : nil)
                } else {
                    let bin = m.sources[id-1]
                    let (picture, bytes) = try unpack(bin.pack,in:project)
                    guard try FilmMaster.sourceFrames(picture) == bin.frames,
                          (bytes != nil) == bin.hasAudio else { throw Problem.source }
                    var staged: URL?
                    if needsAudio.contains(id), let bytes, let track = picture.audio {
                        let suffix = (track.fileName as NSString).pathExtension.lowercased()
                        guard !suffix.isEmpty, suffix.utf8.count <= 12,
                              suffix.utf8.allSatisfy({ (48...57).contains($0) || (97...122).contains($0) })
                        else { throw Problem.mix }
                        let url = scratch.appendingPathComponent(UUID().uuidString+"."+suffix)
                        try bytes.write(to:url,options:.withoutOverwriting)
                        staged = url
                    }
                    inputs[id] = Source(picture:picture,sound:staged)
                }
            }
            let scale = settings.halfSize ? 0.5 : 1.0
            let w = project.canvasWidth * scale, h = project.canvasHeight * scale
            guard (1...16384).contains(w), (1...16384).contains(h) else { throw Problem.format }
            var cursor = 0
            var voices = [Cue]()
            for c in m.cuts {
                if c.gain > 0, settings.includeAudio {
                    if c.soundTake != nil {
                        guard let source = inputs[c.soundSource], source.sound != nil else { throw Problem.mix }
                        try FilmMaster.validateAudibleSpan(c,in:source.picture)
                    }
                    if inputs[c.soundSource]?.sound != nil {
                        voices.append(Cue(c,at:cursor,clock:m.frameClock))
                    }
                }
                cursor += c.count
            }
            spec = .init(width:max(16,Int(w) & ~1),height:max(16,Int(h) & ~1),
                         fps:m.fps,frames:m.frames,hasAudio:!voices.isEmpty,frameRateDenominator:m.frameRateDenominator)
            try spec.validate()
            master = m; shots = inputs
            cues = voices.sorted { $0.begin < $1.begin }
        }
    }

    static func samples(_ frame: Int, fps: Int, denominator: Int = 1) -> Int {
        // Round absolute boundaries, including negative J-cut pre-roll. A split
        // must not introduce sample drift at 29, 37, 59 or other odd rates.
        (frame < 0 ? -1 : 1) * ((abs(frame) * 48_000 * denominator + fps/2) / fps)
    }

    struct Cue {
        let source: Int, begin: Int, end: Int, offset: Int
        let fadeInEnd: Int, fadeOutStart: Int, gain: Double
        init(_ c: FilmMaster.Cut, at: Int, clock: FrameClock) {
            func boundary(_ frame: Int) -> Int {
                FilmMasterMedia.samples(frame,fps:clock.numerator,denominator:clock.denominator)
            }
            let first = at - c.lead, stop = at + c.count + c.tail
            source = c.soundSource; gain = c.gain
            begin = boundary(first); end = boundary(stop)
            // Source sample = destination sample + a single rounded translation.
            // Splitting a clip preserves that translation and every sample.
            offset = boundary(c.soundStart-at)
            fadeInEnd = boundary(first + c.fadeIn)
            fadeOutStart = boundary(stop - c.fadeOut)
        }
        func weight(at n: Int) -> Double {
            if n < fadeInEnd { return gain * Double(n - begin) / Double(max(1,fadeInEnd - begin - 1)) }
            if n >= fadeOutStart { return gain * Double(end - 1 - n) / Double(max(1,end - fadeOutStart - 1)) }
            return gain
        }
    }

    struct PCMSpan {
        let file:URL
        let start:Int
    }

    /// A short audition uses the exact same absolute output sample clock.
    /// A source window describes where its first decoded sample belongs.
    static func auditionWindow(_ spec:BatchMovieSpec, near frame:Int) -> Range<Int> {
        let length = spec.samples(spec.frames)
        let center = spec.samples(max(0,min(spec.frames-1,frame)))
        let width = min(length,8*48_000)
        let start = max(0,min(length-width,center-width/2))
        return start..<(start+width)
    }

    /// Read only the live windows of up to 8 voices. Inputs are interleaved
    /// stereo signed PCM16-LE, 48 kHz. A short source is silent past EOF.
    /// One final saturated sum avoids order-dependent intermediate clipping.
    @discardableResult
    static func mix(_ plan: Plan, pcm: [Int:URL], to url: URL,
                    progress: (Double) -> Void = { _ in }) throws -> Int {
        guard plan.spec.hasAudio else { throw Problem.mix }
        return try mixWindow(plan,pcm:pcm.mapValues { PCMSpan(file:$0,start:0) },
                      samples:0..<plan.spec.samples(plan.spec.frames),to:url,progress:progress)
    }

    @discardableResult
    static func mixWindow(_ plan:Plan, pcm:[Int:PCMSpan], samples:Range<Int>, to url:URL,
                          progress:(Double)->Void = { _ in }) throws -> Int {
        let total = plan.spec.samples(plan.spec.frames)
        guard !samples.isEmpty, samples.lowerBound >= 0, samples.upperBound <= total else { throw Problem.mix }
        let length = samples.count
        let cues = plan.cues.filter { $0.begin < samples.upperBound && $0.end > samples.lowerBound }
        var files = [Int:FileHandle](), spans = [Int:Range<Int>]()
        defer { for f in files.values { try? f.close() } }
        for id in Set(cues.map(\.source)).sorted() {
            guard let source = pcm[id], (0...(3600*48_000)).contains(source.start) else { throw Problem.mix }
            let file = try FileHandle(forReadingFrom:source.file)
            files[id] = file
            let size = try file.seekToEnd()
            guard size > 0, size % 4 == 0, size <= UInt64(3600 * 48_000 * 4 + 4) else { throw Problem.mix }
            spans[id] = source.start..<(source.start+Int(size/4))
        }
        // A linked, explicit base take records an exact audio span
        // (e.g. a reviewed three-point overwrite). Unlike legacy cuts it
        // must never silently mix a short decode in place of that take.
        var position = 0
        for cut in plan.master.cuts {
            let at = position
            position += cut.count
            guard plan.spec.hasAudio, cut.gain > 0, cut.pictureTake == nil, let take = cut.soundTake,
                  take.source == cut.source, take.offset == 0 else { continue }
            let cue = Cue(cut,at:at,clock:plan.master.frameClock)
            let first = max(cue.begin,samples.lowerBound), end = min(cue.end,samples.upperBound)
            if first < end {
                guard let span = spans[cue.source], span.lowerBound <= first+cue.offset,
                      span.upperBound >= end+cue.offset else { throw Problem.mix }
            }
        }
        var header = Data()
        func tag(_ s: String) { header.append(contentsOf:s.utf8) }
        func put16(_ n: Int) { var x = UInt16(n).littleEndian; withUnsafeBytes(of:&x) { header.append(contentsOf:$0) } }
        func put32(_ n: Int) { var x = UInt32(n).littleEndian; withUnsafeBytes(of:&x) { header.append(contentsOf:$0) } }
        tag("RIFF"); put32(length*4+36); tag("WAVE"); tag("fmt "); put32(16)
        put16(1); put16(2); put32(48_000); put32(192_000); put16(4); put16(16)
        tag("data"); put32(length*4)
        try header.write(to:url,options:.withoutOverwriting)
        var success = false
        defer { if !success { try? FileManager.default.removeItem(at:url) } }
        let out = try FileHandle(forWritingTo:url)
        defer { try? out.close() }
        try out.seek(toOffset:44)
        var live = [Cue](), next = 0
        for first in stride(from:samples.lowerBound,to:samples.upperBound,by:8192) {
            try Task.checkCancellation()
            let stop = min(samples.upperBound, first + 8192)
            live.removeAll { $0.end <= first }
            while next < cues.count, cues[next].begin < stop {
                live.append(cues[next]); next += 1
            }
            // A long film may have only short cues. Skip all floating-point
            // mixing in blocks with no decoded input, without dropping time.
            guard live.contains(where: { c in
                guard let span = spans[c.source] else { return false }
                return max(first,c.begin,span.lowerBound-c.offset) < min(stop,c.end,span.upperBound-c.offset)
            }) else {
                try out.write(contentsOf:Data(count:(stop-first)*4))
                progress(Double(stop-samples.lowerBound)/Double(length))
                continue
            }
            var sum = [Double](repeating:0,count:(stop-first)*2)
            for c in live {
                guard let input = files[c.source], let span = spans[c.source] else { throw Problem.mix }
                let left = max(first,c.begin,span.lowerBound-c.offset), right = min(stop,c.end,span.upperBound-c.offset)
                guard right > left else { continue }
                try input.seek(toOffset:UInt64((left+c.offset-span.lowerBound)*4))
                let bytes = (right-left)*4
                guard let block = try input.read(upToCount:bytes), block.count == bytes else { throw Problem.mix }
                block.withUnsafeBytes { raw in
                    for sample in left..<right {
                        let gain = c.weight(at:sample)
                        let src = (sample-left)*4, dst = (sample-first)*2
                        let l = raw.loadUnaligned(fromByteOffset:src,as:Int16.self)
                        let r = raw.loadUnaligned(fromByteOffset:src+2,as:Int16.self)
                        sum[dst] += Double(Int16(littleEndian:l))*gain
                        sum[dst+1] += Double(Int16(littleEndian:r))*gain
                    }
                }
            }
            let signed = sum.map { Int16(clamping:Int($0.rounded())).littleEndian }
            try signed.withUnsafeBytes { try out.write(contentsOf:$0) }
            progress(Double(stop-samples.lowerBound)/Double(length))
        }
        try out.close()
        success = true
        return length
    }
}
