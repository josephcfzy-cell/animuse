import Foundation

/// Reads only in-project PNG assets, not filenames, external URLs or model-generated
/// tracks. Analysis and publication are separate so failures cannot leave a partial path.
enum MotionTracking {
    static let limit = 180
    static let markerLimit = 32
    static let recoveryLimit = 8
    enum Mode: String, CaseIterable {
        case follow, pin, stabilize
        var title: String {
            switch self {
            case .follow: return "跟随位移"
            case .pin: return "锚点贴合"
            case .stabilize: return "稳定参考层"
            }
        }
    }

    enum Problem: LocalizedError {
        case inconsistent(Int)
        case source, duration, image, target, limit, seed, flat, lost(Int), ambiguous(Int), size, driver, changed, baseline, transforms, recoveryRange, continuity(Int)
        var errorDescription: String? {
            switch self {
            case .inconsistent(let i): return "第 \(i+1) 张的多点运动不一致。请在同一刚体上选取分离的特征，或缩短片段。没有写入。"
            case .source: return "请选择从第 0 帧起的图片序列，或有有效片段区间的视频轨，不能已变换。"
            case .duration: return "曝光需要落在工程帧格内，时间不能重叠或超出工程。"
            case .image: return "无法分析这张图片。需完整、尺寸适中的 PNG，分析后短边至少 24 像素。"
            case .target: return "请选择顶层未绑骨、未设 X/Y 动画的图像、文字或矢量层，与参考素材使用相同景深。"
            case .limit: return "每次可跟踪 2–180 个曝光切点，序列编码数据总计不超过 192 MiB。"
            case .seed: return "请在首帧内选择纹理清晰、稍远离边缘的位置。"
            case .flat: return "所选区域缺少细节。请点选有纹理的角点或图案。"
            case .lost(let i): return "第 \(i+1) 张失去目标，可能遮挡、出画或移动过快。未写入，可换点重试。"
            case .ambiguous(let i): return "第 \(i+1) 张存在多个相似位置。请改选独特图案，避免重复纹理。"
            case .recoveryRange: return "每段最多补间 1–8 张曝光；选择 0 可关闭。"
            case .continuity(let i): return "第 \(i+1) 张附近无法可靠重连。请检查前后两张清晰画面、移动方向与遮挡长度。未写入。"
            case .size: return "参考图像尺寸不一致，请统一分辨率。"
            case .driver: return "参考或目标已有动作、智能骨骼或工程引用控制，不能安全写入。"
            case .baseline: return "两点距离过近、比例突变或互换位置。请在同一刚体上选择分开的两个特征。"
            case .transforms: return "双点跟踪需要目标的旋转和缩放通道为空。"
            case .changed: return "工程已更改，请重新分析。"
            }
        }
    }

    struct Sample {
        let time: Double
        let uv: Vec2
        let score: Double
        let point: Vec2
        let secondUV: Vec2?
        let secondPoint: Vec2?
        // A zero score indicates an estimate; it must never be presented as
        // an image match. Retain separate anchor provenance for pair tracking.
        let firstEstimated: Bool
        let secondEstimated: Bool
        var extraUV: [Vec2] = []
        var extraEstimates: [Bool] = []
        var fitError: Double = 0
        var excluded: Int? = nil
        var estimated: Bool { excluded != nil || firstEstimated || secondEstimated || extraEstimates.contains(true) }
        var estimateLabel: String {
            if !extraUV.isEmpty {
                let flags = [firstEstimated,secondEstimated] + extraEstimates
                let slots = flags.indices.filter { flags[$0] }.map { String($0+1) }
                let estimates = slots.isEmpty ? "" : "补间点 " + slots.joined(separator:"、")
                if let excluded { return "排除第 \(excluded+1) 点 " + estimates }
                return slots.isEmpty ? "实测" : estimates
            }
            if firstEstimated && secondEstimated { return "两点补间" }
            if secondEstimated { return "第二点补间" }
            return firstEstimated ? "第一点补间" : "实测"
        }
    }
    struct Preview {
        let project: Project
        let samples: [Sample]
        let targetID: UUID
        let keyCount: Int
        var estimateReport: String {
            let indices = samples.indices.filter { samples[$0].estimated }
            if indices.isEmpty { return "无补间" }
            var ranges = [ClosedRange<Int>]()
            for i in indices {
                if let last = ranges.last, last.upperBound+1 == i {
                    ranges[ranges.count-1] = last.lowerBound...i
                } else { ranges.append(i...i) }
            }
            let list = ranges.prefix(6).map { run in
                run.count == 1 ? "\(run.lowerBound+1)" : "\(run.lowerBound+1)–\(run.upperBound+1)"
            }.joined(separator:"、") + (ranges.count > 6 ? "…" : "")
            return "补间 \(indices.count) 张（第 \(list) 张）· 橙色键为估计值"
        }
    }

