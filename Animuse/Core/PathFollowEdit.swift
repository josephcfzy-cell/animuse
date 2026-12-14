import Foundation

extension Project {
    private func followIndex(_ target: UUID, creating: Bool = false) throws -> Int {
        guard let i = layerIndex(target), (layers[i].pathFollow == nil) == creating,
              layers[i].stageLane == nil, layers[i].jointPatch == nil,
              !linkedSceneList.contains(where: { $0.layers.values.contains(target) || $0.groupID == target })
        else { throw PathFollow.Problem.target }
        return i
    }

    private func followTime(_ seconds: Double) throws -> Double {
        guard (1...1000).contains(fps), (0..<1_000_000).contains(seconds),
              seconds <= duration + 1e-9 else { throw PathFollow.Problem.range }
        let time = frameClock.seconds(Int((seconds * frameRate).rounded()))
        guard time <= duration + 1e-9 else { throw PathFollow.Problem.range }
        return time
    }

    /// Stage the whole operation. Reject an unusable rail or singular bent
    /// shape at the edited poses, not just invalid serialized parameters.
    private mutating func installFollow(_ follow: PathFollow?, index: Int, check: [Double]) throws {
        var draft = self
        draft.layers[index].pathFollow = follow
        try ProjectFile.validate(draft)
        let target = draft.layers[index]
        for time in check {
            let pose = Pose(project: draft, time: time)
            guard pose.pathSamples[target.id] != nil else { throw PathFollow.Problem.source }
            guard follow?.bend == true else { continue }
            guard pose.pathBends[target.id] != nil else { throw PathFollow.Problem.target }
            if target.kind == .vector {
                guard let drawing = VectorPointPose(layer: target, pose: pose) else { throw PathFollow.Problem.target }
                _ = try drawing.renderedArt(layer: target, pose: pose)
            } else {
                _ = try CurverImageGrid(layer: target, pose: pose)
            }
        }
        self = draft
    }

    mutating func setPathFollow(target: UUID, guide: UUID, shape: Int, orientation: Bool,
                                offset: Double, normal: Double, start: Double, end: Double,
                                from: Double, to: Double, ease: Easing, bend: Bool = false) throws {
        let i = try followIndex(target, creating: true)
        let a = try followTime(start), b = try followTime(end)
        guard b > a, !linkedSceneList.contains(where: { $0.layers.values.contains(guide) })
        else { throw PathFollow.Problem.range }
        let progress = Track(defaultValue: from, keys: [
            Keyframe(time: a, value: from, easing: ease),
            Keyframe(time: b, value: to, easing: ease)
        ])
        let follow = PathFollow(guide: guide, shape: shape, progress: progress,
                                orientation: orientation, offset: offset, normal: normal, bend: bend)
        try installFollow(follow, index: i, check: [a, (a + b) / 2, b])
    }

    /// Repointing or changing modes keeps every existing progress key.
    mutating func editPathFollow(target: UUID, guide: UUID, shape: Int, orientation: Bool,
                                 offset: Double, normal: Double, bend: Bool, time: Double) throws {
        let i = try followIndex(target)
        guard let old = layers[i].pathFollow,
              !linkedSceneList.contains(where: { $0.layers.values.contains(guide) })
        else { throw PathFollow.Problem.source }
        let follow = PathFollow(guide: guide, shape: shape, progress: old.progress,
                                orientation: orientation, offset: offset, normal: normal, bend: bend)
        try installFollow(follow, index: i, check: [try followTime(time)])
    }

    mutating func keyPathProgress(target: UUID, time: Double, value: Double, ease: Easing) throws {
        let i = try followIndex(target)
        guard var f = layers[i].pathFollow else { throw PathFollow.Problem.target }
        // An exact existing subframe key from retime remains addressable.
        let old = f.progress.key(at: time, tolerance: 1e-8)
        let at = try old?.time ?? followTime(time)
        if let key = f.progress.key(at: at, tolerance: 1e-8) {
            f.progress.update(id: key.id, value: value)
            f.progress.update(id: key.id, easing: ease)
        } else {
            let j = f.progress.keys.firstIndex { $0.time > at } ?? f.progress.keys.count
            f.progress.keys.insert(Keyframe(time: at, value: value, easing: ease), at: j)
        }
        f.progress.defaultValue = f.progress.keys.first?.value ?? 0
        try installFollow(f, index: i, check: [at])
    }

    mutating func removePathProgress(target: UUID, time: Double) throws {
        let i = try followIndex(target)
        guard var f = layers[i].pathFollow, f.progress.keys.count > 1,
              let key = f.progress.key(at: time, tolerance: 1e-8), f.progress.remove(id: key.id)
        else { throw PathFollow.Problem.key }
        f.progress.defaultValue = f.progress.keys.first?.value ?? 0
        try installFollow(f, index: i, check: [])
    }

    mutating func clearPathFollow(target: UUID) throws {
        try installFollow(nil, index: followIndex(target), check: [])
    }
}
