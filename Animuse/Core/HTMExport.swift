import Foundation

/// One self-contained HTML file: the picture as SVG, the motion as data sampled from the project's own
/// evaluation (bones, tracks, switches, particles, camera) and a small runtime that skins it, plus the
/// voice track. Any browser plays it, and everything in it stays readable and editable as text.
public enum HTMExport {

    public struct Options {
        public var fps: Int = 30
        /// nil = the project's own loop setting.
        public var loops: Bool?
        public var maxFrames = 1200
        public init(fps: Int = 30, loops: Bool? = nil, maxFrames: Int = 1200) {
            self.fps = fps; self.loops = loops; self.maxFrames = maxFrames
        }
    }

    public static func encode(project: Project, audio: Data?, audioMime: String = "audio/mp4", options: Options = Options()) -> String {
        let fps = max(1, min(60, options.fps))
        let frames = max(2, min(options.maxFrames, Int((project.duration * Double(fps)).rounded(.up)) + 1))
        let renderables = project.sortedLayers.filter { $0.isRenderable }
        let boneIDs = Array(Set(renderables.flatMap { $0.boundBoneIDs })).sorted { $0.uuidString < $1.uuidString }
        let slots: [UUID: Int] = Dictionary(uniqueKeysWithValues: boneIDs.enumerated().map { ($1, $0) })
        let loops = options.loops ?? project.loop
        let W = project.canvasWidth, H = project.canvasHeight

        // ---- Per-frame samples
        var cam: [Double] = []
        var boneFrames: [Double] = []
        var opac: [[Double]] = Array(repeating: [], count: renderables.count)
        /// Per frame one matrix (6 numbers), or for particles one matrix per instance.
        var affines: [[Double]] = Array(repeating: [], count: renderables.count)
        for f in 0..<frames {
            let pose = Pose(project: project, time: min(project.duration, Double(f) / Double(fps)))
            let z = pose.camera.zoom
            cam.append(contentsOf: [z, W / 2 - z * pose.camera.center.x, H / 2 - z * pose.camera.center.y])
            for b in boneIDs {
                let m = pose.skinMatrix(forBone: b)
                boneFrames.append(contentsOf: [m.a, m.b, m.c, m.d, m.tx, m.ty])
            }
            for (i, l) in renderables.enumerated() {
                opac[i].append(pose.effectiveOpacity(l))
                if l.boundBoneIDs.isEmpty {
                    let m = pose.layerTransform[l.id] ?? .identity
                    affines[i].append(contentsOf: [m.a, m.b, m.c, m.d, m.tx, m.ty])
                }
                if l.kind == .particle {
                    for inst in pose.particleTransforms[l.id] ?? [] {
                        let m = inst.transform
                        affines[i].append(contentsOf: [m.a, m.b, m.c, m.d, m.tx, m.ty])
                    }
                }
            }
        }

        // ---- SVG
        var defs: [String] = []
        var body: [String] = []
        var layersJSON: [String] = []
        var counter = 0
        if let g = project.backgroundGradient {
            defs.append(gradientDef("bg", g, bounds: Rect(minX: 0, minY: 0, maxX: W, maxY: H)))
            body.append("<rect width=\"\(n(W))\" height=\"\(n(H))\" fill=\"url(#bg)\"/>")
        } else if !project.transparentBackground {
            body.append("<rect width=\"\(n(W))\" height=\"\(n(H))\" fill=\"#\(hex(project.backgroundHex))\"/>")
        }

        for (i, l) in renderables.enumerated() {
            let id = "L\(i)"
            var attrs = ""
            if let mode = l.blendMode, mode != .normal { attrs += " style=\"mix-blend-mode:\(cssBlend(mode))\"" }
            if let mid = l.maskLayerID, let mask = project.layer(mid), let art = mask.art, !art.shapes.isEmpty {
                counter += 1
                let name = "m\(counter)"
                defs.append("<mask id=\"\(name)\" maskUnits=\"userSpaceOnUse\" x=\"0\" y=\"0\" width=\"\(n(W))\" height=\"\(n(H))\">\(staticArt(art, fill: "#FFFFFF"))</mask>")
                attrs += " mask=\"url(#\(name))\""
            }
            if let e = l.effects, e.isActive {
                counter += 1
                let name = "f\(counter)"
                defs.append(filterDef(name, e))
                attrs += " filter=\"url(#\(name))\""
            }
            var json: [String] = ["\"id\":\"\(id)\"", "\"k\":\"\(kindKey(l))\""]
            var inner = ""
            switch l.kind {
            case .vector:
                inner = vectorArt(l.art ?? VectorArt(shapes: []), layer: l, project: project, slots: slots, id: id, defs: &defs, counter: &counter, json: &json)
            case .text:
                inner = textMarkup(l)
            case .image:
                if let aid = l.assetID, let asset = project.assets.first(where: { $0.id == aid }) {
                    inner = "<image x=\"\(n(l.bounds.minX))\" y=\"\(n(l.bounds.minY))\" width=\"\(n(max(1, l.bounds.width)))\" height=\"\(n(max(1, l.bounds.height)))\" preserveAspectRatio=\"none\" href=\"data:image/png;base64,\(asset.pngBase64)\"/>"
                }
            case .particle:
                if let ps = l.particle {
                    let count = max(1, ps.scatterPoints?.count ?? ps.count)
                    let sprite = PropFactory.particleSprite(kind: ps.kind, colorHex: nil)
                    let base = ps.kind == "rain" ? 70.0 : ps.kind == "snow" ? 60 : ps.kind == "bubbles" ? 90 : ps.kind == "leaves" ? 72 : ps.kind == "petals" ? 56 : 64
                    let k = base / max(1, max(sprite.bounds.width, sprite.bounds.height))
                    let art = VectorArt(shapes: sprite.shapes.map { sh in
                        var c = sh
                        c.commands = VectorArt.transformed(sh.commands, by: AffineTransform.scale(k, k))
                        c.strokeWidth *= k
                        return c
                    })
                    let content = staticArt(art, fill: nil, defs: &defs, counter: &counter)
                    for idx in 0..<count { inner += "<g id=\"\(id)i\(idx)\">\(content)</g>" }
                    json.append("\"pi\":\(count)")
                }
            default:
                continue
            }
            body.append("<g id=\"\(id)\"\(attrs)>\(inner)</g>")

            if l.boundBoneIDs.isEmpty {
                let all = affines[i].flatMap { $0 }
                let identity = all.count == frames * 6 && zip(all, identityMatrix(frames)).allSatisfy { $0.0 == $0.1 }
                if l.kind == .particle {
                    json.append("\"pf\":[" + all.map(n).joined(separator: ",") + "]")
                } else if !identity {
                    json.append("\"m\":[" + all.map(n).joined(separator: ",") + "]")
                }
            }
            if opac[i].contains(where: { abs($0 - 1) > 1e-4 }) { json.append("\"o\":[" + opac[i].map(n).joined(separator: ",") + "]") }
            layersJSON.append("{" + json.joined(separator: ",") + "}")
        }

        let camStatic = stride(from: 3, to: cam.count, by: 3).allSatisfy { cam[$0] == cam[0] && cam[$0 + 1] == cam[1] && cam[$0 + 2] == cam[2] }
        let camIdentity = abs(cam[0] - 1) < 1e-9 && abs(cam[1]) < 1e-9 && abs(cam[2]) < 1e-9
        var data = "{\"fps\":\(fps),\"n\":\(frames),\"d\":\(n(project.duration)),\"loop\":\(loops ? "true" : "false"),\"w\":\(n(W)),\"h\":\(n(H))"
        if !(camStatic && camIdentity) { data += ",\"cam\":[" + cam.map(n).joined(separator: ",") + "]" }
        if !boneIDs.isEmpty { data += ",\"bones\":{\"n\":\(boneIDs.count),\"f\":[" + boneFrames.map(n).joined(separator: ",") + "]}" }
        data += ",\"layers\":[" + layersJSON.joined(separator: ",") + "]}"

        var audioTag = ""
        if let audio, !audio.isEmpty {
            audioTag = "<audio id=\"voice\" preload=\"auto\" src=\"data:\(audioMime);base64,\(audio.base64EncodedString())\"></audio>"
        }
        return """
        <!doctype html>
        <html lang="zh">
        <head>
        <meta charset="utf-8">
        <meta name="viewport" content="width=device-width, initial-scale=1, viewport-fit=cover">
        <title>\(esc(project.name))</title>
        <!-- Made with Animuse. Picture: SVG. Motion: the project's bones and tracks, sampled below and skinned by the script.
             Paths, keyframe data and text can be edited here with any text editor; the file plays in any browser. -->
        <style>
        html,body{margin:0;height:100%;background:#0e0e10;overflow:hidden}
        #wrap{position:fixed;inset:0;display:flex;align-items:center;justify-content:center}
        #stage{width:100%;height:100%;display:block}
        #play{position:fixed;inset:0;display:flex;align-items:center;justify-content:center;background:rgba(0,0,0,.35);color:#fff;font:600 22px -apple-system,system-ui,sans-serif;cursor:pointer;-webkit-tap-highlight-color:transparent}
        #play span{padding:14px 26px;border-radius:999px;background:rgba(255,255,255,.14);backdrop-filter:blur(8px)}
        </style>
        </head>
        <body>
        <div id="wrap">
        <svg id="stage" xmlns="http://www.w3.org/2000/svg" viewBox="0 0 \(n(W)) \(n(H))" preserveAspectRatio="xMidYMid meet">
        <defs>\(defs.joined())</defs>
        <g id="cam">
        \(body.joined())
        </g>
        </svg>
        </div>
        <div id="play"><span>▶ 播放</span></div>
        \(audioTag)
        <script type="application/json" id="animuse-data">\(jsonSafe(data))</script>
        <script>
        \(runtime)
        </script>
        </body>
        </html>
        """
    }

    static func identityMatrix(_ frames: Int) -> [Double] {
        var out: [Double] = []
        out.reserveCapacity(frames * 6)
        for _ in 0..<frames { out.append(contentsOf: [1, 0, 0, 1, 0, 0]) }
        return out
    }

    static func kindKey(_ l: Layer) -> String {
        switch l.kind {
        case .particle: return "p"
        case .text: return "t"
        case .image: return "i"
        default: return "v"
        }
    }

    // MARK: Numbers and colours

    static func n(_ v: Double) -> String {
        let r = (v * 1000).rounded() / 1000
        if r == 0 { return "0" }
        return r == r.rounded() ? String(Int(r)) : String(r)
    }

    static func hex(_ s: String) -> String {
        var t = s.hasPrefix("#") ? String(s.dropFirst()) : s
        if t.count > 6 { t = String(t.prefix(6)) }
        return t.uppercased()
    }

    static func paint(_ s: String, _ attr: String) -> String {
        let a = HexColor.parse(s).a
        return a < 0.999 ? "\(attr)=\"#\(hex(s))\" \(attr)-opacity=\"\(n(a))\"" : "\(attr)=\"#\(hex(s))\""
    }

    static func esc(_ s: String) -> String {
        s.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;").replacingOccurrences(of: "\"", with: "&quot;")
    }

