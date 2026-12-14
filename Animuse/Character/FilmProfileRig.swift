import Foundation

/// Alternate cels on ONE editable skeleton. Called only by the film director
/// when building a fresh film; opening a user's saved project changes nothing.
enum FilmProfileRig {
    struct Shot {
        let start: Double
        let last: Double
        /// In screen space: -1 = left, 0 = front, 1 = right.
        let direction: Int
    }

    static func install(in p: inout Project, preset: CharacterSpec.Preset, shots: [Shot]) {
        let directions = [-1, 1].filter { d in shots.contains { $0.direction == d } }
        guard !shots.isEmpty, !p.layers.contains(where: { $0.tags.contains("film-front") }),
              let root = p.bones.first(where: { $0.tags.contains("root") }),
              let order = p.layers.first(where: { $0.name == "head" })?.order,
              root.length.isFinite, root.length > 0 else { return }

        let replate = preset == .robot && (p.canvasWidth > p.canvasHeight || !directions.isEmpty)
        guard replate || !directions.isEmpty else { return }
        if !directions.isEmpty { FilmGroundedGait.ensureFootBones(in: &p) }
        let ink = Artwork(preset: preset)
        let draft = Draft(ink: ink, shots: shots, directions: directions, headOrder: order,
                          origin: root.head, scale: root.length / 70,
                          bones: p.bones, rest: Pose(project: p, time: 0).boneRest)
        if replate { draft.refinishFront(in: &p) }
        guard !directions.isEmpty else { return }
        draft.gateFront(in: &p)
        draft.alternateCels(in: &p)
        for d in directions { draft.installSide(d, in: &p) }
        if preset == .cat { draft.tailFollowThrough(in: &p) }
    }

    /// Track.sample uses defaultValue on the very first key. A key at zero
    /// AND a matching default keep the opening frame, cuts and final hold exact.
    private struct Draft {
        let ink: Artwork
        let shots: [Shot]
        let directions: [Int]
        let headOrder: Int
        let origin: Vec2
        let scale: Double
        let bones: [Bone]
        let rest: [UUID: AffineTransform]

        func gate(_ d: Int) -> Track {
            var t = Track(defaultValue: shots.first?.direction == d ? 1 : 0, isDiscrete: true)
            for shot in shots {
                t.setKey(time: shot.start, value: shot.direction == d ? 1 : 0, easing: .linear)
            }
            return t // Fresh keys, including independent UUIDs, for every cel.
        }

        func bone(_ name: String) -> Bone? { bones.first { $0.name == name } }

        /// Body and head are authored about the hips. Limb plates instead
        /// have a local y axis *along* the bone, so the far arm isn't a copy
        /// displaced from the shoulder. Only the shoe uses the ankle's +x.
        func map(_ d: Int, limb: Bone? = nil, shoe: Bool = false) -> AffineTransform {
            let size = AffineTransform.scale(Double(d) * scale, scale)
            guard let limb, let m = rest[limb.id] else { return .translation(origin) * size }
            return m * .rotation(radians: shoe ? 0 : -.pi / 2) * size
        }

        func tags(_ d: Int, _ part: String, _ side: String? = nil) -> [String] {
            var t = ["film-profile", d == 1 ? "profile-right" : "profile-left", "profile-" + part]
            if let side { t += [side == "l" ? "profile-near" : "profile-far"] }
            return t
        }

        func refinishFront(in p: inout Project) {
            // Keep the familiar layer names and IDs. Pose keys, the original
            // switch slots, and any downstream selection refer to those IDs.
            for i in p.layers.indices {
                let layer = p.layers[i]
                guard layer.kind == .vector, let id = layer.boundBoneIDs.first,
                      let b = bones.first(where: { $0.id == id }) else { continue }
                let name = layer.name
                let left = b.tags.contains("left")
                var m = map(1)
                let plate: Plate
                if name == "body" { plate = ink.frontBody() }
                else if name == "head" { plate = ink.frontHead() }
                else if name == "face_extras" { plate = ink.frontBrows() }
                else if layer.tags.contains("cinema-collar") { plate = ink.neck(profile: false) }
                else if layer.tags.contains("cinema-receiver") { plate = ink.receiverPair() }
                else if layer.tags.contains("cinema-plate") { plate = ink.frontGlass() }
                else if name.hasPrefix("eyes_") { plate = ink.eyes(slot: name, profile: false) }
                else if name.hasPrefix("mouth_") { plate = ink.mouth(slot: name, profile: false) }
                else if name.hasPrefix("hand_") {
                    plate = ink.hand(slot: name, far: false)
                    m = map(left ? 1 : -1, limb: b)
                } else if name.hasPrefix("arm_") {
                    plate = ink.arm(upper: b.tags.contains("upper"), far: false)
                    m = map(left ? 1 : -1, limb: b)
                } else if name.hasPrefix("leg_") {
                    let upper = b.tags.contains("thigh")
                    var leg = ink.leg(upper: upper, far: false)
                    if !upper { leg.append(ink.shoe(far: false, fullFace: true), at: Vec2(0, 72)) }
                    plate = leg
                    m = map(left ? 1 : -1, limb: b)
                } else { continue }
                let art = plate.art(m, scale: scale)
                p.layers[i].art = art
                p.layers[i].bounds = art.bounds
                p.layers[i].pivot = art.bounds.center
                p.layers[i].tags.append("film-front")
            }
            // Portrait has no cinema finish pass; it still needs a neck and ear caps.
            guard let spine = bone("spine"), let head = bone("head") else { return }
            for (tag, name, b, z, plate) in [
                ("cinema-collar", "颈节与围巾", spine, headOrder - 71, ink.neck(profile: false)),
                ("cinema-receiver", "双侧接收器", head, headOrder - 1, ink.receiverPair()),
                ("cinema-plate", "面甲镀膜", head, headOrder + 1, ink.frontGlass())
            ] where !p.layers.contains(where: { $0.tags.contains(tag) }) {
                let a = plate.art(map(1), scale: scale)
                p.layers.append(Layer(name: name, kind: .vector, order: z, art: a, pivot: a.bounds.center,
                                      bounds: a.bounds, boundBoneIDs: [b.id], bindingMode: .rigid, tags: ["film-front"]))
            }
        }

