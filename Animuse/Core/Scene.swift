import Foundation

// MARK: - Gradients

public struct GradientStop: Codable, Hashable {
    public var offset: Double
    public var hex: String
    public init(offset: Double, hex: String) { self.offset = offset; self.hex = hex }
}

public struct Gradient: Codable, Hashable {
    public var fromHex: String
    public var toHex: String
    public var angleDeg: Double
    /// Multi-stop form (SVG imports). When set it replaces the two-colour form.
    public var stops: [GradientStop]?
    /// Radial gradient: `start` is the centre, `end` the focal point.
    public var radial: Bool?
    /// Start / end in the shape's bounding-box units (0…1); nil = derived from `angleDeg`.
    public var start: Vec2?
    public var end: Vec2?
    /// Radius of a radial gradient, in bounding-box units of the longer side.
    public var radius: Double?
    public init(fromHex: String, toHex: String, angleDeg: Double = 90) {
        self.fromHex = fromHex; self.toHex = toHex; self.angleDeg = angleDeg
    }
    public init(stops: [GradientStop], start: Vec2, end: Vec2, radial: Bool = false, radius: Double? = nil) {
        self.stops = stops
        self.start = start
        self.end = end
        self.radial = radial
        self.radius = radius
        let first = stops.first?.hex ?? "#000000"
        let last = stops.last?.hex ?? "#FFFFFF"
        // Keep the two-colour form meaningful for code that only reads fromHex / toHex.
        fromHex = first
        toHex = last
        let dx = end.x - start.x, dy = end.y - start.y
        angleDeg = atan2(dy, dx) * Angle.rad2deg
    }
    public var isRadial: Bool { radial == true }
    var radialFocus: Vec2 {
        let c = start ?? Vec2(0.5,0.5)
        guard let f = end, f.distance(to: c) < (radius ?? 0.5) else { return c }
        return f
    }
    public static let night = Gradient(fromHex: "#0B1D3A", toHex: "#2B1055", angleDeg: 90)
    public static let sunset = Gradient(fromHex: "#FF7E5F", toHex: "#FEB47B", angleDeg: 90)
    public static let sky = Gradient(fromHex: "#7FC8F8", toHex: "#E0F4FF", angleDeg: 90)
    public static let mint = Gradient(fromHex: "#0F9B8E", toHex: "#D7FFEC", angleDeg: 90)
}


// MARK: - Linked gradient fills and paint animation

/// Paint is carried by the source shape, not the tessellated result. This keeps
/// copied art self-contained and permits old readers to display the base fill.
/// Non-empty names identify shared styles inside one editable project. A
/// detached animated copy retains its keys but has no name.
public struct PaintKey: Codable, Hashable {
    public var time: Double
    public var gradient: Gradient
    public init(time: Double, gradient: Gradient) { self.time = time; self.gradient = gradient }
}

public enum PaintStyleError: LocalizedError {
    case target, name, linked, missing, duplicate, gradient, keys, topology, inconsistent
    public var errorDescription: String? {
        switch self {
        case .target: return "请选择可填色的矢量形状。"
        case .name: return "样式名称需为 1 至 64 个可见字符。"
        case .linked: return "关联工程中的样式请在源工程编辑。"
        case .missing: return "未找到样式或指定时间的色标帧。"
        case .duplicate: return "已有同名样式，请先关联或另取名称。"
        case .gradient: return "请检查色标顺序、颜色、起止点和半径。径向焦点需在圆内。"
        case .keys: return "色标帧时间无效、次序错误或超过每个样式 512 帧。"
        case .topology: return "动画期间渐变类型及色标数量须一致。"
        case .inconsistent: return "工程中同名样式不一致或基础渐变不匹配。"
        }
    }
}

public struct PaintStyle: Codable, Hashable {
    public var name: String
    public var base: Gradient
    public var keys: [PaintKey]
    public init(name: String, base: Gradient, keys: [PaintKey] = []) {
        self.name = name; self.base = base; self.keys = keys
    }

    static func checkedName(_ raw: String) throws -> String {
        let clean = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard (1...64).contains(clean.count), clean.utf8.count <= 256,
              clean.rangeOfCharacter(from: .controlCharacters) == nil else { throw PaintStyleError.name }
        return clean
    }

    static func check(_ g: Gradient) throws {
        func unit(_ p: Vec2) -> Bool { (0...1).contains(p.x) && (0...1).contains(p.y) }
        guard let s = g.stops, (2...32).contains(s.count), s.first?.hex == g.fromHex,
              s.last?.hex == g.toHex, let a = g.start, let b = g.end, unit(a), unit(b),
              g.angleDeg.isFinite else { throw PaintStyleError.gradient }
        if g.isRadial {
            guard let r = g.radius, (0.001...4).contains(r), a.distance(to: b) < r else { throw PaintStyleError.gradient }
        } else {
            guard a.distance(to: b) >= 0.0001, g.radius == nil else { throw PaintStyleError.gradient }
        }
        var previous = -1.0
        for v in s {
            guard (0...1).contains(v.offset), v.offset >= previous,
                  [7,9].contains(v.hex.utf8.count), v.hex.first == "#",
                  v.hex.dropFirst().allSatisfy({ $0.isASCII && $0.isHexDigit })
            else { throw PaintStyleError.gradient }
            previous = v.offset
        }
    }

    func validate() throws {
        if !name.isEmpty, try Self.checkedName(name) != name { throw PaintStyleError.name }
        try Self.check(base)
        guard keys.count <= 512 else { throw PaintStyleError.keys }
        var last = -1.0
        for key in keys {
            guard key.time >= 0, key.time < 1_000_000, key.time - last > 1e-7 else { throw PaintStyleError.keys }
            try Self.check(key.gradient)
            guard key.gradient.isRadial == base.isRadial, key.gradient.stops?.count == base.stops?.count
            else { throw PaintStyleError.topology }
            last = key.time
        }
    }

    /// Time is project time. Colours, alpha, positions and focal controls all
    /// interpolate. Matched stop indices preserve ordering, including hard edges.
    public func sample(at time: Double) -> Gradient {
        guard time.isFinite, time >= 0, let end = keys.last else { return base }
        if time >= end.time { return end.gradient }
        var lo = 0, hi = keys.count
        while lo < hi {
            let mid = (lo + hi) / 2
            if keys[mid].time < time { lo = mid + 1 } else { hi = mid }
        }
        guard lo < keys.count else { return end.gradient }
        let b = keys[lo]
        if b.time == time { return b.gradient }
        let a = lo > 0 ? keys[lo-1] : PaintKey(time: 0, gradient: base)
        let x = a.gradient, y = b.gradient
        guard b.time > a.time, let xs = x.stops, let ys = y.stops, xs.count == ys.count,
              let xa = x.start, let xb = x.end, let ya = y.start, let yb = y.end else { return x }
        let u = (time - a.time) / (b.time - a.time)
        func lerp(_ a: Double, _ b: Double) -> Double { a + (b-a) * u }
        func point(_ a: Vec2, _ b: Vec2) -> Vec2 { Vec2(lerp(a.x,b.x),lerp(a.y,b.y)) }
        let stops = zip(xs,ys).map { GradientStop(offset: lerp($0.offset,$1.offset), hex: HexColor.mix($0.hex,$1.hex,u)) }
        var start = point(xa,ya), finish = point(xb,yb)
        if !x.isRadial && start.distance(to: finish) < 0.0001 {
            // Opposite keyed axes can cross. Keep a valid half-frame instead
            // of leaving SVG and CoreGraphics to disagree on a zero vector.
            start = u < 0.5 ? xa : ya; finish = u < 0.5 ? xb : yb
        }
        return Gradient(stops: stops, start: start, end: finish, radial: x.isRadial,
                        radius: x.isRadial ? lerp(x.radius ?? 0.5, y.radius ?? 0.5) : nil)
    }
}

extension VectorArt {
    func samplingPaint(at time: Double) -> VectorArt {
        var result = self
        for i in shapes.indices {
            guard let style = shapes[i].paintStyle, !style.keys.isEmpty else { continue }
            result.shapes[i].gradient = style.sample(at: time)
        }
        return result
    }
}

extension Layer {
    public var hasPaintKeys: Bool {
        kind == .vector && art?.shapes.contains(where: { $0.paintStyle?.keys.isEmpty == false }) == true
    }
}

// MARK: - Styles shared by channel

/// Scene files are self contained: links identify the style, and the shape's
/// ordinary values are still authoritative to all renderers and older readers.
enum StyleChannel: String, Codable, CaseIterable, Identifiable {
    case fill, stroke, width, brush
    var id: String { rawValue }
    var title: String {
        switch self {
        case .fill: return "填色"
        case .stroke: return "线色"
        case .width: return "线宽"
        case .brush: return "笔刷"
        }
    }
    static func label(_ channels: Set<Self>) -> String {
        allCases.filter(channels.contains).map(\.title).joined(separator:"、")
    }
}

enum StyleProblem: LocalizedError {
    case name, fields, target, gradient, outline, missing, conflict, collision, archive, capacity, unchanged, stale, inconsistent
    var errorDescription: String? {
        switch self {
        case .name: return "请给样式取 1–64 个字的单行名称，不用路径或分号。"
        case .fields: return "请选择有效的样式属性。颜色为 #RRGGBB 或 #RRGGBBAA，线宽为 0.01–512。"
        case .target: return "请选择本工程可编辑的矢量路径，引用画稿请在来源工程修改。"
        case .gradient: return "此形状有渐变。请保留渐变、仅关联描线，或手动移除渐变后再关联填色。"
        case .outline: return "请先启用描边，或同时关联线色与线宽。"
        case .missing: return "找不到指定的样式或属性关联。"
        case .conflict: return "此样式在两份工程中分别编辑过，或版本过旧。未覆盖本地修改，可选择另存独立副本。"
        case .collision: return "存在不同来源的同名样式，请改名或导入独立副本。"
        case .archive: return "请选择本应用导出的样式库 JSON（版本 1，最多 1 MiB）。"
        case .capacity: return "每个工程最多可存 256 个共享样式。"
        case .unchanged: return "样式及画稿没有变化。"
        case .stale: return "工程有变动，请重新核对后再应用。"
        case .inconsistent: return "样式库、引用或画稿值不一致。未写入工程。"
        }
    }
}

/// Brush effects are shared; pressure stops, exposure keys and hidden edges
/// belong to each individual path and are never copied via the library.
struct StyleBrush: Codable, Hashable {
    var jitter = 0.0
    var widthNoise = 0.0
    var colorNoise = 0.0
    var seed = 1
    var fps = 12.0
    init() {}
    init(_ ink: InkProfile?) {
        guard let ink else { return }
        jitter = ink.jitter; widthNoise = ink.widthNoise; colorNoise = ink.colorNoise
        seed = ink.seed; fps = ink.fps
    }
    var valid: Bool {
        (0...64).contains(jitter) && (0...1).contains(widthNoise) && (0...1).contains(colorNoise) &&
        (0...1_000_000).contains(seed) && (0...60).contains(fps)
    }
    func applying(to original: InkProfile?) -> InkProfile? {
        var result = original ?? InkProfile()
        result.jitter = jitter; result.widthNoise = widthNoise; result.colorNoise = colorNoise
        result.seed = seed; result.fps = fps
        return result == InkProfile() ? nil : result
    }
}

struct StyleValues: Codable, Hashable {
    var fill: String?
    var stroke: String?
    var width: Double?
    var brush: StyleBrush?
    var channels: Set<StyleChannel> {
        var result = Set<StyleChannel>()
        if fill != nil { result.insert(.fill) }
        if stroke != nil { result.insert(.stroke) }
        if width != nil { result.insert(.width) }
        if brush != nil { result.insert(.brush) }
        return result
    }
    static func validColor(_ s: String) -> Bool {
        (s.utf8.count == 7 || s.utf8.count == 9) && s.first == "#" &&
        s.dropFirst().allSatisfy { $0.isASCII && $0.isHexDigit }
    }
    func validate() throws {
        guard !channels.isEmpty, fill.map(Self.validColor) != false, stroke.map(Self.validColor) != false,
              width.map({ (0.01...512).contains($0) }) != false, brush?.valid != false else { throw StyleProblem.fields }
    }
    /// A partial edit does not erase unmentioned channels.
    func applying(_ patch: Self) -> Self {
        Self(fill:patch.fill ?? fill,stroke:patch.stroke ?? stroke,width:patch.width ?? width,brush:patch.brush ?? brush)
    }
    func matches(_ s: VectorShape, _ channel: StyleChannel) -> Bool {
        func normalized(_ hex: String?) -> String? {
            guard let hex, Self.validColor(hex) else { return nil }
            return hex.uppercased() + (hex.utf8.count == 7 ? "FF" : "")
        }
        switch channel {
        case .fill: return fill != nil && s.gradient == nil && s.paintStyle == nil && normalized(fill) == normalized(s.fillHex)
        case .stroke: return stroke != nil && normalized(stroke) == normalized(s.strokeHex)
        case .width: return width == s.strokeWidth
        case .brush: return brush == StyleBrush(s.ink)
        }
    }
}

struct SharedStyle: Codable, Hashable, Identifiable {
    let id: UUID
    var name: String
    var values: StyleValues
    var revision: UUID
    /// Bounded ancestry lets another project advance several edits at once,
    /// while refusing divergent histories. It is not a file location or ACL.
    var history: [UUID]
    /// Source projects express their point pressure relative to this width.
    /// An ordinary shared style still leaves locally authored pressures alone.
    var mohoLineWidth: Bool?
    init(name: String, values: StyleValues) {
        id = UUID(); self.name = name; self.values = values; revision = UUID(); history = []
    }
    init(mohoWidth id:UUID, name:String, width:Double) {
        self.id = id; self.name = name; values = StyleValues(width:width)
        revision = id; history = []; mohoLineWidth = true
    }
    mutating func revise() {
        history = Array((history + [revision]).suffix(32))
        revision = UUID()
    }
    static func validName(_ name: String) -> Bool {
        (try? PaintStyle.checkedName(name)) == name &&
        name.rangeOfCharacter(from:CharacterSet(charactersIn:"/\\;；")) == nil
    }
    static func index(_ items: [Self]) throws -> [UUID:Self] {
        guard items.count <= 256 else { throw StyleProblem.capacity }
        var byID = [UUID:Self](), labels = Set<String>()
        for item in items {
            guard validName(item.name) else { throw StyleProblem.name }
            guard labels.insert(item.name.lowercased()).inserted else { throw StyleProblem.collision }
            guard item.history.count <= 32, Set(item.history + [item.revision]).count == item.history.count + 1,
                  byID.updateValue(item,forKey:item.id) == nil else { throw StyleProblem.inconsistent }
            try item.values.validate()
        }
        return byID
    }
}

struct StyleLinks: Codable, Hashable {
    var fill: UUID?
    var stroke: UUID?
    var width: UUID?
    var brush: UUID?
    var empty: Bool { fill == nil && stroke == nil && width == nil && brush == nil }
    subscript(_ key: StyleChannel) -> UUID? {
        get {
            switch key {
            case .fill: return fill
            case .stroke: return stroke
            case .width: return width
            case .brush: return brush
            }
        }
        set {
            switch key {
            case .fill: fill = newValue
            case .stroke: stroke = newValue
            case .width: width = newValue
            case .brush: brush = newValue
            }
        }
    }
    func channels(for id: UUID) -> Set<StyleChannel> {
        Set(StyleChannel.allCases.filter { self[$0] == id })
    }
    func matches(_ shape: VectorShape, in index: [UUID:SharedStyle]) -> Bool {
        guard !empty else { return false }
        for channel in StyleChannel.allCases {
            if let id = self[channel], index[id]?.values.matches(shape,channel) != true { return false }
        }
        return true
    }
}

extension VectorShape {
    /// Editing one property directly overrides only that link. Scheduled
    /// animation and stroke reveal edits must not sever brush inheritance.
    mutating func makeLocal(_ key: StyleChannel) {
        guard var links = styleLinks, links[key] != nil else { return }
        links[key] = nil
        styleLinks = links.empty ? nil : links
    }
}

