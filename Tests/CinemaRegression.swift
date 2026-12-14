import Foundation

/// End-to-end public handoff: external storyboard → ordinary editable project → pack → HTML.
func cinemaRegressionChecks() {
    do {
        let draft = try CinemaChecks.storyboard()
        let project = try ShortFilmDirector.project(from: draft)
        CinemaChecks.frames(project)
        try CinemaChecks.delivery(project)
        try CinemaChecks.offline()
        CinemaChecks.gait()
        try CinemaChecks.antenna(draft)
    } catch {
        check(false, "cinema: \(error)")
    }
}

private enum CinemaChecks {
    // Equal weights at 10s give *non-integer* 80/24s and 160/24s cuts. Sampling by multiplying
    // frame × (1 / 24) lands one ULP before both discrete keys, a visible one-frame flash.
    static let json = """
    {"title":"归途","synopsis":"雨停后，屋顶上亮起了一盏灯。","duration":10,"character":"robot","format":"cinema","shots":[
      {"title":"寻路","duration":3,"look":"rain_night","motion":"wave","camera":"push","framing":"establish","blocking":"left","subtitle":"雨 & 风","narration":""},
      {"title":"停步","duration":3,"look":"night_roof","motion":"think","camera":"push","framing":"medium","blocking":"center","subtitle":"那是什么？","narration":""},
      {"title":"灯火","duration":3,"look":"night_roof","motion":"nod","camera":"push","framing":"detail","blocking":"right","subtitle":"是家。","narration":""}
    ]}
    """

    static func storyboard() throws -> ShortFilmDraft {
        let d = try ShortFilmPrompt.parse(json, requestedSeconds: 10)
        check(d.format == "cinema" && d.shots.map(\.framing) == ["establish", "medium", "detail"] &&
              d.shots.map(\.blocking) == ["left", "center", "right"],
              "cinema/import: selected format, framing and blocking survive JSON")
        let encoded = String(decoding: try JSONEncoder().encode(d), as: UTF8.self)
        let parsed = try ShortFilmPrompt.parse(encoded, requestedSeconds: 10)
        check(parsed == d && d.shots.allSatisfy { approx($0.duration * 24, 80) },
              "cinema/import: fractional shots keep exact cuts through JSON and re-normalization")
        let invalid = [("cinema", "unknown_format"), ("establish", "unknown_lens"),
                       ("center", "unknown_mark"), ("\"blocking\":", "\"path\":\"a\",\"blocking\":")]
        for (field, bad) in invalid {
            let input = json.replacingOccurrences(of: field, with: bad)
            check((try? ShortFilmPrompt.parse(input, requestedSeconds: 10)) == nil,
                  "cinema/import: reject unsupported \(bad)")
        }
        var legacy = d
        legacy.format = nil
        for i in legacy.shots.indices {
            legacy.shots[i].framing = nil
            legacy.shots[i].blocking = nil
        }
        let oldText = String(decoding: try JSONEncoder().encode(legacy), as: UTF8.self)
        let old = try ShortFilmPrompt.parse(oldText, requestedSeconds: 10)
        let portrait = try ShortFilmDirector.project(from: old)
        check(portrait.canvasWidth == 1080 && portrait.canvasHeight == 1920 && portrait.fps == 30 &&
              !portrait.layers.contains { $0.tags.contains("cinema-light") || $0.tags.contains("cinema-near") },
              "cinema/legacy: no new fields still yields original portrait, no extra look layers")
        let selected = try ShortFilmPrompt.parse(oldText, requestedSeconds: 10, format: "cinema")
        let override = try ShortFilmPrompt.parse(json, requestedSeconds: 10, format: "portrait")
        check(selected.format == "cinema" && override.format == "portrait" &&
              selected.shots.allSatisfy { approx($0.duration * 24, 80) } &&
              override.shots.allSatisfy { approx($0.duration * 30, 100) },
              "cinema/import: user format overrides the model and retimes legacy shots")
        var dense = d
        dense.shots += d.shots
        dense.shots[0].duration = 0.001
        dense.shots[2].duration = 30
        let normalized = try ShortFilmDirector.normalize(dense, requestedSeconds: 10)
        let twice = try ShortFilmDirector.normalize(normalized, requestedSeconds: 10)
        check(normalized == twice && normalized.shots.count == 6 &&
              normalized.shots.allSatisfy { $0.duration >= 1.5 && approx($0.duration * 24, ($0.duration * 24).rounded()) } &&
              approx(normalized.shots.map(\.duration).reduce(0, +), 10),
              "cinema/timing: six uneven shots fill 240 frames with no sub-frame drift")
        return d
    }

