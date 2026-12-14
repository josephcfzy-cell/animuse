import Foundation

/// File-backed document library. One serial lane orders debounced saves, explicit
/// saves, renames and deletions. A handle belongs to one editor, not to one name.
final class DocumentLibrary {
    struct DocSummary: Identifiable, Hashable {
        let id: String
        let name: String
        let modified: Date
        let url: URL
    }

    fileprivate struct Stamp: Equatable {
        let modified: Date
        let fileNumber: UInt64
        let size: UInt64
    }

    final class Handle {
        let id: String
        fileprivate var stamp: Stamp? // nil only for a not-yet-saved document
        fileprivate init(id: String, stamp: Stamp? = nil) {
            self.id = id
            self.stamp = stamp
        }
    }

    enum LibraryError: LocalizedError {
        case invalidName, conflict, missingAudio
        var errorDescription: String? {
            switch self {
            case .invalidName: return "请使用有效的工程名称。"
            case .conflict: return "工程已在别处更改或移除。请先保存副本，再打开最新版本。"
            case .missingAudio: return "找不到工程音频。请重新导入音频，或改为保存单文件副本。"
            }
        }
    }

    private let directory: URL
    private let queue = DispatchQueue(label: "com.minis.animuse.document-writes", qos: .utility)
    private let fm = FileManager.default

    init(directory: URL) { self.directory = directory }

