import Foundation
#if canImport(FoundationXML)
import FoundationXML
#endif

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
        var strictArtwork = false
        /// New static editable art uses true SVG subtree stacking. Reserved/archived pre-feature
        /// source masters can explicitly restore their old import semantics; native documents
        /// already on disk retain their existing tags and never get silently migrated.
        var surfacePainterStack = true
        /// Only a checked native material master supplies these clip → *authored shape* IDs.
        /// Generic static SVG and archived masters never infer a live link from a guessed prefix.
        var liveMaterialTargets: [String:String] = [:]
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
        var lineCap: String?, lineJoin: String?
        var clipID: String?
        var filterID: String?
        var motion: [Motion] = []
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
        var strict = false, invalid = false
        /// When an illustration has rotated or mirrored axes, flattening path
        /// coordinates alone loses objectBoundingBox gradients and stroke widths.
        /// Preserve SVG coordinate systems as ordinary native layer transforms.
        var localArtworkFrames = false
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
        if hasTiming(svg) { return TimedReader().read(svg) }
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
            let n = SVGParser.numbers(in: ns.substring(with: m.range(at: 2)))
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

// MARK: - Declarative SVG profile

extension SVGScene {
    /// Unlike the legacy design-tool reader this profile is transactional:
    /// unknown timelines or unsupported element trees never import as stills.
    static func hasTiming(_ text: String) -> Bool {
        text.range(of: #"<(?:[\w.-]+:)?(?:animate\w*|set)\b"#, options: [.regularExpression, .caseInsensitive]) != nil
    }

    enum ImportError: Error { case invalid }
    final class TimedReader: NSObject, XMLParserDelegate {
        let doc = Document()
        var elements: [String] = []
        var nodes: [Node] = []
        var count = 0, channels = 0, geometry = 0
        let primitives: Set<String> = ["path","circle","ellipse","rect","polygon","polyline","line"]
        let paints: Set<String> = ["fill","stroke","stroke-width","opacity","fill-opacity","stroke-opacity","color"]
        var artOnly = false
        var ids = Set<String>(), fills = Set<String>(), clips = [String]()
        var active: String?
        // Budget *work*, not just XML nodes: static artwork has no animation
        // expansion. Keep the tighter animated limits and byte/depth limits.
        static let stillElementLimit = 4096, stillGeometryLimit = 2048
        func read(_ source: String, artwork:Bool = false, expanded:Bool = false) -> Document {
            artOnly = artwork
            doc.strict = true
            guard source.utf8.count <= 1_048_576, !source.utf8.contains(0),
                  !["<!doctype","<!entity","javascript:","@import"].contains(where: source.lowercased().contains)
            else { doc.invalid = true; return doc }
            // Only static svgArt uses this bounded local shadow-tree expansion.
            // Neither the permissive design-file reader nor the animation reader
            // is used to make an unsupported reference appear to succeed.
            var material = source
            if artwork, !expanded, source.range(of: #"<(?:use|symbol|defs)[\s/>]"#, options:.regularExpression) != nil {
                do {
                    let expanded=try SVGLocalArtworkReuse().expand(source)
                    material=expanded.text; doc.uses=expanded.uses; doc.localArtworkFrames=expanded.uses>0
                    if let trial=expanded.unused {
                        // One separately bounded, discarded materialisation checks
                        // dormant motifs, even when a staged painting has no use
                        // for them yet. No diagnostic shape enters the user's project.
                        let check=TimedReader().read(trial,artwork:true,expanded:true)
                        guard !check.invalid else {throw ImportError.invalid}
                        check.localArtworkFrames=true
                        let b=SVGScene.Builder(doc:check,m:.identity,scale:1,start:0,order:0)
                        _=b.buildRoot(name:"definitions")
                        guard !check.invalid else {throw ImportError.invalid}
                    }
                } catch {
                    if source.range(of: #"<(?:use|symbol)[\s/>]"#,options:.regularExpression) != nil {
                        doc.invalid=true; return doc
                    }
                    // When a baseline (no-use) SVG contains an optional XML namespace
                    // annotation, preserve its pre-existing strict import semantics.
                    // A defs drawing/template that failed validation still cannot pass
                    // this reader's original gradient/clip-only definition grammar.
                    material=source;doc.uses=0;doc.localArtworkFrames=false
                }
            }
            let parser = XMLParser(data: Data(material.utf8))
            parser.delegate = self
            parser.shouldResolveExternalEntities = false
            if !parser.parse() || parser.parserError != nil || !elements.isEmpty || geometry == 0 { doc.invalid = true }
            guard !doc.invalid, fills.allSatisfy({ doc.gradients[$0] != nil }),
                  doc.gradients.values.allSatisfy({ $0.stops.count >= 2 }),
                  doc.clips.values.allSatisfy({ !$0.shapes.isEmpty }) else { doc.invalid = true; return doc }
            var maskBudget = 32_768
            for id in clips {
                guard let clip = doc.clips[id] else { doc.invalid = true; return doc }
                for shape in clip.shapes { maskBudget -= shape.commands.count }
                if maskBudget < 0 { doc.invalid = true; return doc }
            }
            return doc
        }
        func parser(_ parser: XMLParser, didStartElement tag: String, namespaceURI: String?,
                    qualifiedName: String?, attributes a: [String: String]) {
            func reject() { doc.invalid = true; parser.abortParsing() }
            count += 1
            guard count <= (artOnly ? Self.stillElementLimit : 1024), elements.count < 32, a.count <= 60, !doc.invalid,
                  a.keys.allSatisfy({ !$0.lowercased().hasPrefix("on") && !$0.lowercased().hasSuffix("href") }),
                  a.allSatisfy({ key, value in
                      !value.lowercased().contains("url(") || (artOnly && ["style","fill","stroke","clip-path"].contains(key))
                  }) else { reject(); return }
            if artOnly, let id = a["id"], !ids.insert(id).inserted { reject(); return }
            let parent = elements.last
            elements.append(tag)
            if elements.contains("defs") {
                do { try define(tag,in:parent,attrs:a) } catch { reject() }
                return
            }
            if parent == nil {
                guard tag == "svg", count == 1 else { reject(); return }
                if let vb = a["viewBox"] {
                    guard let n = Motion.numbers(vb), n.count == 4, n[2] >= 0.001, n[3] >= 0.001 else { reject(); return }
                    doc.viewBox = Rect(minX:n[0], minY:n[1], maxX:n[0]+n[2], maxY:n[1]+n[3])
                } else if let w = SVGParser.finite(Double(a["width"] ?? "")), let h = SVGParser.finite(Double(a["height"] ?? "")), w >= 0.001, h >= 0.001 {
                    doc.viewBox = Rect(minX:0,minY:0,maxX:w,maxY:h)
                } else { reject(); return }
                nodes = [doc.root]
            } else if tag == "animate" || tag == "animateTransform" {
                guard !artOnly, let target = nodes.last, let parent, parent == "g" || primitives.contains(parent),
                      channels < 128, let item = Motion(tag:tag, attrs:a),
                      !target.motion.contains(where: { $0.name == item.name }) else { reject(); return }
                target.motion.append(item); channels += 1
                return
            } else if ["title","desc"].contains(tag), parent == "svg" || parent == "g" {
                return
            } else if tag != "g" && !primitives.contains(tag) || !(parent == "g" || parent == "svg") {
                reject(); return
            }
            var attrs = a
            if let css = attrs.removeValue(forKey:"style") {
                let props = SVGScene.parseDeclarations(css)
                guard Set(props.keys).isSubset(of:artOnly ? paints.union(["clip-path","stroke-dasharray","stroke-linecap","stroke-linejoin"]) : paints) else { reject(); return }
                attrs.merge(props) { _, new in new }
            }
            for (key,value) in attrs where value.lowercased().contains("url(") {
                guard artOnly, ["fill","stroke","clip-path"].contains(key), Self.fragment(value) != nil else { reject(); return }
            }
            // Serialize only the bounded, inert geometry/paint fields consumed
            // by the shared primitive reader. Never retain markup or URLs.
            let accepted = paints.union(["stroke-dasharray","clip-path","id","data-name","data-role","d","points","transform","x","y","x1","y1","x2","y2","width","height","cx","cy","r","rx","ry"])
            if let dash = attrs["stroke-dasharray"] {
                guard artOnly, primitives.contains(tag),
                      dash == "none" || Self.dashPattern(dash) != nil else { reject(); return }
            }
            if attrs["stroke-dashoffset"] != nil || attrs["pathLength"] != nil || attrs["vector-effect"] != nil {
                reject(); return
            }
            guard !["mask","filter","display","visibility","fill-rule"].contains(where:{ attrs[$0] != nil }),
                  let current = nodes.last else { reject(); return }
            for key in ["x","y","x1","y1","x2","y2","cx","cy","r","rx","ry","stroke-width","opacity","stroke-opacity","fill-opacity"] {
                if let value = attrs[key], SVGParser.finite(Double(value)) == nil { reject(); return }
            }
            if let raw = attrs["clip-path"] {
                guard artOnly, tag != "svg", let id = Self.fragment(raw), clips.count < 128,
                      !nodes.contains(where: { $0.clipID != nil }) else { reject(); return }
                clips.append(id)
            }
            for key in ["fill","stroke","color"] {
                if artOnly, key == "fill", let raw = attrs[key], let id = Self.fragment(raw) {
                    guard tag != "line", tag != "polyline" else { reject(); return }
                    fills.insert(id)
                    continue
                }
                if artOnly, key == "stroke", let raw=attrs[key], let id=Self.fragment(raw) {
                    // Native round stroke mask + editable gradient plane. Composition with another clip
                    // or dashed/filled pen needs a different hierarchy; never discard those effects.
                    guard tag=="path", attrs["fill"]?.lowercased()=="none", attrs["clip-path"]==nil,
                          !nodes.contains(where:{$0.clipID != nil}), attrs["stroke-dasharray"]==nil,
                          (attrs["stroke-linecap"] ?? current.lineCap)=="round",
                          (attrs["stroke-linejoin"] ?? current.lineJoin)=="round" else { reject(); return }
                    fills.insert(id); doc.localArtworkFrames=true; continue
                }
                if let value = attrs[key], !["none","currentcolor"].contains(value.lowercased()),
                   SVGParser.colorHexOptional(value) == nil { reject(); return }
            }
            let required = ["rect":["width","height"],"circle":["r"],"ellipse":["rx","ry"]]
            for key in required[tag] ?? [] {
                guard let value = attrs[key], let n = SVGParser.finite(Double(value)), n > 0 else { reject(); return }
            }
            if tag == "polygon" || tag == "polyline" {
                guard let points = attrs["points"], let n = Motion.numbers(points), n.count.isMultiple(of:2),
                      n.count >= (tag == "polygon" ? 6 : 4) else { reject(); return }
            }
            var text = ""
            for key in attrs.keys.sorted() where accepted.contains(key) {
                guard let value = attrs[key], value.utf8.count <= 65536, !value.contains("\""), !value.contains("'") else { reject(); return }
                text += " \(key)=\"\(value)\""
            }
            if artOnly, let transform=attrs["transform"], !Self.validTransform(transform) { reject(); return }
            let local = SVGParser.transform(from:attrs["transform"])
            if artOnly, abs(local.a*local.d-local.b*local.c) <= 1e-12 { reject(); return }
            if artOnly, local.a < 0 || local.d < 0 || abs(local.b) > 1e-12 || abs(local.c) > 1e-12 || abs(local.a-local.d) > 1e-10 {
                doc.localArtworkFrames = true
            }
            let node = SVGScene.makeNode(attrs:text,counter:count,current:current,local:local)
            guard node.toUser.array.allSatisfy({ $0.isFinite && abs($0) <= 1_000_000 }) else { reject(); return }
            node.seq = count
            node.lineCap = attrs["stroke-linecap"] ?? current.lineCap; node.lineJoin=attrs["stroke-linejoin"] ?? current.lineJoin
            if attrs["stroke-dasharray"] != nil, attrs["stroke-dasharray"] != "none", node.lineCap != "round" { reject(); return }
            if tag == "svg" {
                doc.root.fill = node.fill; doc.root.stroke = node.stroke; doc.root.strokeWidth = node.strokeWidth
                doc.root.lineJoin=node.lineJoin; doc.root.lineCap = node.lineCap; doc.root.local = node.local
                doc.root.color = node.color; doc.root.toUser = node.toUser; doc.root.ownOpacity = node.ownOpacity
                return
            }
            node.parent = current; current.children.append(node); nodes.append(node)
            if tag != "g" {
                geometry += 1
                guard geometry <= (artOnly ? Self.stillGeometryLimit : 512) else { reject(); return }
                node.shapes = [RawShape(tag:tag,attrs:text,local:.identity,text:nil,seq:count)]
            }
        }

        func parser(_ parser: XMLParser, didEndElement tag: String, namespaceURI: String?, qualifiedName: String?) {
            guard elements.popLast() == tag else { doc.invalid = true; parser.abortParsing(); return }
            if elements.contains("defs") {
                if elements.last == "defs" { active = nil }
                return
            }
            if tag == "g" || tag == "svg" || primitives.contains(tag) { _ = nodes.popLast() }
        }
    }

    struct Motion {
        let name: String, kind: String, values: [String], times: [Double]
        let begin: Double, duration: Double, cycles: Int, discrete: Bool, freeze: Bool
        let splines: [[Double]]
        static func clock(_ text: String) -> Double? {
            var s = text.trimmingCharacters(in:.whitespacesAndNewlines), factor = 1.0
            if s.hasSuffix("ms") { factor = 0.001; s.removeLast(2) } else if s.hasSuffix("s") { s.removeLast() }
            guard let v = SVGParser.finite(Double(s)), v >= 0 else { return nil }
            return v * factor
        }
        static func numbers(_ s: String) -> [Double]? {
            let parts = s.split(whereSeparator:{ $0.isWhitespace || $0 == "," })
            let values = parts.compactMap { SVGParser.finite(Double($0)) }
            return parts.count == values.count ? values : nil
        }
        init?(tag: String, attrs a: [String:String]) {
            guard Set(a.keys).isSubset(of:["id","attributeName","attributeType","type","begin","dur","repeatCount","fill","from","to","values","keyTimes","calcMode","keySplines","additive","accumulate"]),
                  (a["additive"] ?? "replace") == "replace", (a["accumulate"] ?? "none") == "none",
                  let attr = a["attributeName"], let start = Self.clock(a["begin"] ?? "0"), let dur = Self.clock(a["dur"] ?? ""), dur >= 0.001,
                  let loops = Int(a["repeatCount"] ?? "1"), (1...50).contains(loops), start + dur * Double(loops) <= 600,
                  ["remove","freeze"].contains(a["fill"] ?? "remove") else { return nil }
            name = attr; begin = start; duration = dur; cycles = loops; freeze = a["fill"] == "freeze"
            kind = a["type"] ?? attr
            if tag == "animateTransform" {
                guard attr == "transform", ["translate","rotate","scale"].contains(kind) else { return nil }
            } else { guard ["opacity","d"].contains(attr), kind == attr else { return nil } }
            let mode = a["calcMode"] ?? "linear"
            guard ["linear","discrete","spline","paced"].contains(mode), !(attr == "d" && mode == "spline") else { return nil }
            discrete = mode == "discrete"
            func list(_ text:String) -> [String] {
                var items = text.components(separatedBy:";").map { $0.trimmingCharacters(in:.whitespacesAndNewlines) }
                if items.last == "" { items.removeLast() }
                return items
            }
            let v = a["values"].map(list) ?? [a["from"] ?? "", a["to"] ?? ""]
            guard (2...128).contains(v.count), !v.contains(""), v.count * loops <= 2048 else { return nil }
            values = v
            let divisor = Double(discrete ? v.count : v.count - 1)
            // SMIL paced timing ignores keyTimes. Measure the translation in
            // SVG user space or distance on the scalar opacity axis.
            var rawTimes = a["keyTimes"].map(list)
            if mode == "paced" {
                guard kind == "translate" || kind == "opacity" else { return nil }
                var total = 0.0, lengths = [Double]()
                var previous: Vec2?
                for token in v {
                    guard let pair = Self.numbers(token), pair.count == 1 ||
                        (kind == "translate" && pair.count == 2) else { return nil }
                    let point = Vec2(pair[0],pair.count == 2 ? pair[1] : 0)
                    if let previous {
                        let gap = point.distance(to:previous)
                        guard gap.isFinite, gap > 0 else { return nil }
                        total += gap
                    }
                    lengths.append(total)
                    previous = point
                }
                guard total.isFinite, total > 0 else { return nil }
                rawTimes = lengths.map { String($0/total) }
            }
            guard rawTimes == nil || rawTimes?.count == v.count else { return nil }
            let keys = rawTimes?.compactMap { SVGParser.finite(Double($0)) } ?? v.indices.map { Double($0) / divisor }
            guard keys.count == v.count, keys.first == 0, (discrete || keys.last == 1),
                  keys.allSatisfy({ (0...1).contains($0) }),
                  zip(keys,keys.dropFirst()).allSatisfy({ ($1 - $0) * dur >= 0.00001 }) else { return nil }
            times = keys
            let rawCurves = a["keySplines"].map(list) ?? []
            let curves = rawCurves.compactMap(Self.numbers)
            guard rawCurves.count == curves.count, mode == "spline" ? curves.count == v.count - 1 : curves.isEmpty,
                  curves.allSatisfy({ $0.count == 4 && $0.allSatisfy { (0...1).contains($0) } }) else { return nil }
            splines = curves
        }
    }
}

// MARK: - In-document paint and clip definitions (static svgArt only)

extension SVGScene.TimedReader {
    /// Fragment-only lookups. Never create URLs, resolve external entities,
    /// follow href chains or evaluate CSS expressions.
    static func fragment(_ raw:String) -> String? {
        guard raw.utf8.count <= 72, raw.hasPrefix("url(#"), raw.hasSuffix(")") else { return nil }
        let id = String(raw.dropFirst(5).dropLast())
        return validIdentifier(id) ? id : nil
    }
    static func validIdentifier(_ id:String) -> Bool {
        (1...64).contains(id.utf8.count) && id.utf8.allSatisfy {
            (65...90).contains($0) || (97...122).contains($0) || (48...57).contains($0) ||
                $0 == 45 || $0 == 46 || $0 == 95
        }
    }
    static func unit(_ raw:String) throws -> Double {
        let t = raw.trimmingCharacters(in:.whitespacesAndNewlines)
        let percent = t.hasSuffix("%")
        guard let n = SVGParser.finite(Double(percent ? String(t.dropLast()) : t)) else { throw SVGScene.ImportError.invalid }
        let result = percent ? n/100 : n
        guard (0...1).contains(result) else { throw SVGScene.ImportError.invalid }
        return result
    }

