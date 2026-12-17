import Foundation

/// Offscreen exports can evict shot-local textures at hard cuts. Mask sources
/// stay pinned even when their own animated opacity means they are not drawn.
struct ShotTextureWindow {
    let pinned: Set<UUID>
    let deferred: [Layer]

    init?(project: Project) {
        let maskSources = Set(project.layers.flatMap { $0.maskStencils.map(\.source) }).union(GroupCompositeEdit.memberSourceIDs(in:project))
        let layers = project.layers.filter(\.isRenderable)
        // A user-authored portrait, imported cel sheet or 100th shot has the
        // same lifetime semantics as a generated wide shot. Ancestors can
        // hide a whole subtree; cycle protection is important during preview.
        let indexed = Dictionary(project.layers.map { ($0.id,$0) },uniquingKeysWith:{ first,_ in first })
        var decisions = [UUID:Bool]()
        func temporal(_ leaf:Layer) -> Bool {
            var cursor = leaf, seen = Set<UUID>(), result = false
            while seen.insert(cursor.id).inserted {
                if let cached = decisions[cursor.id] { result = cached; break }
                if !cursor.visible || cursor.kind == .switchLayer || cursor.stageLane?.span != nil ||
                    (cursor.anim.opacity.isDiscrete && !cursor.anim.opacity.isEmpty) { result = true; break }
                guard let parent = cursor.parentID, let next = indexed[parent] else { break }
                cursor = next
            }
            for id in seen { decisions[id] = result }
            return result
        }
        let eligible = layers.filter { !maskSources.contains($0.id) && temporal($0) }
        guard !eligible.isEmpty else { return nil }
        deferred = eligible
        pinned = Set(layers.map(\.id)).subtracting(eligible.map(\.id))
    }

    // Isolation may defer attenuation to a separate composite. A positive
    // contribution below the final visibility threshold can still be drawn
    // into that intermediate surface. Do not evict its texture too early.
    func active(in pose: Pose) -> [Layer] { deferred.filter { pose.effectiveOpacity($0) > 0 } }

    func resident(in pose:Pose) -> Set<UUID> { pinned.union(active(in:pose).map(\.id)) }

}

/// Exactly the inputs baked into a texture or mesh, not per-frame animation or draw state.
/// Comparing the shared values also catches a replaced PNG with the same asset UUID.
struct RenderInputs: Equatable {
    let kind: LayerKind
    let bounds: Rect
    let art: VectorArt?
    // Includes source paint, order and relative matrix in the cache key.
    private(set) var jointFill: JointFill?
    let text: TextSpec?
    let pngBase64: String?
    let effects: LayerEffects
    let bindingMode: BindingMode
    let overrides: [Int: [UUID: Double]]?
    let boneIDs: [UUID]
    let rest: [UUID: AffineTransform]
    let lengths: [UUID: Double]
    let boundMesh: Rect?
    let columns: Int
    let rows: Int

    /// Resolve the exact pose, including point animation, before caching.
    /// A held sample reuses a texture, but the clip time itself is not a key.
    static func effectFrame(layer:Layer, pose:Pose) -> RenderInputs? {
        guard layer.hasDynamicEffects else { return nil }
        var frame = layer
        frame.effects = pose.evaluatedEffects(layer)
        // The frame now owns the evaluated effects and reserved padding.
        // Preserve other smart controls without adding the effect reserve twice.
        let remaining = (frame.smartChannels ?? []).filter { !$0.property.isEffect }
        frame.smartChannels = remaining.isEmpty ? nil : remaining
        if frame.samplesVectorGeometry { return pointFrame(layer:frame,pose:pose) }
        var images:[UUID:String] = [:], lengths:[UUID:Double] = [:]
        if let id = frame.assetID { images[id] = pose.project.assets.first(where:{ $0.id == id })?.pngBase64 }
        if !frame.boundBoneIDs.isEmpty {
            for b in pose.project.bones where frame.boundBoneIDs.contains(b.id) { lengths[b.id] = b.length }
        }
        return RenderInputs(layer:frame,images:images,rest:pose.boneRest,lengths:lengths)
    }

    /// Frame geometry, including Bézier control points, has already been skinned.
    /// Preserve style and effects; use the new bounds so the raster is not clipped.
    static func pointFrame(layer: Layer, pose: Pose, excludingStrokes: Bool = false) -> RenderInputs? {
        guard !excludingStrokes || (layer.kind == .vector && !layer.hasVisualEffects && layer.jointPatch == nil),
              let sample = VectorPointPose(layer: layer, pose: pose),
              let composed = try? sample.renderedArt(layer: layer, pose: pose, excludingStrokes:excludingStrokes) else { return nil }
        var frame = layer
        frame.art = composed
        frame.bounds = composed.bounds
        frame.boundBoneIDs = []  // skin was applied to geometry, not to an old raster
        frame.weightOverrides = nil
        var inputs = RenderInputs(layer: frame, images: [:], rest: [:], lengths: [:])
        if layer.jointPatch?.liveFill == true {
            guard let fill = JointFill(layer: layer, pose: pose, nativeTexture: true) else { return nil }
            inputs.jointFill = fill
        }
        return inputs
    }

