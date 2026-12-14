import Foundation

/// One drag produces a single straight segment; snapping is in project units,
/// independent of the editor's zoom, device scale and view rotation.
enum DrawingGuide: String, CaseIterable, Identifiable {
    case freehand, straight, angle15, angle45, grid16, grid32, gridAngle45
    var id: String { rawValue }
    var title: String {
        switch self {
        case .freehand: return "自由绘制"
        case .straight: return "直线"
        case .angle15: return "直线 15°"
        case .angle45: return "直线 45°"
        case .grid16: return "网格 16 px"
        case .grid32: return "网格 32 px"
        case .gridAngle45: return "网格 16 px ＋ 45°"
        }
    }
    var grid: Double? {
        switch self {
        case .grid16, .gridAngle45: return 16
        case .grid32: return 32
        default: return nil
        }
    }
    var stepAngle: Double? {
        switch self {
        case .angle15: return .pi / 12
        case .angle45, .gridAngle45: return .pi / 4
        default: return nil
        }
    }
    func start(_ v: Vec2) -> Vec2 {
        guard let g = grid else { return v }
        return Vec2((v.x/g).rounded()*g,(v.y/g).rounded()*g)
    }
    func end(_ v: Vec2, from origin: Vec2) -> Vec2 {
        guard let angle = stepAngle else { return start(v) }
        let delta = v - origin
        guard delta.length.isFinite, delta.length > 0.000001 else { return origin }
        let steps = (atan2(delta.y,delta.x) / angle).rounded()
        if let g = grid {
            // Integer direction ensures simultaneously exact lattice coordinates
            // and 45-degree increments, including backwards quadrant turns.
            let ux = cos(steps*angle).rounded(), uy = sin(steps*angle).rounded()
            let n = ((delta.x*ux+delta.y*uy) / ((ux*ux+uy*uy)*g)).rounded()
            return origin + Vec2(n*g*ux,n*g*uy)
        }
        let ux = cos(steps*angle), uy = sin(steps*angle)
        let m = delta.x*ux + delta.y*uy
        return origin + Vec2(m*ux,m*uy)
    }
}

extension DrawingGuide {
    enum Problem: LocalizedError {
        case line
        var errorDescription: String? { "需要有效且不重复的图层名、工程像素坐标、颜色与线宽。吸附后线段不能为零。" }
    }

    @discardableResult
    static func addLine(from: Vec2, to: Vec2, guide: DrawingGuide, name: String, color: String,
                        width: Double, in project: inout Project) throws -> UUID {
        let label = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard guide != .freehand, (1...64).contains(label.count), label.utf8.count <= 256,
              label.rangeOfCharacter(from:.controlCharacters) == nil,
              !project.layers.contains(where: { $0.name.localizedCaseInsensitiveCompare(label) == .orderedSame }),
              project.layers.count < 4_096, project.maxOrder < Int.max-10,
              color.utf8.count == 7, color.first == "#",
              color.utf8.dropFirst().allSatisfy({ (48...57).contains($0) || (65...70).contains($0) || (97...102).contains($0) }),
              (1...120).contains(width), VectorPointAnimation.valid(from), VectorPointAnimation.valid(to) else {
            throw Problem.line
        }
        let a = guide.start(from), b = guide.end(to, from:a)
        guard a.distance(to:b) > 1e-6, VectorPointAnimation.valid(a), VectorPointAnimation.valid(b) else { throw Problem.line }
        let shape = VectorShape(fillHex:"#00000000",strokeHex:color,strokeWidth:width,commands:Shapes.line(a,b))
        let art = VectorArt(shapes:[shape])
        let layer = Layer(name:label,kind:.vector,order:project.maxOrder+10,art:art,pivot:art.bounds.center,
                          bounds:art.bounds,tags:["stroke","drawn"])
        project.layers.append(layer)
        return layer.id
    }
}
