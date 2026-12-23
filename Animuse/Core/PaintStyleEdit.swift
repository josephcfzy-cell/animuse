import Foundation

/// A boundary stays ordinary ordered paint data. No new file flags, and
/// animation still interpolates each original stop by its stable index.
enum PaintEdgeEdit {
    enum Mode: String { case insert, move, key }

    /// A reviewed command names an exact destination. Do not silently clamp
    /// across another boundary or change an animated gradient's topology.
    static func proposal(_ mode:Mode, style:PaintStyle, index:Int, value:Double, time:Double) throws -> Gradient {
        guard (0...1).contains(value), time.isFinite, time >= 0, mode == .key || time == 0 else { throw PaintStyleError.gradient }
        let gradient = mode == .key ? style.sample(at:time) : style.base
        guard var stops = gradient.stops, stops.indices.contains(index),
              let start = gradient.start, let end = gradient.end else { throw PaintStyleError.gradient }
        var selected = index
        if mode == .insert {
            guard style.keys.isEmpty, index < stops.count-1,
                  let pair = inserting(in:stops,after:index) else { throw PaintStyleError.topology }
            stops = pair.stops; selected = pair.index
        } else if mode == .move && !style.keys.isEmpty {
            throw PaintStyleError.keys
        }
        guard group(in:stops,at:selected) != nil else { throw PaintStyleError.gradient }
        move(in:&stops,at:selected,to:value)
        guard stops[selected].offset == value else { throw PaintStyleError.gradient }
        return Gradient(stops:stops,start:start,end:end,radial:gradient.isRadial,radius:gradient.radius)
    }

    struct Insert {
        let index: Int
        let stops: [GradientStop]
    }

    /// Split a colour interval at its midpoint into two flat spans. Retain
    /// the two original endpoints (including their alpha).
    static func inserting(in stops:[GradientStop], after i:Int) -> Insert? {
        guard (2...30).contains(stops.count), stops.indices.contains(i) else { return nil }
        let j = min(i+1,stops.count-1)
        var a = stops[j-1], b = stops[j]
        let mid = (a.offset+b.offset)/2
        guard 0 <= a.offset, a.offset < mid, mid < b.offset, b.offset <= 1 else { return nil }
        a.offset = mid; b.offset = mid
        var result = stops
        result.insert(contentsOf:[a,b],at:j)
        return Insert(index:j+1,stops:result)
    }

    static func group(in stops:[GradientStop], at i:Int) -> ClosedRange<Int>? {
        guard stops.indices.contains(i) else { return nil }
        let t = stops[i].offset
        var first = i, last = i
        while first > 0 && stops[first-1].offset == t { first -= 1 }
        while last+1 < stops.count && stops[last+1].offset == t { last += 1 }
        return first < last ? first...last : nil
    }

    /// Do not swallow a neighbour during a drag. The slider step is .001,
    /// but imported, closer stops must not be snapped away on selection.
    static func move(in stops:inout [GradientStop], at i:Int, to value:Double) {
        guard value.isFinite, let band = group(in:stops,at:i) else { return }
        let a = band.lowerBound, b = band.upperBound, t = stops[i].offset
        let lo = a == 0 ? 0 : min(t,stops[a-1].offset+0.001)
        let hi = b+1 == stops.count ? 1 : max(t,stops[b+1].offset-0.001)
        let target = min(hi,max(lo,value))
        for index in band { stops[index].offset = target }
    }
}

/// The editor and the reviewed AI transaction both call these operations.
/// Names only link editable art in this document, never reference snapshots.
/// Every failure is detected before writing to any of the linked shapes.
extension Project {
    public var paintStyles: [PaintStyle] {
        let locked = paintReadOnlyLayers
        var seen = Set<String>(), result: [PaintStyle] = []
        for layer in layers where layer.kind == .vector && !locked.contains(layer.id) {
            for item in layer.art?.shapes ?? [] {
                guard let style = item.paintStyle, !style.name.isEmpty, seen.insert(style.name).inserted else { continue }
                result.append(style)
            }
        }
        return result.sorted { $0.name < $1.name }
    }

