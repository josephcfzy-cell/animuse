import Foundation
@preconcurrency import AVFoundation

/// Import and render on the generic executor. All final names are generated
/// locally. Only user-selected security-scoped URLs can introduce new bytes.
enum AudioMixFiles {
    typealias Problem = AudioArrangement.Problem
    struct Staged {
        let arrangement: AudioArrangement
        let copied: URL?
    }
    struct Render {
        let url: URL
        let track: AudioTrack
        let peakScale: Float
    }

    private static func audioFile(_ url: URL) throws -> AVAudioFile {
        let file = try AVAudioFile(forReading: url, commonFormat: .pcmFormatFloat32, interleaved: false)
        let format = file.processingFormat
        guard (1...2).contains(format.channelCount), (8_000...384_000).contains(format.sampleRate),
              file.length > 0 else { throw Problem.decoding }
        guard Double(file.length) / format.sampleRate <= AudioArrangement.maximumSourceDuration else {
            throw Problem.duration
        }
        return file
    }

    private static func track(_ name: String, display: String) throws -> AudioTrack {
        guard let url = ProjectStore.audioURL(fileName: name) else { throw Problem.invalidSource }
        let file = try audioFile(url)
        return AudioTrack(fileName: name, displayName: display,
                          duration: Double(file.length) / file.processingFormat.sampleRate)
    }

    private static func checkSize(_ mix: AudioArrangement) throws {
        var bytesLeft = ProjectPack.mixerByteLimit
        for name in Set(mix.fileClips.map({ $0.source.fileName })) {
            guard let file = ProjectStore.audioURL(fileName: name),
                  let size = try file.resourceValues(forKeys: [.fileSizeKey]).fileSize, size > 0 else {
                throw Problem.invalidSource
            }
            guard size <= bytesLeft else { throw Problem.limit }
            bytesLeft -= size
        }
    }

