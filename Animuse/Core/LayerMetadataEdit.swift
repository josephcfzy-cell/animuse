import Foundation

enum LayerMetadataEdit {
    enum Problem: Error, LocalizedError {
        case invalid, target, readOnly, stale
        var errorDescription: String? {
            switch self {
            case .invalid: return "请检查标签或注释：最多 32 个标签、每个 32 字，注释最多 1000 字。"
            case .target: return "请选取 1 到 64 个有效且不重复的图层。"
            case .readOnly: return "引用图层的制作信息来自源工程。请改源工程，或先解除该引用。"
            case .stale: return "工程已有改动。请重新打开制作信息再保存。"
            }
        }
    }

    enum Visibility: String, CaseIterable {
        case any, visible, hidden
        var title: String {
            switch self {
            case .any: return "全部"; case .visible: return "未隐藏"; case .hidden: return "已隐藏"
            }
        }
    }

    struct Query: Equatable {
        var text: String = ""
        var tags: [String] = []
        var matchAll: Bool = true
        var color: LayerProduction.Color? = nil
        var kind: LayerKind? = nil
        var visibility: Visibility = .any
    }

    enum Command {
        case replace(ids: [UUID], tags: [String], note: String, color: LayerProduction.Color?)
        case clear(ids: [UUID])
    }

    static func localIDs(in project: Project) -> Set<UUID> {
        let referenced = Set(project.linkedSceneList.flatMap { $0.layers.values })
        // The outer placement is host-authored; nested outer placements are
        // already mapped as source layers, and remain source-owned.
        return Set(project.layers.map(\.id)).subtracting(referenced)
    }

    @discardableResult
    static func apply(_ command: Command, in project: inout Project) throws -> Int {
        let ids: [UUID], metadata: LayerProduction?
        switch command {
        case let .replace(a, tags, note, color):
            guard let clean = LayerProduction.cleanedTags(tags),
                  let text = LayerProduction.cleanedNote(note) else { throw Problem.invalid }
            ids = a
            metadata = clean.isEmpty && text.isEmpty && color == nil ? nil :
                LayerProduction(tags: clean, note: text, color: color)
        case .clear(let a):
            ids = a
            metadata = nil
        }
        let wanted = Set(ids)
        guard (1...64).contains(ids.count), wanted.count == ids.count else { throw Problem.target }
        let positions = project.layers.indices.filter { wanted.contains(project.layers[$0].id) }
        guard positions.count == ids.count else { throw Problem.target }
        guard wanted.isSubset(of: localIDs(in: project)) else { throw Problem.readOnly }
        var count = 0
        for i in positions where project.layers[i].production != metadata {
            project.layers[i].production = metadata
            count += 1
        }
        return count
    }

    /// Saved eye toggles, including hidden ancestors. This deliberately does
    /// not sample opacity or Switch choices at the current playback time.
    static func search(_ query: Query, in project: Project) throws -> [Layer] {
        guard query.text.utf8.count <= 1024, query.text.count <= 200,
              let requested = LayerProduction.cleanedTags(query.tags) else { throw Problem.invalid }
        let tags = Set(requested.map(LayerProduction.folded))
        let pieces = LayerProduction.folded(query.text).split(whereSeparator: \.isWhitespace).map(String.init)
        var layers = [UUID: Layer]()
        for layer in project.layers where layers[layer.id] == nil { layers[layer.id] = layer }
        var visibility = [UUID:Bool]()
        func shown(_ start: UUID) -> Bool {
            var cursor: UUID? = start
            var visited = Set<UUID>()
            var value = true
            while let id = cursor {
                if let saved = visibility[id] { value = saved; break }
                guard visited.insert(id).inserted, let layer = layers[id], layer.visible else {
                    value = false; break
                }
                cursor = layer.parentID
            }
            for id in visited { visibility[id] = value }
            return value
        }
        return project.sortedLayers.reversed().filter { layer in
            if let kind = query.kind, layer.kind != kind { return false }
            if let color = query.color, layer.production?.color != color { return false }
            if query.visibility != .any, shown(layer.id) != (query.visibility == .visible) { return false }
            if !tags.isEmpty {
                let owned = Set((layer.production?.tags ?? []).map(LayerProduction.folded))
                if query.matchAll ? !tags.isSubset(of: owned) : tags.isDisjoint(with: owned) { return false }
            }
            if !pieces.isEmpty {
                let corpus = ([layer.name, layer.production?.note ?? ""] + (layer.production?.tags ?? []))
                    .map(LayerProduction.folded)
                if !pieces.allSatisfy({ piece in corpus.contains(where: { $0.contains(piece) }) }) { return false }
            }
            return true
        }
    }
}
