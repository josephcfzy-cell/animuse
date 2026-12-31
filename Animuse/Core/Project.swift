import Foundation

// MARK: - Colors (hex "#RRGGBB" / "#RRGGBBAA")

public enum HexColor {
    public struct RGBA: Hashable {
        public var r: Double, g: Double, b: Double, a: Double
    }
    public static func parse(_ hex: String) -> RGBA {
        var s = hex.trimmingCharacters(in: .whitespaces)
        if s.hasPrefix("#") { s.removeFirst() }
        if s.count == 6 { s += "FF" }
        guard s.count == 8, let v = UInt32(s, radix: 16) else { return RGBA(r: 1, g: 1, b: 1, a: 1) }
        return RGBA(r: Double((v >> 24) & 0xFF) / 255, g: Double((v >> 16) & 0xFF) / 255,
                    b: Double((v >> 8) & 0xFF) / 255, a: Double(v & 0xFF) / 255)
    }
    public static func format(r: Double, g: Double, b: Double, a: Double = 1) -> String {
        func c(_ v: Double) -> String { String(format: "%02X", Int(max(0, min(1, v)) * 255 + 0.5)) }
        let s = "#" + c(r) + c(g) + c(b)
        return a < 0.999 ? s + c(a) : s
    }
    public static func rgb(_ r: Double, _ g: Double, _ b: Double) -> String { format(r: r, g: g, b: b) }
    public static func mix(_ a: String, _ b: String, _ t: Double) -> String {
        let x = parse(a), y = parse(b)
        return format(r: x.r + (y.r - x.r) * t, g: x.g + (y.g - x.g) * t, b: x.b + (y.b - x.b) * t, a: x.a + (y.a - x.a) * t)
    }
    public static func darker(_ hex: String, _ amount: Double) -> String {
        let x = parse(hex)
        return format(r: x.r * (1 - amount), g: x.g * (1 - amount), b: x.b * (1 - amount), a: x.a)
    }
    public static func lighter(_ hex: String, _ amount: Double) -> String {
        let x = parse(hex)
        func l(_ v: Double) -> Double { v + (1 - v) * amount }
        return format(r: l(x.r), g: l(x.g), b: l(x.b), a: x.a)
    }
}

// MARK: - Vector art

public enum PathCommand: Codable, Hashable {
    case move(Vec2)
    case line(Vec2)
    case quad(control: Vec2, to: Vec2)
    case cubic(c1: Vec2, c2: Vec2, to: Vec2)
    case close
}

/// Only generated material fills opt into deformation-aware shading.
/// The ordinary editable gradient is always the complete rest drawing.
struct MotionShade: Codable, Hashable {
    enum Kind: String, Codable { case strand, crease, cloth, backHair }
    let kind:Kind
    let side:Int   // horizontal component of the stage shadow direction
}

public struct VectorShape: Codable, Hashable {
    public var fillHex: String {
        didSet { if oldValue != fillHex { motionShade=nil; makeLocal(.fill) } }
    }
    public var strokeHex: String? {
        didSet { if oldValue != strokeHex { makeLocal(.stroke) } }
    }
    public var strokeWidth: Double {
        didSet { if oldValue != strokeWidth { makeLocal(.width) } }
    }
    public var commands: [PathCommand] {
        didSet {
            // Topology edits cannot safely inherit the old positional indices.
            if let slots = pointRig, slots.count != commands.count { pointRig = nil }
        }
    }
    /// One slot per command; -2 uses the flexible palette, -1 stays in
    /// layer space, >= 0 is an explicit index into Layer.boundBoneIDs.
    /// A cubic's outgoing handle belongs to the preceding anchor.
    var pointRig: [Int]?
    /// Sparse layer-local junction IDs, owned by source shapes. A paint-order
    /// shuffle must move these with the drawing, not the old stack index.
    var pointJunctions: [Int:Int]?
    /// Editor visibility only. Never used to omit ink, fills or animation slots.
    var hiddenAnchors: [Int]?
    /// A D15 live region has two ordinary source shapes and at most two
    /// zero-point paint slots. Roles travel with shapes, not array indices.
    var bucketRole: BucketRole?
    var hasPointLabels: Bool { pointJunctions != nil || hiddenAnchors != nil || bucketRole != nil || pointColors != nil }
    var pointColors: PointColors?
    public var opacity: Double
    /// Optional gradient fill (overrides fillHex when present).
    public var gradient: Gradient? {
        didSet {
            if oldValue != gradient { motionShade=nil }
            if gradient != nil { makeLocal(.fill) }
        }
    }
    var motionShade:MotionShade?
    /// When linked, gradient remains the compatible base fill.
    public var paintStyle: PaintStyle?
    var styleLinks: StyleLinks?
    /// Source paths remain intact. Each operator joins the preceding base in
    /// this layer; a nil mode keeps old v1 drawings byte-compatible.
    public var liquidOperation: LiquidOperation?
    /// Optional, nondestructive profile on original command indices. The sampled
    /// stroke outline only exists in the render copy, never in the saved file.
    public var ink: InkProfile? {
        didSet { if styleLinks?.brush != nil && StyleBrush(oldValue) != StyleBrush(ink) { makeLocal(.brush) } }
    }
    public var liquidRounding: Double?
    public var liquidHollow: Bool?
    /// Editable width is a continuous channel. Painter order is a held
    /// channel on the source shape; neither track ever permutes point keys.
    public var liquidRadiusTrack: Track?
    public var paintOrderTrack: Track?
    public var liquidMode: LiquidOperation { liquidOperation ?? .normal }

    public init(fillHex: String, strokeHex: String? = nil, strokeWidth: Double = 0, commands: [PathCommand], opacity: Double = 1, gradient: Gradient? = nil) {
        self.fillHex = fillHex; self.strokeHex = strokeHex; self.strokeWidth = strokeWidth
        self.commands = commands; self.opacity = opacity; self.gradient = gradient
    }
}

/// Per-anchor colour on the *fill*, separate from stroke ink. Authoring
/// preserves the original polygon and uses the fixed 0–2 diagonal for a
/// quad. Unpainted vertices inherit the base fill; vertex pigments never
/// change alpha, point IDs, draw order, strokes or shape topology.
struct PointColors: Codable, Hashable {
    struct Swatch: Codable, Hashable {
        let hex:String
        let strength:Double
        var valid:Bool {
            hex.utf8.count == 7 && hex.first == "#" &&
                hex.dropFirst().allSatisfy { $0.isASCII && $0.isHexDigit } &&
                strength > 0 && strength <= 1
        }
    }
    let vertices:[Swatch?]

    enum Problem: LocalizedError {
        case shape, vertex, motion, locked, budget, perspective
        var errorDescription:String? {
            switch self {
            case .shape: return "点色填充仅适用于普通实色、闭合的凸三角形或四边形。请清除该形状的渐变、液态或特殊笔触后重试。"
            case .vertex: return "请选择轮廓上的节点、6 位十六进制颜色和 1–100% 强度。"
            case .motion: return "点色轮廓不能自交、塌陷或改变点序，且暂不支持多骨混合、过冲缓动或变形网格。"
            case .locked: return "引用的原稿只能在源工程中编辑。"
            case .budget: return "点色填充数量或网页采样超出预算。请缩短导出的片段或拆分工程。"
            case .perspective: return "网页与独立 SVG 暂不支持透视状态下的点色填充，请改用原生图片序列或视频。"
            }
        }
    }

    static let shapeLimit = 128

    static func anchors(_ shape:VectorShape, checkCondition:Bool = true) -> [Vec2]? {
        let commands = shape.commands
        guard (4...5).contains(commands.count), case .move(let first) = commands[0],
              commands.last == .close else { return nil }
        var points = [first]
        for cmd in commands.dropFirst().dropLast() {
            guard case .line(let point) = cmd else { return nil }
            points.append(point)
        }
        guard checkCondition ? convex(points) : points.allSatisfy(VectorPointAnimation.valid) else { return nil }
        return points
    }

    private static func cross(_ a:Vec2,_ b:Vec2) -> Double { a.x*b.y-a.y*b.x }

    /// A scale-aware turn at each corner rejects thin or folded regions.
    /// One common sign on a tri/quad also excludes bow-tie geometry.
    fileprivate static func turns(_ points:[Vec2]) -> [Double] {
        points.indices.map { i in
            let a = points[i], b = points[(i+1)%points.count], c = points[(i+2)%points.count]
            return cross(b-a,c-a)
        }
    }

    static func convex(_ points:[Vec2]) -> Bool {
        guard (3...4).contains(points.count), points.allSatisfy(VectorPointAnimation.valid) else { return false }
        let box = Rect.bounding(points:points)
        guard box.width > 1e-6, box.height > 1e-6 else { return false }
        let normalized = points.map { Vec2(($0.x-box.minX)/box.width,($0.y-box.minY)/box.height) }
        let signs = turns(normalized)
        return signs.allSatisfy { $0 >= 0.05 } || signs.allSatisfy { $0 <= -0.05 }
    }

    static func permits(_ shape:VectorShape) -> Bool {
        anchors(shape) != nil && HexColor.parse(shape.fillHex).a > 0 &&
            shape.gradient == nil && shape.paintStyle == nil && shape.styleLinks?.fill == nil &&
            shape.ink == nil && shape.liquidMode == .normal && shape.liquidHollow != true &&
            shape.liquidRounding == nil && shape.liquidRadiusTrack == nil &&
            shape.pointRig == nil && shape.pointJunctions == nil &&
            shape.hiddenAnchors == nil && shape.bucketRole == nil
    }

    func validate(for shape:VectorShape) throws {
        guard Self.permits(shape) else { throw Problem.shape }
        guard vertices.count == shape.commands.count-1, vertices.contains(where:{ $0 != nil }),
              vertices.allSatisfy({ $0?.valid != false }) else { throw Problem.vertex }
    }

    /// One bounded, source-owned edit. Selection is explicit and swatches
    /// are issued only to these vertex slots. Clearing the final one restores
    /// the normal fill and backward-readable archive shape.
    @discardableResult
    static func apply(layer id:UUID, shape:Int, vertices:[Int], paint:Swatch?, in p:inout Project) throws -> Int {
        guard !p.linkedSceneList.contains(where:{ $0.layers.values.contains(id) || $0.groupID == id })
        else { throw Problem.locked }
        guard let i = p.layerIndex(id), p.layers[i].kind == .vector, var art = p.layers[i].art,
              art.shapes.indices.contains(shape), Self.permits(art.shapes[shape]) else { throw Problem.shape }
        let target = art.shapes[shape], n = target.commands.count-1
        guard (1...4).contains(vertices.count), Set(vertices).count == vertices.count,
              vertices.allSatisfy({ (0..<n).contains($0) }), paint?.valid != false else { throw Problem.vertex }
        var values = target.pointColors?.vertices ?? Array(repeating:nil,count:n)
        guard values.count == n else { throw Problem.vertex }
        var changed = 0
        for vertex in vertices where values[vertex] != paint { values[vertex] = paint; changed += 1 }
        guard changed > 0 else { return 0 }
        art.shapes[shape].pointColors = values.contains { $0 != nil } ? Self(vertices:values) : nil
        var draft = p
        draft.layers[i].art = art
        try validate(draft,changedFrom:p)
        p = draft
        return changed
    }

    /// The turn along a common point-pose interpolation is a quadratic.
    /// Check its exact minimum, not simply the keys or a frame grid.
    static func validateMotion(_ art:VectorArt, motion:VectorPointAnimation) throws {
        var slots = [Range<Int>]()
        var at = 0
        for shape in art.shapes {
            let n = shape.commands.reduce(0) { i,c in
                switch c {
                case .close: return i
                case .quad: return i+2
                case .cubic: return i+3
                default: return i+1
                }
            }
            if shape.pointColors != nil { slots.append(at..<(at+n)) }
            at += n
        }
        for key in motion.keys {
            guard key.positions.count == at else { throw Problem.motion }
            for slot in slots where !convex(Array(key.positions[slot])) { throw Problem.motion }
        }
        for (key,next) in zip(motion.keys,motion.keys.dropFirst()) where !key.hold && key.easing != .segmentStep {
            for slot in slots {
                let p = Array(key.positions[slot]), q = Array(next.positions[slot])
                if p == q { continue }
                switch key.easing {
                // Restriction windows of bounded *monotone* easings are
                // bounded themselves. Overshoot and nonmonotone slicing
                // would need extrema of the composed interpolation.
                case .linear, .easeIn, .easeOut, .easeInOut, .segmentSmooth, .smoothStep, .bezier: break
                default: throw Problem.motion
                }
                let a = turns(p), b = turns(q), m = turns(zip(p,q).map { $0.lerp($1,0.5) })
                let sign = a[0] > 0 ? 1.0 : -1.0
                let r = Rect.bounding(points:p), s = Rect.bounding(points:q)
                // Scale by the maximum possible box so the runtime can
                // always construct a well-conditioned interpolation field.
                let margin = 0.05*max(r.width,s.width)*max(r.height,s.height)
                for i in a.indices {
                    let first = a[i]*sign, last = b[i]*sign, mid = m[i]*sign
                    let A = 2*(first+last-2*mid), B = last-first-A
                    guard first >= margin, last >= margin else { throw Problem.motion }
                    if A > 0 {
                        let minimum = -B/(2*A)
                        if minimum > 0 && minimum < 1 && (A*minimum+B)*minimum+first < margin {
                            throw Problem.motion
                        }
                    }
                }
            }
        }
    }

    static func validate(_ p:Project, changedFrom previous:Project? = nil) throws {
        let colored = p.layers.filter { $0.art?.hasPointColors == true }
        guard !colored.isEmpty else { return }
        var count = 0
        let liveWindows = Set(p.layers.compactMap { $0.jointPatch?.liveFill == true ? $0.jointPatch?.source : nil })
        for layer in colored {
            guard let art = layer.art else { continue }
            count += art.shapes.lazy.filter { $0.pointColors != nil }.count
            guard count <= shapeLimit else { throw Problem.budget }
            guard layer.kind == .vector, !art.hasBucketRegions, !art.hasLiquidShapes, !art.hasInk,
                  !art.hasStackKeys, !layer.hasSmartShapes, !layer.hasSmartPaint, !layer.hasCurvers,
                  !layer.hasPointRig, !layer.hasVisualEffects, layer.warpCage == nil, layer.pinOverlayCount == nil,
                  layer.stageLane == nil, layer.jointPatch == nil, !liveWindows.contains(layer.id),
                  layer.boundBoneIDs.isEmpty || (layer.bindingMode == .rigid && layer.boundBoneIDs.count == 1),
                  p.layer(layer.parentID)?.switchChildInterpolation != true else { throw Problem.motion }
            if let old = previous?.layer(layer.id), old.art == art, old.pointAnimation == layer.pointAnimation { continue }
            try art.validatePointColors()
            if let motion = layer.pointAnimation {
                guard motion.clothLayout == nil else { throw Problem.motion }
                try validateMotion(art,motion:motion)
            }
        }
    }
}

/// A bounded sampling of the same colour field used by every output. The
/// PNG is ephemeral: saved artwork remains the original editable polygon,
/// and clipping happens in the receiving renderer, not in these pixels.
struct PointColorSurface {
    static let side = 97
    let box:Rect
    let toLayer:AffineTransform
    let rgb:Data

    private struct Field {
        let position, u, v:Vec2
        let origin, changeU, changeV:SIMD3<Double>
        let inverse:Double

        init(_ p:[Vec2], _ c:[SIMD3<Double>], _ i:Int,_ j:Int,_ k:Int) {
            position=p[i]; u=p[j]-p[i]; v=p[k]-p[i]
            origin=c[i]; changeU=c[j]-c[i]; changeV=c[k]-c[i]
            inverse=1/(u.x*v.y-u.y*v.x)
        }
        func sample(_ point:Vec2) -> SIMD3<Double> {
            let p = point-position
            let a = (p.x*v.y-p.y*v.x)*inverse
            let b = (u.x*p.y-u.y*p.x)*inverse
            return origin + changeU*a + changeV*b
        }
    }

    init?(_ shape:VectorShape) {
        guard let paints = shape.pointColors, let p = PointColors.anchors(shape,checkCondition:false),
              paints.vertices.count == p.count else { return nil }
        // An otherwise valid thin region may have a very large baking box
        // after a rigid bone rotates it. Sample in its own directed basis,
        // not that axis-aligned box, so contrast and pigment stay attached.
        let a = p[1]-p[0], b = p[p.count-1]-p[0]
        let matrix = AffineTransform(a:a.x,b:a.y,c:b.x,d:b.y,tx:p[0].x,ty:p[0].y)
        let det = a.x*b.y-a.y*b.x
        guard abs(det) > 1e-12 else { return nil }
        var local = [Vec2.zero,.unitX]
        if p.count == 4 {
            let v = p[2]-p[0]
            local.append(Vec2((b.y*v.x-b.x*v.y)/det,(a.x*v.y-a.y*v.x)/det))
        }
        local.append(.unitY)
        let turns = PointColors.turns(local)
        guard turns.allSatisfy({ $0 > 1e-12 }) else { return nil }
        let bounds = Rect.bounding(points:local)
        box = bounds
        toLayer = matrix
        let uv = local.map { Vec2(($0.x-bounds.minX)/bounds.width,($0.y-bounds.minY)/bounds.height) }
        let base = HexColor.parse(shape.fillHex)
        let baseRGB = SIMD3(base.r,base.g,base.b)
        let byVertex = paints.vertices.map { stop -> SIMD3<Double> in
            guard let stop, stop.valid else { return baseRGB }
            let hex = HexColor.parse(stop.hex)
            return baseRGB+(SIMD3(hex.r,hex.g,hex.b)-baseRGB)*stop.strength
        }
        let primary = Field(uv,byVertex,0,1,2)
        let secondary = p.count == 4 ? Field(uv,byVertex,0,2,3) : nil
        let diagonal = uv[2]-uv[0]
        let side = uv[1]-uv[0]
        let orientation = diagonal.x*side.y-diagonal.y*side.x
        let size = Self.side
        var bytes = Data()
        bytes.reserveCapacity(size*size*3)
        func byte(_ value:Double) -> UInt8 { UInt8((255*max(0,min(1,value))).rounded()) }
        for y in 0..<size {
            for x in 0..<size {
                let point = Vec2((Double(x)+0.5)/Double(size),(Double(y)+0.5)/Double(size))
                let delta = point-uv[0]
                let test = diagonal.x*delta.y-diagonal.y*delta.x
                let c = ((test*orientation < 0 ? secondary : nil) ?? primary).sample(point)
                bytes.append(byte(c.x)); bytes.append(byte(c.y)); bytes.append(byte(c.z))
            }
        }
        rgb = bytes
    }

    // Minimal fixed-size sRGB PNG. A single stored DEFLATE block keeps this
    // available to renderer-only Swift targets without zlib or Apple SDKs.
    private static let crcTable:(Array<UInt32>) = (0..<256).map { i in
        var c = UInt32(i)
        for _ in 0..<8 { c = (c >> 1) ^ ((c & 1) == 1 ? 0xedb88320 : 0) }
        return c
    }

    var png:Data {
        let size = Self.side
        func be(_ n:UInt32) -> [UInt8] {
            [24,16,8,0].map { UInt8(truncatingIfNeeded:n >> $0) }
        }
        var data = Data([137,80,78,71,13,10,26,10])
        func chunk(_ name:String,_ body:Data) {
            data.append(contentsOf:be(UInt32(body.count)))
            let prefix = Array(name.utf8)
            var crc = UInt32.max
            for part in [Data(prefix),body] {
                for byte in part { crc = (crc >> 8) ^ Self.crcTable[Int((crc ^ UInt32(byte)) & 255)] }
                data.append(part)
            }
            data.append(contentsOf:be(~crc))
        }
        var header = Data(be(UInt32(size))+be(UInt32(size)))
        header.append(contentsOf:[8,2,0,0,0]) // RGB8
        chunk("IHDR",header)
        chunk("sRGB",Data([0]))
        var rows = Data()
        let stride = size*3
        for y in 0..<size { rows.append(0); rows.append(rgb[y*stride..<(y+1)*stride]) }
        let n = UInt32(rows.count), inv = n ^ 65535
        var block = Data([0x78,0x01,0x01,UInt8(truncatingIfNeeded:n),UInt8(n >> 8),
                          UInt8(truncatingIfNeeded:inv),UInt8(inv >> 8)])
        block.append(rows)
        var a:UInt32 = 1, b:UInt32 = 0
        for v in rows { a = (a+UInt32(v))%65_521; b = (b+a)%65_521 }
        block.append(contentsOf:be((b << 16)|a))
        chunk("IDAT",block)
        chunk("IEND",Data())
        return data
    }
}

public struct VectorArt: Codable, Hashable {
    public var shapes: [VectorShape]
    public var bounds: Rect

    public init(shapes: [VectorShape], bounds: Rect? = nil) {
        self.shapes = shapes
        self.bounds = bounds ?? VectorArt.computeBounds(shapes)
    }
    // A pre-link reader must NOT silently discard empty runtime-only paint
    // slots or save over their source roles. Keep ordinary art byte-compatible;
    // require a distinct key only when reconstructing geometry is mandatory.
    private enum CodingKeys: String, CodingKey { case shapes, linkedShapesV1, pointColoredShapesV1, bounds }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let keys:[CodingKeys] = [.shapes,.linkedShapesV1,.pointColoredShapesV1]
        let stored = keys.filter(c.contains)
        guard stored.count == 1, let key = stored.first else {
            throw DecodingError.dataCorruptedError(forKey:.shapes, in:c, debugDescription:"矢量形状记录缺失或重复。")
        }
        shapes = try c.decode([VectorShape].self, forKey:key)
        bounds = try c.decode(Rect.self, forKey:.bounds)
        guard (key == .linkedShapesV1) == hasBucketRegions,
              (key == .pointColoredShapesV1) == hasPointColors else {
            throw DecodingError.dataCorruptedError(forKey:key, in:c, debugDescription:"点色或联动填色记录不完整。")
        }
        if hasBucketRegions { try validateBucketRegions() }
        if hasPointColors { try validatePointColors() }
    }

    public func encode(to encoder: Encoder) throws {
        let live = hasBucketRegions, colored = hasPointColors
        if live { try validateBucketRegions() }
        if colored { try validatePointColors() }
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(shapes, forKey:colored ? .pointColoredShapesV1 : (live ? .linkedShapesV1 : .shapes))
        try c.encode(bounds, forKey:.bounds)
    }

    var hasPointColors:Bool { shapes.contains { $0.pointColors != nil } }

    func validatePointColors() throws {
        guard !hasBucketRegions else { throw PointColors.Problem.shape }
        for shape in shapes { try shape.pointColors?.validate(for:shape) }
    }

    public var isEmpty: Bool { shapes.isEmpty }

    /// Applies an affine transform to every point of every shape.
    public func transformed(by m: AffineTransform) -> VectorArt {
        VectorArt(shapes: shapes.map { sh in
            var c = sh
            c.commands = VectorArt.transformed(sh.commands, by: m)
            return c
        })
    }

    public static func transformed(_ cmds: [PathCommand], by m: AffineTransform) -> [PathCommand] {
        cmds.map { c in
            switch c {
            case .move(let p): return .move(m.apply(p))
            case .line(let p): return .line(m.apply(p))
            case .quad(let c1, let p): return .quad(control: m.apply(c1), to: m.apply(p))
            case .cubic(let c1, let c2, let p): return .cubic(c1: m.apply(c1), c2: m.apply(c2), to: m.apply(p))
            case .close: return .close
            }
        }
    }

    public static func computeBounds(_ shapes: [VectorShape]) -> Rect {
        var pts: [Vec2] = []
        for s in shapes {
            for c in s.commands {
                switch c {
                case .move(let p): pts.append(p)
                case .line(let p): pts.append(p)
                case .quad(let c1, let p): pts.append(c1); pts.append(p)
                case .cubic(let c1, let c2, let p): pts.append(c1); pts.append(c2); pts.append(p)
                case .close: break
                }
            }
        }
        let r = Rect.bounding(points: pts)
        let pad = shapes.map { $0.strokeWidth / 2 }.max() ?? 0
        return r.insetBy(-pad - 1, -pad - 1)
    }
}

/// Builders that emit bezier path commands in world (y-down) coordinates.
public enum Shapes {
    public static let kappa = 0.5522847498

    public static func ellipse(center: Vec2, rx: Double, ry: Double) -> [PathCommand] {
        let k = kappa
        let x = center.x, y = center.y
        return [
            .move(Vec2(x, y - ry)),
            .cubic(c1: Vec2(x + rx * k, y - ry), c2: Vec2(x + rx, y - ry * k), to: Vec2(x + rx, y)),
            .cubic(c1: Vec2(x + rx, y + ry * k), c2: Vec2(x + rx * k, y + ry), to: Vec2(x, y + ry)),
            .cubic(c1: Vec2(x - rx * k, y + ry), c2: Vec2(x - rx, y + ry * k), to: Vec2(x - rx, y)),
            .cubic(c1: Vec2(x - rx, y - ry * k), c2: Vec2(x - rx * k, y - ry), to: Vec2(x, y - ry)),
            .close
        ]
    }
    public static func circle(center: Vec2, r: Double) -> [PathCommand] { ellipse(center: center, rx: r, ry: r) }

    public static func polygon(_ pts: [Vec2]) -> [PathCommand] {
        guard let f = pts.first else { return [] }
        var cmds: [PathCommand] = [.move(f)]
        for p in pts.dropFirst() { cmds.append(.line(p)) }
        cmds.append(.close)
        return cmds
    }

    public static func roundedRect(_ r: Rect, radius: Double) -> [PathCommand] {
        let k = kappa, rad = min(radius, min(r.width, r.height) / 2)
        let x0 = r.minX, y0 = r.minY, x1 = r.maxX, y1 = r.maxY
        return [
            .move(Vec2(x0 + rad, y0)),
            .line(Vec2(x1 - rad, y0)),
            .cubic(c1: Vec2(x1 - rad + rad * k, y0), c2: Vec2(x1, y0 + rad - rad * k), to: Vec2(x1, y0 + rad)),
            .line(Vec2(x1, y1 - rad)),
            .cubic(c1: Vec2(x1, y1 - rad + rad * k), c2: Vec2(x1 - rad + rad * k, y1), to: Vec2(x1 - rad, y1)),
            .line(Vec2(x0 + rad, y1)),
            .cubic(c1: Vec2(x0 + rad - rad * k, y1), c2: Vec2(x0, y1 - rad + rad * k), to: Vec2(x0, y1 - rad)),
            .line(Vec2(x0, y0 + rad)),
            .cubic(c1: Vec2(x0, y0 + rad - rad * k), c2: Vec2(x0 + rad - rad * k, y0), to: Vec2(x0 + rad, y0)),
            .close
        ]
    }

    public static func rect(_ r: Rect) -> [PathCommand] {
        polygon([Vec2(r.minX, r.minY), Vec2(r.maxX, r.minY), Vec2(r.maxX, r.maxY), Vec2(r.minX, r.maxY)])
    }

    /// Capsule from a to b with total width w (semicircular caps).
    public static func capsule(from a: Vec2, to b: Vec2, width w: Double) -> [PathCommand] {
        let d = (b - a).length
        let r = w / 2
        if d < 1e-6 { return circle(center: a, r: r) }
        let u = (b - a) / d
        let n = u.perpendicular
        let k = kappa
        let a1 = a + n * r, a2 = a - n * r
        let b1 = b + n * r, b2 = b - n * r
        let capA = a - u * r, capB = b + u * r
        return [
            .move(a1),
            .line(b1),
            .cubic(c1: b1 + u * r * k, c2: capB + n * r * k, to: capB),
            .cubic(c1: capB - n * r * k, c2: b2 + u * r * k, to: b2),
            .line(a2),
            .cubic(c1: a2 - u * r * k, c2: capA - n * r * k, to: capA),
            .cubic(c1: capA + n * r * k, c2: a1 - u * r * k, to: a1),
            .close
        ]
    }

    /// Arc stroke (open path) – for smiles etc.
    public static func arc(center: Vec2, rx: Double, ry: Double, startDeg: Double, endDeg: Double) -> [PathCommand] {
        var pts: [Vec2] = []
        let steps = 16
        for i in 0...steps {
            let a = (startDeg + (endDeg - startDeg) * Double(i) / Double(steps)) * Angle.deg2rad
            pts.append(Vec2(center.x + rx * cos(a), center.y + ry * sin(a)))
        }
        guard let f = pts.first else { return [] }
        var cmds: [PathCommand] = [.move(f)]
        for p in pts.dropFirst() { cmds.append(.line(p)) }
        return cmds
    }

    public static func line(_ a: Vec2, _ b: Vec2) -> [PathCommand] { [.move(a), .line(b)] }

    public static func translated(_ cmds: [PathCommand], by v: Vec2) -> [PathCommand] {
        cmds.map { c in
            switch c {
            case .move(let p): return .move(p + v)
            case .line(let p): return .line(p + v)
            case .quad(let c1, let p): return .quad(control: c1 + v, to: p + v)
            case .cubic(let c1, let c2, let p): return .cubic(c1: c1 + v, c2: c2 + v, to: p + v)
            case .close: return .close
            }
        }
    }
}

// MARK: - Project model

public enum LayerKind: String, Codable, Hashable {
    case image, vector, group, switchLayer, text, particle
    public var displayName: String {
        switch self {
        case .image: return "Image"
        case .vector: return "Vector"
        case .group: return "Group"
        case .switchLayer: return "Switch"
        case .text: return "Text"
        case .particle: return "Particles"
        }
    }
}

public enum BindingMode: String, Codable, Hashable, CaseIterable {
    case rigid, smooth
    public var displayName: String { self == .rigid ? "Rigid" : "Smooth" }
}

public struct LayerAnimation: Codable, Hashable {
    public var x = Track(defaultValue: 0)
    public var y = Track(defaultValue: 0)
    public var rotation = Track(defaultValue: 0)
    public var scaleX = Track(defaultValue: 1)
    public var scaleY = Track(defaultValue: 1)
    public var opacity = Track(defaultValue: 1)
    public var switchIndex = Track(defaultValue: 0, isDiscrete: true)
    public init() {}
    public var isEmpty: Bool { x.isEmpty && y.isEmpty && rotation.isEmpty && scaleX.isEmpty && scaleY.isEmpty && opacity.isEmpty && switchIndex.isEmpty }
}

public struct BoneAnimation: Codable, Hashable {
    public var rotation = Track(defaultValue: 0)   // degrees, delta from rest
    public var x = Track(defaultValue: 0)          // translation in parent frame
    public var y = Track(defaultValue: 0)
    public var scaleX = Track(defaultValue: 1)
    public var scaleY = Track(defaultValue: 1)
    public init() {}
    public var isEmpty: Bool { rotation.isEmpty && x.isEmpty && y.isEmpty && scaleX.isEmpty && scaleY.isEmpty }
}

// A shared channel vocabulary for the touch editor, the planner and headless tests.
enum BoneProperty: String, CaseIterable, Identifiable, Codable {
    case rotation, x, y, scaleX, scaleY
    var id: String { rawValue }
    var title: String {
        switch self {
        case .rotation: return "旋转 °"
        case .x: return "X"
        case .y: return "Y"
        case .scaleX: return "缩放 X"
        case .scaleY: return "缩放 Y"
        }
    }
    var range: ClosedRange<Double> {
        switch self {
        case .rotation: return -180...180
        case .x, .y: return -800...800
        case .scaleX, .scaleY: return 0.1...3
        }
    }
}

extension BoneAnimation {
    subscript(_ key: BoneProperty) -> Track {
        get {
            switch key {
            case .rotation: return rotation
            case .x: return x
            case .y: return y
            case .scaleX: return scaleX
            case .scaleY: return scaleY
            }
        }
        set {
            switch key {
            case .rotation: rotation = newValue
            case .x: x = newValue
            case .y: y = newValue
            case .scaleX: scaleX = newValue
            case .scaleY: scaleY = newValue
            }
        }
    }
}

enum LayerProperty: String, CaseIterable, Identifiable, Codable {
    case x, y, rotation, scaleX, scaleY, opacity
    var id: String { rawValue }
    var title: String {
        switch self {
        case .x: return "X"
        case .y: return "Y"
        case .rotation: return "旋转 °"
        case .scaleX: return "缩放 X"
        case .scaleY: return "缩放 Y"
        case .opacity: return "不透明度"
        }
    }
    /// Bounds for explicitly authored private live-reference curves.
    var rigOverrideRange: ClosedRange<Double> {
        switch self {
        case .x,.y: return -16_384...16_384
        case .rotation: return -3_600...3_600
        case .scaleX,.scaleY: return 0.01...10
        case .opacity: return 0...1
        }
    }
}

extension LayerAnimation {
    subscript(_ key: LayerProperty) -> Track {
        get {
            switch key {
            case .x: return x
            case .y: return y
            case .rotation: return rotation
            case .scaleX: return scaleX
            case .scaleY: return scaleY
            case .opacity: return opacity
            }
        }
        set {
            switch key {
            case .x: x = newValue
            case .y: y = newValue
            case .rotation: rotation = newValue
            case .scaleX: scaleX = newValue
            case .scaleY: scaleY = newValue
            case .opacity: opacity = newValue
            }
        }
    }
}

/// Source of a baked mesh track. No external OBJ/MTL filenames or bookmarks are stored.
/// Keeping this small value type beside Layer also lets minimal project readers validate
/// and preserve the source without linking the CPU rasterizer or the editor.
struct MeshStage: Hashable, Codable {
    typealias Point = SIMD3<Double>
    typealias Triangle = SIMD3<Int>
    var source: String
    var vertices: [Point]
    var triangles: [Triangle]
    var depth: Double = 0.4
    var yaw: Double = 30
    var pitch: Double = -20
    var roll: Double = 0
    var spin: Double = 0
    var distance: Double = 3
    var light: Double = -35
    var color: String = "#42BEEB"
    var frames: Int = 1
    var fps: Int = 30
    var frameRateDenominator: Int? = nil
    var frameClock: FrameClock { FrameClock(nominal:fps,denominator:frameRateDenominator) }
    var side: Int = 384
    var checksums: [UInt32] = []
    /// Absent on single-model documents. Children hold geometry snapshots, not
    /// layer IDs, assets, nested scenes, external URLs or cached projections.
    var scene: Layout?
    /// Unit mesh radius as a fraction of this track's width. Nil preserves
    /// the independent object camera in existing projects.
    var projectRadius: Double?
    /// True means the source PNGs already integrate the finite pupil by ray.
    /// Nil is the legacy pinhole/whole-sheet behavior.
    var projectPupil: Bool?

    struct VertexKey: Codable, Hashable {
        var vertex: Int
        var frame: Int
        var offset: Point
    }

    struct Surface: Codable, Hashable {
        let width: Int
        let height: Int
        /// Top left first; sRGB premultiplied RGBA8.
        let rgba: Data
    }

    /// OBJ stores a texture index per *corner*, not per model vertex. A single
    /// animated vertex can therefore belong to several distinct UV islands.
    /// Coordinates use the OBJ convention (+V up). A complete unpainted face
    /// uses (-1,-1,-1); a partially specified triangle is never accepted.
    struct UVAtlas: Codable, Hashable {
        var points: [SIMD2<Double>]
        var faces: [Triangle]
        var automatic = false
        var offset = SIMD2<Double>.zero
        var scale = SIMD2<Double>(repeating: 1)
        var turn = 0.0
        var tile = 0.0

        func validate(faceCount: Int) throws {
            guard (1...36_864).contains(points.count), faces.count == faceCount,
                  points.allSatisfy({ abs($0.x) <= 65536 && abs($0.y) <= 65536 }),
                  abs(offset.x) <= 64, abs(offset.y) <= 64, abs(turn) <= 360,
                  (0.01...32).contains(scale.x), (0.01...32).contains(scale.y),
                  tile == 0 || tile == 1 else { throw Failure.surface }
            var painted = false
            for indices in faces {
                if indices == Triangle(repeating: -1) { continue }
                guard points.indices.contains(indices.x), points.indices.contains(indices.y),
                      points.indices.contains(indices.z) else { throw Failure.surface }
                painted = true
            }
            guard painted else { throw Failure.surface }
        }
    }

    struct Spatial: Codable, Hashable {
        var position = Point.zero
        var rotation = Point.zero // pitch, yaw, roll in degrees
        var scale = Point(repeating: 1.0)
        var travel = Point.zero
        var spin = 0.0
        var keys: [VertexKey] = []
        var map: Surface?
        var atlas: UVAtlas?
        /// Nil = legacy alpha-to-coverage. Otherwise use the full texture alpha
        /// times this opacity, depth sorted at each of the four subsamples.
        var blendAlpha: Double?

        func validate(frames: Int, vertexCount: Int, faceCount: Int, quad: Bool) throws {
            if let blendAlpha {
                guard faceCount > 0 && (0...1).contains(blendAlpha) else { throw Failure.surface }
            }
            if let atlas {
                guard !quad && faceCount > 0 else { throw Failure.surface }
                try atlas.validate(faceCount: faceCount)
            }
            guard abs(spin) <= 1440, frames > 1 || (spin == 0 && travel == .zero),
                  keys.count <= 4096 else { throw Failure.input }
            for i in 0..<3 {
                guard abs(position[i]) <= 20, abs(rotation[i]) <= 360, abs(travel[i]) <= 20,
                      (0.01...10).contains(scale[i]) else { throw Failure.input }
            }
            var visited = Set<SIMD2<Int>>()
            for k in keys {
                guard (0..<vertexCount).contains(k.vertex), (0..<frames).contains(k.frame),
                      abs(k.offset.x) <= 20, abs(k.offset.y) <= 20, abs(k.offset.z) <= 20,
                      visited.insert(SIMD2(k.vertex,k.frame)).inserted else { throw Failure.geometry }
            }
            if let map {
                guard (quad || atlas != nil), (1...512).contains(map.width), (1...512).contains(map.height),
                      map.rgba.count == map.width*map.height*4 else { throw Failure.surface }
            }
        }
    }

    struct SceneObject: Codable, Hashable {
        var source: String
        var vertices: [Point]
        var triangles: [Triangle]
        var color: String
        var pose: Spatial
    }

