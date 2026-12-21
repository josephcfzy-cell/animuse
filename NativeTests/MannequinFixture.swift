import Foundation
#if canImport(Animuse)
@testable import Animuse
#endif

/// Test-only articulated mannequin. The production app ships no stock
/// character, so host and native tests build this neutral figure from plain
/// geometric primitives. It keeps the skeleton and layer naming conventions
/// that presets, lip-sync and the live-rig tools address by tag (head, eyes,
/// mouth, arm, leg, hand switches), which lets tests exercise the real
/// editing paths without depending on any bundled artwork.
public enum MannequinFixture {
    public struct Build {
        public var bones: [Bone]
        public var layers: [Layer]
    }

    struct Rig {
        private(set) var bones: [Bone] = []
        private(set) var rest: [UUID: AffineTransform] = [:]

        mutating func add(name: String, parent: UUID?, worldHead: Vec2, worldAngle deg: Double, length: Double,
                          tags: [String], bend: Double = 1) -> Bone {
            let parentRest = parent.flatMap { rest[$0] } ?? .identity
            let localHead = parentRest.inverted.apply(worldHead)
            let parentAngleDeg = parentRest.rotation * Angle.rad2deg
            let restAngle = Angle.normalize((deg - parentAngleDeg) * Angle.deg2rad) * Angle.rad2deg
            let b = Bone(name: name, parentID: parent, head: localHead, length: length, restAngle: restAngle,
                         bendSign: bend, colorHex: "#5AC8FA", tags: tags)
            bones.append(b)
            rest[b.id] = parentRest * AffineTransform.translation(localHead) * AffineTransform.rotation(radians: restAngle * Angle.deg2rad)
            return b
        }
        func head(_ b: Bone) -> Vec2 { rest[b.id]?.apply(.zero) ?? .zero }
        func tail(_ b: Bone) -> Vec2 { rest[b.id]?.apply(Vec2(b.length, 0)) ?? .zero }
    }

    public static let boneNames = ["hips", "spine", "head", "arm_l_upper", "arm_l_fore", "arm_r_upper", "arm_r_fore",
                                   "leg_l_upper", "leg_l_lower", "leg_r_upper", "leg_r_lower"]

