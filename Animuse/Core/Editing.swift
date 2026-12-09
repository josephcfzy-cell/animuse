import Foundation

// MARK: - Undo / redo (snapshot based; Project is a value type so snapshots are cheap until edited)

public struct HistoryEntry {
    public var label: String
    public var project: Project
    public var time: Double
}

public struct History {
    public private(set) var undoStack: [HistoryEntry] = []
    public private(set) var redoStack: [HistoryEntry] = []
    public var limit = 60
    public var canUndo: Bool { !undoStack.isEmpty }
    public var canRedo: Bool { !redoStack.isEmpty }
    public var undoLabel: String? { undoStack.last?.label }
    public var redoLabel: String? { redoStack.last?.label }

    public init() {}

    /// Record the state *before* an edit. Entries with the same label inside `coalesce` seconds merge.
    public mutating func record(current: Project, time: Double, label: String, coalesce: Double = 0.6) {
        if let last = undoStack.last, last.label == label, abs(time - last.time) < coalesce {
            return   // keep the older snapshot for continuous gestures
        }
        undoStack.append(HistoryEntry(label: label, project: current, time: time))
        if undoStack.count > limit { undoStack.removeFirst(undoStack.count - limit) }
        redoStack.removeAll()
    }

    public mutating func undo(current: Project, time: Double) -> (Project, Double)? {
        guard let entry = undoStack.popLast() else { return nil }
        redoStack.append(HistoryEntry(label: entry.label, project: current, time: time))
        return (entry.project, entry.time)
    }

    public mutating func redo(current: Project, time: Double) -> (Project, Double)? {
        guard let entry = redoStack.popLast() else { return nil }
        undoStack.append(HistoryEntry(label: entry.label, project: current, time: time))
        return (entry.project, entry.time)
    }

    public mutating func clear() { undoStack.removeAll(); redoStack.removeAll() }
}

// MARK: - Copy / paste / duplicate / mirror

public struct Clipboard: Codable, Hashable {
    public var layers: [Layer] = []
    public var bones: [Bone] = []
    public var assets: [Asset] = []
    public init() {}

    /// Copies a layer with its descendants and (optionally) the bones it is bound to.
    public static func copyLayer(_ id: UUID, from project: Project, includeBones: Bool) -> Clipboard {
        var clip = Clipboard()
        let ids = [id] + project.descendants(ofLayer: id)
        clip.layers = ids.compactMap { project.layer($0) }
        clip.assets = project.assets.filter { a in clip.layers.contains { $0.assetID == a.id } }
        if includeBones {
            let boneIDs = Set(clip.layers.flatMap { $0.boundBoneIDs })
            // Include ancestors so pasted bones keep their chain.
            var all = boneIDs
            for b in project.bones where boneIDs.contains(b.id) {
                var cur = b.parentID
                while let pid = cur, let pb = project.bone(pid) { all.insert(pid); cur = pb.parentID }
            }
            clip.bones = project.bones.filter { all.contains($0.id) }
        }
        return clip
    }

    public static func copyBones(_ rootID: UUID, from project: Project) -> Clipboard {
        var clip = Clipboard()
        let ids = [rootID] + project.descendants(ofBone: rootID)
        clip.bones = ids.compactMap { project.bone($0) }
        return clip
    }

