import Foundation

extension TimelineCycle {
    /// No implicit 0.2-second span, inferred count, partial patch or target.
    static func accepts(_ spec: ActionSpec) -> Bool {
        guard (1...20).contains(spec.repeatCount) else { return false }
        var allowed = ActionSpec()
        allowed.preset = "cycle"; allowed.repeatCount = spec.repeatCount; allowed.shape = spec.shape
        switch spec.shape {
        case "whole": break
        case "range":
            guard (0...3600).contains(spec.from), (0...3600).contains(spec.to), spec.from < spec.to else { return false }
            allowed.from = spec.from; allowed.to = spec.to
        case "":
            guard (0...600).contains(spec.start), (0...3600).contains(spec.duration), spec.duration > 0 else { return false }
            allowed.start = spec.start; allowed.duration = spec.duration
        default: return false
        }
        return allowed == spec
    }

    static func apply(_ spec: ActionSpec, in p: inout Project, at base: Double, extendDuration: Bool = true) throws -> Result {
        guard accepts(spec) else { throw Problem.arguments }
        let range: (Double, Double)
        switch spec.shape {
        case "whole": range = (0, p.duration)
        case "range": range = (spec.from, spec.to)
        default:
            let start = base + spec.start
            range = (start, start + spec.duration)
        }
        return try repeatTail(&p, from: range.0, to: range.1, times: spec.repeatCount, extendDuration: extendDuration)
    }
}

/// Colour words (zh/en) → hex, used by AI actions.
public enum ColorNames {
    static let table: [(String, String)] = [
        ("红", "#FF453A"), ("red", "#FF453A"), ("橙", "#FF9F0A"), ("orange", "#FF9F0A"), ("黄", "#FFD60A"), ("yellow", "#FFD60A"),
        ("绿", "#30D158"), ("green", "#30D158"), ("青", "#64D2FF"), ("cyan", "#64D2FF"), ("蓝", "#0A84FF"), ("blue", "#0A84FF"),
        ("紫", "#BF5AF2"), ("purple", "#BF5AF2"), ("粉", "#FF6B9A"), ("pink", "#FF6B9A"), ("黑", "#111111"), ("black", "#111111"),
        ("白", "#FFFFFF"), ("white", "#FFFFFF"), ("灰", "#8E8E93"), ("gray", "#8E8E93"), ("grey", "#8E8E93"), ("棕", "#8B5A2B"), ("brown", "#8B5A2B"),
        ("金", "#FFD700"), ("gold", "#FFD700"), ("银", "#C7C7CC"), ("silver", "#C7C7CC"), ("肤色", "#FFD5B3"), ("skin", "#FFD5B3"),
        ("夜", "#0B1D3A"), ("night", "#0B1D3A"), ("天", "#7FC8F8"), ("sky", "#7FC8F8"), ("薄荷", "#0F9B8E"), ("mint", "#0F9B8E"),
    ]
    public static func hex(_ text: String, default def: String) -> String {
        let t = text.trimmingCharacters(in: .whitespaces).lowercased()
        if t.isEmpty { return def }
        if let h = SVGParser.colorHexOptional(t) { return h }
        for (k, v) in table where t.contains(k) { return v }
        return def
    }
    public static func optional(_ text: String) -> String? {
        let t = text.trimmingCharacters(in: .whitespaces).lowercased()
        if t.isEmpty { return nil }
        return hex(t, default: "")
    }
}

public enum TextFactory {
    /// Rough metrics (no UIKit here): CJK ≈ 1 em, Latin ≈ 0.55 em.
    public static func estimateBounds(text: String, fontSize: Double, boxWidth: Double = 0) -> Rect {
        var lines = text.components(separatedBy: "\n")
        if boxWidth > fontSize {   // wrap by estimated character width
            var wrapped: [String] = []
            for line in lines {
                var cur = ""
                var w = 0.0
                for ch in line {
                    let cw = (ch.unicodeScalars.first.map { $0.value > 0x2E80 ? 1.0 : 0.56 } ?? 0.6) * fontSize * 1.02
                    if w + cw > boxWidth, !cur.isEmpty { wrapped.append(cur); cur = ""; w = 0 }
                    cur.append(ch); w += cw
                }
                wrapped.append(cur)
            }
            lines = wrapped
        }
        var maxW = 0.0
        for line in lines {
            var w = 0.0
            for ch in line { w += ch.unicodeScalars.first.map { $0.value > 0x2E80 ? 1.0 : 0.56 } ?? 0.6 }
            maxW = max(maxW, w)
        }
        let w = max(fontSize * 0.8, maxW * fontSize * 1.02 + fontSize * 0.3)
        let h = Double(lines.count) * fontSize * 1.25 + fontSize * 0.2
        return Rect(center: .zero, size: Vec2(w, h))
    }
}

/// Scene-level AI actions: content creation (characters, text, props, particles, SVG), look
/// (effects, gradients), rig intelligence (dynamics, smart bones, binding), and clip reuse.
extension ActionApplier {
    static let scenePresets = StudioActions.setupPresets + ["camera_move", "follow_through", "freeze_keys", "character", "text", "prop", "particles", "effect", "gradient", "background", "dynamics", "smartbone", "cycle", "svg", "bind", "remove", "weights", "constraint", "marker", "scatter", "autorig", "cloth", "template", "scene", "dressup", "autoweights", "modifier", "retime", "iktarget", "blend", "mask", "cutout", "expression"]

    /// The head layer of the character named by `target` (or the first character on stage).
    static func dressupHead(_ target: String, in project: Project) -> Layer? {
        if let b = TargetResolver.bone(target, in: project) {
            var root = b
            while let pid = root.parentID, let parent = project.bone(pid) { root = parent }
            let chain = Set([root.id] + project.descendants(ofBone: root.id))
            if let l = project.layers.first(where: { $0.tags.contains("head") && !Set($0.boundBoneIDs).intersection(chain).isEmpty }) { return l }
        }
        return project.layers.first { $0.tags.contains("head") && !$0.boundBoneIDs.isEmpty }
    }

