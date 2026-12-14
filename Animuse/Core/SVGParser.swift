import Foundation

/// Small dependency-free SVG reader: enough for LLM-generated artwork and simple icons.
/// Supports path (M L H V C S Q T Z, rotated A/a arcs converted to cubic curves), circle, ellipse, rect, polygon,
/// polyline, line, nested <g transform="…">, translate/scale/rotate/matrix/skew, fill/stroke/opacity.
public enum SVGParser {
    public struct Group {
        public var name: String
        public var shapes: [VectorShape]
    }

    public struct Result {
        public var shapes: [VectorShape]
        public var viewBox: Rect
        /// One entry per top-level <g> (named by id / inkscape:label / data-name); ungrouped shapes become single-shape groups.
        public var groups: [Group] = []
    }

    // MARK: Public API

    public static func parse(_ svg: String) -> Result {
        var viewBox = Rect.zero
        if let r = svg.range(of: "viewBox\\s*=\\s*[\"']\\s*([-0-9.eE]+)[ ,]+([-0-9.eE]+)[ ,]+([-0-9.eE]+)[ ,]+([-0-9.eE]+)", options: .regularExpression) {
            let nums = numbers(in: String(svg[r]))
            if nums.count >= 4 { viewBox = Rect(minX: nums[0], minY: nums[1], maxX: nums[0] + nums[2], maxY: nums[1] + nums[3]) }
        }
        if !viewBox.isEmpty && (viewBox.width <= 0 || viewBox.height <= 0 || !viewBox.width.isFinite || !viewBox.height.isFinite) { viewBox = Rect(minX: 0, minY: 0, maxX: 100, maxY: 100) }
        if viewBox.isEmpty {
            var w = 100.0, h = 100.0
            if let a = attribute("width", in: head(svg)) { w = finite(Double(a.filter { $0.isNumber || $0 == "." || $0 == "-" })) ?? 100 }
            if let a = attribute("height", in: head(svg)) { h = finite(Double(a.filter { $0.isNumber || $0 == "." || $0 == "-" })) ?? 100 }
            viewBox = Rect(minX: 0, minY: 0, maxX: w, maxY: h)
        }
        var shapes: [VectorShape] = []
        var groups: [String] = []   // top-level group name per shape
        var stack: [AffineTransform] = [.identity]
        var groupStack: [String] = []
        var groupCounter = 0
        let tagRegex = try! NSRegularExpression(pattern: "<(/?)([a-zA-Z][\\w:-]*)([^>]*)>")
        let ns = svg as NSString
        let matches = tagRegex.matches(in: svg, range: NSRange(location: 0, length: ns.length))
        for m in matches {
            let closing = ns.substring(with: m.range(at: 1)) == "/"
            let tag = ns.substring(with: m.range(at: 2)).lowercased()
            let attrs = ns.substring(with: m.range(at: 3))
            if closing {
                if tag == "g" {
                    if stack.count > 1 { stack.removeLast() }
                    if !groupStack.isEmpty { groupStack.removeLast() }
                }
                continue
            }
            let selfClosing = attrs.hasSuffix("/") || ["path", "circle", "ellipse", "rect", "polygon", "polyline", "line"].contains(tag)
            let local = transform(from: attribute("transform", in: attrs))
            if tag == "g" {
                groupCounter += 1
                let name = attribute("id", in: attrs) ?? attribute("inkscape:label", in: attrs) ?? attribute("data-name", in: attrs) ?? attribute("class", in: attrs) ?? "group\(groupCounter)"
                groupStack.append(name)
                stack.append(stack.last! * local)
                continue
            }
            let m = stack.last! * local
            var cmds = shapeCommands(tag: tag, attrs: attrs)
            cmds = VectorArt.transformed(cmds, by: m)
            guard !cmds.isEmpty else { continue }
            let fill = attribute("fill", in: attrs)
            let stroke = attribute("stroke", in: attrs)
            var opacity = attribute("opacity", in: attrs).flatMap { finite(Double($0)) } ?? 1
            opacity *= attribute("fill-opacity", in: attrs).flatMap { finite(Double($0)) } ?? 1
            var fillHex = colorHex(fill ?? "#000000")
            if opacity < 1 { fillHex = withAlpha(fillHex, alpha: alpha(of: fillHex) * opacity) }
            var strokeHex: String? = colorHexOptional(stroke ?? "none")
            let strokeOpacity = attribute("stroke-opacity", in: attrs).flatMap { finite(Double($0)) } ?? 1
            if let sh = strokeHex, strokeOpacity < 1 { strokeHex = withAlpha(sh, alpha: alpha(of: sh) * strokeOpacity) }
            let width = (attribute("stroke-width", in: attrs).flatMap { finite(Double($0)) } ?? 1) * m.scaleX
            let isLine = tag == "line" || tag == "polyline"
            if fill == "none" || isLine { fillHex = "#00000000" }
            if strokeHex == nil && fillHex == "#00000000" { fillHex = "#000000" }
            shapes.append(VectorShape(fillHex: fillHex, strokeHex: strokeHex, strokeWidth: width, commands: cmds, opacity: 1))
            groups.append(groupStack.first ?? (attribute("id", in: attrs) ?? "shape\(groups.count + 1)"))
            _ = selfClosing
        }
        // Group shapes by their top-level group name, preserving order.
        var order: [String] = []
        var buckets: [String: [VectorShape]] = [:]
        for (i, g) in groups.enumerated() {
            if buckets[g] == nil { order.append(g); buckets[g] = [] }
            buckets[g]!.append(shapes[i])
        }
        let grouped = order.map { Group(name: $0, shapes: buckets[$0] ?? []) }
        return Result(shapes: shapes, viewBox: viewBox, groups: grouped)
    }

