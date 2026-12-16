import Foundation

/// Normalized plotting geometry shared by the actual SwiftUI Canvas and its
/// headless tests. Every curve is evaluated by Track.value, not an emulated
/// interpolation function; dashed lines refer to the pre-edit document.
struct CurvePlot {
    struct Dot {
        let ref: TimelineKey
        let time: Double
        let value: Double
        let position: Vec2
    }
    struct Series {
        let lane: CurveStudio.Lane
        let lower: Double
        let upper: Double
        let origin: Double
        let height: Double
        let line: [Vec2]
        let before: [Vec2]
        let evaluated: [Vec2]
        let evaluationScope: String?
        let dots: [Dot]
        let condensed: Bool
        var unitsPerHeight: Double { (upper - lower) / height }
    }
    struct Raw {
        let lane: CurveStudio.Lane
        var line: [Vec2]
        var before: [Vec2]
        var evaluated: [Vec2] = []
        var evaluationScope: String? = nil
        var keys: [Keyframe]
        var condensed: Bool
        var bounds: ClosedRange<Double> {
            var low = Double.infinity, high = -Double.infinity
            for point in line + before + evaluated { low = min(low, point.y); high = max(high, point.y) }
            for key in keys { low = min(low, key.value); high = max(high, key.value) }
            if !low.isFinite || !high.isFinite { return -1...1 }
            return low...high
        }
    }
    let window: ClosedRange<Double>
    let series: [Series]
    var span: Double { window.upperBound - window.lowerBound }

    init(project p: Project, baseline: Project?, lanes: [CurveStudio.Lane], scale: CurveDeck.Scale,
         window: ClosedRange<Double>, samples: Int = 360, showEvaluated: Bool = false) {
        let start = window.lowerBound, span = window.upperBound - start
        self.window = window
        guard span.isFinite, start.isFinite, span > 0 else { self.series = []; return }
        let count = max(32, min(1600, samples))
        var raw = [Raw]()
        for lane in lanes.prefix(CurveDeck.trackLimit) {
            guard let track = lane.row.track(in: p) else { continue }
            let now = Self.sample(track, window: window, count: count)
            var before: [Vec2] = []
            if let baseline, let original = lane.row.track(in: baseline), original != track {
                before = Self.sample(original, window: window, count: count).line
            }
            raw.append(Raw(lane: lane, line: now.line, before: before, keys: now.keys, condensed: now.condensed))
        }
        if showEvaluated {
            // One bounded shared pose evaluation per timestamp, never one
            // full rig solve per lane. Keep authored key hit-testing intact.
            let rows = raw.map { $0.lane.row }
            let steps = min(64,count)
            var traces = Array(repeating:[Vec2](),count:raw.count)
            var scopes = Array<String?>(repeating:nil,count:raw.count)
            var unavailable = Set<Int>()
            for i in 0...steps {
                let t = i == steps ? window.upperBound : start + Double(i)/Double(steps)*span
                let frame = CurveStudio.Evaluator(p,time:t,rows:rows)
                for j in rows.indices where !unavailable.contains(j) {
                    guard let sample = frame.sample(rows[j]) else {
                        unavailable.insert(j); traces[j] = []; scopes[j] = nil; continue
                    }
                    if case .switchLayer = rows[j],let previous = traces[j].last,previous.y != sample.evaluated {
                        traces[j].append(Vec2(t,previous.y))
                    }
                    traces[j].append(Vec2(t,sample.evaluated)); scopes[j] = sample.scope
                }
            }
            for j in raw.indices {
                raw[j].evaluated = traces[j]; raw[j].evaluationScope = scopes[j]
            }
        }
        let extents = raw.map(\.bounds)
        let commonLow = extents.map(\.lowerBound).min() ?? -1
        let commonHigh = extents.map(\.upperBound).max() ?? 1
        let bands = scale == .stacked ? Double(max(1, raw.count)) : 1
        var output = [Series]()
        for (i, trace) in raw.enumerated() {
            let range = scale == .shared ? commonLow...commonHigh : extents[i]
            let delta = range.upperBound - range.lowerBound
            let padding = delta > 1e-10 ? delta * 0.115 : max(0.1, abs(range.lowerBound) * 0.10)
            let lo = range.lowerBound - padding, hi = range.upperBound + padding
            let origin = scale == .stacked ? Double(i) / bands : 0
            func project(_ point: Vec2) -> Vec2 {
                Vec2((point.x - start) / span, origin + (hi - point.y) / (hi - lo) / bands)
            }
            let dots = trace.keys.map { key in
                Dot(ref: TimelineKey(row: trace.lane.row, keyID: key.id),
                    time: key.time, value: key.value, position: project(Vec2(key.time, key.value)))
            }
            output.append(Series(lane: trace.lane, lower: lo, upper: hi, origin: origin, height: 1 / bands,
                                 line: trace.line.map(project), before: trace.before.map(project),
                                 evaluated:trace.evaluated.map(project),evaluationScope:trace.evaluationScope,
                                 dots: dots, condensed: trace.condensed))
        }
        series = output
    }

