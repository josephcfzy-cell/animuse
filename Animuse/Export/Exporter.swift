import Foundation
import AVFoundation
import ImageIO
import UIKit
import Photos
import UniformTypeIdentifiers

enum ExportFormat: String, CaseIterable, Identifiable {
    case mp4, proRes, gif, apng, webp, html, pngSequence, exrSequence, psd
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
        case .exrSequence: return "EXR 序列"
        case .psd: return "PSD 分层"
        }
    }
    var detail: String {
        switch self {
        case .mp4: return "H.264，可带原音频，可直接分享"
        case .proRes: return ".mov · Alpha · 可选 48 kHz 双声道 PCM，给剪辑软件用"
        case .gif: return "动图，256 色 + 透明，社交平台通用（默认 50% 尺寸、15 fps）"
        case .apng: return "无损动图，保留半透明，文件大小随画面而变"
        case .webp: return "内置无损 WebP，保留半透明；复杂画面可能较大"
        case .html: return "单个 HTML 文件：矢量画面、动作数据、字幕和声音都在里面，任何浏览器能开，能用文本编辑器改"
        case .pngSequence: return "8 / 16 位 PNG，直通 Alpha，可选 sRGB、Display P3 或不嵌入配置，ZIP 打包"
        case .exrSequence: return "OpenEXR 扫描线序列，预乘 Alpha，ZIP 打包，不含音轨"
        case .psd: return "当前姿势或工程帧，可导出逐帧分层 PSD 序列（ZIP）"
        }
    }
    var isSequence: Bool { self == .pngSequence || self == .exrSequence }
    /// Frame-based formats render every frame offscreen (no audio track).
    var isAnimated: Bool { self == .gif || self == .apng || self == .webp }
}

/// Name the primaries independently from PNG's transfer function. For PNG,
/// the first two cases correspond to tagged sRGB and Display P3 respectively.
enum SequenceColor: String, CaseIterable, Hashable, Sendable {
    case linearSRGB, linearP3, linearRec2020, linearACEScg, gammaSRGB, untagged

    var title: String {
        switch self {
        case .linearSRGB: return "线性 Rec.709（sRGB 原色）"
        case .linearP3: return "线性 P3-D65"
        case .linearRec2020: return "线性 Rec.2020"
        case .linearACEScg: return "ACEScg（AP1 / D60）"
        case .gammaSRGB: return "sRGB（非线性）"
        case .untagged: return "不嵌入色彩配置"
        }
    }
    var pngTitle: String {
        switch self {
        case .linearSRGB: return "sRGB"
        case .linearP3: return "Display P3"
        default: return title
        }
    }
    static let pngChoices: [SequenceColor] = [.linearSRGB, .linearP3, .untagged]
    static let exrChoices: [SequenceColor] = [.linearSRGB, .linearP3, .linearRec2020, .linearACEScg, .gammaSRGB]
}

/// Header codes and block heights are defined by OpenEXR's scanline format.
/// ZIP here means *internal* deflate, distinct from the delivery archive.
enum EXRCompression: String, CaseIterable, Hashable, Sendable {
    case zip, zips, none, piz, pxr24, b44
    var code: UInt8 {
        switch self {
        case .none: return 0
        case .zips: return 2
        case .zip: return 3
        case .piz: return 4
        case .pxr24: return 5
        case .b44: return 6
        }
    }
    var rows: Int {
        switch self {
        case .none, .zips: return 1
        case .zip, .pxr24: return 16
        case .piz, .b44: return 32
        }
    }
    func label(float32: Bool) -> String {
        switch self {
        case .none: return "不压缩"
        case .zips: return "ZIPS · 逐行无损"
        case .zip: return "ZIP · 无损"
        case .piz: return "PIZ · 小波无损"
        case .pxr24: return float32 ? "PXR24 · 有损，24 位" : "PXR24 · HALF 无损"
        case .b44: return float32 ? "B44 · FLOAT 原样存储" : "B44 · 有损，4×4 分块"
        }
    }
}

