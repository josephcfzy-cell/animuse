import Foundation

/// Fixed-rate stereo mix. Decoders stream one stem in blocks. Direct clips
/// need no scratch timeline; buses reuse at most one stereo submix at a time.
/// The renderer never
/// edits the input file or uses Project.audio as an implicit extra stem.
enum AudioMixEngine {
    static let rate = AudioArrangement.Automation.rate
    static let maximumDuration = Double(AudioArrangement.Bus.endSample) / rate
    typealias Reader = (AudioTrack, Range<Int>, ([Float]) throws -> Void) throws -> Void
    typealias Problem = AudioArrangement.Problem

    struct Output {
        var samples: [Float]
        let peakBeforeLimit: Float
        let scale: Float
        var frames: Int { samples.count / 2 }
        var duration: Double { Double(frames) / AudioMixEngine.rate }
        func write(to url: URL) throws {
            try VoiceSamples.writeWAV(url, samples: samples, sampleRate: AudioMixEngine.rate, channels: 2)
        }
    }

    /// All clip timing is specified in seconds and rounded once to sample
    /// positions. read(…) supplies a stereo stream for the requested source range.
    static func render(_ mix: AudioArrangement, duration: Double, read: Reader) throws -> Output {
        try mix.validate()
        guard duration.isFinite, duration > 0, duration <= maximumDuration else { throw Problem.duration }
        try Task.checkCancellation()
        let frames = Int((duration * rate).rounded())
        guard frames > 0 else { throw Problem.duration }
        var output = [Float](repeating: 0, count: 2 * frames)
        var audible = false
        // Keep the sidechain independent of mixer order. Only file stems
        // feed it; a second synthetic cue never ducks the first one.
        var detector: [Float]?
        let hasSidechain = mix.clips.contains { ($0.score?.duck ?? 0) > 0 && !$0.muted && $0.gain > 0 }
        func accumulate(_ clip: AudioArrangement.Clip, into buffer: inout [Float], first: Int) throws {
            try Task.checkCancellation()
            let offset = Int((clip.start * rate).rounded())
            let source = Int((clip.trimIn * rate).rounded())
            let count = min(frames - offset, clip.playbackFrames)
            guard count > 0 else { return }
            let left = Float(clip.gain * min(1, 1 - clip.pan))
            let right = Float(clip.gain * min(1, 1 + clip.pan))
            let automated = clip.automation != nil
            var gainCurve = AudioArrangement.Automation.Cursor(clip.automation, lane: .gain)
            var panCurve = AudioArrangement.Automation.Cursor(clip.automation, lane: .pan)
            let attack = clip.envelope.map { Double($0.attack) } ?? (clip.fadeIn * rate).rounded()
            let release = clip.envelope.map { Double($0.release) } ?? (clip.fadeOut * rate).rounded()
            let envelopeStart = clip.envelope?.origin ?? 0
            let stretched = clip.stretchedSamples
            let sourceCount = stretched == nil ? count : clip.sourceFrames
            let envelopeCount = clip.envelope?.count ?? sourceCount
            var received = 0
            let amount = Float(clip.score?.duck ?? 0)
            func consume(_ block:[Float]) throws {
                try Task.checkCancellation()
                guard !block.isEmpty, block.count.isMultiple(of: 2), block.count / 2 <= count - received else {
                    throw Problem.decoding
                }
                for f in 0..<(block.count / 2) {
                    if f & 4095 == 0 { try Task.checkCancellation() }
                    let position = received + f
                    let i = (offset + position - first) * 2
                    let l = block[2 * f], r = block[2 * f + 1]
                    guard l.isFinite, r.isFinite, abs(l) <= 64, abs(r) <= 64 else { throw Problem.decoding }
                    // Keys retain the nominal source clock, not the ±10 ms
                    // local phase correction chosen for waveform continuity.
                    let sourcePosition = stretched.map { position * sourceCount / $0 } ?? position
                    let fadePosition = stretched.map {
                        (position * (sourceCount - 1) + ($0 - 1)/2) / ($0 - 1)
                    } ?? position
                    let phase = envelopeStart + fadePosition
                    let a = attack > 0 ? min(1, Double(phase) / attack) : 1
                    let b = release > 0 ? min(1, Double(envelopeCount - 1 - phase) / release) : 1
                    var envelope = Float(min(a, b))
                    if amount > 0, let detector {
                        let f = offset + position, b = f / 480
                        let decay = detector[b] + (detector[b+1]-detector[b]) * (Float(f % 480) / 480)
                        envelope *= 1 - amount * decay
                    }
                    if automated {
                        // Automation multiplies the static fader and offsets
                        // balance. Never silently bypass mute, fades or ducking.
                        let tick = source + sourcePosition
                        let gain = clip.gain * gainCurve.value(at: tick)
                        let pan = max(-1, min(1, clip.pan + panCurve.value(at: tick)))
                        buffer[i] += l * Float(gain * min(1, 1 - pan)) * envelope
                        buffer[i + 1] += r * Float(gain * min(1, 1 + pan)) * envelope
                    } else {
                        buffer[i] += l * left * envelope
                        buffer[i + 1] += r * right * envelope
                    }
                }
                received += block.count / 2
            }
            let window = source..<(source + sourceCount)
            if let stretched {
                var pcm = [Float]()
                pcm.reserveCapacity(2*sourceCount)
                func collect(_ block: [Float]) throws {
                    try Task.checkCancellation()
                    guard !block.isEmpty, block.count.isMultiple(of:2),
                          block.count <= 2*sourceCount-pcm.count,
                          block.allSatisfy({ $0.isFinite && abs($0) <= 64 }) else { throw Problem.decoding }
                    pcm.append(contentsOf:block)
                }
                if let score = clip.score { try synthesize(score,range:window,append:collect) }
                else { try read(clip.source,window,collect) }
                guard pcm.count == 2*sourceCount else { throw Problem.decoding }
                try timeScale(pcm,outputFrames:stretched,limit:count,append:consume)
            } else if let score = clip.score {
                try synthesize(score,range:window,append:consume)
            } else {
                try read(clip.source,window,consume)
            }
            guard received == count else { throw Problem.decoding }
            audible = true
        }
        // The same linear fader applies to two passes: file stems first,
        // then generated stems. The detector sees the actual post-bus file
        // mix (including solo and automation), never any generated audio.
        // Sum before balance. There is no bus limiter or gain normalization.
        let solo = mix.soloing
        let open = mix.busList.filter { !$0.muted && $0.gain > 0 && (!solo || $0.solo) }
        for generated in [false,true] {
            let inputs = mix.clips.filter { ($0.score != nil) == generated && !$0.muted && $0.gain > 0 }
            guard !inputs.isEmpty else { continue }
            if generated && hasSidechain { detector = try activity(output) }
            if !solo {
                for clip in inputs where clip.busID == nil { try accumulate(clip,into:&output,first:0) }
            }
            for bus in open {
                try Task.checkCancellation()
                let group = inputs.filter { $0.busID == bus.id }
                guard !group.isEmpty else { continue }
                var first = frames, last = 0
                for clip in group {
                    let start = Int((clip.start * rate).rounded())
                    first = min(first,start)
                    last = min(frames,max(last,start + clip.playbackFrames))
                }
                guard first < last else { continue }
                var sum = [Float](repeating:0,count:2*(last-first))
                for clip in group { try accumulate(clip,into:&sum,first:first) }
                var gainCurve = AudioArrangement.Automation.Cursor(bus.automation,lane:.gain)
                var panCurve = AudioArrangement.Automation.Cursor(bus.automation,lane:.pan)
                for tick in first..<last {
                    if tick & 4095 == 0 { try Task.checkCancellation() }
                    let gain = bus.gain * gainCurve.value(at:tick)
                    let pan = max(-1,min(1,bus.pan + panCurve.value(at:tick)))
                    let j = 2 * (tick-first)
                    output[2*tick] += sum[j] * Float(gain * min(1,1-pan))
                    output[2*tick+1] += sum[j+1] * Float(gain * min(1,1+pan))
                }
            }
        }
        guard audible else { throw Problem.empty }
        try Task.checkCancellation()
        // One linked peak reduction after summing: no order-dependent clipping
        // of individual tracks and no gain boost to quiet dialogue.
        var peak: Float = 0
        for sample in output { peak = max(peak, abs(sample)) }
        let scale: Float = peak > 0.98 ? 0.98 / peak : 1
        if scale < 1 { for i in output.indices { output[i] *= scale } }
        try Task.checkCancellation()
        return Output(samples: output, peakBeforeLimit: peak, scale: scale)
    }

