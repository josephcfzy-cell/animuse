import Foundation

// MARK: - Vec2

public struct Vec2: Codable, Hashable, Sendable {
    public var x: Double
    public var y: Double

    public init(_ x: Double, _ y: Double) { self.x = x; self.y = y }
    public init(x: Double, y: Double) { self.x = x; self.y = y }

    public static let zero = Vec2(0, 0)
    public static let unitX = Vec2(1, 0)
    public static let unitY = Vec2(0, 1)

    public static func + (a: Vec2, b: Vec2) -> Vec2 { Vec2(a.x + b.x, a.y + b.y) }
    public static func - (a: Vec2, b: Vec2) -> Vec2 { Vec2(a.x - b.x, a.y - b.y) }
    public static prefix func - (a: Vec2) -> Vec2 { Vec2(-a.x, -a.y) }
    public static func * (a: Vec2, s: Double) -> Vec2 { Vec2(a.x * s, a.y * s) }
    public static func * (s: Double, a: Vec2) -> Vec2 { Vec2(a.x * s, a.y * s) }
    public static func / (a: Vec2, s: Double) -> Vec2 { Vec2(a.x / s, a.y / s) }
    public static func += (a: inout Vec2, b: Vec2) { a = a + b }
    public static func -= (a: inout Vec2, b: Vec2) { a = a - b }

    public var length: Double { (x * x + y * y).squareRoot() }
    public var angle: Double { atan2(y, x) }
    public var normalized: Vec2 { let l = length; return l > 1e-12 ? self / l : Vec2(0, 0) }
    public var perpendicular: Vec2 { Vec2(-y, x) }

    public func dot(_ o: Vec2) -> Double { x * o.x + y * o.y }
    public func distance(to o: Vec2) -> Double { (self - o).length }
    public func rotated(by radians: Double) -> Vec2 {
        let c = cos(radians), s = sin(radians)
        return Vec2(x * c - y * s, x * s + y * c)
    }
    public func lerp(_ o: Vec2, _ t: Double) -> Vec2 { self + (o - self) * t }

    public func distanceToSegment(_ a: Vec2, _ b: Vec2) -> Double {
        let ab = b - a
        let l2 = ab.dot(ab)
        if l2 < 1e-12 { return distance(to: a) }
        let t = max(0, min(1, (self - a).dot(ab) / l2))
        return distance(to: a + ab * t)
    }
}

// MARK: - Rect

public struct Rect: Codable, Hashable, Sendable {
    public var minX: Double, minY: Double, maxX: Double, maxY: Double

    public init(minX: Double, minY: Double, maxX: Double, maxY: Double) {
        self.minX = minX; self.minY = minY; self.maxX = maxX; self.maxY = maxY
    }
    public init(center: Vec2, size: Vec2) {
        minX = center.x - size.x / 2; maxX = center.x + size.x / 2
        minY = center.y - size.y / 2; maxY = center.y + size.y / 2
    }
    public static let zero = Rect(minX: 0, minY: 0, maxX: 0, maxY: 0)
    public var width: Double { maxX - minX }
    public var height: Double { maxY - minY }
    public var center: Vec2 { Vec2((minX + maxX) / 2, (minY + maxY) / 2) }
    public var size: Vec2 { Vec2(width, height) }
    public var isEmpty: Bool { width <= 0 || height <= 0 }

    public func insetBy(_ dx: Double, _ dy: Double) -> Rect {
        Rect(minX: minX + dx, minY: minY + dy, maxX: maxX - dx, maxY: maxY - dy)
    }
    public func offsetBy(_ v: Vec2) -> Rect {
        Rect(minX: minX + v.x, minY: minY + v.y, maxX: maxX + v.x, maxY: maxY + v.y)
    }
    public func union(_ o: Rect) -> Rect {
        Rect(minX: min(minX, o.minX), minY: min(minY, o.minY), maxX: max(maxX, o.maxX), maxY: max(maxY, o.maxY))
    }
    public func contains(_ p: Vec2) -> Bool {
        p.x >= minX && p.x <= maxX && p.y >= minY && p.y <= maxY
    }
    public static func bounding(points: [Vec2]) -> Rect {
        guard let f = points.first else { return .zero }
        var r = Rect(minX: f.x, minY: f.y, maxX: f.x, maxY: f.y)
        for p in points.dropFirst() {
            r.minX = min(r.minX, p.x); r.minY = min(r.minY, p.y)
            r.maxX = max(r.maxX, p.x); r.maxY = max(r.maxY, p.y)
        }
        return r
    }
}

