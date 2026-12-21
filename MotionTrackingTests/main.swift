import Foundation

@main
struct TrackingAcceptance {
    static var checks = 0
    static func check(_ ok: Bool, _ name: String) {
        guard ok else { fatalError("FAIL: " + name) }
        checks += 1
    }
    static let seed = Vec2(0.25, 0.48)
    static let dir = URL(fileURLWithPath: CommandLine.arguments[1])
    static func png(_ name: String) throws -> String {
        try Data(contentsOf: dir.appendingPathComponent(name + ".png")).base64EncodedString()
    }
    static func project(fps: Int = 24, hold: Int = 2, count: Int = 24) throws -> (Project, UUID, UUID) {
        var p = Project(name: "跟踪验收"); p.fps = fps; p.duration = Double(count*hold) / Double(fps)
        p.canvasWidth = 320; p.canvasHeight = 180
        let frames = try (0..<count).map { i in
            ImageSequence.Frame(name: "F" + String(i), pngBase64: try png(String(format: "%02d", i)),
                                width: 128, height: 100)
        }
        let root = ImageSequence.build(project: &p, frames: frames, fps: fps, hold: hold, name: "序列")!
        let position = Vec2(root.bounds.minX+32, root.bounds.minY+48)
        var l = Layer(name: "星星", kind: .text, order: 100, pivot: position,
                      bounds: Rect(center: position, size: Vec2(26,26)))
        l.text = TextSpec(text: "✦", fontSize: 20, colorHex: "#FF7722")
        p.layers.append(l)
        return (p,root.id,l.id)
    }

    static func motion(_ i: Int) -> Vec2 { Vec2(Double(i*3), (8*sin(Double(i)*0.32)).rounded()) }

    static func rejection(_ p: Project, _ source: UUID, _ target: UUID,
                          at point: Vec2 = seed, label: String, reason: String? = nil) {
        var copy = p
        do {
            try MotionTracking.bake(sourceID: source, targetID: target, seed: point, in: &copy)
            fatalError("accepted \(label)")
        } catch {
            if let reason { check(String(describing: error).hasPrefix(reason), "\(label) got \(error)") }
            check(copy == p, "\(label) unchanged")
        }
    }