    /// One layer per top-level group (or per shape), all sharing one scale so the parts keep their relative positions.
    public static func layers(from svg: String, center: Vec2, size: Double, colorHex: String, order: Int) -> [Layer] {
        let r = parse(svg)
        guard !r.shapes.isEmpty, r.viewBox.width > 0, r.viewBox.height > 0 else { return [] }
        let s = size / max(r.viewBox.width, r.viewBox.height)
        let m = AffineTransform.translation(center) * AffineTransform.scale(s, s) * AffineTransform.translation(-r.viewBox.center)
        var out: [Layer] = []
        for (i, g) in r.groups.enumerated() {
            let transformed = g.shapes.map { sh -> VectorShape in
                var c = sh
                c.commands = VectorArt.transformed(sh.commands, by: m)
                c.strokeWidth *= s
                return c
            }
            let art = VectorArt(shapes: transformed)
            if art.bounds.width < 1 || art.bounds.height < 1 { continue }
            out.append(Layer(name: g.name, kind: .vector, order: order + i * 10, art: art, pivot: art.bounds.center, bounds: art.bounds,
                             bindingMode: .rigid, tags: ["svg", g.name]))
        }
        return out
    }

    /// Scales parsed art so its longest side is `size` and centers it at `center`.
    public static func art(from svg: String, center: Vec2, size: Double) -> VectorArt? {
        let r = parse(svg)
        guard !r.shapes.isEmpty, r.viewBox.width > 0, r.viewBox.height > 0 else { return nil }
        let s = size / max(r.viewBox.width, r.viewBox.height)
        let c = r.viewBox.center
        let m = AffineTransform.translation(center) * AffineTransform.scale(s, s) * AffineTransform.translation(-c)
        let shapes = r.shapes.map { sh -> VectorShape in
            var copy = sh
            copy.commands = VectorArt.transformed(sh.commands, by: m)
            copy.strokeWidth *= s
            return copy
        }
        return VectorArt(shapes: shapes)
    }

