import Foundation

/// The entire model-facing review surface. The prefix is only a timeline
/// convention, never a server identity or permission to publish/approve.
enum ReviewDraftNote {
    static let prefix = "[审片] "
    enum Problem: LocalizedError {
        case text, range, capacity, duplicate
        var errorDescription: String? {
            switch self {
            case .text: return "审片意见请用 1–512 字节的单行文本，不含控制字符。"
            case .range: return "帧号超出审片范围（从 0 开始，最长 24 小时，最高 240 fps）。"
            case .capacity: return "每个工程最多 512 条审片标记。"
            case .duplicate: return "这一帧已有相同意见。"
            }
        }
    }

    static func frameCount(_ project: Project) throws -> Int {
        guard (1...240).contains(project.fps), project.duration.isFinite,
              project.duration > 0, project.duration <= 86400 else { throw Problem.range }
        if !project.isIntegerFrameRate, let count = project.frameClock.count(seconds: project.duration) {
            return count
        }
        return max(1, Int((project.duration * project.frameRate).rounded()))
    }

    static func clean(_ text: String) throws -> String {
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        guard (1...512).contains(trimmed.utf8.count),
              !text.unicodeScalars.contains(where: {
                  $0.properties.generalCategory == .control || $0.properties.isBidiControl ||
                  $0.value == 0x2028 || $0.value == 0x2029
              }) else { throw Problem.text }
        return trimmed
    }

    @discardableResult
    static func add(to project: inout Project, frame: Int, text: String) throws -> UUID {
        guard frame >= 0, frame < (try frameCount(project)) else { throw Problem.range }
        let note = Marker(time: project.frameClock.seconds(frame),
                          name: prefix + (try clean(text)), colorHex: "#34B9B4")
        let existing = project.markersList.filter { $0.name.hasPrefix(prefix) }
        guard existing.count < 512 else { throw Problem.capacity }
        guard !existing.contains(where: { $0.time == note.time && $0.name == note.name }) else { throw Problem.duplicate }
        // Project.addMarker replaces near neighbours, including shot marks.
        // Review notes must never overwrite a pre-existing mark.
        project.markers = project.markersList + [note]
        return note.id
    }
}
