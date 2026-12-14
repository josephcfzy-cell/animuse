import Foundation
import AVFoundation

enum LipSyncError: LocalizedError {
    case cannotOpen, noAudio, noMouthLayer, noInput, microphoneBusy
    case speechDenied, speechUnavailable, recognitionTimedOut, synthesisTimedOut, synthesisUnavailable, mixTooLarge

    var errorDescription: String? {
        switch self {
        case .cannotOpen: return "无法打开音频文件"
        case .noAudio: return "音频里没有可用数据"
        case .noMouthLayer: return "场景里没有标记为 mouth 的切换图层"
        case .noInput: return "没有可用的麦克风输入"
        case .microphoneBusy: return "麦克风正在使用，请先结束另一个录音或语音输入。"
        case .speechDenied: return "未获语音识别权限"
        case .speechUnavailable: return "语音识别暂不可用"
        case .recognitionTimedOut: return "语音识别超时"
        case .synthesisTimedOut: return "语音合成超时"
        case .synthesisUnavailable: return "系统语音不可用"
        case .mixTooLarge: return "配音混合超出内存预算，请缩短音频或调整开始时间"
        }
    }
}

enum LipSync {
    static func rms(url: URL, fps: Double, duration: Double, smoothing: Bool = true) throws -> [Double] {
        let file: AVAudioFile
        do { file = try AVAudioFile(forReading: url) } catch { throw LipSyncError.cannotOpen }
        let format = file.processingFormat
        let rate = format.sampleRate
        let channels = Int(format.channelCount)
        guard rate.isFinite, rate > 0, channels > 0, file.length > 0,
              duration.isFinite, duration > 0, fps > 0 else { throw LipSyncError.noAudio }
        let target = min(Double(file.length), ceil(rate * duration))
        guard target >= 1, target < Double(Int.max) else { throw LipSyncError.noAudio }
        let limit = Int(target)
        let capacity: AVAudioFrameCount = 8192
        guard var envelope = AudioEnvelope(sampleCount: limit, sampleRate: rate, fps: fps),
              let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: capacity) else { throw LipSyncError.noAudio }
        var absolute = 0
        while absolute < limit {
            try Task.checkCancellation()
            let wanted = AVAudioFrameCount(min(Int(capacity), limit - absolute))
            try file.read(into: buffer, frameCount: wanted)
            let n = Int(buffer.frameLength)
            if n == 0 { break }
            guard let data = buffer.floatChannelData else { throw LipSyncError.noAudio }
            let stride = buffer.stride
            for i in 0..<n {
                var power = 0.0
                for ch in 0..<channels {
                    let value = Double(data[ch][i * stride])
                    power += value * value
                }
                guard power.isFinite else { throw LipSyncError.noAudio }
                envelope.add(power: power / Double(channels), at: absolute + i)
            }
            absolute += n
        }
        guard absolute > 0 else { throw LipSyncError.noAudio }
        return envelope.rms(smoothing: smoothing)
    }

    static func levels(url: URL, fps: Double, duration: Double) throws -> [Int] {
        AudioEnvelope.levels(try rms(url: url, fps: fps, duration: duration))
    }

    /// Normalised RMS waveform (0…1) resampled to buckets entries, for the timeline strip.
    static func waveform(url: URL, buckets: Int, duration: Double) -> [Float] {
        guard (1...1_000_000).contains(buckets), duration.isFinite, duration > 0 else { return [] }
        let rate = min(192_000, max(1, ceil(Double(buckets) / duration)))
        guard let values = try? rms(url: url, fps: rate, duration: duration), !values.isEmpty else { return [] }
        let peak = max(0.01, values.max() ?? 0)
        let ratio = Double(values.count) / Double(buckets)
        return (0..<buckets).map { i in
            let a = Int(Double(i) * ratio), b = max(a + 1, Int(Double(i + 1) * ratio))
            let slice = values[min(a, values.count - 1)..<min(b, values.count)]
            return Float((slice.max() ?? 0) / peak)
        }
    }

    @discardableResult
    static func apply(levels: [Int], clock: FrameClock, to project: inout Project, offset: Double = 0, overlay: Bool = false) -> Bool {
        MouthTrack.apply(levels: levels, clock: clock, to: &project, offset: offset, overlay: overlay)
    }
}

@MainActor
final class AudioRecorder: NSObject, AVAudioRecorderDelegate {
    private var recorder: AVAudioRecorder?
    private var session: AudioCaptureSession?
    private var onInterruption: (@MainActor () -> Void)?
    private(set) var url: URL?

    func start(interrupted: @escaping @MainActor () -> Void) throws {
        guard recorder == nil else { throw LipSyncError.microphoneBusy }
        session = try AudioCaptureSession(measurement: false, interrupted: interrupted)
        onInterruption = interrupted
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("rec-\(UUID().uuidString).m4a")
        url = file
        do {
            let settings: [String: Any] = [
                AVFormatIDKey: Int(kAudioFormatMPEG4AAC),
                AVSampleRateKey: 44100,
                AVNumberOfChannelsKey: 1,
                AVEncoderAudioQualityKey: AVAudioQuality.high.rawValue,
            ]
            let recorder = try AVAudioRecorder(url: file, settings: settings)
            recorder.delegate = self
            self.recorder = recorder
            guard recorder.record() else { throw LipSyncError.cannotOpen }
        } catch {
            cancel()
            throw error
        }
    }

    nonisolated func audioRecorderDidFinishRecording(_ recorder: AVAudioRecorder, successfully flag: Bool) {
        let identity = ObjectIdentifier(recorder)
        Task { @MainActor [weak self] in
            guard let self, let active = self.recorder, ObjectIdentifier(active) == identity else { return }
            self.onInterruption?()
        }
    }

    nonisolated func audioRecorderEncodeErrorDidOccur(_ recorder: AVAudioRecorder, error: Error?) {
        audioRecorderDidFinishRecording(recorder, successfully: false)
    }

    func stop() -> URL? {
        let file = url
        url = nil
        onInterruption = nil
        recorder?.delegate = nil
        recorder?.stop()
        recorder = nil
        session?.close()
        session = nil
        return file
    }

    func cancel() {
        if let file = stop() { try? FileManager.default.removeItem(at: file) }
    }
}
