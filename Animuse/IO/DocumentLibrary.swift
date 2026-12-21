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

    fileprivate struct Stamp: Hashable, Sendable {
        let modified: Date
        let fileNumber: UInt64
        let size: UInt64
    }

    /// Issued only after this library atomically saves a project. It contains
    /// neither a path nor a document, and cannot be imported.
    struct SavedRevision: Hashable, Sendable {
        let id: String
        fileprivate let stamp: Stamp
        fileprivate let libraryID: UUID
        let sequence: UInt64
        var modified: Date { stamp.modified }

        func isSameFile(as other:Self) -> Bool { libraryID == other.libraryID && id == other.id && stamp == other.stamp }
    }
    static let didSaveRevision = Notification.Name("animuse.document-library.saved-revision")
    private static let revisionKey = "savedRevision"

    func savedRevision(from notice: Notification) -> SavedRevision? {
        guard notice.name == Self.didSaveRevision, let owner = notice.object as? DocumentLibrary, owner === self
        else { return nil }
        guard let receipt = notice.userInfo?[Self.revisionKey] as? SavedRevision, receipt.libraryID == libraryID else { return nil }
        return receipt
    }

    private func announceSaved(_ revision: SavedRevision) {
        // Notification handlers may start a read. Never invoke them on the
        // serial file lane or before a successful atomic write.
        DispatchQueue.main.async { [self] in
            NotificationCenter.default.post(name: Self.didSaveRevision, object: self,
                                            userInfo: [Self.revisionKey: revision])
        }
    }

    final class Handle {
        let id: String
        fileprivate var stamp: Stamp? // nil only for a not-yet-saved document
        fileprivate init(id: String, stamp: Stamp? = nil) {
            self.id = id
            self.stamp = stamp
        }
    }

    /// Manifest-safe identity. There is no path or project content in the
    /// reservation; its token names private local staging records.
    struct Publication: Codable, Hashable {
        let id:String
        let token:UUID
        let identity:MediaIdentity
    }

    struct PublishedDocument {
        let project:Project
        let handle:Handle
        let bytes:Data
        let inserted:Bool
    }

    enum LibraryError: LocalizedError {
        case invalidName, conflict, missingAudio, superseded
        var errorDescription: String? {
            switch self {
            case .invalidName: return "请使用有效的工程名称。"
            case .superseded: return "来源已有更新的保存版本。"
            case .conflict: return "工程已在别处更改或移除。请先保存副本，再打开最新版本。"
            case .missingAudio: return "找不到工程音频。请重新导入音频，或改为保存单文件副本。"
            }
        }
    }

    private let directory: URL
    private let queue = DispatchQueue(label: "com.minis.animuse.document-writes", qos: .utility)
    private let fm = FileManager.default
    private let libraryID = UUID()
    private var saveSequence: UInt64 = 0 // serial file lane only
    private var recentSaves = [String: SavedRevision]()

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
        try openSnapshot(id:id,expecting:nil)
    }

    private func openSnapshot(id:String, expecting expected:Stamp?) throws -> (Project, Handle, Data) {
        try queue.sync {
            let url = try self.url(for: id)
            guard let stamp = try self.stamp(at: url) else { throw CocoaError(.fileReadNoSuchFile) }
            if let expected, stamp != expected { throw LibraryError.superseded }
            let bytes = try Data(contentsOf: url, options: .mappedIfSafe)
            let p = try ProjectFile.decode(bytes)
            guard try self.stamp(at: url) == stamp else { throw LibraryError.conflict }
            return (p, Handle(id: id, stamp: stamp), bytes)
        }
    }

    /// Catch up on successful in-app saves already observed by this library.
    /// Foreground return must not begin watching modifications made in Files.
    func savedRevisions(_ ids: Set<String>) -> [SavedRevision] {
        guard ids.count <= 128 else { return [] }
        return queue.sync { ids.sorted().compactMap { recentSaves[$0] } }
    }

    func stillSaved(_ receipt:SavedRevision) -> Bool {
        guard receipt.libraryID == libraryID else { return false }
        return queue.sync {
            guard let url = try? self.url(for:receipt.id), let stamp = try? self.stamp(at:url) else { return false }
            return stamp == receipt.stamp
        }
    }

    /// A coalesced or superseded notice must never authorize a different
    /// file revision. The caller can wait for its own successful save event.
    func openSavedRevision(_ revision: SavedRevision) throws -> Project? {
        guard revision.libraryID == libraryID else { return nil }
        do { return try openSnapshot(id:revision.id,expecting:revision.stamp).0 }
        catch LibraryError.superseded { return nil }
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

    func matchesCurrent(_ handle:Handle) -> Bool {
        queue.sync {
            guard let expected = handle.stamp,let url = try? self.url(for:handle.id),
                  let current = try? self.stamp(at:url) else { return false }
            return expected == current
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

    // This is an encoded document envelope, not a 128 MiB source asset.
    // A legal 96 MiB embedded master pack already occupies 128 MiB in
    // base64 before the project's JSON and other small document fields.
    private static let publicationByteLimit = 192 * 1024 * 1024
    private var publicationDirectory: URL { directory.appendingPathComponent(".animuse-publications",isDirectory:true) }

    private struct PublicationFiles {
        let payload:URL
        let prepared:URL
        let committed:URL
        let document:URL
    }

    private func validatePublicationIdentity(_ identity:MediaIdentity) throws {
        let digest = identity.sha256.utf8
        guard (1...Self.publicationByteLimit).contains(identity.bytes),digest.count == 64,
              digest.allSatisfy({ (48...57).contains($0) || (97...102).contains($0) })
        else { throw LibraryError.conflict }
    }

    private func files(for value:Publication) throws -> PublicationFiles {
        try validatePublicationIdentity(value.identity)
        let token = value.token.uuidString.lowercased()
        let base = publicationDirectory.appendingPathComponent(token,isDirectory:false)
        return .init(payload:base.appendingPathExtension("payload"),
                     prepared:base.appendingPathExtension("prepared"),
                     committed:base.appendingPathExtension("committed"),document:try url(for:value.id))
    }

    private func checkPublicationDirectory() throws {
        // This is never an attachment, user-selected folder or a redirect.
        // Refuse a replaced staging directory rather than reading outside it.
        let values = try publicationDirectory.resourceValues(forKeys:[.isDirectoryKey,.isSymbolicLinkKey])
        guard values.isDirectory == true,values.isSymbolicLink != true else { throw LibraryError.conflict }
    }

    private func syncWrite(_ bytes:Data, at url:URL) throws {
        try bytes.write(to:url,options:.atomic)
        let file = try FileHandle(forWritingTo:url)
        defer { try? file.close() }
        try file.synchronize()
    }

    /// Read only plain files bounded by a trusted receipt. Read into owned
    /// memory: a later edit must not change a mapped staging buffer.
    private func publicationBytes(at url:URL, count:Int? = nil, limit:Int) throws -> (Data,Stamp)? {
        guard let original = try stamp(at:url) else { return nil }
        guard original.size > 0,original.size <= UInt64(limit),
              count.map({ UInt64($0) == original.size }) ?? true else { throw LibraryError.conflict }
        let file = try FileHandle(forReadingFrom:url)
        defer { try? file.close() }
        guard let bytes = try file.read(upToCount:Int(original.size)+1),
              bytes.count == Int(original.size),try stamp(at:url) == original else { throw LibraryError.conflict }
        return (bytes,original)
    }

    private func readReceipt(_ url:URL,expecting value:Publication) throws -> Bool {
        guard let (data,_) = try publicationBytes(at:url,limit:4096) else { return false }
        guard (try? JSONDecoder().decode(Publication.self,from:data)) == value else { throw LibraryError.conflict }
        return true
    }

    /// First write the exact validated UTF-8 bytes to a private tear-resistant
    /// sidecar. The caller MUST persist this reservation in its own manifest
    /// before calling publish(). Staging alone creates no library document.
    func stagePublication(_ project:Project) throws -> Publication {
        let bytes = try Self.encoded(project)
        guard (1...Self.publicationByteLimit).contains(bytes.count) else { throw LibraryError.conflict }
        let identity = PortableMedia.fingerprint(bytes)
        return try queue.sync {
            let value = Publication(id:Self.draft(name:project.name).id,token:UUID(),identity:identity)
            let files = try self.files(for:value)
            try fm.createDirectory(at:publicationDirectory,withIntermediateDirectories:true)
            try checkPublicationDirectory()
            guard try stamp(at:files.document) == nil,try stamp(at:files.payload) == nil,
                  try stamp(at:files.prepared) == nil,try stamp(at:files.committed) == nil else {
                throw LibraryError.conflict
            }
            try syncWrite(bytes,at:files.payload)
            do { try syncWrite(JSONEncoder().encode(value),at:files.prepared) }
            catch {
                // No manifest could have obtained this token. Do not
                // leave a known failed staging pair behind.
                try? fm.removeItem(at:files.prepared)
                try? fm.removeItem(at:files.payload)
                throw error
            }
            return value
        }
    }

    /// Same exact content check as publish(), without inserting, reusing
    /// a write handle or announcing a saved revision. Used by cast recovery
    /// before exposing a pending document or routing the next episode.
    func publicationProject(_ reservation:Publication) throws -> Project {
        try queue.sync {
            let files = try self.files(for:reservation)
            try checkPublicationDirectory()
            guard try readReceipt(files.prepared,expecting:reservation) else { throw LibraryError.conflict }
            // If the leaf already exists (process interrupted after link),
            // do not allow a good stage to hide a changed or corrupt leaf.
            let destination = try stamp(at:files.document) != nil
            if !destination,try readReceipt(files.committed,expecting:reservation) { throw LibraryError.conflict }
            return try exactPublicationProject(at:destination ? files.document : files.payload,identity:reservation.identity)
        }
    }

    func publicationProject(id:String,identity:MediaIdentity) throws -> Project {
        try queue.sync {
            try validatePublicationIdentity(identity)
            return try exactPublicationProject(at:url(for:id),identity:identity)
        }
    }

    private func exactPublicationProject(at leaf:URL,identity:MediaIdentity) throws -> Project {
        guard let (bytes,witness) = try publicationBytes(at:leaf,count:identity.bytes,limit:Self.publicationByteLimit),
              PortableMedia.fingerprint(bytes) == identity else { throw LibraryError.conflict }
        let project = try ProjectFile.decode(bytes)
        guard try stamp(at:leaf) == witness else { throw LibraryError.conflict }
        return project
    }

    /// Commit the immutable staged revision, or reopen ONLY the byte-for-byte
    /// document reserved by this transaction. Atomic no-replace linking makes
    /// even two library instances unable to clobber a competing writer.
    func publish(_ reservation:Publication) throws -> PublishedDocument {
        try queue.sync {
            let files = try self.files(for:reservation),count = reservation.identity.bytes
            try checkPublicationDirectory()
            guard try readReceipt(files.prepared,expecting:reservation) else { throw LibraryError.conflict }
            let committed = try readReceipt(files.committed,expecting:reservation)
            func exact(_ url:URL) throws -> (Data,Stamp)? {
                guard let (bytes,witness) = try publicationBytes(at:url,count:count,limit:Self.publicationByteLimit)
                else { return nil }
                guard PortableMedia.fingerprint(bytes) == reservation.identity else { throw LibraryError.conflict }
                return (bytes,witness)
            }
            var inserted = false
            if try stamp(at:files.document) == nil {
                // Don't resurrect a document the person removed or renamed
                // after a successful publication. A prepared-only record may
                // still publish after interruption before the document write.
                guard !committed,let (payload,_) = try exact(files.payload) else { throw LibraryError.conflict }
                _ = try ProjectFile.decode(payload)
                let temp = publicationDirectory.appendingPathComponent(UUID().uuidString + ".publish")
                // The stage must never share its inode with an editable
                // project. Link a private checked copy, not the draft source.
                defer { try? fm.removeItem(at:temp) }
                try syncWrite(payload,at:temp)
                do {
                    try fm.linkItem(at:temp,to:files.document)
                    inserted = true
                } catch {
                    // A writer could have committed while the copy completed.
                    // Only the readback below can adopt it; never retry by
                    // replacing this destination or searching by a title.
                    guard try stamp(at:files.document) != nil else { throw error }
                }
            }
            guard let (bytes,witness) = try exact(files.document) else { throw LibraryError.conflict }
            let project = try ProjectFile.decode(bytes)
            guard try stamp(at:files.document) == witness else { throw LibraryError.conflict }
            if !committed { try syncWrite(JSONEncoder().encode(reservation),at:files.committed) }
            guard try stamp(at:files.document) == witness else { throw LibraryError.conflict }
            let handle = Handle(id:reservation.id,stamp:witness)
            if inserted { announceSaved(rememberSave(reservation.id,stamp:witness)) }
            return PublishedDocument(project:project,handle:handle,bytes:bytes,inserted:inserted)
        }
    }

    /// The manifest now owns the document's ID. Drop only this transaction's
    /// local staging files. Cleanup retries never touch any public document.
    func finishPublication(_ reservation:Publication) throws {
        try queue.sync {
            let files = try self.files(for:reservation)
            try checkPublicationDirectory()
            guard try readReceipt(files.committed,expecting:reservation) else {
                if try stamp(at:files.prepared) == nil,try stamp(at:files.payload) == nil { return }
                throw LibraryError.conflict
            }
            for url in [files.payload,files.prepared,files.committed] {
                guard try stamp(at:url) != nil else { continue }
                do { try fm.removeItem(at:url) }
                catch let error as CocoaError where error.code == .fileReadNoSuchFile || error.code == .fileNoSuchFile {
                    // Another successful cleanup already removed this record.
                }
            }
        }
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
        try queue.sync {
            let (bytes, receipt) = try saveAndReceipt(project,to:handle)
            announceSaved(receipt)
            return bytes
        }
    }

    // Called on the serial lane; no one can roll the handle forward between
    // taking the save stamp and creating the receipt.
    private func saveAndReceipt(_ project:Project,to handle:Handle) throws -> (Data,SavedRevision) {
        let bytes = try write(project,to:handle)
        guard let stamp = handle.stamp else { throw LibraryError.conflict }
        return (bytes,rememberSave(handle.id,stamp:stamp))
    }

    private func rememberSave(_ id:String,stamp:Stamp) -> SavedRevision {
        saveSequence &+= 1
        let receipt = SavedRevision(id:id,stamp:stamp,libraryID:libraryID,sequence:saveSequence)
        recentSaves[id] = receipt
        if recentSaves.count > 128, let oldest = recentSaves.values.min(by:{ $0.sequence < $1.sequence }) {
            recentSaves.removeValue(forKey:oldest.id)
        }
        return receipt
    }

    func enqueueSave(_ project: Project, to handle: Handle,
                     completion: @escaping @MainActor (Result<Data, Error>) -> Void) {
        queue.async {
            let result = Result { try self.saveAndReceipt(project,to:handle) }
            if case .success((_,let receipt)) = result { self.announceSaved(receipt) }
            DispatchQueue.main.async { completion(result.map { $0.0 }) }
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
