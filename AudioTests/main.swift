import Foundation

/// Portable regression checks. Requires neither a microphone nor an Apple SDK.
/// swiftc -parse-as-library -swift-version 5 Animuse/Audio/{AudioEnvelope,VoiceOperation,VoiceSamples}.swift AudioTests/main.swift -o /tmp/animuse-audio && /tmp/animuse-audio
@main
struct AudioRegression {
    enum TestFailure: Error { case timeout, other }

    private final class Counter: @unchecked Sendable {
        private let lock = NSLock()
        private var count = 0
        func increment() { lock.lock(); count += 1; lock.unlock() }
        var value: Int { lock.lock(); defer { lock.unlock() }; return count }
    }

    static func main() async throws {
        try envelopesAndPCM()
        try await callbackOrder()
        print("Audio regression OK: frame timing, silence, WAV, mix, timeout, cancellation, 100 callback races.")
    }

    static func envelopesAndPCM() throws {
        precondition(AudioEnvelope(sampleCount: 0, sampleRate: 44100, fps: 24) == nil)
        precondition(AudioEnvelope(sampleCount: 1, sampleRate: .nan, fps: 24) == nil)
        precondition(AudioEnvelope(sampleCount: 1, sampleRate: 44100, fps: 0) == nil)
        precondition(AudioEnvelope(sampleCount: Int.max, sampleRate: 1, fps: Int.max) == nil)
        var frames = AudioEnvelope(sampleCount: 44100 * 4, sampleRate: 44100, fps: 24)!
        for i in 0..<(44100 * 4) {
            let expected = i * 24 / 44100
            frames.add(power: expected.isMultiple(of: 2) ? 1 : 0, at: i)
        }
        let values = frames.rms(smoothing: false)
        precondition(values.count == 96)
        precondition(values.indices.allSatisfy { values[$0] == ($0.isMultiple(of: 2) ? 1 : 0) })
        precondition(frames.rms(smoothing: true)[1] == 0.5)
        precondition(AudioEnvelope.levels([0, 0.003, 0.004]) == [0, 0, 0])
        precondition(AudioEnvelope.levels([0.1, 0.12, 0.34, 0.62, 1]) == [0, 1, 2, 3, 3])

        var track: [Float] = [0.9, -0.9, 0.2]
        precondition(VoiceSamples.mix([0.4, -0.4], into: &track, at: 0, rate: 2))
        precondition(VoiceSamples.mix([0.5], into: &track, at: 2, rate: 2))
        precondition(track == [1, -1, 0.2, 0, 0.5])
        let before = track
        for start in [Double.nan, .infinity, -1, Double.greatestFiniteMagnitude] {
            precondition(!VoiceSamples.mix([1], into: &track, at: start, rate: 22_050))
        }
        precondition(!VoiceSamples.mix([.nan], into: &track, at: 0, rate: 22_050))
        precondition(before == track)
        precondition(VoiceSamples.resample([0, 1], from: 2, to: 4) == [0, 0.5, 1, 1])
        precondition(VoiceSamples.resample([1], from: 0, to: 2).isEmpty)
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("animuse-audio-\(UUID().uuidString).wav")
        defer { try? FileManager.default.removeItem(at: url) }
        try VoiceSamples.writeWAV(url, samples: track, sampleRate: 22_050)
        let roundTrip = VoiceSamples.readWAV(url, sampleRate: 22_050)!
        precondition(roundTrip.count == track.count)
        precondition(zip(track, roundTrip).allSatisfy { abs($0 - $1) < 0.00004 })
        precondition(VoiceSamples.readWAV(url, sampleRate: .nan) == nil)
        precondition(VoiceSamples.readWAV(url, sampleRate: 48_000) == nil)
        let bytes = try Data(contentsOf: url)
        do {
            try VoiceSamples.writeWAV(url, samples: [.nan], sampleRate: 22_050)
            preconditionFailure("Invalid audio replaced a valid file")
        } catch {}
        let unchanged = try Data(contentsOf: url)
        precondition(unchanged == bytes)
        try bytes.dropLast().write(to: url)
        precondition(VoiceSamples.readWAV(url, sampleRate: 22_050) == nil)
    }

    static func callbackOrder() async throws {
        let counter = Counter()
        let initial = try await VoiceOperation<Int>().run(timeout: 0.5, timeoutError: TestFailure.timeout) { resolve in
            resolve(.success(5))
            resolve(.failure(TestFailure.other))
            return { counter.increment() }
        }
        precondition(initial == 5 && counter.value == 0)
        do {
            _ = try await VoiceOperation<Int>().run(timeout: 0.002, timeoutError: TestFailure.timeout) { resolve in
                return { counter.increment(); resolve(.success(7)) }
            }
            preconditionFailure("Timed out operation returned success")
        } catch TestFailure.timeout {}
        precondition(counter.value == 1)

        let (started, signal) = AsyncStream.makeStream(of: Void.self)
        let task = Task {
            try await VoiceOperation<Int>().run(timeout: 2, timeoutError: TestFailure.timeout) { resolve in
                signal.yield(())
                return { counter.increment(); resolve(.failure(TestFailure.other)) }
            }
        }
        for await _ in started { break }
        task.cancel()
        do {
            _ = try await task.value
            preconditionFailure("Cancelled operation returned success")
        } catch is CancellationError {}
        precondition(counter.value == 2)

        for _ in 0..<100 {
            let value = try await VoiceOperation<Int>().run(timeout: 2, timeoutError: TestFailure.timeout) { resolve in
                for n in 0..<8 {
                    DispatchQueue.global().async { resolve(.success(n)) }
                }
                return { counter.increment() }
            }
            precondition((0..<8).contains(value))
        }
        precondition(counter.value == 2)
    }
}