    static func stage(selected: URL?, master: AudioTrack?, previous: AudioArrangement?,
                      start: Double) async throws -> Staged {
        try Task.checkCancellation()
        var mix = previous ?? AudioArrangement()
        var copied: URL?
        var completed = false
        defer { if !completed, let copied { try? FileManager.default.removeItem(at: copied) } }

        // First import retains the project's original MiMo/system soundtrack.
        if let master, !mix.containsCurrentMaster(master), selected == nil || mix.clips.isEmpty {
            var original = try track(master.fileName, display: master.displayName)
            original.externalMedia = master.externalMedia
            mix.clips.append(.init(source: original))
        }
        if let selected {
            guard selected.isFileURL else { throw Problem.invalidSource }
            let scoped = selected.startAccessingSecurityScopedResource()
            defer { if scoped { selected.stopAccessingSecurityScopedResource() } }
            let attrs = try selected.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey])
            guard attrs.isRegularFile == true, attrs.isSymbolicLink != true else { throw Problem.invalidSource }
            guard let size = attrs.fileSize, size > 0, size <= ProjectPack.mixerByteLimit else { throw Problem.limit }
            let ext = selected.pathExtension
            let suffix = ext.isEmpty || ext.utf8.count > 32 ? "m4a" : ext
            let fileName = "source-" + UUID().uuidString + "." + suffix
            let dest = ProjectStore.audioDirectory.appendingPathComponent(fileName)
            try FileManager.default.copyItem(at: selected, to: dest)
            copied = dest
            var imported = try track(fileName, display: selected.deletingPathExtension().lastPathComponent)
            imported.externalMedia = PortableMediaFiles.imported(dest)
            mix.clips.append(.init(source: imported, start: start))
        }
        guard !mix.clips.isEmpty else { throw Problem.empty }
        mix.needsRender = true
        try mix.validate()
        try checkSize(mix)
        try Task.checkCancellation()
        completed = true
        return Staged(arrangement: mix, copied: copied)
    }

    static func render(_ mix: AudioArrangement, duration: Double, preview: Bool) async throws -> Render {
        try Task.checkCancellation()
        try mix.validate()
        try checkSize(mix)
        let audio = try AudioMixEngine.render(mix, duration: duration, read: decode)
        let root = preview ? FileManager.default.temporaryDirectory : ProjectStore.audioDirectory
        let url = root.appendingPathComponent("mix-" + UUID().uuidString + ".wav")
        var completed = false
        defer { if !completed { try? FileManager.default.removeItem(at: url) } }
        try Task.checkCancellation()
        try audio.write(to: url)
        try Task.checkCancellation()
        let file = try audioFile(url)
        guard file.length == AVAudioFramePosition(audio.frames),
              file.processingFormat.channelCount == 2,
              file.processingFormat.sampleRate == AudioMixEngine.rate else { throw Problem.decoding }
        completed = true
        let published = AudioTrack(fileName: url.lastPathComponent, displayName: "立体声混音 · \(mix.clips.count) 段",
                                   duration: audio.duration)
        return Render(url: url, track: published, peakScale: audio.scale)
    }

    /// Decode only the needed time window. Preserve both channels; duplicate
    /// mono into L/R explicitly rather than discarding the right channel.
    private static func decode(_ source: AudioTrack, range: Range<Int>, append: ([Float]) throws -> Void) throws {
        guard let url = ProjectStore.audioURL(fileName: source.fileName) else { throw Problem.invalidSource }
        let file = try audioFile(url)
        let format = file.processingFormat
        let offset = Double(range.lowerBound) * format.sampleRate / AudioMixEngine.rate
        guard offset < Double(file.length),
              let input = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 8192) else { throw Problem.decoding }
        file.framePosition = AVAudioFramePosition(offset.rounded())
        var remaining = range.count

        func consume(_ buffer: AVAudioPCMBuffer) throws {
            guard let channels = buffer.floatChannelData else { throw Problem.decoding }
            let n = min(remaining, Int(buffer.frameLength))
            guard n > 0 else { return }
            let l = channels[0], r = channels[format.channelCount == 2 ? 1 : 0]
            var block = [Float](repeating: 0, count: n * 2)
            for f in 0..<n {
                block[2 * f] = l[f]
                block[2 * f + 1] = r[f]
            }
            try append(block)
            remaining -= n
        }

        if format.sampleRate == AudioMixEngine.rate {
            while remaining > 0 {
                try Task.checkCancellation()
                try file.read(into: input, frameCount: min(AVAudioFrameCount(remaining), input.frameCapacity))
                if input.frameLength == 0 { break }
                try consume(input)
            }
        } else {
            guard let target = AVAudioFormat(standardFormatWithSampleRate: AudioMixEngine.rate,
                                             channels: format.channelCount),
                  let converter = AVAudioConverter(from: format, to: target),
                  let output = AVAudioPCMBuffer(pcmFormat: target, frameCapacity: 8192) else { throw Problem.decoding }
            converter.sampleRateConverterQuality = AVAudioQuality.max.rawValue
            while remaining > 0 {
                try Task.checkCancellation()
                output.frameLength = 0
                var conversionError: NSError?, readError: Error?
                let result = converter.convert(to: output, error: &conversionError) { count, status in
                    do {
                        try file.read(into: input, frameCount: min(count, input.frameCapacity))
                        if input.frameLength > 0 {
                            status.pointee = .haveData
                            return input
                        }
                    } catch { readError = error }
                    status.pointee = .endOfStream
                    return nil
                }
                if let readError { throw readError }
                if let conversionError { throw conversionError }
                guard result != .error else { throw Problem.decoding }
                try consume(output)
                if result == .endOfStream || output.frameLength == 0 { break }
            }
        }
        // Resolve sub-millisecond rounding at sample-rate boundaries only.
        guard remaining <= 24 && remaining < range.count else { throw Problem.decoding }
        if remaining > 0 { try append([Float](repeating: 0, count: remaining * 2)) }
    }
}