    static func templateID(_ name: String) -> String? {
        let t = SceneTemplates.all()
        let n = name.lowercased()
        return t.first { $0.id == n || $0.name == name || $0.name.contains(name) || $0.id.contains(n) }?.id
    }

    /// Platform hook: the iOS app decodes the layer's PNG into an alpha mask (or a Vision person mask);
    /// tests install a synthetic provider. nil → the layer cannot be analysed.
    public static var maskProvider: ((Layer, Project) -> ImageMask?)?
    /// Returns *actors*, never the number of bones. Zero means a single
    /// subject; a failed multi-subject split must not fall back to one rig.
    public static var multiRigHandler: ((Layer, inout Project) throws -> Int)?
    static func installInstanceRig(_ read: @escaping (Layer, Project) -> MaskAnalyzer.Instances?) {
        multiRigHandler = { layer, project in
            guard let instances = read(layer,project) else { return 0 }
            guard !instances.masks.isEmpty else { throw MaskAnalyzer.Instances.Problem.instance }
            guard instances.masks.count > 1 else { return 0 }
            return try instances.split(layer,in:&project).count
        }
    }
    static func isScene(_ name: String) -> Bool { scenePresets.contains(name) }

    static func applyCycle(_ a: ActionSpec, project: inout Project, at base: Double,
                           extendDuration: Bool = true) -> (end: Double, status: String) {
        do {
            let result = try TimelineCycle.apply(a,in:&project,at:base,extendDuration:extendDuration)
            return (result.end, result.summary)
        } catch { return (base, "bad cycle: " + error.localizedDescription) }
    }

