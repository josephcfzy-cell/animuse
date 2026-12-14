import Foundation
import ImageIO
@preconcurrency import AVFoundation

extension PortableMediaFiles.Decoder {
    static let apple = Self(still: { bytes in
        let opts: [CFString: Any] = [
            kCGImageSourceShouldCache: false,
            kCGImageSourceThumbnailMaxPixelSize: 2048,
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true
        ]
        guard let src = CGImageSourceCreateWithData(bytes as CFData, nil),
              CGImageSourceGetCount(src) == 1, CGImageSourceGetStatus(src) == .statusComplete,
              let image = CGImageSourceCreateThumbnailAtIndex(src, 0, opts as CFDictionary),
              let png = Exporter.pngData(image) else { throw PortableMedia.Problem.format }
        return png
    }, video: { url, samples in
        try samples.validate()
        let asset = AVURLAsset(url:url, options:[AVURLAssetReferenceRestrictionsKey:NSNumber(value:AVAssetReferenceRestrictions.forbidAll.rawValue),
                                               AVURLAssetAllowsCellularAccessKey:false,
                                                 AVURLAssetAllowsExpensiveNetworkAccessKey:false,
                                                 AVURLAssetAllowsConstrainedNetworkAccessKey:false])
        let duration = try await asset.load(.duration).seconds
        guard duration.isFinite, duration > samples.frameClock.seconds(samples.sourceFrame(samples.count - 1))
        else { throw PortableMedia.Problem.timeline }
        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: 900, height: 900)
        generator.requestedTimeToleranceBefore = .zero
        generator.requestedTimeToleranceAfter = .zero
        var frames = [Data]()
        var remaining = 144 * 1024 * 1024
        for n in 0..<samples.count {
            try Task.checkCancellation()
            let time = CMTime(value: Int64(samples.sourceFrame(n) * samples.frameClock.denominator), timescale: CMTimeScale(samples.frameClock.numerator))
            guard let cg = try? await generator.image(at: time).image,
                  let png = Exporter.pngData(cg) else { throw PortableMedia.Problem.format }
            guard png.count <= remaining else { throw PortableMedia.Problem.size }
            remaining -= png.count
            frames.append(png)
        }
        return frames
    }, audio: { url in
        let file = try AVAudioFile(forReading: url)
        let rate = file.processingFormat.sampleRate
        guard (1...2).contains(file.processingFormat.channelCount), (8_000...384_000).contains(rate), file.length > 0,
              let probe = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: 4096) else {
            throw PortableMedia.Problem.format
        }
        try file.read(into: probe)
        guard probe.frameLength > 0, try AVAudioPlayer(contentsOf: url).duration > 0 else {
            throw PortableMedia.Problem.format
        }
        return Double(file.length) / rate
    })
}
