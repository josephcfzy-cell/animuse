import Foundation
import AVFoundation
import ImageIO
import UIKit
import Photos

enum ExportFormat: String, CaseIterable, Identifiable {
    case mp4, proRes, gif, apng, webp, html, pngSequence, psd
    var id: String { rawValue }
    var title: String {
        switch self {
        case .mp4: return "MP4"
        case .proRes: return "ProRes 4444"
        case .gif: return "GIF"
        case .apng: return "APNG"
        case .webp: return "WebP 动图"
        case .html: return "网页动画"
        case .pngSequence: return "PNG 序列"
        case .psd: return "PSD 分层"
        }
    }
    var detail: String {
        switch self {
        case .mp4: return "H.264，可带原音频，可直接分享"
        case .proRes: return ".mov 带透明通道，给剪辑软件用"
        case .gif: return "动图，256 色 + 透明，社交平台通用（默认 50% 尺寸、15 fps）"
        case .apng: return "动图，全彩 + 透明，体积比 GIF 小、无毛边"
        case .webp: return "动图，全彩 + 透明，体积最小（微信/抖音网页支持）"
        case .html: return "单个 HTML 文件：矢量画面、动作数据、字幕和声音都在里面，任何浏览器能开，能用文本编辑器改"
        case .pngSequence: return "每帧一张 PNG，保留 Alpha，ZIP 打包"
        case .psd: return "每个图层一层（含效果），当前帧的姿势，给 Photoshop / Affinity"
        }
    }
    /// Frame-based formats render every frame offscreen (no audio track).
    var isAnimated: Bool { self == .gif || self == .apng || self == .webp }
}

struct ExportOptions: Hashable {
    var format: ExportFormat = .mp4
    var scale: Double = 1.0
    var fps: Int = 30
    var includeAudio = true
    var psd16 = false
}

enum ExportError: LocalizedError {
    case noRenderer, renderFailed, encodeFailed, cancelled
    case setupFailed(String), photosDenied, noAudioFile, unsupportedFormat(String)
    var errorDescription: String? {
        switch self {
        case .noRenderer: return "Metal 渲染器不可用"
        case .renderFailed: return "帧渲染失败"
        case .encodeFailed: return "PNG 编码失败"
        case .cancelled: return "已取消"
        case .setupFailed(let s): return "导出失败: \(s)"
        case .photosDenied: return "没有相册写入权限"
        case .noAudioFile: return "找不到音频文件"
        case .unsupportedFormat(let s): return s
        }
    }
}

final class Exporter {
    struct Output { var url: URL; var frameCount: Int }
    private let renderer: Renderer?

    init() {
        renderer = Renderer.make()
    }

    static func frameCount(duration: Double, fps: Int) -> Int { max(1, Int(ceil(duration * Double(fps) - 1e-6))) }

    /// Layered PSD of the current pose (no Metal needed – vector/text/images are rasterised with CoreGraphics).
    func exportPSD(project: Project, depth: Int = 8, progress: @escaping @Sendable (Double) -> Void) throws -> Output {
        let stamp = Int(Date().timeIntervalSince1970)
        let url = ProjectStore.exportsDirectory.appendingPathComponent("Animuse-\(stamp).psd")
        var layers: [PSDWriter.Layer] = []
        let renderables = project.sortedLayers
        let pose = Pose(project: project, time: 0)
        var stack: [Layer] = []
        var done = 0
        let total = max(1, renderables.filter { $0.isRenderable }.count)
        for layer in renderables {
            // Close groups that are not the direct parent of this layer.
            while let top = stack.last, top.id != layer.parentID {
                layers.append(PSDWriter.Layer(name: "", width: 0, height: 0, left: 0, top: 0, rgba: [], section: .sectionEnd))
                stack.removeLast()
            }
            if layer.tags.contains("adjustment"), let key = layer.tags.first(where: { $0 != "psd" && $0 != "adjustment" }) {
                layers.append(PSDWriter.Layer(name: layer.name.replacingOccurrences(of: "调整: ", with: "").replacingOccurrences(of: " (\(key))", with: ""), width: 0, height: 0, left: 0, top: 0, visible: false, rgba: [], adjustment: key))
                continue
            }
            if layer.isContainer {
                layers.append(PSDWriter.Layer(name: layer.name, width: 0, height: 0, left: 0, top: 0, visible: layer.visible, rgba: [], section: .folderOpen))
                stack.append(layer)
                continue
            }
            guard layer.isRenderable, layer.kind != .particle, layer.visible else { continue }
            defer { done += 1; progress(Double(done) / Double(total)) }
            let layer = layer
            var raster: VectorRasterizer.Raster?
            switch layer.kind {
            case .vector:
                if let art = layer.art { raster = VectorRasterizer.rasterize(art, effects: layer.effectSettings) }
            case .text:
                if let spec = layer.text { raster = VectorRasterizer.rasterizeText(spec, bounds: layer.bounds, effects: layer.effectSettings) }
            case .image:
                if let aid = layer.assetID, let asset = project.assets.first(where: { $0.id == aid }), let cg = VectorRasterizer.image(fromBase64: asset.pngBase64) {
                    raster = VectorRasterizer.rasterize(image: cg, effects: layer.effectSettings, maxSide: max(layer.bounds.width, layer.bounds.height))
                }
            default: break
            }
            guard let r = raster else { continue }
            var rgba = Self.rgbaBytes(r.image, width: r.image.width, height: r.image.height)
            PSDWriter.unpremultiply(&rgba)
            let size = Vec2(r.size.x + r.pad * 2, r.size.y + r.pad * 2)
            let center = (pose.layerTransform[layer.id] ?? .identity).apply(layer.pivot)
            let origin = Vec2(center.x - size.x / 2, center.y - size.y / 2)
            let opacity = UInt8(max(0, min(255, layer.anim.opacity.value(at: 0) * 255)))
            layers.append(PSDWriter.Layer(name: layer.name, width: r.image.width, height: r.image.height,
                                          left: Int(origin.x.rounded()), top: Int(origin.y.rounded()), opacity: opacity, visible: true, rgba: rgba))
        }
        while stack.last != nil {
            layers.append(PSDWriter.Layer(name: "", width: 0, height: 0, left: 0, top: 0, rgba: [], section: .sectionEnd))
            stack.removeLast()
        }
        let data = PSDWriter.write(layers: layers, canvas: (Int(project.canvasWidth), Int(project.canvasHeight)), depth: depth)
        try data.write(to: url, options: .atomic)
        return Output(url: url, frameCount: layers.count)
    }