    /// Accepts full SVG documents or bare path data ("M0 0 L10 10 Z|M20 20 L30 30").
    public static func art(fromAny text: String, center: Vec2, size: Double, colorHex: String) -> VectorArt? {
        if text.contains("<") {
            return art(from: text, center: center, size: size)
        }
        var shapes: [VectorShape] = []
        for d in text.components(separatedBy: "|") {
            let cmds = pathCommands(from: d)
            guard !cmds.isEmpty else { continue }
            shapes.append(VectorShape(fillHex: colorHex, strokeHex: HexColor.darker(colorHex, 0.35), strokeWidth: 3, commands: cmds))
        }
        guard !shapes.isEmpty else { return nil }
        var art = VectorArt(shapes: shapes)
        let s = size / max(art.bounds.width, art.bounds.height, 1)
        let m = AffineTransform.translation(center) * AffineTransform.scale(s, s) * AffineTransform.translation(-art.bounds.center)
        art.shapes = art.shapes.map { sh in var c = sh; c.commands = VectorArt.transformed(sh.commands, by: m); c.strokeWidth *= s; return c }
        art.bounds = VectorArt.computeBounds(art.shapes)
        return art
    }

    // MARK: Geometry

    static func shapeCommands(tag: String, attrs: String) -> [PathCommand] {
        func num(_ name: String, _ def: Double = 0) -> Double { attribute(name, in: attrs).flatMap { finite(Double($0)) } ?? def }
        switch tag {
        case "circle":
            return Shapes.circle(center: Vec2(num("cx"), num("cy")), r: num("r"))
        case "ellipse":
            return Shapes.ellipse(center: Vec2(num("cx"), num("cy")), rx: num("rx"), ry: num("ry"))
        case "rect":
            let x = num("x"), y = num("y"), w = num("width"), h = num("height")
            let rx = num("rx", num("ry"))
            if rx > 0 { return Shapes.roundedRect(Rect(minX: x, minY: y, maxX: x + w, maxY: y + h), radius: rx) }
            return Shapes.rect(Rect(minX: x, minY: y, maxX: x + w, maxY: y + h))
        case "polygon", "polyline":
            let pts = numbers(in: attribute("points", in: attrs) ?? "").chunked(2).map { Vec2($0[0], $0.count > 1 ? $0[1] : 0) }
            return tag == "polygon" ? Shapes.polygon(pts) : pts.enumerated().map { i, p in i == 0 ? .move(p) : .line(p) }
        case "line":
            return Shapes.line(Vec2(num("x1"), num("y1")), Vec2(num("x2"), num("y2")))
        case "path":
            return pathCommands(from: attribute("d", in: attrs) ?? "")
        default:
            return []
        }
    }