    static func cssBlend(_ mode: BlendMode) -> String {
        switch mode {
        case .multiply: return "multiply"
        case .screen: return "screen"
        case .add: return "plus-lighter"
        case .darken: return "darken"
        case .lighten: return "lighten"
        case .normal: return "normal"
        }
    }

    static func jsonSafe(_ s: String) -> String { s.replacingOccurrences(of: "</", with: "<\\/") }

    // MARK: Geometry

    /// Breaks a path into polylines; curves are sampled by control-polygon length (about one point per 8 units).
    static func flatten(_ cmds: [PathCommand]) -> [[Vec2]] {
        var out: [[Vec2]] = []
        var cur: [Vec2] = []
        var p = Vec2.zero, start = Vec2.zero
        func push(_ q: Vec2) { if cur.isEmpty || cur[cur.count - 1].distance(to: q) > 1e-4 { cur.append(q) }; p = q }
        for c in cmds {
            switch c {
            case .move(let q):
                if cur.count > 1 { out.append(cur) }
                cur = []
                start = q
                push(q)
            case .line(let q):
                push(q)
            case .quad(let c1, let to):
                let steps = max(2, min(32, Int(((p.distance(to: c1) + c1.distance(to: to)) / 8).rounded(.up))))
                for k in 1...steps {
                    let t = Double(k) / Double(steps), u = 1 - t
                    push(Vec2(u * u * p.x + 2 * u * t * c1.x + t * t * to.x, u * u * p.y + 2 * u * t * c1.y + t * t * to.y))
                }
            case .cubic(let c1, let c2, let to):
                let steps = max(2, min(40, Int(((p.distance(to: c1) + c1.distance(to: c2) + c2.distance(to: to)) / 8).rounded(.up))))
                for k in 1...steps {
                    let t = Double(k) / Double(steps), u = 1 - t
                    push(Vec2(u * u * u * p.x + 3 * u * u * t * c1.x + 3 * u * t * t * c2.x + t * t * t * to.x,
                               u * u * u * p.y + 3 * u * u * t * c1.y + 3 * u * t * t * c2.y + t * t * t * to.y))
                }
            case .close:
                if cur.count > 1 {
                    if cur[cur.count - 1].distance(to: start) > 1e-4 { cur.append(start) }
                    out.append(cur)
                }
                cur = []
                p = start
            }
        }
        if cur.count > 1 { out.append(cur) }
        return out
    }