    /// Keep filenames bounded in bytes, without splitting a composed character.
    static func safeStem(_ name: String) -> String {
        let clean = name.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "/", with: "-").replacingOccurrences(of: "\\", with: "-")
            .replacingOccurrences(of: ":", with: "-").replacingOccurrences(of: "\0", with: "-")
        var result = ""
        var remaining = 200
        for ch in clean {
            remaining -= String(ch).utf8.count
            if remaining < 0 { break }
            result.append(ch)
        }
        return result.isEmpty || result == "." || result == ".." ? "Project" : result
    }

    static func draft(name: String) -> Handle {
        Handle(id: "\(safeStem(name))-\(UUID().uuidString.prefix(8))")
    }

    static func summaries(in directory: URL) -> [DocSummary] {
        let keys: Set<URLResourceKey> = [.contentModificationDateKey, .isRegularFileKey, .isSymbolicLinkKey]
        let urls = (try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: Array(keys))) ?? []
        return urls.compactMap { url -> DocSummary? in
            guard url.pathExtension == "animuse",
                  let attrs = try? url.resourceValues(forKeys: keys), attrs.isRegularFile == true,
                  attrs.isSymbolicLink != true, let date = attrs.contentModificationDate else { return nil }
            let id = url.deletingPathExtension().lastPathComponent
            let suffix = id.suffix(9)
            let hasID = suffix.count == 9 && suffix.first == "-" && suffix.dropFirst().allSatisfy(\.isHexDigit)
            let name = hasID ? String(id.dropLast(9)) : id
            return DocSummary(id: id, name: name.isEmpty ? id : name, modified: date, url: url)
        }.sorted { $0.modified > $1.modified }
    }

    func list() -> [DocSummary] { Self.summaries(in: directory) }

    private func url(for id: String) throws -> URL {
        guard ProjectFile.isFileName(id) else { throw LibraryError.invalidName }
        return directory.appendingPathComponent(id + ".animuse")
    }

    private func stamp(at url: URL) throws -> Stamp? {
        let attrs: [FileAttributeKey: Any]
        do { attrs = try fm.attributesOfItem(atPath: url.path) }
        catch let error as CocoaError where error.code == .fileReadNoSuchFile || error.code == .fileNoSuchFile { return nil }
        guard attrs[.type] as? FileAttributeType == .typeRegular,
              let modified = attrs[.modificationDate] as? Date,
              let size = attrs[.size] as? NSNumber else { throw LibraryError.conflict }
        return Stamp(modified: modified, fileNumber: (attrs[.systemFileNumber] as? NSNumber)?.uint64Value ?? 0,
                     size: size.uint64Value)
    }

    func open(id: String) throws -> (Project, Handle) {
        let (project, handle, _) = try openSnapshot(id:id)
        return (project, handle)
    }

    /// The batch cache keys the exact bytes decoded in this read transaction.
    /// Re-encoding a project is not a stable key: UUID-indexed maps may reorder.
    func openSnapshot(id: String) throws -> (Project, Handle, Data) {
        try queue.sync {
            let url = try self.url(for: id)
            guard let stamp = try self.stamp(at: url) else { throw CocoaError(.fileReadNoSuchFile) }
            let bytes = try Data(contentsOf: url, options: .mappedIfSafe)
            let p = try ProjectFile.decode(bytes)
            guard try self.stamp(at: url) == stamp else { throw LibraryError.conflict }
            return (p, Handle(id: id, stamp: stamp), bytes)
        }
    }

    /// Pin shelf entries by metadata alone. No document content is read before
    /// an explicit in-app approval. A replace, rename or removal invalidates it.
    func reviewedSources(_ ids: Set<String>) throws -> [Handle] {
        try queue.sync {
            guard ids.count <= 128 else { throw LibraryError.invalidName }
            return try ids.sorted().map { id in
                guard let stamp = try self.stamp(at: url(for:id)) else { throw LibraryError.conflict }
                return Handle(id:id,stamp:stamp)
            }
        }
    }

    /// Confirm that all manually selected dependencies are still the exact
    /// saved revisions we inspected. Handles do not confer write permission.
    func checkReadSet(_ handles: [Handle]) throws {
        try queue.sync {
            for handle in handles {
                guard let stamp = handle.stamp, try self.stamp(at: url(for:handle.id)) == stamp
                else { throw LibraryError.conflict }
            }
        }
    }

    static func encoded(_ project: Project) throws -> Data {
        try ProjectFile.validate(project)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return try encoder.encode(project)
    }

    private func write(_ project: Project, to handle: Handle) throws -> Data {
        let data = try Self.encoded(project)
        let url = try url(for: handle.id)
        try fm.createDirectory(at: directory, withIntermediateDirectories: true)
        guard try stamp(at: url) == handle.stamp else { throw LibraryError.conflict }
        try data.write(to: url, options: .atomic)
        guard let saved = try stamp(at: url) else { throw LibraryError.conflict }
        handle.stamp = saved
        return data
    }

    @discardableResult
    func save(_ project: Project, to handle: Handle) throws -> Data {
        try queue.sync { try write(project, to: handle) }
    }

    func enqueueSave(_ project: Project, to handle: Handle,
                     completion: @escaping @MainActor (Result<Data, Error>) -> Void) {
        queue.async {
            let result = Result { try self.write(project, to: handle) }
            DispatchQueue.main.async { completion(result) }
        }
    }

    func delete(id: String, matching handle: Handle? = nil) throws {
        try queue.sync {
            let url = try self.url(for: id)
            guard let stamp = try self.stamp(at: url) else { throw CocoaError(.fileNoSuchFile) }
            if let handle, handle.id != id || stamp != handle.stamp { throw LibraryError.conflict }
            try fm.removeItem(at: url)
        }
    }

    /// Use the actual editor snapshot. A failed write leaves the old name/content
    /// untouched; a failed removal leaves the old file authoritative.
    func rename(_ handle: Handle, project: Project, to name: String) throws -> (Project, Handle) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw LibraryError.invalidName }
        var renamed = project
        renamed.name = trimmed
        let new = Self.draft(name: trimmed)
        return try queue.sync {
            let oldURL = try url(for: handle.id)
            guard let before = handle.stamp, try stamp(at: oldURL) == before else { throw LibraryError.conflict }
            let newURL = try url(for: new.id)
            _ = try write(renamed, to: new)
            do {
                guard try stamp(at: oldURL) == before else { throw LibraryError.conflict }
                try fm.removeItem(at: oldURL)
            } catch {
                try? fm.removeItem(at: newURL)
                throw error
            }
            return (renamed, new)
        }
    }

    /// Never overwrite an earlier share/backup (including the legacy autosave).
    static func copyDestination(in directory: URL, suggestedName: String, extension ext: String) -> URL {
        var stem = safeStem(suggestedName)
        if stem.lowercased().hasSuffix("." + ext) { stem.removeLast(ext.count + 1) }
        if stem.isEmpty { stem = "Project" }
        let candidate = directory.appendingPathComponent(stem + "." + ext)
        guard FileManager.default.fileExists(atPath: candidate.path) ||
                (ext == "animuse" && stem.lowercased() == "autosave") else { return candidate }
        return directory.appendingPathComponent("\(stem)-\(UUID().uuidString.prefix(8)).\(ext)")
    }

    static func audioURL(fileName: String, in directory: URL) -> URL? {
        guard ProjectFile.isFileName(fileName) else { return nil }
        let url = directory.appendingPathComponent(fileName)
        let attrs = try? url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey])
        guard attrs?.isRegularFile == true, attrs?.isSymbolicLink != true else { return nil }
        return url
    }
}