    /// A generic design-tool reader may discard unrecognized tokens. In an
    /// editable fidelity import an unknown operation must not become identity.
    static func validTransform(_ source:String) -> Bool {
        guard source.utf8.count <= 2048 else { return false }
        let full=source as NSString, whole=NSRange(location:0,length:full.length)
        let gaps=CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn:","))
        var offset=0, count=0
        for hit in transformToken.matches(in:source,range:whole) {
            guard full.substring(with:NSRange(location:offset,length:hit.range.location-offset)).trimmingCharacters(in:gaps).isEmpty else { return false }
            let params=full.substring(with:hit.range(at:2)), body=params as NSString
            let vals=SVGParser.numberRegex.matches(in:params,range:NSRange(location:0,length:body.length))
            var end=0
            for v in vals {
                guard body.substring(with:NSRange(location:end,length:v.range.location-end)).trimmingCharacters(in:gaps).isEmpty,
                      SVGParser.finite(Double(body.substring(with:v.range))) != nil else { return false }
                end=NSMaxRange(v.range)
            }
            guard body.substring(from:end).trimmingCharacters(in:gaps).isEmpty else { return false }
            switch full.substring(with:hit.range(at:1)) {
            case "matrix": guard vals.count==6 else { return false }
            case "translate","scale": guard (1...2).contains(vals.count) else { return false }
            case "rotate": guard vals.count==1 || vals.count==3 else { return false }
            default: return false
            }
            offset=NSMaxRange(hit.range); count+=1
            guard count<=32 else { return false }
        }
        return count>0 && full.substring(from:offset).trimmingCharacters(in:gaps).isEmpty
    }
    static let transformToken = try! NSRegularExpression(pattern: #"([A-Za-z]+)\s*\(([^()]*)\)"#)

    static func dashPattern(_ text:String) -> [Double]? {
        guard let n=SVGScene.Motion.numbers(text), (1...16).contains(n.count),
              n.allSatisfy({ $0 >= 0.1 && $0 <= 16_384 }) else { return nil }
        return n.count.isMultiple(of:2) ? n : n+n
    }

    func define(_ tag:String, in parent:String?, attrs a:[String:String]) throws {
        let error = SVGScene.ImportError.invalid
        guard artOnly, !a.values.contains(where:{ $0.lowercased().contains("url(") }) else { throw error }
        if tag == "defs" {
            guard parent == "svg", a.isEmpty || Set(a.keys) == ["id"] else { throw error }
            return
        }
        if parent == "defs" {
            guard doc.gradients.count + doc.clips.count < 64, let id = a["id"], Self.validIdentifier(id) else { throw error }
            if tag == "clipPath" {
                guard Set(a.keys).isSubset(of:["id","clipPathUnits"]),
                      (a["clipPathUnits"] ?? "userSpaceOnUse") == "userSpaceOnUse" else { throw error }
                active = id; doc.clips[id] = SVGScene.ClipDef()
                return
            }
            guard (a["gradientUnits"] ?? "objectBoundingBox") == "objectBoundingBox",
                  (a["spreadMethod"] ?? "pad") == "pad" else { throw error }
            var g = SVGScene.GradientDef()
            switch tag {
            case "linearGradient":
                guard Set(a.keys).isSubset(of:["id","gradientUnits","spreadMethod","x1","y1","x2","y2"]) else { throw error }
                g.p0 = try Vec2(Self.unit(a["x1"] ?? "0"),Self.unit(a["y1"] ?? "0"))
                g.p1 = try Vec2(Self.unit(a["x2"] ?? "1"),Self.unit(a["y2"] ?? "0"))
                guard g.p0.distance(to:g.p1) >= 0.0001 else { throw error }
            case "radialGradient":
                guard Set(a.keys).isSubset(of:["id","gradientUnits","spreadMethod","cx","cy","r","fx","fy"]) else { throw error }
                g.linear = false
                g.center = try Vec2(Self.unit(a["cx"] ?? "50%"),Self.unit(a["cy"] ?? "50%"))
                g.radius = try Self.unit(a["r"] ?? "50%")
                g.p1 = try Vec2(Self.unit(a["fx"] ?? a["cx"] ?? "50%"),Self.unit(a["fy"] ?? a["cy"] ?? "50%"))
                guard g.radius >= 0.001, g.center.distance(to:g.p1) < g.radius else { throw error }
            default: throw error
            }
            active = id; doc.gradients[id] = g
            return
        }
        guard let id = active else { throw error }
        if tag == "stop", parent == "linearGradient" || parent == "radialGradient" {
            guard var g = doc.gradients[id], g.stops.count < 32,
                  Set(a.keys).isSubset(of:["offset","style","stop-color","stop-opacity","id"]),
                  let position = a["offset"] else { throw error }
            let css = SVGScene.parseDeclarations(a["style"] ?? "")
            guard Set(css.keys).isSubset(of:["stop-color","stop-opacity"]),
                  let hex = SVGParser.colorHexOptional(css["stop-color"] ?? a["stop-color"] ?? "#000000") else { throw error }
            let u = try Self.unit(position)
            guard u >= (g.stops.last?.offset ?? 0) else { throw error }
            let op = try Self.unit(css["stop-opacity"] ?? a["stop-opacity"] ?? "1")
            g.stops.append(GradientStop(offset:u,hex:SVGParser.withAlpha(hex,alpha:op * SVGParser.alpha(of:hex))))
            doc.gradients[id] = g
            return
        }
        guard parent == "clipPath", ["circle","ellipse","rect","polygon","path"].contains(tag),
              var clip = doc.clips[id], clip.shapes.count < 16 else { throw error }
        var fields = ""
        for (k,v) in a {
            guard v.utf8.count <= 32768, !v.contains("\""), !v.contains("'") else { throw error }
            if k == "id" { continue }
            switch (tag,k) {
            case ("path","d"): guard SVGScene.validMorph(v) else { throw error }
            case ("polygon","points"):
                guard let points = SVGScene.Motion.numbers(v), points.count >= 6, points.count.isMultiple(of:2) else { throw error }
            case ("rect","x"), ("rect","y"), ("rect","width"), ("rect","height"),
                 ("circle","cx"), ("circle","cy"), ("circle","r"),
                 ("ellipse","cx"), ("ellipse","cy"), ("ellipse","rx"), ("ellipse","ry"):
                guard let number = SVGParser.finite(Double(v)), !["r","rx","ry","width","height"].contains(k) || number > 0 else { throw error }
            default: throw error
            }
            fields += " \(k)=\"\(v)\""
        }
        let commands = SVGParser.shapeCommands(tag:tag,attrs:fields)
        guard !commands.isEmpty, commands.count <= 4096, commands.last == .close,
              !VectorArt.computeBounds([VectorShape(fillHex:"#FFFFFF",commands:commands)]).isEmpty else { throw error }
        clip.shapes.append(.init(commands:commands,toUser:.identity))
        doc.clips[id] = clip
    }
}