    static func isSequence(_ layer: Layer) -> Bool {
        layer.kind == .switchLayer && layer.tags.contains("sequence") && layer.childIDs.count >= 2
    }

    static func targetCandidate(_ layer: Layer) -> Bool {
        layer.parentID == nil && layer.boundBoneIDs.isEmpty &&
        [.image, .vector, .text].contains(layer.kind) &&
        layer.anim.x == Track() && layer.anim.y == Track() &&
        !layer.tags.contains(where: { $0.hasPrefix("animuse:linked:") }) &&
        abs(layer.pivot.x) <= 1_000_000 && abs(layer.pivot.y) <= 1_000_000
    }

    // Keep local times, including holds, from the actual switch curve rather than
    // assuming that asset order, file naming, or a nominal 30 Hz clock is correct.
    private static func exposures(_ id: UUID, in p: Project) throws -> [(time: Double, png: String)] {
        guard let root = p.layer(id), isSequence(root), root.parentID == nil,
              (1...240).contains(p.fps), p.duration.isFinite, p.duration > 0, p.duration <= 86_400,
              root.boundBoneIDs.isEmpty, staticTransform(root), root.anim.switchIndex.isDiscrete,
              root.anim.switchIndex.modifier == nil,
              root.bounds.width > 0, root.bounds.height > 0,
              [root.bounds.minX, root.bounds.minY, root.bounds.maxX, root.bounds.maxY].allSatisfy({ abs($0) <= 1_000_000 })
        else { throw Problem.source }
        let keys = root.anim.switchIndex.keys
        guard (2...limit).contains(keys.count), root.childIDs.count <= 16_384 else { throw Problem.limit }
        guard keys[0].time == 0, root.anim.switchIndex.defaultValue == keys[0].value else { throw Problem.source }
        var result = [(Double,String)](), last = -1, total = 0
        var visible = [(time:Double,value:Double)]()
        if case .video(let span,let play) = root.stageLane {
            // Track the pictures that actually reach the timeline. The switch
            // keys use source seconds; a slip, reverse, loop, speed change or
            // ripple must not be mistaken for a sequence starting at zero.
            guard span.valid, let m = root.mediaSamples, (try? m.validate()) != nil,
                  play.clock?.valid != false,
                  let first = Int(exactly:ceil(span.start*p.frameRate-1e-8)),
                  let stop = Int(exactly:ceil(min(span.end,p.duration)*p.frameRate-1e-8)),
                  first >= 0, stop > first, stop-first <= 43_200 else { throw Problem.duration }
            for frame in first..<stop {
                if frame.isMultiple(of:128) { try Task.checkCancellation() }
                let t = p.frameClock.seconds(frame)
                guard span.contains(t) else { continue }
                let value = root.anim.switchIndex.value(at:root.stageSwitchTime(at:t))
                if visible.last?.value == value { continue }
                guard visible.count < limit else { throw Problem.limit }
                visible.append((t,value))
            }
            guard visible.count > 1 else { throw Problem.limit }
        } else {
            visible = keys.map { ($0.time,$0.value) }
        }
        for key in visible {
            let pos = key.time * p.frameRate
            guard key.time >= 0, key.time < p.duration, let frame = Int(exactly: pos.rounded()),
                  frame > last, abs(pos - Double(frame)) < 1e-6 else { throw Problem.duration }
            last = frame
            guard let n = Int(exactly: key.value), root.childIDs.indices.contains(n),
                  let child = p.layer(root.childIDs[n]), child.kind == .image, child.parentID == id,
                  child.bounds == root.bounds, child.boundBoneIDs.isEmpty, staticTransform(child),
                  (child.planeDistance == nil || child.planeDistance == root.planeDistance),
                  let assetID = child.assetID, let asset = p.assets.first(where: { $0.id == assetID }) else {
                throw Problem.source
            }
            guard asset.pngBase64.utf8.count <= 12 * 1024 * 1024 else { throw Problem.image }
            total += asset.pngBase64.utf8.count
            guard total <= 192 * 1024 * 1024 else { throw Problem.limit }
            result.append((key.time,asset.pngBase64))
        }
        return result
    }

