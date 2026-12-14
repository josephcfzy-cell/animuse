import Foundation

/// Exercise the public storyboard → editor → pack → HTML route, not a parallel animation model.
func stageRegressionChecks() {
    do {
        let draft = try StageChecks.input()
        var robot = try ShortFilmDirector.project(from: draft)
        StageChecks.world(robot)
        StageChecks.lips(&robot)
        let reopened = try StageChecks.deliver(robot)
        StageChecks.performance(reopened, "robot", direction: 1)

        var mirrored = draft
        mirrored.character = "cat"
        mirrored.continuity = "linked"
        mirrored.shots[0].blocking = "right"
        mirrored.shots[1].blocking = "left"
        StageChecks.performance(try ShortFilmDirector.project(from: mirrored), "cat", direction: -1)
        try StageChecks.overrides(draft)
    } catch {
        check(false, "stage: \(error)")
    }
}

private enum StageChecks {
    // No new keys. An existing cinema storyboard gets the new blocking without migration.
    static let json = """
    {"title":"夜班","synopsis":"走过雨巷，跑上天台。","duration":10,"character":"robot","format":"cinema","shots":[
     {"title":"出发","duration":3,"look":"rain_night","motion":"walk","camera":"wide","subtitle":"","narration":"","framing":"establish","blocking":"left"},
     {"title":"赶路","duration":3,"look":"rain_night","motion":"run","camera":"wide","subtitle":"","narration":"","framing":"establish","blocking":"right"},
     {"title":"到达","duration":3,"look":"night_roof","motion":"wave","camera":"push","subtitle":"","narration":"","framing":"medium","blocking":"left"}
    ]}
    """

    static func input() throws -> ShortFilmDraft {
        let d = try ShortFilmPrompt.parse(json, requestedSeconds: 10)
        check(d.continuity == nil && d.shots.allSatisfy { $0.characterView == nil },
              "stage/import: old cinema storyboard without staging fields")
        var manual = d
        manual.continuity = "linked"
        for (i, view) in ["profile", "auto", "front"].enumerated() { manual.shots[i].characterView = view }
        let text = String(decoding: try JSONEncoder().encode(manual), as: UTF8.self)
        let decoded = try ShortFilmPrompt.parse(text, requestedSeconds: 10)
        let override = try ShortFilmPrompt.parse(text, requestedSeconds: 10, continuity: "independent")
        check(decoded == manual && override.continuity == "independent" && override.shots == manual.shots,
              "stage/import: staging round trip and explicit setting override")
        for invalid in ["\"linked\"", "\"profile\""] {
            let rejected = ["null", "1", "\"imaginary\""].allSatisfy { bad in
                (try? ShortFilmPrompt.parse(text.replacingOccurrences(of: invalid, with: bad), requestedSeconds: 10)) == nil
            }
            check(rejected, "stage/import: reject invalid enum, type and null for \(invalid)")
        }
        let prompt = ShortFilmPrompt.externalInstructions(brief: "走过雨巷", requestedSeconds: 10,
                                                          format: "cinema", continuity: "linked")
        check(prompt.contains("\"continuity\":\"linked\"") && prompt.contains("characterView") && prompt.contains("profile"),
              "stage/prompt: external model receives the same view and setting controls")
        return d
    }