    static func dString(_ line: [Vec2]) -> String {
        "M" + line.map { "\(n($0.x)) \(n($0.y))" }.joined(separator: "L")
    }

    /// Static art (masks, particle sprites): plain paths with gradients.
    static func staticArt(_ art: VectorArt, fill: String?, defs: inout [String], counter: inout Int) -> String {
        var out = ""
        for sh in art.shapes {
            let lines = flatten(sh.commands)
            guard !lines.isEmpty else { continue }
            var a = ""
            if let fill {
                a += " fill=\"\(fill)\" stroke=\"none\""
            } else {
                if let g = sh.gradient {
                    counter += 1
                    let gid = "g\(counter)"
                    defs.append(gradientDef(gid, g, bounds: VectorArt.computeBounds([sh])))
                    a += " fill=\"url(#\(gid))\""
                } else {
                    a += " " + paint(sh.fillHex, "fill")
                }
                if let s = sh.strokeHex, sh.strokeWidth > 0 {
                    a += " " + paint(s, "stroke") + " stroke-width=\"\(n(sh.strokeWidth))\" stroke-linejoin=\"round\" stroke-linecap=\"round\""
                }
                if sh.opacity < 0.999 { a += " opacity=\"\(n(sh.opacity))\"" }
            }
            out += "<path d=\"\(lines.map(dString).joined(separator: " "))\"\(a)/>"
        }
        return out
    }

