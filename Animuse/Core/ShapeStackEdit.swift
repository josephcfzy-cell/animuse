import Foundation

/// Shape painter order is not a layer z change. Permute the ranges of every
/// shape key so an already animated vertex stays with its original shape.
enum ShapeStackEdit {
    enum Move: String, CaseIterable, Identifiable {
        case forward, backward, front, back, neighbors
        var id: String { rawValue }
        var title: String {
            switch self {
            case .forward: return "向前一位"
            case .backward: return "向后一位"
            case .front: return "置于顶层"
            case .back: return "置于底层"
            case .neighbors: return "使所选形状相邻"
            }
        }
    }
    enum Problem: LocalizedError {
        case input, locked, liquid
        var errorDescription: String? {
            switch self {
            case .input: return "请选中矢量层内的有效形状。"
            case .locked: return "关联工程的画稿不能在此重排。"
            case .liquid: return "请选中完整的液态形状组，底形与运算形状需要一起移动。"
            }
        }
    }
    private static func source(_ id: UUID, in p: Project) throws -> (Int, VectorArt) {
        guard let i = p.layerIndex(id), let art = p.layers[i].art, p.layers[i].kind == .vector,
              (1...2048).contains(art.shapes.count) else { throw Problem.input }
        guard !p.linkedSceneList.contains(where: { $0.layers.values.contains(id) }),
              !p.layers[i].tags.contains(where: { $0.hasPrefix("animuse:linked:") }),
              p.layer(p.layers[i].parentID)?.meshStage == nil else { throw Problem.locked }
        if art.hasArtTracks { try art.validateArtTracks() }
        return (i, art)
    }

    @discardableResult
    static func apply(layerID: UUID, selection: [Int], move: Move, time: Double? = nil, in p: inout Project) throws -> [Int] {
        let (layerIndex, art) = try source(layerID, in: p)
        guard art.shapes.count >= 2, !selection.isEmpty,
              selection.count <= 2048, Set(selection).count == selection.count,
              selection.allSatisfy(art.shapes.indices.contains) else { throw Problem.input }
        if let time, !(0...p.duration).contains(time) { throw ArtKeyError.invalid }
        let selected = Set(selection)
        let blocks = time.map { art.painterBlocks(at: $0) } ?? art.painterBlocks
        let taking = blocks.filter { $0.contains(where: selected.contains) }
        guard taking.allSatisfy({ $0.allSatisfy(selected.contains) }) else { throw Problem.liquid }
        guard move != .neighbors || taking.count >= 2 else { throw Problem.input }
        var placed = blocks
        func marked(_ item: Range<Int>) -> Bool { selected.contains(item.lowerBound) }
        switch move {
        case .front: placed = blocks.filter { !marked($0) } + taking
        case .back: placed = taking + blocks.filter { !marked($0) }
        case .neighbors:
            // Keep the lowest selected block in place. Both selected blocks
            // and gaps retain their previous relative ordering.
            if let first = blocks.firstIndex(where: marked) {
                placed = blocks.filter { !marked($0) }
                placed.insert(contentsOf: taking, at: first)
            }
        case .forward:
            for i in stride(from: placed.count-2, through: 0, by: -1) where marked(placed[i]) && !marked(placed[i+1]) {
                placed.swapAt(i, i+1)
            }
        case .backward:
            for i in 1..<placed.count where marked(placed[i]) && !marked(placed[i-1]) {
                placed.swapAt(i, i-1)
            }
        }
        let order = placed.flatMap { $0 }
        if let time {
            // Store absolute rank for every source slot. Do not permute
            // geometry, path references, or smart dial identities at playback.
            var draft = art
            for (rank, slot) in order.enumerated() {
                var track = draft.shapes[slot].paintOrderTrack ?? Track(defaultValue: Double(slot), isDiscrete: true)
                try track.putArtKey(time: time, value: Double(rank), ease: .linear)
                draft.shapes[slot].paintOrderTrack = track
            }
            try draft.validateArtTracks()
            p.layers[layerIndex].art = draft
            return selection.sorted()
        }
        if placed != blocks { try install(order, layerIndex: layerIndex, art: art, in: &p) }
        return order.indices.filter { selected.contains(order[$0]) }
    }

