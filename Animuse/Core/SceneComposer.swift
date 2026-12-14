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

    static func rainNight(_ w: Double, _ h: Double) -> [Piece] {
        let g = h * 0.86
        var p: [Piece] = [circle(w * 0.2, h * 0.11, 44, "#E8ECF5", 0.9), glow(w * 0.2, h * 0.11, 150, "#A9BCFF", 0.2)]
        for (x0, top, x1) in [(0.0, 0.50, 0.18), (0.14, 0.42, 0.34), (0.30, 0.56, 0.47), (0.52, 0.36, 0.70), (0.66, 0.47, 0.84), (0.80, 0.40, 1.0)] {
            p += building(w * x0, h * top, w * x1, g, "#101A3F", lit: "#FFCF7A")
        }
        let x = w * 0.80
        p += [rect(x - 8, h * 0.40, x + 8, g, "#070C1E"), strokeLine(Vec2(x, h * 0.40), Vec2(x - 96, h * 0.42), "#070C1E", 10),
              ell(x - 100, h * 0.44, 22, 12, "#FFE9A8"), glow(x - 100, h * 0.47, 120, "#FFD98A", 0.16), glow(x - 100, h * 0.47, 52, "#FFE9A8", 0.26),
              rect(0, g, w, h, "#0A1233"), rect(0, g, w, g + 8, "#3B4C8C", 0.6),
              ell(x - 100, g + 120, 46, 140, "#FFD98A", 0.1), ell(w * 0.3, g + 150, 120, 16, "#5C7BD6", 0.18), ell(w * 0.55, g + 60, 90, 12, "#5C7BD6", 0.14)]
        return p
    }

    static func sunsetBeach(_ w: Double, _ h: Double) -> [Piece] {
        var p: [Piece] = [glow(w * 0.5, h * 0.58, w * 0.3, "#FFB35C", 0.35), circle(w * 0.5, h * 0.58, w * 0.11, "#FFF0B3"),
                         rect(0, h * 0.64, w, h * 0.82, "#3C8FC9")]
        for k in 0..<6 { p.append(rect(w * 0.1, h * (0.665 + 0.024 * Double(k)), w * 0.9, h * (0.669 + 0.024 * Double(k)), "#8FD0F0", 0.5)) }
        p += [rect(0, h * 0.82, w, h, "#F6DFAE"), rect(0, h * 0.82, w, h * 0.85, "#EBCF9C")]
        let x = w * 0.16, top = Vec2(x + 60, h * 0.38)
        p.append(poly([Vec2(x - 16, h * 0.84), Vec2(x + 10, h * 0.62), Vec2(x + 44, h * 0.44), Vec2(x + 76, h * 0.44), Vec2(x + 40, h * 0.63), Vec2(x + 16, h * 0.84)], "#8B5E34"))
        for (dx, dy) in [(-150.0, -40.0), (-110.0, -90.0), (0.0, -120.0), (120.0, -80.0), (150.0, -20.0), (-40.0, 20.0), (60.0, 10.0)] {
            p.append(poly([top, Vec2(top.x + dx * 0.5, top.y + dy * 0.5 - 26), Vec2(top.x + dx, top.y + dy), Vec2(top.x + dx * 0.5, top.y + dy * 0.5 + 20)], "#2E8B57"))
        }
        p += [circle(top.x - 14, top.y + 22, 12, "#6B4A2B"), circle(top.x + 12, top.y + 26, 12, "#6B4A2B")]
        p += bird(w * 0.3, h * 0.2, 34) + bird(w * 0.37, h * 0.25, 26)
        return p
    }

    static func forest(_ w: Double, _ h: Double) -> [Piece] {
        var p: [Piece] = [poly([Vec2(w * 0.35, 0), Vec2(w * 0.55, 0), Vec2(w * 0.78, h * 0.84), Vec2(w * 0.44, h * 0.84)], "#FFF7C2", 0.09)]
        for x in [0.08, 0.28, 0.5, 0.72, 0.92] { p += pine(w * x, h * 0.84, h * 0.42, "#13553A") }
        p += roundTree(w * 0.14, h * 0.85, h * 0.3, "#1E7A4A") + roundTree(w * 0.86, h * 0.85, h * 0.34, "#1E7A4A")
        p.append(rect(0, h * 0.84, w, h, "#174A2E"))
        for k in 0..<14 {
            let x = w * (0.03 + 0.07 * Double(k))
            p.append(poly([Vec2(x - 16, h * 0.85), Vec2(x, h * (0.85 - 0.022 - 0.01 * Double(k % 3))), Vec2(x + 16, h * 0.85)], "#2F9E5E"))
        }
        let mx = w * 0.24, my = h * 0.86
        p += [rect(mx - 9, my - 26, mx + 9, my, "#F4EBD9"), ell(mx, my - 30, 30, 19, "#E4453A"), circle(mx - 11, my - 36, 5, "#FFFFFF"), circle(mx + 9, my - 28, 4, "#FFFFFF"), circle(mx + 2, my - 42, 3.5, "#FFFFFF")]
        return p
    }

    static func classroom(_ w: Double, _ h: Double) -> [Piece] {
        var p: [Piece] = [rect(0, 0, w, h * 0.70, "#EFE7D2"), rect(0, h * 0.58, w, h * 0.70, "#D9C9A3"), rect(0, h * 0.70, w, h, "#B98A5A")]
        for k in 0..<7 { p.append(rect(0, h * (0.725 + 0.04 * Double(k)), w, h * (0.727 + 0.04 * Double(k)), "#9A6D43", 0.55)) }
        p += [rect(w * 0.09, h * 0.13, w * 0.91, h * 0.46, "#2C5F55", stroke: "#7A5230", width: 10), rect(w * 0.09, h * 0.46, w * 0.91, h * 0.475, "#7A5230"),
              ell(w * 0.5, h * 0.075, 30, 30, "#FFFFFF", 1, stroke: "#333333", 3), strokeLine(Vec2(w * 0.5, h * 0.075), Vec2(w * 0.5, h * 0.075 - 18), "#333333", 3),
              strokeLine(Vec2(w * 0.5, h * 0.075), Vec2(w * 0.5 + 13, h * 0.075 + 4), "#333333", 3)]
        for (y, len) in [(0.20, 0.30), (0.25, 0.42), (0.30, 0.24), (0.36, 0.36)] {
            p.append(rect(w * 0.14, h * y, w * (0.14 + len), h * (y + 0.008), "#F4F1E6", 0.75))
        }
        for y in [0.745, 0.865] {
            for x in [0.06, 0.39, 0.72] {
                let x0 = w * x, y0 = h * y
                var desk = [rect(x0, y0, x0 + w * 0.22, y0 + 18, "#C99B62"), strokeLine(Vec2(x0 + 12, y0 + 18), Vec2(x0 + 12, y0 + 74), "#7A5230", 6),
                            strokeLine(Vec2(x0 + w * 0.22 - 12, y0 + 18), Vec2(x0 + w * 0.22 - 12, y0 + 74), "#7A5230", 6)]
                // The first row of desks stands in front of whoever is in the room.
                if y > 0.8 { desk = desk.map { var q = $0; q.front = true; return q } }
                p += desk
            }
        }
        return p
    }

    static func space(_ w: Double, _ h: Double) -> [Piece] {
        var p: [Piece] = [poly(arcs(w * 0.78, h * 0.17, 92, 20, 0, 360), "#FFE0B0", 0.9)]
        p += [circle(w * 0.78, h * 0.17, 52, "#F2A65A"), circle(w * 0.2, h * 0.30, 30, "#6FD3E0"),
              strokeLine(Vec2(w * 0.55, h * 0.10), Vec2(w * 0.62, h * 0.07), "#FFFFFF", 3, 0.5), circle(w * 0.62, h * 0.07, 7, "#FFFFFF"),
              poly(arcs(w * 0.5, h * 1.10, w * 0.7, h * 0.28, 180, 360) + [Vec2(w * 1.2, h), Vec2(-w * 0.2, h)], "#7C5CB0")]
        for (dx, dy, r) in [(0.12, 0.86, 0.05), (0.3, 0.92, 0.035), (0.72, 0.88, 0.06), (0.55, 0.955, 0.03), (0.88, 0.95, 0.04)] {
            p.append(ell(w * dx, h * dy, w * r, w * r * 0.45, "#66489A"))
        }
        return p
    }

    static func snowScape(_ w: Double, _ h: Double) -> [Piece] {
        var p: [Piece] = [poly([Vec2(0, h * 0.62), Vec2(w * 0.18, h * 0.30), Vec2(w * 0.34, h * 0.52), Vec2(w * 0.5, h * 0.24), Vec2(w * 0.7, h * 0.56), Vec2(w * 0.84, h * 0.36), Vec2(w, h * 0.60), Vec2(w, h * 0.84), Vec2(0, h * 0.84)], "#CFE0F0"),
                         poly([Vec2(w * 0.13, h * 0.36), Vec2(w * 0.18, h * 0.30), Vec2(w * 0.23, h * 0.36), Vec2(w * 0.18, h * 0.345)], "#FFFFFF"),
                         poly([Vec2(w * 0.455, h * 0.30), Vec2(w * 0.5, h * 0.24), Vec2(w * 0.55, h * 0.31), Vec2(w * 0.5, h * 0.29)], "#FFFFFF"),
                         poly([Vec2(w * 0.80, h * 0.41), Vec2(w * 0.84, h * 0.36), Vec2(w * 0.885, h * 0.42)], "#FFFFFF")]
        for x in [0.08, 0.62, 0.80, 0.93] { p += pine(w * x, h * 0.845, h * 0.17, "#2F6B4F", snow: "#FFFFFF") }
        p.append(rect(0, h * 0.84, w, h, "#FFFFFF"))
        let sx = w * 0.22, sy = h * 0.845
        p += [circle(sx, sy - 48, 50, "#FFFFFF", 1), circle(sx, sy - 118, 36, "#FFFFFF"), circle(sx, sy - 174, 26, "#FFFFFF"),
              circle(sx - 9, sy - 182, 3.5, "#2B2B2B"), circle(sx + 9, sy - 182, 3.5, "#2B2B2B"),
              poly([Vec2(sx, sy - 172), Vec2(sx + 26, sy - 166), Vec2(sx, sy - 164)], "#F08C2E"),
              circle(sx, sy - 126, 4, "#2B2B2B"), circle(sx, sy - 106, 4, "#2B2B2B"),
              strokeLine(Vec2(sx - 36, sy - 124), Vec2(sx - 86, sy - 156), "#6B4A2B", 5), strokeLine(Vec2(sx + 36, sy - 124), Vec2(sx + 86, sy - 156), "#6B4A2B", 5)]
        return p
    }

    static func cyberpunk(_ w: Double, _ h: Double) -> [Piece] {
        let g = h * 0.86
        var p: [Piece] = [rect(0, h * 0.22, w, h * 0.26, "#FF2D95", 0.18)]
        for (x0, top, x1, neon) in [(0.0, 0.40, 0.19, "#FF2D95"), (0.16, 0.30, 0.36, "#00F0FF"), (0.33, 0.48, 0.50, "#FFE438"), (0.48, 0.26, 0.69, "#00F0FF"), (0.66, 0.44, 0.83, "#FF2D95"), (0.80, 0.34, 1.0, "#B967FF")] {
            p += building(w * x0, h * top, w * x1, g, "#120A33", lit: "#00F0FF", stroke: neon)
        }
        p += [rect(w * 0.12, h * 0.31, w * 0.31, h * 0.355, "#FF2D95"), glow(w * 0.215, h * 0.333, 110, "#FF2D95", 0.25),
              rect(w * 0.55, h * 0.30, w * 0.615, h * 0.40, "#00F0FF"), glow(w * 0.5825, h * 0.35, 70, "#00F0FF", 0.25),
              rect(0, g, w, h, "#07051C"), rect(0, g, w * 0.31, g + 10, "#FF2D95", 0.5), rect(w * 0.5, g, w * 0.62, g + 10, "#00F0FF", 0.5),
              rect(w * 0.2, h * 0.92, w * 0.7, h * 0.925, "#FF2D95", 0.3), rect(w * 0.45, h * 0.955, w, h * 0.96, "#00F0FF", 0.3)]
        return p
    }

    static func livingRoom(_ w: Double, _ h: Double) -> [Piece] {
        var p: [Piece] = [rect(0, 0, w, h * 0.72, "#F4E6CB"), rect(0, h * 0.52, w, h * 0.72, "#E7D2AC"), rect(0, h * 0.72, w, h, "#A8734B")]
        for k in 0..<6 { p.append(rect(0, h * (0.745 + 0.04 * Double(k)), w, h * (0.747 + 0.04 * Double(k)), "#8A5A38", 0.5)) }
        p += [rect(w * 0.07, h * 0.11, w * 0.41, h * 0.43, "#8FD0F5", stroke: "#FFFFFF", width: 14), circle(w * 0.15, h * 0.19, 26, "#FFE27A")]
        p += cloud(w * 0.32, h * 0.26, 26, "#FFFFFF")
        p += [strokeLine(Vec2(w * 0.24, h * 0.11), Vec2(w * 0.24, h * 0.43), "#FFFFFF", 10), strokeLine(Vec2(w * 0.07, h * 0.27), Vec2(w * 0.41, h * 0.27), "#FFFFFF", 10),
              rect(w * 0.58, h * 0.14, w * 0.80, h * 0.30, "#6FA287", stroke: "#7A5230", width: 10),
              poly([Vec2(w * 0.60, h * 0.285), Vec2(w * 0.67, h * 0.20), Vec2(w * 0.73, h * 0.26), Vec2(w * 0.78, h * 0.285)], "#4F8067"),
              circle(w * 0.755, h * 0.175, 10, "#FFF0B3")]
        p += [Piece(Shapes.roundedRect(Rect(minX: w * 0.52, minY: h * 0.62, maxX: w * 0.93, maxY: h * 0.78), radius: 26), "#C85F4E"),
              Piece(Shapes.roundedRect(Rect(minX: w * 0.50, minY: h * 0.74, maxX: w * 0.95, maxY: h * 0.89), radius: 22), "#D9705F"),
              Piece(Shapes.roundedRect(Rect(minX: w * 0.46, minY: h * 0.68, maxX: w * 0.55, maxY: h * 0.88), radius: 18), "#C85F4E"),
              Piece(Shapes.roundedRect(Rect(minX: w * 0.90, minY: h * 0.68, maxX: w * 0.99, maxY: h * 0.88), radius: 18), "#C85F4E"),
              Piece(Shapes.roundedRect(Rect(minX: w * 0.58, minY: h * 0.66, maxX: w * 0.71, maxY: h * 0.75), radius: 12), "#E8A598"),
              Piece(Shapes.roundedRect(Rect(minX: w * 0.73, minY: h * 0.66, maxX: w * 0.86, maxY: h * 0.75), radius: 12), "#F2C14E")]
        p += [rect(w * 0.925, h * 0.47, w * 0.94, h * 0.74, "#3A3A3A"), rect(w * 0.885, h * 0.735, w * 0.98, h * 0.75, "#3A3A3A"),
              poly([Vec2(w * 0.885, h * 0.50), Vec2(w * 0.98, h * 0.50), Vec2(w * 0.955, h * 0.44), Vec2(w * 0.91, h * 0.44)], "#F2C14E"),
              glow(w * 0.9325, h * 0.52, 120, "#FFE08A", 0.22)]
        p += [poly([Vec2(w * 0.03, h * 0.70), Vec2(w * 0.11, h * 0.70), Vec2(w * 0.095, h * 0.77), Vec2(w * 0.045, h * 0.77)], "#C96F4A"),
              ell(w * 0.07, h * 0.63, 24, 46, "#3E8E5A"), ell(w * 0.03, h * 0.655, 20, 40, "#4FA86A"), ell(w * 0.11, h * 0.655, 20, 40, "#4FA86A"),
              ell(w * 0.5, h * 0.925, w * 0.36, h * 0.05, "#C94F4F", 0.55)]
        return p
    }

    static func stage(_ w: Double, _ h: Double) -> [Piece] {
        var p: [Piece] = [poly([Vec2(w * 0.18, 0), Vec2(w * 0.36, 0), Vec2(w * 0.64, h * 0.86), Vec2(w * 0.30, h * 0.86)], "#FFF4C9", 0.13),
                         poly([Vec2(w * 0.64, 0), Vec2(w * 0.82, 0), Vec2(w * 0.70, h * 0.86), Vec2(w * 0.36, h * 0.86)], "#FFF4C9", 0.13)]
        for sx in [0.0, 1.0] {
            let mirror: (Double) -> Double = { x in sx == 0 ? x : 1 - x }
            p.append(poly([Vec2(w * mirror(0), 0), Vec2(w * mirror(0.2), 0), Vec2(w * mirror(0.17), h * 0.5), Vec2(w * mirror(0.2), h * 0.86), Vec2(w * mirror(0), h * 0.86)], "#B3123F"))
            for k in 1...4 {
                let x = 0.04 * Double(k)
                p.append(strokeLine(Vec2(w * mirror(x), h * 0.09), Vec2(w * mirror(x + 0.012), h * 0.85), "#8E0D32", 7))
            }
        }
        p.append(rect(0, 0, w, h * 0.075, "#B3123F"))
        for k in 0..<10 { p.append(circle(w * (0.05 + 0.1 * Double(k)), h * 0.075, w * 0.05, "#B3123F")) }
        p.append(rect(0, h * 0.86, w, h, "#2A1810"))
        for k in 0..<5 { p.append(rect(w * (0.1 + 0.18 * Double(k)), h * 0.885, w * (0.17 + 0.18 * Double(k)), h * 0.89, "#FFF4C9", 0.1)) }
        return p
    }

    static func candy(_ w: Double, _ h: Double) -> [Piece] {
        var p: [Piece] = [ell(w * 0.25, h * 0.90, w * 0.44, h * 0.21, "#A9E8A0"), ell(w * 0.80, h * 0.92, w * 0.38, h * 0.19, "#8FDB8C")]
        p += cloud(w * 0.2, h * 0.16, 44, "#FFFFFF") + cloud(w * 0.78, h * 0.22, 34, "#FFE3F1")
        for (col, r) in [("#FF5C8A", 1.0), ("#FFD166", 0.86), ("#6FD3E0", 0.72)] {
            p.append(arcStroke(Vec2(w * 0.5, h * 0.86), w * 0.3 * r, h * 0.26 * r, 180, 360, col, 16))
        }
        for (x, col) in [(0.14, "#FF5C8A"), (0.86, "#7B61FF")] {
            let cx = w * x, cy = h * 0.5
            p += [rect(cx - 6, cy, cx + 6, h * 0.86, "#FFFFFF"), circle(cx, cy, 64, col),
                  arcStroke(Vec2(cx, cy), 40, 40, 0, 300, "#FFFFFF", 8, 0.8), arcStroke(Vec2(cx, cy), 20, 20, 120, 420, "#FFFFFF", 7, 0.8)]
        }
        for (x, col) in [(0.3, "#FF9DE2"), (0.62, "#9DE2FF"), (0.46, "#FFE59D")] {
            p.append(Piece(Shapes.roundedRect(Rect(minX: w * x - 34, minY: h * 0.83, maxX: w * x + 34, maxY: h * 0.865), radius: 16), col))
        }
        return p
    }

    static func cityDay(_ w: Double, _ h: Double) -> [Piece] {
        let g = h * 0.86
        var p: [Piece] = [glow(w * 0.14, h * 0.12, 140, "#FFE066", 0.25), circle(w * 0.14, h * 0.12, 44, "#FFE066")]
        p += cloud(w * 0.42, h * 0.1, 40, "#FFFFFF") + cloud(w * 0.8, h * 0.2, 30, "#FFFFFF")
        for (x0, top, x1) in [(0.0, 0.40, 0.15), (0.12, 0.33, 0.28), (0.25, 0.46, 0.42), (0.40, 0.30, 0.56), (0.54, 0.42, 0.72), (0.70, 0.35, 0.86), (0.84, 0.44, 1.0)] {
            p += building(w * x0, h * top, w * x1, g, "#B7CEE6", lit: "#E9F4FF")
        }
        p += [rect(0, g, w, h, "#5D6873"), rect(0, g, w, h * 0.87, "#E8E8E8")]
        for k in 0..<8 { p.append(rect(w * (0.05 + 0.125 * Double(k)), h * 0.93, w * (0.1 + 0.125 * Double(k)), h * 0.936, "#F5E9A8")) }
        p += bird(w * 0.6, h * 0.14, 30) + bird(w * 0.66, h * 0.18, 22)
        return p
    }

    static func nightRoof(_ w: Double, _ h: Double) -> [Piece] {
        var p: [Piece] = [circle(w * 0.78, h * 0.13, 48, "#F2ECCF"), glow(w * 0.78, h * 0.13, 150, "#FFF3C4", 0.18)]
        for (x0, top, x1) in [(0.0, 0.70, 0.13), (0.11, 0.66, 0.24), (0.22, 0.73, 0.37), (0.35, 0.64, 0.5), (0.48, 0.72, 0.62), (0.60, 0.67, 0.76), (0.74, 0.74, 0.88), (0.86, 0.68, 1.0)] {
            p += building(w * x0, h * top, w * x1, h * 0.84, "#0D1636", lit: "#FFD98A")
        }
        p.append(rect(0, h * 0.84, w, h, "#141A2E"))
        p += [rect(0, h * 0.795, w, h * 0.805, "#1E2A4D"), rect(0, h * 0.84, w, h * 0.85, "#1E2A4D")]
        for k in 0...10 { p.append(rect(w * 0.1 * Double(k) - 4, h * 0.795, w * 0.1 * Double(k) + 4, h * 0.84, "#1E2A4D")) }
        let tx = w * 0.82
        p += [rect(tx - 100, h * 0.66, tx + 100, h * 0.80, "#2A3558"), ell(tx, h * 0.66, 100, 20, "#3A4770"),
              strokeLine(Vec2(tx - 80, h * 0.80), Vec2(tx - 80, h * 0.84), "#1E2A4D", 8), strokeLine(Vec2(tx + 80, h * 0.80), Vec2(tx + 80, h * 0.84), "#1E2A4D", 8),
              strokeLine(Vec2(w * 0.14, h * 0.84), Vec2(w * 0.14, h * 0.62), "#1E2A4D", 6), strokeLine(Vec2(w * 0.08, h * 0.68), Vec2(w * 0.2, h * 0.68), "#1E2A4D", 5),
              strokeLine(Vec2(w * 0.1, h * 0.73), Vec2(w * 0.18, h * 0.73), "#1E2A4D", 5)]
        for k in 0..<13 {
            let t = Double(k) / 12
            let x = w * (0.1 + 0.7 * t), y = h * (0.10 + 0.05 * sin(t * .pi))
            p.append(glow(x, y, 16, ["#FFD98A", "#FF8FA3", "#9DE2FF"][k % 3], 0.55))
        }
        return p
    }

    /// Responsive, unanimated key art for the general scene tool and portrait gate.
    /// The widescreen director separates the bay into individually keyframed planes.
    static func lighthouseBay(_ w: Double, _ h: Double) -> [Piece] {
        let x = 0.78 * w, y = 0.38 * h, r = min(w, h) * 0.04
        var p = [glow(w*0.34, h*0.48, 4*r, "#FFD68A", 0.42),
                 circle(w*0.34, h*0.48, 1.77*r, "#FFF0BC"),
                 rect(0, h*0.53, w, h, "#23607B"),
                 poly([Vec2(w*0.48,h*0.58), Vec2(w*0.67,h*0.51), Vec2(x,h*0.50),
                       Vec2(w*0.94,h*0.49),Vec2(w,h*0.45), Vec2(w,h*0.59)], "#203953"),
                 poly([Vec2(x-r*0.64,h*0.53), Vec2(x-r*0.37,y), Vec2(x+r*0.37,y),
                       Vec2(x+r*0.64,h*0.53)], "#FBE5B3"),
                 rect(x-r*0.46, y, x+r*0.46, y+h*0.027, "#DC5751"),
                 rect(x-r*0.53, y+h*0.066, x+r*0.53, y+h*0.089, "#DC5751"),
                 rect(x-r*0.48, y-r, x+r*0.48, y, "#132D49"),
                 rect(x-r*0.33, y-r*0.76, x+r*0.33, y-r*0.16, "#FFF7BB"),
                 poly([Vec2(x-r*0.69,y-r),Vec2(x,y-r*1.5),Vec2(x+r*0.69,y-r)], "#B8434B"),
                 glow(x,y-r*0.5,r*1.9,"#FFC774",0.60)]
        for i in 0..<9 {
            let sy = (0.54 + Double(i) * 0.035) * h
            let width = r * (0.82 + 0.57 * sin(Double(i)*7.3))
            p.append(rect(w*0.34-width, sy, w*0.34+width, sy+r*0.08, "#FFCD81", 0.66))
        }
        p += bird(w*0.54, h*0.28, r*0.7) + bird(w*0.60, h*0.25, r*0.49)
        p += [rect(0,h*0.82,w,h,"#362E44"),rect(0,h*0.82,w,h*0.835,"#D98157")]
        for i in 0...16 {
            let x0 = w*Double(i)/16
            p.append(strokeLine(Vec2(x0, h*0.835), Vec2(x0+(x0-w/2)*0.38, h), "#120F2C", 3))
        }
        return p
    }

    public static let themes: [SceneTheme] = [
        SceneTheme(id: "rain_night", name: "雨夜街道", summary: "亮着窗的楼群、一盏路灯和湿地反光，默认下雨",
                   keywords: ["雨夜街道", "雨夜", "雨街", "下雨的街", "rainy street", "rainy night", "rain night", "rainy city"],
                   sky: ("#060B22", "#243B8A"), weather: "rain", draw: { w, h in SceneComposer.rainNight(w, h) }),
        SceneTheme(id: "sunset_beach", name: "海边日落", summary: "落日、海面波光、沙滩和一棵椰子树",
                   keywords: ["海边", "沙滩", "海滩", "日落海边", "夕阳海滩", "beach", "seaside", "sunset beach"],
                   sky: ("#FF6B5A", "#FFC371"), weather: nil, draw: { w, h in SceneComposer.sunsetBeach(w, h) }),
        SceneTheme(id: "forest", name: "森林", summary: "松林、大树、蘑菇和斜射进来的光，默认萤火",
                   keywords: ["森林", "树林", "林间", "forest", "woods", "jungle", "丛林"],
                   sky: ("#0A3D2C", "#2F8F5B"), weather: "fireflies", draw: { w, h in SceneComposer.forest(w, h) }),
        SceneTheme(id: "classroom", name: "教室", summary: "黑板、时钟、两排课桌和木地板",
                   keywords: ["教室", "课堂", "学校教室", "classroom", "school room", "lecture room"],
                   sky: ("#EFE7D2", "#EFE7D2"), weather: nil, draw: { w, h in SceneComposer.classroom(w, h) }),
        SceneTheme(id: "space", name: "太空", summary: "星球地表、带环行星和彗星，默认满天星",
                   keywords: ["太空", "宇宙", "外太空", "星际", "space", "cosmos", "galaxy", "outer space"],
                   sky: ("#04010F", "#221055"), weather: "stars", draw: { w, h in SceneComposer.space(w, h) }),
        SceneTheme(id: "snow_scape", name: "雪原", summary: "雪山、挂着雪的松树和一个雪人，默认下雪",
                   keywords: ["雪原", "雪山", "雪地", "冰雪", "snowscape", "snow field", "snowy mountain", "winter scene"],
                   sky: ("#A9CFEA", "#F2FAFF"), weather: "snow", draw: { w, h in SceneComposer.snowScape(w, h) }),
        SceneTheme(id: "cyberpunk", name: "赛博朋克", summary: "霓虹楼群、发光招牌和反光街道，默认下雨",
                   keywords: ["赛博朋克", "赛博", "霓虹都市", "霓虹城市", "科幻城市", "cyberpunk", "neon city", "neo city"],
                   sky: ("#16003C", "#4B0F9E"), weather: "rain", draw: { w, h in SceneComposer.cyberpunk(w, h) }),
        SceneTheme(id: "living_room", name: "客厅", summary: "窗户、沙发、落地灯、挂画和一盆绿植",
                   keywords: ["客厅", "房间", "居家", "卧室", "living room", "bedroom", "room interior", "interior"],
                   sky: ("#F4E6CB", "#F4E6CB"), weather: nil, draw: { w, h in SceneComposer.livingRoom(w, h) }),
        SceneTheme(id: "stage", name: "舞台", summary: "红丝绒幕布、追光和反光的木地板，默认飘着微尘",
                   keywords: ["舞台", "剧院", "演出舞台", "剧场", "theater stage", "stage", "theatre", "show stage"],
                   sky: ("#1B0B33", "#55208A"), weather: "fireflies", draw: { w, h in SceneComposer.stage(w, h) }),
        SceneTheme(id: "candy", name: "糖果梦境", summary: "粉色天空、彩虹、棒棒糖和软糖山丘，默认气泡",
                   keywords: ["糖果", "糖果梦境", "甜梦", "梦幻糖果", "candy", "candyland", "candy land", "sweet dream"],
                   sky: ("#FF9DC6", "#FFE3F1"), weather: "bubbles", draw: { w, h in SceneComposer.candy(w, h) }),
        SceneTheme(id: "city_day", name: "城市白天", summary: "蓝天白云、楼房和带斑马线的马路",
                   keywords: ["城市", "城市白天", "白天街道", "街景", "city", "city street", "downtown", "cityscape"],
                   sky: ("#6FBDF5", "#E6F6FF"), weather: nil, draw: { w, h in SceneComposer.cityDay(w, h) }),
        SceneTheme(id: "night_roof", name: "天台夜景", summary: "远处的城市灯火、栏杆、水塔和一串彩灯，默认星空",
                   keywords: ["天台", "屋顶", "天台夜景", "rooftop", "roof garden", "roof top"],
                   sky: ("#050918", "#233B7A"), weather: "stars", draw: { w, h in SceneComposer.nightRoof(w, h) }),
        SceneTheme(id: "lighthouse_bay", name: "灯塔湾", summary: "晚霞下的灯塔、栈桥和海面；宽银幕短片可见归船与掠海的鸥群",
                   keywords: ["灯塔湾", "灯塔", "港湾", "海港", "渔港", "lighthouse bay", "lighthouse", "harbour", "harbor"],
                   sky: ("#303559", "#FFB067"), weather: nil, draw: { w, h in SceneComposer.lighthouseBay(w, h) }),
    ]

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
