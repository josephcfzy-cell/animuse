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

    private static func chainClosure(_ chosen: Set<UUID>, in project: Project) -> Set<UUID> {
        var result = chosen
        var dependencies = [UUID: Set<UUID>]()
        for tip in project.bones {
            if tip.ikTargetID != nil {
                let joints = project.ikJoints(for: tip, length: tip.ikChain?.count ?? 2).map(\.id)
                for id in joints {
                    dependencies[id, default: []].formUnion(joints)
                    dependencies[id, default: []].formUnion(tip.ikHandles)
                }
            }
            if let follow = tip.fkFollow { dependencies[tip.id, default: []].formUnion(follow.sources) }
            if let channels = tip.smartChannels {
                dependencies[tip.id, default: []].formUnion(channels.map(\.driver))
            }
            if tip.parentCuts != nil { dependencies[tip.id, default: []].formUnion(tip.switchedParentIDs) }
        }
        // Keep a plain branch copy local to its existing parent. A hand-off,
        // however, also needs the old and new parent frames and their drivers.
        var queue = Array(chosen)
        var carriesSpaces = false
        var byID = [UUID: Bone]()
        for b in project.bones { byID[b.id] = b }
        while let id = queue.popLast() {
            if !carriesSpaces && byID[id]?.parentCuts != nil {
                carriesSpaces = true
                queue.append(contentsOf: result)
            }
            if carriesSpaces, let parent = byID[id]?.parentID, result.insert(parent).inserted { queue.append(parent) }
            for item in dependencies[id] ?? [] where result.insert(item).inserted { queue.append(item) }
        }
        return result
    }

    /// Copies a layer with its descendants and (optionally) the bones it is bound to.
    public static func copyLayer(_ id: UUID, from project: Project, includeBones: Bool) -> Clipboard {
        var clip = Clipboard()
        let ids = [id] + project.descendants(ofLayer: id)
        clip.layers = ids.compactMap { project.layer($0) }
        clip.assets = project.assets.filter { a in clip.layers.contains { $0.assetID == a.id } }
        if includeBones {
            let boneIDs = Set(clip.layers.flatMap { $0.rigDriverIDs })
            // Include ancestors so pasted bones keep their chain.
            var all = boneIDs
            for b in project.bones where boneIDs.contains(b.id) {
                var cur = b.parentID
                while let pid = cur, let pb = project.bone(pid), all.insert(pid).inserted { cur = pb.parentID }
            }
            all = chainClosure(all, in: project)
            clip.bones = project.bones.filter { all.contains($0.id) }
        }
        return clip
    }

    public static func copyBones(_ rootID: UUID, from project: Project) -> Clipboard {
        var clip = Clipboard()
        let ids = [rootID] + project.descendants(ofBone: rootID)
        let full = chainClosure(Set(ids), in: project)
        let extra = full.subtracting(ids)
        clip.bones = ids.compactMap { project.bone($0) } + project.bones.filter { extra.contains($0.id) }
        return clip
    }

    /// Fresh layer IDs in source order, or fresh bone IDs for a bone-only
    /// clipboard. Internal dependencies follow the clone, not the original.
    /// A missing parent in a different document cannot be kept as a dangling ID.
    @discardableResult
    public static func paste(_ clip: Clipboard, into project: inout Project, layerOffset: Vec2 = Vec2(40, 40), boneOffset: Vec2 = Vec2(0, 40)) -> [UUID] {
        // Allocate the entire layer map before a parent resolves its children.
        // Otherwise every forward switch child or forward mask silently vanished.
        let availableBones = Set(clip.bones.map(\.id))
        let availableStencils = Set(clip.layers.filter { $0.jointPatch == nil }.map(\.id))
        // A copy containing only the cap would paste a broken dependency.
        let copiedLayers = clip.layers.filter { layer in
            // Clipboard snapshots contain neither stems nor the authority to
            // rebind a sound. A controller also needs its copied rig.
            if layer.stageLane?.clip != nil { return false }
            if let root = layer.stageLane?.root, !availableBones.contains(root) { return false }
            guard let patch = layer.jointPatch else { return true }
            return availableBones.contains(patch.bone) && availableStencils.contains(patch.source)
        }
        // A bona fide bone selection has no drawing at all. Do not turn
        // a rejected controller/patch copy into a stray skeleton.
        let bonesOnly = clip.layers.isEmpty && !clip.bones.isEmpty && clip.assets.isEmpty
        guard (!copiedLayers.isEmpty || bonesOnly),
              availableBones.count == clip.bones.count,
              Set(clip.assets.map(\.id)).count == clip.assets.count,
              layerOffset.x.isFinite, layerOffset.y.isFinite,
              boneOffset.x.isFinite, boneOffset.y.isFinite else { return [] }
        var layerMap: [UUID: UUID] = [:]
        guard project.maxOrder <= Int.max - 10 - copiedLayers.count * 10 else { return [] }
        for layer in copiedLayers {
            guard layerMap.updateValue(UUID(), forKey: layer.id) == nil else { return [] }
        }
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
            nb.smartChannels = SmartChannelTrack.remap(b.smartChannels) { boneMap[$0] }
            nb.parentID = b.parentID.flatMap { boneMap[$0] ?? project.bone($0)?.id }
            let headShift = b.parentID.flatMap { boneMap[$0] } == nil ? boneOffset : .zero
            nb.head += headShift
            nb.remapParents(boneMap, shift: boneOffset, localShift: headShift)
            nb.ikTargetID = b.ikTargetID.flatMap { boneMap[$0] }
            nb.fkFollow = b.fkFollow?.remap { boneMap[$0] }
            if b.ikChain != nil {
                if b.ikHandles.allSatisfy({ boneMap[$0] != nil }) {
                    nb.ikChain?.remap(boneMap, renewKeys: true)
                } else {
                    nb.ikChain = nil
                    nb.ikTargetID = nil
                }
            }
            project.bones.append(nb)
        }
        if bonesOnly { return clip.bones.compactMap { boneMap[$0.id] } }
        let baseOrder = project.maxOrder + 10
        let library = (try? SharedStyle.index(project.sharedStyles)) ?? [:]
        let curveGroups = Project.freshCurverGroups(copiedLayers)
        for (i, l) in copiedLayers.enumerated() {
            var nl = l
            // Do not create dangling links when pasting from a different
            // document or from an older clipboard snapshot after a recolor.
            if var art = nl.art {
                for j in art.shapes.indices {
                    guard let links = art.shapes[j].styleLinks else { continue }
                    for key in StyleChannel.allCases {
                        if let id = links[key], library[id]?.values.matches(art.shapes[j],key) != true {
                            art.shapes[j].makeLocal(key)
                        }
                    }
                }
                nl.art = art
            }
            nl.id = layerMap[l.id]!
            nl.parentID = l.parentID.flatMap { layerMap[$0] ?? project.layer($0)?.id }
            if l.tags.contains(CelExposure.drawingTag), l.parentID.flatMap({ layerMap[$0] }) == nil {
                // A single copied drawing is a standalone vector, not a child
                // absent from the source sheet's ordered drawing library.
                nl.parentID = nil
                nl.tags.removeAll { $0 == CelExposure.drawingTag }
            }
            nl.childIDs = l.childIDs.compactMap { layerMap[$0] }
            if var f = l.pathFollow {
                if let new = layerMap[f.guide] ?? project.layer(f.guide)?.id {
                    f.guide = new
                    for k in f.progress.keys.indices { f.progress.keys[k].id = UUID() }
                    nl.pathFollow = f
                } else { nl.pathFollow = nil }
            }
            nl.assetID = l.assetID.flatMap { assetMap[$0] }
            nl.remapStencils { layerMap[$0] }
            nl.boundBoneIDs = l.boundBoneIDs.compactMap { boneMap[$0] }
            if nl.boundBoneIDs.isEmpty { nl.rigidBindOffset = nil }
            nl.mapCurverBones(sharing:curveGroups) { boneMap[$0] }
            nl.remapStageLane(boneMap)
            if var patch = nl.jointPatch, let source = layerMap[patch.source], let bone = boneMap[patch.bone] {
                patch.source = source
                patch.bone = bone
                nl.jointPatch = patch
            }

            nl.weightOverrides = l.weightOverrides?.mapValues { weights in
                var mapped = [UUID: Double]()
                for (source, weight) in weights { if let id = boneMap[source] { mapped[id] = weight } }
                return mapped
            }
            if nl.tags.contains("local-rig:weighted") && nl.pinOverlayCount == nil && nl.boundBoneIDs.count < 2 {
                nl.tags.removeAll { $0 == "local-rig:weighted" }
                nl.weightOverrides = nil
                nl.boundBoneIDs = []
            }
            nl.order = baseOrder + i * 10
            // The selected guide carries the pasted group's displacement.
            // An independently copied follower keeps its source and offsets.
            if nl.parentID == nil && nl.pathFollow == nil {
                // A free layer's art, bounds and rotation pivot are local.
                // Moving these as well as its track doubles the displacement
                // for raster layers and makes a rotated copy drift. Preserve
                // the legacy rest-space shift for bone-bound artwork.
                if !nl.boundBoneIDs.isEmpty {
                    nl.bounds = l.hasCurvers ? l.bounds : l.bounds.offsetBy(layerOffset)
                    nl.pivot = l.pivot + layerOffset
                }
                func translated(_ source: Track, by offset: Double) -> Track {
                    var track = source
                    guard offset != 0 else { return track }
                    track.defaultValue += offset
                    if track.keys.isEmpty {
                        track.keys = [Keyframe(time:0,value:track.defaultValue,easing:.linear)]
                    } else {
                        // Easing handles and split windows are normalized;
                        // only ordinates change, never timing or modifiers.
                        for j in track.keys.indices { track.keys[j].value += offset }
                    }
                    return track
                }
                nl.anim.x = translated(l.anim.x, by:layerOffset.x)
                nl.anim.y = translated(l.anim.y, by:layerOffset.y)
            }
            project.layers.append(nl)
        }
        return copiedLayers.compactMap { layerMap[$0.id] }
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
            if var keys = l.pointAnimation {
                for i in keys.keys.indices { keys.keys[i].positions = keys.keys[i].positions.map(m.apply) }
                l.pointAnimation = keys
            }
            if var tracks = l.smartShapes {
                for i in tracks.indices {
                    for k in tracks[i].stops.indices {
                        tracks[i].stops[k].deltas = tracks[i].stops[k].deltas.map { Vec2(-$0.x, $0.y) }
                    }
                }
                l.smartShapes = tracks
            }
        }
        if var tracks = l.smartChannels {
            for i in tracks.indices where tracks[i].property == .layerX || tracks[i].property == .layerRotation {
                for j in tracks[i].stops.indices { tracks[i].stops[j].delta *= -1 }
            }
            l.smartChannels = tracks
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
            guard let b=project.bone(id) else {continue}
            let name=twin(b.name)
            guard name != b.name else {continue}
            let hits=project.bones.filter { $0.name==name }
            guard hits.count==1,let ti=project.boneIndex(hits[0].id) else {continue}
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
        guard let l = project.layer(layerID), let i = project.layerIndex(layerID) else { return }
        let palette = l.skinBaseIDs
        guard !palette.isEmpty else { return }
        let spec = l.meshSpec()
        let cols = spec.columns + 1
        var over = l.weightOverrides ?? [:]
        if over.isEmpty {
            // Materialise the automatic weights first so smoothing has something to blur.
            let rest = Pose(project: project, time: 0).boneRest
            let lengths = Dictionary(uniqueKeysWithValues: project.bones.map { ($0.id, $0.length) })
            let grid = MeshBuilder.grid(bounds: spec.bounds, columns: spec.columns, rows: spec.rows)
            for (vi, p) in grid.positions.enumerated() {
                let w = MeshBuilder.weights(for: p, bones: palette, mode: l.bindingMode, rest: rest, lengths: lengths)
                var m: [UUID: Double] = [:]
                for (k, idx) in w.idx.enumerated() where w.w[k] > 1e-6 { m[palette[idx]] = (m[palette[idx]] ?? 0) + w.w[k] }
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
        let palette = Set(l.skinBaseIDs)
        for (vi, w) in over {
            let filtered = w.filter { palette.contains($0.key) }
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
        let cx = spec.bounds.center.x, original = over, palette = Set(l.skinBaseIDs)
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
            guard let si = indexAt[key], let sw = original[si] else { continue }
            var w = sw
            if let it = w.first(where: { b in palette.contains(b.key) && b.value > 0.5 }), let twin = boneTwin[it.key], palette.contains(twin) { w = [twin: it.value] }
            over[vi] = w
            changed += 1
        }
        project.layers[i].weightOverrides = over
        return changed
    }
}
