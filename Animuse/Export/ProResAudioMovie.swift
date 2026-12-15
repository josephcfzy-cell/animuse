import Foundation
@preconcurrency import AVFoundation

/// Stage a local 48 kHz sound track, then copy the encoded ProRes picture
/// and PCM into QuickTime without an intermediate movie recompression.
enum ProResAudioMovie {
    typealias Problem = ProResSoundtrack.Problem

    static func stage(source:URL, plan:ProResSoundtrack, in directory:URL) throws -> URL {
        let pcm = directory.appendingPathComponent("source.s16")
        let wav = directory.appendingPathComponent("soundtrack.wav")
        defer { try? FileManager.default.removeItem(at:pcm) }
        try NativeFilmMaster.decode(source, limit:plan.audibleLimit, to:pcm)
        try plan.write(decodedPCM:pcm, to:wav)
        return wav
    }

    static func mux(video: URL, sound: URL, clock:FrameClock, frames:Int, samples:Int, to output: URL,
                    progress:@Sendable (Double)->Void = { _ in }) async throws {
        try Task.checkCancellation()
        guard output.isFileURL, output.pathExtension.lowercased() == "mov",
              !FileManager.default.fileExists(atPath:output.path) else { throw Problem.mux }
        let expectedPicture = CMTime(value:CMTimeValue(frames)*CMTimeValue(clock.denominator),timescale:CMTimeScale(clock.numerator))
        let expectedSound = CMTime(value:CMTimeValue(samples),timescale:CMTimeScale(ProResSoundtrack.rate))
        let picture = AVURLAsset(url:video)
        let soundtrack = AVURLAsset(url:sound)
        let vt = try await videoTrack(in:picture, duration:expectedPicture)
        let at = try await audioTrack(in:soundtrack, duration:expectedSound)
        let pictureFormat = try await vt.load(.formatDescriptions)
        let soundFormat = try await at.load(.formatDescriptions)
        guard pictureFormat.count == 1, soundFormat.count == 1 else { throw Problem.mux }
        let readVideo = try AVAssetReader(asset:picture), readAudio = try AVAssetReader(asset:soundtrack)
        // Nil settings on *both* sides leave the original access units and
        // PCM payload untouched. No decoder, color transform or audio encoder.
        let compressed = AVAssetReaderTrackOutput(track:vt,outputSettings:nil)
        let pcm = AVAssetReaderTrackOutput(track:at,outputSettings:nil)
        compressed.alwaysCopiesSampleData = false; pcm.alwaysCopiesSampleData = false
        let staging = output.deletingLastPathComponent().appendingPathComponent(".prores-mux-"+UUID().uuidString+".mov")
        let writer = try AVAssetWriter(outputURL:staging,fileType:.mov)
        let videoInput = AVAssetWriterInput(mediaType:.video,outputSettings:nil,sourceFormatHint:pictureFormat[0])
        let audioInput = AVAssetWriterInput(mediaType:.audio,outputSettings:nil,sourceFormatHint:soundFormat[0])
        videoInput.transform = try await vt.load(.preferredTransform)
        videoInput.mediaTimeScale = expectedPicture.timescale
        // Both edit endpoints must have an exact common representation, even
        // for 29 fps, 1001/30000, or a final one-sample rounding difference.
        writer.movieTimeScale = try containerTimescale(video:expectedPicture.timescale)
        guard readVideo.canAdd(compressed), readAudio.canAdd(pcm),
              writer.canAdd(videoInput), writer.canAdd(audioInput) else { throw Problem.mux }
        readVideo.add(compressed); readAudio.add(pcm); writer.add(videoInput); writer.add(audioInput)
        var completed = false
        defer {
            if readVideo.status == .reading { readVideo.cancelReading() }
            if readAudio.status == .reading { readAudio.cancelReading() }
            if writer.status == .writing { writer.cancelWriting() }
            if !completed { try? FileManager.default.removeItem(at:staging) }
        }
        guard readVideo.startReading(), readAudio.startReading(), writer.startWriting() else { throw writer.error ?? Problem.mux }
        writer.startSession(atSourceTime:.zero)
        var pictures = 0, heard = 0, videoDone = false, audioDone = false
        var stall = ProcessInfo.processInfo.systemUptime
        while !videoDone || !audioDone {
            try Task.checkCancellation()
            guard writer.status == .writing else { throw writer.error ?? Problem.mux }
            var advanced = false
            if !videoDone && videoInput.isReadyForMoreMediaData {
                try autoreleasepool {
                    let time = CMTime(value:CMTimeValue(pictures)*CMTimeValue(clock.denominator),
                                      timescale:expectedPicture.timescale)
                    guard let item = compressed.copyNextSampleBuffer(),
                          CMSampleBufferGetNumSamples(item) == 1, pictures < frames,
                          CMTimeCompare(CMSampleBufferGetPresentationTimeStamp(item),time) == 0,
                          videoInput.append(item) else { throw writer.error ?? readVideo.error ?? Problem.video }
                    pictures += 1
                    if pictures == frames {
                        guard compressed.copyNextSampleBuffer() == nil, readVideo.status == .completed
                        else { throw readVideo.error ?? Problem.video }
                        videoInput.markAsFinished(); videoDone = true
                    }
                }
                if pictures.isMultiple(of:120) || videoDone { progress(Double(pictures)/Double(frames)) }
                advanced = true
            }
            if !audioDone && audioInput.isReadyForMoreMediaData {
                try autoreleasepool {
                    guard let item = pcm.copyNextSampleBuffer() else { throw readAudio.error ?? Problem.pcm }
                    let count = CMSampleBufferGetNumSamples(item)
                    let time = CMTime(value:CMTimeValue(heard),timescale:expectedSound.timescale)
                    guard count > 0, count <= samples-heard,
                          CMTimeCompare(CMSampleBufferGetPresentationTimeStamp(item),time) == 0,
                          audioInput.append(item) else { throw writer.error ?? Problem.pcm }
                    heard += count
                    if heard == samples {
                        guard pcm.copyNextSampleBuffer() == nil, readAudio.status == .completed
                        else { throw readAudio.error ?? Problem.pcm }
                        audioInput.markAsFinished(); audioDone = true
                    }
                }
                advanced = true
            }
            if advanced { stall = ProcessInfo.processInfo.systemUptime }
            else {
                guard ProcessInfo.processInfo.systemUptime - stall < 60 else { throw Problem.mux }
                try await Task.sleep(nanoseconds:4_000_000)
            }
        }
        writer.endSession(atSourceTime:expectedPicture)
        await withTaskCancellationHandler {
            await withCheckedContinuation { (cont:CheckedContinuation<Void,Never>) in
                writer.finishWriting { cont.resume() }
            }
        } onCancel: {
            writer.cancelWriting()
        }
        try Task.checkCancellation()
        guard writer.status == .completed else { throw writer.error ?? Problem.mux }
        let result = AVURLAsset(url:staging)
        _ = try await videoTrack(in:result,duration:expectedPicture)
        _ = try await audioTrack(in:result,duration:expectedSound)
        try Task.checkCancellation()
        try FileManager.default.moveItem(at:staging,to:output)
        completed = true
    }

