import XCTest
import AVFoundation
@testable import Animuse

/// The delivered-soundtrack audit reads the final MP4, not the source WAV.
/// A 30-second stereo mix muxed by the real exporter must decode back to the
/// whole 30 s of 48 kHz stereo PCM with no findings, across four shots.
final class FilmSoundDeliveryAuditTests: XCTestCase {
    func testExportedThirtySecondStereoMixPassesTheDecodedAudit() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("sound-delivery-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let seconds = 30, rate = 48_000
        // Tone bursts inside the second and fourth shot; silence elsewhere.
        var samples = [Float](repeating: 0, count: seconds*rate*2)
        for i in 0..<(seconds*rate) {
            let t = Double(i)/Double(rate)
            let level = (10.0..<13.0).contains(t) || (20.0..<23.0).contains(t) ? 0.3 : 0
            samples[2*i] = Float(level*sin(2*Double.pi*220*t))
            samples[2*i+1] = Float(level*sin(2*Double.pi*330*t))
        }
        let reference = dir.appendingPathComponent("reference.wav")
        try VoiceSamples.writeWAV(reference, samples: samples, sampleRate: Double(rate), channels: 2)
        // The audit only reads sound; a 64 pt solid picture keeps the mux quick.
        let video = dir.appendingPathComponent("picture.mp4")
        let writer = try AVAssetWriter(outputURL: video, fileType: .mp4)
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: 64, AVVideoHeightKey: 64])
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferWidthKey as String: 64, kCVPixelBufferHeightKey as String: 64])
        writer.add(input)
        guard writer.startWriting() else { throw writer.error ?? URLError(.cannotCreateFile) }
        writer.startSession(atSourceTime: .zero)
        var pool: CVPixelBuffer?
        guard let bufferPool = adaptor.pixelBufferPool,
              CVPixelBufferPoolCreatePixelBuffer(nil, bufferPool, &pool) == kCVReturnSuccess, let buffer = pool else {
            throw URLError(.cannotCreateFile)
        }
        for frame in 0..<(seconds*24) {
            while !input.isReadyForMoreMediaData { try await Task.sleep(nanoseconds: 2_000_000) }
            guard adaptor.append(buffer, withPresentationTime: CMTime(value: Int64(frame), timescale: 24)) else {
                throw writer.error ?? URLError(.cannotCreateFile)
            }
        }
        input.markAsFinished()
        await writer.finishWriting()
        XCTAssertEqual(writer.status, .completed)
        let movie = dir.appendingPathComponent("movie.mp4")
        try await Exporter.mux(video: video, audio: reference, duration: Double(seconds), to: movie)
        let receipt = try await FilmAgentMedia.verifySound(movie, reference: reference, starts: [0, 240, 480, 720])
        XCTAssertEqual(receipt.samples, seconds*rate)
        XCTAssertTrue(receipt.findings.isEmpty, receipt.summary)
    }
}
