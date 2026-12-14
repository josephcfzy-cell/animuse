import Foundation

/// Mono speech math and canonical PCM16 WAV helpers shared by synthesis and portable tests.
enum VoiceSamples {
    // Bound temporary PCM storage before converting file lengths or offsets to Int.
    static let maximumCount = 32 * 1024 * 1024

    static func mix(_ speech: [Float], into track: inout [Float], at start: Double, rate: Double) -> Bool {
        guard !speech.isEmpty, speech.count <= maximumCount, track.count <= maximumCount,
              start.isFinite, start >= 0, rate.isFinite, rate > 0 else { return false }
        let position = (start * rate).rounded()
        guard position <= Double(maximumCount - speech.count),
              speech.allSatisfy(\.isFinite), track.allSatisfy(\.isFinite) else { return false }
        let offset = Int(position)
        if track.count < offset + speech.count {
            track.append(contentsOf: repeatElement(0, count: offset + speech.count - track.count))
        }
        for (i, sample) in speech.enumerated() {
            track[offset + i] = max(-1, min(1, track[offset + i] + sample))
        }
        return true
    }

    static func resample(_ samples: [Float], from src: Double, to dst: Double) -> [Float] {
        guard !samples.isEmpty, samples.count <= maximumCount, src.isFinite, dst.isFinite,
              src > 0, dst > 0 else { return [] }
        if abs(src - dst) < 1 { return samples }
        let ratio = src / dst
        let length = (Double(samples.count) / ratio).rounded()
        guard ratio.isFinite, ratio > 0, length <= Double(maximumCount) else { return [] }
        var out = [Float](repeating: 0, count: max(1, Int(length)))
        for i in out.indices {
            let pos = min(Double(samples.count - 1), Double(i) * ratio)
            let j = Int(pos), k = min(samples.count - 1, j + 1)
            let frac = Float(pos - Double(j))
            out[i] = samples[j] * (1 - frac) + samples[k] * frac
        }
        return out
    }

    /// Atomic PCM16 WAV. Stereo samples are interleaved L,R; defaults preserve
    /// the mono speech path. Noncanonical WAV inputs use AVAudioFile.
    static func writeWAV(_ url: URL, samples: [Float], sampleRate: Double, channels: Int = 1) throws {
        try encodeWAV(samples,sampleRate:sampleRate,channels:channels).write(to:url,options:.atomic)
    }
    /// The reviewed movie audition must use the same PCM conversion as
    /// publication, without writing a temporary file before confirmation.
    static func encodeWAV(_ samples: [Float], sampleRate: Double, channels: Int) throws -> Data {
        guard (1...2).contains(channels), !samples.isEmpty, samples.count <= maximumCount,
              samples.count.isMultiple(of: channels), samples.allSatisfy(\.isFinite),
              sampleRate.isFinite, (1...768000).contains(sampleRate) else { throw CocoaError(.fileWriteUnknown) }
        var data = Data(capacity: 44 + samples.count * 2)
        func le32(_ v: Int) {
            withUnsafeBytes(of: UInt32(v).littleEndian) { data.append(contentsOf: $0) }
        }
        let rate = Int(sampleRate)
        data.append(contentsOf: "RIFF".utf8)
        le32(36 + samples.count * 2)
        data.append(contentsOf: "WAVEfmt ".utf8)
        le32(16)
        data.append(contentsOf: [1, 0, UInt8(channels), 0])
        le32(rate)
        le32(rate * 2 * channels)
        data.append(contentsOf: [UInt8(2 * channels), 0, 16, 0])
        data.append(contentsOf: "data".utf8)
        le32(samples.count * 2)
        let pcm = samples.map { Int16(max(-32767, min(32767, $0 * 32767))).littleEndian }
        pcm.withUnsafeBytes { data.append(contentsOf: $0) }
        return data
    }

    static func readWAV(_ url: URL, sampleRate: Double, channels: Int = 1) -> [Float]? {
        guard let data = try? Data(contentsOf:url,options:.mappedIfSafe) else { return nil }
        return decodeWAV(data,sampleRate:sampleRate,channels:channels)
    }
    static func decodeWAV(_ data: Data, sampleRate: Double, channels: Int) -> [Float]? {
        guard (1...2).contains(channels), sampleRate.isFinite, (1...768000).contains(sampleRate),
              data.startIndex == 0, data.count > 44, data.count <= 44 + 2 * maximumCount else { return nil }
        func u32(_ i: Int) -> Int {
            let low = Int(data[i]) | (Int(data[i + 1]) << 8)
            let high = Int(data[i + 2]) | (Int(data[i + 3]) << 8)
            return low | (high << 16)
        }
        guard data.prefix(4).elementsEqual("RIFF".utf8), u32(4) == data.count - 8,
              data[8..<16].elementsEqual("WAVEfmt ".utf8), u32(16) == 16, u32(20) == (channels << 16) + 1,
              u32(24) == Int(sampleRate), u32(28) == Int(sampleRate) * 2 * channels,
              u32(32) == 0x00100000 + 2 * channels,
              data[36..<40].elementsEqual("data".utf8), u32(40) == data.count - 44,
              (data.count - 44).isMultiple(of: channels * 2) else { return nil }
        var out = [Float](repeating: 0, count: (data.count - 44) / 2)
        for k in out.indices {
            let i = 44 + 2 * k
            let value = UInt16(data[i]) | (UInt16(data[i + 1]) << 8)
            out[k] = Float(Int16(bitPattern: value)) / 32767
        }
        return out
    }
}