    struct Layout: Codable, Hashable {
        var primary = Spatial()
        var objects: [SceneObject] = []
        var camera = Spatial()
        var near = 0.05
        var far = 50.0
        var focal = 1.22
    }

    enum Failure: LocalizedError {
        case geometry, input, ownership, limit, path, obj(Int), empty, profile, surface, stageCamera, stageFraming, stagePupil
        var errorDescription: String? {
            switch self {
            case .stagePupil: return "网格景深需要工程镜头取样、摄影景深和位于机位前的有效焦平面。请检查焦距、焦点与相机位置。"
            case .stageCamera: return "请启用工程三维摄影机，使用未重定时的三维轨，保持投影片与轨道的变换一致。关闭工程镜头取样可恢复独立相机。"
            case .stageFraming: return "模型超出投影片或穿过机位。请缩小工程镜头取样半径、后移机位或调整轨道深度。"
            case .geometry: return "三维网格必须包含有效的独立三角面，最多 8192 个顶点、12288 个三角面。"
            case .input: return "请检查三维轨名称、相机、角度、色值与帧数；动画不得超出片长。"
            case .ownership: return "此投影轨已有手工改动、外部引用或素材替换。为保护原稿，请另存为新轨。"
            case .limit: return "投影任务过大，请减少重叠面、分辨率或帧数。"
            case .path: return "请选择一个闭合、无孔、无自交的矢量轮廓，最多 256 个采样点。"
            case .obj(let line): return "OBJ 第 \(line) 行不是受支持的顶点或多边形。请检查 UTF-8 几何与纹理坐标；不读取外部材质。"
            case .empty: return "投影中看不到网格，请调整角度或裁切面。"
            case .surface: return "请检查 UV 面角索引及工程内 PNG 图层。每张贴图最长边采样至 512 像素。"
            case .profile: return "旋压需要左边缘连续接触旋转轴；充气要求从形心能看到整个轮廓。请简化路径或使用挤出。"
            }
        }
    }

    func validate() throws {
        if let projectRadius, !(0.01...0.48).contains(projectRadius) { throw Failure.input }
        if let projectPupil, !projectPupil || projectRadius == nil { throw Failure.stagePupil }
        guard ["cube", "prism", "extrude", "lathe", "inflate", "obj", "quad"].contains(source),
              (1...48).contains(frames), (1...240).contains(fps),
              frameRateDenominator == nil || (frameRateDenominator == 1001 && [24,30,60].contains(fps)),
              [192, 256, 384, 512, 768, 1024].contains(side),
              (0.01...3).contains(depth), (1.5...10).contains(distance), abs(light) <= 180,
              abs(yaw) <= 360, abs(pitch) <= 360, abs(roll) <= 360, abs(spin) <= 1440,
              spin == 0 || frames > 1, color.utf8.count == 7, color.first == "#",
              color.dropFirst().allSatisfy({ $0.isHexDigit && $0.isASCII })
        else { throw Failure.input }
        guard (3...8192).contains(vertices.count), (1...12288).contains(triangles.count),
              vertices.allSatisfy({ abs($0.x) <= 1e8 && abs($0.y) <= 1e8 && abs($0.z) <= 1e8 })
        else { throw Failure.geometry }
        for f in triangles {
            guard vertices.indices.contains(f.x), vertices.indices.contains(f.y), vertices.indices.contains(f.z)
            else { throw Failure.geometry }
            let u = vertices[f.y] - vertices[f.x], v = vertices[f.z] - vertices[f.x]
            let n = Point(u.y*v.z - u.z*v.y, u.z*v.x - u.x*v.z, u.x*v.y - u.y*v.x)
            guard n.x != 0 || n.y != 0 || n.z != 0 else { throw Failure.geometry }
        }
        if source == "quad" {
            guard vertices.count == 4, triangles == [Triangle(0,1,2),Triangle(0,2,3)] else { throw Failure.geometry }
        }
        guard let scene else { return }
        guard scene.objects.count < 16, (0.01...10).contains(scene.near),
              (0.02...100).contains(scene.far), scene.far > scene.near,
              (0.1...5).contains(scene.focal), scene.camera.scale == Point(repeating: 1),
              scene.camera.keys.isEmpty, scene.camera.map == nil else { throw Failure.input }
        try scene.camera.validate(frames: frames, vertexCount: 0, faceCount: 0, quad: false)
        try scene.primary.validate(frames: frames, vertexCount: vertices.count, faceCount: triangles.count, quad: source == "quad")
        var vertexBudget = 32_768 - vertices.count, faceBudget = 49_152 - triangles.count
        var uvBudget = 147_456 - (scene.primary.atlas?.points.count ?? 0)
        var mapBudget = 4_194_304 - (scene.primary.map?.rgba.count ?? 0)
        for part in scene.objects {
            vertexBudget -= part.vertices.count
            faceBudget -= part.triangles.count
            mapBudget -= part.pose.map?.rgba.count ?? 0
            uvBudget -= part.pose.atlas?.points.count ?? 0
            guard vertexBudget >= 0, faceBudget >= 0, mapBudget >= 0, uvBudget >= 0 else { throw Failure.limit }
            try MeshStage(source: part.source, vertices: part.vertices, triangles: part.triangles,
                          color: part.color).validate()
            try part.pose.validate(frames: frames, vertexCount: part.vertices.count, faceCount: part.triangles.count, quad: part.source == "quad")
        }
    }
}

/// A local editable disc whose stencil is a separate, live vector layer.
struct JointPatchSpec: Codable, Hashable {
    var source: UUID
    var bone: UUID
    var offset: Vec2
    var radius: Double
    var color: String
    /// Nil preserves v1 manual patches. A live patch never paints this backup
    /// colour if its source becomes unavailable or the transform is singular.
    var liveFill: Bool? = nil

    struct Invalid: LocalizedError {
        var errorDescription: String? { "关节缝补层引用、骨骼绑定或裁剪范围无效。" }
    }

    /// Keep legacy manual documents loadable. A new live window must not
    /// be redirected to another patch or use an unrelated multi-stencil.
    func validateWindow(_ layer: Layer, in p: Project) throws {
        guard liveFill == true else { return }
        guard layer.kind == .vector, layer.art?.shapes.count == 1,
              layer.boundBoneIDs == [bone], layer.bindingMode == .rigid,
              layer.maskLayerID == source, layer.maskStack == nil,
              radius.isFinite, (1...2048).contains(radius),
              abs(offset.x) <= 4096, abs(offset.y) <= 4096, p.bone(bone) != nil,
              let art = p.layer(source), art.kind == .vector, art.jointPatch == nil,
              color.utf8.count == 7, color.first == "#",
              color.dropFirst().allSatisfy({ $0.isASCII && $0.isHexDigit }) else { throw Invalid() }
    }
}

/// Content identity, not a location or a grant. Projects may move between
/// devices without serialising a source URL, security bookmark or local peer ID.
struct MediaIdentity: Codable, Hashable {
    let sha256: String
    let bytes: Int
    static let byteLimit = 128 * 1024 * 1024
    static func validateLeaf(_ leaf: String?, stamp: Self?) throws {
        guard let leaf else { return }
        guard stamp != nil, leaf.utf8.count == 64,
              leaf.utf8.allSatisfy({ (48...57).contains($0) || (97...102).contains($0) })
        else { throw AudioArrangement.Problem.invalidSource }
    }

    func validate() throws {
        guard (1...Self.byteLimit).contains(bytes), sha256.utf8.count == 64,
              sha256.utf8.allSatisfy({ (48...57).contains($0) || (97...102).contains($0) })
        else { throw AudioArrangement.Problem.invalidSource }
    }
}

/// Sample times describe source time, independently of user-retimed switch keys.
struct MediaSamples: Codable, Hashable {
    let fps: Int
    let hold: Int
    let count: Int
    var frameRateDenominator: Int? = nil
    /// The first sampled tick of the original asset, not of the destination.
    /// Keep this on the reel (not its timeline cut) so relink and UUID remapping
    /// reproduce the source window, even after a change of project fps.
    var originFrame: Int? = nil
    func sourceFrame(_ sample: Int) -> Int { (originFrame ?? 0) + sample * hold }
    var frameClock: FrameClock { FrameClock(nominal:fps,denominator:frameRateDenominator) }

    func validate() throws {
        guard (1...240).contains(fps), (1...240).contains(hold), (1...180).contains(count),
              (0..<864_000).contains(originFrame ?? 0), sourceFrame(count-1) < 864_000,
              frameRateDenominator == nil || (frameRateDenominator == 1001 && [24,30,60].contains(fps))
        else { throw AudioArrangement.Problem.invalidSource }
    }
}

/// A layer's storage (group or indexed images) remains readable by older v1
/// editors. This discriminated payload makes each lane a first-class project
/// layer, without copying the editable skeleton, audio stem, samples or mesh.
/// A source clock for a cut through an existing take. Each operation stores
/// seconds relative to that take, never project-global timestamps. Replaying
/// newest first maps a requested output sample back to the original footage.
/// No duplication of video frames, mesh assets or live action definitions.
struct EditorialClock: Hashable, Codable {
    struct Step: Hashable, Codable {
        var at: Double
        var delta: Double // positive = freeze; negative = skip
    }
    var steps: [Step] = []
    var valid: Bool {
        steps.count <= 256 && steps.allSatisfy {
            (0...1_000_000).contains($0.at) && $0.delta != 0 && abs($0.delta) <= 1_000_000
        }
    }
    func source(_ elapsed: Double) -> Double {
        var t = max(0, elapsed)
        for step in steps.reversed() where t >= step.at - 1e-10 {
            t = max(step.at, t - step.delta)
        }
        return t
    }
}

enum StageLane: Hashable, Codable {
    enum Kind: String, CaseIterable {
        case bone, audio, video, note, mesh
        var title: String {
            switch self {
            case .bone: return "骨骼"
            case .audio: return "音频"
            case .video: return "视频"
            case .note: return "注记"
            case .mesh: return "三维"
            }
        }
    }
    struct Span: Hashable, Codable {
        var start: Double
        var end: Double
        var valid: Bool { start >= 0 && start < end && end.isFinite }
        func contains(_ t: Double) -> Bool {
            // A time derived by multiplying the frame interval can be one ULP
            // below a boundary derived using division. End is exclusive.
            t.isFinite && t.nextUp >= start && t.nextUp < end
        }
    }
    /// Inclusive sample indices into the *original* switch timeline. The
    /// original keys remain editable; detaching the lane removes only the cut.
    struct VideoWindow: Hashable, Codable {
        var first: Int
        var last: Int
        var reverse: Bool
        /// A hint to re-conform a matching sound stem. Never a file path.
        var sound: UUID?
        var soundStamp: MediaIdentity?
        /// Only paired, unrendered movie stems may carry this certificate.
        /// Keep the whole selected stereo source at its original sample rate;
        /// the mixer renders the paired span, not an already resampled WAV.
        var pitchFrames: Int?
        func valid(_ source: MediaSamples) -> Bool {
            (0..<180).contains(first) && last >= first && last < min(180,source.count) &&
                (sound == nil) == (soundStamp == nil) &&
                (pitchFrames == nil || (sound != nil && (3840...1_440_000).contains(pitchFrames ?? 0)))
        }
        /// Match an explicit paired schedule on both clocks. A clip-only
        /// stretch must not bypass the movie review by retaining its old UUID.
        func matchesPitch(_ clip: AudioArrangement.Clip, media: MediaSamples, rate: Double) -> Bool {
            guard let count = pitchFrames else { return clip.stretchedSamples == nil }
            guard valid(media), (try? media.validate()) != nil, (0.5...2).contains(rate),
                  clip.id == sound, clip.source.externalMedia == soundStamp,
                  clip.score == nil, clip.trimIn == 0, clip.length == clip.source.duration,
                  (3840...1_440_000).contains(clip.sourceFrames),
                  clip.playbackFrames == count else { return false }
            let clock = media.frameClock
            let lo = (clock.seconds(media.sourceFrame(first)) * 48_000).rounded()
            let hi = (clock.seconds(media.sourceFrame(last + 1)) * 48_000).rounded()
            let natural = clock.seconds((last-first+1) * media.hold) / rate
            // Absolute source boundaries may round in opposite directions.
            // Two samples cover the limiting case of a 50% speed conform.
            return Double(clip.sourceFrames) == hi - lo && abs(Double(count) - natural * 48_000) <= 2.00001
        }
    }
    struct Playback: Hashable, Codable {
        var offset: Double = 0
        var rate: Double = 1
        var loop = false
        var clock: EditorialClock?
        var window: VideoWindow?
        func sample(_ t: Double, start: Double, period: Double) -> Double {
            let localTime = clock?.source(t - start) ?? max(0, t - start)
            let raw = offset + localTime * rate
            guard raw.isFinite, period.isFinite, period > 0 else { return 0 }
            guard loop else { return clock == nil ? raw.nextUp : raw + max(1e-10, raw.ulp * 4) }
            let local = raw.truncatingRemainder(dividingBy: period)
            let epsilon = min(period * 1e-6, max(1e-12, raw.ulp * 4))
            return local + epsilon >= period ? 0 : local + epsilon
        }
    }
    case bone(root: UUID, span: Span)
    case audio(clip: UUID)
    case video(span: Span, playback: Playback)
    case note(span: Span, text: String)
    case mesh(span: Span, playback: Playback)

    var kind: Kind {
        switch self {
        case .bone: return .bone
        case .audio: return .audio
        case .video: return .video
        case .note: return .note
        case .mesh: return .mesh
        }
    }
    var span: Span? {
        switch self {
        case .bone(_, let span), .video(let span, _), .note(let span, _), .mesh(let span, _): return span
        case .audio: return nil // AudioArrangement owns trim, start, fades and mute.
        }
    }
    var playback: Playback? {
        switch self {
        case .video(_, let p), .mesh(_, let p): return p
        default: return nil
        }
    }
    @inline(never) var root: UUID? { if case .bone(let root, _) = self { return root }; return nil }
    @inline(never) var clip: UUID? { if case .audio(let clip) = self { return clip }; return nil }
    @inline(never) var text: String? { if case .note(_, let text) = self { return text }; return nil }

    static func validText(_ text: String) -> Bool {
        guard text.utf8.count <= 4096, (1...1024).contains(text.count),
              !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return false }
        return text.unicodeScalars.allSatisfy { scalar in
            scalar == "\n" || scalar == "\r" || scalar == "\t" || !CharacterSet.controlCharacters.contains(scalar)
        }
    }
    enum Problem: LocalizedError {
        case name, text, span, source, playback, duplicate, locked, attached, paired
        var errorDescription: String? {
            switch self {
            case .name: return "请填写不重复的图层名，长度 1–48 字（不超过 192 字节）。"
            case .text: return "请输入 1–1024 字的注记，可换行，不能包含控制符。"
            case .span: return "起止时间必须在工程内，结束晚于开始；音频不能超出可用原声长度。"
            case .source: return "请先选择有效的骨骼、混音片段、已导入的视频抽帧轨或三维投影轨。"
            case .playback: return "请输入 0.125–8 倍速度，源起点必须在素材时长内。"
            case .duplicate: return "这个对象已经有专用图层。"
            case .locked: return "工程引用中的轨道请先解除引用，或回到源工程编辑。"
            case .attached: return "该控制层下还有内容，请先移出子图层再解除。"
            case .paired: return "画面已配对原声。请在「电影片段」中同步重剪，或先在混音台移除原声片段。"
            }
        }
    }
    func validate(storage layer: Layer) throws {
        if let span, !span.valid { throw Problem.span }
        if let playback {
            if let cut = playback.window {
                guard kind == .video, let m = layer.mediaSamples, cut.valid(m) else { throw Problem.playback }
                try cut.soundStamp?.validate()
            }
            guard layer.kind == .switchLayer, let period = layer.stagePeriod,
                  (0.125...8.0).contains(playback.rate),
                  playback.clock?.valid != false,
                  playback.offset >= 0, playback.offset < period else { throw Problem.playback }
        } else if layer.kind != .group { throw Problem.source }
        switch self {
        case .note(_, let text): guard Self.validText(text) else { throw Problem.text }
        case .video: guard layer.mediaSamples != nil, layer.meshStage == nil else { throw Problem.source }
        case .mesh: guard layer.meshStage != nil, layer.mediaSamples == nil else { throw Problem.source }
        case .audio, .bone: break
        }
    }
}

extension Layer {
    // Serialized contract shared by frame-rate validation, range repetition,
    // and the optional exposure-sheet editor. Keep the core readers usable
    // without linking the entire editor/authoring implementation.
    static let celExposureTag = "animuse:cel-exposures"
    var isCelExposureTrack: Bool { kind == .switchLayer && tags.contains(Self.celExposureTag) }

    var stagePeriod: Double? {
        if let m = mediaSamples, (1...240).contains(m.fps), (1...240).contains(m.hold), (1...180).contains(m.count) {
            if let cut = stageLane?.playback?.window, cut.valid(m) {
                return m.frameClock.seconds((cut.last-cut.first+1) * m.hold)
            }
            return Double(m.count) * Double(m.hold) / m.frameClock.rate
        }
        if let m = meshStage, m.fps > 0 { return m.frameClock.seconds(m.frames) }
        return nil
    }
    func stageSwitchTime(at time: Double) -> Double {
        guard let lane = stageLane, let playback = lane.playback, let span = lane.span,
              let period = stagePeriod else { return time }
        let local = playback.sample(time, start: span.start, period: period)
        guard let cut = playback.window, let m = mediaSamples, cut.valid(m) else { return local }
        // Reverse *exposures*, not key values or the entire animation. Sampling
        // the upper endpoint directly would flash a frame beyond the out mark.
        let phase = local * m.frameClock.rate / Double(m.hold)
        let ordinal = min(cut.last-cut.first,max(0,Int(floor(min(180,phase) + 1e-8))))
        let index = cut.reverse ? cut.last-ordinal : cut.first+ordinal
        return m.frameClock.seconds(index*m.hold)
    }
    /// A visual snapshot never carries another project's audio files. Do not
    /// bind an imported clip to a coincidentally matching UUID on the host.
    mutating func remapStageLane(_ map: [UUID: UUID]) {
        if case .bone(let root, let span) = stageLane {
            stageLane = map[root].map { .bone(root: $0, span: span) }
        } else if stageLane?.kind == .audio { stageLane = nil }
        else if case .video(let span,var play) = stageLane, play.window?.sound != nil {
            play.window?.sound = nil; play.window?.soundStamp = nil; play.window?.pitchFrames = nil
            stageLane = .video(span:span,playback:play)
        }
    }
}


/// Alpha-only matte components. Inversion precedes the weight; hidden source
/// layers still supply silhouettes. A subtract/intersect first operand starts
/// with white, an additive one with black. Order is part of the document.
struct MaskStencil: Codable, Hashable {
    static let limit = 8
    enum Operation: String, CaseIterable, Codable {
        case add, subtract, intersect
        var label: String {
            switch self { case .add: return "添加"; case .subtract: return "减去"; case .intersect: return "相交" }
        }
    }
    var source: UUID
    var operation: Operation = .add
    var inverted: Bool = false
    var opacity: Double = 1
    /// nil on old projects and ordinary stencils. This affects sampling,
    /// never the independently visible artwork or another user's stencil.
    var excludeStrokes: Bool?
    /// Maximum alpha over the centre and eight adjacent canvas samples.
    /// Use the silhouette before inversion, opacity and stack operations.
    /// Optional so pre-expansion archives retain their old byte representation.
    var expandPixel: Bool?
    /// Sample the resolved alpha of this isolated subtree, not its raw art.
    /// The source root's eye controls display, never its matte contribution.
    var composited: Bool?
    /// A resolved layer can receive a complete second expression, not just
    /// intersecting factors. Derived on the render copy; never a file opcode.
    var beginsProduct: Bool = false
    private enum CodingKeys: String, CodingKey {
        case source, operation, inverted, opacity, excludeStrokes, expandPixel, composited
    }
    var shaderOperation: Float {
        let base: Float
        switch operation { case .add: base = 0; case .subtract: base = 1; case .intersect: base = 2 }
        return base + (beginsProduct ? 3 : 0)
    }

    /// Scalar callers already have sampled alpha for each source.
    static func coverage(_ entries: [MaskStencil], sample: (UUID) -> Double) -> Double {
        coverage(entries,at:.zero,pixelStep:0) { id,_ in sample(id) }
    }

    /// Hit-testing uses the same ordering as the renderer. The point is in
    /// projected world coordinates, so sample offsets precede unprojection.
    static func coverage(_ entries:[MaskStencil], at point:Vec2, pixelStep:Double,
                         sample:(UUID,Vec2) -> Double) -> Double {
        var product = 1.0
        var value: Double = entries.first?.operation == .add ? 0 : 1
        for e in entries {
            if e.beginsProduct {
                product *= value
                value = e.operation == .add ? 0 : 1
            }
            var alpha = sample(e.source,point)
            if e.expandPixel == true && pixelStep > 0 && alpha < 1 {
                for y in -1...1 {
                    for x in -1...1 where x != 0 || y != 0 {
                        let offset = Vec2(Double(x)*pixelStep,Double(y)*pixelStep)
                        alpha = max(alpha,sample(e.source,point + offset))
                    }
                }
            }
            let a = max(0,min(1,alpha))
            let w = (e.inverted ? 1 - a : a) * e.opacity
            switch e.operation {
            case .add: value += (1 - value) * w
            case .subtract: value *= 1 - w
            case .intersect: value *= w
            }
        }
        return product * value
    }
}

/// A live masking folder. Rules address direct children by ID; missing
/// entries (including future children) clip to the running alpha. A source
/// changes the accumulator for *subsequent* siblings, not earlier artwork.
/// Never persist expanded stencils: reorder, undo, animation and insertion
/// must all read the current document, not copies made when a rule was set.
struct MemberMask: Codable, Hashable {
    enum Seed: String, Codable, CaseIterable {
        case hide, reveal, stack
        var title: String {
            switch self { case .hide: return "隐藏全部"; case .reveal: return "显示全部"; case .stack: return "沿用组栈" }
        }
    }
    enum Role: String, Codable, CaseIterable {
        case skip, add, addHidden, subtract, replace, replaceHidden
        case groupAdd, groupAddHidden, groupSubtract, groupReplace, groupReplaceHidden
        case compositeAdd, compositeAddHidden, compositeSubtract, compositeReplace, compositeReplaceHidden
        var composited: Bool {
            switch self {
            case .compositeAdd,.compositeAddHidden,.compositeSubtract,.compositeReplace,.compositeReplaceHidden: return true
            default: return false
            }
        }
        var removes: Bool { self == .subtract || self == .groupSubtract || self == .compositeSubtract }
        var resets: Bool {
            switch self {
            case .replace,.replaceHidden,.groupReplace,.groupReplaceHidden,.compositeReplace,.compositeReplaceHidden: return true
            default: return false
            }
        }
        var silhouettes: Bool {
            switch self {
            case .groupAdd,.groupAddHidden,.groupSubtract,.groupReplace,.groupReplaceHidden: return true
            default: return false
            }
        }
        var title: String {
            switch self {
            case .skip: return "豁免"
            case .add: return "添加"
            case .addHidden: return "隐加"
            case .subtract: return "隐减"
            case .replace: return "重置添加"
            case .replaceHidden: return "重置隐加"
            case .groupAdd: return "组轮廓添加"
            case .groupAddHidden: return "组轮廓隐加"
            case .groupSubtract: return "组轮廓隐减"
            case .groupReplace: return "组轮廓重置添加"
            case .groupReplaceHidden: return "组轮廓重置隐加"
            case .compositeAdd: return "组合成添加"
            case .compositeAddHidden: return "组合成隐加"
            case .compositeSubtract: return "组合成隐减"
            case .compositeReplace: return "组合成重置添加"
            case .compositeReplaceHidden: return "组合成重置隐加"
            }
        }
        var draws: Bool {
            switch self {
            case .skip,.add,.replace,.groupAdd,.groupReplace,.compositeAdd,.compositeReplace: return true
            default: return false
            }
        }
    }
    struct Rule: Codable, Hashable {
        var child: UUID
        var role: Role
        var excludeStrokes: Bool?
        var expandPixel: Bool?
        var title: String {
            role.title + (excludeStrokes == true ? ":排除描边" : "") + (expandPixel == true ? ":外扩一像素" : "")
        }
    }
    var seed: Seed
    var rules: [Rule]
    var sources: [UUID] { rules.filter { $0.role != .skip }.map(\.child) }

    enum Problem: LocalizedError {
        case rules, seed, overlap, changed, receiver, silhouettes
        var errorDescription: String? {
            switch self {
            case .silhouettes: return "组轮廓需要直接下属的隔离组，包含 1 到 8 个无蒙版的矢量或普通 PNG 子层，不能嵌套其他组。"
            case .receiver: return "请选用顶层联动组和独立的顶层画稿，不能移动蒙版来源或专用图层。"
            case .rules: return "只能为隔离组内的直接子层各设一个角色，最多 64 个例外或来源。"
            case .seed: return "沿用组栈需要已有的组蒙版。"
            case .overlap: return "继承蒙版与本层蒙版组合过于复杂，或对象不支持蒙版。请减少累计来源、先重置或将该层设为豁免。"
            case .changed: return "联动蒙版设置没有变化。"
            }
        }
    }

    /// Multiplying A by B can reuse the standard stack without changing
    /// either document when B consists of factors (a leading add or
    /// intersect, followed by intersects and subtracts). Try both orders.
    /// Otherwise preserve the two expressions in separate accumulators.
    /// Example: (A union B) * (C union D) is NOT ((A union B) * C) union D.
    private static func product(_ a:[MaskStencil], _ b:[MaskStencil]) throws -> [MaskStencil] {
        if a.isEmpty { return b }
        if b.isEmpty { return a }
        guard a.count + b.count <= MaskStencil.limit else { throw Problem.overlap }
        func factors(_ items:[MaskStencil]) -> [MaskStencil]? {
            guard !items.dropFirst().contains(where:{ $0.operation == .add }) else { return nil }
            var result = items
            if result[0].operation == .add { result[0].operation = .intersect }
            return result
        }
        if let rhs = factors(b) { return a + rhs }
        if let lhs = factors(a) { return b + lhs }
        var local = b
        local[0].beginsProduct = true
        return a + local
    }

    private struct Clip {
        var black: Bool
        var stack: [MaskStencil]
    }

    /// Used by renderOrder and group spans, before depth placement. A
    /// pass-through subfolder inherits as one branch. Its first isolated
    /// descendant is clipped once after compositing, not once per leaf.
    static func resolve(_ sorted:[Layer]) throws -> [Layer] {
        guard sorted.contains(where:{ $0.memberMask != nil }) else { return sorted }
        var index = [UUID:Int](), children = [UUID:[Int]]()
        for (i,row) in sorted.enumerated() {
            guard index.updateValue(i,forKey:row.id) == nil else { throw Problem.rules }
            if let parent = row.parentID { children[parent,default:[]].append(i) }
        }
        var output = sorted
        var clips = [UUID:Clip]()
        let compositeSources = CompositeMaskGraph.sources(in:sorted)
        for (f,folder) in sorted.enumerated() {
            guard let policy = folder.memberMask else { continue }
            guard folder.kind == .group, folder.isolatedGroup == true,
                  policy.rules.count <= 64 else { throw Problem.rules }
            var roles = [UUID:Rule]()
            for rule in policy.rules {
                guard let slot = index[rule.child], sorted[slot].parentID == folder.id,
                      roles.updateValue(rule,forKey:rule.child) == nil else { throw Problem.rules }
                if rule.expandPixel == true && (rule.role == .skip || rule.role.silhouettes) {
                    throw Problem.rules
                }
                if rule.excludeStrokes == true && (rule.role == .skip || sorted[slot].kind != .vector) {
                    throw MaskStackEdit.Problem.fillOnly
                }
            }
            var state = Clip(black:policy.seed == .hide,stack:[])
            if policy.seed == .stack {
                guard !folder.maskStencils.isEmpty else { throw Problem.seed }
                state.stack = folder.maskStencils
                output[f].installMaskStack([]) // seed, not a second post-composite mask
            }
            for slot in children[folder.id] ?? [] {
                let layer = sorted[slot]
                guard let rule = roles[layer.id] else {
                    if state.black || !state.stack.isEmpty { clips[layer.id] = state }
                    continue
                }
                let role = rule.role
                if role == .skip { continue }
                // A silhouette folder is an explicit raw-source collection,
                // not a picture of its composited backdrop. Expand the actual
                // current children, preserving every source transform/alpha.
                let sources: [Int]
                if role.silhouettes {
                    guard layer.kind == .group, layer.isolatedGroup == true,
                          layer.maskLayerID == nil, layer.memberMask == nil,
                          !layer.hasVisualEffects, let rows = children[layer.id],
                          (1...MaskStencil.limit).contains(rows.count) else { throw Problem.silhouettes }
                    sources = rows
                } else { sources = [slot] }
                if !role.draws { output[slot].visible = false }
                if role.resets { state = Clip(black:true,stack:[]) }
                if role.composited {
                    guard CompositeMaskGraph.eligibleGroup(layer) else { throw CompositeMaskGraph.Problem.source }
                    if role.removes {
                        if !state.black {
                            state.stack.append(MaskStencil(source:layer.id,operation:.subtract,
                                                           expandPixel:rule.expandPixel,composited:true))
                        }
                    } else if state.black || !state.stack.isEmpty {
                        state.stack.append(MaskStencil(source:layer.id,expandPixel:rule.expandPixel,composited:true))
                        state.black = false
                    }
                    guard state.stack.count <= MaskStencil.limit else { throw Problem.overlap }
                    continue
                }
                for index in sources {
                    let source = sorted[index]
                    guard source.jointPatch == nil, source.stageLane == nil, !source.hasVisualEffects,
                          source.maskLayerID == nil, source.maskStack == nil,
                          (source.kind == .vector && source.art?.isEmpty == false) ||
                          (source.kind == .image && !source.hasCurvers && !source.bounds.isEmpty &&
                            source.assetID != nil && source.boundBoneIDs.count <= 1)
                    else { throw MaskStackEdit.Problem.source }
                    // A - (B union C) = A * (1-B) * (1-C), including
                    // partially transparent overlap. Reset only once per folder.
                    if role.removes {
                        if !state.black { state.stack.append(MaskStencil(source:source.id,operation:.subtract,excludeStrokes:rule.excludeStrokes,expandPixel:rule.expandPixel)) }
                    } else if state.black || !state.stack.isEmpty {
                        state.stack.append(MaskStencil(source:source.id,excludeStrokes:rule.excludeStrokes,expandPixel:rule.expandPixel))
                        state.black = false
                    }
                }
                guard state.stack.count <= MaskStencil.limit else { throw Problem.overlap }
            }
        }
        for i in output.indices where output[i].isRenderable || output[i].isolatedGroup == true {
            var cursor = output[i]
            var seen = Set([cursor.id])
            while let parent = cursor.parentID, let j = index[parent], seen.insert(parent).inserted {
                if sorted[j].isolatedGroup == true { break }
                cursor = sorted[j]
            }
            guard let clip = clips[cursor.id] else { continue }
            if clip.black { output[i].visible = false; continue }
            guard output[i].jointPatch == nil,
                  !clip.stack.contains(where:{ $0.source == output[i].id }) else { throw Problem.overlap }
            if output[i].kind == .particle {
                guard CompositeMaskGraph.eligibleParticle(output[i]),
                      clip.stack.contains(where:{ $0.composited == true }) ||
                      CompositeMaskGraph.hasSourceAncestor(of:output[i],sources:compositeSources,layer:{ index[$0].map { sorted[$0] } })
                else { throw CompositeMaskGraph.Problem.particle }
            }
            let result = try product(clip.stack,output[i].maskStencils)
            output[i].installMaskStack(result)
        }
        return output
    }
}

extension Layer {
    /// The original single-mask field remains populated so a previous reader
    /// sees the first matte. Explicitly replacing it discards the old stack.
    var maskStencils: [MaskStencil] {
        maskStack ?? maskLayerID.map { [MaskStencil(source:$0)] } ?? []
    }

    mutating func installMaskStack(_ entries: [MaskStencil]) {
        maskLayerID = entries.first?.source
        maskStack = entries.isEmpty ? nil : entries
    }

    mutating func remapStencils(_ transform: (UUID) -> UUID?) {
        if var policy = memberMask {
            policy.rules = policy.rules.compactMap { item in
                transform(item.child).map { MemberMask.Rule(child:$0,role:item.role,excludeStrokes:item.excludeStrokes,expandPixel:item.expandPixel) }
            }
            memberMask = policy
        }
        guard let entries = maskStack else {
            if let id = maskLayerID { maskLayerID = transform(id) }
            return
        }
        installMaskStack(entries.compactMap { old in
            guard let id = transform(old.source) else { return nil }
            var e = old; e.source = id; return e
        })
    }
}

/// Editor-only production information. Unlike internal layer tags, these
/// strings are never interpreted as rig, grouping, or compositing directives.
struct LayerProduction: Codable, Hashable {
    enum Color: String, Codable, Hashable, CaseIterable {
        case red, orange, yellow, green, cyan, blue, purple, pink, gray

        var title: String {
            switch self {
            case .red: return "红色"; case .orange: return "橙色"; case .yellow: return "黄色"
            case .green: return "绿色"; case .cyan: return "青色"; case .blue: return "蓝色"
            case .purple: return "紫色"; case .pink: return "粉色"; case .gray: return "灰色"
            }
        }
    }

    var tags: [String]
    var note: String
    var color: Color?

    static func folded(_ text: String) -> String {
        text.precomposedStringWithCanonicalMapping.folding(
            options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive],
            locale: Locale(identifier: "en_US_POSIX"))
    }

    private static func permits(_ string: String, newline: Bool = false) -> Bool {
        string.unicodeScalars.allSatisfy { (newline && $0.value == 10) || !CharacterSet.controlCharacters.contains($0) }
    }

    static func cleanedTags(_ tags: [String]) -> [String]? {
        guard tags.count <= 32, tags.allSatisfy({ $0.utf8.count <= 256 }) else { return nil }
        var seen = Set<String>()
        var result = [String]()
        for tag in tags {
            let c = tag.trimmingCharacters(in: .whitespacesAndNewlines).precomposedStringWithCanonicalMapping
            guard !c.isEmpty, c.count <= 32, permits(c),
                  !c.contains(","), !c.contains("，"), !c.contains(";"), !c.contains("；") else { return nil }
            if seen.insert(folded(c)).inserted { result.append(c) }
        }
        return result
    }

    static func cleanedNote(_ note: String) -> String? {
        guard note.utf8.count <= 8192 else { return nil }
        let c = note.replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
            .trimmingCharacters(in: .whitespacesAndNewlines).precomposedStringWithCanonicalMapping
        return c.count <= 1000 && permits(c, newline: true) ? c : nil
    }

    var valid: Bool {
        (!tags.isEmpty || !note.isEmpty || color != nil) &&
        Self.cleanedTags(tags) == tags && Self.cleanedNote(note) == note
    }
}

struct TimelineBlock: Codable, Hashable {
    struct Gate: Codable, Hashable {
        var time: Double
        var shown: Bool
    }
    var start: Double = 0
    var gates: [Gate] = []
    var optional: TimelineBlock? { start == 0 && gates.isEmpty ? nil : self }
    var valid: Bool {
        guard (0..<1_000_000).contains(start), gates.count <= 16384 else { return false }
        var previous = -1.0
        for gate in gates {
            guard (0..<1_000_000).contains(gate.time), gate.time - previous > 1e-9 else { return false }
            previous = gate.time
        }
        return true
    }
    func shown(at t: Double) -> Bool {
        guard t.nextUp >= start else { return false }
        var low = 0, high = gates.count
        while low < high {
            let mid = (low+high)/2
            if gates[mid].time <= t.nextUp { low = mid+1 } else { high = mid }
        }
        return low == 0 || gates[low-1].shown
    }
}

