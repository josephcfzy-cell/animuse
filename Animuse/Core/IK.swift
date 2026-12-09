import Foundation

/// Analytic two-bone IK (law of cosines). Angles are world angles in radians (y-down coordinate system).
public enum IK {
    /// Solves a chain rooted at `root` (bone A of length l1, then bone B of length l2 attached at A's tail)
    /// so that B's tail reaches `target`. `bend` = +1 / -1 picks the elbow/knee side.
    public static func solve(root: Vec2, l1: Double, l2: Double, target: Vec2, bend: Double) -> (a: Double, b: Double) {
        var d = target.distance(to: root)
        if d < 1e-6 { d = 1e-6 }
        let maxD = l1 + l2
        let minD = abs(l1 - l2) + 1e-6
        d = max(minD, min(maxD, d))
        let phi = (target - root).angle
        let cosA = max(-1, min(1, (l1 * l1 + d * d - l2 * l2) / (2 * l1 * d)))
        let alpha = acos(cosA)
        let cosB = max(-1, min(1, (l1 * l1 + l2 * l2 - d * d) / (2 * l1 * l2)))
        let beta = acos(cosB)
        let s: Double = bend >= 0 ? 1 : -1
        let a = phi + s * alpha
        let b = a - s * (.pi - beta)
        return (a, b)
    }
}