    static func main() async throws {
        do {
            let url = URL(fileURLWithPath:"Examples/Stage22/FourPoints.animuse-pack")
            let (demo,_,_) = try ProjectPack.load(Data(contentsOf:url))
            check(demo.swatchBook?.selected == "试色","sample document swatches")
            let prompt = "多点跟踪 序列 0.25,0.48+0.625,0.48+0.25,0.2+0.625,0.2 到 星"
            guard let plan = StudioPhrases.plan(prompt) else { fatalError("sample tracking request") }
            let prepared = await PreparedPlan.prepareForEditor(plan,project:demo,at:0)
            guard let target = prepared.editedProject?.layers.first(where:{ $0.name == "星" }) else { fatalError("sample prepared plan") }
            check(abs((target.anim.x.keys.last?.value ?? -1)-105) < 0.01,"sample 21 pixels map to 105 canvas units")
        }
        try await manualReseed()
        let (p,source,target) = try project()
        let trial = try MotionTracking.prepare(sourceID: source, targetID: target, seed: seed, in: p)
        check(trial.samples.count == 24 && trial.keyCount == 47, "24 samples plus 23 held keys")
        check(p.layer(target)!.anim.x.isEmpty && p.assets == trial.project.assets, "preview isolated")
        for (i,s) in trial.samples.enumerated() {
            check(s.score > 0.999, "NCC exposure-tolerant \(i)")
            check(s.point.distance(to: trial.samples[0].point + motion(i)) < 0.01, "known subpixel truth \(i)")
        }
        let pinned = try MotionTracking.prepare(sourceID: source, targetID: target, seed: seed, mode: .pin, in: p)
        let stable = try MotionTracking.prepare(sourceID: source, targetID: source, seed: seed, mode: .stabilize, in: p)
        for f in 0..<48 {
            let i = f/2, time = Double(f)/24
            let pose = Pose(project: pinned.project, time: time)
            let frameID = p.layer(source)!.childIDs[i]
            check(pose.activeChild[source] == frameID, "switch \(f)")
            let world = pose.layerTransform[target]!.apply(p.layer(target)!.pivot)
            check(world.distance(to: trial.samples[i].point) < 0.001, "registered pivot even on held frame \(f)")
            let lock = Pose(project: stable.project, time: time)
            let after = lock.layerTransform[frameID]!.apply(trial.samples[i].point)
            check(after.distance(to: trial.samples.first!.point) < 0.001, "stabilized \(f)")
        }
        // A retimed video has its own source clock. Analyze the order and
        // project-frame onset of the rendered exposures, not the source keys.
        var movie = p
        try PortableMedia.identifyVideo(source, in:&movie, fps:24, hold:2, stamp:nil, originFrame:9)
        try movie.setFrameRate(numerator:30_000, denominator:1001)
        let before = checks
        for rate in [-50, 75, -125] {
            let request = StudioMovie(mode:.videoCut,slot:1,first:2,last:9,destination:5,percent:rate)
            let plan = try request.schedule(in:movie)
            var q = movie
            let sourceIndex = q.layerIndex(source)!
            q.layers[sourceIndex].stageLane = .video(span:plan.span,playback:.init(rate:Double(abs(rate))/100,window:plan.window))
            let first = motion(rate < 0 ? 9 : 2)
            let uv = seed + Vec2(first.x/128,first.y/100)
            let analysis = try MotionTracking.prepare(sourceID:source,targetID:target,seed:uv,mode:.pin,in:q)
            check(analysis.samples.count == 8, "window only, held frames deduplicated")
            var prev = -1, index = 0
            for f in 5..<plan.stop {
                let time = q.frameClock.seconds(f)
                let offset = (f-5)*24*1001*abs(rate)/(30_000*2*100)
                let picture = rate < 0 ? 9-offset : 2+offset
                let reference = trial.samples[picture].point
                let pose = Pose(project:analysis.project,time:time)
                let transform = pose.layerTransform[target]!
                let world = transform.apply(analysis.project.layer(target)!.pivot)
                check(pose.activeChild[source] == q.layers[sourceIndex].childIDs[picture], "retimed visible frame")
                check(world.distance(to:reference) < 0.001, "overlay matches picture during hold")
                if prev != picture {
                    check(analysis.samples[index].time == time, "exact first timeline tick")
                    let bytes = try MotionTracking.previewPNG(sourceID:source,index:index,in:q)
                    check(bytes.base64EncodedString() == q.assets[picture].pngBase64, "actual displayed source")
                    prev = picture; index += 1
                }
            }
        }
        print("PASS \(checks-before) retimed tracking checks · 24→30000/1001 fps, offset, in/out, -50%, +75%, -125%, true PNG matches")
        for rate in [24,30,60,120,240] {
            let (example,id,dest) = try project(fps: rate, hold: 1, count: 8)
            let result = try MotionTracking.prepare(sourceID: id, targetID: dest, seed: seed, in: example)
            check(result.samples.count == 8 && result.keyCount == 8, "no fuzzy collapse at \(rate)")
            for f in 0..<8 {
                let t = Double(f)/Double(rate)
                let pose = Pose(project: result.project, time: t)
                check(pose.layerTransform[dest]!.apply(.zero).distance(to: motion(f)) < 0.001, "exact rate \(rate) frame \(f)")
            }
            let clock = ReferenceVideoClock(duration: 1, fps: rate, hold: 2, limit: 180)!
            check(clock.count*2 == rate, "reference clock uses project \(rate)")
        }
        check(ReferenceVideoClock(duration: 1.01, fps: 24, hold: 2, limit: 90)?.count == 13, "tail frame")
        check(ReferenceVideoClock(duration: 600, fps: 24, hold: 2, limit: 90)?.truncated == true, "cap")
        check(ReferenceVideoClock(duration: .nan, fps: 24, hold: 2, limit: 90) == nil, "invalid duration")
        check(ReferenceVideoClock(duration: 5, fps: 0, hold: 2, limit: 90) == nil, "invalid fps")
        for (i, name, why) in [(0,"flat","flat"),(8,"flat","lost"),(1,"ambiguous","ambiguous"),(2,"resize","size")] {
            var broken = p
            broken.assets[i].pngBase64 = try png(name)
            rejection(broken,source,target,label: name,reason: why)
        }
        rejection(p,source,target,at: .zero,label: "edge", reason: "seed")
        rejection(p,source,target,at: Vec2(.nan,0.2),label: "nonfinite",reason: "seed")
        rejection(p,source,source,label: "self",reason: "target")
        var bad = p
        bad.layers[bad.layerIndex(target)!].anim.x.setKey(time: 0, value: 1)
        rejection(bad,source,target,label: "preserve existing",reason: "target")
        bad = p; bad.assets[2].pngBase64 = "?"
        rejection(bad,source,target,label: "decode",reason: "image")
        bad = p; bad.layers[bad.layerIndex(source)!].anim.switchIndex.keys[3].time = 0.11
        rejection(bad,source,target,label: "bad exposure",reason: "duration")
        bad = p; bad.layers[bad.layerIndex(target)!].tags.append("animuse:linked:test")
        rejection(bad,source,target,label: "linked")
        bad = p; bad.layers[bad.layerIndex(target)!].planeDistance = 2
        rejection(bad,source,target,label: "different depth", reason: "target")
        bad = p; bad.smartBones = [SmartBone(name: "lock",boneID: UUID(),targets: [.init(kind: .layerY, targetID: target, from: 0, to: 1)])]
        rejection(bad,source,target,label: "smart driver",reason: "driver")
        print("PASS real PNG -> NCC -> follow / pin / stabilize; 48 poses, 24–240 fps; rejected ambiguous and occluded frames")
        do {
            var (grid,src,dst) = try project(count:4)
            for i in 0..<4 { grid.assets[i].pngBase64 = try png("grid-\(i)") }
            var seeds = [Vec2]()
            for y in 0..<4 {
                for x in 0..<8 { seeds.append(Vec2(Double(12+x*14)/128,Double(18+y*20)/100)) }
            }
            let raw = seeds.map { "\($0.x),\($0.y)" }.joined(separator:"+")
            let prompt = "多点跟踪 序列 " + raw + " 到 星星 剔除单点"
            guard let parsed32 = StudioProduction.multiCommand(prompt) else { fatalError("32-point parser") }
            check(StudioProduction.matchesSeed(parsed32,prompt:prompt) && StudioProduction.extras(parsed32.text) == Array(seeds.dropFirst(2)),"32 user-provided anchors retained")
            check(StudioProduction.multiCommand("多点跟踪 序列 " + raw + "+0.1,0.1 到 星星") == nil,"33 anchors rejected")
            let gridFit = try MotionTracking.prepare(sourceID:src,targetID:dst,seed:seeds[0],
                secondSeed:seeds[1],extraSeeds:Array(seeds.dropFirst(2)),rejectOne:true,in:grid)
            check(gridFit.samples.count == 4 && gridFit.samples.allSatisfy { $0.extraUV.count == 30 && !$0.estimated && $0.fitError < 0.01 },"32 anchors measured on the PNG sequence")
            check(abs((gridFit.project.layer(dst)?.anim.x.keys.last?.value ?? -1) - 3) < 0.01,"32-point translation")
            let manual = TrackingRadii(template:5,search:11)!
            let mixed: [TrackingRadii?] = (0..<32).map { $0 == 31 ? manual : nil }
            let ordered = mixed.map { $0?.label ?? "自动" }.joined(separator:"+")
            let request32 = prompt + " 半径" + ordered + " 范围1到6帧"
            guard let ranged = StudioProduction.windowCommand(request32),
                  let selected = StudioProduction.trackingSelection(ranged) else { fatalError("32 radii") }
            check(selected.radii == mixed && ranged.hint == "rejectOne","32nd point ordinal and opt-in")
            let selectedFit = try MotionTracking.prepare(sourceID:src,targetID:dst,seed:seeds[0],secondSeed:seeds[1],
                extraSeeds:Array(seeds.dropFirst(2)),rejectOne:true,window:selected.window,radii:selected.radii,in:grid)
            check(selectedFit.measuredRadii == Array(repeating:TrackingRadii(width:128,height:100),count:31) + [manual],
                  "extra marker uses requested size, not primary")
            let mixedPlan = StudioPhrases.plan(request32)!
            let mixedEdit = await PreparedPlan.prepareForEditor(mixedPlan,project:grid,at:0)
            check(mixedEdit.report.items.first?.status.contains("32:5/11") == true &&
                  mixedEdit.editedProject?.layer(dst)?.anim.x.keys.map(\.value) == selectedFit.project.layer(dst)?.anim.x.keys.map(\.value),
                  "actual multi-anchor apply and report")
            var noisy = seeds
            noisy[30] += Vec2(0.2,0.1)
            let robust = try MotionTracking.consensus(seeds,noisy,weights:Array(repeating:1,count:32),pixels:Vec2(128,100),at:1)
            check(robust.excluded == 30 && robust.worst < 1e-8,"unique outlier recovery on 32 anchors")
            print("PASS L23: 32 measured PNG markers, original seed validation and single-outlier consensus")
            let basis = [Vec2(10,12),Vec2(72,7),Vec2(15,88),Vec2(61,60)]
            let moved = basis.map { $0.rotated(by:0.47)*1.4 + Vec2(17,-9) }
            let fit = try MotionTracking.similarity(basis,moved,weights:[1,0.1,0.91,0.8],pixels:Vec2(1,1),at:1)
            check(abs(fit.angle-0.47) < 1e-8 && abs(fit.scale-1.4) < 1e-8 && fit.worst < 1e-8,"weighted similarity")
            var (multi,mid,tid) = try project(count:8)
            let extra = [Vec2(0.25,0.2),Vec2(0.625,0.2)]
            for i in 0..<8 { multi.assets[i].pngBase64 = try png("multi-0-\(i)") }
            let text22 = "多点跟踪 序列 0.25,0.48+0.625,0.48+0.25,0.2+0.625,0.2 到 星星"
            guard let parsed = StudioPhrases.plan(text22), let action = parsed.actions.first else { fatalError("multi parse") }
            check(StudioProduction.matchesSeed(action,prompt:text22) && StudioProduction.extras(action.text) == extra,"all anchors kept")
            var injected = parsed; injected.actions[0].text = "0.25,0.2"
            check(StudioActions.checkedModelPlan(injected,prompt:text22).actions.isEmpty,"lost anchor refused")
            let rangePrompt = text22 + " 剔除单点 范围1到12帧"
            let rangePlan = StudioPhrases.plan(rangePrompt)!
            check(rangePlan.actions.first?.side == "frames:1:12" && rangePlan.actions.first?.hint == "rejectOne" &&
                  rangePlan.actions.first?.text == action.text,"window preserves all anchors and robust mode")
            check(StudioActions.checkedModelPlan(rangePlan,prompt:rangePrompt) == rangePlan,"window and robust opt-in")
            check(StudioActions.checkedModelPlan(parsed,prompt:rangePrompt).actions.isEmpty,"no omitted window/opt-in")
            let rangeResult = await PreparedPlan.prepareForEditor(rangePlan,project:multi,at:0)
            check(rangeResult.editedProject?.layer(tid)?.anim.x.keys.count == 14,"multi-point range with both guards")
            for mode in [MotionTracking.Mode.follow,.pin,.stabilize] {
                let targetID = mode == .stabilize ? mid : tid
                let result = try MotionTracking.prepare(sourceID:mid,targetID:targetID,seed:seed,mode:mode,
                    secondSeed:Vec2(0.625,0.48),extraSeeds:extra,in:multi)
                check(result.samples.count == 8,"four-point exposure count")
                for (i,sample) in result.samples.enumerated() {
                    check(sample.extraUV.count == 2 && !sample.estimated && sample.fitError < 0.01,"four-point fit")
                    let pose = Pose(project:result.project,time:sample.time)
                    let world = pose.layerTransform[targetID]!.apply(multi.layer(targetID)!.pivot)
                    let delta = mode == .stabilize ? motion(i) * (-1) : motion(i)
                    check(world.distance(to:multi.layer(targetID)!.pivot + delta) < 0.01,"four-point world position")
                }
                if mode == .follow {
                    let prepared = await PreparedPlan.prepareForEditor(parsed,project:multi,at:0)
                    guard let a = prepared.editedProject?.layer(tid)?.anim, let b = result.project.layer(tid)?.anim else { fatalError("AI multi bake") }
                    check(a.x.keys.map(\.value) == b.x.keys.map(\.value) && a.y.keys.map(\.value) == b.y.keys.map(\.value) &&
                          a.x.keys.map(\.time) == b.x.keys.map(\.time),"AI and editor bake identical four-point motion")
                }
            }
            for i in 0..<8 { multi.assets[i].pngBase64 = try png("multi-1-\(i)") }
            do {
                _ = try MotionTracking.prepare(sourceID:mid,targetID:tid,seed:seed,secondSeed:Vec2(0.625,0.48),extraSeeds:extra,in:multi)
                check(false,"inconsistent point must abort")
            } catch { check(multi.layer(tid)!.anim.x.isEmpty,"no partial keyframes on drift") }
        }
        var (pair,pairID,pairTarget) = try project(count: 8)
        for i in 0..<8 { pair.assets[i].pngBase64 = try png("pair" + String(i)) }
        let second = Vec2(0.625,0.48)
        // Offset the target pivot to ensure rotation compensation is real.
        pair.layers[pair.layerIndex(pairTarget)!].pivot += Vec2(7,9)
        for mode in MotionTracking.Mode.allCases {
            let dest = mode == .stabilize ? pairID : pairTarget
            let fitted = try MotionTracking.prepare(sourceID: pairID, targetID: dest, seed: seed, mode: mode,
                                                     secondSeed: second, in: pair)
            let first = fitted.samples[0], pivot = pair.layer(pairTarget)!.pivot
            let anchor = mode == .pin ? pivot : first.point
            for f in 0..<16 {
                let i = f/2
                let pose = Pose(project: fitted.project, time: Double(f)/24)
                let transform = pose.layerTransform[dest]!
                let a = first.point + motion(i)
                let b = a + Vec2(48-Double(i),Double(4*i))
                if mode == .stabilize {
                    check(transform.apply(a).distance(to: first.point) < 0.001, "inverse first anchor")
                    check(transform.apply(b).distance(to: first.point + Vec2(48,0)) < 0.001, "inverse second anchor")
                } else {
                    check(transform.apply(anchor).distance(to: a) < 0.001, "follow first anchor")
                    check(transform.apply(anchor+Vec2(48,0)).distance(to: b) < 0.001, "follow second anchor")
                }
            }
            check(fitted.project.layer(dest)!.anim.rotation.keys.count == 15, "rotation keys")
            check(fitted.project.layer(dest)!.anim.scaleY.keys.count == 15, "scale keys")
        }
        do {
            var original = pair
            try MotionTracking.bake(sourceID: pairID, targetID: pairTarget, seed: seed, secondSeed: seed, in: &original)
            fatalError("accepted collapsed baseline")
        } catch MotionTracking.Problem.baseline { check(true, "degenerate baseline rejected") }
        print("PASS two-point translation, rotation and scale plus inverse stabilization; 16 poses × 3 modes")
        if FileManager.default.fileExists(atPath: dir.appendingPathComponent("h264-0.png").path) {
            var compressed = p
            for i in 0..<24 { compressed.assets[i].pngBase64 = try png("h264-" + String(i)) }
            let measured = try MotionTracking.prepare(sourceID: source, targetID: target, seed: seed, in: compressed)
            var worst = 0.0
            for (i,s) in measured.samples.enumerated() {
                worst = max(worst, s.point.distance(to: measured.samples[0].point + motion(i)))
                check(worst < 0.5, "compressed video error")
            }
            print("PASS 24 compressed H.264 picture samples; worst error \(worst) px")
        } else { print("SKIP compressed picture test (ffmpeg with libx264 unavailable)") }
        for (name,mode) in [("运动跟踪","follow"),("跟踪贴附","pin"),("运动稳像","stabilize")] {
            let text = name + " 序列 0.25,0.48 + 0.625,0.48" + (mode == "stabilize" ? "" : " 到 星星")
            let localPair = try await BuiltInPlannerService().plan(prompt: text, context: PlannerContext(project: pair))
            check(localPair.actions.count == 1 && localPair.actions[0].preset == "track_motion", "two-point prompt \(text)")
            let encoded = try JSONEncoder().encode(localPair)
            let plan = StudioActions.checkedModelPlan(try PlanParser.parse(String(decoding: encoded, as: UTF8.self)), prompt: text)
            check(plan.actions.first?.shape == mode && plan.actions.first?.moveX == second.x, "wire second seed and mode")
            check(StudioActions.checkedModelPlan(plan, prompt: text.replacingOccurrences(of: " + 0.625,0.48", with: "")).actions.isEmpty,
                  "never add second anchor via model")
            let result = await PreparedPlan.prepareForEditor(plan, project: pair, at: 0)
            check(result.failure == nil, "two-point plan \(text): \(result.failure ?? "-")")
            let id = mode == "stabilize" ? pairID : pairTarget
            check(result.editedProject?.layer(id)?.anim.rotation.keys.count == 15, "two-point AI baked rotation")
            let clipped = StudioPhrases.plan(text + " 范围1到12帧")!
            let staged = await PreparedPlan.prepareForEditor(clipped,project:pair,at:0)
            guard let anim = staged.editedProject?.layer(id)?.anim else { fatalError("two-point window \(mode)") }
            for (track,rest) in [(anim.x,0.0),(anim.y,0.0),(anim.rotation,0.0),(anim.scaleX,1.0),(anim.scaleY,1.0)] {
                check(track.keys.count == 14 && track.value(at:0) == rest &&
                      track.value(at:13.0/24) == rest && track.value(at:15.0/24) == rest,"pair guard \(mode)")
            }
            check(abs(anim.rotation.value(at:12.0/24)) > 1,"rotation survives out frame \(mode)")
            if mode == "follow", let example = result.editedProject, let output = ProcessInfo.processInfo.environment["MOTION_OUTPUT"] {
                let folder = URL(fileURLWithPath: output)
                try ProjectPack.save(pair, audioURL: nil, to: folder.appendingPathComponent("MotionPair-Before.animuse-pack"))
                try ProjectPack.save(example, audioURL: nil, to: folder.appendingPathComponent("MotionPair-After.animuse-pack"))
            }
        }
        print("PASS three Chinese two-point commands through planner, JSON wire, user-confirmed seeds and staged edits")
        let prompt = "运动跟踪 序列 0.25,0.48 到 星星"
        let json = #"{"actions":[{"preset":"track_motion","target":"星星","switchTo":"序列","from":0.25,"to":0.48}]}"#
        let wire = try PlanParser.parse(json)
        let safe = StudioActions.checkedModelPlan(wire, prompt: prompt)
        check(safe == wire, "checked model response")
        let local = try await BuiltInPlannerService().plan(prompt: prompt, context: PlannerContext(project: p))
        check(local.actions.count == 1 && local.actions[0].preset == "track_motion", "local planner response \(local)")
        for plan in [safe,local] {
            check(StudioReview.required(plan, explicit: false, project: p), "always review")
            let prepared = await PreparedPlan.prepareForEditor(plan, project: p, at: 0)
            check(prepared.failure == nil, "prepare: \(prepared.failure ?? "-")")
            let epoch = UUID()
            let review = StudioReview(prepared, original: p, epoch: epoch, revision: 7,
                                      request: prompt, at: 0, inChat: true, wasPlaying: false)!
            var history = History()
            check(review.accept(current: p, time: 0, epoch: epoch, revision: 8, history: &history) == nil, "reject stale")
            let edited = review.accept(current: p, time: 0, epoch: epoch, revision: 7, history: &history)!
            check(edited.layer(target)!.anim.x.keys.map(\.value) == trial.project.layer(target)!.anim.x.keys.map(\.value), "review actual path")
            check(history.undo(current: edited, time: 0)?.0 == p && history.redo(current: p, time: 0)?.0 == edited, "one undo redo")
            let output = URL(fileURLWithPath: ProcessInfo.processInfo.environment["MOTION_OUTPUT"] ?? dir.path)
            let pack = output.appendingPathComponent("MotionTrack.animuse-pack")
            try ProjectPack.save(edited, audioURL: nil, to: pack)
            let reloaded = try ProjectPack.load(Data(contentsOf: pack)).0
            check(reloaded == edited, "project pack roundtrip")
            let html = HTMExport.encode(project: reloaded, audio: nil, options: .init(fps: 24))
            let jsonText = html.components(separatedBy: "id=\"animuse-data\">")[1].components(separatedBy: "</script>")[0]
            let parsed = try JSONSerialization.jsonObject(with: Data(jsonText.utf8)) as! [String: Any]
            let layers = parsed["layers"] as! [[String:Any]]
            let affines = layers.last!["m"] as! [Double]
            for f in 0..<48 {
                check(Vec2(affines[f*6+4], affines[f*6+5]).distance(to: motion(f/2)) < 0.001, "HTML matrix \(f)")
            }
            try html.write(to: output.appendingPathComponent("MotionTrack.html"), atomically: true, encoding: .utf8)
        }
        print("PASS checked model JSON + built-in prompt -> PreparedPlan -> review -> stale guard -> undo/redo -> pack -> 48 HTML samples")
        try await windows()
        try await markerRadii()
        try await occlusion()
        print("PASS \(checks) checks; fixture inputs are synthetic images, not a live video provider or iOS run")
    }
}

