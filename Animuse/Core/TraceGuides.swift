import Foundation

/// Editor-only guides. They are intentionally neither Project fields nor part of
/// the export/pose contract, so staging a ghost cannot change the animation.
enum TraceMode: String, CaseIterable, Identifiable {
    case frames, selectedKeys, sceneKeys
    var id: String { rawValue }
    var title: String {
        switch self {
        case .frames: return "相邻帧"
        case .selectedKeys: return "选中对象的关键帧"
        case .sceneKeys: return "场景最近的关键帧"
        }
    }
}

struct TracePlacement: Equatable {
    var x = 0.0, y = 0.0, degrees = 0.0, zoom = 1.0

    /// For the regular renderer camera transform C, maps the source pose just
    /// as if camera-centred artwork had been rotated/zoomed, then translated
    /// by (x, y) in the stage axes. World axes stay meaningful at any editor zoom.
    func applied(center: Vec2, scale: Double, rotation: Double) -> (center: Vec2, scale: Double, rotation: Double) {
        let r = degrees.isFinite ? max(-180, min(180, degrees)) * Angle.deg2rad : 0
        let z = zoom.isFinite ? max(0.2, min(4, zoom)) : 1
        let shift = Vec2(x.isFinite ? max(-4096, min(4096, x)) : 0, y.isFinite ? max(-4096, min(4096, y)) : 0)
        return (center - shift.rotated(by: -r) / z, scale * z, rotation + r)
    }
}

struct TraceSettings: Equatable {
    var mode = TraceMode.frames
    var past = TracePlacement()
    var future = TracePlacement()
    var pastVisible = true
    var futureVisible = true

    struct Sample: Equatable {
        let time: Double
        let past: Bool
        let distance: Int
    }