    static func pathCommands(from d: String) -> [PathCommand] {
        var cmds: [PathCommand] = []
        var cur = Vec2.zero, start = Vec2.zero, lastKind: Character = " "
        var lastCubicControl: Vec2? = nil, lastQuadControl: Vec2? = nil
        var tokens = tokenize(d)
        var i = 0
        var cmd: Character = "M"
        func num() -> Double? { guard i < tokens.count, let v = finite(Double(tokens[i])) else { i += 1; return nil }; i += 1; return v }
        // SVG permits adjacent arc flags and the following coordinate: "0115".
        func flag() -> Bool? {
            guard i < tokens.count, let c = tokens[i].first, c == "0" || c == "1" else { return nil }
            if tokens[i].count == 1 { i += 1 } else { tokens[i].removeFirst() }
            return c == "1"
        }
        while i < tokens.count {
            if let c = tokens[i].first, c.isLetter {
                cmd = c; i += 1
                if cmd == "z" || cmd == "Z" { cmds.append(.close); cur = start; lastKind = "Z"; continue }
            }
            let rel = cmd.isLowercase
            func pt(_ x: Double, _ y: Double) -> Vec2 { rel ? Vec2(cur.x + x, cur.y + y) : Vec2(x, y) }
            switch Character(cmd.uppercased()) {
            case "M":
                guard let x = num(), let y = num() else { return cmds }
                cur = pt(x, y); start = cur; cmds.append(.move(cur)); cmd = rel ? "l" : "L"
            case "L":
                guard let x = num(), let y = num() else { return cmds }
                cur = pt(x, y); cmds.append(.line(cur))
            case "H":
                guard let x = num() else { return cmds }
                cur = Vec2(rel ? cur.x + x : x, cur.y); cmds.append(.line(cur))
            case "V":
                guard let y = num() else { return cmds }
                cur = Vec2(cur.x, rel ? cur.y + y : y); cmds.append(.line(cur))
            case "C":
                guard let x1 = num(), let y1 = num(), let x2 = num(), let y2 = num(), let x = num(), let y = num() else { return cmds }
                let c1 = pt(x1, y1), c2 = pt(x2, y2); cur = pt(x, y)
                cmds.append(.cubic(c1: c1, c2: c2, to: cur)); lastCubicControl = c2; lastQuadControl = nil
            case "S":
                guard let x2 = num(), let y2 = num(), let x = num(), let y = num() else { return cmds }
                let c1 = (lastKind == "C" || lastKind == "S") && lastCubicControl != nil ? cur * 2 - lastCubicControl! : cur
                let c2 = pt(x2, y2); cur = pt(x, y)
                cmds.append(.cubic(c1: c1, c2: c2, to: cur)); lastCubicControl = c2; lastQuadControl = nil
            case "Q":
                guard let x1 = num(), let y1 = num(), let x = num(), let y = num() else { return cmds }
                let c1 = pt(x1, y1); cur = pt(x, y)
                cmds.append(.quad(control: c1, to: cur)); lastQuadControl = c1; lastCubicControl = nil
            case "T":
                guard let x = num(), let y = num() else { return cmds }
                let c1 = (lastKind == "Q" || lastKind == "T") && lastQuadControl != nil ? cur * 2 - lastQuadControl! : cur
                cur = pt(x, y)
                cmds.append(.quad(control: c1, to: cur)); lastQuadControl = c1; lastCubicControl = nil
            case "A":
                guard let rx = num(), let ry = num(), let angle = num(), let large = flag(),
                      let sweep = flag(), let x = num(), let y = num() else { return cmds }
                let end = pt(x, y)
                cmds += arc(from: cur, to: end, rx: rx, ry: ry, angle: angle, large: large, sweep: sweep)
                cur = end
            default:
                i += 1
            }
            lastKind = Character(cmd.uppercased())
        }
        return cmds
    }

    /// SVG 2 Appendix B: endpoint parameters to a corrected, rotated ellipse.
    /// At most 45° per cubic; preserve the exact endpoint for the next relative command.
    private static func arc(from a: Vec2, to b: Vec2, rx: Double, ry: Double, angle: Double,
                            large: Bool, sweep: Bool) -> [PathCommand] {
        if a == b { return [] }
        var x = abs(rx), y = abs(ry)
        guard x > 0, y > 0 else { return [.line(b)] }
        let phi = angle.truncatingRemainder(dividingBy: 360) * Angle.deg2rad
        let v = ((a - b) * 0.5).rotated(by: -phi)
        let correction = max(1, hypot(v.x / x, v.y / y))
        x *= correction; y *= correction
        guard x.isFinite, y.isFinite, max(x, y) < 1e9 else { return [.line(b)] }
        let u = Vec2(v.x / x, v.y / y)
        let distance = hypot(u.x, u.y)
        guard distance > 1e-14, distance.isFinite else { return [.line(b)] }
        let factor = (large == sweep ? -1.0 : 1.0) * sqrt(max(0, 1 - distance * distance)) / distance
        let off = Vec2(u.y, -u.x) * factor
        func vector(_ q: Vec2) -> Vec2 { Vec2(q.x * x, q.y * y).rotated(by: phi) }
        let center = (a + b) * 0.5 + vector(off)
        let start = (u - off).angle
        var delta = (-u - off).angle - start
        if sweep && delta < 0 { delta += 2 * .pi }
        if !sweep && delta > 0 { delta -= 2 * .pi }
        guard delta.isFinite else { return [.line(b)] }
        let count = max(1, Int(ceil(abs(delta) * 4 / .pi)))
        let step = delta / Double(count)
        let k = 4.0 / 3.0 * tan(step / 4)
        var output = [PathCommand](), last = a
        for i in 0..<count {
            let t = start + Double(i) * step, end = t + step
            let next = i == count - 1 ? b : center + vector(Vec2(cos(end), sin(end)))
            let c1 = last + vector(Vec2(-sin(t), cos(t))) * k
            let c2 = next - vector(Vec2(-sin(end), cos(end))) * k
            output.append(.cubic(c1: c1, c2: c2, to: next))
            last = next
        }
        return output
    }