    /// Include the exact authored subframe knots in addition to the uniform
    /// samples, and draw a real vertical edge at a switch (not a ramp).
    private static func sample(_ source: Track, window: ClosedRange<Double>, count: Int)
        -> (line: [Vec2], keys: [Keyframe], condensed: Bool) {
        var track = source
        track.muted = nil
        track.modifier = nil
        let keys = track.keys
        func bound(_ value: Double, upper: Bool) -> Int {
            var low = 0, high = keys.count
            while low < high {
                let m = low + (high - low) / 2
                if keys[m].time < value || (upper && keys[m].time == value) { low = m + 1 }
                else { high = m }
            }
            return low
        }
        let left = bound(window.lowerBound, upper: false)
        let right = max(left, bound(window.upperBound, upper: true))
        let stride = max(1, (right - left + count * 2 - 1) / (count * 2))
        var visible: [Keyframe] = []
        func valid(_ value: Double) -> Bool { value.isFinite && abs(value) <= 1e12 }
        for index in Swift.stride(from: left, to: right, by: stride)
          where window.contains(keys[index].time) && valid(keys[index].value) {
            visible.append(keys[index])
        }
        if right > left {
            let last = keys[right - 1]
            if visible.last?.id != last.id, window.contains(last.time), valid(last.value) { visible.append(last) }
        }
        var times = Set(visible.map(\.time))
        let length = window.upperBound - window.lowerBound
        for i in 0...count {
            let time = i == count ? window.upperBound : window.lowerBound + Double(i) / Double(count) * length
            times.insert(time)
        }
        var line = [Vec2]()
        for t in times.sorted() {
            let y = track.value(at: t)
            guard valid(y) else { continue }
            if track.isDiscrete, let previous = line.last, previous.y != y {
                line.append(Vec2(t, previous.y))
            }
            line.append(Vec2(t,y))
        }
        return (line, visible, stride > 1)
    }

    func nearest(_ point: Vec2, size: Vec2, radius: Double = 19, preferred: TimelineChannel? = nil) -> Dot? {
        var match: Dot?, distance = radius
        for line in series {
            for dot in line.dots {
                let d = dot.position - point
                let pixels = Vec2(d.x * size.x, d.y * size.y).length
                if pixels < distance || (pixels == distance && dot.ref.row == preferred) {
                    distance = pixels; match = dot
                }
            }
        }
        return match
    }

    func inside(_ a: Vec2, _ b: Vec2) -> Set<TimelineKey> {
        let x = min(a.x,b.x)...max(a.x,b.x), y = min(a.y,b.y)...max(a.y,b.y)
        var found = Set<TimelineKey>()
        for line in series {
            for dot in line.dots where x.contains(dot.position.x) && y.contains(dot.position.y) {
                found.insert(dot.ref)
            }
        }
        return found
    }

    /// Convert one visual gesture to a different value delta on each lane.
    /// A 2 px move on opacity must not be interpreted as a 2-unit opacity jump.
    func drag(_ delta: Vec2, snap: Bool, selection: Set<TimelineKey>, in p: inout Project) throws -> CurveStudio.Report {
        var shift = delta.x * span
        if snap && p.fps > 0 { shift = (shift * p.frameRate).rounded() / p.frameRate }
        var edits: [TimelineChannel: CurveStudio.Edit] = [:]
        for line in series {
            edits[line.lane.row] = .transform(anchor: 0, shift: shift, stretch: 1, gain: 1, offset: -delta.y * line.unitsPerHeight)
        }
        return try CurveStudio.edits(edits, selection: selection, in: &p)
    }
}