        func gateFront(in p: inout Project) {
            let actor = Set(bones.map(\.id))
            for i in p.layers.indices {
                let layer = p.layers[i]
                // Don't hide a selector: its original blink / viseme / gesture
                // drives both the original and the new angle-specific art.
                guard layer.kind == .vector, layer.parentID == nil,
                      !actor.isDisjoint(with: layer.boundBoneIDs) else { continue }
                if !layer.tags.contains("film-front") { p.layers[i].tags.append("film-front") }
                p.layers[i].anim.opacity = gate(0)
            }
        }

        func alternateCels(in p: inout Project) {
            var variants: [Layer] = []
            let selectors = p.layers.filter { $0.kind == .switchLayer }
            for selector in selectors {
                let isEye = selector.tags.contains("eyes"), isHand = selector.tags.contains("hand")
                guard isEye || isHand || selector.tags.contains("mouth") else { continue }
                let side = selector.tags.contains("left") ? "l" : "r"
                let part = isHand ? "hand" : isEye ? "eye" : "mouth"
                for child in selector.childIDs {
                    guard let i = p.layers.firstIndex(where: { $0.id == child }),
                          let id = p.layers[i].boundBoneIDs.first, let b = bones.first(where: { $0.id == id }),
                          let front = p.layers[i].art else { continue }
                    let slot = p.layers[i].name
                    // A selection still names e.g. mouth_open. Its drawings
                    // now live underneath that slot, not in a second switch
                    // with a stale copy of the lip sync track.
                    var group = p.layers[i]
                    group.kind = .group
                    group.boundBoneIDs = []
                    group.art = nil
                    group.tags.removeAll { $0 == "film-front" }
                    // sortedLayers uses the immediate parent's order. Route
                    // the rear palm underneath the profile torso only.
                    group.order = isHand ? headOrder - (side == "l" ? 3 : 18) : selector.order
                    for d in [0] + directions {
                        let a: VectorArt
                        if d == 0 { a = front }
                        else if isHand { a = ink.hand(slot: slot, far: side == "r").art(map(d, limb: b), scale: scale) }
                        else if isEye { a = ink.eyes(slot: slot, profile: true).art(map(d), scale: scale) }
                        else { a = ink.mouth(slot: slot, profile: true).art(map(d), scale: scale) }
                        let label = d == 0 ? "正" : d > 0 ? "右" : "左"
                        let t = d == 0 ? ["film-front"] : tags(d, part, isHand ? side : nil)
                        var cel = Layer(name: label + " · " + slot, kind: .vector, parentID: child,
                                        art: a, pivot: a.bounds.center, bounds: a.bounds,
                                        boundBoneIDs: [id], bindingMode: .rigid, tags: t)
                        cel.anim.opacity = gate(d)
                        variants.append(cel)
                        group.childIDs.append(cel.id)
                    }
                    p.layers[i] = group
                }
            }
            // Pose composes group transforms in array order. Keep leaf art
            // ahead of its slot so the switch gaze offset is applied once.
            p.layers.insert(contentsOf: variants, at: 0)
        }

        func installSide(_ d: Int, in p: inout Project) {
            let label = d == 1 ? "右侧 · " : "左侧 · "
            func add(_ name: String, _ part: String, _ z: Int, _ boneName: String,
                     _ plate: Plate, side: String? = nil, limb: Bool = false) {
                guard let b = bone(boneName) else { return }
                let m = map(d, limb: limb ? b : nil, shoe: part == "shoe")
                let a = plate.art(m, scale: scale)
                var l = Layer(name: label + name, kind: .vector, order: z, art: a, pivot: a.bounds.center,
                              bounds: a.bounds, boundBoneIDs: [b.id], bindingMode: .rigid, tags: tags(d, part, side))
                l.anim.opacity = gate(d)
                p.layers.append(l)
            }
            for side in ["r", "l"] {
                let far = side == "r"
                let prefix = far ? "远 · " : "近 · "
                let leg = far ? 11 : 21
                let arm = headOrder - (far ? 23 : 8)
                add(prefix + "大腿", "thigh", leg, "leg_" + side + "_upper",
                    ink.leg(upper: true, far: far), side: side, limb: true)
                add(prefix + "小腿", "shin", leg + 1, "leg_" + side + "_lower",
                    ink.leg(upper: false, far: far), side: side, limb: true)
                add(prefix + "鞋底", "shoe", leg + 2, "foot_" + side,
                    ink.shoe(far: far), side: side, limb: true)
                add(prefix + "上臂", "upperarm", arm, "arm_" + side + "_upper",
                    ink.arm(upper: true, far: far), side: side, limb: true)
                add(prefix + "前臂", "forearm", arm + 1, "arm_" + side + "_fore",
                    ink.arm(upper: false, far: far), side: side, limb: true)
            }
            if ink.preset == .cat {
                for i in 1...3 {
                    add("尾巴 · \(i)", "tail", 4 + i, "tail_\(i)", ink.tail(i), limb: true)
                }
            }
            add("衔接", "neck", headOrder - 16, "spine", ink.neck(profile: true))
            add("躯干", "torso", headOrder - 15, "spine", ink.sideBody())
            let pin = FilmActing.scarfName(d)
            let split = bone(pin) != nil
            if split {
                add("围巾飘带", "streamer", headOrder - 13, pin, ink.streamer())
            }
            add("围巾", "scarf", headOrder - 12, "spine", ink.scarf(includeStreamer: !split))
            add("头部", "head", headOrder, "head", ink.sideHead())
            if ink.preset == .robot { add("弧面目镜", "visor", headOrder + 1, "head", ink.sideGlass()) }
        }