// MARK: - AffineTransform (2D)

/// Column-vector convention: x' = a*x + c*y + tx, y' = b*x + d*y + ty
public struct AffineTransform: Codable, Hashable {
    public var a: Double, b: Double, c: Double, d: Double, tx: Double, ty: Double

    public init(a: Double, b: Double, c: Double, d: Double, tx: Double, ty: Double) {
        self.a = a; self.b = b; self.c = c; self.d = d; self.tx = tx; self.ty = ty
    }
    public init(array: [Double]) {
        precondition(array.count == 6, "AffineTransform needs 6 numbers")
        a = array[0]; b = array[1]; c = array[2]; d = array[3]; tx = array[4]; ty = array[5]
    }
    public var array: [Double] { [a, b, c, d, tx, ty] }

    public static let identity = AffineTransform(a: 1, b: 0, c: 0, d: 1, tx: 0, ty: 0)

    public static func translation(_ v: Vec2) -> AffineTransform {
        AffineTransform(a: 1, b: 0, c: 0, d: 1, tx: v.x, ty: v.y)
    }
    public static func rotation(radians r: Double) -> AffineTransform {
        AffineTransform(a: cos(r), b: sin(r), c: -sin(r), d: cos(r), tx: 0, ty: 0)
    }
    public static func scale(_ sx: Double, _ sy: Double) -> AffineTransform {
        AffineTransform(a: sx, b: 0, c: 0, d: sy, tx: 0, ty: 0)
    }

    /// self applied first, then other (result = other ∘ self).
    public func concatenated(_ o: AffineTransform) -> AffineTransform {
        AffineTransform(
            a: o.a * a + o.c * b,
            b: o.b * a + o.d * b,
            c: o.a * c + o.c * d,
            d: o.b * c + o.d * d,
            tx: o.a * tx + o.c * ty + o.tx,
            ty: o.b * tx + o.d * ty + o.ty
        )
    }
    /// Standard graphics convention: `(m * o)(p) = m(o(p))` — o is applied first.
    public static func * (m: AffineTransform, o: AffineTransform) -> AffineTransform { o.concatenated(m) }

    public func apply(_ p: Vec2) -> Vec2 {
        Vec2(a * p.x + c * p.y + tx, b * p.x + d * p.y + ty)
    }
    public func applyVector(_ v: Vec2) -> Vec2 {
        Vec2(a * v.x + c * v.y, b * v.x + d * v.y)
    }
    public var inverted: AffineTransform {
        let det = a * d - b * c
        if abs(det) < 1e-14 { return .identity }
        let ia = d / det, ib = -b / det, ic = -c / det, id = a / det
        return AffineTransform(a: ia, b: ib, c: ic, d: id, tx: -(ia * tx + ic * ty), ty: -(ib * tx + id * ty))
    }
    /// Rotation extracted from the matrix (ignores skew).
    public var rotation: Double { atan2(b, a) }
    public var translation: Vec2 { Vec2(tx, ty) }
    public var scaleX: Double { (a * a + b * b).squareRoot() }
    public var scaleY: Double { (c * c + d * d).squareRoot() }
}

// MARK: - Angle helpers

public enum Angle {
    public static let deg2rad = Double.pi / 180
    public static let rad2deg = 180 / Double.pi
    /// Shortest signed difference a-b wrapped to [-pi, pi].
    public static func difference(_ a: Double, _ b: Double) -> Double {
        var d = (a - b).truncatingRemainder(dividingBy: 2 * .pi)
        if d > .pi { d -= 2 * .pi }
        if d < -.pi { d += 2 * .pi }
        return d
    }
    public static func normalize(_ a: Double) -> Double { difference(a, 0) }
}