    static func applyScene(_ a: ActionSpec, project: inout Project, at t0: Double) -> (end: Double, status: String)? {
        if ["character","scene","template","dressup"].contains(a.preset) { return (t0, "bad action: stock templates disabled; draw original layers instead") }
        let cx = project.canvasWidth / 2, cy = project.canvasHeight / 2
        if StudioWork.presets.contains(a.preset) { return StudioWork.apply(a, at: t0, in: &project) }
        switch a.preset {

        case "rig_set", "rig_cut", "rig_duplicate":
            return (t0, StudioActions.rig(a, at: t0, in: &project))
        case "plane_depth", "multiplane":
            return (t0, StudioActions.plane(a, in: &project))
        case "rack_focus":
            return (t0 + a.duration, StudioActions.rackFocus(a, at: t0, in: &project))
        case "follow_path":
            return (t0 + a.duration, StudioActions.followPath(a, at: t0, in: &project))
        case "freeze_keys":
            return (t0, StudioActions.freeze(a, at: t0, in: &project))
        case "camera_move":
            return (t0 + a.duration, StudioActions.moveCamera(a, at: t0, in: &project))
        case "follow_through":
            return (t0 + a.duration, StudioActions.delayed(a, at: t0, in: &project))

        case "character":
            // hint carries "hair=long;hairColor=#…;outfit=school;hat=cap;glasses=round;pos=left"
            let tokens = ActionHint.parse(a.hint)
            let kind = (a.shape.isEmpty ? a.target : a.shape).lowercased()
            let preset: CharacterSpec.Preset
            switch kind.trimmingCharacters(in:.whitespacesAndNewlines) {
            case "robot","机器人","小机器人": preset = .robot
            case "cat","猫","小猫","猫咪": preset = .cat
            case "blob","团子","小团子": preset = .blob
            default: return (t0,"unknown character")
            }
            var look = Look()
            look.apply(tokens: tokens)
            var spec = CharacterSpec(preset: preset, name: a.text.isEmpty ? nil : a.text,
                                     bodyHex: ColorNames.optional(a.color), accentHex: ColorNames.optional(a.color2),
                                     scale: a.size > 0 ? a.size / 450 : 1,
                                     position: Vec2(a.x > 0 ? a.x : cx, a.y > 0 ? a.y : project.canvasHeight * 0.78),
                                     look: look.isDefault ? nil : look)
            if !a.color2.isEmpty, ColorNames.optional(a.color2) == nil { spec.accentHex = a.color2 }
            let pos = (tokens["pos"] ?? "").lowercased()
            if a.x <= 0 {
                if pos.contains("left") || pos.contains("左") { spec.position.x = project.canvasWidth * 0.28 }
                else if pos.contains("right") || pos.contains("右") { spec.position.x = project.canvasWidth * 0.72 }
                else if pos.contains("center") || pos.contains("中") { spec.position.x = cx }
                else {
                    // With no position given, a new character takes a free spot instead of standing inside an existing one.
                    let onStage = project.bones.filter { b in b.parentID == nil && !b.tags.contains("ik") && project.descendants(ofBone: b.id).count >= 3 }.count
                    if onStage > 0 {
                        let width = project.canvasWidth
                        let side = onStage % 2 == 1 ? -1.0 : 1.0
                        let x = cx + side * width * 0.24 * Double((onStage + 1) / 2)
                        spec.position.x = min(width * 0.82, max(width * 0.18, x))
                    }
                }
            }
            CharacterFactory.insert(spec, into: &project)
            return (t0, "added \(spec.name)")

        case "dressup":
            let tokens = ActionHint.parse(a.hint)
            guard let headLayer = dressupHead(a.target, in: project) else { return (t0, "no character on stage") }
            let n = CharacterFactory.dressUp(tokens: tokens, head: headLayer, into: &project)
            return (t0, n > 0 ? "dressup \(n) parts" : "nothing to change")

        case "scene":
            guard let theme = SceneComposer.theme(id: a.text) ?? SceneComposer.theme(matching: a.hint) else { return (t0, "unknown scene") }
            var options = SceneOptions()
            options.weather = a.shape.isEmpty ? nil : a.shape.lowercased()
            options.count = a.repeatCount
            let n = SceneComposer.build(theme, into: &project, options: options)
            return (t0, "scene \(theme.name) (\(n) layers)")

        case "text":
            let content = a.text.isEmpty ? "Hello" : a.text
            let fontSize = a.size > 0 ? a.size : 120
            let pos = Vec2(a.x > 0 ? a.x : cx, a.y > 0 ? a.y : project.canvasHeight * 0.22)
            let b = TextFactory.estimateBounds(text: content, fontSize: fontSize)
            let bounds = b.offsetBy(pos)
            let layer = Layer(name: a.text.isEmpty ? "text" : String(a.text.prefix(12)), kind: .text, order: project.maxOrder + 10,
                              pivot: pos, bounds: bounds, bindingMode: .rigid, tags: ["text"],
                              text: TextSpec(text: content, fontSize: fontSize, colorHex: ColorNames.hex(a.color, default: "#FFFFFF"),
                                             bold: true, alignment: "center", strokeHex: ColorNames.optional(a.color2)))
            project.layers.append(layer)
            if !a.hint.contains("static") {
                let req = MotionRequest(preset: "pop", targetLayer: layer.id, start: t0, duration: max(0.6, a.duration), repeatCount: 1, intensity: a.intensity, hint: a.hint)
                _ = MotionLibrary.apply(req, to: &project)
            }
            return (t0 + max(0.6, a.duration), "text")

        case "prop":
            let pos = Vec2(a.x > 0 ? a.x : cx + Double(project.layers.count % 5 - 2) * 160, a.y > 0 ? a.y : cy)
            let art = PropFactory.art(a.shape.isEmpty ? "star" : a.shape, colorHex: ColorNames.hex(a.color, default: "#FFD60A"))
            let layer = PropFactory.makeLayer(name: a.text.isEmpty ? (PropFactory.labels[PropFactory.normalized(a.shape)] ?? "prop") : a.text, art: art, position: pos,
                                              size: a.size > 0 ? a.size : 240, order: project.maxOrder + 10, tags: ["prop", PropFactory.normalized(a.shape)])
            project.layers.append(layer)
            if !a.hint.contains("static") {
                let end = t0 + max(0.8, a.duration)
                let req = MotionRequest(preset: "pop", targetLayer: layer.id, start: t0, duration: end - t0, repeatCount: 1, intensity: a.intensity, hint: a.hint)
                _ = MotionLibrary.apply(req, to: &project)
                let req2 = MotionRequest(preset: "float", targetLayer: layer.id, start: t0 + 0.4, duration: max(0.4, end - t0 - 0.4), repeatCount: 1, intensity: a.intensity, hint: "")
                _ = MotionLibrary.apply(req2, to: &project)
                return (end, "prop")
            }
            return (t0, "prop")

        case "particles":
            var ps = ParticleSettings.named(a.shape.isEmpty ? a.target : a.shape, canvas: Vec2(project.canvasWidth, project.canvasHeight))
            if a.repeatCount > 1 { ps.count = max(4, min(160, a.repeatCount)) }
            let sprite = PropFactory.particleSprite(kind: ps.kind, colorHex: ColorNames.optional(a.color))
            let spriteSize = a.size > 0 ? a.size : (ps.kind == "rain" ? 70 : ps.kind == "snow" ? 60 : ps.kind == "bubbles" ? 90 : 64)
            var layer = PropFactory.makeLayer(name: ps.kind, art: sprite, position: .zero, size: spriteSize, order: project.maxOrder + 10, tags: ["particles", ps.kind])
            layer.kind = .particle
            layer.particle = ps
            layer.pivot = .zero
            project.layers.append(layer)
            return (project.duration, "particles: \(ps.kind)")

        case "effect":
            let name = a.shape.isEmpty ? a.hint : a.shape
            let color = ColorNames.optional(a.color)
            var targets: [Layer] = []
            if !a.target.isEmpty, let l = TargetResolver.layer(a.target, in: project) { targets = [l] }
            else { targets = project.layers.filter { $0.isRenderable && $0.kind != .particle } }
            guard !targets.isEmpty else { return (t0, "no layers") }
            var n = 0
            for l in targets {
                guard let i = project.layerIndex(l.id) else { continue }
                var e = project.layers[i].effectSettings
                if let named = LayerEffects.named(name, color: color) {
                    e.shadow = named.shadow || e.shadow; e.glow = named.glow || e.glow; e.outline = named.outline || e.outline
                    e.blur = max(e.blur, named.blur)
                    if named.glow, let c = color { e.glowColorHex = c }
                    if named.shadow, let c = color { e.shadowColorHex = c }
                    if named.outline, let c = color { e.outlineColorHex = c }
                } else if let c = color {
                    e.glow = true; e.glowColorHex = c
                } else {
                    e.glow = true
                }
                project.layers[i].effects = e
                n += 1
            }
            return (t0, "effect on \(n)")

        case "gradient":
            project.backgroundGradient = Gradient(fromHex: ColorNames.hex(a.color, default: "#0B1D3A"), toHex: ColorNames.hex(a.color2, default: "#2B1055"), angleDeg: a.value != 0 ? a.value : 90)
            project.transparentBackground = false
            return (t0, "gradient")

        case "background":
            project.backgroundHex = ColorNames.hex(a.color, default: "#1C1C1E")
            project.backgroundGradient = nil
            project.transparentBackground = a.color.lowercased().contains("transparent") || a.color.contains("透明")
            return (t0, "background")

        case "dynamics":
            let t = (a.target + " " + a.hint).lowercased()
            var tags: [String] = []
            if t.contains("尾巴") || t.contains("tail") { tags.append("tail") }
            if t.contains("头发") || t.contains("hair") { tags.append("hair") }
            if t.contains("手") || t.contains("arm") { tags.append("forearm") }
            if t.contains("腿") || t.contains("leg") { tags.append("shin") }
            if tags.isEmpty { tags = ["tail", "hair", "forearm"] }
            let collideText = (a.hint + " " + a.target).lowercased()
            let collide = collideText.contains("碰撞") || collideText.contains("collide") || collideText.contains("互碰")
            let enabled = PhysicsBaker.enable(on: &project, tags: tags, stiffness: a.stiffness > 0 ? a.stiffness : 140, damping: a.value > 0 ? a.value : 11, wind: a.wind, floorY: a.floorY > 0 ? a.floorY : nil, collide: collide)
            guard enabled > 0 else { return (t0, "no bones for \(tags)") }
            let baked = PhysicsBaker.bake(project: &project, fps: project.fps)
            return (t0, "physics \(baked) bones")

        case "smartbone":
            return (t0, StudioActions.smartBone(a, in: &project))


        case "svg":
            let center = Vec2(a.x > 0 ? a.x : cx, a.y > 0 ? a.y : cy), size = a.size > 0 ? a.size : 400
            // An SVG that animates its parts with CSS keyframes comes in whole: layers, tracks, switches and a rig.
            if a.svg.contains("@keyframes") || SVGScene.hasTiming(a.svg) {
                var options = SVGScene.Options()
                options.center = center
                options.size = size
                options.start = t0
                options.rootName = a.text.isEmpty ? "svg scene" : a.text
                let s = SVGScene.load(a.svg, into: &project, options: options)
                guard s.layers > 0 else { return (t0, "svg parse failed") }
                var status = "svg scene: \(s.layers) layers, \(s.tracks) animated"
                if !s.rigBones.isEmpty { status += ", rig \(s.rigBones.count) bones" }
                if s.switches > 0 { status += ", \(s.switches) switches" }
                return (max(t0, s.duration), status)
            }
            let wantsLayers = a.hint.contains("layers") || a.hint.contains("rig") || (a.hint.contains("auto") && a.svg.contains("<g"))
            if wantsLayers {
                let parts = SVGParser.layers(from: a.svg, center: center, size: size, colorHex: ColorNames.hex(a.color, default: "#FF9F0A"), order: project.maxOrder + 10)
                guard !parts.isEmpty else { return (t0, "svg parse failed") }
                project.layers.append(contentsOf: parts)
                var rigCount = 0
                if a.hint.contains("rig") || project.bones.isEmpty {
                    rigCount = AutoRigger.insertRig(parts: parts.map { $0.id }, into: &project)
                } else if let bone = TargetResolver.bone(a.target, in: project) {
                    for i in project.layers.indices where parts.contains(where: { $0.id == project.layers[i].id }) { project.layers[i].boundBoneIDs = [bone.id] }
                }
                return (t0, "svg \(parts.count) parts" + (rigCount > 0 ? ", rig \(rigCount) bones" : ""))
            }
            guard let art = SVGParser.art(fromAny: a.svg, center: center, size: size, colorHex: ColorNames.hex(a.color, default: "#FF9F0A")) else { return (t0, "svg parse failed") }
            let name = a.text.isEmpty ? "svg" : a.text
            let layer = PropFactory.makeLayer(name: name, art: art, position: art.bounds.center, size: max(art.bounds.width, art.bounds.height), order: project.maxOrder + 10, tags: ["svg"])
            project.layers.append(layer)
            if let bone = TargetResolver.bone(a.target, in: project), let i = project.layerIndex(layer.id) {
                project.layers[i].boundBoneIDs = [bone.id]
            }
            if !a.hint.contains("static") {
                let req = MotionRequest(preset: "pop", targetLayer: layer.id, start: t0, duration: max(0.6, a.duration), repeatCount: 1, intensity: a.intensity, hint: a.hint)
                _ = MotionLibrary.apply(req, to: &project)
            }
            return (t0 + max(0.6, a.duration), "svg")

        case "bind":
            let layer = TargetResolver.layer(a.target, in: project) ?? project.sortedLayers.last { $0.isRenderable && $0.kind != .particle }
            guard let l = layer else { return (t0, "no layer") }
            let n = autoBind(project: &project, layerID: l.id)
            return (t0, n > 0 ? "bound \(n) bones" : "no bones")

        case "weights":
            let layer = TargetResolver.layer(a.target, in: project)
                ?? project.layers.first { $0.tags.contains("body") && !$0.boundBoneIDs.isEmpty }
                ?? project.sortedLayers.last { $0.isRenderable && !$0.boundBoneIDs.isEmpty && $0.kind != .particle && $0.parentID == nil }
            guard let l = layer, let i = project.layerIndex(l.id) else { return (t0, "no layer") }
            guard !l.hasPointRig else { return (t0, "bad point rig weights") }
            let bone = TargetResolver.bone(a.switchTo, in: project) ?? l.boundBoneIDs.first.flatMap { project.bone($0) }
            guard let b = bone, l.boundBoneIDs.contains(b.id) || !l.boundBoneIDs.isEmpty else { return (t0, "no bone") }
            if (l.pinOverlayCount != nil || l.hasPoseOffsets) && !l.skinBaseIDs.contains(b.id) {
                return (t0,"bad paint influence")
            }
            var bid = l.boundBoneIDs
            if !bid.contains(b.id), bid.count < 60 { bid.append(b.id) }
            let spec = l.meshSpec(), g = MeshBuilder.grid(bounds: spec.bounds, columns: spec.columns, rows: spec.rows)
            let f0 = min(a.from, a.to), f1 = max(a.from, a.to)
            var over = l.weightOverrides ?? [:]
            var n = 0
            for (vi, pt) in g.positions.enumerated() {
                let f = (pt.y - spec.bounds.minY) / max(1, spec.bounds.height)
                if f >= f0 - 1e-9, f <= f1 + 1e-9 { over[vi] = [b.id: 1]; n += 1 }
            }
            project.layers[i].boundBoneIDs = bid
            if bid.count > 1 && l.pinOverlayCount == nil { project.layers[i].bindingMode = .smooth }
            project.layers[i].weightOverrides = over
            return (t0, "painted \(n) vertices → \(b.name)")

        case "constraint":
            guard let b = TargetResolver.bone(a.target, in: project), let i = project.boneIndex(b.id) else { return (t0, "no bone") }
            project.bones[i].constraints = AngleConstraint(minDeg: min(a.from, a.to), maxDeg: max(a.from, a.to))
            return (t0, "limits \(String(format: "%.0f", a.from))…\(String(format: "%.0f", a.to))°")

        case "marker":
            project.addMarker(time: t0, name: a.text.isEmpty ? "marker" : a.text, colorHex: ColorNames.hex(a.color, default: "#FF9F0A"))
            return (t0, "marker @\(String(format: "%.2f", t0))")

        case "scatter":
            let sprite = PropFactory.normalized(a.shape)
            let count = a.repeatCount > 1 ? max(1, min(200, a.repeatCount)) : 14
            let centerP = Vec2(a.x > 0 ? a.x : cx, a.y > 0 ? a.y : cy)
            let radius = a.size > 0 ? a.size : 320
            let seedText = a.svg + a.shape + a.text + String(format: "%.0f,%.0f,%.0f", a.x, a.y, a.size)
            var rng = SeededRandom(seed: (seedText.unicodeScalars.reduce(0) { ($0 &* 31 &+ Int($1.value)) & 0xFFFFF }) + 7)
            var points: [Vec2] = []
            for _ in 0..<count {
                let ang = rng.next() * 2 * .pi, r = sqrt(rng.next()) * radius
                points.append(Vec2(centerP.x + cos(ang) * r, centerP.y + sin(ang) * r))
            }
            let art = PropFactory.art(sprite, colorHex: ColorNames.hex(a.color, default: "#FFFFFF"))
            var layer = PropFactory.makeLayer(name: "scatter_\(sprite)", art: art, position: .zero, size: a.value > 0 ? a.value : 90, order: project.maxOrder + 10, tags: ["particles", "scatter", sprite])
            layer.kind = .particle
            var ps = ParticleSettings()
            ps.kind = "scatter"; ps.scatterPoints = points; ps.count = points.count; ps.twinkle = false; ps.spin = 0; ps.areaW = project.canvasWidth; ps.areaH = project.canvasHeight
            ps.sizeMin = 0.7; ps.sizeMax = 1.3
            layer.particle = ps
            layer.pivot = .zero
            project.layers.append(layer)
            return (t0, "scatter \(count)× \(sprite)")

        case "autorig":
            let layer = a.target.isEmpty ? project.sortedLayers.last { $0.kind == .image } : StudioActions.layer(a.target, in: project)
            guard let l = layer, l.kind == .image || l.kind == .vector else { return (t0, "no image layer") }
            if let multi = multiRigHandler {
                var next = project
                do {
                    let roles = try multi(l, &next)
                    if roles > 0 {
                        let bones = next.bones.count - project.bones.count
                        project = next
                        return (t0, "拆分并绑定 \(roles) 个角色 · \(bones) 根骨骼，保留原图并隐藏")
                    }
                } catch { return (t0, "cannot split image rig") }
            }
            guard let provider = maskProvider, let mask = provider(l, project) else {
                return (t0, a.target.isEmpty ? "no image layer" : "cannot read mask")
            }
            guard let plan = MaskAnalyzer.analyze(mask.downsampled(maxSide: 128)) else { return (t0, "mask too small") }
            let n = MaskAnalyzer.rig(plan, layer: l, into: &project, rootName: project.bones.isEmpty ? "hips" : "auto_\(project.bones.count)")
            return (t0, "auto-rig \(n) bones, \(plan.limbs.count) limbs")

        case "cloth":
            let layer = TargetResolver.layer(a.target, in: project) ?? project.sortedLayers.last { $0.isRenderable && $0.kind == .vector && $0.parentID == nil }
            guard let l = layer else { return (t0, "no layer") }
            let parent = TargetResolver.bone(a.switchTo, in: project)?.id ?? project.bones.first { $0.tags.contains("spine") }?.id ?? project.bones.first?.id
            guard let pid = parent else { return (t0, "no bones – add a character first") }
            let cols = a.x > 0 ? Int(min(6, a.x)) : 3, rows = a.y > 0 ? Int(min(6, a.y)) : 3
            let tear = (a.hint.contains("撕裂") || a.hint.contains("tear")) ? (a.from > 0 ? a.from : 8) : 0
            let r = ClothRigger.makeGrid(layer: l, parent: pid, into: &project, columns: cols, rows: rows,
                                         stiffness: a.stiffness > 0 ? a.stiffness : 90, damping: a.value > 0 ? a.value : 7, wind: a.wind > 0 ? a.wind : 1.5, tearDistance: tear)
            if a.hint.contains("bake") || a.hint.contains("烘焙") || a.returnToRest { _ = PhysicsBaker.bake(project: &project, fps: project.fps) }
            return (t0, "cloth \(r.columns)×\(r.rows) → \(project.bone(pid)?.name ?? "bone")")

        case "template":
            let id = templateID(a.shape.isEmpty ? (a.text.isEmpty ? a.target : a.text) : a.shape)
            guard let tid = id, SceneTemplates.instantiate(tid, into: &project) else { return (t0, "no template \(a.shape.isEmpty ? a.text : a.shape)") }
            return (project.duration, "template \(tid)")

        case "autoweights":
            let layer = a.target.isEmpty ? (project.layers.first { $0.tags.contains("body") } ?? project.sortedLayers.last { $0.isRenderable && !$0.boundBoneIDs.isEmpty }) : StudioActions.layer(a.target, in: project)
            guard let l = layer, !l.hasPointRig, !l.skinBaseIDs.isEmpty else { return (t0, "no bound layer") }
            let passes = a.value > 0 ? max(1, Int(min(20, a.value))) : 2
            WeightTools.smooth(project: &project, layerID: l.id, passes: passes)
            WeightTools.normalize(project: &project, layerID: l.id)
            if a.hint.contains("mirror") || a.hint.contains("镜像") { _ = WeightTools.mirror(project: &project, layerID: l.id) }
            return (t0, "weights smoothed ×\(passes) → \(l.name)")

        case "modifier":
            guard let b = StudioActions.bone(a.target, in: project), let i = project.boneIndex(b.id) else { return (t0, "no unique bone") }
            let kind = (a.shape.isEmpty ? a.hint : a.shape).lowercased()
            let mod: TrackModifier?
            switch kind {
            case "oscillate", "往复": mod = .oscillate
            case "bounce", "弹跳":
                guard (0...1).contains(a.value) else { return (t0, "bad decay") }
                mod = .bounce(decay: a.value > 0 ? a.value : 0.5)
            case "noise", "随机": mod = .noise(amplitude: a.intensity * 3, seed: 7)
            case "smooth", "平滑": mod = .smooth
            case "clear", "清除": mod = nil
            default: return (t0, "unknown modifier")
            }
            let prop = a.switchTo.isEmpty ? "rotation" : a.switchTo.lowercased()
            switch prop {
            case "scale":
                project.bones[i].anim.scaleX.modifier = mod
                project.bones[i].anim.scaleY.modifier = mod
            case "x": project.bones[i].anim.x.modifier = mod
            case "y": project.bones[i].anim.y.modifier = mod
            case "rotation": project.bones[i].anim.rotation.modifier = mod
            default: return (t0, "unknown channel")
            }
            return (t0, "\(mod?.name ?? "clear") on \(b.name).\(prop)")

        case "retime":
            // Retime the block, then translate its tail without changing the order of keys.
            let f0 = a.from, f1 = a.to
            let factor = a.value == 0 ? a.intensity : a.value
            guard f0 >= 0, f1.isFinite, f1 > f0, f1 <= project.duration,
                  factor > 0.05, factor < 20, factor != 1 else { return (t0, "bad retime range") }
            let shift = (f1 - f0) / factor - (f1 - f0)
            guard project.duration + shift <= 600,
                  !project.rigSetList.contains(where: { ($0.switches.last?.time ?? 0) + shift >= 999_999 })
            else { return (t0, "bad retime length") }
            var latest = max(project.duration, project.duration + shift)
            func mapped(_ time: Double) -> Double {
                if time < f0 { return time }
                return time > f1 ? time + shift : f0 + (time - f0) / factor
            }
            // Preflight *all* sheet splits before modifying any channel.
            var depthSplits = [Int:Track]()
            for i in project.layers.indices {
                guard let z = project.layers[i].planeTravel else { continue }
                guard let split = PlaneTravelEdit.splitForRetime(z,from:f0,to:f1,map:mapped)
                else { return (t0, "bad retime collision") }
                depthSplits[i] = split
            }
            guard StudioWork.retimeExtra(&project, map: mapped) else { return (t0, "bad retime collision") }
            func retimeTrack(_ track: inout Track) {
                for j in track.keys.indices {
                    let t = track.keys[j].time
                    guard t >= f0 else { continue }
                    let nt = mapped(t)
                    track.keys[j].time = nt
                    latest = max(latest, nt)
                }
            }
            func retimeDense(_ track: inout Track) {
                retimeTrack(&track)
                var keys = [Keyframe]()
                for key in track.keys {
                    if let last = keys.last, key.time - last.time <= 1e-8 { keys.removeLast() }
                    keys.append(key)
                }
                track.keys = keys
            }
            for i in project.bones.indices {
                retimeTrack(&project.bones[i].anim.rotation)
                retimeTrack(&project.bones[i].anim.x)
                retimeTrack(&project.bones[i].anim.y)
                retimeTrack(&project.bones[i].anim.scaleX)
                retimeTrack(&project.bones[i].anim.scaleY)
                if var chain = project.bones[i].ikChain {
                    retimeDense(&chain.influence)
                    var cuts = [IKChain.Cut]()
                    for var cut in chain.cuts {
                        cut.time = mapped(cut.time)
                        if let last = cuts.last, cut.time <= last.time + 1e-8 { cuts.removeLast() }
                        cuts.append(cut)
                    }
                    chain.cuts = cuts
                    project.bones[i].ikChain = chain
                }
            }
            for i in project.layers.indices {
                retimeTrack(&project.layers[i].anim.x)
                retimeTrack(&project.layers[i].anim.y)
                retimeTrack(&project.layers[i].anim.rotation)
                retimeTrack(&project.layers[i].anim.scaleX)
                retimeTrack(&project.layers[i].anim.scaleY)
                retimeTrack(&project.layers[i].anim.opacity)
                if var z = depthSplits[i] {
                    retimeTrack(&z)
                    project.layers[i].planeTravel = z
                }
                if !CelExposure.isTrack(project.layers[i]) { retimeTrack(&project.layers[i].anim.switchIndex) }
            }
            retimeTrack(&project.camera.zoom)
            retimeTrack(&project.camera.x)
            retimeTrack(&project.camera.y)
            if var lens = project.camera.multiplane {
                retimeTrack(&lens.focus)
                if var stops = lens.photoDefocus?.irisStops {
                    retimeDense(&stops)
                    lens.photoDefocus?.irisStops = stops.isEmpty ? nil : stops
                }
                lens.camera3D?.editTracks { retimeDense(&$0) }
                project.camera.multiplane = lens
            }
            if var sets = project.rigSets {
                for i in sets.indices {
                    var cuts = [RigCut]()
                    for var cut in sets[i].switches {
                        if cut.time >= f0 {
                            let fps = max(1,project.frameRate)
                            let visible = cut.time <= project.duration
                            cut.time = max(f0, (mapped(cut.time) * fps).rounded() / fps)
                            if visible { latest = max(latest, cut.time) }
                        }
                        // A speed-up can collapse two angles onto the same playback frame.
                        // Keep the last authored switch, never two contradictory keys.
                        if let last = cuts.last, cut.time <= last.time { cuts.removeLast() }
                        cuts.append(cut)
                    }
                    sets[i].switches = cuts
                }
                project.rigSets = sets
            }
            if var markers = project.markers {
                for i in markers.indices { markers[i].time = mapped(markers[i].time) }
                project.markers = markers
            }
            project.duration = latest
            return (t0, "retime \(String(format: "%.1f", f0))–\(String(format: "%.1f", f1)) ×\(String(format: "%.2f", factor))")

        case "iktarget":
            guard let b = StudioActions.bone(a.target, in: project), let i = project.boneIndex(b.id), b.parentID != nil, b.parentCuts == nil, project.bone(b.parentID)?.parentCuts == nil else { return (t0, "no bone") }
            guard !project.chainOwnsRotation(b.id), b.parentID.map({ !project.chainOwnsRotation($0) }) == true
            else { return (t0,"bad chain overlap") }
            if project.bones[i].ikTargetID != nil { return (t0, "already has IK target") }
            let tip = Pose(project: project, time: t0).boneTail(b)
            var target = Bone(name: b.name + "_ik", parentID: nil, head: tip, length: 18, restAngle: -90, colorHex: "#FF2D55", tags: ["ik", "target"])
            target.isIKTarget = true
            project.bones.append(target)
            project.bones[i].ikTargetID = target.id
            return (t0, "IK handle for \(b.name)")

        case "blend", "mask":
            return (t0, StudioActions.composite(a, in: &project))

        case "clip":
            if a.value >= 1 {
                guard a.value.isFinite, a.value.rounded() == a.value else { return (t0, "bad clip rate: use frame_rate") }
                // Legacy clip syntax retains its numeric cap, but may not
                // bypass the same EDL and exposure-sheet protections at 61–120 Hz.
                let nominal = Int(min(Double(FrameClock.editingRates.upperBound), a.value))
                do { try project.setFrameRate(numerator:nominal,denominator:1) }
                catch { return (t0, "bad clip rate: " + error.localizedDescription) }
            }
            if a.to > 0 { project.duration = max(0.5, min(120, a.to)) }
            let clipHint = a.hint.lowercased()
            if clipHint.contains("loop") || clipHint.contains("循环") { project.loop = true }
            if clipHint.contains("once") || clipHint.contains("一次") || clipHint.contains("不循环") { project.loop = false }
            return (t0, "clip \(String(format: "%.1f", project.duration))s @\(project.frameClock.label)fps\(project.loop ? " loop" : "")")

        case "transform":
            let h = a.hint.lowercased()
            let flip = h.contains("flip") || h.contains("翻转") || h.contains("镜像")
            let center = h.contains("center") || h.contains("居中") || h.contains("中间")
            let factor = (a.scaleX.isFinite && a.scaleX > 0.01 && a.scaleX < 100) ? a.scaleX : 1
            let done = transformTarget(a.target, delta: Vec2(a.moveX, a.moveY), factor: factor, rotate: a.rotate, flip: flip, center: center, project: &project)
            return (t0, done ? "transform \(a.target.isEmpty ? "character" : a.target)" : "nothing to transform")

        case "recolor":
            let n = recolorTarget(a.target, color: a.color, color2: a.color2, project: &project)
            return (t0, n > 0 ? "recoloured \(n) shapes" : "no vector shapes to recolour")

        case "remove":
            if let b = TargetResolver.bone(a.target, in: project) { project.removeBone(b.id); return (t0, "removed bone") }
            if let l = TargetResolver.layer(a.target, in: project) {
                do {
                    try project.removeLayerCheckingMattes(l.id)
                    return (t0, "removed layer")
                } catch { return (t0, "bad matte removal: " + error.localizedDescription) }
            }
            return (t0, "target not found")

        default:
            return nil
        }
    }