        /// Re-orient the actual tail chain, keeping all three joint pivots
        /// connected. Delay the tip slightly through each travelling shot.
        func tailFollowThrough(in p: inout Project) {
            for n in 1...3 {
                guard let i = p.bones.firstIndex(where: { $0.name == "tail_\(n)" }) else { continue }
                for shot in shots {
                    let d = Double(shot.direction)
                    let angle = d > 0 ? [120.0, 120, 120][n - 1] : 0
                    let span = shot.last - shot.start
                    let count = d == 0 ? 1 : max(2, Int(ceil(span * 6)))
                    for j in 0...count {
                        let t = shot.start + span * Double(j) / Double(count)
                        let swing = d * (2 + 1.8 * Double(n)) * sin(5.2 * t - 0.65 * Double(n))
                        p.bones[i].anim.rotation.setKey(time: t, value: angle + swing, easing: .linear)
                    }
                    if n == 1 {
                        for t in [shot.start, shot.last] {
                            p.bones[i].anim.x.setKey(time: t, value: d > 0 ? -60 * scale : 0, easing: .linear)
                        }
                    }
                }
            }
        }
    }
}

// MARK: - Drawings in the factory rig's 70-unit hip gauge

private func m(_ x: Double, _ y: Double) -> PathCommand { .move(Vec2(x, y)) }
private func l(_ x: Double, _ y: Double) -> PathCommand { .line(Vec2(x, y)) }
private func q(_ x: Double, _ y: Double, _ u: Double, _ v: Double) -> PathCommand {
    .quad(control: Vec2(x, y), to: Vec2(u, v))
}
private func c(_ x: Double, _ y: Double, _ u: Double, _ v: Double, _ a: Double, _ b: Double) -> PathCommand {
    .cubic(c1: Vec2(x, y), c2: Vec2(u, v), to: Vec2(a, b))
}

private extension FilmProfileRig {
    /// Each gradient also has a solid fallback. The light direction stays
    /// consistent in screen space when the drawing is reflected.
    struct Paint: ExpressibleByStringLiteral {
        var color: String
        var gradient: Gradient?
        init(stringLiteral value: String) { color = value }
        init(_ stops: [(Double, String)], _ start: Vec2 = Vec2(0.05, 0.77),
             _ end: Vec2 = Vec2(0.93, 0.24), radial: Double? = nil) {
            color = stops[stops.count / 2].1
            gradient = Gradient(stops: stops.map { GradientStop(offset: $0.0, hex: $0.1) },
                                start: start, end: end, radial: radial != nil, radius: radial)
        }
        static let edge: Paint = "#0B1E32"
        static let milk: Paint = "#FFF1CC"
        static let ice: Paint = "#8BE5F4"
        static let ceramic = Paint([(0, "#5DA7BC"), (0.13, "#47677E"), (0.42, "#91AFB9"),
                                    (0.68, "#CCD5CE"), (0.91, "#F8E9CA"), (1, "#FFD38F")])
        static let steel = Paint([(0, "#517F9C"), (0.12, "#15243B"), (0.29, "#294860"),
                                  (0.59, "#678599"), (0.82, "#202F44"), (1, "#B18D6B")],
                                 Vec2(0, 0.5), Vec2(1, 0.5))
        static let midnight = Paint([(0, "#091324"), (0.48, "#13324A"), (0.78, "#315971"), (1, "#52868F")])
        static let brass = Paint([(0, "#783620"), (0.35, "#BC5725"), (0.74, "#FFAF48"), (1, "#FFE6A3")])
        static let enamel = Paint([(0, "#0E253C"), (0.22, "#1F4C60"), (0.72, "#25838F"), (1, "#85D0C7")])
        static let far = Paint([(0, "#152839"), (0.37, "#253B51"), (0.85, "#4F6472"), (1, "#718A91")])
        static let scarf = Paint([(0, "#611B35"), (0.34, "#B53736"), (0.75, "#EE5934"), (1, "#FF9354")])
        static let visor = Paint([(0, "#136976"), (0.50, "#123449"), (0.86, "#061829"), (1, "#031424")],
                                 Vec2(0.69, 0.40), Vec2(0.69, 0.40), radial: 0.80)
        static let light = Paint([(0, "#EEFFFF"), (0.55, "#8BFCFF"), (1, "#3CD5E8")], Vec2(0.5, 0), Vec2(0.5, 1))
        static let ember = Paint([(0, "#FFFCD4"), (0.33, "#FFD273"), (0.72, "#FA832F"), (1, "#D93C28")],
                                 Vec2(0.63, 0.33), Vec2(0.63, 0.33), radial: 0.69)
        static let amber = Paint([(0, "#A94D35"), (0.36, "#D77F37"), (0.76, "#F5A958"), (1, "#FFE198")])
        static let mango = Paint([(0, "#D36D3A"), (0.35, "#FBA539"), (0.86, "#FFCE68"), (1, "#FFE99D")])
    }

