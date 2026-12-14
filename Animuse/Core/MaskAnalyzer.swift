import Foundation

/// Down-sampled alpha (or segmentation) mask of a single image, used to infer a skeleton.
public struct ImageMask {
    public var width: Int
    public var height: Int
    public var alpha: [UInt8]
    public init(width: Int, height: Int, alpha: [UInt8]) {
        self.width = width; self.height = height; self.alpha = alpha
    }
    public subscript(x: Int, y: Int) -> Bool {
        guard x >= 0, y >= 0, x < width, y < height else { return false }
        return alpha[y * width + x] > 40
    }
    public static func fromRGBA(_ rgba: [UInt8], width: Int, height: Int, alphaIndex: Int = 3, stride: Int = 4) -> ImageMask {
        var a = [UInt8](repeating: 0, count: width * height)
        for i in 0..<(width * height) where i * stride + alphaIndex < rgba.count { a[i] = rgba[i * stride + alphaIndex] }
        return ImageMask(width: width, height: height, alpha: a)
    }
    /// Box-filter down-sample so analysis runs on ≤ 128 px regardless of source size.
    public func downsampled(maxSide: Int = 128) -> ImageMask {
        let scale = max(1, max(width, height) / max(1, maxSide))
        guard scale > 1 else { return self }
        let w = max(1, width / scale), h = max(1, height / scale)
        var out = [UInt8](repeating: 0, count: w * h)
        for y in 0..<h {
            for x in 0..<w {
                var sum = 0, n = 0
                for dy in 0..<scale { for dx in 0..<scale { sum += Int(alpha[min(height - 1, y * scale + dy) * width + min(width - 1, x * scale + dx)]); n += 1 } }
                out[y * w + x] = UInt8(min(255, sum / max(1, n)))
            }
        }
        return ImageMask(width: w, height: h, alpha: out)
    }
}

/// Infers a biped skeleton from one image's alpha mask: core chain from the bounding box, limbs from
/// side appendages (arms) and split runs in the lower half (legs). Works for cut-out characters on
/// transparent backgrounds; for photos pass a person-segmentation mask instead of alpha.
public enum MaskAnalyzer {
    public struct Limb: Hashable {
        public var side: Double      // -1 left (screen), +1 right
        public var isArm: Bool
        public var attach: Vec2      // mask coordinates, y down
        public var tip: Vec2
    }
    public struct Plan: Hashable {
        public var bounds: Rect
        public var limbs: [Limb]
    }

    public static func analyze(_ mask: ImageMask) -> Plan? {
        // bounding box
        var minX = mask.width, minY = mask.height, maxX = -1, maxY = -1
        for y in 0..<mask.height { for x in 0..<mask.width where mask[x, y] {
            minX = min(minX, x); maxX = max(maxX, x); minY = min(minY, y); maxY = max(maxY, y)
        } }
        guard maxX > minX + 2, maxY > minY + 2 else { return nil }
        let bounds = Rect(minX: Double(minX), minY: Double(minY), maxX: Double(maxX + 1), maxY: Double(maxY + 1))
        let cx = bounds.center.x
        let H = bounds.height
        struct Run { var start: Int; var end: Int; var y: Int }
        // runs per row (merge gaps ≤ 2 px)
        func runs(y: Int) -> [Run] {
            var out: [Run] = []
            var start = -1, last = -1
            for x in minX...maxX {
                if mask[x, y] {
                    if start < 0 { start = x }
                    else if x - last > 3 { out.append(Run(start: start, end: last, y: y)); start = x }
                    last = x
                }
            }
            if start >= 0 { out.append(Run(start: start, end: last, y: y)) }
            return out
        }
        func center(_ r: Run) -> Double { Double(r.start + r.end) / 2 }
        // central (torso) run: the one overlapping the horizontal centre band
        func central(_ rs: [Run]) -> Run? {
            if rs.isEmpty { return nil }
            if let c = rs.first(where: { Double($0.start) <= cx + bounds.width * 0.12 && Double($0.end) >= cx - bounds.width * 0.12 }) { return c }
            return rs.max(by: { $0.end - $0.start < $1.end - $1.start })
        }
        var arms: [Limb] = []
        var legs: [Limb] = []
        // track side regions in the upper 60 %
        struct Region { var side: Double; var runs: [Run] }
        var current: [Double: Region] = [:]
        func finish(_ region: Region) {
            guard region.runs.count >= max(3, Int(H * 0.1)) else { return }
            let widest = region.runs.max(by: { $0.end - $0.start < $1.end - $1.start })!
            let first = region.runs.first!, last = region.runs.last!
            let w = Double(widest.end - widest.start), h = Double(last.y - first.y)
            let attach: Vec2, tip: Vec2
            if h > w * 1.6 {
                attach = Vec2(center(first), Double(first.y))
                tip = Vec2(center(last), Double(last.y))
            } else {
                let inner = region.side > 0 ? Double(widest.start) : Double(widest.end)
                let outer = region.side > 0 ? Double(widest.end) : Double(widest.start)
                attach = Vec2(inner, Double(widest.y))
                tip = Vec2(outer, Double(widest.y))
            }
            let midY = Double(first.y + last.y) / 2
            // Only arms come from side tracking; legs come from the paired-run scan below (both legs are "side" runs there).
            if midY < bounds.minY + H * 0.6 { arms.append(Limb(side: region.side, isArm: true, attach: attach, tip: tip)) }
        }
        for y in minY...maxY {
            let rs = runs(y: y)
            guard let c = central(rs) else { for (_, r) in current { finish(r) }; current = [:]; continue }
            for side in [-1.0, 1.0] {
                let sideRuns = rs.filter { side < 0 ? $0.end < c.start - 2 : $0.start > c.end + 2 }
                if let r = sideRuns.max(by: { $0.end - $0.start < $1.end - $1.start }) {
                    if current[side] == nil { current[side] = Region(side: side, runs: []) }
                    current[side]!.runs.append(r)
                } else if let reg = current[side] {
                    finish(reg)
                    current[side] = nil
                }
            }
        }
        for (_, r) in current { finish(r) }
        // legs: rows in the lower 45 % with two separated runs → pair of legs
        var legRows: [(Int, Run, Run)] = []
        for y in Int(bounds.minY + H * 0.55)...maxY {
            let rs = runs(y: y)
            let left = rs.filter { Double($0.end) < cx }, right = rs.filter { Double($0.start) > cx }
            if let l = left.max(by: { $0.end - $0.start < $1.end - $1.start }), let r = right.max(by: { $0.end - $0.start < $1.end - $1.start }), l.end - l.start >= 1, r.end - r.start >= 1 {
                legRows.append((y, l, r))
            }
        }
        if legRows.count >= max(3, Int(H * 0.1)) {
            let f = legRows.first!, l = legRows.last!
            legs.append(Limb(side: -1, isArm: false, attach: Vec2(center(f.1), Double(f.0)), tip: Vec2(center(l.1), Double(l.0))))
            legs.append(Limb(side: 1, isArm: false, attach: Vec2(center(f.2), Double(f.0)), tip: Vec2(center(l.2), Double(l.0))))
        }
        // keep the longest limb per side and type
        func pick(_ arr: [Limb]) -> [Limb] {
            var out: [Limb] = []
            for side in [-1.0, 1.0] { if let best = arr.filter({ $0.side == side }).max(by: { $0.attach.distance(to: $0.tip) < $1.attach.distance(to: $1.tip) }) { out.append(best) } }
            return out
        }
        return Plan(bounds: bounds, limbs: pick(arms) + pick(legs))
    }

