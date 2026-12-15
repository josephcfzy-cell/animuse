import Foundation
#if canImport(CryptoKit)
import CryptoKit
#endif

/// Identical read-only source path for the native renderer and pack smoke tests.
/// Source geometry is fitted to the even-pixel constraint of H.264.
struct BatchProjectInput {
    let project: Project
    let spec: BatchMovieSpec
    let audioURL: URL?
    let documentDigest: String?

    init(library: DocumentLibrary, id: String, audioDirectory: URL, settings: BatchRenderSettings) throws {
        let (source, _, bytes) = try library.openSnapshot(id: id)
        #if canImport(CryptoKit)
        if (settings.segmentSeconds ?? source.renderCheckpointSeconds ?? 0) > 0 {
            documentDigest = SHA256.hash(data: bytes).map { String(format: "%02x", $0) }.joined()
        } else { documentDigest = nil }
        #else
        _ = bytes
        documentDigest = nil // Linux instead keys the complete input archive.
        #endif
        let scale = settings.halfSize ? 0.5 : 1.0
        let w = source.canvasWidth * scale, h = source.canvasHeight * scale
        guard w > 0, h > 0, w <= 16_384, h <= 16_384, w * h <= 67_108_864,
              FrameClock.editingRates.contains(source.fps), source.duration.isFinite, source.duration > 0,
              let frames = source.frameClock.count(seconds:source.duration) else {
            throw BatchRenderProblem.invalidSource
        }
        if settings.includeAudio, let mix = source.audioArrangement, !mix.clips.isEmpty,
           !mix.isPublished(in: source) { throw BatchRenderProblem.staleAudio }
        if settings.includeAudio, let sound = source.audio {
            guard let path = DocumentLibrary.audioURL(fileName: sound.fileName, in: audioDirectory) else {
                throw DocumentLibrary.LibraryError.missingAudio
            }
            audioURL = path
        } else { audioURL = nil }
        spec = BatchMovieSpec(width: max(16, Int(w) & ~1), height: max(16, Int(h) & ~1),
                              fps: source.fps, frames: max(1, frames), hasAudio: audioURL != nil,
                              frameRateDenominator:source.frameRateDenominator)
        try spec.validate()
        project = source
    }
}
