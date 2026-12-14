import Foundation
import Speech
import Vision
import UIKit

/// Phoneme-level lip sync: Apple Speech gives word timestamps, the text is transliterated to pinyin and
/// each syllable becomes one of the four mouth shapes.
enum PhonemeLipSync {
    static func locale(for language: String) -> Locale {
        switch language {
        case "en": return Locale(identifier: "en-US")
        case "ja": return Locale(identifier: "ja-JP")
        case "ko": return Locale(identifier: "ko-KR")
        case "es": return Locale(identifier: "es-ES")
        default: return Locale(identifier: "zh-CN")
        }
    }

    static func available(locale: Locale = Locale(identifier: "zh-CN")) -> Bool {
        SFSpeechRecognizer(locale: locale)?.isAvailable ?? false
    }

    static func requestAuthorization() async -> Bool {
        switch SFSpeechRecognizer.authorizationStatus() {
        case .authorized: return true
        case .notDetermined:
            return await withCheckedContinuation { continuation in
                SFSpeechRecognizer.requestAuthorization { status in
                    continuation.resume(returning: status == .authorized)
                }
            }
        default: return false
        }
    }

    static func toPinyin(_ text: String) -> String {
        var s = text.applyingTransform(.toLatin, reverse: false) ?? text
        s = s.applyingTransform(.stripCombiningMarks, reverse: false) ?? s
        return s.lowercased()
    }

    static func transcribe(url: URL, locale: Locale = Locale(identifier: "zh-CN")) async throws -> [Visemes.Word] {
        try Task.checkCancellation()
        guard let recognizer = SFSpeechRecognizer(locale: locale), recognizer.isAvailable else {
            throw LipSyncError.speechUnavailable
        }
        guard await requestAuthorization() else { throw LipSyncError.speechDenied }
        try Task.checkCancellation()
        let request = SFSpeechURLRecognitionRequest(url: url)
        request.shouldReportPartialResults = false
        request.requiresOnDeviceRecognition = recognizer.supportsOnDeviceRecognition
        let operation = VoiceOperation<SFSpeechRecognitionResult>()
        let result = try await operation.run(timeout: 90, timeoutError: LipSyncError.recognitionTimedOut) { resolve in
            let task = recognizer.recognitionTask(with: request) { result, error in
                if let result, result.isFinal { resolve(.success(result)) }
                else if let error { resolve(.failure(error)) }
            }
            return { task.cancel() }
        }
        try Task.checkCancellation()
        let lang = ["zh": "zh", "ja": "ja", "ko": "ko", "es": "es"][String(locale.identifier.prefix(2))] ?? "en"
        let words = result.bestTranscription.segments.compactMap { seg -> Visemes.Word? in
            guard seg.timestamp.isFinite, seg.timestamp >= 0, seg.duration.isFinite,
                  !seg.substring.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
            let text: String
            switch lang {
            case "zh": text = toPinyin(seg.substring)
            case "ja": text = Visemes.toRomaji(seg.substring)
            case "ko": text = Visemes.romanizeHangul(seg.substring)
            default: text = seg.substring.lowercased()
            }
            return Visemes.Word(text: text, start: seg.timestamp, duration: max(0.08, seg.duration), language: lang)
        }
        guard !words.isEmpty else { throw LipSyncError.noAudio }
        return words
    }
}

/// Single-image auto-rig masks: alpha channel for cut-out art; Vision foreground instances for any
/// subject (people, cats, robots, objects – iOS 17+); person segmentation as the older fallback.
enum MaskProvider {
    /// One mask per subject: Vision foreground instances (iOS 17+), else connected components of the alpha.
    static func instanceMasks(_ image: CGImage) -> [ImageMask] {
        if let list = foregroundInstanceMasks(image) { return list }
        let (rgba, width, height) = rgbaBytes(image, maxSide: 128)
        guard !rgba.isEmpty else { return [] }
        let alpha = ImageMask.fromRGBA(rgba, width: width, height: height)
        let comps = MaskAnalyzer.components(alpha)
        return comps.isEmpty ? [alpha] : comps
    }