extension Project {
    var paintReadOnlyLayers: Set<UUID> { Set(linkedSceneList.flatMap { $0.layers.values }) }

    func validatePaintStyles() throws {
        try swatchBook?.validate()
        let readOnly = paintReadOnlyLayers
        let styles = try SharedStyle.index(sharedStyles)
        var known = [String: PaintStyle]()
        for l in layers {
            guard let art = l.art else { continue }
            for shape in art.shapes {
                if let links = shape.styleLinks {
                    guard l.kind == .vector, !readOnly.contains(l.id), links.matches(shape,in:styles) else {
                        throw StyleProblem.inconsistent
                    }
                }
                guard let style = shape.paintStyle else { continue }
                try style.validate()
                guard shape.gradient == style.base else { throw PaintStyleError.inconsistent }
                // A referenced document may carry its own unrelated palette.
                if style.name.isEmpty || readOnly.contains(l.id) { continue }
                if let other = known[style.name], other != style { throw PaintStyleError.inconsistent }
                known[style.name] = style
            }
        }
    }
}

// MARK: - Layer effects (rendered at rasterisation time, like Moho's shape effects)

public struct LayerEffects: Codable, Hashable {
    public var shadow = false
    public var shadowColorHex = "#00000099"
    public var shadowOffset = Vec2(6, 10)
    public var shadowBlur: Double = 12
    public var glow = false
    public var glowColorHex = "#FFFFFF99"
    public var glowRadius: Double = 14
    public var outline = false
    public var outlineColorHex = "#000000"
    public var outlineWidth: Double = 5
    public var blur: Double = 0
    public init() {}
    /// Each channel has its own clock. A nil track preserves the exact pre-animation
    /// encoding. The unkeyed settings are never overwritten by a keyed edit.
    public enum Slot: String, Codable, CaseIterable, Hashable {
        case shadow, glow, outline, blur
        public var label:String {
            switch self { case .shadow:return "阴影"; case .glow:return "发光"; case .outline:return "描边"; case .blur:return "模糊" }
        }
        var limit:Double { self == .outline ? 32 : 64 }
    }
    public enum Segment: String, Codable, CaseIterable, Hashable {
        case linear, smooth, hold
        public var label:String {
            switch self { case .linear:return "线性"; case .smooth:return "缓入缓出"; case .hold:return "保持" }
        }
    }
    public struct Key: Codable, Hashable {
        public var slot:Slot
        public var time:Double
        public var mode:Segment
        public var enabled:Bool
        public var radius:Double
        public var color:String
        public var offset:Vec2
        /// Normalized sub-interval of the original smooth segment after a ripple cut.
        var arc:Vec2? = nil
        func fraction(_ phase:Double) -> Double {
            guard mode == .smooth else { return mode == .hold ? 0 : phase }
            func smooth(_ x:Double) -> Double { x*x*(3-2*x) }
            guard let arc else { return smooth(phase) }
            let start = smooth(arc.x), end = smooth(arc.y)
            guard end-start > 1e-9 else { return phase }
            return min(1,max(0,(smooth(arc.x + phase*(arc.y-arc.x))-start)/(end-start)))
        }
        var valid:Bool {
            if let w = arc, mode != .smooth || !(0...1).contains(w.x) || !(0...1).contains(w.y) || w.x >= w.y { return false }
            guard (0...3600).contains(time), (0...slot.limit).contains(radius),
                  abs(offset.x) <= 128, abs(offset.y) <= 128, slot == .shadow || offset == .zero else { return false }
            if slot == .blur { return color.isEmpty && enabled == (radius > 0) }
            guard (slot == .shadow || radius >= 0.1),
                  color.hasPrefix("#"), color.utf8.count == 7 || color.utf8.count == 9 else { return false }
            return color.dropFirst().allSatisfy { $0.isASCII && $0.isHexDigit }
        }
    }
    private enum CodingKeys:String,CodingKey {
        case shadow,shadowColorHex,shadowOffset,shadowBlur,glow,glowColorHex,glowRadius,outline,outlineColorHex,outlineWidth,blur,keys
    }
    private var sampledPadding:Double? = nil
    public private(set) var keys:[Key]?
    public var animated:Bool { keys?.isEmpty == false }
    public var isActive: Bool { sampledPadding != nil || animated || shadow || glow || outline || blur > 0 }
    static let epsilon = 1e-7
    enum Failure:LocalizedError {
        case invalid, unavailable, absent
        var errorDescription:String? {
            switch self {
            case .invalid:return "效果参数、键序或容量无效。每层最多 4096 个效果键。"
            case .unavailable:return "请选择独立的矢量、文字或图片层，并检查时间与蒙版限制。"
            case .absent:return "这一帧没有此效果键。"
            }
        }
    }
    func validateKeys() throws {
        guard let keys else { return }
        guard (1...4096).contains(keys.count), Slot.allCases.allSatisfy({ state($0,at:0).valid }) else { throw Failure.invalid }
        var last = -1.0
        var seen:[Slot:Double] = [:]
        for k in keys {
            guard k.valid, k.time >= last, k.time - (seen[k.slot] ?? -1) > Self.epsilon else { throw Failure.invalid }
            seen[k.slot] = k.time
            last = k.time
        }
    }
    public func key(_ slot:Slot,at t:Double) -> Key? {
        keys?.first { $0.slot == slot && abs(t - $0.time) <= Self.epsilon }
    }
    /// Stable padding across the entire timeline, including held/off frames.
    /// Changing a radius must never remap a painted mesh's vertex indices.
    public var padding: Double {
        if let sampledPadding { return sampledPadding }
        guard isActive else { return 0 }
        guard let keys, !keys.isEmpty else {
            return outlineWidth + glowRadius + shadowBlur + max(abs(shadowOffset.x),abs(shadowOffset.y)) + blur*2 + 4
        }
        var extent = max(outlineWidth, max(glowRadius*2, shadowBlur*2 + max(abs(shadowOffset.x),abs(shadowOffset.y))))
        var soft = blur
        for k in keys {
            switch k.slot {
            case .shadow: extent = max(extent, k.radius*2 + max(abs(k.offset.x),abs(k.offset.y)))
            case .glow: extent = max(extent,k.radius*2)
            case .outline: extent = max(extent,k.radius)
            case .blur: soft = max(soft,k.radius)
            }
        }
        return extent + soft*2 + 4
    }
    func state(_ slot:Slot,at time:Double,mode:Segment = .linear) -> Key {
        switch slot {
        case .shadow:return Key(slot:slot,time:time,mode:mode,enabled:shadow,radius:shadowBlur,color:shadowColorHex,offset:shadowOffset)
        case .glow:return Key(slot:slot,time:time,mode:mode,enabled:glow,radius:glowRadius,color:glowColorHex,offset:.zero)
        case .outline:return Key(slot:slot,time:time,mode:mode,enabled:outline,radius:outlineWidth,color:outlineColorHex,offset:.zero)
        case .blur:return Key(slot:slot,time:time,mode:mode,enabled:blur > 0,radius:blur,color:"",offset:.zero)
        }
    }
    private mutating func setState(_ k:Key) {
        switch k.slot {
        case .shadow: shadow = k.enabled; shadowBlur = k.radius; shadowColorHex = k.color; shadowOffset = k.offset
        case .glow: glow = k.enabled; glowRadius = k.radius; glowColorHex = k.color
        case .outline: outline = k.enabled; outlineWidth = k.radius; outlineColorHex = k.color
        case .blur: blur = k.radius
        }
    }
    /// Base before the first key, hold after the last. Switches step on the
    /// destination key; lengths, offsets and RGBA use the outgoing key's curve.
    public func sampled(at time:Double) -> LayerEffects {
        guard let keys, !keys.isEmpty, time.isFinite else { return self }
        var result = self
        result.sampledPadding = padding
        for slot in Slot.allCases {
            var left:Key?
            for k in keys where k.slot == slot {
                if k.time <= time + Self.epsilon { left = k; continue }
                if var a = left, a.mode != .hold, k.time > a.time {
                    let x = min(1,max(0,(time - a.time)/(k.time - a.time)))
                    let u = a.fraction(x)
                    if u > 0 {
                        a.radius += (k.radius - a.radius)*u
                        a.offset = a.offset + (k.offset - a.offset)*u
                        if slot != .blur { a.color = HexColor.mix(a.color,k.color,u) }
                        left = a
                    }
                }
                break
            }
            if let left { result.setState(left) }
        }
        return result
    }
    /// Reserve stable padding for every signed driver pose. Runtime values
    /// are clamped once after summing drivers; authored effects are untouched.
    func reservingSmartEffects(_ tracks:[SmartChannelTrack]?) -> LayerEffects {
        let channels = (tracks ?? []).filter { $0.property.isEffect }
        guard !channels.isEmpty else { return self }
        var result = self
        var peaks = [SmartProperty:Double]()
        for track in channels {
            let peak = track.stops.map { abs($0.delta) }.max() ?? 0
            let factor:Double = [.effectBlur,.effectGlowRadius,.effectShadowBlur].contains(track.property) ? 2 : 1
            // Bezier control handles may overshoot; the final evaluated
            // radius/offset is always clamped to the documented channel range.
            let span:Double = [.effectShadowX,.effectShadowY].contains(track.property) ? 256 :
                (track.property == .effectOutlineWidth ? 32 : 64)
            let overshoot = track.stops.contains { $0.easing == .bezier || $0.incoming != nil }
            peaks[track.property,default:0] += min(span,overshoot ? span : peak) * factor
        }
        // Even with many additive controllers, the final clamped property
        // cannot exceed this per-channel bound. Do not allocate huge textures.
        var extra = 0.0
        for (property, peak) in peaks {
            let maximum:Double
            switch property {
            case .effectShadowX,.effectShadowY: maximum = 256
            case .effectOutlineWidth: maximum = 32
            default: maximum = 128
            }
            extra += min(maximum,peak)
        }
        result.sampledPadding = max(4,padding) + extra + 4
        return result
    }

    func applyingSmartEffects(_ values:[SmartProperty:Double]) -> LayerEffects {
        var result = self
        func apply(_ key:SmartProperty,_ base:Double,_ low:Double,_ high:Double) -> Double {
            guard let delta = values[key], delta != 0 else { return base }
            return min(high,max(low,base+delta))
        }
        result.blur = apply(.effectBlur,blur,0,64)
        result.glowRadius = apply(.effectGlowRadius,glowRadius,0.1,64)
        result.outlineWidth = apply(.effectOutlineWidth,outlineWidth,0.1,32)
        result.shadowBlur = apply(.effectShadowBlur,shadowBlur,0,64)
        result.shadowOffset.x = apply(.effectShadowX,shadowOffset.x,-128,128)
        result.shadowOffset.y = apply(.effectShadowY,shadowOffset.y,-128,128)
        return result
    }

    mutating func put(_ k:Key, remove:Bool = false) throws {
        var next = keys ?? []
        if let i = next.firstIndex(where:{ $0.slot == k.slot && abs($0.time - k.time) <= Self.epsilon }) { next.remove(at:i) }
        else if remove { throw Failure.absent }
        if !remove {
            guard k.valid else { throw Failure.invalid }
            next.insert(k,at:next.firstIndex { $0.time > k.time || ($0.time == k.time && $0.slot.rawValue > k.slot.rawValue) } ?? next.endIndex)
        }
        var draft = self
        draft.keys = next.isEmpty ? nil : next
        try draft.validateKeys()
        self = draft
    }
    mutating func replaceKeys(_ samples:[Key]) throws {
        var draft = self
        draft.keys = samples.isEmpty ? nil : samples.sorted {
            $0.time == $1.time ? $0.slot.rawValue < $1.slot.rawValue : $0.time < $1.time
        }
        try draft.validateKeys()
        self = draft
    }
    mutating func mapEffectTimes(_ map:(Double)throws->Double) throws {
        guard var edits = keys else { return }
        for i in edits.indices { edits[i].time = try map(edits[i].time) }
        var draft = self
        draft.keys = edits
        try draft.validateKeys()
        self = draft
    }
    func staticSample(at time:Double) -> LayerEffects {
        var flat = sampled(at:time)
        flat.keys = nil
        flat.sampledPadding = nil
        return flat
    }
    /// A slider on an animated channel writes only that channel. Nonanimated
    /// channels remain static; scrubbing must not capture untouched values.
    mutating func edit(at t:Double,_ body:(inout LayerEffects)->Void) throws {
        let before = sampled(at:t)
        var after = before, draft = self
        body(&after)
        for slot in Slot.allCases {
            let mode = key(slot,at:t)?.mode ?? .linear
            let next = after.state(slot,at:t,mode:mode)
            guard next != before.state(slot,at:t,mode:mode) else { continue }
            if keys?.contains(where:{ $0.slot == slot }) == true { try draft.put(next) }
            else { draft.setState(next) }
        }
        try draft.validateKeys()
        self = draft
    }

    public static func named(_ name: String, color: String?) -> LayerEffects? {
        var e = LayerEffects()
        switch name.lowercased() {
        case "shadow", "阴影", "投影": e.shadow = true; if let c = color { e.shadowColorHex = c }
        case "glow", "发光": e.glow = true; if let c = color { e.glowColorHex = c }
        case "outline", "描边": e.outline = true; if let c = color { e.outlineColorHex = c }
        case "blur", "模糊": e.blur = 6
        default: return nil
        }
        return e
    }
}

// MARK: - Text layer

public struct TextSpec: Codable, Hashable {
    public var text: String
    public var fontSize: Double
    public var colorHex: String
    public var bold: Bool
    public var alignment: String   // leading | center | trailing
    public var strokeHex: String?
    /// Extra letter spacing in em (0.1 = 10 % of the font size).
    public var tracking: Double = 0
    /// Outline width in em (nil strokeHex disables it).
    public var strokeWidth: Double = 0.06
    /// Wrap width in points; 0 = no wrapping.
    public var boxWidth: Double = 0
    /// Italic slant. Rendered by the system font on device and as CSS/SVG font-style.
    public var italic: Bool = false
    /// A font family name (Apple PostScript or family name) or a CSS font-family list; empty = system font.
    public var fontFamily: String = ""
    public init(text: String, fontSize: Double = 96, colorHex: String = "#FFFFFF", bold: Bool = true, alignment: String = "center", strokeHex: String? = nil, tracking: Double = 0, strokeWidth: Double = 0.06, boxWidth: Double = 0, italic: Bool = false, fontFamily: String = "") {
        self.text = text; self.fontSize = fontSize; self.colorHex = colorHex; self.bold = bold; self.alignment = alignment; self.strokeHex = strokeHex
        self.tracking = tracking; self.strokeWidth = strokeWidth; self.boxWidth = boxWidth
        self.italic = italic; self.fontFamily = fontFamily
    }
    enum CodingKeys: String, CodingKey {
        case text, fontSize, colorHex, bold, alignment, strokeHex, tracking, strokeWidth, boxWidth, italic, fontFamily
    }
    /// Older projects omit italic and fontFamily; they decode as the system upright font.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        text = try c.decode(String.self, forKey: .text)
        fontSize = try c.decodeIfPresent(Double.self, forKey: .fontSize) ?? 96
        colorHex = try c.decodeIfPresent(String.self, forKey: .colorHex) ?? "#FFFFFF"
        bold = try c.decodeIfPresent(Bool.self, forKey: .bold) ?? true
        alignment = try c.decodeIfPresent(String.self, forKey: .alignment) ?? "center"
        strokeHex = try c.decodeIfPresent(String.self, forKey: .strokeHex)
        tracking = try c.decodeIfPresent(Double.self, forKey: .tracking) ?? 0
        strokeWidth = try c.decodeIfPresent(Double.self, forKey: .strokeWidth) ?? 0.06
        boxWidth = try c.decodeIfPresent(Double.self, forKey: .boxWidth) ?? 0
        italic = try c.decodeIfPresent(Bool.self, forKey: .italic) ?? false
        fontFamily = try c.decodeIfPresent(String.self, forKey: .fontFamily) ?? ""
    }
}

// MARK: - Particles