    public func paintUseCount(_ name: String) -> Int {
        guard !name.isEmpty else { return 0 }
        let locked = paintReadOnlyLayers
        var count = 0
        for l in layers where !locked.contains(l.id) && l.kind == .vector {
            for s in l.art?.shapes ?? [] where s.paintStyle?.name == name { count += 1 }
        }
        return count
    }

    private func paintTarget(_ id: UUID, _ shape: Int) throws -> (Int, VectorShape) {
        guard !paintReadOnlyLayers.contains(id) else { throw PaintStyleError.linked }
        guard let i = layerIndex(id), layers[i].kind == .vector, let art = layers[i].art,
              art.shapes.indices.contains(shape), !art.shapes[shape].commands.isEmpty,
              [.normal, .clip].contains(art.shapes[shape].liquidMode),
              art.shapes[shape].liquidHollow != true else { throw PaintStyleError.target }
        return (i, art.shapes[shape])
    }

    /// A hard edge inserts a pair without changing either original endpoint.
    /// Re-index the original colour slots on every linked use. A wholesale
    /// change of topology has no reliable mapping, so fail atomically instead.
    private mutating func assignPaint(_ style: PaintStyle, _ layer: Int, _ shape: Int) throws {
        if let old = layers[layer].art?.shapes[shape], let next = style.base.stops,
           old.dialStopCount != next.count, var tracks = layers[layer].smartChannels {
            let targets = tracks.indices.filter {
                tracks[$0].scope?.shape == shape && tracks[$0].scope?.stop != nil
            }
            if !targets.isEmpty {
                if old.gradient == nil {
                    guard targets.allSatisfy({ next.indices.contains(tracks[$0].scope?.stop ?? -1) })
                    else { throw SmartDialError.paintAddress }
                } else {
                    guard let prior = old.gradient?.stops, prior.count + 2 == next.count else { throw SmartDialError.paintAddress }
                    let slots = (1..<prior.count).filter { j in
                        next[j].offset == next[j+1].offset &&
                        prior[j-1].offset < next[j].offset && next[j].offset < prior[j].offset &&
                        next.prefix(j).elementsEqual(prior.prefix(j)) && next.dropFirst(j+2).elementsEqual(prior.dropFirst(j))
                    }
                    guard slots.count == 1, let insert = slots.first else { throw SmartDialError.paintAddress }
                    for i in targets {
                        if let stop = tracks[i].scope?.stop, stop >= insert { tracks[i].scope?.stop = stop + 2 }
                    }
                    layers[layer].smartChannels = tracks
                }
            }
        }
        layers[layer].art?.shapes[shape].paintStyle = style
        layers[layer].art?.shapes[shape].gradient = style.base
    }

    private mutating func publishPaint(_ style: PaintStyle, _ layer: Int, _ shape: Int) throws {
        try style.validate()
        let locked = paintReadOnlyLayers
        var draft = self
        try draft.assignPaint(style, layer, shape)
        if !style.name.isEmpty {
            for i in layers.indices where layers[i].kind == .vector && !locked.contains(layers[i].id) {
                let indices = layers[i].art?.shapes.indices ?? 0..<0
                for j in indices where layers[i].art?.shapes[j].paintStyle?.name == style.name {
                    if i != layer || j != shape { try draft.assignPaint(style, i, j) }
                }
            }
        }
        self = draft
    }