    init(layer: Layer, images: [UUID: String], rest: [UUID: AffineTransform], lengths: [UUID: Double]) {
        kind = layer.kind
        bounds = layer.bounds
        art = layer.art
        text = layer.text
        pngBase64 = layer.assetID.flatMap { images[$0] }
        effects = layer.effectSettings
        bindingMode = layer.bindingMode
        overrides = layer.weightOverrides
        // 60 float4x4 matrices fit in Metal's 4 KiB setVertexBytes limit.
        boneIDs = Array(layer.boundBoneIDs.prefix(60))
        var transforms: [UUID: AffineTransform] = [:], sizes: [UUID: Double] = [:]
        for id in boneIDs {
            transforms[id] = rest[id]
            sizes[id] = lengths[id]
        }
        self.rest = transforms
        self.lengths = sizes
        // Painted weights address the same row-major grid as the brush.
        let grid = boneIDs.isEmpty ? nil : layer.meshSpec()
        boundMesh = grid?.bounds
        columns = grid?.columns ?? 1
        rows = grid?.rows ?? 1
    }
}

/// The worker may finish after an edit, undo, or deletion. Only the most recently
/// requested build for a layer may publish. No rasterization runs under this lock.
final class RenderAssetStore<Value> {
    final class Ticket {
        let id: UUID
        let inputs: RenderInputs
        init(id: UUID, inputs: RenderInputs) { self.id = id; self.inputs = inputs }
    }

    private let lock = NSLock()
    private var assets: [UUID: (inputs: RenderInputs, value: Value)] = [:]
    private var pending: [UUID: Ticket] = [:]
    private var builds = 0

    var buildCount: Int { lock.withLock { builds } }
    var cachedCount: Int { lock.withLock { assets.count } }
    func isPending(_ id: UUID) -> Bool { lock.withLock { pending[id] != nil } }
    func asset(for id: UUID) -> Value? { lock.withLock { assets[id]?.value } }

    func retainOnly(_ ids: Set<UUID>) {
        lock.withLock {
            for id in assets.keys.filter({ !ids.contains($0) }) { assets[id] = nil }
            for id in pending.keys.filter({ !ids.contains($0) }) { pending[id] = nil }
        }
    }

    func reserve(id: UUID, inputs: RenderInputs, synchronous: Bool) -> Ticket? {
        lock.withLock {
            if assets[id]?.inputs == inputs { return nil }
            if !synchronous, pending[id]?.inputs == inputs { return nil }
            assets[id] = nil
            let ticket = Ticket(id: id, inputs: inputs)
            pending[id] = ticket
            return ticket
        }
    }

    @discardableResult
    func finish(_ ticket: Ticket, with value: Value?) -> Bool {
        lock.withLock {
            guard pending[ticket.id] === ticket else { return false }
            pending[ticket.id] = nil
            guard let value else { return false }
            assets[ticket.id] = (ticket.inputs, value)
            builds += 1
            return true
        }
    }
}

enum PixelChannels {
    /// A channel permutation only: alpha and the premultiplication convention are unchanged.
    static func bgraToRGBA(_ bytes: inout [UInt8]) {
        precondition(bytes.count.isMultiple(of: 4))
        for i in stride(from: 0, to: bytes.count, by: 4) { bytes.swapAt(i, i + 2) }
    }
}

/// The 2048 px budget applies to the padded raster, including long text and very
/// large imported paths. A fixed minimum scale can exceed that budget arbitrarily.
struct RasterSurface {
    let size: CGSize
    let scale: CGFloat

    init?(designSize: Vec2, requestedScale: Double) {
        let w = designSize.x, h = designSize.y
        guard w.isFinite, h.isFinite, w > 0, h > 0, requestedScale.isFinite, requestedScale > 0 else { return nil }
        let factor = min(requestedScale, 2048.0 / max(w, h))
        let onePixel = 1.0 / factor
        guard onePixel.isFinite else { return nil }
        size = CGSize(width: max(w, onePixel), height: max(h, onePixel))
        scale = CGFloat(factor)
    }
}

/// The live preview is frame-locked only when explicitly enabled. Keep the
/// playhead/audio clock continuous and never round a paused sub-frame edit.
struct PreviewFrameSample: Equatable {
    let frame: Int
    let time: Double

    init?(clock: FrameClock, duration: Double, time: Double) {
        guard time.isFinite, time >= 0, time < duration,
              let count = clock.count(seconds: duration),
              let index = Int(exactly: floor(time * clock.rate + 1e-7)) else { return nil }
        let position = min(count - 1, max(0, index))
        self.frame = position
        self.time = clock.seconds(position)
    }
}