    static func rgbaBytes(_ image: CGImage, width: Int, height: Int) -> [UInt8] {
        guard width > 0, height > 0 else { return [] }
        return VectorRasterizer.withRGBAContext(width: width, height: height) { ctx in
            ctx.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        }
    }

    /// GIF / APNG / animated WebP: every frame is rendered offscreen at `options.fps` and encoded in-process.
    func exportAnimated(project: Project, options: ExportOptions, progress: @escaping @Sendable (Double) -> Void) throws -> Output {
        guard let renderer else { throw ExportError.noRenderer }
        let fps = max(1, min(60, options.format == .gif ? min(options.fps, 20) : options.fps))
        let scale = options.format == .gif ? min(options.scale, 0.5) : min(options.scale, 0.75)
        let width = max(16, Int(project.canvasWidth * scale) & ~1), height = max(16, Int(project.canvasHeight * scale) & ~1)
        let frames = max(2, Int(ceil(project.duration * Double(fps))))
        renderer.prepare(project: project)
        var gifFrames: [GIFEncoder.Frame] = []
        var apngFrames: [APNGEncoder.Frame] = []
        var webpFrames: [Data] = []
        for i in 0..<frames {
            try Task.checkCancellation()
            let t = min(project.duration - 1e-4, Double(i) / Double(fps))
            guard var px = renderer.renderPixels(project: project, time: t, width: width, height: height) else { throw ExportError.noRenderer }
            if project.transparentBackground == false { /* opaque canvas: nothing to do */ }
            gifFrames.append(GIFEncoder.Frame(rgba: px, width: width, height: height, delayCs: max(2, Int((100.0 / Double(fps)).rounded()))))
            apngFrames.append(APNGEncoder.Frame(rgba: px, width: width, height: height, delayNum: 1, delayDen: fps))
            if options.format == .webp {
                guard let cg = Self.cgImage(rgba: &px, width: width, height: height), let vp8l = Self.webPBitstream(cg) else { throw ExportError.unsupportedFormat("此设备不能编码 WebP，请改用 APNG") }
                webpFrames.append(vp8l)
            }
            progress(Double(i + 1) / Double(frames))
        }
        let stamp = Int(Date().timeIntervalSince1970)
        let url = ProjectStore.exportsDirectory.appendingPathComponent("Animuse-\(stamp).\(options.format == .gif ? "gif" : (options.format == .apng ? "png" : "webp"))")
        let data: Data
        switch options.format {
        case .gif: data = GIFEncoder.encode(frames: gifFrames)
        case .apng: data = APNGEncoder.encode(frames: apngFrames)
        default: data = WebPEncoder.wrap(frames: webpFrames, width: width, height: height, delayMs: Int((1000.0 / Double(fps)).rounded()))
        }
        try data.write(to: url, options: .atomic)
        return Output(url: url, frameCount: frames)
    }

