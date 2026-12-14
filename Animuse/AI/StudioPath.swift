import Foundation

private extension GuidePath {
    init?(_ l: Layer) {
        guard l.kind == .vector, l.pathFollow == nil, !l.hasCurvers, !l.hasPointKeys, !l.hasSmartShapes, l.smartChannels == nil, l.boundBoneIDs.isEmpty, let art = l.art, art.shapes.count == 1,
              let commands = art.shapes.first?.commands, (2...2048).contains(commands.count),
              [l.anim.x, l.anim.y, l.anim.rotation, l.anim.scaleX, l.anim.scaleY].allSatisfy({
                  $0.keys.count <= 1 && $0.modifier == nil
              }) else { return nil }
        // Do not project through the camera: perspective/parallax is applied later by Pose.
        let a = l.anim
        let xy = Vec2(a.x.isEmpty ? 0 : a.x.value(at: 0), a.y.isEmpty ? 0 : a.y.value(at: 0))
        let m = AffineTransform.translation(l.pivot + xy)
            * AffineTransform.rotation(radians: a.rotation.value(at: 0) * Angle.deg2rad)
            * AffineTransform.scale(a.scaleX.isEmpty ? 1 : a.scaleX.value(at: 0),
                                    a.scaleY.isEmpty ? 1 : a.scaleY.value(at: 0))
            * AffineTransform.translation(-l.pivot)
        let mapped = VectorArt.transformed(commands, by: m)
        self.init(commands: mapped)
    }
}

extension StudioActions {
    /// Bake into the same position and rotation tracks the artist can adjust by hand.
    /// Guides do not become dependencies: hiding or editing the stroke never mutates the result.
    static func followPath(_ a: ActionSpec, at t: Double, in p: inout Project) -> String {
        let oriented = a.hint == "tangent", root = a.shape == "root"
        let begin = a.from, end = a.from == 0 && a.to == 0 ? 1 : a.to
        guard (1...120).contains(p.fps), a.duration >= 1 / p.frameRate, a.duration <= 30,
              (0...1).contains(begin), (0...1).contains(end), begin != end,
              root || a.shape.isEmpty || a.shape == "layer", a.hint.isEmpty || oriented,
              (oriented || a.rotate == 0), abs(a.rotate) <= 360,
              let easing = Easing(rawValue: a.ease), [.linear, .easeIn, .easeOut, .easeInOut].contains(easing)
        else { return "bad path range" }
        guard let guide = layer(a.switchTo, in: p), let path = GuidePath(guide),
              !p.smartBoneList.contains(where: { sb in sb.enabled && sb.targets.contains {
                  $0.targetID == guide.id && [.layerX, .layerY, .layerScale].contains($0.kind)
              } }) else { return "bad path guide" }
        let index: Int, pivot: Vec2
        let x: Track, y: Track, angle: Track
        if root {
            guard let b = bone(a.target, in: p), b.parentID == nil, !b.isIKTarget,
                  let i = p.boneIndex(b.id), guide.parentID == nil, !oriented else { return "bad path root" }
            index = i; pivot = b.head; x = b.anim.x; y = b.anim.y; angle = b.anim.rotation
        } else {
            guard let l = layer(a.target, in: p), let i = p.layerIndex(l.id), l.id != guide.id, l.pathFollow == nil,
                  l.parentID == guide.parentID, l.isRenderable, l.kind != .particle, l.boundBoneIDs.isEmpty,
                  !p.smartBoneList.contains(where: { sb in sb.enabled && sb.targets.contains {
                      $0.targetID == l.id && ($0.kind == .layerX || $0.kind == .layerY)
                  } }) else { return "bad path target" }
            index = i; pivot = l.pivot; x = l.anim.x; y = l.anim.y; angle = l.anim.rotation
        }
        guard !x.isDiscrete, !y.isDiscrete, x.modifier == nil, y.modifier == nil,
              !oriented || (!angle.isDiscrete && angle.modifier == nil) else { return "bad path target" }
        let fps = p.frameRate, intervals = Int(ceil(a.duration * fps - 1e-8))
        var xs = [Keyframe](), ys = [Keyframe](), angles = [Keyframe]()
        var lastAngle = oriented ? angle.value(at: t) * Angle.deg2rad : 0
        for i in 0...intervals {
            let dt = i == intervals ? a.duration : Double(i) / fps
            let u = begin + (end - begin) * easing.apply(dt / a.duration)
            let sample = path.sample(u)
            let position = sample.position - pivot
            guard abs(position.x) <= 100_000, abs(position.y) <= 100_000 else { return "bad path target" }
            xs.append(Keyframe(time: t + dt, value: position.x, easing: .linear))
            ys.append(Keyframe(time: t + dt, value: position.y, easing: .linear))
            if oriented {
                let tangent = (end > begin ? sample.direction : -sample.direction).angle + a.rotate * Angle.deg2rad
                lastAngle += Angle.difference(tangent, lastAngle) // no +/-180° seam
                guard abs(lastAngle) <= 10_000 else { return "bad path target" }
                angles.append(Keyframe(time: t + dt, value: lastAngle * Angle.rad2deg, easing: .linear))
            }
        }
        // Track.value extends the first key backwards. Hold the previous frame so a late
        // path start doesn't snap the object onto the guide at the beginning of the shot.
        func baked(_ old: Track, _ keys: [Keyframe]) -> Track {
            var track = old
            let before = max(0, t - 1 / fps)
            if t > 0 && !old.keys.contains(where: { $0.time >= before && $0.time < t }) {
                let key = Keyframe(time: before, value: old.value(at: before), easing: .linear)
                replace([key], in: &track)
            }
            replace(keys, in: &track)
            return track
        }
        if root {
            p.bones[index].anim.x = baked(x, xs); p.bones[index].anim.y = baked(y, ys)
        } else {
            p.layers[index].anim.x = baked(x, xs); p.layers[index].anim.y = baked(y, ys)
            if oriented { p.layers[index].anim.rotation = baked(angle, angles) }
        }
        return "follow path \(intervals + 1) samples"
    }
}