    static func overrides(_ original: ShortFilmDraft) throws {
        var d = original
        d.shots[0].characterView = "front"
        d.shots[1].motion = "tilt"
        d.shots[1].characterView = "profile"
        d.shots[2].look = "forest"
        d.continuity = "independent"
        let p = try ShortFilmDirector.project(from: d)
        guard let root = p.bones.first(where: { $0.tags.contains("root") }) else {
            check(false, "stage/manual: missing root"); return
        }
        let xs = (0..<80).map { root.anim.x.value(at: Double($0) / 24) }
        let front = Pose(project: p, time: 1), tilt = Pose(project: p, time: 4)
        check((xs.max() ?? 0) - (xs.min() ?? 0) < 0.1 &&
              !p.layers.contains { $0.tags.contains("film-profile") && front.isVisible($0) } &&
              p.layers.contains { $0.tags.contains("profile-head") && tilt.isVisible($0) },
              "stage/manual: frontal step stays on its mark; a held reaction can use the side cel")
        let independent = p.layers.filter { $0.tags.contains("backdrop") }
        d.continuity = "linked"
        let locked = try ShortFilmDirector.project(from: d).layers.filter { $0.tags.contains("backdrop") }
        check(independent.count == 3 && independent.contains { $0.tags.contains("forest") } &&
              !independent.contains { $0.tags.contains("cinema-district") } &&
              locked.count == 3 && locked.allSatisfy { $0.tags.contains("rain_night") },
              "stage/manual: independent honors a new place; linked keeps the master setting")
        d = original
        d.format = nil
        d.character = "blob"
        for i in d.shots.indices {
            d.shots[i].blocking = nil
            d.shots[i].framing = nil
        }
        let legacy = try ShortFilmDirector.project(from: d)
        let walk = Pose(project: legacy, time: 1)
        check(legacy.canvasWidth == 1080 && legacy.canvasHeight == 1920 && legacy.fps == 30 &&
              legacy.layers.contains { $0.tags.contains("profile-head") && walk.isVisible($0) } &&
              !legacy.layers.contains { $0.tags.contains("cinema-district") },
              "stage/legacy: portrait blob walks in profile at 30 fps without a cinema backdrop")
    }

    static func world(_ p: Project) {
        let plates = p.layers.filter { $0.tags.contains("backdrop") }.sorted { $0.order < $1.order }
        guard plates.count == 3, let street = plates.first?.art, let roof = plates.last?.art else {
            check(false, "stage/world: missing district plates"); return
        }
        check(street == plates[1].art && plates.allSatisfy { $0.tags.contains("cinema-district") && $0.tags.contains("clock-tower") } &&
              plates[0].tags.contains("street-level") && plates[2].tags.contains("roof-level"),
              "stage/world: same master art through the street cut, roof remains in the district")
        // Compare *drawn geometry* rather than accepting a named but empty landmark.
        func dial(_ art: VectorArt) -> Rect? {
            guard let shape = art.shapes.first(where: { $0.fillHex == "#FFDD96" && $0.gradient?.radial == true }) else { return nil }
            return VectorArt.computeBounds([shape])
        }
        if let a = dial(street), let b = dial(roof) {
            check(approx(a.center.x, b.center.x) && approx(a.width, b.width) && a.width > 10 &&
                  b.center.y > a.center.y && a.center.x > p.canvasWidth / 2,
                  "stage/world: clock dial preserves size and horizontal anchor at the new elevation")
        } else { check(false, "stage/world: missing illuminated clock dial") }
        // An apparently planted shoe still slides if a camera-relative pavement is moving underneath.
        let ground = p.layers.filter { $0.tags.contains("wet-platform") }
        check(ground.count == plates.count && ground.allSatisfy { layer in
            let a = layer.anim
            return layer.art?.isEmpty == false && [a.x, a.y, a.rotation, a.scaleX, a.scaleY].allSatisfy {
                Set($0.keys.map(\.value)).count <= 1
            }
        }, "stage/world: the wet platform stays in world space while the camera tracks")
    }

    static func lips(_ p: inout Project) {
        let mouths = p.layers.filter { $0.kind == .switchLayer && $0.tags.contains("mouth") }
        guard mouths.count == 1, let sw = mouths.first, sw.childIDs.count >= 4 else {
            check(false, "stage/lips: one shared speech switch"); return
        }
        // Same mouth cue as voice-over, no credentials or synthesis required.
        let levels = [0, 1, 2, 3, 0]
        let visibleOrder = p.sortedLayers.filter(\.isRenderable).map(\.id)
        for sec in [1.0, 8.0] {
            let applied = MouthTrack.apply(levels: levels, fps: 12, to: &p, offset: sec)
            var visibleIDs = Set<UUID>()
            let ok = levels.enumerated().allSatisfy { i, level in
                let pose = Pose(project: p, time: sec + (Double(i) + 0.5) / 12)
                let slot = sw.childIDs[level]
                let drawn = p.layers.filter {
                    ($0.id == slot || $0.parentID == slot) && pose.isVisible($0) && $0.art?.isEmpty == false
                }
                guard let cel = drawn.first, drawn.count == 1, pose.activeChild[sw.id] == slot,
                      let head = p.layers.first(where: { ($0.name == "head" || $0.tags.contains("profile-head")) && pose.isVisible($0) }),
                      let faceIndex = visibleOrder.firstIndex(of: head.id),
                      let mouthIndex = visibleOrder.firstIndex(of: cel.id), mouthIndex > faceIndex else { return false }
                visibleIDs.insert(cel.id)
                return cel.tags.contains("profile-mouth") == (sec == 1)
            }
            check(applied && ok && visibleIDs.count == 4, "stage/lips: four visible \(sec == 1 ? "side" : "front") mouth poses on one switch")
        }
    }

