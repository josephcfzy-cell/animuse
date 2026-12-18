import Foundation

/// The native projected compositor is more general than the portable
/// backends. The shared portable pass is deliberately exact only for plain
/// vector sheets. SVG can project their paths into final pixel coordinates;
/// the HTML CSS camera cannot project a shared composite inside a mask.
enum ProjectedMatteOutput {
    enum Format { case svg, web, pupilRaster }
    enum Problem: LocalizedError {
        case webPinhole, webGaussianMatte, temporalRaster, vectorScope, pupilRaster, expansionGrid
        var errorDescription: String? {
            switch self {
            case .expansionGrid: return "逐光圈组合蒙版外扩的桌面参考光栅需要原始画幅 1×，不在缩放网格上近似一像素。请用原始尺寸，或使用 iOS 原生输出。"
            case .pupilRaster: return "多平面组合蒙版的有限入瞳必须逐光线重算，SVG 和网页不能保留这个合成过程。请选择原生光栅图片或视频。"
            case .webPinhole: return "网页暂不支持三维透视下的组合成蒙版。可改用单眼原生图片或视频；纯矢量工程也可导出 SVG。"
            case .temporalRaster: return "多平面组合成蒙版与快门或颗粒需要离屏光栅合成。请选择位图或视频，不会改成单帧近似。"
            case .webGaussianMatte: return "网页暂不能保持多平面组合蒙版的高斯扩边。请用原生图片、视频或受支持的纯矢量 SVG。"
            case .vectorScope: return "多平面组合成蒙版的网页与 SVG 目前只支持正常混合、无图层特效、无自定义深度排序的纯矢量。请改用原生图片或视频。"
            }
        }
    }

    static func check(_ project:Project, plan:CompositeMaskGraph.Plan, format:Format) throws {
        guard plan.usesProjectedMattes else { return }
        if format != .pupilRaster && CompositeMaskGraph.usesSampledPupil(project) { throw Problem.pupilRaster }
        if format == .web && project.camera.exposure?.active == true { throw Problem.temporalRaster }
        if format == .web && plan.usesGaussianMatte { throw Problem.webGaussianMatte }
        if format == .web && project.isPerspectiveCamera { throw Problem.webPinhole }
        // Private raster rays can carry the *sampled* painter order as
        // explicit paths. Do not expose these as a standalone pupil SVG
        // or silently relax the old portable sharp/Gaussian output scope.
        let sortedRay = format == .pupilRaster && CompositeMaskGraph.usesSampledPupil(project)
        let alphaPlates = sortedRay && !project.isPerspectiveCamera
            ? Set(plan.layers.values.flatMap { row in
                row.maskStencils.compactMap { edge -> UUID? in
                    guard edge.expandPixel == true, edge.composited != true,
                          plan.layers[edge.source]?.kind == .image else { return nil }
                    return edge.source // the projected plan already validated this raw operand
                }
            }) : []
        guard sortedRay || project.camera.multiplane?.trueDistanceSort != true,
              project.layers.allSatisfy({ row in
                  (!row.isRenderable || row.kind == .vector || alphaPlates.contains(row.id)) && row.jointPatch == nil &&
                  !row.hasVisualEffects && (sortedRay || row.childPlaneOrder == nil) &&
                  (row.blendMode == nil || row.blendMode == .normal)
              }) else { throw Problem.vectorScope }
    }
}

/// One self-contained HTML file: the picture as SVG, the motion as data sampled from the project's own
/// evaluation (bones, tracks, switches, particles, camera) and a small runtime that skins it, plus the
/// voice track. Any browser plays it, and everything in it stays readable and editable as text.
public enum HTMExport {

    /// Build a balanced, premultiplied average. feMerge would perform alpha
    /// compositing instead of integrating radiance/coverage over the pupil.
    /// An explicit result tree also avoids rounding every sample to 1/N alpha.
    static func irisPrimitives(_ id: String, _ pupil: CineIris.Footprint,
                               sigma: Double, sign: Double) -> String {
        let radius = 2*sigma
        let dev = radius*pupil.prefilter
        var body = "<feGaussianBlur id=\"\(id)Blur\" in=\"SourceGraphic\" stdDeviation=\"\(matrixNumber(dev))\" result=\"soft\"/>"
        func emit(_ start: Int, _ count: Int) -> String {
            if count == 1 {
                let tap = pupil.taps[start]
                let factor: Double = radius * sign
                let pt = Vec2(tap.x * factor, tap.y * factor)
                let result = "a\(start)"
                body += "<feOffset id=\"\(id)T\(start)\" in=\"soft\" dx=\"\(matrixNumber(pt.x))\" dy=\"\(matrixNumber(pt.y))\" result=\"\(result)\"/>"
                return result
            }
            let left = count/2
            let a = emit(start, left), b = emit(start+left, count-left)
            let mix = Double(left)/Double(count)
            let result = "m\(start)_\(count)"
            body += "<feComposite in=\"\(a)\" in2=\"\(b)\" operator=\"arithmetic\" k1=\"0\" k2=\"\(matrixNumber(mix))\" k3=\"\(matrixNumber(1-mix))\" k4=\"0\" result=\"\(result)\"/>"
            return result
        }
        _ = emit(0,pupil.taps.count)
        return body
    }

    public struct Options {
        public var fps: Int = 30
        /// nil = the project's own loop setting.
        public var loops: Bool?
        public var maxFrames = 1200
        /// Preserve the source clock and every displayed frame; never fall back to spread.
        public var everySourceFrame = false
        public init(fps: Int = 30, loops: Bool? = nil, maxFrames: Int = 1200,
                    everySourceFrame: Bool = false) {
            self.fps = fps; self.loops = loops; self.maxFrames = maxFrames
            self.everySourceFrame = everySourceFrame
        }
    }

    enum ExactProblem: LocalizedError {
        case clock, duration, complexity, size
        var errorDescription: String? {
            switch self {
            case .clock: return "逐帧网页支持 1–120 fps 的工程帧率。"
            case .duration: return "逐帧网页每个文件最多 3,600 个有效画格（另有末帧）。请拆分镜头，或明确改选轻量采样。"
            case .complexity: return "该工程超过逐帧网页的安全复杂度；请拆分镜头或选择轻量采样。"
            case .size: return "逐帧网页的画面或声音超过容量限制。请分段导出，不会自动降低帧率。"
            }
        }
    }

    /// Same preflight for handoff, export panel, and encoder. The count excludes
    /// the poster at the duration endpoint. Cost is bounded before allocation.
    static func exactFrameCount(for project: Project) throws -> Int {
        guard FrameClock.editingRates.contains(project.fps), project.frameClock.denominator > 0 else { throw ExactProblem.clock }
        guard let count = project.frameClock.count(seconds: project.duration), (1...3_600).contains(count) else {
            throw ExactProblem.duration
        }
        guard project.layers.count <= 2_048, project.bones.count <= 2_048 else { throw ExactProblem.complexity }
        let switching = VectorSwitchInterpolation.sampledIDs(in: project)
        let mattePlan = try CompositeMaskGraph.plan(project)
        try ProjectedMatteOutput.check(project,plan:mattePlan,format:.web)
        try CompositeMaskGraph.checkPortableParticleWork(mattePlan)
        var cost = 1 + project.bones.count * 6 + mattePlan.members.values.reduce(0) { $0 + $1.count * 2 }
        let limit = 12_000_000 / (count + 1)
        for layer in project.layers {
            cost += 8 + layer.maskStencils.count * 8
            if let patch = layer.jointPatch, patch.liveFill == true,
               let source = project.layer(patch.source), let art = source.art {
                let costPerCommand = art.hasLiquidShapes ? 6 : 2
                for shape in art.shapes {
                    guard shape.commands.count <= limit else { throw ExactProblem.complexity }
                    cost += max(1, shape.commands.count) * costPerCommand
                    guard cost <= limit else { throw ExactProblem.complexity }
                }
            }
            if let particle = layer.particle {
                let fixed = particle.scatterPoints?.count ?? 0
                if mattePlan.particleLayers.contains(layer.id) {
                    // Scoped stamps were checked before this preflight; a
                    // fixed painted count is the actual animation memory.
                    cost += (fixed > 0 ? fixed : max(1,particle.count)) * 7
                } else {
                    guard (0...4_096).contains(particle.count) else { throw ExactProblem.complexity }
                    cost += max(1,particle.count) * 7
                }
            }
            if let art = layer.art {
                let hasBrushing = art.hasInk || art.hasLiquidShapes
                if switching.contains(layer.id) || layer.samplesVectorGeometry || hasBrushing ||
                    !layer.maskStencils.isEmpty || !layer.boundBoneIDs.isEmpty {
                    for shape in art.shapes {
                        guard shape.commands.count <= limit else { throw ExactProblem.complexity }
                        cost += max(1, shape.commands.count) * (hasBrushing ? 6 : 2)
                        guard cost <= limit else { throw ExactProblem.complexity }
                    }
                }
            }
            guard cost <= limit else { throw ExactProblem.complexity }
        }
        var embedded = 0
        for asset in project.assets {
            embedded += asset.pngBase64.utf8.count
            guard embedded <= 32 * 1_024 * 1_024 else { throw ExactProblem.size }
        }
        try checkPointColorOutput(project,frames:count+1)
        return count
    }

    private static let pointColorBudget = 32 * 1024 * 1024
    // Includes base64, bounds, JSON syntax and one initial SVG copy.
    private static let pointColorSampleBytes = 40_000

    private static func checkPointColorOutput(_ project:Project, frames:Int) throws {
        var used = 0
        for layer in project.layers {
            guard let art = layer.art, art.hasPointColors else { continue }
            guard !project.isPerspectiveCamera else { throw PointColors.Problem.perspective }
            let count = art.shapes.lazy.filter { $0.pointColors != nil }.count
            let dynamic = layer.hasPointKeys || !layer.boundBoneIDs.isEmpty
            guard count <= PointColors.shapeLimit, (0..<1_000_000).contains(frames) else { throw PointColors.Problem.budget }
            let samples = dynamic ? frames+1 : 1
            guard samples <= (pointColorBudget-used) / (count*pointColorSampleBytes)
            else { throw PointColors.Problem.budget }
            used += samples*count*pointColorSampleBytes
        }
    }

    // Lightweight export shares the same capability decision as exact
    // handoff. Perform it before reading any soundtrack or touching files.
    static func checkMatteOutput(for project:Project) throws {
        // This preflight has no sample count yet. Reject the unsupported
        // projection before reading audio; encode then checks the real cap.
        try checkPointColorOutput(project,frames:0)
        guard project.camera.multiplane?.enabled == true,
              !CompositeMaskGraph.sources(in:project.layers).isEmpty else { return }
        let plan = try CompositeMaskGraph.plan(project)
        try ProjectedMatteOutput.check(project,plan:plan,format:.web)
    }