    /// A new name makes an independent copy. Reusing a name requires an
    /// explicit link so an AI typo cannot silently repaint unrelated objects.
    public mutating func setPaintStyle(layerID: UUID, shape: Int, name: String, gradient: Gradient,
                                       time: Double? = nil) throws {
        let (i, target) = try paintTarget(layerID, shape)
        let label = try PaintStyle.checkedName(name)
        try PaintStyle.check(gradient)
        if target.paintStyle?.name != label && paintStyles.contains(where: { $0.name == label }) {
            throw PaintStyleError.duplicate
        }
        var style = target.paintStyle ?? PaintStyle(name: label, base: gradient)
        style.name = label
        if let t = time {
            guard (0...duration).contains(t), t < 1_000_000 else { throw PaintStyleError.keys }
            if target.paintStyle == nil, let prior = target.gradient, (try? PaintStyle.check(prior)) != nil {
                style.base = prior
            }
            if style.keys.isEmpty && t > 1e-7 { style.keys.append(PaintKey(time: 0, gradient: style.base)) }
            style.keys.removeAll { abs($0.time - t) <= 1e-7 }
            style.keys.append(PaintKey(time: t, gradient: gradient))
            style.keys.sort { $0.time < $1.time }
        } else {
            if let first = style.keys.first, first.time == 0, first.gradient == style.base {
                style.keys[0].gradient = gradient
            }
            style.base = gradient
        }
        try publishPaint(style, i, shape)
    }

    public mutating func linkPaintStyle(layerID: UUID, shape: Int, name: String) throws {
        let (i, _) = try paintTarget(layerID, shape)
        let label = try PaintStyle.checkedName(name)
        guard let style = paintStyles.first(where: { $0.name == label }) else { throw PaintStyleError.missing }
        try style.validate()
        try assignPaint(style, i, shape)
    }

    public mutating func detachPaintStyle(layerID: UUID, shape: Int) throws {
        let (i, target) = try paintTarget(layerID, shape)
        guard var style = target.paintStyle, !style.name.isEmpty else { throw PaintStyleError.missing }
        style.name = ""
        // Detaching never freezes an animated instance at frame zero.
        layers[i].art?.shapes[shape].paintStyle = style.keys.isEmpty ? nil : style
    }

    public mutating func removePaintKey(layerID: UUID, shape: Int, time: Double) throws {
        let (i, target) = try paintTarget(layerID, shape)
        guard var style = target.paintStyle,
              let key = style.keys.firstIndex(where: { abs($0.time-time) <= 1e-7 })
        else { throw PaintStyleError.missing }
        style.keys.remove(at: key)
        try publishPaint(style, i, shape)
    }

    /// Remove only this shape's overlay. Its original flat fill was never overwritten.
    public mutating func clearPaintStyle(layerID: UUID, shape: Int) throws {
        let (i, target) = try paintTarget(layerID, shape)
        guard target.gradient != nil else { throw PaintStyleError.missing }
        layers[i].art?.shapes[shape].paintStyle = nil
        layers[i].art?.shapes[shape].gradient = nil
    }
}

// MARK: - Reusable fill, outline and brush library

/// The archive is deliberately not a Project: no artwork, references, output
/// paths, project names, audio, or history of the actual paint values.
struct StylePack: Codable {
    static let limit = 1_048_576
    let format: String
    let styles: [SharedStyle]

    init(styles: [SharedStyle]) throws {
        guard !styles.isEmpty else { throw StyleProblem.missing }
        _ = try SharedStyle.index(styles)
        format = "animuse.styles.v1"
        self.styles = styles
    }
    func bytes() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let result = try encoder.encode(self)
        guard result.count <= Self.limit else { throw StyleProblem.archive }
        return result
    }
    /// Closed schema. Compare normalized objects so unknown fields (even on
    /// nested brushes) cannot masquerade as understood version-1 properties.
    static func read(_ data: Data) throws -> Self {
        guard data.count <= limit, let item = try? JSONDecoder().decode(Self.self,from:data),
              item.format == "animuse.styles.v1", !item.styles.isEmpty else { throw StyleProblem.archive }
        _ = try SharedStyle.index(item.styles)
        func normal(_ source: Data) throws -> Data {
            try JSONSerialization.data(withJSONObject:JSONSerialization.jsonObject(with:source),options:[.sortedKeys])
        }
        guard try normal(data) == normal(item.bytes()) else { throw StyleProblem.archive }
        return item
    }
}