    /// Called only after a new, uniquely named WAV was written successfully.
    /// Nulling/overwriting an unrelated master is deliberately not supported.
    static func publish(_ track: AudioTrack, mix: AudioArrangement, to project: inout Project) throws {
        try mix.validate()
        guard project.audioArrangement == mix, !mix.clips.isEmpty,
              abs(project.duration - track.duration) <= 1 / rate else { throw Problem.changed }
        guard ProjectFile.isFileName(track.fileName), track.fileName != project.audio?.fileName,
              !mix.clips.contains(where: { $0.source.fileName == track.fileName }) else { throw Problem.invalidSource }
        guard mix.containsCurrentMaster(project.audio) else { throw Problem.unpublished }
        var printed = mix
        printed.printedFileName = track.fileName
        printed.needsRender = false
        project.audio = track
        project.audioArrangement = printed
    }
}

private extension AudioMixEngine {
    /// Pitch-compensated offline WSOLA. Grains are copied at original speed.
    /// Select one common offset for L/R (even opposite-phase stereo) by
    /// normalized overlap error with a small preference for the nominal hop.
    /// Pin both source ends; keep the output clock strictly independent of
    /// local alignment. Only one ≤60 s (23 MB) source buffer is retained.
    static func timeScale(_ pcm:[Float], outputFrames: Int, limit: Int,
                          append: ([Float]) throws -> Void) throws {
        let sourceFrames = pcm.count / 2
        guard AudioArrangement.Clip.validStretch(source:sourceFrames,output:outputFrames),
              (1...outputFrames).contains(limit) else { throw Problem.stretch }
        let hop = 960, radius = 480
        let fade = (0..<hop).map { Float(0.5 - 0.5*cos(.pi*Double($0)/Double(hop-1))) }
        let finalStart = ((outputFrames-hop-1)/hop)*hop
        let lastSource = sourceFrames - (outputFrames-finalStart)
        var previous = 0
        try append(Array(pcm.prefix(2*min(hop,limit))))
        if limit <= hop { return }
        for out in stride(from:hop,through:finalStart,by:hop) {
            try Task.checkCancellation()
            let anchor = previous + hop
            let nominal = out == finalStart ? lastSource : min(sourceFrames-2*hop,
                (out*lastSource + finalStart/2) / finalStart)
            var chosen = nominal
            if out < finalStart {
                let lo = max(0, nominal-radius)
                let hi = min(sourceFrames-2*hop, nominal+radius)
                var best = -Double.infinity
                func visit(_ at:Int) {
                    var overlap = 0.0, power = 1e-12
                    // Decimated search only. The actual synthesis and
                    // crossfade below use every full-rate stereo sample.
                    for n in stride(from:0,to:hop,by:9) {
                        let a = 2*(anchor+n), b = 2*(at+n)
                        let l = Double(pcm[a]), r = Double(pcm[a+1])
                        let x = Double(pcm[b]), y = Double(pcm[b+1])
                        overlap += l*x + r*y
                        power += l*l + r*r + x*x + y*y
                    }
                    let offset = Double(at-nominal)/Double(radius)
                    let score = 2*overlap/power - 0.035*offset*offset
                    if score > best { best = score; chosen = at }
                }
                visit(nominal)
                for n in stride(from:lo,through:hi,by:6) { visit(n) }
                let coarse = chosen
                for n in max(lo,coarse-6)...min(hi,coarse+6) { visit(n) }
            }
            let n = min(out == finalStart ? outputFrames-out : hop, limit-out)
            var block = [Float](repeating:0,count:2*n)
            for f in 0..<n {
                let a = 2*(anchor+f), b = 2*(chosen+f)
                if f < hop {
                    let w = fade[f]
                    block[2*f] = (1-w)*pcm[a] + w*pcm[b]
                    block[2*f+1] = (1-w)*pcm[a+1] + w*pcm[b+1]
                } else {
                    block[2*f] = pcm[b]; block[2*f+1] = pcm[b+1]
                }
            }
            try append(block)
            if out+n == limit { return }
            previous = chosen
        }
    }

