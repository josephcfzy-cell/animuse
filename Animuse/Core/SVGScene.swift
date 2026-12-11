import Foundation

/// Layered, animated SVG import — the shape of output that SVG-generating models and design tools produce:
/// nested groups per part, gradients / `<use>` / clip paths in `<defs>`, CSS keyframes on the groups.
/// Groups become a layer hierarchy, keyframes become tracks, visibility switching becomes Switch layers,
/// and part names / `data-role` become tags so the rig and the chat can target them.
public enum SVGScene {

    public struct Options {
        public var start: Double = 0
        public var center: Vec2 = Vec2(540, 960)
        /// Longest side on the canvas; 0 = fit 90 % of the canvas.
        public var size: Double = 0
        public var makeRig = true
        public var rootName = "svg scene"
        public init() {}
    }

    public struct Summary: Hashable {
        public var layers = 0, tracks = 0, switches = 0, masks = 0, gradients = 0, uses = 0, blurred = 0, texts = 0
        public var rigBones: [String] = []
        public var duration: Double = 0
        public var rootID: UUID?
        public var parts: [String] = []
        public init() {}
    }

    // MARK: Document

    final class Node {
        var name: String
        var rawID: String?
        var role: String?
        var classes: [String] = []
        var local: AffineTransform = .identity
        var toUser: AffineTransform = .identity
        var ownOpacity: Double = 1
        var fill: String?
        var stroke: String?
        var strokeWidth: Double?
        var color: String?
        var clipID: String?
        var filterID: String?
        var shapes: [RawShape] = []
        var children: [Node] = []
        var isDefs = false
        /// Position in the document, so a group's own shapes, its text and its child groups keep their order.
        var seq = 0
        weak var parent: Node?
        init(name: String) { self.name = name }

        /// Product of the `opacity` attributes on this node and its ancestors.
        var chainOpacity: Double {
            var v = ownOpacity
            var p = parent
            var guardCount = 0
            while let n = p, guardCount < 64 { v *= n.ownOpacity; p = n.parent; guardCount += 1 }
            return v
        }

        /// Value of an inherited attribute: the nearest ancestor (or this node) that sets it.
        func inherited(_ key: String) -> String? {
            var cur: Node? = self
            var guardCount = 0
            while let n = cur, guardCount < 64 {
                switch key {
                case "fill": if let v = n.fill { return v }
                case "stroke": if let v = n.stroke { return v }
                case "stroke-width": if let v = n.strokeWidth { return String(v) }
                case "color": if let v = n.color { return v }
                default: break
                }
                cur = n.parent
                guardCount += 1
            }
            return nil
        }
    }

    struct RawShape {
        var tag: String
        var attrs: String
        var local: AffineTransform
        var text: String?
        var seq = 0
    }

    struct GradientDef {
        var linear = true
        var stops: [GradientStop] = []
        var userSpace = false
        var p0 = Vec2(0, 0)
        var p1 = Vec2(1, 0)
        var center = Vec2(0.5, 0.5)
        var radius = 0.5
    }
    struct ClipShape { var commands: [PathCommand]; var toUser: AffineTransform }
    struct ClipDef { var shapes: [ClipShape] = [] }
    struct FilterDef { var blur: Double = 0 }

    struct CSSAnimation {
        var name: String
        var duration: Double = 0
        var delay: Double = 0
        var iterations: Double = 1
        var steps = false
        var easing: Easing = .linear
        var cp1: Vec2?
        var cp2: Vec2?
    }
    struct CSSKeyframe {
        var times: [Double] = []
        var props: [String: String] = [:]
    }

    final class Document {
        let root = Node(name: "svg")
        var viewBox = Rect(minX: 0, minY: 0, maxX: 100, maxY: 100)
        var pixelWidth: Double = 0
        var pixelHeight: Double = 0
        var gradients: [String: GradientDef] = [:]
        var clips: [String: ClipDef] = [:]
        var filters: [String: FilterDef] = [:]
        var symbols: [String: Node] = [:]
        var classRules: [String: [String: String]] = [:]
        var keyframes: [String: [CSSKeyframe]] = [:]
        var uses = 0
        var title: String?
    }

    // MARK: Parsing