    /// Binds a layer to the bones whose rest segments lie closest to the layer's bounds.
    @discardableResult
    public static func autoBind(project: inout Project, layerID: UUID, maxBones: Int = 3) -> Int {
        guard let layer = project.layer(layerID), layer.isRenderable, !layer.hasPointRig, layer.hasPoseOffsets == false,
              layer.jointPatch == nil, !layer.tags.contains("local-rig:weighted") else { return 0 }
        let pose = Pose(project: project, time: 0)
        let center = layer.bounds.center
        let diag = max(layer.bounds.width, layer.bounds.height)
        let reach = max(420, diag * 1.6)
        var scored: [(UUID, Double)] = []
        for b in project.bones {
            let a = pose.restHead(b), t = pose.restTail(b)
            let d = center.distanceToSegment(a, t)
            // Only bones near the art are eligible; bones that cross the bounds are preferred.
            guard d < reach else { continue }
            let inside = layer.bounds.contains(a) || layer.bounds.contains(t) || d < diag * 0.25
            scored.append((b.id, d - (inside ? diag : 0)))
        }
        scored.sort { $0.1 < $1.1 }
        let chosen = scored.prefix(maxBones).map { $0.0 }
        guard !chosen.isEmpty, let i = project.layerIndex(layerID) else { return 0 }
        project.layers[i].boundBoneIDs = Array(chosen)
        project.layers[i].bindingMode = chosen.count > 1 ? .smooth : .rigid
        return chosen.count
    }
}