struct ExportOptions: Hashable {
    var format: ExportFormat = .mp4
    var scale: Double = 1.0
    var fps: Int = 30
    /// The project-rate choice follows its exact rational clock; other choices
    /// are explicit resampling rates. GIF cannot describe a 59.94 Hz clock.
    func clock(for project: Project) -> FrameClock {
        let output = format == .gif ? min(50,fps) : fps
        return output == project.fps ? project.frameClock : FrameClock(nominal:output)
    }
    func frameCount(in project: Project) -> Int {
        clock(for:project).count(seconds:project.duration) ?? 1
    }
    var includeAudio = true
    /// Keep existing ProRes calls silent unless the user explicitly opts in.
    /// Don't couple this to the default-on MP4 and HTML setting.
    var includeProResAudio = false
    var htmlEverySourceFrame = false
    var highQualityMP4 = false
    /// Queue edits use a whole final frame, even for a fractional input duration.
    var completeLastFrame = false
    var psd16 = false
    var psdTime: Double = 0
    /// nil preserves the original unquantized, non-Metal current-pose export.
    /// A one-frame sequence still writes an archive, not a standalone PSD.
    var psdFrames: Range<Int>?
    var psdArchive = false
    var psdScope: String {
        guard let r = psdFrames, !r.isEmpty else { return "当前姿势" }
        return psdArchive ? "第 \(r.lowerBound)–\(r.upperBound-1) 帧 · \(r.count) 张 · ZIP" : "第 \(r.lowerBound) 帧 · PSD"
    }
    var layerCompLabel: String?
    var splitLayerComps = false
    var sequenceColor: SequenceColor = .linearSRGB
    var exrFloat32 = false
    var png16 = false
    /// EXR backplate requests contain no pathname on the AI wire. Only the
    /// local document picker can attach the concrete URL before snapshotting.
    var requiresEXRBackplate = false
    var exrBackplateURL: URL?
    mutating func clearBackplate() {
        requiresEXRBackplate = false
        exrBackplateURL = nil
    }
    var exrCompression: EXRCompression = .zip
    // Compatibility for older callers toggling only ZIP/off.
    var exrZIP: Bool {
        get { exrCompression == .zip }
        set { exrCompression = newValue ? .zip : .none }
    }
    var uncompressedEXR: Bool { exrCompression == .none || (exrCompression == .b44 && exrFloat32) }
    var sequenceTransparent = true
    var sequenceFrames: Range<Int>?
    var singlePNG = false