// MARK: - Strict static, local, editable use instances
// Expand a small local definition tree into native import input. Never fetch a
// resource or evaluate CSS. The existing strict reader still validates every
// emitted paint, transform, path, gradient and clip and builds the native layers.
private final class SVGLocalArtworkReuse: NSObject, XMLParserDelegate {
    private final class Element {
        let tag:String, attrs:[String:String]
        var children=[Element]()
        init(_ tag:String,_ attrs:[String:String]) {self.tag=tag; self.attrs=attrs}
    }
    private typealias R=SVGScene.TimedReader
    private let primitives:Set<String>=["path","circle","ellipse","rect","polygon","polyline","line"]
    private let containers:Set<String>=["svg","defs","g","symbol","use","clipPath","linearGradient","radialGradient","stop","title","desc"]
    private var root:Element?, stack=[Element](), ids=Set<String>(), definitions=[String:Element]()
    private var touched=Set<String>(), sourceNodes=0, outNodes=0, outBytes=0, uses=0, clonedDraws=0, result="", prefix="", bad=false
    private var viewportMasks=[String:(id:String, x:Double, y:Double, w:Double, h:Double)](), maskSerial=0
    private let invalid=SVGScene.ImportError.invalid
    private var hasUse=false

    func expand(_ text:String)throws->(text:String,uses:Int,unused:String?) {
        let xml=XMLParser(data:Data(text.utf8))
        xml.delegate=self; xml.shouldResolveExternalEntities=false
        guard xml.parse(),!bad,xml.parserError==nil,stack.isEmpty,let root,root.tag=="svg" else {throw invalid}
        // Keep baseline gradient/clip-only files on their ordinary strict path.
        if definitions.isEmpty, !hasUse {return (text,0,nil)}
        guard !text.contains("__animuse_use_viewport_") else {throw invalid}
        try emit(root,copy:false,chain:[],depth:0)
        let visible=try finish()
        let absent=Set(definitions.keys).subtracting(touched)
        guard !absent.isEmpty else {return (visible,uses,nil)}
        // Independent budget for validation only. This allows building one
        // group at a time against a complete palette and motif library.
        let trial=SVGLocalArtworkReuse()
        trial.root=root; trial.ids=ids; trial.definitions=definitions
        try trial.open("svg",root.attrs,0);trial.prefix=trial.result;trial.result=""
        for d in root.children where d.tag=="defs" {try trial.emit(d,copy:false,chain:[],depth:1)}
        for id in absent.sorted() where !trial.touched.contains(id) {
            var a=["href":"#"+id]
            if let n=definitions[id],n.tag=="symbol",let raw=n.attrs["viewBox"] {
                guard let v=SVGScene.Motion.numbers(raw),v.count==4 else {throw invalid}
                a["width"]=String(v[2]);a["height"]=String(v[3])
            }
            try trial.instance(Element("use",a),copy:false,chain:[],depth:1)
        }
        try trial.put("</svg>")
        return (visible,uses,try trial.finish())
    }
    private func finish()throws->String {
        let body=result;result=prefix
        if !viewportMasks.isEmpty {
            try open("defs",[:],1)
            for m in viewportMasks.values.sorted(by:{$0.id<$1.id}) {
                try open("clipPath",["id":m.id],2)
                try open("rect",["x":String(m.x),"y":String(m.y),"width":String(m.w),"height":String(m.h)],3)
                try put("</rect></clipPath>")
            }
            try put("</defs>")
        }
        result.append(body) // both prefix and body have already been budgeted
        return result
    }

