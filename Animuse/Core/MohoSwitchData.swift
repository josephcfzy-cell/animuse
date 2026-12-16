import Foundation

/// The published MohoSwitch1 table is UTF-8 line data, not a project,
/// expression, media path or script. It does not carry a frame rate.
enum MohoSwitchData {
    static let maxBytes = 1_048_576
    static let maxRows = 4_000
    struct Entry: Equatable {
        let frame: Int     // one-based, first picture at time zero
        let name: String
    }
    enum Problem: Error { case syntax, range, limit }

    static func validName(_ s: String) -> Bool {
        !s.isEmpty && s.count <= 128 && s.utf8.count <= 512 &&
        s == s.trimmingCharacters(in:.whitespacesAndNewlines) &&
        s.rangeOfCharacter(from:.controlCharacters.union(.newlines)) == nil
    }

    static func parse(_ data: Data, maximumFrame: Int) throws -> [Entry] {
        guard data.count <= maxBytes else { throw Problem.limit }
        guard var text = String(data:data,encoding:.utf8) else { throw Problem.syntax }
        if text.first == "\u{feff}" { text.removeFirst() }
        let lines = text.replacingOccurrences(of:"\r\n",with:"\n").split(separator:"\n")
        guard lines.first == "MohoSwitch1", lines.count > 1 else { throw Problem.syntax }
        guard lines.count <= maxRows+1 else { throw Problem.limit }
        var rows: [Entry] = []
        for line in lines.dropFirst() {
            let fields = line.split(maxSplits:1,whereSeparator:{ $0 == " " || $0 == "\t" })
            guard fields.count == 2, fields[0].utf8.allSatisfy({ (48...57).contains($0) }),
                  let frame = Int(fields[0]) else { throw Problem.syntax }
            let name = fields[1].trimmingCharacters(in:.whitespaces)
            guard validName(name) else { throw Problem.syntax }
            guard frame > (rows.last?.frame ?? 0), frame <= maximumFrame else { throw Problem.range }
            rows.append(.init(frame:frame,name:name))
        }
        return rows
    }
}
