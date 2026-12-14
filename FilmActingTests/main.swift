import Foundation

// Public planner handoff -> normalized storyboard -> native editable keys -> populated poses.
// Deliberately run independently of the major test suite, just like the film-audio tests.
let source = """
{"title":"星星和我","synopsis":"巡夜","duration":12,"character":"robot","format":"cinema","continuity":"linked","scoreStyle":"warm","shots":[
 {"title":"作决定","duration":1.5,"look":"rain_night","motion":"walk","camera":"wide","subtitle":"","narration":"现在出发","acting":"resolve","actingTiming":"early"},
 {"title":"担心","duration":2.5,"look":"rain_night","motion":"think","camera":"push","subtitle":"","narration":"","acting":"doubt","actingTiming":"late"},
 {"title":"发现","duration":2,"look":"night_roof","motion":"run","camera":"wide","subtitle":"","narration":"","acting":"notice","actingTiming":"middle"},
 {"title":"宽心","duration":1.5,"look":"night_roof","motion":"point","camera":"push","subtitle":"","narration":"","characterView":"front","acting":"relief"},
 {"title":"上路","duration":2.5,"look":"night_roof","motion":"walk","camera":"wide","subtitle":"","narration":""},
 {"title":"挥手","duration":2,"look":"night_roof","motion":"wave","camera":"pull","subtitle":"","narration":""}]}
"""
var completed = 0
var frames = 0
func check(_ ok: Bool, _ message: @autoclosure () -> String) {
    if !ok { fatalError("FilmActing: " + message()) }
    completed += 1
}
func close(_ x: Double, _ y: Double) -> Bool { abs(x - y) < 1e-7 }

let draft = try ShortFilmPrompt.parse(source, requestedSeconds: 12)
check(draft.shots[0].acting == "resolve" && draft.shots[0].actingTiming == "early", "new fields")
let validated = try ShortFilmPrompt.validatedDraft(draft, requestedSeconds: 12)
check(validated == draft, "normalization idempotent")
let offline = ShortFilmDirector.offline(brief: "机器人察觉异常，迟疑后下定决心，最后松了一口气。", seconds: 20, format: "cinema")
check(offline.shots.compactMap(\.acting) == ["notice", "doubt", "resolve", "relief"], "local template intentionally staged")
let combined = ShortFilmDirector.offline(brief: "小猫走路时在镜头后段察觉到了一道光。", seconds: 12, format: "cinema")
check(combined.shots.contains { $0.motion == "walk" && $0.acting == "notice" && $0.actingTiming == "late" },
      "local template separates timing and action without moving them to different shots")
for value in ["\"resolve\"", "\"early\"", "\"warm\""] {
    for bad in ["null", "3", "true", "{}", "\"unavailable\""] {
        let input = source.replacingOccurrences(of: value, with: bad)
        check((try? ShortFilmPrompt.parse(input, requestedSeconds: 12)) == nil, "ignore unsafe field \(value): \(bad)")
    }
}

func layers(_ p: Project, _ name: String) -> Layer {
    p.layers.first { $0.kind == .switchLayer && $0.name == name }!
}
func bone(_ p: Project, _ name: String) -> Bone { p.bones.first { $0.name == name }! }

