import Foundation

/// This is intentionally NOT an AI operation. A transient approval is minted
/// by the local mixer only; a decoded document can only supply a draft line.
/// This object cannot encode keys, URLs or global permission.
struct VoiceCueApproval: Identifiable {
    typealias Line = AudioArrangement.Line
    let id = UUID()
    let line: Line
    let epoch: UUID
    let revision: Int
    let configuration: UUID
    let preset: String
    var remote: Bool { line.voice == .mimo }

    enum Failure: LocalizedError {
        case changed, noRoom, silent, tooLong, credentials
        var errorDescription: String? {
            switch self {
            case .changed: return "台词、工程或音色已更改，请重新确认。未加入混音。"
            case .noRoom: return "混音无空位、片长超限或台词已在片尾之外。请先调整工程。"
            case .silent: return "返回声音为空、过短或损坏，未加入混音。"
            case .tooLong: return "本句声音超过片尾，未截断或写入。请缩短文字或提前起点后重试。"
            case .credentials: return "请在配音设置中保存小米 MiMo API Key 和音色，再逐句确认。"
            }
        }
    }

    func check(_ p:Project, epoch:UUID, revision:Int, configuration:UUID, voice:String) throws {
        guard self.epoch == epoch, self.revision == revision,
              !remote || (self.configuration == configuration && preset == voice),
              p.voiceCues?.first(where:{ $0.id == line.id }) == line, line.valid else { throw Failure.changed }
        let mix = p.audioArrangement ?? AudioArrangement()
        guard p.duration > line.at, p.duration <= 120, mix.clips.count < AudioArrangement.maximumClips else {
            throw Failure.noRoom
        }
        guard mix.containsCurrentMaster(p.audio) else { throw AudioArrangement.Problem.unpublished }
        try mix.validate()
    }

    /// Only the text and one rate enter the chosen backend. Never concatenate
    /// other cue lines, never silently retry/fallback, never crop at picture out.
    func prepare(duration:Double, system:(String,Double) async throws -> [Float],
                 remoteSynthesis:(String,Double) async throws -> [Float]) async throws -> URL {
        try Task.checkCancellation()
        let rate = AudioMixEngine.rate
        guard line.valid, duration > line.at, duration <= 120 else { throw Failure.noRoom }
        let samples: [Float]
        switch line.voice {
        case .system: samples = try await system(line.text,rate)
        case .mimo: samples = try await remoteSynthesis(line.text,rate)
        }
        try Task.checkCancellation()
        let capacity = Int((duration*rate).rounded()) - Int((line.at*rate).rounded())
        guard samples.count <= capacity else { throw Failure.tooLong }
        guard samples.count >= Int(rate*0.08), samples.allSatisfy({ $0.isFinite && abs($0) <= 1.05 }),
              samples.contains(where:{abs($0) > 0.0005}) else { throw Failure.silent }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("line-" + UUID().uuidString + ".wav")
        var done = false
        defer { if !done { try? FileManager.default.removeItem(at:url) } }
        try VoiceSamples.writeWAV(url,samples:samples,sampleRate:rate)
        try Task.checkCancellation()
        done = true
        return url
    }

    /// Called after audio staging and a second epoch/revision/configuration
    /// check. A failed transaction leaves both the source and draft intact.
    func installing(_ mix:AudioArrangement, in p:Project) throws -> Project {
        let prior = p.audioArrangement ?? AudioArrangement()
        guard var pending = p.voiceCues, let index = pending.firstIndex(of:line),
              mix.clips.count == prior.clips.count + 1, Array(mix.clips.dropLast()) == prior.clips,
              mix.printedFileName == prior.printedFileName, mix.needsRender, prior.containsCurrentMaster(p.audio),
              var clip = mix.clips.last, clip.start == line.at, clip.score == nil,
              clip.trimIn == 0, clip.length == clip.source.duration,
              (clip.start + clip.length - p.duration) < 1/AudioMixEngine.rate,
              !prior.fileClips.contains(where:{ $0.source.fileName == clip.source.fileName }),
              clip.source.fileName != p.audio?.fileName else { throw Failure.changed }
        var result = p, staged = mix
        clip.source.displayName = remote ? "小米 MiMo · " + preset : "系统台词"
        // This WAV was generated locally. Its temporary input was not a
        // user-selected original to be watched or automatically relinked.
        clip.source.externalMedia = nil
        staged.clips[staged.clips.count-1] = clip
        pending.remove(at:index)
        result.voiceCues = pending.isEmpty ? nil : pending
        result.audioArrangement = staged
        try ProjectFile.validate(result)
        return result
    }
}
