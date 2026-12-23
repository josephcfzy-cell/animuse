import Foundation
@preconcurrency import AVFoundation

/// Hard cuts only. No resampling, frame duplication or silent omission of a
/// failed clip. If passthrough is unavailable, keep the original MP4s intact.
enum NativeBatchReel {
    private struct Source {
        let asset: AVURLAsset
        let video: AVAssetTrack
        let videoRange: CMTimeRange
        let audio: AVAssetTrack?
    }

    private static func time(_ frame: Int, spec: BatchMovieSpec) -> CMTime {
        CMTime(value: CMTimeValue(frame * spec.denominator), timescale: CMTimeScale(spec.numerator))
    }

    private static func open(_ movie: BatchMovie) async throws -> Source {
        try movie.spec.validate()
        let spec = movie.spec
        guard movie.url.isFileURL,
              let attrs = try? FileManager.default.attributesOfItem(atPath: movie.url.path),
              attrs[.type] as? FileAttributeType == .typeRegular else { throw BatchRenderProblem.badMedia }
        let asset = AVURLAsset(url: movie.url, options: [AVURLAssetPreferPreciseDurationAndTimingKey: true])
        let video = try await asset.loadTracks(withMediaType: .video)
        let audio = try await asset.loadTracks(withMediaType: .audio)
        guard video.count == 1, let track = video.first, audio.count == (spec.hasAudio ? 1 : 0) else {
            throw BatchRenderProblem.badMedia
        }
        let size = try await track.load(.naturalSize)
        let transform = try await track.load(.preferredTransform)
        let range = try await track.load(.timeRange)
        let expected = time(spec.frames, spec: spec)
        guard size.width == CGFloat(spec.width), size.height == CGFloat(spec.height),
              transform.isIdentity, range.start.isNumeric, range.duration.isNumeric,
              CMTimeCompare(range.duration, expected) == 0 else { throw BatchRenderProblem.incompatible }
        if let sound = audio.first {
            let ar = try await sound.load(.timeRange)
            guard ar.start.isNumeric, ar.duration.isNumeric,
                  CMTimeCompare(ar.duration, .zero) > 0,
                  CMTimeCompare(ar.start, range.end) < 0, CMTimeCompare(ar.end, range.start) > 0 else {
                throw BatchRenderProblem.badMedia
            }
        }
        return Source(asset: asset, video: track, videoRange: range, audio: audio.first)
    }

    /// Count actual compressed video samples, not nominalFrameRate * seconds.
    /// Decode order may differ from display order for H.264 B pictures, an encoder
    /// may pack several pictures into one sample buffer, and compressed timestamps
    /// follow the media timeline, which the track's edit list shifts against the
    /// picture a player shows. Reject missing or repeated display positions and
    /// timing errors > 0.1 frame.
    static func verify(_ movie: BatchMovie) async throws {
        let source = try await open(movie)
        // A B-picture encoder stores every picture one frame late; the edit list moves
        // the first stored picture to the start of the track. Judge stored times the
        // way the player shows them.
        let edits = try await source.video.load(.segments).map(\.timeMapping).filter {
            $0.source.duration.isNumeric && CMTimeCompare($0.source.duration, .zero) > 0
        }
        func shown(at stored: CMTime) -> CMTime {
            guard let edit = edits.first(where: { CMTimeRangeContainsTime($0.source, time: stored) }) else { return stored }
            return CMTimeAdd(stored, CMTimeSubtract(edit.target.start, edit.source.start))
        }
        let reader = try AVAssetReader(asset: source.asset)
        let output = AVAssetReaderTrackOutput(track: source.video, outputSettings: nil)
        output.alwaysCopiesSampleData = false
        guard reader.canAdd(output) else { throw BatchRenderProblem.badMedia }
        reader.add(output)
        guard reader.startReading() else { throw BatchRenderProblem.badMedia }
        defer { if reader.status == .reading { reader.cancelReading() } }
        var visited = [Bool](repeating: false, count: movie.spec.frames)
        var count = 0
        while true {
            try Task.checkCancellation()
            // Presentation times of every picture in the next buffer; nil once the track
            // is exhausted, empty for a buffer without pictures (parameter sets, sample
            // groups), invalid when the buffer does not say when its pictures are shown.
            let stamps: [CMTime]? = autoreleasepool {
                guard let sample = output.copyNextSampleBuffer() else { return nil }
                let pictures = CMSampleBufferGetNumSamples(sample)
                guard pictures > 0 else { return [] }
                var timing = [CMSampleTimingInfo](repeating: .invalid, count: pictures)
                var described: CMItemCount = 0
                guard CMSampleBufferGetSampleTimingInfoArray(sample, entryCount: pictures, arrayToFill: &timing,
                                                             entriesNeededOut: &described) == noErr, described == pictures else {
                    return [.invalid]
                }
                return timing.map { shown(at: $0.presentationTimeStamp) }
            }
            guard let stamps else { break }
            for stamp in stamps {
                let frame = CMTimeSubtract(stamp, source.videoRange.start).seconds * movie.spec.rate
                guard frame.isFinite, abs(frame - frame.rounded()) <= 0.1,
                      let index = Int(exactly: frame.rounded()),
                      visited.indices.contains(index), !visited[index] else { throw BatchRenderProblem.badMedia }
                if movie.spec.denominator != 1,
                   CMTimeCompare(CMTimeSubtract(stamp,source.videoRange.start),time(index,spec:movie.spec)) != 0 {
                    throw BatchRenderProblem.badMedia
                }
                visited[index] = true
                count += 1
            }
        }
        guard reader.status == .completed, count == movie.spec.frames else { throw BatchRenderProblem.badMedia }
    }

