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
        guard !excludingStrokes || (layer.kind == .vector && !layer.effectSettings.isActive && layer.jointPatch == nil),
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
