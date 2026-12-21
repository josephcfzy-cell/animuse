import Foundation

/// The finder only indexes actual approved in-document executors. It never
/// executes a proposal, reads a linked asset, or asks a provider what exists.
enum StudioToolFinder {
    static let pageSize = 8
    static let usage = "例如：「查找AI工具 样式」「查找AI工具 样式 第2页」「检查AI工具 新建共享样式」。"

    struct Query: Equatable {
        let keyword: String
        let page: Int

        static func parse(_ raw: String) -> Query? {
            guard raw.utf8.count <= 170,
                  raw.rangeOfCharacter(from:.controlCharacters.union(CharacterSet(charactersIn:"/\\;；：:"))) == nil,
                  let m = StudioPhrases.match(#"(.+?)(?: +第 *([1-9][0-9]?) *页)?"#, raw),
                  let keyword = StudioToolFinder.text(m[1]),
                  keyword.utf8.count <= 96 else { return nil }
            let page = Int(m[2]) ?? 1
            guard (1...99).contains(page), !keyword.hasPrefix("第") || !keyword.hasSuffix("页") else { return nil }
            return .init(keyword:keyword,page:page)
        }

        var target: String { keyword + (page > 1 ? " 第\(page)页" : "") }
    }

    struct Entry: Equatable, Identifiable {
        let id: String
        let title: String
        let contract: String
    }

    static func text(_ source: String) -> String? {
        let s = source.trimmingCharacters(in:.whitespaces)
        guard !s.isEmpty, s.utf8.count <= 96,
              s.rangeOfCharacter(from:.controlCharacters.union(CharacterSet(charactersIn:"/\\;,；，：:"))) == nil else { return nil }
        return s
    }

    static func folded(_ source: String) -> String {
        source.precomposedStringWithCanonicalMapping.lowercased().filter { !$0.isWhitespace }
    }

    static let entries = StudioToolScope.contracts.map { pair in
        Entry(id:pair.key,title:ChatPlanner.labels[pair.key] ?? pair.key,contract:pair.value)
    }.sorted { $0.id < $1.id }
    static let titles = Dictionary(grouping:entries,by:{ folded($0.title) })

    /// Chinese names/English IDs are aliases only for complete, unique
    /// matches. Search rank and descriptions cannot choose a write tool.
    static func id(_ name: String) -> String? {
        guard let word = text(name) else { return nil }
        if StudioToolScope.validID(word), StudioToolScope.contracts[word] != nil { return word }
        guard let found = titles[folded(word)], found.count == 1 else { return nil }
        return found[0].id
    }

    static func matches(_ keyword: String) -> [Entry] {
        let key = folded(keyword)
        let words = keyword.lowercased().split(separator:" ").map(String.init)
        guard !key.isEmpty else { return [] }
        func rank(_ e: Entry) -> Int? {
            let title = folded(e.title), desc = e.contract.lowercased()
            if e.id == key { return 0 }
            if title == key { return 1 }
            if title.contains(key) || e.id.contains(key) { return 2 }
            if !words.isEmpty && words.allSatisfy({ desc.contains($0) }) { return 3 }
            return nil
        }
        var ranked: [(weight:Int, entry:Entry)] = []
        for entry in entries {
            if let weight = rank(entry) { ranked.append((weight,entry)) }
        }
        ranked.sort { a,b in
            if a.weight != b.weight { return a.weight < b.weight }
            return a.entry.id < b.entry.id
        }
        return ranked.map(\.entry)
    }

    static func report(_ raw: String, project: Project) -> String {
        guard let q = Query.parse(raw), q.target == raw else { return usage }
        let items = matches(q.keyword)
        guard !items.isEmpty else {
            return "没有找到与「\(q.keyword)」匹配的可预演编辑工具。未改动工程。\n" + usage
        }
        let pages = (items.count + pageSize - 1) / pageSize
        guard q.page <= pages else { return "搜索共 \(pages) 页，请尝试更小的页码。未改动工程。" }
        let result = items.dropFirst((q.page-1)*pageSize).prefix(pageSize).map { e -> String in
            let gate = StudioRegistry.byID[e.id]?.prerequisite(in:project)
            // A nil coarse gate never claims that any supplied target is ready.
            let message = gate.map { "前置条件未满足（\($0)）" } ?? "具体目标与参数由预演验证"
            let restriction = StudioToolScope.excludedAgentEdits.contains(e.id) ? " · " + StudioToolScope.separateRequestNote : ""
            return "- " + e.title + " · " + e.id + " · " + message + restriction
        }
        var lines = ["可预演工具 · \(items.count) 项 · 第 \(q.page)/\(pages) 页"] + result
        if q.page < pages { lines.append("下一页：查找AI工具 \(q.keyword) 第\(q.page+1)页") }
        lines.append("详情：检查AI工具 \(items[(q.page-1)*pageSize].id)")
        return lines.joined(separator:"\n")
    }

    static func selectionError(_ name:String) -> String {
        if let matches = titles[folded(name)], matches.count > 1 {
            return "「\(name)」对应多个编辑工具，请选一个 ID：" + matches.prefix(pageSize).map(\.id).joined(separator:"、")
        }
        return "没有这个可预演编辑工具。可以先按名称搜索。\n" + usage
    }
}