public struct ParticleSettings: Codable, Hashable {
    public var count: Int = 30
    public var seed: Int = 7
    /// Sprite travels this many units per second (world units), wrapping inside the area.
    public var drift = Vec2(0, 140)
    public var spin: Double = 0          // degrees per second
    public var twinkle: Bool = true
    public var sizeMin: Double = 0.5
    public var sizeMax: Double = 1.2
    public var areaW: Double = 1080
    public var areaH: Double = 1920
    public var kind: String = "stars"
    /// Fixed positions painted with the scatter brush (world units); nil = procedural field.
    public var scatterPoints: [Vec2]?
    var curve: CurveParticles?
    public init() {}

    public static func named(_ name: String, canvas: Vec2) -> ParticleSettings {
        var p = ParticleSettings()
        p.areaW = canvas.x; p.areaH = canvas.y
        switch name.lowercased() {
        case "rain", "雨": p.kind = "rain"; p.drift = Vec2(-60, 900); p.count = 60; p.twinkle = false; p.sizeMin = 0.25; p.sizeMax = 0.45; p.spin = 25
        case "snow", "雪": p.kind = "snow"; p.drift = Vec2(30, 130); p.count = 50; p.twinkle = false; p.sizeMin = 0.3; p.sizeMax = 0.7; p.spin = 40
        case "stars", "星": p.kind = "stars"; p.drift = Vec2(0, 0); p.count = 40; p.twinkle = true; p.sizeMin = 0.3; p.sizeMax = 0.9; p.spin = 10
        case "confetti", "彩纸", "纸屑": p.kind = "confetti"; p.drift = Vec2(80, 420); p.count = 60; p.twinkle = false; p.sizeMin = 0.3; p.sizeMax = 0.8; p.spin = 220
        case "bubbles", "气泡": p.kind = "bubbles"; p.drift = Vec2(20, -220); p.count = 30; p.twinkle = false; p.sizeMin = 0.3; p.sizeMax = 0.9; p.spin = 0
        case "hearts", "爱心", "心": p.kind = "hearts"; p.drift = Vec2(0, -160); p.count = 24; p.twinkle = true; p.sizeMin = 0.3; p.sizeMax = 0.8; p.spin = 15
        case "fireflies", "萤火": p.kind = "fireflies"; p.drift = Vec2(10, -20); p.count = 36; p.twinkle = true; p.sizeMin = 0.2; p.sizeMax = 0.5; p.spin = 0
        case "leaves", "落叶", "叶子": p.kind = "leaves"; p.drift = Vec2(150, 250); p.count = 26; p.twinkle = false; p.sizeMin = 0.4; p.sizeMax = 0.9; p.spin = 90
        case "petals", "花瓣", "樱花": p.kind = "petals"; p.drift = Vec2(90, 160); p.count = 30; p.twinkle = false; p.sizeMin = 0.35; p.sizeMax = 0.8; p.spin = 60
        default: break
        }
        return p
    }
}

// MARK: - Blend modes & masks

public enum BlendMode: String, Codable, Hashable, CaseIterable {
    case normal, multiply, screen, add, darken, lighten
    case overlay, hardLight = "hard-light", softLight = "soft-light"
    case colorDodge = "color-dodge", colorBurn = "color-burn"
    case difference, exclusion, hue, saturation, color, luminosity
    public var displayName: String {
        switch self {
        case .normal: return "正常"; case .multiply: return "正片叠底"; case .screen: return "滤色"
        case .add: return "线性减淡(添加)"; case .darken: return "变暗"; case .lighten: return "变亮"
        case .overlay: return "叠加"; case .hardLight: return "强光"; case .softLight: return "柔光"
        case .colorDodge: return "颜色减淡"; case .colorBurn: return "颜色加深"
        case .difference: return "差值"; case .exclusion: return "排除"
        case .hue: return "色相"; case .saturation: return "饱和度"
        case .color: return "颜色"; case .luminosity: return "明度"
        }
    }
}

/// Keyframe track modifiers (Moho-style): applied on top of the sampled curve.
public enum TrackModifier: Codable, Hashable {
    case oscillate          // mirror the curve around its start value, ping-pong over the key span
    case bounce(decay: Double)
    case noise(amplitude: Double, seed: Int)
    case smooth

    public var name: String {
        switch self {
        case .oscillate: return "往复"
        case .bounce: return "弹跳"
        case .noise: return "随机"
        case .smooth: return "平滑"
        }
    }
}

// MARK: - Smart bones (angle-driven actions)

public struct SmartBoneTarget: Codable, Hashable {
    public enum Kind: String, Codable, Hashable { case layerSwitch, boneRotation, layerX, layerY, layerScale, layerOpacity }
    public var kind: Kind
    public var targetID: UUID
    public var from: Double
    public var to: Double
    public init(kind: Kind, targetID: UUID, from: Double, to: Double) {
        self.kind = kind; self.targetID = targetID; self.from = from; self.to = to
    }
}

public struct SmartBone: Codable, Hashable, Identifiable {
    public var id: UUID = UUID()
    public var name: String
    public var boneID: UUID
    /// Rotation delta range (degrees) that drives the outputs; values outside clamp to from/to.
    public var inputMin: Double = -45
    public var inputMax: Double = 45
    public var targets: [SmartBoneTarget] = []
    public var enabled: Bool = true
    public init(name: String, boneID: UUID, inputMin: Double = -45, inputMax: Double = 45, targets: [SmartBoneTarget] = []) {
        self.name = name; self.boneID = boneID; self.inputMin = inputMin; self.inputMax = inputMax; self.targets = targets
    }

    public func output(at angle: Double) -> Double {
        let span = inputMax - inputMin
        guard abs(span) > 1e-6 else { return 0 }
        return max(0, min(1, (angle - inputMin) / span))
    }
}

// MARK: - Bone dynamics (damped spring follow-through, baked to keyframes)

public struct BoneDynamics: Codable, Hashable {
    public var stiffness: Double = 140
    public var damping: Double = 11
    /// Sinusoidal wind strength (deg/s² per unit) – 0 disables.
    public var wind: Double = 0
    /// World y of a ground plane the bone tip bounces off; nil disables.
    public var floorY: Double?
    /// Push the bone tip out of other bones (Moho "collide with"); the radius is per-bone.
    public var collide: Bool = false
    public var radius: Double = 12
    /// Cloth: also spring towards the offset kept from the left sibling chain, so a grid of bones moves as a sheet.
    public var clothCoupling: Double = 0
    /// Cloth: collide with the other cloth chains too (sheet self-collision).
    public var selfCollide: Bool = false
    /// Cloth: if the sheet stretches more than this (world units) from its rest offset the link tears. 0 = never.
    public var tearDistance: Double = 0
    public var torn: Bool = false
    /// Downward acceleration in deg/s² that turns the bone tip toward the floor (Moho's gravity dial). 0 = none.
    public var gravity: Double = 0
    /// Relative weight of the bone (Moho's weight dial): 1 = normal, heavier bones react slower to spring, wind and gravity.
    public var weight: Double = 1
    public init(stiffness: Double = 140, damping: Double = 11, wind: Double = 0, floorY: Double? = nil, collide: Bool = false, radius: Double = 12, clothCoupling: Double = 0, selfCollide: Bool = false, tearDistance: Double = 0, gravity: Double = 0, weight: Double = 1) {
        self.stiffness = stiffness; self.damping = damping; self.wind = wind; self.floorY = floorY; self.collide = collide; self.radius = radius
        self.clothCoupling = clothCoupling; self.selfCollide = selfCollide; self.tearDistance = tearDistance
        self.gravity = gravity; self.weight = weight
    }
    enum CodingKeys: String, CodingKey {
        case stiffness, damping, wind, floorY, collide, radius, clothCoupling, selfCollide, tearDistance, torn, gravity, weight
    }
    /// Projects saved before gravity and weight existed decode with their neutral values.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        stiffness = try c.decodeIfPresent(Double.self, forKey: .stiffness) ?? 140
        damping = try c.decodeIfPresent(Double.self, forKey: .damping) ?? 11
        wind = try c.decodeIfPresent(Double.self, forKey: .wind) ?? 0
        floorY = try c.decodeIfPresent(Double.self, forKey: .floorY)
        collide = try c.decodeIfPresent(Bool.self, forKey: .collide) ?? false
        radius = try c.decodeIfPresent(Double.self, forKey: .radius) ?? 12
        clothCoupling = try c.decodeIfPresent(Double.self, forKey: .clothCoupling) ?? 0
        selfCollide = try c.decodeIfPresent(Bool.self, forKey: .selfCollide) ?? false
        tearDistance = try c.decodeIfPresent(Double.self, forKey: .tearDistance) ?? 0
        torn = try c.decodeIfPresent(Bool.self, forKey: .torn) ?? false
        gravity = try c.decodeIfPresent(Double.self, forKey: .gravity) ?? 0
        weight = try c.decodeIfPresent(Double.self, forKey: .weight) ?? 1
    }
}

/// Rotation limits (degrees, relative to the rest pose).
public struct AngleConstraint: Codable, Hashable {
    public var minDeg: Double
    public var maxDeg: Double
    public init(minDeg: Double, maxDeg: Double) { self.minDeg = minDeg; self.maxDeg = maxDeg }
    public func clamp(_ v: Double) -> Double { max(min(minDeg, maxDeg), min(max(minDeg, maxDeg), v)) }
}

public struct Marker: Codable, Hashable, Identifiable {
    public var id: UUID = UUID()
    public var time: Double
    public var name: String
    public var colorHex: String = "#FF9F0A"
    public init(time: Double, name: String, colorHex: String = "#FF9F0A") {
        self.time = max(0, time); self.name = name; self.colorHex = colorHex
    }
}

/// CSS-style cubic-bezier easing (x1,y1,x2,y2) solved numerically.
public struct CubicBezier: Codable, Hashable {
    public var cp1: Vec2
    public var cp2: Vec2
    public init(cp1: Vec2, cp2: Vec2) { self.cp1 = cp1; self.cp2 = cp2 }
    public static let snappy = CubicBezier(cp1: Vec2(0.2, 1.2), cp2: Vec2(0.3, 1))
    public static let smooth = CubicBezier(cp1: Vec2(0.42, 0), cp2: Vec2(0.58, 1))
    public static let heavy = CubicBezier(cp1: Vec2(0.7, 0), cp2: Vec2(0.6, 1))
    public static let overshoot = CubicBezier(cp1: Vec2(0.1, 1.4), cp2: Vec2(0.4, 1))

    static func axis(_ a: Double, _ b: Double, _ t: Double) -> Double {
        let mt = 1 - t
        return 3 * mt * mt * t * a + 3 * mt * t * t * b + t * t * t
    }
    /// y for a given x (both 0…1), x clamped to the [0,1] range of the curve's x-extent.
    public func value(x: Double) -> Double {
        guard x > 0 else { return 0 }
        guard x < 1 else { return 1 }
        var t = x
        for _ in 0..<8 {
            let cx = Self.axis(cp1.x, cp2.x, t) - x
            if abs(cx) < 1e-6 { break }
            let mt = 1 - t
            let derivative = 3 * mt * mt * cp1.x + 6 * mt * t * (cp2.x - cp1.x) + 3 * t * t * (1 - cp2.x)
            if abs(derivative) < 1e-6 { break }
            t -= cx / derivative
            t = max(0, min(1, t))
        }
        return Self.axis(cp1.y, cp2.y, t)
    }
}

// MARK: - Action clips (reusable keyframe snippets)

public struct ActionClip: Codable, Hashable, Identifiable {
    public var id: UUID = UUID()
    public var name: String
    public var duration: Double
    public var bones: [UUID: BoneAnimation] = [:]
    public var layers: [UUID: LayerAnimation] = [:]
    public init(name: String, duration: Double, bones: [UUID: BoneAnimation], layers: [UUID: LayerAnimation]) {
        self.name = name; self.duration = duration; self.bones = bones; self.layers = layers
    }
}

public enum ActionLibrary {
    /// Copies every key inside [from, to] (shifted to 0) into a named clip.
    public static func save(_ project: Project, name: String, from: Double, to: Double) -> ActionClip {
        let f0 = min(from, to), f1 = max(from, to)
        func slice(_ track: Track) -> Track {
            var t = Track(defaultValue: track.defaultValue, isDiscrete: track.isDiscrete)
            for k in track.keys where k.time >= f0 - 1e-9 && k.time <= f1 + 1e-9 {
                var copy = k
                copy.time = aligned(max(0, min(f1 - f0, k.time - f0)), project.frameClock)
                copy.id = UUID()
                t.keys.append(copy)
            }
            if !t.isEmpty {
                // The first authored switch may be later than the cut. Until
                // then, retain the child held at the cut, not the file default.
                if t.isDiscrete, let first = t.keys.first, first.time > 1e-9 {
                    t.defaultValue = track.authoredValue(at:f0)
                }
                t.muted = track.muted
                t.modifier = track.modifier
                if case .noise = track.modifier {
                    let offset = (track.noiseClockOffset ?? 0) + f0
                    t.noiseClockOffset = offset == 0 ? nil : offset
                }
            }
            return t
        }
        func sliceBone(_ a: BoneAnimation) -> BoneAnimation {
            var r = BoneAnimation()
            r.rotation = slice(a.rotation); r.x = slice(a.x); r.y = slice(a.y); r.scaleX = slice(a.scaleX); r.scaleY = slice(a.scaleY)
            return r
        }
        func sliceLayer(_ a: LayerAnimation) -> LayerAnimation {
            var r = LayerAnimation()
            r.x = slice(a.x); r.y = slice(a.y); r.rotation = slice(a.rotation); r.scaleX = slice(a.scaleX); r.scaleY = slice(a.scaleY)
            r.opacity = slice(a.opacity); r.switchIndex = slice(a.switchIndex)
            return r
        }
        let readonlyBones = project.liveRigReadOnlyBones, readonlyLayers = project.liveRigReadOnlyLayers
        var bones: [UUID: BoneAnimation] = [:]
        for b in project.bones where !b.anim.isEmpty && !readonlyBones.contains(b.id) {
            bones[b.id] = sliceBone(b.anim)
        }
        var layers: [UUID: LayerAnimation] = [:]
        for l in project.layers where !l.anim.isEmpty && !readonlyLayers.contains(l.id) {
            layers[l.id] = sliceLayer(l.anim)
        }
        return ActionClip(name: name, duration: max(0.1, f1 - f0), bones: bones, layers: layers)
    }

    private static func aligned(_ t: Double, _ clock: FrameClock) -> Double {
        guard let f = Int(exactly:(t * clock.rate).rounded()) else { return t }
        let grid = clock.seconds(f)
        return abs(grid - t) <= max(1e-12, 4 * grid.ulp) ? grid : t
    }

    /// A modifier belongs to an entire track. A partial slice changes oscillation
    /// and bounce periods or loses the samples used by the smoothing filter.
    static func capture(_ project: Project, name: String, from: Double, to: Double) throws -> ActionClip {
        guard from >= 0, to < 1_000_000, to - from >= 1e-6 else { throw ActionInstanceError.invalidRange }
        func check(_ tracks: [Track]) throws {
            for track in tracks where track.modifier != nil || track.keys.contains(where: { $0.motion != nil }) {
                let kept = track.keys.filter { $0.time >= from - 1e-9 && $0.time <= to + 1e-9 }
                if !kept.isEmpty && kept.count != track.keys.count { throw ActionInstanceError.modifierConflict }
            }
        }
        let readonlyBones = project.liveRigReadOnlyBones, readonlyLayers = project.liveRigReadOnlyLayers
        for b in project.bones where !readonlyBones.contains(b.id) {
            let a = b.anim
            try check([a.rotation, a.x, a.y, a.scaleX, a.scaleY])
        }
        for l in project.layers where !readonlyLayers.contains(l.id) {
            let a = l.anim
            try check([a.rotation, a.x, a.y, a.scaleX, a.scaleY, a.opacity, a.switchIndex])
        }
        var clip = save(project, name: name, from: from, to: to)
        guard clip.hasTargets(in: project) else { throw ActionInstanceError.empty }
        clip.duration = to - from
        return clip
    }