    // Parse exponents as part of a number, and only ASCII letters as commands.
    // Calling Character(ch.uppercased()) on arbitrary Unicode can trap.
    static let pathTokens = try! NSRegularExpression(pattern: #"[a-zA-Z]|[-+]?(?:[0-9]+\.?[0-9]*|\.[0-9]+)(?:[eE][-+]?[0-9]+)?"#)
    static func tokenize(_ d: String) -> [String] {
        let ns = d as NSString
        return pathTokens.matches(in: d, range: NSRange(location: 0, length: ns.length)).map {
            ns.substring(with: $0.range)
        }
    }

    /// Every number read from user / LLM-supplied SVG is sanitised: non-finite values are dropped.
    static func finite(_ v: Double?) -> Double? {
        guard let v, v.isFinite, abs(v) < 1e7 else { return nil }
        return v
    }

    static let numberRegex = try! NSRegularExpression(pattern: "[-+]?(?:\\d+\\.?\\d*|\\.\\d+)(?:[eE][-+]?\\d+)?")

    /// Extracts every numeric token (robust to `attr="0 0 200 200"`, commas, exponents and stray letters).
    static func numbers(in s: String) -> [Double] {
        let ns = s as NSString
        return numberRegex.matches(in: s, range: NSRange(location: 0, length: ns.length)).compactMap { finite(Double(ns.substring(with: $0.range))) }
    }

    // MARK: Attributes / colours / transforms

    static func head(_ svg: String) -> String { String(svg.prefix(600)) }

    static func attribute(_ name: String, in attrs: String) -> String? {
        if ["fill", "fill-opacity", "stroke", "stroke-width", "stroke-opacity", "opacity", "color",
            "stop-color", "stop-opacity", "font-size", "font-weight", "text-anchor"].contains(name),
           attrs.contains("style"), let style = attribute("style", in: attrs) {
            for item in style.split(separator: ";").reversed() {
                let pair = item.split(separator: ":", maxSplits: 1)
                if pair.count == 2 && pair[0].trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == name {
                    return pair[1].trimmingCharacters(in: .whitespacesAndNewlines)
                }
            }
        }
        guard let r = attrs.range(of: "(?:^|\\s)\(name)\\s*=\\s*[\"']([^\"']*)[\"']", options: .regularExpression) else { return nil }
        let sub = String(attrs[r])
        guard let q1 = sub.firstIndex(of: "\"") ?? sub.firstIndex(of: "'"), let q2 = sub.lastIndex(of: "\"") ?? sub.lastIndex(of: "'"), q1 < q2 else { return nil }
        return String(sub[sub.index(after: q1)..<q2])
    }

    static let named: [String: String] = ["black": "#000000", "white": "#FFFFFF", "red": "#FF0000", "green": "#008000", "lime": "#00FF00", "blue": "#0000FF", "yellow": "#FFFF00", "orange": "#FFA500", "purple": "#800080", "pink": "#FFC0CB", "gray": "#808080", "grey": "#808080", "brown": "#A52A2A", "cyan": "#00FFFF", "magenta": "#FF00FF", "navy": "#000080", "teal": "#008080", "gold": "#FFD700", "none": "none"]

    static func colorHex(_ raw: String) -> String {
        guard let c = colorHexOptional(raw) else { return "#000000" }
        return c
    }

    static func colorHexOptional(_ raw: String) -> String? {
        let s = raw.trimmingCharacters(in: .whitespaces).lowercased()
        if s == "none" || s.isEmpty { return nil }
        if s.hasPrefix("#") {
            var h = String(s.dropFirst())
            guard h.utf8.allSatisfy({ (48...57).contains($0) || (97...102).contains($0) }) else { return nil }
            if h.count == 3 || h.count == 4 { h = h.map { "\($0)\($0)" }.joined() }
            return h.count == 6 ? "#" + h.uppercased() : (h.count == 8 ? "#" + h.uppercased() : nil)
        }
        if let n = named[s] { return n }
        if s.hasPrefix("rgb"), let a = s.firstIndex(of: "("), let b = s.firstIndex(of: ")"), b > a {
            let parts = s[s.index(after: a)..<b].components(separatedBy: ",").compactMap { finite(Double($0.trimmingCharacters(in: .whitespaces))) }
            if parts.count >= 3 {
                let alpha = parts.count > 3 ? parts[3] : 1
                return HexColor.format(r: parts[0] / 255, g: parts[1] / 255, b: parts[2] / 255, a: alpha > 1 ? alpha / 255 : alpha)
            }
        }
        return nil
    }

    static func alpha(of hex: String) -> Double { HexColor.parse(hex).a }

    static func withAlpha(_ hex: String, alpha: Double) -> String {
        let c = HexColor.parse(hex)
        return HexColor.format(r: c.r, g: c.g, b: c.b, a: max(0, min(1, alpha)))
    }

    static func transform(from text: String?) -> AffineTransform {
        guard let text, !text.isEmpty else { return .identity }
        var m = AffineTransform.identity
        let regex = try! NSRegularExpression(pattern: "([a-zA-Z]+)\\s*\\(([^)]*)\\)")
        let ns = text as NSString
        for r in regex.matches(in: text, range: NSRange(location: 0, length: ns.length)) {
            let op = ns.substring(with: r.range(at: 1)).lowercased()
            let n = numbers(in: ns.substring(with: r.range(at: 2)))
            var t = AffineTransform.identity
            switch op {
            case "translate": t = .translation(Vec2(n.first ?? 0, n.count > 1 ? n[1] : 0))
            case "scale": t = .scale(n.first ?? 1, n.count > 1 ? n[1] : (n.first ?? 1))
            case "rotate":
                let a = (n.first ?? 0) * Angle.deg2rad
                let cx = n.count > 2 ? n[1] : 0, cy = n.count > 2 ? n[2] : 0
                t = AffineTransform.translation(Vec2(cx, cy)) * .rotation(radians: a) * .translation(Vec2(-cx, -cy))
            case "matrix" where n.count >= 6:
                t = AffineTransform(a: n[0], b: n[1], c: n[2], d: n[3], tx: n[4], ty: n[5])
            case "skewx": t = AffineTransform(a: 1, b: 0, c: tan((n.first ?? 0) * Angle.deg2rad), d: 1, tx: 0, ty: 0)
            case "skewy": t = AffineTransform(a: 1, b: tan((n.first ?? 0) * Angle.deg2rad), c: 0, d: 1, tx: 0, ty: 0)
            default: continue
            }
            m = m * t
        }
        return m
    }
}

extension Array where Element == Double {
    func chunked(_ size: Int) -> [[Element]] {
        stride(from: 0, to: count, by: size).map { Array(self[$0..<Swift.min($0 + size, count)]) }
    }
}
