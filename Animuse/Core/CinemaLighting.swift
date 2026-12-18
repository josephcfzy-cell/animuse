import Foundation

/// General-purpose vector lighting primitives. No bundled scenes or character
/// artwork. The legacy demonstration pass is deliberately non-producing.
enum CinemaLighting {
    private static let gate = Rect(minX: -2, minY: -2, maxX: 1922, maxY: 1082)
    @available(*, deprecated, message: "Use original scenery")
    static func installHarborSet(in p: inout Project) -> Bool { false }
    @available(*, deprecated, message: "Use native lighting tools")
    static func apply(to project: inout Project, continuity: String? = nil) { }
    @available(*, deprecated, message: "Use native lighting tools")
    static func finishCast(_ p: inout Project) { }

    typealias Stops = [(Double, String)]
    static func ramp(_ colors: Stops, from: Vec2 = Vec2(0.5, 0), to: Vec2 = Vec2(0.5, 1),
                     radius: Double? = nil) -> Gradient {
        Gradient(stops: colors.map { GradientStop(offset: $0.0, hex: $0.1) }, start: from, end: to,
                 radial: radius != nil, radius: radius)
    }

    struct Plate {
        var shapes: [VectorShape] = []
        mutating func paint(_ path: [PathCommand], _ color: String, _ opacity: Double = 1, _ gradient: Gradient? = nil) {
            guard !path.isEmpty else { return }
            shapes.append(VectorShape(fillHex: color, commands: path, opacity: opacity, gradient: gradient))
        }
        mutating func rectangle(_ x: Double, _ y: Double, _ w: Double, _ h: Double, _ color: String, _ opacity: Double = 1) {
            paint(Shapes.rect(Rect(minX: x, minY: y, maxX: x + w, maxY: y + h)), color, opacity)
        }
        mutating func stroke(_ path: [PathCommand], _ color: String, _ width: Double, _ opacity: Double = 1) {
            shapes.append(VectorShape(fillHex: "#00000000", strokeHex: color, strokeWidth: width, commands: path, opacity: opacity))
        }
        mutating func gradient(_ box: Rect, _ colors: Stops, _ opacity: Double = 1) {
            paint(Shapes.rect(box), colors.first?.1 ?? "#FFFFFF", opacity, ramp(colors))
        }
        mutating func wash(_ x: Double, _ y: Double, _ r: Double, _ color: String, _ intensity: Double) {
            paint(Shapes.rect(gate), color, intensity,
                  ramp([(0, color), (0.42, color + "83"), (1, color + "00")], from: Vec2(x,y), radius: r))
        }
        mutating func glow(_ x: Double, _ y: Double, _ rx: Double, _ ry: Double, _ color: String, _ intensity: Double) {
            paint(Shapes.ellipse(center: Vec2(x,y), rx: rx, ry: ry), color, intensity,
                  ramp([(0, color), (0.25, color + "9C"), (0.65, color + "25"), (1, color + "00")],
                       from: Vec2(0.5,0.5), radius: 0.5))
        }
    }
}
