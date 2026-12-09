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

public struct VectorShape: Codable, Hashable {
    public var fillHex: String
    public var strokeHex: String?
    public var strokeWidth: Double
    public var commands: [PathCommand]
    public var opacity: Double
    /// Optional gradient fill (overrides fillHex when present).
    public var gradient: Gradient?

    public init(fillHex: String, strokeHex: String? = nil, strokeWidth: Double = 0, commands: [PathCommand], opacity: Double = 1, gradient: Gradient? = nil) {
        self.fillHex = fillHex; self.strokeHex = strokeHex; self.strokeWidth = strokeWidth
        self.commands = commands; self.opacity = opacity; self.gradient = gradient
    }
}

public struct VectorArt: Codable, Hashable {
    public var shapes: [VectorShape]
    public var bounds: Rect

    public init(shapes: [VectorShape], bounds: Rect? = nil) {
        self.shapes = shapes
        self.bounds = bounds ?? VectorArt.computeBounds(shapes)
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

public struct Layer: Codable, Hashable, Identifiable {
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
    public var boundBoneIDs: [UUID]
    public var bindingMode: BindingMode
    public var tags: [String]
    public var anim: LayerAnimation
    public var text: TextSpec?
    public var particle: ParticleSettings?
    public var effects: LayerEffects?
    /// Per-vertex weight overrides painted with the weight brush (grid vertex index → bone weights).
    public var weightOverrides: [Int: [UUID: Double]]?
    /// Compositing mode.
    public var blendMode: BlendMode?
    /// Another renderable layer used as an alpha stencil for this one.
    public var maskLayerID: UUID?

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
    public var isContainer: Bool { kind == .group || kind == .switchLayer }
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
    public var colorHex: String
    public var tags: [String]
    public var anim: BoneAnimation
    /// When set, PhysicsBaker turns this bone into a damped spring (hair / tail follow-through).
    public var dynamics: BoneDynamics?
    /// Optional rotation limits relative to the rest pose.
    public var constraints: AngleConstraint?
    /// When set, this bone's two-bone chain (parent + itself) aims at the target bone every frame (live IK, no bake).
    public var ikTargetID: UUID?
    /// Marks this bone as an IK handle: dragging it translates it instead of rotating.
    public var isIKTarget: Bool = false

    public init(id: UUID = UUID(), name: String, parentID: UUID? = nil, head: Vec2 = .zero, length: Double = 60,
                restAngle: Double = 0, bendSign: Double = 1, colorHex: String = "#5AC8FA", tags: [String] = [], anim: BoneAnimation = BoneAnimation(), dynamics: BoneDynamics? = nil, constraints: AngleConstraint? = nil, ikTargetID: UUID? = nil, isIKTarget: Bool = false) {
        self.id = id; self.name = name; self.parentID = parentID; self.head = head; self.length = length
        self.restAngle = restAngle; self.bendSign = bendSign; self.colorHex = colorHex; self.tags = tags; self.anim = anim; self.dynamics = dynamics; self.constraints = constraints
        self.ikTargetID = ikTargetID; self.isIKTarget = isIKTarget
    }
}

public struct CameraAnimation: Codable, Hashable {
    public var zoom = Track(defaultValue: 1)
    public var x = Track(defaultValue: 0)
    public var y = Track(defaultValue: 0)
    public var useTrackCenter = false
    public init() {}
    public var isEmpty: Bool { zoom.isEmpty && x.isEmpty && y.isEmpty }
}

public struct Asset: Codable, Hashable, Identifiable {
    public var id: UUID
    public var name: String
    public var pngBase64: String
    public init(id: UUID = UUID(), name: String, pngBase64: String) { self.id = id; self.name = name; self.pngBase64 = pngBase64 }
}

public struct AudioTrack: Codable, Hashable {
    public var fileName: String
    public var displayName: String
    public var duration: Double
    public init(fileName: String, displayName: String, duration: Double) {
        self.fileName = fileName; self.displayName = displayName; self.duration = duration
    }
}

public struct Project: Codable, Hashable {
    public var version: Int = 1
    public var name: String
    public var canvasWidth: Double = 1080
    public var canvasHeight: Double = 1920
    public var fps: Int = 30
    public var duration: Double = 4
    public var transparentBackground: Bool = true
    public var backgroundHex: String = "#1C1C1E"
    public var layers: [Layer] = []
    public var bones: [Bone] = []
    public var assets: [Asset] = []
    public var camera: CameraAnimation = CameraAnimation()
    public var audio: AudioTrack?
    public var loop: Bool = true
    public var actions: [ActionClip]?
    public var smartBones: [SmartBone]?
    public var backgroundGradient: Gradient?
    public var markers: [Marker]?
    public var markersList: [Marker] { markers ?? [] }
    public var actionList: [ActionClip] { actions ?? [] }
    public var smartBoneList: [SmartBone] { smartBones ?? [] }

    public init(name: String = "Untitled") { self.name = name }

    // MARK: Lookups

    public func layer(_ id: UUID?) -> Layer? { id.flatMap { l in layers.first { $0.id == l } } }
    public func bone(_ id: UUID?) -> Bone? { id.flatMap { b in bones.first { $0.id == b } } }
    /// Draw order: children of a switch layer inherit their parent's position so they render in place.
    public var sortedLayers: [Layer] {
        func key(_ l: Layer) -> (Int, Int) {
            if let pid = l.parentID, let p = layer(pid) { return (p.order, l.order) }
            return (l.order, 0)
        }
        var pairs: [(layer: Layer, order: Int, sub: Int)] = []
        for l in layers { let k = key(l); pairs.append((l, k.0, k.1)) }
        pairs.sort { a, b in
            if a.order != b.order { return a.order < b.order }
            if a.sub != b.sub { return a.sub < b.sub }
            return a.layer.name < b.layer.name
        }
        return pairs.map { $0.layer }
    }

    /// Bones ordered so parents come before children (stable for siblings).
    public var orderedBones: [Bone] {
        var depth: [UUID: Int] = [:]
        func depthOf(_ b: Bone) -> Int {
            if let d = depth[b.id] { return d }
            var d = 0
            var cur: Bone? = b
            var seen = Set<UUID>()
            while let p = cur?.parentID, let pb = bone(p), !seen.contains(p) {
                seen.insert(p); d += 1; cur = pb
            }
            depth[b.id] = d
            return d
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
        bones.removeAll { all.contains($0.id) }
        for i in layers.indices {
            layers[i].boundBoneIDs.removeAll { all.contains($0) }
        }
    }

    public mutating func removeLayer(_ id: UUID) {
        let all = [id] + descendants(ofLayer: id)
        layers.removeAll { all.contains($0.id) }
        for i in layers.indices where layers[i].childIDs.contains(where: { all.contains($0) }) {
            layers[i].childIDs.removeAll { all.contains($0) }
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
