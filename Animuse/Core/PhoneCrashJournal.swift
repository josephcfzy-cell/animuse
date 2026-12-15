import Foundation

/// Small local journal. A leftover foreground marker is only a hint; it
/// cannot distinguish a crash, force quit, watchdog, or OS termination.
final class PhoneCrashJournal {
    private let directory: URL
    private let lock = NSLock()
    private let manager = FileManager.default
    private var marker: URL { directory.appendingPathComponent("foreground.marker") }
    private var previous: URL { directory.appendingPathComponent("previous-session.txt") }

    init(directory: URL) { self.directory = directory }

    private func ensureDirectory() throws {
        try manager.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    func recoverPrevious() throws {
        lock.lock(); defer { lock.unlock() }
        try ensureDirectory()
        guard manager.fileExists(atPath: marker.path) else { return }
        let stamp = (try? String(contentsOf: marker, encoding: .utf8)) ?? "unknown"
        let report = "上次前台会话未记录正常结束。\n开始时间：\(stamp)\n这不是已确认的崩溃；也可能是强制退出或系统终止。\n"
        try Data(report.utf8).write(to: previous, options: .atomic)
        try manager.removeItem(at: marker)
    }

    func markActive() throws {
        lock.lock(); defer { lock.unlock() }
        try ensureDirectory()
        guard !manager.fileExists(atPath: marker.path) else { return }
        try Data(ISO8601DateFormatter().string(from: Date()).utf8).write(to: marker, options: .atomic)
    }

    func markInactive() throws {
        lock.lock(); defer { lock.unlock() }
        if manager.fileExists(atPath: marker.path) { try manager.removeItem(at: marker) }
    }

    func recordDiagnostic(_ data: Data) throws {
        lock.lock(); defer { lock.unlock() }
        try ensureDirectory()
        guard !data.isEmpty, data.count <= 2 * 1024 * 1024 else { throw CocoaError(.fileWriteOutOfSpace) }
        let file = directory.appendingPathComponent("metrickit-\(UUID().uuidString).json")
        try data.write(to: file, options: .atomic)
        for old in try diagnostics().dropFirst(5) { try manager.removeItem(at: old) }
    }

    private func diagnostics() throws -> [URL] {
        try manager.contentsOfDirectory(at: directory, includingPropertiesForKeys: [.contentModificationDateKey])
            .filter { $0.lastPathComponent.hasPrefix("metrickit-") && $0.pathExtension == "json" }
            .sorted {
                let a = (try? $0.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
                let b = (try? $1.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
                return a == b ? $0.lastPathComponent > $1.lastPathComponent : a > b
            }
    }

    func reports() throws -> [URL] {
        lock.lock(); defer { lock.unlock() }
        try ensureDirectory()
        return (manager.fileExists(atPath: previous.path) ? [previous] : []) + (try diagnostics())
    }

    func clearReports() throws {
        lock.lock(); defer { lock.unlock() }
        try ensureDirectory()
        for file in try diagnostics() { try manager.removeItem(at: file) }
        if manager.fileExists(atPath: previous.path) { try manager.removeItem(at: previous) }
    }
}
