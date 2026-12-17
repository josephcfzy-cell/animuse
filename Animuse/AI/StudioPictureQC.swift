import Foundation

/// inspect_stage requests are either a gated render, or a local read of
/// the previous result. Neither case accepts image data, URLs or a file.
enum StudioPictureQC {
    static let shapes: Set<String> = ["picture_qc", "picture_result", "picture_notes"]

    struct Request: Hashable, Sendable {
        let first: Int, last: Int
        /// nil: use the Director's numbered shot markers. []: ignore all
        /// markers. Never infer intended content from a marker's title.
        let explicitCuts: [Int]?

        func window(_ p: Project) throws -> PictureQC.Window {
            let clock = p.frameClock
            guard (1...240).contains(p.fps), (1...Double(Int32.max)).contains(p.canvasWidth),
                  (1...Double(Int32.max)).contains(p.canvasHeight) else { throw PictureQC.Problem.clock }
            guard let count = clock.count(seconds:p.duration), first >= 0, first <= last, last < count,
                  last <= PictureQC.maximumFrameAddress,
                  last-first < PictureQC.maximumFrames else { throw PictureQC.Problem.range }
            var cuts = Set<Int>()
            if let explicitCuts {
                guard explicitCuts.count <= 48, explicitCuts.allSatisfy({ $0 > first && $0 <= last }),
                      zip(explicitCuts,explicitCuts.dropFirst()).allSatisfy({ $0.0 < $0.1 }) else {
                    throw PictureQC.Problem.range
                }
                cuts.formUnion(explicitCuts)
            } else {
                for marker in p.markersList where marker.time.isFinite {
                    // First actual sample on/after the authored start, not a
                    // rounded nominal rate. Other bookmarks are not cuts.
                    guard let f = Int(exactly:ceil(marker.time*clock.rate - 1e-6)), f > first, f <= last,
                          let separator = marker.name.range(of:" · "),
                          let shot = Int(marker.name[..<separator.lowerBound]),
                          (1...99999).contains(shot),
                          (1...5).contains(marker.name[..<separator.lowerBound].count),
                          marker.name[..<separator.lowerBound].utf8.allSatisfy({ (48...57).contains($0) }) else { continue }
                    cuts.insert(f)
                }
            }
            let scale = min(1,256/max(p.canvasWidth,p.canvasHeight))
            return PictureQC.Window(first:first,last:last,cuts:cuts,
                width:max(1,Int((p.canvasWidth*scale).rounded())),
                height:max(1,Int((p.canvasHeight*scale).rounded())),rate:clock.rate)
        }
    }

    struct Receipt: Hashable, Sendable {
        let id: UUID, epoch: UUID, revision: Int
        let report: PictureQC.Report
        func matches(_ epoch: UUID, _ revision: Int) -> Bool { self.epoch == epoch && self.revision == revision }
    }

    static func decode(_ a: ActionSpec) -> Request? {
        var canonical = ActionSpec()
        canonical.preset = "inspect_stage"; canonical.shape = "picture_qc"
        canonical.target = a.target; canonical.from = a.from; canonical.to = a.to
        guard canonical == a, a.target.utf8.count <= 512,
              let start = Int(exactly:a.from), let end = Int(exactly:a.to),
              (0...PictureQC.maximumFrameAddress).contains(start),
              (start...PictureQC.maximumFrameAddress).contains(end), end-start < PictureQC.maximumFrames else { return nil }
        var cuts: [Int]?
        if !a.target.isEmpty {
            cuts = []
            if a.target != "none" {
                var previous = start
                let values = a.target.split(separator:",",omittingEmptySubsequences:false)
                guard values.count <= 48 else { return nil }
                for text in values {
                    guard let value = Int(text), String(value) == text, value > previous, value <= end else { return nil }
                    cuts?.append(value); previous = value
                }
            }
        }
        return Request(first:start,last:end,explicitCuts:cuts)
    }

    static let guidance = "请单独说「像素审片 0到47帧 切点12,36」或「检查审片结果」。可省略切点以读取编号镜头标记，或写「无切点」。每次 1–\(PictureQC.maximumFrames) 帧，从 0 编号。"
    static let missing = "当前工程版本没有有效的像素审片报告。请先完成「像素审片 0到47帧」。"

