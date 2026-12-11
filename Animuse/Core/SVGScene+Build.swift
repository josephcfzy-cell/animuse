import Foundation

// MARK: - Building the project

extension SVGScene {

    /// Brings an SVG in as a layered scene; when it carries CSS keyframes the layers get tracks,
    /// stepped visibility becomes Switch layers and semantically named parts get a rig.
    @discardableResult
    public static func load(_ svg: String, into project: inout Project, options: Options = Options()) -> Summary {
        let doc = parse(svg)
        var opts = options
        if let t = doc.title, !t.isEmpty, options.rootName == "svg scene" { opts.rootName = t }
        let vb = doc.viewBox
        let fit = opts.size > 0 ? opts.size : min(project.canvasWidth, project.canvasHeight) * 0.9
        let s = max(1e-6, fit / max(vb.width, vb.height))
        let m = AffineTransform.translation(opts.center) * AffineTransform.scale(s, s) * AffineTransform.translation(-vb.center)
        let b = Builder(doc: doc, m: m, scale: s, start: options.start, order: project.maxOrder + 10)
        let root = b.buildRoot(name: opts.rootName)
        b.renumber(from: root)
        if options.makeRig { b.makeRig() }
        project.layers.append(contentsOf: b.layers)
        project.bones.append(contentsOf: b.bones)
        var summary = b.summary
        summary.layers = b.layers.count
        summary.rootID = root
        summary.duration = b.clipEnd
        summary.uses = doc.uses
        if b.clipEnd > project.duration {
            let fps = Double(max(1, project.fps))
            project.duration = ((b.clipEnd + 0.05) * fps).rounded(.up) / fps
        }
        return summary
    }

    /// Names of the parts a document is made of (top-level groups), without touching any project.
    public static func parts(of svg: String) -> [String] {
        parse(svg).root.children.filter { !$0.isDefs }.map { $0.name }
    }

    final class Builder {
        let doc: Document
        let m: AffineTransform
        let scale: Double
        let start: Double
        var order: Int
        var layers: [Layer] = []
        var clipEnd: Double = 0
        var summary = Summary()
        var nameCount: [String: Int] = [:]
        var bones: [Bone] = []
        var tagged: [(id: UUID, tags: [String], bounds: Rect)] = []

        init(doc: Document, m: AffineTransform, scale: Double, start: Double, order: Int) {
            self.doc = doc; self.m = m; self.scale = scale; self.start = start; self.order = order
        }

        /// Draw order follows document order: parents before children, children in the order they were listed.
        func renumber(from root: UUID) {
            var nextOrder = order
            var visited = Set<UUID>()
            func walk(_ id: UUID) {
                guard !visited.contains(id), let i = index(id) else { return }
                visited.insert(id)
                layers[i].order = nextOrder
                nextOrder += 10
                for c in layers[i].childIDs { walk(c) }
            }
            walk(root)
            order = nextOrder + 10
        }

        // MARK: Helpers

        func next() -> Int { let o = order; order += 10; return o }
        func add(_ l: Layer) -> UUID { layers.append(l); return l.id }
        func index(_ id: UUID) -> Int? { layers.firstIndex { $0.id == id } }
        func orderOf(_ id: UUID) -> Int { index(id).map { layers[$0].order } ?? order }

        func unique(_ raw: String) -> String {
            var n = raw
            for prefix in ["g-", "r-", "shape-"] where n.hasPrefix(prefix) { n = String(n.dropFirst(prefix.count)) }
            if n.isEmpty { n = "part" }
            if let c = nameCount[n] {
                nameCount[n] = c + 1
                return "\(n) \(c + 1)"
            }
            nameCount[n] = 1
            return n
        }

        func animation(_ node: Node) -> CSSAnimation? {
            for c in node.classes {
                if let decl = doc.classRules[c]?["animation"], let a = SVGScene.parseAnimation(decl) { return a }
            }
            return nil
        }

        func rule(_ node: Node, _ key: String) -> String? { classRule(node.classes, key) }

        func classRule(_ classes: [String], _ key: String) -> String? {
            for c in classes { if let v = doc.classRules[c]?[key] { return v } }
            return nil
        }

        func classesOf(_ attrs: String) -> [String] {
            (SVGParser.attribute("class", in: attrs) ?? "").split(whereSeparator: { $0.isWhitespace }).map(String.init)
        }

