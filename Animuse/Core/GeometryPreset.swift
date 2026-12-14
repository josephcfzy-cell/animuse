import Foundation

/// Editable Draw Shape primitives. Preview, editor and AI all call this factory;
/// no paint is burned into an image, and the existing prop/sprite library is intact.
public enum GeometryPreset {
    public enum Kind: String, CaseIterable, Identifiable {
        case rectangle, ellipse, triangle, polygon, star, arrow, spiral
        public var id: String { rawValue }
        public var title: String {
            switch self {
            case .rectangle: return "矩形"
            case .ellipse: return "椭圆"
            case .triangle: return "三角形"
            case .polygon: return "规则多边形"
            case .star: return "星形"
            case .arrow: return "箭头"
            case .spiral: return "螺旋线"
            }
        }
        var countRange: ClosedRange<Int>? {
            switch self {
            case .polygon: return 3...64
            case .star: return 3...32
            case .spiral: return 1...12
            default: return nil
            }
        }
        var isOpen: Bool { self == .spiral }
    }

    public struct Spec {
        public var kind: Kind
        public var name: String
        public var center: Vec2
        public var width: Double
        public var height: Double
        public var fillHex: String
        public var strokeHex: String?
        public var strokeWidth: Double
        public var count: Int
        public var detail: Double

        public init(kind: Kind, name: String = "", center: Vec2, width: Double, height: Double,
                    fillHex: String = "#FFB85C", strokeHex: String? = "#221B2D", strokeWidth: Double = 3,
                    count: Int = 5, detail: Double = 0.45) {
            self.kind = kind
            self.name = name
            self.center = center
            self.width = width
            self.height = height
            self.fillHex = fillHex
            self.strokeHex = strokeHex
            self.strokeWidth = strokeWidth
            self.count = count
            self.detail = detail
        }
    }

    public enum Failure: LocalizedError, Equatable {
        case invalidBounds, invalidName, invalidStyle, invalidDetail, invalidCount, orderOverflow
        public var errorDescription: String? {
            switch self {
            case .invalidBounds: return "宽高须为 1–16384 像素，中心坐标须在 ±100000 范围内。"
            case .invalidName: return "图层名称最多 80 字，且不能有控制字符。"
            case .invalidStyle: return "颜色用 #RRGGBB 或 #RRGGBBAA。至少保留可见填色或描边，螺旋线必须有描边。"
            case .invalidDetail: return "内半径或箭杆比例须为 0.08–0.88。"
            case .invalidCount: return "角数、边数或圈数超出此形状可用范围。"
            case .orderOverflow: return "图层顺序已达上限。"
            }
        }
    }

    private static func color(_ text: String) -> Bool {
        let b = text.utf8
        return (b.count == 7 || b.count == 9) && b.first == 35 &&
            b.dropFirst().allSatisfy { (48...57).contains($0) || (65...70).contains($0) || (97...102).contains($0) }
    }