    /// Pastes with fresh IDs (internal references remapped). Layers get `order` after the current top.
    @discardableResult
    public static func paste(_ clip: Clipboard, into project: inout Project, layerOffset: Vec2 = Vec2(40, 40), boneOffset: Vec2 = Vec2(0, 40)) -> [UUID] {
        var layerMap: [UUID: UUID] = [:]
        var boneMap: [UUID: UUID] = [:]
        var assetMap: [UUID: UUID] = [:]
        for a in clip.assets {
            let nid = UUID(); assetMap[a.id] = nid
            project.assets.append(Asset(id: nid, name: a.name, pngBase64: a.pngBase64))
        }
        for b in clip.bones { boneMap[b.id] = UUID() }
        for b in clip.bones {
            var nb = b
            nb.id = boneMap[b.id]!
            nb.parentID = b.parentID.flatMap { boneMap[$0] } ?? (b.parentID == nil ? nil : b.parentID)
            if b.parentID == nil || boneMap[b.parentID ?? UUID()] == nil { nb.head = nb.head + boneOffset }
            nb.ikTargetID = b.ikTargetID.flatMap { boneMap[$0] }
            project.bones.append(nb)
        }
        let baseOrder = project.maxOrder + 10
        for (i, l) in clip.layers.enumerated() {
            var nl = l
            let nid = UUID(); layerMap[l.id] = nid
            nl.id = nid
            nl.parentID = l.parentID.flatMap { layerMap[$0] } ?? (l.parentID == nil ? nil : l.parentID)
            nl.childIDs = l.childIDs.compactMap { layerMap[$0] }
            nl.assetID = l.assetID.flatMap { assetMap[$0] }
            nl.maskLayerID = l.maskLayerID.flatMap { layerMap[$0] }
            nl.boundBoneIDs = l.boundBoneIDs.compactMap { boneMap[$0] }
            nl.order = baseOrder + i * 10
            if l.parentID == nil {
                nl.bounds = l.bounds.offsetBy(layerOffset)
                nl.pivot = l.pivot + layerOffset
                nl.anim.x.setKey(time: 0, value: l.anim.x.value(at: 0) + layerOffset.x, easing: .linear)
                nl.anim.y.setKey(time: 0, value: l.anim.y.value(at: 0) + layerOffset.y, easing: .linear)
            }
            project.layers.append(nl)
        }
        return Array(layerMap.values)
    }
}

public enum Mirror {
    /// Horizontally flips a layer's art/bounds around the canvas centre.
    public static func flipLayer(_ id: UUID, in project: inout Project) {
        guard let i = project.layerIndex(id) else { return }
        let cx = project.canvasWidth / 2
        func fx(_ x: Double) -> Double { 2 * cx - x }
        var l = project.layers[i]
        var b = l.bounds
        b = Rect(minX: fx(b.maxX), minY: b.minY, maxX: fx(b.minX), maxY: b.maxY)
        l.bounds = b
        l.pivot = Vec2(fx(l.pivot.x), l.pivot.y)
        if var art = l.art {
            let m = AffineTransform(a: -1, b: 0, c: 0, d: 1, tx: 2 * cx, ty: 0)
            art.shapes = art.shapes.map { sh in var c = sh; c.commands = VectorArt.transformed(sh.commands, by: m); return c }
            art.bounds = VectorArt.computeBounds(art.shapes)
            l.art = art
        }
        l.anim.x = flipTrackValues(l.anim.x)
        l.anim.rotation = flipTrackValues(l.anim.rotation)
        l.anim.scaleX = l.anim.scaleX
        project.layers[i] = l
    }

    static func flipTrackValues(_ t: Track) -> Track {
        var r = t
        for i in r.keys.indices { r.keys[i].value = -r.keys[i].value }
        return r
    }

    /// Copies the current pose of every left-tagged bone to its right twin (and vice-versa) with mirrored signs,
    /// writing keyframes at `time`. Pairs are matched by name with left/right (or _l_/_r_) swapped.
    public static func swapPose(project: inout Project, at time: Double) -> Int {
        func twin(_ name: String) -> String {
            name.replacingOccurrences(of: "left", with: "#").replacingOccurrences(of: "right", with: "left").replacingOccurrences(of: "#", with: "right")
                .replacingOccurrences(of: "_l_", with: "#").replacingOccurrences(of: "_r_", with: "_l_").replacingOccurrences(of: "#", with: "_r_")
        }
        var done = 0
        let snapshot = project.bones.map { ($0.id, $0.anim.rotation.value(at: time), $0.anim.x.value(at: time), $0.anim.y.value(at: time)) }
        for (id, rot, x, y) in snapshot {
            guard let b = project.bone(id), let t = project.bones.first(where: { $0.name == twin(b.name) }), let ti = project.boneIndex(t.id) else { continue }
            project.bones[ti].anim.rotation.setKey(time: time, value: -rot)
            project.bones[ti].anim.x.setKey(time: time, value: -x)
            project.bones[ti].anim.y.setKey(time: time, value: y)
            done += 1
        }
        return done
    }
}

// MARK: - Weight tools

