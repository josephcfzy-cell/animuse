import Foundation

/// The renderer is injected so timing, retry and cancellation do not require an Apple voice.
enum ShortFilmAudio {
    /// 2,000 samples per film frame at 24 fps, 1,600 at 30 fps.
    static let sampleRate = 48_000.0

    struct Line: Sendable {
        let duration: Double
        let text: String
    }

    /// Local voices can be rendered faster. Remote synthesis may be billed:
    /// only request each distinct line once in this installation, never retry.
    enum Policy: Sendable {
        case system, remote
    }

    enum Failure: LocalizedError {
        case invalidTimeline, emptyNarration
        case unusableVoice(Int)
        case speechFailed(Int, String)
        case tooLong(Int, Double)
        case remoteTooLong(Int, Double)

        var errorDescription: String? {
            switch self {
            case .invalidTimeline: return "分镜时长与成片不一致，或总时长超过 30 秒。请检查分镜。"
            case .emptyNarration: return "请填写至少一段旁白，或关闭旁白再生成。"
            case .unusableVoice(let shot):
                return "第 \(shot) 镜没有合成出有效声音。请检查旁白文字或关闭旁白。"
            case .speechFailed(let shot, let reason):
                return "第 \(shot) 镜旁白合成失败：\(reason)。可重试或关闭旁白。"
            case .tooLong(let shot, let duration):
                let time = String(format: "%.2f", duration)
                return "第 \(shot) 镜只有 \(time) 秒，加快语速仍放不下完整旁白。请缩短这句旁白或延长该镜头。"
            case .remoteTooLong(let shot, let duration):
                let time = String(format: "%.2f", duration)
                return "第 \(shot) 镜只有 \(time) 秒，放不下整句小米配音。请缩短旁白或延长镜头。未截断或自动重试。"
            }
        }
    }

    /// Used by both the PCM writer and local-synthesis marker alignment.
    static func leadSamples(slot:Int,voice:Int) -> Int {
        min(Int(0.08 * sampleRate), (slot - voice) / 2)
    }

    /// One fixed-size PCM track. Line boundaries are rounded cumulatively, never
    /// per clip, so rounding cannot move the final syllable into a later shot.
    static func track(duration: Double, lines: [Line], policy: Policy = .system,
                      render: @Sendable (String, String) async throws -> [Float]) async throws -> [Float] {
        try Task.checkCancellation()
        guard duration.isFinite, duration > 0, duration <= 30, (1...6).contains(lines.count) else {
            throw Failure.invalidTimeline
        }
        let count = Int((duration * sampleRate).rounded())
        var slots: [(range: Range<Int>, text: String)] = []
        var cursor = 0.0, start = 0
        for line in lines {
            guard line.duration.isFinite, line.duration > 0, line.duration <= 30 else {
                throw Failure.invalidTimeline
            }
            cursor += line.duration
            let end = Int((cursor * sampleRate).rounded())
            guard end > start, end <= count else { throw Failure.invalidTimeline }
            slots.append((start..<end, line.text.trimmingCharacters(in: .whitespacesAndNewlines)))
            start = end
        }
        guard start == count else { throw Failure.invalidTimeline }
        guard slots.contains(where: { !$0.text.isEmpty }) else { throw Failure.emptyNarration }

        var pcm = [Float](repeating: 0, count: count)
        // Per-call and never persisted. There are at most six unique lines.
        var rendered: [String: [Float]] = [:]
        let styles = policy == .remote ? [""] : ["", "fast"]
        for (index, slot) in slots.enumerated() where !slot.text.isEmpty {
            let shot = index + 1
            for style in styles {
                try Task.checkCancellation()
                let samples: [Float]
                do {
                    if let prior = rendered[slot.text] {
                        samples = prior
                    } else {
                        samples = try await render(slot.text, style)
                    }
                } catch is CancellationError {
                    throw CancellationError()
                } catch {
                    try Task.checkCancellation()
                    throw Failure.speechFailed(shot, error.localizedDescription)
                }
                try Task.checkCancellation()
                guard samples.allSatisfy(\.isFinite), samples.contains(where: { abs($0) >= 1.0 / 32767 }) else {
                    throw Failure.unusableVoice(shot)
                }
                if policy == .remote {
                    // A later repeat may have a shorter slot. Fail at once, before
                    // spending another request on an unrelated intervening line.
                    if let tooShort = slots.firstIndex(where: {
                        $0.text == slot.text && samples.count > $0.range.count
                    }) {
                        throw Failure.remoteTooLong(tooShort + 1, lines[tooShort].duration)
                    }
                    rendered[slot.text] = samples
                }
                guard samples.count <= slot.range.count else {
                    // Retry synthesis at the existing faster system rate, never
                    // crop words, speed up PCM pitch, or overlap the next shot.
                    if style.isEmpty { continue }
                    throw Failure.tooLong(shot, lines[index].duration)
                }
                let lead = leadSamples(slot:slot.range.count,voice:samples.count)
                let first = slot.range.lowerBound + lead
                pcm.replaceSubrange(first..<(first + samples.count), with: samples)
                break
            }
        }
        try Task.checkCancellation()
        return pcm
    }
}
