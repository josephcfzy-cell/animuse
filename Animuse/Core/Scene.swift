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
    public static let night = Gradient(fromHex: "#0B1D3A", toHex: "#2B1055", angleDeg: 90)
    public static let sunset = Gradient(fromHex: "#FF7E5F", toHex: "#FEB47B", angleDeg: 90)
    public static let sky = Gradient(fromHex: "#7FC8F8", toHex: "#E0F4FF", angleDeg: 90)
    public static let mint = Gradient(fromHex: "#0F9B8E", toHex: "#D7FFEC", angleDeg: 90)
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
    public var isActive: Bool { shadow || glow || outline || blur > 0 }
    /// Transparent padding (design units) the raster needs so effects are not clipped; the mesh uses the same value.
    public var padding: Double {
        isActive ? outlineWidth + glowRadius + shadowBlur + max(abs(shadowOffset.x), abs(shadowOffset.y)) + blur * 2 + 4 : 0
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
    public init(text: String, fontSize: Double = 96, colorHex: String = "#FFFFFF", bold: Bool = true, alignment: String = "center", strokeHex: String? = nil, tracking: Double = 0, strokeWidth: Double = 0.06, boxWidth: Double = 0) {
        self.text = text; self.fontSize = fontSize; self.colorHex = colorHex; self.bold = bold; self.alignment = alignment; self.strokeHex = strokeHex
        self.tracking = tracking; self.strokeWidth = strokeWidth; self.boxWidth = boxWidth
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
    public var displayName: String {
        switch self {
        case .normal: return "正常"; case .multiply: return "正片叠底"; case .screen: return "滤色"
        case .add: return "线性减淡(添加)"; case .darken: return "变暗"; case .lighten: return "变亮"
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
    public init(stiffness: Double = 140, damping: Double = 11, wind: Double = 0, floorY: Double? = nil, collide: Bool = false, radius: Double = 12, clothCoupling: Double = 0, selfCollide: Bool = false, tearDistance: Double = 0) {
        self.stiffness = stiffness; self.damping = damping; self.wind = wind; self.floorY = floorY; self.collide = collide; self.radius = radius
        self.clothCoupling = clothCoupling; self.selfCollide = selfCollide; self.tearDistance = tearDistance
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
                t.keys.append(Keyframe(time: k.time - f0, value: k.value, easing: k.easing))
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
        var bones: [UUID: BoneAnimation] = [:]
        for b in project.bones where !b.anim.isEmpty { bones[b.id] = sliceBone(b.anim) }
        var layers: [UUID: LayerAnimation] = [:]
        for l in project.layers where !l.anim.isEmpty { layers[l.id] = sliceLayer(l.anim) }
        return ActionClip(name: name, duration: max(0.1, f1 - f0), bones: bones, layers: layers)
    }

    /// Writes the clip's keys (shifted by `start`) over the project's tracks.
    public static func apply(_ clip: ActionClip, to project: inout Project, at start: Double) {
        func merge(_ track: inout Track, _ keys: [Keyframe]) {
            for k in keys { track.setKey(time: start + k.time, value: k.value, easing: k.easing) }
        }
        for (id, anim) in clip.bones {
            guard let i = project.boneIndex(id) else { continue }
            merge(&project.bones[i].anim.rotation, anim.rotation.keys)
            merge(&project.bones[i].anim.x, anim.x.keys)
            merge(&project.bones[i].anim.y, anim.y.keys)
            merge(&project.bones[i].anim.scaleX, anim.scaleX.keys)
            merge(&project.bones[i].anim.scaleY, anim.scaleY.keys)
        }
        for (id, anim) in clip.layers {
            guard let i = project.layerIndex(id) else { continue }
            merge(&project.layers[i].anim.x, anim.x.keys)
            merge(&project.layers[i].anim.y, anim.y.keys)
            merge(&project.layers[i].anim.rotation, anim.rotation.keys)
            merge(&project.layers[i].anim.scaleX, anim.scaleX.keys)
            merge(&project.layers[i].anim.scaleY, anim.scaleY.keys)
            merge(&project.layers[i].anim.opacity, anim.opacity.keys)
            merge(&project.layers[i].anim.switchIndex, anim.switchIndex.keys)
        }
    }

    /// Loops the whole clip [from, to] `times` extra times (Moho's "Cycle").
    @discardableResult
    public static func cycle(_ project: inout Project, from: Double, to: Double, times: Int) -> Double {
        let f0 = min(from, to), f1 = max(from, to), len = max(0.05, f1 - f0)
        let clip = save(project, name: "cycle", from: f0, to: f1)
        for i in 1...max(1, times) { apply(clip, to: &project, at: f0 + len * Double(i)) }
        return f0 + len * Double(max(1, times) + 1)
    }
}
