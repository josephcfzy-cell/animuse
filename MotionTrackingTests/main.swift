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
        try await occlusion()
        print("PASS \(checks) checks; fixture inputs are synthetic images, not a live video provider or iOS run")
    }
}
