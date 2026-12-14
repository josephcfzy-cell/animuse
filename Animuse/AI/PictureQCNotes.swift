import Foundation

/// Materialize the *local* pixel review as editorial bookmarks. A model
/// cannot author a finding, timestamp, note, file destination or permission.
enum PictureQCNotes {
    struct Draft {
        let source: StudioPictureQC.Receipt
        let before: [Marker]
        let additions: [Marker]
        let frames: [Int]
    }

    enum Problem: LocalizedError {
        case missing, empty, overflow, stale
        var errorDescription: String? {
            switch self {
            case .missing: return StudioPictureQC.missing
            case .empty: return "没有要添加的复核标记。所有线索都已标记，或这段没有候选。"
            case .overflow: return "这段超过 48 个候选起点，或工程标记已达上限。请分成较短片段。未修改工程。"
            case .stale: return "这次审片结果或工程已改变。请重新检查并预览。"
            }
        }
    }
    static var command: ActionSpec {
        var a = ActionSpec(); a.preset = "inspect_stage"; a.shape = "picture_notes"; return a
    }

    static func prepare(_ source: StudioPictureQC.Receipt, in project: Project) throws -> Draft {
        let report = source.report
        let clock = project.frameClock
        guard clock.rate == report.window.rate,
              let number = clock.count(seconds:project.duration), report.window.first >= 0,
              report.window.last >= report.window.first, report.window.last < number,
              report.findings.allSatisfy({ $0.first >= report.window.first && $0.first <= $0.last && $0.last <= report.window.last })
        else { throw Problem.stale }

        let grouped = Dictionary(grouping:report.findings,by:\.first)
        guard grouped.count <= 48 else { throw Problem.overflow }
        let before = project.markersList
        var frames:[Int] = [], additions:[Marker] = []
        for f in grouped.keys.sorted() {
            let categories = Set(grouped[f,default:[]].map(\.kind))
            let exact = PictureQC.Kind.allCases.filter(categories.contains).map(\.label)
            let name = ReviewDraftNote.prefix + "待复核：" + exact.joined(separator:"、")
            let t = clock.seconds(f)
            // Time equality is on the source clock, not an integer nominal fps.
            // Retimed marks keep their category names, not stale absolute frame labels.
            if before.contains(where:{ $0.name == name && abs(($0.time-t)*clock.rate) < 1e-8 }) { continue }
            let sharp = categories.contains(.flash) || categories.contains(.jump)
            frames.append(f)
            additions.append(Marker(time:t,name:name,colorHex:sharp ? "#D9664C" : "#C39230"))
        }
        guard !additions.isEmpty else { throw Problem.empty }
        guard before.count + additions.count <= 4_095,
              before.filter({ $0.name.hasPrefix(ReviewDraftNote.prefix) }).count + additions.count <= 512
        else { throw Problem.overflow }
        return Draft(source:source,before:before,additions:additions,frames:frames)
    }

    static func accepted(_ draft: Draft, source: StudioPictureQC.Receipt, in project: Project) throws -> [Marker] {
        guard draft.source == source, draft.before == project.markersList else { throw Problem.stale }
        let expected = try prepare(source,in:project)
        guard draft.frames == expected.frames, draft.additions.count == expected.additions.count,
              zip(draft.additions,expected.additions).allSatisfy({ lhs,rhs in lhs.time == rhs.time && lhs.name == rhs.name && lhs.colorHex == rhs.colorHex }),
              Set((draft.before+draft.additions).map(\.id)).count == draft.before.count + draft.additions.count
        else { throw Problem.stale }
        return draft.before + draft.additions
    }
}