    static func staticArt(_ art: VectorArt, fill: String?) -> String {
        var defs: [String] = []
        var counter = 0
        return staticArt(art, fill: fill, defs: &defs, counter: &counter)
    }

    /// Vector layer: static paths, or addressable paths plus points / weights when the layer is bound to bones.
    static func vectorArt(_ art: VectorArt, layer: Layer, project: Project, slots: [UUID: Int], id: String,
                          defs: inout [String], counter: inout Int, json: inout [String]) -> String {
        let skinned = !layer.boundBoneIDs.isEmpty
        if !skinned { return staticArt(art, fill: nil, defs: &defs, counter: &counter) }
        let rest = Pose(project: project, time: 0).boneRest
        let lengths = Dictionary(uniqueKeysWithValues: project.bones.map { ($0.id, $0.length) })
        var out = ""
        var points: [Double] = [], indices: [Int] = [], weights: [Double] = [], subpaths: [Int] = [], closed: [Bool] = []
        for sh in art.shapes {
            for line in flatten(sh.commands) {
                var a = ""
                if let g = sh.gradient {
                    counter += 1
                    let gid = "g\(counter)"
                    defs.append(gradientDef(gid, g, bounds: VectorArt.computeBounds([sh])))
                    a += " fill=\"url(#\(gid))\""
                } else {
                    a += " " + paint(sh.fillHex, "fill")
                }
                if let s = sh.strokeHex, sh.strokeWidth > 0 {
                    a += " " + paint(s, "stroke") + " stroke-width=\"\(n(sh.strokeWidth))\" stroke-linejoin=\"round\" stroke-linecap=\"round\""
                }
                if sh.opacity < 0.999 { a += " opacity=\"\(n(sh.opacity))\"" }
                subpaths.append(line.count)
                closed.append(line.count > 2 && line[0].distance(to: line[line.count - 1]) < 1e-4)
                for p in line {
                    let w = MeshBuilder.weights(for: p, bones: layer.boundBoneIDs, mode: layer.bindingMode, rest: rest, lengths: lengths)
                    points.append(contentsOf: [p.x, p.y])
                    for k in 0..<4 {
                        indices.append(k < w.idx.count ? max(0, min(layer.boundBoneIDs.count - 1, w.idx[k])) : 0)
                        weights.append(k < w.w.count ? w.w[k] : 0)
                    }
                }
                out += "<path id=\"\(id)s\(subpaths.count - 1)\" d=\"\(dString(line))\"\(a)/>"
            }
        }
        guard !points.isEmpty else { return out }
        json.append("\"b\":[" + layer.boundBoneIDs.map { String(slots[$0] ?? 0) }.joined(separator: ",") + "]")
        json.append("\"p\":[" + points.map(n).joined(separator: ",") + "]")
        json.append("\"i\":[" + indices.map(String.init).joined(separator: ",") + "]")
        json.append("\"w\":[" + weights.map(n).joined(separator: ",") + "]")
        json.append("\"sp\":[" + subpaths.map(String.init).joined(separator: ",") + "]")
        json.append("\"cl\":[" + closed.map { $0 ? "1" : "0" }.joined(separator: ",") + "]")
        return out
    }

