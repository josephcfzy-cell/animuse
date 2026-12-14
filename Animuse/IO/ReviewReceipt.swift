import Foundation

/// An exported sheet is untrusted offline input, not a signed vote. Only open
/// comments become a proposed local edit. Never fetch a URL or execute commands.
enum ReviewReceipt {
    static let sourceLimit = 16 * 1024 * 1024
    static let receiptLimit = 1024 * 1024

    enum Problem: LocalizedError {
        case source, selection, mismatch, invalid, stale
        var errorDescription: String? {
            switch self {
            case .source: return "单文件工程需为 v1 或 v2，限 16 MiB，工程名称限 1–512 字节。"
            case .selection: return "选一份 JSON 审片单。也可以同时选择配套的 .animuse 快照。"
            case .mismatch: return "此单与当前工程不符。请确认版本；若已重开工程，请同时选择原始快照和审片单。"
            case .invalid: return "审片单格式、状态或帧号无效。"
            case .stale: return "工程已变更，请重新预览。"
            }
        }
    }

    struct Note: Identifiable {
        let id: Int
        let actor: String
        let frame: Int
        let text: String
        let resolved: Bool
    }

    struct Draft {
        let space: String
        let revision: Int
        let status: String
        let notes: [Note]
        let added: Int
        private let base: Project
        private let candidate: Project
        private let epoch: UUID
        private let edit: Int

        fileprivate init(report: Report, notes: [Note], project: Project,
                         candidate: Project, epoch: UUID, edit: Int) {
            self.space = report.space
            self.revision = report.rev
            self.status = report.status.label
            self.notes = notes
            self.base = project
            self.candidate = candidate
            self.epoch = epoch
            self.edit = edit
            self.added = candidate.markersList.count - project.markersList.count
        }

        func confirmed(current: Project, epoch: UUID, edit: Int) throws -> Project {
            guard epoch == self.epoch, edit == self.edit, current == base else { throw Problem.stale }
            return candidate
        }
    }

    fileprivate struct Report: Decodable {
        enum Status: String, Decodable {
            case pending, approve, changes
            var label: String {
                switch self {
                case .pending: return "审片中"
                case .approve: return "已通过"
                case .changes: return "已退修"
                }
            }
        }
        struct Event: Decodable {
            enum Kind: String, Decodable { case comment, resolve, approve, changes }
            let seq: Int
            let actor: String
            let kind: Kind
            let frame: Int?
            let message: String?
            let ref: Int?
        }
        let format, space, actor, sha256: String
        let fps, frames, rev, seq: Int
        let rateNumerator, rateDenominator: Int?
        let status: Status
        let events: [Event]
    }

    static func source(_ project: Project) throws -> Data {
        guard [1, 2].contains(project.version), (try? ReviewDraftNote.clean(project.name)) != nil else { throw Problem.source }
        try ProjectFile.validate(project)
        _ = try ReviewDraftNote.frameCount(project)
        let data = try DocumentLibrary.encoded(project)
        guard data.count <= sourceLimit else { throw Problem.source }
        return data
    }

    static func load(_ urls: [URL], project: Project, epoch: UUID, edit: Int) throws -> Draft {
        let sheets = urls.filter { $0.pathExtension.lowercased() == "json" }
        let sources = urls.filter { $0.pathExtension.lowercased() == "animuse" }
        guard sheets.count == 1, sources.count <= 1, sheets.count + sources.count == urls.count else {
            throw Problem.selection
        }
        let receipt = try PortableMediaFiles.snapshot(sheets[0], remaining: receiptLimit).bytes
        let original = try sources.first.map { try PortableMediaFiles.snapshot($0, remaining: sourceLimit).bytes }
        return try inspect(receipt, project: project, epoch: epoch, edit: edit, original: original)
    }

    private static func identifier(_ value: String) -> Bool {
        guard (1...32).contains(value.utf8.count), let first = value.utf8.first, (97...122).contains(first) else {
            return false
        }
        return value.utf8.allSatisfy { (97...122).contains($0) || (48...57).contains($0) || $0 == 95 || $0 == 45 }
    }

    static func inspect(_ bytes: Data, project: Project, epoch: UUID,
                        edit: Int, original: Data? = nil) throws -> Draft {
        guard bytes.count <= receiptLimit,
              let report = try? JSONDecoder().decode(Report.self, from: bytes),
              ["animuse.review.v1", "animuse.review.v2"].contains(report.format), identifier(report.space), identifier(report.actor),
              (1...2048).contains(report.rev), report.seq == report.events.count, report.seq <= 513,
              report.sha256.utf8.count == 64 else { throw Problem.invalid }
        guard try ReviewDraftNote.frameCount(project) == report.frames,
              project.fps == report.fps else { throw Problem.mismatch }
        let clock = project.frameClock
        if report.format == "animuse.review.v1" {
            guard project.isIntegerFrameRate, report.rateNumerator == nil,
                  report.rateDenominator == nil else { throw Problem.mismatch }
        } else {
            guard !project.isIntegerFrameRate, report.rateNumerator == clock.numerator,
                  report.rateDenominator == clock.denominator else { throw Problem.mismatch }
        }
        // UUID-keyed Swift dictionaries can be serialized in another order
        // after a reopen. Accept that case only with the original file bytes,
        // matching hash AND equality of the full decoded Project.
        if let original {
            guard original.count <= sourceLimit, PortableMedia.fingerprint(original).sha256 == report.sha256,
                  try ProjectFile.decode(original) == project else { throw Problem.mismatch }
        } else {
            let current = try source(project)
            guard PortableMedia.fingerprint(current).sha256 == report.sha256 else { throw Problem.mismatch }
        }
        var comments = [(id: Int, actor: String, frame: Int, text: String)]()
        var unresolved = [Int: String]()
        var status: Report.Status = .pending
        for (offset, event) in report.events.enumerated() {
            guard status == .pending, event.seq == offset + 1, identifier(event.actor) else { throw Problem.invalid }
            switch event.kind {
            case .comment:
                guard comments.count < 256, event.ref == nil, let message = event.message,
                      let f = event.frame, (0..<report.frames).contains(f) else { throw Problem.invalid }
                comments.append((event.seq, event.actor, f, try ReviewDraftNote.clean(message)))
                unresolved[event.seq] = event.actor
            case .resolve:
                guard event.frame == nil, event.message == nil, let ref = event.ref,
                      unresolved.removeValue(forKey: ref) == event.actor else { throw Problem.invalid }
            case .approve, .changes:
                guard event.actor != report.actor, event.frame == nil, event.message == nil, event.ref == nil,
                      (event.kind == .approve) == unresolved.isEmpty else { throw Problem.invalid }
                status = event.kind == .approve ? .approve : .changes
            }
        }
        guard report.status == status else { throw Problem.invalid }

        var candidate = project
        let notes = comments.map { Note(id: $0.id, actor: $0.actor, frame: $0.frame, text: $0.text,
                                         resolved: unresolved[$0.id] == nil) }
        for note in notes where !note.resolved {
            do { try ReviewDraftNote.add(to: &candidate, frame: note.frame, text: note.text) }
            catch ReviewDraftNote.Problem.duplicate { continue }
        }
        try ProjectFile.validate(candidate)
        return Draft(report: report, notes: notes, project: project, candidate: candidate,
                     epoch: epoch, edit: edit)
    }
}