        /// An inherited paint property: the element's own attribute or class, then its ancestors'.
        func inheritedPaint(_ node: Node, _ key: String, attrs: String? = nil) -> String? {
            if let a = attrs {
                if let v = SVGParser.attribute(key, in: a) { return v }
                if let v = classRule(classesOf(a), key) { return v }
            }
            var cur: Node? = node
            var guardCount = 0
            while let n = cur, guardCount < 64 {
                switch key {
                case "fill": if let v = n.fill { return v }
                case "stroke": if let v = n.stroke { return v }
                case "stroke-width": if let v = n.strokeWidth { return String(v) }
                case "color": if let v = n.color { return v }
                default: break
                }
                if let v = classRule(n.classes, key) { return v }
                cur = n.parent
                guardCount += 1
            }
            return nil
        }

        // MARK: Tree → layers

        func buildRoot(name: String) -> UUID {
            let root = Layer(name: name, kind: .group, order: next(), tags: ["svg", "import"])
            let kids = buildChildren(of: doc.root, parentID: root.id)
            var r = root
            r.childIDs = kids
            summary.parts = kids.compactMap { id in index(id).map { layers[$0].name } }
            return add(r)
        }

        /// A group's direct children in document order: its own shapes (one layer), its text layers, its child groups.
        /// Switches are collapsed and clip paths applied afterwards.
        func buildChildren(of node: Node, parentID: UUID) -> [UUID] {
            let anim = animation(node)
            var entries: [(seq: Int, tie: Int, id: UUID)] = []
            var tie = 0
            let ownSeq = node.shapes.filter { $0.tag != "text" }.map { $0.seq }.min() ?? node.seq
            let vectorShapes = shapes(of: node)
            let tags = SVGScene.semanticTags(node)
            if !vectorShapes.isEmpty {
                let art = VectorArt(shapes: vectorShapes)
                var l = Layer(name: unique(node.name + " shape"), kind: .vector, order: next(), art: art,
                              pivot: art.bounds.center, bounds: art.bounds, bindingMode: .rigid, tags: ["svg"] + tags)
                applyBlur(node, to: &l)
                applyOpacity(node, anim: anim, to: &l)
                // A group's own drawing is a leaf too: it takes part in the rig like any other part.
                tagged.append((l.id, tags, l.bounds))
                let id = add(l)
                entries.append((ownSeq, tie, id))
                tie += 1
            }
            for (t, seq) in textLayers(of: node, anim: anim, animated: false) {
                let id = add(t)
                entries.append((seq, tie, id))
                tie += 1
            }
            for c in node.children where !c.isDefs {
                for id in buildNode(c) {
                    entries.append((c.seq, tie, id))
                    tie += 1
                }
            }
            entries.sort { $0.seq == $1.seq ? $0.tie < $1.tie : $0.seq < $1.seq }
            var ids = entries.map { $0.id }
            for id in ids { if let i = index(id) { layers[i].parentID = parentID } }
            ids = collapseSwitches(ids, owner: node)
            if let clip = node.clipID, let maskID = makeMask(clipID: clip, userBase: node.toUser * node.local.inverted) {
                applyMask(maskID, to: ids)
            }
            return ids
        }

        /// Builds one node; returns the ids that become its parent's direct children.
        func buildNode(_ node: Node) -> [UUID] {
            let name = unique(node.name)
            let tags = SVGScene.semanticTags(node)
            let anim = animation(node)
            if !node.children.isEmpty {
                var g = Layer(name: name, kind: .group, order: next(), tags: ["svg"] + tags)
                g.childIDs = buildChildren(of: node, parentID: g.id)
                applyAnimation(anim, node: node, to: &g)
                applyOpacity(node, anim: anim, to: &g)
                if node.filterID != nil {
                    for id in g.childIDs { applyBlur(node, to: id) }
                }
                return [add(g)]
            }
            var ids: [UUID] = []
            let vectorShapes = shapes(of: node)
            if !vectorShapes.isEmpty {
                let art = VectorArt(shapes: vectorShapes)
                var l = Layer(name: name, kind: .vector, order: next(), art: art,
                              pivot: art.bounds.center, bounds: art.bounds, bindingMode: .rigid, tags: ["svg"] + tags)
                applyBlur(node, to: &l)
                applyAnimation(anim, node: node, to: &l)
                if let clip = node.clipID, let maskID = makeMask(clipID: clip, userBase: node.toUser * node.local.inverted) {
                    l.maskLayerID = maskID
                }
                tagged.append((l.id, tags, l.bounds))
                ids.append(add(l))
            }
            for (t, _) in textLayers(of: node, anim: anim, animated: vectorShapes.isEmpty) {
                ids.append(add(t))
            }
            return ids
        }