    static func textMarkup(_ l: Layer) -> String {
        guard let t = l.text else { return "" }
        let anchor = t.alignment == "center" ? "middle" : t.alignment == "trailing" ? "end" : "start"
        let x = t.alignment == "center" ? l.bounds.center.x : t.alignment == "trailing" ? l.bounds.maxX : l.bounds.minX
        let y = l.bounds.minY + t.fontSize * 0.9
        var a = " " + paint(t.colorHex, "fill")
        if let s = t.strokeHex, t.strokeWidth > 0 {
            a += " stroke=\"\(hex(s))\" stroke-width=\"\(n(t.strokeWidth * t.fontSize))\" paint-order=\"stroke\" stroke-linejoin=\"round\""
        }
        return "<text x=\"\(n(x))\" y=\"\(n(y))\" font-family=\"-apple-system,system-ui,'PingFang SC','Noto Sans CJK SC',sans-serif\" font-size=\"\(n(t.fontSize))\" font-weight=\"\(t.bold ? 700 : 400)\" text-anchor=\"\(anchor)\" letter-spacing=\"\(n(t.tracking * t.fontSize))\"\(a)>\(esc(t.text.replacingOccurrences(of: "\n", with: " ")))</text>"
    }

    static func gradientDef(_ id: String, _ g: Gradient, bounds: Rect) -> String {
        var x1 = 0.0, y1 = 0.0, x2 = 1.0, y2 = 0.0, cx = 0.5, cy = 0.5, r = 0.5
        var stops: [GradientStop]
        var radial = false
        if let s = g.stops, s.count >= 2 {
            stops = s
            radial = g.isRadial
            x1 = g.start?.x ?? 0; y1 = g.start?.y ?? 0
            x2 = g.end?.x ?? 1; y2 = g.end?.y ?? 0
            cx = g.start?.x ?? 0.5; cy = g.start?.y ?? 0.5
            r = g.radius ?? 0.5
        } else {
            stops = [GradientStop(offset: 0, hex: g.fromHex), GradientStop(offset: 1, hex: g.toHex)]
            // Same axis as the rasteriser: through the centre, half a diagonal each way.
            let w = max(1e-6, bounds.width), h = max(1e-6, bounds.height)
            let L = hypot(w, h) / 2, a = g.angleDeg * Angle.deg2rad
            x1 = 0.5 - cos(a) * L / w; y1 = 0.5 - sin(a) * L / h
            x2 = 0.5 + cos(a) * L / w; y2 = 0.5 + sin(a) * L / h
        }
        let stopMarkup = stops.map { "<stop offset=\"\(n(max(0, min(1, $0.offset))))\" \(paint($0.hex, "stop-color"))/>" }.joined()
        if radial {
            return "<radialGradient id=\"\(id)\" cx=\"\(n(cx))\" cy=\"\(n(cy))\" r=\"\(n(max(0.001, r)))\">\(stopMarkup)</radialGradient>"
        }
        return "<linearGradient id=\"\(id)\" x1=\"\(n(x1))\" y1=\"\(n(y1))\" x2=\"\(n(x2))\" y2=\"\(n(y2))\">\(stopMarkup)</linearGradient>"
    }