    static func foregroundInstanceMasks(_ image: CGImage) -> [ImageMask]? {
        guard #available(iOS 17.0, *) else { return nil }
        let request = VNGenerateForegroundInstanceMaskRequest()
        let handler = VNImageRequestHandler(cgImage: image, options: [:])
        do {
            try handler.perform([request])
            guard let observation = request.results?.first, observation.allInstances.count > 1 else { return nil }
            var out: [ImageMask] = []
            for inst in observation.allInstances {
                // Vision found several actors. A partial result is not a
                // single-actor photo; fail closed rather than silently drop one.
                guard let buffer = try? observation.generateScaledMaskForImage(forInstances:[inst],from:handler),
                      let m = maskFrom(buffer) else { return [] }
                out.append(m)
            }
            return out
        } catch {
            return nil
        }
    }

    /// Crop the image to the mask's bounding box and keep only that instance's pixels.
    static func croppedInstance(_ image: CGImage, mask: ImageMask) -> (CGImage, CGRect)? {
        var minX = mask.width, minY = mask.height, maxX = -1, maxY = -1
        for y in 0..<mask.height { for x in 0..<mask.width where mask[x, y] {
            minX = min(minX, x); maxX = max(maxX, x); minY = min(minY, y); maxY = max(maxY, y)
        } }
        guard maxX >= minX, maxY >= minY else { return nil }
        let sx = CGFloat(image.width) / CGFloat(mask.width), sy = CGFloat(image.height) / CGFloat(mask.height)
        let rect = CGRect(x: CGFloat(minX) * sx, y: CGFloat(minY) * sy, width: CGFloat(maxX - minX + 1) * sx, height: CGFloat(maxY - minY + 1) * sy).integral
        guard let cropped = image.cropping(to: rect) else { return nil }
        let w = cropped.width, h = cropped.height
        var buf = VectorRasterizer.withRGBAContext(width: w, height: h) { ctx in
            ctx.draw(cropped, in: CGRect(x: 0, y: 0, width: w, height: h))
        }
        for y in 0..<h {
            let my = min(mask.height - 1, Int(Double(y) / sy) + minY)
            for x in 0..<w {
                let mx = min(mask.width - 1, Int(Double(x) / sx) + minX)
                if !mask[mx, my] { let i = (y * w + x) * 4; buf[i] = 0; buf[i + 1] = 0; buf[i + 2] = 0; buf[i + 3] = 0 }
            }
        }
        // Data(buf) copies the bytes, so the image owns its pixels.
        guard let provider = CGDataProvider(data: Data(buf) as CFData) else { return nil }
        let masked = CGImage(width: w, height: h, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: w * 4,
                             space: CGColorSpaceCreateDeviceRGB(),
                             bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                             provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
        guard let cg = masked else { return nil }
        return (cg, rect)
    }

    static func instances(_ image: CGImage, masks: [ImageMask], for layer: Layer) -> MaskAnalyzer.Instances {
        let width = Double(image.width), height = Double(image.height)
        let scale = min(layer.bounds.width / width, layer.bounds.height / height)
        let ox = layer.bounds.center.x - width * scale / 2
        let oy = layer.bounds.center.y - height * scale / 2
        return MaskAnalyzer.Instances(masks:masks) { mask in
            guard let (cg, crop) = croppedInstance(image,mask:mask),
                  let png = Exporter.pngData(cg) else { return nil }
            let bounds = Rect(minX:ox + crop.minX * scale, minY:oy + (height-crop.maxY) * scale,
                              maxX:ox + crop.maxX * scale, maxY:oy + (height-crop.minY) * scale)
            return (png,bounds)
        }
    }

    static func install() {
        // Install both adapters at launch. A chat-only session need not visit
        // the layer inspector before its first two-character request.
        ActionApplier.installInstanceRig { layer, project in
            guard layer.kind == .image, let aid = layer.assetID,
                  let asset = project.assets.first(where: { $0.id == aid }),
                  let image = VectorRasterizer.image(fromBase64: asset.pngBase64) else { return nil }
            return instances(image,masks:instanceMasks(image),for:layer)
        }
        ActionApplier.maskProvider = { layer, project in
            guard layer.kind == .image, let aid = layer.assetID, let asset = project.assets.first(where: { $0.id == aid }),
                  let image = VectorRasterizer.image(fromBase64: asset.pngBase64) else { return nil }
            let (rgba, width, height) = rgbaBytes(image, maxSide: 128)
            guard !rgba.isEmpty else { return nil }
            if hasTransparency(rgba) { return ImageMask.fromRGBA(rgba, width: width, height: height) }
            if let fg = foregroundMask(image) { return fg }
            if let person = personMask(image) { return person }
            return ImageMask.fromRGBA(rgba, width: width, height: height)
        }
    }

    private static func rgbaBytes(_ image: CGImage, maxSide: Int) -> ([UInt8], Int, Int) {
        let scale = min(1.0, Double(maxSide) / Double(max(image.width, image.height)))
        let w = max(1, Int(Double(image.width) * scale)), h = max(1, Int(Double(image.height) * scale))
        let bytes = VectorRasterizer.withRGBAContext(width: w, height: h) { ctx in
            ctx.interpolationQuality = .medium
            ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        }
        return (bytes, w, h)
    }

    static func hasTransparency(_ rgba: [UInt8]) -> Bool {
        var transparent = 0
        var i = 3
        while i < rgba.count { if rgba[i] < 250 { transparent += 1 }; i += 4 * 7 }
        return transparent > rgba.count / 4 / 40
    }

    /// Vision foreground instance mask (iOS 17+) – lifts the main subject whatever it is.
    static func foregroundMask(_ image: CGImage) -> ImageMask? {
        guard #available(iOS 17.0, *) else { return nil }
        let request = VNGenerateForegroundInstanceMaskRequest()
        let handler = VNImageRequestHandler(cgImage: image, options: [:])
        do {
            try handler.perform([request])
            guard let observation = request.results?.first else { return nil }
            let buffer = try observation.generateScaledMaskForImage(forInstances: observation.allInstances, from: handler)
            return maskFrom(buffer)
        } catch {
            return nil
        }
    }

    static func maskFrom(_ buffer: CVPixelBuffer) -> ImageMask? {
        CVPixelBufferLockBaseAddress(buffer, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(buffer, .readOnly) }
        guard let base = CVPixelBufferGetBaseAddress(buffer) else { return nil }
        let w = CVPixelBufferGetWidth(buffer), h = CVPixelBufferGetHeight(buffer)
        guard w > 0, h > 0 else { return nil }
        let bpr = CVPixelBufferGetBytesPerRow(buffer)
        var alpha = [UInt8](repeating: 0, count: w * h)
        for y in 0..<h {
            let row = base + y * bpr
            for x in 0..<w { alpha[y * w + x] = row.load(fromByteOffset: x, as: UInt8.self) }
        }
        return ImageMask(width: w, height: h, alpha: alpha)
    }

    /// Vision person segmentation (iOS 15+) rendered into an ImageMask.
    static func personMask(_ image: CGImage) -> ImageMask? {
        let request = VNGeneratePersonSegmentationRequest()
        request.qualityLevel = .accurate
        request.outputPixelFormat = kCVPixelFormatType_OneComponent8
        let handler = VNImageRequestHandler(cgImage: image, options: [:])
        do {
            try handler.perform([request])
            guard let observation = request.results?.first else { return nil }
            return maskFrom(observation.pixelBuffer)
        } catch {
            return nil
        }
    }
}