    struct Plate {
        var shapes: [VectorShape] = []
        mutating func fill(_ path: [PathCommand], _ p: Paint, _ outline: Double = 0, opacity: Double = 1) {
            shapes.append(VectorShape(fillHex: p.color, strokeHex: outline > 0 ? Paint.edge.color : nil,
                                      strokeWidth: outline, commands: path, opacity: opacity, gradient: p.gradient))
        }
        mutating func line(_ path: [PathCommand], _ p: Paint, _ width: Double, _ opacity: Double = 1) {
            shapes.append(VectorShape(fillHex: "#00000000", strokeHex: p.color, strokeWidth: width,
                                      commands: path, opacity: opacity))
        }
        mutating func box(_ x: Double, _ y: Double, _ w: Double, _ h: Double, _ r: Double,
                          _ p: Paint, _ outline: Double = 0, opacity: Double = 1) {
            fill(Shapes.roundedRect(Rect(minX: x, minY: y, maxX: x + w, maxY: y + h), radius: r),
                 p, outline, opacity: opacity)
        }
        mutating func oval(_ x: Double, _ y: Double, _ w: Double, _ h: Double,
                           _ p: Paint, _ outline: Double = 0, opacity: Double = 1) {
            fill(Shapes.ellipse(center: Vec2(x, y), rx: w, ry: h), p, outline, opacity: opacity)
        }
        mutating func disc(_ x: Double, _ y: Double, _ r: Double, _ p: Paint, _ outline: Double = 0) {
            oval(x, y, r, r, p, outline)
        }
        mutating func arc(_ x: Double, _ y: Double, _ r: Double, _ start: Double, _ end: Double,
                          _ p: Paint, _ width: Double, _ opacity: Double = 1) {
            line(Shapes.arc(center: Vec2(x, y), rx: r, ry: r, startDeg: start, endDeg: end), p, width, opacity)
        }
        mutating func bolt(_ x: Double, _ y: Double, _ r: Double = 2) {
            disc(x, y, r, .steel, 0.8)
            line([m(x - r * 0.5, y + r * 0.35), l(x + r * 0.5, y - r * 0.35)], .milk, 0.8, 0.87)
        }
        mutating func append(_ plate: Plate, at point: Vec2 = .zero) {
            shapes += plate.art(.translation(point), scale: 1).shapes
        }
        func art(_ transform: AffineTransform, scale s: Double) -> VectorArt {
            VectorArt(shapes: shapes.map { shape in
                var copy = shape
                copy.commands = VectorArt.transformed(shape.commands, by: transform)
                copy.strokeWidth *= s
                return copy
            })
        }
    }

    struct Artwork {
        let preset: CharacterSpec.Preset
        var robot: Bool { preset == .robot }
        var cat: Bool { preset == .cat }
        var coat: Paint { cat ? .amber : .mango }
    }
}

// MARK: - Hero head, articulated expression artwork and radio hardware

private extension FilmProfileRig.Artwork {
    typealias Plate = FilmProfileRig.Plate
    typealias Paint = FilmProfileRig.Paint

    func beacon(back: Double) -> Plate {
        var a = Plate()
        let tip = back - (back == 0 ? 0 : 7)
        a.line([m(back, -288), l(tip, -320)], .edge, 5)
        a.line([m(back + 0.5, -292), l(tip + 0.5, -317)], .ice, 1.3)
        a.box(back - 7, -299, 14, 11, 3, .steel, 1.6)
        a.box(back - 9, -294, 18, 6, 2, .brass, 1.6)
        a.oval(tip, -322, 12, 12, "#FFA636", opacity: 0.14)
        a.disc(tip, -322, 9.2, .ember, 1.7)
        a.disc(tip + 2.3, -325, 2.5, .milk)
        return a
    }

    func sideHead() -> Plate {
        guard robot else { return animalHead() }
        var a = beacon(back: -33)
        // The projecting glass brow, recessed chin, swept-back antenna,
        // cooling vanes and circular receiver are distinct profile planes.
        a.box(-70, -264, 21, 62, 9, .steel, 2.5)
        for j in 0...3 { a.box(-72, -255 + 13 * Double(j), 11, 6, 2, .midnight, 1.2) }
        a.fill([m(-58, -276), c(-53, -290, -34, -292, -7, -292), l(27, -290),
                q(54, -289, 58, -269), l(62, -227), l(58, -199), q(55, -177, 35, -176),
                l(-15, -177), q(-44, -177, -52, -193), l(-62, -214), q(-69, -254, -58, -276), .close],
               .ceramic, 2.8)
        a.fill([m(-56, -273), q(-46, -289, -18, -288), l(-20, -274), q(-48, -260, -46, -236),
                l(-45, -209), l(-55, -209), q(-67, -241, -56, -273), .close], .enamel, 1.5)
        a.line([m(-46, -279), q(-30, -294, 31, -286), q(46, -284, 50, -276)], .milk, 2.1, 0.83)
        a.line([m(-13, -289), q(-16, -279, -13, -266), l(4, -252), l(6, -219),
                q(0, -205, 5, -180)], .edge, 1.4, 0.72)
        a.fill([m(-42, -202), q(-17, -199, 2, -213), l(5, -182), l(-19, -182),
                q(-39, -183, -42, -202), .close], .midnight)
        for i in 0...2 { a.box(-28 + Double(i) * 7, -195, 3.2, 8, 1.4, .ice, opacity: 0.59) }
        a.disc(-26, -237, 28.5, .steel, 2.6)
        a.disc(-26, -237, 24, .enamel, 2)
        a.arc(-26, -237, 23.2, 220, 329, .ice, 1.9)
        a.disc(-26, -237, 18.3, .brass, 2)
        a.disc(-26, -237, 14, .midnight, 1.4)
        // A little three-spoke radio dial, repeated at the chest.
        a.arc(-26, -237, 10, 195, 339, .ice, 1.7)
        a.line([m(-32, -233), l(-26, -237), l(-20, -233)], .ice, 1.4)
        a.disc(-26, -237, 3.4, .ember)
        a.bolt(-45, -273)
        a.bolt(11, -192)
        a.line([m(-44, -195), q(-40, -180, -6, -181)], .ice, 1.6, 0.61)
        return a
    }

    func sideGlass() -> Plate {
        var a = Plate()
        a.fill([m(0, -254), q(-1, -273, 12, -277), l(47, -279), q(64, -278, 67, -265),
                c(71, -250, 72, -227, 64, -214), q(58, -205, 43, -206), l(22, -208),
                q(4, -209, 2, -225), .close], .steel, 2.4)
        a.fill([m(6, -255), q(6, -270, 18, -272), l(46, -273), q(61, -272, 63, -261),
                c(67, -245, 67, -228, 60, -217), q(55, -211, 42, -212), l(24, -214),
                q(10, -215, 9, -228), .close], .visor, 1.7)
        a.line([m(10, -264), q(16, -274, 48, -272), q(57, -272, 61, -264)], .ice, 1.5, 0.75)
        a.line([m(67, -257), q(71, -238, 65, -221)], .milk, 1.8)
        a.fill([m(10, -252), l(20, -269), l(34, -270), l(14, -232), .close], "#B9FBFF", opacity: 0.095)
        a.fill([m(17, -226), l(41, -270), l(45, -270), l(21, -222), .close], "#B9FBFF", opacity: 0.075)
        a.line([m(30, -261), q(40, -265, 49, -261)], .ice, 1.6, 0.75)
        a.fill([m(22, -199), q(31, -205, 54, -202), q(61, -199, 55, -190),
                q(51, -184, 28, -186), q(19, -187, 22, -199), .close], .midnight, 1.6)
        return a
    }