    /// Legacy call sites can ignore a refused paste. Editor and planner use
    /// copyKeys so they can explain any conflict and leave no partial changes.
    public static func apply(_ clip: ActionClip, to project: inout Project, at start: Double) {
        try? copyKeys(clip, to: &project, at: start)
    }

    static func copyKeys(_ clip: ActionClip, to target: inout Project, at start: Double, cycling: Bool = false) throws {
        guard start >= 0, clip.duration > 0, start + clip.duration < 1_000_000 else { throw ActionInstanceError.invalidRange }
        guard clip.hasTracks else { throw ActionInstanceError.empty }
        var project = target
        let clock = project.frameClock
        func merge(_ track: inout Track, _ source: Track) throws {
            guard !source.isEmpty else { return }
            guard source.isDiscrete == track.isDiscrete else { throw ActionInstanceError.invalidKey }
            var incoming = source.keys
            if !cycling, source.isDiscrete, let first = incoming.first, first.time > 1e-9 {
                // A reordered switch has a different default index. Preserve
                // the receiver's earlier exposures by inserting a local hold,
                // never by changing the receiver's track-wide default.
                let until = start + first.time
                guard !track.keys.contains(where: {
                    $0.time >= start - 1e-9 && $0.time < until - 1e-9 && $0.value != source.defaultValue
                }) else { throw ActionInstanceError.invalidKey }
                if track.authoredValue(at:start) != source.defaultValue {
                    incoming.insert(Keyframe(time:0,value:source.defaultValue,easing:.linear),at:0)
                }
            }
            var index = 0, keys: [Keyframe] = []
            var previous = -1.0
            for k in incoming {
                var copy = k
                copy.time = aligned(start + k.time, clock)
                guard k.time >= 0, k.time <= clip.duration + 1e-9, copy.time > previous + 1e-9, copy.value.isFinite
                else { throw ActionInstanceError.invalidKey }
                previous = copy.time
                while index < track.keys.count && track.keys[index].time < copy.time - 1e-9 {
                    keys.append(track.keys[index]); index += 1
                }
                if index < track.keys.count && abs(track.keys[index].time - copy.time) <= 1e-9 {
                    copy.id = track.keys[index].id
                    copy.editorialLabel = copy.editorialLabel ?? track.keys[index].editorialLabel
                    index += 1
                } else { copy.id = UUID() }
                keys.append(copy)
            }
            keys.append(contentsOf:track.keys.dropFirst(index))
            if !cycling {
                if keys.count != incoming.count {
                    guard source.modifier == nil && track.modifier == nil && track.isMuted == source.isMuted
                    else { throw ActionInstanceError.modifierConflict }
                } else {
                    track.modifier = source.modifier
                    track.muted = source.muted
                    if source.isMuted && !source.isDiscrete { track.defaultValue = source.defaultValue }
                    if case .noise = source.modifier {
                        let offset = (source.noiseClockOffset ?? 0) - start
                        track.noiseClockOffset = offset == 0 ? nil : offset
                    }
                }
            }
            track.keys = keys
        }
        for (id, anim) in clip.bones where !anim.isEmpty {
            guard let i = project.boneIndex(id) else { throw ActionInstanceError.missing }
            try merge(&project.bones[i].anim.rotation, anim.rotation)
            try merge(&project.bones[i].anim.x, anim.x)
            try merge(&project.bones[i].anim.y, anim.y)
            try merge(&project.bones[i].anim.scaleX, anim.scaleX)
            try merge(&project.bones[i].anim.scaleY, anim.scaleY)
        }
        for (id, anim) in clip.layers where !anim.isEmpty {
            guard let i = project.layerIndex(id) else { throw ActionInstanceError.missing }
            try merge(&project.layers[i].anim.x, anim.x)
            try merge(&project.layers[i].anim.y, anim.y)
            try merge(&project.layers[i].anim.rotation, anim.rotation)
            try merge(&project.layers[i].anim.scaleX, anim.scaleX)
            try merge(&project.layers[i].anim.scaleY, anim.scaleY)
            try merge(&project.layers[i].anim.opacity, anim.opacity)
            try merge(&project.layers[i].anim.switchIndex, anim.switchIndex)
        }
        target = project
    }

    /// Repeat a tail range in one transaction. Refusal leaves all tracks,
    /// timing, IDs and metadata in their original project.
    @discardableResult
    public static func cycle(_ project: inout Project, from: Double, to: Double, times: Int) throws -> Double {
        try TimelineCycle.repeatTail(&project, from:from, to:to, times:times).end
    }
}

/// Repeat an authored, closed range into its unwritten tail. Unlike a
/// reusable ActionClip, this edit sees every timed channel in the document;
/// it must not silently return an incomplete copy, or move any later keys.
enum TimelineCycle {
    enum Problem: LocalizedError {
        case arguments, range, empty, occupied, seam, unsupported, curve, limit
        var errorDescription: String? {
            switch self {
            case .arguments:
                return "请单独指定额外循环次数（1–20），例如「循环2次」或「循环 0到1秒 2次」。"
            case .range:
                return "请选工程内至少一帧的区间，且重复后总时长不超过 60 分钟。"
            case .empty:
                return "这段没有可重复的关键帧变化。若只想重复预览，请发「循环播放」。"
            case .occupied:
                return "循环区间结束后已有关键帧。为避免覆盖或改变其他动画，请选尾部区间，或先另存副本整理后续键。"
            case .seam:
                return "区间首尾的值不同。请先让两端回到相同的姿势、镜头或曝光；若只想重复预览，请发「循环播放」。"
            case .unsupported:
                return "这段含不能同步复制的驱动、音视频、动作引用或特殊轨道。请先分离这些内容，或改用「循环播放」。"
            case .curve:
                return "选区跨过无法无损截取的曲线，或关键帧太密。请改用明确的起止键。"
            case .limit:
                return "重复会超出可编辑关键帧或矢量点容量，请缩短范围或减少次数。"
            }
        }
    }

    struct Result {
        let end: Double
        let duration: Double
        let repeats: Int
        let channels: Int
        let keys: Int
        var summary: String {
            "已额外循环 \(repeats) 次，复制 \(channels) 条轨道、增添 \(keys) 个键，片长 \(String(format:"%.3f",duration)) 秒"
        }
    }

    static func repeatTail(_ target: inout Project, from: Double, to: Double, times: Int,
                           extendDuration: Bool = true) throws -> Result {
        let clock = target.frameClock
        let end = canonical(to + (to - from) * Double(times), clock)
        guard (1...20).contains(times), FrameClock.editingRates.contains(target.fps),
              (0...3600).contains(from), (0...3600).contains(to),
              (0...3600).contains(target.duration), to <= target.duration + 1e-9,
              to - from >= clock.seconds(1) - 1e-9, (0...3600).contains(end),
              extendDuration || end <= target.duration else { throw Problem.range }
        // Document-wide clocks cannot be dropped from an otherwise
        // successful multi-channel repeat. Static drawing and bind data are
        // left alone; only actual time drivers are rejected here.
        guard target.filmMaster == nil, target.audio == nil,
              target.audioArrangement?.clips.isEmpty != false, target.voiceCues?.isEmpty != false,
              target.linkedSceneList.isEmpty, target.localLayerReferences.isEmpty,
              target.actionInstanceList.isEmpty, target.layerCompRestore == nil,
              !target.rigSetList.contains(where: { !$0.switches.isEmpty }),
              target.camera.subjectCues?.isEmpty != false, target.camera.exposure?.active != true
        else { throw Problem.unsupported }
        var draft = target
        var edit = Copier(from: from, to: to, times: times, clock: clock)
        do {
            try ProjectFile.validate(target)
            for i in draft.bones.indices {
                var bone = draft.bones[i]
                guard bone.fkFollow == nil, bone.parentCuts?.isEmpty != false, bone.ikChain?.cuts.isEmpty != false
                else { throw Problem.unsupported }
                for axis in BoneProperty.allCases { try edit.scalar(&bone.anim[axis]) }
                if var chain = bone.ikChain {
                    try edit.scalar(&chain.influence)
                    bone.ikChain = chain
                }
                draft.bones[i] = bone
            }
            for i in draft.layers.indices {
                var layer = draft.layers[i]
                guard layer.planeTravel == nil, layer.particle == nil, layer.stageLane == nil, layer.meshStage == nil, layer.mediaSamples == nil,
                      layer.art?.hasAnimatedInk != true
                else { throw Problem.unsupported }
                for axis in LayerProperty.allCases { try edit.scalar(&layer.anim[axis]) }
                try edit.switchTrack(&layer.anim.switchIndex,interpolates:layer.switchChildInterpolation == true)
                if var block = layer.timelineBlock {
                    try edit.gates(&block)
                    layer.timelineBlock = block
                }
                if var path = layer.pathFollow {
                    try edit.scalar(&path.progress)
                    layer.pathFollow = path
                }
                if var points = layer.pointAnimation {
                    try edit.geometry(&points.keys)
                    layer.pointAnimation = points
                }
                if var cage = layer.warpCage {
                    try edit.geometry(&cage.keys)
                    layer.warpCage = cage
                }
                if var curvers = layer.curvers {
                    for j in curvers.indices {
                        try edit.geometry(&curvers[j].keys)
                        if var keys = curvers[j].axisKeys {
                            try edit.geometry(&keys)
                            curvers[j].axisKeys = keys
                        }
                    }
                    layer.curvers = curvers
                }
                if var fx = layer.effects, let keys = fx.keys {
                    var repeated = [LayerEffects.Key]()
                    for slot in LayerEffects.Slot.allCases {
                        var channel = keys.filter { $0.slot == slot }
                        try edit.effects(&channel, base: fx.state(slot, at: from))
                        repeated += channel
                    }
                    if Set(repeated) != Set(keys) { try fx.replaceKeys(repeated) }
                    layer.effects = fx
                }
                if var art = layer.art {
                    for j in art.shapes.indices {
                        if var paint = art.shapes[j].paintStyle {
                            try edit.paint(&paint)
                            art.shapes[j].paintStyle = paint
                        }
                        if var values = art.shapes[j].liquidRadiusTrack {
                            try edit.scalar(&values)
                            art.shapes[j].liquidRadiusTrack = values
                        }
                        if var values = art.shapes[j].paintOrderTrack {
                            try edit.scalar(&values)
                            art.shapes[j].paintOrderTrack = values
                        }
                    }
                    layer.art = art
                }
                draft.layers[i] = layer
            }
            try edit.scalar(&draft.camera.x)
            try edit.scalar(&draft.camera.y)
            try edit.scalar(&draft.camera.zoom)
            if var lens = draft.camera.multiplane {
                try edit.scalar(&lens.focus)
                if var iris = lens.photoDefocus?.irisStops {
                    try edit.scalar(&iris)
                    lens.photoDefocus?.irisStops = iris
                }
                if var camera = lens.camera3D {
                    for axis in Camera3DEdit.Channel.allCases { try edit.scalar(&camera[keyPath: axis.path]) }
                    lens.camera3D = camera
                }
                draft.camera.multiplane = lens
            }
            guard edit.channels > 0, edit.added > 0 else { throw Problem.empty }
            if end > draft.duration { draft.duration = end }
            for layer in draft.layers where layer.isCelExposureTrack {
                let track = layer.anim.switchIndex
                guard track.isDiscrete, track.keys.count <= 4000, track.keys.first?.time == 0,
                      track.keys.first?.value == track.defaultValue,
                      track.keys.allSatisfy({ key in
                          let f = key.time * draft.frameRate
                          return abs(f - f.rounded()) <= 1e-8 &&
                              Int(exactly:key.value).map(layer.childIDs.indices.contains) == true
                      }) else { throw Problem.curve }
            }
            try ProjectFile.validate(draft)
        } catch let problem as Problem {
            throw problem
        } catch let error as VectorPointError {
            switch error { case .limit: throw Problem.limit; default: throw Problem.curve }
        } catch { throw Problem.curve }

        target = draft
        return Result(end: end, duration: draft.duration, repeats: times, channels: edit.channels, keys: edit.added)
    }

    private static func canonical(_ t: Double, _ clock: FrameClock) -> Double {
        guard let frame = Int(exactly: (clock.rate * t).rounded()) else { return t }
        let candidate = clock.seconds(frame)
        return abs(candidate - t) <= max(1e-12, 8*t.ulp) ? candidate : t
    }

    private struct Copier {
        let from: Double
        let to: Double
        let times: Int
        let clock: FrameClock
        // Lower than file-wide geometry limits; taken before allocating arrays.
        var capacity = 1_000_000
        var channels = 0
        var added = 0

        private func same(_ a: Double, _ b: Double) -> Bool {
            abs(a-b) <= max(1e-12, 8*max(a.ulp,b.ulp))
        }

        mutating func append<K, V: Equatable>(
            _ keys: inout [K], time: (K) -> Double, value: (K) -> V, spacing: Double, weight: Int,
            begin: (K?, K, Double) throws -> K, terminal: (K, Double) -> K,
            copy: (K, Double) -> K, join: (K, K) -> K
        ) throws {
            guard let last = keys.last else { return }
            guard time(last) < to || same(time(last),to) else { throw Problem.occupied }
            var prior = -1.0
            for key in keys {
                let t = time(key)
                guard (0..<1_000_000).contains(t), t - prior > spacing else { throw Problem.curve }
                prior = t
            }
            guard let first = keys.firstIndex(where: { time($0) > from || same(time($0),from) }) else { return }
            let initial = same(time(keys[first]),from) ? keys[first] :
                try begin(first == 0 ? nil : keys[first-1], keys[first], from)
            // Even many identical static keys are not a repeatable change.
            guard keys[first...].contains(where: { value($0) != value(initial) }) else { return }
            guard value(initial) == value(last) else { throw Problem.seam }
            let internalStart = same(time(keys[first]),from) ? first + 1 : first
            let endPresent = same(time(last),to)
            let endKey = endPresent ? last : terminal(last,to)
            let midCount = keys.count - internalStart - (endPresent ? 1 : 0)
            let new = times * (midCount + 1) + (endPresent ? 0 : 1)
            guard midCount >= 0, weight > 0, new <= capacity / weight,
                  new + keys.count <= 65_536 else { throw Problem.limit }
            // Keeping the source endpoint as a shared seam preserves its
            // identity, sample and incoming segment. Its previous outgoing
            // ease had no destination; give the new segment the first ease.
            let middle = Array(keys[internalStart..<(keys.count - (endPresent ? 1 : 0))])
            if endPresent { keys[keys.count - 1] = join(last,initial) }
            else {
                // Terminal hold already evaluated this same value. A new
                // key at the held endpoint cannot change earlier samples.
                guard time(endKey) - time(last) > spacing else { throw Problem.curve }
                keys.append(join(endKey,initial))
            }

            for round in 1...times {
                let shift = (to-from) * Double(round)
                for source in middle {
                    let next = Self.shift(time(source), by: shift, clock: clock)
                    guard next - time(keys[keys.count-1]) > spacing else { throw Problem.curve }
                    keys.append(copy(source,next))
                }
                let next = Self.shift(to, by: shift, clock: clock)
                guard next - time(keys[keys.count-1]) > spacing else { throw Problem.curve }
                let seam = copy(endKey,next)
                keys.append(round < times ? join(seam,initial) : seam)
            }
            capacity -= new * weight
            channels += 1; added += new
        }

        static func shift(_ t: Double, by delta: Double, clock: FrameClock) -> Double {
            TimelineCycle.canonical(t + delta, clock)
        }

        private static func tailWindow(_ w: Vec2?, _ u: Double, _ f: (Double) -> Double) throws -> Vec2 {
            let range = w ?? Vec2(0,1)
            let start = range.x + (range.y - range.x) * u
            guard (0...1).contains(range.x), (0...1).contains(range.y), start > range.x, start < range.y,
                  abs(f(range.y) - f(start)) > 1e-9 else { throw Problem.curve }
            return Vec2(start,range.y)
        }