        // MARK: Shapes

        func paint(_ decl: String?, _ node: Node) -> String {
            guard let d = decl else { return "#000000" }
            if d.lowercased() == "currentcolor" { return inheritedPaint(node, "color") ?? "#000000" }
            return d
        }

        func shapes(of node: Node) -> [VectorShape] {
            var out: [VectorShape] = []
            for raw in node.shapes where raw.tag != "text" {
                let localCmds = SVGParser.shapeCommands(tag: raw.tag, attrs: raw.attrs)
                guard !localCmds.isEmpty else { continue }
                let world = m * node.toUser * raw.local
                let cmds = VectorArt.transformed(localCmds, by: world)
                let isLine = raw.tag == "line" || raw.tag == "polyline"
                let fillDecl = inheritedPaint(node, "fill", attrs: raw.attrs)
                var fillHex = "#00000000"
                var gradient: Gradient? = nil
                if fillDecl?.lowercased() != "none", !isLine {
                    if let gid = SVGScene.urlID(fillDecl), let g = doc.gradients[gid] {
                        let probe = VectorShape(fillHex: "#000000", commands: VectorArt.transformed(localCmds, by: node.toUser * raw.local))
                        let canvasProbe = VectorShape(fillHex: "#000000", commands: cmds)
                        gradient = resolve(g, userBounds: VectorArt.computeBounds([probe]), canvasBounds: VectorArt.computeBounds([canvasProbe]))
                        fillHex = g.stops.first?.hex ?? "#000000"
                        summary.gradients += 1
                    } else {
                        fillHex = SVGParser.colorHex(paint(fillDecl, node))
                    }
                }
                var op = inheritedPaint(node, "opacity", attrs: raw.attrs).flatMap { SVGParser.finite(Double($0)) } ?? 1
                op *= SVGParser.attribute("fill-opacity", in: raw.attrs).flatMap { SVGParser.finite(Double($0)) } ?? 1
                if op < 1 { fillHex = SVGParser.withAlpha(fillHex, alpha: SVGParser.alpha(of: fillHex) * op) }
                let strokeDecl = inheritedPaint(node, "stroke", attrs: raw.attrs)
                var strokeHex: String? = nil
                if let sd = strokeDecl, sd.lowercased() != "none" {
                    if let sid = SVGScene.urlID(sd), let g = doc.gradients[sid] { strokeHex = g.stops.last?.hex }
                    else { strokeHex = SVGParser.colorHexOptional(paint(sd, node)) }
                }
                var width = inheritedPaint(node, "stroke-width", attrs: raw.attrs).flatMap { SVGParser.finite(Double($0)) } ?? 1
                if strokeHex == nil { width = 0 }
                let strokeOpacity = SVGParser.attribute("stroke-opacity", in: raw.attrs).flatMap { SVGParser.finite(Double($0)) } ?? 1
                if let sh = strokeHex, strokeOpacity < 1 { strokeHex = SVGParser.withAlpha(sh, alpha: SVGParser.alpha(of: sh) * strokeOpacity) }
                out.append(VectorShape(fillHex: fillHex, strokeHex: strokeHex, strokeWidth: width * world.scaleX, commands: cmds, opacity: 1, gradient: gradient))
            }
            return out
        }