    static func performance(_ p: Project, _ actor: String, direction: Double) {
        let face = direction > 0 ? "profile-right" : "profile-left"
        let label = "stage/\(actor)"
        let side = p.layers.filter { $0.tags.contains("film-profile") && $0.tags.contains(face) && $0.isRenderable }
        let heads = side.filter { $0.tags.contains("profile-head") }
        let torsos = side.filter { $0.tags.contains("profile-torso") }
        let eyes = side.filter { $0.tags.contains("profile-eye") }
        let shoes = side.filter { $0.tags.contains("profile-shoe") }
        guard let root = p.bones.first(where: { $0.tags.contains("root") }),
              let head = heads.first, let torso = torsos.first, !eyes.isEmpty, shoes.count == 2,
              let foot = p.bones.first(where: { $0.name == "foot_l" }),
              let arm = p.bones.first(where: { $0.name == "arm_l_fore" }),
              let neck = p.bones.first(where: { $0.tags.contains("head") }) else {
            check(false, "\(label): profile art, joints and shoes present"); return
        }
        let s = root.length / 70
        let floor = root.head.y + 166 * s
        // Take contact points from the drawn treads, not constants copied from the IK solver.
        let treads = shoes.map { shoe -> [Vec2] in
            let shapes = shoe.art?.shapes ?? []
            let points = shapes.flatMap { HTMExport.flatten($0.commands).flatMap { $0 } }
            guard let bottom = points.map(\.y).max() else { return [] }
            let edge = points.filter { approx($0.y, bottom) }.sorted { $0.x < $1.x }
            guard let a = edge.first, let b = edge.last, b.x - a.x > s * 16 else { return [] }
            return [a, b]
        }
        guard treads.allSatisfy({ $0.count == 2 }) else { check(false, "\(label): missing shoe tread"); return }
        check(heads.count == 1 && torsos.count == 1 && head.boundBoneIDs == [neck.id] &&
              side.allSatisfy { $0.art?.isEmpty == false && $0.boundBoneIDs.count == 1 && $0.bindingMode == .rigid } &&
              Set(shoes.flatMap(\.boundBoneIDs)).count == 2 &&
              side.contains { $0.tags.contains("profile-upperarm") && $0.order > torso.order } &&
              side.contains { $0.tags.contains("profile-upperarm") && $0.order < torso.order },
              "\(label): one reusable profile, separate feet and correct near/far depth around the torso")
        let faces = p.layers.filter { $0.name == "head" || $0.tags.contains("film-front") }
        if actor == "robot" {
            func materials(_ layers: [Layer]) -> Set<Gradient> {
                Set(layers.flatMap { $0.art?.shapes ?? [] }.compactMap(\.gradient))
            }
            let front = faces.filter { $0.name == "head" || $0.name == "body" }
            check(materials([head, torso]).intersection(materials(front)).count >= 3,
                  "\(label): the new angle reuses the front shell's material ramps")
        }
        let allSide = p.layers.filter { $0.tags.contains("film-profile") }
        let expected = Set([head.id, torso.id] + shoes.map(\.id))
        let plates = p.layers.filter { $0.tags.contains("backdrop") }
        var profile = true, frontal = true, inFrame = true, covered = true
        for shot in 0..<3 {
            var soles = Array(repeating: [[Vec2]](), count: shoes.count)
            var xs = [Double](), ys = [Double]()
            var ankles = [Double](), wrists = [Double]()
            for frame in (shot * 80)..<((shot + 1) * 80) {
                let pose = Pose(project: p, time: Double(frame) / 24)
                func project(_ point: Vec2) -> Vec2 { (point - pose.camera.center) * pose.camera.zoom + Vec2(960, 540) }
                let active = plates.filter(pose.isVisible)
                if active.count == 1, let plate = active.first, plate.tags.contains("shot-\(shot + 1)"),
                   let sky = plate.art?.shapes.first, let m = pose.layerTransform[plate.id] {
                    let r = VectorArt.computeBounds([sky])
                    let a = project(m.apply(Vec2(r.minX, r.minY))), b = project(m.apply(Vec2(r.maxX, r.maxY)))
                    covered = covered && a.x <= 0.5 && a.y <= 0.5 && b.x >= 1919.5 && b.y >= 1079.5
                } else { covered = false }
                if shot == 2 {
                    frontal = frontal && faces.contains { $0.name == "head" && pose.isVisible($0) } &&
                        !allSide.contains(where: pose.isVisible)
                    continue
                }
                let hip = pose.boneHead(root)
                xs.append(hip.x); ys.append(hip.y)
                ankles.append(pose.boneHead(foot).x - hip.x)
                wrists.append(pose.boneTail(arm).x - hip.x)
                let visible = allSide.filter(pose.isVisible)
                guard expected.isSubset(of: Set(visible.map(\.id))), visible.allSatisfy({ $0.tags.contains(face) }),
                      !faces.contains(where: pose.isVisible), let eye = eyes.first(where: pose.isVisible),
                      let a = pose.layerTransform[head.id], let b = pose.layerTransform[eye.id] else {
                    profile = false; continue
                }
                // A symmetric two-eye front drawing translated right would fail the relative-position test.
                let skull = pose.skinMatrix(forBone: neck.id)
                let center = (a * skull).apply(head.bounds.center)
                let gaze = (b * skull).apply(eye.bounds.center)
                if direction * (gaze.x - center.x) < 8 * s { profile = false }
                let screen = project(center)
                if !(0...1920).contains(screen.x) || !(0...1080).contains(screen.y) { inFrame = false }
                for (i, shoe) in shoes.enumerated() {
                    guard let id = shoe.boundBoneIDs.first, p.bone(id) != nil,
                          let layer = pose.layerTransform[shoe.id] else { profile = false; continue }
                    // Contact is in world coordinates; a moving camera cannot fake a planted foot.
                    let mat = layer * pose.skinMatrix(forBone: id)
                    let points = treads[i].map(mat.apply)
                    if points.map(project).contains(where: { !(0...1920).contains($0.x) || !(0...1080).contains($0.y) }) {
                        inFrame = false
                    }
                    soles[i].append(points)
                }
            }
            if shot == 2 { continue }
            let action = shot == 0 ? "walk" : "run"
            check(direction * ((xs.last ?? 0) - (xs.first ?? 0)) > 40 && (ys.max() ?? 0) - (ys.min() ?? 0) > 1,
                  "\(label)/\(action): hips advance along a stable screen axis and transfer weight")
            let wrist = wrists.reduce(0, +) / Double(wrists.count), ankle = ankles.reduce(0, +) / Double(ankles.count)
            let opposition = zip(wrists, ankles).reduce(0.0) { $0 + ($1.0 - wrist) * ($1.1 - ankle) }
            check(opposition < 0 && (wrists.max() ?? 0) - (wrists.min() ?? 0) > 10 * s,
                  "\(label)/\(action): wrist counter-swings against the same-side foot relative to the hips")
            gait(soles, hips: xs, floor: floor, scale: s, running: shot == 1, label: "\(label)/\(action)")
        }
        check(profile && frontal && inFrame, "\(label): same side head, leading eye, torso and boots until exact frontal cut at f160")
        check(covered, "\(label): a single sky fills the moving camera gate on every frame")
    }

