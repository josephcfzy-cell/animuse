import Foundation

/// Document UI boundary only. run.sh injects the actual AppModel importPack
/// method, with a replaceable createDocument result to verify rollback.
enum ProjectStore {
    static var audioDirectory = URL(fileURLWithPath: "/unused")
    static func externalData(at url: URL) throws -> Data { try Data(contentsOf: url) }
}

final class PackHost {
    var allowed = false
    var saved: Project?
    var toast: String?
    var documentName: String { saved?.name ?? "" }
    func showDocumentOpened(_ message: String) { toast = message }
    func showToast(_ message: String, error: Bool) { toast = message }
    func createDocument(_ p: Project) -> Bool {
        if allowed { saved = p }
        return allowed
    }
}
