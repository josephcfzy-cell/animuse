import Foundation

public struct CharacterSpec: Codable, Hashable {
    public enum Preset: String, Codable, CaseIterable, Hashable {
        case blob, robot, cat
        public var displayName: String {
            switch self { case .blob: return "Blob"; case .robot: return "Robot"; case .cat: return "Cat" }
        }
    }
    public var preset: Preset
    public var name: String
    public var bodyHex: String
    public var bellyHex: String
    public var accentHex: String
    public var eyeHex: String
    public var scale: Double
    /// Root (hips) position in canvas coordinates.
    public var position: Vec2
    /// Hair / outfit / hat / glasses. nil = the bare factory character.
    public var look: Look?

    public init(preset: Preset = .blob, name: String? = nil, bodyHex: String? = nil, bellyHex: String? = nil,
                accentHex: String? = nil, eyeHex: String? = nil, scale: Double = 1, position: Vec2 = Vec2(540, 1500), look: Look? = nil) {
        self.preset = preset
        self.name = name ?? preset.displayName
        self.bodyHex = bodyHex ?? Self.defaults(preset).bodyHex
        self.bellyHex = bellyHex ?? Self.defaults(preset).bellyHex
        self.accentHex = accentHex ?? Self.defaults(preset).accentHex
        self.eyeHex = eyeHex ?? Self.defaults(preset).eyeHex
        self.scale = scale
        self.position = position
        self.look = look
    }

    public static func defaults(_ p: Preset) -> CharacterSpec {
        switch p {
        case .blob: return CharacterSpec(preset: .blob, name: "Momo", bodyHex: "#FFB347", bellyHex: "#FFE3B3", accentHex: "#FF6B6B", eyeHex: "#2B2B2B", scale: 1, position: .zero)
        case .robot: return CharacterSpec(preset: .robot, name: "Bolt", bodyHex: "#A7A7AE", bellyHex: "#5C5C63", accentHex: "#0A84FF", eyeHex: "#5AC8FA", scale: 1, position: .zero)
        case .cat: return CharacterSpec(preset: .cat, name: "Neko", bodyHex: "#D9A066", bellyHex: "#FFF1DC", accentHex: "#FF6B6B", eyeHex: "#3BA55C", scale: 1, position: .zero)
        }
    }
}

public struct CharacterBuild: Hashable {
    public var layers: [Layer]
    public var bones: [Bone]
}

// MARK: - Rig builder

struct RigBuilder {
    private(set) var bones: [Bone] = []
    private(set) var rest: [UUID: AffineTransform] = [:]

    mutating func add(name: String, parent: UUID?, worldHead: Vec2, worldAngle deg: Double, length: Double,
                      tags: [String], bend: Double = 1, color: String = "#5AC8FA") -> Bone {
        let parentRest = parent.flatMap { rest[$0] } ?? .identity
        let localHead = parentRest.inverted.apply(worldHead)
        let parentAngleDeg = parentRest.rotation * Angle.rad2deg
        let restAngle = Angle.normalize((deg - parentAngleDeg) * Angle.deg2rad) * Angle.rad2deg
        let b = Bone(name: name, parentID: parent, head: localHead, length: length, restAngle: restAngle,
                     bendSign: bend, colorHex: color, tags: tags)
        bones.append(b)
        rest[b.id] = parentRest * AffineTransform.translation(localHead) * AffineTransform.rotation(radians: restAngle * Angle.deg2rad)
        return b
    }
    func head(_ b: Bone) -> Vec2 { rest[b.id]?.apply(.zero) ?? .zero }
    func tail(_ b: Bone) -> Vec2 { rest[b.id]?.apply(Vec2(b.length, 0)) ?? .zero }
}

// MARK: - Factory

public enum CharacterFactory {

    /// The factory artwork has been removed; no preset can create layers.
    @available(*, deprecated, message: "Use original or imported artwork")
    public static func make(_ spec: CharacterSpec) -> CharacterBuild {
        CharacterBuild(layers: [], bones: [])
    }

    @available(*, deprecated, message: "Use original or imported artwork")
    public static func dressUp(tokens: [String: String], head headLayer: Layer, into project: inout Project) -> Int { 0 }

    @available(*, deprecated, message: "Use original or imported artwork")
    public static func insert(_ spec: CharacterSpec, into project: inout Project) { }
}
