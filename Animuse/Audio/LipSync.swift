import Foundation
import AVFoundation

enum LipSyncError: LocalizedError {
    case cannotOpen, noAudio, noMouthLayer
    var errorDescription: String? {
        switch self {
        case .cannotOpen: return "无法打开音频文件"
        case .noAudio: return "音频里没有可用数据"
        case .noMouthLayer: return "场景里没有名字含 mouth 的 Switch 图层"
        }
    }
}

/// Energy-based lip sync: RMS per video frame -> 4 mouth shapes.
enum LipSync {
    /// RMS loudness per window (one value per 1/fps seconds).
    static func rms(url: URL, fps: Int, duration: Double) throws -> [Double] {
        let file: AVAudioFile
        do { file = try AVAudioFile(forReading: url) } catch { throw LipSyncError.cannotOpen }
        let format = file.processingFormat
        let sr = format.sampleRate
        guard sr > 0, fps > 0 else { throw LipSyncError.noAudio }
        let totalSeconds = min(duration, Double(file.length) / sr)
        let frames = max(1, Int(ceil(totalSeconds * Double(fps))))
        let win = max(1, Int(sr / Double(fps)))
        var sums = [Double](repeating: 0, count: frames)
        var counts = [Int](repeating: 0, count: frames)
        let capacity = AVAudioFrameCount(min(sr, 262144))
        guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: capacity) else { throw LipSyncError.noAudio }
        var absolute = 0
        let limit = Int(sr * totalSeconds) + 1
        while absolute < limit {
            buffer.frameLength = 0
            do { try file.read(into: buffer, frameCount: capacity) } catch { break }
            let n = Int(buffer.frameLength)
            if n == 0 { break }
            guard let channel = buffer.floatChannelData?[0] else { throw LipSyncError.noAudio }
            for i in 0..<n {
                let f = absolute / win
                if f >= frames { absolute = limit; break }
                let v = Double(channel[i])
                sums[f] += v * v
                counts[f] += 1
                absolute += 1
            }
        }
        var out: [Double] = (0..<frames).map { counts[$0] > 0 ? (sums[$0] / Double(counts[$0])).squareRoot() : 0 }
        if out.count > 2 {
            for i in 1..<(out.count - 1) { out[i] = (out[i - 1] + out[i] * 2 + out[i + 1]) / 4 }
        }
        return out
    }

    /// One mouth level (0...3) per video frame.
    static func levels(url: URL, fps: Int, duration: Double) throws -> [Int] {
        let values = try rms(url: url, fps: fps, duration: duration)
        guard let peak = values.max(), peak > 0.004 else { return [Int](repeating: 0, count: values.count) }
        return values.map { v in
            let r = v / peak
            if r < 0.12 { return 0 }
            if r < 0.34 { return 1 }
            if r < 0.62 { return 2 }
            return 3
        }
    }

    /// Normalised RMS waveform (0…1) resampled to `buckets` entries, for the timeline strip.
    static func waveform(url: URL, buckets: Int, duration: Double) -> [Float] {
        guard buckets > 0, duration > 0, let values = try? rms(url: url, fps: max(1, Int(Double(buckets) / duration)), duration: duration), !values.isEmpty else { return [] }
        let peak = max(0.01, values.max() ?? 0)
        var out: [Float] = []
        let ratio = Double(values.count) / Double(buckets)
        for i in 0..<buckets {
            let a = Int(Double(i) * ratio), b = max(a + 1, Int(Double(i + 1) * ratio))
            let slice = values[min(a, values.count - 1)..<min(b, values.count)]
            out.append(Float((slice.max() ?? 0) / peak))
        }
        return out
    }

    /// Writes discrete switch-index keys (one per change) onto the project's mouth layer.
    @discardableResult
    /// `offset` > 0 lays an utterance into an existing mouth track and gives the mouth back afterwards.
    static func apply(levels: [Int], fps: Int, to project: inout Project, offset: Double = 0) -> Bool {
        guard let i = project.layers.firstIndex(where: { $0.kind == .switchLayer && $0.tags.contains("mouth") }) else { return false }
        let count = max(1, project.layers[i].childIDs.count)
        let before = offset > 0.001 ? project.layers[i].anim.switchIndex.value(at: offset) : 0
        if offset <= 0.001 { project.layers[i].anim.switchIndex.clear() }
        var prev = Int((offset > 0.001 ? before : 0).rounded()) - (offset > 0.001 ? 0 : 1)
        for (f, lvl) in levels.enumerated() {
            let v = max(0, min(count - 1, lvl))
            if v != prev {
                project.layers[i].anim.switchIndex.setKey(time: offset + Double(f) / Double(fps), value: Double(v), easing: .linear)
                prev = v
            }
        }
        project.layers[i].anim.switchIndex.setKey(time: offset + Double(levels.count) / Double(fps), value: before, easing: .linear)
        return true
    }
}

final class AudioRecorder: NSObject, AVAudioRecorderDelegate {
    private var recorder: AVAudioRecorder?
    private(set) var url: URL?

    func start() throws {
        let session = AVAudioSession.sharedInstance()
        try session.setCategory(.playAndRecord, mode: .default, options: [.defaultToSpeaker])
        try session.setActive(true)
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("rec-\(UUID().uuidString).m4a")
        let settings: [String: Any] = [
            AVFormatIDKey: Int(kAudioFormatMPEG4AAC),
            AVSampleRateKey: 44100,
            AVNumberOfChannelsKey: 1,
            AVEncoderAudioQualityKey: AVAudioQuality.high.rawValue,
        ]
        let r = try AVAudioRecorder(url: file, settings: settings)
        r.delegate = self
        r.isMeteringEnabled = false
        guard r.record() else { throw LipSyncError.cannotOpen }
        recorder = r
        url = file
    }

    func stop() -> URL? {
        recorder?.stop()
        recorder = nil
        return url
    }
}