    static let tracks = ["backdrop", "cinema-light", "cinema-near"]

    static func frames(_ project: Project) {
        check(project.canvasWidth == 1920 && project.canvasHeight == 1080 && project.fps == 24 &&
              project.duration == 10 && !project.loop && !project.transparentBackground,
              "cinema/project: 1920×1080, 24 fps, 240 frames, opaque and non-looping")
        check(project.sortedMarkers.map(\.time) == [0, 80.0 / 24, 160.0 / 24],
              "cinema/project: frame-accurate edit markers")
        let rig = project.bones.filter { $0.tags.contains("head") }
        guard rig.count == 1, let head = rig.first else { check(false, "cinema/rig: one shared head"); return }
        let scenes = project.layers.filter { layer in tracks.contains { layer.tags.contains($0) } }
        let captions = project.layers.filter { $0.tags.contains("subtitle") }
        check(scenes.count == tracks.count * 3 && scenes.allSatisfy { layer in
            layer.isRenderable && layer.anim.opacity.isDiscrete && layer.art?.isEmpty == false &&
            layer.order < (captions.map(\.order).min() ?? 0) && layer.bounds.width.isFinite && layer.bounds.height.isFinite
        }, "cinema/look: editable shot-local vector plates below the text")
        let boneIDs = Set(project.bones.map(\.id))
        let details = project.layers.filter { $0.tags.contains("cinema-detail") }
        check(!details.isEmpty && details.allSatisfy {
            $0.boundBoneIDs.count == 1 && $0.boundBoneIDs.allSatisfy(boneIDs.contains) && $0.bindingMode == .rigid
        }, "cinema/rig: mechanical detail is attached to the actor, not static scenery")
        let newShapes = (scenes + details).flatMap { $0.art?.shapes ?? [] }
        check(!newShapes.isEmpty && newShapes.allSatisfy { shape in
            guard shape.opacity.isFinite, (0...1).contains(shape.opacity) else { return false }
            guard let gradient = shape.gradient else { return true }
            // CoreGraphics ignores gradient fills under fully transparent fallback colors.
            let stops = gradient.stops ?? []
            return HexColor.parse(shape.fillHex).a > 0.001 &&
                stops.allSatisfy { (0...1).contains($0.offset) } &&
                zip(stops, stops.dropFirst()).allSatisfy { $0.offset <= $1.offset }
        }, "cinema/look: valid gradient stops and Metal-compatible fallback fills")
        let center = Vec2(960, 540)
        var positions = [Double](), magnifications = [Double]()
        var validCuts = true, validScreen = true, validCaptions = true, covered = true
        let plates = project.layers.filter { $0.tags.contains("backdrop") }
        for frame in 0..<240 {
            let tag = "shot-\(frame / 80 + 1)"
            let pose = Pose(project: project, time: Double(frame) / 24)
            let active = scenes.filter { pose.isVisible($0) }
            if active.count != tracks.count || !active.allSatisfy({ $0.tags.contains(tag) }) ||
                !tracks.allSatisfy({ key in active.contains { $0.tags.contains(key) } }) { validCuts = false }
            let camera = pose.camera
            func screen(_ p: Vec2) -> Vec2 { (p - camera.center) * camera.zoom + center }
            let face = screen(pose.boneTail(head))
            if !(0...1920).contains(face.x) || !(0...1080).contains(face.y) || !camera.zoom.isFinite || camera.zoom <= 0 {
                validScreen = false
            }
            if frame % 80 == 40 {
                positions.append(face.x)
                magnifications.append(camera.zoom)
            }
            // Verify a fully covering sky, not only an AABB around trees, scenery and particles.
            if let plate = plates.first(where: { pose.isVisible($0) }),
               let xf = pose.layerTransform[plate.id], let first = plate.art?.shapes.first {
                let r = VectorArt.computeBounds([first])
                let projected = Rect.bounding(points: [Vec2(r.minX, r.minY), Vec2(r.maxX, r.maxY)].map { screen(xf.apply($0)) })
                if projected.minX > 0.5 || projected.maxX < 1919.5 || projected.minY > 0.5 || projected.maxY < 1079.5 {
                    covered = false
                }
            } else { covered = false }
            let text = captions.filter { pose.isVisible($0) }
            if text.count > 1 || (frame % 80 == 40 && text.count != 1) { validCaptions = false }
            for label in text {
                guard let xf = pose.layerTransform[label.id] else { validCaptions = false; continue }
                let p = screen(xf.apply(label.pivot))
                if !label.tags.contains(tag) || abs(p.x - 960) > 18 || !(760...1026).contains(p.y) {
                    validCaptions = false
                }
            }
        }
        check(validCuts, "cinema/look: exactly one backdrop, key light and foreground at every frame")
        check(covered, "cinema/look: camera and parallax never expose the edge of a sky plate")
        check(validScreen, "cinema/rig: the shared character's head stays in frame throughout")
        check(validCaptions, "cinema/type: captions stay in lower safe area and never bleed over the cut")
        check(positions.count == 3 && positions[0] < 910 && abs(positions[1] - 960) < 110 && positions[2] > 1010,
              "cinema/blocking: projected performance moves left, center, right")
        check(magnifications.count == 3 && magnifications[0] < magnifications[1] && magnifications[1] < magnifications[2],
              "cinema/lens: same push progresses from establishing to medium to detail")
        for i in 0..<3 {
            let first = Double(80 * i) / 24, last = Double(80 * i + 79) / 24
            let zoom = project.camera.zoom
            check(zoom.value(at: last) > zoom.value(at: first) && zoom.keys.contains { $0.time > first && $0.time < last },
                  "cinema/movement: shot \(i + 1) has an interior key and motivated push")
        }
    }

