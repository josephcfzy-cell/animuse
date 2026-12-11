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

    public static func make(_ spec: CharacterSpec) -> CharacterBuild {
        let s = spec.scale
        let pos = spec.position
        func place(_ p: Vec2) -> Vec2 { Vec2(p.x * s + pos.x, p.y * s + pos.y) }
        func placeAll(_ cmds: [PathCommand]) -> [PathCommand] {
            cmds.map {
                switch $0 {
                case .move(let p): return .move(place(p))
                case .line(let p): return .line(place(p))
                case .quad(let c, let p): return .quad(control: place(c), to: place(p))
                case .cubic(let c1, let c2, let p): return .cubic(c1: place(c1), c2: place(c2), to: place(p))
                case .close: return .close
                }
            }
        }
        func shape(_ cmds: [PathCommand], _ fill: String, stroke: String? = nil, width: Double = 0, opacity: Double = 1) -> VectorShape {
            VectorShape(fillHex: fill, strokeHex: stroke, strokeWidth: width * s, commands: placeAll(cmds), opacity: opacity)
        }
        func capsule(_ a: Vec2, _ b: Vec2, _ w: Double) -> [PathCommand] { Shapes.capsule(from: a, to: b, width: w) }
        func part(_ p: CharacterParts.Part) -> VectorShape {
            shape(p.cmds, p.fill, stroke: p.stroke, width: p.width, opacity: p.opacity)
        }
        /// Shapes whose points are already in canvas space (rig heads and tails carry the character position):
        /// placing them again would offset them by the character position a second time.
        func shapeWorld(_ cmds: [PathCommand], _ fill: String, stroke: String? = nil, width: Double = 0, opacity: Double = 1) -> VectorShape {
            VectorShape(fillHex: fill, strokeHex: stroke, strokeWidth: width * s, commands: cmds, opacity: opacity)
        }

        var rig = RigBuilder()
        var body = spec.bodyHex
        if let lk = spec.look, CharacterParts.fullGarments.contains(lk.outfit), !lk.outfitHex.isEmpty { body = lk.outfitHex }
        let belly = spec.bellyHex, accent = spec.accentHex, eye = spec.eyeHex
        let shade = HexColor.darker(body, 0.18), outline = HexColor.darker(body, 0.45)

        // Skeleton (local coordinates, y down, character faces the viewer, +x = screen right = character's left side)
        let hips = rig.add(name: "hips", parent: nil, worldHead: place(.zero), worldAngle: -90, length: 70 * s, tags: ["root", "hips", "body"], color: "#FF9F0A")
        let spine = rig.add(name: "spine", parent: hips.id, worldHead: place(Vec2(0, -70)), worldAngle: -90, length: 90 * s, tags: ["spine", "body"], color: "#FF9F0A")
        let head = rig.add(name: "head", parent: spine.id, worldHead: place(Vec2(0, -160)), worldAngle: -90, length: 90 * s, tags: ["head", "neck"], color: "#FFD60A")
        let armLU = rig.add(name: "arm_l_upper", parent: spine.id, worldHead: place(Vec2(52, -125)), worldAngle: 50, length: 62 * s, tags: ["arm", "upper", "left"], bend: -1, color: "#30D158")
        let armLF = rig.add(name: "arm_l_fore", parent: armLU.id, worldHead: rig.tail(armLU), worldAngle: 70, length: 58 * s, tags: ["arm", "forearm", "hand", "left"], bend: -1, color: "#30D158")
        let armRU = rig.add(name: "arm_r_upper", parent: spine.id, worldHead: place(Vec2(-52, -125)), worldAngle: 130, length: 62 * s, tags: ["arm", "upper", "right"], bend: 1, color: "#30D158")
        let armRF = rig.add(name: "arm_r_fore", parent: armRU.id, worldHead: rig.tail(armRU), worldAngle: 110, length: 58 * s, tags: ["arm", "forearm", "hand", "right"], bend: 1, color: "#30D158")
        let legLU = rig.add(name: "leg_l_upper", parent: hips.id, worldHead: place(Vec2(16, 0)), worldAngle: 90, length: 78 * s, tags: ["leg", "thigh", "left"], bend: 1, color: "#BF5AF2")
        let legLL = rig.add(name: "leg_l_lower", parent: legLU.id, worldHead: rig.tail(legLU), worldAngle: 90, length: 72 * s, tags: ["leg", "shin", "foot", "left"], bend: 1, color: "#BF5AF2")
        let legRU = rig.add(name: "leg_r_upper", parent: hips.id, worldHead: place(Vec2(-16, 0)), worldAngle: 90, length: 78 * s, tags: ["leg", "thigh", "right"], bend: -1, color: "#BF5AF2")
        let legRL = rig.add(name: "leg_r_lower", parent: legRU.id, worldHead: rig.tail(legRU), worldAngle: 90, length: 72 * s, tags: ["leg", "shin", "foot", "right"], bend: -1, color: "#BF5AF2")

        var layers: [Layer] = []
        var order = 10
        func nextOrder() -> Int { defer { order += 10 }; return order }

        @discardableResult
        func addLayer(_ name: String, _ shapes: [VectorShape], bones: [UUID], mode: BindingMode = .rigid, tags: [String] = [], parent: UUID? = nil) -> Layer {
            let art = VectorArt(shapes: shapes)
            let l = Layer(name: name, kind: .vector, parentID: parent, order: nextOrder(), art: art, pivot: art.bounds.center,
                          bounds: art.bounds, boundBoneIDs: bones, bindingMode: mode, tags: tags)
            layers.append(l)
            return l
        }
        @discardableResult
        func addSwitch(_ name: String, tags: [String], children: [(String, [VectorShape])]) -> Layer {
            addSwitch(name, bone: head.id, tags: tags, children: children)
        }

        /// A Switch whose children are drawn in canvas space (hand poses around the wrist) and follow a given bone.
        func addSwitch(_ name: String, bone: UUID, tags: [String], children: [(String, [VectorShape])]) -> Layer {
            var sw = Layer(name: name, kind: .switchLayer, order: nextOrder(), tags: tags)
            var ids: [UUID] = []
            for (cname, shapes) in children {
                let art = VectorArt(shapes: shapes)
                let c = Layer(name: cname, kind: .vector, parentID: sw.id, order: 0, art: art, pivot: art.bounds.center,
                              bounds: art.bounds, boundBoneIDs: [bone], bindingMode: .rigid, tags: tags + ["child"])
                layers.append(c)
                ids.append(c.id)
            }
            sw.childIDs = ids
            layers.append(sw)
            return sw
        }

        // ---- Legs
        for (upper, lower, side) in [(legLU, legLL, "left"), (legRU, legRL, "right")] {
            let k = rig.tail(upper), ankle = rig.tail(lower), hip = rig.head(upper)
            let thigh = capsule(hip, k, 34 * s)
            let shin = capsule(k, ankle, 28 * s)
            let foot = Shapes.ellipse(center: Vec2(ankle.x + (side == "left" ? 7 : -7) * s, ankle.y + 6 * s), rx: 24 * s, ry: 12 * s)
            addLayer("leg_\(side)_thigh", [shapeWorld(thigh, shade, stroke: outline, width: 3)], bones: [upper.id], tags: ["leg", side])
            addLayer("leg_\(side)_shin", [shapeWorld(shin, shade, stroke: outline, width: 3), shapeWorld(foot, accent, stroke: outline, width: 3)], bones: [lower.id], tags: ["leg", "foot", side])
        }

        // ---- Tail (cat only), behind the body
        if spec.preset == .cat {
            let t1 = rig.add(name: "tail_1", parent: hips.id, worldHead: place(Vec2(30, 8)), worldAngle: 30, length: 44 * s, tags: ["tail"], color: "#FF2D55")
            let t2 = rig.add(name: "tail_2", parent: t1.id, worldHead: rig.tail(t1), worldAngle: -30, length: 40 * s, tags: ["tail"], color: "#FF2D55")
            let t3 = rig.add(name: "tail_3", parent: t2.id, worldHead: rig.tail(t2), worldAngle: -90, length: 36 * s, tags: ["tail"], color: "#FF2D55")
            for (i, t) in [t1, t2, t3].enumerated() {
                addLayer("tail_\(i + 1)", [shapeWorld(capsule(rig.head(t), rig.tail(t), Double(22 - i * 4) * s), shade, stroke: outline, width: 3)], bones: [t.id], tags: ["tail"])
            }
        }

        // ---- Hair behind everything (the head and torso stay on top of it)
        if let lk = spec.look, !lk.hair.isEmpty, lk.hair != "none" {
            let back = CharacterParts.hairBack(lk.hair, colour: lk.hairColour, outline: outline)
            if !back.isEmpty { addLayer("hair_back", back.map(part), bones: [head.id], tags: ["hair"]) }
        }

        // ---- Body
        switch spec.preset {
        case .blob, .cat:
            let bodyShape = Shapes.ellipse(center: Vec2(0, -70), rx: 60, ry: 74)
            let bellyShape = Shapes.ellipse(center: Vec2(0, -50), rx: 38, ry: 48)
            addLayer("body", [shape(bodyShape, body, stroke: outline, width: 3), shape(bellyShape, belly)], bones: [hips.id, spine.id], mode: .smooth, tags: ["body"])
        case .robot:
            let r = Rect(minX: -62, minY: -142, maxX: 62, maxY: 4)
            let panel = Rect(minX: -36, minY: -118, maxX: 36, maxY: -20)
            addLayer("body", [shape(Shapes.roundedRect(r, radius: 18), body, stroke: outline, width: 3),
                              shape(Shapes.roundedRect(panel, radius: 10), belly),
                              shape(Shapes.circle(center: Vec2(0, -70), r: 9), accent)], bones: [hips.id, spine.id], mode: .smooth, tags: ["body"])
        }

        // ---- Outfit (collar, tie, skirt, scarf…) sits on the torso
        if let lk = spec.look, !lk.outfit.isEmpty, lk.outfit != "none" {
            let parts = CharacterParts.outfit(lk.outfit, colour: lk.outfitHex, outline: outline, accent: accent)
            if !parts.isEmpty { addLayer("outfit", parts.map(part), bones: [spine.id], tags: ["outfit"]) }
        }

        // ---- Arms
        for (upper, fore, side) in [(armLU, armLF, "left"), (armRU, armRF, "right")] {
            let sh = rig.head(upper), el = rig.tail(upper), wr = rig.tail(fore)
            addLayer("arm_\(side)_upper", [shapeWorld(capsule(sh, el, 28 * s), body, stroke: outline, width: 3)], bones: [upper.id], tags: ["arm", side])
            addLayer("arm_\(side)_fore", [shapeWorld(capsule(el, wr, 26 * s), body, stroke: outline, width: 3)], bones: [fore.id], tags: ["arm", side])
            // The hand is a Switch of poses; like the eyes, it changes by swapping drawings rather than by deforming.
            let dir = (wr - el).normalized, nrm = Vec2(-dir.y, dir.x), r = 16 * s
            let palm = HexColor.lighter(body, 0.25)
            var fist = [shapeWorld(Shapes.circle(center: wr, r: r * 0.9), palm, stroke: outline, width: 3)]
            for i in 0..<3 { fist.append(shapeWorld(Shapes.circle(center: wr + dir * (r * 0.35) + nrm * (Double(i - 1) * 6.5 * s), r: 2.6 * s), outline)) }
            addSwitch("hand_\(side)", bone: fore.id, tags: ["arm", "hand", side], children: [
                ("hand_open", [shapeWorld(Shapes.circle(center: wr, r: r), palm, stroke: outline, width: 3)]),
                ("hand_fist", fist),
                ("hand_point", [shapeWorld(Shapes.circle(center: wr, r: r * 0.8), palm, stroke: outline, width: 3),
                                shapeWorld(capsule(wr + dir * (r * 0.2) + nrm * (4 * s), wr + dir * (r * 1.8) + nrm * (4 * s), 7.5 * s), palm, stroke: outline, width: 2)]),
                ("hand_hold", [shapeWorld(Shapes.arc(center: wr, rx: r, ry: r, startDeg: atan2(dir.y, dir.x) * Angle.rad2deg + 55, endDeg: atan2(dir.y, dir.x) * Angle.rad2deg + 305), "#00000000", stroke: palm, width: 8)])
            ])
        }

        // ---- Head
        let hc = Vec2(0, -232)
        var headShapes: [VectorShape] = []
        switch spec.preset {
        case .blob:
            headShapes.append(shape(Shapes.ellipse(center: hc, rx: 64, ry: 58), body, stroke: outline, width: 3))
            // little tuft
            headShapes.append(shape(Shapes.capsule(from: Vec2(0, -286), to: Vec2(14, -304), width: 10), shade))
        case .robot:
            headShapes.append(shape(Shapes.roundedRect(Rect(minX: -64, minY: -290, maxX: 64, maxY: -176), radius: 22), body, stroke: outline, width: 3))
            headShapes.append(shape(Shapes.roundedRect(Rect(minX: -52, minY: -276, maxX: 52, maxY: -212), radius: 14), HexColor.darker(belly, 0.2)))
            headShapes.append(shape([.move(Vec2(0, -290)), .line(Vec2(0, -318))], outline, stroke: outline, width: 5))
            headShapes.append(shape(Shapes.circle(center: Vec2(0, -324), r: 9), accent))
        case .cat:
            headShapes.append(shape(Shapes.polygon([Vec2(-56, -262), Vec2(-40, -318), Vec2(-10, -280)]), body, stroke: outline, width: 3))
            headShapes.append(shape(Shapes.polygon([Vec2(56, -262), Vec2(40, -318), Vec2(10, -280)]), body, stroke: outline, width: 3))
            headShapes.append(shape(Shapes.polygon([Vec2(-46, -270), Vec2(-38, -300), Vec2(-20, -278)]), accent, opacity: 0.8))
            headShapes.append(shape(Shapes.polygon([Vec2(46, -270), Vec2(38, -300), Vec2(20, -278)]), accent, opacity: 0.8))
            headShapes.append(shape(Shapes.ellipse(center: hc, rx: 66, ry: 56), body, stroke: outline, width: 3))
            for sx in [-1.0, 1.0] {
                for dy in [-6.0, 4.0, 14.0] {
                    headShapes.append(shape([.move(Vec2(sx * 20, -214 + dy)), .line(Vec2(sx * 78, -220 + dy * 2.2))], outline, stroke: outline, width: 2, opacity: 0.7))
                }
            }
        }
        addLayer("head", headShapes, bones: [head.id], tags: ["head", "face"])

        // ---- Eyes (switch: open / closed)
        let eyeY = spec.preset == .robot ? -244.0 : -242.0
        var open: [VectorShape] = [], closed: [VectorShape] = []
        switch spec.preset {
        case .robot:
            open.append(shape(Shapes.roundedRect(Rect(minX: -40, minY: eyeY - 10, maxX: -10, maxY: eyeY + 10), radius: 6), eye))
            open.append(shape(Shapes.roundedRect(Rect(minX: 10, minY: eyeY - 10, maxX: 40, maxY: eyeY + 10), radius: 6), eye))
            closed.append(shape([.move(Vec2(-40, eyeY)), .line(Vec2(-10, eyeY))], eye, stroke: eye, width: 4))
            closed.append(shape([.move(Vec2(10, eyeY)), .line(Vec2(40, eyeY))], eye, stroke: eye, width: 4))
        default:
            let rx = spec.preset == .cat ? 15.0 : 14.0, ry = spec.preset == .cat ? 17.0 : 18.0
            for sx in [-1.0, 1.0] {
                let c = Vec2(sx * 25, eyeY)
                open.append(shape(Shapes.ellipse(center: c, rx: rx, ry: ry), "#FFFFFF", stroke: outline, width: 2))
                open.append(shape(Shapes.ellipse(center: c + Vec2(sx * 1.5, 2), rx: rx * 0.55, ry: ry * 0.6), eye))
                open.append(shape(Shapes.circle(center: c + Vec2(-4, -5), r: 3.5), "#FFFFFF"))
                closed.append(shape(Shapes.arc(center: c, rx: rx, ry: ry * 0.9, startDeg: 20, endDeg: 160), outline, stroke: outline, width: 3.5))
            }
        }
        addSwitch("eyes", tags: ["eyes", "face"], children: [("eyes_open", open), ("eyes_closed", closed)])

        // ---- Brows / blush
        var extras: [VectorShape] = []
        for sx in [-1.0, 1.0] {
            extras.append(shape(Shapes.arc(center: Vec2(sx * 25, eyeY - 24), rx: 12, ry: 6, startDeg: 200, endDeg: 340), outline, stroke: outline, width: 3.5))
            if spec.preset != .robot {
                extras.append(shape(Shapes.ellipse(center: Vec2(sx * 44, eyeY + 26), rx: 12, ry: 7), "#FF6B6B", opacity: 0.45))
            }
        }
        addLayer("face_extras", extras, bones: [head.id], tags: ["face", "brows"])

        // ---- Hair in front, then head-wear and glasses
        if let lk = spec.look, !lk.hair.isEmpty, lk.hair != "none" {
            addLayer("hair", CharacterParts.hairFront(lk.hair, colour: lk.hairColour, outline: outline).map(part), bones: [head.id], tags: ["hair"])
        }
        if let lk = spec.look, !lk.hat.isEmpty, lk.hat != "none" {
            let parts = CharacterParts.hat(lk.hat, colour: lk.hatColour, outline: outline)
            if !parts.isEmpty { addLayer("hat", parts.map(part), bones: [head.id], tags: ["hat"]) }
        }
        if let lk = spec.look, !lk.glasses.isEmpty, lk.glasses != "none" {
            addLayer("glasses", CharacterParts.glasses(lk.glasses).map(part), bones: [head.id], tags: ["glasses"])
        }

        // ---- Mouth (switch: index = lip-sync level)
        let mc = Vec2(0, eyeY + 40)
        var mouths: [(String, [VectorShape])] = []
        func addMouth(_ n: String, _ sh: [VectorShape]) { mouths.append((n, sh)) }
        switch spec.preset {
        case .robot:
            addMouth("mouth_closed", [shape(Shapes.roundedRect(Rect(minX: -18, minY: mc.y - 2, maxX: 18, maxY: mc.y + 4), radius: 3), eye)])
            addMouth("mouth_small", [shape(Shapes.roundedRect(Rect(minX: -16, minY: mc.y - 6, maxX: 16, maxY: mc.y + 8), radius: 5), eye)])
            addMouth("mouth_open", [shape(Shapes.roundedRect(Rect(minX: -20, minY: mc.y - 10, maxX: 20, maxY: mc.y + 14), radius: 7), eye)])
            addMouth("mouth_wide", [shape(Shapes.roundedRect(Rect(minX: -26, minY: mc.y - 12, maxX: 26, maxY: mc.y + 18), radius: 9), eye)])
            addMouth("mouth_smile", [shape(Shapes.arc(center: mc + Vec2(0, -2), rx: 18, ry: 12, startDeg: 15, endDeg: 165), eye, stroke: eye, width: 4)])
            addMouth("mouth_sad", [shape(Shapes.arc(center: mc + Vec2(0, 8), rx: 14, ry: 10, startDeg: 200, endDeg: 340), eye, stroke: eye, width: 4)])
        default:
            addMouth("mouth_closed", [shape(Shapes.arc(center: mc + Vec2(0, -3), rx: 14, ry: 10, startDeg: 20, endDeg: 160), outline, stroke: outline, width: 3.5)])
            addMouth("mouth_small", [shape(Shapes.ellipse(center: mc + Vec2(0, 2), rx: 9, ry: 6), "#7A2E2E", stroke: outline, width: 2)])
            addMouth("mouth_open", [shape(Shapes.ellipse(center: mc + Vec2(0, 4), rx: 14, ry: 12), "#7A2E2E", stroke: outline, width: 2),
                                    shape(Shapes.ellipse(center: mc + Vec2(0, 10), rx: 8, ry: 5), "#FF6B6B")])
            addMouth("mouth_wide", [shape(Shapes.arc(center: mc + Vec2(0, -6), rx: 20, ry: 18, startDeg: 10, endDeg: 170), "#7A2E2E", stroke: outline, width: 3),
                                    shape(Shapes.ellipse(center: mc + Vec2(0, 8), rx: 10, ry: 4), "#FF6B6B")])
            addMouth("mouth_smile", [shape(Shapes.arc(center: mc + Vec2(0, -4), rx: 18, ry: 14, startDeg: 15, endDeg: 165), "#7A2E2E", stroke: outline, width: 3),
                                     shape(Shapes.ellipse(center: mc + Vec2(0, 6), rx: 10, ry: 3), "#FF6B6B")])
            addMouth("mouth_sad", [shape(Shapes.arc(center: mc + Vec2(0, 8), rx: 14, ry: 10, startDeg: 200, endDeg: 340), outline, stroke: outline, width: 3.5)])
        }
        addSwitch("mouth", tags: ["mouth", "face"], children: mouths)

        return CharacterBuild(layers: layers, bones: rig.bones)
    }

    /// Adds or replaces hair / outfit / hat / glasses on a character that is already on stage.
    /// The parts are mapped from local space through the head layer's bounds, so it fits any factory character.
    @discardableResult
    public static func dressUp(tokens: [String: String], head headLayer: Layer, into project: inout Project) -> Int {
        guard let headBoneID = headLayer.boundBoneIDs.first else { return 0 }
        var look = Look()
        look.apply(tokens: tokens)
        let spineBone = project.bone(headBoneID)?.parentID
        let owns: (Layer) -> Bool = { l in
            l.boundBoneIDs.contains { $0 == headBoneID || $0 == spineBone }
        }
        // A colour alone (no style named) just recolours the hair that is already there.
        if look.hair.isEmpty, !look.hairHex.isEmpty {
            for i in project.layers.indices where ["hair", "hair_back"].contains(project.layers[i].name) && owns(project.layers[i]) {
                guard var art = project.layers[i].art else { continue }
                for j in art.shapes.indices where ActionApplier.isBodyColour(art.shapes[j].fillHex) {
                    art.shapes[j].fillHex = look.hairHex
                }
                project.layers[i].art = art
            }
        }
        var remove: Set<String> = []
        if !look.hair.isEmpty { remove.formUnion(["hair_back", "hair"]) }
        if !look.hat.isEmpty { remove.insert("hat") }
        if !look.glasses.isEmpty { remove.insert("glasses") }
        if !look.outfit.isEmpty { remove.insert("outfit") }
        project.layers.removeAll { remove.contains($0.name) && $0.kind == .vector && owns($0) }

        let b = headLayer.bounds
        let k = max(0.2, b.width / 128)
        // Local (0, -238) is the middle of the head at scale 1.
        let m = AffineTransform.translation(Vec2(b.center.x, b.center.y + 238 * k)) * AffineTransform.scale(k, k)
        let outline = HexColor.darker("#FFB347", 0.45)
        let lowestOrder = project.layers.filter { owns($0) }.map { $0.order }.min() ?? headLayer.order
        func add(_ name: String, _ parts: [CharacterParts.Part], bone: UUID, tags: [String], behind: Bool = false) {
            let shapes = parts.map { VectorShape(fillHex: $0.fill, strokeHex: $0.stroke, strokeWidth: $0.width * k, commands: VectorArt.transformed($0.cmds, by: m), opacity: $0.opacity) }
            let art = VectorArt(shapes: shapes)
            project.layers.append(Layer(name: name, kind: .vector, order: behind ? lowestOrder - 1 : project.maxOrder + 10, art: art,
                                        pivot: art.bounds.center, bounds: art.bounds, boundBoneIDs: [bone], bindingMode: .rigid, tags: tags))
        }
        var n = 0
        if !look.hair.isEmpty, look.hair != "none" {
            let col = look.hairColour
            let back = CharacterParts.hairBack(look.hair, colour: col, outline: outline)
            if !back.isEmpty { add("hair_back", back, bone: headBoneID, tags: ["hair"], behind: true); n += 1 }
            add("hair", CharacterParts.hairFront(look.hair, colour: col, outline: outline), bone: headBoneID, tags: ["hair"]); n += 1
        }
        if !look.outfit.isEmpty, look.outfit != "none" {
            add("outfit", CharacterParts.outfit(look.outfit, colour: look.outfitHex, outline: outline, accent: "#FF4D6D"), bone: spineBone ?? headBoneID, tags: ["outfit"]); n += 1
        }
        if !look.hat.isEmpty, look.hat != "none" {
            let parts = CharacterParts.hat(look.hat, colour: look.hatColour, outline: outline)
            if !parts.isEmpty { add("hat", parts, bone: headBoneID, tags: ["hat"]); n += 1 }
        }
        if !look.glasses.isEmpty, look.glasses != "none" {
            add("glasses", CharacterParts.glasses(look.glasses), bone: headBoneID, tags: ["glasses"]); n += 1
        }
        return n
    }

    /// Insert a character into an existing project.
    public static func insert(_ spec: CharacterSpec, into project: inout Project) {
        let build = make(spec)
        project.bones.append(contentsOf: build.bones)
        project.layers.append(contentsOf: build.layers)
    }
}