        /// Maps a gradient definition onto a shape: control points become shape-bounding-box units on the canvas.
        func resolve(_ g: GradientDef, userBounds: Rect, canvasBounds: Rect) -> Gradient {
            let w = max(1e-6, userBounds.width), h = max(1e-6, userBounds.height)
            func canvasPoint(_ p: Vec2) -> Vec2 {
                let user = g.userSpace ? p : Vec2(userBounds.minX + p.x * w, userBounds.minY + p.y * h)
                return m.apply(user)
            }
            let cw = max(1e-6, canvasBounds.width), ch = max(1e-6, canvasBounds.height)
            func norm(_ p: Vec2) -> Vec2 { Vec2((p.x - canvasBounds.minX) / cw, (p.y - canvasBounds.minY) / ch) }
            if g.linear {
                var p0 = norm(canvasPoint(g.p0)), p1 = norm(canvasPoint(g.p1))
                if hypot(p1.x - p0.x, p1.y - p0.y) < 1e-5 { p1 = Vec2(p0.x, p0.y + 0.001) }
                return Gradient(stops: g.stops, start: p0, end: p1)
            }
            let radiusPx = g.userSpace ? g.radius * scale : g.radius * max(w, h) * scale
            return Gradient(stops: g.stops, start: norm(canvasPoint(g.center)), end: norm(canvasPoint(g.center)), radial: true,
                            radius: max(0.001, radiusPx / max(cw, ch)))
        }

        func textLayers(of node: Node, anim: CSSAnimation?, animated: Bool) -> [(Layer, Int)] {
            var out: [(Layer, Int)] = []
            for raw in node.shapes where raw.tag == "text" {
                guard let content = raw.text, !content.isEmpty else { continue }
                let world = m * node.toUser * raw.local
                func num(_ k: String, _ d: Double) -> Double { SVGParser.attribute(k, in: raw.attrs).flatMap { SVGParser.finite(Double($0)) } ?? d }
                let anchor = world.apply(Vec2(num("x", 0), num("y", 0)))
                let fontSize = max(2, num("font-size", 16) * world.scaleX)
                let weight = SVGParser.attribute("font-weight", in: raw.attrs) ?? classRule(classesOf(raw.attrs), "font-weight") ?? ""
                var spec = TextSpec(text: content, fontSize: fontSize,
                                    colorHex: SVGParser.colorHex(paint(inheritedPaint(node, "fill", attrs: raw.attrs), node)),
                                    bold: weight == "bold" || (Int(weight) ?? 400) >= 600)
                let ta = SVGParser.attribute("text-anchor", in: raw.attrs) ?? "start"
                spec.alignment = ta == "middle" ? "center" : ta == "end" ? "trailing" : "leading"
                let tracking = SVGParser.attribute("letter-spacing", in: raw.attrs).flatMap { SVGParser.finite(Double($0)) } ?? 0
                spec.tracking = max(-0.05, min(0.3, tracking * world.scaleX / fontSize))
                let b = TextFactory.estimateBounds(text: content, fontSize: spec.fontSize)
                let left = spec.alignment == "center" ? anchor.x - b.width / 2 : spec.alignment == "trailing" ? anchor.x - b.width : anchor.x
                let top = anchor.y - spec.fontSize * 0.82 - b.height * 0.1
                let rect = Rect(minX: left, minY: top, maxX: left + b.width, maxY: top + b.height)
                var l = Layer(name: unique(content.count > 12 ? String(content.prefix(12)) + "…" : content), kind: .text, order: next(),
                              pivot: Vec2(left, top + b.height / 2), bounds: rect, tags: ["svg", "text"])
                l.text = spec
                let rot = world.rotation * Angle.rad2deg
                if abs(rot) > 0.01 { l.anim.rotation.setKey(time: start, value: rot, easing: .linear) }
                if animated { applyAnimation(anim, node: node, to: &l) }
                out.append((l, raw.seq))
            }
            summary.texts += out.count
            return out
        }

        // MARK: Animation

