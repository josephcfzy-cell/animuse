import Foundation

/// A patch names exact existing JSON values, never a new key, a model
/// provided path or an archive member. Unrecognised fields, including
/// unusually precise numbers, are copied verbatim rather than decoded and
/// re-encoded via NSNumber. The JSON has already passed MohoExchange.prepared.
final class MohoSplice {
    typealias Failure = MohoOverlay.Failure
    private final class Node {
        var children = [String: Node]()
        var replacement: Data?
        var tail: Data?
        var insertions = [Int:Data]()
        var permutation: [Int]?
    }
    private let root = Node()
    private let data: [UInt8]
    private var pos = 0, copiedTo = 0, pending = 0, bytesReserved = 0
    private var output = Data()
    private var reorderedBytes = 0
    private(set) var retained = 0
    private(set) var referenceFields = 0
    private(set) var noteFields = 0
    private(set) var count = 0

    init(_ input: Data) { data = Array(input) }

    private func locate(_ path: [String]) throws -> Node {
        guard !path.isEmpty, count < 40_000 else { throw Failure.budget }
        var node = root
        for key in path {
            guard node.replacement == nil, node.tail == nil else { throw Failure.collision }
            if node.children[key] == nil { node.children[key] = Node() }
            node = node.children[key]!
        }
        guard node.replacement == nil, node.tail == nil, node.permutation == nil else { throw Failure.collision }
        return node
    }

    /// Indices always refer to the original array, as do any scalar edits
    /// within it. A permutation cannot duplicate, drop or invent a value.
    func reorder(_ path: [String], sourceIndices: [Int]) throws {
        guard (2...1024).contains(sourceIndices.count), Set(sourceIndices) == Set(sourceIndices.indices),
              sourceIndices != Array(sourceIndices.indices) else { throw Failure.structure }
        let node = try locate(path)
        guard node.insertions.isEmpty else { throw Failure.collision }
        node.permutation = sourceIndices
        count += 1
    }

    func replace(_ path: [String], _ new: Any) throws {
        let node = try locate(path)
        guard node.children.isEmpty, node.insertions.isEmpty else { throw Failure.collision }
        let data = try JSONSerialization.data(withJSONObject: new, options: [.fragmentsAllowed, .withoutEscapingSlashes])
        bytesReserved += data.count
        guard bytesReserved <= MohoExchange.maxJSON else { throw Failure.budget }
        node.replacement = data
        count += 1
    }

    /// Replace the edited timeline entries without re-encoding the
    /// original setup entry (an arbitrary valid JSON scalar or object).
    func replaceArrayTail(_ path:[String], _ entries:[Any]) throws {
        let node = try locate(path)
        guard node.children.isEmpty, node.insertions.isEmpty else { throw Failure.collision }
        let encoded = try JSONSerialization.data(withJSONObject:entries,options:[.sortedKeys,.withoutEscapingSlashes])
        var tail = entries.isEmpty ? Data() : Data([44])
        tail.append(contentsOf:encoded.dropFirst().dropLast())
        bytesReserved += tail.count
        guard bytesReserved <= MohoExchange.maxJSON else { throw Failure.budget }
        node.tail = tail
        count += 1
    }

    /// Insert after original array positions without rewriting either neighbor
    /// or existing scalars; original indices are stable across all patches.
    func insertArray(_ path:[String], after:[Int:[Any]]) throws {
        let node = try locate(path)
        guard node.insertions.isEmpty, !after.isEmpty else { throw Failure.collision }
        guard after.count <= 40_000-count else { throw Failure.budget }
        for (index,entries) in after {
            guard index >= 0, !entries.isEmpty else { throw Failure.structure }
            let values = try JSONSerialization.data(withJSONObject:entries,options:[.sortedKeys,.withoutEscapingSlashes])
            var data = Data([44])
            data.append(contentsOf:values.dropFirst().dropLast())
            bytesReserved += data.count
            guard bytesReserved <= MohoExchange.maxJSON else { throw Failure.budget }
            node.insertions[index] = data
            count += 1
        }
    }

    private func spaces() {
        while pos < data.count {
            switch data[pos] { case 9, 10, 13, 32: pos += 1; default: return }
        }
    }

    private func take(_ x: UInt8) -> Bool {
        guard pos < data.count, data[pos] == x else { return false }
        pos += 1
        return true
    }

    private func string(key: Bool = false) throws -> String {
        let start = pos
        guard take(34) else { throw Failure.syntax }
        var escaped = false
        while pos < data.count {
            let c = data[pos]
            pos += 1
            if c == 34 {
                guard key else { return "" }
                guard pos-start <= 4096 else { throw Failure.budget }
                if !escaped { return String(decoding: data[start+1 ..< pos-1], as: UTF8.self) }
                return try JSONDecoder().decode(String.self, from: Data(data[start..<pos]))
            }
            if c == 92 { escaped = true; pos += 1 }
        }
        throw Failure.syntax
    }