/// Independent of the GPU asset store. The user camera is constant across
/// frames; the animated camera and background belong to the project revision.
/// A single viewport per window bounds memory when canvases have different sizes.
struct PreviewFrameScope: Equatable {
    var document: UUID
    var revision: Int
    var clock: FrameClock
    var width: Int
    var height: Int
    var zoom: Double
    var center: Vec2?
    var rotation: Double
}

/// Completed BGRA surfaces, not an estimate of resident source layers.
/// A clear retires in-flight surfaces immediately but continues charging
/// their bytes until Metal releases its last reader/writer. Never block the
/// main thread waiting for the GPU, even if that means skipping a capture.
@MainActor
final class PreviewFrameCache<Surface> {
    struct Ticket {
        let id: UUID
        let surface: Surface
    }
    private struct Entry {
        let frame: Int
        let surface: Surface
        let bytes: Int
        var writing = true
        var reading = 0
        var retired = false
        var busy: Bool { writing || reading > 0 }
    }

    private(set) var scope: PreviewFrameScope?
    private var entries: [UUID:Entry] = [:]
    private var order: [UUID] = [] // least recently used first; excludes retired slots
    private(set) var limit = 0
    private(set) var hits = 0
    private(set) var allocatedBytes = 0
    private var captureNote = ""
    let byteBudget = 48 * 1024 * 1024
    var saved: Int { order.reduce(0) { $0 + (entries[$1]?.writing == false ? 1 : 0) } }
    var pending: Int { order.count - saved }

    @discardableResult func setLimit(_ frames: Int) -> Bool {
        guard (0...300).contains(frames) else { return false }
        if frames != limit { clear(); limit = frames }
        return true
    }

    private func release(_ id: UUID) {
        guard let item = entries.removeValue(forKey: id) else { return }
        allocatedBytes -= item.bytes
        order.removeAll { $0 == id }
    }

    private func retire(_ id: UUID) {
        guard entries[id]?.busy == true else { release(id); return }
        entries[id]?.retired = true
        order.removeAll { $0 == id }
    }

    func clear() {
        for id in order { retire(id) }
        scope = nil
        captureNote = ""
        hits = 0
    }

    func prepare(_ view: PreviewFrameScope) {
        guard scope != view else { return }
        clear()
        scope = view
    }

    func beginRead(_ frame: Int) -> Ticket? {
        guard let id = order.first(where: { entries[$0]?.frame == frame }),
              let item = entries[id], !item.writing else { return nil }
        entries[id]?.reading += 1
        order.removeAll { $0 == id }
        order.append(id)
        return Ticket(id:id, surface:item.surface)
    }

    func endRead(_ id: UUID, success: Bool) {
        guard let item = entries[id], item.reading > 0 else { return }
        entries[id]?.reading -= 1
        if !success || item.retired { retire(id) }
        else { hits &+= 1 }
    }

    func beginWrite(_ frame: Int, requiredBytes: Int, make: () -> (Surface,Int)?) -> Ticket? {
        guard limit > 0, scope != nil, frame >= 0, requiredBytes > 0,
              !order.contains(where: { entries[$0]?.frame == frame }) else { return nil }
        guard requiredBytes <= byteBudget else {
            captureNote = "当前预览单帧超过容量，请缩小画布窗口。"
            return nil
        }
        let texture: Surface, bytes: Int
        if entries.count >= limit || allocatedBytes > byteBudget - requiredBytes {
            // Same scope guarantees the same texture descriptor. Recycle
            // only a fully idle surface, and issue a fresh completion ID.
            guard let id = order.first(where: { entries[$0]?.busy == false }),
                  let item = entries[id], entries.count <= limit else { return nil }
            texture = item.surface
            bytes = item.bytes
            release(id)
        } else {
            guard let created = make(), created.1 > 0,
                  created.1 <= byteBudget - allocatedBytes else {
                captureNote = "当前无法分配缓存纹理，继续正常绘制。"
                return nil
            }
            texture = created.0
            bytes = created.1
        }
        let id = UUID()
        entries[id] = Entry(frame:frame, surface:texture, bytes:bytes)
        order.append(id)
        allocatedBytes += bytes
        return Ticket(id:id, surface:texture)
    }

    func endWrite(_ id: UUID, success: Bool) {
        guard let item = entries[id], item.writing else { return }
        if !success || item.retired {
            if !item.retired { captureNote = "上次复制未成功，该帧没有缓存。" }
            release(id)
        } else {
            entries[id]?.writing = false
            captureNote = ""
        }
    }

    func report(onion: Bool) -> String {
        let state = limit == 0 ? "关闭" : "上限 \(limit) 帧" + (onion ? "，洋葱皮开启时旁路" : "")
        let storage = String(format:"%.2f",Double(allocatedBytes) / 1_048_576)
        return "本窗口预览帧缓存：\(state)。已存 \(saved) 帧，写入中 \(pending) 帧，成功复用 \(hits) 次。缓存纹理 \(storage) / 48 MiB（含等待释放，不是设备总显存）。" + captureNote
    }
}