        func applyAnimation(_ anim: CSSAnimation?, node: Node, to layer: inout Layer) {
            let baseOp = (rule(node, "opacity").flatMap { SVGParser.finite(Double($0)) } ?? 1) * node.chainOpacity
            guard let anim, let kfs = doc.keyframes[anim.name], !kfs.isEmpty else {
                if baseOp < 1 { layer.anim.opacity = Track(defaultValue: max(0, min(1, baseOp))) }
                return
            }
            let dur = anim.duration > 0 ? anim.duration : 1
            var tKeys: [(Double, String)] = []
            var oKeys: [(Double, Double)] = []
            let passes = anim.iterations.isFinite ? max(1, min(50, Int(anim.iterations.rounded()))) : 1
            for p in 0..<passes {
                for kf in kfs {
                    for raw in kf.times {
                        let t = start + anim.delay + Double(p) * dur + raw / 100 * dur
                        if let s = kf.props["transform"] { tKeys.append((t, s)) }
                        if let o = kf.props["opacity"].flatMap({ SVGParser.finite(Double($0)) }) { oKeys.append((t, o)) }
                    }
                }
            }
            let discrete = anim.steps
            let easing = anim.easing
            func put(_ track: inout Track, _ value: Double, at t: Double) {
                track.setKey(time: t, value: value, easing: .linear)
                guard let id = track.key(at: t)?.id else { return }
                if easing == .bezier, !discrete, let c1 = anim.cp1, let c2 = anim.cp2 { track.update(id: id, cp1: c1, cp2: c2) }
                else if easing != .linear, !discrete { track.update(id: id, easing: easing) }
            }
            if !tKeys.isEmpty {
                let on = SVGParser.numbers(in: rule(node, "transform-origin") ?? "0px 0px")
                layer.pivot = m.apply(Vec2(on.count > 0 ? on[0] : 0, on.count > 1 ? on[1] : 0))
                if discrete {
                    layer.anim.x = Track(defaultValue: 0, isDiscrete: true)
                    layer.anim.y = Track(defaultValue: 0, isDiscrete: true)
                    layer.anim.rotation = Track(defaultValue: 0, isDiscrete: true)
                    layer.anim.scaleX = Track(defaultValue: 1, isDiscrete: true)
                    layer.anim.scaleY = Track(defaultValue: 1, isDiscrete: true)
                }
                for (t, decl) in tKeys.sorted(by: { $0.0 < $1.0 }) {
                    let v = SVGScene.parseTransform(decl)
                    put(&layer.anim.x, v.x * scale, at: t)
                    put(&layer.anim.y, v.y * scale, at: t)
                    put(&layer.anim.rotation, v.rotation, at: t)
                    put(&layer.anim.scaleX, v.sx == 0 ? 0.001 : v.sx, at: t)
                    put(&layer.anim.scaleY, v.sy == 0 ? 0.001 : v.sy, at: t)
                }
                clipEnd = max(clipEnd, (tKeys.map { $0.0 }.max() ?? 0) + 0.01)
                summary.tracks += 1
            }
            if !oKeys.isEmpty {
                layer.anim.opacity = Track(defaultValue: max(0, min(1, baseOp)), isDiscrete: discrete)
                for (t, o) in oKeys.sorted(by: { $0.0 < $1.0 }) { put(&layer.anim.opacity, max(0, min(1, o)), at: t) }
                clipEnd = max(clipEnd, (oKeys.map { $0.0 }.max() ?? 0) + 0.01)
                summary.tracks += 1
            } else if baseOp < 1 {
                layer.anim.opacity = Track(defaultValue: max(0, min(1, baseOp)))
            }
        }

        /// Group opacity that is not overridden by keyframes.
        func applyOpacity(_ node: Node, anim: CSSAnimation?, to layer: inout Layer, only: Bool = false) {
            guard layer.anim.opacity.keys.isEmpty else { return }
            let base = (rule(node, "opacity").flatMap { SVGParser.finite(Double($0)) } ?? 1) * node.chainOpacity
            if base < 1 { layer.anim.opacity = Track(defaultValue: max(0, min(1, base))) }
        }

        // MARK: Switches