enum StyleBook {
    typealias Channels = Set<StyleChannel>
    enum Edit {
        case new(String, StyleValues)
        case capture(UUID, Int, String, Channels, matching: Bool)
        case link(UUID, Int, UUID, Channels)
        case detach(UUID, Int, Channels)
        case update(UUID, StyleValues)
        case rename(UUID, String)
        case delete(UUID)
        case install(StylePack, independent: Bool)
    }
    struct Report {
        var changed = 0
        var layers = 0
        var added = 0
        var updated = 0
        var removed = 0
        var summary: String {
            var text = [String]()
            if added > 0 { text.append("新增 \(added) 个样式") }
            if updated > 0 { text.append("更新 \(updated) 个样式") }
            if removed > 0 { text.append("移除 \(removed) 个样式") }
            text.append("影响 \(layers) 层、\(changed) 个形状")
            return text.joined(separator:" · ")
        }
    }
    static func counts(in project: Project) -> [UUID:Int] {
        var result = [UUID:Int]()
        for layer in project.layers {
            for shape in layer.art?.shapes ?? [] {
                guard let links = shape.styleLinks else { continue }
                for id in Set(StyleChannel.allCases.compactMap({ links[$0] })) { result[id, default:0] += 1 }
            }
        }
        return result
    }
    static func values(from s: VectorShape, channels: Channels) throws -> StyleValues {
        guard !channels.isEmpty else { throw StyleProblem.fields }
        if channels.contains(.fill) {
            guard s.paintStyle == nil, s.gradient == nil else { throw StyleProblem.gradient }
        }
        if !channels.isSubset(of:[.fill]) {
            guard s.strokeHex != nil, s.strokeWidth > 0 else { throw StyleProblem.outline }
        }
        let result = StyleValues(fill:channels.contains(.fill) ? s.fillHex : nil,
                                 stroke:channels.contains(.stroke) ? s.strokeHex : nil,
                                 width:channels.contains(.width) ? s.strokeWidth : nil,
                                 brush:channels.contains(.brush) ? StyleBrush(s.ink) : nil)
        try result.validate()
        return result
    }

    /// All participating shapes are represented by their real vector data.
    /// A positional referent is never saved: sorting layers or moving a shape
    /// does not change its links. Set the links last so the local-override
    /// property observers cannot sever a propagation in progress.
    private static func apply(_ style: SharedStyle, _ channels: Channels, to shape: inout VectorShape) throws {
        let v = style.values
        guard !channels.isEmpty, channels.isSubset(of:v.channels) else { throw StyleProblem.fields }
        var links = shape.styleLinks ?? StyleLinks()
        if channels.contains(.fill), let color = v.fill {
            guard shape.gradient == nil, shape.paintStyle == nil else { throw StyleProblem.gradient }
            if !v.matches(shape,.fill) { shape.fillHex = color }
        }
        if channels.contains(.stroke), let color = v.stroke, !v.matches(shape,.stroke) { shape.strokeHex = color }
        if channels.contains(.width), let width = v.width {
            // Linking back to a Moho width adopts the same relative
            // pressure convention as later changes to that shared width.
            // Ordinary Animuse styles still use absolute pressure.
            if style.mohoLineWidth == true, width != shape.strokeWidth,
               var ink = shape.ink, !ink.stops.isEmpty {
                guard shape.strokeWidth > 0 else { throw StyleProblem.fields }
                let ratio = width / shape.strokeWidth
                for j in ink.stops.indices {
                    let next = ink.stops[j].width * ratio
                    guard (0...512).contains(next) else { throw StyleProblem.fields }
                    ink.stops[j].width = next
                    if let samples = ink.stops[j].segmentWidths {
                        let adjusted = samples.map { $0 * ratio }
                        guard adjusted.allSatisfy({ (0...512).contains($0) }) else { throw StyleProblem.fields }
                        ink.stops[j].segmentWidths = adjusted
                    }
                }
                shape.ink = ink
            }
            shape.strokeWidth = width
        }
        if channels.contains(.brush), let b = v.brush, b != StyleBrush(shape.ink) {
            shape.ink = b.applying(to:shape.ink)
        }
        if !channels.isSubset(of:[.fill]) {
            guard shape.strokeHex != nil, shape.strokeWidth > 0 else { throw StyleProblem.outline }
        }
        for c in channels { links[c] = style.id }
        shape.styleLinks = links
    }