    /// Track a sole point for its *whole* planted interval, not only frame-to-frame velocity.
    /// Heel strike and toe-off are distinct pivots; comparing ankle positions would flag a natural roll as slip.
    static func gait(_ feet: [[[Vec2]]], hips: [Double], floor: Double, scale: Double, running: Bool, label: String) {
        guard feet.count == 2, feet.allSatisfy({ $0.count == hips.count && $0.count == 80 }) else {
            check(false, "\(label): missing soles"); return
        }
        let gaps = feet.map { foot in foot.map { floor - max($0[0].y, $0[1].y) } }
        let airborne = (0..<80).filter { min(gaps[0][$0], gaps[1][$0]) > 0.5 }
        check(gaps.allSatisfy { ($0.max() ?? 0) > 4 * scale && ($0.min() ?? -1) > -0.5 } &&
              (running ? !airborne.isEmpty : airborne.isEmpty),
              "\(label): alternating lift, no floor penetration, flight only in the run")
        var maxSlide = 0.0
        let planted = feet.allSatisfy { foot in
            var travellingSupport = false
            for point in 0...1 {
                var start = 0
                for i in foot.indices {
                    let end = foot[i][point]
                    if abs(end.y - floor) > 0.05 { start = i + 1; continue }
                    if i - start + 1 >= (running ? 3 : 5) && abs(hips[i] - hips[start]) > 8 * scale {
                        travellingSupport = true
                    }
                    maxSlide = max(maxSlide, abs(end.x - foot[start][point].x))
                }
            }
            return travellingSupport
        }
        check(planted && maxSlide < 0.5, "\(label): both feet hold multi-frame support within 0.5 world pixels (max \(maxSlide))")
    }