    /// Share exactly the movie trim/rate/reverse and source checks with
    /// offline facial retargeting; never infer timing from asset order.
    static func faceExposures(_ id:UUID, in p:Project) throws -> [(time:Double,png:String)] {
        guard let source = p.layer(id), !source.anim.switchIndex.isMuted else { throw Problem.source }
        try validateDrivers(source:source, target:source, in:p)
        return try exposures(id, in:p)
    }

    private static func staticTransform(_ layer: Layer) -> Bool {
        let a = layer.anim
        return a.x == Track() && a.y == Track() && a.rotation == Track() &&
               a.scaleX == Track(defaultValue: 1) && a.scaleY == Track(defaultValue: 1)
    }

    static func previewPNG(sourceID: UUID, index: Int, in p: Project) throws -> Data {
        let all = try exposures(sourceID, in: p)
        guard all.indices.contains(index) else { throw Problem.source }
        return try TrackingFrame.pngData(all[index].png)
    }

    private static func validateDrivers(source: Layer, target: Layer, in p: Project) throws {
        let ids = Set(source.childIDs + [source.id,target.id])
        guard p.layers.filter({ ids.contains($0.id) }).count == ids.count,
              !p.layers.contains(where: { ids.contains($0.id) && $0.tags.contains(where: { $0.hasPrefix("animuse:linked:") }) }),
              !p.smartBoneList.contains(where: { driver in
                  driver.enabled && driver.targets.contains { ids.contains($0.targetID) }
              }) else { throw Problem.driver }
        func interferes(_ clips: [ActionClip], _ placements: [ActionInstance]) -> Bool {
            let playing = Set(placements.filter { !$0.muted && $0.weight > 0 }.map(\.clipID))
            return clips.contains { clip in
                playing.contains(clip.id) && clip.layers.contains { ids.contains($0.key) && !$0.value.isEmpty }
            }
        }
        guard !interferes(p.actionList, p.actionInstanceList),
              !p.linkedSceneList.contains(where: { link in
                  guard let a = link.actionPlayback else { return false }
                  return interferes(a.clips, a.instances)
              }) else { throw Problem.driver }
    }

    /// Each anchor has its own confidence and gaps. An occluded second
    /// marker must not overwrite a still-visible first anchor. Lost positions
    /// stay unknown until both sides and the next measured sample agree.
    private struct Trace {
        struct Mark {
            let uv: Vec2
            let score: Double
            var estimated: Bool { score == 0 }
        }
        let seed: Vec2
        let maxGap: Int
        private var matcher: MotionMatcher?
        private var gap = 0
        private var awaitingConfirmation = false
        private var closingVelocity = Vec2.zero
        private(set) var marks = [Mark]()

        init(seed: Vec2, maxGap: Int) {
            self.seed = seed
            self.maxGap = maxGap
        }

        mutating func consume(_ image: TrackingFrame, at i: Int, times: [Double]) throws {
            guard var running = matcher else {
                matcher = try MotionMatcher(frame:image,seed:seed)
                marks.append(Mark(uv:seed,score:1))
                return
            }
            let left = marks.count-1
            let origin = marks[left].uv
            func pixels(_ d: Vec2) -> Double {
                Vec2(d.x*Double(image.width),d.y*Double(image.height)).length
            }
            var prediction: Vec2?
            if gap > 0 {
                let span = times[i]-times[left]
                guard span <= 1.0 + 1e-8 else { throw Problem.continuity(i) }
                let ratio = span / (times[left]-times[left-1])
                prediction = origin + (origin-marks[left-1].uv) * ratio
            }
            let next: (point: Vec2, score: Double)
            do {
                next = try running.locate(image,index:i,near:prediction)
            } catch Problem.lost {
                // Only an unambiguous absence may trigger recovery. Never
                // repair an unreadable frame, ambiguity or an unsupported cut.
                guard maxGap > 0 else { throw Problem.lost(i) }
                guard gap < maxGap, !awaitingConfirmation, left > 0,
                      marks[left].score >= 0.85, marks[left-1].score >= 0.85,
                      i+2 < times.count else { throw Problem.continuity(i) }
                gap += 1
                return
            }
            if awaitingConfirmation {
                let expected = origin + closingVelocity * (times[i]-times[left])
                guard next.score >= 0.85, pixels(next.point-expected) <= 4 else {
                    throw Problem.continuity(i)
                }
                awaitingConfirmation = false
            }
            if let prediction {
                // Verify the forward prediction in analysis pixels, then
                // interpolate from the two actual measurements using *time*,
                // not the ordinal of the exposure (retiming/holds matter).
                let span = times[i]-times[left]
                let delta = next.point-origin
                guard next.score >= 0.90, pixels(next.point-prediction) <= min(10,3+1.5*Double(gap)) else {
                    throw Problem.continuity(i)
                }
                closingVelocity = delta * (1/span)
                awaitingConfirmation = true
                for j in (left+1)..<i {
                    marks.append(Mark(uv:origin + delta * ((times[j]-times[left])/span),score:0))
                }
                gap = 0
            }
            marks.append(Mark(uv:next.point,score:next.score))
            matcher = running
        }