    public static func encode(project: Project, audio: Data?, audioMime: String = "audio/mp4", options: Options = Options()) -> String {
        let fps = options.everySourceFrame ? project.fps : max(1, min(FrameClock.editingRates.upperBound, options.fps))
        let clock = fps == project.fps ? project.frameClock : FrameClock(nominal: fps)
        // Spread a capped sample budget over the *whole* clip. Otherwise a 120 s export
        // at 30 fps would hold the last available pose for the final 80 seconds.
        let duration = project.duration.isFinite && project.duration > 0 ? project.duration : clock.seconds(1)
        let budget = max(2, options.maxFrames)
        guard let count = clock.count(seconds: duration) else { return "" }
        if options.everySourceFrame {
            guard (try? exactFrameCount(for:project)) == count,
                  (audio?.count ?? 0) <= 24 * 1_024 * 1_024 else { return "" }
        }
        let capped = !options.everySourceFrame && count > budget - 1
        let frames = capped ? budget : count + 1
        guard (try? checkPointColorOutput(project,frames:frames)) != nil else { return "" }
        let step = capped ? duration / Double(frames - 1) : clock.seconds(1)
        let renderables = project.renderOrder
        guard let spans = try? GroupCompositeEdit.spans(project, order:renderables) else { return "" }
        let groups = Array(spans.reversed())
        let nodes = renderables + groups.map(\.layer)
        guard let mattePlan = try? CompositeMaskGraph.plan(project),
              (try? ProjectedMatteOutput.check(project,plan:mattePlan,format:.web)) != nil,
              (try? CompositeMaskGraph.checkPortableParticleWork(mattePlan)) != nil else { return "" }
        let scopedParticleCount = renderables.reduce(0) { total,layer in
            guard mattePlan.particleLayers.contains(layer.id), let particle = layer.particle else { return total }
            let fixed = particle.scatterPoints?.count ?? 0
            return total + (fixed > 0 ? fixed : max(1,particle.count))
        }
        guard scopedParticleCount == 0 || frames <= 12_000_000 / (scopedParticleCount*7) else { return "" }
        let nodeSlots = Dictionary(uniqueKeysWithValues:nodes.enumerated().map { ($1.id,$0) })
        var matteIDs: [UUID:String] = [:], matteSlots: [UUID:[UUID:Int]] = [:]
        var matteRows: [(id:String,root:UUID,layer:Layer,values:[Double])] = []
        var matteMembers = Set<UUID>()
        for (i,root) in mattePlan.order.enumerated() {
            let prefix = "cm"+String(i)
            matteIDs[root] = prefix
            for (j,layer) in nodes.enumerated() where mattePlan.members[root]?.contains(layer.id) == true {
                matteSlots[root,default:[:]][layer.id] = matteRows.count
                matteRows.append((prefix+"O"+String(j),root,layer,[]))
                if layer.isRenderable { matteMembers.insert(layer.id) }
            }
        }
        guard matteRows.isEmpty || frames <= 2_000_000 / matteRows.count else { return "" }
        var pointPaths = Array(repeating: PointPathSamples(), count: nodes.count)
        var warpedImages = [Int: CurverImageSamples]()
        var jointWindows = [Int: JointWindowSamples]()
        // Resolve static operators once. Animated operands are evaluated using
        // the same skinned source paths as the native frame rasterizer.
        var liquidArt: [UUID: VectorArt] = [:]
        let fillIDs = Set(nodes.flatMap { $0.maskStencils.filter { $0.excludeStrokes == true }.map(\.source) })
        var fillArt: [UUID: VectorArt] = [:]
        for layer in renderables where layer.kind == .vector {
            if let source = layer.art, source.hasLiquidShapes || source.hasBucketRegions || source.hasInk || fillIDs.contains(layer.id) {
                guard let result = try? source.drawingSlots(at: 0) else { return "" }
                if source.hasLiquidShapes || source.hasBucketRegions || source.hasInk { liquidArt[layer.id] = result.art }
                if fillIDs.contains(layer.id) { fillArt[layer.id] = result.fillOnly().art }
            }
        }
        let stencilIDs = Set(nodes.flatMap { $0.maskStencils.map(\.source) })
        let switching = VectorSwitchInterpolation.sampledIDs(in: project)
        let sourceSlots = Dictionary(uniqueKeysWithValues: renderables.enumerated().map { ($1.id, $0) })
        var sourceAlpha = [UUID:[Double]]()
        let sampleGeometry = nodes.map { layer in
            if layer.art?.hasPointColors == true, !layer.boundBoneIDs.isEmpty { return true }
            if samplesPaintedSkin(layer) { return true }
            if layer.kind == .vector, layer.art?.isEmpty == false, switching.contains(layer.id) { return true }
            if layer.art?.hasInk == true && layer.boundBoneIDs.isEmpty && !layer.hasPointKeys && !layer.hasCurvers
                && !layer.hasSmartShapes && !layer.hasPaintKeys && !layer.hasSmartPaint && layer.art?.hasArtTracks != true {
                return layer.art?.hasAnimatedInk == true
            }
            return layer.samplesVectorGeometry || (layer.kind == .vector && stencilIDs.contains(layer.id) && !layer.boundBoneIDs.isEmpty)
        }
        // Guard mobile memory before building the combined HTML document.
        var inkBytesRemaining = 64 * 1024 * 1024
        var ranges: [Range<Int>] = []
        var layout: DepthPlanes.Stack?
        var mixed = Set<UUID>()
        var groupMarkup = [(start:Int,end:Int,text:String)]()
        var eyeZ = [String]()
        // Authoritative per-pose ranks. Serialise only a changed ordering,
        // not every layer's world-space origin and camera for each frame.
        var sortRows = [String](), sortFrame = [String]()
        var previousOrder: [Int]?
        var sigmas: [[Double]] = []
        let pupil = project.camera.multiplane.flatMap { lens -> CineIris.Footprint? in
            guard lens.enabled, let optics = lens.photoDefocus, optics.valid else { return nil }
            return optics.iris?.footprint()
        }
        var pupilSigns = [[String]]()
        var optics: [[Double]] = []
        var stencilMatrices: [Int: [Double]] = [:]
        let boneIDs = Array(Set(renderables.flatMap { $0.boundBoneIDs })).sorted { $0.uuidString < $1.uuidString }
        let slots: [UUID: Int] = Dictionary(uniqueKeysWithValues: boneIDs.enumerated().map { ($1, $0) })
        let loops = options.loops ?? project.loop
        let W = project.canvasWidth, H = project.canvasHeight

        // ---- Per-frame samples
        var cam: [Double] = []
        var boneFrames: [Double] = []
        var opac: [[Double]] = Array(repeating: [], count: nodes.count)
        /// Per frame one matrix (6 numbers), or for particles one matrix per instance.
        var affines: [[Double]] = Array(repeating: [], count: nodes.count)
        var particleAlpha: [[Double]] = Array(repeating: [], count: nodes.count)
        let smartEffectLayers = renderables.filter { $0.hasSmartEffects }
        var smartEffectRows = [UUID:[String]]()
        var smartEffectInitial = [UUID:LayerEffects]()
        for f in 0..<frames {
            if Task.isCancelled { return "" }
            // Use the same division as frame-aligned editorial cuts and the native export.
            // Multiplying by 1/fps can land one ULP before a step key at 24 fps.
            let time = f == frames - 1 ? duration : (capped ? Double(f) * step : clock.seconds(f))
            let pose = Pose(project: project, time: time)
            for layer in smartEffectLayers {
                let evaluated = pose.evaluatedEffects(layer)
                if f == 0 { smartEffectInitial[layer.id] = evaluated }
                let row = effectRow(evaluated)
                inkBytesRemaining -= row.utf8.count + 1
                guard inkBytesRemaining >= 0 else { return "" }
                smartEffectRows[layer.id,default:[]].append(row)
            }
            if let depth = pose.depthPlanes {
                if f == 0 {
                    let stack = DepthPlanes.Stack(depth:depth,order:renderables,spans:spans)
                    layout = stack
                    mixed = Set(stack.mixed.map { spans[$0].layer.id })
                    ranges = stack.sheets.map(\.range)
                    sigmas = Array(repeating: [], count: ranges.count)
                    if pupil != nil { pupilSigns = Array(repeating: [], count: ranges.count) }
                    if depth.frame != nil { optics = Array(repeating: [], count: ranges.count) }
                }
                if !mixed.isEmpty, let eye = depth.frame?.eyeZ { eyeZ.append(String(eye)) }
                if depth.customOrder, let stack = layout, !stack.parts.isEmpty {
                    // Ranking every part together is safe: the player applies
                    // the order only amongst siblings in each isolated group.
                    let order = stack.ranked(Array(stack.parts.indices),in:depth)
                    if order != previousOrder {
                        let row = "[" + order.map(String.init).joined(separator:",") + "]"
                        inkBytesRemaining -= row.utf8.count + 1
                        sortRows.append(row)
                        previousOrder = order
                    }
                    let sample = String(sortRows.count - 1)
                    inkBytesRemaining -= sample.utf8.count + 1
                    guard inkBytesRemaining >= 0 else { return "" }
                    sortFrame.append(sample)
                }
                for (band, range) in ranges.enumerated() {
                    let plane = depth[renderables[range.lowerBound].id]
                    sigmas[band].append(plane?.sigma ?? 0)
                    if pupil != nil { pupilSigns[band].append(plane?.pupilSign == -1 ? "-1" : "1") }
                    if let h = plane?.pinhole { optics[band].append(contentsOf: h.html) }
                }
            }
            let z = pose.camera.zoom
            cam.append(contentsOf: [z, W / 2 - z * pose.camera.center.x, H / 2 - z * pose.camera.center.y])
            for b in boneIDs {
                let m = pose.skinMatrix(forBone: b)
                boneFrames.append(contentsOf: [m.a, m.b, m.c, m.d, m.tx, m.ty])
            }
            for i in matteRows.indices {
                let root = matteRows[i].root, layer = matteRows[i].layer
                let alpha = pose.compositeMatteOpacity(layer,within:root,resolvedLayers:mattePlan.layers)
                matteRows[i].values.append(alpha)
            }
            for (i, l) in nodes.enumerated() {
                opac[i].append(groups.isEmpty ? pose.effectiveOpacity(l) : pose.compositeOpacity(l))
                if l.samplesTextureMesh {
                    guard let mesh = try? CurverImageGrid(layer:l, pose:pose) else { return "" }
                    let bytes = warpedImages[i, default: CurverImageSamples()].append(mesh)
                    guard bytes <= inkBytesRemaining else { return "" }
                    inkBytesRemaining -= bytes
                }
                if sampleGeometry[i] {
                    guard let sample = VectorPointPose(layer: pose.layerAt(l.id) ?? l, pose: pose) else { return "" }
                    let ink = l.art?.hasInk == true
                    guard let drawing = try? sample.renderedSlots(layer:l, pose:pose) else { return "" }
                    let composed = drawing.art
                    if let patch = l.jointPatch, patch.liveFill == true {
                        // Keep the cap as a clip, never a painted fallback. The
                        // source gets its own paths so the normal paint runtime
                        // updates gradients, shape order and geometry together.
                        if let source = pose.layerAt(patch.source), JointFill.supports(source) {
                            guard let cap = composed.shapes.first,
                                  let fill = JointFill(layer: l, pose: pose) else { return "" }
                            let paths = pointPaths[i].append(fill.art,withInk:false,withPaint:source.hasPaintKeys,order:fill.order,withDial:source.hasSmartPaint)
                            let window = jointWindows[i, default:JointWindowSamples()].append(cap,fill)
                            guard paths + window <= inkBytesRemaining else { return "" }
                            inkBytesRemaining -= paths + window
                        }
                    } else {
                        if ink, composed.shapes.count != liquidArt[l.id]?.shapes.count { return "" }
                        let bytes = pointPaths[i].append(composed, withInk: ink, withPaint: l.hasPaintKeys, order: drawing.order, withDial:l.hasSmartPaint)
                        if composed.hasPointColors {
                            guard let added = pointPaths[i].appendColors(composed), added <= inkBytesRemaining
                            else { return "" }
                            inkBytesRemaining -= added
                        }
                        if composed.hasPointColors || samplesPaintedSkin(l) || switching.contains(l.id) || ink || l.art?.hasBucketRegions == true || l.hasPointRig ||
                            l.hasCurvers || l.hasPaintKeys || l.hasSmartPaint || l.hasSmartShapes || l.art?.hasArtTracks == true {
                            guard bytes <= inkBytesRemaining else { return "" }
                            inkBytesRemaining -= bytes
                        }
                    }
                }
                if stencilIDs.contains(l.id) { sourceAlpha[l.id, default:[]].append(pose.stencilOpacity[l.id] ?? 1) }
                if !mixed.contains(l.id), let b = pose.depthPlanes?[l.id]?.pinhole {
                    for (j, entry) in l.maskStencils.enumerated() {
                        let mid = entry.source
                        guard let a = pose.depthPlanes?[mid]?.pinhole, let source = pose.layerAt(mid) else { return "" }
                        var local = pose.layerTransform[mid] ?? .identity
                        if source.kind == .image, let bone = source.boundBoneIDs.first {
                            local = local * pose.skinMatrix(forBone:bone) * (source.rigidBindOffset ?? .identity)
                        }
                        let m = a.onto(b).map { $0 * local } ?? AffineTransform.scale(0,0)
                        stencilMatrices[i * MaskStencil.limit + j, default:[]].append(contentsOf:[m.a,m.b,m.c,m.d,m.tx,m.ty])
                    }
                }
                // Folder transforms already live on the child matrices.
                if l.isolatedGroup == true { continue }
                var base = pose.layerTransform[l.id] ?? .identity
                if l.kind == .image, !l.samplesTextureMesh, l.boundBoneIDs.count == 1, let bone = l.boundBoneIDs.first {
                    base = base * pose.skinMatrix(forBone:bone) * (l.rigidBindOffset ?? .identity)
                }
                if l.kind == .particle {
                    // Exactly pi matrices per frame, in the same order as Renderer.encode.
                    for inst in pose.particleTransforms[l.id] ?? [] {
                        let m = base * inst.transform
                        affines[i].append(contentsOf: [m.a, m.b, m.c, m.d, m.tx, m.ty])
                        if l.particle?.twinkle == true || l.particle?.curve != nil { particleAlpha[i].append(inst.opacity) }
                    }
                } else {
                    affines[i].append(contentsOf: [base.a, base.b, base.c, base.d, base.tx, base.ty])
                }
            }
        }

        // ---- SVG
        var defs: [String] = []
        var body: [String] = []
        var layersJSON: [String] = []
        var depthJSON: [String] = []
        var maskByID: [UUID:String] = [:]
        var counter = 0
        let identity: [Double] = [1, 0, 0, 1, 0, 0]
        if let g = project.backgroundGradient {
            defs.append(gradientDef("bg", g, bounds: Rect(minX: 0, minY: 0, maxX: W, maxY: H)))
            body.append("<rect width=\"\(n(W))\" height=\"\(n(H))\" fill=\"url(#bg)\"/>")
        } else if !project.transparentBackground {
            body.append("<rect width=\"\(n(W))\" height=\"\(n(H))\" fill=\"#\(hex(project.backgroundHex))\"/>")
        }

        for (i, l) in nodes.enumerated() {
            if Task.isCancelled { return "" }
            let id = "L\(i)"
            var attrs = ""
            let blending = l.blendMode.flatMap { $0 == .normal ? nil : " style=\"mix-blend-mode:\(cssBlend($0))\"" } ?? ""
            var maskJSON: [String] = []
            var worldMask: String?
            let entries = l.maskStencils
            if !entries.isEmpty {
                guard entries.count <= MaskStencil.limit else { return "" }
                counter += 1
                let name = "m\(counter)"
                var writer = MaskSVG(id:name, width:W, height:H, optical:!optics.isEmpty)
                var stencils: [String] = []
                for (j, entry) in entries.enumerated() {
                    let mid = entry.source
                    let prefix = j == 0 ? name : name + "s" + String(j)
                    if entry.composited == true {
                        guard let alpha = matteIDs[mid], let slot = nodeSlots[mid] else { return "" }
                        writer.append(entry,name:prefix,markup:"<use href=\"#\(alpha)\"/>",whitened:false,
                                      attributes:"",defs:&defs)
                        let grow = entry.expandPixel == true ? ",\"expandPixel\":true" : ""
                        stencils.append("\"stencil\":\"\(prefix)\",\"source\":\(slot)"+grow)
                        continue
                    }
                    guard let slot = sourceSlots[mid] else { return "" }
                    let source = renderables[slot]
                    var content: String
                    if source.kind == .vector, let art = entry.excludeStrokes == true ? fillArt[mid] : (liquidArt[mid] ?? source.art), !art.shapes.isEmpty {
                        content = staticArt(stencilArt(art), fill:nil, defs:&defs, counter:&counter, animatedID:prefix, ordered:source.art?.hasStackKeys == true, dial:source.hasSmartPaint)
                    } else if source.kind == .image, let png = MaskSVG.image(source, in:project, xlink:false) {
                        guard png.utf8.count <= inkBytesRemaining else { return "" }
                        inkBytesRemaining -= png.utf8.count
                        content = png
                    } else if source.kind == .text && !source.hasCurvers {
                        content = textMarkup(source)
                    } else { return "" }
                    if source.hasVisualEffects {
                        // Share the live graph with its source, also for hidden stencils.
                        content = "<g filter=\"url(#L\(slot)FX)\">\(content)</g>"
                    }
                    writer.append(entry, name:prefix, markup:content,
                                  whitened:source.kind == .vector && !source.hasVisualEffects,
                                  attributes:"", defs:&defs)
                    var item = "\"stencil\":\"\(prefix)\",\"source\":\(slot)"
                    if entry.excludeStrokes == true { item += ",\"noPen\":true" }
                    if entry.expandPixel == true { item += ",\"expandPixel\":true" }
                    if let samples = stencilMatrices[i * MaskStencil.limit + j] {
                        item += ",\"sm\":[" + samples.map(matrixNumber).joined(separator:",") + "]"
                    }
                    if let alpha = sourceAlpha[mid], alpha.contains(where: { $0 != 1 }) {
                        item += ",\"mo\":[" + alpha.map(n).joined(separator:",") + "]"
                    }
                    stencils.append(item)
                }
                defs.append(writer.definition)
                worldMask = name
                maskByID[l.id] = name
                if stencils.count == 1 { maskJSON.append(stencils[0]) }
                else { maskJSON.append("\"stencils\":[{" + stencils.joined(separator:"},{") + "}]") }
                if !writer.regions.isEmpty {
                    maskJSON.append("\"mr\":[\"" + writer.regions.joined(separator:"\",\"") + "\"]")
                }
            } else { attrs += blending }
            var json: [String] = ["\"id\":\"\(id)\"", "\"k\":\"\(kindKey(l))\""]
            let e = l.effectSettings
            if l.hasVisualEffects {
                let name = id + "FX"
                defs.append(filterDef(name,smartEffectInitial[l.id] ?? e.sampled(at:0),bounds:l.bounds,dynamic:l.hasDynamicEffects))
                attrs += " filter=\"url(#\(name))\""
                if let rows = smartEffectRows[l.id] {
                    guard rows.count == frames else { return "" }
                    json.append("\"fx\":[" + rows.joined(separator:",") + "]")
                } else if e.animated {
                    guard (try? e.validateKeys()) != nil else { return "" }
                    var rows:[String] = []
                    for f in 0..<frames {
                        if Task.isCancelled { return "" }
                        let row = effectRow(e.sampled(at:min(duration,Double(f)*step)))
                        inkBytesRemaining -= row.utf8.count + 1
                        if inkBytesRemaining < 0 { return "" }
                        rows.append(row)
                    }
                    json.append("\"fx\":[" + rows.joined(separator:",") + "]")
                }
            }
            var inner = ""
            switch l.kind {
            case .vector:
                if l.jointPatch?.liveFill == true {
                    if let windows = jointWindows[i], let fill = windows.first,
                       let path = windows.paths.first, windows.paths.count == frames {
                        defs.append("<clipPath id=\"\(id)Window\"><path id=\"\(id)Cap\" d=\"\(path)\"/></clipPath>")
                        let paint = staticArt(fill.art,fill:nil,defs:&defs,counter:&counter,animatedID:id,ordered:fill.order != nil,dial:!pointPaths[i].pens.isEmpty)
                        inner = "<g clip-path=\"url(#\(id)Window)\"><g id=\"\(id)Paint\">\(paint)</g></g>"
                        json.append(pointPaths[i].json)
                        json.append(windows.json)
                    }
                } else if !pointPaths[i].frames.isEmpty, let base = liquidArt[l.id] ?? l.art {
                    inner = staticArt(pointPaths[i].firstColorArt ?? base, fill: nil, defs: &defs, counter: &counter, animatedID: id, ordered: l.art?.hasStackKeys == true, dial:l.hasSmartPaint)
                    json.append(pointPaths[i].json)
                } else if let base = liquidArt[l.id] {
                    inner = staticArt(base, fill: nil, defs: &defs, counter: &counter, animatedID: id)
                } else {
                    inner = vectorArt(l.art ?? VectorArt(shapes: []), layer: l, project: project, slots: slots, id: id, defs: &defs, counter: &counter, json: &json)
                }
            case .text:
                if let samples = warpedImages[i], let first = samples.first {
                    inner = first.svg(prefix: id, image: "", xlink: false, defs: &defs, textLayer: l)
                    json.append(samples.json)
                } else { inner = textMarkup(l) }
            case .image:
                if let samples = warpedImages[i] {
                    guard let first = samples.first, let aid = l.assetID, let asset = project.assets.first(where: { $0.id == aid }) else { return "" }
                    inner = first.svg(prefix:id, image:asset.pngBase64, xlink:false, defs:&defs)
                    json.append(samples.json)
                } else if let aid = l.assetID, let asset = project.assets.first(where: { $0.id == aid }) {
                    inner = "<image x=\"\(n(l.bounds.minX))\" y=\"\(n(l.bounds.minY))\" width=\"\(n(max(1, l.bounds.width)))\" height=\"\(n(max(1, l.bounds.height)))\" preserveAspectRatio=\"none\" href=\"data:image/png;base64,\(esc(asset.pngBase64))\"/>"
                }
            case .particle:
                if let ps = l.particle {
                    let fixed = ps.scatterPoints?.count ?? 0
                    let count = fixed > 0 ? fixed : max(1, ps.count)
                    if ps.curve != nil || mattePlan.particleLayers.contains(l.id) {
                        // The same authored sprite as Metal. Group opacity
                        // and stencil apply once to all overlapping stamps.
                        guard let art = l.art else { return "" }
                        let content = mattePlan.particleLayers.contains(l.id)
                            ? staticParticleStamp(art) : staticArt(art,fill:nil,defs:&defs,counter:&counter)
                        defs.append("<g id=\"\(id)Sprite\">\(content)</g>")
                        for idx in 0..<count { inner += "<use id=\"\(id)i\(idx)\" href=\"#\(id)Sprite\"/>" }
                    } else {
                        let sprite = PropFactory.particleSprite(kind: ps.kind, colorHex: nil)
                        let base = ps.kind == "rain" ? 70.0 : ps.kind == "snow" ? 60 : ps.kind == "bubbles" ? 90 : ps.kind == "leaves" ? 72 : ps.kind == "petals" ? 56 : 64
                        let k = base / max(1, max(sprite.bounds.width, sprite.bounds.height))
                        let art = VectorArt(shapes: sprite.shapes.map { sh in
                            var c = sh
                            c.commands = VectorArt.transformed(sh.commands, by: AffineTransform.scale(k, k))
                            c.strokeWidth *= k
                            return c
                        })
                        let content = staticArt(art, fill: nil, defs: &defs, counter: &counter)
                        for idx in 0..<count { inner += "<g id=\"\(id)i\(idx)\">\(content)</g>" }
                    }
                    json.append("\"pi\":\(count)")
                }
            case .group:
                let span = groups[i-renderables.count].range
                let start = body.count - renderables.count + span.lowerBound
                let end = body.count - renderables.count + span.upperBound - 1
                let mask = worldMask.map { " mask=\"url(#\($0))\"" } ?? ""
                let mode = cssBlend(l.blendMode ?? .normal)
                let opening = "<g id=\"\(id)\" style=\"isolation:isolate;mix-blend-mode:\(mode)\"\(mask)>"
                if mixed.contains(l.id) {
                    // Sheet effects must not swallow the folder's mask.
                    groupMarkup.append((start,end,opening))
                } else {
                    body[start] = opening + body[start]
                    body[end] += "</g>"
                }
                json += maskJSON
                if opac[i].contains(where: { abs($0 - 1) > 1e-4 }) { json.append("\"o\":[" + opac[i].map(n).joined(separator: ",") + "]") }
                layersJSON.append("{" + json.joined(separator: ",") + "}")
                continue
            default:
                continue
            }
            let markup: String
            if matteMembers.contains(l.id) {
                // Leave the drawable's animation/paint in one DOM subtree.
                // A matte can use it without inheriting the visible eye or
                // the containing scene's opacity/clip.
                let art = id + "MatteArt"
                let visibleBlend = worldMask == nil ? blending : ""
                let artAttributes = attrs.dropFirst(visibleBlend.count)
                markup = "<g id=\"\(id)\"\(visibleBlend)><g id=\"\(art)\"\(artAttributes)>\(inner)</g></g>"
                json.append("\"artEl\":\"\(art)\"")
            } else { markup = "<g id=\"\(id)\"\(attrs)>\(inner)</g>" }
            if let mask = worldMask {
                // Blend against the scene, not an isolated transparent mask child.
                body.append("<g mask=\"url(#\(mask))\"\(blending)>\(markup)</g>")
                json += maskJSON
            } else {
                body.append(markup)
            }

            let all = affines[i]
            if l.kind == .particle {
                if !all.isEmpty {
                    let format = mattePlan.particleLayers.contains(l.id) ? matrixNumber : n
                    json.append("\"pf\":[" + all.map(format).joined(separator: ",") + "]")
                }
                if !particleAlpha[i].isEmpty { json.append("\"po\":[" + particleAlpha[i].map(n).joined(separator: ",") + "]") }
            } else if !all.enumerated().allSatisfy({ $0.element == identity[$0.offset % 6] }) {
                json.append("\"m\":[" + all.map(matrixNumber).joined(separator: ",") + "]")
            }
            if opac[i].contains(where: { abs($0 - 1) > 1e-4 }) { json.append("\"o\":[" + opac[i].map(n).joined(separator: ",") + "]") }
            layersJSON.append("{" + json.joined(separator: ",") + "}")
        }

        var matteAlphaJSON = [String]()
        if !mattePlan.order.isEmpty {
            func matteAttrs(_ layer:Layer,root:UUID) -> String? {
                guard let slot = matteSlots[root]?[layer.id], let alpha = matteRows[slot].values.first else { return nil }
                let mode = cssBlend(layer.id == root ? .normal : layer.blendMode ?? .normal)
                let isolation = layer.isolatedGroup == true ? "isolation:isolate;" : ""
                let mask = maskByID[layer.id].map { " mask=\"url(#\($0))\"" } ?? ""
                return "id=\"\(matteRows[slot].id)\" opacity=\"\(matrixNumber(alpha))\" style=\"\(isolation)mix-blend-mode:\(mode)\""+mask
            }
            for root in mattePlan.order {
                guard let id = matteIDs[root], let scope = spans.first(where:{ $0.layer.id == root }),
                      let members = mattePlan.members[root] else { return "" }
                let nested = spans.indices.filter { members.contains(spans[$0].layer.id) }
                let starts = Dictionary(grouping:nested,by:{ spans[$0].range.lowerBound })
                let ends = Dictionary(grouping:nested,by:{ spans[$0].range.upperBound })
                var drawing = "<g id=\"\(id)\">"
                for i in scope.range {
                    for j in starts[i] ?? [] {
                        guard let attrs = matteAttrs(spans[j].layer,root:root) else { return "" }
                        drawing += "<g \(attrs)>"
                    }
                    guard let attrs = matteAttrs(renderables[i],root:root) else { return "" }
                    drawing += "<g \(attrs)><use href=\"#L\(i)MatteArt\"/></g>"
                    for _ in ends[i+1] ?? [] { drawing += "</g>" }
                }
                drawing += "</g>"
                inkBytesRemaining -= drawing.utf8.count
                guard inkBytesRemaining >= 0 else { return "" }
                defs.append(drawing)
            }
            for row in matteRows {
                guard let first = row.values.first, row.values.count == frames else { return "" }
                if row.values.contains(where:{ $0 != first }) {
                    let values = row.values.map(matrixNumber).joined(separator:",")
                    inkBytesRemaining -= values.utf8.count + row.id.utf8.count + 8
                    guard inkBytesRemaining >= 0 else { return "" }
                    matteAlphaJSON.append("[\"\(row.id)\",[\(values)]]")
                }
            }
        }

        // Only planes that actually go out of focus need a filter. Keep static
        // layer effects inside the plane, rather than replacing their filters.
        let baseIndex = body.count - renderables.count
        // Perspective is a projective transform, not an SVG affine. Keep each
        // band together for the HTML compositor and retain editable SVG content.
        func appendIris(_ id:String, _ index:Int) -> String {
            guard let pupil else { return "" }
            let effects = irisPrimitives(id,pupil,sigma:0,sign:1)
            defs.append("<filter id=\"\(id)Filter\" filterUnits=\"userSpaceOnUse\" primitiveUnits=\"userSpaceOnUse\" color-interpolation-filters=\"sRGB\" x=\"0\" y=\"0\" width=\"\(n(W))\" height=\"\(n(H))\">\(effects)</filter>")
            return ",\"d\":[" + pupilSigns[index].joined(separator:",") + "]"
        }
        var opticsJSON: [String] = []
        for (band, span) in ranges.enumerated() where !optics.isEmpty {
            let id = "pin\(band)"
            let first = baseIndex + span.lowerBound
            body[first] = "<g id=\"\(id)\">" + body[first]
            body[baseIndex + span.upperBound - 1] += "</g>"
            // Denominator terms can be much smaller than a canvas pixel.
            let h = optics[band].map { String($0) }.joined(separator: ",")
            let blur = sigmas[band].map(n).joined(separator: ",")
            let irisMeta = appendIris(id,band)
            opticsJSON.append("{\"id\":\"\(id)\",\"h\":[\(h)],\"s\":[\(blur)]\(irisMeta)}")
        }
        for (band, span) in ranges.enumerated() where optics.isEmpty && sigmas[band].contains(where: { $0 > 0 }) {
            let id = "dof\(band)"
            let irisMeta = appendIris(id,band)
            if pupil == nil {
                defs.append("<filter id=\"\(id)Filter\" filterUnits=\"userSpaceOnUse\" primitiveUnits=\"userSpaceOnUse\" color-interpolation-filters=\"sRGB\" x=\"0\" y=\"0\" width=\"\(n(W))\" height=\"\(n(H))\"><feGaussianBlur id=\"\(id)Blur\" stdDeviation=\"0\"/></filter>")
            }
            let first = baseIndex + span.lowerBound
            body[first] = "<g id=\"\(id)\">" + body[first]
            body[baseIndex + span.upperBound - 1] += "</g>"
            depthJSON.append("{\"id\":\"\(id)\",\"s\":[" + sigmas[band].map(n).joined(separator: ",") + "]" + irisMeta + "}")
        }

        // A whole leaf travels with its mask and DOF wrapper. A group's
        // own node moves as a unit and is never split across outside leaves.
        var sortNodes = [String]()
        if let stack = layout, !sortFrame.isEmpty, optics.isEmpty {
            for (index, part) in stack.parts.enumerated() {
                if let group = part.group {
                    sortNodes.append("L\(nodes.count - 1 - group)")
                } else {
                    let id = "rank\(index)"
                    let slot = baseIndex + part.range.lowerBound
                    body[slot] = "<g id=\"\(id)\">" + body[slot] + "</g>"
                    sortNodes.append(id)
                }
            }
        }

        for entry in groupMarkup {
            body[entry.start] = entry.text + body[entry.start]
            body[entry.end] += "</g>"
        }

        let camStatic = stride(from: 3, to: cam.count, by: 3).allSatisfy { cam[$0] == cam[0] && cam[$0 + 1] == cam[1] && cam[$0 + 2] == cam[2] }
        let camIdentity = abs(cam[0] - 1) < 1e-9 && abs(cam[1]) < 1e-9 && abs(cam[2]) < 1e-9
        let rate = clock.denominator == 1 ? String(fps) : String(clock.rate)
        let exactDuration = clock.denominator == 1 && !options.everySourceFrame ? n(duration) : String(duration)
        var data = "{\"fps\":\(rate),\"n\":\(frames),\"d\":\(exactDuration),\"loop\":\(loops ? "true" : "false"),\"w\":\(n(W)),\"h\":\(n(H))"
        if let pupil, !depthJSON.isEmpty || !opticsJSON.isEmpty {
            let coords = pupil.taps.flatMap { [matrixNumber($0.x),matrixNumber($0.y)] }.joined(separator:",")
            data += ",\"iris\":{\"soft\":\(matrixNumber(pupil.prefilter)),\"support\":\(matrixNumber(pupil.support)),\"taps\":[\(coords)]}"
        }
        if !sortFrame.isEmpty {
            guard sortFrame.count == frames else { return "" }
            data += ",\"sortFrame\":[" + sortFrame.joined(separator:",") + "],\"sortRows\":[" + sortRows.joined(separator:",") + "]"
            if !sortNodes.isEmpty {
                data += ",\"sortNodes\":[\"" + sortNodes.joined(separator:"\",\"") + "\"]"
            }
        }
        if let stack = layout, !eyeZ.isEmpty {
            let z = project.planeDistances()
            let entries = stack.parts.map { item -> String in
                // Numeric indices only. No project names enter the DOM API.
                let group = item.group.map { nodes.count - 1 - $0 } ?? -1
                let parent = item.parent.map { nodes.count - 1 - $0 } ?? -1
                let anchor = z[item.id] ?? MultiplaneCamera.reference
                return "[\(group),\(parent),\(anchor),\(item.range.lowerBound),\(item.range.upperBound)]"
            }
            data += ",\"contexts\":[" + entries.joined(separator:",") + "],\"eyeZ\":[" + eyeZ.joined(separator:",") + "]"
        }
        if clock.denominator != 1 {
            data += ",\"fpsNumerator\":\(clock.numerator),\"fpsDenominator\":\(clock.denominator)"
        }
        if capped { data += ",\"spread\":true" }
        if !(camStatic && camIdentity) { data += ",\"cam\":[" + cam.map(matrixNumber).joined(separator: ",") + "]" }
        if !boneIDs.isEmpty { data += ",\"bones\":{\"n\":\(boneIDs.count),\"f\":[" + boneFrames.map(matrixNumber).joined(separator: ",") + "]}" }
        if !depthJSON.isEmpty { data += ",\"planes\":[" + depthJSON.joined(separator: ",") + "]" }
        if !opticsJSON.isEmpty { data += ",\"pinhole\":[" + opticsJSON.joined(separator: ",") + "]" }
        if !matteAlphaJSON.isEmpty { data += ",\"compositeAlpha\":[" + matteAlphaJSON.joined(separator:",") + "]" }
        data += ",\"layers\":[" + layersJSON.joined(separator: ",") + "]}"

        let needsMaskExpansion = nodes.contains { $0.maskStencils.contains { $0.expandPixel == true } }
        var player = needsMaskExpansion ? expandingMaskRuntime : runtime
        if !mattePlan.order.isEmpty {
            // Leave legacy HTML byte-identical. The portable composite player
            // updates the shared artwork, plus the separate scope alpha rows.
            player = player.replacingOccurrences(of:"L.el.setAttribute('transform', mat(L.m, f * 6))",
                with:"(L.artEl ? byId(L.artEl) : L.el).setAttribute('transform', mat(L.m, f * 6))")
            let clamp = "f = Math.max(0, Math.min(nf - 1, f));"
            player = player.replacingOccurrences(of:clamp,with:clamp +
                " if (data.compositeAlpha) data.compositeAlpha.forEach(function(row) { byId(row[0]).setAttribute('opacity', row[1][f]); });")
        }
        var audioTag = ""
        if let audio, !audio.isEmpty {
            audioTag = "<audio id=\"voice\" preload=\"auto\" src=\"data:\(esc(audioMime));base64,\(audio.base64EncodedString())\"></audio>"
        }
        return """
        <!doctype html>
        <html lang="zh">
        <head>
        <meta charset="utf-8">
        <meta name="viewport" content="width=device-width, initial-scale=1, viewport-fit=cover">
        <title>\(esc(project.name))</title>
        <!-- Made with Animuse. Picture: SVG. Motion: the project's bones and tracks, sampled below and skinned by the script.
             Paths, keyframe data and text can be edited here with any text editor; the file plays in any browser. -->
        <style>
        html,body{margin:0;height:100%;background:#0e0e10;overflow:hidden}
        #wrap{position:fixed;inset:0;display:flex;align-items:center;justify-content:center}
        #stage{width:100%;height:100%;display:block}
        #sound-status{position:fixed;left:50%;bottom:max(20px,env(safe-area-inset-bottom));transform:translateX(-50%);padding:8px 14px;border-radius:18px;background:#16161bcc;color:white;font:14px system-ui,sans-serif;white-space:nowrap}
        #play{border:none;width:100%;height:100%;position:fixed;inset:0;display:flex;align-items:center;justify-content:center;background:rgba(0,0,0,.35);color:#fff;font:600 22px -apple-system,system-ui,sans-serif;cursor:pointer;-webkit-tap-highlight-color:transparent}
        #play span{padding:14px 26px;border-radius:999px;background:rgba(255,255,255,.14);backdrop-filter:blur(8px)}
        </style>
        </head>
        <body>
        <div id="wrap">
        <svg id="stage" xmlns="http://www.w3.org/2000/svg" viewBox="0 0 \(n(W)) \(n(H))" preserveAspectRatio="xMidYMid meet">
        <defs>\(defs.joined())</defs>
        <g id="cam">
        \(body.joined())
        </g>
        </svg>
        </div>
        <button id="play" type="button"><span id="play-label">▶ 播放</span></button>
        <div id="sound-status" role="status" hidden>声音无法播放，已切换为静音播放</div>
        \(audioTag)
        <script type="application/json" id="animuse-data">\(jsonSafe(data))</script>
        <script>
        \(player)
        </script>
        </body>
        </html>
        """
    }