    /// 10 ms detector, 50 ms look-ahead, 320 ms release. Compute just once,
    /// before the first generated stem, even when un-ducked stems come first.
    static func activity(_ stereo: [Float]) throws -> [Float] {
        let n = (stereo.count / 2 + 479) / 480
        var curve = [Float](repeating:0,count:n+1)
        for block in 0..<n {
            if block % 64 == 0 { try Task.checkCancellation() }
            let start = block * 960, end = min(start + 960,stereo.count)
            var sum = 0.0
            for index in start..<end { let v = Double(stereo[index]); sum += v*v }
            let strength = Float(min(1,max(0,(sqrt(sum/Double(end-start))-0.003) * 27)))
            if strength > 0 {
                for j in max(0,block-5)...min(n,block+32) {
                    let w = j < block ? Float(j-block+6) / 6 : Float(33-(j-block))/33
                    curve[j] = max(curve[j],strength*w)
                }
            }
        }
        return curve
    }

    /// Generate by absolute source index. Seeks, trims, duplicated stems,
    /// split clips and offline playback therefore reproduce the same samples,
    /// without creating placeholder audio files or retaining a full second mix.
    static func synthesize(_ score: AudioArrangement.Score, range: Range<Int>,
                           append: ([Float]) throws -> Void) throws {
        guard score.valid, range.lowerBound >= 0, range.upperBound <= score.frames + 1 else { throw Problem.invalidClip }
        let tempo = Double(score.bpm)
        let beat = rate * 60 / tempo
        let root = 440 * pow(2.0, Double(score.root-69)/12)
        let twoPi = 2 * Double.pi
        let chords = [[0,7,12,15,19,22],[8,12,15,19,22,27],[3,10,15,19,22,26],[5,12,17,20,24,26]]
        let pattern = [0,2,3,1,4,3,5,2,0,3,2,4,1,3,5,4]
        let center = score.kind == .surf ? 36 : 7
        func hash(_ index:Int, _ seed:UInt32) -> Double {
            var z = UInt32(truncatingIfNeeded:index) &* 0x9E3779B9 &+ seed
            z ^= z >> 16; z &*= 0x85ebca6b; z ^= z >> 13; z &*= 0xc2b2ae35; z ^= z >> 16
            return Double(z) / 2147483648 - 1
        }
        func noise(_ sample:Int, _ spacing:Int, _ seed:UInt32) -> Double {
            let point = sample/spacing, u = Double(sample % spacing) / Double(spacing)
            let a = hash(point,seed)
            return a + (hash(point+1,seed)-a)*u*u*(3 - 2*u)
        }
        for start in stride(from:range.lowerBound,to:range.upperBound,by:4096) {
            try Task.checkCancellation()
            let end = min(range.upperBound,start + 4096)
            var block = [Float](repeating:0,count:2*(end-start))
            switch score.kind {
            case .rain,.surf:
                let rain = score.kind == .rain
                let tint = min(96,max(2,Int(Double(center)*220/root)))
                for f in start..<end where f < score.frames {
                    let t = Double(f)/rate
                    let breath = sin(tempo*t*twoPi / (rain ? 720 : 360) + 0.54 * sin(0.72*t))
                    let level = (rain ? 0.078 : 0.115) * (0.68 + 0.26*breath)
                    let low = noise(f,tint*3,0xA64A) * 0.55
                    for c in 0...1 {
                        let seed: UInt32 = c == 0 ? 0x432fea1 : 0x6ad9267
                        let body = noise(f,tint,seed)
                        let spray = noise(f,rain ? 2 : 5,seed ^ 0xDD1)
                        let high = hash(f,seed ^ 0x481) * (rain ? 0.34 : 0.09)
                        block[(f-start)*2+c] = Float(level * (low + body*0.59 + (0.3 + 0.16*breath)*spray + high))
                    }
                }
            case .pulse,.felt,.strings:
                let strings = score.kind == .strings, pulse = score.kind == .pulse
                let strideFrames = strings ? 4 * beat : pulse ? beat : beat * 0.5
                let length = strings ? 1.27 * strideFrames : pulse ? 0.81 * strideFrames : min(2.8*rate,4.8*strideFrames)
                let first = max(0,Int(floor((Double(start)-length)/strideFrames)))
                let last = Int(ceil(Double(end)/strideFrames))
                for event in first...last {
                    let onset = Int((Double(event)*strideFrames).rounded())
                    let limit = min(score.frames,end,onset+Int(length))
                    let begin = max(start,onset)
                    guard begin < limit else { continue }
                    let chord = chords[(strings ? event : pulse ? event/4 : event/8)%4]
                    let attack = strings ? 0.32 : pulse ? 0.006 : 0.012
                    let release = strings ? length/rate*0.35 : pulse ? 0.09 : 0.18
                    let count = strings ? 4 : 1
                    for voice in 0..<count {
                        let index = strings ? voice : pulse ? 0 : pattern[event % pattern.count]
                        let note = chord[index] - (strings ? 12 : pulse ? 24 : 0)
                        let frequency = root * pow(2.0,Double(note)/12)
                        let angle = twoPi*frequency
                        let pan = strings ? Double(voice-2)*0.18 : pulse ? 0 : (event % 2 == 0 ? -0.24 : 0.24)
                        let volume = strings ? 0.055 : pulse ? 0.22 : (event % 4 == 0 ? 0.155 : 0.113)
                        for f in begin..<limit {
                            let t = Double(f-onset)/rate
                            let u = max(0,min(1,t/attack,(length/rate-t)/release))
                            let envelope = volume * u * u * (3 - 2*u)
                            let phase = angle*t
                            let value: Double
                            if strings {
                                let pitch = phase + 0.17*sin(t*30 + Double(voice))
                                value = 0.67*sin(pitch) + 0.41*sin(pitch*1.002) + 0.23*sin(2*pitch) + 0.11*sin(3*pitch)
                            } else if pulse {
                                let p = phase + 2.7*(1-exp(-48*t))
                                value = exp(-6.5*t)*(sin(p) + 0.29*sin(2*p))
                            } else {
                                let fundamental = 0.65*sin(phase) + 0.35*sin(phase*1.0014)
                                let overtones = 0.29*sin(2.002*phase) + 0.14*sin(3.006*phase)
                                value = exp(-2.6*t)*fundamental + exp(-5.1*t)*overtones
                            }
                            let address = 2*(f-start)
                            block[address] += Float(envelope * value * (1-pan))
                            block[address+1] += Float(envelope * value * (1+pan))
                        }
                    }
                }
            }
            try append(block)
        }
    }
}
