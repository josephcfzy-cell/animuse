import Foundation

/// Measures *rendered*, premultiplied BGRA8 images. No prompt, shot title,
/// drawing name or planned keyframe can produce a measurement. A sample is
/// never silently skipped or replaced by a previous successful frame.
enum PictureQC {
    // One minute at 24 fps, matching the existing maximum film-agent
    // picture-frame budget. Only three nearby images and a hold anchor
    // are retained; never split the analysis at an arbitrary batch boundary.
    static let maximumFrames = 1440
    static let maximumFrameAddress = 863999

    enum Problem: LocalizedError {
        case range, clock, pixels(Int), renderer, busy, stale
        var errorDescription: String? {
            switch self {
            case .range: return "请指定工程内连续 1–\(PictureQC.maximumFrames) 帧，从 0 编号。切点是新镜头的第一帧，须在首帧之后。"
            case .clock: return "工程的画幅或帧率不适合审片。"
            case .pixels(let frame): return "第 \(frame) 帧未能完整渲染。未生成报告。"
            case .renderer: return "离屏渲染器不可用，未生成报告。"
            case .busy: return "请先结束录制、烘焙或导出，再审片。"
            case .stale: return "工程或请求已更改，请重新审片。"
            }
        }
    }

    struct Window: Hashable, Sendable {
        let first: Int, last: Int
        let cuts: Set<Int>
        let width: Int, height: Int
        let rate: Double
        var length: Int { last - first + 1 }
    }

    enum Kind: String, CaseIterable, Sendable, Codable {
        case clear, black, white, flash, jump, missedCut, still
        var label: String {
            switch self {
            case .clear: return "近乎全透明"
            case .black: return "近乎全黑"
            case .white: return "近乎全白"
            case .flash: return "单帧闪切"
            case .jump: return "切点外大幅变化"
            case .missedCut: return "标记切点前后近乎不变"
            case .still: return "长时间近乎静止"
            }
        }
        var tip: String {
            switch self {
            case .clear: return "检查透明底、可见性和遮罩。"
            case .black, .white: return "确认是否有意淡入淡出，或底图缺失。"
            case .flash: return "对比前后帧，检查误插的曝光格。"
            case .jump: return "检查镜头衔接、角色位置或补记切点。"
            case .missedCut: return "核对切点帧号、镜头开关和转场。"
            case .still: return "检查关键帧或曝光时长；有意停格可忽略。"
            }
        }
    }

    /// value is in per-mille: area for solid-frame flags, maximum mean
    /// pixel difference for stills, adjacent mean difference for events.
    struct Finding: Hashable, Sendable, Codable {
        let kind: Kind
        let first: Int, last: Int
        let value: Int
        var label: String {
            let frames = first == last ? "F\(first)" : "F\(first)–\(last)"
            let metric = [.black, .white, .clear].contains(kind) ? "覆盖" : "变化"
            return "\(frames) · \(kind.label) · \(metric) \(value)‰"
        }
    }

    struct Report: Hashable, Sendable {
        let window: Window
        let findings: [Finding]
        let peakChange: Int
        var countsByKind: [Kind:Int] {
            Dictionary(grouping:findings,by:\.kind).mapValues { $0.count }
        }
        var summary: String {
            "F\(window.first)–\(window.last) · 已检查 \(window.length) 帧 · \(window.width)×\(window.height) · 峰值变化 \(peakChange)‰ · \(findings.count) 处待复核"
        }

        // This is the only data an explicit, same-revision follow-up can
        // expose to a planner. Each string fits the compact planner's 120
        // character limit. Do not include image samples, free-form text,
        // filenames, marker names or issue explanations.
        var plannerHints: [String] {
            let header = "QC14 candidates F\(window.first)-\(window.last) @\(String(format:"%.4f",locale:Locale(identifier:"en_US_POSIX"),window.rate))fps n=\(findings.count) peak=\(peakChange)/1000 cuts=\(window.cuts.count)"
            let entries = findings.prefix(8).map { "\($0.kind.rawValue):\($0.first)-\($0.last)" }
            return [header] + stride(from: 0, to: entries.count, by: 4).map { i in
                "QC14 " + entries[i..<min(i+4,entries.count)].joined(separator:" ")
            }
        }

        func filteredFindings(_ kind:Kind?) -> [Finding] {
            guard let kind else { return findings }
            return findings.filter { $0.kind == kind }
        }

        var readback: String {
            let rows = findings.prefix(24).map(\.label)
            let counts = countsByKind
            let categories = Kind.allCases.compactMap { kind -> String? in
                guard let count = counts[kind],count > 0 else { return nil }
                return "\(kind.label) \(count) 处"
            }
            let totals = categories.isEmpty ? [] : ["全部候选分类：" + categories.joined(separator:" · ")]
            return ([summary] + totals + rows + [findings.count > 24 ? "仅列出前 24 处。可在本机按类别复查全部候选。" : "这些是画面信号，不是错误判定。"]).joined(separator:"\n")
        }
    }

    private struct Delta {
        let mean: Double
        let changed: Double
        var units: Int { Int((mean * 1000).rounded()) }
        var large: Bool { mean >= 0.28 }
        // Both tests matter: even a small moving subject on a large flat
        // backdrop can have very low mean difference.
        var still: Bool { mean <= 0.002 && changed <= 0.001 }
    }

    private static func delta(_ a: [UInt8], _ b: [UInt8]) -> Delta {
        var sum = 0, changed = 0
        var i = 0
        while i < a.count {
            let blue = abs(Int(a[i]) - Int(b[i]))
            let green = abs(Int(a[i+1]) - Int(b[i+1]))
            let red = abs(Int(a[i+2]) - Int(b[i+2]))
            let alpha = abs(Int(a[i+3]) - Int(b[i+3]))
            let distance = max(max(blue,green),max(red,alpha))
            sum += distance
            if distance >= 6 { changed += 1 }
            i += 4
        }
        let pixels = Double(a.count/4)
        return Delta(mean:Double(sum)/(pixels*255),changed:Double(changed)/pixels)
    }