    static func identityMatrix(_ frames: Int) -> [Double] {
        var out: [Double] = []
        out.reserveCapacity(frames * 6)
        for _ in 0..<frames { out.append(contentsOf: [1, 0, 0, 1, 0, 0]) }
        return out
    }

    static func kindKey(_ l: Layer) -> String {
        switch l.kind {
        case .particle: return "p"
        case .text: return "t"
        case .image: return "i"
        default: return "v"
        }
    }

    // MARK: Numbers and colours

    static func n(_ v: Double) -> String {
        decimal(v, scale: 1_000)
    }

    /// Matrix coefficients multiply full-canvas coordinates; millesimal rounding
    /// can move a planted sole by whole pixels even with a perfectly locked rig.
    private static func matrixNumber(_ v: Double) -> String {
        decimal(v, scale: 1_000_000)
    }

    private static func decimal(_ v: Double, scale: Double) -> String {
        guard v.isFinite else { return "0" }
        let r = (v * scale).rounded() / scale
        if !r.isFinite { return String(v) }
        if let integer = Int(exactly: r) { return String(integer) }
        return String(r)
    }

    static func hex(_ s: String) -> String {
        var t = s.hasPrefix("#") ? String(s.dropFirst()) : s
        if t.count > 6 { t = String(t.prefix(6)) }
        guard (t.count == 3 || t.count == 6), t.allSatisfy({ $0.isHexDigit }) else { return "FFFFFF" }
        return t.uppercased()
    }