    static func parse(_ svg: String) -> Document {
        let doc = Document()
        var text = strip(svg, "<!--", "-->")
        text = strip(text, "<?", "?>")
        text = strip(text, "<![CDATA[", "]]>")

        // Stylesheets are pulled out first so the tag scanner never sees their braces.
        var css = ""
        var cleaned = ""
        var cursor = text.startIndex
        while let a = text.range(of: "<style", range: cursor..<text.endIndex) {
            guard let b = text.range(of: ">", range: a.upperBound..<text.endIndex) else { break }
            guard let e = text.range(of: "</style>", range: b.upperBound..<text.endIndex) else { break }
            css += text[b.upperBound..<e.lowerBound]
            cleaned += text[cursor..<a.lowerBound]
            cursor = e.upperBound
        }
        cleaned += text[cursor...]
        text = cleaned
        parseCSS(css, into: doc)

        // Title / description blocks.
        let metaRegex = regex("<(title|desc|metadata)\\b[^>]*>(.*?)</\\1>")
        let metaNS = text as NSString
        var title: String?
        var rest = ""
        var last = 0
        for m in metaRegex.matches(in: text, range: NSRange(location: 0, length: metaNS.length)) {
            if metaNS.substring(with: m.range(at: 1)) == "title", title == nil {
                title = metaNS.substring(with: m.range(at: 2)).trimmingCharacters(in: .whitespacesAndNewlines)
            }
            rest += metaNS.substring(with: NSRange(location: last, length: m.range.location - last))
            last = m.range.location + m.range.length
        }
        rest += metaNS.substring(from: last)
        doc.title = title
        text = rest

        // <defs> content that is never part of the drawing order.
        let defRegex = regex("<(linearGradient|radialGradient|clipPath|filter)\\b([^>]*)>(.*?)</\\1>")
        let defNS = text as NSString
        var kept = ""
        last = 0
        for m in defRegex.matches(in: text, range: NSRange(location: 0, length: defNS.length)) {
            let kind = defNS.substring(with: m.range(at: 1))
            let attrs = defNS.substring(with: m.range(at: 2))
            let body = defNS.substring(with: m.range(at: 3))
            if kind == "linearGradient" || kind == "radialGradient" {
                parseGradient(kind: kind, attrs: attrs, body: body, into: doc)
            } else if kind == "clipPath" {
                parseClip(attrs: attrs, body: body, into: doc)
            } else {
                parseFilter(attrs: attrs, body: body, into: doc)
            }
            kept += defNS.substring(with: NSRange(location: last, length: m.range.location - last))
            last = m.range.location + m.range.length
        }
        kept += defNS.substring(from: last)
        text = kept

        // Tag scan.
        let ns = text as NSString
        let tagRegex = regex("<(/?)([a-zA-Z][\\w:-]*)([^>]*)>")
        var stack: [Node] = [doc.root]
        var defsDepth = 0
        var skipUntil = 0
        var counter = 0
        var seq = 0
        for m in tagRegex.matches(in: text, range: NSRange(location: 0, length: ns.length)) {
            if m.range.location < skipUntil { continue }
            let isClose = ns.substring(with: m.range(at: 1)) == "/"
            let tag = ns.substring(with: m.range(at: 2)).lowercased()
            let attrs = ns.substring(with: m.range(at: 3))
            if isClose {
                if tag == "g" || tag == "symbol" {
                    if stack.count > 1 {
                        let n = stack.removeLast()
                        if n.isDefs, let id = n.rawID, !id.isEmpty { doc.symbols[id] = n }
                    }
                } else if tag == "defs" {
                    defsDepth = max(0, defsDepth - 1)
                }
                continue
            }
            guard let current = stack.last else { continue }
            let empty = attrs.hasSuffix("/")
            if tag == "svg" {
                if let vb = SVGParser.attribute("viewBox", in: attrs) {
                    let n = SVGParser.numbers(in: vb)
                    if n.count >= 4, n[2] > 0, n[3] > 0 { doc.viewBox = Rect(minX: n[0], minY: n[1], maxX: n[0] + n[2], maxY: n[1] + n[3]) }
                }
                doc.pixelWidth = SVGParser.attribute("width", in: attrs).flatMap { SVGParser.finite(Double($0.filter { $0.isNumber || $0 == "." || $0 == "-" })) } ?? 0
                doc.pixelHeight = SVGParser.attribute("height", in: attrs).flatMap { SVGParser.finite(Double($0.filter { $0.isNumber || $0 == "." || $0 == "-" })) } ?? 0
                continue
            }
            let local = SVGParser.transform(from: SVGParser.attribute("transform", in: attrs))
            switch tag {
            case "defs":
                if !empty { defsDepth += 1 }
            case "g", "symbol":
                if empty { break }
                counter += 1
                seq += 1
                let node = makeNode(attrs: attrs, counter: counter, current: current, local: local)
                node.seq = seq
                node.isDefs = defsDepth > 0 || current.isDefs
                current.children.append(node)
                node.parent = current
                stack.append(node)
            case "use":
                let ref = urlID(SVGParser.attribute("href", in: attrs) ?? SVGParser.attribute("xlink:href", in: attrs))
                guard let id = ref, let sym = doc.symbols[id], !current.isDefs else { break }
                doc.uses += 1
                let x = SVGParser.attribute("x", in: attrs).flatMap { SVGParser.finite(Double($0)) } ?? 0
                let y = SVGParser.attribute("y", in: attrs).flatMap { SVGParser.finite(Double($0)) } ?? 0
                let base = current.toUser * AffineTransform.translation(Vec2(x, y)) * local
                let op = SVGParser.attribute("opacity", in: attrs).flatMap { SVGParser.finite(Double($0)) } ?? 1
                seq += 1
                let clone = cloneTree(sym, base: base, parent: current,
                                      fill: SVGParser.attribute("fill", in: attrs), color: SVGParser.attribute("color", in: attrs), opacity: op)
                clone.seq = seq
                clone.shapes = clone.shapes.map { var r = $0; r.seq = seq; return r }
                current.children.append(clone)
            case "text":
                let start = m.range.location + m.range.length
                let close = ns.range(of: "</text>", options: [], range: NSRange(location: start, length: ns.length - start))
                let end = close.location == NSNotFound ? start : close.location
                let content = plainText(ns.substring(with: NSRange(location: start, length: max(0, end - start))))
                skipUntil = close.location == NSNotFound ? start : close.location + close.length
                if !current.isDefs, !content.isEmpty {
                    seq += 1
                    current.shapes.append(RawShape(tag: "text", attrs: attrs, local: local, text: content, seq: seq))
                }
            case "path", "circle", "ellipse", "rect", "polygon", "polyline", "line":
                // Shapes inside a group that lives in <defs> belong to that reusable group; loose shapes in <defs> are not drawn.
                if !current.isDefs || defsDepth > 0 {
                    seq += 1
                    current.shapes.append(RawShape(tag: tag, attrs: attrs, local: local, text: nil, seq: seq))
                }
            default:
                break
            }
        }
        if doc.viewBox.isEmpty, doc.pixelWidth > 0, doc.pixelHeight > 0 {
            doc.viewBox = Rect(minX: 0, minY: 0, maxX: doc.pixelWidth, maxY: doc.pixelHeight)
        }
        if doc.viewBox.isEmpty || !doc.viewBox.width.isFinite || !doc.viewBox.height.isFinite {
            doc.viewBox = Rect(minX: 0, minY: 0, maxX: 100, maxY: 100)
        }
        return doc
    }

