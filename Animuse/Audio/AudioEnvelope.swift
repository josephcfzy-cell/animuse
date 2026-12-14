import Foundation

/// Converts sample positions directly to animation frames. Truncating samples-per-frame
/// first makes non-integer ratios such as 44,100 Hz / 24 fps drift over a long clip.
struct AudioEnvelope {
    private let sampleRate: Double
    private let fps: Double
    private let sampleCount: Int
    private var sums: [Double]
    private var counts: [Int]

    init?(sampleCount: Int, sampleRate: Double, fps: Int) {
        self.init(sampleCount: sampleCount, sampleRate: sampleRate, fps: Double(fps))
    }

    // Fractional project rates (e.g. 24000/1001) must not be rounded to 24.
    // At exact frame edges, discard at most a couple of floating point ulps.
    private static func position(_ sample: Int, fps: Double, rate: Double) -> Double {
        let x = Double(sample) * fps / rate
        return abs(x.rounded() - x) <= 2 * x.ulp ? x.rounded() : x
    }

    init?(sampleCount: Int, sampleRate: Double, fps: Double) {
        guard sampleCount > 0, sampleRate.isFinite, sampleRate > 0, fps.isFinite, fps > 0 else { return nil }
        let frames = ceil(Self.position(sampleCount, fps: fps, rate: sampleRate))
        guard frames.isFinite, frames >= 1, frames <= 1_000_000 else { return nil }
        self.sampleCount = sampleCount
        self.sampleRate = sampleRate
        self.fps = fps
        sums = .init(repeating: 0, count: Int(frames))
        counts = .init(repeating: 0, count: Int(frames))
    }

    mutating func add(power: Double, at sample: Int) {
        guard sample >= 0, sample < sampleCount, power.isFinite, power >= 0 else { return }
        let frame = min(sums.count - 1, Int(Self.position(sample, fps: fps, rate: sampleRate)))
        sums[frame] += power
        counts[frame] += 1
    }

    func rms(smoothing: Bool) -> [Double] {
        let values = sums.indices.map { counts[$0] == 0 ? 0 : (sums[$0] / Double(counts[$0])).squareRoot() }
        guard smoothing, values.count > 2 else { return values }
        var smoothed = values
        for i in 1..<(values.count - 1) {
            smoothed[i] = (values[i - 1] + 2 * values[i] + values[i + 1]) / 4
        }
        return smoothed
    }

    static func levels(_ values: [Double]) -> [Int] {
        guard let peak = values.max(), peak > 0.004 else { return [Int](repeating: 0, count: values.count) }
        return values.map { value in
            let r = value / peak
            return r < 0.12 ? 0 : r < 0.34 ? 1 : r < 0.62 ? 2 : 3
        }
    }
}