    static func cgImage(rgba: inout [UInt8], width: Int, height: Int) -> CGImage? {
        guard let provider = CGDataProvider(data: Data(rgba) as CFData) else { return nil }
        return CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: width * 4,
                       space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                       provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
    }

    /// Lossless WebP frame through ImageIO (iOS 14+); nil when the encoder is unavailable.
    static func webPBitstream(_ image: CGImage) -> Data? {
        let out = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(out as CFMutableData, UTType.webP.identifier as CFString, 1, nil) else { return nil }
        // The property-key constant is not exposed to Swift on this SDK; the default quality is fine.
        CGImageDestinationAddImage(dest, image, nil)
        guard CGImageDestinationFinalize(dest) else { return nil }
        return out as Data
    }

    /// PNG through ImageIO (faster than UIImage.pngData and thread-safe).
    static func pngData(_ image: CGImage) -> Data? {
        let out = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(out as CFMutableData, UTType.png.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(dest, image, nil)
        return CGImageDestinationFinalize(dest) ? out as Data : nil
    }

    func export(project: Project, options: ExportOptions, progress: @escaping @Sendable (Double) -> Void) async throws -> Output {
        if options.format.isAnimated {
            return try await Task.detached(priority: .userInitiated) { try self.exportAnimated(project: project, options: options, progress: progress) }.value
        }
        if options.format == .psd {
            return try exportPSD(project: project, depth: options.psd16 ? 16 : 8, progress: progress)
        }
        guard let renderer else { throw ExportError.noRenderer }
        var p = project
        p.fps = options.fps
        // H.264 needs even dimensions.
        let width = max(16, Int(project.canvasWidth * options.scale) & ~1)
        let height = max(16, Int(project.canvasHeight * options.scale) & ~1)
        let frames = Self.frameCount(duration: project.duration, fps: options.fps)
        let stamp = Int(Date().timeIntervalSince1970)
        let dir = ProjectStore.exportsDirectory
        let fps = max(1, options.fps)
        renderer.prepare(project: p)

        if options.format == .pngSequence {
            p.transparentBackground = true
            let zipURL = dir.appendingPathComponent("Animuse-frames-\(stamp).zip")
            try? FileManager.default.removeItem(at: zipURL)
            let zip = try ZipWriter(url: zipURL)
            for f in 0..<frames {
                try Task.checkCancellation()
                let t = Double(f) / Double(fps)
                guard let tex = renderer.renderOffscreen(project: p, time: t, width: width, height: height),
                      let bytes = Renderer.readBytes(from: tex),
                      let png = Self.pngData(from: bytes, width: width, height: height) else { throw ExportError.renderFailed }
                try zip.add(name: String(format: "frame_%05d.png", f), data: png)
                progress(Double(f + 1) / Double(frames))
            }
            try zip.finish()
            return Output(url: zipURL, frameCount: frames)
        }

        let proRes = options.format == .proRes
        if proRes { p.transparentBackground = true }
        let url = dir.appendingPathComponent(proRes ? "Animuse-\(stamp).mov" : "Animuse-\(stamp).mp4")
        try? FileManager.default.removeItem(at: url)
        let writer = try AVAssetWriter(outputURL: url, fileType: proRes ? .mov : .mp4)
        let bitRate = max(3_000_000, Double(width * height * fps) * 0.10)
        var settings: [String: Any] = [
            AVVideoCodecKey: proRes ? AVVideoCodecType.proRes4444 : AVVideoCodecType.h264,
            AVVideoWidthKey: width,
            AVVideoHeightKey: height,
        ]
        if proRes {
        } else {
            settings[AVVideoCompressionPropertiesKey] = [AVVideoAverageBitRateKey: bitRate]
        }
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: settings)
        input.expectsMediaDataInRealTime = false
        // 32ARGB and 32BGRA share the same little-endian byte layout (B,G,R,A), so frames copy straight in.
        let attrs: [String: Any] = [
            kCVPixelBufferPixelFormatTypeKey as String: proRes ? kCVPixelFormatType_32ARGB : kCVPixelFormatType_32BGRA,
            kCVPixelBufferWidthKey as String: width,
            kCVPixelBufferHeightKey as String: height,
        ]
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: attrs)
        guard writer.canAdd(input) else { throw ExportError.setupFailed("cannot add video input") }
        writer.add(input)
        guard writer.startWriting() else { throw ExportError.setupFailed(writer.error?.localizedDescription ?? "startWriting") }
        writer.startSession(atSourceTime: .zero)
        for f in 0..<frames {
            try Task.checkCancellation()
            while !input.isReadyForMoreMediaData { try await Task.sleep(nanoseconds: 4_000_000) }
            guard let pool = adaptor.pixelBufferPool else { throw ExportError.setupFailed("no pixel buffer pool") }
            var pb: CVPixelBuffer?
            CVPixelBufferPoolCreatePixelBuffer(nil, pool, &pb)
            guard let buffer = pb else { throw ExportError.setupFailed("pixel buffer") }
            let t = Double(f) / Double(fps)
            guard let tex = renderer.renderOffscreen(project: p, time: t, width: width, height: height),
                  let bytes = Renderer.readBytes(from: tex) else { throw ExportError.renderFailed }
            CVPixelBufferLockBaseAddress(buffer, [])
            if let dst = CVPixelBufferGetBaseAddress(buffer) {
                let bpr = CVPixelBufferGetBytesPerRow(buffer)
                bytes.withUnsafeBytes { raw in
                    guard let src = raw.baseAddress else { return }
                    for y in 0..<height {
                        memcpy(dst + y * bpr, src + y * width * 4, width * 4)
                    }
                }
            }
            CVPixelBufferUnlockBaseAddress(buffer, [])
            guard adaptor.append(buffer, withPresentationTime: CMTime(value: CMTimeValue(f), timescale: CMTimeScale(fps))) else {
                throw ExportError.setupFailed(writer.error?.localizedDescription ?? "append frame \(f)")
            }
            progress(Double(f + 1) / Double(frames))
        }
        input.markAsFinished()
        await withCheckedContinuation { (cont: CheckedContinuation<Void, Never>) in
            writer.finishWriting { cont.resume() }
        }
        guard writer.status == .completed else { throw ExportError.setupFailed(writer.error?.localizedDescription ?? "finishWriting") }

