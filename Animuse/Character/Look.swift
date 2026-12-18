import Foundation

/// Appearance parts layered on a factory character (hair, outfit, hat, glasses).
/// All geometry lives in the character's local space (origin = hips, scale 1): the factory places it exactly once,
/// the same as every body part, and `dressUp` maps the same geometry onto a character that is already on stage.
public struct Look: Codable, Hashable {
    public var hair: String = ""        // long | short | ponytail | bun | twintails | spiky | curly | none
    public var hairHex: String = ""
    public var outfit: String = ""      // school | sailor | hoodie | suit | dress | scarf | bowtie | tshirt
    public var outfitHex: String = ""
    public var hat: String = ""         // cap | beanie | crown | bow | witch | headband | none
    public var hatHex: String = ""
    public var glasses: String = ""     // round | square | sun | none

    public init(hair: String = "", hairHex: String = "", outfit: String = "", outfitHex: String = "",
                hat: String = "", hatHex: String = "", glasses: String = "") {
        self.hair = hair; self.hairHex = hairHex; self.outfit = outfit; self.outfitHex = outfitHex
        self.hat = hat; self.hatHex = hatHex; self.glasses = glasses
    }

    public var isDefault: Bool { hair.isEmpty && outfit.isEmpty && hat.isEmpty && glasses.isEmpty }

    public var hairColour: String { hairHex.isEmpty ? CharacterParts.defaultHairHex(hair) : hairHex }
    public var outfitColour: String { outfitHex.isEmpty ? CharacterParts.defaultOutfitHex(outfit) : outfitHex }
    public var hatColour: String { hatHex.isEmpty ? CharacterParts.defaultHatHex(hat) : hatHex }

    /// Reads `hair=long;hairColor=#B03A2E;outfit=school;hat=cap;glasses=round` tokens (Chinese labels allowed).
    /// "none" / "不戴…" removes a part; an unknown value is ignored.
    public mutating func apply(tokens: [String: String]) {
        func t(_ key: String) -> String? { tokens[key] ?? tokens[key.lowercased()] }
        if let v = t("hair") { hair = CharacterParts.style(v, in: CharacterParts.hairStyles, removing: ["none", "bald", "光头", "剃头", "剪光"]) }
        if let v = t("hairColor") { hairHex = CharacterParts.colour(v) ?? hairHex }
        if let v = t("outfit") { outfit = CharacterParts.style(v, in: CharacterParts.outfits, removing: ["none", "脱掉", "不穿"]) }
        if let v = t("outfitColor") { outfitHex = CharacterParts.colour(v) ?? outfitHex }
        if let v = t("hat") { hat = CharacterParts.style(v, in: CharacterParts.hats, removing: ["none", "不戴", "摘掉", "脱帽"]) }
        if let v = t("hatColor") { hatHex = CharacterParts.colour(v) ?? hatHex }
        if let v = t("glasses") {
            if ["none", "0", "false", "no", "摘掉", "不戴", "摘了"].contains(v.lowercased()) { glasses = "none" }
            else { glasses = CharacterParts.style(v, in: CharacterParts.glassesStyles, removing: []) }
            if glasses.isEmpty && ["1", "true", "yes"].contains(v.lowercased()) { glasses = "round" }
        }
    }
}

/// "k=v;k=v" tokens carried in ActionSpec.hint so all three planners (offline rules, cloud, on-device) share one format.
public enum ActionHint {
    public static func parse(_ hint: String) -> [String: String] {
        var out: [String: String] = [:]
        for token in hint.split(whereSeparator: { ";,，".contains($0) }) {
            let parts = token.split(separator: "=", maxSplits: 1).map { $0.trimmingCharacters(in: .whitespaces) }
            guard parts.count == 2, !parts[0].isEmpty else { continue }
            out[parts[0].lowercased()] = parts[1]
        }
        return out
    }

    public static func format(_ tokens: [(String, String?)]) -> String {
        tokens.compactMap { k, v in v.map { "\(k)=\($0)" } }.joined(separator: ";")
    }
}

// MARK: - Drawing

