import Foundation

/// Numerical readback of the encoded movie, against the exact local PCM export
/// input (not dry stems, a cloud transcript, AAC metadata, or a new remix).
/// One audio frame = 2 channel samples; one 24 fps picture frame = 2,000.
enum FilmSoundDeliveryAudit {
    static let rate = 48_000
    static let perFrame = 2_000
    static let edgePadding = 4_096

    enum Problem: LocalizedError {
        case source, decode, clock, discontinuity(Int), short
        var errorDescription: String? {
            switch self {
            case .source: return "无法读取交付用的工程混音。"
            case .decode: return "成片音轨无法完整解码为 48 kHz 立体声。"
            case .clock: return "成片音轨不在 48 kHz 采样时间网格上。"
            case .discontinuity(let frame): return "成片音轨在 F\(frame) 处出现缺口或重叠。"
            case .short: return "成片音轨缺少结尾采样。"
            }
        }
    }

    enum Kind: Equatable {
        case loss, extra, mismatch
        var label: String {
            switch self {
            case .loss: return "疑似掉声"
            case .extra: return "静音处出现声音"
            case .mismatch: return "声道内容或同步疑似异常"
            }
        }
    }

    struct Finding: Equatable {
        let shot: Int, first: Int, last: Int, channel: Int
        let kind: Kind
        var label: String {
            let span = first == last ? "F\(first)" : "F\(first)–\(last)"
            return "镜 \(shot) · \(span) · \(channel == 0 ? "左声道" : "右声道")\(kind.label)"
        }
    }

    struct Receipt: Equatable {
        let samples: Int
        let findings: [Finding]
        var summary: String {
            findings.isEmpty ? "成片双声道已按原时间与工程混音对照。" :
                               "成片音轨有 \(findings.count) 条提示，需监听复核。"
        }
    }

    /// Seconds are at absolute movie time. No alignment by first audible
    /// sample: a shifted stream must stay shifted in this comparison.
    static func tick(_ seconds:Double) throws -> Int {
        let position = seconds*Double(rate)
        guard position.isFinite, abs(position) <= Double(rate*61) else { throw Problem.clock }
        let rounded = position.rounded()
        guard abs(position-rounded) <= 0.26 else { throw Problem.clock }
        return Int(rounded)
    }

    private struct Measures {
        var original = 0.0, decoded = 0.0
        var bandA = 0.0, bandB = 0.0, cross = 0.0
        var sumA = 0.0, sumB = 0.0

        mutating func add(_ a:Double,_ b:Double,finishBand:Bool) {
            original += a*a; decoded += b*b
            sumA += a; sumB += b
            if finishBand {
                bandA += sumA*sumA; bandB += sumB*sumB; cross += sumA*sumB
                sumA = 0; sumB = 0
            }
        }
        var sourceLevel: Double { sqrt(original/Double(perFrame)) }
        var decodedLevel: Double { sqrt(decoded/Double(perFrame)) }
        // Signed similarity of low-band samples: gain changes don't mask
        // waveform mismatch and high-frequency codec loss doesn't look like delay.
        var mismatch: Bool {
            let gate = 0.006*0.006*Double(perFrame*16)
            return bandA > gate && bandB > gate && cross < 0.56*sqrt(bandA*bandB)
        }
    }

    struct Check {
        private let reference: [Float]
        private var left = [Measures](), right = [Measures]()
        private var l = Measures(), r = Measures()
        private var next = 0, packets = 0
        let frames: Int
        var expected: Int { frames*perFrame }

        init(reference:[Float],frames:Int) throws {
            guard (1...1_440).contains(frames), reference.count == 2*frames*perFrame else { throw Problem.source }
            self.frames = frames
            self.reference = reference
            left.reserveCapacity(frames); right.reserveCapacity(frames)
        }