        if options.includeAudio, !proRes, let audio = project.audio {
            let audioURL = ProjectStore.audioDirectory.appendingPathComponent(audio.fileName)
            if FileManager.default.fileExists(atPath: audioURL.path) {
                let muxed = dir.appendingPathComponent("Animuse-\(stamp)-audio.mp4")
                try? FileManager.default.removeItem(at: muxed)
                do {
                    try await Self.mux(video: url, audio: audioURL, duration: project.duration, to: muxed)
                    return Output(url: muxed, frameCount: frames)
                } catch {
                    return Output(url: url, frameCount: frames)
                }
            }
        }
        return Output(url: url, frameCount: frames)
    }

    /// BGRA (premultiplied) bytes -> PNG with straight alpha.
    static func pngData(from bytes: [UInt8], width: Int, height: Int) -> Data? {
        let info: CGBitmapInfo = [.byteOrder32Little, CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedFirst.rawValue)]
        guard let provider = CGDataProvider(data: Data(bytes) as CFData),
              let cg = CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: width * 4,
                               space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: info, provider: provider,
                               decode: nil, shouldInterpolate: true, intent: .defaultIntent) else { return nil }
        return pngData(cg)
    }

    static func mux(video: URL, audio: URL, duration: Double, to output: URL) async throws {
        let composition = AVMutableComposition()
        let vAsset = AVURLAsset(url: video)
        let aAsset = AVURLAsset(url: audio)
        let vTracks = try await vAsset.loadTracks(withMediaType: .video)
        guard let vTrack = vTracks.first else { throw ExportError.setupFailed("no video track") }
        let vDuration = try await vAsset.load(.duration)
        guard let cv = composition.addMutableTrack(withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid) else { throw ExportError.setupFailed("composition video") }
        try cv.insertTimeRange(CMTimeRange(start: CMTime.zero, duration: vDuration), of: vTrack, at: .zero)
        let aTracks = try await aAsset.loadTracks(withMediaType: .audio)
        if let aTrack = aTracks.first {
            let aDuration = try await aAsset.load(.duration)
            if let ca = composition.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid) {
                let d = min(aDuration.seconds, duration)
                try ca.insertTimeRange(CMTimeRange(start: CMTime.zero, duration: CMTime(seconds: d, preferredTimescale: 600)), of: aTrack, at: .zero)
            }
        }
        guard let exporter = AVAssetExportSession(asset: composition, presetName: AVAssetExportPresetHighestQuality) else {
            throw ExportError.setupFailed("export session")
        }
        exporter.outputURL = output
        exporter.outputFileType = .mp4
        exporter.shouldOptimizeForNetworkUse = true
        await withCheckedContinuation { (cont: CheckedContinuation<Void, Never>) in
            exporter.exportAsynchronously { cont.resume() }
        }
        guard exporter.status == .completed else { throw ExportError.setupFailed(exporter.error?.localizedDescription ?? "mux") }
    }

    static func saveVideoToPhotos(_ url: URL) async throws {
        let status = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
        guard status == .authorized || status == .limited else { throw ExportError.photosDenied }
        try await PHPhotoLibrary.shared().performChanges {
            _ = PHAssetChangeRequest.creationRequestForAssetFromVideo(atFileURL: url)
        }
    }
}