public struct Layer: Codable, Hashable, Identifiable {
    /// Only populated on the wire; see ReferencedLayers.
    fileprivate var encodedLayerReference: LocalLayerReference?
    public var id: UUID
    public var name: String
    public var kind: LayerKind
    public var parentID: UUID?
    public var order: Int
    public var visible: Bool
    public var assetID: UUID?
    public var art: VectorArt?
    public var childIDs: [UUID]
    public var pivot: Vec2
    public var bounds: Rect
    public var boundBoneIDs: [UUID] {
        didSet {
            // Whole-rig copies remap all UUIDs in order. Never silently
            // shift a surviving anchor onto a neighbour after bone removal.
            if boundBoneIDs.count != oldValue.count ||
                (hasPointRig && boundBoneIDs != oldValue && !Set(boundBoneIDs).isDisjoint(with: oldValue)) {
                clearPointRig()
            }
            if boundBoneIDs.isEmpty {
                smoothBindOffsets = nil
                pinOverlayCount = nil
            }
        }
    }
    public var bindingMode: BindingMode {
        didSet { if bindingMode != .smooth { clearPointRig() } }
    }
    /// The prefix is the Flexi set. Explicitly pinned bones may follow
    /// this range but must never influence flexible anchors implicitly.
    var flexibleBoneCount: Int?
    var hasPointRig: Bool {
        flexibleBoneCount != nil || art?.shapes.contains(where: { $0.pointRig != nil }) == true
    }
    mutating func clearPointRig() {
        guard hasPointRig else { return }
        flexibleBoneCount = nil
        if var drawing = art {
            for i in drawing.shapes.indices { drawing.shapes[i].pointRig = nil }
            art = drawing
        }
    }
    /// Captured inverse skin matrix for a nondestructive rigid offset bind.
    var rigidBindOffset: AffineTransform?
    /// Positional, like point-rig slots: a whole-rig UUID remap preserves
    /// the ordered palette. The optional pin suffix never consumes paint
    /// weights, nor can its indices shift an ordinary binding.
    var smoothBindOffsets: [AffineTransform]?
    static let maxOverlayPins = 16
    var pinOverlayCount: Int?
    var hasPoseOffsets: Bool { rigidBindOffset != nil || smoothBindOffsets != nil }
    var overlayPins: [UUID] { Array(boundBoneIDs.suffix(max(0,min(Layer.maxOverlayPins,pinOverlayCount ?? 0)))) }
    var skinBaseIDs: [UUID] { Array(boundBoneIDs.dropLast(max(0,min(Layer.maxOverlayPins,pinOverlayCount ?? 0)))) }
    var deformsBitmap: Bool { kind == .image && (pinOverlayCount != nil || boundBoneIDs.count > 1) }
    var samplesTextureMesh: Bool { (kind == .image || kind == .text) && (hasCurvers || deformsBitmap) }
    func isStaticRigBitmap(in p: Project) -> Bool {
        // A generated mesh frame or referenced movie sample can be replaced
        // on refresh, which would orphan the placement and painted mesh.
        if let parentID, let parent = p.layer(parentID),
           parent.mediaSamples != nil || parent.meshStage != nil { return false }
        guard kind == .image, sourceSample == nil, !tags.contains("animuse:mesh-frame"),
              !bounds.isEmpty, bounds.width <= 200_000, bounds.height <= 200_000,
              !hasVisualEffects, !hasCurvers, !hasPointRig, jointPatch == nil,
              let asset = p.assets.first(where:{ $0.id == assetID }) else { return false }
        return MaskStackEdit.validPNG(asset.pngBase64)
    }
    /// Subdivide the painted mesh by an integer factor so the old diagonals
    /// stay exact, even on a coarse, non-square bitmap grid. At most 24×24.
    var rasterSkinResolution: (columns: Int, rows: Int) {
        let source = meshSpec()
        let longest = max(source.columns,source.rows)
        let factor = max(1,min(24/longest, (16 + longest - 1)/longest))
        return (source.columns*factor,source.rows*factor)
    }
    func bindInverse(slot: Int) -> AffineTransform? {
        if let offsets = smoothBindOffsets, offsets.indices.contains(slot) { return offsets[slot] }
        return slot == 0 ? rigidBindOffset : nil
    }
    public var tags: [String]
    /// Local-only correspondence; never a path, file handle or approval.
    struct PSDImportStamp: Codable, Hashable {
        let batch: UUID
        let component: MediaIdentity
        var original: MediaIdentity?
        /// Stored source-to-canvas placement, not the user's current pose.
        /// Prior archives retain pixel refresh without this optional record.
        struct Registration: Codable, Hashable {
            let origin: Vec2
            let scale: Double
            var valid: Bool {
                scale.isFinite && scale > 0 && scale <= 1 && origin.x.isFinite && origin.y.isFinite &&
                abs(origin.x) < 3e9 && abs(origin.y) < 3e9
            }
        }
        var registration: Registration?
        var sourceIndex: Int?
        /// Independent of bounds, masks and parent. Used only to distinguish a
        /// genuinely absent source record from an incompatible revision of it.
        /// No source filenames, URLs, file handles or authorisation are stored.
        struct Record: Codable, Hashable {
            let source: MediaIdentity
            let named: Bool
            let primary: Bool
            let parent: MediaIdentity?
        }
        var record: Record?
    }
    var psdBinding: PSDImportStamp?
    /// A local, editable branch. Never a target for pixel refresh. The IDs
    /// only let later merges keep the branch beside the same surviving sibling.
    struct PSDArchive: Codable, Hashable {
        let batch: UUID
        let folder: UUID
    }
    var psdArchive: PSDArchive?
    var production: LayerProduction?
    /// Local animation samples at the output frame instead of the shutter ray.
    /// On the layer so copying/deleting a layer never leaves orphan camera IDs.
    var holdLocalShutter: Bool?
    /// Evaluate only the opacity cut at the output frame. The pose and camera
    /// still use the shutter ray time.
    var holdOpacityShutter: Bool?
    public var anim: LayerAnimation
    public var text: TextSpec?
    public var particle: ParticleSettings?
    public var effects: LayerEffects?
    /// Per-vertex weight overrides painted with the weight brush (grid vertex index → bone weights).
    public var weightOverrides: [Int: [UUID: Double]]?
    /// Compositing mode.
    public var blendMode: BlendMode?
    /// Absent on v1 documents: opacity is inherited per child unless explicitly isolated.
    var isolatedGroup: Bool?
    /// Optional child-only ordering, never a change to the group's own slot.
    var childPlaneOrder: ChildPlaneOrder?
    /// Opt-in geometry morph between compatible direct vector choices. The
    /// selector itself remains a discrete track, including in old documents.
    var switchChildInterpolation: Bool?
    var memberMask: MemberMask?
    /// Another renderable layer used as an alpha stencil for this one.
    public var maskLayerID: UUID? {
        didSet {
            maskStack = nil
            if maskLayerID == nil && memberMask?.seed == .stack { memberMask = nil }
        }
    }
    private(set) var maskStack: [MaskStencil]?
    /// On native material leaves only. The sole fill-only mask is the original, visible
    /// target layer UUID, never a name or separately stored copy of its silhouette.
    var followsMaterialSurface: Bool?
    var jointPatch: JointPatchSpec?
    /// Absolute camera distance in metres; nil inherits the nearest placed ancestor.
    public var planeDistance: Double?
    /// Optional piecewise-linear Z track in absolute project seconds.
    /// The static setting (including nil inheritance) remains untouched.
    var planeTravel: Track?
    /// Keyed Bézier geometry, independent of the layer transform. Nil on v1 projects.
    public var pointAnimation: VectorPointAnimation?
    /// Live stage-space path binding, separate from authored layer animation.
    var pathFollow: PathFollow?
    /// Straight bind axes + independent live deformation channels. Nil in v1 files.
    var curvers: [CurverTrack]?
    /// Optional native UV/shape cage, absent in all earlier documents.
    var warpCage: WarpCage?
    /// Dial-space sparse local offsets; not baked into time keys or rest geometry.
    var smartShapes: [SmartShapeTrack]?
    var smartChannels: [SmartChannelTrack]?
    /// A mesh track has normal project-native image children and an editable source.
    var meshStage: MeshStage?
    /// User-selected basename digest, not a filesystem path or an access grant.
    var portableLeaf: String?
    var externalMedia: MediaIdentity? {
        didSet { if oldValue != externalMedia { portableLeaf = nil } }
    }
    var mediaSamples: MediaSamples?
    var sourceSample: Int?
    var stageLane: StageLane?
    /// Absent on older documents. Key times stay in the project clock, so the
    /// channel list, exporter and graph all see the same moved keys.
    var timelineBlock: TimelineBlock?

    public init(id: UUID = UUID(), name: String, kind: LayerKind, parentID: UUID? = nil, order: Int = 0,
                visible: Bool = true, assetID: UUID? = nil, art: VectorArt? = nil, childIDs: [UUID] = [],
                pivot: Vec2 = .zero, bounds: Rect = .zero, boundBoneIDs: [UUID] = [],
                bindingMode: BindingMode = .smooth, tags: [String] = [], anim: LayerAnimation = LayerAnimation(),
                text: TextSpec? = nil, particle: ParticleSettings? = nil, effects: LayerEffects? = nil) {
        self.id = id; self.name = name; self.kind = kind; self.parentID = parentID; self.order = order
        self.visible = visible; self.assetID = assetID; self.art = art; self.childIDs = childIDs
        self.pivot = pivot; self.bounds = bounds; self.boundBoneIDs = boundBoneIDs
        self.bindingMode = bindingMode; self.tags = tags; self.anim = anim
        self.text = text; self.particle = particle; self.effects = effects
    }

    /// Mesh layout shared by the GPU cache and the weight brush so vertex indices mean the same thing.
    public func meshSpec() -> (bounds: Rect, columns: Int, rows: Int, cell: Double) {
        let cell: Double = (kind == .image || kind == .text) ? 56 : 20
        let b = bounds.insetBy(-effectSettings.padding, -effectSettings.padding)
        return (b, MeshBuilder.cellCount(for: b.width, targetCell: cell), MeshBuilder.cellCount(for: b.height, targetCell: cell), cell)
    }

    public var isRenderable: Bool { kind == .image || kind == .vector || kind == .text || kind == .particle }
    public var isContainer: Bool { (kind == .group && stageLane == nil) || kind == .switchLayer }
    public var effectSettings: LayerEffects { effects ?? LayerEffects() }

    /// Identity of the *visual content* (ignores animation, visibility and names) so the GPU cache
    /// is not rebuilt while the user is only keyframing.
    public var contentHash: Int {
        var hasher = Hasher()
        hasher.combine(kind)
        hasher.combine(assetID)
        hasher.combine(art)
        hasher.combine(bounds)
        hasher.combine(pivot)
        hasher.combine(boundBoneIDs)
        hasher.combine(bindingMode)
        hasher.combine(weightOverrides)
        hasher.combine(blendMode)
        return hasher.finalize()
    }
}

/// Local FK input links. Rotation keeps its original flat document keys;
/// position and scale can reuse that source or use their own delay and mix.
struct FKFollowSpec: Codable, Hashable {
    enum Axis: String, CaseIterable {
        case rotation, position, scale
        var title:String {
            switch self {
            case .rotation:return "旋转"
            case .position:return "平移"
            case .scale:return "缩放"
            }
        }
    }
    struct Link:Codable, Hashable {
        var source:UUID
        var frames:Int
        var mix:Double
        var isValid:Bool { (-48...96).contains(frames) && (0.01...1).contains(mix) }
    }

    var rotation: Link?
    var position: Link?
    var scale: Link?
    init() {}
    init(source:UUID,frames:Int,mix:Double) {
        rotation = Link(source:source,frames:frames,mix:mix)
    }
    // Backwards source access for inspectors of the original, rotation-only path.
    var frames:Int? { rotation?.frames }
    var mix:Double? { rotation?.mix }
    var source:UUID? { rotation?.source }

    subscript(_ axis: Axis) -> Link? {
        get {
            switch axis {
            case .rotation:return rotation
            case .position:return position
            case .scale:return scale
            }
        }
        set {
            switch axis {
            case .rotation:rotation = newValue
            case .position:position = newValue
            case .scale:scale = newValue
            }
        }
    }
    var isEmpty:Bool { rotation == nil && position == nil && scale == nil }
    var sources:[UUID] { Axis.allCases.compactMap { self[$0]?.source } }
    var isValid:Bool { !isEmpty && Axis.allCases.allSatisfy { self[$0]?.isValid != false } }
    func remap(_ resolve:(UUID)->UUID?) -> Self? {
        var result = self
        for axis in Axis.allCases {
            if var link = self[axis] {
                if let mapped = resolve(link.source) { link.source = mapped;result[axis] = link }
                else { result[axis] = nil }
            }
        }
        return result.isEmpty ? nil : result
    }
    enum CodingKeys:String,CodingKey { case source,frames,mix,position,scale }
    init(from decoder:Decoder) throws {
        let c=try decoder.container(keyedBy:CodingKeys.self)
        if c.contains(.source) || c.contains(.frames) || c.contains(.mix) {
            rotation = Link(source:try c.decode(UUID.self,forKey:.source),
                            frames:try c.decode(Int.self,forKey:.frames),
                            mix:try c.decode(Double.self,forKey:.mix))
        }
        position = try c.decodeIfPresent(Link.self,forKey:.position)
        scale = try c.decodeIfPresent(Link.self,forKey:.scale)
    }
    func encode(to encoder:Encoder) throws {
        var c=encoder.container(keyedBy:CodingKeys.self)
        if let r=rotation {
            try c.encode(r.source,forKey:.source)
            try c.encode(r.frames,forKey:.frames)
            try c.encode(r.mix,forKey:.mix)
        }
        try c.encodeIfPresent(position,forKey:.position)
        try c.encodeIfPresent(scale,forKey:.scale)
    }

    /// Memoized longest path in the union of the three input graphs. Detect
    /// even cross-channel feedback. Bound recursion before following untrusted
    /// links (a long valid-looking prefix must not exhaust the caller's stack).
    static func validateGraph(_ bones:[Bone]) throws {
        var links:[UUID:FKFollowSpec]=[:], ids=Set<UUID>()
        for b in bones {
            ids.insert(b.id)
            if let f=b.fkFollow { links[b.id]=f }
        }
        var depth=[UUID:Int](), active=Set<UUID>()
        func height(_ id:UUID, travelled:Int) throws -> Int {
            guard travelled <= 16, ids.contains(id) else { throw ProjectFile.ReadError.invalidFKFollow }
            if let answer = depth[id] { return answer }
            guard let f = links[id] else { return 0 }
            guard f.isValid, active.insert(id).inserted else { throw ProjectFile.ReadError.invalidFKFollow }
            defer { active.remove(id) }
            var longest = 0
            for src in f.sources {
                let child = try height(src,travelled:travelled+1)
                longest = max(longest,child+1)
                guard longest <= 16 else { throw ProjectFile.ReadError.invalidFKFollow }
            }
            depth[id] = longest
            return longest
        }
        for id in links.keys { _ = try height(id,travelled:0) }
    }
}
public struct Bone: Codable, Hashable, Identifiable {
    public var id: UUID
    public var name: String
    public var parentID: UUID?
    /// Head position in the parent's rest frame (origin = parent head, axes rotated by the parent's rest angle).
    public var head: Vec2
    public var length: Double
    /// Local rest orientation in degrees, relative to parent orientation.
    public var restAngle: Double
    /// +1 / -1 – preferred bend direction for two-bone IK.
    public var bendSign: Double
    var localPinRadius: Double? {
        let prefix = "local-rig:radius:"
        guard let r = tags.first(where:{ $0.hasPrefix(prefix) }),
              let radius = Double(r.dropFirst(prefix.count)), (8...2048).contains(radius) else { return nil }
        return radius
    }
    /// Optional editor label. Never use it as a rig identifier or animation target.
    var controlLabel: String?
    static func validControlLabel(_ label:String) -> Bool {
        (1...40).contains(label.count) && label.utf8.count <= 160 &&
        label == label.trimmingCharacters(in:.whitespacesAndNewlines) && label != "-" &&
        label.rangeOfCharacter(from:.controlCharacters.union(.newlines).union(.init(charactersIn:"/\\;；"))) == nil
    }
    public var colorHex: String
    public var tags: [String]
    public var anim: BoneAnimation
    /// When set, PhysicsBaker turns this bone into a damped spring (hair / tail follow-through).
    public var dynamics: BoneDynamics?
    /// Optional rotation limits relative to the rest pose.
    public var constraints: AngleConstraint?
    /// Bone-local width compensation driven by the evaluated longitudinal
    /// scale. Nil keeps legacy poses, keys and serialized files unchanged.
    var squashStretch: Double?
    /// Segment scale compensation. The scaled segment moves the child's
    /// head, but its length does not scale or shear the next segment.
    /// Nil retains ordinary inherited scale in old projects.
    var independentLength: Bool?
    /// When set, this bone's two-bone chain (parent + itself) aims at the target bone every frame (live IK, no bake).
    public var ikTargetID: UUID?
    /// Marks this bone as an IK handle: dragging it translates it instead of rotating.
    public var isIKTarget: Bool = false
    /// Nil = legacy two-bone solver, including all older project archives.
    var ikChain: IKChain?
    /// Separate from the immutable bind hierarchy, for skinned hand-offs.
    var parentCuts: [BoneParentCut]?
    /// Ignore this joint in every IK pass; authored FK still plays.
    var ikLocked: Bool?
    var fkFollow: FKFollowSpec?
    var smartChannels: [SmartChannelTrack]?

    public init(id: UUID = UUID(), name: String, parentID: UUID? = nil, head: Vec2 = .zero, length: Double = 60,
                restAngle: Double = 0, bendSign: Double = 1, colorHex: String = "#5AC8FA", tags: [String] = [], anim: BoneAnimation = BoneAnimation(), dynamics: BoneDynamics? = nil, constraints: AngleConstraint? = nil, ikTargetID: UUID? = nil, isIKTarget: Bool = false) {
        self.id = id; self.name = name; self.parentID = parentID; self.head = head; self.length = length
        self.restAngle = restAngle; self.bendSign = bendSign; self.colorHex = colorHex; self.tags = tags; self.anim = anim; self.dynamics = dynamics; self.constraints = constraints
        self.ikTargetID = ikTargetID; self.isIKTarget = isIKTarget
    }
}

/// Per-bone 2D area compensation. This does not extend an IK chain toward a
/// distant handle or synthesize any new animation tracks.
enum BoneSquashStretch {
    enum Problem: LocalizedError {
        case source, strength
        var errorDescription: String? {
            switch self {
            case .source: return "请选择本工程的一根骨骼，不支持 IK 手柄或外部引用骨骼。"
            case .strength: return "自动挤压拉伸的补偿强度必须在 0% 至 100% 之间。"
            }
        }
    }
    static func valid(_ strength: Double) -> Bool { strength.isFinite && (0...1).contains(strength) }
    static func width(_ authored: Vec2, strength: Double?) -> Vec2 {
        guard let strength, strength > 0, valid(strength),
              authored.x.isFinite, authored.y.isFinite else { return authored }
        // Preserve mirrored X/Y signs and any explicit Y track. Clamp only
        // the compensation's input to avoid a singularity near scale zero.
        let longitudinal = min(32, max(1.0/32, abs(authored.x)))
        if longitudinal == 1 { return authored }
        let width = authored.y * pow(longitudinal,-strength)
        return Vec2(authored.x,width.isFinite ? width : authored.y)
    }
}

extension Bone {
    /// Receives the same mixed FK/action/dial tracks used by pose evaluation.
    func sampledScale(at time: Double) -> Vec2 {
        BoneSquashStretch.width(Vec2(anim.scaleX.value(at:time),anim.scaleY.value(at:time)),strength:squashStretch)
    }
}

extension Project {
    mutating func setBoneSquashStretch(_ id: UUID, strength: Double?) throws {
        guard let i = boneIndex(id), !bones[i].isIKTarget,
              !linkedSceneList.contains(where:{ $0.bones.values.contains(id) }) else {
            throw BoneSquashStretch.Problem.source
        }
        if let strength, !BoneSquashStretch.valid(strength) { throw BoneSquashStretch.Problem.strength }
        bones[i].squashStretch = strength.flatMap { $0 > 0 ? $0 : nil }
    }
}

/// Exposure is an output treatment, not a track or an effect on a particular layer.
/// One revolution exposes one frame interval. The seed is deliberately bounded
/// to a JSON integer range that can be represented exactly by external planners.
struct FilmExposure: Codable, Hashable {
    static let pixelLimit = 9_437_184
    var angle: Double = 180
    var samples: Int = 8
    var grain: Double = 0.12
    var seed: Int = 23
    var phase: Double = 0
    enum Profile:String,Codable,Hashable {
        case triangle, sine
        var title:String { self == .triangle ? "三角" : "正弦" }
    }
    // nil uses the original box shutter and preserves old encodings.
    var profile: Profile? = nil
    /// Top-to-bottom sensor readout in frame units; negative scans upwards.
    /// Nil keeps the old global-shutter sample positions bit-for-bit.
    var readout: Double? = nil
    var scanTitle: String {
        guard let readout, readout != 0 else { return "全局快门" }
        return (readout > 0 ? "向下扫描 " : "向上扫描 ") + String(abs(readout)) + " 帧"
    }

    static func heldIDs(in p: Project) -> Set<UUID> {
        Set(p.layers.lazy.filter { $0.holdLocalShutter == true }.map(\.id))
    }

    static func editableLayers(in p: Project) -> [Layer] {
        let linked = Set(p.linkedSceneList.flatMap { $0.layers.values })
        return p.layers.filter { !linked.contains($0.id) && $0.sourceSample == nil &&
            !$0.tags.contains("animuse:mesh-frame") && $0.jointPatch == nil }
    }

    /// Only change local layers. A referenced source can already have a
    /// shutter hold; an unrelated edit must preserve it, not detach it.
    @discardableResult static func setHeld(_ ids: Set<UUID>, in p: inout Project) throws -> Bool {
        let edited = ids.symmetricDifference(heldIDs(in: p))
        guard !edited.isEmpty else { return false }
        guard edited.isSubset(of: Set(editableLayers(in: p).map(\.id))) else { throw Problem.layer }
        for i in p.layers.indices where edited.contains(p.layers[i].id) {
            let id = p.layers[i].id
            p.layers[i].holdLocalShutter = ids.contains(id) ? true : nil
        }
        return true
    }

    var active: Bool { angle > 0 || grain > 0 }

    enum Problem: LocalizedError {
        case invalid, time, frame, budget, layer
        var errorDescription: String? {
            switch self {
            case .invalid: return "快门角度应为 0…360°、采样 2…16、颗粒 0…1、种子 0…2147483647、相位 −0.5…0.5 帧。扫描仅用于非零角度，范围 −1…1 帧。"
            case .layer: return "请在源工程编辑引用层或选择可独立编辑的本地图层。"
            case .time: return "快门需要有效的时间、时长和帧率。"
            case .frame: return "无法取得完整的快门采样帧。"
            case .budget: return "快门和颗粒单帧最多支持 9,437,184 像素，请缩小输出尺寸。"
            }
        }
    }

    func validate() throws {
        guard (0...360).contains(angle), (2...16).contains(samples),
              (0...1).contains(grain), (0...2_147_483_647).contains(seed),
              (-0.5...0.5).contains(phase), (-1...1).contains(readout ?? 0),
              angle > 0 || (readout ?? 0) == 0 else { throw Problem.invalid }
    }

    @discardableResult func apply(to project: inout Project) throws -> Bool {
        try validate()
        let next: FilmExposure? = active ? self : nil
        guard project.camera.exposure != next else { return false }
        var candidate = project
        candidate.camera.exposure = next
        if candidate.camera.multiplane?.enabled == true,
           !CompositeMaskGraph.sources(in:candidate.layers).isEmpty {
            // The preview renderer samples clean snapshots; reject a
            // combination it cannot represent before storing the recipe.
            _ = try CompositeMaskGraph.plan(candidate)
        }
        project = candidate
        return true
    }
}

/// A non-destructive editorial camera window. All times are seconds; editing
/// snaps them to project frames and its render is independent of seek order.
struct SubjectCameraCue: Codable, Hashable, Identifiable {
    enum Mode: String, Codable, CaseIterable, Identifiable {
        case pan, frame
        var id: String { rawValue }
        var title: String { self == .pan ? "跟随，不改焦段" : "自动构图与推拉" }
    }
    var id: UUID
    var targets: [UUID]
    var start: Double
    var end: Double
    var mode: Mode
    var margin: Double
    var lookAhead: Double
    var smooth: Double
    var blend: Double
    /// Absent in legacy projects: those shots intentionally paused under a depth lens.
    /// Saving the shot in the editor (or approving a revised plan) opts it in.
    var tracksDepth: Bool? = nil

    enum Motion: String, Codable, CaseIterable, Identifiable {
        case steady, handheld, impact
        var id: String { rawValue }
        var title: String {
            switch self { case .steady: return "平稳"; case .handheld: return "手持"; case .impact: return "冲击" }
        }
        /// Continuous, deterministic camera noise: fractional frames (shutter
        /// samples), reverse seeking and stereo rendering use identical phase.
        func displacement(_ t: Double, duration: Double) -> Vec2 {
            guard t > 0, t < duration else { return .zero }
            let phase = t * 2 * Double.pi
            let release = min(1,(duration-t)*7)
            switch self {
            case .steady: return .zero
            case .handheld:
                let x = 0.68*sin(phase*1.31) + 0.32*sin(phase*3.83)
                let y = 0.61*sin(phase*1.73) + 0.39*sin(phase*4.37)
                let envelope: Double = min(1.0,t*7.0)*release
                return Vec2(x*envelope,y*envelope)
            case .impact:
                let envelope: Double = exp(-4*t)*release
                return Vec2(sin(phase*7.2)*envelope,sin(phase*9.1)*envelope)
            }
        }
    }
    var motion: Motion? = nil

    var numericOK: Bool {
        start.isFinite && end.isFinite && start >= 0 && end > start && end <= 86_400 &&
        (0.02...0.40).contains(margin) && (0...0.5).contains(lookAhead) &&
        (0...0.5).contains(smooth) && (0...0.8).contains(blend)
    }

    static func valid(_ windows: [Self], layers: Set<UUID>) -> Bool {
        let ids = windows.map(\.id)
        guard windows.count <= 24, Set(ids).count == ids.count else { return false }
        var boundary = 0.0
        for item in windows.sorted(by: { $0.start < $1.start }) {
            let targets = Set(item.targets)
            guard item.numericOK, item.start >= boundary - 1e-9,
                  (1...8).contains(targets.count), targets.count == item.targets.count,
                  targets.isSubset(of: layers) else { return false }
            boundary = item.end
        }
        return true
    }
}

public struct CameraAnimation: Codable, Hashable {
    var smartChannels: [SmartChannelTrack]?
    public var zoom = Track(defaultValue: 1)
    public var x = Track(defaultValue: 0)
    public var y = Track(defaultValue: 0)
    public var useTrackCenter = false
    /// Old projects omit the lens and use the exact flat rendering path.
    public var multiplane: MultiplaneCamera?
    /// Nil preserves both legacy camera JSON and the single-pass renderer.
    var exposure: FilmExposure?
    var subjectCues: [SubjectCameraCue]?
    // Set only on an offline sample copy. Never read this clock from a
    // document or write it to one, even if a render callback encodes it.
    var exposureFrameTime: Double?
    private enum CodingKeys: String, CodingKey {
        case smartChannels, zoom, x, y, useTrackCenter, multiplane, exposure, subjectCues
    }
    public init() {}
    public var isEmpty: Bool {
        let animatedFocus = multiplane?.enabled == true && (multiplane?.focus.isEmpty == false || multiplane?.photoDefocus?.irisStops?.isEmpty == false)
        let cameraMotion = multiplane?.enabled == true && multiplane?.camera3D?.enabled == true && multiplane?.camera3D?.animated == true
        return smartChannels == nil && zoom.isEmpty && x.isEmpty && y.isEmpty && !animatedFocus && !cameraMotion && (subjectCues?.isEmpty ?? true)
    }
}

public struct Asset: Codable, Hashable, Identifiable {
    public var id: UUID
    public var name: String
    public var pngBase64: String
    public init(id: UUID = UUID(), name: String, pngBase64: String) { self.id = id; self.name = name; self.pngBase64 = pngBase64 }
}

/// Editable source clips. The legacy Project.audio remains the *published*
/// soundtrack. Never send these filenames to an AI planner.
public struct AudioArrangement: Codable, Hashable {
    /// Synthesized stems have no file dependency. The descriptor, not an
    /// untrusted document's display name, determines the synthesis path.
    struct Score: Codable, Hashable {
        enum Kind: String, CaseIterable, Codable {
            case felt, strings, pulse, rain, surf
            var title: String {
                switch self {
                case .felt: return "柔音琴"
                case .strings: return "弦乐"
                case .pulse: return "低频脉冲"
                case .rain: return "雨幕"
                case .surf: return "海潮"
                }
            }
        }
        static let marker = "animuse-local-score.v1"
        var kind: Kind
        var bpm: Int
        var root: Int
        /// Number of underlying source frames, independent of trims/ripple.
        var frames: Int
        /// Fractional reduction at full side-chain activity, not a dB value.
        var duck: Double
        var valid: Bool {
            (36...200).contains(bpm) && (24...84).contains(root) &&
                (480...5_760_000).contains(frames) && (0...1).contains(duck)
        }
        var seconds: Double { Double(frames) / 48_000 }
        func makeClip(start: Double, gain: Double, pan: Double) -> Clip {
            let source = AudioTrack(fileName:Self.marker, displayName:"本机合成 · " + kind.title, duration:seconds)
            var clip = Clip(source:source,start:start,gain:gain,pan:pan,
                            fadeIn:min(seconds / 4,0.025),fadeOut:min(seconds / 4,0.22))
            clip.score = self
            return clip
        }
    }
    var fileClips: [Clip] { clips.filter { $0.score == nil } }

    /// No credentials, device data, captured samples, recording permission
    /// or file path is stored. An orphaned binding stays inert on deletion.
    struct Dial: Codable, Hashable {
        enum Input: String, Codable, CaseIterable {
            case level, leftX, leftY, rightX, rightY, leftTrigger, rightTrigger
            var title: String {
                switch self {
                case .level: return "音量"
                case .leftX: return "左杆横"
                case .leftY: return "左杆纵"
                case .rightX: return "右杆横"
                case .rightY: return "右杆纵"
                case .leftTrigger: return "左扳机"
                case .rightTrigger: return "右扳机"
                }
            }
        }
        enum Button: String, Codable, CaseIterable { case A, B, X, Y, LB, RB }
        var input: Input
        var bone: UUID
        var minimum: Double
        var maximum: Double
        var gain: Double
        var smoothing: Double
        /// dBFS for the microphone or 0...0.5 dead zone for a thumbstick.
        var threshold: Double
        var button: Button?
        var action: UUID?
        var valid: Bool {
            (-360...360).contains(minimum) && (-360...360).contains(maximum) && minimum != maximum &&
            (0.25...3).contains(gain) && (0...0.3).contains(smoothing) &&
            (input == .level ? ((-90 ... -15).contains(threshold) && button == nil)
                              : (0...0.5).contains(threshold)) && (button == nil) == (action == nil)
        }
    }

    /// Confirming an AI proposal only creates an editable line. Generating
    /// speech is a different, local user gesture, per line and provider.
    struct Line: Codable, Hashable, Identifiable {
        enum Voice: String, Codable { case system, mimo }
        var id = UUID()
        var voice: Voice
        var at: Double
        var text: String
        var valid: Bool {
            (0..<120).contains(at) && (1...160).contains(text.count) && text.utf8.count <= 512 &&
            text == text.trimmingCharacters(in:.whitespacesAndNewlines) &&
            text.rangeOfCharacter(from:.controlCharacters) == nil &&
            text.range(of:#"[\u202A-\u202E\u2066-\u2069]"#,options:.regularExpression) == nil
        }
    }

    public static let maximumClips = 64
    public static let maximumSourceDuration = 3600.0

    /// Key times are offsets into the original source, not the timeline,
    /// decoder block, or current trim. Moving or splitting a clip therefore
    /// preserves the exact curve (including the phase of a smooth segment).
    /// Empty automation is encoded as nil so legacy documents stay unchanged.
    struct Automation: Codable, Hashable {
        static let rate = 48_000.0
        static let maximumKeys = 2048  // per lane and clip
        enum Lane: String, CaseIterable, Hashable {
            case gain, pan
            var title: String { self == .gain ? "增益倍率" : "声像偏移" }
            var neutral: Double { self == .gain ? 1 : 0 }
            var range: ClosedRange<Double> { self == .gain ? 0...2 : -1...1 }
        }
        enum Curve: String, Codable, CaseIterable {
            case linear, smooth, hold
            var title: String {
                switch self {
                case .linear: return "线性"
                case .smooth: return "平滑"
                case .hold: return "保持"
                }
            }
        }
        struct Key: Codable, Hashable, Identifiable {
            var sample: Int
            var value: Double
            var curve: Curve   // outgoing segment
            var id: Int { sample }
        }
        enum Edit {
            case set(Key), move(from: Int, to: Int), remove(Int), clear
        }
        var gain: [Key] = []
        var pan: [Key] = []
        var isEmpty: Bool { gain.isEmpty && pan.isEmpty }
        func keys(_ lane: Lane) -> [Key] { lane == .gain ? gain : pan }

        /// The source end is legal as an anchor. Actual PCM is half-open.
        func valid(through end: Int) -> Bool {
            guard !isEmpty, end > 0 else { return false }
            for lane in Lane.allCases {
                let list = keys(lane)
                guard list.count <= Self.maximumKeys else { return false }
                var last = -1
                for key in list {
                    guard last < key.sample, key.sample <= end, lane.range.contains(key.value) else { return false }
                    last = key.sample
                }
            }
            return true
        }

        /// Linear time across a streamed render. A seek backwards resets
        /// traversal, and clipping never creates replacement control points.
        struct Cursor {
            private let keys: [Key]
            private let neutral: Double
            private var index = 0
            init(_ curve: Automation?, lane: Lane) {
                keys = curve?.keys(lane) ?? []
                neutral = lane.neutral
            }
            mutating func value(at sample: Int) -> Double {
                guard !keys.isEmpty else { return neutral }
                if sample < keys[index].sample { index = 0 }
                while index + 1 < keys.count && sample >= keys[index + 1].sample { index += 1 }
                let a = keys[index]
                guard sample > a.sample, index + 1 < keys.count, a.curve != .hold else { return a.value }
                let b = keys[index + 1]
                let t = Double(sample - a.sample) / Double(b.sample - a.sample)
                let u = a.curve == .smooth ? t*t*(3-2*t) : t
                return a.value + u * (b.value - a.value)
            }
        }
    }

    /// A bus has one stereo output into the master, never a second send
    /// or another bus. Fixed slots avoid changing the meaning of a reviewed
    /// command when another bus is removed. Clips bind to IDs, not slots.
    struct Bus: Codable, Hashable, Identifiable {
        static let limit = 8
        static let endSample = 120 * 48_000
        var id = UUID()
        var slot: Int
        var name: String
        var gain = 1.0
        var pan = 0.0
        var muted = false
        var solo = false
        /// Project sample clock. Clip moves, splits and source trims never
        /// move or duplicate the bus curve. Keys outside a short cut survive.
        var automation: Automation?

        static func validName(_ s: String) -> Bool {
            (1...32).contains(s.count) && s.utf8.count <= 96 &&
            s == s.trimmingCharacters(in:.whitespacesAndNewlines) &&
            s.rangeOfCharacter(from:.controlCharacters) == nil &&
            s.range(of:#"[/\\「」;；\u2028\u2029\u202A-\u202E\u2066-\u2069]"#,options:.regularExpression) == nil
        }
        var valid: Bool {
            (1...Self.limit).contains(slot) && Self.validName(name) &&
            (0...2).contains(gain) && (-1...1).contains(pan) &&
            automation?.valid(through:Self.endSample) != false
        }
        enum Change {
            case rename(String), gain(Double), pan(Double), muted(Bool), solo(Bool)
            case automate(Automation.Lane, Automation.Edit)
            case remove
        }
    }
    enum BusEdit {
        case create(slot:Int, name:String)
        case route(clip:UUID, to:UUID?)
        case update(UUID, Bus.Change)
    }
    var buses: [Bus]?
    var busList: [Bus] { buses ?? [] }
    var soloing: Bool { busList.contains(where:\.solo) }
    func bus(slot: Int) -> Bus? { busList.first { $0.slot == slot } }
    func bus(id: UUID?) -> Bus? { busList.first { $0.id == id } }
    var freeBusSlot: Int? { (1...Bus.limit).first { bus(slot:$0) == nil } }

    /// All failed transactions leave the stored mix (including dirty bit,
    /// original clips, IDs and published file reference) byte-for-byte intact.
    mutating func editBus(_ edit: BusEdit) throws {
        try validate()
        var draft = self
        var list = busList
        switch edit {
        case let .create(slot, name):
            guard list.count < Bus.limit else { throw Problem.invalidBus }
            list.append(Bus(slot:slot,name:name))
            list.sort { $0.slot < $1.slot }
        case let .route(id, target):
            guard let i = clips.firstIndex(where:{ $0.id == id }) else { throw Problem.missing }
            draft.clips[i].busID = target
        case let .update(id, change):
            guard let i = list.firstIndex(where:{ $0.id == id }) else { throw Problem.invalidBus }
            switch change {
            case .rename(let name): list[i].name = name
            case .gain(let v): list[i].gain = v
            case .pan(let v): list[i].pan = v
            case .muted(let v): list[i].muted = v
            case .solo(let v): list[i].solo = v
            case let .automate(lane, edit):
                list[i].automation = try Self.edited(list[i].automation,lane:lane,edit:edit,end:Bus.endSample)
            case .remove:
                list.remove(at:i)
                for j in clips.indices where clips[j].busID == id { draft.clips[j].busID = nil }
            }
        }
        draft.buses = list.isEmpty ? nil : list
        guard draft != self else { throw Problem.changed }
        try draft.validate()
        draft.needsRender = true
        self = draft
    }

    public struct Clip: Codable, Hashable, Identifiable {
        /// A cut in the middle of a fade keeps its original sample-domain
        /// envelope instead of restarting a fade on the second half. Explicit
        /// source/fade trims replace the envelope; pan/gain/mute do not.
        struct Envelope: Codable, Hashable {
            var origin: Int
            var count: Int
            var attack: Int
            var release: Int
            var valid: Bool {
                (1...172_800_000).contains(count) && (0..<count).contains(origin) &&
                (0...172_800_000).contains(attack) && (0...172_800_000).contains(release)
            }
        }
        var envelope: Envelope?
        /// Non-destructive time scale. Source trim, source length, fades and
        /// automation stay on the original 48 kHz clock. Nil is bit-exact old
        /// playback; a non-nil value is the *entire* output span in samples.
        var stretchedSamples: Int?
        var playbackLength: Double {
            stretchedSamples.map { Double($0)/Automation.rate } ?? length
        }
        var playbackEnd: Double {
            guard let n = stretchedSamples else { return start + length }
            return ((start * Automation.rate).rounded()+Double(n))/Automation.rate
        }
        var sourceFrames: Int { Int(exactly:(length * Automation.rate).rounded()) ?? 0 }
        var playbackFrames: Int { stretchedSamples ?? sourceFrames }
        func playbackOffset(sourceSeconds: Double) -> Double {
            guard let n = stretchedSamples, sourceFrames > 0 else { return sourceSeconds }
            return sourceSeconds * Double(n) / Double(sourceFrames)
        }
        static func validStretch(source: Int, output: Int) -> Bool {
            // 80 ms minimum; one bounded stereo scratch buffer, ≤ 60 s input.
            (3840...2_880_000).contains(source) && (3840...5_760_000).contains(output)
                && output != source && output * 2 >= source && output <= source * 2
        }
        var busID: UUID?
        var score: Score?
        var automation: Automation?
        var sourceEndSample: Int {
            guard source.duration > 0, source.duration <= AudioArrangement.maximumSourceDuration else { return 0 }
            return Int((source.duration * Automation.rate).rounded())
        }
        public var id: UUID
        public var source: AudioTrack
        public var start: Double
        public var gain: Double
        public var muted: Bool
        public var pan: Double
        public var trimIn: Double { didSet { if trimIn != oldValue { envelope = nil } } }
        public var length: Double { didSet { if length != oldValue { envelope = nil } } }
        public var fadeIn: Double { didSet { if fadeIn != oldValue { envelope = nil } } }
        public var fadeOut: Double { didSet { if fadeOut != oldValue { envelope = nil } } }

