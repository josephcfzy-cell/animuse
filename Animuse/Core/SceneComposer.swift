import Foundation

public struct SceneOptions {
    /// Particle kind to add on top of the theme ("none" clears the theme's default weather).
    public var weather: String? = nil
    public var count: Int = 0
    public init() {}
}

/// A ready-made place: sky gradient plus vector scenery, with an optional default weather.
public struct SceneTheme: Identifiable {
    public let id: String
    public let name: String
    public let summary: String
    public let keywords: [String]
    public let sky: (top: String, bottom: String)
    public let weather: String?
    public let draw: (Double, Double) -> [SceneComposer.Piece]
}

/// Builds whole scenes from vector scenery. Everything is plain geometry, so a scene costs a few KB and
/// every part stays editable (layers tagged "scene").
public enum SceneComposer {
    public struct Piece {
        var cmds: [PathCommand]
        var fill: String
        var stroke: String?
        var width: Double
        var opacity: Double
        /// Drawn in front of the characters (railings, desks in the first row…).
        var front: Bool
        /// Glow colour; glowing pieces become their own layers with the glow effect.
        var glow: String?

        init(_ cmds: [PathCommand], _ fill: String, stroke: String? = nil, width: Double = 0, opacity: Double = 1, front: Bool = false, glow: String? = nil) {
            self.cmds = cmds; self.fill = fill; self.stroke = stroke; self.width = width
            self.opacity = opacity; self.front = front; self.glow = glow
        }
    }

    // MARK: Small drawing helpers (canvas coordinates)

    static func rect(_ x0: Double, _ y0: Double, _ x1: Double, _ y1: Double, _ fill: String, _ opacity: Double = 1, stroke: String? = nil, width: Double = 0) -> Piece {
        Piece(Shapes.rect(Rect(minX: min(x0, x1), minY: min(y0, y1), maxX: max(x0, x1), maxY: max(y0, y1))), fill, stroke: stroke, width: width, opacity: opacity)
    }
    static func ell(_ cx: Double, _ cy: Double, _ rx: Double, _ ry: Double, _ fill: String, _ opacity: Double = 1, stroke: String? = nil, _ width: Double = 0) -> Piece {
        Piece(Shapes.ellipse(center: Vec2(cx, cy), rx: rx, ry: ry), fill, stroke: stroke, width: width, opacity: opacity)
    }
    static func circle(_ cx: Double, _ cy: Double, _ r: Double, _ fill: String, _ opacity: Double = 1) -> Piece {
        ell(cx, cy, r, r, fill, opacity)
    }
    static func poly(_ pts: [Vec2], _ fill: String, _ opacity: Double = 1) -> Piece {
        Piece(Shapes.polygon(pts), fill, opacity: opacity)
    }
    static func strokeLine(_ a: Vec2, _ b: Vec2, _ colour: String, _ width: Double, _ opacity: Double = 1) -> Piece {
        Piece(Shapes.line(a, b), "#00000000", stroke: colour, width: width, opacity: opacity)
    }
    static func arcStroke(_ c: Vec2, _ rx: Double, _ ry: Double, _ a0: Double, _ a1: Double, _ colour: String, _ width: Double, _ opacity: Double = 1) -> Piece {
        Piece(Shapes.arc(center: c, rx: rx, ry: ry, startDeg: a0, endDeg: a1), "#00000000", stroke: colour, width: width, opacity: opacity)
    }
    static func glow(_ cx: Double, _ cy: Double, _ r: Double, _ colour: String, _ opacity: Double) -> Piece {
        Piece(Shapes.circle(center: Vec2(cx, cy), r: r), colour, opacity: opacity, glow: colour)
    }
    static func arcs(_ cx: Double, _ cy: Double, _ rx: Double, _ ry: Double, _ a0: Double, _ a1: Double) -> [Vec2] {
        var pts: [Vec2] = []
        for i in 0...18 {
            let a = (a0 + (a1 - a0) * Double(i) / 18) * .pi / 180
            pts.append(Vec2(cx + cos(a) * rx, cy + sin(a) * ry))
        }
        return pts
    }