    func frontHead() -> Plate {
        var a = beacon(back: 0)
        a.fill([m(-64, -250), q(-65, -290, -31, -291), q(0, -294, 31, -291),
                q(65, -290, 64, -250), l(62, -211), q(60, -176, 29, -176), l(-29, -176),
                q(-60, -176, -62, -211), .close], .ceramic, 2.7)
        a.box(-56, -280, 112, 74, 24, .steel, 2.2)
        a.box(-51, -275, 102, 64, 20, .visor, 1.4)
        a.box(-26, -204, 52, 18, 8.8, .midnight, 1.4)
        for sign in [-1.0, 1.0] {
            for i in 0...2 {
                let x = sign * (33 + Double(i) * 5)
                a.line([m(x, -200), l(x - sign * 2, -191)], .edge, 2.3, 0.73)
            }
            a.bolt(sign * 53, -207)
            a.line([m(sign * 55, -266), q(sign * 56, -230, sign * 53, -223)], .ice, 1.2, 0.81)
        }
        return a
    }

    func receiverPair() -> Plate {
        var a = Plate()
        for x in [-65.0, 65.0] {
            a.box(x - 12, -262, 24, 55, 9, .steel, 2)
            a.box(x - 8, -257, 16, 45, 7, .enamel, 1.8)
            a.box(x - 4, -251, 8, 33, 3.6, .brass, 1.3)
        }
        return a
    }

    func frontGlass() -> Plate {
        var a = Plate()
        a.line([m(-48, -277), q(-37, -292, 29, -288), q(44, -287, 53, -278)], .milk, 1.9, 0.80)
        a.line([m(-47, -264), q(-43, -275, -20, -274), l(27, -274), q(44, -274, 49, -263)], .ice, 1.6, 0.72)
        a.line([m(-45, -219), q(-31, -209, 4, -213)], .ice, 1.2, 0.61)
        a.fill([m(-49, -245), l(-32, -271), l(-16, -271), l(-45, -223), .close], "#DBFCFF", opacity: 0.084)
        a.fill([m(-9, -271), l(-4, -271), l(-34, -218), l(-40, -218), .close], "#DBFCFF", opacity: 0.076)
        a.line([m(59, -259), q(62, -216, 55, -203)], .milk, 1.7)
        a.line([m(-31, -180), q(0, -176, 31, -180)], .ice, 1.7)
        return a
    }

    func frontBrows() -> Plate {
        var a = Plate()
        for sign in [-1.0, 1.0] {
            a.line([m(13 * sign, -261), q(24 * sign, -265, 36 * sign, -261)], .ice, 1.6, 0.72)
        }
        return a
    }

    func eyes(slot: String, profile: Bool) -> Plate {
        var a = Plate()
        let closed = slot == "eyes_closed"
        if robot {
            for x in profile ? [39.0] : [-23.0, 23.0] {
                if closed {
                    a.line([m(x - 10, -240), q(x, -237, x + 10, -240)], .ice, 3.8)
                    continue
                }
                a.oval(x, -241, 16.4, 18.3, "#4BEFFE", opacity: 0.095)
                a.oval(x, -241, 10.5, 14, .light)
                a.oval(x + (profile ? 2 : 0), -241, 6.6, 9.7, .visor)
                a.disc(x + 3, -246, 2.8, "#FFFFFF")
                a.disc(x - 2.2, -237.8, 1.25, .ice)
            }
        } else if closed {
            a.line([m(22, -240), q(32, -230, 45, -242)], .edge, 3.8)
        } else {
            a.oval(32, -241, 13.5, 17.8, .milk, 2)
            a.oval(36, -240, 9.6, 14, cat ? .enamel : .midnight)
            a.oval(38, -240, cat ? 3.5 : 6.2, 10.3, .edge)
            a.disc(32, -248, 4, "#FFFFFF")
            a.disc(39, -237, 1.5, .ice)
        }
        return a
    }

    func mouth(slot: String, profile: Bool) -> Plate {
        var a = Plate()
        let x = robot ? (profile ? 40.0 : 0) : 46.0
        let y = robot ? -194.5 : -201
        let w = robot ? (profile ? 11.0 : 16.0) : 11.5
        let color: Paint = robot ? .light : .edge
        switch slot {
        case "mouth_wide", "mouth_open", "mouth_small":
            let h = slot == "mouth_wide" ? 6.2 : slot == "mouth_open" ? 4.7 : 3
            if robot {
                for i in -2...2 {
                    let v = h * (1 - Double(abs(i)) * 0.22)
                    a.box(x + Double(i) * (w * 0.46) - 1.55, y - v, 3.1, 2 * v, 1.5, color)
                }
            } else {
                a.oval(x, y, w * h / 7, h * 1.3, "#752C30", 1.4)
                a.oval(x + 0.7, y + h * 0.63, w * h / 11, h * 0.52, "#FF8981")
            }
        case "mouth_smile", "mouth_sad":
            let bend = slot == "mouth_smile" ? 8.0 : -8
            a.line([m(x - w, y - bend / 4), q(x, y + bend, x + w, y - bend / 4)], color, 3.5)
        default:
            if robot { a.box(x - w * 0.72, y - 1.55, w * 1.44, 3.1, 1.55, color) }
            else { a.line([m(x - w, y - 1.8), q(x, y + 5.5, x + w, y - 1.8)], color, 2.8) }
        }
        return a
    }
}

// MARK: - Fitted chest, traveller's pack, woven signal scarf