        mutating func scalar(_ track: inout Track) throws {
            guard !track.keys.isEmpty else { return }
            guard track.modifier == nil, track.keys.allSatisfy({ $0.motion == nil }) else { throw Problem.unsupported }
            guard track.defaultValue.isFinite, Set(track.keys.map(\.id)).count == track.keys.count,
                  track.keys.allSatisfy({ key in
                      key.value.isFinite && [key.cp1,key.cp2].compactMap { $0 }.allSatisfy { $0.x.isFinite && $0.y.isFinite } &&
                      key.curveWindow.map { $0.x >= 0 && $0.y <= 1 && $0.x < $0.y &&
                          abs(key.baseCurve($0.y)-key.baseCurve($0.x)) > 1e-9 } != false
                  }) else { throw Problem.curve }
            let original = track
            func make(_ key: Keyframe, _ t: Double) -> Keyframe {
                var result = key
                result.id = UUID(); result.time = t
                return result
            }
            try append(&track.keys, time: { $0.time }, value: { $0.value }, spacing: 1e-9, weight: 1,
                       begin: { prior, next, t in
                           let value = original.authoredValue(at:t)
                           guard let prior, !original.isDiscrete else { return .init(time:t,value:value,easing:.linear) }
                           var result = make(prior,t)
                           result.value = value
                           if prior.easing != .linear {
                               let u = (t-prior.time)/(next.time-prior.time)
                               result.curveWindow = try Self.tailWindow(prior.curveWindow,u,prior.baseCurve)
                           }
                           return result
                       }, terminal: make, copy: make, join: { tail, head in
                           var result = tail
                           result.easing = head.easing; result.cp1 = head.cp1; result.cp2 = head.cp2
                           result.curveWindow = head.curveWindow
                           return result
                       })
        }

        mutating func geometry<K: CycleGeometry>(_ keys: inout [K]) throws {
            guard let first = keys.first else { return }
            try append(&keys, time: { $0.time }, value: { $0.payload }, spacing: 1e-7, weight: first.weight,
                       begin: { prior, next, t in
                           guard let prior else { return next.retimed(t, renewing: true) }
                           // Keyed deformer widths and shape controls can be
                           // clamped between keys. Retain original segments
                           // exactly rather than approximating a mid-curve cut.
                           return try prior.starting(at:t,before:next)
                       }, terminal: { $0.retimed($1,renewing:true) },
                       copy: { $0.retimed($1,renewing:true) },
                       join: { tail, head in
                           var result = tail
                           result.easing = head.easing; result.hold = head.hold; result.curveWindow = head.curveWindow
                           return result
                       })
        }

        mutating func switchTrack(_ track: inout Track, interpolates: Bool) throws {
            if interpolates, from > 0,
               let next = track.keys.first(where:{ $0.time > from && !same($0.time,from) }) {
                let prior = track.keys.last(where:{ $0.time < from || same($0.time,from) })
                if prior.map({ same($0.time,from) }) != true, (prior?.value ?? track.defaultValue) != next.value {
                    // A discrete index is insufficient to reproduce the
                    // already-interpolated geometry at a mid-transition cut.
                    throw Problem.curve
                }
            }
            try scalar(&track)
        }

        mutating func paint(_ paint: inout PaintStyle) throws {
            let base = paint.base
            try append(&paint.keys, time:{ $0.time }, value:{ $0.gradient }, spacing:1e-7,
                       weight:base.stops?.count ?? 1,
                       begin: { prior, next, t in
                           let initial = prior?.gradient ?? base
                           // An in-between color is quantized (and a linear
                           // axis may be clamped). A sampled gradient is not
                           // a lossless new anchor into that same segment.
                           guard (prior == nil && t == 0) || initial == next.gradient else { throw Problem.curve }
                           return .init(time:t,gradient:initial)
                       }, terminal: { .init(time:$1,gradient:$0.gradient) }, copy: { .init(time:$1,gradient:$0.gradient) },
                       join: { tail, _ in tail })
            guard paint.keys.count <= 512 else { throw Problem.limit }
        }

        mutating func gates(_ block: inout TimelineBlock) throws {
            guard block.start <= from || same(block.start,from) else { throw Problem.unsupported }
            try append(&block.gates, time: { $0.time }, value: { $0.shown }, spacing: 1e-9, weight: 1,
                       begin: { left, _, t in .init(time:t,shown:left?.shown ?? true) },
                       terminal: { .init(time:$1,shown:$0.shown) }, copy: { .init(time:$1,shown:$0.shown) },
                       join: { tail, _ in tail })
            guard block.valid else { throw Problem.limit }
        }

        mutating func effects(_ keys: inout [LayerEffects.Key], base: LayerEffects.Key) throws {
            func move(_ key: LayerEffects.Key, _ t: Double) -> LayerEffects.Key { var k = key; k.time = t; return k }
            // Before the first keyed effect, the unkeyed effect is held.
            // Do not introduce a ramp to the first key or re-quantize a
            // partially sampled interpolated RGBA curve.
            try append(&keys, time: { $0.time }, value: { FXValue($0) }, spacing: LayerEffects.epsilon, weight: 1,
                       begin: { prior, next, t in
                           guard prior == nil || prior?.mode == .hold else { throw Problem.curve }
                           var k = move(prior ?? base,t); k.mode = .hold; k.arc = nil; return k
                       }, terminal: move, copy: move, join: { tail, head in
                           var k = tail; k.mode = head.mode; k.arc = head.arc; return k
                       })
        }
    }

    private struct FXValue: Equatable {
        let enabled: Bool, radius: Double, color: String, offset: Vec2
        init(_ k: LayerEffects.Key) { enabled=k.enabled; radius=k.radius; color=k.color; offset=k.offset }
    }
}

private protocol CycleGeometry {
    associatedtype Payload: Equatable
    var time: Double { get }
    var payload: Payload { get }
    var weight: Int { get }
    var easing: Easing { get set }
    var hold: Bool { get set }
    var curveWindow: Vec2? { get set }
    func retimed(_ time: Double, renewing: Bool) -> Self
    func starting(at time: Double, before next: Self) throws -> Self
}

private extension CycleGeometry {
    func starting(at time: Double, before next: Self) throws -> Self {
        guard hold || payload == next.payload else { throw TimelineCycle.Problem.curve }
        return retimed(time,renewing:true)
    }
}

extension VectorPointKey: CycleGeometry {
    fileprivate var payload: [Vec2] { positions }
    fileprivate var weight: Int { positions.count }
    fileprivate func retimed(_ t: Double, renewing: Bool) -> Self {
        var result = Self(id:renewing ? UUID() : id, time:t, positions:positions, easing:easing, hold:hold)
        result.curveWindow = curveWindow
        return result
    }
    fileprivate func starting(at t: Double, before next: Self) throws -> Self {
        var result = retimed(t,renewing:true)
        guard !hold else { return result }
        let u = (t-time)/(next.time-time)
        let w = curveWindow ?? Vec2(0,1)
        let clipped = Vec2(w.x+(w.y-w.x)*u,w.y)
        guard easing.valid(window:clipped) else { throw TimelineCycle.Problem.curve }
        let factor = easing.phase(u,within:curveWindow)
        result.positions = zip(positions,next.positions).map { $0.lerp($1,factor) }
        result.curveWindow = easing == .linear ? nil : clipped
        return result
    }
}

extension WarpCageKey: CycleGeometry {
    fileprivate var payload: [Vec2] { controls }
    fileprivate var weight: Int { controls.count }
    fileprivate func retimed(_ t: Double, renewing: Bool) -> Self { var k=self; k.time=t; return k }
}

private struct CurverCycleValue: Equatable { let points: [Vec2]; let widths: [Double] }
extension CurverKey: CycleGeometry {
    fileprivate var payload: CurverCycleValue { .init(points:controls,widths:widths) }
    fileprivate var weight: Int { controls.count + widths.count }
    fileprivate func retimed(_ t: Double, renewing: Bool) -> Self { var k=self; k.time=t; return k }
}
extension CurverAxisKey: CycleGeometry {
    fileprivate var payload: CurverCycleValue { .init(points:points,widths:tensions) }
    fileprivate var weight: Int { points.count + tensions.count }
    fileprivate func retimed(_ t: Double, renewing: Bool) -> Self { var k=self; k.time=t; return k }
}

// MARK: - Live action instances

/// One non-destructive placement of an ActionClip. Duration includes all repeats.
/// Newer placements are evaluated above earlier placements on channels they share.
public struct ActionInstance: Codable, Hashable, Identifiable {
    enum CycleMode: String, Codable, CaseIterable, Identifiable {
        case loop, pingPong, hold
        var id:String { rawValue }
        var title:String {
            switch self {
            case .loop:return "连续循环"
            case .pingPong:return "往返循环"
            case .hold:return "播放一次后停留"
            }
        }
    }
    struct Cycle: Codable, Hashable {
        var mode:CycleMode
        var rate:Double
        var phase:Double
        var reverse:Bool
        var valid:Bool { (0.125...8).contains(rate) && (0...1).contains(phase) }

        func time(elapsed:Double,length:Double,isLast:Bool)->Double? {
            guard valid,length.isFinite,length>=1e-6,elapsed.isFinite else { return nil }
            let raw=max(0,elapsed)*rate/length+phase
            guard raw.isFinite&&raw<1e13 else { return nil }
            let p=abs(raw-raw.rounded())<1e-10 ? raw.rounded() : raw
            let unit:Double
            switch mode {
            case .hold:unit=min(1,p)
            case .loop:
                let fract=p-floor(p)
                unit=(isLast && p>0 && fract==0) ? 1 : fract
            case .pingPong:
                let pass=floor(p),fract=p-pass
                unit=pass.truncatingRemainder(dividingBy:2)==0 ? fract : 1-fract
            }
            return (reverse ? 1-unit : unit)*length
        }
    }
    struct Timing: Codable, Hashable {
        var original: Double
        var edited: Double
        var clock = EditorialClock()
        var openEnd = false

        var valid: Bool {
            (1e-6...1_000_000).contains(original) && (1e-6...1_000_000).contains(edited)
                && clock.valid && clock.source(edited) <= original + 1e-7
        }
    }
    public var id = UUID()
    public var clipID: UUID
    public var name: String
    public var start: Double
    public var duration: Double
    public var weight: Double
    public var repeats: Int
    public var muted = false
    var timing: Timing?
    var cycle: Cycle?
    public var end: Double { start + duration }

    var validTiming: Bool {
        start.isFinite && start >= 0 && duration.isFinite && duration >= 1e-6 &&
        end < 1_000_000 && weight.isFinite && (0...1).contains(weight) && (1...64).contains(repeats)
            && timing?.valid != false && cycle?.valid != false
    }

    func localTime(at time: Double, length: Double) -> Double? {
        guard !muted, validTiming, weight > 0, time.isFinite,
              time.nextUp >= start, time <= end.nextUp, length > 0, length.isFinite else { return nil }
        // Internal loop seams start the next pass; the end of the last pass
        // displays its final sample, not an extra flash of the first pose.
        let unit = max(0, time - start) / duration
        if let timing, timing.openEnd && time >= end-1e-10 { return nil }
        if let cycle {
            let elapsed=timing.map { $0.clock.source(unit*$0.edited) } ?? (unit*duration)
            return cycle.time(elapsed:elapsed,length:length,isLast:time>=end-1e-10)
        }
        let phase: Double
        if let timing {
            phase = timing.clock.source(unit * timing.edited) / timing.original * Double(repeats)
        } else { phase = unit * Double(repeats) }
        let p = abs(phase - phase.rounded()) < 1e-10 ? phase.rounded() : phase
        return p >= Double(repeats) ? length : (p - floor(p)) * length
    }
}

enum ActionInstanceError: LocalizedError {
    case missing, invalid, duplicate, invalidName, empty, inUse, limit, invalidRange, invalidKey, modifierConflict
    var errorDescription: String? {
        switch self {
        case .missing: return "动作或引用已不存在，请重新选择。"
        case .invalid: return "请检查起点、总时长、权重和重复次数。"
        case .duplicate: return "已有同名动作引用，请换个名称。"
        case .invalidName: return "请输入 1 到 64 个字的名称。"
        case .empty: return "范围内没有可用的骨骼或图层关键帧。"
        case .inUse: return "此动作仍有引用。先移除这些引用，再删除源动作。"
        case .limit: return "工程已达到 256 个动作引用上限。"
        case .invalidRange: return "请选择片长内的有效时间段。"
        case .modifierConflict: return "修饰器或静音会影响整条轨道。请先选完整轨道范围；如目标还有其他键，请用「引用动作」。"
        case .invalidKey: return "关键帧的时间或数值无效，或同一位置已有关键帧。"
        }
    }
}

private extension Track {
    mutating func mixAction(_ track: Track, at local: Double, over time: Double, weight: Double, discrete: Bool = false) {
        guard !isMuted, !track.isMuted, let seed = track.keys.first else { return }
        var value: Double
        if discrete {
            // A cel index is categorical, never an interpolated number. First key
            // starts exactly at its own time, including a switch keyed at zero.
            guard weight >= 0.5 else { return }
            // Subtraction can lose several local ULPs: e.g. 2.3 - 2.0
            // lands below a 0.3 s cut. Bound any rounding correction by
            // both the world clock's precision and the minimum key spacing.
            let slop = min(1e-9, 4 * max(time.ulp,local.ulp))
            value = track.keys.last(where: { $0.time <= local + slop })?.value ?? track.defaultValue
            guard value.isFinite, abs(value) < 1_000_000 else { return }
            value = value.rounded()
        } else {
            value = track.value(at: local)
            if weight < 1 { value = self.value(at: time) * (1 - weight) + value * weight }
            guard value.isFinite else { return }
        }
        // A nonempty sampled track follows the renderer's normal keyed-vs-smart
        // precedence. Reuse an ID to avoid minting random keys on every frame.
        self = Track(defaultValue: value, isDiscrete: discrete,
                     keys: [Keyframe(id: seed.id, time: time, value: value, easing: .linear)])
    }
}

extension ActionClip {
    func hasTargets(in project: Project) -> Bool {
        project.bones.contains { bones[$0.id]?.isEmpty == false } ||
        project.layers.contains { layers[$0.id]?.isEmpty == false }
    }
    var hasTracks: Bool {
        bones.values.contains(where: { !$0.isEmpty }) || layers.values.contains(where: { !$0.isEmpty })
    }
}

/// Read-only playback embedded in a linked scene, not another link to resolve.
/// After unlinking, the placements and their sources become ordinary local actions.
struct LinkedActionPlayback: Codable, Hashable {
    var clips: [ActionClip]
    var instances: [ActionInstance]
}

extension Project {
    private static func instanceName(_ name: String) throws -> String {
        let value = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty, value.count <= 64, value.utf8.count <= 512,
              value.rangeOfCharacter(from: .controlCharacters) == nil else { throw ActionInstanceError.invalidName }
        return value
    }

    func validateActionInstances() throws {
        var count = 0
        func check(_ clips: [ActionClip], _ instances: [ActionInstance]) throws {
            guard !instances.isEmpty else { return }
            count += instances.count
            guard count <= 256 else { throw ActionInstanceError.limit }
            let ids = Set(clips.map(\.id))
            guard ids.count == clips.count, Set(instances.map(\.id)).count == instances.count
            else { throw ActionInstanceError.invalid }
            var names = Set<String>()
            for placement in instances {
                guard ids.contains(placement.clipID) else { throw ActionInstanceError.missing }
                guard placement.validTiming else { throw ActionInstanceError.invalid }
                let name = try Self.instanceName(placement.name)
                guard names.insert(name.lowercased()).inserted else { throw ActionInstanceError.duplicate }
            }
            let referenced = Set(instances.map(\.clipID))
            for clip in clips where referenced.contains(clip.id) {
                guard clip.duration > 0, clip.duration < 1_000_000, clip.hasTracks else { throw ActionInstanceError.empty }
            }
        }
        try check(actionList, actionInstanceList)
        for link in linkedSceneList {
            guard let payload = link.actionPlayback else { continue }
            let permittedLayers = Set(link.layers.values), permittedBones = Set(link.bones.values)
            guard payload.clips.allSatisfy({
                permittedLayers.isSuperset(of: $0.layers.keys) && permittedBones.isSuperset(of: $0.bones.keys)
            }) else { throw ActionInstanceError.invalid }
            try check(payload.clips, payload.instances)
        }
    }