    public static func art(_ spec: Spec) throws -> VectorArt {
        guard [spec.center.x, spec.center.y].allSatisfy({ (-100_000...100_000).contains($0) }),
              (1...16_384).contains(spec.width), (1...16_384).contains(spec.height)
        else { throw Failure.invalidBounds }
        guard spec.name.count <= 80, !spec.name.unicodeScalars.contains(where: CharacterSet.controlCharacters.contains)
        else { throw Failure.invalidName }
        guard color(spec.fillHex), spec.strokeHex.map(color) ?? true, (0...512).contains(spec.strokeWidth)
        else { throw Failure.invalidStyle }
        let strokeVisible = spec.strokeWidth > 0 && (spec.strokeHex.map { HexColor.parse($0).a > 0 } ?? false)
        let fill = spec.kind.isOpen ? "#00000000" : spec.fillHex.uppercased()
        guard HexColor.parse(fill).a > 0 || strokeVisible else { throw Failure.invalidStyle }
        if let range = spec.kind.countRange, !range.contains(spec.count) { throw Failure.invalidCount }
        if spec.kind == .star || spec.kind == .arrow {
            guard (0.08...0.88).contains(spec.detail) else { throw Failure.invalidDetail }
        }
        let guide = Rect(minX: -1, minY: -1, maxX: 1, maxY: 1)
        func circlePoints(_ count: Int, star: Bool) -> [Vec2] {
            (0..<count).map { i in
                let angle = 2 * Double.pi * Double(i) / Double(count) - Double.pi / 2
                let radius = star && i % 2 == 1 ? spec.detail : 1.0
                return Vec2(cos(angle) * radius, sin(angle) * radius)
            }
        }

        let lines: [PathCommand]
        switch spec.kind {
        case .rectangle: lines = Shapes.rect(guide)
        case .ellipse: lines = Shapes.ellipse(center: .zero, rx: 1, ry: 1)
        case .triangle: lines = Shapes.polygon([Vec2(0, -1), Vec2(1, 1), Vec2(-1, 1)])
        case .polygon: lines = Shapes.polygon(circlePoints(spec.count, star: false))
        case .star: lines = Shapes.polygon(circlePoints(spec.count * 2, star: true))
        case .arrow:
            let d = spec.detail
            lines = Shapes.polygon([Vec2(-1, -d), Vec2(0.20, -d), Vec2(0.20, -1), Vec2(1, 0),
                                    Vec2(0.20, 1), Vec2(0.20, d), Vec2(-1, d)])
        case .spiral:
            // Hermite-to-cubic sections of a gradually opening Archimedean spiral,
            // eight editable curve anchors per turn. Not a closed polygon or raster stamp.
            let turns = Double(spec.count)
            let step = Double.pi / 4
            let pitch = 0.96 / (2 * Double.pi * turns)
            func point(_ theta: Double) -> Vec2 {
                let r = 0.04 + pitch * theta
                return Vec2(r * cos(theta), r * sin(theta))
            }
            func tangent(_ theta: Double) -> Vec2 {
                let r = 0.04 + pitch * theta
                return Vec2(pitch * cos(theta) - r * sin(theta), pitch * sin(theta) + r * cos(theta))
            }
            var path: [PathCommand] = [.move(point(0))]
            for i in 0..<(spec.count * 8) {
                let theta = Double(i) * step
                let next = theta + step
                path.append(.cubic(c1: point(theta) + tangent(theta) * (step / 3),
                                   c2: point(next) - tangent(next) * (step / 3), to: point(next)))
            }
            lines = path
        }
        let path = VectorShape(fillHex: fill, strokeHex: strokeVisible ? spec.strokeHex?.uppercased() : nil,
                               strokeWidth: strokeVisible ? spec.strokeWidth : 0, commands: lines)
        let base = VectorArt(shapes: [path])
        let pad = path.strokeWidth / 2 + 1
        let outer = base.bounds.insetBy(pad, pad)
        let sx = spec.width / outer.width, sy = spec.height / outer.height
        let result = AffineTransform(a: sx, b: 0, c: 0, d: sy,
                                     tx: spec.center.x - outer.center.x * sx, ty: spec.center.y - outer.center.y * sy)
        return base.transformed(by: result)
    }

    @discardableResult
    public static func insert(_ spec: Spec, into project: inout Project) throws -> UUID {
        let art = try art(spec)
        let (order, overflow) = project.maxOrder.addingReportingOverflow(10)
        guard !overflow else { throw Failure.orderOverflow }
        let title = spec.name.trimmingCharacters(in: .whitespaces)
        let layer = Layer(name: title.isEmpty ? spec.kind.title : title, kind: .vector, order: order,
                          art: art, pivot: spec.center, bounds: art.bounds,
                          bindingMode: .rigid, tags: ["geometry", "geometry.\(spec.kind.rawValue)"])
        project.layers.append(layer)
        return layer.id
    }
}