private extension FilmProfileRig.Artwork {
    func frontBody() -> Plate {
        var a = Plate()
        a.box(-45, -51, 90, 55, 17, .steel, 2.9)
        for i in 0...2 { a.box(-36, -29 + 8 * Double(i), 72, 4, 2, .edge, 0.8) }
        a.box(-28, -19, 56, 23, 8, .enamel, 2.4)
        a.box(-13, -12, 26, 4, 2, .brass, 1.1)
        a.fill([m(-52, -134), q(-43, -145, 0, -145), q(43, -145, 52, -134), l(54, -108),
                l(42, -44), q(39, -27, 19, -25), l(-19, -25), q(-39, -27, -42, -44),
                l(-54, -108), .close], .ceramic, 2.8)
        a.fill([m(-41, -122), q(-19, -113, 0, -115), q(19, -113, 41, -122), l(34, -72),
                q(26, -43, 0, -38), q(-26, -43, -34, -72), .close], .enamel, 2.2)
        a.line([m(-37, -113), q(0, -103, 37, -113)], .ice, 1.7, 0.76)
        for sign in [-1.0, 1.0] {
            a.bolt(sign * 33, -106)
            a.bolt(sign * 28, -46)
            a.line([m(sign * 48, -104), l(sign * 39, -55)], .milk, 1.4, 0.7)
            for j in 0...2 {
                let x = sign * (5 + Double(j) * 6)
                a.line([m(x, -51), l(x, -46)], .edge, 1.8)
            }
        }
        a.disc(0, -81, 24, .steel, 2)
        a.disc(0, -81, 19.8, .midnight, 1.2)
        a.arc(0, -81, 17, 207, 336, .brass, 3.2)
        a.arc(0, -81, 17, 27, 153, .ice, 1.3)
        a.disc(0, -81, 11.6, .brass, 2)
        a.disc(0, -81, 8.8, .ember)
        a.disc(2.8, -85, 2.4, .milk)
        return a
    }

    func sideBody() -> Plate {
        var a = Plate()
        if !robot {
            a.fill([m(-9, -147), q(30, -144, 47, -81), q(62, -17, 24, 1),
                    q(-20, 15, -40, -12), c(-58, -40, -47, -140, -9, -147), .close], coat, 2.7)
            a.fill([m(36, -106), q(67, -23, 28, -5), c(6, -11, 4, -81, 36, -106), .close], .milk)
            a.line([m(-43, -66), q(-42, -27, -29, -16)], .milk, 2.1, 0.57)
            if cat {
                for j in 0...2 {
                    let y = -98.0 + Double(j) * 17
                    a.fill([m(-42, y), q(-30, y + 1, -18, y + 11), l(-43, y + 8), .close],
                           "#9F4935", opacity: 0.63)
                }
            }
            return a
        }
        // The rear battery case and its fastening strap break the symmetric
        // outline. Even at the wide lens you can read which way Bolt is going.
        a.fill([m(-42, -119), q(-67, -138, -72, -110), l(-75, -51),
                q(-75, -36, -59, -31), l(-36, -27), .close], .midnight, 2.7)
        a.box(-70, -112, 30, 74, 8, .enamel, 1.9)
        a.box(-72, -109, 8, 41, 3.6, .brass, 1.8)
        a.box(-69, -63, 20, 16, 4, .steel, 1.8)
        for i in 0...2 { a.box(-65 + 4 * Double(i), -59, 2, 7, 1, .ice, opacity: 0.75) }
        a.line([m(-63, -115), q(-67, -134, -43, -139)], .edge, 6.5)
        a.line([m(-63, -115), q(-67, -134, -43, -139)], .ice, 1.6, 0.72)
        a.box(-35, -43, 67, 51, 15, .steel, 2.6)
        a.box(-33, -24, 66, 23, 9, .enamel, 2.3)
        a.fill([m(-44, -132), q(-40, -145, -14, -145), l(22, -141), q(42, -137, 46, -113),
                l(51, -83), q(52, -49, 35, -35), q(19, -22, -22, -29),
                q(-42, -33, -44, -57), .close], .ceramic, 2.6)
        a.fill([m(35, -122), q(50, -106, 51, -78), q(49, -49, 32, -38),
                l(24, -54), q(37, -88, 26, -115), .close], .enamel, 1.9)
        a.oval(43, -80, 9.3, 20, .midnight, 1.8)
        a.oval(45, -80, 6, 15, .brass, 1.6)
        a.oval(47, -81, 3.5, 9.4, .ember)
        a.line([m(40, -122), q(43, -118, 46, -103)], .milk, 2.1)
        a.fill([m(-44, -100), l(-30, -104), l(-24, -39), l(-38, -46), .close], .enamel, 1.5)
        a.line([m(-42, -51), q(-26, -40, -9, -41)], .edge, 1.3, 0.72)
        a.bolt(-30, -56)
        a.bolt(18, -44)
        a.box(-25, -16, 31, 5, 2.5, .brass, 1.5)
        return a
    }

    func neck(profile: Bool) -> Plate {
        var a = Plate()
        a.box(-19, -198, 38, 67, 8, robot ? .steel : coat, 2.4)
        if robot {
            for y in [-175.0, -167.0, -159.0] { a.box(-22, y, 44, 6, 3, .steel, 1.6) }
        }
        if !profile {
            a.fill([m(-34, -160), q(-54, -165, -76, -133), l(-64, -135), l(-65, -123),
                    q(-40, -144, -19, -139), .close], .scarf, 2.3)
            a.fill([m(-37, -167), q(1, -152, 37, -167), q(47, -150, 36, -137),
                    q(5, -126, -38, -138), q(-48, -154, -37, -167), .close], .scarf, 2.5)
            a.line([m(-34, -157), q(3, -145, 38, -158)], "#FFB25C", 2.4)
            a.line([m(-38, -148), q(-6, -135, 30, -144)], "#812B38", 2.3, 0.80)
            a.disc(-34, -146, 8.8, .brass, 1.8)
            a.disc(-34, -146, 4.7, .midnight, 1.4)
        }
        return a
    }