    func parser(_ p:XMLParser,didStartElement tag:String,namespaceURI:String?,qualifiedName:String?,attributes a:[String:String]) {
        func reject(){bad=true;p.abortParsing()}
        sourceNodes+=1
        guard !bad,sourceNodes<=R.stillElementLimit,stack.count<32,a.count<=60,
              containers.contains(tag) || primitives.contains(tag),
              a.allSatisfy({ key,v in
                  if key=="xmlns" {return stack.isEmpty && v=="http://www.w3.org/2000/svg"}
                  if key=="xmlns:xlink" {return stack.isEmpty && v=="http://www.w3.org/1999/xlink"}
                  if key=="xlink:href" {return tag=="use"}
                  return !key.contains(":") && !key.lowercased().hasPrefix("on") &&
                         (!key.lowercased().hasSuffix("href") || (tag=="use" && key=="href"))
              }) else {reject();return}
        if let id=a["id"], !ids.insert(id).inserted {reject();return}
        let n=Element(tag,a)
        if tag=="use" {hasUse=true}
        if let parent=stack.last {
            if parent.tag=="use" {reject();return}
            if parent.tag=="defs" && (tag=="symbol" || tag=="g" || primitives.contains(tag)) {
                guard stack.count==2,definitions.count<64,let id=a["id"],R.validIdentifier(id) else {reject();return}
                definitions[id]=n
            } else if tag=="symbol" {reject();return}
            parent.children.append(n)
        } else {guard root==nil,tag=="svg" else {reject();return};root=n}
        stack.append(n)
    }
    func parser(_ p:XMLParser,didEndElement tag:String,namespaceURI:String?,qualifiedName:String?) {
        guard stack.popLast()?.tag==tag else {bad=true;p.abortParsing();return}
    }
    func parser(_ p:XMLParser,foundCharacters s:String) {
        guard ["title","desc"].contains(stack.last?.tag ?? "") || s.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty else {bad=true;p.abortParsing();return}
    }
    func parser(_ p:XMLParser,foundCDATA data:Data) {bad=true;p.abortParsing()}
    func parser(_ p:XMLParser,foundProcessingInstructionWithTarget target:String,data:String?) {bad=true;p.abortParsing()}