    func samples(in project: Project, at time: Double, count: Int,
                 boneID: UUID? = nil, layerID: UUID? = nil) -> [Sample] {
        guard time.isFinite, time >= 0, project.duration.isFinite, time <= project.duration,
              (1...240).contains(project.fps) else { return [] }
        let n = max(1, min(6, count))
        if mode == .frames {
            return (1...n).flatMap { d in
                [-1, 1].compactMap { direction -> Sample? in
                    let past = direction < 0
                    let t = time + Double(direction * d) * (1 / project.frameRate)
                    guard (past ? pastVisible : futureVisible), t >= 0, t <= project.duration else { return nil }
                    return Sample(time: t, past: past, distance: d)
                }
            }
        }
        let channels = TimelineEditing.channels(in: project, filter: mode == .sceneKeys ? .all : .focused,
                                                boneID: boneID, layerID: layerID)
        var older = [Double](), newer = [Double]()
        let epsilon = TimelineEditing.epsilon
        // Keep only a bounded nearest set for each side. For an animated
        // layer with thousands of keys visit logarithmically around the playhead.
        func collect(_ keyCount: Int, _ keyTime: (Int) -> Double) {
            guard keyCount > 0 else { return }
            func first(where predicate: (Double) -> Bool) -> Int {
                var lo = 0, hi = keyCount
                while lo < hi {
                    let mid = lo + (hi - lo) / 2
                    if predicate(keyTime(mid)) { hi = mid } else { lo = mid + 1 }
                }
                return lo
            }
            if pastVisible {
                var i = first { $0 >= time - epsilon } - 1
                var local: Double?
                var retained = 0
                while i >= 0, retained < n {
                    let t = keyTime(i)
                    if t < 0 { break }
                    if t.isFinite && (local.map { abs($0 - t) > epsilon } ?? true) {
                        local = t; retained += 1
                        insert(t, ascending: false, maxCount: n, into: &older)
                    }
                    i -= 1
                }
            }
            if futureVisible {
                var i = first { $0 > time + epsilon }
                var local: Double?
                var retained = 0
                while i < keyCount, retained < n {
                    let t = keyTime(i)
                    if t > project.duration { break }
                    if t.isFinite && (local.map { abs($0 - t) > epsilon } ?? true) {
                        local = t; retained += 1
                        insert(t, ascending: true, maxCount: n, into: &newer)
                    }
                    i += 1
                }
            }
        }
        for row in channels {
            guard let keys = row.track(in: project)?.keys else { continue }
            collect(keys.count) { keys[$0].time }
        }
        for layer in project.layers where mode == .sceneKeys || layer.id == layerID {
            if let keys = layer.effects?.keys { collect(keys.count) { keys[$0].time } }
            if let keys = layer.pointAnimation?.keys { collect(keys.count) { keys[$0].time } }
            if let keys = layer.warpCage?.keys { collect(keys.count) { keys[$0].time } }
            for track in layer.curvers ?? [] {
                collect(track.keys.count) { track.keys[$0].time }
                if let keys = track.axisKeys { collect(keys.count) { keys[$0].time } }
            }
            for shape in layer.art?.shapes ?? [] {
                if let keys = shape.paintOrderTrack?.keys { collect(keys.count) { keys[$0].time } }
                if let keys = shape.liquidRadiusTrack?.keys { collect(keys.count) { keys[$0].time } }
                if let keys = shape.paintStyle?.keys { collect(keys.count) { keys[$0].time } }
                guard let p = shape.ink else { continue }
                collect(p.keys.count) { p.keys[$0].time }
                if let keys = p.brushKeys { collect(keys.count) { keys[$0].time } }
                // Stops are command-major, not chronological across anchors.
                let times = p.stops.compactMap(\.time).sorted()
                collect(times.count) { times[$0] }
            }
        }
        // A dial has angle-space stops but its clock belongs to the driver's
        // rotation keys. Include those frames when tracing a selected target.
        if mode == .selectedKeys {
            var drivers = Set<UUID>()
            if let l = project.layer(layerID) {
                if let tracks = l.smartShapes { drivers.formUnion(tracks.map(\.driver)) }
                if let tracks = l.smartChannels { drivers.formUnion(tracks.map(\.driver)) }
            }
            if let tracks = project.bone(boneID)?.smartChannels { drivers.formUnion(tracks.map(\.driver)) }
            for b in project.bones where drivers.contains(b.id) {
                let keys = b.anim.rotation.keys
                collect(keys.count) { keys[$0].time }
            }
        }
        var handoffs = Set<UUID>()
        if mode == .selectedKeys && project.bones.contains(where: { $0.parentCuts != nil }) {
            var queue = project.layer(layerID)?.rigDriverIDs ?? []
            if let boneID { queue.append(boneID) }
            while let id = queue.popLast() {
                guard handoffs.insert(id).inserted, let b = project.bone(id) else { continue }
                if let parent = b.parentID { queue.append(parent) }
                queue.append(contentsOf: b.switchedParentIDs)
            }
        }
        for tip in project.bones {
            if let keys = tip.parentCuts, mode == .sceneKeys || handoffs.contains(tip.id) {
                collect(keys.count) { keys[$0].time }
            }
            guard let cfg = tip.ikChain else { continue }
            let relevant = mode == .sceneKeys || project.ikJoints(for: tip, length: cfg.count).contains { $0.id == boneID }
            guard relevant else { continue }
            collect(cfg.cuts.count) { cfg.cuts[$0].time }
            collect(cfg.cuts.count) { cfg.cuts[$0].end }
            collect(cfg.influence.keys.count) { cfg.influence.keys[$0].time }
            if mode == .selectedKeys {
                for id in tip.ikHandles {
                    guard let h = project.bone(id) else { continue }
                    for track in [h.anim.x, h.anim.y] { collect(track.keys.count) { track.keys[$0].time } }
                }
            }
        }
        // Multiplane focus and optical camera tracks already participate via
        // TimelineEditing.channels above; don't collect them twice.
        if !project.rigSetList.isEmpty {
            // A rig change is a true exposure key. It belongs in magnetic
            // guides even if neither rig has keyed transforms at that point.
            var selected = Set<UUID>()
            if mode == .selectedKeys {
                var frontier = project.layer(layerID)?.boundBoneIDs ?? []
                if let boneID { frontier.append(boneID) }
                while let next = frontier.popLast() {
                    guard selected.insert(next).inserted else { continue }
                    if let parent = project.bone(next)?.parentID { frontier.append(parent) }
                }
            }
            for set in project.rigSetList where mode == .sceneKeys || set.rootIDs.contains(where: selected.contains) {
                let cuts = set.switches
                collect(cuts.count) { cuts[$0].time }
            }
        }
        return (0..<n).flatMap { i -> [Sample] in
            var result = [Sample]()
            if i < older.count { result.append(Sample(time: older[i], past: true, distance: i + 1)) }
            if i < newer.count { result.append(Sample(time: newer[i], past: false, distance: i + 1)) }
            return result
        }
    }

    private func insert(_ time: Double, ascending: Bool, maxCount: Int, into values: inout [Double]) {
        guard !values.contains(where: { abs($0 - time) <= TimelineEditing.epsilon }) else { return }
        let index = values.firstIndex(where: { ascending ? time < $0 : time > $0 }) ?? values.count
        guard index < maxCount else { return }
        values.insert(time, at: index)
        if values.count > maxCount { values.removeLast() }
    }
}