// MARK: - Chat-level helpers (move / resize / recolour whole characters or single layers)

extension ActionApplier {
    /// Shifts every key of a track (or seeds one at t = 0) so existing animation is preserved.
    static func shiftTrack(_ track: inout Track, by delta: Double, multiply factor: Double = 1) {
        if delta == 0 && factor == 1 { return }
        if track.keys.isEmpty {
            track.setKey(time: 0, value: track.defaultValue * factor + delta, easing: .linear)
            return
        }
        for i in track.keys.indices { track.keys[i].value = track.keys[i].value * factor + delta }
    }

    static func resetTrack(_ track: inout Track) {
        track.keys.removeAll()
    }

    static func transformTarget(_ name: String, delta: Vec2, factor: Double, rotate: Double, flip: Bool, center: Bool, project: inout Project) -> Bool {
        let trimmed = name.trimmingCharacters(in: .whitespaces)
        if let layer = TargetResolver.layer(trimmed, in: project), let i = project.layerIndex(layer.id) {
            applyLayerTransform(&project.layers[i].anim, delta: delta, factor: factor, rotate: rotate, center: center)
            if flip { Mirror.flipLayer(layer.id, in: &project) }
            return true
        }
        // A character is a root bone chain: moving / scaling the root carries every bound layer with it.
        var roots: [Bone] = []
        if !trimmed.isEmpty, ["角色", "它", "他", "她", "主角", "人物", "全体", "character", "it", "everyone"].contains(trimmed.lowercased()) == false,
           let named = TargetResolver.bone(trimmed, in: project) {
            var cur = named
            while let pid = cur.parentID, let parent = project.bone(pid) { cur = parent }
            roots = [cur]
        } else if !trimmed.isEmpty, ["角色", "它", "他", "她", "主角", "人物", "全体", "character", "it", "everyone"].contains(trimmed.lowercased()) == false {
            // A name that is neither a layer nor a bone: nothing to transform.
            return false
        } else {
            roots = project.bones.filter { b in
                b.parentID == nil && !b.isIKTarget && b.tags.contains("ik") == false && project.descendants(ofBone: b.id).count >= 3
            }
        }
        guard !roots.isEmpty else { return false }
        for b in roots {
            guard let i = project.boneIndex(b.id) else { continue }
            applyBoneTransform(&project.bones[i].anim, delta: delta, factor: factor, rotate: rotate, center: center)
        }
        return true
    }