    static func filterDef(_ id: String, _ e: LayerEffects) -> String {
        var primitives = ""
        if e.shadow {
            primitives += "<feDropShadow dx=\"\(n(e.shadowOffset.x))\" dy=\"\(n(e.shadowOffset.y))\" stdDeviation=\"\(n(max(0.1, e.shadowBlur / 2)))\" flood-color=\"#\(hex(e.shadowColorHex))\" flood-opacity=\"\(n(min(1, HexColor.parse(e.shadowColorHex).a * 1.4)))\"/>"
        }
        if e.glow {
            primitives += "<feGaussianBlur in=\"SourceGraphic\" stdDeviation=\"\(n(max(0.1, e.glowRadius / 2)))\" result=\"b\"/><feFlood flood-color=\"#\(hex(e.glowColorHex))\" flood-opacity=\"\(n(min(1, HexColor.parse(e.glowColorHex).a * 1.6)))\" result=\"c\"/><feComposite in=\"c\" in2=\"b\" operator=\"in\" result=\"g\"/><feMerge><feMergeNode in=\"g\"/><feMergeNode in=\"SourceGraphic\"/></feMerge>"
        }
        if e.blur > 0 {
            primitives += "<feGaussianBlur stdDeviation=\"\(n(e.blur / 2))\"/>"
        }
        return "<filter id=\"\(id)\" x=\"-40%\" y=\"-40%\" width=\"180%\" height=\"180%\" color-interpolation-filters=\"sRGB\">\(primitives)</filter>"
    }

    // MARK: Runtime