        func finish(_ count: Int) throws {
            guard marks.count == count, gap == 0, !awaitingConfirmation else { throw Problem.continuity(count-1) }
        }
    }

    /// Least-squares direct similarity in document units, with confidence
    /// weights. Residuals are checked separately in analysis pixels so unequal
    /// artwork aspect and source resolution do not hide a bad marker.
    struct Fit {
        let source: Vec2, destination: Vec2
        let angle: Double, scale: Double, worst: Double
        var excluded:Int? = nil
    }
    static func similarity(_ base:[Vec2], _ current:[Vec2], weights:[Double],
                           pixels:Vec2, at frame:Int) throws -> Fit {
        guard (3...markerLimit).contains(base.count), current.count == base.count, weights.count == base.count,
              weights.allSatisfy({ (0.01...1).contains($0) }),
              pixels.x > 0, pixels.y > 0 else { throw Problem.baseline }
        let total = weights.reduce(0,+)
        func center(_ v:[Vec2]) -> Vec2 {
            var sum = Vec2.zero
            for i in v.indices { sum += v[i] * weights[i] }
            return sum / total
        }
        let u = center(base), v = center(current)
        var cosine = 0.0, sine = 0.0, energy = 0.0
        for i in base.indices {
            let a = base[i]-u, b = current[i]-v
            energy += weights[i] * a.dot(a)
            cosine += weights[i] * a.dot(b)
            sine += weights[i] * (a.x*b.y - a.y*b.x)
        }
        guard energy > 1e-10 else { throw Problem.baseline }
        let angle = atan2(sine,cosine), scale = hypot(cosine,sine)/energy
        guard (0.2...5).contains(scale) else { throw Problem.baseline }
        var worst = 0.0
        for i in base.indices {
            let d = v + (base[i]-u).rotated(by:angle)*scale - current[i]
            let error = hypot(d.x*pixels.x,d.y*pixels.y)
            guard error.isFinite, error <= 3.5 else { throw Problem.inconsistent(frame) }
            worst = max(worst,error)
        }
        return Fit(source:u,destination:v,angle:angle,scale:scale,worst:worst)
    }

    /// Retain all anchors by default. Only an explicit opt-in with at least
    /// four observations can omit a single uniquely inconsistent match.
    static func consensus(_ base:[Vec2],_ current:[Vec2],weights:[Double],pixels:Vec2,at frame:Int) throws -> Fit {
        guard (4...markerLimit).contains(base.count), current.count == base.count, weights.count == base.count,
              pixels.x > 0, pixels.y > 0, weights.allSatisfy({ (0.01...1).contains($0) }) else { throw Problem.baseline }
        if let full = try? similarity(base,current,weights:weights,pixels:pixels,at:frame) { return full }
        var candidate:Fit?
        for omit in base.indices {
            let keep = base.indices.filter { $0 != omit }
            guard var fit = try? similarity(keep.map { base[$0] },keep.map { current[$0] },
                                            weights:keep.map { weights[$0] },pixels:pixels,at:frame),
                  fit.worst <= 2 else { continue }
            let e = fit.destination + (base[omit]-fit.source).rotated(by:fit.angle)*fit.scale - current[omit]
            let d = hypot(e.x*pixels.x,e.y*pixels.y)
            guard d.isFinite, d >= 7 else { continue }
            guard candidate == nil else { throw Problem.inconsistent(frame) }
            fit.excluded = omit
            candidate = fit
        }
        guard let candidate else { throw Problem.inconsistent(frame) }
        return candidate
    }

