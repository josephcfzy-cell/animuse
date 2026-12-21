import Foundation

/// Shared by the native Metal worker, the standalone renderer and regression
/// tests. Time is always an original project frame, never an HTML sample.
enum FrameFormat: String, CaseIterable, Identifiable {
    case svg, jpg, bmp, tga, tiff
    var id: String { rawValue }
    var label: String { self == .jpg ? "JPEG" : rawValue.uppercased() }
    var opaque: Bool { self == .jpg || self == .bmp }
    var detail: String {
        switch self {
        case .svg: return "独立 SVG，保留贝塞尔路径和单行文本。变宽笔触转为轮廓，位图嵌入。字体、滤镜和混合效果以查看器为准。三维透视下支持纯色矢量、线性与径向渐变及矢量蒙版。曲线和描边按当前视角转为轮廓，渐变采用分区矢量近似，保留同位置硬切色标；遇到近裁面、精度超限或不支持的素材将停止，不会保留部分序列。"
        case .jpg: return "JPEG · 8 位 RGB，4:4:4 有损压缩，透明部分合成到白底。"
        case .bmp: return "BMP · 24 位 RGB，未压缩，透明部分合成到白底。"
        case .tga: return "TGA · 32 位，未压缩，保留直通 Alpha。"
        case .tiff: return "TIFF · 8 位 RGBA，未压缩，保留直通 Alpha。"
        }
    }
}

/// A closed list, not free-form compression names or encoder arguments.
/// The unqualified profile intentionally keeps the pre-existing file layout.
enum FrameProfile: String, CaseIterable, Identifiable {
    case standard
    case bmp32
    case tgaRLE = "tga-rle"
    case tiffPackBits = "tiff-packbits"
    case tiff16
    case tiff16PackBits = "tiff16-packbits"

    var id: String { rawValue }
    func supports(_ format: FrameFormat) -> Bool {
        switch self {
        case .standard: return true
        case .bmp32: return format == .bmp
        case .tgaRLE: return format == .tga
        case .tiffPackBits, .tiff16, .tiff16PackBits: return format == .tiff
        }
    }
    var isDeep: Bool { self == .tiff16 || self == .tiff16PackBits }
    var usesPackBits: Bool { self == .tiffPackBits || self == .tiff16PackBits }
    var label: String {
        switch self {
        case .standard: return "默认"
        case .bmp32: return "32 位 · 直通 Alpha"
        case .tgaRLE: return "32 位 · RLE 无损"
        case .tiffPackBits: return "8 位/通道 · PackBits 无损"
        case .tiff16: return "16 位/通道 · 未压缩"
        case .tiff16PackBits: return "16 位/通道 · PackBits 无损"
        }
    }
    func detail(for format: FrameFormat) -> String {
        if self == .standard { return format.detail }
        if self == .bmp32 { return "BMP V4 · 未压缩，直通 Alpha。旧版查看器可能忽略透明度。" }
        let depth = isDeep ? "由 8 位预乘数据直接还原到 16 位整数，不是 HDR 或原生 16 位渲染。" : ""
        return "\(format.label) · \(label)，保留直通 Alpha。\(depth)"
    }
}

enum FrameDeliveryProblem: LocalizedError {
    case source, range, budget, destination, pixels, format, perspective, unsupported(String)
    var errorDescription: String? {
        switch self {
        case .source: return "工程时长、画布或帧率无效。请使用 1–120 fps。"
        case .range: return "帧号超出工程或范围无效，首尾均含，从第 0 帧算起。"
        case .budget: return "序列超过 65,535 张或 ZIP32 容量，请缩小范围或分批输出。"
        case .destination: return "目的文件已存在，或输出位置无效。"
        case .pixels: return "渲染失败或单帧超过约 940 万像素。请缩小输出尺寸。"
        case .perspective: return "请先在工程中启用三维透视相机，再导出透视 SVG。"
        case .format: return "图像格式、编码、缩放或质量不正确。"
        case .unsupported(let subject): return "独立 SVG 不支持\(subject)，请在 iOS 上使用位图格式。"
        }
    }
}

struct FrameDeliveryRecipe: Hashable {
    var format: FrameFormat = .svg
    var sequence = false
    var from: Int?
    var through: Int?
    var split = false
    var transparent = false
    var quality = 92
    var scale = 1.0
    /// Desktop CLI only. One atomically published directory instead of ZIP32.
    var directory = false
    var profile: FrameProfile = .standard
    var requirePerspective = false

    struct Plan {
        let range: Range<Int>
        let width: Int
        let height: Int
        let count: Int
        let fileExtension: String
    }

    static func frameCount(_ p: Project) throws -> Int {
        guard FrameClock.editingRates.contains(p.fps), p.duration.isFinite, p.duration > 0,
              let frames = p.frameClock.count(seconds:p.duration),
              frames < Int(Int32.max),
              p.canvasWidth >= 1, p.canvasHeight >= 1, p.canvasWidth <= 16_384, p.canvasHeight <= 16_384 else {
            throw FrameDeliveryProblem.source
        }
        return max(1, frames)
    }