    private static func eligible(_ layer: Layer, locked: Set<UUID>) -> Bool {
        layer.kind == .vector && !locked.contains(layer.id) &&
        !layer.tags.contains(where:{ $0.hasPrefix("animuse:linked:") })
    }

    /// Batch rewriting runs once per layer. Recompute stroke padding only
    /// when the width actually changes, never move pivots or alter point keys.
    private static func rewrite(_ p: inout Project, only: UUID? = nil, report: inout Report,
                                _ write: (UUID, Int, inout VectorShape) throws -> Void) throws {
        let locked = p.paintReadOnlyLayers
        for i in p.layers.indices {
            let id = p.layers[i].id
            guard only == nil || only == id, eligible(p.layers[i],locked:locked), var art = p.layers[i].art else { continue }
            var changed = 0, resize = false
            for j in art.shapes.indices {
                let original = art.shapes[j]
                var shape = original
                try write(id,j,&shape)
                guard shape != original else { continue }
                if shape.strokeWidth != original.strokeWidth { resize = true }
                art.shapes[j] = shape
                changed += 1
            }
            guard changed > 0 else { continue }
            if resize {
                art.bounds = VectorArt.computeBounds(art.shapes)
                p.layers[i].bounds = art.bounds
            }
            p.layers[i].art = art
            report.changed += changed
            report.layers += 1
        }
    }

    @discardableResult
    static func apply(_ edit: Edit, in project: inout Project) throws -> Report {
        var draft = project, items = project.sharedStyles, report = Report()
        let index = try SharedStyle.index(items)
        func target(_ id: UUID, _ shape: Int) throws -> VectorShape {
            guard let layer = project.layer(id), eligible(layer,locked:project.paintReadOnlyLayers),
                  let art = layer.art, art.shapes.indices.contains(shape), !art.shapes[shape].commands.isEmpty
            else { throw StyleProblem.target }
            return art.shapes[shape]
        }
        func position(_ id: UUID) throws -> Int {
            guard let i = items.firstIndex(where:{ $0.id == id }) else { throw StyleProblem.missing }
            return i
        }
        var publish = [UUID:SharedStyle]()
        switch edit {
        case .new(let name,let values):
            try values.validate()
            items.append(SharedStyle(name:name,values:values))
            report.added = 1
        case .capture(let id,let j,let name,let channels,let matching):
            let source = try target(id,j)
            let style = SharedStyle(name:name,values:try values(from:source,channels:channels))
            guard channels.allSatisfy({ source.styleLinks?[$0] == nil }) else { throw StyleProblem.conflict }
            items.append(style)
            report.added = 1
            try rewrite(&draft,only:matching ? nil : id,report:&report) { layer,n,s in
                guard matching || (layer == id && n == j), !s.commands.isEmpty,
                      channels.allSatisfy({ s.styleLinks?[$0] == nil && style.values.matches(s,$0) }),
                      channels.isSubset(of:[.fill]) || (s.strokeHex != nil && s.strokeWidth > 0) else { return }
                try apply(style,channels,to:&s)
            }
            guard report.changed > 0 else { throw StyleProblem.target }
        case .link(let id,let j,let styleID,let channels):
            _ = try target(id,j)
            guard let style = index[styleID] else { throw StyleProblem.missing }
            try rewrite(&draft,only:id,report:&report) { _,n,s in
                if n == j { try apply(style,channels,to:&s) }
            }
        case .detach(let id,let j,let channels):
            let source = try target(id,j)
            guard !channels.isEmpty, channels.allSatisfy({ source.styleLinks?[$0] != nil }) else { throw StyleProblem.missing }
            try rewrite(&draft,only:id,report:&report) { _,n,s in
                if n == j { for key in channels { s.makeLocal(key) } }
            }
        case .update(let id,let patch):
            let i = try position(id)
            try patch.validate()
            let value = items[i].values.applying(patch)
            guard value != items[i].values else { throw StyleProblem.unchanged }
            items[i].values = value
            items[i].revise()
            publish[id] = items[i]
            report.updated = 1
        case .rename(let id,let label):
            let i = try position(id)
            guard items[i].name != label else { throw StyleProblem.unchanged }
            items[i].name = label
            items[i].revise()
            report.updated = 1
        case .delete(let id):
            items.remove(at:try position(id))
            report.removed = 1
            try rewrite(&draft,report:&report) { _,_,s in
                for key in StyleChannel.allCases where s.styleLinks?[key] == id { s.makeLocal(key) }
            }
        case .install(let pack,let independent):
            _ = try SharedStyle.index(pack.styles)
            for value in pack.styles {
                if independent {
                    var label = value.name
                    var number = 1
                    while items.contains(where:{ $0.name.lowercased() == label.lowercased() }) {
                        number += 1
                        let suffix = "-\(number)"
                        label = String(value.name.prefix(64 - suffix.count))
                        while label.utf8.count + suffix.utf8.count > 256 { label.removeLast() }
                        label += suffix
                    }
                    items.append(SharedStyle(name:label,values:value.values))
                    report.added += 1
                } else if let prior = index[value.id] {
                    if prior == value { continue }
                    guard value.history.contains(prior.revision), prior.values.channels.isSubset(of:value.values.channels),
                          !prior.history.contains(value.revision) else { throw StyleProblem.conflict }
                    items[try position(value.id)] = value
                    report.updated += 1
                    publish[value.id] = value
                } else {
                    items.append(value)
                    report.added += 1
                }
            }
        }
        _ = try SharedStyle.index(items)
        draft.styleLibrary = items.isEmpty ? nil : items
        if !publish.isEmpty {
            try rewrite(&draft,report:&report) { _,_,s in
                guard let links = s.styleLinks else { return }
                let ids = Set(StyleChannel.allCases.compactMap { links[$0] })
                for id in ids {
                    if let style = publish[id] { try apply(style,links.channels(for:id),to:&s) }
                }
            }
        }
        guard draft != project else { throw StyleProblem.unchanged }
        try ProjectFile.validate(draft)
        project = draft
        return report
    }
}