    /// Same-name saves replace a source *in place*. Existing instances continue
    /// to point at its UUID. An invalid replacement must not erase the old take.
    mutating func storeAction(_ clip: ActionClip) throws {
        var copy = self
        if let index = actionList.firstIndex(where: { $0.name == clip.name }) {
            var updated = clip
            updated.id = actionList[index].id
            if actionInstanceList.contains(where: { $0.clipID == updated.id }) && !updated.hasTargets(in: self) {
                throw ActionInstanceError.empty
            }
            copy.actions?[index] = updated
        } else {
            copy.actions = actionList + [clip]
        }
        try copy.validateActionInstances()
        self = copy
    }

    mutating func updateActionSource(id: UUID, from: Double, to: Double) throws {
        guard let source = actionList.first(where: { $0.id == id }) else { throw ActionInstanceError.missing }
        guard from >= 0, to <= duration, to.isFinite, to - from >= 1e-6 else { throw ActionInstanceError.invalidRange }
        // Capture authored keys, never the evaluated placements (no recursive feedback).
        var clip = try ActionLibrary.capture(self, name: source.name, from: from, to: to)
        clip.id = id
        clip.duration = to - from
        try replaceActionSource(clip)
    }

    mutating func replaceActionSource(_ clip: ActionClip) throws {
        guard let i = actionList.firstIndex(where: { $0.id == clip.id }) else { throw ActionInstanceError.missing }
        guard clip.duration > 0, clip.duration < 1_000_000, clip.hasTargets(in: self) else {
            throw ActionInstanceError.empty
        }
        var draft = self
        draft.actions?[i] = clip
        try draft.validateActionInstances()
        self = draft
    }

    mutating func deleteActionSource(id: UUID) throws {
        guard !actionInstanceList.contains(where: { $0.clipID == id }) else { throw ActionInstanceError.inUse }
        guard let i = actionList.firstIndex(where: { $0.id == id }) else { throw ActionInstanceError.missing }
        actions?.remove(at: i)
        if actions?.isEmpty == true { actions = nil }
    }

    @discardableResult mutating func linkAction(clipID: UUID, name: String, start: Double, duration: Double,
                                                weight: Double = 1, repeats: Int = 1) throws -> UUID {
        guard let clip = actionList.first(where: { $0.id == clipID }) else { throw ActionInstanceError.missing }
        guard clip.hasTargets(in: self) else { throw ActionInstanceError.empty }
        let item = ActionInstance(clipID: clipID, name: try Self.instanceName(name),
                                  start: start, duration: duration, weight: weight, repeats: repeats)
        var draft = self
        draft.actionInstances = actionInstanceList + [item]
        try draft.validateActionInstances()
        self = draft
        return item.id
    }

    mutating func updateActionInstance(id: UUID, name: String, start: Double, duration: Double,
                                       weight: Double, repeats: Int) throws {
        guard let i = actionInstanceList.firstIndex(where: { $0.id == id }) else { throw ActionInstanceError.missing }
        var draft = self
        draft.actionInstances?[i] = ActionInstance(id: id, clipID: actionInstanceList[i].clipID,
             name: try Self.instanceName(name), start: start, duration: duration, weight: weight, repeats: repeats,
             muted: actionInstanceList[i].muted, timing: actionInstanceList[i].timing, cycle: actionInstanceList[i].cycle)
        try draft.validateActionInstances()
        self = draft
    }

    mutating func setActionInstanceMuted(id: UUID, muted: Bool) throws {
        guard let i = actionInstanceList.firstIndex(where: { $0.id == id }) else { throw ActionInstanceError.missing }
        actionInstances?[i].muted = muted
    }

    mutating func removeActionInstance(id: UUID) throws {
        guard let i = actionInstanceList.firstIndex(where: { $0.id == id }) else { throw ActionInstanceError.missing }
        actionInstances?.remove(at: i)
        if actionInstances?.isEmpty == true { actionInstances = nil }
    }

    /// Sample only channels owned by active clips. With no placements this returns
    /// the original copy-on-write value, with no synthetic keys or altered poses.
    func evaluatingActions(at time: Double) -> Project {
        guard time.isFinite, !actionInstanceList.isEmpty ||
              linkedSceneList.contains(where: { $0.actionPlayback != nil }) else { return self }
        var output = self
        var boneSlots: [UUID: Int] = [:], layerSlots: [UUID: Int] = [:]
        func mix(_ clips: [ActionClip], _ placements: [ActionInstance]) {
            guard !placements.isEmpty else { return }
            for item in placements where !item.muted && item.weight > 0 && time.nextUp >= item.start && time <= item.end.nextUp {
                guard let clip = clips.first(where: { $0.id == item.clipID }),
                      let t = item.localTime(at: time, length: clip.duration) else { continue }
                let w = item.weight
                if !clip.bones.isEmpty && boneSlots.isEmpty {
                    for (i, b) in bones.enumerated() { boneSlots[b.id] = i }
                }
                if !clip.layers.isEmpty && layerSlots.isEmpty {
                    for (i, l) in layers.enumerated() { layerSlots[l.id] = i }
                }
                for (id, source) in clip.bones where !source.isEmpty {
                    guard let i = boneSlots[id] else { continue }
                    var a = output.bones[i].anim
                    a.rotation.mixAction(source.rotation, at: t, over: time, weight: w)
                    a.x.mixAction(source.x, at: t, over: time, weight: w)
                    a.y.mixAction(source.y, at: t, over: time, weight: w)
                    a.scaleX.mixAction(source.scaleX, at: t, over: time, weight: w)
                    a.scaleY.mixAction(source.scaleY, at: t, over: time, weight: w)
                    output.bones[i].anim = a
                }
                for (id, source) in clip.layers where !source.isEmpty {
                    guard let i = layerSlots[id] else { continue }
                    var a = output.layers[i].anim
                    a.x.mixAction(source.x, at: t, over: time, weight: w)
                    a.y.mixAction(source.y, at: t, over: time, weight: w)
                    a.rotation.mixAction(source.rotation, at: t, over: time, weight: w)
                    a.scaleX.mixAction(source.scaleX, at: t, over: time, weight: w)
                    a.scaleY.mixAction(source.scaleY, at: t, over: time, weight: w)
                    a.opacity.mixAction(source.opacity, at: t, over: time, weight: w)
                    a.switchIndex.mixAction(source.switchIndex, at: t, over: time, weight: w, discrete: true)
                    output.layers[i].anim = a
                }
            }
        }
        for link in linkedSceneList {
            if let snapshot = link.actionPlayback { mix(snapshot.clips, snapshot.instances) }
        }
        mix(actionList, actionInstanceList)
        return output
    }
}

// MARK: - Signed Smart Bone dials
//
// Separate optional tracks, not a change to the v1 one-sided SmartBone's
// interpolation or keyed-channel precedence. Stops are sparse and live on
// their destination: editing a layer or removing it cannot orphan a target.

enum SmartDialError: LocalizedError {
    case angle, driver, channel, point, topology, time, ownership, limit, missing, capture, invalidKey, paintAddress, dependencyCycle, gateDriver, fullTurn
    var errorDescription: String? {
        switch self {
        case .angle: return "修形角须在 −180°…−0.01° 或 0.01°…180°。零度是自动保留的原姿。"
        case .driver: return "请选择有效的驱动骨。骨骼不能驱动自身。"
        case .fullTurn: return "整圈仅支持图层 X、Y、旋转。请录制增量相同的 −180° 与 +180°，至少一档非零，只用普通线性或缓动；修改接缝前先关闭整圈。"
        case .gateDriver: return "同一层的显隐开关只能由一根骨控制。请先删除已有显隐档位，或沿用原驱动骨。"
        case .dependencyCycle: return "智能骨骼旋转驱动形成循环。请先解除反馈路径，再建立控制关系。"
        case .paintAddress: return "请检查原稿形状和色标编号（从 0 开始）。色标只支持渐变填色的红、绿、蓝和透明增益。改变绑定的画稿结构前请先删除对应拨杆。"
        case .channel: return "不支持的目标通道、偏移越界，或该切图由画格／媒体管理。"
        case .point: return "请给出不重复的有效节点或控制柄编号和对应的局部偏移（每轴 ±16384）。"
        case .topology: return "修形需要节点与控制柄顺序一致的矢量图层。请先复制原稿，再移动节点。"
        case .time: return "时间必须落在片长内。"
        case .ownership: return "请在源工程编辑关联的驱动骨与图层。生成的缝补或网格子层不能单独改写。"
        case .limit: return "每条转盘最多 32 个角度；单层最多 16 个点级驱动、4096 个节点与控制柄或 100 万个修形坐标。"
        case .missing: return "这个角度或驱动尚未录制。"
        case .capture: return "目标和基准稿没有位置差异。先移动节点或控制柄，再录制。"
        case .invalidKey: return "当前骨骼角度受 IK、约束、跟随或其他动作控制，不能精确写入。请选择独立控制骨。"
        }
    }
}

protocol DialStop {
    var angle: Double { get }
    var easing: Easing { get }
    func dialPhase(_ fraction: Double) -> Double
    func atDialThreshold(_ sampled:Double) -> Bool
}

extension DialStop {
    func atDialThreshold(_ sampled:Double) -> Bool { abs(angle) <= abs(sampled) }
    func dialPhase(_ fraction: Double) -> Double { easing.apply(fraction) }
}

struct SmartShapeStop: Codable, Hashable, DialStop {
    var angle: Double
    var indices: [Int]
    var deltas: [Vec2]
    var strength: Double
    var easing: Easing
}

struct SmartShapeTrack: Codable, Hashable {
    var driver: UUID
    var topology: [String]
    var stops: [SmartShapeStop]
}

enum SmartProperty: String, Codable, Hashable, CaseIterable {
    case layerX, layerY, layerRotation, layerScaleX, layerScaleY, layerOpacity, layerSwitch
    /// Independent display gate. 0 hides; 1 releases to the authored eye and
    /// all other gates. This is deliberately not a second opacity channel.
    case layerVisibility
    case boneX, boneY, boneRotation, boneScaleX, boneScaleY
    case cameraX, cameraY, cameraZoom
    case cameraYaw, cameraPitch, cameraRoll, cameraOrbitYaw, cameraOrbitPitch, cameraDolly, cameraFOV
    case cameraFocus, cameraBlur, cameraPerspective, cameraIris, cameraFocalMM, cameraSensorMM
    case fillR, fillG, fillB, fillGain, strokeR, strokeG, strokeB, strokeGain, strokeWidth
    case rampX, rampY, rampRotation, rampScale
    case effectBlur, effectGlowRadius, effectOutlineWidth, effectShadowBlur, effectShadowX, effectShadowY

    var supportsFullTurn: Bool { self == .layerX || self == .layerY || self == .layerRotation }

    var effectTitle: String? {
        switch self {
        case .effectBlur: return "效果模糊"
        case .effectGlowRadius: return "发光半径"
        case .effectOutlineWidth: return "描边宽度"
        case .effectShadowBlur: return "阴影模糊"
        case .effectShadowX: return "阴影横移"
        case .effectShadowY: return "阴影纵移"
        default: return nil
        }
    }
    var isEffect: Bool { effectTitle != nil }

    /// Independent raster/point-art layers only: do not silently change
    /// painted mesh indexing or use an unsupported effect as a joint patch.
    func acceptsEffectLayer(_ layer: Layer) -> Bool {
        [.vector,.image,.text].contains(layer.kind) && layer.boundBoneIDs.isEmpty &&
            layer.jointPatch == nil && !layer.samplesTextureMesh
    }

    var paintTitle: String? {
        switch self {
        case .fillR: return "填色红"
        case .fillG: return "填色绿"
        case .fillB: return "填色蓝"
        case .fillGain: return "填色透明增益"
        case .strokeR: return "线色红"
        case .strokeG: return "线色绿"
        case .strokeB: return "线色蓝"
        case .strokeGain: return "线色透明增益"
        case .strokeWidth: return "线宽"
        case .rampX: return "渐变横移"
        case .rampY: return "渐变纵移"
        case .rampRotation: return "渐变旋转"
        case .rampScale: return "渐变缩放"
        default: return nil
        }
    }
    var isPaint: Bool { paintTitle != nil }
    var supportsColorStop: Bool { self == .fillR || self == .fillG || self == .fillB || self == .fillGain }

    /// Removed paint may be reinstalled later. Its tracks remain addressable
    /// for deletion, but a new recording requires a real authored destination.
    func canRecord(on layer: Layer, scope: SmartPaintScope? = nil) -> Bool {
        if isEffect {
            guard scope == nil, acceptsEffectLayer(layer) else { return false }
            let e = layer.effects ?? LayerEffects()
            switch self {
            case .effectGlowRadius: return e.glow || e.keys?.contains(where: { $0.slot == .glow && $0.enabled }) == true
            case .effectOutlineWidth: return e.outline || e.keys?.contains(where: { $0.slot == .outline && $0.enabled }) == true
            case .effectShadowBlur, .effectShadowX, .effectShadowY:
                return e.shadow || e.keys?.contains(where: { $0.slot == .shadow && $0.enabled }) == true
            default: return true
            }
        }
        guard isPaint else { return scope == nil && accepts(0,layer:layer) }
        guard layer.kind == .vector, let art = layer.art, layer.jointPatch == nil else { return false }
        func eligible(_ s: VectorShape) -> Bool {
            if rawValue.hasPrefix("ramp") { return s.gradient != nil }
            if rawValue.hasPrefix("stroke") { return s.ink != nil || (s.strokeHex != nil && s.strokeWidth > 0) }
            return s.gradient != nil || HexColor.parse(s.fillHex).a > 0
        }
        guard let scope else { return art.shapes.contains(where:eligible) }
        guard scope.valid(for:self), art.shapes.indices.contains(scope.shape) else { return false }
        let s = art.shapes[scope.shape]
        guard !s.commands.isEmpty, eligible(s) else { return false }
        // Non-clip CSG operands contribute only geometry; there is no
        // independently visible source pigment on such a slot.
        if rawValue.hasPrefix("stroke") {
            guard s.liquidMode == .normal else { return false }
        } else if s.liquidHollow == true || (s.liquidMode != .normal && s.liquidMode != .clip) { return false }
        if let stop = scope.stop { return stop < s.dialStopCount }
        return true
    }

    var isCamera: Bool { rawValue.hasPrefix("camera") }
    var isBone: Bool { rawValue.hasPrefix("bone") }

    func accepts(_ delta: Double, layer: Layer?) -> Bool {
        guard delta.isFinite else { return false }
        switch self {
        case .effectBlur, .effectGlowRadius, .effectShadowBlur:
            return abs(delta) <= 64 && (layer.map(acceptsEffectLayer) ?? true)
        case .effectOutlineWidth:
            return abs(delta) <= 32 && (layer.map(acceptsEffectLayer) ?? true)
        case .effectShadowX, .effectShadowY:
            return abs(delta) <= 128 && (layer.map(acceptsEffectLayer) ?? true)
        case .layerOpacity, .fillGain, .strokeGain: return abs(delta) <= 1
        case .layerVisibility:
            guard delta == 0 || delta == 1 else { return false }
            guard let layer else { return true } // wire validation; owner checked at application
            return [.vector,.image,.text].contains(layer.kind) && layer.jointPatch == nil &&
                layer.sourceSample == nil && layer.mediaSamples == nil && layer.meshStage == nil &&
                !layer.tags.contains("animuse:mesh-frame")
        case .fillR, .fillG, .fillB, .strokeR, .strokeG, .strokeB: return abs(delta) <= 255
        case .strokeWidth: return abs(delta) <= 512
        case .rampX, .rampY: return abs(delta) <= 4
        case .rampRotation: return abs(delta) <= 3600
        case .rampScale: return (-0.99...9).contains(delta)
        case .layerSwitch:
            guard let l = layer, l.kind == .switchLayer, l.meshStage == nil, l.mediaSamples == nil,
                  !l.tags.contains(Layer.celExposureTag) else { return false }
            return delta.rounded() == delta && abs(delta) < Double(l.childIDs.count)
        case .boneScaleX, .boneScaleY, .layerScaleX, .layerScaleY, .cameraZoom:
            return (-0.99...9).contains(delta)
        case .layerRotation, .boneRotation: return abs(delta) <= 3600
        case .layerX, .layerY, .boneX, .boneY, .cameraX, .cameraY: return abs(delta) <= 16_384
        default: return optic.map { abs(delta) <= $0.span } ?? false
        }
    }
}