        public init(id: UUID = UUID(), source: AudioTrack, start: Double = 0, gain: Double = 1,
                    muted: Bool = false, pan: Double = 0, trimIn: Double = 0, length: Double? = nil,
                    fadeIn: Double = 0, fadeOut: Double = 0) {
            self.id = id
            self.source = source
            self.start = start
            self.gain = gain
            self.muted = muted
            self.pan = pan
            self.trimIn = trimIn
            self.length = length ?? (source.duration - trimIn)
            self.fadeIn = fadeIn
            self.fadeOut = fadeOut
        }
    }

    public enum Problem: LocalizedError {
        case invalidClip, invalidSource, missing, limit, empty, unpublished, duration, decoding, changed, invalidAutomation, invalidBus
        case stretch, stretchTrim
        public var errorDescription: String? {
            switch self {
            case .invalidClip: return "片段时间、音量、声像或淡入淡出无效。"
            case .stretch: return "请选择片内结束帧。源片段限 0.08–60 秒，新时长至少 0.08 秒且为原长的 0.5–2 倍。"
            case .stretchTrim: return "保调伸缩中，请先恢复原速再截取源片段或拆分。"
            case .invalidBus: return "请检查总线编号、路由、音量和名称。限 8 条总线，名称不重复，最多 32 个字。"
            case .invalidAutomation: return "请检查自动化键的采样、数值或重叠。每条曲线最多 2048 键。"
            case .invalidSource: return "音源无效或缺失，请从工程包重新导入。"
            case .missing: return "没有这个声音片段，请先在混音台添加音源。"
            case .limit: return "每个工程最多 \(AudioArrangement.maximumClips) 个声音片段，音源总计限 128 MiB。"
            case .empty: return "没有可听片段。请检查起点、静音和音量。"
            case .unpublished: return "请先加入当前音轨，可以静音保留原件，再应用混音。"
            case .duration: return "混音支持最长 120 秒的工程，音源最长 60 分钟。"
            case .decoding: return "音源不完整或格式不支持。请使用单声道或双声道音频。"
            case .changed: return "工程已改变，本次结果未写入。请重新混音。"
            }
        }
    }

    public var clips: [Clip]
    public var printedFileName: String?
    public var needsRender: Bool

    public init(clips: [Clip] = []) {
        self.clips = clips
        self.printedFileName = nil
        self.needsRender = true
    }

    public func validate() throws {
        guard clips.count <= Self.maximumClips else { throw Problem.limit }
        guard Set(clips.map(\.id)).count == clips.count else { throw Problem.invalidClip }
        if let buses {
            guard (1...Bus.limit).contains(buses.count), buses.allSatisfy(\.valid),
                  Set(buses.map(\.id)).count == buses.count,
                  Set(buses.map(\.slot)).count == buses.count,
                  buses.map(\.slot) == buses.map(\.slot).sorted(),
                  Set(buses.map { $0.name.lowercased() }).count == buses.count,
                  Set(buses.map(\.id)).isDisjoint(with:clips.map(\.id)) else { throw Problem.invalidBus }
        }
        guard clips.allSatisfy({ $0.busID == nil || bus(id:$0.busID) != nil }) else { throw Problem.invalidBus }
        if let file = printedFileName, !ProjectFile.isFileName(file) || file == Score.marker { throw Problem.invalidSource }
        for c in clips {
            if let score = c.score {
                guard score.valid, c.source.fileName == Score.marker, c.source.externalMedia == nil,
                      c.source.duration == score.seconds else { throw Problem.invalidSource }
            } else if c.source.fileName == Score.marker { throw Problem.invalidSource }
            guard ProjectFile.isFileName(c.source.fileName), c.source.fileName.utf8.count <= 255,
                  c.source.duration > 0, c.source.duration <= Self.maximumSourceDuration else {
                throw Problem.invalidSource
            }
            guard c.envelope?.valid != false, (0...Self.maximumSourceDuration).contains(c.start),
                  (0...2).contains(c.gain), (-1...1).contains(c.pan), c.trimIn >= 0,
                  c.length >= 1.0 / 48_000, c.trimIn + c.length <= c.source.duration + 1e-7,
                  (0...c.length).contains(c.fadeIn), (0...c.length).contains(c.fadeOut) else {
                throw Problem.invalidClip
            }
            if let n = c.stretchedSamples {
                guard Clip.validStretch(source:c.sourceFrames,output:n),
                      Int((c.trimIn * Automation.rate).rounded()) + c.sourceFrames <= c.sourceEndSample
                else { throw Problem.stretch }
            }
            if let e = c.envelope, e.origin + Int((c.length * 48_000).rounded()) > e.count {
                throw Problem.invalidClip
            }
            if c.automation?.valid(through: c.sourceEndSample) == false { throw Problem.invalidAutomation }
        }
    }

    /// A frame is an absolute exclusive boundary, NOT a duration. Round each
    /// endpoint independently at 48 kHz (essential for a 1001 frame clock).
    /// Passing nil restores the original speed without re-encoding or
    /// consulting the previous time-scale ratio. Never resize a paired stem.
    static func stretch(_ project: inout Project, clipID: UUID, untilFrame: Int?) throws {
        guard var mix = project.audioArrangement,
              let index = mix.clips.firstIndex(where:{ $0.id == clipID }) else { throw Problem.missing }
        try mix.validate()
        guard !project.layers.contains(where:{ $0.stageLane?.playback?.window?.sound == clipID })
        else { throw StageLane.Problem.paired }
        let clip = mix.clips[index]
        if let frame = untilFrame {
            let clock = project.frameClock
            guard project.duration > 0, project.duration <= 120,
                  let count = clock.count(seconds:project.duration), frame > 0, frame <= count else { throw Problem.stretch }
            let end = min(project.duration, clock.seconds(frame))
            let n = Int((end*Automation.rate).rounded()) - Int((clip.start*Automation.rate).rounded())
            mix.clips[index].stretchedSamples = n == clip.sourceFrames ? nil : n
        } else {
            mix.clips[index].stretchedSamples = nil
        }
        guard mix.clips[index] != clip else { throw Problem.changed }
        try mix.validate()
        mix.needsRender = true
        project.audioArrangement = mix
    }

    /// The UI and reviewed planner use the same UUID-bound transaction.
    /// An invalid edit cannot partially update the mix or dirty its master.
    mutating func automate(clipID: UUID, lane: Automation.Lane, edit: Automation.Edit) throws {
        try validate()
        guard let index = clips.firstIndex(where: { $0.id == clipID }) else { throw Problem.missing }
        clips[index].automation = try Self.edited(clips[index].automation,lane:lane,edit:edit,end:clips[index].sourceEndSample)
        needsRender = true
    }

    private static func edited(_ curve: Automation?, lane: Automation.Lane,
                               edit: Automation.Edit, end: Int) throws -> Automation? {
        var result = curve ?? Automation()
        var keys = result.keys(lane)
        switch edit {
        case .set(let key):
            if let old = keys.firstIndex(where: { $0.sample == key.sample }) { keys[old] = key }
            else { keys.append(key) }
        case .move(let from, let to):
            guard let i = keys.firstIndex(where: { $0.sample == from }),
                  !keys.contains(where: { $0.sample == to }) else { throw Problem.invalidAutomation }
            keys[i].sample = to
        case .remove(let sample):
            guard let i = keys.firstIndex(where: { $0.sample == sample }) else { throw Problem.invalidAutomation }
            keys.remove(at: i)
        case .clear: keys.removeAll()
        }
        keys.sort { $0.sample < $1.sample }
        guard keys != result.keys(lane) else { throw Problem.invalidAutomation }
        if lane == .gain { result.gain = keys } else { result.pan = keys }
        guard result.isEmpty || result.valid(through:end) else {
            throw Problem.invalidAutomation
        }
        return result.isEmpty ? nil : result
    }

    public func containsCurrentMaster(_ master: AudioTrack?) -> Bool {
        guard let master else { return true }
        return printedFileName == master.fileName || fileClips.contains { $0.source.fileName == master.fileName }
    }

    public func isPublished(in project: Project) -> Bool {
        guard !needsRender, let audio = project.audio, printedFileName == audio.fileName else { return false }
        return abs(audio.duration - project.duration) <= 1.0 / 48_000
    }

    /// Transactional, bounded capability shared by the editor and planner.
    /// A planner can only address an existing clip. No paths and no file I/O.
    public static func edit(_ project: inout Project, clipIndex: Int, start: Double? = nil,
                            gain: Double? = nil, muted: Bool? = nil, pan: Double? = nil,
                            trimIn: Double? = nil, length: Double? = nil,
                            fadeIn: Double? = nil, fadeOut: Double? = nil) throws {
        guard var arrangement = project.audioArrangement, arrangement.clips.indices.contains(clipIndex) else {
            throw Problem.missing
        }
        var clip = arrangement.clips[clipIndex]
        if clip.stretchedSamples != nil && (trimIn != nil || length != nil) { throw Problem.stretchTrim }
        if let start {
            guard start < project.duration else { throw Problem.invalidClip }
            clip.start = start
        }
        if let gain { clip.gain = gain }
        if let muted { clip.muted = muted }
        if let pan { clip.pan = pan }
        if let trimIn {
            clip.trimIn = trimIn
            if length == nil { clip.length = min(clip.length, clip.source.duration - trimIn) }
        }
        if let length { clip.length = length }
        if let fadeIn { clip.fadeIn = fadeIn }
        if let fadeOut { clip.fadeOut = fadeOut }
        guard arrangement.clips[clipIndex] != clip else { return }
        arrangement.clips[clipIndex] = clip
        arrangement.needsRender = true
        try arrangement.validate()
        project.audioArrangement = arrangement
    }
}

public struct AudioTrack: Codable, Hashable {
    /// User-selected basename digest, not a filesystem path or an access grant.
    var portableLeaf: String?
    var externalMedia: MediaIdentity? {
        didSet { if oldValue != externalMedia { portableLeaf = nil } }
    }
    public var fileName: String
    public var displayName: String
    public var duration: Double
    public init(fileName: String, displayName: String, duration: Double) {
        self.fileName = fileName; self.displayName = displayName; self.duration = duration
    }
}

/// Local, explicitly refreshed visual source. Maps are source ID → local ID.
/// The host stores ordinary renderable layers, not a URL to dereference at draw
/// time. Opening an old package offline must never require the source project.
public struct LinkedScene: Codable, Hashable, Identifiable {
    public var id = UUID()
    public var groupID = UUID()
    public var sourceID: String
    public var sourceName: String
    public var sourceLayerID: UUID?
    public var sourceLayerName: String?
    public var sourceModified: Date?
    /// Source and instances are stored in this same document. This optional
    /// discriminator is not an external identifier or a file-read grant.
    var sameDocumentRig: Bool?
    var isLiveRig: Bool { sameDocumentRig == true }
    static let liveRigLimit = 16
    static let linkedSceneLimit = 32
    static let liveRigPrefix = "animuse-local-rig-"
    public var layers: [UUID: UUID] = [:]
    public var bones: [UUID: UUID] = [:]
    public var assets: [UUID: UUID] = [:]
    public var smartBones: [UUID: UUID] = [:]
    public var rigs: [UUID: UUID] = [:]
    public var cuts: [UUID: UUID] = [:]
    /// The source IDs are document-local layer UUIDs in this reference, never
    /// filenames. Targets are independently editable host layers; the pair is
    /// one transaction. v1 files without mappings retain the old behavior.
    struct PlatePair: Codable, Hashable, Identifiable {
        var sourceSet: UUID
        var sourceLight: UUID
        var targetSet: UUID
        var targetLight: UUID
        var offset: Double
        var id: UUID { targetSet }
    }
    var platePairs: [PlatePair]?
    var plateList: [PlatePair] { platePairs ?? [] }
    enum InvalidPlates: LocalizedError {
        case mapping
        var errorDescription: String? { "布景灯光的来源、偏移、数量或目标映射无效。" }
    }

    /// A document can contain stale layer IDs after offline editing. Leave
    /// repairable orphans visible in the shelf; refuse ambiguous ownership,
    /// oversized lists and self-referential targets even on a cold decode.
    static func validatePlateMappings(_ links: [LinkedScene]) throws {
        guard links.contains(where:{ !$0.plateList.isEmpty }) else { return }
        guard links.count <= 32 else { throw InvalidPlates.mapping }
        let owned = Set(links.flatMap { $0.layers.values })
        var assigned = Set<UUID>()
        for link in links where !link.plateList.isEmpty {
            guard link.plateList.count <= 64, Set(link.layers.values).count == link.layers.count else {
                throw InvalidPlates.mapping
            }
            for pair in link.plateList {
                guard pair.sourceSet != pair.sourceLight, abs(pair.offset) <= 86400,
                      link.layers[pair.sourceSet] != nil, link.layers[pair.sourceLight] != nil,
                      !owned.contains(pair.targetSet), !owned.contains(pair.targetLight),
                      assigned.insert(pair.targetSet).inserted, assigned.insert(pair.targetLight).inserted
                else { throw InvalidPlates.mapping }
            }
        }
    }

    /// Local document snapshot; only channels inside the linked selection are retained.
    var actionPlayback: LinkedActionPlayback?
    /// Local graph manifest. Never treat this data as permission to open a file.
    /// A path uses instance IDs, not source IDs: two shots may reuse one cast.
    struct Dependency: Codable, Hashable, Identifiable {
        var path: [UUID]
        var sourceID: String
        var sourceName: String
        var scopeID: UUID?
        var scopeName: String?
        var modified: Date?
        var id: [UUID] { path }
        var depth: Int { path.count }
    }
    var dependencies: [Dependency]?
    var dependencyList: [Dependency] { dependencies ?? [] }
    var dependencyDepth: Int { dependencyList.map(\.depth).max() ?? 0 }

    /// The manifest is flat, bounded and parent before child, including JSON
    /// supplied by third parties. Host identity is supplied on attach/refresh.
    enum InvalidGraph: LocalizedError {
        case cycleOrSize
        var errorDescription: String? { "引用依赖存在循环、缺少父级或超出层数限制。" }
    }
    func validateDependencies(excluding host: String? = nil) throws {
        guard dependencyList.count <= 128 else { throw InvalidGraph.cycleOrSize }
        var root = Set([sourceID])
        if let host, !root.insert(host).inserted { throw InvalidGraph.cycleOrSize }
        var paths: [[UUID]: Set<String>] = [ []: root ]
        for item in dependencyList {
            guard (1...7).contains(item.depth), item.sourceID.utf8.count <= 255,
                  ProjectFile.isFileName(item.sourceID), paths[item.path] == nil,
                  var chain = paths[Array(item.path.dropLast())],
                  chain.insert(item.sourceID).inserted else { throw InvalidGraph.cycleOrSize }
            paths[item.path] = chain
        }
    }

    /// Explicit instance-owned channels, addressed by original bone ID.
    /// Nil preserves the saved shape and wire format for older references.
    struct RigBoneChannel: Codable, Hashable {
        var source: UUID
        var channel: BoneProperty
        var track: Track
    }
    var rigBoneChannels: [RigBoneChannel]?
    var rigBoneChannelList: [RigBoneChannel] { rigBoneChannels ?? [] }
    struct RigLayerChannel: Codable, Hashable {
        var source: UUID
        var channel: LayerProperty
        var track: Track
    }
    var rigLayerChannels: [RigLayerChannel]?
    var rigLayerChannelList: [RigLayerChannel] { rigLayerChannels ?? [] }
    struct RigStepKey<Value: Codable & Hashable>: Codable, Hashable, Identifiable {
        var id: UUID = UUID()
        var time: Double
        var value: Value
    }
    struct RigStepChannel<Value: Codable & Hashable>: Codable, Hashable {
        var source: UUID
        var keys: [RigStepKey<Value>]
    }
    var rigVisibilityChannels: [RigStepChannel<Bool>]?
    var rigDrawingChannels: [RigStepChannel<UUID>]?
    var rigVisibilityChannelList: [RigStepChannel<Bool>] { rigVisibilityChannels ?? [] }
    var rigDrawingChannelList: [RigStepChannel<UUID>] { rigDrawingChannels ?? [] }
    /// Private relative anchor and Bézier handle controls. The contour witness uses ordered
    /// original rest endpoints, not array offsets or sampled positions.
    struct RigPointOverride: Codable, Hashable, Identifiable {
        var id = UUID()
        let source: UUID
        let address: LinkedScenes.RigPointAddress
        /// Legacy static offset, or the value before the first animated key.
        var delta: Vec2
        var keys: [RigStepKey<Vec2>]?
    }
    var rigPointOverrides: [RigPointOverride]?
    var rigPointOverrideList: [RigPointOverride] { rigPointOverrides ?? [] }
    static let rigChannelLimit = 128
    static let rigChannelKeyLimit = 1024

    /// Fingerprints of the *source*, not of local overrides, per editable channel.
    var baseline: [String: UInt64] = [:]
    static let stackTag = "animuse:visual-stack"
    var ownerTag: String { "animuse:linked:" + id.uuidString }

    enum LiveRigFailure: LocalizedError {
        case source, conflict, limit, invalid, changed, channelValue, channelRemoved, drawing, point, pointIdentity, pointTiming, scalarSeams, relativeSeams
        var errorDescription: String? {
            switch self {
            case .source: return "请选择含已绑定画稿的顶层角色组，或仅引用一个骨架根组的已载入工程引用。不能从另一个表演实例创建引用。"
            case .conflict: return "角色包含组外或未支持的依赖，或修改会破坏实时引用。保留原画面；要独立修改请先解除引用。"
            case .limit: return "每个工程最多 \(LinkedScene.liveRigLimit) 个实时角色引用、共 \(LinkedScene.linkedSceneLimit) 个工程及角色引用；单个角色限 128 层、128 根骨骼。"
            case .invalid: return "实时角色引用的所有权、来源或层级无效，未读取外部工程。"
            case .changed: return "实时角色引用已改变，请重新选择。"
            case .channelValue: return "请选择片长内的帧号、有效来源和原生范围内的数值。单轨最多 1024 键，单个实例最多 128 条本地轨。"
            case .channelRemoved: return "这次编辑会移除含本地轨道的来源骨骼、图层或正在使用的原稿。请先让该轨恢复跟随，或解除角色引用。"
            case .drawing: return "请选择来源普通切换组的直接子图层；不能用外部工程、列表索引或引用副本。"
            case .point: return "请选择原层中可唯一定位的锚点或贝塞尔控制柄。每轴限 ±4096 像素，不支持共用节点和混合蒙皮。"
            case .relativeSeams: return "请选择同源图层或兼容骨架的私有轨。所选各轴起止均需有实键，位移、旋转和不透明度总变化相同，缩放总倍率相同。新值不能越界。"
            case .scalarSeams: return "保留段外需要双方同一私有轴在起止帧各有实键，且起点值和终点值分别相同。不会改为整轴替换。"
            case .pointTiming: return "节点已有动画或来源缓动无法无损分割。请编辑对应帧、恢复跟随，或先切换来源分段为线性。"
            case .pointIdentity: return "无法定位原轮廓，或所选控制柄的曲线段已改变。请先让实例节点恢复跟随，或解除引用，再编辑来源。"
            }
        }
    }

    // Every private scalar segment stays within its authored endpoints.
    // No overshooting curves, custom tangents or procedural motion.
    static let rigInterpolations:[Easing] = [.linear,.easeIn,.easeOut,.easeInOut,.segmentSmooth,.segmentStep]
    static func rigInterpolationTitle(_ curve:Easing) -> String {
        switch curve {
        case .linear: return "线性"
        case .easeIn: return "缓入"
        case .easeOut: return "缓出"
        case .easeInOut: return "缓入缓出"
        case .segmentSmooth: return "平滑"
        case .segmentStep: return "保持"
        default: return curve.displayName
        }
    }

    private static func validateRigOverride(_ track:Track, range:ClosedRange<Double>) throws {
        guard !track.isEmpty, track.keys.count <= rigChannelKeyLimit, !track.isDiscrete,
              track.modifier == nil, !track.isMuted, track.defaultValue.isFinite,
              track.noiseClockOffset == nil, Set(track.keys.map(\.id)).count == track.keys.count
        else { throw LiveRigFailure.channelValue }
        var previous = -1.0
        for key in track.keys {
            guard (0..<1_000_000).contains(key.time), key.time > previous + 1e-8,
                  range.contains(key.value), rigInterpolations.contains(key.easing), key.motion == nil,
                  key.cp1 == nil, key.cp2 == nil
            else { throw LiveRigFailure.channelValue }
            // Time-line ripple may cut a nonlinear segment into two windows.
            if let w = key.curveWindow {
                guard key.easing != .linear, key.easing != .segmentStep,
                      w.x >= 0, w.x < w.y, w.y <= 1,
                      key.baseCurve(w.y) - key.baseCurve(w.x) > 1e-9
                else { throw LiveRigFailure.channelValue }
            }
            previous = key.time
        }
    }

    private static func validateRigSteps<Value>(_ keys:[RigStepKey<Value>]) throws {
        guard (1...rigChannelKeyLimit).contains(keys.count), Set(keys.map(\.id)).count == keys.count
        else { throw LiveRigFailure.channelValue }
        var previous = -1.0
        for key in keys {
            guard (0..<1_000_000).contains(key.time), key.time > previous + 1e-8
            else { throw LiveRigFailure.channelValue }
            previous = key.time
        }
    }

    /// A selected, already materialized file reference may feed private
    /// performance instances. Its UI wrapper identifies the selection, but
    /// the mapped artwork root is the only source. No paths or file reads.
    func savedRigRoot(in p:Project) -> UUID? {
        guard !isLiveRig, !sourceID.hasPrefix(Self.liveRigPrefix), dependencyList.isEmpty,
              let original = sourceLayerID, let root = layers[original], !bones.isEmpty,
              layers.count <= 128, bones.count <= 128,
              let shelf = p.layer(groupID), shelf.parentID == nil, shelf.kind == .group,
              shelf.childIDs == [root], shelf.tags.contains(Self.stackTag), shelf.tags.contains(ownerTag),
              let actor = p.layer(root), actor.parentID == groupID, actor.kind == .group,
              actor.tags.contains(ownerTag), !actor.childIDs.isEmpty else { return nil }
        return root
    }

    func hasShotPerformances(in p:Project) -> Bool {
        guard !isLiveRig, let original = sourceLayerID, let root = layers[original] else { return false }
        return p.liveRigReferences.contains { $0.sourceLayerID == root }
    }

    /// Cold decode and every scoped edit share a cheap structural gate.
    /// Allow source topology to change before the transaction refresh, but
    /// never accept a source owned by another live instance, malformed mapping or
    /// a same-document value masquerading as permission for file access.
    static func validateLiveRigMetadata(in p:Project) throws {
        let all = p.linkedSceneList
        let local = p.liveRigReferences
        guard !local.isEmpty || all.contains(where:{
            $0.sourceID.hasPrefix(liveRigPrefix) || $0.rigBoneChannels != nil || $0.rigLayerChannels != nil ||
                $0.rigVisibilityChannels != nil || $0.rigDrawingChannels != nil || $0.rigPointOverrides != nil
        }) else { return }
        guard local.count <= liveRigLimit, all.count <= linkedSceneLimit,
              Set(all.map(\.id)).count == all.count,
              Set(all.map(\.groupID)).count == all.count,
              p.fileLinkedSceneList.allSatisfy({ !$0.sourceID.hasPrefix(liveRigPrefix) && $0.rigBoneChannels == nil && $0.rigLayerChannels == nil &&
                  $0.rigVisibilityChannels == nil && $0.rigDrawingChannels == nil && $0.rigPointOverrides == nil &&
                  $0.dependencyList.allSatisfy { !$0.sourceID.hasPrefix(liveRigPrefix) } })
        else { throw LiveRigFailure.invalid }
        let owned = Set(all.flatMap { [$0.groupID] + Array($0.layers.values) })
        let rows = Dictionary(uniqueKeysWithValues:p.layers.map { ($0.id,$0) })
        let skeleton = Dictionary(uniqueKeysWithValues:p.bones.map { ($0.id,$0) })
        let assets = Set(p.assets.map(\.id))
        var takenLayers = Set(p.fileLinkedSceneList.flatMap { Array($0.layers.values) })
        var takenBones = Set(p.fileLinkedSceneList.flatMap { Array($0.bones.values) })
        var takenAssets = Set(p.fileLinkedSceneList.flatMap { Array($0.assets.values) })
        let allCopies = Set(all.flatMap { Array($0.bones.values) })
        let privateArt = p.liveRigReadOnlyLayers, privateSkeleton = p.liveRigReadOnlyBones
        let privateControls = Set(local.flatMap { Array($0.smartBones.values) })
        // Copy-local animation would silently override shared virtual playback
        // when Pose samples host actions and Smart Bones after the reference.
        guard p.actionList.allSatisfy({
            privateArt.isDisjoint(with:$0.layers.keys) && privateSkeleton.isDisjoint(with:$0.bones.keys)
        }), p.smartBoneList.allSatisfy({ driver in
            privateControls.contains(driver.id) || driver.targets.allSatisfy { channel in
                channel.kind == .boneRotation ? !privateSkeleton.contains(channel.targetID) :
                    !privateArt.contains(channel.targetID)
            }
        }) else { throw LiveRigFailure.conflict }
        for edge in local {
            guard let root = edge.sourceLayerID, let source = rows[root], source.kind == .group
            else { throw LiveRigFailure.invalid }
            if let parent = source.parentID {
                // Only one file owner may supply the local source namespace.
                // Never accept a live copy, a second file's bones, a nested
                // sub-selection or stale IDs after a destructive replacement.
                guard let shelf = p.fileLinkedSceneList.first(where:{ $0.groupID == parent }),
                      shelf.savedRigRoot(in:p) == root,
                      Set(edge.layers.keys).isSubset(of:shelf.layers.values),
                      Set(edge.bones.keys).isSubset(of:shelf.bones.values),
                      Set(edge.assets.keys).isSubset(of:shelf.assets.values),
                      edge.layers.keys.allSatisfy({ rows[$0]?.tags.contains(shelf.ownerTag) == true }),
                      edge.bones.keys.allSatisfy({ skeleton[$0]?.tags.contains(shelf.ownerTag) == true })
                else { throw LiveRigFailure.conflict }
            } else {
                guard !owned.contains(root), Set(edge.layers.keys).isDisjoint(with:owned),
                      Set(edge.bones.keys).isDisjoint(with:allCopies)
                else { throw LiveRigFailure.invalid }
            }
            guard edge.sourceID == liveRigPrefix + root.uuidString,
                  edge.sourceModified == nil, edge.dependencies == nil, edge.platePairs == nil,
                  let wrapper = rows[edge.groupID], wrapper.kind == .group, wrapper.parentID == nil,
                  wrapper.tags.contains(stackTag), wrapper.tags.contains(edge.ownerTag),
                  let child = edge.layers[root], wrapper.childIDs == [child],
                  edge.layers.count <= 128, (1...128).contains(edge.bones.count),
                  Set(edge.layers.values).count == edge.layers.count,
                  Set(edge.bones.values).count == edge.bones.count,
                  Set(edge.assets.values).count == edge.assets.count,
                  Set(edge.assets.values).isSubset(of:assets) else { throw LiveRigFailure.invalid }

            let boneOverrides = edge.rigBoneChannelList, layerOverrides = edge.rigLayerChannelList
            let visOverrides = edge.rigVisibilityChannelList, drawingOverrides = edge.rigDrawingChannelList
            let pointOverrides = edge.rigPointOverrideList
            let scalarKeys = boneOverrides.reduce(0,{ $0 + $1.track.keys.count }) +
                layerOverrides.reduce(0,{ $0 + $1.track.keys.count })
            let steppedKeys = visOverrides.reduce(0,{ $0 + $1.keys.count }) +
                drawingOverrides.reduce(0,{ $0 + $1.keys.count })
            guard boneOverrides.count + layerOverrides.count + visOverrides.count + drawingOverrides.count +
                    pointOverrides.count <= rigChannelLimit,
                  scalarKeys + steppedKeys + pointOverrides.reduce(0, { $0 + ($1.keys?.count ?? 1) }) <= 8192,
                  pointOverrides.count <= 32, pointOverrides.reduce(0, { $0 + $1.address.contour.count }) <= 4096,
                  Set(pointOverrides.map(\.id)).count == pointOverrides.count
            else { throw LiveRigFailure.channelValue }
            for row in pointOverrides {
                if let keys = row.keys { try validateRigSteps(keys) }
            }
            for (id, controls) in Dictionary(grouping:pointOverrides,by:\.source) {
                guard edge.layers[id] != nil, let original = rows[id] else { throw LiveRigFailure.channelRemoved }
                _ = try LinkedScenes.resolveRigPointControls(controls, layer:original)
            }
            var authoredBones: [UUID:Set<BoneProperty>] = [:]
            for row in boneOverrides {
                guard edge.bones[row.source] != nil, authoredBones[row.source,default:[]].insert(row.channel).inserted
                else { throw LiveRigFailure.channelValue }
                try validateRigOverride(row.track,range:row.channel.range)
            }
            var authoredLayers: [UUID:Set<LayerProperty>] = [:]
            for row in layerOverrides {
                guard edge.layers[row.source] != nil, authoredLayers[row.source,default:[]].insert(row.channel).inserted
                else { throw LiveRigFailure.channelValue }
                try validateRigOverride(row.track,range:row.channel.rigOverrideRange)
            }

            var visLayers = Set<UUID>(), drawingLayers = Set<UUID>()
            for row in visOverrides {
                guard edge.layers[row.source] != nil, visLayers.insert(row.source).inserted
                else { throw LiveRigFailure.channelValue }
                try validateRigSteps(row.keys)
            }
            for row in drawingOverrides {
                guard let mapped = edge.layers[row.source], let owner = rows[mapped],
                      VectorSwitchInterpolation.ordinary(owner), drawingLayers.insert(row.source).inserted,
                      row.keys.allSatisfy({ key in
                          guard let child = edge.layers[key.value] else { return false }
                          return owner.childIDs.contains(child) && rows[child]?.parentID == mapped
                      }) else { throw LiveRigFailure.drawing }
                try validateRigSteps(row.keys)
            }

            // A cached graph can lag an edit, but only inside its own static
            // namespace. Validate both parent and child edges before walking.
            let copies = Set(edge.layers.values), copiesBones = Set(edge.bones.values)
            let copiesAssets = Set(edge.assets.values)
            guard !copies.contains(wrapper.id), takenLayers.isDisjoint(with:copies),
                  takenBones.isDisjoint(with:copiesBones), takenAssets.isDisjoint(with:copiesAssets)
            else { throw LiveRigFailure.invalid }
            takenLayers.formUnion(copies); takenBones.formUnion(copiesBones); takenAssets.formUnion(copiesAssets)
            var todo = [child], seen = Set<UUID>()
            while let id = todo.popLast() {
                guard copies.contains(id), seen.insert(id).inserted,
                      let l = rows[id], l.tags.contains(edge.ownerTag),
                      id != child || l.parentID == wrapper.id,
                      l.childIDs.allSatisfy({ rows[$0]?.parentID == id })
                else { throw LiveRigFailure.invalid }
                todo += l.childIDs
            }
            guard seen == copies else { throw LiveRigFailure.invalid }
            var resolved = Set<UUID>()
            for id in copiesBones where !resolved.contains(id) {
                var path = Set<UUID>(), cursor:UUID? = id
                while let current = cursor, !resolved.contains(current) {
                    guard copiesBones.contains(current), path.insert(current).inserted,
                          let bone = skeleton[current], bone.tags.contains(edge.ownerTag)
                    else { throw LiveRigFailure.invalid }
                    cursor = bone.parentID
                }
                resolved.formUnion(path)
            }
        }
    }
}

/// Static "eye" flags, never evaluated opacity, switch choices or keyframes.
/// UUIDs survive layer renames, sibling reordering and source refreshes.
public struct LayerComp: Codable, Hashable, Identifiable {
    public let id: UUID
    public var name: String
    public var visibility: [UUID: Bool]
    static let maxCount = 64
    static let maxLayers = 32_768

    static func cleanName(_ input: String) -> String? {
        let text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard (1...80).contains(text.count), text.utf8.count <= 512,
              text.rangeOfCharacter(from: .controlCharacters) == nil else { return nil }
        return text
    }

    static func nameKey(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .widthInsensitive], locale: Locale(identifier: "en_US_POSIX"))
    }
}

/// The archive validator and render-only targets must be able to reject
/// malformed rig bindings without importing the reference editor, file
/// library or layer editing operations. Mutation lives in LinkedScenes.swift.
enum LinkedScenes {
    typealias RigFailure = LinkedScene.LiveRigFailure

    struct RigPointAddress: Codable, Hashable {
        enum Kind: String, Codable { case move, line, quad, cubic, close }
        struct Knot: Codable, Hashable {
            let kind: Kind
            let endpoint: Vec2?
            init(_ command: PathCommand) {
                switch command {
                case .move(let p): kind = .move; endpoint = p
                case .line(let p): kind = .line; endpoint = p
                case .quad(_, let p): kind = .quad; endpoint = p
                case .cubic(_, _, let p): kind = .cubic; endpoint = p
                case .close: kind = .close; endpoint = nil
                }
            }
            var isSegment: Bool { kind != .move && kind != .close }
        }
        let contour: [Knot]

        /// Anchors keep their legacy endpoint encoding. A handle belongs to
        /// a directed segment *of the immutable witness*, not a current
        /// command index or a control coordinate (the artist can move it).
        /// Never encode a fallback anchor: older builds must reject a handle
        /// document rather than silently deform its endpoint.
        enum Target: Hashable {
            case anchor(Vec2), controlIn(Int), controlOut(Int)
            var role:PointRef.Role {
                switch self {
                case .anchor: return .anchor
                case .controlIn: return .controlIn
                case .controlOut: return .controlOut
                }
            }
        }
        let target:Target

        init(contour:[Knot], target:Target) {
            self.contour = contour; self.target = target
        }

        private enum CodingKeys:String,CodingKey { case contour, anchor, controlIn, controlOut }
        init(from decoder:Decoder) throws {
            let c = try decoder.container(keyedBy:CodingKeys.self)
            contour = try c.decode([Knot].self,forKey:.contour)
            switch (c.contains(.anchor), c.contains(.controlIn), c.contains(.controlOut)) {
            case (true,false,false): target = .anchor(try c.decode(Vec2.self,forKey:.anchor))
            case (false,true,false): target = .controlIn(try c.decode(Int.self,forKey:.controlIn))
            case (false,false,true): target = .controlOut(try c.decode(Int.self,forKey:.controlOut))
            default: throw RigFailure.pointIdentity
            }
            guard valid else { throw RigFailure.pointIdentity }
        }

        func encode(to encoder:Encoder) throws {
            var c = encoder.container(keyedBy:CodingKeys.self)
            try c.encode(contour,forKey:.contour)
            switch target {
            case .anchor(let p): try c.encode(p,forKey:.anchor)
            case .controlIn(let i): try c.encode(i,forKey:.controlIn)
            case .controlOut(let i): try c.encode(i,forKey:.controlOut)
            }
        }

        /// Match unchanging authored knots in sequence. Subdivision may add
        /// segments between them, never remove/reorder the witness endpoints
        /// or substitute a different subpath. Tangent-only edits are allowed.
        func preservesContour(_ candidate: [Knot]) -> Bool {
            var source = 0
            for knot in candidate {
                guard source < contour.count else { return false }
                let expected = contour[source]
                if knot == expected { source += 1 }
                else if !knot.isSegment || !expected.isSegment || knot.kind != expected.kind { return false }
            }
            return source == contour.count
        }

        /// Both authored boundaries must remain unique and adjacent. An
        /// unrelated subdivision/reorder is harmless, but splitting this
        /// segment creates *different* controls on its two halves. Never
        /// transfer the old C1/C2 onto one of them by accident.
        func match(_ candidate:[Knot]) -> Int? {
            func unique(_ test:(Knot) -> Bool) -> Int? {
                var found:Int?
                for (slot,knot) in candidate.enumerated() where test(knot) {
                    guard found == nil else { return nil }
                    found = slot
                }
                return found
            }
            switch target {
            case .anchor(let p): return unique { $0.endpoint == p }
            case .controlIn(let i), .controlOut(let i):
                guard i > 0, contour.indices.contains(i), contour[i-1].endpoint != nil,
                      contour[i].kind == .cubic || (target.role == .controlIn && contour[i].kind == .quad),
                      let start = unique({ $0 == contour[i-1] }), let end = unique({ $0 == contour[i] }),
                      end == start+1 else { return nil }
                return end
            }
        }

        var valid: Bool {
            (2...128).contains(contour.count) && contour.first?.kind == .move &&
                match(contour) != nil &&
                contour.allSatisfy { knot in
                    knot.kind == .close ? knot.endpoint == nil : knot.endpoint.map(VectorPointAnimation.valid) == true
                }
        }
    }

    static let liveRigPointRange = -4096.0...4096.0

    static func pointArt(_ layer:Layer) -> VectorArt? {
        guard layer.kind == .vector, let art = layer.art, !art.isEmpty, art.shapes.count <= 64,
              art.shapes.reduce(0,{ $0 + $1.commands.count }) <= 4096, !art.hasBucketRegions,
              !layer.hasPointRig, !layer.hasCurvers, layer.warpCage == nil, layer.jointPatch == nil,
              layer.stageLane == nil, layer.pinOverlayCount == nil, layer.pointAnimation?.clothLayout == nil,
              layer.boundBoneIDs.isEmpty || (layer.bindingMode == .rigid && layer.boundBoneIDs.count == 1)
        else { return nil }
        return art
    }

    static func pointContour(_ shape:VectorShape) -> [RigPointAddress.Knot] {
        guard shape.pointJunctions == nil, shape.hiddenAnchors == nil,
              (2...256).contains(shape.commands.count) else { return [] }
        return shape.commands.map(RigPointAddress.Knot.init)
    }

    static func resolveRigPoint(_ address:RigPointAddress, contours:[[RigPointAddress.Knot]]) -> PointRef? {
        guard address.valid else { return nil }
        var reference:PointRef?
        for (shape,path) in contours.enumerated() where address.preservesContour(path) {
            guard reference == nil, let slot = address.match(path) else { return nil }
            reference = PointRef(shape:shape,command:slot,role:address.target.role)
        }
        return reference
    }