    private func put(_ s:String)throws {outBytes+=s.utf8.count;guard outBytes<=1_048_576 else {throw invalid};result.append(s)}
    private func open(_ tag:String,_ a:[String:String],_ depth:Int)throws {
        outNodes+=1;guard depth<32,outNodes<=R.stillElementLimit else {throw invalid}
        try put("<"+tag)
        for key in a.keys.sorted() {guard let value=a[key] else {throw invalid}
            let escaped=value.replacingOccurrences(of:"&",with:"&amp;").replacingOccurrences(of:"<",with:"&lt;")
                .replacingOccurrences(of:">",with:"&gt;").replacingOccurrences(of:"\"",with:"&quot;")
            try put(" "+key+"=\""+escaped+"\"")
        }
        try put(">")
    }
    private func copied(_ raw:[String:String],_ copy:Bool)->[String:String] {
        var a=raw
        if copy,let id=a.removeValue(forKey:"id"),a["data-name"]==nil {a["data-name"]=id}
        return a
    }
    private func number(_ s:String?,default v:Double=0)throws->Double {
        guard let s else {return v}
        guard s.utf8.count<=64,let n=Double(s),n.isFinite,abs(n)<=1_000_000 else {throw invalid};return n
    }
    private func emit(_ n:Element,copy:Bool,chain:[String],depth:Int)throws {
        if n.tag=="use" {try instance(n,copy:copy,chain:chain,depth:depth);return}
        // For a referenced definition its members must be ordinary art or
        // further local uses, not another viewport, metadata or a defs tree.
        if copy && !(n.tag=="g" || primitives.contains(n.tag)) {throw invalid}
        if (n.tag=="g" || n.tag=="svg") {
            let keys=Set(n.attrs.keys).union(SVGScene.parseDeclarations(n.attrs["style"] ?? "").keys)
            // Do not silently ignore inherited fill-opacity/stroke-opacity:
            // these are distinct from isolated group opacity.
            if !keys.isDisjoint(with:["fill-opacity","stroke-opacity"]) {throw invalid}
        }
        if copy,primitives.contains(n.tag){clonedDraws+=1}
        try open(n.tag,copied(n.attrs,copy),depth)
        if depth==0 {prefix=result;result=""}
        for child in n.children {
            if n.tag=="defs",let id=child.attrs["id"],let def=definitions[id],def===child {continue}
            try emit(child,copy:copy,chain:chain,depth:depth+1)
        }
        try put("</"+n.tag+">")
    }
    private func instance(_ n:Element,copy:Bool,chain:[String],depth:Int)throws {
        uses+=1
        let a=n.attrs, keys:Set<String>=["id","data-name","data-role","href","xlink:href","x","y","width","height","transform","fill","stroke","stroke-width","color","stroke-linecap","stroke-linejoin","opacity"]
        guard uses<=256,chain.count<8,n.children.isEmpty,Set(a.keys).isSubset(of:keys),
              (a["href"]==nil) != (a["xlink:href"]==nil),
              let frag=a["href"] ?? a["xlink:href"],frag.hasPrefix("#") else {throw invalid}
        let id=String(frag.dropFirst())
        guard R.validIdentifier(id),!chain.contains(id),let def=definitions[id] else {throw invalid}
        touched.insert(id)
        if a["xlink:href"] != nil,root?.attrs["xmlns:xlink"] != "http://www.w3.org/1999/xlink" {throw invalid}
        if let op=a["opacity"], !(0...1).contains(try number(op)) {throw invalid}
        let before=clonedDraws
        let x=try number(a["x"]),y=try number(a["y"])
        var outer=copied(a,copy)
        for k in ["href","xlink:href","x","y","width","height"] {outer[k]=nil}
        if outer["id"]==nil,outer["data-name"]==nil {outer["data-name"]=id+" instance"}
        // SVG matrix order: the use's transform operates on the translated
        // instance. Keep the explicit origin/viewport transform in a child,
        // so nested rotations, mirrors and scales do not collapse to shear.
        try open("g",outer,depth)
        let lineage=chain+[id]
        if def.tag=="symbol" {
            try symbol(def,use:a,x:x,y:y,chain:lineage,depth:depth+1)
        } else {
            guard a["width"]==nil,a["height"]==nil else {throw invalid}
            if x != 0 || y != 0 {
                try open("g",["transform":"translate(\(x) \(y))"],depth+1)
                try emit(def,copy:true,chain:lineage,depth:depth+2);try put("</g>")
            } else {try emit(def,copy:true,chain:lineage,depth:depth+1)}
        }
        guard clonedDraws>before else {throw invalid}
        try put("</g>")
    }
    private func viewportMask(x:Double,y:Double,w:Double,h:Double)throws->String {
        let key="\(x):\(y):\(w):\(h)"
        if let m=viewportMasks[key] {return m.id}
        guard viewportMasks.count<32,[x,y,w,h].allSatisfy({$0.isFinite && abs($0)<=1_000_000}),w>0,h>0 else {throw invalid}
        var id:String
        repeat {maskSerial+=1;id="__animuse_use_viewport_\(maskSerial)"} while ids.contains(id)
        viewportMasks[key]=(id,x,y,w,h)
        return id
    }
    private func symbol(_ n:Element,use:[String:String],x:Double,y:Double,chain:[String],depth:Int)throws {
        let a=n.attrs
        let keys:Set<String>=["id","data-name","data-role","viewBox","preserveAspectRatio","overflow","fill","stroke","stroke-width","color","opacity","stroke-linecap","stroke-linejoin"]
        let overflow=a["overflow"] ?? "hidden"
        guard ["hidden","visible"].contains(overflow), Set(a.keys).isSubset(of:keys) else {throw invalid}
        var attrs=copied(a,true)
        for k in ["viewBox","preserveAspectRatio","overflow"] {attrs[k]=nil}
        var dx=x,dy=y,sx=1.0,sy=1.0
        if let vb=a["viewBox"] {
            guard let v=SVGScene.Motion.numbers(vb),v.count==4,v.allSatisfy({abs($0)<=1_000_000}),
                  v[2]>=0.001,v[3]>=0.001, use["width"] != nil,use["height"] != nil else {throw invalid}
            let w=try number(use["width"]),h=try number(use["height"])
            guard w>0,h>0 else {throw invalid}
            sx=w/v[2];sy=h/v[3]
            switch a["preserveAspectRatio"] ?? "xMidYMid meet" {
            case "xMidYMid","xMidYMid meet":
                let s=min(sx,sy);sx=s;sy=s;dx+=(w-v[2]*s)/2;dy+=(h-v[3]*s)/2
            case "none":break
            default:throw invalid
            }
            dx-=v[0]*sx;dy-=v[1]*sy
            // SVG clips to the actual viewing rectangle, INCLUDING the
            // letterbox margin in meet mode, not just to the symbol viewBox.
            if overflow=="hidden" {
                let mask=try viewportMask(x:(x-dx)/sx,y:(y-dy)/sy,w:w/sx,h:h/sy)
                attrs["clip-path"]="url(#"+mask+")"
            }
        } else {guard overflow=="visible",use["width"]==nil,use["height"]==nil,a["preserveAspectRatio"]==nil else {throw invalid}}
        attrs["transform"]="matrix(\(sx) 0 0 \(sy) \(dx) \(dy))"
        try open("g",attrs,depth)
        for child in n.children {try emit(child,copy:true,chain:chain,depth:depth+1)}
        try put("</g>")
    }
}