public enum CharacterParts {
    public struct Part {
        public var cmds: [PathCommand]
        public var fill: String
        public var stroke: String?
        public var width: Double
        public var opacity: Double
        public init(_ cmds: [PathCommand], _ fill: String, stroke: String? = nil, width: Double = 0, opacity: Double = 1) {
            self.cmds = cmds; self.fill = fill; self.stroke = stroke; self.width = width; self.opacity = opacity
        }
    }

    public struct Style {
        public let id: String
        public let labels: [String]
        public let colour: String
        public init(_ id: String, _ labels: [String], _ colour: String) { self.id = id; self.labels = labels; self.colour = colour }
    }

    /// Head geometry in local space (blob / cat values; the robot's box head is close enough).
    public static let headCentre = Vec2(0, -232)
    public static let headRX = 64.0, headRY = 58.0
    public static let bodyCentre = Vec2(0, -70)
    public static let bodyRX = 60.0, bodyRY = 74.0
    public static let eyeY = -242.0

    public static let hairStyles: [Style] = []
    public static let outfits: [Style] = []
    public static let hats: [Style] = []
    public static let glassesStyles: [Style] = []

    /// Matches a free value (id, label, or text containing a label) against a style table; `""` when unknown.
    public static func style(_ value: String, in table: [Style], removing: [String]) -> String {
        let v = value.lowercased().trimmingCharacters(in: .whitespaces)
        if v.isEmpty { return "" }
        if removing.contains(v) || removing.contains(where: { v.contains($0) }) { return "none" }
        if let s = table.first(where: { $0.id == v }) { return s.id }
        if let s = table.first(where: { $0.labels.contains(where: { $0.lowercased() == v }) }) { return s.id }
        if let s = table.first(where: { $0.labels.contains(where: { v.contains($0.lowercased()) }) }) { return s.id }
        if let s = table.first(where: { $0.labels.contains(where: { $0.lowercased().contains(v) }) }), v.count >= 2 { return s.id }
        return ""
    }

    /// "#RRGGBB", a colour name from ColorNames, or a CSS name understood by the SVG parser.
    public static func colour(_ value: String) -> String? {
        let v = value.trimmingCharacters(in: .whitespaces)
        if v.isEmpty { return nil }
        if v.hasPrefix("#") { return SVGParser.colorHexOptional(v) ?? ColorNames.optional(v) }
        return ColorNames.optional(v) ?? SVGParser.colorHexOptional(v)
    }

    public static func defaultHairHex(_ style: String) -> String { hairStyles.first { $0.id == style }?.colour ?? "#4A2F1B" }
    public static func defaultOutfitHex(_ style: String) -> String { outfits.first { $0.id == style }?.colour ?? "" }
    public static func defaultHatHex(_ style: String) -> String { hats.first { $0.id == style }?.colour ?? "#E63946" }
    /// Outfits that replace the body colour when the user gives one.
    public static let fullGarments: Set<String> = []

    static func arcPts(_ c: Vec2, _ rx: Double, _ ry: Double, _ a0: Double, _ a1: Double, steps: Int = 18) -> [Vec2] {
        var pts: [Vec2] = []
        for i in 0...steps {
            let a = (a0 + (a1 - a0) * Double(i) / Double(steps)) * .pi / 180
            pts.append(Vec2(c.x + cos(a) * rx, c.y + sin(a) * ry))
        }
        return pts
    }

    /// Upper half of a slightly oversized head shape, closed by a zig-zag fringe just above the eyes.
    // Retained source signatures cannot generate bundled character art.
    public static func hairBack(_ style: String, colour: String, outline: String) -> [Part] { [] }
    public static func hairFront(_ style: String, colour: String, outline: String) -> [Part] { [] }
    public static func outfit(_ style: String, colour: String, outline: String, accent: String) -> [Part] { [] }
    public static func hat(_ style: String, colour: String, outline: String) -> [Part] { [] }
    public static func glasses(_ style: String) -> [Part] { [] }

    static func arcToPath(_ pts: [Vec2]) -> [PathCommand] {
        var cmds: [PathCommand] = []
        for (i, p) in pts.enumerated() { cmds.append(i == 0 ? .move(p) : .line(p)) }
        return cmds
    }
}
