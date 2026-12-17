import Foundation

extension MohoWriter {
    private struct Contour {
        var points: [Vec2] = []
        var commands: [Int] = []
        var closingCommand: Int?
        var handles: [Handle] = []
        var closed = false
        var count: Int { closed ? points.count : points.count - 1 }
    }

    private struct Handle {
        var smooth = 0.0, wIn = 0.0, wOut = 0.0, aIn = 0.0, aOut = 0.0
    }

    /// Invert the reader's chord-bisector model. A single static cubic can
    /// then remain one editable segment, not ten unrelated straight edges.
    /// Degenerate tangents, coincident points or extreme handles use the
    /// existing subdivision path. Do not apply this to moving topology.
    private func staticCurves(_ commands: [PathCommand]) throws -> [Contour]? {
        guard commands.count <= 12_000 else { throw Problem.limit }
        var list = [Contour](), c = Contour()
        var incoming = [Vec2?](), outgoing = [Vec2?]()
        var command = 0
        func add(_ point: Vec2, _ from: Vec2? = nil, _ to: Vec2? = nil) {
            c.commands.append(command)
            if !outgoing.isEmpty { outgoing[outgoing.count - 1] = from }
            c.points.append(point); incoming.append(to); outgoing.append(nil)
        }
        func finish() -> Bool {
            defer { c = Contour(); incoming = []; outgoing = [] }
            if c.closed && c.points.count > 2 && c.points.last == c.points.first {
                c.closingCommand = c.commands.removeLast()
                let seam = incoming.removeLast()
                incoming[0] = seam
                c.points.removeLast(); outgoing.removeLast()
            }
            let n = c.points.count
            guard n >= 2 else { return true }
            let smooth = 1.0 / 3.0
            for i in c.points.indices {
                let a = c.points[c.closed ? (i+n-1) % n : max(0, i-1)]
                let b = c.points[i]
                let d = c.points[c.closed ? (i+1) % n : min(i+1, n-1)]
                let tangent = ((b-a).normalized + (d-b).normalized).normalized
                var spec = Handle()
                if let hand = incoming[i], hand != b {
                    guard tangent.length > 0, (b-a).length > 1e-10 else { return false }
                    spec.smooth = smooth
                    spec.wIn = (b-hand).length / ((b-a).length * smooth)
                    spec.aIn = tangent.angle - (b-hand).angle
                }
                if let hand = outgoing[i], hand != b {
                    guard tangent.length > 0, (d-b).length > 1e-10 else { return false }
                    spec.smooth = smooth
                    spec.wOut = (hand-b).length / ((d-b).length * smooth)
                    spec.aOut = tangent.angle - (hand-b).angle
                }
                if spec.wIn > 120 || spec.wOut > 120 { return false }
                spec.aIn = atan2(sin(spec.aIn), cos(spec.aIn))
                spec.aOut = atan2(sin(spec.aOut), cos(spec.aOut))
                c.handles.append(spec)
            }
            list.append(c); return true
        }
        for (i,cmd) in commands.enumerated() {
            command = i
            switch cmd {
            case .move(let p): guard finish() else { return nil }; add(p)
            case .line(let p): guard !c.points.isEmpty else { throw Problem.malformed }; add(p)
            case .quad(let control, let p):
                guard let start = c.points.last else { throw Problem.malformed }
                add(p, start.lerp(control, 2.0/3.0), p.lerp(control, 2.0/3.0))
            case .cubic(let a, let b, let p):
                guard !c.points.isEmpty else { throw Problem.malformed }
                add(p, a, b)
            case .close: c.closed = true; c.closingCommand = i; guard finish() else { return nil }
            }
        }
        guard finish() else { return nil }
        if list.contains(where: { $0.handles.contains { $0.smooth != 0 } }) {
            notes.insert("贝塞尔曲线按曲率、权重和偏移导出；目标软件的弧度可能不同。")
        }
        return list
    }

