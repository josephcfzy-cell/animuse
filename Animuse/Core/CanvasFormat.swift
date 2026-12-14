import Foundation

/// Pixel dimensions describe the document, not a request to allocate an
/// export buffer. Resizing never silently transforms artwork, keys or audio.
enum CanvasFormat {
    struct Preset: Identifiable {
        let title: String
        let width: Int
        let height: Int
        var id: String { "\(width)×\(height)" }
    }
    static let presets: [Preset] = [
        .init(title:"竖屏",width:1080,height:1920), .init(title:"方形",width:1080,height:1080),
        .init(title:"720p",width:1280,height:720), .init(title:"1080p",width:1920,height:1080),
        .init(title:"DCI 2K",width:2048,height:1080), .init(title:"2K Scope",width:2048,height:858),
        .init(title:"UHD",width:3840,height:2160), .init(title:"DCI 4K",width:4096,height:2160),
        .init(title:"4K Scope",width:4096,height:1716), .init(title:"UHD 8K",width:7680,height:4320)
    ]
    enum Problem: LocalizedError {
        case dimensions, staged, stale
        var errorDescription: String? {
            switch self {
            case .dimensions: return "宽高各为 16–8192 的整数，像素总数不超过 33,554,432。"
            case .staged: return "母时间轴含固定画幅的外部镜头，请先在副本中移除或重新编排这些来源。"
            case .stale: return "工程已经修改，请重新打开画幅面板。"
            }
        }
    }
    static func valid(_ w: Double, _ h: Double) -> Bool {
        guard let x = Int(exactly:w), let y = Int(exactly:h),
              (16...8192).contains(x), (16...8192).contains(y) else { return false }
        return x * y <= 33_554_432
    }
    static func resize(width: Double, height: Double, in p: inout Project) throws {
        guard valid(width,height) else { throw Problem.dimensions }
        if p.canvasWidth == width && p.canvasHeight == height { return }
        guard p.filmMaster?.sources.isEmpty != false else { throw Problem.staged }
        p.canvasWidth = width; p.canvasHeight = height
    }
    static func summary(_ p: Project) -> String {
        let fill: String
        if p.transparentBackground { fill = "透明" }
        else if let g = p.backgroundGradient { fill = "渐变 \(g.fromHex) → \(g.toHex) · \(g.angleDeg)°" }
        else { fill = "纯色 \(p.backgroundHex)" }
        let size = String(format:"%.0f×%.0f",p.canvasWidth,p.canvasHeight)
        let title = presets.first { Double($0.width) == p.canvasWidth && Double($0.height) == p.canvasHeight }?.title ?? "自定义"
        return "画布 \(title) · \(size) px · \(fill) · \(p.frameClock.label) fps"
    }
}