    /// Connected components (4-neighbour flood fill) of the opaque region – one per character when
    /// several figures share an image. Small specks below `minArea` are ignored.
    public static func components(_ mask: ImageMask, minArea: Int? = nil) -> [ImageMask] {
        let w = mask.width, h = mask.height
        var seen = [Bool](repeating: false, count: w * h)
        let minA = minArea ?? max(16, (w * h) / 400)
        var out: [ImageMask] = []
        var stack: [Int] = []
        for start in 0..<(w * h) {
            guard !seen[start], mask.alpha[start] > 40 else { continue }
            var pixels: [Int] = []
            stack.append(start); seen[start] = true
            while let idx = stack.popLast() {
                pixels.append(idx)
                let x = idx % w, y = idx / w
                for n in [x > 0 ? idx - 1 : -1, x < w - 1 ? idx + 1 : -1, y > 0 ? idx - w : -1, y < h - 1 ? idx + w : -1] where n >= 0 {
                    if !seen[n], mask.alpha[n] > 40 { seen[n] = true; stack.append(n) }
                }
            }
            guard pixels.count >= minA else { continue }
            var alpha = [UInt8](repeating: 0, count: w * h)
            for px in pixels { alpha[px] = mask.alpha[px] }
            out.append(ImageMask(width: w, height: h, alpha: alpha))
        }
        return out.sorted { $0.alpha.filter { $0 > 40 }.count > $1.alpha.filter { $0 > 40 }.count }
    }