    /// A fixed subdivision count keeps correspondence at *all* animation
    /// keys. Adaptive tessellation per frame would scramble point identities.
    private func contours(_ commands: [PathCommand]) throws -> [Contour] {
        var list = [Contour](), current = Contour()
        func finish() {
            if current.points.count >= 2 { list.append(current) }
            current = Contour()
        }
        guard commands.count <= 12_000 else { throw Problem.limit }
        for command in commands {
            switch command {
            case .move(let p): finish(); current.points.append(p)
            case .line(let p):
                guard !current.points.isEmpty else { throw Problem.malformed }
                current.points.append(p)
            case .quad(let c, let to):
                guard let start = current.points.last else { throw Problem.malformed }
                for i in 1...8 {
                    let t = Double(i) / 8
                    current.points.append(start.lerp(c, t).lerp(c.lerp(to, t), t))
                }
                notes.insert("贝塞尔曲线按固定拓扑细分，导出为可编辑折线。")
            case .cubic(let c1, let c2, let to):
                guard let start = current.points.last else { throw Problem.malformed }
                for i in 1...10 {
                    let t = Double(i) / 10, b = c1.lerp(c2, t)
                    let c = start.lerp(c1, t).lerp(b, t)
                    let d = b.lerp(c2.lerp(to, t), t)
                    current.points.append(c.lerp(d, t))
                }
                notes.insert("贝塞尔曲线按固定拓扑细分，导出为可编辑折线。")
            case .close: current.closed = true; finish()
            }
        }
        finish()
        return list
    }

    private func rgba(_ hex: String, opacity: Double) -> Obj {
        let c = HexColor.parse(hex)
        return fixed("Color", ["r": c.r, "g": c.g, "b": c.b, "a": max(0, min(1, c.a * opacity))])
    }

    private func shape(_ s: VectorShape, id: Int, curves: [Int], segments: [Int], closed: Bool) throws -> Obj {
        let fill = HexColor.parse(s.fillHex).a > 0 || MohoPreflight.isSolidPaint(s)
        let outline = s.strokeHex != nil && s.strokeWidth > 0
        var style: Obj = ["type": "Style", "name": "", "uuid": UUID().uuidString.lowercased(),
                          "define_fill_color": true, "fill_color": try writeFill(s),
                          "define_line_width": true, "line_width": max(0, s.strokeWidth) / p.canvasHeight,
                          "define_line_col": true, "line_color": rgba(s.strokeHex ?? "#000000", opacity: s.opacity),
                          "line_caps": 1, "brush_name": ""]
        var inherited = ""
        if let paint = s.paintStyle, !paint.name.isEmpty, MohoPreflight.isSolidPaint(s), s.opacity == 1 {
            if let existing = paletteSources[paint.name], existing != paint {
                // Linked scenes can use the same display label for unrelated colors.
                // Retain the actual key values locally instead of silently recoloring.
                notes.insert("同名样式有不同的颜色或时间轨；冲突项单独写入。")
            } else {
                inherited = paint.name
                style["define_fill_color"] = false
            }
            if !inherited.isEmpty, palette[inherited] == nil {
                paletteSources[inherited] = paint
                var entry = style
                entry["name"] = inherited
                entry["uuid"] = UUID().uuidString.lowercased()
                entry["define_line_width"] = false
                entry["define_line_col"] = false
                entry["define_fill_color"] = true
                palette[inherited] = entry
            }
        } else if s.paintStyle?.name.isEmpty == false { notes.insert("非纯色或本地透明度不同的样式未保留共享关系。") }
        let edges: Obj = ["curve": curves, "segment": segments, "flag": Array(repeating: fill ? 0 : 1, count: curves.count)]
        return ["type": "Shape", "id": id, "name": "", "selected": false, "has_fill": fill, "has_outline": outline,
                "fill_allowed": closed, "edges": edges, "style": style, "effect_scale": val(1),
                "effect_rotation": val(0), "effect_offset": fixed("Vec2", xy(.zero)), "3d_thickness": val(0),
                "inherited_style_name": inherited, "inherited_style2_name": ""]
    }