    static func removeKey(layerID: UUID, at time: Double, in p: inout Project) throws {
        let (i, art) = try source(layerID, in: p)
        guard (0...p.duration).contains(time) else { throw ArtKeyError.invalid }
        var draft = art, changed = false
        for j in draft.shapes.indices {
            guard var track = draft.shapes[j].paintOrderTrack,
                  let k = track.keys.firstIndex(where: { abs($0.time - time) <= 1e-8 }) else { continue }
            track.keys.remove(at: k)
            draft.shapes[j].paintOrderTrack = track.isEmpty ? nil : track
            changed = true
        }
        guard changed else { throw ArtKeyError.missing }
        p.layers[i].art = draft
    }

    /// Match the native cluster rule without changing the meaning of old
    /// documents on load: normalize only when an author changes the mode.
    /// Mode changes and their dependent remaps are one atomic transaction.
    @discardableResult
    static func configure(layerID: UUID, at index: Int, operation: LiquidOperation,
                          rounding: Double = 0, hollow: Bool = false, in p: inout Project) throws -> Int {
        let (i, art) = try source(layerID, in: p)
        guard art.shapes.indices.contains(index), index > 0 || operation == .normal else { throw Problem.input }
        var draft = p
        var order = Array(art.shapes.indices)
        if art.shapes[index].liquidMode != operation {
            let after = order[(index+1)...].first { art.shapes[$0].liquidMode == .normal } ?? order.count
            let before = order.prefix(index).last { art.shapes[$0].liquidMode == .normal } ?? 0
            let operands = order[(before+1)..<after].filter { $0 != index }
            func overlay(_ mode: LiquidOperation) -> Bool { mode.isClip || mode == .intersect }
            let constructive = operands.filter { !overlay(art.shapes[$0].liquidMode) }
            let overlays = operands.filter { overlay(art.shapes[$0].liquidMode) }
            let toTop = operation == .normal || overlay(operation)
            let arranged = toTop ? (constructive + overlays + [index]) : (constructive + [index] + overlays)
            order.replaceSubrange((before+1)..<after, with: arranged)
            if order != Array(art.shapes.indices) { try install(order, layerIndex: i, art: art, in: &draft) }
        }
        guard let updated = order.firstIndex(of: index) else { throw Problem.input }
        try draft.layers[i].setLiquidShape(at: updated, operation: operation, rounding: rounding, hollow: hollow)
        p = draft
        return updated
    }

    private static func install(_ order: [Int], layerIndex: Int, art: VectorArt, in p: inout Project) throws {
        let layerID = p.layers[layerIndex].id
        var target = p.layers[layerIndex]
        var updated = VectorArt(shapes:order.map { art.shapes[$0] }, bounds: art.bounds)
        for i in updated.shapes.indices where updated.shapes[i].paintOrderTrack != nil {
            updated.shapes[i].paintOrderTrack?.defaultValue = Double(i)
        }
        if let source = target.pointAnimation {
            try source.validate(for:art)
            var groups = Array(repeating:0,count:art.shapes.count)
            for item in PointEditing.points(in:art) { groups[item.ref.shape] += 1 }
            var offset = 0
            let ranges = groups.map { n -> Range<Int> in defer { offset += n }; return offset..<offset+n }
            var keys = VectorPointAnimation(art:updated)
            keys.keys = source.keys.map { old in
                var key = old
                key.positions = order.flatMap { old.positions[ranges[$0]] }
                return key
            }
            try keys.validate(for:updated)
            target.pointAnimation = keys
        }
        if var tracks = target.smartShapes {
            try target.validateSmartShapes(bones: Set(p.bones.map(\.id)))
            let refs = PointEditing.points(in: art)
            var byShape = Array(repeating: [Int](), count: art.shapes.count)
            for (i, point) in refs.enumerated() { byShape[point.ref.shape].append(i) }
            var remap = Array(repeating: 0, count: refs.count)
            for (new, old) in order.flatMap({ byShape[$0] }).enumerated() { remap[old] = new }
            for i in tracks.indices {
                tracks[i].topology = updated.pointTopology
                for j in tracks[i].stops.indices {
                    let indices = tracks[i].stops[j].indices
                    tracks[i].stops[j].indices = indices.map { remap[$0] }
                }
            }
            target.smartShapes = tracks
        }
        if target.hasSmartPaint {
            var newSlot = Array(repeating:0, count:order.count)
            for (new,old) in order.enumerated() { newSlot[old] = new }
            try target.remapPaintScopes { newSlot.indices.contains($0) ? newSlot[$0] : nil }
        }
        target.art = updated
        p.layers[layerIndex] = target
        // Keep each follower on the same source outline after paint reordering.
        for i in p.layers.indices where p.layers[i].pathFollow?.guide == layerID {
            if let f = p.layers[i].pathFollow, let index = order.firstIndex(of: f.shape) {
                p.layers[i].pathFollow?.shape = index
            }
        }
    }
}