    private static func refusal() -> PlanSpec {
        var p = PlanSpec(); p.reply = guidance; return p
    }

    private static let interval = #"(?:第\s*)?([0-9]{1,6})\s*帧?\s*(?:到|至|[-–~]|through)\s*(?:第\s*)?([0-9]{1,6})\s*帧?"#
    private static let tail = #"(?:\s*[,，]?\s*(?:(?:切点|cuts)\s*[:：]?\s*([0-9]{1,6}(?:\s*[,，、]\s*[0-9]{1,6}){0,47})|(无切点|no cuts)))?"#

    private static func operation(_ pattern: String, _ text: String) -> PlanSpec? {
        guard text.utf8.count <= 512, let m = StudioPhrases.match(pattern,text),
              let start = Double(m[1]), let end = Double(m[2]) else { return nil }
        var a = ActionSpec(); a.preset = "inspect_stage"; a.shape = "picture_qc"
        a.from = start; a.to = end
        a.target = !m[4].isEmpty ? "none" :
            m[3].filter { !$0.isWhitespace }.replacingOccurrences(of:"，",with:",").replacingOccurrences(of:"、",with:",")
        guard decode(a) != nil else { return refusal() }
        var p = PlanSpec(); p.actions = [a]; return p
    }

    private static func normalized(_ prompt: String) -> String {
        prompt.trimmingCharacters(in:.whitespacesAndNewlines.union(CharacterSet(charactersIn:"。！？!?"))).lowercased()
    }

    static func localPlan(_ prompt: String) -> PlanSpec? {
        let raw = normalized(prompt)
        if ["将审片结果标记到时间轴","生成画面复核标记","mark picture qc findings"].contains(raw) {
            var p=PlanSpec(); p.actions=[PictureQCNotes.command]; return p
        }
        if raw.contains("审片结果标记") || raw.contains("画面复核标记") || raw.contains("mark picture qc findings") {
            var p=PlanSpec(); p.reply="请单独发送「将审片结果标记到时间轴」；只有再次确认才编辑工程。"; return p
        }
        if ["检查审片结果","查看审片结果","inspect picture result"].contains(raw) {
            var a = ActionSpec(); a.preset = "inspect_stage"; a.shape = "picture_result"
            var p = PlanSpec(); p.actions = [a]; return p
        }
        if let p = operation(#"(?:像素审片|检查画面|picture qc)\s*"# + interval + tail,raw) { return p }
        if raw.contains("像素审片") || raw.contains("检查审片结果") || raw.contains("查看审片结果") ||
            raw.contains("picture qc") || raw.hasPrefix("检查画面") || raw.hasPrefix("inspect picture result") {
            return refusal()
        }
        return nil
    }

    // The provider can propose this typed, standalone operation for natural
    // prompts. Independently bind the numbers, cuts and intent before any
    // render can even be offered; the actual render still needs a local tap.
    static func natural(_ prompt: String) -> PlanSpec? {
        let source = normalized(prompt)
        let head = #"(?:请\s*)?(?:帮我\s*)?(?:检查|复查|看看)\s*"#
        let reason = #"\s*(?:有没有|是否有)(?:黑帧|黑场|闪帧|跳变|停格)(?:(?:或|和|、)(?:黑帧|黑场|闪帧|跳变|停格)){0,4}"#
        return operation(head + interval + reason + tail,source)
    }

    static func checked(_ plan:PlanSpec, prompt:String) -> PlanSpec? {
        let candidate = natural(prompt)
        guard candidate != nil || plan.actions.contains(where: { $0.preset == "inspect_stage" && shapes.contains($0.shape) }) else { return nil }
        guard let exact = candidate, !plan.clearFirst, exact.actions.count == 1, plan.actions == exact.actions else { return refusal() }
        return exact
    }

    // A bounded, explicit per-message permission. Never include this report
    // for normal chat, a different project or a stale revision.
    static func followUp(_ prompt:String) -> String? {
        for prefix in ["参考审片指标：","参考审片指标:"] where prompt.hasPrefix(prefix) {
            return String(prompt.dropFirst(prefix.count)).trimmingCharacters(in:.whitespacesAndNewlines)
        }
        return nil
    }
}