public enum WeightTools {
    /// Averages each vertex's weights with its 4-neighbourhood (one pass).
    public static func smooth(project: inout Project, layerID: UUID, passes: Int = 1) {
        guard let l = project.layer(layerID), !l.boundBoneIDs.isEmpty, let i = project.layerIndex(layerID) else { return }
        let spec = l.meshSpec()
        let cols = spec.columns + 1
        var over = l.weightOverrides ?? [:]
        if over.isEmpty {
            // Materialise the automatic weights first so smoothing has something to blur.
            let rest = Pose(project: project, time: 0).boneRest
            let lengths = Dictionary(uniqueKeysWithValues: project.bones.map { ($0.id, $0.length) })
            let grid = MeshBuilder.grid(bounds: spec.bounds, columns: spec.columns, rows: spec.rows)
            for (vi, p) in grid.positions.enumerated() {
                let w = MeshBuilder.weights(for: p, bones: l.boundBoneIDs, mode: l.bindingMode, rest: rest, lengths: lengths)
                var m: [UUID: Double] = [:]
                for (k, idx) in w.idx.enumerated() where w.w[k] > 1e-6 { m[l.boundBoneIDs[idx]] = (m[l.boundBoneIDs[idx]] ?? 0) + w.w[k] }
                over[vi] = m
            }
        }
        let n = over.count
        guard n > 0 else { return }
        for _ in 0..<max(1, passes) {
            var next = over
            for (vi, w) in over {
                var acc = w
                var cnt = 1.0
                for d in [-1, 1, -cols, cols] where over[vi + d] != nil {
                    for (k, v) in over[vi + d]! { acc[k] = (acc[k] ?? 0) + v }
                    cnt += 1
                }
                var norm: [UUID: Double] = [:]
                let sum = acc.values.reduce(0, +)
                for (k, v) in acc { norm[k] = v / max(1e-9, sum) }
                next[vi] = norm
                _ = cnt
            }
            over = next
        }
        project.layers[i].weightOverrides = over
    }

    /// Scales every vertex's weights so they sum to 1 (and drops bones no longer bound).
    public static func normalize(project: inout Project, layerID: UUID) {
        guard let l = project.layer(layerID), var over = l.weightOverrides, let i = project.layerIndex(layerID) else { return }
        for (vi, w) in over {
            let filtered = w.filter { l.boundBoneIDs.contains($0.key) }
            let sum = filtered.values.reduce(0, +)
            over[vi] = sum > 1e-9 ? filtered.mapValues { $0 / sum } : nil
        }
        project.layers[i].weightOverrides = over
    }

    /// Mirrors painted weights left↔right: vertex (x,y) takes the weights of (2cx − x, y) with left/right bones swapped.
    public static func mirror(project: inout Project, layerID: UUID) -> Int {
        guard let l = project.layer(layerID), var over = l.weightOverrides, !over.isEmpty, let i = project.layerIndex(layerID) else { return 0 }
        let spec = l.meshSpec()
        let grid = MeshBuilder.grid(bounds: spec.bounds, columns: spec.columns, rows: spec.rows)
        let cx = spec.bounds.center.x
        var boneTwin: [UUID: UUID] = [:]
        for b in project.bones where b.tags.contains("left") || b.tags.contains("right") {
            let twinName = b.name.replacingOccurrences(of: "left", with: "#").replacingOccurrences(of: "right", with: "left").replacingOccurrences(of: "#", with: "right")
                .replacingOccurrences(of: "_l_", with: "#").replacingOccurrences(of: "_r_", with: "_l_").replacingOccurrences(of: "#", with: "_r_")
            if let t = project.bones.first(where: { $0.name == twinName }) { boneTwin[b.id] = t.id }
        }
        // nearest vertex index by position
        var indexAt: [Vec2: Int] = [:]
        for (vi, p) in grid.positions.enumerated() { indexAt[Vec2((p.x * 100).rounded() / 100, (p.y * 100).rounded() / 100)] = vi }
        var changed = 0
        for (vi, p) in grid.positions.enumerated() {
            let q = Vec2(2 * cx - p.x, p.y)
            let key = Vec2((q.x * 100).rounded() / 100, (q.y * 100).rounded() / 100)
            guard let si = indexAt[key], let sw = over[si] else { continue }
            var w = sw
            if let it = w.first(where: { b in l.boundBoneIDs.contains(b.key) && b.value > 0.5 }), let twin = boneTwin[it.key] { w = [twin: it.value] }
            over[vi] = w
            changed += 1
        }
        project.layers[i].weightOverrides = over
        return changed
    }
}