    static func regex(_ pattern: String) -> NSRegularExpression {
        try! NSRegularExpression(pattern: pattern, options: [.dotMatchesLineSeparators])
    }

    static func strip(_ text: String, _ open: String, _ close: String) -> String {
        guard text.contains(open) else { return text }
        var out = ""
        var cursor = text.startIndex
        while let a = text.range(of: open, range: cursor..<text.endIndex) {
            guard let b = text.range(of: close, range: a.upperBound..<text.endIndex) else { break }
            out += text[cursor..<a.lowerBound]
            cursor = b.upperBound
        }
        out += text[cursor...]
        return out
    }

    /// `url(#id)` → `id`.
    static func urlID(_ raw: String?) -> String? {
        guard let raw else { return nil }
        guard let a = raw.firstIndex(of: "#") else { return nil }
        // `url(#id)` in a paint, or a bare `#id` in an href.
        if let b = raw.firstIndex(of: ")"), b > a { return String(raw[raw.index(after: a)..<b]) }
        return String(raw[raw.index(after: a)...]).trimmingCharacters(in: .whitespaces)
    }

    static func plainText(_ s: String) -> String {
        var t = s
        for m in regex("<[^>]*>").matches(in: t, range: NSRange(location: 0, length: (t as NSString).length)).reversed() {
            let ns = t as NSString
            t = ns.replacingCharacters(in: m.range, with: "")
        }
        t = t.replacingOccurrences(of: "&amp;", with: "&").replacingOccurrences(of: "&lt;", with: "<")
            .replacingOccurrences(of: "&gt;", with: ">").replacingOccurrences(of: "&quot;", with: "\"")
            .replacingOccurrences(of: "&apos;", with: "'").replacingOccurrences(of: "&#39;", with: "'")
        return t.components(separatedBy: .whitespacesAndNewlines).filter { !$0.isEmpty }.joined(separator: " ")
    }

