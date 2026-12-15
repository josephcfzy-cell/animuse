import Foundation

/// ProRes picture and its PCM track are sampled on different clocks. Keep the
/// complete last picture, but never let one partial PCM sample extend the movie.
/// The original composition remains editable; this is only an export snapshot.
struct ProResSoundtrack {
    static let rate = 48_000
    static let bytesPerSample = 4  // left and right, 16 bits each
    let count: Int
    let audibleLimit: Int

    enum Problem: LocalizedError {
        case missing, stale, duration, pcm, video, mux
        var errorDescription: String? {
            switch self {
            case .missing: return "工程中没有可用音轨，或文件已丢失。请选择静音导出，或先导入声音。"
            case .stale: return "混音已修改。请先在多轨混音台应用最新混音，或关闭 ProRes 带音频。"
            case .duration: return "不能把当前帧率、时长或音频范围写入 ProRes MOV。"
            case .pcm: return "无法取得完整的 48 kHz 双声道 PCM 音轨。"
            case .video: return "ProRes 图像编码、帧率或时长未通过核对。没有交付文件。"
            case .mux: return "当前设备未能无损合并 ProRes 4444 和 PCM 声轨。请重试或分别导出。"
            }
        }
    }

    static func source(in project: Project) throws -> AudioTrack {
        // Removing every stem still invalidates the old printed master.
        // Don't accidentally bring an intentionally deleted voice back.
        if let mix = project.audioArrangement, !mix.isPublished(in:project) {
            throw Problem.stale
        }
        guard let track = project.audio else { throw Problem.missing }
        guard track.duration.isFinite, track.duration > 0 else { throw Problem.duration }
        return track
    }

    init(clock: FrameClock, frames: Int, duration: Double) throws {
        let n = clock.numerator, d = clock.denominator
        guard clock.rate >= 1, clock.rate <= 120, d > 0, d <= Int(Int32.max), n <= Int(Int32.max),
              frames > 0, frames <= Int(Int32.max), duration.isFinite, duration > 0 else { throw Problem.duration }
        let (v, overflow) = Int64(frames).multipliedReportingOverflow(by:Int64(d))
        let (ticks, more) = v.multipliedReportingOverflow(by:Int64(Self.rate))
        guard !overflow, !more, ticks > 0, let count = Int(exactly:ticks / Int64(n)),
              (1...((Int(UInt32.max)-36)/Self.bytesPerSample)).contains(count) else { throw Problem.duration }
        let fraction = min(Double(count),duration*Double(Self.rate))
        let authored = Int(fraction.rounded(.down))
        guard authored > 0 else { throw Problem.duration }
        self.count = count
        audibleLimit = authored
    }

    /// Streaming RIFF wrapper for signed 16-bit interleaved PCM. Source is
    /// normalized by the existing local decoder. Larger sources are cropped,
    /// short sources and the partial-picture tail are zero-padded in blocks.
    /// Never replace an existing path or leave an incomplete sound file.
    func write(decodedPCM: URL, to wave: URL) throws {
        try Task.checkCancellation()
        guard decodedPCM.isFileURL, wave.isFileURL else { throw Problem.pcm }
        let input = try FileHandle(forReadingFrom:decodedPCM)
        defer { try? input.close() }
        let bytes = try input.seekToEnd()
        guard bytes > 0, bytes % UInt64(Self.bytesPerSample) == 0 else { throw Problem.pcm }
        let audibleBytes = Int(min(bytes,UInt64(audibleLimit*Self.bytesPerSample)))
        let finalBytes = count*Self.bytesPerSample
        try input.seek(toOffset:0)
        var header = Data()
        func put(_ text:String) { header.append(contentsOf:text.utf8) }
        func put16(_ value:UInt16) { withUnsafeBytes(of:value.littleEndian) { header.append(contentsOf:$0) } }
        func put32(_ value:Int) { withUnsafeBytes(of:UInt32(value).littleEndian) { header.append(contentsOf:$0) } }
        put("RIFF"); put32(finalBytes + 36); put("WAVEfmt "); put32(16)
        put16(1); put16(2); put32(Self.rate); put32(Self.rate*Self.bytesPerSample)
        put16(UInt16(Self.bytesPerSample)); put16(16); put("data"); put32(finalBytes)
        try header.write(to:wave,options:.withoutOverwriting)
        var finished = false
        defer { if !finished { try? FileManager.default.removeItem(at:wave) } }
        let file = try FileHandle(forWritingTo:wave)
        defer { try? file.close() }
        try file.seek(toOffset:UInt64(header.count))
        for start in stride(from:0,to:audibleBytes,by:32768) {
            try Task.checkCancellation()
            let wanted = min(32768,audibleBytes-start)
            guard let data = try input.read(upToCount:wanted), data.count == wanted else { throw Problem.pcm }
            try file.write(contentsOf:data)
        }
        let zeros = Data(count:32768)
        for start in stride(from:audibleBytes,to:finalBytes,by:32768) {
            try Task.checkCancellation()
            let wanted = min(zeros.count,finalBytes-start)
            try file.write(contentsOf:zeros.prefix(wanted))
        }
        try file.close()
        try Task.checkCancellation()
        finished = true
    }
}