    static func resolveRigPointControls(_ controls:[LinkedScene.RigPointOverride], layer:Layer) throws
        -> [(control:LinkedScene.RigPointOverride, point:PointRef)] {
        guard let art = pointArt(layer) else { throw RigFailure.pointIdentity }
        let contours = art.shapes.map(pointContour)
        var used = Set<PointRef>()
        return try controls.map { row in
            if let keys = row.keys {
                guard keys.first?.value == row.delta, keys.count <= LinkedScene.rigChannelKeyLimit,
                      keys.allSatisfy({ liveRigPointRange.contains($0.value.x) && liveRigPointRange.contains($0.value.y) })
                else { throw RigFailure.channelValue }
            }
            guard liveRigPointRange.contains(row.delta.x), liveRigPointRange.contains(row.delta.y),
                  row.keys != nil || row.delta != .zero, let ref = resolveRigPoint(row.address,contours:contours),
                  used.insert(ref).inserted else { throw RigFailure.pointIdentity }
            return (row,ref)
        }
    }
}

/// Editor-only timeline bookmark. Stable channel/UUID pairs never rebind to
/// another object with the same display name after deletion or a source refresh.
struct CurveDeck: Hashable, Codable, Identifiable {
    enum Scale: String, Codable, CaseIterable {
        case shared, normalized, stacked
        var title: String {
            switch self {
            case .shared: return "同刻度"
            case .normalized: return "归一化"
            case .stacked: return "分栏"
            }
        }
    }
    struct Entry: Codable, Hashable, Identifiable {
        var id: String
        var color: Int
        var keys: [UUID] = []

        var isWellFormed: Bool {
            guard (0..<16).contains(color), id.utf8.count <= 64,
                  keys.count <= CurveDeck.keyLimit, Set(keys).count == keys.count else { return false }
            if id.hasPrefix("camera-") {
                return ["x","y","zoom","focus","yaw","pitch","roll","orbitYaw","orbitPitch","dolly","fov"]
                    .contains(String(id.dropFirst(7)))
            }
            guard let kind = id.first, ["s","l","b"].contains(kind), id.dropFirst().first == "-",
                  let uuid = UUID(uuidString: String(id.dropFirst(2).prefix(36))),
                  id.dropFirst(2).prefix(36) == uuid.uuidString else { return false }
            let suffix = String(id.dropFirst(38))
            if kind == "s" { return suffix.isEmpty }
            return ["-x","-y","-rotation","-scaleX","-scaleY"].contains(suffix) ||
                   (kind == "l" && suffix == "-opacity")
        }
    }
    enum Invalid: LocalizedError {
        case data
        var errorDescription: String? { "曲线组名称、通道、配色或选帧无效，或超出工程上限。" }
    }
    static let keyLimit = 20_000
    static let trackLimit = 16
    static let groupLimit = 64
    var name: String
    var rows: [Entry]
    var scale: Scale = .normalized
    var id: String { name }

    static func validName(_ s: String) -> Bool {
        (1...64).contains(s.count) && s.utf8.count <= 256 &&
        s.trimmingCharacters(in: .whitespacesAndNewlines) == s &&
        s.rangeOfCharacter(from: .controlCharacters) == nil
    }

    static func validate(_ groups: [CurveDeck]?) throws {
        guard let groups else { return }
        guard groups.count <= groupLimit,
              Set(groups.map { LayerComp.nameKey($0.name) }).count == groups.count else { throw Invalid.data }
        var budget = 100_000
        for group in groups {
            guard validName(group.name), (1...trackLimit).contains(group.rows.count),
                  Set(group.rows.map(\.id)).count == group.rows.count,
                  group.rows.allSatisfy(\.isWellFormed) else { throw Invalid.data }
            let count = group.rows.reduce(0) { $0 + $1.keys.count }
            budget -= count
            guard count <= keyLimit, budget >= 0 else { throw Invalid.data }
        }
    }
}

/// Per-document preferences for editor-only ghost samples. No Metal export
/// or portable output consults these settings.
struct TraceAppearance: Codable, Hashable {
    enum Side:String,Codable,CaseIterable,Identifiable {
        case past,future
        var id:String { rawValue }
        var title:String { self == .past ? "过去" : "将来" }
    }
    struct Style:Codable,Hashable {
        var color:String
        var opacity:Double
        var valid:Bool {
            color.utf8.count==7 && color.first=="#" && color.dropFirst().allSatisfy { $0.isASCII && $0.isHexDigit }
                && (0...1).contains(opacity)
        }
    }
    var past:Style?
    var future:Style?
    subscript(side:Side)->Style? {
        get { side == .past ? past : future }
        set { if side == .past { past=newValue } else { future=newValue } }
    }
    var valid:Bool { past?.valid != false && future?.valid != false }
}

/// Keep frame labels (the original Int fps field) separate from the physical
/// clock. For 29.97, frame n begins at n*1001/30000, never n/29.97.
/// All existing scene keys, audio and markers are seconds, not frame numbers.
public struct FrameClock: Hashable, Sendable {
    /// Shared authoring and delivery contract. Older scenes with a faster
    /// internal clock can still be read; don't silently reinterpret their keys.
    public static let editingRates = 1...120
    /// Absolute AI indices for the longest supported one-hour shot/EDL.
    /// The actual project clock, duration and source handles are checked again.
    static let maxProductionFrames = 3600 * editingRates.upperBound
    public let nominal: Int
    public let numerator: Int
    public let denominator: Int
    public var rate: Double { Double(numerator) / Double(denominator) }
    public var label: String {
        denominator == 1 ? String(nominal) : "\(numerator)/\(denominator)"
    }
    public var display: String {
        guard denominator == 1001 else { return label }
        switch nominal {
        case 24: return "23.976"
        case 30: return "29.97"
        default: return "59.94"
        }
    }
    public func seconds(_ frame: Int) -> Double {
        Double(frame) * Double(denominator) / Double(numerator)
    }
    /// The part of a second at the end of the shot is still a whole picture.
    public func count(seconds: Double) -> Int? {
        guard seconds.isFinite, seconds > 0, numerator > 0,
              let n = Int(exactly: ceil(seconds * rate - 1e-6)) else { return nil }
        return max(1, n)
    }
    /// Display SMPTE drop-frame labels at 29.97/59.94, not dropped images.
    /// 23.976 has no conventional drop-frame mapping and is labelled NDF.
    public func timecode(_ frame: Int) -> String {
        guard (1...240).contains(nominal), (0...Int(Int32.max)).contains(frame) else { return "—" }
        var n = frame
        let drop = denominator == 1001 && nominal != 24 ? nominal / 15 : 0
        if drop > 0 {
            let minute = nominal * 60 - drop, ten = nominal * 600 - drop * 9
            let rest = max(0, frame % ten - drop)
            n += drop * (9 * (frame / ten) + rest / minute)
        }
        let s = n / nominal
        let hms = String(format:"%02d:%02d:%02d",s/3600,(s/60)%60,s%60)
        return hms + (drop > 0 ? ";" : ":") + String(format:nominal > 100 ? "%03d" : "%02d",n % nominal)
    }
    enum Problem: LocalizedError {
        case unsupported, master, exposure
        var errorDescription: String? {
            switch self {
            case .unsupported: return "请选择 1–120 整数帧率，或 24000、30000、60000 除以 1001。"
            case .master: return "母时间轴的剪辑以帧号定位，请先移除剪辑和外部源，或另建工程。"
            case .exposure: return "该帧率会令画格曝光切点偏离帧边界。请先调整画格轨；工程未更改。"
            }
        }
    }
    init(nominal: Int, denominator: Int? = nil) {
        self.nominal = nominal
        let fractional = denominator == 1001 && [24,30,60].contains(nominal)
        self.numerator = fractional ? nominal * 1000 : nominal
        self.denominator = fractional ? 1001 : 1
    }
    public init(numerator: Int, denominator: Int) throws {
        switch denominator {
        case 1 where Self.editingRates.contains(numerator): self.init(nominal:numerator)
        case 1001 where [24_000,30_000,60_000].contains(numerator):
            self.init(nominal:numerator / 1000,denominator:1001)
        default: throw Problem.unsupported
        }
    }
    static let presets: [Self] = [12,15,24,25,30,48,50,60,72,90,96,100,120].map { Self(nominal:$0) }
        + [24,30,60].map { Self(nominal:$0,denominator:1001) }
}

/// Counts observed in a selected Moho document BEFORE filtering unsupported
/// hierarchies. This is a local disclosure aid, never file authority or proof
/// of equivalence. No source object, name, path, script, or asset is retained.
struct MohoSourceCounts: Codable, Hashable {
    let styles: Int?         // nil: the source did not expose a usable style list
    let particles: Int
    let meshes: Int
    let skippedMeshes: Int   // MeshLayer descendants of non-traversed containers
    let other: Int           // layer types outside this reader, excluding particles
    let incomplete: Bool

    var valid: Bool {
        let range = 0...1_200_000 // bounded JSON node count in MohoExchange.prepared
        return [styles ?? 0, particles, meshes, other].allSatisfy(range.contains)
            && skippedMeshes >= 0 && skippedMeshes <= meshes
    }
}

// MARK: - Live layer references within one document

/// The identity and stacking of a reference belong to the instance. Each
/// animated channel follows its original until directly edited on the copy.
/// Drawing data travels as a unit: point keys are only meaningful on the
/// exact topology they were authored against.
struct LocalLayerReference: Codable, Hashable {
    enum Channel: String, Codable, CaseIterable, Hashable {
        case drawing, x, y, rotation, scaleX, scaleY, opacity, effects, blend, depth
        var title: String {
            switch self {
            case .drawing: return "画稿与变形"
            case .x: return "横向位置"
            case .y: return "纵向位置"
            case .rotation: return "旋转"
            case .scaleX: return "横向缩放"
            case .scaleY: return "纵向缩放"
            case .opacity: return "不透明度"
            case .effects: return "图层效果"
            case .blend: return "混合方式"
            case .depth: return "景深距离"
            }
        }
    }
    enum Problem: LocalizedError {
        case invalid, unsupported, limit, changed
        var errorDescription: String? {
            switch self {
            case .invalid: return "本工程的图层引用存在环路、来源缺失或同步数据不一致。"
            case .unsupported: return "请选择本工程的普通矢量、图片或文字图层。编组、换画、外部引用和特殊变形图层不支持此操作。"
            case .limit: return "本工程最多可创建 128 个实时图层引用。"
            case .changed: return "图层引用已改变，请重新选择。"
            }
        }
    }
    static let limit = 128
    let source: UUID
    fileprivate(set) var local: [Channel] = []

    fileprivate static func supported(_ row: Layer) -> Bool {
        guard row.childIDs.isEmpty, row.stageLane == nil, row.psdBinding == nil, row.planeTravel == nil,
              row.psdArchive == nil, row.sourceSample == nil, row.mediaSamples == nil,
              row.meshStage == nil, !row.tags.contains("animuse:mesh-frame"),
              row.jointPatch == nil, !row.hasPointRig, !row.hasPoseOffsets, row.pinOverlayCount == nil,
              row.weightOverrides == nil, row.warpCage == nil, row.curvers == nil,
              row.smartShapes == nil, row.smartChannels == nil, row.pathFollow == nil else { return false }
        switch row.kind {
        case .vector: return row.art != nil
        case .image: return row.assetID != nil
        case .text: return row.text != nil
        default: return false
        }
    }

    fileprivate mutating func merge(_ source: Layer, into row: inout Layer, previous: Layer?) {
        func apply<T: Equatable>(_ field: WritableKeyPath<Layer,T>, _ channel: Channel) {
            guard !local.contains(channel), row[keyPath:field] != source[keyPath:field] else { return }
            if let previous, previous[keyPath:field] != row[keyPath:field] {
                local.append(channel)
            } else {
                row[keyPath:field] = source[keyPath:field]
            }
        }
        apply(\.referenceDrawing, .drawing)
        apply(\.anim.x, .x)
        apply(\.anim.y, .y)
        apply(\.anim.rotation, .rotation)
        apply(\.anim.scaleX, .scaleX)
        apply(\.anim.scaleY, .scaleY)
        apply(\.anim.opacity, .opacity)
        apply(\.effects, .effects)
        apply(\.blendMode, .blend)
        apply(\.planeDistance, .depth)
    }
}

private extension Layer {
    struct ReferenceDrawing: Equatable {
        var art: VectorArt?
        var points: VectorPointAnimation?
        var asset: UUID?
        var text: TextSpec?
        var bounds: Rect
        var pivot: Vec2
    }
    var referenceDrawing: ReferenceDrawing {
        get { ReferenceDrawing(art:art, points:pointAnimation, asset:assetID, text:text, bounds:bounds, pivot:pivot) }
        set {
            if assetID != newValue.asset { externalMedia = nil }
            art = newValue.art; pointAnimation = newValue.points; assetID = newValue.asset
            text = newValue.text; bounds = newValue.bounds; pivot = newValue.pivot
        }
    }
}

/// Keep the v1 "layers" array and normal, fully materialized render layers.
/// Edge metadata is present on the wire only. A clipboard, foreign project or
/// plain [Layer] copy therefore gets the picture, not a dangling/foreign ID.
/// _modify avoids copying the array on every brush event in unlinked projects.
@propertyWrapper public struct ReferencedLayers: Codable, Hashable {
    private var rows: [Layer]
    fileprivate var links: [UUID:LocalLayerReference] = [:]

    public init(wrappedValue: [Layer]) { rows = wrappedValue }
    public var wrappedValue: [Layer] {
        get { rows }
        set {
            if links.isEmpty { rows = newValue; return }
            let before = instances()
            rows = newValue
            refresh(previous:before)
        }
        _modify {
            if links.isEmpty {
                yield &rows
            } else {
                let before = instances()
                defer { refresh(previous:before) }
                yield &rows
            }
        }
    }

    public init(from decoder: Decoder) throws {
        rows = try [Layer](from:decoder)
        for i in rows.indices {
            guard let link = rows[i].encodedLayerReference else { continue }
            guard links.count < LocalLayerReference.limit, links[rows[i].id] == nil else {
                throw LocalLayerReference.Problem.invalid
            }
            links[rows[i].id] = link
            rows[i].encodedLayerReference = nil
        }
        guard !links.isEmpty else { return }
        guard let order = orderedLinks() else { throw LocalLayerReference.Problem.invalid }
        let positions = indices()
        for id in order {
            guard var edge = links[id], let src = positions[edge.source], let dest = positions[id],
                  Set(edge.local).count == edge.local.count, rows[src].kind == rows[dest].kind,
                  LocalLayerReference.supported(rows[src]), LocalLayerReference.supported(rows[dest]) else {
                throw LocalLayerReference.Problem.invalid
            }
            // Reject divergent supposedly-linked channels before the first
            // edit, instead of replacing untrusted project content on open.
            var expected = rows[dest]
            edge.merge(rows[src], into:&expected, previous:nil)
            guard expected == rows[dest] else { throw LocalLayerReference.Problem.invalid }
        }
    }

    public func encode(to encoder: Encoder) throws {
        if links.isEmpty { try rows.encode(to:encoder); return }
        var container = encoder.unkeyedContainer()
        for var row in rows {
            row.encodedLayerReference = links[row.id]
            try container.encode(row)
        }
    }

    private func instances() -> [UUID:Layer] {
        var result = [UUID:Layer]()
        for row in rows where links[row.id] != nil { result[row.id] = row }
        return result
    }
    private func indices() -> [UUID:Int] {
        var positions = [UUID:Int]()
        for i in rows.indices { positions[rows[i].id] = i }
        return positions
    }
    /// Bounded, acyclic source-first traversal. Painter order is unrelated.
    private func orderedLinks() -> [UUID]? {
        var complete = Set<UUID>(), active = Set<UUID>(), result = [UUID]()
        func visit(_ id: UUID) -> Bool {
            guard let edge = links[id], !complete.contains(id) else { return true }
            guard active.insert(id).inserted, visit(edge.source) else { return false }
            active.remove(id); complete.insert(id); result.append(id)
            return true
        }
        for id in links.keys where !visit(id) { return nil }
        return result
    }

    fileprivate mutating func refresh(previous: [UUID:Layer] = [:]) {
        guard let order = orderedLinks() else { return }
        let positions = indices()
        for id in order {
            guard var edge = links[id], let src = positions[edge.source], let dest = positions[id],
                  rows[src].kind == rows[dest].kind, LocalLayerReference.supported(rows[src]),
                  LocalLayerReference.supported(rows[dest]) else {
                // Loss of a source never destroys a surviving drawing.
                links[id] = nil
                continue
            }
            let original = rows[src]
            edge.merge(original, into:&rows[dest], previous:previous[id])
            if edge != links[id] { links[id] = edge }
        }
    }
}

extension Project {
    var localLayerReferences: [UUID:LocalLayerReference] { _layers.links }

    func mayReferenceLayer(_ layer: Layer) -> Bool {
        guard LocalLayerReference.supported(layer),
              !linkedSceneList.contains(where:{ $0.layers.values.contains(layer.id) }) else { return false }
        if let id = layer.parentID {
            guard let parent = self.layer(id), parent.kind == .group, parent.stageLane == nil,
                  parent.isolatedGroup != true, !parent.tags.contains(LinkedScene.stackTag) else { return false }
        }
        if let id = layer.assetID, !assets.contains(where:{ $0.id == id }) { return false }
        return true
    }

    /// Append the reference beside the same parent, without renumbering any
    /// existing painter slots or copying its external project provenance.
    @discardableResult mutating func makeLayerReference(to id: UUID) throws -> UUID {
        guard let original = layer(id), mayReferenceLayer(original) else {
            throw LocalLayerReference.Problem.unsupported
        }
        guard _layers.links.count < LocalLayerReference.limit else { throw LocalLayerReference.Problem.limit }
        let last = layers.filter { $0.parentID == original.parentID }.map(\.order).max() ?? original.order
        guard last < Int.max else { throw LocalLayerReference.Problem.unsupported }
        var copy = original
        copy.id = UUID(); copy.order = last + 1
        copy.externalMedia = nil; copy.portableLeaf = nil
        copy.name = String(original.name.prefix(64)) + " · 引用"
        var draft = self
        if let parent = original.parentID, let index = draft.layerIndex(parent) {
            draft.layers[index].childIDs.append(copy.id)
        }
        draft.layers.append(copy)
        draft._layers.links[copy.id] = LocalLayerReference(source:id)
        try ProjectFile.validate(draft)
        self = draft
        return copy.id
    }

    mutating func resetLayerReference(_ id: UUID, channel: LocalLayerReference.Channel? = nil) throws {
        guard var link = _layers.links[id], !link.local.isEmpty,
              channel.map({ link.local.contains($0) }) != false else { throw LocalLayerReference.Problem.changed }
        var draft = self
        link.local.removeAll { channel == nil || $0 == channel }
        draft._layers.links[id] = link
        draft._layers.refresh()
        try ProjectFile.validate(draft)
        self = draft
    }

    mutating func unlinkLayerReference(_ id: UUID) throws {
        guard _layers.links[id] != nil else { throw LocalLayerReference.Problem.changed }
        _layers.links[id] = nil
        // The material still looks identical, but a later asset-library edit
        // of the original must no longer alter the released instance.
        _ = forkSharedImage(id)
    }

    /// Cutout edits the selected layer, not every user of the same raster.
    /// Replacing the reference's asset automatically forks only its artwork
    /// channel; replacing the source also updates still-following instances.
    @discardableResult mutating func forkSharedImage(_ id: UUID, replacing png: String? = nil) -> Bool {
        guard let index = layerIndex(id), layers[index].kind == .image,
              let old = layers[index].assetID, layers.contains(where:{ $0.id != id && $0.assetID == old }),
              var duplicate = assets.first(where:{ $0.id == old }) else { return false }
        duplicate.id = UUID()
        if let png { duplicate.pngBase64 = png }
        assets.append(duplicate)
        layers[index].assetID = duplicate.id
        layers[index].externalMedia = nil
        return true
    }
}

public struct Project: Codable, Hashable {
    /// Source material and stable shot markers for the production review UI.
    /// Frame ranges are reconstructed from these markers at the authored rate.
    struct ProductionSource: Codable, Hashable {
        struct Span: Codable, Hashable {
            let start: Int
            let length: Int
        }
        struct Shot: Codable, Hashable {
            struct Nod: Codable, Hashable {
                let head: UUID
                let actor: Int
                var strength = 1.0
            }
            let marker: UUID
            let frames: Range<Int>
            let source: [Span]
            let canReframe: Bool
            var nod: Nod? = nil
            var findings: [String] = []
            var contacts: [Contact]? = nil
            var actorView: String? = nil
            // Original inspection landmarks in project frames, not an approval
            // of edits made after production. Absent in older projects.
            var actingFrames: [Int]? = nil
            var reviewLandmarks: [Int] {
                guard let values = actingFrames, values.count <= 3,
                      values.allSatisfy({ frames.contains($0) }) else { return [] }
                return Set(values).sorted()
            }
            var motionVersions: [MotionVersion]? = nil
            var undoneMotionVersions: [MotionVersion]? = nil
            var handoffCarry: HandoffCarry? = nil
        }
        /// Optional installed native evidence for a directly adjacent held
        /// prop. Legacy files have no receipt; it is not an edit permission.
        struct HandoffCarry: Codable, Hashable {
            struct Walk: Codable, Hashable {
                let from:Int
                let to:Int
            }
            enum CloseUp: String, Codable, Hashable {
                case stageOnly, gripInFrame
            }
            let preceding: Range<Int>
            let following: Range<Int>
            let owner: Contact.Palm
            let actor: Int
            let prop: UUID
            let name: String
            // Older certified stationary continuations have no walk proof.
            var walk:Walk? = nil
            // Geometry-only reaction by default; a separately authored cue can
            // require camera containment in addition to the stage-space check.
            var closeUp:CloseUp? = nil
        }
        struct MotionVersion: Codable, Hashable {
            struct Change: Codable, Hashable {
                let channel: String
                let before: [Keyframe]
                let after: [Keyframe]
                var unchangedInShot: [Keyframe]? = nil
            }
            let changes: [Change]
            var priorContacts: [Contact]? = nil
            var priorNod: Shot.Nod? = nil
            var resultContacts: [Contact]? = nil
            var resultNod: Shot.Nod? = nil
        }
        struct Contact: Codable, Hashable {
            struct Palm: Codable, Hashable {
                let bone: UUID
                let layer: UUID
            }
            let palm: Palm
            let peer: Palm?
            let prop: UUID?
            let anchor: Vec2?
            let frames: Range<Int>
        }
        struct StoryState: Codable, Hashable {
            struct Actor: Codable, Hashable {
                let id: UUID?
                let name: String
                let design: String
                let endX: Int
            }
            struct Prop: Codable, Hashable {
                let name: String
                let location: String
                let holder: String?
            }
            struct Thread: Codable, Hashable {
                let id: String
                let event: String
            }
            let actors: [Actor]
            let locations: [String]
            let props: [Prop]
            let ending: [String]
            var opened: [Thread] = []
            var resolved: [String] = []
        }
        let text: String
        var shots: [Shot]
        var storyState: StoryState? = nil

        func cuts(in project:Project) -> [Range<Int>]? {
            guard project.frameRate == 24, (3...24).contains(shots.count), text.utf8.count <= 4800,
                  let total = project.frameClock.count(seconds:project.duration), total <= 1440,
                  let markers = project.markers, Set(shots.map(\.marker)).count == shots.count,
                  shots.first?.frames.lowerBound == 0, shots.last?.frames.upperBound == total,
                  zip(shots,shots.dropFirst()).allSatisfy({ $0.0.frames.upperBound == $0.1.frames.lowerBound }),
                  shots.allSatisfy({ shot in
                      !shot.frames.isEmpty && markers.contains {
                          $0.id == shot.marker && $0.time == project.frameClock.seconds(shot.frames.lowerBound)
                      }
                  }) else { return nil }
            return shots.map(\.frames)
        }

        func excerpts(for shot:Shot) -> [String] {
            let source = text as NSString
            return shot.source.compactMap { span in
                guard span.start >= 0, span.length > 0, span.start < source.length,
                      span.length <= source.length-span.start else { return nil }
                let range = NSRange(location:span.start,length:span.length)
                guard let boundary = Range(range,in:text) else { return nil }
                return String(text[boundary]).trimmingCharacters(in:.whitespacesAndNewlines)
            }
        }
    }

    var productionSource: ProductionSource?

    /// An editor work area, inclusive at both ends. It is not an export trim,
    /// a master cut or an instruction to start playback on document open.
    struct PreviewRange: Codable, Hashable {
        let first: Int
        let last: Int
        func valid(clock: FrameClock, duration: Double) -> Bool {
            guard let count = clock.count(seconds: duration) else { return false }
            return first >= 0 && first <= last && last < count && last < 864_000
        }
        var label: String { "\(first)–\(last) 帧" }
    }
    /// Editing aid only. Missing in old files, or nil when turned off.
    /// The generated transform keys are ordinary animation, independent of this flag.
    var autoFreezePoses: Bool?
    private(set) var previewRange: PreviewRange?
    mutating func setPreviewRange(_ range: PreviewRange?) throws {
        guard range?.valid(clock:frameClock,duration:duration) != false else {
            throw ProjectFile.ReadError.invalidCanvas
        }
        previewRange = range
    }
    /// Save exact integer boundaries, including a partial last frame. When
    /// changing rate, round *outwards* to keep the same material in view.
    private mutating func remapPreview(_ old: PreviewRange?, from source: FrameClock) {
        guard let old, source.rate > 0, frameRate > 0, old.last < 864_000,
              let count = frameClock.count(seconds:duration),
              let first = Int(exactly:floor(source.seconds(old.first) * frameRate + 1e-7)),
              let end = Int(exactly:ceil(source.seconds(old.last+1) * frameRate - 1e-7)),
              first >= 0, first < count, first < 864_000, end <= 864_000 else { previewRange = nil; return }
        previewRange = PreviewRange(first:first, last:min(count-1,max(first,end-1)))
    }
    var previewTimes: (start:Double, stop:Double, end:Double)? {
        guard let range = previewRange, range.valid(clock:frameClock,duration:duration) else { return nil }
        return (frameClock.seconds(range.first),frameClock.seconds(range.last),
                min(duration,frameClock.seconds(range.last+1)))
    }
    /// Identity only: never the selected Moho file, its URL, or a permission.
    /// The user must explicitly select that same original for patch export.
    var mohoOrigin: MediaIdentity? {
        didSet { if oldValue != mohoOrigin { mohoSourceCounts = nil } }
    }
    /// Optional for documents created before source counts were recorded.
    var mohoSourceCounts: MohoSourceCounts?
    public var version: Int = 1
    public var name: String
    /// Unused styles remain available after the last drawing is removed.
    /// Named document palettes store literal colors. They never refer to a
    /// photo or a file URL and have no runtime dependency on a style library.
    var swatchBook: SwatchBook?
    var styleLibrary: [SharedStyle]?
    var sharedStyles: [SharedStyle] { styleLibrary ?? [] }
    public var canvasWidth: Double = 1080
    public var canvasHeight: Double = 1920
    /// v1 integer files retain their exact old wire shape. v2 requires 1001
    /// and therefore fails the version gate of older integer-only readers.
    public var fps: Int = 30 {
        didSet {
            let was = FrameClock(nominal:oldValue,denominator:frameRateDenominator)
            if oldValue != fps, frameRateDenominator != nil {
                frameRateDenominator = nil
                if version == 2 { version = 1 }
            }
            if oldValue != fps, let range = previewRange { remapPreview(range,from:was) }
        }
    }
    public private(set) var frameRateDenominator: Int?
    public var frameClock: FrameClock { FrameClock(nominal:fps,denominator:frameRateDenominator) }
    public var frameRate: Double { frameClock.rate }
    public var isIntegerFrameRate: Bool { frameRateDenominator == nil }

    /// Change sampling only, never stretch authored seconds or an audio master.
    /// Do not silently reinterpret a frame-indexed EDL or break an exposure sheet.
    public mutating func setFrameRate(numerator: Int, denominator: Int) throws {
        let next = try FrameClock(numerator:numerator,denominator:denominator)
        guard next != frameClock else { return }
        guard filmMaster == nil else { throw FrameClock.Problem.master }
        for layer in layers where layer.isCelExposureTrack {
            for key in layer.anim.switchIndex.keys {
                let index = key.time * next.rate
                guard index.isFinite, abs(index.rounded() - index) <= 1e-8 else {
                    throw FrameClock.Problem.exposure
                }
            }
        }
        let old = previewRange, source = frameClock
        fps = next.nominal
        frameRateDenominator = denominator == 1 ? nil : denominator
        version = denominator == 1 ? 1 : 2
        if let old { remapPreview(old,from:source) }
    }
    public var duration: Double = 4 {
        didSet {
            guard let old = previewRange, duration != oldValue else { return }
            if let count = frameClock.count(seconds:duration), old.first < count {
                previewRange = PreviewRange(first:old.first,last:min(old.last,count-1))
            } else { previewRange = nil }
        }
    }
    /// Optional, per-document recovery recipe. A value is only advice for a
    /// user-started batch: it never queues work, opens files or starts export.
    public private(set) var renderCheckpointSeconds: Int?
    /// Non-destructive edit decision list. Never rendered in place of the active shot implicitly.
    public var filmMaster: FilmMaster?
    mutating func setRenderCheckpoint(seconds: Int?) throws {
        if let seconds {
            guard (1...600).contains(seconds), FrameClock.editingRates.contains(fps),
                  duration > 0, duration <= 3600 else { throw ProjectFile.ReadError.invalidCanvas }
        }
        renderCheckpointSeconds = seconds
    }
    /// Frame-accurate enlargement only. Existing animation keys, markers and
    /// the source master keep their times. Never truncate or retime a shot.
    mutating func extendProduction(frames: Int) throws {
        guard FrameClock.editingRates.contains(fps), frames > 0, frameClock.seconds(frames) <= 3600,
              duration > 0, duration <= 3600, Double(frames) > duration * frameRate + 1e-6 else {
            throw ProjectFile.ReadError.invalidCanvas
        }
        // A published arrangement is duration-bound and cannot be silently
        // republished. A standalone master may simply finish before the cut.
        if let mix = audioArrangement, !mix.clips.isEmpty { throw AudioArrangement.Problem.unpublished }
        duration = frameClock.seconds(frames)
    }
    var renderCheckpointSummary: String {
        guard FrameClock.editingRates.contains(fps), duration > 0, duration <= 3600 else {
            return "工程不符合分段导出条件（1–120 fps，时长至多 60 分钟）。未入队。"
        }
        let frames = frameClock.count(seconds:duration) ?? 1
        let step = Int((Double(min(600, max(1, renderCheckpointSeconds ?? 1))) * frameRate).rounded())
        let count = renderCheckpointSeconds == nil ? 1 : (frames - 1) / step + 1
        let mode = renderCheckpointSeconds.map { "每 \($0) 秒" } ?? "整段"
        let sound = audioArrangement.map { !$0.clips.isEmpty && !$0.isPublished(in:self) } == true
            ? "混音未发布" : audio == nil ? "无声" : "有主音轨（未读文件）"
        return "\(mode) · \(count) 段 · \(frames) 帧 · \(frameClock.label) fps · \(duration)s · \(sound)。仅工程配方，未入队。"
    }
    public var transparentBackground: Bool = true
    public var backgroundHex: String = "#1C1C1E"
    @ReferencedLayers public var layers: [Layer] = []
    public var bones: [Bone] = []
    /// Nil for older files. The return state is separate from named comps:
    /// switching A → B → C still offers one return to the authored shot.
    var curveGroups: [CurveDeck]?
    public var layerComps: [LayerComp]?
    public var layerCompList: [LayerComp] { layerComps ?? [] }
    var layerCompRestore: [UUID: Bool]?
    public var canRestoreLayerComp: Bool { layerCompRestore != nil }
    public var linkedScenes: [LinkedScene]?
    public var linkedSceneList: [LinkedScene] { linkedScenes ?? [] }
    var liveRigReferences: [LinkedScene] { linkedSceneList.filter(\.isLiveRig) }
    var liveRigReadOnlyLayers: Set<UUID> { Set(liveRigReferences.flatMap { Array($0.layers.values) }) }
    var liveRigReadOnlyBones: Set<UUID> { Set(liveRigReferences.flatMap { Array($0.bones.values) }) }
    var fileLinkedSceneList: [LinkedScene] { linkedSceneList.filter { !$0.isLiveRig } }
    public var assets: [Asset] = []
    public var camera: CameraAnimation = CameraAnimation()
    var traceAppearance:TraceAppearance?
    public var audio: AudioTrack?
    public var audioArrangement: AudioArrangement?
    var voiceCues: [AudioArrangement.Line]?
    var microphoneDial: AudioArrangement.Dial?
    var controllerDial: AudioArrangement.Dial?
    public var loop: Bool = true
    public var actions: [ActionClip]?
    /// Absent in earlier v1 files. The source remains editable; no copy is written to the timeline.
    public var actionInstances: [ActionInstance]?
    public var actionInstanceList: [ActionInstance] { actionInstances ?? [] }
    public var smartBones: [SmartBone]?
    /// Optional for v1 documents. Each set switches complete, independently animated branches.
    public var rigSets: [RigSet]?
    public var backgroundGradient: Gradient?
    public var markers: [Marker]?
    public var markersList: [Marker] { markers ?? [] }
    public var actionList: [ActionClip] { actions ?? [] }
    public var smartBoneList: [SmartBone] { smartBones ?? [] }

    public init(name: String = "Untitled") { self.name = name }

    // MARK: Lookups

    public func layer(_ id: UUID?) -> Layer? { id.flatMap { l in layers.first { $0.id == l } } }

    func canEditLocalLayer(_ id:UUID) -> Bool {
        !linkedSceneList.contains { $0.groupID == id || $0.layers.values.contains(id) } &&
            layer(id)?.tags.contains(where:{ $0.hasPrefix("animuse:linked:") }) != true
    }

    public func bone(_ id: UUID?) -> Bone? { id.flatMap { b in bones.first { $0.id == b } } }
    /// Opt-in for newly imported strict SVG artwork. Old documents (including archived
    /// linked rigs and switch poses) retain their original flat parent-slot ordering.
    static let svgPainterStackTag = "animuse:svg:surface-painter-stack"
    private static func svgPainterOrder(_ ordinary: [Layer], roots: Set<UUID>) -> [Layer] {
        guard !roots.isEmpty else { return ordinary }
        // Inside an SVG painter stack, a group paints *all* its descendants before its next
        // sibling. Merely sorting by a leaf's immediate parent's order lifts its details above
        // a later opaque sibling. Use editable sibling order, not a baked immutable z-index.
        var children = [UUID:[Layer]]()
        for layer in ordinary {
            if let p=layer.parentID { children[p, default: []].append(layer) }
        }
        for p in Array(children.keys) {
            // The input already has a stable ordering for equal sibling order/name.
            children[p]!.sort { $0.order < $1.order }
        }
        var members=Set<UUID>(), pending=roots.flatMap { (children[$0] ?? []).map(\.id) }
        while let id=pending.popLast() {
            guard members.insert(id).inserted else { continue }
            pending.append(contentsOf:(children[id] ?? []).map(\.id))
        }
        var output=[Layer](), emitted=Set<UUID>()
        output.reserveCapacity(ordinary.count)
        for row in ordinary where !members.contains(row.id) {
            output.append(row)
            if roots.contains(row.id) {
                var todo=Array((children[row.id] ?? []).reversed())
                while let child=todo.popLast() {
                    guard emitted.insert(child.id).inserted else { return ordinary }
                    output.append(child)
                    if let inner=children[child.id] {todo.append(contentsOf:inner.reversed())}
                }
            }
        }
        // A malformed parent cycle must not silently remove editable drawings.
        return output.count == ordinary.count ? output : ordinary
    }

    /// Draw order: children of a switch layer inherit their parent's position so they render in place.
    public var sortedLayers: [Layer] {
        let stacks = Set(layers.lazy.filter { $0.kind == .group && $0.tags.contains(LinkedScene.stackTag) }.map(\.id))
        func key(_ l: Layer) -> (Int, Int) {
            // A hidden archive folder is an eye switch, not a new painter
            // slot. Restoring it must not lift its pictures over later siblings.
            var parent = l.parentID
            if let id = parent, let archive = l.psdArchive, archive.folder == id,
               let wrapper = layer(id), wrapper.psdArchive == archive, wrapper.isolatedGroup != true {
                parent = wrapper.parentID
            }
            if let pid = parent, !stacks.contains(pid), let p = layer(pid) { return (p.order, l.order) }
            return (l.order, 0)
        }
        var pairs: [(layer: Layer, order: Int, sub: Int)] = []
        for l in layers { let k = key(l); pairs.append((l, k.0, k.1)) }
        pairs.sort { a, b in
            if a.order != b.order { return a.order < b.order }
            if a.sub != b.sub { return a.sub < b.sub }
            return a.layer.name < b.layer.name
        }
        let svgRoots = Set(layers.lazy.filter { $0.kind == .group && $0.tags.contains(Self.svgPainterStackTag) }.map(\.id))
        let ordinary = Self.svgPainterOrder(pairs.map { $0.layer }, roots:svgRoots)
        guard !stacks.isEmpty else { return ordinary }
        // A reference group is one host draw slot. Sort its contents as in
        // their source, including nested switch layers, not among host layers.
        // Keep the grouping after 'unlink' so unlinking is visually lossless.
        var members = [UUID: Set<UUID>]()
        for stack in stacks { members[stack] = Set(descendants(ofLayer: stack)) }
        let innerFirst = stacks.sorted { (members[$0]?.count ?? 0) < (members[$1]?.count ?? 0) }
        var arranged = ordinary
        for stack in innerFirst {
            guard let children = members[stack], !children.isEmpty else { continue }
            let chunk = arranged.filter { children.contains($0.id) }
            arranged.removeAll { children.contains($0.id) }
            guard let index = arranged.firstIndex(where: { $0.id == stack }) else { return ordinary }
            arranged.insert(contentsOf: chunk, at: index + 1)
        }
        return arranged
    }

