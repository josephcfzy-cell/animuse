import Foundation

/// What the app was asked, what it did and what went wrong, kept so a problem on someone's phone can be
/// read afterwards. Keys never get in: anything that looks like one is masked before it is stored.
public final class DiagLog {
    public struct Entry: Identifiable, Hashable {
        public let id: Int
        public let stamp: String      // HH:mm:ss.SSS
        public let category: String
        public let message: String
        public var line: String { "\(stamp) [\(category)] \(message)" }
    }

    public static let shared = DiagLog()
    public static let maxLines = 400

    public let fileURL: URL
    private let queue = DispatchQueue(label: "animuse.diaglog", qos: .utility)
    private let lock = NSLock()
    private var entries: [Entry] = []
    private var nextID = 0
    private let formatter: DateFormatter

    public init(fileURL: URL = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("animuse-log.txt")) {
        self.fileURL = fileURL
        formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "HH:mm:ss.SSS"
    }

    public static func note(_ category: String, _ message: String) { shared.add(category, message) }
    public static func error(_ category: String, _ message: String) { shared.add("错误·" + category, message) }

    public func add(_ category: String, _ message: String) {
        let clean = String(DiagLog.redacted(message).components(separatedBy:.newlines).joined(separator:" ").prefix(1024))
        lock.lock()
        nextID += 1
        let entry = Entry(id: nextID, stamp: formatter.string(from: Date()), category: category, message: clean)
        entries.append(entry)
        if entries.count > DiagLog.maxLines { entries.removeFirst(entries.count - DiagLog.maxLines) }
        let all = entries
        // A few hundred short lines: rewriting the file is simpler than trimming it in place.
        queue.async { try? (all.map { $0.line }.joined(separator: "\n") + "\n").write(to: self.fileURL, atomically: true, encoding: .utf8) }
        lock.unlock()
    }

    public var lines: [Entry] {
        lock.lock()
        defer { lock.unlock() }
        return entries
    }

    public var text: String { lines.map { $0.line }.joined(separator: "\n") }

    public func clear() {
        lock.lock()
        entries = []
        queue.async { try? "".write(to: self.fileURL, atomically: true, encoding: .utf8) }
        lock.unlock()
    }

    /// Waits until everything added so far is on disk.
    public func flush() { queue.sync {} }

    /// Earlier runs, oldest first.
    public func loadFromDisk() {
        guard let raw = try? String(contentsOf: fileURL, encoding: .utf8) else { return }
        var loaded: [Entry] = []
        for line in raw.split(separator: "\n").suffix(DiagLog.maxLines) {
            // "HH:mm:ss.SSS [category] message"
            let parts = line.split(separator: " ", maxSplits: 2, omittingEmptySubsequences: false).map(String.init)
            guard parts.count == 3, parts[1].hasPrefix("["), parts[1].hasSuffix("]") else { continue }
            nextID += 1
            loaded.append(Entry(id: nextID, stamp: parts[0], category: String(parts[1].dropFirst().dropLast()), message: parts[2]))
        }
        lock.lock()
        entries = loaded
        lock.unlock()
    }

    private static let patterns: [(pattern: String, template: String)] = [
        (#"(?i)((?:api[_\- ]?key|token|secret|password|authorization|密钥|密码)["']?\s*[:=：]\s*["']?)(?:bearer\s+)?[^\s,;"']+"#, "$1…"),
        (#"sk-[A-Za-z0-9_\-]{6,}"#, "sk-…"),
        (#"(?i)(bearer\s+)[A-Za-z0-9._\-]{6,}"#, "$1…"),
        (#"(?i)((?:api[_\- ]?key|\bkey|token|secret|password|authorization)\s*[:=]\s*[\"']?)[^\s,;\"']{4,}"#, "$1…"),
        (#"\b[A-Fa-f0-9\-]{32,}\b"#, "…"),
    ]

    /// Replaces anything that looks like a key or token with an ellipsis.
    public static func redacted(_ s: String) -> String {
        var out = s
        for (pattern, template) in patterns {
            guard let re = try? NSRegularExpression(pattern: pattern) else { continue }
            let ns = out as NSString
            out = re.stringByReplacingMatches(in: out, range: NSRange(location: 0, length: ns.length), withTemplate: template)
        }
        return out
    }
}
