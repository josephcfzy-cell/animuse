import Foundation

/// Build a local monitor excerpt from the same no-narration render used on export.
/// The full 10–30 s bed preserves preceding releases, room reflections and headroom;
/// only a maximum of four seconds inside the selected shot reach the player.
enum FilmScoreClip {
    static func window(in film: ShortFilmDraft, shotIndex: Int) throws -> Range<Int> {
        let rate = Int(ShortFilmAudio.sampleRate)
        guard film.shots.indices.contains(shotIndex), film.duration.isFinite, (10...30).contains(film.duration),
              ShortFilmDirector.shotRange.contains(film.shots.count),
              film.shots.allSatisfy({ $0.duration.isFinite && (1.5...30).contains($0.duration) }) else {
            throw ShortFilmAudio.Failure.invalidTimeline
        }
        let shot = film.shots[shotIndex]
        let first = Int((film.shots.prefix(shotIndex).reduce(0.0) { $0 + $1.duration } * Double(rate)).rounded())
        let length = Int((shot.duration * Double(rate)).rounded())
        guard first + length <= Int((film.duration * Double(rate)).rounded()) else {
            throw ShortFilmAudio.Failure.invalidTimeline
        }
        let count = min(rate * 4, length)
        let focus = Int((Double(length) * ShortFilmDirector.actingPeak(for: shot.actingTiming)).rounded())
        let start = first + min(length - count, max(0, focus - count / 2))
        return start..<(start + count)
    }

    /// This async operation runs off the UI actor, checks cancellation in the
    /// composer, and has no access to any current project or voice credentials.
    static func render(draft: ShortFilmDraft, shotIndex: Int) async throws -> Data {
        try Task.checkCancellation()
        let timeline = try ShortFilmDirector.normalize(draft, requestedSeconds: draft.duration)
        let range = try window(in: timeline, shotIndex: shotIndex)
        let mix = try ShortFilmScore.render(timeline: timeline, narration: nil)
        try Task.checkCancellation()
        guard range.upperBound <= mix.count / 2 else { throw ShortFilmAudio.Failure.invalidTimeline }
        var clip = Array(mix[(2 * range.lowerBound)..<(2 * range.upperBound)])
        // Taper both ends to avoid discontinuities at an arbitrary monitor cut.
        let rate = ShortFilmAudio.sampleRate
        let ramp = min(Int(rate * 0.055), range.count / 2)
        for frame in 0..<ramp {
            let x = Float(frame) / Float(ramp)
            let gain = x * x * (3 - 2 * x)
            for channel in 0..<2 {
                clip[2 * frame + channel] *= gain
                clip[2 * (range.count - 1 - frame) + channel] *= gain
            }
        }
        try Task.checkCancellation()
        // Never go through ProjectStore. The temporary, voice-free WAV is
        // removed on every return path before the player receives its bytes.
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".wav")
        defer { try? FileManager.default.removeItem(at: url) }
        try VoiceSamples.writeWAV(url, samples: clip, sampleRate: rate, channels: 2)
        try Task.checkCancellation()
        return try Data(contentsOf: url)
    }
}