/// Addresses are zero-based source slots, never displayed path indices. An
/// ink ribbon can occupy many displayed slots and order keys can permute them.
struct SmartPaintScope: Codable, Hashable {
    var shape: Int
    var stop: Int? = nil

    func valid(for key: SmartProperty) -> Bool {
        guard key.isPaint, (0...16383).contains(shape) else { return false }
        if let stop { return key.supportsColorStop && (0...31).contains(stop) }
        return true
    }

    var label: String { "形状\(shape)" + (stop.map { " 色标\($0)" } ?? "") }
}

extension VectorShape {
    /// The original two-colour gradient is presented as a pair of stops.
    var dialStopCount: Int { gradient.map { max(2, $0.stops?.count ?? 0) } ?? 0 }
}

extension Layer {
    var hasSmartPaint: Bool { smartChannels?.contains(where:{ $0.property.isPaint }) == true }
    var hasSmartEffects: Bool { smartChannels?.contains(where:{ $0.property.isEffect }) == true }
    var hasDynamicEffects: Bool { effects?.animated == true || hasSmartEffects }
    var hasVisualEffects: Bool { effectSettings.isActive || hasSmartEffects }

    /// Never inherit a removed slot's controller on its former neighbour.
    /// A caller that would have to destroy a target must ask for removal first.
    mutating func remapPaintScopes(_ transform: (Int) -> Int?) throws {
        guard var tracks = smartChannels, tracks.contains(where:{ $0.scope != nil }) else { return }
        for i in tracks.indices {
            guard let scope = tracks[i].scope else { continue }
            guard let index = transform(scope.shape), (0...16383).contains(index) else { throw SmartDialError.paintAddress }
            tracks[i].scope?.shape = index
        }
        smartChannels = tracks
    }
}

/// Grade only evaluated copies. Sum all three scopes before a single clamp:
/// clipping a layer-wide grade before applying the local grade is not additive.
struct SmartPaint {
    private typealias Deltas = [SmartProperty:Double]
    private var global: Deltas = [:]
    private var local: [SmartPaintScope:Deltas] = [:]
    private var hasWidth = false
    private var globalGrade = false
    private var localGrades = Set<Int>()

    init(_ layer: Layer, _ rotations:[UUID:Double]) {
        guard let tracks = layer.smartChannels else { return }
        for track in tracks where track.property.isPaint {
            guard let angle = rotations[track.driver] else { continue }
            var amount = 0.0
            track.stops.sampleDial(at:angle) { amount += $0.delta * $1 }
            guard amount != 0 else { continue }
            if track.property == .strokeWidth { hasWidth = true }
            else if let target = track.scope { localGrades.insert(target.shape) }
            else { globalGrade = true }
            if let scope = track.scope { local[scope,default:[:]][track.property,default:0] += amount }
            else { global[track.property,default:0] += amount }
        }
    }

    /// Expand pressure before ribbons or CSG; a zero-pressure taper stays zero.
    func widths(_ input:VectorArt) -> VectorArt {
        guard hasWidth else { return input }
        var shapes = input.shapes
        for i in shapes.indices {
            let delta = (global[.strokeWidth] ?? 0) + (local[.init(shape:i)]?[.strokeWidth] ?? 0)
            guard delta != 0 else { continue }
            func width(_ w:Double) -> Double { w > 0 ? min(512,max(0.01,w+delta)) : 0 }
            var s = shapes[i]
            if var ink = s.ink {
                for j in ink.stops.indices {
                    ink.stops[j].width = width(ink.stops[j].width)
                    ink.stops[j].segmentWidths = ink.stops[j].segmentWidths?.map(width)
                }
                s.ink = ink
                s.strokeWidth = width(s.strokeWidth > 0 ? s.strokeWidth : 2)
            } else if s.strokeHex != nil { s.strokeWidth = width(s.strokeWidth) }
            shapes[i] = s
        }
        return VectorArt(shapes:shapes)
    }

    /// Resolve a legacy angle to the same half-diagonal used by gradientDef.
    /// Never persist the derived coordinates in the user's editable style.
    static func ramp(_ g:Gradient, on s:VectorShape) -> Gradient {
        if let stops = g.stops, stops.count >= 2 {
            let a = g.start ?? (g.isRadial ? Vec2(0.5,0.5) : .zero)
            return Gradient(stops:stops,start:a,end:g.isRadial ? g.radialFocus : g.end ?? Vec2(1,0),
                            radial:g.isRadial,radius:g.isRadial ? (g.radius ?? 0.5) : nil)
        }
        let bounds = VectorArt.computeBounds([s])
        let w = max(1e-6,bounds.width), h = max(1e-6,bounds.height)
        let angle = g.angleDeg * Angle.deg2rad, length = hypot(w,h)/2
        let half = Vec2(cos(angle)*length/w,sin(angle)*length/h)
        let center = Vec2(0.5,0.5)
        return Gradient(stops:[.init(offset:0,hex:g.fromHex),.init(offset:1,hex:g.toHex)],
                        start:center-half,end:center+half)
    }

    /// Grade after interpolation and pressure tessellation. Equalising two pen
    /// colours by saturation must not change the number/identity of HTML slots.
    func grade(_ input:VectorArt,pens:Set<Int>,sources:[Int]? = nil) -> VectorArt {
        guard globalGrade || !localGrades.isEmpty else { return input }
        var result = input
        for i in input.shapes.indices {
            let index = sources?[i] ?? i
            guard globalGrade || localGrades.contains(index) else { continue }
            let shape = local[.init(shape:index)]
            var s = input.shapes[i]
            func d(_ key:SmartProperty) -> Double { (global[key] ?? 0) + (shape?[key] ?? 0) }
            func pigment(_ hex:String,_ pen:Bool,at stop:Int? = nil) -> String {
                let one = stop.flatMap { local[.init(shape:index,stop:$0)] }
                func sum(_ key:SmartProperty) -> Double { d(key) + (one?[key] ?? 0) }
                let r = sum(pen ? .strokeR : .fillR), g = sum(pen ? .strokeG : .fillG)
                let b = sum(pen ? .strokeB : .fillB), gain = sum(pen ? .strokeGain : .fillGain)
                if r == 0 && g == 0 && b == 0 && gain == 0 { return hex }
                let base = HexColor.parse(hex)
                return HexColor.format(r:base.r+r/255,g:base.g+g/255,b:base.b+b/255,a:base.a*(1+gain))
            }
            if let g = s.gradient {
                let ramp = Self.ramp(g,on:s)
                if let stops = ramp.stops, let a = ramp.start, let b = ramp.end {
                    let axis = d(.rampRotation) * Angle.deg2rad, offset = Vec2(d(.rampX),d(.rampY))
                    let scale = min(10,max(0.01,1+d(.rampScale)))
                    let pivot = ramp.isRadial ? a : (a+b)*0.5
                    func move(_ p:Vec2) -> Vec2 { pivot + offset + (p-pivot).rotated(by:axis)*scale }
                    let tinted = stops.enumerated().map { j, item in
                        GradientStop(offset:item.offset,hex:pigment(item.hex,false,at:j))
                    }
                    let radius = ramp.radius.map { max(0.001,$0*scale) }
                    s.gradient = Gradient(stops:tinted,start:move(a),end:move(b),radial:ramp.isRadial,radius:radius)
                }
            } else { s.fillHex = pigment(s.fillHex,pens.contains(i)) }
            if let color = s.strokeHex { s.strokeHex = pigment(color,true) }
            result.shapes[i] = s
        }
        return result
    }
}

struct SmartChannelStop: Codable, Hashable, DialStop {
    var angle: Double
    var delta: Double
    var easing: Easing
    /// Source actions ease OUT of a key; dials ease INTO an angle, including
    /// on the negative branch. No source UUID, timeline or clip dependency.
    struct Segment: Codable, Hashable {
        let hold: Bool
        let cp1: Vec2?
        let cp2: Vec2?
        let window: Vec2?
    }
    var incoming: Segment?

    func atDialThreshold(_ sampled:Double) -> Bool {
        // A backward driver and a forward source may compute the same cut
        // a few ulps apart. Never promote a real preceding frame.
        guard incoming?.hold == true else { return abs(angle) <= abs(sampled) }
        return abs(angle) - abs(sampled) <= max(abs(angle).ulp * 8, 1e-12)
    }

    func dialPhase(_ fraction: Double) -> Double {
        guard let curve = incoming else { return easing.apply(fraction) }
        if curve.hold { return 0 } // sampleDial already selected the preceding hold.
        func phase(_ u: Double) -> Double {
            if easing == .bezier, let a = curve.cp1, let b = curve.cp2 {
                return CubicBezier(cp1:a, cp2:b).value(x:u)
            }
            return easing.apply(u)
        }
        guard let w = curve.window else { return phase(fraction) }
        if fraction <= 0 { return 0 }
        if fraction >= 1 { return 1 }
        let lo = phase(w.x), span = phase(w.y) - lo
        guard abs(span) > 1e-9 else { return phase(fraction) }
        return (phase(w.x + fraction * (w.y - w.x)) - lo) / span
    }

    /// Native Bool stop, never a fade or a fractional switch index. Reuse
    /// sampleDial's signed, ulp-stable held cuts for both playback and reads.
    static func displayGate(angle: Double, shown: Bool) -> Self {
        Self(angle:angle,delta:shown ? 1 : 0,easing:.linear,
             incoming:.init(hold:true,cp1:nil,cp2:nil,window:nil))
    }

    func validSegment(for property: SmartProperty) -> Bool {
        if property == .layerVisibility {
            return easing == .linear && incoming?.hold == true &&
                incoming?.cp1 == nil && incoming?.cp2 == nil && incoming?.window == nil
        }
        guard let s = incoming else { return true }
        if s.hold { return property == .layerSwitch && s.cp1 == nil && s.cp2 == nil && s.window == nil }
        if s.cp1 != nil || s.cp2 != nil {
            guard easing == .bezier, let a = s.cp1, let b = s.cp2,
                  (0...1).contains(a.x), (0...1).contains(b.x), abs(a.y) <= 16, abs(b.y) <= 16 else { return false }
        }
        if let w = s.window {
            guard w.x >= 0, w.x < w.y, w.y <= 1 else { return false }
        }
        return property != .layerSwitch
    }
}

struct SmartChannelTrack: Codable, Hashable {
    var driver: UUID
    var property: SmartProperty
    var stops: [SmartChannelStop]
    var scope: SmartPaintScope? = nil
    /// Opt-in per target, never inferred from a driver's mainline keys.
    var fullTurn = false

    /// The two half-turns can have different silhouettes. They must meet at
    /// the same displacement, not necessarily with the same angular velocity.
    /// Only curves with continuous, exact endpoints are admitted here.
    var canLoop: Bool {
        guard property.supportsFullTurn, scope == nil,
              let start = stops.first, let end = stops.last, start.angle == -180, end.angle == 180,
              start.delta == end.delta, stops.contains(where: { $0.delta != 0 }) else { return false }
        return stops.allSatisfy {
            $0.incoming == nil && [.linear, .easeIn, .easeOut, .easeInOut].contains($0.easing)
        }
    }

    func canLoop(on layer: Layer?) -> Bool {
        guard let layer else { return false }
        return canLoop && [.vector, .image, .text].contains(layer.kind) && layer.jointPatch == nil &&
            layer.sourceSample == nil && layer.mediaSamples == nil && layer.meshStage == nil &&
            !layer.tags.contains("animuse:mesh-frame")
    }

    /// Never reduce the authored key or the driver itself. A legacy channel
    /// on the very same bone must still hold beyond its signed last stop.
    func sampleAngle(_ degrees: Double) -> Double {
        guard fullTurn, degrees.isFinite else { return degrees }
        let phase = degrees.truncatingRemainder(dividingBy: 360)
        if phase == 0 { return 0 }
        if phase > 180 { return phase - 360 }
        if phase <= -180 { return phase + 360 }
        return phase
    }

    private struct Key: Hashable {
        let driver: UUID
        let property: SmartProperty
        let scope: SmartPaintScope?
    }

    static func validate(_ tracks: [Self]?, bones: Set<UUID>, layer: Layer? = nil, bone: UUID? = nil) throws {
        guard let tracks else { return }
        guard (1...128).contains(tracks.count) else { throw SmartDialError.limit }
        var used = Set<Key>()
        // Additive channels can have several drivers. A gate has exactly
        // one owner, so two drivers can never add into an accidental "show".
        guard tracks.filter({ $0.property == .layerVisibility }).count <= 1 else { throw SmartDialError.gateDriver }
        for track in tracks {
            guard bones.contains(track.driver), track.driver != bone,
                  used.insert(Key(driver:track.driver, property:track.property, scope:track.scope)).inserted else { throw SmartDialError.driver }
            guard track.property.isBone == (bone != nil),
                  track.property.isCamera == (layer == nil && bone == nil) else { throw SmartDialError.channel }
            if let scope = track.scope {
                guard scope.valid(for:track.property), let art = layer?.art, art.shapes.indices.contains(scope.shape)
                else { throw SmartDialError.paintAddress }
                if let stop = scope.stop, art.shapes[scope.shape].gradient != nil,
                   stop >= art.shapes[scope.shape].dialStopCount { throw SmartDialError.paintAddress }
            }
            if track.property.isPaint {
                guard let layer, layer.kind == .vector, layer.art != nil, layer.jointPatch == nil
                else { throw SmartDialError.channel }
            }
            if track.property.isEffect {
                guard let layer, track.scope == nil, track.property.acceptsEffectLayer(layer) else { throw SmartDialError.channel }
            }
            try track.stops.validateDial()
            if track.fullTurn && !track.canLoop(on:layer) { throw SmartDialError.fullTurn }
            guard track.stops.allSatisfy({ track.property.accepts($0.delta, layer: layer) && $0.validSegment(for: track.property) }) else { throw SmartDialError.channel }
        }
    }

    static func remap(_ tracks: [Self]?, _ map: (UUID) -> UUID?) -> [Self]? {
        guard let tracks else { return nil }
        let next = tracks.compactMap { track -> Self? in
            guard let id = map(track.driver) else { return nil }
            var copy = track; copy.driver = id
            return copy
        }
        return next.isEmpty ? nil : next
    }

    /// A magnification offset should not accidentally invert a mirrored rig.
    static func scale(_ base: Double, _ delta: Double) -> Double {
        guard delta != 0 else { return base }
        let magnitude = min(100, max(0.01, abs(base) + delta))
        return base < 0 ? -magnitude : magnitude
    }

    /// Graph edges are rotation dependencies only. Translation, paint and
    /// camera consumers do not feed rotation back into a control bone.
    private static func rotationEdges(_ bones:[Bone], active:Set<UUID>) -> [UUID:Set<UUID>] {
        var edges = [UUID:Set<UUID>]()
        for bone in bones where active.contains(bone.id) {
            for track in bone.smartChannels ?? [] where track.property == .boneRotation && active.contains(track.driver) {
                edges[track.driver,default:[]].insert(bone.id)
            }
        }
        return edges
    }

    /// Refuse a newly authored feedback edge; existing legacy feedback files
    /// can still be opened and repaired by removing a track.
    static func closesRotationCycle(_ bones:[Bone],driver:UUID,target:UUID) -> Bool {
        if driver == target { return true }
        let edges = rotationEdges(bones,active:Set(bones.map(\.id)))
        var visited = Set<UUID>(), pending = [target]
        while let node = pending.popLast() {
            if node == driver { return true }
            guard visited.insert(node).inserted else { continue }
            pending.append(contentsOf:edges[node] ?? [])
        }
        return false
    }