extension TrackingAcceptance {
    static func markerRadii() async throws {
        let start = checks
        var (p,source,target) = try project(count:2)
        for i in 0..<2 { p.assets[i].pngBase64 = try png("radii-\(i)") }
        let window = MotionTracking.Window(first:1,last:2)!
        let small = TrackingRadii(template:4,search:20)!, large = TrackingRadii(template:8,search:24)!
        let a = Vec2(0.046875,0.24), b = Vec2(0.625,0.64)
        for (r,s) in [(3,10),(10,20),(4,9),(9,25),(-1,16),(4,Int.max),(Int.min,16)] {
            check(TrackingRadii(template:r,search:s) == nil,"no radius clamping \(r)/\(s)")
        }
        check(TrackingRadii(width:128,height:100).label == "8/16" &&
              TrackingRadii(width:24,height:24).label == "4/10" &&
              TrackingRadii(width:448,height:448).label == "9/24","original automatic rules")
        let edge = small.bounds(x:6,y:24,width:128,height:100)
        check(edge?.x == (4...26) && edge?.y == (4...44),"candidate centres clipped, inclusive outer edge")
        check(large.bounds(x:6,y:24,width:128,height:100) == nil,"template never clipped")
        let trial = try MotionTracking.prepare(sourceID:source,targetID:target,seed:a,secondSeed:b,
                                               window:window,radii:[small,large],in:p)
        check(trial.measuredRadii == [small,large] && trial.samples.count == 2 && trial.samples.allSatisfy { $0.score > 0.999999 },
              "both independently measured at 20 pixels")
        let first = try TrackingFrame.decode(p.assets[0].pngBase64)
        let second = try TrackingFrame.decode(p.assets[1].pngBase64)
        var endpoint = try MotionMatcher(frame:first,seed:a,radii:small)
        let measured = try endpoint.locate(second,index:1,near:a)
        check(measured.point == Vec2(26.0/128,0.24),"bounded predicted search includes last centre")
        do {
            _ = try endpoint.locate(second,index:2,near:Vec2(3.0/128,0.24))
            fatalError("prediction centre outside full patch")
        } catch MotionTracking.Problem.continuity { check(true,"reject unsafe prediction before clipping") }
        func reject(_ radii:[TrackingRadii?], _ range:MotionTracking.Window?, _ reason:String) {
            var copy = p
            do {
                try MotionTracking.bake(sourceID:source,targetID:target,seed:a,secondSeed:b,window:range,radii:radii,in:&copy)
                fatalError("accepted \(reason) \(radii)")
            } catch {
                check(String(describing:error).hasPrefix(reason) && copy == p,"\(reason), no partial bake: \(error)")
            }
        }
        reject([small,large],nil,"radii")
        reject([small],window,"radii")
        reject([nil,nil],window,"radii")
        reject([nil,large],window,"seed")
        reject([large,small],window,"seed")
        reject([TrackingRadii(template:4,search:19),large],window,"lost")
        reject([small,nil],window,"lost")
        reject([small,small],window,"ambiguous")
        let prefix = "运动跟踪 序列 0.046875,0.24+0.625,0.64 到 星星"
        let prompt = prefix + " 半径4/20+8/24 范围1到2帧"
        let local = try await BuiltInPlannerService().plan(prompt:prompt,context:PlannerContext(project:p))
        let wire = try PlanParser.parse(#"{"actions":[{"preset":"track_motion","target":"星星","switchTo":"序列","shape":"follow","from":0.046875,"to":0.24,"moveX":0.625,"moveY":0.64,"side":"frames:1:2|r:4/20+8/24"}]}"#)
        check(local.actions == wire.actions && StudioActions.checkedModelPlan(wire,prompt:prompt) == wire,
              "literal coordinates and radii survive wire")
        let json = #"工具调用{"request":"\#(prompt)","actions":[{"preset":"track_motion","target":"星星","switchTo":"序列","shape":"follow","from":0.046875,"to":0.24,"moveX":0.625,"moveY":0.64,"side":"frames:1:2|r:4/20+8/24"}]}"#
        check(StudioBridge.literal(json)?.actions == wire.actions,"local tool JSON")
        check(StudioBridge.literal(json.replacingOccurrences(of:"|r:4/20+8/24",with:""))?.actions.isEmpty == true,
              "no dropped radii from literal batch")
        for bad in ["4/20","4/20+","4/20+8/24+自动","4/20+自动+","3/20+8/24","4/20+8/25",
                    "04/20+8/24","4/020+8/24","4/20+8/24.0","自动+自动","4/20++8/24"] {
            let request = prefix + " 半径" + bad + " 范围1到2帧"
            check(StudioProduction.windowCommand(request) == nil && StudioPhrases.plan(request)?.actions.isEmpty == true,
                  "bad literal \(bad)")
        }
        for side in ["","frames:1:2","frames:0:2|r:4/20+8/24","frames:1:2|r:8/24+4/20","frames:1:2|r:4/21+8/24",
                     "frames:1:2|r:4/20+auto","frames:1:2|r:4/20+8/24|r:4/20+8/24"] {
            var wrong = wire; wrong.actions[0].side = side
            check(StudioActions.checkedModelPlan(wrong,prompt:prompt).actions.isEmpty,"no substitution \(side)")
        }
        for text in [prefix+" 范围1到2帧",prefix+" 半径4/20+8/24",prompt+"；导出视频","不要"+prompt] {
            check(StudioActions.checkedModelPlan(wire,prompt:text).actions.isEmpty,"no added radii or effects")
        }
        let prepared = await PreparedPlan.prepareForEditor(local,project:p,at:0)
        let epoch = UUID()
        let review = StudioReview(prepared,original:p,epoch:epoch,revision:1,request:prompt,at:0,inChat:true,wasPlaying:false)!
        check(review.summary.joined().contains("1:4/20、2:8/24"),"review actual radii")
        var history = History()
        let applied = review.accept(current:p,time:0,epoch:epoch,revision:1,history:&history)!
        for f in 0..<4 {
            let time = p.frameClock.seconds(f)
            let expected = Vec2(f == 2 ? 20 : 0,0)
            let pose = Pose(project:applied,time:time)
            check(pose.layerTransform[target]!.apply(.zero).distance(to:expected) < 1e-6 &&
                  pose.activeChild[source] == p.layer(source)!.childIDs[f/2],"measured motion or exact rest \(f)")
        }
        let receipt = StudioReceipt(review,result:applied,revision:2)!
        let payload = try JSONSerialization.jsonObject(with:Data(receipt.json.utf8)) as! [String:Any]
        let stats = payload["trackingWindow"] as? [String:Int]
        check(stats?["requestedTemplateRadius1"] == 4 && stats?["requestedSearchRadius2"] == 24 &&
              !receipt.json.contains("0.046875") && !receipt.json.contains("星星"),"reviewed numeric inputs only")
        let reopened = try ProjectFile.decode(JSONEncoder().encode(applied))
        check(reopened == applied && reopened.assets == p.assets && history.undo(current:applied,time:0)?.0 == p,
              "reopen, preserve source and single undo")
        print("PASS \(checks-start) independent template/search tests")
    }

    /// More authored cuts than a whole-source analysis permits. The chosen
    /// opening frame is a hold; the preceding picture must not be measured.
    static func windows() async throws {
        let start = checks
        var (p,source,target) = try project()
        let si = p.layerIndex(source)!, ti = p.layerIndex(target)!
        try p.setFrameRate(numerator:24_000,denominator:1001)
        let clock = p.frameClock
        p.duration = clock.seconds(412)
        p.layers[si].anim.switchIndex.keys = (0..<206).map { i in
            Keyframe(time:clock.seconds(2*i),value:Double(i % 24),easing:.linear)
        }
        try ProjectFile.validate(p)
        let window = MotionTracking.Window(first:393,last:405)!
        let uv = Vec2(0.34375,0.56) // picture 4: (44,56) of 128×100
        let pivot = p.layers[ti].pivot
        check(MotionTracking.Window(first:0,last:43_199) != nil, "inclusive scan limit")
        for (a,b) in [(-1,2),(0,0),(1,0),(0,43_200),(Int.min,Int.max),(Int.max-1,Int.max)] {
            check(MotionTracking.Window(first:a,last:b) == nil,"invalid range \(a)...\(b)")
        }
        rejection(p,source,target,label:"whole sequence cannot bypass analysis cap",reason:"limit")
        let opening = try MotionTracking.previewPNG(sourceID:source,index:0,window:window,in:p)
        check(opening.base64EncodedString() == p.assets[4].pngBase64,"opens on held picture")
        for mode in MotionTracking.Mode.allCases {
            let output = mode == .stabilize ? source : target
            let preview = try MotionTracking.prepare(sourceID:source,targetID:output,seed:uv,mode:mode,window:window,in:p)
            check(preview.window == window && preview.samples.count == 7 && preview.keyCount == 15,"window cardinality")
            check(preview.project.assets == p.assets && preview.project.duration == p.duration,"no source duplication or stretch")
            check(preview.project.layer(source)?.anim.switchIndex == p.layers[si].anim.switchIndex,"selector unchanged")
            let channels = preview.project.layer(output)!.anim
            check(channels.x.keys.first?.time == clock.seconds(392) && channels.x.keys.last?.time == clock.seconds(406),
                  "guard ticks, not source indices")
            check(channels.x.value(at:clock.seconds(393).nextDown) == 0,"no pre-roll on incoming edge")
            for (i,s) in preview.samples.enumerated() {
                let png = try preview.previewPNG(at:i)
                check(s.time == clock.seconds(max(393,392+2*i)) && png.base64EncodedString() == p.assets[i+4].pngBase64,
                      "same first/held picture in preview, solver and scrubber")
            }
            for frame in 0..<412 {
                let time = clock.seconds(frame)
                guard (393...405).contains(frame) else {
                    check(channels.x.value(at:time) == 0 && channels.y.value(at:time) == 0,"rest outside \(frame)")
                    continue
                }
                let picture = (frame/2) % 24
                let pose = Pose(project:preview.project,time:time)
                let drawn = p.layers[si].childIDs[picture]
                check(pose.activeChild[source] == drawn, "rendered child \(frame)")
                let at = pivot + motion(picture)
                switch mode {
                case .follow:
                    check(pose.layerTransform[target]!.apply(pivot).distance(to:at-motion(4)) < 0.01,"relative \(frame)")
                case .pin:
                    check(pose.layerTransform[target]!.apply(pivot).distance(to:at) < 0.01,"absolute \(frame)")
                case .stabilize:
                    check(pose.layerTransform[drawn]!.apply(at).distance(to:pivot+motion(4)) < 0.01,"inverse \(frame)")
                }
            }
        }

        func refused(_ q:Project, _ range:MotionTracking.Window, _ message:String) {
            var copy = q
            do {
                try MotionTracking.bake(sourceID:source,targetID:target,seed:uv,mode:.pin,window:range,in:&copy)
                fatalError("accepted " + message)
            } catch { check(copy == q,"atomic rejection: " + message) }
        }
        refused(p,.init(first:392,last:393)!,"no change of exposure")
        refused(p,.init(first:0,last:361)!,"181 exposure cuts")
        refused(p,.init(first:405,last:412)!,"past duration")
        var q = p
        q.layers[si].anim.switchIndex.muted = true; refused(q,window,"muted source")
        q = p; q.layers[si].anim.switchIndex.keys[200].time = clock.seconds(395); refused(q,window,"unsorted keys")
        q = p; q.layers[si].anim.switchIndex.keys[200].time += 0.001; refused(q,window,"off grid")
        q = p; q.layers[si].visible = false; refused(q,window,"source eye")
        q = p; q.layers[4].visible = false; refused(q,window,"hidden measured child")
        q = p; q.layers[si].timelineBlock = TimelineBlock(gates:[
            .init(time:clock.seconds(395),shown:false),.init(time:clock.seconds(396),shown:true)])
        refused(q,window,"hidden hold between two measured cuts")
        q = p; q.layers[ti].anim.x.setKey(time:clock.seconds(1),value:18)
        refused(q,window,"existing channel even outside range")
        q = p; _ = try q.makeLayerReference(to:target); refused(q,window,"implicit propagation")
        q = p; q.assets[9].pngBase64 = "?"; refused(q,window,"bad selected PNG")
        q = p; q.assets[0].pngBase64 = "?"
        let sparse = try MotionTracking.prepare(sourceID:source,targetID:target,seed:uv,window:window,in:q)
        check(sparse.samples.count == 7,"does not decode excluded PNGs")

        let body = "跟踪贴附 序列 0.34375,0.56 到 星星"
        let prompt = body + " 范围393到405帧"
        let exact = try await BuiltInPlannerService().plan(prompt:prompt,context:PlannerContext(project:p))
        let wire = try PlanParser.parse(#"{"actions":[{"preset":"track_motion","target":"星星","switchTo":"序列","shape":"pin","from":0.34375,"to":0.56,"side":"frames:393:405"}]}"#)
        check(exact.actions == wire.actions && StudioActions.checkedModelPlan(wire,prompt:prompt) == wire,"exact wire")
        check(StudioToolScope(ids:["track_motion"],body:prompt).checked(wire).actions == wire.actions,"selected tool")
        for value in ["","frames:0:405","frames:393:406","frames::405","frames:393:405:406","frames:405:393","frames:0393:405"] {
            var wrong = wire; wrong.actions[0].side = value
            check(StudioActions.checkedModelPlan(wrong,prompt:prompt).actions.isEmpty,"changed range \(value)")
        }
        for bad in [body,"不要"+prompt,prompt+"；导出 MP4",body+" 范围393到393帧",
                    body+" 范围0到43200帧",body+" 范围393到405.5帧",body+" 范围0到1帧",
                    prompt.replacingOccurrences(of:"0.56",with:"0.52"),prompt.replacingOccurrences(of:"星星",with:"其他")] {
            check(StudioActions.checkedModelPlan(wire,prompt:bad).actions.isEmpty,"exact input only: \(bad)")
        }
        var wrong = wire; wrong.actions.append(ActionSpec())
        check(StudioActions.checkedModelPlan(wrong,prompt:prompt).actions.isEmpty,"standalone")
        wrong = wire; wrong.clearFirst = true
        check(StudioActions.checkedModelPlan(wrong,prompt:prompt).actions.isEmpty,"no clear")
        let prepared = await PreparedPlan.prepareForEditor(wire,project:p,at:1)
        let id = UUID()
        let review = StudioReview(prepared,original:p,epoch:id,revision:5,request:prompt,at:1,inChat:true,wasPlaying:false)!
        check(review.initialTime == clock.seconds(399) && review.summary.joined().contains(window.label) &&
              review.summary.joined().contains("每通道 15 键"),"measured midpoint and receipt")
        var history = History()
        check(review.accept(current:p,time:1,epoch:id,revision:6,history:&history) == nil,"stale")
        let committed = review.accept(current:p,time:1,epoch:id,revision:5,history:&history)!
        let receipt = StudioReceipt(review,result:committed,revision:6)!
        let json = try JSONSerialization.jsonObject(with:Data(receipt.json.utf8)) as! [String:Any]
        let stats = json["trackingWindow"] as? [String:Int]
        check(stats?["firstFrame"] == 393 && stats?["lastFrameInclusive"] == 405 &&
              stats?["keysPerChannel"] == 15 && stats?["rateDenominator"] == 1001 &&
              !receipt.hint.contains("393") && !receipt.json.contains("星星"),"numeric local receipt only")
        var changed = committed; changed.duration += 1
        check(MotionTracking.windowReadback(window,targetID:target,pair:false,before:p,after:changed) == nil,
              "no witness for unrelated change")
        changed = committed; changed.layers[ti].anim.x.keys[0].easing = .linear
        check(MotionTracking.windowReadback(window,targetID:target,pair:false,before:p,after:changed) == nil,
              "no witness for leaking boundary")
        let decoded = try ProjectFile.decode(JSONEncoder().encode(committed))
        check(decoded == committed && history.undo(current:committed,time:1)?.0 == p,"reopen and undo")
        try await mountedWindow()
        print("PASS \(checks-start) tracking window checks: held start, restore, rational clocks, mounted reverse loop, exact Agent and refusal")
    }

    static func manualReseed() async throws {
        var (p,source,target) = try project()
        for i in 6..<24 { p.assets[i].pngBase64 = try png("changed\(i)") }
        let window = MotionTracking.Window(first:0,last:47)!
        let point = MotionTracking.Reseed(frame:12,uv:Vec2(0.390625,0.56))!
        let picture = try MotionTracking.reseedPNG(sourceID:source,frame:12,window:window,in:p)
        check(picture.base64EncodedString() == p.assets[6].pngBase64,"exact replacement picture")
        let old = try? MotionTracking.prepare(sourceID:source,targetID:target,seed:seed,window:window,in:p)
        check(old == nil,"unassisted tracking loses changed appearance")
        for mode in MotionTracking.Mode.allCases {
            let id = mode == .stabilize ? source : target
            let trial = try MotionTracking.prepare(sourceID:source,targetID:id,seed:seed,mode:mode,
                                                    window:window,reseed:point,in:p)
            check(trial.samples.filter(\.manual).count == 1 && trial.samples[6].manual &&
                  trial.samples[6].score == -1 && trial.samples[7].score > 0.99,"one explicit sample, next confirmed")
            let tracks = trial.project.layer(id)!.anim
            var altered = trial.project
            let row = altered.layerIndex(id)!
            altered.layers[row].anim.x.keys[12].value += 0.5
            check(!MotionTracking.matchesReseed(point,sourceID:source,targetID:id,seed:seed,mode:mode,in:altered),
                  "reject a changed destination despite intact violet label")
            for channel in [tracks.x,tracks.y] {
                check(channel.keys.filter { $0.editorialLabel == .violet }.map(\.time) == [0.5],"only onset marked")
                check(channel.keys[11].easing == .segmentStep,"no subframe leakage")
            }
            for (i,sample) in trial.samples.enumerated() {
                let delta = Vec2(tracks.x.value(at:sample.time),tracks.y.value(at:sample.time))
                let expected = motion(i) * (mode == .stabilize ? -1.0 : 1.0)
                check(delta.distance(to:expected) < 0.001,"continuous origin \(mode) \(i)")
            }
        }
        for frame in [1,13,46,47,48,Int.max] {
            let bad = MotionTracking.Reseed(frame:frame,uv:point.uv)!
            let rejected = try? MotionTracking.prepare(sourceID:source,targetID:target,seed:seed,
                                                        window:window,reseed:bad,in:p)
            check(rejected == nil,"invalid hold/endpoint \(frame)")
        }
        var failed = p; failed.assets[7].pngBase64 = try png("flat")
        let unconfirmed = try? MotionTracking.prepare(sourceID:source,targetID:target,seed:seed,window:window,reseed:point,in:failed)
        check(unconfirmed == nil && failed.layer(target)!.anim.x.isEmpty,"no partial write on lost confirmation")
        let body = "运动跟踪 序列 0.25,0.48 到 星星"
        let prompt = body + " 半径8/16 重选第12帧 0.390625,0.56 范围0到47帧"
        let plan = try await BuiltInPlannerService().plan(prompt:prompt,context:PlannerContext(project:p))
        check(plan.actions.count == 1 && plan.actions[0].side == "frames:0:47|r:8/16|s:12:0.390625:0.56","reseed grammar")
        for suffix in ["", "|s:11:0.390625:0.56", "|s:12:0.4:0.56", "|s:12:0.390625:0.56|s:13:0.3:0.5"] {
            var wrong = plan; wrong.actions[0].side = "frames:0:47|r:8/16" + suffix
            check(StudioActions.checkedModelPlan(wrong,prompt:prompt).actions.isEmpty,"no anchor substitution \(suffix)")
        }
        for bad in [body+" 遮挡补间最多2张", "运动跟踪 序列 0.25,0.48+0.6,0.5 到 星星"] {
            check(StudioProduction.windowCommand(bad+" 重选第12帧 0.390625,0.56 范围0到47帧") == nil,"no mixed recovery")
        }
        let edit = await PreparedPlan.prepareForEditor(plan,project:p,at:0)
        let epoch = UUID()
        let review = StudioReview(edit,original:p,epoch:epoch,revision:1,request:prompt,at:0,inChat:true,wasPlaying:false)!
        check(review.initialTime == 0.5 && review.summary.joined().contains("紫色键"),"review at manual cut")
        var history = History()
        let committed = review.accept(current:p,time:0,epoch:epoch,revision:1,history:&history)!
        let receipt = StudioReceipt(review,result:committed,revision:2)!
        let reopened = try ProjectFile.decode(JSONEncoder().encode(committed))
        check(receipt.json.contains("reseedFrame") && !receipt.json.contains("0.390625") &&
              reopened == committed && history.undo(current:committed,time:0)?.0 == p,"recoverable edit, redacted receipt")
    }

    static func mountedWindow() async throws {
        var (movie,id,target) = try project()
        try PortableMedia.identifyVideo(id,in:&movie,fps:24,hold:2,stamp:nil,originFrame:9)
        try movie.setFrameRate(numerator:30_000,denominator:1001)
        let clock = movie.frameClock
        movie.duration = clock.seconds(45_040)
        let i = movie.layerIndex(id)!
        movie.layers[i].stageLane = .video(span:.init(start:clock.seconds(4),end:clock.seconds(45_032)),
            playback:.init(loop:true,window:.init(first:2,last:9,reverse:true)))
        try ProjectFile.validate(movie)
        check(MotionTracking.frameExtent(movie.layers[i],in:movie) == (4...45_031),"exclusive movie end")
        rejection(movie,id,target,label:"unbounded movie remains disallowed",reason:"duration")
        let window = MotionTracking.Window(first:45_001,last:45_016)!
        let uv = Vec2(0.4609375,0.50)
        let trial = try MotionTracking.prepare(sourceID:id,targetID:target,seed:uv,mode:.pin,window:window,in:movie)
        let ticks = [45_001,45_002,45_004,45_007,45_009,45_012,45_014]
        check(trial.samples.map(\.time) == ticks.map { clock.seconds($0) },"reverse loop cut order")
        let pivot = movie.layer(target)!.pivot
        for frame in 45_000...45_017 {
            let time = clock.seconds(frame)
            let reverse = 9 - (((frame-4)*24*1001) / (30_000*2)) % 8
            let pose = Pose(project:trial.project,time:time)
            check(pose.activeChild[id] == movie.layers[i].childIDs[reverse],"independent movie oracle \(frame)")
            let expected = (45_001...45_016).contains(frame) ? pivot + motion(reverse) : pivot
            check(pose.layerTransform[target]!.apply(pivot).distance(to:expected) < 0.01,"reverse registration \(frame)")
        }
        for range in [MotionTracking.Window(first:3,last:8)!,MotionTracking.Window(first:45_024,last:45_032)!] {
            let rejected = try? MotionTracking.previewPNG(sourceID:id,index:0,window:range,in:movie)
            check(rejected == nil, "no clamping to video span")
        }
        let prompt = "跟踪贴附 序列 0.4609375,0.5 到 星星 范围45001到45016帧"
        let plan = StudioPhrases.plan(prompt)!
        let late = clock.seconds(44_990)
        let staged = await PreparedPlan.prepareForEditor(plan,project:movie,at:late)
        let preview = StudioReview(staged,original:movie,epoch:UUID(),revision:1,request:prompt,at:late,inChat:true,wasPlaying:false)
        check(preview?.initialTime == clock.seconds(45_009) && preview?.proposed.duration == movie.duration,"late-playhead range review")
    }
}