    static func prepare(sourceID: UUID, targetID: UUID, seed: Vec2, mode: Mode = .follow,
                        secondSeed: Vec2? = nil, maxGap: Int = 0,
                        extraSeeds:[Vec2] = [], rejectOne:Bool = false, in p: Project) throws -> Preview {
        guard !rejectOne || extraSeeds.count >= 2 else { throw Problem.seed }
        guard extraSeeds.count <= markerLimit-2, extraSeeds.isEmpty || secondSeed != nil else { throw Problem.seed }
        let seeds = [seed] + (secondSeed.map { [$0] } ?? []) + extraSeeds
        guard seeds.allSatisfy({ $0.x > 0 && $0.y > 0 && $0.x < 1 && $0.y < 1 }) else { throw Problem.seed }
        var additional = extraSeeds.map { Trace(seed:$0,maxGap:maxGap) }
        guard (0...recoveryLimit).contains(maxGap) else { throw Problem.recoveryRange }
        guard let source = p.layer(sourceID), source.childIDs.count <= 16_384 else { throw Problem.source }
        guard let index = p.layerIndex(targetID) else { throw Problem.target }
        let target = p.layers[index]
        if mode == .stabilize {
            guard targetID == sourceID else { throw Problem.target }
        } else {
            guard sourceID != targetID, targetCandidate(target),
                  (source.planeDistance ?? MultiplaneCamera.reference) == (target.planeDistance ?? MultiplaneCamera.reference)
            else { throw Problem.target }
        }
        let frames = try exposures(sourceID, in: p)
        try validateDrivers(source: source, target: target, in: p)
        guard secondSeed == nil || staticTransform(target) else { throw Problem.transforms }
        var primary = Trace(seed:seed,maxGap:maxGap)
        var secondary = secondSeed.map { Trace(seed:$0,maxGap:maxGap) }
        var samples = [Sample]()
        let times = frames.map(\.time)
        var imageSize = Vec2.zero
        for (i, frame) in frames.enumerated() {
            try Task.checkCancellation()
            let image = try TrackingFrame.decode(frame.png)
            if i == 0 { imageSize = Vec2(Double(image.width),Double(image.height)) }
            try primary.consume(image,at:i,times:times)
            try secondary?.consume(image,at:i,times:times)
            for j in additional.indices {
                try Task.checkCancellation()
                try additional[j].consume(image,at:i,times:times)
            }
        }
        try primary.finish(times.count)
        try secondary?.finish(times.count)
        for j in additional.indices { try additional[j].finish(times.count) }
        let b = source.bounds
        func world(_ q: Vec2) -> Vec2 { Vec2(b.minX + q.x*b.width, b.minY + q.y*b.height) }
        var fits = [Fit]()
        let original = seeds.map(world)
        for (i,t) in times.enumerated() {
            let a = primary.marks[i], other = secondary?.marks[i]
            if let end = other?.uv {
                guard Vec2((a.uv.x-end.x)*imageSize.x,(a.uv.y-end.y)*imageSize.y).length >= 12
                else { throw Problem.baseline }
            }
            let more = additional.map { $0.marks[i] }
            var score = min(a.score,other?.score ?? 1)
            if let other, !more.isEmpty {
                let marks = [a,other] + more
                // A collapsed baseline is unreliable even when the fitted
                // transform happens to have a small average error.
                for j in marks.indices {
                    score = min(score,marks[j].score)
                    for k in 0..<j {
                        let d = marks[j].uv - marks[k].uv
                        guard hypot(d.x*imageSize.x,d.y*imageSize.y) >= 12 else { throw Problem.baseline }
                    }
                }
                let weights = marks.map { $0.estimated ? 0.1 : max(0.25,min(1.0,$0.score)) }
                let pixels = Vec2(imageSize.x/b.width,imageSize.y/b.height)
                let current = marks.map { world($0.uv) }
                if rejectOne { fits.append(try consensus(original,current,weights:weights,pixels:pixels,at:i)) }
                else { fits.append(try similarity(original,current,weights:weights,pixels:pixels,at:i)) }
            }
            samples.append(Sample(time:t,uv:a.uv,score:score,point:world(a.uv),
                                  secondUV:other?.uv,secondPoint:other.map { world($0.uv) },
                                  firstEstimated:a.estimated,secondEstimated:other?.estimated ?? false,
                                  extraUV:more.map(\.uv),extraEstimates:more.map(\.estimated),
                                  fitError:fits.last?.worst ?? 0,excluded:fits.last?.excluded))
        }
        guard let first = samples.first else { throw Problem.source }
        var x = [Keyframe](), y = [Keyframe](), rotations = [Keyframe]()
        var scalesX = [Keyframe](), scalesY = [Keyframe]()
        var previous = 0.0
        let fps = p.frameRate
        for (i,s) in samples.enumerated() {
            let delta: Vec2
            var turn = 0.0, scale = 1.0
            var pivot0 = first.point, pivot1 = s.point
            if !fits.isEmpty {
                let fit = fits[i]
                let step = Angle.normalize(fit.angle - previous)
                guard abs(step) < .pi * 2 / 3 else { throw Problem.baseline }
                turn = previous + step; previous = turn; scale = fit.scale
                pivot0 = fit.source; pivot1 = fit.destination
            } else if let ref = first.secondPoint, let end = s.secondPoint {
                // The unique positive-scale similarity taking the two original
                // anchors to their new positions. Unwrap crossing ±180°.
                let base = ref - first.point, now = end - s.point
                guard base.length > 1e-5 else { throw Problem.baseline }
                scale = now.length / base.length
                let step = Angle.normalize(now.angle - base.angle - previous)
                guard (0.2...5).contains(scale), abs(step) < .pi * 2 / 3 else { throw Problem.baseline }
                turn = previous + step; previous = turn
            }
            switch mode {
            case .follow:
                delta = pivot1 + (target.pivot - pivot0).rotated(by: turn) * scale - target.pivot
            case .pin:
                // The discarded primary measurement cannot determine position.
                let point = s.excluded == 0 ? pivot1 + (first.point-pivot0).rotated(by:turn)*scale : s.point
                delta = point - target.pivot
            case .stabilize:
                // Apply the inverse to the source itself; compensate for rotation
                // around the actual layer pivot rather than the reference origin.
                turn = -turn; scale = 1 / scale
                delta = pivot0 - target.pivot - (pivot1 - target.pivot).rotated(by: turn) * scale
            }
            // Authored linear X/Y keys, not a hidden effect. Hold until the last
            // project frame of each source exposure so overlays never lead it.
            func append(_ time: Double) {
                func key(_ value: Double) -> Keyframe {
                    var result = Keyframe(time:time,value:value,easing:.linear)
                    if s.estimated { result.editorialLabel = .orange }
                    return result
                }
                x.append(key(delta.x)); y.append(key(delta.y))
                if secondSeed != nil {
                    rotations.append(key(turn*Angle.rad2deg))
                    scalesX.append(key(scale)); scalesY.append(key(scale))
                }
            }
            append(s.time)
            if i + 1 < samples.count {
                let lastHeld = ((samples[i+1].time * fps).rounded() - 1) / fps
                if lastHeld > s.time + 1e-8 { append(lastHeld) }
            }
        }
        try Task.checkCancellation()
        var draft = p
        draft.layers[index].anim.x.keys = x
        draft.layers[index].anim.y.keys = y
        if secondSeed != nil {
            draft.layers[index].anim.rotation.keys = rotations
            draft.layers[index].anim.scaleX.keys = scalesX
            draft.layers[index].anim.scaleY.keys = scalesY
        }
        return Preview(project: draft, samples: samples, targetID: targetID, keyCount: x.count)
    }