    /// A building block with a grid of windows; `lit` windows follow a fixed pattern so the scene is stable.
    static func building(_ x0: Double, _ top: Double, _ x1: Double, _ ground: Double, _ fill: String, lit: String?, stroke: String? = nil) -> [Piece] {
        var out = [Piece(Shapes.rect(Rect(minX: x0, minY: top, maxX: x1, maxY: ground)), fill, stroke: stroke, width: stroke == nil ? 0 : 3)]
        if let lit = lit {
            let cols = max(1, Int((x1 - x0 - 24) / 64)), rows = max(1, Int((ground - top - 30) / 92))
            let cw = (x1 - x0) / Double(cols), rh = (ground - top) / Double(rows)
            for r in 0..<rows {
                for c in 0..<cols where (c * 7 + r * 5) % 3 != 0 {
                    let wx = x0 + cw * (Double(c) + 0.3), wy = top + rh * (Double(r) + 0.3)
                    out.append(rect(wx, wy, wx + cw * 0.4, wy + rh * 0.36, lit, 0.85))
                }
            }
        }
        return out
    }

    static func pine(_ x: Double, _ base: Double, _ hgt: Double, _ colour: String, snow: String? = nil) -> [Piece] {
        let w = hgt * 0.46
        var out = [rect(x - w * 0.06, base - hgt * 0.22, x + w * 0.06, base, "#4A2F1B")]
        for k in 0..<3 {
            let yb = base - hgt * (0.12 + 0.26 * Double(k)), yt = yb - hgt * 0.46, hw = w * (1 - 0.24 * Double(k)) * 0.5
            out.append(poly([Vec2(x - hw, yb), Vec2(x, yt), Vec2(x + hw, yb)], colour))
            if let snow = snow { out.append(poly([Vec2(x - hw * 0.5, yt + hgt * 0.2), Vec2(x, yt), Vec2(x + hw * 0.5, yt + hgt * 0.2)], snow)) }
        }
        return out
    }

    static func roundTree(_ x: Double, _ base: Double, _ hgt: Double, _ leaf: String) -> [Piece] {
        var out = [rect(x - hgt * 0.035, base - hgt * 0.5, x + hgt * 0.035, base, "#6B4A2B")]
        for (dx, dy, r) in [(-0.2, -0.52, 0.24), (0.2, -0.54, 0.24), (0.0, -0.72, 0.3), (0.0, -0.5, 0.28)] {
            out.append(circle(x + dx * hgt, base + dy * hgt, r * hgt, leaf))
        }
        return out
    }

    static func cloud(_ cx: Double, _ cy: Double, _ s: Double, _ colour: String) -> [Piece] {
        [circle(cx - s * 0.9, cy + s * 0.2, s * 0.55, colour), circle(cx, cy - s * 0.25, s * 0.85, colour),
         circle(cx + s * 0.95, cy + s * 0.2, s * 0.6, colour), rect(cx - s * 1.4, cy + s * 0.1, cx + s * 1.45, cy + s * 0.75, colour)]
    }

    static func bird(_ cx: Double, _ cy: Double, _ s: Double) -> [Piece] {
        [arcStroke(Vec2(cx - s * 0.5, cy), s * 0.55, s * 0.4, 200, 330, "#2B2B2B", 3), arcStroke(Vec2(cx + s * 0.5, cy), s * 0.55, s * 0.4, 210, 340, "#2B2B2B", 3)]
    }

    // MARK: Themes

    /// No bundled scene artwork. Native scene composition accepts only
    /// explicitly authored pieces; weather particles remain a general tool.
    public static let themes: [SceneTheme] = []

    public static func theme(id: String) -> SceneTheme? {
        themes.first { $0.id == id.lowercased() }
    }