    /// A close lens must leave room for the robot antenna at the top of a bounce.
    static func antenna(_ draft: ShortFilmDraft) throws {
        var close = draft
        for i in close.shots.indices {
            close.shots[i].motion = "bounce"
            close.shots[i].framing = "detail"
            close.shots[i].camera = "close"
        }
        let project = try ShortFilmDirector.project(from: close)
        guard let shell = project.layers.first(where: { $0.name == "head" && $0.tags.contains("head") }),
              let bone = shell.boundBoneIDs.first else {
            check(false, "cinema/headroom: missing robot shell or head rig")
            return
        }
        let tip = Vec2(shell.bounds.center.x, shell.bounds.minY)
        let minimum = (0..<240).map { frame -> Double in
            let pose = Pose(project: project, time: Double(frame) / 24)
            let transform = (pose.layerTransform[shell.id] ?? .identity) * pose.skinMatrix(forBone: bone)
            return (transform.apply(tip).y - pose.camera.center.y) * pose.camera.zoom + project.canvasHeight / 2
        }.min() ?? -.infinity
        check(minimum.isFinite && minimum > 0, "cinema/headroom: full antenna clears the gate on every close-up bounce frame")
    }

    static func gait() {
        for motion in ["walk", "run"] {
            var actor = Project()
            CharacterFactory.insert(CharacterSpec(preset: .robot), into: &actor)
            MotionLibrary.apply(MotionRequest(preset: motion, start: 0, duration: 1.5), to: &actor)
            let thighs = actor.bones.filter { $0.tags.contains("leg") && $0.tags.contains("thigh") }
            guard let l = thighs.first(where: { $0.tags.contains("left") }),
                  let r = thighs.first(where: { $0.tags.contains("right") }) else {
                check(false, "cinema/gait: missing thigh bones"); continue
            }
            let a = l.anim.rotation, b = r.anim.rotation
            check([a,b].allSatisfy { t in
                t.keys.contains { $0.value < -5 } && t.keys.contains { $0.value > 5 }
            } && a.keys.allSatisfy { approx($0.value, -b.value(at: $0.time)) },
                  "cinema/gait: \(motion) alternates thighs without knee keys overwriting the stride")
        }
    }

