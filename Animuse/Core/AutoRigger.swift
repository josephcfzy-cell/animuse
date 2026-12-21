import Foundation

/// Heuristic rigging for loose part layers (an LLM-drawn character split into <g> groups, or a PSD):
/// a hips→spine→head chain sized to the overall bounds, one bone per limb-like part on each side.
public enum AutoRigger {
    public struct Result {
        public var bones: [Bone]
        public var bindings: [UUID: [UUID]]
    }

    public static func rig(parts: [Layer], rootName: String = "hips") -> Result {
        guard !parts.isEmpty else { return Result(bones: [], bindings: [:]) }
        let overall = parts.dropFirst().reduce(parts[0].bounds) { $0.union($1.bounds) }
        guard overall.width > 1, overall.height > 1 else { return Result(bones: [], bindings: [:]) }
        let cx = overall.center.x, top = overall.minY, bottom = overall.maxY
        let H = overall.height, W = overall.width
        let hipsPos = Vec2(cx, bottom - H * 0.38)
        let hips = Bone(name: rootName, parentID: nil, head: hipsPos, length: H * 0.22, restAngle: -90, colorHex: "#FF9F0A", tags: ["root", "hips", "body"])
        let spine = Bone(name: "spine", parentID: hips.id, head: Vec2(hips.length, 0), length: H * 0.22, restAngle: 0, colorHex: "#FF9F0A", tags: ["spine", "body"])
        let head = Bone(name: "head", parentID: spine.id, head: Vec2(spine.length, 0), length: H * 0.18, restAngle: 0, colorHex: "#FFD60A", tags: ["head", "neck"])
        var bones = [hips, spine, head]
        let hipsRest = AffineTransform.translation(hipsPos) * AffineTransform.rotation(radians: -.pi / 2)
        let spineRest = hipsRest * AffineTransform.translation(Vec2(hips.length, 0))
        var bindings: [UUID: [UUID]] = [:]
        var armCount = 0, legCount = 0
        for part in parts {
            let b = part.bounds, pc = b.center
            let side: Double = pc.x < overall.minX + W * 0.47 ? -1 : (pc.x > overall.minX + W * 0.53 ? 1 : 0)
            let isLimb = side != 0 && b.height > b.width * 0.9 && b.width < W * 0.35
            if isLimb {
                let isArm = pc.y < top + H * 0.55
                let inner = Vec2(pc.x - side * b.width * 0.35, isArm ? b.minY + b.height * 0.15 : b.minY + b.height * 0.05)
                let outer = Vec2(pc.x + side * b.width * 0.1, isArm ? b.maxY - b.height * 0.1 : b.maxY - b.height * 0.05)
                let len = max(4, inner.distance(to: outer))
                let worldAngle = atan2(outer.y - inner.y, outer.x - inner.x) * Angle.rad2deg
                let parent = isArm ? spine : hips
                let parentRest = isArm ? spineRest : hipsRest
                let localHead = parentRest.inverted.apply(inner)
                let restAngle = Angle.normalize((worldAngle - parentRest.rotation * Angle.rad2deg) * Angle.deg2rad) * Angle.rad2deg
                if isArm { armCount += 1 } else { legCount += 1 }
                let bone = Bone(name: (isArm ? "arm_" : "leg_") + (side > 0 ? "l_" : "r_") + (isArm ? "upper_\(armCount)" : "thigh_\(legCount)"),
                               parentID: parent.id, head: localHead, length: len, restAngle: restAngle,
                               bendSign: side * (isArm ? -1 : 1), colorHex: isArm ? "#30D158" : "#BF5AF2",
                               tags: [isArm ? "arm" : "leg", isArm ? "upper" : "thigh", side > 0 ? "left" : "right"])
                bones.append(bone)
                bindings[part.id] = [bone.id]
            } else if pc.y < top + H * 0.3, abs(pc.x - cx) < W * 0.3 {
                bindings[part.id] = [head.id]
            } else if abs(pc.x - cx) < W * 0.3 {
                bindings[part.id] = [hips.id, spine.id]
            } else {
                bindings[part.id] = [pc.y < hipsPos.y - H * 0.1 ? spine.id : hips.id]
            }
        }
        return Result(bones: bones, bindings: bindings)
    }