func exercise(_ film: ShortFilmDraft, side: Int, persist: Bool) throws {
    var plain = film
    for i in plain.shots.indices { plain.shots[i].acting = nil; plain.shots[i].actingTiming = nil }
    let old = try ShortFilmDirector.project(from: plain)
    var new = try ShortFilmDirector.project(from: film)
    let sample = film.character + "/" + (film.format ?? "portrait") + "/\(side)"
    let a = layers(new, "eyes").anim, b = layers(old, "eyes").anim
    let lead = bone(new, "head"), trunk = bone(new, "spine")
    let oldHead = bone(old, "head"), oldSpine = bone(old, "spine")
    let hub = bone(new, FilmActing.scarfName(side))
    let scarf = new.layers.first { $0.tags.contains("profile-streamer") }!
    check(scarf.boundBoneIDs == [hub.id] && hub.parentID == trunk.id, "streamer on own pin \(sample)")
    check(hub.anim.rotation.keys.contains { abs($0.value) > 1.8 } &&
          hub.anim.rotation.keys.allSatisfy { abs($0.value) <= 16.00001 }, "scarf has actual constrained lag \(sample)")
    check(new.bones.count == old.bones.count + 1 && new.layers.count == old.layers.count + 1, "one new streamer only")
    let jawA = layers(new, "mouth"), jawB = layers(old, "mouth")
    let glove = layers(new, "hand_left"), oldGlove = layers(old, "hand_left")
    let rate = Double(new.fps)
    let protected = ["hips", "leg_l_upper", "leg_r_upper", "leg_l_lower", "leg_r_lower", "foot_l", "foot_r"].map {
        (bone(new, $0), bone(old, $0))
    }
    let facing = Double(side)
    let trajectory = ["resolve": -6.1, "notice": -11.5, "relief": 8.2, "doubt": 11.8]
    let all = [a.x, a.y, a.switchIndex, lead.anim.rotation, lead.anim.y, trunk.anim.rotation,
               glove.anim.switchIndex, hub.anim.rotation]
    for track in all {
        check(track.keys.allSatisfy { $0.time >= 0 && $0.time < new.duration && $0.value.isFinite } &&
              zip(track.keys, track.keys.dropFirst()).allSatisfy { $0.time < $1.time }, "finite ordered controls")
    }
    let scale = bone(new, "hips").length / 70
    var start = 0
    for (i, shot) in film.shots.enumerated() {
        let length = Int((shot.duration * rate).rounded())
        let last = start + length - 1
        let peak = start + Int((Double(length - 1) * ShortFilmDirector.actingPeak(for: shot.actingTiming)).rounded())
        var blink = false, look = false
        for f in start...last {
            let t = Double(f) / rate
            let pose = Pose(project: new, time: t), base = Pose(project: old, time: t)
            for (l, r) in protected {
                check(pose.boneWorld[l.id] == base.boneWorld[r.id], "foot contact changed \(sample) \(l.name) \(f)")
            }
            check(pose.camera == base.camera, "changed camera \(sample)")
            check(jawA.anim.switchIndex.value(at: t) == jawB.anim.switchIndex.value(at: t), "speech conflict")
            let original = b.switchIndex.value(at: t), visible = a.switchIndex.value(at: t)
            let delta = (lead.anim.rotation.value(at: t) - oldHead.anim.rotation.value(at: t))
                      + (trunk.anim.rotation.value(at: t) - oldSpine.anim.rotation.value(at: t))
            let dx = a.x.value(at: t) - b.x.value(at: t), dy = a.y.value(at: t) - b.y.value(at: t)
            if f == start || f == last || shot.acting == nil {
                check(close(delta, 0) && close(dx, 0) && close(dy, 0) && visible == original &&
                      close(lead.anim.y.value(at: t), oldHead.anim.y.value(at: t)) &&
                      close(hub.anim.rotation.value(at: t), 0), "unintended bleed at cut \(sample) \(f)")
            }
            if i != 0 {
                check(glove.anim.switchIndex.value(at: t) == oldGlove.anim.switchIndex.value(at: t), "overrode primary hand gesture")
            } else if f == peak {
                check(pose.activeSwitchChild(glove)?.name == "hand_fist", "clench on decision")
            }
            if f == peak, let cue = shot.acting {
                check(close(delta, trajectory[cue]! * facing), "\(cue) missed its frame \(sample) \(f): \(delta)")
            }
            if pose.isVisible(scarf) {
                let knot = bone(new, "hips").head + Vec2(-33 * facing * scale, -150 * scale)
                let collar = pose.skinMatrix(forBone: trunk.id).apply(knot)
                check(pose.boneHead(hub).distance(to: collar) < 1e-6, "streamer detached \(f)")
            }
            blink = blink || visible == 1
            look = look || abs(dx) + abs(dy) > 1
            frames += 1
        }
        if shot.acting != nil { check(blink && look, "missing visible eye cue \(sample) at \(i)") }
        start += length
    }
    check(start == Int((film.duration * rate).rounded()), "wrong total frame count")
    check(MouthTrack.apply(levels: [0, 1, 2, 3, 0], fps: 12, to: &new, offset: 0.2), "speech track rejected")
    for (j, index) in [0, 1, 2, 3, 0].enumerated() {
        let pose = Pose(project: new, time: 0.2 + (Double(j) + 0.5) / 12)
        check(pose.activeChild[jawA.id] == jawA.childIDs[index], "lip sync interrupted")
    }
    if persist {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".animuse-pack")
        defer { try? FileManager.default.removeItem(at: file) }
        try ProjectPack.save(new, audioURL: nil, to: file)
        let (decoded, _, _) = try ProjectPack.load(Data(contentsOf: file))
        check(decoded == new, "editable pack changed performance")
        let restored = try ShortFilmDirector.project(from: plain)
        check(restored.bones.count == old.bones.count && !restored.bones.contains { $0.tags.contains("scarf") }, "old board opt-out")
        var none = plain
        none.shots[0].acting = "none"; none.shots[0].actingTiming = "late"
        let skipped = try ShortFilmDirector.project(from: none)
        check(skipped.bones.count == old.bones.count && skipped.layers.count == old.layers.count &&
            layers(skipped, "eyes").anim.x.keys.map(\.value) == b.x.keys.map(\.value), "none differs from omitted")
    }
    print("PASS \(sample) \(start) frames")
}

for (i, actor) in ShortFilmDirector.characters.enumerated() {
    for format in ["cinema", "portrait"] {
        for side in [-1, 1] {
            var film = draft
            film.character = actor; film.format = format
            let timings = ["early", "middle", "late"]
            for j in film.shots.indices {
                film.shots[j].blocking = side > 0 ? "left" : "right"
                if j < 4 { film.shots[j].actingTiming = timings[(j + i) % 3] }
            }
            if actor == "blob" { film.title = "回家" } // also exercise non-companion gaze
            film = try ShortFilmPrompt.validatedDraft(film, requestedSeconds: 12)
            try exercise(film, side: side, persist: actor == "robot" && side > 0)
        }
    }
}
print("PASS acting: \(completed) assertions, \(frames) paired frames")