    /// Bones ordered so parents come before children (stable for siblings).
    public var orderedBones: [Bone] {
        // A switched tree may arrive in any order. Iteratively memoize each
        // path once; nested linear parent scans made a reversed chain cubic.
        var index = [UUID: Int](), depth = [UUID: Int]()
        for (i, b) in bones.enumerated() where index[b.id] == nil { index[b.id] = i }
        func depthOf(_ b: Bone) -> Int {
            if let d = depth[b.id] { return d }
            var path = [UUID](), seen = Set<UUID>(), id: UUID? = b.id
            while let item = id, depth[item] == nil, let i = index[item], seen.insert(item).inserted {
                path.append(item)
                id = bones[i].parentID
            }
            // Legacy malformed loops stay finite. Animated documents reject
            // cycles at the import gate before running the evaluator.
            var d = id.flatMap { depth[$0] } ?? -1
            for item in path.reversed() { d += 1; depth[item] = d }
            return depth[b.id] ?? 0
        }
        var pairs: [(bone: Bone, depth: Int)] = []
        for b in bones { pairs.append((b, depthOf(b))) }
        pairs.sort { lhs, rhs in
            if lhs.depth != rhs.depth { return lhs.depth < rhs.depth }
            return lhs.bone.name < rhs.bone.name
        }
        return pairs.map { $0.bone }
    }

    public func children(of boneID: UUID) -> [Bone] { bones.filter { $0.parentID == boneID } }
    public var rootBones: [Bone] { bones.filter { $0.parentID == nil || bone($0.parentID) == nil } }

    public func depth(of layer: Layer) -> Int {
        var d = 0
        var cur = layer
        var seen = Set<UUID>()
        while let p = cur.parentID, let pl = self.layer(p), !seen.contains(p) {
            seen.insert(p); d += 1; cur = pl
        }
        return d
    }

    public func descendants(ofBone id: UUID) -> [UUID] {
        var out: [UUID] = []
        var visited: Set<UUID> = [id]
        var frontier = [id]
        while let f = frontier.popLast() {
            for c in bones where c.parentID == f && !visited.contains(c.id) {
                visited.insert(c.id)
                out.append(c.id)
                frontier.append(c.id)
            }
        }
        return out
    }

    public func descendants(ofLayer id: UUID) -> [UUID] {
        var out: [UUID] = []
        var visited: Set<UUID> = [id]
        var frontier = [id]
        while let f = frontier.popLast() {
            for c in layers where c.parentID == f && !visited.contains(c.id) {
                visited.insert(c.id)
                out.append(c.id)
                frontier.append(c.id)
            }
        }
        return out
    }

    public var maxOrder: Int { layers.map { $0.order }.max() ?? 0 }

    // MARK: Mutation helpers

    public mutating func removeBone(_ id: UUID) {
        let all = [id] + descendants(ofBone: id)
        pruneRigSets(removing: Set(all))
        bones.removeAll { all.contains($0.id) }
        let removed = Set(all)
        // A smart bone without its driving bone can never fire.
        smartBones?.removeAll { removed.contains($0.boneID) }
        for i in bones.indices {
            // A hand-off to deleted artwork becomes a world release, NOT
            // removal of the cut: that could revive an older cyclic parent.
            bones[i].releaseMissingParents(removed)
            bones[i].smartChannels = SmartChannelTrack.remap(bones[i].smartChannels) { removed.contains($0) ? nil : $0 }
            bones[i].fkFollow = bones[i].fkFollow?.remap { removed.contains($0) ? nil : $0 }
            if let id = bones[i].ikTargetID, removed.contains(id) {
                // Losing the default handle must not turn the tip into a
                // legacy two-joint controller or leave unresolved references.
                bones[i].ikTargetID = nil
                bones[i].ikChain = nil
            } else {
                bones[i].ikChain?.cuts.removeAll { cut in cut.targets.contains { removed.contains($0.id) } }
            }
        }
        for i in layers.indices {
            if (layers[i].pinOverlayCount != nil || layers[i].smoothBindOffsets != nil),
               layers[i].boundBoneIDs.contains(where: removed.contains) {
                let old = layers[i]
                let regular = old.skinBaseIDs.filter { !removed.contains($0) }
                let pins = old.overlayPins.filter { !removed.contains($0) }
                let retained = regular + pins
                layers[i].boundBoneIDs = retained
                layers[i].pinOverlayCount = pins.isEmpty ? nil : pins.count
                if pins.isEmpty { layers[i].tags.removeAll { $0 == "local-rig:weighted" } }
                if let offsets = old.smoothBindOffsets {
                    let surviving = zip(old.skinBaseIDs,offsets).compactMap { removed.contains($0.0) ? nil : $0.1 }
                    if surviving.count == 1 {
                        layers[i].rigidBindOffset = surviving[0]
                        layers[i].bindingMode = .rigid
                    }
                    layers[i].smoothBindOffsets = surviving.count >= 2 ? surviving : nil
                }
                if regular.isEmpty {
                    layers[i].rigidBindOffset = nil
                    layers[i].weightOverrides = nil
                    layers[i].bindingMode = .smooth
                } else if let oldWeights = old.weightOverrides, old.skinBaseIDs != regular {
                    layers[i].weightOverrides = oldWeights.compactMapValues { row in
                        let remaining = row.filter { regular.contains($0.key) }
                        return remaining.isEmpty ? nil : remaining
                    }
                }
            } else if layers[i].tags.contains("local-rig:weighted"),
               layers[i].boundBoneIDs.contains(where: removed.contains) {
                let old = layers[i].boundBoneIDs
                let retained = old.filter { !removed.contains($0) }
                if let anchor = old.last, !removed.contains(anchor), retained.count >= 2 {
                    // Preserve the other pins' influence. Only the deleted
                    // contribution returns to the neutral identity anchor.
                    layers[i].boundBoneIDs = retained
                    layers[i].weightOverrides = layers[i].weightOverrides?.mapValues { w in
                        var new = w.filter { !removed.contains($0.key) }
                        new[anchor,default:0] += w.reduce(0) { $0 + (removed.contains($1.key) ? $1.value : 0) }
                        return new
                    }
                } else {
                    layers[i].boundBoneIDs = []
                    layers[i].weightOverrides = nil
                    layers[i].tags.removeAll { $0 == "local-rig:weighted" }
                }
            } else {
                layers[i].boundBoneIDs.removeAll { removed.contains($0) }
            }
            if layers[i].boundBoneIDs.isEmpty { layers[i].rigidBindOffset = nil }
            layers[i].mapCurverBones { removed.contains($0) ? nil : $0 }
        }
        camera.smartChannels = SmartChannelTrack.remap(camera.smartChannels) { removed.contains($0) ? nil : $0 }
        // A deleted skeleton must not leave a control pointing to an absent ID.
        var deadLanes = [UUID]()
        for layer in layers {
            if let root = layer.stageLane?.root, removed.contains(root) { deadLanes.append(layer.id) }
        }
        for lane in deadLanes { removeLayer(lane) }
        let patches = layers.compactMap { layer -> UUID? in
            guard let spec = layer.jointPatch, removed.contains(spec.bone) else { return nil }
            return layer.id
        }
        for patch in patches { removeLayer(patch) }

    }

    /// Generic editor deletion must not strand a used curve guide, source
    /// subtree or particle-only mask after a reference is removed.
    mutating func removeLayerCheckingMattes(_ id:UUID) throws {
        guard !CompositeMaskGraph.sources(in:layers).isEmpty else { removeLayer(id); return }
        var draft = self
        draft.removeLayer(id)
        try GroupCompositeEdit.validate(draft)
        try MaskStackEdit.validate(draft)
        self = draft
    }

    public mutating func removeLayer(_ id: UUID) {
        var all = Set([id] + descendants(ofLayer: id))
        // Deleting an actual surface cannot turn its generated clipped paint into unbounded art.
        // Unrelated siblings, including any manually added non-material artwork, are preserved.
        let material=layers.compactMap { l -> UUID? in
            guard l.followsMaterialSurface == true, let owner=l.maskLayerID, all.contains(owner) else { return nil }
            return l.id
        }
        all.formUnion(material)
        let dependent = layers.filter { $0.jointPatch.map { all.contains($0.source) } ?? false }
        for patch in dependent { all.insert(patch.id) }
        let lostGroups = Set(layers.lazy.filter { all.contains($0.id) }.flatMap { ($0.curvers ?? []).compactMap(\.sharedID) })
        layers.removeAll { all.contains($0.id) }
        for group in lostGroups { localizeLastCurver(group) }
        // Deleting either local destination releases its partner without
        // changing that surviving drawing or any unrelated reference.
        if var list = linkedScenes {
            for i in list.indices where !list[i].plateList.isEmpty {
                let keep = list[i].plateList.filter { !all.contains($0.targetSet) && !all.contains($0.targetLight) }
                list[i].platePairs = keep.isEmpty ? nil : keep
            }
            linkedScenes = list
        }
        if var cues = camera.subjectCues {
            for i in cues.indices { cues[i].targets.removeAll(where:all.contains) }
            cues.removeAll { $0.targets.isEmpty }
            camera.subjectCues = cues.isEmpty ? nil : cues
        }
        for i in layers.indices {
            if let id = layers[i].pathFollow?.guide, all.contains(id) { layers[i].pathFollow = nil }
            let previousCount = layers[i].childIDs.count
            layers[i].childIDs.removeAll { all.contains($0) }
            // A switch delta is relative to the current exposure. Keep the
            // remaining offsets legal when a drawing disappears.
            if previousCount != layers[i].childIDs.count, var tracks = layers[i].smartChannels {
                let last = Double(layers[i].childIDs.count - 1)
                if last < 0 { tracks.removeAll { $0.property == .layerSwitch } }
                else {
                    for j in tracks.indices where tracks[j].property == .layerSwitch {
                        for k in tracks[j].stops.indices {
                            let value = tracks[j].stops[k].delta
                            tracks[j].stops[k].delta = min(last, max(-last, value))
                        }
                    }
                }
                layers[i].smartChannels = tracks.isEmpty ? nil : tracks
            }
            layers[i].remapStencils { all.contains($0) ? nil : $0 }
        }
    }

    public func boneIndex(_ id: UUID) -> Int? { bones.firstIndex { $0.id == id } }
    public func layerIndex(_ id: UUID) -> Int? { layers.firstIndex { $0.id == id } }

    /// Bone world angle chain in rest pose (radians), root = 0.
    public func restWorldAngle(of bone: Bone) -> Double {
        var angle = 0.0
        var cur: Bone? = bone
        var seen = Set<UUID>()
        while let b = cur, !seen.contains(b.id) {
            seen.insert(b.id)
            angle += b.restAngle * Angle.deg2rad
            cur = b.parentID.flatMap { self.bone($0) }
        }
        return angle
    }
}

/// A real isolated stack. Child blend operations start against transparent
/// black. The flattened result receives one set of opacity keys, one mask
/// stack and one backdrop blend, including when groups are nested.
enum GroupCompositeEdit {
    enum Problem: LocalizedError {
        case target, owner, settings, mask, hierarchy, name, members, split, conflict
        var errorDescription: String? {
            switch self {
            case .name: return "合成组名称应唯一，1 至 80 个字符且不能换行。"
            case .members: return "请选择同一文件夹下 2 至 64 个不同图层；不能拆开切换、专用或缝补图层。"
            case .split: return "请选择已有蒙版的隔离组，保留至少一个例外和一个接收蒙版的直接子层；共 2 至 64 层。"
            case .conflict: return "接收层已有蒙版、是蒙版来源或不能接收组合蒙版。请把它列为例外，不会覆盖原有蒙版。"
            case .target: return "请选择普通文件夹图层，专用层或切换层不能直接改成隔离组。"
            case .owner: return "请在来源工程编辑引用的合成组。"
            case .settings: return "混合、不透明度或时间无效。"
            case .mask: return "请先移除组蒙版，再改为穿透。"
            case .hierarchy: return "合成组的层级存在循环、断链，或超过八级隔离。"
            }
        }
    }

    /// Create with identity transforms, retaining authored tracks, pivots,
    /// appearances, masking identifiers and the original display order.
    /// Non-adjacent picks gather at the frontmost selected sibling's slot.
    @discardableResult static func create(name:String, members:[UUID], in project:inout Project) throws -> UUID {
        let clean=name.trimmingCharacters(in:.whitespacesAndNewlines)
        guard (1...80).contains(clean.count), !clean.contains(where:\.isNewline),
              !project.layers.contains(where: { $0.name == clean }) else { throw Problem.name }
        let ids=Set(members)
        guard (2...64).contains(members.count), members.count == ids.count else { throw Problem.members }
        let selected = project.sortedLayers.filter { ids.contains($0.id) }
        guard let first=selected.first, let top=selected.last, selected.count == ids.count,
              selected.allSatisfy({ $0.parentID == first.parentID && $0.stageLane == nil && $0.jointPatch == nil })
        else { throw Problem.members }
        if let p = first.parentID {
            guard let folder=project.layer(p), folder.kind == .group, folder.stageLane == nil else { throw Problem.members }
        }
        let affected = Set(members.flatMap { [$0] + project.descendants(ofLayer:$0) })
        guard !project.linkedSceneList.contains(where: {
            affected.contains($0.groupID) || !affected.isDisjoint(with:$0.layers.values)
        }) else { throw Problem.owner }
        let bounds=selected.dropFirst().reduce(first.bounds) { $0.union($1.bounds) }
        var folder=Layer(name:clean,kind:.group,parentID:first.parentID,order:top.order,
                         childIDs:selected.map(\.id),pivot:bounds.isEmpty ? first.pivot : bounds.center,bounds:bounds)
        folder.isolatedGroup=true
        // When all selected elements were on the same independently assigned
        // plane, preserve that plane rather than snapping to the host centre.
        if project.camera.multiplane?.enabled == true {
            let z=project.planeDistances()
            // Mixed placements keep the parent's slot as the external
            // depth anchor. Inherited leaves therefore do not jump in Z.
            if let d=z[first.id], selected.allSatisfy({ z[$0.id] == d }),
               d != (first.parentID.flatMap { z[$0] } ?? MultiplaneCamera.reference) {
                folder.planeDistance=d
            }
        }
        var next=project
        for i in next.layers.indices where ids.contains(next.layers[i].id) { next.layers[i].parentID=folder.id }
        if let id=first.parentID, let i=next.layerIndex(id) {
            var children=next.layers[i].childIDs
            let slot=children.lastIndex(where:ids.contains).map { children[..<$0].filter { !ids.contains($0) }.count } ?? children.count
            children.removeAll(where:ids.contains)
            children.insert(folder.id,at:min(slot,children.count))
            next.layers[i].childIDs=children
        }
        next.layers.append(folder)
        try ProjectFile.validate(next)
        project=next
        return folder.id
    }

    static func apply(target: UUID, isolate: Bool, blend: BlendMode, opacity: Double?,
                      at time: Double, in project: inout Project) throws {
        guard let i = project.layerIndex(target), project.layers[i].kind == .group,
              project.layers[i].stageLane == nil, project.layers[i].jointPatch == nil
        else { throw Problem.target }
        guard !project.linkedSceneList.contains(where: { $0.groupID == target || $0.layers.values.contains(target) })
        else { throw Problem.owner }
        guard time.isFinite, time >= 0, time <= project.duration,
              isolate || (blend == .normal && opacity == nil) else { throw Problem.settings }
        guard isolate || (project.layers[i].maskLayerID == nil && project.layers[i].memberMask == nil) else { throw Problem.mask }
        var draft = project
        draft.layers[i].isolatedGroup = isolate ? true : nil
        if !isolate { draft.layers[i].childPlaneOrder = nil }
        draft.layers[i].blendMode = blend == .normal ? nil : blend
        if let opacity {
            guard (0...1).contains(opacity) else { throw Problem.settings }
            var track = draft.layers[i].anim.opacity
            if let key = track.key(at: time, tolerance: 1e-8) {
                track.update(id: key.id, value: opacity)
            } else {
                let j = track.keys.firstIndex(where: { $0.time > time }) ?? track.keys.endIndex
                track.keys.insert(Keyframe(time: time, value: opacity), at: j)
            }
            draft.layers[i].anim.opacity = track
        }
        try validate(draft)
        try MaskStackEdit.validate(draft)
        project = draft
    }

    /// A full, reviewable replacement; nil disables the policy and restores
    /// the untouched group/child masks, eye states and original layer IDs.
    static func routeMask(target:UUID, policy:MemberMask?, in p:inout Project) throws {
        guard let i = p.layerIndex(target), p.layers[i].kind == .group,
              p.layers[i].isolatedGroup == true else { throw Problem.target }
        guard p.layers[i].memberMask != policy else { throw MemberMask.Problem.changed }
        let changed = Set([target] + (policy?.rules.map(\.child) ?? []))
        guard !p.linkedSceneList.contains(where:{
            changed.contains($0.groupID) || !changed.isDisjoint(with:$0.layers.values)
        }) else { throw Problem.owner }
        var draft = p
        draft.layers[i].memberMask = policy
        try ProjectFile.validate(draft)
        p = draft
    }

    /// Move a local root drawing into the top of a live root folder. No
    /// new rule or mask is written to that child. In particular this can
    /// be used with a drawing created by a preceding chat tool in the
    /// same review. Preserve identity, transforms, keys and the local mask.
    static func appendReceiver(_ id:UUID, target:UUID, in p:inout Project) throws {
        guard let g = p.layerIndex(target), let i = p.layerIndex(id), i != g,
              p.layers[g].memberMask != nil, p.layers[g].parentID == nil,
              p.layers[g].isolatedGroup == true, p.layers[g].kind == .group,
              !p.layers[g].childIDs.contains(id), p.maxOrder < Int.max - 16384
        else { throw MemberMask.Problem.receiver }
        let child = p.layers[i]
        guard child.parentID == nil, child.childIDs.isEmpty, child.isRenderable,
              (child.kind != .particle || CompositeMaskGraph.eligibleParticle(child)), child.jointPatch == nil, child.stageLane == nil,
              !p.layers.contains(where:{ $0.maskStencils.contains(where:{ $0.source == id }) })
        else { throw MemberMask.Problem.receiver }
        guard !p.linkedSceneList.contains(where:{
            $0.groupID == target || $0.layers.values.contains(target) || $0.layers.values.contains(id)
        }) else { throw Problem.owner }
        var draft = p
        draft.layers[i].parentID = target
        draft.layers[i].order = p.maxOrder + 1
        draft.layers[g].childIDs.append(id)
        try ProjectFile.validate(draft)
        p = draft
    }

    /// Convert a post-composite group mask into live source references on
    /// direct children. Exceptions are intentionally untouched. Applying a
    /// soft edge per child can change overlap; the inspector previews this
    /// as a conversion, not a lossless switch. Any failure retains the input.
    @discardableResult static func distributeMask(target:UUID, exempt:[UUID], in project:inout Project) throws -> Int {
        guard let folder = project.layer(target), folder.kind == .group, folder.isolatedGroup == true,
              folder.stageLane == nil, folder.memberMask == nil, !folder.maskStencils.isEmpty else { throw Problem.split }
        let members = project.layers.filter { $0.parentID == target }
        let omitted = Set(exempt)
        guard (2...64).contains(members.count), !omitted.isEmpty, omitted.count == exempt.count,
              omitted.count < members.count, omitted.isSubset(of:Set(members.map(\.id))) else { throw Problem.split }
        let receivers = members.filter { !omitted.contains($0.id) }
        let changed = Set(receivers.map(\.id) + [target])
        guard !project.linkedSceneList.contains(where: {
            changed.contains($0.groupID) || !changed.isDisjoint(with:$0.layers.values)
        }) else { throw Problem.owner }
        let sources = Set(project.layers.flatMap { $0.maskStencils.map(\.source) })
        guard receivers.allSatisfy({ ($0.isRenderable || $0.isolatedGroup == true) &&
            $0.kind != .particle && $0.stageLane == nil && $0.jointPatch == nil &&
            $0.maskStencils.isEmpty && !sources.contains($0.id) }) else { throw Problem.conflict }
        var draft = project
        try MaskStackEdit.apply(.clear(target:target),in:&draft)
        // Validate expensive PNG payloads just once; every recipient uses
        // the same checked source list. Validate the whole draft again below.
        guard let first = receivers.first else { throw Problem.split }
        try MaskStackEdit.apply(.set(target:first.id,entries:folder.maskStencils),in:&draft)
        for row in receivers.dropFirst() {
            guard let i = draft.layerIndex(row.id) else { throw Problem.members }
            draft.layers[i].installMaskStack(folder.maskStencils)
        }
        try ProjectFile.validate(draft)
        project = draft
        return receivers.count
    }

    static func depthSummary(for id:UUID, in project:Project) -> String {
        guard project.camera.multiplane?.enabled == true else { return "多平面未开启" }
        let distances = project.planeDistances()
        let children = Set(project.descendants(ofLayer:id))
        let planes = Set(project.layers.lazy.filter { children.contains($0.id) && $0.isRenderable }
            .compactMap { distances[$0.id] }).sorted()
        let values = planes.prefix(8).map { String($0) }.joined(separator:" / ")
        let anchor = distances[id] ?? MultiplaneCamera.reference
        let detail = planes.isEmpty ? "" : " · " + values + (planes.count > 8 ? " …" : "") + " m"
        return "整组深度 \(anchor) m · 组内 \(planes.count) 个景深平面" + detail
    }

    /// Include raw members of silhouette folders in image validation, residency
    /// and the read-only AI cache report, even if a child eye is turned off.
    static func memberSourceIDs(in p: Project) -> Set<UUID> {
        var ids = Set<UUID>(), groups = Set<UUID>()
        for layer in p.layers {
            for rule in layer.memberMask?.rules ?? [] where rule.role != .skip {
                if rule.role.silhouettes { groups.insert(rule.child) }
                else { ids.insert(rule.child) }
            }
        }
        if !groups.isEmpty {
            for source in p.layers {
                if let parent = source.parentID, groups.contains(parent) { ids.insert(source.id) }
            }
        }
        let composite = CompositeMaskGraph.sources(in:p.layers)
        if !composite.isEmpty {
            var children: [UUID:[Layer]] = [:]
            for l in p.layers { if let parent = l.parentID { children[parent,default:[]].append(l) } }
            var frontier = Array(composite), seen = composite
            while let parent = frontier.popLast() {
                for leaf in children[parent] ?? [] where seen.insert(leaf.id).inserted {
                    if leaf.isRenderable { ids.insert(leaf.id) }
                    frontier.append(leaf.id)
                }
            }
        }
        return ids
    }

    /// The serial GPU scratch set scales with nesting, not sibling count.
    /// The old, ungrouped renderer has no extra constraints.
    static let maxDepth = 8
    static func validate(_ p: Project) throws {
        try validateHierarchy(p)
        try PlaneTravelEdit.validate(in:p)
        let hasMembers = p.layers.contains { $0.memberMask != nil }
        if hasMembers || !CompositeMaskGraph.sources(in:p.layers).isEmpty {
            let resolved = hasMembers ? try MemberMask.resolve(p.sortedLayers) : p.sortedLayers
            _ = try CompositeMaskGraph.plan(p,resolved:resolved)
            let ids = memberSourceIDs(in:p)
            let images = Set(p.layers.filter { $0.kind == .image && ids.contains($0.id) }.compactMap { $0.assetID })
            for asset in images {
                guard let data = p.assets.first(where:{ $0.id == asset })?.pngBase64,
                      MaskStackEdit.validPNG(data) else { throw MaskStackEdit.Problem.png }
            }
        }
    }
    private static func validateHierarchy(_ p: Project) throws {
        guard p.layers.contains(where: { $0.isolatedGroup == true }) else { return }
        var map = [UUID:Layer]()
        for l in p.layers {
            guard map.updateValue(l, forKey:l.id) == nil else { throw Problem.hierarchy }
            if l.isolatedGroup == true {
                guard l.kind == .group, l.stageLane == nil, l.jointPatch == nil else { throw Problem.target }
            }
        }
        for layer in p.layers where layer.isRenderable || layer.isolatedGroup == true {
            var node = layer
            var visited = Set([node.id])
            var level = layer.isolatedGroup == true ? 1 : 0
            while let parent = node.parentID {
                guard let next = map[parent], visited.insert(parent).inserted else {
                    if level != 0 { throw Problem.hierarchy }
                    break
                }
                if next.isolatedGroup == true {
                    level += 1
                    guard level <= maxDepth else { throw Problem.hierarchy }
                }
                node = next
            }
        }
    }

    /// Treat each isolated container as one item at the stacking position of
    /// the folder. Non-isolated subgroups retain the existing flat ordering.
    static func arranged(_ sorted: [Layer]) -> [Layer] {
        guard sorted.contains(where: { $0.isolatedGroup == true }) else { return sorted.filter(\.isRenderable) }
        var index = [UUID:Layer]()
        for layer in sorted { index[layer.id] = layer }
        var inside = [UUID:[Layer]](), top = [Layer]()
        for layer in sorted where layer.isRenderable || layer.isolatedGroup == true {
            var cursor = layer
            var owner: UUID?
            var seen = Set([layer.id])
            while let id = cursor.parentID, seen.insert(id).inserted, let p = index[id] {
                if p.isolatedGroup == true { owner = id; break }
                cursor = p
            }
            if let owner { inside[owner, default:[]].append(layer) } else { top.append(layer) }
        }
        var result = [Layer]()
        func emit(_ items: [Layer], _ level:Int) {
            guard level <= maxDepth else { return }
            for l in items {
                if l.isolatedGroup == true { emit(inside[l.id] ?? [],level+1) }
                else { result.append(l) }
            }
        }
        emit(top,0)
        return result
    }

    struct Span {
        let layer: Layer
        let range: Range<Int>
        let level: Int
    }

    /// Outer-first spans shared by stills and native drawing. Reversed order
    /// lets the web exporter wrap already-written layers without changing any
    /// pre-existing layer index, skinning track, or stencil source slot.
    static func spans(_ p: Project, order: [Layer]) throws -> [Span] {
        guard p.layers.contains(where: { $0.isolatedGroup == true }) else { return [] }
        try validateHierarchy(p)
        let layers = p.layers.contains(where:{ $0.memberMask != nil }) ? try MemberMask.resolve(p.sortedLayers) : p.layers
        let index = Dictionary(uniqueKeysWithValues:layers.map { ($0.id,$0) })
        var spans = [Span](), slots = [UUID:Int]()
        for (i,layer) in order.enumerated() {
            var groups = [Layer]()
            var cursor = layer, seen = Set([layer.id])
            while let id = cursor.parentID, seen.insert(id).inserted, let parent = index[id] {
                if parent.isolatedGroup == true { groups.append(parent) }
                cursor = parent
            }
            for (level,folder) in groups.reversed().enumerated() {
                var start = i
                if let slot = slots[folder.id] {
                    guard spans[slot].range.upperBound == i else { throw Problem.hierarchy }
                    start = spans[slot].range.lowerBound
                    spans[slot] = Span(layer:folder,range:start..<(i+1),level:level)
                } else {
                    slots[folder.id] = spans.count
                    spans.append(Span(layer:folder,range:start..<(i+1),level:level))
                }
            }
        }
        return spans
    }
}

/// Every composed-mask node is an isolated group painted to a transparent
/// local canvas. Edges come from masks on its folder AND all rendered
/// descendants, including newly resolved sibling-mask rules. Ownership,
/// render order, and mask dependency are three different relations.
enum CompositeMaskGraph {
    struct Plan {
        let order: [UUID]
        let layers: [UUID:Layer]
        let members: [UUID:Set<UUID>]
        /// These emitters resolve all authored stamps before applying the
        /// emitter's own opacity and mask. Legacy, unrelated emitters stay unchanged.
        let particleLayers: Set<UUID>
        /// Sharp atlases use the current eye's camera on each source sheet,
        /// not the project center, or a planar approximation of their Z.
        let usesProjectedMattes: Bool
        /// Detached alpha stays sharp. The receiving sheet integrates
        /// after clipping, in a centered shared overscan viewport.
        /// This is a capability bound, NOT one sampled aperture. A blur
        /// driver may start sharp or close down to zero mid-exposure.
        let usesGaussianMatte: Bool

        static let empty = Plan(order:[],layers:[:],members:[:],particleLayers:[],
                                usesProjectedMattes:false,usesGaussianMatte:false)
    }

    enum Problem: LocalizedError {
        case source, child, cycle, budget, depth, projectedText, projectedPortable, particle, particleBank, particleBudget, portableParticleBudget, pupil, expandedPupil
        var errorDescription: String? {
            switch self {
            case .source: return "请选择无文件夹特效的隔离合成组作为完整蒙版来源。"
            case .child: return "组合成蒙版的子树可含普通矢量、未变形 PNG、二维单行文字、普通及曲线粒子、嵌套组或矢量切换；暂不支持特殊轨。"
            case .particle: return "粒子蒙版需使用组合成来源或处于其组内，并使用无绑定、无特效、正常混合的静态矢量图稿。"
            case .particleBank: return "曲线粒子蒙版需要完整的本地曲线粒子组、唯一有效引导线及不重复的完整粒子槽位。"
            case .particleBudget: return "组合成蒙版中每个粒子层最多 256 个实例，画面与来源组累计最多 2,048 个实例；曲线单条最多 512 段、累计最多 2,048 段。"
            case .portableParticleBudget: return "网页或 SVG 中反复引用的组合成粒子蒙版过多。请减少来源层或共享引用，或直接导出视频。"
            case .cycle: return "组合成来源依赖自身或形成循环。请把来源放到独立分支，或移除回指的蒙版。"
            case .budget: return "组合成蒙版最多 8 个独立来源，每个 128 个子树节点，累计不超过 384 个。"
            case .depth: return "多平面组合成蒙版支持单眼或独立双眼的清晰画稿、传统高斯景深和离屏快门。请关闭不带有限光圈的摄影景深（摄影高斯模式）、粒子蒙版、像素外扩和真三维网格。"
            case .expandedPupil: return "投影外扩需有限光圈和组合成来源；可外扩同栈的独立原始矢量，或联动组内直接同级的原始矢量。平行镜头下也可同栈外扩隐藏、未绑定的小型 RGBA PNG；不支持投影位图跨组或变形。"
            case .pupil: return "多平面组合蒙版的摄影景深需要有限光圈，最多 4 个来源及 96 个图层。传统智能骨虚化仍不能与摄影有限光圈叠加。"
            case .projectedText: return "多平面镜头不能把含文字的隔离组用作组合成蒙版，即使光圈为 0。请关闭多平面镜头，或用矢量图稿替换来源组里的文字。"
            case .projectedPortable: return "此导出后端尚不能准确重建多平面组合成蒙版。请选择原生光栅图片或视频。"
            }
        }
    }

    static let maxSources = 8
    static let maxMembers = 128
    static let maxAccumulatedMembers = 384
    static let maxParticleInstances = 256
    static let maxParticleWork = 2048
    static let maxCurveGuideCommands = 512
    static let maxCurveGuideWork = 2048

    static func eligibleParticle(_ l:Layer) -> Bool {
        guard l.kind == .particle, let s = l.particle,
              l.jointPatch == nil, l.stageLane == nil, l.childIDs.isEmpty, l.boundBoneIDs.isEmpty,
              !l.hasVisualEffects, !l.samplesVectorGeometry, !l.hasCurvers,
              l.blendMode == nil || l.blendMode == .normal,
              let art = l.art, !art.isEmpty, art.shapes.count <= 32,
              // The native vector texture builder refuses either side ≤ 0.5.
              art.bounds.width > 0.5, art.bounds.height > 0.5,
              !art.hasInk, !art.hasLiquidShapes, !art.hasBucketRegions,
              (1...32768).contains(s.areaW), (1...32768).contains(s.areaH),
              (0.001...32).contains(s.sizeMin), (s.sizeMin...32).contains(s.sizeMax),
              abs(s.drift.x) <= 32768, abs(s.drift.y) <= 32768, abs(s.spin) <= 3600,
              [art.bounds.minX,art.bounds.minY,art.bounds.maxX,art.bounds.maxY].allSatisfy({ abs($0) <= 32768 })
        else { return false }
        var commandCount = 0
        func validPoint(_ p:Vec2) -> Bool { abs(p.x) <= 32768 && abs(p.y) <= 32768 }
        for shape in art.shapes {
            guard shape.styleLinks == nil, shape.gradient == nil, shape.paintStyle == nil,
                  (0...1).contains(shape.opacity), (0...1024).contains(shape.strokeWidth),
                  shape.commands.count <= 512-commandCount else { return false }
            commandCount += shape.commands.count
            var open = false
            for c in shape.commands {
                switch c {
                case .move(let p): guard validPoint(p) else { return false }; open = true
                case .line(let p): guard open, validPoint(p) else { return false }
                case .quad(let c,let p): guard open, validPoint(c), validPoint(p) else { return false }
                case .cubic(let a,let b,let p):
                    guard open, validPoint(a), validPoint(b), validPoint(p) else { return false }
                case .close: guard open else { return false }; open = false
                }
            }
        }
        if let curve = s.curve, !curve.valid(for:s) { return false }
        if let points = s.scatterPoints {
            guard points.count <= maxParticleInstances, points.allSatisfy(validPoint) else { return false }
        }
        return true
    }

    /// Existing curve emission intentionally uses the bank-owned guide rather
    /// than the visible path in the canvas. For a matte, a missing or ambiguous
    /// guide must not quietly turn an otherwise-valid project transparent.
    private static func checkCurveBank(_ bankID:UUID, layers:[UUID:Layer],
                                       children:[UUID:[UUID]]) throws -> Int {
        guard let bank = layers[bankID], bank.kind == .group,
              bank.tags.contains(CurveParticles.groupTag), bank.stageLane == nil,
              (2...9).contains(bank.childIDs.count),
              let actual = children[bankID], actual.count == bank.childIDs.count,
              Set(actual) == Set(bank.childIDs) else { throw Problem.particleBank }
        let locals = bank.childIDs.compactMap { layers[$0] }
        let guides = locals.filter { $0.kind == .vector && $0.tags.contains(CurveParticles.guideTag) }
        guard guides.count == 1, var guide = guides.first else { throw Problem.particleBank }
        // Reuse the same authored guide / point-animation eligibility as
        // Create Curve Particles. Ignore only its required ownership here.
        guide.parentID = nil
        guard CurveParticles.simple(guide), let commands = guide.art?.shapes.first?.commands.count else {
            throw Problem.particleBank
        }
        guard commands <= maxCurveGuideCommands else { throw Problem.particleBudget }
        var rest = guide
        rest.anim = LayerAnimation()
        rest.pointAnimation = nil
        // The bank may intentionally key a closed-to-zero guide at frame 0.
        // Require a real usable rest or initial guide, not an always-empty rail.
        guard CurveParticles.path(rest,time:0) != nil || CurveParticles.path(guide,time:0) != nil else {
            throw Problem.particleBank
        }
        var recipe:CurveParticles.Recipe?
        var occupied = Set<Int>()
        for row in locals where row.id != guide.id {
            guard let ps = row.particle, let curve = ps.curve, row.kind == .particle,
                  curve.valid(for:ps), recipe == nil || recipe == curve.recipe,
                  curve.slots.allSatisfy({ occupied.insert($0).inserted }) else { throw Problem.particleBank }
            recipe = curve.recipe
        }
        guard let recipe, occupied.count == recipe.total else { throw Problem.particleBank }
        return commands
    }

    private static func checkedParticleCount(_ layer:Layer) throws -> Int {
        guard eligibleParticle(layer), let settings = layer.particle else { throw Problem.particle }
        let fixed = settings.scatterPoints?.count ?? 0
        let count = fixed > 0 ? fixed : settings.count
        guard (1...maxParticleInstances).contains(count) else { throw Problem.particleBudget }
        return count
    }

    static func hasSourceAncestor(of l:Layer,sources:Set<UUID>,layer:(UUID) -> Layer?) -> Bool {
        var id = l.parentID, seen = Set([l.id])
        while let next = id, seen.count <= maxMembers, seen.insert(next).inserted {
            if sources.contains(next) { return true }
            id = layer(next)?.parentID
        }
        return false
    }

    /// The native texture path and portable text markup both support a
    /// single editable line. Do not implicitly flatten text or substitute a
    /// different font layout for wrapping, curve deformation or projection.
    static func eligibleText(_ l:Layer) -> Bool {
        guard l.kind == .text, let text = l.text, !text.text.isEmpty,
              text.text.utf8.count <= 4096, !text.text.contains(where: { $0.isNewline }),
              text.boxWidth == 0, (1...512).contains(text.fontSize),
              text.tracking.isFinite, text.strokeWidth.isFinite,
              l.boundBoneIDs.isEmpty, !l.hasCurvers, l.pathFollow == nil,
              l.warpCage == nil, l.weightOverrides?.isEmpty != false,
              !l.bounds.isEmpty, l.childIDs.isEmpty else { return false }
        return [l.bounds.minX,l.bounds.minY,l.bounds.maxX,l.bounds.maxY].allSatisfy(\.isFinite)
    }

    static func eligibleGroup(_ l:Layer) -> Bool {
        l.kind == .group && l.isolatedGroup == true && l.stageLane == nil && l.jointPatch == nil && !l.hasVisualEffects
    }

    private enum MemberKind {
        case container, artwork, text, particle
    }

    // Shared structural checks: asking if a layer is a candidate must not
    // assume that the renderer can sample an otherwise unsupported subtree.
    private static func memberKind(_ row: Layer, children: [UUID], assets: Set<UUID>) throws -> MemberKind {
        guard row.stageLane == nil, row.jointPatch == nil else { throw Problem.child }
        switch row.kind {
        case .group:
            guard !row.hasVisualEffects else { throw Problem.child }
            return .container
        case .switchLayer:
            guard row.mediaSamples == nil, row.meshStage == nil else { throw Problem.child }
            return .container
        case .vector:
            // Empty cels are valid; the containing group still clips.
            guard row.art != nil, children.isEmpty else { throw Problem.child }
            return .artwork
        case .image:
            guard !row.samplesTextureMesh, row.boundBoneIDs.count <= 1,
                  let media = row.assetID, assets.contains(media), !row.bounds.isEmpty,
                  children.isEmpty else { throw Problem.child }
            return .artwork
        case .text:
            guard eligibleText(row), children.isEmpty else { throw Problem.child }
            return .text
        case .particle:
            guard children.isEmpty else { throw Problem.particle }
            return .particle
        }
    }