    /// `scale` and `position` place the figure exactly like the removed factory did:
    /// local origin is between the feet, y grows down, the figure faces the viewer.
    public static func build(scale s: Double = 1, position: Vec2 = .zero) -> Build {
        precondition(s > 0 && s.isFinite)
        func place(_ p: Vec2) -> Vec2 { Vec2(p.x * s + position.x, p.y * s + position.y) }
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
        let shell = "#A7A7AE", panel = "#5C5C63", accent = "#0A84FF", ink = "#5AC8FA"
        let shade = HexColor.darker(shell, 0.18), outline = HexColor.darker(shell, 0.45), palm = HexColor.lighter(shell, 0.25)
        func shape(_ cmds: [PathCommand], _ fill: String, stroke: String? = nil, width: Double = 0) -> VectorShape {
            VectorShape(fillHex: fill, strokeHex: stroke, strokeWidth: width * s, commands: placeAll(cmds))
        }
        func world(_ cmds: [PathCommand], _ fill: String, stroke: String? = nil, width: Double = 0) -> VectorShape {
            // Canvas-space geometry: bones already carry the character position.
            VectorShape(fillHex: fill, strokeHex: stroke, strokeWidth: width * s, commands: cmds)
        }

        var rig = Rig()
        let hips = rig.add(name: "hips", parent: nil, worldHead: place(.zero), worldAngle: -90, length: 70 * s, tags: ["root", "hips", "body"])
        let spine = rig.add(name: "spine", parent: hips.id, worldHead: place(Vec2(0, -70)), worldAngle: -90, length: 90 * s, tags: ["spine", "body"])
        let head = rig.add(name: "head", parent: spine.id, worldHead: place(Vec2(0, -160)), worldAngle: -90, length: 90 * s, tags: ["head", "neck"])
        let armLU = rig.add(name: "arm_l_upper", parent: spine.id, worldHead: place(Vec2(52, -125)), worldAngle: 50, length: 62 * s, tags: ["arm", "upper", "left"], bend: -1)
        let armLF = rig.add(name: "arm_l_fore", parent: armLU.id, worldHead: rig.tail(armLU), worldAngle: 70, length: 58 * s, tags: ["arm", "forearm", "hand", "left"], bend: -1)
        let armRU = rig.add(name: "arm_r_upper", parent: spine.id, worldHead: place(Vec2(-52, -125)), worldAngle: 130, length: 62 * s, tags: ["arm", "upper", "right"], bend: 1)
        let armRF = rig.add(name: "arm_r_fore", parent: armRU.id, worldHead: rig.tail(armRU), worldAngle: 110, length: 58 * s, tags: ["arm", "forearm", "hand", "right"], bend: 1)
        let legLU = rig.add(name: "leg_l_upper", parent: hips.id, worldHead: place(Vec2(16, 0)), worldAngle: 90, length: 78 * s, tags: ["leg", "thigh", "left"], bend: 1)
        let legLL = rig.add(name: "leg_l_lower", parent: legLU.id, worldHead: rig.tail(legLU), worldAngle: 90, length: 72 * s, tags: ["leg", "shin", "foot", "left"], bend: 1)
        let legRU = rig.add(name: "leg_r_upper", parent: hips.id, worldHead: place(Vec2(-16, 0)), worldAngle: 90, length: 78 * s, tags: ["leg", "thigh", "right"], bend: -1)
        let legRL = rig.add(name: "leg_r_lower", parent: legRU.id, worldHead: rig.tail(legRU), worldAngle: 90, length: 72 * s, tags: ["leg", "shin", "foot", "right"], bend: -1)

        var layers: [Layer] = []
        var order = 10
        func addLayer(_ name: String, _ shapes: [VectorShape], bones: [UUID], mode: BindingMode = .rigid, tags: [String] = []) {
            let art = VectorArt(shapes: shapes)
            layers.append(Layer(name: name, kind: .vector, order: order, art: art, pivot: art.bounds.center,
                                bounds: art.bounds, boundBoneIDs: bones, bindingMode: mode, tags: tags))
            order += 10
        }
        func addSwitch(_ name: String, bone: UUID, tags: [String], children: [(String, [VectorShape])]) {
            var ids: [UUID] = []
            for (cname, shapes) in children {
                let art = VectorArt(shapes: shapes)
                layers.append(Layer(name: cname, kind: .vector, parentID: nil, order: 0, art: art, pivot: art.bounds.center,
                                    bounds: art.bounds, boundBoneIDs: [bone], bindingMode: .rigid, tags: tags + ["child"]))
                ids.append(layers[layers.count - 1].id)
            }
            var sw = Layer(name: name, kind: .switchLayer, order: order, tags: tags)
            sw.childIDs = ids
            layers.append(sw)
            // Children are stored before their switch; give each its parent.
            for (i, id) in ids.enumerated() { layers[layers.count - ids.count - 1 + i].parentID = sw.id }
            order += 10
        }

        for (upper, lower, side) in [(legLU, legLL, "left"), (legRU, legRL, "right")] {
            let knee = rig.tail(upper), ankle = rig.tail(lower), hip = rig.head(upper)
            addLayer("leg_\(side)_thigh", [world(Shapes.capsule(from: hip, to: knee, width: 34 * s), shade, stroke: outline, width: 3)], bones: [upper.id], tags: ["leg", side])
            let foot = Shapes.ellipse(center: Vec2(ankle.x + (side == "left" ? 7 : -7) * s, ankle.y + 6 * s), rx: 24 * s, ry: 12 * s)
            addLayer("leg_\(side)_shin", [world(Shapes.capsule(from: knee, to: ankle, width: 28 * s), shade, stroke: outline, width: 3),
                                          world(foot, accent, stroke: outline, width: 3)], bones: [lower.id], tags: ["leg", "foot", side])
        }
        let torso = Rect(minX: -62, minY: -142, maxX: 62, maxY: 4)
        let screen = Rect(minX: -36, minY: -118, maxX: 36, maxY: -20)
        addLayer("body", [shape(Shapes.roundedRect(torso, radius: 18), shell, stroke: outline, width: 3),
                          shape(Shapes.roundedRect(screen, radius: 10), panel),
                          shape(Shapes.circle(center: Vec2(0, -70), r: 9), accent)], bones: [hips.id, spine.id], mode: .smooth, tags: ["body"])
        for (upper, fore, side) in [(armLU, armLF, "left"), (armRU, armRF, "right")] {
            let shoulder = rig.head(upper), elbow = rig.tail(upper), wrist = rig.tail(fore)
            addLayer("arm_\(side)_upper", [world(Shapes.capsule(from: shoulder, to: elbow, width: 28 * s), shell, stroke: outline, width: 3)], bones: [upper.id], tags: ["arm", side])
            addLayer("arm_\(side)_fore", [world(Shapes.capsule(from: elbow, to: wrist, width: 26 * s), shell, stroke: outline, width: 3)], bones: [fore.id], tags: ["arm", side])
            let dir = (wrist - elbow).normalized, nrm = Vec2(-dir.y, dir.x), r = 16 * s
            var fist = [world(Shapes.circle(center: wrist, r: r * 0.9), palm, stroke: outline, width: 3)]
            for i in 0..<3 { fist.append(world(Shapes.circle(center: wrist + dir * (r * 0.35) + nrm * (Double(i - 1) * 6.5 * s), r: 2.6 * s), outline)) }
            addSwitch("hand_\(side)", bone: fore.id, tags: ["arm", "hand", side], children: [
                ("hand_open", [world(Shapes.circle(center: wrist, r: r), palm, stroke: outline, width: 3)]),
                ("hand_fist", fist),
                ("hand_point", [world(Shapes.circle(center: wrist, r: r * 0.8), palm, stroke: outline, width: 3),
                                world(Shapes.capsule(from: wrist + dir * (r * 0.2) + nrm * (4 * s), to: wrist + dir * (r * 1.8) + nrm * (4 * s), width: 7.5 * s), palm, stroke: outline, width: 2)]),
                ("hand_hold", [world(Shapes.circle(center: wrist, r: r * 0.85), palm, stroke: outline, width: 3)])
            ])
        }
        let eyeY = -244.0
        addLayer("head", [shape(Shapes.roundedRect(Rect(minX: -64, minY: -290, maxX: 64, maxY: -176), radius: 22), shell, stroke: outline, width: 3),
                          shape(Shapes.roundedRect(Rect(minX: -52, minY: -276, maxX: 52, maxY: -212), radius: 14), HexColor.darker(panel, 0.2)),
                          shape(Shapes.circle(center: Vec2(0, -312), r: 9), accent)], bones: [head.id], tags: ["head", "face"])
        addSwitch("eyes", bone: head.id, tags: ["eyes", "face"], children: [
            ("eyes_open", [shape(Shapes.roundedRect(Rect(minX: -40, minY: eyeY - 10, maxX: -10, maxY: eyeY + 10), radius: 6), ink),
                           shape(Shapes.roundedRect(Rect(minX: 10, minY: eyeY - 10, maxX: 40, maxY: eyeY + 10), radius: 6), ink)]),
            ("eyes_closed", [shape([.move(Vec2(-40, eyeY)), .line(Vec2(-10, eyeY))], ink, stroke: ink, width: 4),
                             shape([.move(Vec2(10, eyeY)), .line(Vec2(40, eyeY))], ink, stroke: ink, width: 4)])
        ])
        addLayer("face_extras", [shape(Shapes.arc(center: Vec2(-25, eyeY - 24), rx: 12, ry: 6, startDeg: 200, endDeg: 340), outline, stroke: outline, width: 3.5),
                                 shape(Shapes.arc(center: Vec2(25, eyeY - 24), rx: 12, ry: 6, startDeg: 200, endDeg: 340), outline, stroke: outline, width: 3.5)],
                bones: [head.id], tags: ["face", "brows"])
        let mc = Vec2(0, eyeY + 40)
        func mouth(_ box: Rect, radius: Double) -> [VectorShape] { [shape(Shapes.roundedRect(box, radius: radius), ink)] }
        addSwitch("mouth", bone: head.id, tags: ["mouth", "face"], children: [
            ("mouth_closed", mouth(Rect(minX: -18, minY: mc.y - 2, maxX: 18, maxY: mc.y + 4), radius: 3)),
            ("mouth_small", mouth(Rect(minX: -16, minY: mc.y - 6, maxX: 16, maxY: mc.y + 8), radius: 5)),
            ("mouth_open", mouth(Rect(minX: -20, minY: mc.y - 10, maxX: 20, maxY: mc.y + 14), radius: 7)),
            ("mouth_wide", mouth(Rect(minX: -26, minY: mc.y - 12, maxX: 26, maxY: mc.y + 18), radius: 9)),
            ("mouth_smile", [shape(Shapes.arc(center: mc + Vec2(0, -2), rx: 18, ry: 12, startDeg: 15, endDeg: 165), ink, stroke: ink, width: 4)]),
            ("mouth_sad", [shape(Shapes.arc(center: mc + Vec2(0, 8), rx: 14, ry: 10, startDeg: 200, endDeg: 340), ink, stroke: ink, width: 4)])
        ])
        return Build(bones: rig.bones, layers: layers)
    }