    /// Sample an acyclic chain in topological order. Each target adds its
    /// drivers to its authored angle, then applies its own angle limit before
    /// downstream sampling. No recursive Pose, iteration or feedback.
    /// Legacy cycles and their unresolved dependents retain one-snapshot
    /// semantics, irrespective of stored bone order.
    static func rotationInputs(_ bones:[Bone],raw:[UUID:Double])
        -> (angles:[UUID:Double],deltas:[UUID:Double],unresolved:Set<UUID>) {
        let active = Set(raw.keys)
        var byID = [UUID:Bone](), initial = raw
        for b in bones where active.contains(b.id) {
            byID[b.id] = b
            if let value = raw[b.id] { initial[b.id] = b.constraints?.clamp(value) ?? value }
        }
        let edges = rotationEdges(bones,active:active)
        var indegree = [UUID:Int]()
        for id in active { indegree[id] = 0 }
        for destinations in edges.values {
            for id in destinations { indegree[id,default:0] += 1 }
        }
        var queue = bones.filter { indegree[$0.id] == 0 }.map(\.id)
        var angles = initial, deltas = [UUID:Double](), visited = Set<UUID>()
        func delta(_ id:UUID,_ inputs:[UUID:Double]) -> Double {
            let tracks = byID[id]?.smartChannels?.filter { $0.property == .boneRotation }
            return sample(tracks,rotations:inputs)[.boneRotation] ?? 0
        }
        var cursor = 0
        while cursor < queue.count {
            let id = queue[cursor]; cursor += 1
            guard visited.insert(id).inserted, let base = raw[id], let b = byID[id] else { continue }
            let d = delta(id,angles)
            deltas[id] = d
            angles[id] = b.constraints?.clamp(base+d) ?? (base+d)
            for destination in edges[id] ?? [] {
                indegree[destination,default:0] -= 1
                if indegree[destination] == 0 { queue.append(destination) }
            }
        }
        let unresolved = active.subtracting(visited)
        for id in unresolved {
            guard let base = raw[id], let b = byID[id] else { continue }
            let d = delta(id,initial)
            deltas[id] = d
            angles[id] = b.constraints?.clamp(base+d) ?? (base+d)
        }
        return (angles,deltas,unresolved)
    }

    static func sample(_ tracks: [Self]?, rotations: [UUID: Double]) -> [SmartProperty: Double] {
        guard let tracks else { return [:] }
        var result: [SmartProperty: Double] = [:]
        for track in tracks where track.scope == nil {
            guard let angle = rotations[track.driver] else { continue }
            track.stops.sampleDial(at: track.sampleAngle(angle)) { stop, weight in
                if track.property == .layerVisibility {
                    // The absence of a hit is distinct from a held 0 (hide).
                    result[.layerVisibility] = stop.delta
                } else {
                    result[track.property, default: 0] += stop.delta * weight
                }
            }
        }
        return result
    }
}

// An older reader ignores unknown optional keys. Omit its required 'property'
// on scoped entries so that it refuses the file instead of recolouring an
// entire layer. Existing whole-target entries retain the old wire format.
extension SmartChannelTrack {
    private enum Fields: String, CodingKey { case driver, property, stops, scopedProperty, scope, fullTurnProperty }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy:Fields.self)
        driver = try c.decode(UUID.self,forKey:.driver)
        stops = try c.decode([SmartChannelStop].self,forKey:.stops)
        if c.contains(.fullTurnProperty) {
            // Like scoped paint, this deliberately fails on older readers.
            // A lost mode flag would change every frame past 180 degrees.
            guard !c.contains(.property), !c.contains(.scopedProperty), !c.contains(.scope)
            else { throw SmartDialError.fullTurn }
            property = try c.decode(SmartProperty.self,forKey:.fullTurnProperty)
            fullTurn = true
            try stops.validateDial()
            guard canLoop, stops.allSatisfy({ property.accepts($0.delta,layer:nil) })
            else { throw SmartDialError.fullTurn }
        } else if c.contains(.scope) || c.contains(.scopedProperty) {
            guard !c.contains(.property) else { throw SmartDialError.paintAddress }
            property = try c.decode(SmartProperty.self,forKey:.scopedProperty)
            scope = try c.decode(SmartPaintScope.self,forKey:.scope)
            guard scope?.valid(for:property) == true else { throw SmartDialError.paintAddress }
        } else {
            property = try c.decode(SmartProperty.self,forKey:.property)
        }
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy:Fields.self)
        try c.encode(driver,forKey:.driver)
        try c.encode(stops,forKey:.stops)
        if fullTurn {
            try stops.validateDial()
            guard canLoop, stops.allSatisfy({ property.accepts($0.delta,layer:nil) })
            else { throw SmartDialError.fullTurn }
            try c.encode(property,forKey:.fullTurnProperty)
        } else if let scope {
            try c.encode(property,forKey:.scopedProperty)
            try c.encode(scope,forKey:.scope)
        } else {
            try c.encode(property,forKey:.property)
        }
    }
}

extension Array where Element: DialStop {
    func validateDial() throws {
        guard (1...32).contains(count) else { throw SmartDialError.limit }
        var previous = -Double.infinity
        for stop in self {
            guard (0.01...180).contains(abs(stop.angle)), stop.angle - previous > 1e-7 else { throw SmartDialError.angle }
            previous = stop.angle
        }
    }

    /// The negative and positive branches share only a zero displacement at
    /// neutral. Each stop eases *into* itself when travelling away from zero.
    /// Endpoints hold, and an absent index means zero on that endpoint only.
    func sampleDial(at angle: Double, _ visit: (Element, Double) -> Void) {
        guard angle.isFinite, angle != 0 else { return }
        var near: Element?, far: Element?
        for item in self where (item.angle < 0) == (angle < 0) {
            if item.atDialThreshold(angle) {
                if near == nil || abs(item.angle) > abs(near!.angle) { near = item }
            } else if far == nil || abs(item.angle) < abs(far!.angle) { far = item }
        }
        guard let far else { if let near { visit(near, 1) }; return }
        let start = abs(near?.angle ?? 0)
        guard abs(far.angle) > start else { return }
        let u = far.dialPhase((abs(angle) - start) / (abs(far.angle) - start))
        if let near, u != 1 { visit(near, 1 - u) }
        if u != 0 { visit(far, u) }
    }
}

extension Layer {
    var hasSmartShapes: Bool { smartShapes?.isEmpty == false }

    func validateSmartShapes(bones: Set<UUID>) throws {
        guard let tracks = smartShapes else { return }
        guard kind == .vector, jointPatch == nil, let art, !art.isEmpty else { throw SmartDialError.topology }
        guard (1...16).contains(tracks.count), art.shapes.count <= 4096,
              art.shapes.reduce(0, { $0 + $1.commands.count }) <= 8192 else { throw SmartDialError.limit }
        let points = PointEditing.points(in: art)
        guard (1...4096).contains(points.count), points.allSatisfy({ VectorPointAnimation.valid($0.position) })
        else { throw SmartDialError.limit }
        let topology = art.pointTopology
        var seen = Set<UUID>(), total = 0
        for track in tracks {
            guard seen.insert(track.driver).inserted, bones.contains(track.driver) else { throw SmartDialError.driver }
            guard track.topology == topology else { throw SmartDialError.topology }
            try track.stops.validateDial()
            for stop in track.stops {
                total += stop.indices.count
                guard total <= 1_000_000 else { throw SmartDialError.limit }
                guard !stop.indices.isEmpty, stop.indices.count <= points.count,
                      stop.deltas.count == stop.indices.count, Set(stop.indices).count == stop.indices.count,
                      stop.indices.allSatisfy(points.indices.contains),
                      stop.deltas.allSatisfy({ abs($0.x) <= 16_384 && abs($0.y) <= 16_384 }),
                      (0...2).contains(stop.strength) else { throw SmartDialError.point }
            }
        }
    }

    /// Returns offsets in *unskinned animated local* space. This is also the
    /// exact amount that needs subtracting when inverting a touch drag.
    func smartOffsets(in source: VectorArt, rotations: [UUID: Double]) -> [PointRef: Vec2] {
        guard let tracks = smartShapes else { return [:] }
        let points = PointEditing.points(in: source), topology = source.pointTopology
        var delta: [PointRef: Vec2] = [:]
        for track in tracks where track.topology == topology {
            guard let angle = rotations[track.driver] else { continue }
            track.stops.sampleDial(at: angle) { stop, weight in
                for (i, d) in zip(stop.indices, stop.deltas) where points.indices.contains(i) {
                    delta[points[i].ref, default: .zero] += d * (weight * stop.strength)
                }
            }
        }
        return delta
    }
}

// MARK: - Action source ownership

extension TrackModifier {
    var safeForAction: Bool {
        switch self {
        case .oscillate, .smooth: return true
        case let .bounce(decay): return (0...1).contains(decay)
        case let .noise(amplitude, _): return (0...10_000_000).contains(amplitude)
        }
    }
}

extension Project {
    /// Make exactly this placement independent. Preserve its time warp, cycle,
    /// stack order and blend but renew the source and every source key identity.
    mutating func isolateActionInstance(id: UUID, name raw: String) throws {
        let name = try Self.instanceName(raw)
        guard actionList.count < 256 else { throw ActionInstanceError.limit }
        guard !actionList.contains(where: { $0.name.caseInsensitiveCompare(name) == .orderedSame })
        else { throw ActionInstanceError.duplicate }
        guard let i = actionInstanceList.firstIndex(where: { $0.id == id }),
              var clip = actionList.first(where: { $0.id == actionInstanceList[i].clipID }),
              clip.hasTargets(in: self) else { throw ActionInstanceError.missing }
        clip.id = UUID()
        clip.name = name
        func renew(_ track: inout Track) {
            for index in track.keys.indices { track.keys[index].id = UUID() }
        }
        for (id, var a) in clip.bones {
            renew(&a.rotation); renew(&a.x); renew(&a.y); renew(&a.scaleX); renew(&a.scaleY)
            clip.bones[id] = a
        }
        for (id, var a) in clip.layers {
            renew(&a.rotation); renew(&a.x); renew(&a.y); renew(&a.scaleX); renew(&a.scaleY)
            renew(&a.opacity); renew(&a.switchIndex)
            clip.layers[id] = a
        }
        var candidate = self
        candidate.actions = actionList + [clip]
        candidate.actionInstances?[i].clipID = clip.id
        try candidate.validateActionInstances()
        self = candidate
    }
}

/// A selected palette is part of the document and of undo history. Empty
/// books are encoded as nil, so untouched v1/v2 files keep their old shape.
struct SwatchBook: Hashable, Codable {
    struct Palette: Hashable, Codable {
        let name: String
        var colors: [String]
    }
    var palettes: [Palette]
    var selected: String
    var current: Palette? { palettes.first { $0.name == selected } }
    static func nameOK(_ s: String) -> Bool {
        (1...48).contains(s.count) && s.utf8.count <= 144 &&
        s == s.trimmingCharacters(in:.whitespacesAndNewlines) &&
        s.rangeOfCharacter(from:.controlCharacters.union(CharacterSet(charactersIn:"/\\;；"))) == nil
    }
    enum Problem: LocalizedError {
        case invalid, missing, exists, locked, color, same, image
        var errorDescription: String? {
            switch self {
            case .invalid: return "请用唯一名称，每张色板可存 1 到 64 个不同的 #RRGGBB 或 #RRGGBBAA 色值，每个工程最多 24 张。"
            case .missing: return "没有找到这张色板或色号。"
            case .exists: return "色板已存在。请换个名称，或明确选择替换。"
            case .locked: return "只支持可编辑的本地矢量形状。"
            case .color: return "请选择实色填充或已有的单色描边。请先处理渐变、动态墨色或共享样式链接。"
            case .same: return "没有颜色或选择发生变化。"
            case .image: return "图片不可读、尺寸过大或全透明。请选择工程中有效的图片层。"
            }
        }
    }
    static func validColors(_ colors:[String]) -> Bool {
        (1...64).contains(colors.count) && colors.allSatisfy(StyleValues.validColor) &&
        Set(colors.map { $0.uppercased() + ($0.count == 7 ? "FF" : "") }).count == colors.count
    }
    func validate() throws {
        guard (1...24).contains(palettes.count), Self.nameOK(selected),
              palettes.allSatisfy({ Self.nameOK($0.name) && Self.validColors($0.colors) }),
              Set(palettes.map(\.name)).count == palettes.count, current != nil else { throw Problem.invalid }
    }
}

/// One editable group owns a local guide and ordinary particle children. No
/// UUID points outside the group: cloning or pasting it keeps its own guide.
/// The per-art slot list is stable across random seeks, reloads and exports.
struct CurveParticles: Codable, Hashable {
    static let guideTag = "animuse:particle-guide"
    static let groupTag = "animuse:particle-bank"

    struct Recipe: Codable, Hashable {
        var total: Int
        var ordered: Bool
        var shift: Int                 // signed source-frame delay per slot
        var interval: Int              // hold N frames at the document clock
        var tangent: Bool
        var seed: Int = 7
        var velocity = Vec2.zero       // px/s, in bank coordinates
        var gravity = Vec2.zero        // px/s²
        var spin: Double = 0           // degrees/s
        var lifetime: Int = 0          // zero: no recycling

        var valid: Bool {
            (1...160).contains(total) && (1...Int(Int32.max)).contains(interval) &&
            (-432_000...432_000).contains(shift) && (0...432_000).contains(lifetime) &&
            (0...Int(Int32.max)).contains(seed) && abs(spin) <= 3600 &&
            [velocity.x,velocity.y,gravity.x,gravity.y].allSatisfy { abs($0) <= 8192 }
        }
        /// Shuffle complete or partial bags rather than choosing a fresh random
        /// source each frame. Every selected layer gets at least one copy.
        func partitions(_ sources: Int) throws -> [[Int]] {
            guard valid, (1...8).contains(sources), total >= sources else { throw Issue.recipe }
            var slots = Array(repeating:[Int](),count:sources)
            var rng = SeededRandom(seed:seed)
            for start in stride(from:0,to:total,by:sources) {
                var bag = Array(0..<sources)
                if !ordered {
                    for i in bag.indices.dropFirst().reversed() {
                        bag.swapAt(i,Int(rng.next() * Double(i + 1)))
                    }
                }
                for i in bag.indices where start+i < total { slots[bag[i]].append(start+i) }
            }
            return slots
        }
    }

    var recipe: Recipe
    var slots: [Int]

    func valid(for ps:ParticleSettings) -> Bool {
        recipe.valid && ps.scatterPoints == nil && (1...recipe.total).contains(ps.count) &&
        slots.count == ps.count && slots.allSatisfy { (0..<recipe.total).contains($0) } &&
        zip(slots,slots.dropFirst()).allSatisfy { $0 < $1 }
    }

    enum Issue: LocalizedError {
        case recipe, guide, artwork, group, budget
        var errorDescription:String? {
            switch self {
            case .recipe: return "请检查粒子总数、错帧、间隔和运动参数；粒子数不能少于素材数。"
            case .guide: return "请用单条无填充的矢量线作引导，不能是退化路径。支持曲线和路径点动画。"
            case .artwork: return "需要 1–8 个独立的普通矢量素材。支持图层变换和透明度键，不支持蒙版、骨骼、点动画或引用。"
            case .group: return "请选择含一条引导线和完整粒子素材的本地粒子组。"
            case .budget: return "素材或图层过于复杂，请先精简画稿。"
            }
        }
    }
}

public extension Gradient {
    /// A gradient from (offset, hex) stops between two points; a radius makes it radial.
    static func ramp(_ colors: [(offset: Double, hex: String)], from: Vec2 = Vec2(0.5, 0), to: Vec2 = Vec2(0.5, 1),
                     radius: Double? = nil) -> Gradient {
        Gradient(stops: colors.map { GradientStop(offset: $0.offset, hex: $0.hex) }, start: from, end: to,
                 radial: radius != nil, radius: radius)
    }
}