    private struct Export: Decodable {
        struct Item: Decodable { let b: [Int]?; let o: [Double]?; let p: [Double]? }
        struct Skeleton: Decodable { let n: Int; let f: [Double] }
        let n, fps: Int
        let layers: [Item]
        let bones: Skeleton
    }

    static func deliver(_ p: Project) throws -> Project {
        let url = testScratch.appendingPathComponent("stage.animuse-pack")
        try ProjectPack.save(p, audioURL: nil, to: url)
        let (opened, _, _) = try ProjectPack.load(Data(contentsOf: url))
        check(opened == p, "stage/pack: backdrop, alternate cels, mouth and grounded tracks survive reopening")
        let html = HTMExport.encode(project: opened, audio: nil, options: .init(fps: opened.fps))
        guard let start = html.range(of: "<script type=\"application/json\" id=\"animuse-data\">"),
              let end = html.range(of: "</script>", range: start.upperBound..<html.endIndex) else {
            check(false, "stage/html: missing export"); return opened
        }
        let out = try JSONDecoder().decode(Export.self, from: Data(html[start.upperBound..<end.lowerBound].utf8))
        let layers = opened.sortedLayers.filter(\.isRenderable)
        guard out.n == 241, out.fps == 24, layers.count == out.layers.count,
              out.bones.f.count == out.n * out.bones.n * 6 else {
            check(false, "stage/html: corrupt layer count or timing"); return opened
        }
        var valid = true
        let side = layers.indices.filter { layers[$0].tags.contains("film-profile") }
        let shoes = side.filter { layers[$0].tags.contains("profile-shoe") }
        for frame in 0..<out.n {
            let pose = Pose(project: opened, time: Double(frame) / 24)
            for i in side {
                guard let opacity = out.layers[i].o, opacity.count == out.n else { valid = false; continue }
                if (opacity[frame] > 0.001) != pose.isVisible(layers[i]) { valid = false }
            }
            for i in shoes {
                guard let id = layers[i].boundBoneIDs.first, let slot = out.layers[i].b?.first,
                      (0..<out.bones.n).contains(slot), out.layers[i].p?.isEmpty == false else { valid = false; continue }
                let start = (frame * out.bones.n + slot) * 6
                let values = pose.skinMatrix(forBone: id).array
                if !values.indices.allSatisfy({ abs(out.bones.f[start + $0] - values[$0]) < 0.00000051 }) { valid = false }
            }
        }
        check(!side.isEmpty && shoes.count == 2 && valid, "stage/html: visible side cels and shoe skinning follow editor poses on all 241 samples")
        return opened
    }
}