    /// The model and the UI use the same calibrated, all-or-nothing solver.
    @discardableResult static func bake(sourceID: UUID, targetID: UUID, seed: Vec2,
                                        mode: Mode = .follow, secondSeed: Vec2? = nil, maxGap: Int = 0,
                                        extraSeeds: [Vec2] = [], in p: inout Project) throws -> Int {
        let trial = try prepare(sourceID: sourceID, targetID: targetID, seed: seed, mode: mode, secondSeed: secondSeed, maxGap: maxGap, extraSeeds: extraSeeds, in: p)
        p = trial.project
        return trial.samples.count
    }
}

/// Reference media is sampled at the exact project-frame clock. Importing a
/// 30 fps movie into a 24 fps shot must not stretch it by 25%.
struct ReferenceVideoClock {
    let fps: Int
    let hold: Int
    let count: Int
    let truncated: Bool

    init?(duration: Double, fps: Int, hold: Int, limit: Int, denominator: Int? = nil) {
        guard duration.isFinite, duration > 0, (1...240).contains(fps),
              (1...240).contains(hold), (1...MotionTracking.limit).contains(limit) else { return nil }
        let total = ceil(duration * FrameClock(nominal:fps,denominator:denominator).rate / Double(hold) - 1e-8)
        self.fps = fps; self.hold = hold
        truncated = total > Double(limit)
        count = truncated ? limit : max(1,Int(total))
    }
}