    func plan(project: Project, playhead: Double) throws -> Plan {
        let frames = try Self.frameCount(project)
        if requirePerspective && (format != .svg || !project.isPerspectiveCamera) { throw FrameDeliveryProblem.perspective }
        if format == .svg && project.camera.exposure?.active == true {
            throw FrameDeliveryProblem.unsupported("快门合成或胶片颗粒")
        }
        guard profile.supports(format), (1...100).contains(quality), [0.5, 0.75, 1.0].contains(scale),
              format != .svg || scale == 1 else { throw FrameDeliveryProblem.format }
        let w = max(1, Int(project.canvasWidth * scale)), h = max(1, Int(project.canvasHeight * scale))
        if format != .svg {
            guard w * h <= 9_437_184 else { throw FrameDeliveryProblem.pixels }
            try FilmExposure.checkRenderSurface(in:project,width:w,height:h)
            try ProjectedPupil.check(project,width:w,height:h)
        } else if CompositeMaskGraph.usesSampledPupil(project) {
            throw ProjectedMatteOutput.Problem.pupilRaster
        }
        let first: Int, last: Int
        if sequence {
            guard (from == nil) == (through == nil) else { throw FrameDeliveryProblem.range }
            first = from ?? 0
            last = through ?? (frames - 1)
        } else {
            if let from { first = from }
            else {
                guard through == nil, playhead.isFinite, (0...project.duration).contains(playhead) else {
                    throw FrameDeliveryProblem.range
                }
                first = min(frames - 1, Int(floor(playhead * project.frameRate + 1e-7)))
            }
            last = through ?? first
            guard last == first else { throw FrameDeliveryProblem.range }
        }
        guard first >= 0, first <= last, last < frames else { throw FrameDeliveryProblem.range }
        guard !directory || sequence || split else { throw FrameDeliveryProblem.format }
        let passes = split ? project.layerCompList.count : 1
        guard passes > 0 else { throw LayerCompArchive.Problem.empty }
        let range = first..<(last + 1)
        guard range.count <= (directory ? 1_000_000 : Int(UInt16.max)) / passes else { throw FrameDeliveryProblem.budget }
        let count = passes * range.count
        let zipped = (sequence || split) && !directory
        if zipped {
            // Count both occurrences of each UTF-8 name in the ZIP. For RLE
            // use a proven all-literal upper bound (no assumed savings).
            let size = FrameBitmap.maximumSize(format: format, profile: profile, width: w, height: h)
            if size > 0 {
                let filenameBytes = 7 + max(5, String(last).count) + format.rawValue.utf8.count
                var bytes = UInt64(22) + UInt64(count) * UInt64(size + 76 + 2 * filenameBytes)
                if split {
                    for (i, comp) in project.layerCompList.enumerated() {
                        let prefixBytes = max(2, String(i + 1).count) + 2 + LayerCompArchive.safeLabel(comp.name).utf8.count
                        bytes += UInt64(range.count * 2 * prefixBytes)
                    }
                }
                guard bytes <= UInt64(UInt32.max) else { throw FrameDeliveryProblem.budget }
            }
        }
        return Plan(range: range, width: w, height: h, count: count,
                    fileExtension: directory ? "frames" : (zipped ? "zip" : format.rawValue))
    }

    /// Input around render() is premultiplied BGRA8 in top-to-bottom rows.
    /// A standalone SVG does not request GPU readback, even in a comp split.
    @discardableResult
    func write(project: Project, playhead: Double, to url: URL,
               prepare: (Project) throws -> Void,
               render: (Project, Double, Int, Int) throws -> [UInt8],
               progress: (Double) -> Void) throws -> Int {
        try Task.checkCancellation()
        let plan = try plan(project: project, playhead: playhead)
        let fm = FileManager.default
        guard url.isFileURL, url.pathExtension.lowercased() == plan.fileExtension,
              !fm.fileExists(atPath: url.path) else { throw FrameDeliveryProblem.destination }
        try ProjectFile.validate(project)
        var input = project
        if transparent || split { input.transparentBackground = true; input.backgroundGradient = nil }
        func setup(_ p: Project) throws {
            if format == .svg { try StandaloneSVG.check(p) }
            else { try prepare(p) }
        }
        func encode(_ p: Project, _ t: Double) throws -> Data {
            try Task.checkCancellation()
            if format == .svg { return try StandaloneSVG.encode(p, time: t) }
            let b = try render(p, t, plan.width, plan.height)
            try Task.checkCancellation()
            return try FrameBitmap.encode(bgra: b, width: plan.width, height: plan.height,
                                          format: format, quality: quality, profile: profile)
        }
        if sequence || split {
            return try LayerCompArchive.writeFrames(project: input, range: plan.range, split: split,
                exr: false, to: url, fileExtension: format.rawValue, asDirectory: directory,
                prepare: setup, encode: encode, progress: progress)
        }
        try setup(input)
        let bytes = try encode(input, input.frameClock.seconds(plan.range.lowerBound))
        try Task.checkCancellation()
        let temp = url.deletingLastPathComponent().appendingPathComponent(".frame-\(UUID().uuidString).tmp")
        defer { try? fm.removeItem(at: temp) }
        try bytes.write(to: temp, options: .withoutOverwriting)
        try Task.checkCancellation()
        try fm.moveItem(at: temp, to: url)
        progress(1)
        return 1
    }
}