    /// Converts a plan (mask coordinates) into bones + a binding for the image layer.
    @discardableResult
    public static func rig(_ plan: Plan, layer: Layer, into project: inout Project, rootName: String = "hips") -> Int {
        let b = layer.bounds
        let sx = b.width / max(1, plan.bounds.width), sy = b.height / max(1, plan.bounds.height)
        func map(_ p: Vec2) -> Vec2 { Vec2(b.minX + (p.x - plan.bounds.minX) * sx, b.minY + (p.y - plan.bounds.minY) * sy) }
        let cx = map(Vec2(plan.bounds.center.x, 0)).x
        let bottom = map(Vec2(0, plan.bounds.maxY)).y, top = map(Vec2(0, plan.bounds.minY)).y
        let H = max(1, bottom - top)
        let hipsPos = Vec2(cx, bottom - H * 0.4)
        let hips = Bone(name: rootName, parentID: nil, head: hipsPos, length: H * 0.2, restAngle: -90, colorHex: "#FF9F0A", tags: ["root", "hips", "body"])
        let spine = Bone(name: "spine", parentID: hips.id, head: Vec2(hips.length, 0), length: H * 0.2, restAngle: 0, colorHex: "#FF9F0A", tags: ["spine", "body"])
        let head = Bone(name: "head", parentID: spine.id, head: Vec2(spine.length, 0), length: H * 0.18, restAngle: 0, colorHex: "#FFD60A", tags: ["head", "neck"])
        var bones = [hips, spine, head]
        let hipsRest = AffineTransform.translation(hipsPos) * AffineTransform.rotation(radians: -.pi / 2)
        let spineRest = hipsRest * AffineTransform.translation(Vec2(hips.length, 0))
        for limb in plan.limbs {
            let a = map(limb.attach), t = map(limb.tip)
            let len = max(4, a.distance(to: t))
            let worldAngle = atan2(t.y - a.y, t.x - a.x) * Angle.rad2deg
            let parent = limb.isArm ? spine : hips
            let parentRest = limb.isArm ? spineRest : hipsRest
            let localHead = parentRest.inverted.apply(a)
            let restAngle = Angle.normalize((worldAngle - parentRest.rotation * Angle.rad2deg) * Angle.deg2rad) * Angle.rad2deg
            let tagSide = limb.side > 0 ? "left" : "right"
            bones.append(Bone(name: (limb.isArm ? "arm_" : "leg_") + tagSide + (limb.isArm ? "_upper" : "_thigh"),
                              parentID: parent.id, head: localHead, length: len, restAngle: restAngle,
                              bendSign: limb.side * (limb.isArm ? -1 : 1), colorHex: limb.isArm ? "#30D158" : "#BF5AF2",
                              tags: [limb.isArm ? "arm" : "leg", limb.isArm ? "upper" : "thigh", tagSide]))
        }
        project.bones.append(contentsOf: bones)
        if let i = project.layerIndex(layer.id) {
            project.layers[i].boundBoneIDs = bones.map { $0.id }
            project.layers[i].bindingMode = .smooth
            project.layers[i].weightOverrides = nil
        }
        return bones.count
    }
}

extension MaskAnalyzer {
    /// Device adapters own the source bitmap. The controller and the inspector
    /// share an all-or-nothing edit: never hide the source with one actor missing.
    struct Instances {
        let masks: [ImageMask]
        let crop: (ImageMask) -> (png: Data, bounds: Rect)?

        enum Problem: LocalizedError {
            case source, instance
            var errorDescription: String? {
                switch self {
                case .source: return "请用独立、未绑定且没有动画的原始 PNG 拆分角色。"
                case .instance: return "有主体无法完整裁切或建骨。未修改原图，请检查轮廓或分张导入。"
                }
            }
        }

        func split(_ source: Layer, in project: inout Project) throws -> [UUID] {
            guard masks.count > 1, let index = project.layerIndex(source.id),
                  project.layers[index] == source, source.isStaticRigBitmap(in:project),
                  source.parentID == nil, source.boundBoneIDs.isEmpty, source.anim.isEmpty,
                  source.stageLane == nil, source.maskStencils.isEmpty,
                  !project.layers.contains(where: { $0.maskStencils.contains(where:{ $0.source == source.id }) }),
                  !project.linkedSceneList.contains(where: { $0.layers.values.contains(source.id) }),
                  source.visible else { throw Problem.source }
            var draft = project
            var ids: [UUID] = []
            var names = Set(project.layers.map(\.name)), boneNames = Set(project.bones.map(\.name))
            var serial = 0
            for mask in masks {
                guard mask.width > 0, mask.height > 0, mask.width <= Int.max / mask.height,
                      mask.alpha.count == mask.width * mask.height,
                      let plan = MaskAnalyzer.analyze(mask.downsampled()),
                      let image = crop(mask), !image.png.isEmpty, !image.bounds.isEmpty else { throw Problem.instance }
                repeat { serial += 1 } while names.contains("\(source.name) \(serial)") || boneNames.contains("hips_\(serial)")
                let name = "\(source.name) \(serial)"
                names.insert(name)
                let asset = Asset(name:name,pngBase64:image.png.base64EncodedString())
                let layer = Layer(name:name,kind:.image,order:source.order,assetID:asset.id,
                                  pivot:image.bounds.center,bounds:image.bounds,tags:["character","instance"])
                draft.assets.append(asset)
                draft.layers.append(layer)
                guard layer.isStaticRigBitmap(in:draft) else { throw Problem.instance }
                let start = draft.bones.count
                let count = MaskAnalyzer.rig(plan,layer:layer,into:&draft,rootName:"hips_\(serial)")
                guard count > 0, draft.bones.count == start + count else { throw Problem.instance }
                for i in start..<draft.bones.count {
                    var bone = draft.bones[i].name
                    if i != start { bone += "_\(serial)" }
                    while boneNames.contains(bone) { bone += "_" }
                    boneNames.insert(bone)
                    draft.bones[i].name = bone
                }
                ids.append(layer.id)
            }
            draft.layers[index].visible = false
            try ProjectFile.validate(draft)
            project = draft
            return ids
        }
    }
}
