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

    public static let hairStyles: [Style] = [
        Style("long", ["长发", "长头发", "披肩发", "long hair", "long"], "#4A2F1B"),
        Style("short", ["短发", "短头发", "波波头", "short hair", "short", "bob"], "#4A2F1B"),
        Style("ponytail", ["单马尾", "马尾辫", "马尾", "ponytail"], "#4A2F1B"),
        Style("bun", ["丸子头", "发髻", "盘发", "bun"], "#2B2B2B"),
        Style("twintails", ["双马尾", "双辫", "twintails", "twin tails"], "#4A2F1B"),
        Style("spiky", ["刺猬头", "竖发", "莫西干", "鸡冠头", "spiky", "mohawk"], "#22262B"),
        Style("curly", ["卷发", "爆炸头", "烫发", "curly", "afro"], "#5A3A1E"),
    ]
    public static let outfits: [Style] = [
        Style("school", ["校服", "学生装", "制服", "school"], "#27356B"),
        Style("sailor", ["水手服", "海军领", "sailor"], "#2F4EA0"),
        Style("hoodie", ["连帽衫", "卫衣", "帽衫", "hoodie"], "#4A4A52"),
        Style("suit", ["西装", "礼服", "suit", "tuxedo"], "#2B2B33"),
        Style("dress", ["连衣裙", "裙子", "长裙", "dress", "skirt"], "#D9467E"),
        Style("scarf", ["围巾", "披肩", "scarf"], "#D7263D"),
        Style("bowtie", ["领结", "蝴蝶领结", "领带", "bowtie", "bow tie", "tie"], "#1F1F24"),
        Style("tshirt", ["T恤", "体恤", "t恤", "t-shirt", "tshirt"], ""),
    ]
    public static let hats: [Style] = [
        Style("cap", ["帽子", "鸭舌帽", "棒球帽", "cap", "hat"], "#E63946"),
        Style("beanie", ["毛线帽", "针织帽", "绒线帽", "beanie"], "#2A9D8F"),
        Style("crown", ["皇冠", "王冠", "crown"], "#FFD700"),
        Style("bow", ["蝴蝶结", "发结", "bow"], "#FF4D8D"),
        Style("witch", ["女巫帽", "魔法帽", "尖帽", "witch hat", "witch"], "#3B2A5A"),
        Style("headband", ["发箍", "发卡", "发夹", "头带", "headband"], "#FF8FA3"),
    ]
    public static let glassesStyles: [Style] = [
        Style("round", ["眼镜", "圆框", "圆眼镜", "glasses", "round"], "#1F1F24"),
        Style("square", ["方框", "方框眼镜", "黑框", "square"], "#1F1F24"),
        Style("sun", ["墨镜", "太阳镜", "太阳眼镜", "sunglasses", "sun"], "#111111"),
    ]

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
    public static let fullGarments: Set<String> = ["school", "sailor", "hoodie", "suit", "dress", "tshirt"]

    static func arcPts(_ c: Vec2, _ rx: Double, _ ry: Double, _ a0: Double, _ a1: Double, steps: Int = 18) -> [Vec2] {
        var pts: [Vec2] = []
        for i in 0...steps {
            let a = (a0 + (a1 - a0) * Double(i) / Double(steps)) * .pi / 180
            pts.append(Vec2(c.x + cos(a) * rx, c.y + sin(a) * ry))
        }
        return pts
    }

    /// Upper half of a slightly oversized head shape, closed by a zig-zag fringe just above the eyes.
    static func bangs(_ colour: String, _ outline: String) -> Part {
        let c = headCentre, R = headRX + 5, T = headRY + 7
        var pts = arcPts(Vec2(c.x, c.y - 2), R, T, 180, 360)
        let y0 = c.y - 44
        pts += [Vec2(R * 0.78, y0 + 8), Vec2(R * 0.55, y0 - 10), Vec2(R * 0.34, y0 + 8), Vec2(0, y0 - 8),
                Vec2(-R * 0.34, y0 + 8), Vec2(-R * 0.55, y0 - 10), Vec2(-R * 0.78, y0 + 8)]
        return Part(Shapes.polygon(pts), colour, stroke: outline, width: 3)
    }

    /// Hair that sits behind the head (long hair, ponytail, twintails).
    public static func hairBack(_ style: String, colour: String, outline: String) -> [Part] {
        let c = headCentre, R = headRX
        switch style {
        case "long":
            var pts = arcPts(Vec2(c.x, c.y - 2), R + 9, headRY + 11, 180, 360)
            pts += [Vec2(R + 26, c.y + 70), Vec2(R + 30, c.y + 150), Vec2(R * 0.6, c.y + 172), Vec2(0, c.y + 164),
                    Vec2(-R * 0.6, c.y + 172), Vec2(-R - 30, c.y + 150), Vec2(-R - 26, c.y + 70)]
            return [Part(Shapes.polygon(pts), colour, stroke: outline, width: 3)]
        case "ponytail":
            let a = Vec2(R - 10, c.y - 44), b = Vec2(R + 46, c.y + 96)
            let dx = b.x - a.x, dy = b.y - a.y, len = (dx * dx + dy * dy).squareRoot()
            let nx = -dy / len, ny = dx / len
            let pts = [a + Vec2(nx, ny) * 20, Vec2((a.x + b.x) / 2 + nx * 26, (a.y + b.y) / 2 + ny * 26), b,
                   Vec2((a.x + b.x) / 2 - nx * 26, (a.y + b.y) / 2 - ny * 26), a - Vec2(nx, ny) * 20]
            return [Part(Shapes.polygon(pts), colour, stroke: outline, width: 3),
                    Part(Shapes.circle(center: a, r: 9), "#FF4D6D", stroke: outline, width: 2)]
        case "twintails":
            var out: [Part] = []
            for sx in [-1.0, 1.0] {
                let a = Vec2(sx * (R - 6), c.y - 26), b = Vec2(sx * (R + 40), c.y + 112)
                let mid = Vec2((a.x + b.x) / 2 + sx * 14, (a.y + b.y) / 2 + 10)
                out.append(Part(Shapes.polygon([a, Vec2(mid.x + 24, mid.y - 20), b, Vec2(mid.x - 12, mid.y + 26)]), colour, stroke: outline, width: 3))
                out.append(Part(Shapes.circle(center: a, r: 10), "#FF4D6D", stroke: outline, width: 2))
            }
            return out
        default:
            return []
        }
    }

    /// Hair in front of the head: the fringe plus anything sitting on top (bun, spikes, curls).
    public static func hairFront(_ style: String, colour: String, outline: String) -> [Part] {
        let c = headCentre, R = headRX, top = c.y - headRY
        var out: [Part] = [bangs(colour, outline)]
        switch style {
        case "long":
            // Two locks in front of the shoulders so the length reads from the front.
            for sx in [-1.0, 1.0] {
                out.append(Part(Shapes.polygon([Vec2(sx * (R + 6), c.y - 24), Vec2(sx * (R + 18), c.y + 112), Vec2(sx * (R - 12), c.y + 128), Vec2(sx * (R - 12), c.y + 10)]), colour, stroke: outline, width: 3))
            }
        case "bun":
            out.append(Part(Shapes.circle(center: Vec2(0, top - 16), r: 24), colour, stroke: outline, width: 3))
        case "spiky":
            var pts: [Vec2] = [Vec2(-R, c.y - 26)]
            for i in 0..<5 {
                let x0 = -R + Double(i) * R * 2 / 5, x1 = x0 + R * 2 / 5
                pts.append(Vec2((x0 + x1) / 2, top - 34 - Double(i % 2) * 12))
                pts.append(Vec2(x1, c.y - 30))
            }
            out.append(Part(Shapes.polygon(pts), colour, stroke: outline, width: 3))
        case "curly":
            for a in stride(from: 195.0, through: 345.0, by: 25.0) {
                let rad = a * .pi / 180
                out.append(Part(Shapes.circle(center: Vec2(cos(rad) * (R + 2), c.y + sin(rad) * (headRY + 2)), r: 20), colour, stroke: outline, width: 3))
            }
        default:
            break
        }
        return out
    }

    /// Collar, tie, skirt, scarf… drawn over the torso.
    public static func outfit(_ style: String, colour: String, outline: String, accent: String) -> [Part] {
        let b = bodyCentre, rx = bodyRX, ry = bodyRY
        let neck = b.y - ry + 26
        let c = colour.isEmpty ? defaultOutfitHex(style) : colour
        switch style {
        case "school":
            return [Part(Shapes.polygon([Vec2(-34, neck), Vec2(0, neck + 58), Vec2(34, neck), Vec2(22, neck - 12), Vec2(0, neck + 30), Vec2(-22, neck - 12)]), "#FFFFFF", stroke: outline, width: 2.5),
                    Part(Shapes.polygon([Vec2(-7, neck + 30), Vec2(7, neck + 30), Vec2(9, neck + 86), Vec2(0, neck + 98), Vec2(-9, neck + 86)]), accent, stroke: outline, width: 2),
                    Part(Shapes.circle(center: Vec2(0, neck + 100), r: 4), "#FFFFFF"), Part(Shapes.circle(center: Vec2(0, neck + 116), r: 4), "#FFFFFF")]
        case "sailor":
            return [Part(Shapes.polygon([Vec2(-52, neck - 14), Vec2(52, neck - 14), Vec2(14, neck + 62), Vec2(0, neck + 46), Vec2(-14, neck + 62)]), "#FFFFFF", stroke: outline, width: 2.5),
                    Part(Shapes.polygon([Vec2(-50, neck - 14), Vec2(50, neck - 14), Vec2(44, neck - 2), Vec2(-44, neck - 2)]), c, stroke: outline, width: 2),
                    Part(Shapes.polygon([Vec2(0, neck + 52), Vec2(-26, neck + 38), Vec2(-26, neck + 66)]), accent, stroke: outline, width: 2),
                    Part(Shapes.polygon([Vec2(0, neck + 52), Vec2(26, neck + 38), Vec2(26, neck + 66)]), accent, stroke: outline, width: 2),
                    Part(Shapes.circle(center: Vec2(0, neck + 52), r: 6), accent, stroke: outline, width: 2)]
        case "hoodie":
            return [Part(Shapes.capsule(from: Vec2(-14, neck + 10), to: Vec2(-14, neck + 66), width: 6), "#E8E8E8"),
                    Part(Shapes.capsule(from: Vec2(14, neck + 10), to: Vec2(14, neck + 66), width: 6), "#E8E8E8"),
                    Part(Shapes.roundedRect(Rect(minX: -34, minY: neck + 84, maxX: 34, maxY: neck + 118), radius: 12), HexColor.darker(c, 0.18), stroke: outline, width: 2)]
        case "suit":
            return [Part(Shapes.polygon([Vec2(-26, neck - 12), Vec2(0, neck), Vec2(26, neck - 12), Vec2(18, neck + 92), Vec2(0, neck + 70), Vec2(-18, neck + 92)]), "#FFFFFF", stroke: outline, width: 2),
                    Part(Shapes.polygon([Vec2(-40, neck - 14), Vec2(-10, neck - 4), Vec2(-26, neck + 74), Vec2(-46, neck + 50)]), HexColor.darker(c, 0.25), stroke: outline, width: 2),
                    Part(Shapes.polygon([Vec2(40, neck - 14), Vec2(10, neck - 4), Vec2(26, neck + 74), Vec2(46, neck + 50)]), HexColor.darker(c, 0.25), stroke: outline, width: 2),
                    Part(Shapes.polygon([Vec2(-5, neck + 2), Vec2(5, neck + 2), Vec2(6, neck + 54), Vec2(0, neck + 62), Vec2(-6, neck + 54)]), accent, stroke: outline, width: 2)]
        case "dress":
            return [Part(Shapes.polygon([Vec2(-rx * 0.9, b.y + 22), Vec2(rx * 0.9, b.y + 22), Vec2(rx * 1.5, b.y + ry + 6), Vec2(-rx * 1.5, b.y + ry + 6)]), c, stroke: outline, width: 3),
                    Part(Shapes.roundedRect(Rect(minX: -rx * 0.86, minY: b.y + 14, maxX: rx * 0.86, maxY: b.y + 34), radius: 8), HexColor.darker(c, 0.22), stroke: outline, width: 2)]
        case "scarf":
            return [Part(Shapes.capsule(from: Vec2(-38, neck + 6), to: Vec2(38, neck + 6), width: 30), c, stroke: outline, width: 3),
                    Part(Shapes.capsule(from: Vec2(24, neck + 18), to: Vec2(30, neck + 86), width: 24), c, stroke: outline, width: 3),
                    Part(Shapes.rect(Rect(minX: 20, minY: neck + 84, maxX: 40, maxY: neck + 96)), HexColor.lighter(c, 0.2))]
        case "bowtie":
            return [Part(Shapes.polygon([Vec2(0, neck + 8), Vec2(-30, neck - 8), Vec2(-30, neck + 24)]), c.isEmpty ? "#1F1F24" : c, stroke: outline, width: 2),
                    Part(Shapes.polygon([Vec2(0, neck + 8), Vec2(30, neck - 8), Vec2(30, neck + 24)]), c.isEmpty ? "#1F1F24" : c, stroke: outline, width: 2),
                    Part(Shapes.circle(center: Vec2(0, neck + 8), r: 6), HexColor.lighter(c.isEmpty ? "#1F1F24" : c, 0.2), stroke: outline, width: 2)]
        case "tshirt":
            return [Part(Shapes.polygon([Vec2(-24, neck - 10), Vec2(24, neck - 10), Vec2(16, neck + 10), Vec2(-16, neck + 10)]), HexColor.lighter(c.isEmpty ? "#FFFFFF" : c, 0.3), stroke: outline, width: 2)]
        default:
            return []
        }
    }

    /// Head-wear, sitting on the crown of the head.
    public static func hat(_ style: String, colour: String, outline: String) -> [Part] {
        let c = headCentre, R = headRX, top = c.y - headRY
        let col = colour.isEmpty ? defaultHatHex(style) : colour
        switch style {
        case "cap":
            let dome = arcPts(Vec2(c.x, c.y - 30), R + 6, 44, 180, 360)
            return [Part(Shapes.polygon(dome + [Vec2(R + 6, c.y - 26), Vec2(-R - 6, c.y - 26)]), col, stroke: outline, width: 3),
                    Part(Shapes.ellipse(center: Vec2(R * 0.75, c.y - 28), rx: 52, ry: 12), HexColor.darker(col, 0.2), stroke: outline, width: 3),
                    Part(Shapes.circle(center: Vec2(0, top - 4), r: 8), HexColor.darker(col, 0.2), stroke: outline, width: 2)]
        case "beanie":
            let dome = arcPts(Vec2(c.x, c.y - 24), R + 6, 52, 180, 360)
            return [Part(Shapes.polygon(dome + [Vec2(R + 6, c.y - 22), Vec2(-R - 6, c.y - 22)]), col, stroke: outline, width: 3),
                    Part(Shapes.roundedRect(Rect(minX: -R - 8, minY: c.y - 40, maxX: R + 8, maxY: c.y - 18), radius: 10), HexColor.lighter(col, 0.18), stroke: outline, width: 3),
                    Part(Shapes.circle(center: Vec2(0, top - 26), r: 14), "#FFFFFF", stroke: outline, width: 3)]
        case "crown":
            let y = top + 6
            return [Part(Shapes.polygon([Vec2(-52, y + 34), Vec2(-52, y - 10), Vec2(-26, y + 12), Vec2(0, y - 22), Vec2(26, y + 12), Vec2(52, y - 10), Vec2(52, y + 34)]), col, stroke: outline, width: 3),
                    Part(Shapes.circle(center: Vec2(0, y + 16), r: 6), "#FF453A", stroke: outline, width: 1.5)]
        case "bow":
            return [Part(Shapes.polygon([Vec2(40, top + 10), Vec2(14, top - 18), Vec2(14, top + 34)]), col, stroke: outline, width: 2.5),
                    Part(Shapes.polygon([Vec2(40, top + 10), Vec2(68, top - 18), Vec2(68, top + 34)]), col, stroke: outline, width: 2.5),
                    Part(Shapes.circle(center: Vec2(40, top + 10), r: 7), HexColor.darker(col, 0.15), stroke: outline, width: 2)]
        case "witch":
            return [Part(Shapes.ellipse(center: Vec2(0, top + 6), rx: R + 30, ry: 16), col, stroke: outline, width: 3),
                    Part(Shapes.polygon([Vec2(-R * 0.62, top + 6), Vec2(10, top - 96), Vec2(R * 0.5, top + 6)]), col, stroke: outline, width: 3),
                    Part(Shapes.polygon([Vec2(-R * 0.5, top - 4), Vec2(R * 0.42, top - 4), Vec2(R * 0.38, top - 18), Vec2(-R * 0.44, top - 18)]), "#FFD60A", stroke: outline, width: 2)]
        case "headband":
            let band = arcPts(Vec2(c.x, c.y - 2), R + 4, headRY + 6, 200, 340)
            return [Part(arcToPath(band), "#00000000", stroke: col, width: 9)]
        default:
            return []
        }
    }

    /// Glasses in front of the eyes.
    public static func glasses(_ style: String) -> [Part] {
        let frame = glassesStyles.first { $0.id == style }?.colour ?? "#1F1F24"
        let y = eyeY, lx = -25.0, rxx = 20.0
        var out: [Part] = []
        for cx in [lx, -lx] {
            switch style {
            case "square", "sun":
                out.append(Part(Shapes.roundedRect(Rect(minX: cx - rxx, minY: y - 15, maxX: cx + rxx, maxY: y + 15), radius: 5), style == "sun" ? "#101018" : "#FFFFFF", stroke: frame, width: 3.5, opacity: style == "sun" ? 0.88 : 0.12))
            default:
                out.append(Part(Shapes.circle(center: Vec2(cx, y), r: 19), "#FFFFFF", stroke: frame, width: 3.5, opacity: 0.12))
            }
        }
        out.append(Part(Shapes.line(Vec2(-5, y), Vec2(5, y)), "#00000000", stroke: frame, width: 4))
        out.append(Part(Shapes.line(Vec2(-45, y - 2), Vec2(-headRX - 2, y - 8)), "#00000000", stroke: frame, width: 4))
        out.append(Part(Shapes.line(Vec2(45, y - 2), Vec2(headRX + 2, y - 8)), "#00000000", stroke: frame, width: 4))
        return out
    }

    static func arcToPath(_ pts: [Vec2]) -> [PathCommand] {
        var cmds: [PathCommand] = []
        for (i, p) in pts.enumerated() { cmds.append(i == 0 ? .move(p) : .line(p)) }
        return cmds
    }
}