    /// Adds the skeleton to the project and binds the given layers. Returns the number of bones created.
    @discardableResult
    public static func insertRig(parts: [UUID], into project: inout Project, rootName: String = "hips") -> Int {
        let layers = parts.compactMap { project.layer($0) }.filter { $0.isRenderable }
        let r = rig(parts: layers, rootName: rootName)
        guard !r.bones.isEmpty else { return 0 }
        project.bones.append(contentsOf: r.bones)
        for (lid, bones) in r.bindings {
            guard let i = project.layerIndex(lid) else { continue }
            project.layers[i].boundBoneIDs = bones
            project.layers[i].bindingMode = bones.count > 1 ? .smooth : .rigid
        }
        return r.bones.count
    }
}

/// Frame-by-frame animation: N images → one Switch layer stepping through them.
public enum ImageSequence {
    public struct Frame: Hashable {
        public var name: String
        public var pngBase64: String
        public var width: Double
        public var height: Double
        public init(name: String, pngBase64: String, width: Double, height: Double) {
            self.name = name; self.pngBase64 = pngBase64; self.width = width; self.height = height
        }
    }

    @discardableResult
    public static func build(project: inout Project, frames: [Frame], fps: Int, hold: Int, name: String = "sequence") -> Layer? {
        guard !frames.isEmpty, (1...240).contains(fps), hold > 0,
              hold <= Int.max / frames.count, project.maxOrder <= Int.max - 10 else { return nil }
        let center = Vec2(project.canvasWidth / 2, project.canvasHeight / 2)
        let clock = fps == project.fps ? project.frameClock : FrameClock(nominal:fps)
        let fit = min(1.0, (project.canvasWidth * 0.6) / max(1, max(frames[0].width, frames[0].height)))
        let size = Vec2(frames[0].width * fit, frames[0].height * fit)
        let bounds = Rect(center: center, size: size)
        var sw = Layer(name: name, kind: .switchLayer, order: project.maxOrder + 10, pivot: center, bounds: bounds, tags: ["sequence", "frames"])
        for (i, f) in frames.enumerated() {
            let asset = Asset(name: f.name, pngBase64: f.pngBase64)
            project.assets.append(asset)
            let child = Layer(name: f.name, kind: .image, parentID: sw.id, order: 0, assetID: asset.id, pivot: center, bounds: bounds, tags: ["frame"])
            project.layers.append(child)
            sw.childIDs.append(child.id)
            // These are exact, already sorted exposure times. A fuzzy 1/60 s insert
            // merges distinct source frames (including some 60/120 Hz pairs).
            sw.anim.switchIndex.keys.append(Keyframe(time: clock.seconds(i * hold), value: Double(i), easing: .linear))
        }
        let end = clock.seconds(frames.count * hold)
        if end > project.duration { project.duration = end }
        project.layers.append(sw)
        return sw
    }
}

// MARK: - Timeline markers

extension Project {
    public var sortedMarkers: [Marker] { markersList.sorted { $0.time < $1.time } }

    public mutating func addMarker(time: Double, name: String, colorHex: String = "#FF9F0A") {
        guard time.isFinite else { return }
        let t = max(0, time)
        var list = markersList
        // A fixed 1/30 s hit radius swallowed up to three neighbouring cues.
        list.removeAll { abs($0.time - t) <= 1e-8 }
        list.append(Marker(time:t, name: name.isEmpty ? String(format: "%.1fs", t) : name, colorHex: colorHex))
        markers = list
    }

    public mutating func removeMarker(id: UUID) {
        markers = markersList.filter { $0.id != id }
    }
}