    /// Single quotes only, so the raw-string delimiter `"#` never appears in it.
    static let runtime = #"""
    /*ANIMUSE-RUNTIME-BEGIN*/
    (function () {
      var data = JSON.parse(document.getElementById('animuse-data').textContent);
      var nf = data.n, layers = data.layers, bones = data.bones || null;
      function byId(id) { return document.getElementById(id); }
      for (var i = 0; i < layers.length; i++) (function (L) {
        L.el = byId(L.id);
        if (L.sp) { L.paths = []; for (var s = 0; s < L.sp.length; s++) L.paths.push(byId(L.id + 's' + s)); }
        if (L.pf) { L.inst = []; for (var n = 0; n < L.pi; n++) L.inst.push(byId(L.id + 'i' + n)); }
      })(layers[i]);
      var camEl = byId('cam'), playEl = byId('play'), audio = byId('voice');
      function r(v) { return Math.round(v * 10) / 10; }
      function mat(a, o) { return 'matrix(' + a[o] + ',' + a[o + 1] + ',' + a[o + 2] + ',' + a[o + 3] + ',' + a[o + 4] + ',' + a[o + 5] + ')'; }
      // p' = sum over (up to) four bones of weight * (skin matrix * p)
      function skinPoint(L, pt, bm, bo) {
        var x = 0, y = 0, px = L.p[pt * 2], py = L.p[pt * 2 + 1];
        for (var k = 0; k < 4; k++) {
          var w = L.w[pt * 4 + k];
          if (!w) continue;
          var m = bo + L.b[L.i[pt * 4 + k]] * 6;
          x += w * (bm[m] * px + bm[m + 2] * py + bm[m + 4]);
          y += w * (bm[m + 1] * px + bm[m + 3] * py + bm[m + 5]);
        }
        return [x, y];
      }
      function render(f) {
        f = Math.max(0, Math.min(nf - 1, f));
        if (data.cam) camEl.setAttribute('transform', 'matrix(' + data.cam[f * 3] + ',0,0,' + data.cam[f * 3] + ',' + data.cam[f * 3 + 1] + ',' + data.cam[f * 3 + 2] + ')');
        var bo = bones ? f * bones.n * 6 : 0;
        for (var i = 0; i < layers.length; i++) {
          var L = layers[i];
          if (!L.el) continue;
          if (L.o) L.el.setAttribute('opacity', L.o[f]);
          if (L.sp && bones) {
            var pt = 0;
            for (var s = 0; s < L.sp.length; s++) {
              var q = skinPoint(L, pt, bones.f, bo), str = 'M' + r(q[0]) + ' ' + r(q[1]);
              for (var j = 1; j < L.sp[s]; j++) { pt++; q = skinPoint(L, pt, bones.f, bo); str += 'L' + r(q[0]) + ' ' + r(q[1]); }
              pt++;
              if (L.paths[s]) L.paths[s].setAttribute('d', str + (L.cl && L.cl[s] ? 'Z' : ''));
            }
          } else if (L.m) {
            L.el.setAttribute('transform', mat(L.m, f * 6));
          }
          if (L.pf) {
            var o = f * L.pi * 6;
            for (var n = 0; n < L.pi; n++) if (L.inst[n]) L.inst[n].setAttribute('transform', mat(L.pf, o + n * 6));
          }
        }
      }
      var playing = false, raf = 0, t0 = 0;
      // With a voice track the audio element is the clock, so lip-sync stays glued to the sound.
      function clock() {
        if (audio && !audio.paused && !audio.ended && audio.readyState >= 2) return audio.currentTime;
        return (performance.now() - t0) / 1000;
      }
      function tick() {
        if (!playing) return;
        var t = clock();
        if (t >= data.d) {
          if (data.loop) { start(); return; }
          playing = false;
          render(nf - 1);
          playEl.style.display = 'flex';
          return;
        }
        render(Math.round(t * data.fps));
        raf = requestAnimationFrame(tick);
      }
      function start() {
        playEl.style.display = 'none';
        playing = true;
        if (audio) { try { audio.currentTime = 0; audio.play(); } catch (e) {} }
        t0 = performance.now();
        if (raf) cancelAnimationFrame(raf);
        raf = requestAnimationFrame(tick);
      }
      render(0);
      playEl.addEventListener('click', start);
      document.addEventListener('keydown', function (e) { if (e.key === ' ' || e.key === 'Enter') start(); });
      window.Animuse = { render: render, start: start, data: data };
    })();
    /*ANIMUSE-RUNTIME-END*/
    """#
}
