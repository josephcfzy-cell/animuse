import Foundation
import Security
import UniformTypeIdentifiers

enum Keychain {
    @discardableResult
    static func save(key: String, value: String, deviceOnly: Bool = false) -> Bool {
        let data = Data(value.utf8)
        let base: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrAccount as String: key,
            kSecAttrService as String: "Animuse",
        ]
        // Do not erase the previous credential if an update fails (e.g. device locked).
        if value.isEmpty {
            let status = SecItemDelete(base as CFDictionary)
            return status == errSecSuccess || status == errSecItemNotFound
        }
        var changes: [String: Any] = [kSecValueData as String: data]
        if deviceOnly {
            changes[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        }
        let status = SecItemUpdate(base as CFDictionary, changes as CFDictionary)
        if status != errSecItemNotFound { return status == errSecSuccess }
        var attrs = base
        attrs[kSecValueData as String] = data
        attrs[kSecAttrAccessible as String] = deviceOnly
            ? kSecAttrAccessibleWhenUnlockedThisDeviceOnly : kSecAttrAccessibleAfterFirstUnlock
        return SecItemAdd(attrs as CFDictionary, nil) == errSecSuccess
    }

    static func load(key: String) -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrAccount as String: key,
            kSecAttrService as String: "Animuse",
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        var item: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess, let data = item as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }
}

enum ProjectStore {
    static var documents: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
    }
    static var autosaveURL: URL { documents.appendingPathComponent("autosave.animuse") }
    static var exportsDirectory: URL {
        let url = documents.appendingPathComponent("Exports", isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }
    static var audioDirectory: URL {
        let url = documents.appendingPathComponent("Audio", isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    // MARK: - Projects & backups

    static let library = DocumentLibrary(directory: documents.appendingPathComponent("Projects", isDirectory: true))
    typealias DocSummary = DocumentLibrary.DocSummary

    static func listDocuments() -> [DocSummary] { library.list() }

    static func renameDoc(id: String, to name: String) throws -> String {
        let (project, handle) = try library.open(id: id)
        return try library.rename(handle, project: project, to: name).1.id
    }

    static func audioURL(fileName: String) -> URL? {
        DocumentLibrary.audioURL(fileName: fileName, in: audioDirectory)
    }

    /// Read-only migration source from before the multi-document library. Never
    /// overwrite this file with the last window that happened to finish saving.
    static func loadAutosave() -> Project? {
        guard let data = try? Data(contentsOf: autosaveURL, options: .mappedIfSafe) else { return nil }
        return try? ProjectFile.decode(data)
    }

    /// Import a copy; never write an external original without explicit intent.
    static func externalData(at url: URL) throws -> Data {
        guard url.isFileURL else { throw CocoaError(.fileReadUnsupportedScheme) }
        let accessed = url.startAccessingSecurityScopedResource()
        defer { if accessed { url.stopAccessingSecurityScopedResource() } }
        var error: NSError?
        var result: Result<Data, Error>?
        NSFileCoordinator(filePresenter: nil).coordinate(readingItemAt: url, options: .withoutChanges, error: &error) { coordinatedURL in
            // Own these bytes after leaving the coordinated/security-scoped access.
            result = Result { try Data(contentsOf: coordinatedURL) }
        }
        if let error { throw error }
        guard let result else { throw CocoaError(.fileReadUnknown) }
        return try result.get()
    }

    static func load(url: URL) throws -> Project {
        try ProjectFile.decode(externalData(at: url))
    }

    static func saveCopy(_ project: Project, suggestedName: String) throws -> URL {
        let url = DocumentLibrary.copyDestination(in: documents, suggestedName: suggestedName, extension: "animuse")
        try DocumentLibrary.encoded(project).write(to: url, options: .atomic)
        return url
    }

    static var packType: UTType { UTType(filenameExtension: "animuse-pack") ?? .zip }

    static func savePackCopy(_ project: Project, audioURL: URL?, suggestedName: String) throws -> URL {
        guard project.audio == nil || audioURL != nil else { throw DocumentLibrary.LibraryError.missingAudio }
        let url = DocumentLibrary.copyDestination(in: documents, suggestedName: suggestedName, extension: "animuse-pack")
        try ProjectPack.save(project, audioURL: audioURL, to: url, sourceDirectory: audioDirectory)
        return url
    }

    // MARK: - iCloud

    /// Container discovery can block for seconds; views read only the result.
    @MainActor private(set) static var cloudDirectory: URL?
    private static let cloudWrites = DispatchQueue(label: "com.minis.animuse.cloud-writes", qos: .utility)

    static func probeCloudDirectory(_ completion: @escaping @MainActor (Bool) -> Void) {
        DispatchQueue.global(qos: .utility).async {
            let dir = FileManager.default.url(forUbiquityContainerIdentifier: nil)?
                .appendingPathComponent("Documents/Animuse", isDirectory: true)
            let resolved = dir.flatMap { url -> URL? in
                do {
                    try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
                    return url
                } catch { return nil }
            }
            DispatchQueue.main.async {
                cloudDirectory = resolved
                completion(resolved != nil)
            }
        }
    }

    @MainActor static func listCloud() -> [DocSummary] {
        guard let dir = cloudDirectory else { return [] }
        return DocumentLibrary.summaries(in: dir)
    }

    /// An accepted local write to iCloud Drive is not a guarantee of server sync.
    static func enqueueCloudCopy(_ data: Data, id: String, directory: URL,
                                 completion: @escaping @MainActor (Error?) -> Void) {
        cloudWrites.async {
            let url = directory.appendingPathComponent(id + ".animuse")
            var error: NSError?
            var writeError: Error?
            NSFileCoordinator(filePresenter: nil).coordinate(writingItemAt: url, options: .forReplacing, error: &error) { destination in
                do {
                    if let conflicts = NSFileVersion.unresolvedConflictVersionsOfItem(at: destination), !conflicts.isEmpty {
                        throw DocumentLibrary.LibraryError.conflict
                    }
                    try data.write(to: destination, options: .atomic)
                } catch { writeError = error }
            }
            let failure: Error? = writeError ?? error
            DispatchQueue.main.async { completion(failure) }
        }
    }
}