    static func applyBoneTransform(_ a: inout BoneAnimation, delta: Vec2, factor: Double, rotate: Double, center: Bool) {
        if center { resetTrack(&a.x); resetTrack(&a.y) } else {
            shiftTrack(&a.x, by: delta.x)
            shiftTrack(&a.y, by: delta.y)
        }
        shiftTrack(&a.scaleX, by: 0, multiply: factor)
        shiftTrack(&a.scaleY, by: 0, multiply: factor)
        shiftTrack(&a.rotation, by: rotate)
    }

    static func applyLayerTransform(_ a: inout LayerAnimation, delta: Vec2, factor: Double, rotate: Double, center: Bool) {
        if center { resetTrack(&a.x); resetTrack(&a.y) } else {
            shiftTrack(&a.x, by: delta.x)
            shiftTrack(&a.y, by: delta.y)
        }
        shiftTrack(&a.scaleX, by: 0, multiply: factor)
        shiftTrack(&a.scaleY, by: 0, multiply: factor)
        shiftTrack(&a.rotation, by: rotate)
    }

    /// Recolours the main (and second) fill colours of a character or one vector layer.
    static func recolorTarget(_ name: String, color: String, color2: String, project: inout Project) -> Int {
        guard !color.isEmpty else { return 0 }
        let trimmed = name.trimmingCharacters(in: .whitespaces)
        var targets: [Layer] = []
        if !trimmed.isEmpty, let layer = TargetResolver.layer(trimmed, in: project) {
            // Parts built from several layers (hair has a back and a front) share tags: recolour them together.
            let tags = Set(layer.tags)
            let group = project.layers.filter { $0.kind == .vector && Set($0.tags) == tags }
            targets = group.isEmpty ? [layer] : group
        } else if !trimmed.isEmpty, ["角色", "它", "他", "她", "主角", "人物", "character", "everyone"].contains(trimmed.lowercased()) == false,
                  let named = TargetResolver.bone(trimmed, in: project) {
            var cur = named
            while let pid = cur.parentID, let parent = project.bone(pid) { cur = parent }
            let ids = Set([cur.id] + project.descendants(ofBone: cur.id))
            targets = project.layers.filter { !Set($0.boundBoneIDs).intersection(ids).isEmpty }
        } else {
            let rootIDs = Set(project.bones.filter { $0.parentID == nil && $0.tags.contains("ik") == false && project.descendants(ofBone: $0.id).count >= 3 }.map { $0.id })
            let charBones = Set(project.bones.filter { b in
                var cur: Bone? = b
                while let c = cur, c.parentID != nil { cur = c.parentID.flatMap { project.bone($0) } }
                return cur.map { rootIDs.contains($0.id) } ?? false
            }.map { $0.id })
            targets = project.layers.filter { l in l.kind == .vector && (l.boundBoneIDs.isEmpty || !Set(l.boundBoneIDs).intersection(charBones).isEmpty) }
        }
        guard !targets.isEmpty else { return 0 }
        // The "main" colour is the most used non-outline fill among the targets.
        var counter: [String: Int] = [:]
        for l in targets { for sh in (l.art?.shapes ?? []) where Self.isBodyColour(sh.fillHex) { counter[Self.colourKey(sh.fillHex), default: 0] += 1 } }
        let ranked = counter.sorted { $0.value == $1.value ? $0.key < $1.key : $0.value > $1.value }.map { $0.key }
        guard let main = ranked.first else { return 0 }
        let second = ranked.count > 1 ? ranked[1] : nil
        var changed = 0
        for l in targets {
            guard var art = l.art, let i = project.layerIndex(l.id) else { continue }
            for j in art.shapes.indices where Self.isBodyColour(art.shapes[j].fillHex) {
                let key = Self.colourKey(art.shapes[j].fillHex)
                if key == main { art.shapes[j].fillHex = color; changed += 1 }
                else if let s2 = second, key == s2, !color2.isEmpty { art.shapes[j].fillHex = color2; changed += 1 }
            }
            project.layers[i].art = art
        }
        return changed
    }

    static func colourKey(_ hex: String) -> String { String(hex.uppercased().prefix(7)) }

    /// Outline-ish fills (near black / white / transparent) stay untouched when recolouring.
    static func isBodyColour(_ hex: String) -> Bool {
        guard hex.hasPrefix("#"), hex.count >= 7, let v = UInt64(hex.dropFirst().prefix(6), radix: 16) else { return false }
        let r = Double((v >> 16) & 0xFF) / 255, g = Double((v >> 8) & 0xFF) / 255, b = Double(v & 0xFF) / 255
        let lum = 0.299 * r + 0.587 * g + 0.114 * b
        return lum > 0.16 && lum < 0.93
    }
}