        /// visible applies the codec's edit trim in the current PCM buffer.
        /// Normal edge padding is excluded; an interior missing packet, a
        /// real overlap, or arbitrary leading silence is never guessed away.
        mutating func append(_ pcm: UnsafeBufferPointer<Int16>, at start:Int,
                             visible:Range<Int>? = nil) throws {
            try Task.checkCancellation()
            let samples = pcm.count/2
            guard pcm.count.isMultiple(of:2), (1...65_536).contains(samples),
                  (-edgePadding...expected+edgePadding).contains(start), packets < expected+edgePadding else { throw Problem.decode }
            packets += 1
            let window = visible ?? 0..<samples
            guard window.lowerBound >= 0, window.upperBound <= samples else { throw Problem.decode }
            if window.isEmpty { return }
            guard start+window.count <= expected+edgePadding else { throw Problem.clock }
            let first = max(0,start), end = min(expected,start+window.count)
            if end <= first {
                guard next == 0 && start+window.count <= 0 ||
                      next == expected && start >= expected else { throw Problem.discontinuity(next/perFrame) }
                return
            }
            guard first == next else { throw Problem.discontinuity(next/perFrame) }
            let shift = window.lowerBound-start
            for sample in first..<end {
                let offset = 2*(shift+sample)
                meter(sample,Double(Int16(littleEndian:pcm[offset]))/32_768,Double(Int16(littleEndian:pcm[offset+1]))/32_768)
            }
            next = end
        }

        private mutating func meter(_ sample:Int,_ a:Double,_ b:Double) {
            let i = sample*2
            // Average 16-sample bins at 3 kHz; bounded one-frame state.
            let finishBand = sample&15 == 15
            l.add(Double(reference[i]),a,finishBand:finishBand)
            r.add(Double(reference[i+1]),b,finishBand:finishBand)
            if (sample+1).isMultiple(of:perFrame) {
                left.append(l); right.append(r); l = Measures(); r = Measures()
            }
        }

        mutating func finish(starts:[Int]) throws -> Receipt {
            try Task.checkCancellation()
            guard packets > 0, next > 0 else { throw Problem.short }
            // Some AAC decoders omit the packet remainder at the edit out.
            // Accept at most one AAC-LC packet of effectively silent tail.
            let actual = next
            if actual < expected {
                guard expected-actual <= 1_024,
                      reference[(2*actual)...].allSatisfy({ abs($0) <= 2.0/32767 }) else { throw Problem.short }
                for sample in actual..<expected { meter(sample,0,0) }
                next = expected
            }
            guard left.count == frames, right.count == frames, (2...25).contains(starts.count),
                  starts.first == 0, starts.last == frames,
                  zip(starts,starts.dropFirst()).allSatisfy({ $0 < $1 }) else { throw Problem.clock }
            var findings = [Finding]()
            for (shot,pair) in zip(starts,starts.dropFirst()).enumerated() {
                for (channel,track) in [left,right].enumerated() {
                    func kind(_ frame:Int) -> Kind? {
                        let m = track[frame], a = m.sourceLevel, b = m.decodedLevel
                        if a > 0.013 && b < a*0.24 { return .loss }
                        if a <= 0.0005 && b > 0.008 &&
                            track[max(0,frame-1)].sourceLevel <= 0.002 &&
                            track[min(frames-1,frame+1)].sourceLevel <= 0.002 { return .extra }
                        return m.mismatch ? .mismatch : nil
                    }
                    var f = pair.0
                    while f < pair.1 {
                        guard let signal = kind(f) else { f += 1; continue }
                        let start = f
                        repeat { f += 1 } while f < pair.1 && kind(f) == signal
                        // One frame of waveform change at a transient can be
                        // an encoder artifact, unlike a sustained mismatch.
                        if signal != .mismatch || f-start >= 2 {
                            findings.append(.init(shot:shot+1,first:start,last:f-1,channel:channel,kind:signal))
                        }
                    }
                }
            }
            return .init(samples:actual,findings:findings)
        }
    }
}