        /// Siblings that fade in and out with stepped keyframes, never two at once, are one Switch layer.
        func collapseSwitches(_ ids: [UUID], owner: Node) -> [UUID] {
            let cands = ids.filter { id in
                guard let i = index(id) else { return false }
                return layers[i].anim.opacity.isDiscrete && !layers[i].anim.opacity.keys.isEmpty
            }
            guard cands.count >= 2, let first = cands.first, let fi = index(first) else { return ids }
            var times = Set<Double>()
            for id in cands { if let i = index(id) { for k in layers[i].anim.opacity.keys { times.insert((k.time * 1000).rounded(.up) / 1000) } } }
            var exclusive = true
            for t in times {
                var visible = 0
                for id in cands { if let i = index(id), layers[i].anim.opacity.value(at: t + 1e-4) > 0.5 { visible += 1 } }
                if visible > 1 { exclusive = false; break }
            }
            guard exclusive else { return ids }
            var common = Set(layers[fi].tags)
            for id in cands { if let i = index(id) { common.formIntersection(layers[i].tags) } }
            let kind = common.contains("eyes") ? "eyes" : common.contains("mouth") ? "mouth" : ""
            var sw = Layer(name: kind.isEmpty ? unique(owner.name + " switch") : unique(owner.name + " " + kind),
                           kind: .switchLayer, order: orderOf(first) - 1, tags: ["svg"] + (kind.isEmpty ? [] : [kind]))
            sw.childIDs = cands
            var idx = Track(defaultValue: 0, isDiscrete: true)
            var current = 0
            // Keys are evaluated a hair after their time: a stepped track shows the new value from that moment on.
            for t in times.sorted() {
                for (n, id) in cands.enumerated() {
                    if let i = index(id), layers[i].anim.opacity.value(at: t + 1e-4) > 0.5 { current = n; break }
                }
                idx.setKey(time: t, value: Double(current), easing: .linear)
            }
            // The slots are about to be reordered (closed / open / …): keep the index track pointing at the same drawings.
            let before = sw.childIDs
            canonicalise(&sw, cands: cands)
            for k in idx.keys.indices {
                let old = Int(idx.keys[k].value.rounded())
                if old < before.count, let at = sw.childIDs.firstIndex(of: before[old]) { idx.keys[k].value = Double(at) }
            }
            idx.keys.sort { $0.time < $1.time }
            sw.anim.switchIndex = idx
            for id in cands {
                guard let i = index(id) else { continue }
                layers[i].parentID = sw.id
                layers[i].anim.opacity = Track(defaultValue: 1)
            }
            let swID = add(sw)
            summary.switches += 1
            var out: [UUID] = []
            for id in ids {
                if id == first { out.append(swID); continue }
                if cands.contains(id) { continue }
                out.append(id)
            }
            return out
        }

        /// Eyes and mouths get the slot order the presets and lip-sync expect (closed / small / open / wide / smile / sad),
        /// so "眨眨眼", "笑一下" and speech keep working on imported drawings. Missing slots borrow the closest drawing.
        func canonicalise(_ sw: inout Layer, cands: [UUID]) {
            let isMouth = sw.tags.contains("mouth"), isEyes = sw.tags.contains("eyes")
            guard isMouth || isEyes else { return }
            let slots: [(name: String, words: [String], alt: [String], fallback: Int)] = isMouth
                ? [("mouth_closed", ["closed", "close", "neutral", "line", "rest"], [], 0),
                   ("mouth_small", ["small", "half", "narrow", "sip", "pout"], [], 0),
                   ("mouth_open", ["open", "part"], [], 3),
                   ("mouth_wide", ["wide", "big", "large"], [], 2),
                   ("mouth_smile", ["smile", "happy", "grin", "laugh"], [], 2),
                   ("mouth_sad", ["sad", "frown", "unhappy"], [], 0)]
                : [("eyes_open", ["open", "normal", "wide"], [], 0),
                   // Smiling eyes are the stand-in for closed ones only when no closed drawing exists.
                   ("eyes_closed", ["closed", "close", "blink", "shut"], ["happy", "smile"], 0)]
            let names = cands.map { id in index(id).map { layers[$0].name.lowercased() } ?? "" }
            var chosen: [UUID?] = Array(repeating: nil, count: slots.count)
            for (n, slot) in slots.enumerated() {
                for (i, nm) in names.enumerated() where slot.words.contains(where: { nm.contains($0) }) {
                    chosen[n] = cands[i]
                    break
                }
            }
            for (n, slot) in slots.enumerated() where chosen[n] == nil && !slot.alt.isEmpty {
                for (i, nm) in names.enumerated() where slot.alt.contains(where: { nm.contains($0) }) && !chosen.contains(cands[i]) {
                    chosen[n] = cands[i]
                    break
                }
            }
            // "mouth-open" also contains "open" for the wide slot: keep the first slot that claimed a drawing.
            var seen = Set<UUID>()
            for n in slots.indices {
                if let c = chosen[n] {
                    if seen.contains(c) { chosen[n] = nil } else { seen.insert(c) }
                }
            }
            var used = Set<UUID>()
            var final: [UUID] = []
            for (n, slot) in slots.enumerated() {
                var pick = chosen[n]
                if pick == nil {
                    let fb = chosen[slot.fallback] ?? cands.first
                    if let f = fb { pick = used.contains(f) ? duplicate(f, parent: sw.id) : f }
                }
                if let p = pick, let i = index(p) {
                    used.insert(p)
                    final.append(p)
                    layers[i].name = unique(slot.name)
                    layers[i].parentID = sw.id
                }
            }
            for id in cands where !used.contains(id) {
                used.insert(id)
                final.append(id)
            }
            sw.childIDs = final
        }