    private static func walkSource(_ root: UUID, index: [UUID:Layer], children: [UUID:[UUID]], assets: Set<UUID>,
                                   visit: (Layer, MemberKind) throws -> Void) throws -> Set<UUID> {
        var tree = Set<UUID>(), frontier = [(root,0)], renderables = 0
        while let (id,hops) = frontier.popLast() {
            guard tree.insert(id).inserted, hops <= maxMembers, let row = index[id] else { throw Problem.cycle }
            guard tree.count <= maxMembers else { throw Problem.budget }
            let descendants = children[id] ?? []
            let kind = try memberKind(row,children:descendants,assets:assets)
            if kind != .container { renderables += 1 }
            try visit(row,kind)
            for child in descendants { frontier.append((child,hops+1)) }
        }
        guard renderables > 0 else { throw Problem.child }
        return tree
    }

    // This is intentionally a candidate check, not approval. Exact resolved
    // routes, dependencies and budgets are validated on a draft in plan().
    fileprivate static func discoverSource(in project: Project, receivers: Set<UUID>, excluding owned: Set<UUID>,
                                            assets: Set<UUID>) -> MaskStackEdit.SourceAvailability {
        var index = [UUID:Layer](), children = [UUID:[UUID]]()
        for layer in project.layers {
            guard index.updateValue(layer,forKey:layer.id) == nil else { return .none }
            if let parent = layer.parentID { children[parent,default:[]].append(layer.id) }
        }
        let projected = project.camera.multiplane?.enabled == true
        var recognizesProjectedText = false
        for layer in project.layers where !owned.contains(layer.id) && eligibleGroup(layer) {
            var text = false, particle = false
            guard let tree = try? walkSource(layer.id,index:index,children:children,assets:assets,visit:{ row, kind in
                if kind == .text { text = true }
                if kind == .particle {
                    particle = true
                    _ = try checkedParticleCount(row)
                }
            }), !receivers.isSubset(of:tree) else { continue }
            if projected && particle { continue }
            if projected && text { recognizesProjectedText = true; continue }
            return .candidate
        }
        return recognizesProjectedText ? .projectedText : .none
    }

    static func sources(in layers:[Layer]) -> Set<UUID> {
        var ids = Set<UUID>()
        for l in layers {
            for m in l.maskStencils where m.composited == true { ids.insert(m.source) }
            for r in l.memberMask?.rules ?? [] where r.role.composited { ids.insert(r.child) }
        }
        return ids
    }

    /// Unlike Metal, portable SVG clips can replay the same authored
    /// source for every <use>. Count the expanded dependency work without
    /// expanding the DAG or trusting serialized SVG/markup size alone.
    static func checkPortableParticleWork(_ plan:Plan) throws {
        guard !plan.particleLayers.isEmpty else { return }
        let limit = 32_768
        var sourceCosts = [UUID:Int]()
        func add(_ amount:Int,to total:inout Int) throws {
            guard amount <= limit-total else { throw Problem.portableParticleBudget }
            total += amount
        }
        func references(of l:Layer,in total:inout Int) throws {
            for entry in l.maskStencils where entry.composited == true {
                guard let dependency = sourceCosts[entry.source] else { throw Problem.source }
                try add(dependency,to:&total)
            }
        }
        for source in plan.order {
            var cost = 0
            for id in plan.members[source] ?? [] {
                guard let l = plan.layers[id] else { throw Problem.source }
                guard l.isRenderable || l.isolatedGroup == true else { continue }
                let extra = l.kind == .particle
                    ? try checkedParticleCount(l) * 2 * max(1,l.art?.shapes.count ?? 0) : 1
                try add(extra,to:&cost)
                try references(of:l,in:&cost)
            }
            sourceCosts[source] = cost
        }
        var main = 0
        for l in plan.layers.values where l.isRenderable || l.isolatedGroup == true {
            try references(of:l,in:&main)
        }
    }

    static func order(_ project:Project) throws -> [UUID] { try plan(project).order }

    static func requirePortable(_ plan:Plan) throws {
        guard !plan.usesProjectedMattes else { throw Problem.projectedPortable }
    }

    /// The renderer will resolve the actual gain for each sample. A track
    /// authored over a zero base is still capable of requiring overscan.
    static func hasBlurDriver(_ project:Project) -> Bool {
        project.camera.smartChannels?.contains(where:{ $0.property == .cameraBlur }) == true
    }

    static func mayUseGaussian(_ project:Project) -> Bool {
        project.camera.multiplane?.photoDefocus == nil &&
            ((project.camera.multiplane?.aperture ?? 0) > 0 || hasBlurDriver(project))
    }

    static func usesSampledPupil(_ project:Project) -> Bool {
        project.camera.multiplane?.enabled == true &&
            project.camera.multiplane?.photoDefocus?.iris != nil &&
            !sources(in:project.layers).isEmpty
    }

    static func isFreeProjectedVector(_ art:Layer) -> Bool {
        art.kind == .vector && art.art?.isEmpty == false && art.maskStencils.isEmpty &&
            !art.hasVisualEffects && !art.hasCurvers && !art.hasPointRig &&
            art.boundBoneIDs.isEmpty && art.warpCage == nil && art.stageLane == nil && art.jointPatch == nil
    }

    /// The only bitmap surface admitted to private finite-pupil raster.
    /// Use this after preflight to decode actual image bytes, never to
    /// imply acceptance of all hidden bitmap layers.
    static func pupilAlphaPlateIDs(in p:Project) -> Set<UUID> {
        guard usesSampledPupil(p), !p.isPerspectiveCamera, p.layers.count <= 96,
              p.layers.contains(where:{ $0.kind == .image }) else { return [] }
        let images = Set(p.layers.lazy.filter { $0.kind == .image }.map(\.id))
        return Set(p.layers.flatMap { row in
            row.maskStencils.compactMap { edge in
                edge.composited != true && edge.expandPixel == true && images.contains(edge.source) ? edge.source : nil
            }
        })
    }

    // Restrict the private raster path to a static embedded alpha plate.
    // No arbitrary visible bitmaps, APNG, remote lookup, mesh, or
    // stretching. A fixed rotation and independent local reflections are
    // isometries. Oblique taps interpolate; no resampled image is stored.
    static func isPupilAlphaPNG(_ row:Layer,in p:Project) -> Bool {
        guard let lens = p.camera.multiplane, lens.enabled, lens.photoDefocus?.iris != nil,
              lens.camera3D?.enabled != true, lens.perspective == 0,
              row.kind == .image, row.parentID == nil, !row.visible,
              row.sourceSample == nil, row.stageLane == nil, row.jointPatch == nil, row.maskStencils.isEmpty,
              !row.hasVisualEffects, !row.hasPointRig, !row.hasCurvers, row.warpCage == nil, row.boundBoneIDs.isEmpty,
              MaskStackEdit.PupilPlateRegistration(layer:row) != nil,
              row.smartChannels?.isEmpty != false, row.pathFollow == nil,
              p.camera.zoom == Track(defaultValue:1), p.camera.subjectCues?.isEmpty != false,
              p.camera.smartChannels?.contains(where:{ $0.property == .cameraZoom }) != true,
              !p.smartBoneList.contains(where:{ $0.enabled && $0.targets.contains {
                  $0.targetID == row.id && $0.kind == .layerScale
              }}),
              !p.actionList.contains(where:{ clip in
                  guard let track = clip.layers[row.id] else { return false }
                  return !track.rotation.isEmpty || !track.scaleX.isEmpty || !track.scaleY.isEmpty
              }),
              let asset = p.assets.first(where:{ $0.id == row.assetID }), asset.pngBase64.utf8.count <= 131_072,
              let png = Data(base64Encoded:asset.pngBase64), png.count >= 57,
              png.starts(with:[137,80,78,71,13,10,26,10,0,0,0,13,73,72,68,82]),
              png[24..<29].elementsEqual([8,6,0,0,0]) else { return false }
        func be(_ i:Int) -> Int { png[i..<i+4].reduce(0) { $0*256+Int($1) } }
        let w = be(16), h = be(20)
        guard (1...128).contains(w), (1...128).contains(h),
              Double(w) == row.bounds.width, Double(h) == row.bounds.height,
              [row.bounds.minX,row.bounds.minY].allSatisfy(\.isFinite) else { return false }
        var at = 8, chunks = 0, containsPixels = false
        while at <= png.count-12 && chunks < 128 {
            let length = be(at), payload = at+8
            guard length <= png.count-payload-4 else { return false }
            let type = Array(png[at+4..<payload])
            let end = payload+length
            // The raster backends separately validate the compressed pixels.
            guard ZipCRC32.checksum(png.subdata(in:at+4..<end)) == UInt32(be(end)) else { return false }
            // Static alpha. Unknown critical chunks or animation chunks
            // must never be silently interpreted as a first-frame image.
            switch type {
            case [73,72,68,82]: guard at == 8 else { return false } // IHDR
            case [73,68,65,84]: containsPixels = containsPixels || length > 0 // IDAT
            case [73,69,78,68]: return length == 0 && containsPixels && end+4 == png.count // IEND
            case [97,99,84,76],[102,99,84,76],[102,100,65,84]: return false // APNG
            default: guard (97...122).contains(type[0]) else { return false }
            }
            at = end+4; chunks += 1
        }
        return false
    }

    static func isRawProjectedRole(_ role:MemberMask.Role) -> Bool {
        role != .skip && !role.composited && !role.silhouettes
    }

    /// Gaussian is applied only after clipping each receiving sheet.
    /// Each eye serially clips in its own overscanned screen space, then
    /// blurs the receiving sheet before offline temporal accumulation.
    /// Do not substitute this path for a sampled photographic pupil.
    private static func validateProjected(_ project:Project,lens:MultiplaneCamera,resolved:[Layer]) throws {
        if let stereo = lens.stereo { try stereo.validate() }
        if let recipe = project.camera.exposure { try recipe.validate() }
        guard MultiplaneCamera.apertureRange.contains(lens.aperture),
              !resolved.contains(where:{ $0.meshStage != nil || $0.tags.contains("animuse:mesh-frame") })
        else { throw Problem.depth }
        if resolved.contains(where:{ $0.maskStencils.contains { $0.expandPixel == true } }) {
            guard lens.photoDefocus?.iris != nil else { throw Problem.depth }
            // The matrix used by raw stencil expansion unprojects each
            // of the nine screen positions on the source plane. A local
            // source is allowed only when authored as an ordered rule of
            // the same isolated folder, never an arbitrary nested image.
            let byID = Dictionary(resolved.map { ($0.id,$0) },uniquingKeysWith:{ first,_ in first })
            var plates = [UUID:Bool]()
            for receiver in resolved {
                let rows = receiver.maskStencils
                for edge in rows where edge.expandPixel == true && edge.composited != true {
                    guard rows.contains(where:{ $0.composited == true }), let art = byID[edge.source]
                    else { throw Problem.expandedPupil }
                    if art.kind == .image {
                        let valid = plates[art.id] ?? isPupilAlphaPNG(art,in:project)
                        plates[art.id] = valid
                        guard valid, edge.excludeStrokes != true, plates.count <= 4 else { throw Problem.expandedPupil }
                        continue
                    }
                    guard isFreeProjectedVector(art) else { throw Problem.expandedPupil }
                    if let parent = art.parentID {
                        guard receiver.parentID == parent, let folder = byID[parent],
                              eligibleGroup(folder), let policy = folder.memberMask,
                              policy.rules.contains(where:{ rule in
                                  rule.child == art.id && isRawProjectedRole(rule.role) && rule.expandPixel == true &&
                                  (rule.excludeStrokes == true) == (edge.excludeStrokes == true) &&
                                  (rule.role.removes ? edge.operation == .subtract :
                                      (edge.operation == .add || edge.operation == .intersect))
                              })
                        else { throw Problem.expandedPupil }
                    }
                }
            }
        }
        if let optics = lens.photoDefocus {
            guard optics.iris != nil else { throw Problem.depth }
            guard optics.valid, optics.validKeys,
                  !hasBlurDriver(project), resolved.count <= 96,
                  sources(in:resolved).union(sources(in:project.layers)).count <= 4
            else { throw Problem.pupil }
        }
        if hasBlurDriver(project) {
            try SmartChannelTrack.validate(project.camera.smartChannels,bones:Set(project.bones.map(\.id)))
        }
    }

    static func plan(_ project:Project,resolved:[Layer]? = nil) throws -> Plan {
        let authored = sources(in:project.layers)
        guard !authored.isEmpty else { return .empty }
        let rows = try resolved ?? MemberMask.resolve(project.sortedLayers)
        let projected = project.camera.multiplane?.enabled == true
        if let lens = project.camera.multiplane, projected { try validateProjected(project,lens:lens,resolved:rows) }
        let required = authored.union(sources(in:rows))
        guard !project.layers.contains(where:{ l in
            l.maskStencils.contains(where:{ $0.composited == true && $0.source == l.id })
        }) else { throw Problem.cycle }
        guard required.count <= maxSources else { throw Problem.budget }
        var index: [UUID:Layer] = [:], children: [UUID:[UUID]] = [:]
        for l in rows {
            guard index.updateValue(l,forKey:l.id) == nil else { throw Problem.cycle }
            if let parent = l.parentID { children[parent,default:[]].append(l.id) }
        }
        var members: [UUID:Set<UUID>] = [:], dependencies: [UUID:[UUID]] = [:]
        let assets = Set(project.assets.map(\.id))
        var accumulated = 0, particleWork = 0, curveGuideWork = 0
        var particleLayers = Set<UUID>(), particleCounts = [UUID:Int](), checkedBanks = Set<UUID>()
        var authoredBankLayers:[UUID:Layer]?
        func addParticle(_ row:Layer) throws {
            if row.particle?.curve != nil {
                guard let bank = row.parentID else { throw Problem.particleBank }
                if checkedBanks.insert(bank).inserted {
                    // A pass-through bank can inherit a resolved member clip
                    // on every leaf, including its invisible guide. Pose
                    // samples the authored guide; mirror that identity here.
                    if authoredBankLayers == nil {
                        authoredBankLayers = Dictionary(project.layers.map { ($0.id,$0) },uniquingKeysWith:{ first,_ in first })
                    }
                    guard let authoredBankLayers else { throw Problem.particleBank }
                    curveGuideWork += try checkCurveBank(bank,layers:authoredBankLayers,children:children)
                    guard curveGuideWork <= maxCurveGuideWork else { throw Problem.particleBudget }
                }
            }
            let count = try particleCounts[row.id] ?? checkedParticleCount(row)
            particleCounts[row.id] = count
            particleWork += count
            guard particleWork <= maxParticleWork else { throw Problem.particleBudget }
            particleLayers.insert(row.id)
        }
        for l in rows where required.contains(l.id) {
            guard eligibleGroup(l) else { throw Problem.source }
            var used = Set<UUID>()
            let tree = try walkSource(l.id,index:index,children:children,assets:assets) { row, kind in
                if kind == .text && projected { throw Problem.projectedText }
                if kind == .particle { try addParticle(row) }
                for entry in row.maskStencils where entry.composited == true {
                    guard entry.excludeStrokes != true else { throw MaskStackEdit.Problem.fillOnly }
                    used.insert(entry.source)
                }
            }
            accumulated += tree.count
            guard accumulated <= maxAccumulatedMembers else { throw Problem.budget }
            members[l.id] = tree
            dependencies[l.id] = rows.compactMap { used.contains($0.id) ? $0.id : nil }
            guard used.isSubset(of:required) else { throw Problem.source }
        }
        guard members.count == required.count else { throw Problem.source }
        var active = Set<UUID>(), done = Set<UUID>(), sorted = [UUID]()
        func visit(_ id:UUID) throws {
            if done.contains(id) { return }
            guard active.insert(id).inserted else { throw Problem.cycle }
            for parent in dependencies[id] ?? [] { try visit(parent) }
            active.remove(id); done.insert(id); sorted.append(id)
        }
        for l in rows where required.contains(l.id) { try visit(l.id) }
        let scopedSources = particleLayers
        for row in rows where row.kind == .particle &&
            (scopedSources.contains(row.id) || row.maskStencils.contains(where:{ $0.composited == true })) {
            guard children[row.id]?.isEmpty != false else { throw Problem.particle }
            try addParticle(row)
        }
        guard !projected || particleLayers.isEmpty else { throw Problem.depth }
        let plan = Plan(order:sorted,layers:index,members:members,particleLayers:particleLayers,
                        usesProjectedMattes:projected,usesGaussianMatte:projected && mayUseGaussian(project))
        guard plan.pupilExpansion().passes <= 16 else { throw Problem.expandedPupil }
        return plan
    }
}

/// Legacy entries sample raw art; explicitly composited entries refer to
/// checked isolated subtrees in an acyclic group dependency graph.
enum MaskStackEdit {
    enum Edit {
        case set(target: UUID, entries: [MaskStencil])
        case clear(target: UUID)
    }
    struct PupilPlateRegistration: Hashable {
        enum Reflection: String {
            case none = "normal", x = "mirror", y = "vertical", xy = "both"
            var xReversed:Bool { self == .x || self == .xy }
            var yReversed:Bool { self == .y || self == .xy }
            var label:String {
                switch self {
                case .none: return "无镜像"
                case .x: return "水平镜像"
                case .y: return "垂直镜像"
                case .xy: return "双轴镜像"
                }
            }
        }

        static let rotations = 0...359
        let degrees:Int
        let mirrored:Bool
        let mirroredY:Bool

        init?(degrees:Int,mirrored:Bool,mirroredY:Bool = false) {
            guard Self.rotations.contains(degrees) else { return nil }
            self.degrees = degrees; self.mirrored = mirrored; self.mirroredY = mirroredY
        }

        init?(layer:Layer) {
            guard layer.kind == .image,
                  let degrees = Int(exactly:layer.anim.rotation.defaultValue),
                  layer.anim.rotation == Track(defaultValue:Double(degrees)),
                  layer.anim.scaleY == Track(defaultValue:1) || layer.anim.scaleY == Track(defaultValue:-1),
                  layer.anim.scaleX == Track(defaultValue:1) || layer.anim.scaleX == Track(defaultValue:-1),
                  layer.pivot.x.isFinite, layer.pivot.y.isFinite,
                  abs(layer.pivot.x) <= 1_000_000, abs(layer.pivot.y) <= 1_000_000 else { return nil }
            self.init(degrees:degrees,mirrored:layer.anim.scaleX.defaultValue < 0,
                      mirroredY:layer.anim.scaleY.defaultValue < 0)
        }
    }

    static func pupilPlateRegistration(target:UUID,source:UUID,in p:Project) -> PupilPlateRegistration? {
        guard target != source, let receiver = p.layer(target), let plate = p.layer(source),
              let stack = receiver.maskStack, stack.contains(where:{ $0.composited == true }),
              stack.contains(where:{ $0.source == source && $0.composited != true && $0.expandPixel == true }),
              CompositeMaskGraph.isPupilAlphaPNG(plate,in:p),
              p.layers.allSatisfy({ $0.id == target || !$0.maskStencils.contains(where:{ $0.source == source }) }),
              !p.layers.contains(where:{ $0.memberMask?.rules.contains(where:{ $0.child == source }) == true }),
              !p.linkedSceneList.contains(where:{
                  $0.groupID == target || $0.groupID == source ||
                    $0.layers.values.contains(target) || $0.layers.values.contains(source)
              }) else { return nil }
        return PupilPlateRegistration(layer:plate)
    }

    /// Reorient an existing independent hidden alpha plate on its original
    /// texel grid. Keep the pivot, plane, XY/opacity motion, image bytes and
    /// every authored receiver row. Do not move a reused original.
    @discardableResult static func registerPupilPlate(target:UUID,source:UUID,_ setting:PupilPlateRegistration,
                                                      in p:inout Project) throws -> UUID {
        guard let before = pupilPlateRegistration(target:target,source:source,in:p),
              let i = p.layerIndex(source) else { throw Problem.plateRegistration }
        guard before != setting else { throw Problem.unchanged }
        var draft = p
        draft.layers[i].anim.rotation = Track(defaultValue:Double(setting.degrees))
        draft.layers[i].anim.scaleX = Track(defaultValue:setting.mirrored ? -1 : 1)
        draft.layers[i].anim.scaleY = Track(defaultValue:setting.mirroredY ? -1 : 1)
        try ProjectFile.validate(draft)
        p = draft
        return target
    }

    static let pupilPlateOffsetRange = -64.0...64.0
    static let pupilPlateOffsetStep = 0.25

    static func validPupilPlateOffset(_ delta:Vec2) -> Bool {
        [delta.x,delta.y].allSatisfy {
            pupilPlateOffsetRange.contains($0) && Int(exactly:$0/pupilPlateOffsetStep) != nil
        } && delta != .zero
    }

    /// Translate the texel bounds and their pivot together in stage axes.
    /// This is a fixed registration even under existing XY keys, rotations
    /// and reflections. It neither resamples the pixels nor changes tracks.
    @discardableResult static func offsetPupilPlate(target:UUID,source:UUID,_ delta:Vec2,
                                                    in p:inout Project) throws -> UUID {
        guard validPupilPlateOffset(delta),
              pupilPlateRegistration(target:target,source:source,in:p) != nil,
              let i = p.layerIndex(source) else { throw Problem.plateOffset }
        let before = p.layers[i]
        let rect = before.bounds.offsetBy(delta), pivot = before.pivot + delta
        let limit = -1_000_000.0...1_000_000.0
        guard rect.size == before.bounds.size,
              [rect.minX,rect.minY,rect.maxX,rect.maxY,pivot.x,pivot.y].allSatisfy(limit.contains),
              rect.minX-before.bounds.minX == delta.x, rect.minY-before.bounds.minY == delta.y,
              pivot.x-before.pivot.x == delta.x, pivot.y-before.pivot.y == delta.y
        else { throw Problem.plateOffset }
        var draft = p
        draft.layers[i].bounds = rect
        draft.layers[i].pivot = pivot
        try ProjectFile.validate(draft)
        p = draft
        return target
    }

    enum Revision {
        case strength(Double)
        case before(UUID)
        case after(UUID)
    }

    /// A named operand replaces one field or moves one row. All flags,
    /// original operands and nested/live references remain authored.
    @discardableResult static func revise(target:UUID,source:UUID,_ edit:Revision,
                                          in p:inout Project) throws -> UUID {
        guard let owner = p.layer(target), var stack = owner.maskStack,
              let i = stack.firstIndex(where:{ $0.source == source }) else { throw Problem.settings }
        switch edit {
        case .strength(let amount):
            guard (0...1).contains(amount) else { throw Problem.settings }
            stack[i].opacity = amount
        case .before(let anchor),.after(let anchor):
            guard source != anchor else { throw Problem.settings }
            let item = stack.remove(at:i)
            guard let j = stack.firstIndex(where:{ $0.source == anchor }) else { throw Problem.settings }
            if case .after = edit { stack.insert(item,at:j+1) }
            else { stack.insert(item,at:j) }
        }
        guard stack != owner.maskStencils else { throw Problem.unchanged }
        return try apply(.set(target:target,entries:stack),in:&p)
    }

    enum Problem: LocalizedError {
        case target, owner, settings, source, nested, png, fillOnly, unchanged, plateRegistration, plateOffset
        var errorDescription: String? {
            switch self {
            case .target: return "选择图像、矢量、文字、隔离合成组或支持组合成的粒子作为受蒙版影响的内容。缝补层不支持。"
            case .owner: return "请在来源工程编辑引用图层。"
            case .settings: return "请选择 1 至 8 个不重复的蒙版源，强度为 0 至 100%。"
            case .source: return "普通蒙版源须为无特效矢量或未变形的 PNG。把隔离组用作来源时请选择组合成蒙版。"
            case .nested: return "普通蒙版不能以自身或另一层的蒙版结果为来源。请用无循环的组合成蒙版。"
            case .png: return "蒙版源的 PNG 素材缺失或无效。"
            case .plateRegistration: return "请选择本层独用、隐藏、未绑定的平行有限光圈 RGBA 蒙版。支持固定 0° 至 359° 整数旋转，可独立选原图水平、垂直镜像。"
            case .plateOffset: return "请选择独用的隐藏 RGBA 蒙版，用 0.25 像素步长在各轴 ±64 像素内偏移，至少一个轴非零。"
            case .unchanged: return "指定蒙版的位置或强度没有变化。"
            case .fillOnly: return "排除描边只适用于无特效的矢量蒙版来源，不适用于豁免层、位图或其他非矢量层。"
            }
        }
    }

    enum SourceAvailability { case candidate, projectedText, none }

    private static func eligibleReceiver(_ l:Layer) -> Bool {
        (l.isRenderable || (l.kind == .group && l.isolatedGroup == true)) && l.jointPatch == nil
    }

    static func sourceAvailability(in p:Project) -> SourceAvailability {
        let owned = Set(p.linkedSceneList.flatMap { $0.layers.values })
        let candidates = p.layers.filter { !owned.contains($0.id) && eligibleReceiver($0) }
        let receivers = Set(candidates.map(\.id))
        guard receivers.count >= 2 else { return .none }
        let assets = Set(p.assets.map(\.id))
        let raw = candidates.contains { l in
            guard !l.hasVisualEffects, l.maskLayerID == nil, l.maskStack == nil else { return false }
            if l.kind == .vector { return l.art?.isEmpty == false }
            if l.kind == .image, let id = l.assetID {
                return !l.hasCurvers && !l.deformsBitmap && !l.bounds.isEmpty && assets.contains(id)
            }
            return false
        }
        if raw { return .candidate }
        return CompositeMaskGraph.discoverSource(in:p,receivers:receivers,excluding:owned,assets:assets)
    }

    @discardableResult static func apply(_ edit: Edit, in p: inout Project) throws -> UUID {
        let id: UUID
        switch edit { case .set(let key, _), .clear(let key): id = key }
        guard let i = p.layerIndex(id), (p.layers[i].isRenderable || p.layers[i].isolatedGroup == true), p.layers[i].jointPatch == nil
        else { throw Problem.target }
        let linked = Set(p.linkedSceneList.flatMap { $0.layers.values })
        guard !linked.contains(id) else { throw Problem.owner }
        guard p.layers[i].followsMaterialSurface != true else { throw LiveMaterialLink.Problem }
        switch edit {
        case .clear:
            guard p.layers[i].memberMask?.seed != .stack else { throw MemberMask.Problem.seed }
            var draft = p
            draft.layers[i].installMaskStack([])
            if !CompositeMaskGraph.sources(in:p.layers).isEmpty {
                // Clearing the last external use of a source cannot strand
                // authored particle masks in a now-unsupported standalone project.
                try validate(draft)
                try GroupCompositeEdit.validate(draft)
            }
            p = draft
        case .set(_, let entries):
            guard !entries.isEmpty, entries.count <= MaskStencil.limit else { throw Problem.settings }
            guard !entries.contains(where: { linked.contains($0.source) }) else { throw Problem.owner }
            guard !p.layers.contains(where: { $0.maskStencils.contains(where: { $0.source == id && $0.composited != true }) })
            else { throw Problem.nested }
            var draft = p
            draft.layers[i].installMaskStack(entries)
            try validate(draft)
            if draft.layers.contains(where:{ $0.memberMask != nil }) || !CompositeMaskGraph.sources(in:draft.layers).isEmpty {
                try GroupCompositeEdit.validate(draft)
            }
            for entry in entries where entry.composited != true {
                guard let source = draft.layer(entry.source), !source.hasVisualEffects else { throw Problem.source }
                if source.kind == .image {
                    guard !source.deformsBitmap else { throw Problem.source }
                    guard let png = draft.assets.first(where: { $0.id == source.assetID })?.pngBase64,
                          validPNG(png) else { throw Problem.png }
                }
            }
            p = draft
        }
        return id
    }

    static func validPNG(_ text: String) -> Bool {
        guard text.utf8.count <= 64 * 1024 * 1024, let data = Data(base64Encoded:text),
              data.count >= 45, data.starts(with:[137,80,78,71,13,10,26,10,0,0,0,13,73,72,68,82]),
              data.suffix(8).starts(with:[73,69,78,68]) else { return false }
        let w = data[16..<20].reduce(0) { $0 * 256 + Int($1) }
        let h = data[20..<24].reduce(0) { $0 * 256 + Int($1) }
        return (1...16384).contains(w) && (1...16384).contains(h) && w*h <= 67_108_864
    }

    static func validate(_ p: Project) throws {
        guard p.layers.contains(where: { $0.maskStack != nil }) else { return }
        var layers = [UUID: Layer]()
        for l in p.layers {
            guard layers.updateValue(l, forKey:l.id) == nil else { throw Problem.source }
        }
        let assets = Set(p.assets.map(\.id))
        let compositeSources = CompositeMaskGraph.sources(in:p.layers)
        for l in p.layers {
            guard let entries = l.maskStack else {
                // A legacy mask must not be able to silently nest a v2 stack.
                if let source = l.maskLayerID, layers[source]?.maskStack != nil { throw Problem.nested }
                continue
            }
            guard (l.isRenderable || (l.kind == .group && l.isolatedGroup == true)), l.jointPatch == nil else { throw Problem.target }
            if l.kind == .particle {
                guard CompositeMaskGraph.eligibleParticle(l),
                      entries.contains(where:{ $0.composited == true }) ||
                      CompositeMaskGraph.hasSourceAncestor(of:l,sources:compositeSources,layer:{ layers[$0] })
                else { throw CompositeMaskGraph.Problem.particle }
            }
            guard !entries.isEmpty, entries.count <= MaskStencil.limit, entries.first?.source == l.maskLayerID,
                  Set(entries.map(\.source)).count == entries.count, entries.allSatisfy({ (0...1).contains($0.opacity) })
            else { throw Problem.settings }
            for entry in entries {
                guard let source = layers[entry.source], source.jointPatch == nil else { throw Problem.source }
                guard !entry.beginsProduct else { throw Problem.settings }
                if entry.composited == true {
                    guard CompositeMaskGraph.eligibleGroup(source) else { throw CompositeMaskGraph.Problem.source }
                    guard source.id != l.id else { throw CompositeMaskGraph.Problem.cycle }
                    guard entry.excludeStrokes != true else { throw Problem.fillOnly }
                    continue
                }
                guard source.id != l.id, source.maskLayerID == nil, source.maskStack == nil else { throw Problem.nested }
                if entry.excludeStrokes == true && (source.kind != .vector || source.hasVisualEffects) {
                    throw Problem.fillOnly
                }
                switch source.kind {
                case .vector: guard source.art?.isEmpty == false else { throw Problem.source }
                case .image:
                    guard !source.hasCurvers, !source.deformsBitmap, !source.bounds.isEmpty else { throw Problem.source }
                    guard let id = source.assetID, assets.contains(id) else { throw Problem.png }
                default: throw Problem.source
                }
            }
        }
    }
}

// MARK: - File compatibility

// Swift's synthesized Decodable ignores stored-property defaults. Earlier v1 files
// can omit these later, opt-in switches. Keep every original field and wire name.
extension CameraAnimation {
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        zoom = try c.decode(Track.self, forKey: .zoom)
        x = try c.decode(Track.self, forKey: .x)
        y = try c.decode(Track.self, forKey: .y)
        useTrackCenter = try c.decodeIfPresent(Bool.self, forKey: .useTrackCenter) ?? false
        multiplane = try c.decodeIfPresent(MultiplaneCamera.self, forKey: .multiplane)
        exposure = try c.decodeIfPresent(FilmExposure.self, forKey: .exposure)
        try exposure?.validate()
        subjectCues = try c.decodeIfPresent([SubjectCameraCue].self,forKey:.subjectCues)
        smartChannels = try c.decodeIfPresent([SmartChannelTrack].self, forKey: .smartChannels)
    }
}

extension Bone {
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        try self.init(id: c.decode(UUID.self, forKey: .id), name: c.decode(String.self, forKey: .name),
                      parentID: c.decodeIfPresent(UUID.self, forKey: .parentID), head: c.decode(Vec2.self, forKey: .head),
                      length: c.decode(Double.self, forKey: .length), restAngle: c.decode(Double.self, forKey: .restAngle),
                      bendSign: c.decode(Double.self, forKey: .bendSign), colorHex: c.decode(String.self, forKey: .colorHex),
                      tags: c.decode([String].self, forKey: .tags), anim: c.decode(BoneAnimation.self, forKey: .anim),
                      dynamics: c.decodeIfPresent(BoneDynamics.self, forKey: .dynamics),
                      constraints: c.decodeIfPresent(AngleConstraint.self, forKey: .constraints),
                      ikTargetID: c.decodeIfPresent(UUID.self, forKey: .ikTargetID),
                      isIKTarget: c.decodeIfPresent(Bool.self, forKey: .isIKTarget) ?? false)
        controlLabel = try c.decodeIfPresent(String.self, forKey: .controlLabel)
        squashStretch = try c.decodeIfPresent(Double.self, forKey: .squashStretch)
        independentLength = try c.decodeIfPresent(Bool.self, forKey: .independentLength)
        ikChain = try c.decodeIfPresent(IKChain.self, forKey: .ikChain)
        parentCuts = try c.decodeIfPresent([BoneParentCut].self, forKey: .parentCuts)
        ikLocked = try c.decodeIfPresent(Bool.self, forKey: .ikLocked)
        fkFollow = try c.decodeIfPresent(FKFollowSpec.self,forKey:.fkFollow)
        smartChannels = try c.decodeIfPresent([SmartChannelTrack].self, forKey: .smartChannels)
    }
}

/// Common import gate for the project library, Files, iCloud and the JSON inside a pack.
/// Validation is non-destructive: never "repair" references by dropping layers or sounds.
enum ProjectFile {
    enum ReadError: LocalizedError {
        case newerVersion(Int), invalidCanvas, duplicateIDs, invalidLayerComps, invalidRigidBind, invalidFKFollow, invalidSubjectCue, invalidPhotoDefocus, invalidTraceAppearance
        case invalidLayerProduction, invalidControlLabel, invalidPointRig
        var errorDescription: String? {
            switch self {
            case .newerVersion(let version): return "工程格式 v\(version) 较新，请升级 Animuse 后打开。"
            case .invalidCanvas: return "工程的画布尺寸、帧率或时长无效。"
            case .invalidControlLabel: return "控制骨标牌无效：请使用 1–40 字的单行文字。"
            case .invalidLayerProduction: return "图层制作标签、注释或颜色无效。"
            case .invalidTraceAppearance: return "洋葱皮颜色或透明度无效。"
            case .invalidPhotoDefocus: return "摄影景深的焦距、光圈或感光面宽度无效。"
            case .invalidSubjectCue: return "镜头跟随的时间、范围或图层引用无效。"
            case .invalidFKFollow: return "实时错帧跟随的来源、时间、混合或环路无效。"
            case .invalidRigidBind: return "针骨或保姿绑定的骨骼引用、图像或逆矩阵无效。"
            case .invalidPointRig: return "逐点绑定的骨骼、锚点或柔性骨骼范围无效。"
            case .invalidLayerComps: return "图层组合的名称、数量、标识或显隐记录无效。"
            case .duplicateIDs: return "工程中存在重复的图层、骨骼或素材标识。"
            }
        }
    }

    static func decode(_ data: Data) throws -> Project {
        let project = try JSONDecoder().decode(Project.self, from: data)
        try validate(project)
        return project
    }