    /// Shared by local and model-planned exports. Never resolve a filename,
    /// URL or preset supplied by a model. An unknown color is not an MP4.
    static func sequenceRecipe(format: String, color: String = "", split: Bool = false,
                               fps: Int, scale: Double = 1) throws -> ExportOptions {
        var options = ExportOptions()
        switch format.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
        case "png", "pngsequence": options.format = .pngSequence
        case "exr", "openexr", "exrsequence": options.format = .exrSequence
        default: throw ExportError.unsupportedFormat("请指定 PNG 或 EXR 序列。")
        }
        switch color.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
        case "", "srgb", "rec709": options.sequenceColor = .linearSRGB
        case "p3", "displayp3": options.sequenceColor = .linearP3
        case "untagged": options.sequenceColor = .untagged
        case "acescg": options.sequenceColor = .linearACEScg
        case "rec2020": options.sequenceColor = .linearRec2020
        case "gamma": options.sequenceColor = .gammaSRGB
        default: throw ExportError.unsupportedFormat("未识别序列色彩空间。")
        }
        options.splitLayerComps = split
        options.includeAudio = false
        options.fps = fps
        options.scale = scale
        try options.validateSequence()
        return options
    }

    func validateSequence(readyToRender: Bool = false) throws {
        if requiresEXRBackplate {
            guard format == .exrSequence, sequenceColor != .gammaSRGB, sequenceTransparent else {
                throw ExportError.setupFailed("浮点底片须选线性 EXR 并去掉工程画布底色。")
            }
            if let url = exrBackplateURL {
                guard url.isFileURL, url.pathExtension.lowercased() == "exr" else {
                    throw ExportError.setupFailed("请通过文件选择器选取本地 EXR 底片。")
                }
            } else if readyToRender {
                throw ExportError.setupFailed("请先选择浮点 EXR 底片。")
            }
        } else if exrBackplateURL != nil {
            throw ExportError.setupFailed("未启用浮点底片，请重新选择。")
        }
        guard format.isSequence, FrameClock.editingRates.contains(fps), [0.5, 0.75, 1.0].contains(scale) else {
            throw ExportError.setupFailed("图像序列的格式、帧率或缩放无效。")
        }
        if singlePNG, format != .pngSequence || splitLayerComps || sequenceFrames?.count != 1 {
            throw ExportError.setupFailed("单帧 PNG 需要恰好一帧，不能和全部图层组合同时导出。")
        }
        let choices = format == .exrSequence ? SequenceColor.exrChoices : SequenceColor.pngChoices
        guard choices.contains(sequenceColor) else { throw ExportError.unsupportedFormat("此格式不支持所选色彩配置。") }
        guard !splitLayerComps || layerCompLabel == nil else {
            throw ExportError.setupFailed("不能同时指定单独组合与全部组合。")
        }
    }


    /// A user-provided comp label must never become an absolute path or a
    /// path component separator. Leave room for the unique ID and extension.
    func outputStem(_ base: String = "Animuse") -> String {
        guard let name = layerCompLabel else { return base }
        return base + "-" + LayerCompArchive.safeLabel(name)
    }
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

    static func frameCount(duration: Double, fps: Int) -> Int {
        max(1, Int(exactly: ceil(duration * Double(fps) - 1e-6)) ?? 1)
    }

    private static func outputURL(_ ext: String, stem: String = "Animuse", directory: URL? = nil) -> URL {
        let id = "\(Int(Date().timeIntervalSince1970))-\(UUID().uuidString.prefix(8))"
        return (directory ?? ProjectStore.exportsDirectory).appendingPathComponent("\(stem)-\(id).\(ext)")
    }

    /// Validate before the floating-point to integer conversions and buffer allocations.
    static func dimensions(project: Project, options: ExportOptions) throws -> (Int, Int) {
        let w = project.canvasWidth * options.scale, h = project.canvasHeight * options.scale
        guard w > 0, h > 0, w <= 16384, h <= 16384, w * h <= 67_108_864,
              project.duration.isFinite, project.duration > 0,
              FrameClock.editingRates.contains(options.fps), project.duration * Double(options.fps) < Double(Int32.max) else {
            throw ExportError.setupFailed("画布尺寸、时长或帧率超出支持范围")
        }
        let video = options.format == .mp4 || options.format == .proRes
        let width = video ? max(16,Int(w) & ~1) : max(1,Int(w))
        let height = video ? max(16,Int(h) & ~1) : max(1,Int(h))
        if options.format != .psd && options.format != .html {
            try FilmExposure.checkRenderSurface(in:project,width:width,height:height)
        }
        return (width,height)
    }

    /// Layered PSD of the current pose (no Metal needed – vector/text/images are rasterised with CoreGraphics).
    func exportPSD(project: Project, depth: Int = 8, time: Double = 0, progress: @escaping @Sendable (Double) -> Void) throws -> Output {
        try PSDSequence.requireIndependentPlates(project)
        try PSDSequence.requireLegacyPointColors(project)
        let url = Self.outputURL("psd")
        var layers: [PSDWriter.Layer] = []
        let renderables = project.sortedLayers
        let sampleTime = time.isFinite ? min(project.duration, max(0, time)) : 0
        let pose = Pose(project: project, time: sampleTime)
        func opacity(_ layer: Layer) -> UInt8 {
            let o = layer.visible ? (pose.layerOpacity[layer.id] ?? 1) : layer.anim.opacity.value(at: sampleTime)
            return UInt8(max(0, min(255, (o * 255).rounded())))
        }
        func visible(_ layer: Layer) -> Bool {
            PSDLayerVisibility.isVisible(layer, in: pose)
        }
        var stack: [Layer] = []
        var done = 0
        let total = max(1, renderables.filter { $0.isRenderable && $0.kind != .particle }.count)
        for layer in renderables {
            try Task.checkCancellation()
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
                layers.append(PSDWriter.Layer(name: layer.name, width: 0, height: 0, left: 0, top: 0, opacity: opacity(layer), visible: visible(layer), rgba: [], section: .folderOpen))
                stack.append(layer)
                continue
            }
            guard layer.isRenderable, layer.kind != .particle else { continue }
            defer { done += 1; progress(Double(done) / Double(total)) }
            var raster: VectorRasterizer.Raster?
            switch layer.kind {
            case .vector:
                if let art = layer.art { raster = VectorRasterizer.rasterize(art, effects: layer.effectSettings.sampled(at:sampleTime)) }
            case .text:
                if let spec = layer.text { raster = VectorRasterizer.rasterizeText(spec, bounds: layer.bounds, effects: layer.effectSettings.sampled(at:sampleTime)) }
            case .image:
                if let aid = layer.assetID, let asset = project.assets.first(where: { $0.id == aid }), let cg = VectorRasterizer.image(fromBase64: asset.pngBase64) {
                    raster = VectorRasterizer.rasterize(image: cg, effects: layer.effectSettings.sampled(at:sampleTime), maxSide: max(layer.bounds.width, layer.bounds.height), designSize:Vec2(layer.bounds.width,layer.bounds.height))
                }
            default: break
            }
            guard let r = raster else { continue }
            // A raster may have a 2x backing scale. PSD positions and dimensions
            // are in canvas pixels, not raw backing pixels. Apply the sampled pose.
            var matrix = pose.layerTransform[layer.id] ?? .identity
            if layer.boundBoneIDs.count == 1, let bone = layer.boundBoneIDs.first {
                matrix = matrix * pose.skinMatrix(forBone: bone)
            }
            let size = Vec2(r.size.x + r.pad * 2, r.size.y + r.pad * 2)
            let local = Rect(center: layer.bounds.center, size: size)
            let corners = [Vec2(local.minX, local.minY), Vec2(local.maxX, local.minY),
                           Vec2(local.maxX, local.maxY), Vec2(local.minX, local.maxY)]
            let box = Rect.bounding(points: corners.map { matrix.apply($0) })
            let x = floor(box.minX), y = floor(box.minY)
            let w = ceil(box.maxX) - x, h = ceil(box.maxY) - y
            guard abs(x) < 1_000_000_000, abs(y) < 1_000_000_000,
                  w >= 0, h >= 0, w <= 16_384, h <= 16_384, w * h <= 67_108_864 else {
                throw ExportError.setupFailed("图层尺寸超出 PSD 导出范围：\(layer.name)")
            }
            let width = max(1, Int(w)), height = max(1, Int(h))
            var rgba = VectorRasterizer.withRGBAContext(width: width, height: height) { ctx in
                ctx.interpolationQuality = .high
                ctx.translateBy(x: 0, y: CGFloat(height))
                ctx.scaleBy(x: 1, y: -1)
                ctx.translateBy(x: -x, y: -y)
                ctx.concatenate(CGAffineTransform(a: matrix.a, b: matrix.b, c: matrix.c,
                                                  d: matrix.d, tx: matrix.tx, ty: matrix.ty))
                ctx.translateBy(x: local.minX, y: local.maxY)
                ctx.scaleBy(x: 1, y: -1)
                ctx.draw(r.image, in: CGRect(x: 0, y: 0, width: size.x, height: size.y))
            }
            PSDWriter.unpremultiply(&rgba)
            layers.append(PSDWriter.Layer(name: layer.name, width: width, height: height, left: Int(x), top: Int(y),
                                          opacity: opacity(layer), visible: visible(layer), rgba: rgba))
        }
        while stack.last != nil {
            layers.append(PSDWriter.Layer(name: "", width: 0, height: 0, left: 0, top: 0, rgba: [], section: .sectionEnd))
            stack.removeLast()
        }
        try Task.checkCancellation()
        let data = PSDWriter.write(layers: layers, canvas: (Int(project.canvasWidth), Int(project.canvasHeight)), depth: depth)
        try Task.checkCancellation()
        try data.write(to: url, options: .atomic)
        if Task.isCancelled { try? FileManager.default.removeItem(at: url); throw ExportError.cancelled }
        progress(1)
        return Output(url: url, frameCount: layers.filter { $0.section == nil }.count)
    }

    static func rgbaBytes(_ image: CGImage, width: Int, height: Int) -> [UInt8] {
        guard width > 0, height > 0 else { return [] }
        return VectorRasterizer.withRGBAContext(width: width, height: height) { ctx in
            ctx.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        }
    }

    /// Frame-by-frame encoding keeps peak raw pixel storage independent of clip duration.
    func exportAnimated(project: Project, options: ExportOptions, progress: @escaping @Sendable (Double) -> Void) throws -> Output {
        guard let renderer else { throw ExportError.noRenderer }
        let (width, height) = try Self.dimensions(project: project, options: options)
        let fps = options.format == .gif ? min(options.fps, 50) : options.fps
        let clock = options.clock(for:project), frames = options.frameCount(in:project)
        guard let format = AnimatedFileWriter.Format(rawValue: options.format.rawValue) else {
            throw ExportError.unsupportedFormat("请选择动图格式")
        }
        let ext = format == .apng ? "png" : format.rawValue
        let url = Self.outputURL(ext, stem: options.outputStem())
        var animatedProject = project
        if animatedProject.camera.exposure?.active == true { animatedProject.fps = fps }
        renderer.prepare(project: animatedProject, streamingShotAssets: true)
        try AnimatedFileWriter.write(to:url, format:format, width:width, height:height, frames:frames,
                                     numerator:clock.numerator, denominator:clock.denominator, render: { i in
            guard var px = renderer.renderPixels(project: animatedProject, time: clock.seconds(i),
                                                  width: width, height: height),
                  px.count == width * height * 4 else { throw ExportError.renderFailed }
            PSDWriter.unpremultiply(&px)
            return px
        }, progress:progress)
        return Output(url: url, frameCount: frames)
    }

    /// PNG through ImageIO (faster than UIImage.pngData and thread-safe).
    static func pngData(_ image: CGImage) -> Data? {
        let out = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(out as CFMutableData, UTType.png.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(dest, image, nil)
        return CGImageDestinationFinalize(dest) ? out as Data : nil
    }

    func export(project: Project, options: ExportOptions, workingDirectory: URL? = nil,
                videoSpan: Range<Int>? = nil,
                progress: @escaping @Sendable (Double) -> Void) async throws -> Output {
        try Task.checkCancellation()
        if options.requiresEXRBackplate || options.exrBackplateURL != nil {
            let matte = try CompositeMaskGraph.plan(project)
            guard !matte.usesProjectedMattes else {
                throw ExportError.setupFailed("多平面组合成蒙版暂不支持浮点 HDR 底片合成。")
            }
        }
        if let span = videoSpan {
            guard options.format == .mp4, !options.includeAudio, options.completeLastFrame,
                  !span.isEmpty, span.lowerBound >= 0,
                  span.upperBound <= options.frameCount(in:project) else {
                throw BatchRenderProblem.invalidSource
            }
        }
        if options.format.isAnimated {
            // The caller already runs the export off-main. Do not detach again:
            // a second unstructured task would ignore the user's cancellation.
            return try exportAnimated(project: project, options: options, progress: progress)
        }
        if options.format == .psd {
            var fullSize = options
            fullSize.scale = 1
            let (w,h) = try Self.dimensions(project: project, options: fullSize)
            if let range = options.psdFrames {
                guard let renderer else { throw ExportError.noRenderer }
                guard !options.splitLayerComps, options.fps == project.fps else {
                    throw ExportError.setupFailed("分层 PSD 仅支持工程原帧率与当前图层状态。")
                }
                let url = Self.outputURL(options.psdArchive ? "zip" : "psd", stem:"Animuse-PSD", directory:workingDirectory)
                let count = try PSDSequence.write(project:project,range:range,archive:options.psdArchive,
                    depth:options.psd16 ? 16 : 8,to:url,prepare:{ pass in
                        renderer.prepare(project:pass,streamingShotAssets:true)
                    },render:{ pass,time,layer in
                        try autoreleasepool {
                            guard let bytes = renderer.readPSDPlate(project:pass,time:time,width:w,height:h,layer:layer)
                            else { throw ExportError.renderFailed }
                            return bytes
                        }
                    },progress:progress)
                return Output(url:url,frameCount:count)
            }
            guard !options.psdArchive else { throw PSDSequence.Problem.range }
            return try exportPSD(project: project, depth: options.psd16 ? 16 : 8, time: options.psdTime, progress: progress)
        }
        guard let renderer else { throw ExportError.noRenderer }
        let (width, height) = try Self.dimensions(project: project, options: options)
        let fps = options.fps
        let clock = options.clock(for:project)
        let frames = videoSpan?.count ?? options.frameCount(in:project)
        var p = project
        p.fps = fps
        let proRes = options.format == .proRes
        if options.format.isSequence {
            let stem = options.singlePNG ? "Animuse-still" : options.format == .exrSequence ? "Animuse-EXR" : "Animuse-frames"
            let url = Self.outputURL(options.singlePNG ? "png" : "zip", stem: options.outputStem(stem), directory: workingDirectory)
            let count = try SequenceArchive.write(project: p, options: options, width: width, height: height,
                                                  frames: frames, to: url, prepare: { pass in
                renderer.prepare(project: pass, streamingShotAssets: true)
            }, render: { pass, time in
                try autoreleasepool {
                    guard let bytes = renderer.renderBGRA(project: pass, time: time, width: width, height: height) else {
                        throw ExportError.renderFailed
                    }
                    return bytes
                }
            }, progress: progress)
            return Output(url: url, frameCount: count)
        }
        if proRes {
            p.transparentBackground = true
            if options.layerCompLabel != nil { p.backgroundGradient = nil }
        }
        renderer.prepare(project: p, streamingShotAssets: true)

        guard options.format == .mp4 || proRes else { throw ExportError.unsupportedFormat("请选择视频格式") }
        var audioScratch: URL?
        defer { if let audioScratch { try? FileManager.default.removeItem(at:audioScratch) } }
        var sound: (url: URL, plan: ProResSoundtrack)?
        if proRes, options.includeProResAudio {
            let track = try ProResSoundtrack.source(in:project)
            guard let source = ProjectStore.audioURL(fileName:track.fileName) else { throw ProResSoundtrack.Problem.missing }
            let plan = try ProResSoundtrack(clock:clock,frames:frames,duration:project.duration)
            let directory = FileManager.default.temporaryDirectory.appendingPathComponent("Animuse-ProResSound-"+UUID().uuidString)
            try FileManager.default.createDirectory(at:directory,withIntermediateDirectories:false)
            audioScratch = directory
            let staged = try ProResAudioMovie.stage(source:source,plan:plan,in:directory)
            sound = (staged,plan)
        }
        let audioURL: URL?
        if options.includeAudio, !proRes, let audio = project.audio {
            guard let source = ProjectStore.audioURL(fileName: audio.fileName) else { throw ExportError.noAudioFile }
            audioURL = source
        } else { audioURL = nil }
        let url = Self.outputURL(proRes ? "mov" : "mp4", stem: options.outputStem(), directory: workingDirectory)
        var keepVideo = false
        defer { if !keepVideo { try? FileManager.default.removeItem(at: url) } }
        let writer = try AVAssetWriter(outputURL: url, fileType: proRes ? .mov : .mp4)
        defer { if writer.status == .writing { writer.cancelWriting() } }
        let pixelsPerSecond = Double(width * height) * clock.rate
        let bitRate = options.highQualityMP4
            ? max(5_000_000, min(48_000_000, pixelsPerSecond * 0.26))
            : max(3_000_000, pixelsPerSecond * 0.10)
        var settings: [String: Any] = [
            AVVideoCodecKey: proRes ? AVVideoCodecType.proRes4444 : AVVideoCodecType.h264,
            AVVideoWidthKey: width,
            AVVideoHeightKey: height,
        ]
        if !proRes {
            settings[AVVideoCompressionPropertiesKey] = [AVVideoAverageBitRateKey: bitRate]
            writer.shouldOptimizeForNetworkUse = true
        }
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: settings)
        input.expectsMediaDataInRealTime = false
        if proRes {
            // Preserve odd integer rates (e.g. 37 fps) as well as NTSC rates
            // before copying these compressed pictures into the voiced MOV.
            writer.movieTimeScale = CMTimeScale(clock.numerator)
            input.mediaTimeScale = CMTimeScale(clock.numerator)
        } else if clock.denominator != 1 {
            // AVFoundation otherwise often picks 600 ticks/sec, which cannot
            // represent every NTSC frame, notably 1001/24000.
            writer.movieTimeScale = 240_000
            input.mediaTimeScale = CMTimeScale(clock.numerator)
        }
        // The offscreen Metal texture is BGRA; both codecs receive that exact byte order.
        let attrs: [String: Any] = [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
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
            // Avoid submitting Metal commands from an unsigned build while
            // iOS has backgrounded the app. Resume the same frame in front.
            try await GenerationBackgroundLease.waitForForegroundGPU()
            let waitStart = ProcessInfo.processInfo.systemUptime
            while !input.isReadyForMoreMediaData {
                guard writer.status == .writing else {
                    throw ExportError.setupFailed(writer.error?.localizedDescription ?? "视频写入已停止")
                }
                guard ProcessInfo.processInfo.systemUptime - waitStart < 60 else {
                    throw ExportError.setupFailed("等待编码器超时，请尝试缩小尺寸后重试")
                }
                try await Task.sleep(nanoseconds: 4_000_000)
            }
            guard let pool = adaptor.pixelBufferPool else { throw ExportError.setupFailed("no pixel buffer pool") }
            var pb: CVPixelBuffer?
            guard CVPixelBufferPoolCreatePixelBuffer(nil, pool, &pb) == kCVReturnSuccess,
                  let buffer = pb else { throw ExportError.setupFailed("pixel buffer") }
            // The writer starts at local frame zero, but all visual sampling
            // stays in the unchanged project at the global editorial time.
            let t = clock.seconds((videoSpan?.lowerBound ?? 0) + f)
            try autoreleasepool {
                guard let bytes = renderer.renderBGRA(project: p, time: t, width: width, height: height),
                      bytes.count == width * height * 4,
                      CVPixelBufferLockBaseAddress(buffer, []) == kCVReturnSuccess else { throw ExportError.renderFailed }
                defer { CVPixelBufferUnlockBaseAddress(buffer, []) }
                let bpr = CVPixelBufferGetBytesPerRow(buffer)
                guard let dst = CVPixelBufferGetBaseAddress(buffer), bpr >= width * 4 else { throw ExportError.renderFailed }
                try bytes.withUnsafeBytes { raw in
                    guard let src = raw.baseAddress else { throw ExportError.renderFailed }
                    for y in 0..<height {
                        memcpy(dst.advanced(by: y * bpr), src.advanced(by: y * width * 4), width * 4)
                    }
                }
            }
            try Task.checkCancellation()
            guard adaptor.append(buffer, withPresentationTime: CMTime(value: CMTimeValue(f * clock.denominator), timescale: CMTimeScale(clock.numerator))) else {
                throw ExportError.setupFailed(writer.error?.localizedDescription ?? "append frame \(f)")
            }
            progress((sound == nil ? 1 : 0.9)*Double(f + 1) / Double(frames))
        }
        // Frame-aligned projects (including AI short films) have an exact editorial out point.
        // Retain the encoder's existing behavior for arbitrary imported fractional durations.
        if proRes || options.completeLastFrame || clock.denominator != 1 || abs(project.duration * clock.rate - Double(frames)) < 1e-6 {
            writer.endSession(atSourceTime: CMTime(value: CMTimeValue(frames * clock.denominator), timescale: CMTimeScale(clock.numerator)))
        }
        input.markAsFinished()
        await withCheckedContinuation { (cont: CheckedContinuation<Void, Never>) in
            writer.finishWriting { cont.resume() }
        }
        guard writer.status == .completed else { throw ExportError.setupFailed(writer.error?.localizedDescription ?? "finishWriting") }

        try Task.checkCancellation()
        if let sound {
            let movie = Self.outputURL("mov",stem:options.outputStem("Animuse-ProRes"),directory:workingDirectory)
            try await ProResAudioMovie.mux(video:url,sound:sound.url,clock:clock,frames:frames,
                                         samples:sound.plan.count,to:movie) { progress(0.9 + 0.09 * $0) }
            progress(1)
            return Output(url:movie,frameCount:frames)
        }
        if let audioURL {
            let muxed = Self.outputURL("mp4", stem: options.outputStem("Animuse-audio"), directory: workingDirectory)
            var keepMuxed = false
            defer { if !keepMuxed { try? FileManager.default.removeItem(at: muxed) } }
            do {
                let end = options.completeLastFrame || clock.denominator != 1 ? clock.seconds(frames) : project.duration
                try await Self.mux(video: url, audio: audioURL, duration: end, to: muxed)
                try Task.checkCancellation()
                keepMuxed = true
                return Output(url: muxed, frameCount: frames)
            } catch {
                if Task.isCancelled { throw ExportError.cancelled }
                throw ExportError.setupFailed("合并音频失败，请检查音频或关闭带音频后重试。\(error.localizedDescription)")
            }
        }
        keepVideo = true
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
        let videoRange = try await vTrack.load(.timeRange)
        let vDuration = videoRange.duration
        guard let cv = composition.addMutableTrack(withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid) else { throw ExportError.setupFailed("composition video") }
        try cv.insertTimeRange(videoRange, of: vTrack, at: .zero)
        let aTracks = try await aAsset.loadTracks(withMediaType: .audio)
        guard let aTrack = aTracks.first,
              let ca = composition.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid) else {
            throw ExportError.setupFailed("找不到可用音轨")
        }
        let range = try await aTrack.load(.timeRange)
        let d = min(range.duration.seconds, duration, vDuration.seconds)
        guard d.isFinite, d > 0 else { throw ExportError.setupFailed("音轨时长无效") }
        let trimmed = CMTimeRange(start: range.start, duration: CMTime(seconds: d, preferredTimescale: 240_000))
        try ca.insertTimeRange(trimmed, of: aTrack, at: .zero)
        try Task.checkCancellation()
        // AVAssetExportSession's presets resample the sound to 44.1 kHz on iOS,
        // and a delivered film is audited against its 48 kHz mix. Copy the
        // finished picture untouched and encode the sound as 48 kHz AAC.
        let reader = try AVAssetReader(asset: composition)
        let pictureFormats = try await cv.load(.formatDescriptions)
        guard let pictureHint = pictureFormats.first else { throw ExportError.setupFailed("mux inputs") }
        let picture = AVAssetReaderTrackOutput(track: cv, outputSettings: nil)
        let sound = AVAssetReaderTrackOutput(track: ca, outputSettings: [
            AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: 48_000, AVNumberOfChannelsKey: 2,
            AVLinearPCMBitDepthKey: 16, AVLinearPCMIsFloatKey: false, AVLinearPCMIsBigEndianKey: false,
            AVLinearPCMIsNonInterleaved: false])
        guard reader.canAdd(picture), reader.canAdd(sound) else { throw ExportError.setupFailed("mux inputs") }
        reader.add(picture)
        reader.add(sound)
        let writer = try AVAssetWriter(outputURL: output, fileType: .mp4)
        // One grid for the picture rate and for 48 kHz sound.
        writer.movieTimeScale = 48_000
        writer.shouldOptimizeForNetworkUse = true
        let pictureInput = AVAssetWriterInput(mediaType: .video, outputSettings: nil, sourceFormatHint: pictureHint)
        let soundInput = AVAssetWriterInput(mediaType: .audio, outputSettings: [
            AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: 48_000, AVNumberOfChannelsKey: 2,
            AVEncoderBitRateKey: 192_000])
        guard writer.canAdd(pictureInput), writer.canAdd(soundInput) else { throw ExportError.setupFailed("mux outputs") }
        writer.add(pictureInput)
        writer.add(soundInput)
        guard reader.startReading(), writer.startWriting() else {
            throw ExportError.setupFailed(reader.error?.localizedDescription ?? writer.error?.localizedDescription ?? "mux start")
        }
        writer.startSession(atSourceTime: .zero)
        func copy(_ source: AVAssetReaderTrackOutput, _ input: AVAssetWriterInput) async throws {
            while true {
                try Task.checkCancellation()
                let waitStart = ProcessInfo.processInfo.systemUptime
                while !input.isReadyForMoreMediaData {
                    guard writer.status == .writing else {
                        throw ExportError.setupFailed(writer.error?.localizedDescription ?? "合成写入已停止")
                    }
                    guard ProcessInfo.processInfo.systemUptime - waitStart < 60 else {
                        throw ExportError.setupFailed("等待合成器超时，请重试")
                    }
                    try await Task.sleep(nanoseconds: 4_000_000)
                }
                guard let sample = source.copyNextSampleBuffer() else { break }
                guard input.append(sample) else {
                    throw ExportError.setupFailed(writer.error?.localizedDescription ?? "mux append")
                }
            }
            input.markAsFinished()
        }
        var failure: Error?
        await withTaskCancellationHandler {
            await withTaskGroup(of: Error?.self) { copies in
                copies.addTask {
                    do { try await copy(sound, soundInput); return nil }
                    catch { reader.cancelReading(); writer.cancelWriting(); return error }
                }
                copies.addTask {
                    do { try await copy(picture, pictureInput); return nil }
                    catch { reader.cancelReading(); writer.cancelWriting(); return error }
                }
                for await problem in copies where failure == nil { failure = problem }
            }
            if writer.status == .writing {
                await withCheckedContinuation { (done: CheckedContinuation<Void, Never>) in writer.finishWriting { done.resume() } }
            }
        } onCancel: {
            reader.cancelReading()
            writer.cancelWriting()
        }
        if let failure, !(failure is CancellationError) { throw failure }
        try Task.checkCancellation()
        guard reader.status == .completed, writer.status == .completed else {
            throw ExportError.setupFailed(reader.error?.localizedDescription ?? writer.error?.localizedDescription ?? "mux")
        }
    }

    static func saveVideoToPhotos(_ url: URL) async throws {
        let status = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
        guard status == .authorized || status == .limited else { throw ExportError.photosDenied }
        try await PHPhotoLibrary.shared().performChanges {
            _ = PHAssetChangeRequest.creationRequestForAssetFromVideo(atFileURL: url)
        }
    }
}