    static func offline() throws {
        let brief = "小猫在雨夜遇到迷路的星星，带它上屋顶。"
        let film = ShortFilmDirector.offline(brief: brief, seconds: 20, format: "cinema")
        let p = try ShortFilmDirector.project(from: film)
        let scarves = p.layers.filter { $0.tags.contains("cinema-scarf") }
        let spine = p.bones.first { $0.tags.contains("spine") }
        check(film.character == "cat" && p.fps == 24 && p.sortedMarkers.count == 4 &&
              scarves.count == 1 && spine != nil && scarves.first?.boundBoneIDs.first == spine?.id &&
              p.layers.allSatisfy { !$0.tags.contains("cinema-detail") },
              "cinema/offline: cat keeps a spine-bound scarf instead of borrowing the robot’s trim")
        check(film.shots.first?.look == "rain_night" && film.shots.last?.look == "night_roof" &&
              Set(film.shots.map(\.duration)).count > 1 && Set(film.shots.map(\.framing)).count > 1,
              "cinema/offline: keep requested places with varied rhythm and shot scale")
        let companions = p.layers.filter { $0.tags.contains("story-light") }
        guard let light = companions.first, companions.count == 1 else {
            check(false, "cinema/offline: single companion"); return
        }
        func position(_ frame: Int) -> Vec2? {
            let pose = Pose(project: p, time: Double(frame) / 24)
            guard let m = pose.layerTransform[light.id], pose.isVisible(light) else { return nil }
            return (m.apply(light.pivot) - pose.camera.center) * pose.camera.zoom + Vec2(960, 540)
        }
        let joined = p.sortedMarkers.dropFirst().allSatisfy { cut in
            let frame = Int((cut.time * 24).rounded())
            guard let outgoing = position(frame - 1), let incoming = position(frame) else { return false }
            return outgoing.distance(to: incoming) < 3
        }
        check(joined, "cinema/offline: the star holds its screen position across matching cuts")
        if let first = position(0), let last = position(479) {
            check(first.y > 540 && last.y < 270 && last.y > 0,
                  "cinema/offline: companion travels from the rain into the sky")
        } else { check(false, "cinema/offline: companion visible at opening and close") }
    }

    private struct Scene: Decodable {
        struct Item: Decodable { let id: String; let o: [Double]? }
        let w, h, fps, n: Int
        let d: Double
        let layers: [Item]
        let cam: [Double]
    }

    static func delivery(_ original: Project) throws {
        // A valid ten-second mono WAV fixture. This tests byte-preserving handoff, not synthesis.
        guard var wav = Data(base64Encoded: "UklGRiRxAgBXQVZFZm10IBAAAAABAAEAQB8AAIA+AAACABAAZGF0YQBxAgA=") else {
            check(false, "cinema/pack: WAV header"); return
        }
        wav.append(Data(repeating: 0, count: 160_000))
        wav[45] = 16
        let url = testScratch.appendingPathComponent("cinema-cue.wav")
        let pack = testScratch.appendingPathComponent("cinema.animuse-pack")
        try wav.write(to: url)
        var p = original
        p.audio = AudioTrack(fileName: url.lastPathComponent, displayName: "配乐", duration: p.duration)
        try ProjectPack.save(p, audioURL: url, to: pack)
        let (reopened, audio, name) = try ProjectPack.load(Data(contentsOf: pack))
        check(reopened == p && audio == wav && name == p.audio?.fileName,
              "cinema/pack: 24 fps editable project and WAV survive packing and reopening")
        let html = HTMExport.encode(project: reopened, audio: audio, audioMime: "audio/wav", options: .init(fps: reopened.fps))
        guard let start = html.range(of: "<script type=\"application/json\" id=\"animuse-data\">"),
              let end = html.range(of: "</script>", range: start.upperBound..<html.endIndex) else {
            check(false, "cinema/html: missing export data"); return
        }
        let scene = try JSONDecoder().decode(Scene.self, from: Data(html[start.upperBound..<end.lowerBound].utf8))
        let layers = reopened.sortedLayers.filter { $0.isRenderable }
        check(scene.w == 1920 && scene.h == 1080 && scene.fps == 24 && scene.d == 10 && scene.n == 241 &&
              scene.cam.count == scene.n * 3 && html.contains("雨 &amp; 风") &&
              html.contains("data:audio/wav;base64," + wav.base64EncodedString()),
              "cinema/html: native dimensions and rate, endpoint, escaped caption and attached PCM")
        guard layers.count == scene.layers.count, scene.n == 241 else { check(false, "cinema/html: layer count"); return }
        for key in tracks {
            let indices = layers.indices.filter { layers[$0].tags.contains(key) }
            let ok = indices.count == 3 && indices.allSatisfy { i in
                guard scene.layers[i].id == "L\(i)", let opacity = scene.layers[i].o, opacity.count == scene.n else { return false }
                return opacity.indices.allSatisfy { frame in
                    let which = min(2, frame / 80)
                    return (opacity[frame] > 0.001) == layers[i].tags.contains("shot-\(which + 1)")
                }
            }
            check(ok, "cinema/html: \(key) switches on exact frames 80 and 160, not a frame late")
        }
    }
}