    static func validate(_ project: Project) throws {
        try LiveMaterialLink.validate(project)
        for layer in project.layers {
            if let ps = layer.particle, let curve = ps.curve {
                guard layer.kind == .particle, layer.art?.isEmpty == false, curve.valid(for:ps) else {
                    throw CurveParticles.Issue.recipe
                }
            }
        }
        var effectBudget = 65_536
        for layer in project.layers where layer.effects?.keys != nil {
            effectBudget -= layer.effects?.keys?.count ?? 0
            guard effectBudget >= 0, [.vector,.text,.image].contains(layer.kind), layer.jointPatch == nil else {
                throw LayerEffects.Failure.invalid
            }
            try layer.effects?.validateKeys()
        }
        try project.mohoOrigin?.validate()
        if let counts = project.mohoSourceCounts, project.mohoOrigin == nil || !counts.valid {
            throw AudioArrangement.Problem.invalidSource
        }
        if let range = project.previewRange, !range.valid(clock:project.frameClock,duration:project.duration) {
            throw ReadError.invalidCanvas
        }
        try project.filmMaster?.validate()
        if let seconds = project.renderCheckpointSeconds, !(1...600).contains(seconds) {
            throw ReadError.invalidCanvas
        }
        guard project.version <= 2 else { throw ReadError.newerVersion(project.version) }
        guard (project.version <= 1 && project.frameRateDenominator == nil) ||
              (project.version == 2 && project.frameRateDenominator == 1001 && [24,30,60].contains(project.fps))
        else { throw ReadError.invalidCanvas }
        guard project.canvasWidth > 0, project.canvasHeight > 0,
              project.canvasWidth <= Double(Int32.max), project.canvasHeight <= Double(Int32.max),
              project.fps > 0, project.fps <= Int(Int32.max), project.duration > 0,
              project.duration * Double(project.fps) < Double(Int.max) else { throw ReadError.invalidCanvas }
        guard Set(project.layers.map(\.id)).count == project.layers.count,
              Set(project.bones.map(\.id)).count == project.bones.count,
              Set(project.assets.map(\.id)).count == project.assets.count else { throw ReadError.duplicateIDs }
        if !project.localLayerReferences.isEmpty {
            let blocked = Set(project.linkedSceneList.flatMap { $0.layers.values })
            let assets = Set(project.assets.map(\.id))
            let ids = Set(project.localLayerReferences.keys).union(project.localLayerReferences.values.map(\.source))
            guard ids.isDisjoint(with:blocked), project.layers.allSatisfy({ row in
                !ids.contains(row.id) || row.assetID.map(assets.contains) != false
            }) else { throw LocalLayerReference.Problem.invalid }
        }
        for bone in project.bones {
            if let label = bone.controlLabel, !Bone.validControlLabel(label) { throw ReadError.invalidControlLabel }
            if let strength = bone.squashStretch {
                guard BoneSquashStretch.valid(strength), strength > 0 else { throw BoneSquashStretch.Problem.strength }
                guard !bone.isIKTarget else { throw BoneSquashStretch.Problem.source }
            }
        }
        if project.bones.contains(where: { $0.fkFollow != nil }) {
            try FKFollowSpec.validateGraph(project.bones)
        }
        if let follow = project.camera.subjectCues,
           !SubjectCameraCue.valid(follow,layers:Set(project.layers.map(\.id))) {
            throw ReadError.invalidSubjectCue
        }
        if let optics=project.camera.multiplane?.photoDefocus,(!optics.valid || !optics.validKeys) { throw ReadError.invalidPhotoDefocus }
        if let appearance=project.traceAppearance,!appearance.valid { throw ReadError.invalidTraceAppearance }
        try CurveDeck.validate(project.curveGroups)
        let comps = project.layerCompList
        // Old layer IDs may legitimately disappear after a local deletion or
        // source refresh. They never match new layers with the same name.
        guard comps.count <= LayerComp.maxCount,
              Set(comps.map(\.id)).count == comps.count,
              Set(comps.map { LayerComp.nameKey($0.name) }).count == comps.count,
              comps.allSatisfy({ LayerComp.cleanName($0.name) == $0.name &&
                  (1...LayerComp.maxLayers).contains($0.visibility.count) }),
              (project.layerCompRestore?.count ?? 0) <= LayerComp.maxLayers
        else { throw ReadError.invalidLayerComps }
        try project.camera.multiplane?.camera3D?.validate()
        try project.camera.exposure?.validate()
        try project.camera.multiplane?.stereo?.validate()
        try GroupCompositeEdit.validate(project)
        try MaskStackEdit.validate(project)
        try project.validatePathFollows()
        try project.validatePaintStyles()
        try PointColors.validate(project)
        try LinkedScene.validateLiveRigMetadata(in:project)
        for link in project.linkedSceneList where link.dependencies != nil { try link.validateDependencies() }
        try LinkedScene.validatePlateMappings(project.linkedSceneList)
        try project.validateActionInstances()
        try project.validateRigSets()
        try project.validateIKChains()
        var laneRoots = Set<UUID>(), laneClips = Set<UUID>()
        let laneSources = Set((project.audioArrangement?.clips ?? []).map(\.id))
        try project.validateSharedCurvers()
        let curverBoneIDs = Set(project.bones.map(\.id))
        let curverMaskIDs = Set(project.layers.flatMap { $0.maskStencils.map(\.source) })
        try SmartChannelTrack.validate(project.camera.smartChannels, bones: curverBoneIDs)
        for bone in project.bones where bone.smartChannels != nil {
            try SmartChannelTrack.validate(bone.smartChannels, bones: curverBoneIDs, bone: bone.id)
        }
        var windows = 0
        for layer in project.layers {
            if layer.switchChildInterpolation == true && !VectorSwitchInterpolation.ordinary(layer) {
                throw VectorSwitchInterpolation.Problem.owner
            }
            if let patch = layer.jointPatch, patch.liveFill == true {
                windows += 1
                guard windows <= 128 else { throw JointPatchSpec.Invalid() }
                try patch.validateWindow(layer,in:project)
            }
            if let block = layer.timelineBlock, !block.valid || layer.stageLane?.clip != nil {
                throw ReadError.invalidLayerProduction
            }
            if let production = layer.production, !production.valid { throw ReadError.invalidLayerProduction }
            if layer.smartChannels != nil { try SmartChannelTrack.validate(layer.smartChannels, bones: curverBoneIDs, layer: layer) }
            if layer.smartShapes != nil { try layer.validateSmartShapes(bones: curverBoneIDs) }
            if let lane = layer.stageLane {
                try lane.validate(storage: layer)
                if let root = lane.root {
                    guard curverBoneIDs.contains(root), laneRoots.insert(root).inserted else { throw StageLane.Problem.source }
                }
                if let clip = lane.clip {
                    guard laneSources.contains(clip), laneClips.insert(clip).inserted else { throw StageLane.Problem.source }
                }
            }
            if let art = layer.art, art.hasPointLabels {
                guard layer.kind == .vector else { throw VectorPointError.layer }
                try art.validatePointLabels()
            }
            if let art = layer.art, art.hasInk {
                guard layer.kind == .vector else { throw InkError.shape }
                try art.validateInk()
            }
            if let art = layer.art, art.hasArtTracks {
                guard layer.kind == .vector else { throw LiquidShapeError.layer }
                try art.validateArtTracks()
            }
            if let art = layer.art, art.hasLiquidShapes {
                guard layer.kind == .vector else { throw LiquidShapeError.layer }
                try art.validateLiquidShapes()
            }
            try MediaIdentity.validateLeaf(layer.portableLeaf, stamp:layer.externalMedia)
            if let media = layer.externalMedia {
                guard layer.kind == .image || (layer.kind == .switchLayer && layer.mediaSamples != nil)
                else { throw AudioArrangement.Problem.invalidSource }
                try media.validate()
            }
            if let samples = layer.mediaSamples {
                guard layer.kind == .switchLayer, layer.meshStage == nil else { throw AudioArrangement.Problem.invalidSource }
                try samples.validate()
            }
            if let sample = layer.sourceSample {
                guard layer.kind == .image, (0..<180).contains(sample) else { throw AudioArrangement.Problem.invalidSource }
            }
            if let mesh = layer.meshStage {
                guard layer.kind == .switchLayer, mesh.checksums.count == mesh.frames else {
                    throw MeshStage.Failure.geometry
                }
                try mesh.validate()
            }
            if layer.hasPointRig {
                let palette = layer.boundBoneIDs, count = layer.flexibleBoneCount ?? palette.count
                guard layer.kind == .vector, layer.bindingMode == .smooth, (1...60).contains(palette.count),
                      (0...palette.count).contains(count), Set(palette).count == palette.count,
                      palette.allSatisfy(curverBoneIDs.contains), let art = layer.art
                else { throw ReadError.invalidPointRig }
                for shape in art.shapes {
                    guard let slots = shape.pointRig else { continue }
                    guard slots.count == shape.commands.count, slots.allSatisfy({
                        ($0 == -2 && count > 0) || $0 == -1 || palette.indices.contains($0)
                    }) else { throw ReadError.invalidPointRig }
                }
            }
            if layer.hasPoseOffsets || layer.pinOverlayCount != nil {
                let ordinary = layer.skinBaseIDs
                guard (layer.kind == .vector || layer.kind == .image), !layer.hasPointRig,
                      layer.boundBoneIDs.count <= 60, Set(layer.boundBoneIDs).count == layer.boundBoneIDs.count,
                      layer.boundBoneIDs.allSatisfy(curverBoneIDs.contains)
                else { throw ReadError.invalidRigidBind }
                if layer.kind == .image {
                    guard !layer.bounds.isEmpty, layer.bounds.width <= 200_000, layer.bounds.height <= 200_000,
                          !curverMaskIDs.contains(layer.id) || !layer.deformsBitmap,
                          let source = project.assets.first(where:{ $0.id == layer.assetID }),
                          MaskStackEdit.validPNG(source.pngBase64) else { throw ReadError.invalidRigidBind }
                }
                func validInverse(_ inverse: AffineTransform) -> Bool {
                    inverse.array.allSatisfy { abs($0) <= 1e8 } && abs(inverse.a*inverse.d - inverse.b*inverse.c) > 1e-10
                }
                if let inverse = layer.rigidBindOffset {
                    guard layer.bindingMode == .rigid, ordinary.count == 1, validInverse(inverse),
                          layer.smoothBindOffsets == nil else { throw ReadError.invalidRigidBind }
                }
                if let offsets = layer.smoothBindOffsets {
                    guard layer.bindingMode == .smooth, (2...4).contains(offsets.count),
                          offsets.count == ordinary.count, offsets.allSatisfy(validInverse) else { throw ReadError.invalidRigidBind }
                }
                if let n = layer.pinOverlayCount {
                    guard (1...Layer.maxOverlayPins).contains(n), layer.overlayPins.count == n,
                          layer.tags.contains("local-rig:weighted"), !layer.hasCurvers,
                          layer.overlayPins.allSatisfy({ id in
                              guard let bone = project.bone(id), bone.tags.contains("local-rig:pin"),
                                    bone.parentID == nil, bone.parentCuts == nil, bone.length == 0,
                                    bone.localPinRadius != nil else { return false }
                              return true
                          }), !ordinary.contains(where:{ project.bone($0)?.tags.contains("local-rig:pin") == true })
                    else { throw ReadError.invalidRigidBind }
                }
            }
            if layer.hasCurvers {
                if layer.kind == .image && curverMaskIDs.contains(layer.id) { throw CurverError.image }
                if layer.warpCage != nil && layer.kind == .image {
                    guard let image = project.assets.first(where: { $0.id == layer.assetID }),
                          MaskStackEdit.validPNG(image.pngBase64) else { throw CurverError.image }
                }
                try layer.validateCurvers(bones: curverBoneIDs)
            }
            guard let track = layer.pointAnimation else { continue }
            guard layer.kind == .vector, let art = layer.art else { throw VectorPointError.layer }
            try track.validate(for: art)
        }
        try project.audio?.externalMedia?.validate()
        try MediaIdentity.validateLeaf(project.audio?.portableLeaf, stamp:project.audio?.externalMedia)
        try project.audioArrangement?.validate()
        let stems = project.audioArrangement?.clips ?? []
        var pitched = Set<UUID>()
        for layer in project.layers {
            guard let play = layer.stageLane?.playback, let cut = play.window, let id = cut.sound else { continue }
            let stem = stems.first { $0.id == id }
            if cut.pitchFrames != nil {
                guard let stem, let media = layer.mediaSamples, layer.externalMedia != nil,
                      pitched.insert(id).inserted, play.offset == 0, !play.loop, play.clock?.steps.isEmpty != false,
                      let span = layer.stageLane?.span, stem.start == span.start,
                      stem.playbackLength <= span.end-span.start + 2.00001/48_000,
                      cut.matchesPitch(stem,media:media,rate:play.rate)
                else { throw StageLane.Problem.paired }
            } else if stem?.stretchedSamples != nil { throw StageLane.Problem.paired }
        }
        for clip in stems {
            try clip.source.externalMedia?.validate()
            try MediaIdentity.validateLeaf(clip.source.portableLeaf, stamp:clip.source.externalMedia)
        }
        if let lines = project.voiceCues {
            guard lines.count <= 24, Set(lines.map(\.id)).count == lines.count, lines.allSatisfy(\.valid)
            else { throw AudioArrangement.Problem.invalidClip }
        }
        if let mic = project.microphoneDial, mic.input != .level || !mic.valid { throw AudioArrangement.Problem.invalidClip }
        if let pad = project.controllerDial, pad.input == .level || !pad.valid { throw AudioArrangement.Problem.invalidClip }
    }

    static func isFileName(_ text: String) -> Bool {
        !text.isEmpty && text != "." && text != ".." && !text.contains("/") && !text.contains("\\") && !text.contains("\0")
    }
}

// MARK: - Non-destructive master edit decision list
//
// Keep this wire model beside Project so small, explicit-source decoders also
// preserve the EDL when saving an unrelated edit. No callback, path, script or
// document identifier is serialized. Imported shots are frozen pack bytes.
// The editor's own project (source 0) stays live. Structural validation never
// opens an embedded pack, even if an untrusted archive contains nested EDLs.
public struct FilmMaster: Codable, Hashable {
    static let maxSources = 64, maxCuts = 2048, byteLimit = 96 * 1024 * 1024
    struct Source: Codable, Hashable {
        let name: String
        let frames: Int
        let hasAudio: Bool
        let pack: Data
    }
    struct PictureTake: Codable, Hashable {
        var source: Int
        // Relative to the cut's base in-point. A trim and split preserve the
        // offset of every explicitly selected take relative to the same edit.
        var offset: Int
    }
    struct SoundTake: Codable, Hashable {
        var source: Int
        var offset: Int
        /// Verified published sound extent in source frames. Never infer it
        /// from the usually longer picture of a short dialogue take.
        var limit: Int
    }
    struct Cut: Codable, Hashable {
        var source: Int
        var start: Int
        var count: Int
        var scene: String
        var gain: Double = 1
        /// J and L cuts extend the soundtrack, not the picture or scene clock.
        var lead = 0, tail = 0, fadeIn = 0, fadeOut = 0
        var pictureTake: PictureTake?
        var soundTake: SoundTake?
        var soundSource: Int { soundTake?.source ?? source }
        var soundStart: Int {
            let (value,overflow) = start.addingReportingOverflow(soundTake?.offset ?? 0)
            return overflow ? -1 : value
        }
        var pictureSource: Int { pictureTake?.source ?? source }
        var pictureStart: Int {
            let (value,overflow) = start.addingReportingOverflow(pictureTake?.offset ?? 0)
            return overflow ? -1 : value
        }
    }
    enum Problem: LocalizedError {
        case source, range, limit, audio, title, stale, empty, noChange, format, nesting, mix
        var errorDescription: String? {
            switch self {
            case .source: return "镜头源无效或已变化。请重新选取完整的 Animuse 工程包。"
            case .range: return "请检查镜头位置和源帧范围。入点从 0 开始，出点不包含在内。"
            case .limit: return "母时间轴最多 60 分钟、2,048 镜；最多 64 个外部源，共 96 MiB。"
            case .audio: return "增益须在 0–2；先入、延出须有源余量；淡入与淡出不可交叠。最多同时混合 8 条声音。"
            case .title: return "场次名须为 1–50 个单行字符。"
            case .stale: return "工程已修改，请重新打开母时间轴。"
            case .empty: return "母时间轴还没有镜头。"
            case .noChange: return "没有产生新的剪辑。"
            case .format: return "镜头须使用相同画布、相同的精确帧率（1–120 fps）。"
            case .nesting: return "请导入单镜头工程包，不能嵌套母时间轴。"
            case .mix: return "音频未发布或无法读取。请重新应用混音，或选择无声导出。"
            }
        }
    }
    let fps: Int
    var sources: [Source] = []
    var cuts: [Cut] = []
    var frameRateDenominator: Int? = nil
    var frameClock: FrameClock { FrameClock(nominal:fps,denominator:frameRateDenominator) }
    var frames: Int {
        // Saturate one frame beyond the *largest* legal cut. This keeps
        // untrusted counts overflow-safe without truncating >60 Hz reels.
        let overflow = FrameClock.maxProductionFrames + 1
        return cuts.reduce(0) { min(overflow, $0 + min(overflow, max(0, $1.count))) }
    }
    static func nameOK(_ name: String) -> Bool {
        !name.isEmpty && name.utf8.count <= 512 && name.count <= 50 &&
        name.trimmingCharacters(in:.whitespacesAndNewlines) == name &&
        name.rangeOfCharacter(from:.controlCharacters) == nil &&
        !name.contains("://") && !name.contains("\u{2028}") && !name.contains("\u{2029}")
    }
    static func sourceFrames(_ p: Project) throws -> Int {
        guard FrameClock.editingRates.contains(p.fps), p.duration > 0, p.duration <= 3600,
              let n = p.frameClock.count(seconds:p.duration) else { throw Problem.format }
        return max(1,n)
    }

    /// The current timeline is allowed to change after the EDL has been
    /// saved. Never make the whole document unreadable because its cut is
    /// now offline. Resolve source 0 against the live picture before use.
    func validate(in project: Project? = nil) throws {
        guard FrameClock.editingRates.contains(fps), frameRateDenominator == nil ||
              (frameRateDenominator == 1001 && [24,30,60].contains(fps)) else { throw Problem.format }
        if let project, frameClock != project.frameClock { throw Problem.format }
        guard sources.count <= Self.maxSources, cuts.count <= Self.maxCuts,
              frames <= (frameClock.count(seconds:3600) ?? 0) else { throw Problem.limit }
        var budget = Self.byteLimit
        for s in sources {
            guard !s.pack.isEmpty, s.pack.count <= budget else { throw Problem.limit }
            budget -= s.pack.count
            guard Self.nameOK(s.name), (1...(fps*3600)).contains(s.frames) else { throw Problem.source }
        }
        var cursor = 0
        var changes = [(Int,Int)]()
        let total = frames
        func available(_ id:Int) throws -> Int {
            guard (0...sources.count).contains(id) else { throw Problem.source }
            return id == 0 ? (try project.map(Self.sourceFrames) ?? (fps * 3600)) : sources[id-1].frames
        }
        for c in cuts {
            guard Self.nameOK(c.scene) else { throw Problem.title }
            let baseFrames = try available(c.source), soundTotal = try available(c.soundSource)
            if let take = c.soundTake {
                guard (1...(fps*3600)).contains(take.limit) else { throw Problem.range }
                if take.source > 0 && !sources[take.source-1].hasAudio { throw Problem.mix }
            }
            let soundFrames = min(soundTotal,c.soundTake?.limit ?? soundTotal)
            let pictureFrames = try available(c.pictureSource), lo = c.pictureStart, a = c.soundStart
            guard (0..<baseFrames).contains(c.start), (0..<pictureFrames).contains(lo), (0..<soundFrames).contains(a),
                  c.count > 0, c.count <= baseFrames-c.start, c.count <= pictureFrames-lo,
                  c.count <= soundFrames-a else { throw Problem.range }
            guard (0...2).contains(c.gain), (0...a).contains(c.lead),
                  (0...(soundFrames-a-c.count)).contains(c.tail),
                  (0...soundFrames).contains(c.fadeIn), (0...soundFrames).contains(c.fadeOut),
                  c.fadeIn + c.fadeOut <= c.lead + c.count + c.tail else { throw Problem.audio }
            if c.gain > 0 && (c.soundSource == 0 || sources[c.soundSource-1].hasAudio) {
                changes.append((max(0, cursor - c.lead),1))
                changes.append((min(total, cursor + c.count + c.tail),-1))
            }
            cursor += c.count
        }
        changes.sort { a,b in a.0 == b.0 ? a.1 < b.1 : a.0 < b.0 }
        var voices = 0
        for event in changes {
            voices += event.1
            guard voices <= 8 else { throw Problem.audio }
        }
    }

    /// Explicit alternate takes cannot silently substitute a partial or
    /// unpublished soundtrack. Legacy cuts retain their old silence/pad policy.
    static func audibleFrames(_ source:Project) throws -> Int {
        guard let track = source.audio, track.duration.isFinite, track.duration > 0 else { throw Problem.mix }
        if let mix = source.audioArrangement, !mix.clips.isEmpty, !mix.isPublished(in:source) { throw Problem.mix }
        let count = try sourceFrames(source)
        let duration = min(track.duration+1.0001/48_000,source.duration)
        let n = min(count,Int((duration*source.frameRate+1e-8).rounded(.down)))
        guard n > 0 else { throw Problem.mix }
        return n
    }
    static func validateAudibleSpan(_ c:Cut,in source:Project) throws {
        let start = c.soundStart
        guard (0..<FrameClock.maxProductionFrames).contains(start),
              c.count > 0, c.count <= FrameClock.maxProductionFrames-start,
              (0...start).contains(c.lead), (0...(FrameClock.maxProductionFrames-start-c.count)).contains(c.tail),
              start+c.count+c.tail <= (try audibleFrames(source))
        else { throw Problem.mix }
    }

    func index(at frame: Int) -> (cut: Int, source: Int, frame: Int)? {
        guard frame >= 0, frame < frames else { return nil }
        var remaining = frame
        for (i,c) in cuts.enumerated() {
            guard (1...FrameClock.maxProductionFrames).contains(c.count), (0..<FrameClock.maxProductionFrames).contains(c.start) else { return nil }
            if remaining < c.count {
                guard (0..<FrameClock.maxProductionFrames).contains(c.pictureStart) else { return nil }
                return (i, c.pictureSource, c.pictureStart + remaining)
            }
            remaining -= c.count
        }
        return nil
    }
}

extension Project {
    /// Validate the complete proposed edit before it can replace a valid one.
    /// No undo entry or media read is needed on failure.
    mutating func editFilmMaster(_ body: (inout FilmMaster) throws -> Void) throws {
        var m = filmMaster ?? FilmMaster(fps:fps,frameRateDenominator:frameRateDenominator)
        try body(&m)
        try m.validate(in:self)
        let next = m.sources.isEmpty && m.cuts.isEmpty ? nil : m
        guard next != filmMaster else { throw FilmMaster.Problem.noChange }
        filmMaster = next
    }
    mutating func masterInsert(source:Int, start:Int, count:Int, at:Int, scene:String) throws {
        try editFilmMaster { m in
            guard (0...m.cuts.count).contains(at) else { throw FilmMaster.Problem.range }
            m.cuts.insert(.init(source:source,start:start,count:count,scene:scene),at:at)
        }
    }
    mutating func masterMove(from:Int, to:Int) throws {
        try editFilmMaster { m in
            guard m.cuts.indices.contains(from), m.cuts.indices.contains(to) else { throw FilmMaster.Problem.range }
            let c = m.cuts.remove(at:from); m.cuts.insert(c,at:to)
        }
    }
    mutating func masterRemove(at:Int) throws {
        try editFilmMaster { m in
            guard m.cuts.indices.contains(at) else { throw FilmMaster.Problem.range }
            m.cuts.remove(at:at)
        }
    }
    mutating func masterTrim(at:Int, start:Int, count:Int) throws {
        try editFilmMaster { m in
            guard m.cuts.indices.contains(at) else { throw FilmMaster.Problem.range }
            m.cuts[at].start = start; m.cuts[at].count = count
        }
    }
    mutating func masterReplacePicture(at:Int, source:Int, start:Int) throws {
        try editFilmMaster { m in
            guard m.cuts.indices.contains(at), (0...m.sources.count).contains(source),
                  (0..<FrameClock.maxProductionFrames).contains(start) else { throw FilmMaster.Problem.range }
            let cut = m.cuts[at]
            guard (0..<FrameClock.maxProductionFrames).contains(cut.start) else { throw FilmMaster.Problem.range }
            m.cuts[at].pictureTake = cut.source == source && cut.start == start
                ? nil : .init(source:source,offset:start-cut.start)
        }
    }
    mutating func masterReplaceSound(at:Int, source:Int, start:Int, limit:Int) throws {
        try editFilmMaster { m in
            guard m.cuts.indices.contains(at), (0...m.sources.count).contains(source),
                  (0..<FrameClock.maxProductionFrames).contains(start) else { throw FilmMaster.Problem.range }
            let cut = m.cuts[at]
            guard cut.gain > 0, (0..<FrameClock.maxProductionFrames).contains(cut.start),
                  start < limit, cut.count <= limit-start, cut.lead <= start, cut.tail <= limit-start-cut.count
            else { throw FilmMaster.Problem.audio }
            m.cuts[at].soundTake = cut.source == source && cut.start == start
                ? nil : .init(source:source,offset:start-cut.start,limit:limit)
        }
    }
    mutating func masterSound(at:Int, gain:Double, lead:Int, tail:Int, fadeIn:Int, fadeOut:Int) throws {
        try editFilmMaster { m in
            guard m.cuts.indices.contains(at) else { throw FilmMaster.Problem.range }
            m.cuts[at].gain = gain; m.cuts[at].lead = lead; m.cuts[at].tail = tail
            m.cuts[at].fadeIn = fadeIn; m.cuts[at].fadeOut = fadeOut
        }
    }
    mutating func masterScene(at:Int, scene:String) throws {
        try editFilmMaster { m in
            guard m.cuts.indices.contains(at) else { throw FilmMaster.Problem.range }
            m.cuts[at].scene = scene
        }
    }
    /// Unused imported shots may be removed without changing any other
    /// reference; a used source is never dropped under an existing cut.
    mutating func masterDropSource(_ source:Int) throws {
        try editFilmMaster { m in
            guard source > 0, source <= m.sources.count,
                  !m.cuts.contains(where: { $0.source == source || $0.pictureSource == source || $0.soundSource == source })
            else { throw FilmMaster.Problem.source }
            m.sources.remove(at:source-1)
            for i in m.cuts.indices {
                if m.cuts[i].source > source { m.cuts[i].source -= 1 }
                if let take = m.cuts[i].pictureTake, take.source > source {
                    m.cuts[i].pictureTake?.source = take.source-1
                }
                if let take = m.cuts[i].soundTake, take.source > source {
                    m.cuts[i].soundTake?.source = take.source-1
                }
            }
        }
    }
    var masterSummary: String { masterSummary(start:0) }
    func masterSummary(start: Int) -> String {
        let m = filmMaster ?? FilmMaster(fps:fps,frameRateDenominator:frameRateDenominator)
        var lines = ["母时间轴 · \(m.frameClock.label) fps · \(m.frames) 帧 · \(m.cuts.count) 镜 · 只读，未导出",
                     "源0 当前时间线 \((try? FilmMaster.sourceFrames(self)) ?? 0) 帧 \(audio == nil ? "无声" : "有声")"]
        for (i,s) in m.sources.enumerated() {
            lines.append("源\(i+1) \(s.frames) 帧 \(s.hasAudio ? "有声" : "无声")")
        }
        if (try? m.validate(in:self)) == nil { lines.append("注意：源范围或帧率已变化，需修订后导出。") }
        let first = min(m.cuts.count,max(0,start))
        var cursor = 0
        for (i,c) in m.cuts.enumerated() {
            if i >= first && i < first+24 {
                let picture = c.pictureTake == nil ? "" : " · 画面源\(c.pictureSource) 入\(c.pictureStart)"
                let sound = c.soundTake == nil ? "" : " · 声音源\(c.soundSource) 入\(c.soundStart)"
                lines.append("镜\(i+1) index=\(i) @\(cursor) 源\(c.source) start=\(c.start) count=\(c.count) gain=\(c.gain) lead=\(c.lead) tail=\(c.tail) fadeIn=\(c.fadeIn) fadeOut=\(c.fadeOut)" + picture + sound)
            }
            cursor += c.count
        }
        if m.cuts.count > first + 24 { lines.append("next=\(first + 24)") }
        return lines.joined(separator:"\n")
    }
}

extension Project {
    mutating func masterDuplicate(at:Int, to:Int) throws {
        try editFilmMaster { m in
            guard m.cuts.indices.contains(at), (0...m.cuts.count).contains(to) else { throw FilmMaster.Problem.range }
            let copy = m.cuts[at]
            m.cuts.insert(copy, at:to)
        }
    }
    /// Move an adjacent shared boundary, not either shot independently. The
    /// right source clocks advance by the same integer as its master start;
    /// every sample/frame still presented from either source keeps its phase.
    mutating func masterRoll(after left:Int, by frames:Int) throws {
        guard let original = filmMaster, original.cuts.count > 1,
              (0..<(original.cuts.count-1)).contains(left),
              (-1200...1200).contains(frames), frames != 0 else { throw FilmMaster.Problem.range }
        try original.validate(in:self)
        try editFilmMaster { m in
            let right = left+1
            let first = m.cuts[left].count+frames
            let second = m.cuts[right].count-frames
            guard first > 0, second > 0 else { throw FilmMaster.Problem.range }
            m.cuts[left].count = first
            m.cuts[right].count = second
            m.cuts[right].start += frames
            // Keep both optional A/V takes, names, gain and relative
            // fade/handle lengths. The usual whole-EDL validator recomputes
            // limits, including BOTH shifted source handles.
        }
    }

    /// Slide the middle shot as a unit. The adjacent compensating edits
    /// preserve their absolute source phase; the central take and its
    /// original clip-relative phase are never rewritten.
    mutating func masterSlide(at center:Int, by frames:Int) throws {
        guard let original = filmMaster, original.cuts.count > 2,
              (1..<(original.cuts.count-1)).contains(center),
              (-1200...1200).contains(frames), frames != 0 else { throw FilmMaster.Problem.range }
        try original.validate(in:self)
        try editFilmMaster { m in
            let left = center-1, right = center+1
            let first = m.cuts[left].count+frames
            let last = m.cuts[right].count-frames
            guard first > 0, last > 0 else { throw FilmMaster.Problem.range }
            m.cuts[left].count = first
            m.cuts[right].count = last
            m.cuts[right].start += frames
            // The middle EDL record is bit-for-bit the one the user already
            // selected. Only its timeline placement moved. In/out overrides
            // on both neighbors keep their offsets against the base clock.
        }
    }

    /// Remove a half-open range in master frames, not source frames.
    /// Written clocks only: preserve media/dry stems, gain, remaining
    /// source phase and any envelope outside the removed interval.
    mutating func masterExtract(_ range:Range<Int>) throws {
        guard let original = filmMaster, !range.isEmpty, range.lowerBound >= 0,
              range.upperBound <= original.frames, range.count < original.frames
        else { throw FilmMaster.Problem.range }
        try original.validate(in:self)
        let lo = range.lowerBound, hi = range.upperBound
        try editFilmMaster { m in
            var result = [FilmMaster.Cut]()
            var first = 0
            for c in m.cuts {
                let stop = first+c.count
                defer { first = stop }
                // Clip audible edges to the original reel extent. A removed
                // take's J/L must not silently eat any surviving frames.
                let ear = max(0,first-c.lead), release = min(original.frames,stop+c.tail)
                if stop <= lo {
                    guard c.gain == 0 || release <= lo else { throw FilmMaster.Problem.audio }
                    result.append(c); continue
                }
                if first >= hi {
                    guard c.gain == 0 || ear >= hi else { throw FilmMaster.Problem.audio }
                    result.append(c); continue
                }

                if first < lo {
                    var keep = c; keep.count = lo-first
                    // The new edge must not truncate the old attack or
                    // replace a release audible in the retained window.
                    guard c.gain == 0 || (c.fadeIn <= c.lead+keep.count &&
                          lo <= stop+c.tail-c.fadeOut) else { throw FilmMaster.Problem.audio }
                    keep.tail = 0; keep.fadeOut = 0
                    keep.fadeIn = min(keep.fadeIn,keep.lead+keep.count)
                    result.append(keep)
                } else if c.gain > 0, ear < lo { throw FilmMaster.Problem.audio }

                if stop > hi {
                    var keep = c; keep.start += hi-first; keep.count = stop-hi
                    guard c.gain == 0 || (c.fadeOut <= keep.count+c.tail &&
                          hi >= first-c.lead+c.fadeIn) else { throw FilmMaster.Problem.audio }
                    keep.lead = 0; keep.fadeIn = 0
                    keep.fadeOut = min(keep.fadeOut,keep.count+keep.tail)
                    result.append(keep)
                } else if c.gain > 0, release > hi { throw FilmMaster.Problem.audio }
            }
            guard !result.isEmpty else { throw FilmMaster.Problem.empty }
            m.cuts = result
        }
    }

    /// Relocate a contiguous master-frame range, resolving the landing point
    /// in the ORIGINAL clock. Preserve the exact ordered source intervals and
    /// internal transitions; no survivor loses J/L or retained fade samples.
    /// Refuse an ambiguous or unsafe splice rather than auto-fading a boundary.
    mutating func masterRelocate(_ range:Range<Int>, before landing:Int) throws {
        guard let original = filmMaster, !range.isEmpty, range.lowerBound >= 0,
              range.upperBound <= original.frames, (0...original.frames).contains(landing),
              landing < range.lowerBound || landing > range.upperBound else { throw FilmMaster.Problem.range }
        try original.validate(in:self)

        // "Solo" an interval without rebuilding the source clocks. The same
        // protected partition as ripple extract validates both edges; prefixes
        // are removed last so neither boundary is interpreted in a shifted clock.
        func solo(_ project:Project, from:Int,to:Int) throws -> [FilmMaster.Cut] {
            let total = project.filmMaster?.frames ?? 0
            guard (0...total).contains(from), from <= to, to <= total else { throw FilmMaster.Problem.range }
            if from == to { return [] }
            var draft = project
            if to < total { try draft.masterExtract(to..<total) }
            if from > 0 { try draft.masterExtract(0..<from) }
            guard let section = draft.filmMaster, section.frames == to-from else { throw FilmMaster.Problem.range }
            return section.cuts
        }

        var rest = self
        try rest.masterExtract(range)
        let moved = try solo(self,from:range.lowerBound,to:range.upperBound)
        let target = landing > range.upperBound ? landing-range.count : landing
        let before = try solo(rest,from:0,to:target)
        let after = try solo(rest,from:target,to:original.frames-range.count)
        guard FilmMaster.protectsSectionEdges(before,head:true,tail:false),
              FilmMaster.protectsSectionEdges(moved,head:before.isEmpty,tail:after.isEmpty),
              FilmMaster.protectsSectionEdges(after,head:false,tail:true) else { throw FilmMaster.Problem.audio }
        let cuts = before + moved + after
        guard cuts.reduce(0,{ $0+$1.count }) == original.frames else { throw FilmMaster.Problem.range }
        try editFilmMaster { $0.cuts = cuts }
    }

    /// A split must not reset an audible fade or lose a J/L handle. Refuse
    /// points in an active fade instead of silently changing its envelope.
    mutating func masterSplit(at:Int, offset:Int) throws {
        try editFilmMaster { m in
            guard m.cuts.indices.contains(at), offset > 0, offset < m.cuts[at].count else { throw FilmMaster.Problem.range }
            var left = m.cuts[at], right = left
            guard left.fadeIn <= left.lead + offset, right.fadeOut <= right.tail + right.count - offset else {
                throw FilmMaster.Problem.audio
            }
            left.count = offset; left.tail = 0; left.fadeOut = 0
            right.start += offset; right.count -= offset; right.lead = 0; right.fadeIn = 0
            m.cuts[at] = left
            m.cuts.insert(right, at:at+1)
        }
    }
}

extension FilmMaster {
    /// Preserve a previously clipped reel edge: authored audio must not
    /// appear once that edge becomes a splice. Check every cut, not only
    /// the edge cut, because a long J/L can reach through shorter neighbors.
    static func protectsSectionEdges(_ cuts:[Cut], head:Bool, tail:Bool) -> Bool {
        let total = cuts.reduce(0) { $0+$1.count }
        var start = 0
        for c in cuts {
            let end = start+c.count
            if c.gain > 0 && ((!head && start-c.lead < 0) || (!tail && end+c.tail > total)) {
                return false
            }
            start = end
        }
        return true
    }

    /// Adjacent shots with the same title form one scene; a later return to
    /// that set is a separate scene and is not moved accidentally.
    func sceneBounds(at index: Int) throws -> Range<Int> {
        guard cuts.indices.contains(index) else { throw Problem.range }
        var first = index, end = index+1
        while first > 0 && cuts[first-1].scene == cuts[index].scene { first -= 1 }
        while end < cuts.count && cuts[end].scene == cuts[index].scene { end += 1 }
        return first..<end
    }
}
extension Project {
    mutating func masterMoveScene(at:Int, direction:Int) throws {
        try editFilmMaster { m in
            guard direction == -1 || direction == 1 else { throw FilmMaster.Problem.range }
            let selection = try m.sceneBounds(at:at)
            let adjacent = try m.sceneBounds(at:direction < 0 ? selection.lowerBound - 1 : selection.upperBound)
            let left = direction < 0 ? adjacent : selection, right = direction < 0 ? selection : adjacent
            let moved = Array(m.cuts[right]) + Array(m.cuts[left])
            m.cuts.replaceSubrange(left.lowerBound..<right.upperBound,with:moved)
        }
    }
}

/// One transaction for the Properties panel and reviewed director edits.
extension Project {
    func mayKeyEffect(_ layer:Layer) -> Bool {
        [.vector,.text,.image].contains(layer.kind) && layer.jointPatch == nil &&
        !linkedSceneList.contains { $0.layers.values.contains(layer.id) } &&
        !layers.contains { l in l.maskStencils.contains { $0.source == layer.id && ($0.excludeStrokes == true || l.isolatedGroup == true) } }
    }
    mutating func changeLayerEffect(_ id:UUID, at t:Double, _ change:(inout LayerEffects)throws->Void) throws {
        guard t.isFinite, (0...duration).contains(t), let i = layerIndex(id), mayKeyEffect(layers[i]) else {
            throw LayerEffects.Failure.unavailable
        }
        var effects = layers[i].effectSettings
        try change(&effects)
        var draft = self
        draft.layers[i].effects = effects.isActive ? effects : nil
        try ProjectFile.validate(draft)
        self = draft
    }
}


// Checked both when opening/mutating a document and on the live render path; a bad,
// dangling or stripped ordinary mask never exposes the underlying overpaint.
enum LiveMaterialLink {
    struct Failure: LocalizedError {
        var errorDescription: String? { "原生材质依赖同组的实色矢量表面。不能单独清空材质蒙版或把它改成不支持的变形；请在原画母版返修绑定，或删除对应材质。" }
    }
    static let Problem=Failure()
    static func source(of row: Layer, lookup: (UUID)->Layer?) -> Layer? {
        guard row.followsMaterialSurface == true, row.kind == .vector, row.childIDs.isEmpty,
              !row.hasVisualEffects, row.boundBoneIDs.isEmpty, row.jointPatch == nil,
              let id=row.maskLayerID, row.id != id, let source=lookup(id), source.kind == .vector,
              source.followsMaterialSurface != true, source.art?.isEmpty == false, source.childIDs.isEmpty,
              source.maskStencils.isEmpty, source.jointPatch==nil, !source.hasVisualEffects,
              source.boundBoneIDs.isEmpty || (source.boundBoneIDs.count==1 && source.bindingMode == .rigid),
              !source.hasCurvers, source.warpCage == nil, source.pathFollow?.bend != true,
              row.planeDistance==nil, row.planeTravel==nil, source.planeDistance==nil, source.planeTravel==nil,
              row.maskStencils == [MaskStencil(source:id,excludeStrokes:true)], let common=source.parentID else { return nil }
        var cursor=row.parentID, seen=Set<UUID>()
        while let parent=cursor, seen.insert(parent).inserted, seen.count<=64 {
            if parent==common { return lookup(common)?.kind == .group ? source:nil }
            guard let l=lookup(parent), l.kind == .group, l.planeDistance==nil, l.planeTravel==nil else { return nil }
            cursor=l.parentID
        }
        return nil
    }
    static func validate(_ p:Project)throws {
        guard p.layers.contains(where:{ $0.followsMaterialSurface != nil }) else {return}
        var rows=[UUID:Layer]()
        for l in p.layers { guard rows.updateValue(l,forKey:l.id)==nil else {throw Problem} }
        for l in p.layers where l.followsMaterialSurface != nil {
            guard source(of:l,lookup:{rows[$0]}) != nil else {throw Problem}
        }
    }
}