/// Selection operates on editable path identities, not flattened render
/// segments. Coincident points in distinct shapes never become welded.
struct ShapePathSelection {
    let anchors: [ArtPoint]
    let groups: [[PointRef]]
    private let alias: [PointRef:PointRef]
    private let connected: [PointRef:Int]

    init(_ art: VectorArt) throws {
        guard (1...2048).contains(art.shapes.count) else { throw ShapeStackEdit.Problem.input }
        var visible: [ArtPoint] = []
        var groups = [[PointRef]]()
        var alias: [PointRef:PointRef] = [:]
        var connected: [PointRef:Int] = [:], count = 0, path = 0
        for (i, shape) in art.shapes.enumerated() {
            var first: Int?, refs: [PointRef] = []
            for (k, cmd) in shape.commands.enumerated() {
                if case .move = cmd { first = k; path += 1 }
                if case .close = cmd {
                    if let start = first, k > start + 1,
                       let a = shape.commands[start].endPoint, let b = shape.commands[k-1].endPoint,
                       a.distance(to:b) < 1e-7, let last = refs.last {
                        // Closing cubic repeats the first anchor. Treat
                        // either endpoint as the same selectable node.
                        alias[last] = PointRef(shape:i, command:start, role:.anchor)
                        refs.removeLast()
                        visible.removeLast()
                    }
                    first = nil
                    continue
                }
                guard let value = cmd.endPoint, first != nil,
                      VectorPointAnimation.valid(value) else { throw ShapeStackEdit.Problem.input }
                count += 1
                guard count <= 4096 else { throw VectorPointError.limit }
                let ref = PointRef(shape:i, command:k, role:.anchor)
                connected[ref] = path
                visible.append(ArtPoint(ref:ref, position:value))
                refs.append(ref)
            }
            groups.append(refs)
        }
        self.anchors = visible
        self.groups = groups
        self.alias = alias
        self.connected = connected
    }

    func canonical(_ ref: PointRef) -> PointRef? {
        connected[ref] == nil ? nil : alias[ref] ?? ref
    }

    func expanding(_ picked: Set<PointRef>) -> Set<PointRef> {
        let paths = Set(picked.compactMap { connected[$0] })
        return Set(anchors.compactMap { item in
            if let path = connected[item.ref], paths.contains(path) { return item.ref }
            return nil
        })
    }

    func completeShapes(_ picked: Set<PointRef>) -> [Int] {
        let canonical = Set(picked.compactMap { self.canonical($0) })
        return groups.indices.filter { !groups[$0].isEmpty && groups[$0].allSatisfy(canonical.contains) }
    }

    /// A reviewed edit is stricter than a live preview: do not silently
    /// drop a partial extra selection or redirect a stale source reference.
    func exactShapes(_ refs: [PointRef]) throws -> [Int] {
        guard !refs.isEmpty, refs.count <= 4096 else { throw ShapeStackEdit.Problem.input }
        let points = Set(refs.compactMap { canonical($0) })
        let result = completeShapes(points)
        guard points.count == refs.count, result.reduce(0, { $0 + groups[$1].count }) == points.count
        else { throw ShapeStackEdit.Problem.input }
        return result
    }
}