        func duplicate(_ id: UUID, parent: UUID) -> UUID {
            guard let i = index(id) else { return id }
            var copy = layers[i]
            copy = Layer(id: UUID(), name: layers[i].name, kind: layers[i].kind, parentID: parent, order: layers[i].order, visible: layers[i].visible,
                         art: layers[i].art, pivot: layers[i].pivot, bounds: layers[i].bounds, boundBoneIDs: layers[i].boundBoneIDs,
                         bindingMode: layers[i].bindingMode, tags: layers[i].tags, anim: layers[i].anim, text: layers[i].text, effects: layers[i].effects)
            return add(copy)
        }

        // MARK: Masks and filters

        func makeMask(clipID: String, userBase: AffineTransform) -> UUID? {
            guard let clip = doc.clips[clipID] else { return nil }
            var shapes: [VectorShape] = []
            var union = Rect.zero
            for cs in clip.shapes {
                let cmds = VectorArt.transformed(cs.commands, by: m * userBase * cs.toUser)
                let bb = VectorArt.computeBounds([VectorShape(fillHex: "#FFFFFF", commands: cmds)])
                union = union.isEmpty ? bb : union.union(bb)
                shapes.append(VectorShape(fillHex: "#FFFFFF", commands: cmds))
            }
            guard !union.isEmpty else { return nil }
            let vb = doc.viewBox
            let canvas = Rect.bounding(points: [m.apply(Vec2(vb.minX, vb.minY)), m.apply(Vec2(vb.maxX, vb.maxY))])
            let overlapW = max(0, min(union.maxX, canvas.maxX) - max(union.minX, canvas.minX))
            let overlapH = max(0, min(union.maxY, canvas.maxY) - max(union.minY, canvas.minY))
            // A clip that covers the picture only crops the edges: not worth a mask on every layer.
            if overlapW * overlapH >= canvas.width * canvas.height * 0.97 { return nil }
            let l = Layer(name: unique("clip"), kind: .vector, order: next(), visible: false, art: VectorArt(shapes: shapes),
                          pivot: union.center, bounds: union, bindingMode: .rigid, tags: ["svg", "clip"])
            summary.masks += 1
            return add(l)
        }

        func applyMask(_ maskID: UUID, to ids: [UUID]) {
            for id in ids {
                guard let i = index(id) else { continue }
                if layers[i].kind == .vector || layers[i].kind == .text || layers[i].kind == .image { layers[i].maskLayerID = maskID }
                applyMask(maskID, to: layers[i].childIDs)
            }
        }

        func applyBlur(_ node: Node, to layer: inout Layer) {
            guard let fid = node.filterID, let f = doc.filters[fid], f.blur > 0 else { return }
            var e = layer.effects ?? LayerEffects()
            e.blur = max(e.blur, f.blur * scale)
            layer.effects = e
            summary.blurred += 1
        }

        func applyBlur(_ node: Node, to id: UUID) {
            guard let i = index(id) else { return }
            if layers[i].kind == .vector {
                applyBlur(node, to: &layers[i])
            } else {
                for c in layers[i].childIDs { applyBlur(node, to: c) }
            }
        }

        // MARK: Rig