extension StyleBook {
    /// A file may arrive after the active window changed. Approval is always
    /// bound to this exact candidate, never a second read of an external URL.
    struct Proposal: Identifiable {
        let id = UUID()
        let title: String
        let base: Project
        let result: Project
        let report: Report
        let epoch: UUID
        let revision: Int
        init(_ operation: Edit, title: String, project: Project, epoch: UUID, revision: Int) throws {
            var draft = project
            report = try StyleBook.apply(operation,in:&draft)
            self.title = title; self.base = project; self.result = draft
            self.epoch = epoch; self.revision = revision
        }
        func accepted(current: Project, epoch: UUID, revision: Int) throws -> Project {
            guard self.epoch == epoch, self.revision == revision, current == base else { throw StyleProblem.stale }
            return result
        }
    }
}

/// A selected existing solid fill, not a bucket's topology operation or a
/// gradient replacement. The VectorShape observer severs only its fill link.
enum VectorSolidFillEdit {
    enum Failure: LocalizedError {
        case target, fill, color, unchanged, stale
        var errorDescription: String? {
            switch self {
            case .target: return "请选择可编辑的本机矢量形状。"
            case .fill: return "只可修改已有的闭合纯色填充。渐变、液态、联动区域和点色不受此操作影响。"
            case .color: return "请输入非全透明的 #RRGGBB 或 #RRGGBBAA。"
            case .unchanged: return "本形状的填色没有变化。"
            case .stale: return "工程已改变，请重新核对所选形状和填色。"
            }
        }
    }

    static func color(_ hex: String) -> HexColor.RGBA? {
        guard let rgba = VectorOutlineEdit.rgba(hex), rgba.a > 0 else { return nil }
        return rgba
    }

    static func eligible(_ s: VectorShape) -> Bool {
        color(s.fillHex) != nil && s.gradient == nil && s.paintStyle == nil &&
        s.pointColors == nil && s.liquidMode == .normal && s.liquidHollow != true &&
        s.liquidRounding == nil && s.liquidRadiusTrack == nil && s.bucketRole == nil &&
        s.commands.contains(.close)
    }