    /// Longest keyword wins ("雨夜街道" before "雨夜"); English is matched case-insensitively.
    public static func theme(matching text: String) -> SceneTheme? {
        let t = text.lowercased()
        var best: (SceneTheme, Int)?
        for theme in themes {
            for k in theme.keywords where t.contains(k.lowercased()) {
                if best == nil || k.count > best!.1 { best = (theme, k.count) }
            }
        }
        return best?.0
    }

    /// Replaces the current scenery (layers tagged "scene") with `theme`; returns the number of layers added.
    @discardableResult
    public static func build(_ theme: SceneTheme, into project: inout Project, options: SceneOptions = SceneOptions()) -> Int {
        let removed = Set(project.layers.filter { $0.tags.contains("scene") }.map(\.id))
        let released = Set(project.layers.lazy.filter { removed.contains($0.id) }.flatMap { ($0.curvers ?? []).compactMap(\.sharedID) })
        project.layers.removeAll { removed.contains($0.id) }
        for group in released { project.localizeLastCurver(group) }
        for i in project.layers.indices {
            if let guide = project.layers[i].pathFollow?.guide, removed.contains(guide) {
                project.layers[i].pathFollow = nil
            }
        }
        project.backgroundGradient = Gradient(fromHex: theme.sky.top, toHex: theme.sky.bottom, angleDeg: 90)
        project.transparentBackground = false
        let w = project.canvasWidth, h = project.canvasHeight
        let pieces = theme.draw(w, h)
        func layer(_ name: String, _ ps: [Piece], order: Int, glow: String? = nil) {
            let shapes = ps.map { VectorShape(fillHex: $0.fill, strokeHex: $0.stroke, strokeWidth: $0.width, commands: $0.cmds, opacity: $0.opacity) }
            let art = VectorArt(shapes: shapes)
            var l = Layer(name: name, kind: .vector, order: order, art: art, pivot: art.bounds.center, bounds: art.bounds, bindingMode: .rigid, tags: ["scene"])
            if let glow = glow {
                var e = l.effects ?? LayerEffects()
                e.glow = true
                e.glowColorHex = glow
                e.glowRadius = 46
                l.effects = e
            }
            project.layers.append(l)
        }
        layer("scene_bg", pieces.filter { !$0.front && $0.glow == nil }, order: -300)
        var n = 1
        for (i, g) in pieces.filter({ $0.glow != nil }).enumerated() {
            layer("scene_glow_\(i + 1)", [g], order: -280 + i, glow: g.glow); n += 1
        }
        let front = pieces.filter { $0.front && $0.glow == nil }
        if !front.isEmpty { layer("scene_front", front, order: project.maxOrder + 10); n += 1 }
        let weather = (options.weather ?? theme.weather).flatMap { kind in
            let k = kind.lowercased()
            return (k.isEmpty || k == "none" || k == "无" || k == "不下") ? nil : k
        }
        if let kind = weather { n += addWeather(kind, count: options.count, into: &project) }
        return n
    }

    static func addWeather(_ kind: String, count: Int, into project: inout Project) -> Int {
        let w = project.canvasWidth, h = project.canvasHeight
        var ps = ParticleSettings.named(kind, canvas: Vec2(w, h))
        if ps.kind.isEmpty { ps.kind = kind }
        if count > 0 { ps.count = max(4, min(160, count)) }
        let sprite = PropFactory.particleSprite(kind: ps.kind, colorHex: nil)
        let size: Double = ps.kind == "rain" ? 70 : ps.kind == "snow" ? 60 : ps.kind == "bubbles" ? 90 : ps.kind == "leaves" ? 72 : ps.kind == "petals" ? 56 : 64
        var l = PropFactory.makeLayer(name: "scene_\(ps.kind)", art: sprite, position: .zero, size: size, order: project.maxOrder + 10, tags: ["particles", ps.kind, "scene"])
        l.kind = .particle
        l.particle = ps
        l.pivot = .zero
        project.layers.append(l)
        return 1
    }
}