    func streamer() -> Plate {
        var a = Plate()
        a.fill([m(-31, -160), c(-59, -172, -68, -133, -114, -148),
                l(-104, -137), l(-117, -132), c(-83, -117, -63, -152, -35, -133), .close], .scarf, 2.3)
        a.line([m(-47, -154), c(-66, -155, -81, -130, -105, -140)], "#FFC670", 2.2)
        a.line([m(-93, -142), l(-96, -129)], "#FFC670", 2.2)
        return a
    }

    func scarf(includeStreamer: Bool) -> Plate {
        var a = includeStreamer ? streamer() : Plate()
        a.fill([m(-32, -166), q(12, -158, 33, -166), q(48, -149, 37, -140),
                q(22, -126, -35, -139), q(-43, -148, -32, -166), .close], .scarf, 2.4)
        a.line([m(-26, -157), q(16, -147, 37, -159)], "#FFC670", 2.6)
        a.line([m(-28, -147), q(9, -137, 36, -150)], "#802237", 2.2, 0.8)
        a.disc(-33, -150, 12.4, .scarf, 2.1)
        a.disc(-33, -150, 7.4, .brass, 1.2)
        a.disc(-33, -150, 3.8, .midnight, 1.2)
        return a
    }

    func animalHead() -> Plate {
        var a = Plate()
        if cat {
            a.fill([m(-7, -273), l(10, -311), q(15, -319, 18, -307), l(32, -270), .close], .amber, 2.5)
        } else {
            a.fill([m(-7, -275), q(-41, -303, -14, -307), q(-20, -296, 6, -285), .close], .mango, 2)
        }
        a.fill([m(-59, -257), q(-35, -302, 22, -284), q(55, -274, 57, -231), l(68, -217),
                q(70, -195, 41, -182), q(6, -168, -32, -185), q(-77, -202, -59, -257), .close], coat, 2.8)
        a.fill([m(15, -214), q(34, -227, 64, -221), q(75, -202, 45, -187),
                q(21, -180, -6, -185), q(-2, -199, 15, -214), .close], .milk)
        if cat {
            a.fill([m(-51, -256), l(-51, -303), q(-49, -321, -39, -312), l(-6, -277),
                    q(-17, -259, -40, -255), .close], .amber, 2.5)
            a.fill([m(-43, -266), l(-42, -301), q(-32, -291, -19, -277), .close], "#B44543")
            a.oval(64, -218, 7, 5.2, "#953D3C", 1.4)
            for i in 0...2 {
                let offset = Double(i) * 6
                a.line([m(20, -214 + offset), q(0, -220 + offset, -25, -220 + offset * 1.7)], .edge, 1.7, 0.8)
                a.line([m(54, -210 + offset), l(82, -213 + offset * 1.4)], .edge, 1.5, 0.75)
            }
        } else {
            a.oval(56, -218, 8, 4.5, "#BE6037", 1.5)
            a.oval(-28, -257, 12, 18, .milk, opacity: 0.19)
        }
        a.oval(5, -220, 12, 6.8, "#FE6D51", opacity: 0.43)
        a.line([m(17, -262), q(28, -272, 42, -266)], .edge, 2.5, 0.86)
        return a
    }

    func tail(_ n: Int) -> Plate {
        var a = Plate()
        let w = 12.0 - Double(n)
        let h = n == 1 ? 44.0 : n == 2 ? 40 : 36
        a.box(-w, -w, 2 * w, h + 2 * w, w, .amber, 2.2)
        a.box(-w + 0.5, h - 14, 2 * w - 1, 6, 1, "#A34A38", opacity: 0.86)
        if n == 3 { a.box(-w + 0.5, h - 6, 2 * w - 1, 15, 7, .milk) }
        return a
    }
}

// MARK: - Limbs in joint coordinates (near and occluded planes)

private extension FilmProfileRig.Artwork {
    func leg(upper: Bool, far: Bool) -> Plate {
        var a = Plate()
        let h = upper ? 78.0 : 72
        if !robot {
            let w = upper ? 17.0 : 14
            a.fill([m(-w, 6), q(-w, -18, 2, -15), q(w, -13, w, 0),
                    l(w - 2, h), q(0, h + 24, 2 - w, h), .close], coat, 2.4)
            if far { a.fill(a.shapes[0].commands, "#39354F", opacity: 0.38) }
            if !upper { a.box(-14, 49, 28, 19, 5, far ? .far : .scarf, 1.9) }
            return a
        }
        let face: Paint = far ? .far : .ceramic
        let trim: Paint = far ? .midnight : .enamel
        a.box(-9, -5, 18, h + 12, 8, .steel, 2)
        a.box(-12, h - 25, 24, 16, 5, trim, 1.8)
        a.box(-10, h - 19, 20, 3, 1, far ? .steel : .brass)
        if upper {
            a.disc(0, 5, 17, trim, 2)
            a.fill([m(-16, 13), q(-12, 7, 10, 9), q(19, 14, 17, 28), l(12, 53),
                    q(3, 61, -12, 54), q(-21, 36, -16, 13), .close], face, 2.5)
            a.line([m(-13, 19), q(-14, 44, -9, 50)], far ? .steel : .ice, 1.8)
            a.box(-5, 18, 10, 24, 4, trim, 1.7)
            a.box(-2.5, 23, 5, 7, 1.5, far ? .steel : .brass)
            a.disc(0, 78, 13, .midnight, 2)
        } else {
            a.fill([m(-13, 9), q(-18, 20, -13, 39), l(-10, 54), q(1, 61, 12, 55),
                    l(17, 17), q(17, 7, 6, 5), .close], face, 2.4)
            a.fill([m(-10, 17), q(-16, 22, -9, 40), l(-6, 50), l(1, 52),
                    l(-1, 17), .close], trim, 1.2)
            a.line([m(13, 19), l(9, 48)], far ? .steel : .milk, 1.6, 0.77)
            a.disc(0, 0, 14.5, trim, 2.2)
            a.disc(0, 0, 9.7, .steel, 1.7)
            a.disc(0, 0, 5.4, far ? .midnight : .brass, 1.6)
            a.box(-11.5, 56, 23, 8, 3.4, trim, 1.8)
            if !far { a.line([m(-8, 59), l(8, 59)], .ice, 1.4) }
        }
        return a
    }