    private func point(_ coords: [Vec2], _ frames: [Int], curve: Int, index: Int, flexible: Bool) -> Obj {
        let position: Obj
        if coords.dropFirst().allSatisfy({ $0 == coords[0] }) {
            position = fixed("Vec2", absolute(coords[0]))
        } else {
            position = channel("Vec2", frames, coords.map { absolute($0) })
        }
        return ["type": "Point", "position": position, "width": val(1), "parent": flexible ? -2 : -1,
                "selected": false, "colored": false, "color": rgba("#000000", opacity: 1),
                "color_strength": val(1), "curves": [["curve": curve, "curve_points": index]]]
    }

    private func curve(_ count: Int, closed: Bool, start: Int, handles: [Handle]) -> Obj {
        let refs: [Obj] = (0..<count).map { i in
            let h = handles.indices.contains(i) ? handles[i] : Handle()
            return ["point": start + i, "segments_on": true, "smoothness": val(h.smooth),
                    "weight_in": val(h.wIn), "weight_out": val(h.wOut),
                    "offset_in": val(h.aIn), "offset_out": val(h.aOut)]
        }
        return ["type": "Curve", "closed": closed, "num_points": count, "points": refs,
                "profile_layer_uuid": "", "profile_curve_id": -1, "profile_repeat": 16,
                "start_percent": val(-0.1), "end_percent": val(1.1)]
    }

    private struct ShapeBranch {
        let title: String
        let frames: [Int]
        let samples: Range<Int>
    }

    /// Rest and each stop must use a common topology. If any sampled contour
    /// cannot keep its native cubic representation, subdivide that shape for
    /// *every* sample rather than silently dropping a point or crossing seams.
    private func geometry(_ samples: [VectorArt], direct: Bool) throws -> [[[Contour]]] {
        var all = Array(repeating: [[Contour]](), count: samples.count)
        for i in samples[0].shapes.indices {
            var result = [[Contour]]()
            if direct {
                for art in samples {
                    guard let direct = try staticCurves(art.shapes[i].commands),
                          result.first == nil || result[0].map({ $0.points.count }) == direct.map({ $0.points.count }) else {
                        result = []; break
                    }
                    result.append(direct)
                }
            }
            if result.isEmpty { result = try samples.map { try contours($0.shapes[i].commands) } }
            for j in samples.indices { all[j].append(result[j]) }
        }
        return all
    }

    private func shapeSamples(_ layer: Layer, base: VectorArt, all: inout [VectorArt]) throws -> [ShapeBranch] {
        guard let tracks = layer.smartShapes else { return [] }
        var list = [ShapeBranch]()
        let points = PointEditing.points(in: base).map(\.position)
        let commands = base.shapes.reduce(0) { $0 + $1.commands.count }
        for track in tracks {
            for branch in actionDials[track.driver] ?? [] {
                let stops = track.stops.compactMap { stop in
                    branch.continuousFrame(stop.angle).map { ($0, stop) }
                }.sorted { $0.0 < $1.0 }
                guard !stops.isEmpty else { continue }
                guard (all.count + stops.count) * commands <= 140_000 else { throw Problem.limit }
                let start = all.count
                for (_, stop) in stops {
                    var sample = points
                    for (index, delta) in zip(stop.indices, stop.deltas) {
                        sample[index] = sample[index] + delta * stop.strength
                    }
                    guard let art = base.replacingPositions(sample) else { throw Problem.malformed }
                    all.append(art)
                }
                list.append(.init(title: branch.name, frames: [0] + stops.map { $0.0 },
                                  samples: start..<all.count))
            }
        }
        return list
    }