    /// Appends a mannequin to an open project. Returns its bone and layer IDs.
    @discardableResult
    public static func insert(into project: inout Project, scale: Double = 1, position: Vec2 = .zero) -> (bones: [UUID], layers: [UUID]) {
        let made = build(scale: scale, position: position)
        let first = project.maxOrder + 10
        for var layer in made.layers {
            if layer.parentID == nil { layer.order += first }
            project.layers.append(layer)
        }
        project.bones.append(contentsOf: made.bones)
        return (made.bones.map(\.id), made.layers.map(\.id))
    }

    /// A blank document with one mannequin standing at the usual stage position.
    public static func project(name: String = "Mannequin", canvas: Vec2 = Vec2(1080, 1920)) -> Project {
        var p = SampleProject.blank(width: canvas.x, height: canvas.y)
        p.name = name
        p.transparentBackground = false
        p.backgroundHex = "#1C1C1E"
        insert(into: &p, position: Vec2(p.canvasWidth / 2, p.canvasHeight * 0.78))
        return p
    }

    /// The former first-launch demo: a mannequin that blinks, waves, tilts and jumps.
    /// The film-agent host compiles only a stub ActionApplier, so it omits this helper.
    #if !ANIMUSE_FILM_HOST
    public static func demo() -> Project {
        var p = project(name: "Demo · Mannequin", canvas: Vec2(1080, 1920))
        p.fps = 30
        p.duration = 5
        var plan = PlanSpec()
        plan.title = "Demo"
        var blink = ActionSpec(); blink.preset = "blink"; blink.target = "eyes"; blink.start = 0.4; blink.duration = 5; blink.repeatCount = 3
        var wave = ActionSpec(); wave.preset = "wave"; wave.target = "arm_l_fore"; wave.start = 0.3; wave.duration = 1.6; wave.repeatCount = 3; wave.side = "left"
        var tilt = ActionSpec(); tilt.preset = "tilt"; tilt.start = 2.3; tilt.duration = 1.2
        var jump = ActionSpec(); jump.preset = "jump"; jump.start = 3.5; jump.duration = 1.1
        plan.actions = [blink, wave, tilt, jump]
        _ = ActionApplier.apply(plan, to: &p, at: 0, extendDuration: false)
        p.camera.zoom.setKey(time: 0, value: 1.0, easing: .easeInOut)
        p.camera.zoom.setKey(time: p.duration, value: 1.08, easing: .easeInOut)
        return p
    }
    #endif
}