    private static func containerTimescale(video:CMTimeScale) throws -> CMTimeScale {
        let sound = Int64(ProResSoundtrack.rate)
        let picture = Int64(video)
        guard picture > 0 else { throw Problem.duration }
        var a = picture, b = sound
        while b != 0 { (a,b) = (b,a % b) }
        guard let result = CMTimeScale(exactly:picture/a*sound) else { throw Problem.duration }
        return result
    }

    private static func videoTrack(in asset:AVURLAsset,duration:CMTime) async throws -> AVAssetTrack {
        let tracks = try await asset.loadTracks(withMediaType:.video)
        guard tracks.count == 1, let track = tracks.first else { throw Problem.video }
        let formats = try await track.load(.formatDescriptions)
        let span = try await track.load(.timeRange)
        guard !formats.isEmpty, formats.allSatisfy({ CMFormatDescriptionGetMediaSubType($0) == kCMVideoCodecType_AppleProRes4444 }),
              span.start.isNumeric, CMTimeCompare(span.start,.zero) == 0,
              span.duration.isNumeric, CMTimeCompare(span.duration,duration) == 0 else { throw Problem.video }
        return track
    }

    private static func audioTrack(in asset:AVURLAsset,duration:CMTime) async throws -> AVAssetTrack {
        let tracks = try await asset.loadTracks(withMediaType:.audio)
        guard tracks.count == 1, let track = tracks.first else { throw Problem.pcm }
        let formats = try await track.load(.formatDescriptions)
        let span = try await track.load(.timeRange)
        guard !formats.isEmpty, formats.allSatisfy({ format in
            guard let spec = CMAudioFormatDescriptionGetStreamBasicDescription(format)?.pointee else { return false }
            return spec.mFormatID == kAudioFormatLinearPCM && spec.mSampleRate == Double(ProResSoundtrack.rate) &&
                spec.mChannelsPerFrame == 2 && spec.mBitsPerChannel == 16
        }), span.start.isNumeric, CMTimeCompare(span.start,.zero) == 0,
            span.duration.isNumeric, CMTimeCompare(span.duration,duration) == 0 else { throw Problem.pcm }
        return track
    }
}