    private func writeHandles(_ samples: [Contour], times: [Int], branches: [ShapeBranch], ref: inout Obj, point: Int) throws {
        guard !samples[0].handles.isEmpty else { return }
        let fields: [(String, KeyPath<Handle,Double>)] = [
            ("smoothness",\.smooth), ("weight_in",\.wIn), ("weight_out",\.wOut),
            ("offset_in",\.aIn), ("offset_out",\.aOut)
        ]
        if times.count > 1 {
            for (key,path) in fields {
                let values = samples.prefix(times.count).map { $0.handles[point][keyPath:path] }
                if values.dropFirst().contains(where:{ abs($0-values[0]) > 1e-10 }) {
                    samplesLeft -= values.count
                    guard samplesLeft >= 0 else { throw Problem.limit }
                    ref[key] = channel("Val",times,values)
                }
            }
        }
        for branch in branches {
            for (key, path) in fields {
                let base = samples[0].handles[point][keyPath: path]
                let values = branch.samples.map { samples[$0].handles[point][keyPath: path] }
                guard values.contains(where: { abs($0 - base) > 1e-9 }) else { continue }
                let pose = channel("Val", branch.frames, [base] + values)
                try attach(pose, as: branch.title, to: &ref, key: key)
            }
        }
    }

    private func inkFrames(_ times: [Double]) throws -> [Int] {
        var frames: Set<Int> = [0,1]
        for t in times { frames.insert(try frame(t)) }
        samplesLeft -= frames.count
        guard samplesLeft >= 0 else { throw Problem.limit }
        return frames.sorted()
    }

    private func pointWidth(_ ink: InkProfile, source: VectorShape, command: Int) throws -> Obj {
        let times = ink.stops.filter { $0.command == command }.compactMap(\.time)
        let scales = ink.keys.contains { $0.widthScale != 1 }
        func width(_ t: Double?) -> Double {
            let value = ink.stop(command,on:source,at:t).width / source.strokeWidth
            return value * (t.map { ink.sample(at:$0).widthScale } ?? 1)
        }
        if times.isEmpty && !scales { return val(width(nil)) }
        let frames = try inkFrames(times + (scales ? ink.keys.map(\.time) : []))
        workLeft -= frames.count * (ink.stops.count + ink.keys.count)
        guard workLeft >= 0 else { throw Problem.limit }
        let values = frames.map { width($0 == 0 ? nil : seconds($0)) }
        return channel("Val",frames,values)
    }

