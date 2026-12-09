import Foundation
import Security
import UniformTypeIdentifiers

enum Keychain {
    @discardableResult
    static func save(key: String, value: String) -> Bool {
        let data = Data(value.utf8)
        let base: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrAccount as String: key,
            kSecAttrService as String: "Animuse",
        ]
        SecItemDelete(base as CFDictionary)
        var attrs = base
        attrs[kSecValueData as String] = data
        attrs[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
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

    // MARK: Multi-document library (Documents/Projects/<name>-<uuid>.animuse)

    struct DocSummary: Identifiable, Hashable {
        var id: String
        var name: String
        var modified: Date
        var url: URL
    }

    static var projectsDirectory: URL {
        let url = documents.appendingPathComponent("Projects", isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    static func docURL(id: String) -> URL { projectsDirectory.appendingPathComponent(id + ".animuse") }

    static func newDocID(name: String) -> String {
        let safe = name.replacingOccurrences(of: "/", with: "-").replacingOccurrences(of: ":", with: "-")
        return "\(safe)-\(UUID().uuidString.prefix(8))"
    }

    static func listDocuments() -> [DocSummary] {
        let urls = (try? FileManager.default.contentsOfDirectory(at: projectsDirectory, includingPropertiesForKeys: [.contentModificationDateKey])) ?? []
        return urls.filter { $0.pathExtension == "animuse" }.compactMap { url in
            let id = url.deletingPathExtension().lastPathComponent
            guard let date = try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate else { return nil }
            // id = "<name>-<8 hex chars>"
            let name = id.count > 9 ? String(id.dropLast(9)) : id
            return DocSummary(id: id, name: name.isEmpty ? id : name, modified: date, url: url)
        }.sorted { $0.modified > $1.modified }
    }

    static func saveDoc(id: String, project: Project) throws {
        let data = try encoder.encode(project)
        try data.write(to: docURL(id: id), options: .atomic)
    }

    static func loadDoc(id: String) throws -> Project {
        try JSONDecoder().decode(Project.self, from: Data(contentsOf: docURL(id: id)))
    }

    static func deleteDoc(id: String) {
        try? FileManager.default.removeItem(at: docURL(id: id))
    }

    static func renameDoc(id: String, to name: String) throws -> String {
        let project = try loadDoc(id: id)
        let newID = newDocID(name: name)
        try saveDoc(id: newID, project: project)
        deleteDoc(id: id)
        return newID
    }

    static func duplicateDoc(id: String) throws -> String {
        let project = try loadDoc(id: id)
        let newID = newDocID(name: (project.name.isEmpty ? id : project.name) + " 副本")
        try saveDoc(id: newID, project: project)
        return newID
    }

    /// JSONEncoder is not documented as thread-safe (autosave, export and iCloud can overlap) – one per call.
    static func makeEncoder() -> JSONEncoder {
        let e = JSONEncoder()
        e.outputFormatting = [.sortedKeys]
        return e
    }
    static var encoder: JSONEncoder { makeEncoder() }

    static func saveAutosave(_ project: Project) {
        if let data = try? encoder.encode(project) {
            try? data.write(to: autosaveURL, options: .atomic)
        }
    }

    static func loadAutosave() -> Project? {
        guard let data = try? Data(contentsOf: autosaveURL) else { return nil }
        return try? JSONDecoder().decode(Project.self, from: data)
    }

    static func load(url: URL) throws -> Project {
        let accessed = url.startAccessingSecurityScopedResource()
        defer { if accessed { url.stopAccessingSecurityScopedResource() } }
        let data = try Data(contentsOf: url)
        return try JSONDecoder().decode(Project.self, from: data)
    }

    static func save(_ project: Project, to url: URL) throws {
        let data = try encoder.encode(project)
        let accessed = url.startAccessingSecurityScopedResource()
        defer { if accessed { url.stopAccessingSecurityScopedResource() } }
        try data.write(to: url, options: .atomic)
    }

    // MARK: Pack & iCloud

    static var packType: UTType { UTType(filenameExtension: "animuse-pack") ?? .zip }

    static func savePackCopy(_ project: Project, audioURL: URL?, suggestedName: String) throws -> URL {
        let safe = suggestedName.replacingOccurrences(of: "/", with: "-").replacingOccurrences(of: ":", with: "-")
        let url = documents.appendingPathComponent((safe.isEmpty ? "Project" : safe) + ".animuse-pack")
        try ProjectPack.save(project, audioURL: audioURL, to: url)
        return url
    }

    /// Ubiquity container folder for iCloud Drive (nil when the account/entitlement is unavailable).
    /// `url(forUbiquityContainerIdentifier:)` can block for seconds, so it is probed once in the background
    /// (`probeCloudDirectory`) and views only read the cached value.
    private static var _cloudDir: URL?? 
    static var cloudDirectory: URL? {
        if let cached = _cloudDir { return cached }
        return resolveCloudDirectory()
    }

    static func resolveCloudDirectory() -> URL? {
        guard let base = FileManager.default.url(forUbiquityContainerIdentifier: nil) else { return nil }
        let dir = base.appendingPathComponent("Documents/Animuse", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    /// Kick off once at launch; completion runs on the main queue.
    static func probeCloudDirectory(_ completion: @escaping (Bool) -> Void) {
        DispatchQueue.global(qos: .utility).async {
            let dir = resolveCloudDirectory()
            DispatchQueue.main.async {
                _cloudDir = .some(dir)
                completion(dir != nil)
            }
        }
    }

    static func listCloud() -> [DocSummary] {
        guard let dir = cloudDirectory else { return [] }
        let urls = (try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: [.contentModificationDateKey])) ?? []
        return urls.filter { $0.pathExtension == "animuse" }.compactMap { url in
            guard let date = try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate else { return nil }
            let id = url.deletingPathExtension().lastPathComponent
            let name = id.count > 9 ? String(id.dropLast(9)) : id
            return DocSummary(id: id, name: name, modified: date, url: url)
        }.sorted { $0.modified > $1.modified }
    }

    /// A shareable copy in the app's Documents folder (visible in Files app).
    static func saveCopy(_ project: Project, suggestedName: String) throws -> URL {
        let safe = suggestedName.replacingOccurrences(of: "/", with: "-").replacingOccurrences(of: ":", with: "-")
        let name = safe.hasSuffix(".animuse") ? safe : safe + ".animuse"
        let url = documents.appendingPathComponent(name)
        let data = try encoder.encode(project)
        try data.write(to: url, options: .atomic)
        return url
    }
}