    static func makeNode(attrs: String, counter: Int, current: Node, local: AffineTransform) -> Node {
        let idAttr = SVGParser.attribute("id", in: attrs)
        var name = idAttr ?? ""
        if name.isEmpty { name = SVGParser.attribute("data-name", in: attrs) ?? "" }
        if name.isEmpty { name = (SVGParser.attribute("class", in: attrs) ?? "").split(separator: " ").first.map(String.init) ?? "" }
        if name.isEmpty { name = "group\(counter)" }
        let node = Node(name: name)
        node.rawID = idAttr
        node.role = SVGParser.attribute("data-role", in: attrs)
        node.classes = (SVGParser.attribute("class", in: attrs) ?? "").split(whereSeparator: { $0.isWhitespace }).map(String.init)
        node.local = local
        node.toUser = current.toUser * local
        node.ownOpacity = SVGParser.attribute("opacity", in: attrs).flatMap { SVGParser.finite(Double($0)) } ?? 1
        node.fill = SVGParser.attribute("fill", in: attrs)
        node.stroke = SVGParser.attribute("stroke", in: attrs)
        node.strokeWidth = SVGParser.attribute("stroke-width", in: attrs).flatMap { SVGParser.finite(Double($0)) }
        node.color = SVGParser.attribute("color", in: attrs)
        node.clipID = urlID(SVGParser.attribute("clip-path", in: attrs))
        node.filterID = urlID(SVGParser.attribute("filter", in: attrs))
        return node
    }

    /// Deep copy of a `<defs>` group placed under a new base transform (for `<use>`).
    static func cloneTree(_ src: Node, base: AffineTransform, parent: Node, fill: String?, color: String?, opacity: Double) -> Node {
        let n = Node(name: src.name)
        n.role = src.role
        n.classes = src.classes
        n.local = src.local
        n.toUser = base * src.local
        n.ownOpacity = src.ownOpacity * opacity
        n.fill = src.fill ?? fill
        n.stroke = src.stroke
        n.strokeWidth = src.strokeWidth
        n.color = src.color ?? color
        n.clipID = src.clipID
        n.filterID = src.filterID
        n.shapes = src.shapes
        n.parent = parent
        n.children = src.children.map { cloneTree($0, base: n.toUser, parent: n, fill: nil, color: nil, opacity: 1) }
        return n
    }

    static func parseGradient(kind: String, attrs: String, body: String, into doc: Document) {
        guard let id = SVGParser.attribute("id", in: attrs), !id.isEmpty else { return }
        var g = GradientDef()
        g.linear = kind == "linearGradient"
        g.userSpace = (SVGParser.attribute("gradientUnits", in: attrs) ?? "") == "userSpaceOnUse"
        func n(_ key: String, _ def: Double) -> Double { SVGParser.attribute(key, in: attrs).flatMap { SVGParser.finite(Double($0)) } ?? def }
        g.p0 = Vec2(n("x1", 0), n("y1", 0))
        g.p1 = Vec2(n("x2", 1), n("y2", 0))
        g.center = Vec2(n("cx", 0.5), n("cy", 0.5))
        g.radius = n("r", 0.5)
        let ns = body as NSString
        for m in regex("<stop\\b([^>]*)>").matches(in: body, range: NSRange(location: 0, length: ns.length)) {
            let a = ns.substring(with: m.range(at: 1))
            var offset = 0.0
            if var o = SVGParser.attribute("offset", in: a) {
                if o.hasSuffix("%") { o.removeLast() }
                if let v = SVGParser.finite(Double(o)) { offset = v > 1 ? v / 100 : v }
            }
            let hex = SVGParser.colorHex(SVGParser.attribute("stop-color", in: a) ?? "#000000")
            let op = SVGParser.attribute("stop-opacity", in: a).flatMap { SVGParser.finite(Double($0)) } ?? 1
            g.stops.append(GradientStop(offset: max(0, min(1, offset)), hex: op < 1 ? SVGParser.withAlpha(hex, alpha: SVGParser.alpha(of: hex) * op) : hex))
        }
        if g.stops.count >= 2 { doc.gradients[id] = g }
    }