    func shoe(far: Bool, fullFace: Bool = false) -> Plate {
        var a = Plate()
        let toe: Double = fullFace ? 20 : 32
        let heel: Double = fullFace ? -14 : -16
        let trim: Paint = far ? .far : (robot ? .enamel : .scarf)
        // Keep the edge un-stroked: the visible tread, not the centre
        // of a stroke, shares exactly the gait solver's contact segment
        // [-14, 30] at ankle.y + 18. The curved toe starts above it.
        a.fill([m(heel, 8), l(toe, 8), l(toe, 13), q(toe, 16, toe - 2, 18),
                l(heel + 2, 18), q(heel, 17, heel, 13), .close], .edge)
        a.fill([m(heel + 1.4, 10), l(heel + 2, -2), q(-12, -12, -4, -13),
                l(5, -13), q(11, -12, 13, -5), l(toe - 5, 0), q(toe - 1, 2, toe - 1.3, 11),
                q(toe - 10, 14, 5, 12), l(-11, 12), .close], trim, 2.2)
        a.fill([m(toe - 17, 10.5), q(toe - 14, -3, toe - 6, 0),
                q(toe - 2, 2, toe - 2, 10), .close], far ? .steel : .brass, 1.1)
        a.line([m(heel + 2, 13.7), l(toe - 2, 13.7)], far ? .steel : .milk, 1.4)
        a.disc(-3, -1.5, 7, .midnight, 1.6)
        a.disc(-3, -1.5, 3.6, far ? .steel : .brass)
        for j in 0...2 { a.line([m(-11 + 9 * Double(j), 15), l(-11 + 9 * Double(j), 17.5)], .steel, 1.6) }
        return a
    }

    func arm(upper: Bool, far: Bool) -> Plate {
        var a = Plate()
        let h = upper ? 62.0 : 58
        if !robot {
            a.box(-13, -10, 26, h + 20, 13, coat, 2.3)
            if far { a.fill(a.shapes[0].commands, "#39354F", opacity: 0.38) }
            if !upper { a.box(-14, 33, 28, 14, 6, far ? .far : .scarf, 1.8) }
            return a
        }
        let trim: Paint = far ? .midnight : .enamel
        let face: Paint = far ? .far : .ceramic
        a.box(-9.5, -4, 19, h + 10, 8, .steel, 2.3)
        if upper {
            a.box(-13, 13, 26, 35, 8, face, 2.2)
            a.box(-13.6, 36, 27.2, 9, 3, trim, 1.7)
            a.line([m(-9, 40), l(9, 40)], far ? .steel : .brass, 2.4)
            a.disc(0, 0, 20.5, .steel, 2.6)
            a.disc(0, 0, 16.8, trim, 1.7)
            a.arc(0, 0, 14, 198, 326, far ? .steel : .ice, 2)
            a.disc(0, 0, 9.7, far ? .far : .brass, 1.8)
            a.disc(0, 0, 5, .midnight, 1.3)
            a.disc(0, 0, 2.1, far ? .steel : .ice)
            a.disc(0, h, 11, .midnight, 1.8)
        } else {
            a.fill([m(-10, 8), q(-17, 13, -15, 28), l(-12, 43),
                    q(0, 49, 13, 43), l(15, 22), q(15, 8, 5, 7), .close], face, 2.4)
            a.box(-14, 38, 28, 11, 4, trim, 1.8)
            a.line([m(-10, 43), l(10, 43)], far ? .steel : .brass, 2.4)
            a.disc(0, 0, 11.8, trim, 2)
            a.disc(0, 0, 7.8, .steel, 1.6)
            a.disc(0, 0, 4.2, far ? .far : .brass, 1.2)
            a.box(-6, 17, 12, 15, 3.5, .midnight, 1.4)
            a.box(-3, 20, 6, 3.4, 1, far ? .steel : .ice)
            a.box(-3, 26, 6, 3.4, 1, far ? .steel : .brass)
        }
        return a
    }

    func hand(slot: String, far: Bool) -> Plate {
        var a = Plate()
        let palm: Paint = far ? .far : (robot ? .ceramic : coat)
        let joint: Paint = far ? .midnight : (robot ? .enamel : .milk)
        if slot == "hand_hold" {
            a.line([m(-12, 70), q(-21, 45, 1, 47), q(20, 49, 14, 70)], .edge, 10.6)
            a.line([m(-12, 70), q(-21, 45, 1, 47), q(20, 49, 14, 70)], palm, 6.5)
            return a
        }
        let fist = slot == "hand_fist", point = slot == "hand_point"
        a.box(-13, 49, 26, 21, 9.5, joint, 2.2)
        // Rounded individual finger plates. The pointing variant reaches
        // along the wrist's tangent, as expected by MotionLibrary.gesture.
        for j in 0...2 {
            let x = -12 + Double(j) * 8
            let finger: Double = point && j == 2 ? 28 : (fist || point ? 11 : (j == 1 ? 17 : 14))
            a.box(x, 59, 8.6, finger, 4.1, palm, 1.8)
        }
        a.box(-11, 49, 22, 16, 7, palm, 1.7)
        a.fill([m(9, 52), q(18, 53, 17, 61), l(15, 66), q(11, 69, 8, 64),
                l(6, 59), q(5, 55, 9, 52), .close], palm, 1.7)
        if robot {
            a.box(-6.5, 53.5, 10, 6.5, 2.6, joint, 1.1)
            a.line([m(-4, 57), l(1, 57)], far ? .steel : .ice, 1.3)
        }
        return a
    }
}