    /// Count the SAME pixels changing strongly both ways and returning
    /// close to their original values. A small transient may be invisible
    /// to a whole-frame mean; the area floor avoids isolated noise.
    /// Deliberate blinks may qualify: this is a candidate for review.
    private static func localizedFlash(_ before: [UInt8], _ middle: [UInt8], _ after: [UInt8]) -> Bool {
        let minimum = max(1, (before.count / 4 + 199) / 200)
        var returned = 0
        for i in stride(from: 0, to: before.count, by: 4) {
            var enter = 0, leave = 0, residual = 0
            for c in i..<(i+4) {
                enter = max(enter, abs(Int(before[c]) - Int(middle[c])))
                leave = max(leave, abs(Int(middle[c]) - Int(after[c])))
                residual = max(residual, abs(Int(before[c]) - Int(after[c])))
            }
            if enter >= 64 && leave >= 64 && residual <= 12 {
                returned += 1
                if returned >= minimum { return true }
            }
        }
        return false
    }

    private static func solid(_ p: [UInt8]) -> (Kind, Int)? {
        var clear = 0, black = 0, white = 0
        var i = 0
        while i < p.count {
            if p[i+3] <= 4 { clear += 1 }
            else if p[i+3] >= 251 {
                if max(p[i],p[i+1],p[i+2]) <= 10 { black += 1 }
                if min(p[i],p[i+1],p[i+2]) >= 245 { white += 1 }
            }
            i += 4
        }
        let n = p.count / 4
        for (kind,count) in [(Kind.clear,clear),(.black,black),(.white,white)] where count * 200 >= n * 199 {
            return (kind, count * 1000 / n)
        }
        return nil
    }

    static func measure(_ w: Window, render: (Int) throws -> [UInt8]?) throws -> Report {
        guard (0...maximumFrameAddress).contains(w.first),
              (w.first...maximumFrameAddress).contains(w.last),
              w.length <= maximumFrames, w.cuts.allSatisfy({ $0 > w.first && $0 <= w.last }) else { throw Problem.range }
        guard (1...256).contains(w.width), (1...256).contains(w.height), (1...240).contains(w.rate) else { throw Problem.clock }
        let hold = max(3,Int(ceil(w.rate * 0.5)))
        var previous: [UInt8]?, before: [UInt8]?, anchor: [UInt8]?
        var previousSolid: Kind?, start = w.first, maxStill = 0
        var spans: [Finding] = [], events: [Finding] = []
        var jumps: [Int:Int] = [:], peak = 0
        var priorDelta: Delta?
        var lastLocalizedFlash: Int?
        func closeHold(_ end: Int) {
            if anchor != nil && end - start + 1 >= hold {
                events.append(Finding(kind:.still,first:start,last:end,value:maxStill))
            }
            anchor = nil; maxStill = 0
        }
        for index in w.first...w.last {
            try Task.checkCancellation()
            guard let image = try render(index), image.count == w.width*w.height*4 else { throw Problem.pixels(index) }
            try Task.checkCancellation()
            let cut = w.cuts.contains(index)
            let flat = solid(image)
            if let (kind, fraction) = flat {
                if !cut, let found = spans.last, found.kind == kind, found.last + 1 == index {
                    spans[spans.count-1] = Finding(kind:kind,first:found.first,last:index,value:min(found.value,fraction))
                } else {
                    spans.append(Finding(kind:kind,first:index,last:index,value:fraction))
                }
            }
            if let previous {
                let d = delta(image,previous)
                peak = max(peak,d.units)
                if cut {
                    if d.still { events.append(Finding(kind:.missedCut,first:index,last:index,value:d.units)) }
                } else if d.large {
                    // Do not count an isolated flash and its return as two
                    // independent jumps, or infer a flash across a planned cut.
                    if let before, let prior = jumps[index-1], delta(image,before).mean <= 0.025 {
                        jumps[index-1] = nil
                        events.append(Finding(kind:.flash,first:index-1,last:index-1,value:min(prior,d.units)))
                    } else { jumps[index] = d.units }
                } else if let before, let prior = priorDelta, !prior.large,
                          prior.changed >= 0.005, d.changed >= 0.005,
                          lastLocalizedFlash != index-2,
                          localizedFlash(before,previous,image) {
                    events.append(Finding(kind:.flash,first:index-1,last:index-1,value:min(prior.units,d.units)))
                    lastLocalizedFlash = index-1
                }
                // A three-frame candidate must not straddle a declared cut.
                priorDelta = cut ? nil : d
                if cut || flat != nil || previousSolid != nil || !d.still { closeHold(index-1) }
                else if let first = anchor {
                    // No accidental 'still' across a slow, cumulative fade.
                    let excursion = delta(image,first)
                    if excursion.still { maxStill = max(maxStill,excursion.units) }
                    else { closeHold(index-1) }
                }
            }
            if anchor == nil && flat == nil { anchor = image; start = index }
            previousSolid = flat?.0
            before = previous; previous = image
        }
        closeHold(w.last)
        for (index,value) in jumps { events.append(Finding(kind:.jump,first:index,last:index,value:value)) }
        let findings = (spans + events).sorted { x,y in
            if x.first != y.first { return x.first < y.first }
            return x.kind.rawValue < y.kind.rawValue
        }
        return Report(window:w,findings:findings,peakChange:peak)
    }
}