    static func parseClip(attrs: String, body: String, into doc: Document) {
        guard let id = SVGParser.attribute("id", in: attrs), !id.isEmpty else { return }
        var clip = ClipDef()
        let ns = body as NSString
        for m in regex("<(path|rect|circle|ellipse|polygon|polyline)\\b([^>]*)>").matches(in: body, range: NSRange(location: 0, length: ns.length)) {
            let tag = ns.substring(with: m.range(at: 1))
            let a = ns.substring(with: m.range(at: 2))
            let cmds = SVGParser.shapeCommands(tag: tag, attrs: a)
            guard !cmds.isEmpty else { continue }
            clip.shapes.append(ClipShape(commands: cmds, toUser: SVGParser.transform(from: SVGParser.attribute("transform", in: a))))
        }
        if !clip.shapes.isEmpty { doc.clips[id] = clip }
    }

    static func parseFilter(attrs: String, body: String, into doc: Document) {
        guard let id = SVGParser.attribute("id", in: attrs), !id.isEmpty else { return }
        var blur = 0.0
        let ns = body as NSString
        for m in regex("<feGaussianBlur\\b([^>]*)>").matches(in: body, range: NSRange(location: 0, length: ns.length)) {
            if let decl = SVGParser.attribute("stdDeviation", in: ns.substring(with: m.range(at: 1))) {
                blur = max(blur, SVGParser.numbers(in: decl).first ?? 0)
            }
        }
        doc.filters[id] = FilterDef(blur: blur)
    }

    // MARK: CSS

    static func parseCSS(_ css: String, into doc: Document) {
        var rest = css
        let kfRegex = regex("@keyframes\\s+([\\w-]+)\\s*\\{")
        while true {
            let ns = rest as NSString
            guard let m = kfRegex.firstMatch(in: rest, range: NSRange(location: 0, length: ns.length)) else { break }
            let name = ns.substring(with: m.range(at: 1))
            let open = m.range.location + m.range.length - 1
            var depth = 0
            var end = ns.length - 1
            var i = open
            while i < ns.length {
                let ch = ns.character(at: i)
                if ch == 123 { depth += 1 } else if ch == 125 {
                    depth -= 1
                    if depth == 0 { end = i; break }
                }
                i += 1
            }
            let bodyStart = m.range.location + m.range.length
            let body = ns.substring(with: NSRange(location: bodyStart, length: max(0, end - bodyStart)))
            doc.keyframes[name] = parseKeyframeBlocks(body)
            rest = ns.replacingCharacters(in: NSRange(location: m.range.location, length: end - m.range.location + 1), with: "")
        }
        let ns = rest as NSString
        for m in regex("([^{}]+)\\{([^{}]*)\\}").matches(in: rest, range: NSRange(location: 0, length: ns.length)) {
            let props = parseDeclarations(ns.substring(with: m.range(at: 2)))
            guard !props.isEmpty else { continue }
            for sel in ns.substring(with: m.range(at: 1)).split(separator: ",") {
                let s = sel.trimmingCharacters(in: .whitespacesAndNewlines)
                guard s.hasPrefix(".") else { continue }
                let c = String(s.dropFirst())
                var rule = doc.classRules[c] ?? [:]
                for (k, v) in props { rule[k] = v }
                doc.classRules[c] = rule
            }
        }
    }

    static func parseKeyframeBlocks(_ body: String) -> [CSSKeyframe] {
        var out: [CSSKeyframe] = []
        let ns = body as NSString
        for m in regex("([^{}]+)\\{([^{}]*)\\}").matches(in: body, range: NSRange(location: 0, length: ns.length)) {
            var times: [Double] = []
            for sel in ns.substring(with: m.range(at: 1)).split(separator: ",") {
                let s = sel.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                if s == "from" { times.append(0); continue }
                if s == "to" { times.append(100); continue }
                var v = s
                if v.hasSuffix("%") { v.removeLast() }
                if let t = SVGParser.finite(Double(v)) { times.append(t) }
            }
            let props = parseDeclarations(ns.substring(with: m.range(at: 2)))
            guard !times.isEmpty, !props.isEmpty else { continue }
            out.append(CSSKeyframe(times: times, props: props))
        }
        return out
    }