    private static func insertAudio(_ source: Source, into target: AVMutableCompositionTrack,
                                    at cursor: CMTime) async throws {
        let picture = source.videoRange
        guard let audio = source.audio else {
            target.insertEmptyTimeRange(CMTimeRange(start: cursor, duration: picture.duration))
            return
        }
        let sound = try await audio.load(.timeRange)
        let start = CMTimeMaximum(sound.start, picture.start)
        let stop = CMTimeMinimum(sound.end, picture.end)
        let duration = CMTimeSubtract(stop, start)
        guard duration.isNumeric, CMTimeCompare(duration, .zero) > 0 else { throw BatchRenderProblem.badMedia }
        let before = CMTimeSubtract(start, picture.start)
        let after = CMTimeSubtract(picture.end, stop)
        if CMTimeCompare(before, .zero) > 0 {
            target.insertEmptyTimeRange(CMTimeRange(start: cursor, duration: before))
        }
        let inPoint = CMTimeAdd(cursor, before)
        try target.insertTimeRange(CMTimeRange(start: start, duration: duration), of: audio, at: inPoint)
        if CMTimeCompare(after, .zero) > 0 {
            target.insertEmptyTimeRange(CMTimeRange(start: CMTimeAdd(inPoint, duration), duration: after))
        }
    }

    /// Long shots can have thousands of one-second spans. Bound the number
    /// of simultaneous AVURLAssets per composition via a silent reduction tree.
    /// Every temporary is in the queue's fresh scratch directory. No original
    /// cache file may be removed, even on cancellation or passthrough failure.
    static func assembleSlices(_ clips: [BatchMovie], to url: URL,
                               progress: @escaping @Sendable (Double) -> Void) async throws {
        let original = try BatchReelPlan(clips)
        guard !original.result.hasAudio else { throw BatchRenderProblem.incompatible }
        let fanIn = 24
        var level = clips, intermediates = Set<URL>()
        defer { for temp in intermediates { try? FileManager.default.removeItem(at:temp) } }
        var levels = 1, n = clips.count
        while n > fanIn { n = (n + fanIn - 1) / fanIn; levels += 1 }
        let scale = 1.0 / Double(levels)
        var depth = 0
        while level.count > fanIn {
            let stages = (level.count + fanIn - 1) / fanIn
            var next = [BatchMovie]()
            for index in 0..<stages {
                try Task.checkCancellation()
                let start = index * fanIn
                let group = Array(level[start..<min(start + fanIn,level.count)])
                if group.count == 1 { next.append(group[0]); continue }
                let plan = try BatchReelPlan(group)
                let temp = url.deletingLastPathComponent().appendingPathComponent("join-" + UUID().uuidString + ".mp4")
                intermediates.insert(temp)
                let base = Double(depth) * scale + Double(index) * scale / Double(stages)
                try await assemble(plan,to:temp) { amount in
                    progress(base + amount * scale / Double(stages))
                }
                next.append(BatchMovie(url:temp,spec:plan.result))
                for part in group where intermediates.contains(part.url) {
                    try FileManager.default.removeItem(at:part.url)
                    intermediates.remove(part.url)
                }
            }
            depth += 1
            level = next
        }
        let final = try BatchReelPlan(level)
        guard final.result == original.result else { throw BatchRenderProblem.incompatible }
        try await assemble(final,to:url) { progress(1 - scale + scale * $0) }
    }

    static func assemble(_ plan: BatchReelPlan, to url: URL,
                         progress: @escaping @Sendable (Double) -> Void) async throws {
        let composition = AVMutableComposition()
        guard let picture = composition.addMutableTrack(withMediaType: .video,
                                                         preferredTrackID: kCMPersistentTrackID_Invalid) else {
            throw BatchRenderProblem.unsupported
        }
        let sound = plan.result.hasAudio ? composition.addMutableTrack(
            withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid) : nil
        guard !plan.result.hasAudio || sound != nil else { throw BatchRenderProblem.unsupported }
        for (i, cut) in plan.cuts.enumerated() {
            try Task.checkCancellation()
            let input = try await open(cut.movie)
            let cursor = time(cut.startFrame, spec: plan.result)
            try picture.insertTimeRange(input.videoRange, of: input.video, at: cursor)
            if let sound { try await insertAudio(input, into: sound, at: cursor) }
            progress(0.22 * Double(i + 1) / Double(plan.cuts.count))
        }
        let total = time(plan.result.frames, spec: plan.result)
        guard let exporter = AVAssetExportSession(asset: composition, presetName: AVAssetExportPresetPassthrough),
              exporter.supportedFileTypes.contains(.mp4) else { throw BatchRenderProblem.unsupported }
        exporter.outputURL = url
        exporter.outputFileType = .mp4
        exporter.timeRange = CMTimeRange(start: .zero, duration: total)
        exporter.shouldOptimizeForNetworkUse = true
        try Task.checkCancellation()
        let meter = Task {
            while !Task.isCancelled {
                progress(0.22 + 0.70 * Double(exporter.progress))
                do { try await Task.sleep(nanoseconds: 220_000_000) } catch { break }
            }
        }
        defer { meter.cancel() }
        await withTaskCancellationHandler {
            await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
                exporter.exportAsynchronously { continuation.resume() }
                if Task.isCancelled { exporter.cancelExport() }
            }
        } onCancel: {
            exporter.cancelExport()
        }
        meter.cancel()
        try Task.checkCancellation()
        guard exporter.status == .completed else { throw BatchRenderProblem.unsupported }
        progress(0.94)
        try await verify(BatchMovie(url: url, spec: plan.result))
    }
}