    func mesh(_ art: VectorArt, layer: Layer) throws -> Obj {
        var frames: Set<Int> = [0]
        if let keys = layer.pointAnimation?.keys, !keys.isEmpty {
            frames.insert(1); frames.insert(end)
            for k in keys {
                frames.insert(try frame(k.time))
                if k.hold || k.easing != .linear { frames.formUnion(1...end); break }
            }
        }
        let times = frames.sorted()
        let commandCount = art.shapes.reduce(0) { $0 + $1.commands.count }
        guard commandCount <= 16_000, commandCount * times.count <= 140_000,
              art.shapes.count <= 2048 else { throw Problem.limit }
        var artwork = times.map { f in f == 0 ? art : layer.vectorArt(at: seconds(f)) ?? art }
        let branches = try shapeSamples(layer, base: art, all: &artwork)
        let all = try geometry(artwork, direct:true)
        var points = [Obj](), curves = [Obj](), shapes = [Obj]()
        for (i, s) in art.shapes.enumerated() {
            if (s.gradient != nil && !MohoPreflight.isSolidPaint(s)) || s.liquidMode != .normal { notes.insert("渐变和液态组合按基础填色、原始路径转换。") }
            var curveRefs = [Int](), segments = [Int](), allClosed = true
            if all[0][i].count == 1 { guideCurves[layer.id, default: [:]][i] = curves.count }
            for j in all[0][i].indices {
                let samples = try all.map { sample -> Contour in
                    guard sample[i].indices.contains(j), sample[i][j].points.count == all[0][i][j].points.count else {
                        throw Problem.malformed
                    }
                    return sample[i][j]
                }
                let closed = samples[0].closed
                let duplicate = closed && samples.allSatisfy { $0.points.count > 2 && $0.points.first == $0.points.last }
                let count = samples[0].points.count - (duplicate ? 1 : 0)
                let edgeCount = closed ? count : count - 1
                guard count >= 2, count <= pointsLeft, count * times.count <= samplesLeft else { throw Problem.limit }
                pointsLeft -= count
                samplesLeft -= count * times.count
                let start = points.count, curveIndex = curves.count
                var path = curve(count, closed: closed, start: start, handles: samples[0].handles)
                guard var refs = path["points"] as? [Obj] else { throw Problem.malformed }
                let contour = samples[0]
                let profile = s.ink
                if let profile {
                    if contour.commands.isEmpty {
                        notes.insert("退化轮廓已转为折线，未带逐点压力和隐藏边。")
                    } else if all[0][i].count != 1 && !profile.keys.isEmpty {
                        notes.insert("多轮廓的线条显露与长度不便互换，未写入显露区间。")
                    } else if !profile.keys.isEmpty {
                        let keys = try inkFrames(profile.keys.map(\.time))
                        path["start_percent"] = channel("Val", keys, keys.map { profile.sample(at:seconds($0)).start })
                        path["end_percent"] = channel("Val", keys, keys.map { profile.sample(at:seconds($0)).end })
                    }
                }
                for k in 0..<count {
                    let positions = samples.prefix(times.count).map { $0.points[k] }
                    var anchor = point(positions, times, curve: curveIndex, index: k,
                                       flexible: layer.bindingMode == .smooth && !layer.boundBoneIDs.isEmpty &&
                                            layer.flexibleBoneCount != 0)
                    if let slots = s.pointRig {
                        if contour.commands.indices.contains(k), slots.indices.contains(contour.commands[k]) {
                            anchor["parent"] = try pointParent(layer, slot: slots[contour.commands[k]])
                        } else {
                            anchor["parent"] = -1
                            notes.insert("退化轮廓细分后无法一一对应；该轮廓的逐点绑定已移除，请改用原件回写保留。")
                        }
                    }
                    for branch in branches {
                        let moved = branch.samples.map { samples[$0].points[k] }
                        // One explicit anchor keeps an all-zero return stop editable.
                        if points.isEmpty || moved.contains(where: { $0.distance(to: positions[0]) > 1e-8 }) {
                            let pose = channel("Vec2", branch.frames, ([positions[0]] + moved).map(absolute))
                            try attach(pose, as: branch.title, to: &anchor, key: "position")
                        }
                    }
                    try writeHandles(samples, times:times, branches: branches, ref: &refs[k], point: k)
                    if let ink = profile, contour.commands.indices.contains(k) {
                        let next = contour.commands.indices.contains(k+1) ? contour.commands[k+1] : contour.closingCommand
                        if let next, ink.hiddenEdges.contains(next) { refs[k]["segments_on"] = false }
                        if s.strokeWidth > 0 {
                            anchor["width"] = try pointWidth(ink,source:s,command:contour.commands[k])
                        }
                    }
                    points.append(anchor)
                }
                path["points"] = refs
                curves.append(path)
                curveRefs.append(contentsOf: repeatElement(curveIndex, count: edgeCount))
                segments.append(contentsOf: 0..<edgeCount)
                if !closed { allClosed = false }
            }
            if !segments.isEmpty {
                if !allClosed && HexColor.parse(s.fillHex).a > 0 { notes.insert("开放填充路径在目标应用中可能不显示填色。") }
                shapes.append(try shape(s, id: shapes.count, curves: curveRefs, segments: segments, closed: allClosed))
            }
        }
        let order = shapes.indices.map(String.init).joined(separator: "|")
        return ["type": "Mesh", "curve_interpretation": 1, "next_shape_id": shapes.count,
                "anim_shape_order": false, "shape_order": fixed("String", order), "points": points,
                "curves": curves, "shapes": shapes, "groups": []]
    }
}