    // Moho flat RGBA curves use the same evaluation and rendering as two
    // coincident paint stops. Match the canonical local shape exactly: do
    // not convert a true gradient, a shared fill or a procedural effect.
    static func uniform(_ hex:String) -> Gradient {
        Gradient(stops:[.init(offset:0,hex:hex),.init(offset:1,hex:hex)],start:Vec2(0,0.5),end:Vec2(1,0.5))
    }

    static func uniformKey(_ gradient:Gradient) -> Bool {
        VectorOutlineEdit.rgba(gradient.fromHex) != nil && gradient == uniform(gradient.fromHex)
    }

    static func keyEligible(_ s:VectorShape) -> Bool {
        guard s.styleLinks?.fill == nil, s.opacity == 1 else { return false }
        if eligible(s) { return true }
        guard let track = s.paintStyle, track.name.isEmpty, !track.keys.isEmpty,
              track.keys.first?.time == 0, track.keys.first?.gradient == track.base,
              track.base == uniform(s.fillHex), s.gradient == track.base,
              track.keys.allSatisfy({ uniformKey($0.gradient) }) else { return false }
        var flat = s; flat.gradient = nil; flat.paintStyle = nil
        return eligible(flat)
    }

    static func keyTime(_ frame:Int,in p:Project) -> Double? {
        guard let count = p.frameClock.count(seconds:p.duration), (1..<max(1,count)).contains(frame) else { return nil }
        return p.frameClock.seconds(frame)
    }

    static func applyKey(layer:UUID,shape:Int,frame:Int,colorHex:String,in p:inout Project) throws {
        guard let i = p.layerIndex(layer), p.layers[i].kind == .vector,
              !p.paintReadOnlyLayers.contains(layer), !p.layers[i].hasSmartShapes,
              p.layers[i].mediaSamples == nil, p.layers[i].meshStage == nil,
              var art = p.layers[i].art, art.shapes.indices.contains(shape),
              let time = keyTime(frame,in:p) else { throw Failure.target }
        var s = art.shapes[shape]
        guard keyEligible(s) else { throw Failure.fill }
        guard let color = VectorOutlineEdit.rgba(colorHex) else { throw Failure.color }
        let hex = HexColor.format(r:color.r,g:color.g,b:color.b,a:color.a)
        let base = uniform(s.fillHex)
        var track = s.paintStyle ?? PaintStyle(name:"",base:base,keys:[PaintKey(time:0,gradient:base)])
        let key = PaintKey(time:time,gradient:uniform(hex))
        if let j = track.keys.firstIndex(where:{ $0.time == time }) {
            guard track.keys[j] != key else { throw Failure.unchanged }
            track.keys[j] = key
        } else {
            guard track.keys.count < 512, s.paintStyle != nil || key.gradient != base else { throw Failure.unchanged }
            track.keys.insert(key,at:track.keys.firstIndex(where:{ $0.time > time }) ?? track.keys.count)
        }
        try track.validate()
        s.gradient = base; s.paintStyle = track
        art.shapes[shape] = s
        p.layers[i].art = art
    }

    static func apply(layer: UUID, shape: Int, colorHex: String, in p: inout Project) throws {
        guard let i = p.layerIndex(layer), p.layers[i].kind == .vector,
              !p.linkedSceneList.contains(where:{ $0.groupID == layer || $0.layers.values.contains(layer) }),
              !p.layers[i].tags.contains(where:{ $0.hasPrefix("animuse:linked:") }),
              var art = p.layers[i].art, art.shapes.indices.contains(shape) else { throw Failure.target }
        let old = art.shapes[shape]
        guard eligible(old) else { throw Failure.fill }
        guard let rgba = color(colorHex) else { throw Failure.color }
        guard rgba != color(old.fillHex) else { throw Failure.unchanged }
        art.shapes[shape].fillHex = colorHex.uppercased()
        p.layers[i].art = art
    }
}