    static func parseDeclarations(_ body: String) -> [String: String] {
        var out: [String: String] = [:]
        for part in body.split(separator: ";") {
            guard let c = part.firstIndex(of: ":") else { continue }
            let k = part[..<c].trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            let v = part[part.index(after: c)...].trimmingCharacters(in: .whitespacesAndNewlines)
            if !k.isEmpty, !v.isEmpty { out[k] = v }
        }
        return out
    }

    /// `kf_body 5s linear forwards`, `kf_a 2s steps(1,end) forwards`, `kf_b 3s ease-in-out 0.5s 3 both`, `kf_c 4s cubic-bezier(.2,.8,.2,1) infinite`.
    static func parseAnimation(_ decl: String) -> CSSAnimation? {
        var toks: [String] = []
        let ns = decl as NSString
        var last = 0
        for m in regex("\\S+\\(.*?\\)").matches(in: decl, range: NSRange(location: 0, length: ns.length)) {
            let before = ns.substring(with: NSRange(location: last, length: m.range.location - last))
            toks += before.split(whereSeparator: { $0.isWhitespace }).map(String.init)
            toks.append(ns.substring(with: m.range))
            last = m.range.location + m.range.length
        }
        toks += ns.substring(from: last).split(whereSeparator: { $0.isWhitespace }).map(String.init)
        var a = CSSAnimation(name: "")
        var times: [Double] = []
        for tok in toks {
            let t = tok.lowercased()
            if t.hasPrefix("steps(") { a.steps = true; continue }
            if t.hasPrefix("cubic-bezier(") {
                let nums = SVGParser.numbers(in: t)
                if nums.count >= 4 {
                    a.easing = .bezier
                    a.cp1 = Vec2(max(0, min(1, nums[0])), nums[1])
                    a.cp2 = Vec2(max(0, min(1, nums[2])), nums[3])
                }
                continue
            }
            if t == "infinite" { a.iterations = 50; continue }
            switch t {
            case "linear": a.easing = .linear
            case "ease", "ease-in-out": a.easing = .easeInOut
            case "ease-in": a.easing = .easeIn
            case "ease-out": a.easing = .easeOut
            case "step-start", "step-end": a.steps = true
            case "forwards", "both", "backwards", "none", "normal", "alternate", "reverse", "alternate-reverse", "running", "paused": break
            default:
                var number = t
                var isTime = false
                if number.hasSuffix("ms") { number.removeLast(2); isTime = true } else if number.hasSuffix("s") { number.removeLast(); isTime = true }
                if let v = SVGParser.finite(Double(number)) {
                    if isTime { times.append(t.hasSuffix("ms") ? v / 1000 : v) } else { a.iterations = max(1, min(50, v.rounded())) }
                } else if a.name.isEmpty {
                    a.name = tok
                }
            }
        }
        if times.count >= 1 { a.duration = times[0] }
        if times.count >= 2 { a.delay = times[1] }
        guard !a.name.isEmpty else { return nil }
        return a
    }

    /// `translate(12px, -5px) rotate(-12deg) scale(1.2)` → translation, rotation and scale.
    public static func parseTransform(_ decl: String) -> (x: Double, y: Double, rotation: Double, sx: Double, sy: Double) {
        var v = (x: 0.0, y: 0.0, rotation: 0.0, sx: 1.0, sy: 1.0)
        let ns = decl as NSString
        for m in regex("([a-zA-Z]+)\\s*\\(([^)]*)\\)").matches(in: decl, range: NSRange(location: 0, length: ns.length)) {
            let op = ns.substring(with: m.range(at: 1)).lowercased()
            var n = SVGParser.numbers(in: ns.substring(with: m.range(at: 2)))
            if n.isEmpty { continue }
            switch op {
            case "translate": v.x += n[0]; v.y += n.count > 1 ? n[1] : 0
            case "rotate": v.rotation += n[0]
            case "scale":
                let a = n[0]
                let b = n.count > 1 ? n[1] : a
                v.sx *= a
                v.sy *= b
            case "scalex": v.sx *= n[0]
            case "scaley": v.sy *= n[0]
            case "matrix" where n.count >= 4:
                v.sx *= (n[0] * n[0] + n[1] * n[1]).squareRoot()
                v.sy *= (n[2] * n[2] + n[3] * n[3]).squareRoot()
                if n.count >= 6 { v.x += n[4]; v.y += n[5] }
                v.rotation += atan2(n[1], n[0]) * Angle.rad2deg
            default: break
            }
        }
        return v
    }
}