        /// Characters whose parts are named after body parts get a skeleton; anything else stays a plain layered scene.
        func makeRig() {
            func first(_ tag: String) -> (id: UUID, tags: [String], bounds: Rect)? { tagged.first { $0.tags.contains(tag) && !$0.bounds.isEmpty } }
            guard let body = first("body"), let head = first("head") ?? first("face") else { return }
            let b = body.bounds, h = head.bounds
            let hips = Bone(name: "hips", parentID: nil, head: Vec2(b.center.x, b.maxY), length: max(20, b.height * 0.5), restAngle: -90, colorHex: "#FF9F0A", tags: ["root", "hips", "body"])
            let spine = Bone(name: "spine", parentID: hips.id, head: Vec2(hips.length, 0), length: max(20, b.height * 0.5), restAngle: 0, colorHex: "#FF9F0A", tags: ["spine", "body"])
            let headBone = Bone(name: "head", parentID: spine.id, head: Vec2(spine.length, 0), length: max(20, b.minY - h.minY + 4), restAngle: 0, colorHex: "#FFD60A", tags: ["head", "neck"])
            bones = [hips, spine, headBone]
            bind(body.id, spine.id)
            let faceTags = ["head", "face", "eyes", "brows", "mouth", "nose", "hair", "neck"]
            for t in tagged where t.id != body.id && t.tags.contains(where: { faceTags.contains($0) }) { bind(t.id, headBone.id) }
            var tmp = Project()
            tmp.layers = layers
            tmp.bones = bones
            let rest = Pose(project: tmp, time: 0).boneRest
            for (tag, parentID, prefix) in [("arm", spine.id, "arm"), ("leg", hips.id, "leg")] {
                for side in ["left", "right"] {
                    let group = tagged.filter { $0.tags.contains(tag) && $0.tags.contains(side) && !$0.bounds.isEmpty }
                    guard !group.isEmpty, let pb = tmp.bone(parentID), let pw = rest[parentID] else { continue }
                    let gb = group.dropFirst().reduce(group[0].bounds) { $0.union($1.bounds) }
                    let root = tag == "arm"
                        ? Vec2(side == "left" ? b.minX : b.maxX, b.minY + b.height * 0.12)
                        : Vec2(side == "left" ? b.center.x - b.width * 0.2 : b.center.x + b.width * 0.2, b.maxY)
                    let target = gb.center
                    let worldAngle = atan2(target.y - root.y, target.x - root.x) * Angle.rad2deg
                    let bone = Bone(name: prefix + "_" + side + "_upper", parentID: parentID, head: pw.inverted.apply(root),
                                    length: max(20, root.distance(to: target) * 2),
                                    restAngle: Angle.normalize(worldAngle - pw.rotation * Angle.rad2deg),
                                    bendSign: side == "left" ? 1 : -1, colorHex: tag == "arm" ? "#30D158" : "#BF5AF2", tags: [tag, "upper", side])
                    bones.append(bone)
                    for g in group { bind(g.id, bone.id) }
                }
            }
            summary.rigBones = bones.map { $0.name }
        }

        func bind(_ layerID: UUID, _ boneID: UUID) {
            guard let i = index(layerID) else { return }
            layers[i].boundBoneIDs = [boneID]
            layers[i].bindingMode = .rigid
        }
    }

    /// What a part is called after its name: face features, limbs, sides. Used for tags and for the rig.
    static func semanticTags(_ node: Node) -> [String] {
        var n = node.name.lowercased()
        if let r = node.role, !r.isEmpty { n += " " + r.lowercased() }
        var tags: [String] = []
        let hasBrow = n.contains("brow") || n.contains("眉")
        let table: [(words: [String], tag: String)] = [
            (["brow", "眉"], "brows"),
            (["eye", "瞳"], "eyes"),
            (["mouth", "lip", "嘴"], "mouth"),
            (["nose", "鼻"], "nose"),
            (["hair", "发型"], "hair"),
            (["face", "脸"], "face"),
            (["head", "头"], "head"),
            (["neck", "颈"], "neck"),
            (["shoulder", "torso", "chest", "body", "身"], "body"),
            (["finger", "palm", "hand", "fist", "手"], "hand"),
            (["arm", "臂", "elbow"], "arm"),
            (["leg", "shin", "thigh", "knee", "腿"], "leg"),
            (["foot", "feet", "boot", "shoe", "脚"], "foot"),
            (["tail", "尾"], "tail"),
            (["wing", "翅"], "wing")
        ]
        for t in table where t.words.contains(where: { n.contains($0) }) {
            if t.tag == "eyes", hasBrow { continue }
            if !tags.contains(t.tag) { tags.append(t.tag) }
        }
        if tags.contains("hand"), !tags.contains("arm") { tags.append("arm") }
        if tags.contains("foot"), !tags.contains("leg") { tags.append("leg") }
        let left = n.contains("left") || n.contains("_l") || n.contains("-l") || n.contains("l_") || n.contains("左")
        let right = n.contains("right") || n.contains("_r") || n.contains("-r") || n.contains("r_") || n.contains("右")
        if left { tags.append("left") }
        if right { tags.append("right") }
        if let r = node.role, !r.isEmpty, !tags.contains(r.lowercased()) { tags.append(r.lowercased()) }
        return tags
    }
}