    static func paint(_ s: String, _ attr: String) -> String {
        let a = HexColor.parse(s).a
        let opacity = attr == "stop-color" ? "stop-opacity" : attr + "-opacity"
        return a < 0.999 ? "\(attr)=\"#\(hex(s))\" \(opacity)=\"\(n(a))\"" : "\(attr)=\"#\(hex(s))\""
    }

    static func esc(_ s: String) -> String {
        s.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;").replacingOccurrences(of: "\"", with: "&quot;")
    }

    static func cssBlend(_ mode: BlendMode) -> String {
        mode == .add ? "plus-lighter" : mode.rawValue
    }

    static func jsonSafe(_ s: String) -> String { s.replacingOccurrences(of: "</", with: "<\\/") }

    // MARK: Geometry

    /// Breaks a path into polylines; curves are sampled by control-polygon length (about one point per 8 units).
    static func flatten(_ cmds: [PathCommand]) -> [[Vec2]] {
        var out: [[Vec2]] = []
        var cur: [Vec2] = []
        var p = Vec2.zero, start = Vec2.zero
        func push(_ q: Vec2) { if cur.isEmpty || cur[cur.count - 1].distance(to: q) > 1e-4 { cur.append(q) }; p = q }
        for c in cmds {
            switch c {
            case .move(let q):
                if cur.count > 1 { out.append(cur) }
                cur = []
                start = q
                push(q)
            case .line(let q):
                push(q)
            case .quad(let c1, let to):
                let from = p
                let steps = Int(max(2, min(32, ceil((from.distance(to: c1) + c1.distance(to: to)) / 8))))
                for k in 1...steps {
                    let t = Double(k) / Double(steps), u = 1 - t
                    push(Vec2(u * u * from.x + 2 * u * t * c1.x + t * t * to.x, u * u * from.y + 2 * u * t * c1.y + t * t * to.y))
                }
            case .cubic(let c1, let c2, let to):
                let from = p
                let steps = Int(max(2, min(40, ceil((from.distance(to: c1) + c1.distance(to: c2) + c2.distance(to: to)) / 8))))
                for k in 1...steps {
                    let t = Double(k) / Double(steps), u = 1 - t
                    push(Vec2(u * u * u * from.x + 3 * u * u * t * c1.x + 3 * u * t * t * c2.x + t * t * t * to.x,
                               u * u * u * from.y + 3 * u * u * t * c1.y + 3 * u * t * t * c2.y + t * t * t * to.y))
                }
            case .close:
                if cur.count > 1 {
                    if cur[cur.count - 1].distance(to: start) > 1e-4 { cur.append(start) }
                    out.append(cur)
                }
                cur = []
                p = start
            }
        }
        if cur.count > 1 { out.append(cur) }
        return out
    }

    static func dString(_ line: [Vec2]) -> String {
        "M" + line.map { "\(n($0.x)) \(n($0.y))" }.joined(separator: "L")
    }

    /// Animated curves remain M/L/Q/C/Z vectors in the player, not sampled
    /// bitmaps. Only numeric coordinates and command letters enter the JSON.
    static func pointPath(_ commands: [PathCommand]) -> String {
        pointPath(commands,format:n)
    }

    private static func pointPath(_ commands:[PathCommand],format:(Double) -> String) -> String {
        func xy(_ v: Vec2) -> String { format(v.x) + " " + format(v.y) }
        return commands.map { command in
            switch command {
            case .move(let p): return "M" + xy(p)
            case .line(let p): return "L" + xy(p)
            case .quad(let c, let p): return "Q" + xy(c) + " " + xy(p)
            case .cubic(let a, let b, let p): return "C" + xy(a) + " " + xy(b) + " " + xy(p)
            case .close: return "Z"
            }
        }.joined()
    }

    private struct CurverImageSamples {
        var first: CurverImageGrid?
        var frames: [String] = []
        var indices: [Int] = []
        mutating func append(_ grid: CurverImageGrid) -> Int {
            if first == nil { first = grid }
            let row = "[" + grid.transforms().flatMap(\.array).map(matrixNumber).joined(separator:",") + "]"
            let changed = row != frames.last
            if changed { frames.append(row) }
            indices.append(frames.count-1)
            return changed ? row.utf8.count : 0
        }
        var json: String {
            "\"cv\":[" + frames.joined(separator:",") + "],\"cvf\":[" + indices.map(String.init).joined(separator:",") + "]"
        }
    }

    private struct JointWindowSamples {
        var first: JointFill?
        var paths = [String]()
        var transforms = [String]()
        mutating func append(_ cap: VectorShape, _ fill: JointFill) -> Int {
            if first == nil { first = fill }
            let path = pointPath(cap.commands)
            let matrix = fill.sourceToPatch.array.map(matrixNumber).joined(separator:",")
            paths.append(path)
            transforms.append(matrix)
            return path.utf8.count + matrix.utf8.count + 5
        }
        var json: String {
            "\"cap\":[\"" + paths.joined(separator:"\",\"") + "\"],\"paintSpace\":[" + transforms.joined(separator:",") + "]"
        }
    }

    private struct PointPathSamples {
        var frames: [String] = []
        var indices: [Int] = []
        // Numeric/string colour rows, never dynamic markup. The colours may
        // change even on a held path, so deduplicate path + colour together.
        var colors: [String] = []
        // Deduplicate gradient and path timelines independently: a long
        // colour fade over a held, complex silhouette stores the path once.
        var gradients: [String] = []
        var paintIndex: [Int] = []
        mutating func appendPaint(_ art: VectorArt, all: Bool) -> Int {
            let rows = art.shapes.enumerated().compactMap { index, shape -> String? in
                guard all || shape.paintStyle?.keys.isEmpty == false, let original = shape.gradient else { return nil }
                let g = all ? SmartPaint.ramp(original,on:shape) : original
                guard let stops = g.stops, let a = g.start, let b = g.end else { return nil }
                let geometry = [a.x,a.y,b.x,b.y,g.radius ?? 0].map(matrixNumber).joined(separator:",")
                let values = stops.map { stop -> String in
                    let opacity = matrixNumber(HexColor.parse(stop.hex).a)
                    return "[\(matrixNumber(stop.offset)),\"#\(hex(stop.hex))\",\(opacity)]"
                }.joined(separator:",")
                return "[\(index),\(g.isRadial ? 1 : 0),\(geometry),[\(values)]]"
            }
            let row = "[" + rows.joined(separator:",") + "]"
            let changed = row != gradients.last
            if changed { gradients.append(row) }
            paintIndex.append(gradients.count-1)
            return changed ? row.utf8.count : 0
        }
        var stackOrders: [String] = []
        var stackFrames: [Int] = []
        var pens: [String] = []
        var penIndex: [Int] = []
        // Shape IDs are ordinary fixed path slots. The player only updates
        // a trusted, locally generated PNG plus its bounds; never injects
        // markup or fetches referenced assets.
        var colorTextures:[String] = []
        var colorFrames:[Int] = []
        var previousColorSlots:[VectorShape] = []
        var firstColorArt:VectorArt?
        mutating func appendColors(_ art:VectorArt) -> Int? {
            let rows = art.shapes.filter { $0.pointColors != nil }
            if rows == previousColorSlots {
                colorFrames.append(colorTextures.count-1)
                return 8
            }
            var entries = [String]()
            for (i,shape) in art.shapes.enumerated() where shape.pointColors != nil {
                guard let surface = PointColorSurface(shape) else { return nil }
                let b = surface.box
                let placement = ([b.minX,b.minY,b.width,b.height] + surface.toLayer.array).map(matrixNumber).joined(separator:",")
                entries.append("[\(i),\(placement),\"\(surface.png.base64EncodedString())\"]")
            }
            let value = "[" + entries.joined(separator:",") + "]"
            previousColorSlots = rows
            if firstColorArt == nil { firstColorArt = art }
            colorTextures.append(value)
            colorFrames.append(colorTextures.count-1)
            return value.utf8.count+8
        }
        mutating func append(_ art: VectorArt, withInk: Bool, withPaint: Bool, order: [Int]?, withDial: Bool = false) -> Int {
            var extra = withPaint || withDial ? appendPaint(art,all:withDial) : 0
            if withDial {
                // A width-only crescendo need not duplicate paths or colours.
                let entries = art.shapes.enumerated().compactMap { i, shape -> String? in
                    guard let pen = shape.strokeHex, shape.strokeWidth > 0 else { return nil }
                    return "[\(i),\"#\(hex(pen))\",\(matrixNumber(HexColor.parse(pen).a)),\(matrixNumber(shape.strokeWidth))]"
                }
                let row = "[" + entries.joined(separator:",") + "]"
                if pens.last != row { pens.append(row); extra += row.utf8.count }
                penIndex.append(pens.count-1)
                extra += 12
            }
            if let order {
                let row = "[" + order.map(String.init).joined(separator: ",") + "]"
                if stackOrders.last != row {
                    stackOrders.append(row)
                    extra += row.utf8.count
                }
                stackFrames.append(stackOrders.count-1)
            }
            let value = "[" + art.shapes.map { "\"" + HTMExport.pointPath($0.commands) + "\"" }.joined(separator: ",") + "]"
            let color: String? = withInk || withDial ? "[" + art.shapes.map { shape -> String in
                guard shape.gradient == nil else { return "null" }
                let alpha = HTMExport.n(HexColor.parse(shape.fillHex).a)
                return "[\"#" + HTMExport.hex(shape.fillHex) + "\"," + alpha + "]"
            }.joined(separator: ",") + "]" : nil
            let changed = frames.last != value || colors.last != color
            if changed {
                frames.append(value)
                if let color { colors.append(color) }
            }
            indices.append(frames.count - 1)
            return extra + (changed ? value.utf8.count + (color?.utf8.count ?? 0) : 0)
        }
        var json: String {
            let paths = "\"pt\":[" + frames.joined(separator: ",") + "],\"ptf\":[" + indices.map(String.init).joined(separator: ",") + "]"
            let painted = colors.isEmpty ? paths : paths + ",\"ink\":[" + colors.joined(separator: ",") + "]"
            let styled = pens.isEmpty ? painted : painted + ",\"pen\":[" + pens.joined(separator:",") + "],\"penf\":[" + penIndex.map(String.init).joined(separator:",") + "]"
            let ordered = stackOrders.isEmpty ? styled : styled + ",\"ord\":[" + stackOrders.joined(separator: ",") + "],\"ordf\":[" + stackFrames.map(String.init).joined(separator: ",") + "]"
            let colored = colorTextures.isEmpty ? ordered :
                ordered + ",\"pc\":[" + colorTextures.joined(separator:",") + "],\"pcf\":[" + colorFrames.map(String.init).joined(separator:",") + "]"
            guard !gradients.isEmpty else { return colored }
            return colored + ",\"gr\":[" + gradients.joined(separator:",") + "],\"grf\":[" + paintIndex.map(String.init).joined(separator:",") + "]"
        }
    }

    static func stencilArt(_ art: VectorArt) -> VectorArt {
        func white(_ value: String) -> String {
            HexColor.format(r: 1, g: 1, b: 1, a: HexColor.parse(value).a)
        }
        return VectorArt(shapes: art.shapes.map { original in
            var shape = original
            // Pigments alter RGB only, so the ordinary white native
            // silhouette is the exact same alpha mask, stroke included.
            shape.pointColors = nil
            shape.fillHex = white(original.fillHex)
            shape.strokeHex = original.strokeHex.map(white)
            if var g = original.gradient {
                g.fromHex = white(g.fromHex); g.toHex = white(g.toHex)
                g.stops = g.stops?.map { GradientStop(offset: $0.offset, hex: white($0.hex)) }
                shape.gradient = g
            }
            return shape
        }, bounds: art.bounds)
    }

    /// Scoped emitters use the same authored winding and exact curve paths
    /// as the native texture. Core Graphics paints fill, then stroke, with
    /// the shape alpha on each separate operation; grouping both under an
    /// opacity would lose the extra coverage where they overlap.
    static func staticParticleStamp(_ art:VectorArt) -> String {
        var result = ""
        for shape in art.shapes where !shape.commands.isEmpty && shape.opacity > 0 {
            let d = pointPath(shape.commands,format:matrixNumber)
            func color(_ value:HexColor.RGBA) -> String { HexColor.rgb(value.r,value.g,value.b) }
            let fill = HexColor.parse(shape.fillHex)
            if fill.a > 0.001 {
                let alpha = matrixNumber(fill.a*shape.opacity)
                result += "<path d=\"\(d)\" fill=\"\(color(fill))\" fill-opacity=\"\(alpha)\" fill-rule=\"nonzero\"/>"
            }
            if let value = shape.strokeHex, shape.strokeWidth > 0 {
                let stroke = HexColor.parse(value)
                if stroke.a > 0 {
                    let alpha = matrixNumber(stroke.a*shape.opacity)
                    let width = matrixNumber(shape.strokeWidth)
                    result += "<path d=\"\(d)\" fill=\"none\" stroke=\"\(color(stroke))\" stroke-opacity=\"\(alpha)\" stroke-width=\"\(width)\" stroke-linejoin=\"round\" stroke-linecap=\"round\"/>"
                }
            }
        }
        return result
    }

    /// Static art (masks, particle sprites) and individually addressable keyed paths.
    static func staticArt(_ art: VectorArt, fill: String?, defs: inout [String], counter: inout Int, animatedID: String? = nil, ordered: Bool = false, dial: Bool = false) -> String {
        var out = ""
        for (i, sh) in art.shapes.enumerated() {
            if fill == nil, sh.pointColors != nil {
                guard let surface = PointColorSurface(sh) else { continue }
                counter += 1
                let prefix = animatedID ?? "vertexFill\(counter)"
                let d = pointPath(sh.commands,format:matrixNumber), clip = prefix+"cp"+String(i)
                defs.append("<clipPath id=\"\(clip)\"><path id=\"\(prefix)cq\(i)\" d=\"\(d)\"/></clipPath>")
                let photo = surface.png.base64EncodedString(), box = surface.box
                let alpha = matrixNumber(HexColor.parse(sh.fillHex).a)
                let transform = surface.toLayer.array.map(matrixNumber).joined(separator:" ")
                let attrs = "x=\"\(matrixNumber(box.minX))\" y=\"\(matrixNumber(box.minY))\" width=\"\(matrixNumber(box.width))\" height=\"\(matrixNumber(box.height))\" transform=\"matrix(\(transform))\""
                // SVG path opacity applies once to the composite of fill
                // and stroke. A shared wrapper preserves that silhouette
                // (especially the translucent overlap used in alpha masks).
                out += "<g opacity=\"\(matrixNumber(sh.opacity))\"><g clip-path=\"url(#\(clip))\"><image id=\"\(prefix)pc\(i)\" \(attrs) opacity=\"\(alpha)\" preserveAspectRatio=\"none\" href=\"data:image/png;base64,\(photo)\"/></g>"
                let pen = sh.strokeWidth > 0 ? sh.strokeHex.map { " " + paint($0,"stroke") + " stroke-width=\"" + n(sh.strokeWidth) + "\" stroke-linecap=\"round\" stroke-linejoin=\"round\"" } : nil
                out += "<path id=\"\(prefix)q\(i)\" d=\"\(d)\" fill=\"none\"\(pen ?? "")/></g>"
                continue
            }
            let lines = animatedID == nil ? flatten(sh.commands) : []
            guard animatedID != nil || !lines.isEmpty else { continue }
            var a = ""
            if let fill {
                a += " fill=\"\(fill)\" stroke=\"none\""
            } else {
                if let g = sh.gradient {
                    counter += 1
                    let live = animatedID != nil && (dial || sh.paintStyle?.keys.isEmpty == false)
                    let gid = live ? (animatedID ?? "") + "g" + String(i) : "g\(counter)"
                    defs.append(gradientDef(gid, g, bounds: VectorArt.computeBounds([sh]), animated: live))
                    a += " fill=\"url(#\(gid))\""
                } else {
                    a += " " + paint(sh.fillHex, "fill")
                }
                if let s = sh.strokeHex, sh.strokeWidth > 0 {
                    a += " " + paint(s, "stroke") + " stroke-width=\"\(n(sh.strokeWidth))\" stroke-linejoin=\"round\" stroke-linecap=\"round\""
                }
                if sh.opacity < 0.999 { a += " opacity=\"\(n(sh.opacity))\"" }
            }
            if let prefix = animatedID {
                let path = "<path id=\"\(prefix)q\(i)\" d=\"\(pointPath(sh.commands))\"\(a)/>"
                if ordered {
                    // Stable source path IDs own style, ink and masks. Slots
                    // reference them in the authored order for this frame.
                    defs.append(path)
                    out += "<use id=\"\(prefix)u\(i)\" href=\"#\(prefix)q\(i)\"/>"
                } else { out += path }
            } else {
                out += "<path d=\"\(lines.map(dString).joined(separator: " "))\"\(a)/>"
            }
        }
        return out
    }

    static func staticArt(_ art: VectorArt, fill: String?) -> String {
        var defs: [String] = []
        var counter = 0
        return staticArt(art, fill: fill, defs: &defs, counter: &counter)
    }

    /// Plain painted vectors must follow the editor's authored grid. The
    /// lightweight JS skin below flattens before binding and uses distance
    /// weights; it cannot represent the triangle-interpolated coefficients
    /// (or more than four combined influences) of an edited grid.
    private static func samplesPaintedSkin(_ layer:Layer) -> Bool {
        layer.kind == .vector && layer.weightOverrides?.isEmpty == false && !layer.boundBoneIDs.isEmpty
    }

    /// Vector layer: static paths, or addressable paths plus points / weights when the layer is bound to bones.
    static func vectorArt(_ art: VectorArt, layer: Layer, project: Project, slots: [UUID: Int], id: String,
                          defs: inout [String], counter: inout Int, json: inout [String]) -> String {
        let skinned = !layer.boundBoneIDs.isEmpty
        if !skinned { return staticArt(art, fill: nil, defs: &defs, counter: &counter) }
        let rest = Pose(project: project, time: 0).boneRest
        let lengths = Dictionary(uniqueKeysWithValues: project.bones.map { ($0.id, $0.length) })
        var out = ""
        var points: [Double] = [], indices: [Int] = [], weights: [Double] = [], subpaths: [Int] = [], closed: [Bool] = []
        for sh in art.shapes {
            for line in flatten(sh.commands) {
                var a = ""
                if let g = sh.gradient {
                    counter += 1
                    let gid = "g\(counter)"
                    defs.append(gradientDef(gid, g, bounds: VectorArt.computeBounds([sh])))
                    a += " fill=\"url(#\(gid))\""
                } else {
                    a += " " + paint(sh.fillHex, "fill")
                }
                if let s = sh.strokeHex, sh.strokeWidth > 0 {
                    a += " " + paint(s, "stroke") + " stroke-width=\"\(n(sh.strokeWidth))\" stroke-linejoin=\"round\" stroke-linecap=\"round\""
                }
                if sh.opacity < 0.999 { a += " opacity=\"\(n(sh.opacity))\"" }
                subpaths.append(line.count)
                closed.append(line.count > 2 && line[0].distance(to: line[line.count - 1]) < 1e-4)
                for p in line {
                    let w = MeshBuilder.weights(for: p, bones: layer.boundBoneIDs, mode: layer.bindingMode, rest: rest, lengths: lengths)
                    points.append(contentsOf: [p.x, p.y])
                    for k in 0..<4 {
                        indices.append(k < w.idx.count ? max(0, min(layer.boundBoneIDs.count - 1, w.idx[k])) : 0)
                        weights.append(k < w.w.count ? w.w[k] : 0)
                    }
                }
                out += "<path id=\"\(id)s\(subpaths.count - 1)\" d=\"\(dString(line))\"\(a)/>"
            }
        }
        guard !points.isEmpty else { return out }
        json.append("\"b\":[" + layer.boundBoneIDs.map { String(slots[$0] ?? 0) }.joined(separator: ",") + "]")
        json.append("\"p\":[" + points.map(n).joined(separator: ",") + "]")
        json.append("\"i\":[" + indices.map(String.init).joined(separator: ",") + "]")
        json.append("\"w\":[" + weights.map(matrixNumber).joined(separator: ",") + "]")
        json.append("\"sp\":[" + subpaths.map(String.init).joined(separator: ",") + "]")
        json.append("\"cl\":[" + closed.map { $0 ? "1" : "0" }.joined(separator: ",") + "]")
        return out
    }

    static func textMarkup(_ l: Layer) -> String {
        guard let t = l.text else { return "" }
        let anchor = t.alignment == "center" ? "middle" : t.alignment == "trailing" ? "end" : "start"
        let x = t.alignment == "center" ? l.bounds.center.x : t.alignment == "trailing" ? l.bounds.maxX : l.bounds.minX
        let y = l.bounds.minY + t.fontSize * 0.9
        var a = " " + paint(t.colorHex, "fill")
        if let s = t.strokeHex, t.strokeWidth > 0 {
            a += " " + paint(s, "stroke") + " stroke-width=\"\(n(t.strokeWidth * t.fontSize))\" paint-order=\"stroke\" stroke-linejoin=\"round\""
        }
        let fallback = "-apple-system,system-ui,'PingFang SC','Noto Sans CJK SC',sans-serif"
        let family = Self.cssFontFamily(t.fontFamily) ?? fallback
        let style = t.italic ? " font-style=\"italic\"" : ""
        return "<text x=\"\(n(x))\" y=\"\(n(y))\" font-family=\"\(family)\" font-size=\"\(n(t.fontSize))\" font-weight=\"\(t.bold ? 700 : 400)\"\(style) text-anchor=\"\(anchor)\" letter-spacing=\"\(n(t.tracking * t.fontSize))\"\(a)>\(esc(t.text.replacingOccurrences(of: "\n", with: " ")))</text>"
    }

    /// Only letters, digits, spaces, hyphens, commas and single quotes may reach a
    /// CSS font-family value, so a project name cannot inject markup. nil = system.
    static func cssFontFamily(_ raw: String) -> String? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed.utf8.count <= 120 else { return nil }
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: " -,'"))
        let clean = String(String.UnicodeScalarView(trimmed.unicodeScalars.filter { allowed.contains($0) }))
            .trimmingCharacters(in: CharacterSet(charactersIn: " ,"))
        return clean.isEmpty ? nil : clean
    }

    static func gradientDef(_ id: String, _ g: Gradient, bounds: Rect, animated: Bool = false) -> String {
        var x1 = 0.0, y1 = 0.0, x2 = 1.0, y2 = 0.0, cx = 0.5, cy = 0.5, r = 0.5
        var stops: [GradientStop]
        var radial = false
        if let s = g.stops, s.count >= 2 {
            stops = s
            radial = g.isRadial
            x1 = g.start?.x ?? 0; y1 = g.start?.y ?? 0
            x2 = g.end?.x ?? 1; y2 = g.end?.y ?? 0
            cx = g.start?.x ?? 0.5; cy = g.start?.y ?? 0.5
            r = g.radius ?? 0.5
        } else {
            stops = [GradientStop(offset: 0, hex: g.fromHex), GradientStop(offset: 1, hex: g.toHex)]
            // Same axis as the rasteriser: through the centre, half a diagonal each way.
            let w = max(1e-6, bounds.width), h = max(1e-6, bounds.height)
            let L = hypot(w, h) / 2, a = g.angleDeg * Angle.deg2rad
            x1 = 0.5 - cos(a) * L / w; y1 = 0.5 - sin(a) * L / h
            x2 = 0.5 + cos(a) * L / w; y2 = 0.5 + sin(a) * L / h
        }
        let stopMarkup = stops.enumerated().map { index, stop -> String in
            let key = animated ? " id=\"\(id)s\(index)\"" : ""
            return "<stop offset=\"\(matrixNumber(max(0, min(1, stop.offset))))\" \(paint(stop.hex, "stop-color"))\(key)/>"
        }.joined()
        if radial {
            let f = g.radialFocus
            return "<radialGradient id=\"\(id)\" cx=\"\(matrixNumber(cx))\" cy=\"\(matrixNumber(cy))\" fx=\"\(matrixNumber(f.x))\" fy=\"\(matrixNumber(f.y))\" r=\"\(matrixNumber(max(0.001, r)))\">\(stopMarkup)</radialGradient>"
        }
        return "<linearGradient id=\"\(id)\" x1=\"\(matrixNumber(x1))\" y1=\"\(matrixNumber(y1))\" x2=\"\(matrixNumber(x2))\" y2=\"\(matrixNumber(y2))\">\(stopMarkup)</linearGradient>"
    }

    /// Independent silhouettes, back to front: shadow, glow, outline, source.
    /// Never feed a shadow into the glow or discard it with a later merge.
    /// The final blur is applied once to the entire result. Animated layers
    /// retain this graph across seeks and change only numeric/color attributes.
    static func filterDef(_ id:String, _ e:LayerEffects, bounds:Rect? = nil, dynamic:Bool = false) -> String {
        var primitives = "", merged = ""
        func tint(_ name:String,_ color:String,_ active:Bool) {
            let opacity = active ? HexColor.parse(color).a : 0
            primitives += "<feFlood id=\"\(id)\(name)Ink\" flood-color=\"#\(hex(color))\" flood-opacity=\"\(n(opacity))\" result=\"ink\"/>"
            primitives += "<feComposite in=\"ink\" in2=\"matte\" operator=\"in\" result=\"\(name)\"/>"
            merged += "<feMergeNode in=\"\(name)\"/>"
        }
        if e.shadow || dynamic {
            primitives += "<feGaussianBlur id=\"\(id)Shade\" in=\"SourceAlpha\" stdDeviation=\"\(n(e.shadowBlur/2))\" result=\"soft\"/>"
            primitives += "<feOffset id=\"\(id)Offset\" in=\"soft\" dx=\"\(n(e.shadowOffset.x))\" dy=\"\(n(e.shadowOffset.y))\" result=\"matte\"/>"
            tint("shadow",e.shadowColorHex,e.shadow)
        }
        if e.glow || dynamic {
            primitives += "<feGaussianBlur id=\"\(id)Glow\" in=\"SourceAlpha\" stdDeviation=\"\(n(e.glowRadius/2))\" result=\"matte\"/>"
            tint("glow",e.glowColorHex,e.glow)
        }
        if e.outline || dynamic {
            // Some standalone readers cap a dilation pass at ten device pixels.
            // Rectangular max kernels compose additively; do not truncate thick outlines.
            if dynamic {
                primitives += "<feMorphology id=\"\(id)Edge\" in=\"SourceAlpha\" operator=\"dilate\" radius=\"\(n(e.outlineWidth))\" result=\"matte\"/>"
            } else {
                var remaining = min(512,max(0,e.outlineWidth)), input = "SourceAlpha"
                repeat {
                    let part = min(8,remaining)
                    primitives += "<feMorphology in=\"\(input)\" operator=\"dilate\" radius=\"\(n(part))\" result=\"matte\"/>"
                    input = "matte"; remaining -= part
                } while remaining > 0
            }
            tint("outline",e.outlineColorHex,e.outline)
        }
        primitives += "<feMerge>\(merged)<feMergeNode in=\"SourceGraphic\"/></feMerge>"
        if e.blur > 0 || dynamic {
            primitives += "<feGaussianBlur id=\"\(id)Soft\" stdDeviation=\"\(n(e.blur/2))\"/>"
        }
        let px = max(50,min(4096,100 * e.padding / max(1,bounds?.width ?? 48)))
        let py = max(50,min(4096,100 * e.padding / max(1,bounds?.height ?? 48)))
        return "<filter id=\"\(id)\" x=\"-\(n(px))%\" y=\"-\(n(py))%\" width=\"\(n(100+2*px))%\" height=\"\(n(100+2*py))%\" color-interpolation-filters=\"sRGB\">\(primitives)</filter>"
    }

    private static func effectRow(_ e:LayerEffects) -> String {
        func ink(_ enabled:Bool,_ color:String) -> String {
            "\"#" + hex(color) + "\"," + n(enabled ? HexColor.parse(color).a : 0)
        }
        var row = [n(e.shadowOffset.x),n(e.shadowOffset.y),n(e.shadowBlur/2),ink(e.shadow,e.shadowColorHex)]
        row += [n(e.glowRadius/2),ink(e.glow,e.glowColorHex),n(e.outlineWidth),ink(e.outline,e.outlineColorHex),n(e.blur/2)]
        return "[" + row.joined(separator:",") + "]"
    }

    // MARK: Runtime

    // Keep the original player byte-for-byte for all pre-expansion projects.
    // The player is also extracted as raw JavaScript by the runtime tests.
    // Inject only into the *trusted static template*, never into user markup.
    private static let expandingMaskRuntime: String = {
        let afterAlpha = "if (step.mo) shape.setAttribute('opacity', step.mo[f]);"
        let adjustment = #"""

              if (step.expandPixel && !optics) {
                // Keep the float32 product with zoom just below 1. A value
                // one ULP above 1 makes some SVG backends ceil to two pixels.
                var radius = data.cam ? 0.999999 / Math.max(0.01, data.cam[f * 3]) : 1;
                depthBounds(byId(step.stencil + 'Grow'), f, radius * 2);
                byId(step.stencil + 'Radius').setAttribute('radius', radius);
              }
    """#
        return runtime.replacingOccurrences(of:afterAlpha,with:afterAlpha + adjustment)
    }()

    /// Single quotes only, so the raw-string delimiter `"#` never appears in it.
    static let runtime = #"""
    /*ANIMUSE-RUNTIME-BEGIN*/
    (function () {
      var data = JSON.parse(document.getElementById('animuse-data').textContent);
      var nf = data.n, layers = data.layers, bones = data.bones || null;
      function byId(id) { return document.getElementById(id); }
      for (var i = 0; i < layers.length; i++) (function (L) {
        L.el = byId(L.id);
        if (L.sp) { L.paths = []; for (var s = 0; s < L.sp.length; s++) L.paths.push(byId(L.id + 's' + s)); }
        if (L.pf) { L.inst = []; for (var n = 0; n < L.pi; n++) L.inst.push(byId(L.id + 'i' + n)); }
      })(layers[i]);
      var camEl = byId('cam'), playEl = byId('play'), audio = byId('voice');
      function r(v) { return Math.round(v * 10) / 10; }
      function mat(a, o) { return 'matrix(' + a[o] + ',' + a[o + 1] + ',' + a[o + 2] + ',' + a[o + 3] + ',' + a[o + 4] + ',' + a[o + 5] + ')'; }
      // p' = sum over (up to) four bones of weight * (skin matrix * p)
      function skinPoint(L, pt, bm, bo) {
        var x = 0, y = 0, px = L.p[pt * 2], py = L.p[pt * 2 + 1];
        for (var k = 0; k < 4; k++) {
          var w = L.w[pt * 4 + k];
          if (!w) continue;
          var m = bo + L.b[L.i[pt * 4 + k]] * 6;
          x += w * (bm[m] * px + bm[m + 2] * py + bm[m + 4]);
          y += w * (bm[m + 1] * px + bm[m + 3] * py + bm[m + 5]);
        }
        return [x, y];
      }
      // Crop filters to the visible world rectangle plus three sigmas. A
      // percentage of each sprite's bounds would clip narrow limbs and glyphs.
      function depthBounds(el, f, pad) {
        var zoom = data.cam ? Math.max(0.01, data.cam[f * 3]) : 1;
        var x = data.cam ? -data.cam[f * 3 + 1] / zoom : 0;
        var y = data.cam ? -data.cam[f * 3 + 2] / zoom : 0;
        el.setAttribute('x', x - pad); el.setAttribute('y', y - pad);
        el.setAttribute('width', data.w / zoom + 2 * pad);
        el.setAttribute('height', data.h / zoom + 2 * pad);
      }
      function setPaint(prefix, layer, f) {
        var rows = layer.gr[layer.grf[f]];
        for (var k = 0; k < rows.length; k++) {
          var row = rows[k], id = prefix + 'g' + row[0], ramp = byId(id);
          if (!ramp) continue;
          var keys = row[1] ? ['cx','cy','fx','fy','r'] : ['x1','y1','x2','y2'];
          for (var j = 0; j < keys.length; j++) ramp.setAttribute(keys[j], row[j+2]);
          for (var n = 0; n < row[7].length; n++) {
            var stop = byId(id + 's' + n), value = row[7][n];
            if (!stop) continue;
            stop.setAttribute('offset', value[0]);
            stop.setAttribute('stop-color', prefix === layer.id ? value[1] : '#FFFFFF');
            stop.setAttribute('stop-opacity', value[2]);
          }
        }
      }
      function setPointPaths(prefix, layer, f, noPen) {
        var row = layer.ptf[f], paths = layer.pt[row], colors = layer.ink && layer.ink[row];
        if (layer.pc && prefix === layer.id) {
          var imageRows = layer.pc[layer.pcf[f]];
          for (var v = 0; v < imageRows.length; v++) {
            var swatch = imageRows[v], image = byId(prefix + 'pc' + swatch[0]);
            if (!image) continue;
            var imageURL = 'data:image/png;base64,' + swatch[11];
            // Use the same SVG attribute as the ordinary linked bitmap
            // path (not CSS URLs or innerHTML).
            if (image.animuseData !== imageURL) {
              image.animuseData = imageURL;
              image.setAttribute('href', imageURL);
            }
            image.setAttribute('x',swatch[1]); image.setAttribute('y',swatch[2]);
            image.setAttribute('width',swatch[3]); image.setAttribute('height',swatch[4]);
            image.setAttribute('transform',mat(swatch,5));
            var clip = byId(prefix + 'cq' + swatch[0]);
            if (clip) clip.setAttribute('d', paths[swatch[0]]);
          }
        }
        if (layer.gr) setPaint(prefix, layer, f);
        if (layer.pen && !noPen) {
          var pens = layer.pen[layer.penf[f]];
          for (var p = 0; p < pens.length; p++) {
            var pen = pens[p], path = byId(prefix + 'q' + pen[0]);
            if (!path) continue;
            if (prefix === layer.id) path.setAttribute('stroke', pen[1]);
            path.setAttribute('stroke-opacity', pen[2]);
            path.setAttribute('stroke-width', pen[3]);
          }
        }
        if (layer.ord) {
          var order = layer.ord[layer.ordf[f]];
          for (var rank = 0; rank < order.length; rank++) {
            var slot = byId(prefix + 'u' + rank);
            if (slot) slot.setAttribute('href', '#' + prefix + 'q' + order[rank]);
          }
        }
        for (var i = 0; i < paths.length; i++) {
          var node = byId(prefix + 'q' + i);
          if (node) node.setAttribute('d', paths[i]);
          if (node && colors && colors[i]) {
            if (prefix === layer.id) node.setAttribute('fill', colors[i][0]);
            node.setAttribute('fill-opacity', colors[i][1]);
          }
        }
      }
      // CSS 3D matrices on SVG <g> can be flattened into affines by browsers.
      // Transform HTML wrappers instead, with a viewport-sized post-blur parent.
      var optics = data.pinhole, viewport, lastOpticalFrame = 0, wrap;
      var contexts = [], orderedParts = [], projectedMattes = [];
      if (optics) {
        wrap = byId('wrap');
        viewport = document.createElement('div');
        viewport.style.cssText = 'position:absolute;overflow:hidden;left:50%;top:50%;transform:translate(-50%,-50%);pointer-events:none';
        wrap.appendChild(viewport);
        optics.forEach(function (band, i) {
          var filter = document.createElement('div'), sheet = document.createElement('div');
          var svg = document.createElementNS('http://www.w3.org/2000/svg', 'svg');
          filter.style.cssText = 'position:absolute;inset:0';
          sheet.style.cssText = 'position:absolute;top:0;left:0;transform-origin:0 0';
          svg.style.cssText = 'display:block;overflow:visible';
          svg.setAttribute('width', data.w); svg.setAttribute('height', data.h);
          svg.appendChild(byId(band.id)); sheet.appendChild(svg);
          filter.appendChild(sheet); viewport.appendChild(filter);
          band.filter = filter; band.sheet = sheet; band.index = i;
        });
        if (data.contexts) {
          // A folder is a single CSS stacking context in the same space as
          // the projected sheets. Keep authored masks and layer IDs in SVG.
          var sheetIndex = 0, sheetForLayer = [];
          data.contexts.forEach(function (part, index) {
            var slot = part[0], parent = part[1], item;
            if (slot >= 0) {
              var layer = layers[slot], box = document.createElement('div');
              box.style.cssText = 'position:absolute;inset:0;isolation:isolate';
              box.style.mixBlendMode = layer.el.style.mixBlendMode;
              if (layer.el.hasAttribute('mask')) box.style.mask = layer.el.getAttribute('mask');
              item = {filter:box,anchor:part[2],layer:layer};
              contexts[slot] = item;
            } else {
              item = optics[sheetIndex++];
              for (var j = part[3]; j < part[4]; j++) sheetForLayer[j] = item;
            }
            item.index = index;
            orderedParts.push(item);
            (parent < 0 ? viewport : contexts[parent].filter).appendChild(item.filter);
          });
          contexts.forEach(function (group) {
            var layer = group.layer;
            if (layer.stencil || layer.stencils) (layer.stencils || [layer]).forEach(function (entry) {
              var node = byId(entry.stencil + 'Shape');
              var holder = document.createElementNS('http://www.w3.org/2000/svg', 'g');
              node.parentNode.insertBefore(holder, node);
              holder.appendChild(node);
              projectedMattes.push({sheet:sheetForLayer[entry.source],holder:holder,node:node});
            });
          });
        }
        window.addEventListener('resize', function () { projectSheets(lastOpticalFrame); });
      }
      // SVG and post-projection CSS use the same pupil. Offsets are in
      // world units for SVG, viewport pixels for CSS. R = 2*sigma, not
      // another application of the user zoom.
      function aperture(band, f, sigma, viewportScale) {
        var id = band.id, iris = data.iris, filter = byId(id + 'Filter');
        var radius = 2*sigma, r = radius*band.d[f], pad = radius*iris.support + 2;
        byId(id + 'Blur').setAttribute('stdDeviation', radius*iris.soft);
        for (var i = 0; i < iris.taps.length; i += 2) {
          var tap = byId(id + 'T' + (i/2));
          tap.setAttribute('dx', iris.taps[i]*r);
          tap.setAttribute('dy', iris.taps[i+1]*r);
        }
        if (viewportScale > 0) {
          filter.setAttribute('x', -pad); filter.setAttribute('y', -pad);
          filter.setAttribute('width', data.w*viewportScale+2*pad);
          filter.setAttribute('height', data.h*viewportScale+2*pad);
        } else depthBounds(filter, f, pad);
        return 'url(#' + id + 'Filter)';
      }
      // CSS cannot apply a projective matrix to a child of <mask>.
      // Preserve the live stencil (including PNG alpha) as a single source;
      // project it onto pixel-aligned, nonoverlapping SVG viewports. Subdivide
      // only where the inverse homography's curvature would be visible.
      function projectMatte(m, o, z, tx, ty, scale) {
        var h = m.sheet.h, a = h[o+2], b = h[o+5], c = h[o+8];
        var w = Math.ceil(data.w*scale), height = Math.ceil(data.h*scale);
        if (m.sheet.distance < 0.01 || !(w > 0 && height > 0)) {
          m.holder.setAttribute('display','none'); return;
        }
        m.holder.removeAttribute('display');
        var A = scale*(z*h[o]+tx*a), B = scale*(z*h[o+3]+tx*b), C = scale*(z*h[o+6]+tx*c);
        var D = scale*(z*h[o+1]+ty*a), E = scale*(z*h[o+4]+ty*b), F = scale*(z*h[o+7]+ty*c);
        // With no pitch or yaw there is exactly one affine transform.
        var ns = 'http://www.w3.org/2000/svg', cells = m.cells || (m.cells = []), count = 0;
        if (!m.defs) {
          m.defs = document.createElementNS(ns,'defs');
          m.holder.appendChild(m.defs); m.defs.appendChild(m.node);
        }
        function draw(x,y,dx,dy,transform) {
          var cell = cells[count++];
          if (!cell) {
            var box = document.createElementNS(ns,'svg'), use = document.createElementNS(ns,'use');
            use.setAttribute('href','#'+m.node.id);
            box.style.overflow = 'hidden';
            box.appendChild(use); m.holder.appendChild(box);
            cell = {box:box,use:use}; cells.push(cell);
          }
          cell.box.removeAttribute('display');
          cell.box.setAttribute('x',x); cell.box.setAttribute('y',y);
          cell.box.setAttribute('width',dx); cell.box.setAttribute('height',dy);
          cell.use.setAttribute('transform',mat(transform,0));
        }
        // Last row of the inverse homography. Signed reciprocal W excludes
        // artwork behind the eye, even if only part of a sheet is visible.
        var gx = D*b-E*a, gy = B*a-A*b, gc = A*E-B*D;
        var det = C*gx+F*gy+c*gc;
        function tile(x,y,dx,dy,level) {
          var u = x+dx/2, v = y+dy/2, inv = gx*u+gy*v+gc;
          var delta = (Math.abs(gx)*dx+Math.abs(gy)*dy)/2;
          if (det === 0 || (det>0 ? inv+delta<=0 : inv-delta>=0)) return;
          if (level < 10 && (dx>1 || dy>1) && delta*Math.hypot(dx,dy) > 0.5*Math.abs(inv)) {
            if (dx>=dy && dx>1) {
              var i = Math.floor(dx/2);
              tile(x,y,i,dy,level+1); tile(x+i,y,dx-i,dy,level+1);
            } else {
              var j = Math.floor(dy/2);
              tile(x,y,dx,j,level+1); tile(x,y+j,dx,dy-j,level+1);
            }
            return;
          }
          if (inv===0 || det/inv < 0.01) return;
          var k = inv/det, ax = (A-u*a)*k, ay = (D-v*a)*k;
          var bx = (B-u*b)*k, by = (E-v*b)*k;
          draw(x,y,dx,dy,[ax,ay,bx,by,(C-u*c)*k+u-x,(F-v*c)*k+v-y]);
        }
        tile(0,0,w,height,0);
        for (var i=count; i<cells.length; i++) cells[i].box.setAttribute('display','none');
      }
      function projectSheets(f) {
        lastOpticalFrame = f;
        var scale = Math.min(wrap.clientWidth / data.w, wrap.clientHeight / data.h);
        viewport.style.width = (data.w * scale) + 'px';
        viewport.style.height = (data.h * scale) + 'px';
        var z = data.cam ? data.cam[3*f] : 1;
        var tx = data.cam ? data.cam[3*f+1] : 0, ty = data.cam ? data.cam[3*f+2] : 0;
        var o = f * 10;
        optics.forEach(function (band) {
          var h = band.h;
          function col(k) {
            var w = h[k+2];
            return [scale*(z*h[k]+tx*w), scale*(z*h[k+1]+ty*w), 0, w];
          }
          var matrix = col(o).concat(col(o+3), [0,0,1,0], col(o+6));
          band.sheet.style.transform = 'matrix3d(' + matrix.join(',') + ')';
          band.distance = Math.abs(h[o+9]);
          band.filter.style.display = band.distance < 0.01 ? 'none' : 'block';
          var sigma = Math.min(64, band.s[f] * z * scale);
          band.filter.style.filter = sigma < 0.25 ? 'none' : data.iris ? aperture(band, f, sigma, scale) : 'blur(' + sigma + 'px)';
        });
        contexts.forEach(function (group) {
          group.distance = Math.abs(group.anchor - data.eyeZ[f]);
          group.filter.style.opacity = group.layer.o ? group.layer.o[f] : 1;
        });
        projectedMattes.forEach(function (m) {
          projectMatte(m, o, z, tx, ty, scale);
        });
        var parts = data.contexts ? orderedParts : optics;
        if (data.sortFrame) {
          data.sortRows[data.sortFrame[f]].forEach(function (index,i) { parts[index].filter.style.zIndex = i; });
        } else {
          parts.slice().sort(function (a,b) { return b.distance - a.distance || a.index - b.index; })
            .forEach(function (band,i) { band.filter.style.zIndex = i; });
        }
      }
      function updateFX(id, row) {
        function put(part, attr, value) {
          var el = byId(id + 'FX' + part);
          if (el && el.getAttribute(attr) !== String(value)) el.setAttribute(attr, value);
        }
        function ink(part, i) {
          put(part + 'Ink', 'flood-color', row[i]);
          put(part + 'Ink', 'flood-opacity', row[i+1]);
        }
        put('Offset','dx',row[0]); put('Offset','dy',row[1]);
        put('Shade','stdDeviation',row[2]); ink('shadow',3);
        put('Glow','stdDeviation',row[5]); ink('glow',6);
        put('Edge','radius',row[8]); ink('outline',9);
        put('Soft','stdDeviation',row[11]);
      }
      var lastSort = -1;
      function render(f) {
        f = Math.max(0, Math.min(nf - 1, f));
        if (data.sortNodes && data.sortFrame[f] !== lastSort) {
          lastSort = data.sortFrame[f];
          data.sortRows[lastSort].forEach(function (index) {
            var node = byId(data.sortNodes[index]);
            node.parentNode.appendChild(node);
          });
        }
        if (optics) projectSheets(f);
        else if (data.cam) camEl.setAttribute('transform', 'matrix(' + data.cam[f * 3] + ',0,0,' + data.cam[f * 3] + ',' + data.cam[f * 3 + 1] + ',' + data.cam[f * 3 + 2] + ')');
        if (data.planes) for (var jz = 0; jz < data.planes.length; jz++) {
          var plane = data.planes[jz], sigma = plane.s[f], id = plane.id;
          var group = byId(id), filter = byId(id + 'Filter'), blur = byId(id + 'Blur');
          if (data.iris) {
            var zoom = data.cam ? Math.max(0.01, data.cam[f*3]) : 1;
            sigma = Math.min(64, sigma*zoom);
            group.setAttribute('filter', sigma >= 0.25 ? aperture(plane, f, sigma/zoom, 0) : 'none');
            continue;
          }
          blur.setAttribute('stdDeviation', sigma);
          depthBounds(filter, f, 3 * sigma + 1);
          group.setAttribute('filter', sigma > 0 ? 'url(#' + id + 'Filter)' : 'none');
        }
        var bo = bones ? f * bones.n * 6 : 0;
        for (var i = 0; i < layers.length; i++) {
          var L = layers[i];
          if (!L.el) continue;
          if (L.fx) updateFX(L.id,L.fx[f]);
          if (L.pt) setPointPaths(L.id, L, f);
          if (L.cap) {
            byId(L.id + 'Cap').setAttribute('d', L.cap[f]);
            byId(L.id + 'Paint').setAttribute('transform', mat(L.paintSpace, f * 6));
          }
          if (L.cv && L.curverRow !== L.cvf[f]) {
            L.curverRow = L.cvf[f];
            var cvRow = L.cv[L.curverRow];
            for (var ci = 0; ci < cvRow.length; ci += 6) {
              var triangle = byId(L.id + 'cv' + (ci / 6));
              if (triangle) triangle.setAttribute('transform', mat(cvRow,ci));
            }
          }
          if (L.stencil || L.stencils) {
            var steps = L.stencils || [L];
            if (!optics) {
              depthBounds(byId(steps[0].stencil), f, 110);
              if (L.mr) for (var z = 0; z < L.mr.length; z++) depthBounds(byId(L.mr[z]), f, 110);
            }
            for (var si = 0; si < steps.length; si++) {
              var step = steps[si], src = layers[step.source];
              if (src.pt) setPointPaths(step.stencil, src, f, step.noPen);
              var maskTrack = step.sm || src.m, shape = byId(step.stencil + 'Shape');
              if (maskTrack) shape.setAttribute('transform', mat(maskTrack, f * 6));
              if (step.mo) shape.setAttribute('opacity', step.mo[f]);
            }
          }
          if (L.o) L.el.setAttribute('opacity', L.o[f]);
          if (L.sp && bones) {
            var pt = 0;
            for (var s = 0; s < L.sp.length; s++) {
              var q = skinPoint(L, pt, bones.f, bo), str = 'M' + r(q[0]) + ' ' + r(q[1]);
              for (var j = 1; j < L.sp[s]; j++) { pt++; q = skinPoint(L, pt, bones.f, bo); str += 'L' + r(q[0]) + ' ' + r(q[1]); }
              pt++;
              if (L.paths[s]) L.paths[s].setAttribute('d', str + (L.cl && L.cl[s] ? 'Z' : ''));
            }
          }
          if (L.m) {
            L.el.setAttribute('transform', mat(L.m, f * 6));
          }
          if (L.pf) {
            var o = f * L.pi * 6;
            for (var n = 0; n < L.pi; n++) if (L.inst[n]) {
              L.inst[n].setAttribute('transform', mat(L.pf, o + n * 6));
              if (L.po) L.inst[n].setAttribute('opacity', L.po[f * L.pi + n]);
            }
          }
        }
      }
      var statusEl = byId('sound-status'), labelEl = byId('play-label');
      var playing = false, paused = false, raf = 0, run = 0;
      var elapsed = 0, anchor = 0, anchorTime = 0, withVoice = false, stalledSince = 0;
      function stop() {
        ++run;
        playing = false;
        if (raf) cancelAnimationFrame(raf);
        raf = 0;
        if (audio) audio.pause();
      }
      function silent(failed) {
        withVoice = false;
        if (audio) audio.pause();
        anchor = elapsed;
        anchorTime = performance.now();
        if (failed && statusEl) statusEl.hidden = false;
      }
      function clock() {
        var now = performance.now();
        if (withVoice) {
          // Hold the last pose during buffering. If the track ends early continue
          // from its last media time, not from the original wall-clock start.
          var t = audio.currentTime;
          if (isFinite(t) && t > elapsed && !audio.seeking && (audio.readyState >= 2 || audio.ended)) {
            elapsed = t;
            stalledSince = now;
          }
          if (audio.ended) silent(false);
          else if (audio.error || now - stalledSince > 5000) silent(true);
          return elapsed;
        }
        elapsed = Math.max(elapsed, anchor + (now - anchorTime) / 1000);
        return elapsed;
      }
      function tick() {
        if (!playing) return;
        raf = 0;
        var t = clock();
        if (t >= data.d) {
          if (data.loop) { begin(0, statusEl && !statusEl.hidden); return; }
          stop();
          render(nf - 1);
          if (labelEl) labelEl.textContent = '▶ 重新播放';
          playEl.style.display = 'flex';
          return;
        }
        // A hold owns the full frame. Rounding reveals the next mouth half a frame early.
        var frame = data.fpsNumerator ? t * data.fpsNumerator / data.fpsDenominator : t * data.fps;
        render(data.spread ? Math.round(t * (nf - 1) / data.d) : Math.floor(frame + 1e-8));
        raf = requestAnimationFrame(tick);
      }
      function begin(at, mute) {
        stop();
        var token = run;
        paused = false;
        playing = true;
        elapsed = anchor = at;
        anchorTime = stalledSince = performance.now();
        playEl.style.display = 'none';
        if (statusEl) statusEl.hidden = !mute;
        if (at === 0) render(0);
        withVoice = !!audio && !mute && !(audio.duration > 0 && at >= audio.duration);
        if (withVoice) {
          function rejected() {
            if (run === token && playing && withVoice) silent(true);
          }
          try {
            audio.currentTime = at;
            var play = audio.play();
            if (play && typeof play.catch === 'function') play.catch(rejected);
          } catch (e) { rejected(); }
        }
        raf = requestAnimationFrame(tick);
      }
      function start() { begin(0, false); }
      function activate() {
        if (paused) begin(elapsed, false);
        else start();
      }
      function pause() {
        if (!playing) return;
        stop();
        paused = true;
        if (labelEl) labelEl.textContent = '▶ 继续播放';
        playEl.style.display = 'flex';
      }
      render(0);
      playEl.addEventListener('click', activate);
      document.addEventListener('visibilitychange', function () { if (document.hidden) pause(); });
      if (window.addEventListener) window.addEventListener('pagehide', pause);
      document.addEventListener('keydown', function (e) {
        if (e.repeat || (e.key !== ' ' && e.key !== 'Enter')) return;
        e.preventDefault();
        if (playing) pause(); else activate();
      });
      window.Animuse = { render: render, start: start, pause: pause, data: data };
    })();
    /*ANIMUSE-RUNTIME-END*/
    """#
}

extension CurverImageGrid {
    /// Each frame references one embedded bitmap. Affines move source UV
    /// triangles rather than flattening image warps into a filmstrip.
    func svg(prefix: String, image: String, xlink: Bool, defs: inout [String], textLayer: Layer? = nil) -> String {
        let ref = xlink ? "xlink:href" : "href"
        let texture = prefix + "Texture"
        let b = bounds
        if let textLayer {
            // One escaped live text run, clipped into the same grid as the
            // native glyph texture. No string or markup enters the JS player.
            defs.append("<g id=\"\(texture)\">\(HTMExport.textMarkup(textLayer))</g>")
        } else {
            defs.append("<image id=\"\(texture)\" x=\"\(b.minX)\" y=\"\(b.minY)\" width=\"\(b.width)\" height=\"\(b.height)\" preserveAspectRatio=\"none\" \(ref)=\"data:image/png;base64,\(HTMExport.esc(image))\"/>")
        }
        var result = ""
        for (i, m) in transforms().enumerated() {
            let name = prefix + "cv" + String(i)
            let clip = name + "Mask"
            let x = source[Int(indices[i*3])], y = source[Int(indices[i*3+1])], z = source[Int(indices[i*3+2])]
            // Slight source-space overlap avoids seams from independently
            // antialiased SVG clips. Metal uses exact shared vertices.
            let a = y.distance(to:z), c = x.distance(to:y), b = x.distance(to:z)
            let center = (x*a + y*b + z*c) / (a+b+c)
            let inradius = abs((y - x).dot((z - x).perpendicular)) / (a+b+c)
            let expand = 1 + min(0.20, 0.50 / max(0.0001,inradius))
            let corners = [x,y,z].map { p -> String in
                let point = center.lerp(p, expand)
                return "\(point.x),\(point.y)"
            }.joined(separator:" ")
            defs.append("<clipPath id=\"\(clip)\" clipPathUnits=\"userSpaceOnUse\"><polygon points=\"\(corners)\"/></clipPath>")
            let matrix = m.array.map { String($0) }.joined(separator:" ")
            result += "<g id=\"\(name)\" transform=\"matrix(\(matrix))\"><g clip-path=\"url(#\(clip))\"><use \(ref)=\"#\(texture)\"/></g></g>"
        }
        return result
    }
}

/// One mask writer shared by the HTML player and by still/sequence export.
/// SVG 1.1 consumers use *luminance*, not alpha. Select white or black after
/// rendering each source's intrinsic coverage. Overpainting white produces
/// a + b - ab; overpainting black yields a(1-b). A nested mask gives ab.
/// No raster flattening; transforms, vector path IDs and PNG alpha survive.
struct MaskSVG {
    let id: String
    let bounds: String
    let rect: String
    private(set) var regions: [String] = []
    private var result = ""
    private var products = [String]()
    private let expansionBounds: String

    init(id:String,width:Double,height:Double,optical:Bool = false,margin:Int = 0) {
        self.init(id:id,width:width,height:height,optical:optical,logicalMargin:Double(margin))
    }

    init(id:String,width:Double,height:Double,optical:Bool = false,logicalMargin pad:Double) {
        self.id = id
        // Keep original geometry coordinates. Only the mask's support
        // expands so an off-canvas source can contribute to a later blur.
        let origin = pad == 0 ? "0" : HTMExport.n(-pad)
        let expanded = HTMExport.n(-pad-2)
        let size = "x=\"\(origin)\" y=\"\(origin)\" width=\"\(HTMExport.n(width+2*pad))\" height=\"\(HTMExport.n(height+2*pad))\""
        expansionBounds = optical ? "x=\"-100%\" y=\"-100%\" width=\"300%\" height=\"300%\""
            : "filterUnits=\"userSpaceOnUse\" x=\"\(expanded)\" y=\"\(expanded)\" width=\"\(HTMExport.n(width+2*pad+4))\" height=\"\(HTMExport.n(height+2*pad+4))\""
        bounds = optical ? "maskUnits=\"objectBoundingBox\" x=\"-10%\" y=\"-10%\" width=\"120%\" height=\"120%\""
                         : "maskUnits=\"userSpaceOnUse\" " + size
        // Perspective planes may extend far beyond the screen-space viewport.
        // The mask bounds above, not this mathematical fill, limit allocation.
        rect = optical ? "x=\"-1000000\" y=\"-1000000\" width=\"2000000\" height=\"2000000\"" : size
    }

    mutating func append(_ e: MaskStencil, name: String, markup: String, whitened: Bool,
                         attributes: String, defs: inout [String]) {
        if e.beginsProduct {
            let part = name + "Prior"
            regions.append(part)
            defs.append("<mask id=\"\(part)\" \(bounds)>\(result)</mask>")
            products.append(part)
            result = ""
        }
        let weight = HTMExport.n(e.opacity)
        let separate = e.inverted || e.operation == .intersect
        let black = separate ? e.inverted : e.operation == .subtract
        var content = markup
        if black || !whitened {
            // A color matrix operates on straight RGB, retaining *only*
            // the original alpha. An opaque black PNG still reveals fully.
            let v = black ? 0 : 1
            let rgb = "0 0 0 0 \(v) "
            let matrix = rgb + rgb + rgb + "0 0 0 1 0"
            // The default objectBoundingBox filter clips a composed
            // shadow/glow extending beyond the union of raw child paths.
            // Alpha is already in world/canvas space; grow the tint region
            // with the mask viewport when the portable camera moves.
            let scope = e.composited == true ? " "+expansionBounds : ""
            if e.composited == true { regions.append(name + "Tint") }
            defs.append("<filter id=\"\(name)Tint\"\(scope) color-interpolation-filters=\"sRGB\"><feColorMatrix type=\"matrix\" values=\"\(matrix)\"/></filter>")
            content = "<g filter=\"url(#\(name)Tint)\">\(markup)</g>"
        }
        content = "<g id=\"\(name)Shape\"\(attributes)>\(content)</g>"
        if e.expandPixel == true {
            // Apply after the source transform and tint, but before the
            // inverted backdrop or any other stencil. Preserve the live
            // *Shape id for moving geometry, paint and skeletal animation.
            defs.append("<filter id=\"\(name)Grow\" \(expansionBounds) color-interpolation-filters=\"sRGB\"><feMorphology id=\"\(name)Radius\" operator=\"dilate\" radius=\"1\"/></filter>")
            content = "<g filter=\"url(#\(name)Grow)\">\(content)</g>"
        }
        if result.isEmpty && e.operation != .add {
            regions.append(name + "Initial")
            result = "<rect id=\"\(name)Initial\" \(rect) fill=\"white\"/>"
        }
        if !separate {
            result += e.opacity == 1 ? content : "<g opacity=\"\(weight)\">\(content)</g>"
            return
        }
        if e.inverted {
            regions.append(name + "Base")
            content = "<rect id=\"\(name)Base\" \(rect) fill=\"white\"/>" + content
        }
        regions.append(name + "Alpha")
        defs.append("<mask id=\"\(name)Alpha\" \(bounds)>\(content)</mask>")
        let attrs = "mask=\"url(#\(name)Alpha)\" opacity=\"\(weight)\""
        if e.operation == .intersect {
            result = "<g \(attrs)>\(result)</g>"
        } else {
            regions.append(name + "Fill")
            let color = e.operation == .subtract ? "black" : "white"
            result += "<rect id=\"\(name)Fill\" \(rect) \(attrs) fill=\"\(color)\"/>"
        }
    }

    var definition: String {
        let combined = products.reduce(result) { "<g mask=\"url(#\($1))\">\($0)</g>" }
        return "<mask id=\"\(id)\" \(bounds)>\(combined)</mask>"
    }

    static func image(_ layer: Layer, in p: Project, xlink: Bool) -> String? {
        guard !layer.samplesTextureMesh, layer.boundBoneIDs.count <= 1, !layer.bounds.isEmpty,
              let asset = p.assets.first(where: { $0.id == layer.assetID }),
              MaskStackEdit.validPNG(asset.pngBase64) else { return nil }
        let x = HTMExport.n(layer.bounds.minX), y = HTMExport.n(layer.bounds.minY)
        let w = HTMExport.n(layer.bounds.width), h = HTMExport.n(layer.bounds.height)
        let ref = xlink ? "xlink:href" : "href"
        return "<image x=\"\(x)\" y=\"\(y)\" width=\"\(w)\" height=\"\(h)\" preserveAspectRatio=\"none\" \(ref)=\"data:image/png;base64,\(HTMExport.esc(asset.pngBase64))\"/>"
    }
}