    private func inspect(_ key: String) throws {
        // We do not execute script text, carry script-bearing projects forward
        // automatically, resolve references, or reveal note/path values.
        if pos+1 < data.count, data[pos] == 34, data[pos+1] == 34 { return }
        let k = key.lowercased()
        if k.contains("script") && !k.contains("description") { throw Failure.script }
        if k == "path" || k.hasSuffix("_path") || k == "soundtrack" || k == "switch_data" { referenceFields += 1 }
        if k == "layer_user_comments" || k == "layer_user_tags" { noteFields += 1 }
    }

    private func copyOriginal(to end: Int) throws {
        guard end >= copiedTo, output.count + end - copiedTo <= MohoExchange.maxJSON else { throw Failure.budget }
        output.append(contentsOf: data[copiedTo..<end])
        retained += end - copiedTo
        copiedTo = end
    }

    /// Move whole byte spans after parsing every member and applying child
    /// patches. Keep each separator, whitespace and unedited numeric token
    /// verbatim. Bound cumulative work even for nested permutations.
    private func permute(_ order: [Int], _ spans: [Range<Int>]) throws {
        guard spans.count == order.count, let first = spans.first, let last = spans.last else { throw Failure.structure }
        let range = first.lowerBound..<last.upperBound
        reorderedBytes += range.count
        guard reorderedBytes <= MohoExchange.maxJSON * 2 else { throw Failure.budget }
        var result = Data(capacity: range.count)
        for i in order.indices {
            if i > 0 { result.append(output[spans[i-1].upperBound..<spans[i].lowerBound]) }
            result.append(output[spans[order[i]]])
        }
        guard result.count == range.count else { throw Failure.verification }
        output.replaceSubrange(range, with: result)
        pending -= 1
    }

    private func value(_ node: Node?, depth: Int) throws {
        spaces()
        guard depth <= 96, pos < data.count else { throw Failure.syntax }
        let start = pos
        if (node?.permutation != nil || node?.tail != nil || node?.insertions.isEmpty == false) && data[pos] != 91 { throw Failure.syntax }
        var appendedSpan:Range<Int>?
        if take(123) {
            spaces()
            var keys = Set<String>()
            if !take(125) {
                while true {
                    let key = try string(key: true)
                    guard keys.insert(key).inserted else { throw Failure.collision }
                    spaces()
                    guard take(58) else { throw Failure.syntax }
                    spaces()
                    try inspect(key)
                    try value(node?.children[key], depth: depth+1)
                    spaces()
                    if take(125) { break }
                    guard take(44) else { throw Failure.syntax }
                    spaces()
                }
            }
        } else if take(91) {
            spaces()
            var index = 0, spans = [Range<Int>]()
            var firstEnd:Int?
            let order = node?.permutation
            if !take(93) {
                while true {
                    if let order {
                        guard index < order.count else { throw Failure.structure }
                        spaces()
                        try copyOriginal(to: pos)
                    }
                    let lower = output.count
                    try value(node?.children[String(index)], depth: depth+1)
                    if order != nil {
                        try copyOriginal(to: pos)
                        spans.append(lower..<output.count)
                    }
                    let valueEnd = pos
                    if let insertion = node?.insertions[index] {
                        try copyOriginal(to:valueEnd)
                        guard output.count + insertion.count <= MohoExchange.maxJSON else { throw Failure.budget }
                        output.append(insertion)
                        pending -= 1
                    }
                    if index == 0 { firstEnd = valueEnd }
                    index += 1; spaces()
                    if take(93) {
                        if let firstEnd { appendedSpan = firstEnd..<valueEnd }
                        break
                    }
                    guard take(44) else { throw Failure.syntax }
                }
            }
            if let order { try permute(order, spans) }
        } else if data[pos] == 34 { _ = try string() }
        else {
            while pos < data.count && data[pos] > 32 && data[pos] != 44 && data[pos] != 93 && data[pos] != 125 { pos += 1 }
            guard pos > start else { throw Failure.syntax }
        }
        if let tail = node?.tail {
            guard let span = appendedSpan else { throw Failure.syntax }
            try copyOriginal(to:span.lowerBound)
            guard output.count + tail.count <= MohoExchange.maxJSON else { throw Failure.budget }
            output.append(tail)
            copiedTo = span.upperBound
            pending -= 1
        }
        if let bytes = node?.replacement {
            try copyOriginal(to: start)
            guard output.count + bytes.count <= MohoExchange.maxJSON else { throw Failure.budget }
            output.append(bytes)
            copiedTo = pos
            pending -= 1
        }
    }

    func finish() throws -> Data {
        pending = count
        try value(root, depth: 0)
        spaces()
        guard pending == 0, pos == data.count else { throw Failure.syntax }
        try copyOriginal(to: pos)
        return output
    }
}
