import Foundation

/// Artwork lies on parallel sheets. A nil camera3D keeps the old perpendicular lens.
/// Distances are stage Z coordinates in metres from the neutral eye. At 10 m the original 2D registration is exact.
public struct MultiplaneCamera: Hashable, Codable {
    public static let reference = 10.0
    public static let range = 2.0...100.0
    public static let apertureRange = 0.0...36.0
    public var enabled: Bool
    /// Defocus gain in canvas pixels per 0.1 m⁻¹ difference in optical power; not f-stops.
    public var aperture: Double
    /// 0 preserves flat registration, 1 uses the full pinhole projection.
    public var perspective: Double
    public var focus: Track
    /// Opt in to Euclidean eye-to-origin sorting. Nil is the original Z-sort
    /// mode; legacy projects neither decode nor encode an extra preference.
    public var trueDistanceSort: Bool?
    /// Nil preserves exact legacy flat or multiplane behavior.
    var camera3D: Camera3D?
    /// Master settings, not a permanently shifted camera. Only render snapshots select a side.
    var stereo: StereoSettings?
    /// Independent lens calibration for defocus; no implicit FOV change.
    var photoDefocus: PhotographicDefocus?

    public init(enabled: Bool = true, aperture: Double = 8, perspective: Double = 0.35,
                focus: Track = Track(defaultValue: MultiplaneCamera.reference)) {
        self.enabled = enabled
        self.aperture = Self.safeAperture(aperture)
        self.perspective = Self.safePerspective(perspective)
        self.focus = focus
    }

    public static func distance(_ d: Double) -> Double {
        d.isFinite ? min(range.upperBound, max(range.lowerBound, d)) : reference
    }
    public static func safeAperture(_ a: Double) -> Double {
        a.isFinite ? min(apertureRange.upperBound, max(0, a)) : 0
    }
    public static func safePerspective(_ p: Double) -> Double {
        p.isFinite ? min(1, max(0, p)) : 0
    }

    public func focusDistance(at time: Double) -> Double { Self.distance(focus.value(at: time)) }

    public func magnification(at distance: Double) -> Double {
        guard enabled else { return 1 }
        return 1 + Self.safePerspective(perspective) * (Self.reference / Self.distance(distance) - 1)
    }

    /// A bounded Gaussian approximation to the circle of confusion. Equal depths are exactly sharp.
    /// This is measured *after* projecting a plane and *before* the common camera zoom.
    public func sigma(at distance: Double, focusDistance: Double, canvasWidth: Double? = nil, time: Double = 0) -> Double {
        guard enabled else { return 0 }
        if let lens=photoDefocus, let width=canvasWidth, width.isFinite, width>0, lens.valid {
            // A uniformly filled circle has sigma = radius / 2 per axis.
            // Advance circle-of-confusion calibration independently of the
            // underlying Gaussian premultiplied compositing implementation.
            return min(36,lens.blurDiameterMM(objectMetres:Self.distance(distance),focusMetres:Self.distance(focusDistance),time:time)*width/lens.sensorMM/4)
        }
        let power = abs(Self.reference / Self.distance(distance) - Self.reference / Self.distance(focusDistance))
        return min(36, Self.safeAperture(aperture) * power)
    }
}

/// Thin-lens circle of confusion on a physical sensor, measured in mm.
/// Without a pupil it uses the legacy matched-variance Gaussian.
struct PhotographicDefocus: Codable, Hashable {
    var focalMM:Double
    var fNumber:Double
    var sensorMM:Double
    var iris: CineIris?
    var irisStops: Track?
    var validKeys: Bool {
        guard let t = irisStops else { return true }
        guard !t.isDiscrete, t.modifier == nil, !t.isEmpty, t.keys.count <= 8192,
              (1.2...22).contains(t.defaultValue) else { return false }
        var time = -1.0, ids = Set<UUID>()
        for k in t.keys {
            guard k.time >= 0, k.time < 1_000_000, k.time > time + 1e-8,
                  (1.2...22).contains(k.value), ids.insert(k.id).inserted,
                  k.easing != .bezier, k.cp1 == nil, k.cp2 == nil else { return false }
            if let w = k.curveWindow, !(w.x >= 0 && w.y <= 1 && w.x < w.y) { return false }
            time = k.time
        }
        return true
    }
    func fNumber(at time:Double) -> Double {
        guard let t = irisStops, time.isFinite else { return fNumber }
        let value = t.value(at:time)
        return value.isFinite ? min(22,max(1.2,value)) : fNumber
    }
    var valid:Bool {
        (18...200).contains(focalMM) && (1.2...22).contains(fNumber) && (16...70).contains(sensorMM) && (iris?.valid ?? true)
    }
    func blurDiameterMM(objectMetres:Double,focusMetres:Double,time:Double = 0)->Double {
        guard valid, objectMetres.isFinite, focusMetres.isFinite else { return 0 }
        let u=1000*objectMetres,v=1000*focusMetres,f=focalMM
        guard u>f,v>f else { return 0 }
        return f*f*abs(u-v)/(fNumber(at:time)*u*(v-f))
    }
}

/// Finite entrance pupil. The circle of confusion determines the UNSQUEEZED
/// circumradius R = 2*sigma. Squeeze is the horizontal/vertical axis ratio at
/// constant pupil area. The angle rotates both the blades and the long axis.
struct CineIris: Codable, Hashable {
    var blades: Int
    var angle: Double
    var squeeze: Double

    var valid: Bool {
        (blades == 0 || (3...11).contains(blades)) &&
        (-180...180).contains(angle) && (0.5...2.0).contains(squeeze)
    }

    /// Equal-area quadrature. A disk uses three annuli containing 4, 12,
    /// and 20 cells. A regular polygon is partitioned into congruent
    /// triangles, then each sector into n² equal-area subtriangles.
    /// The centre of each cell is stable across an entire focus pull.
    struct Footprint {
        let taps: [Vec2]
        /// Per-axis anti-alias Gaussian, in units of the unsqueezed radius.
        let prefilter: Double
        var support: Double {
            let outer = taps.map { max(abs($0.x),abs($0.y)) }.max() ?? 0
            return outer + 3 * prefilter
        }
    }

    func footprint() -> Footprint {
        guard valid else { return Footprint(taps:[Vec2.zero],prefilter:0) }
        let a = angle * Double.pi / 180, c = cos(a), s = sin(a)
        let stretch = sqrt(squeeze)
        func mapped(_ p: Vec2) -> Vec2 {
            let x = p.x * stretch, y = p.y / stretch
            return Vec2(c*x - s*y, s*x + c*y)
        }
        func polar(_ x:Double) -> Vec2 { Vec2(cos(x),sin(x)) }
        var taps = [Vec2]()
        var variance = 0.0
        if blades == 0 {
            for i in 0..<3 {
                let count = 4+8*i
                let delta = Double.pi / Double(count)
                let lo = Double(i)/3, hi = Double(i+1)/3
                let r = 2*(hi*hi*hi-lo*lo*lo)/(3*(hi*hi-lo*lo))*sin(delta)/delta
                for j in 0..<count {
                    let theta = 2*delta*(Double(j)+Double(i)*0.375)
                    taps.append(mapped(polar(theta)*r))
                }
                variance += Double(count)*((hi*hi+lo*lo)/2-r*r)/72
            }
        } else {
            let n = blades < 5 ? 3 : 2
            let delta = 2*Double.pi/Double(blades)
            for k in 0..<blades {
                let p = polar(Double(k)*delta)/Double(n)
                let q = polar(Double(k+1)*delta)/Double(n)
                let step = (p+q)/3
                for i in 0..<n {
                    for j in 0..<(n-i) {
                        let base = p*Double(i)+q*Double(j)
                        taps.append(mapped(base+step))
                        if i+j+1 < n { taps.append(mapped(base+step*2)) }
                    }
                }
            }
            // Subtract the squared centroid of one cell from its mean
            // squared radius. Rotational symmetry shares the residual
            // equally over X and Y: ((2+c)/6 - (2+2c)/9) / (2*n²).
            variance = (2 - cos(delta)) / (36*Double(n*n))
        }
        // Unrotated residual blur approximates each cell; use the narrow
        // axis to avoid softening an anamorphic highlight into a circle.
        return Footprint(taps:taps,prefilter:sqrt(variance)/max(stretch,1/stretch))
    }
}

// MARK: - Smart-bone lens controls
//
// Apply after the authored lens keys, not as edits to their default value.
// A disabled optical mode keeps its stops but must not consume or expose them
// as an effective adjustment to a different camera model.
extension SmartProperty {
    enum Optic {
        case stage(Camera3DEdit.Channel)
        case focus, blur, perspective, fNumber, focalMM, sensorMM

        var title: String {
            switch self {
            case .stage(let channel): return channel.title
            case .focus: return "对焦距离"
            case .blur: return "虚化强度"
            case .perspective: return "透视强度"
            case .fNumber: return "光圈值"
            case .focalMM: return "景深焦距"
            case .sensorMM: return "感光面宽度"
            }
        }

        var unit: String {
            switch self {
            case .stage(let c): return c == .dolly ? "m" : "°"
            case .focus: return "m"
            case .blur: return "px"
            case .perspective: return ""
            case .fNumber: return "（f 值）"
            case .focalMM, .sensorMM: return "mm"
            }
        }

        var range: ClosedRange<Double> {
            switch self {
            case .stage(let c): return c.range
            case .focus: return MultiplaneCamera.range
            case .blur: return MultiplaneCamera.apertureRange
            case .perspective: return 0...1
            case .fNumber: return 1.2...22
            case .focalMM: return 18...200
            case .sensorMM: return 16...70
            }
        }

        var span: Double { range.upperBound - range.lowerBound }
        var hint: String {
            String(format:"增量 ±%g%@，合成值限制在 %g…%g%@。",span,unit,range.lowerBound,range.upperBound,unit)
        }
        enum Problem: LocalizedError {
            case planes, stage, parallel, physical, legacy
            var errorDescription: String? {
                switch self {
                case .planes: return "请先启用多平面镜头。"
                case .stage: return "请先开启三维镜头。"
                case .parallel: return "请先停用三维镜头；透视强度用于平行画片。"
                case .physical: return "请先启用摄影景深。"
                case .legacy: return "请先恢复传统景深；摄影景深请调光圈值。"
                }
            }
        }

        func issue(_ lens: MultiplaneCamera?) -> Problem? {
            guard let lens, lens.enabled else { return .planes }
            switch self {
            case .stage: return lens.camera3D?.enabled == true ? nil : .stage
            case .perspective: return lens.camera3D?.enabled == true ? .parallel : nil
            case .blur: return lens.photoDefocus == nil ? nil : .legacy
            case .fNumber, .focalMM, .sensorMM: return lens.photoDefocus?.valid == true ? nil : .physical
            case .focus: return nil
            }
        }

        func value(in lens: MultiplaneCamera, at time: Double) -> Double? {
            guard issue(lens) == nil else { return nil }
            switch self {
            case .stage(let c): return lens.camera3D?.sample(c, at:time)
            case .focus: return lens.focusDistance(at:time)
            case .blur: return lens.aperture
            case .perspective: return lens.perspective
            case .fNumber: return lens.photoDefocus?.fNumber(at:time)
            case .focalMM: return lens.photoDefocus?.focalMM
            case .sensorMM: return lens.photoDefocus?.sensorMM
            }
        }

        /// The signed contributions from ALL active drivers were summed
        /// by SmartChannelTrack.sample. Saturate only once after mixing them.
        func resolve(_ delta: Double, at time: Double, into lens: inout MultiplaneCamera) {
            guard delta.isFinite, delta != 0, let base = value(in:lens,at:time) else { return }
            let v = max(range.lowerBound,min(range.upperBound,base + delta))
            switch self {
            case .stage(let c): lens.camera3D?[keyPath:c.path] = Track(defaultValue:v)
            case .focus: lens.focus = Track(defaultValue:v)
            case .blur: lens.aperture = v
            case .perspective: lens.perspective = v
            case .fNumber:
                lens.photoDefocus?.fNumber = v
                lens.photoDefocus?.irisStops = nil
            case .focalMM: lens.photoDefocus?.focalMM = v
            case .sensorMM: lens.photoDefocus?.sensorMM = v
            }
        }
    }

    var optic: Optic? {
        switch self {
        case .cameraYaw: return .stage(.yaw)
        case .cameraPitch: return .stage(.pitch)
        case .cameraRoll: return .stage(.roll)
        case .cameraOrbitYaw: return .stage(.orbitYaw)
        case .cameraOrbitPitch: return .stage(.orbitPitch)
        case .cameraDolly: return .stage(.dolly)
        case .cameraFOV: return .stage(.fov)
        case .cameraFocus: return .focus
        case .cameraBlur: return .blur
        case .cameraPerspective: return .perspective
        case .cameraIris: return .fNumber
        case .cameraFocalMM: return .focalMM
        case .cameraSensorMM: return .sensorMM
        default: return nil
        }
    }
}

/// Controls only the direct contents of an isolated stacking context.
/// Nested isolated groups remain atomic; nil follows the project preference.
enum ChildPlaneOrder: String, Codable, CaseIterable {
    case authored, depth, distance
    var title: String {
        switch self {
        case .authored: return "图层顺序"
        case .depth: return "深度"
        case .distance: return "真实距离"
        }
    }

    static func editable(_ group: Layer, in p: Project) -> Bool {
        group.kind == .group && group.isolatedGroup == true &&
            !p.linkedSceneList.contains { $0.groupID == group.id || $0.layers.values.contains(group.id) }
    }
}

/// One camera center and pixel grid for every pass. A padded sheet
/// translates only its raster origin, never its world transform or zoom.
enum DepthOverscan {
    static let maximumGaussianSigma = 64.0
    static let maximumGaussianMargin = allocation(for:Int(3 * maximumGaussianSigma))

    static func allocation(for required:Int) -> Int {
        [8,24,64,128,192,256].first(where:{ $0 >= required }) ?? required
    }

    static func offset(atlasWidth:Int,atlasHeight:Int,viewWidth:Double,viewHeight:Double) -> Vec2? {
        guard let w = Int(exactly:viewWidth), let h = Int(exactly:viewHeight), w > 0, h > 0,
              atlasWidth >= w, atlasHeight >= h else { return nil }
        let dx = atlasWidth-w, dy = atlasHeight-h
        guard dx == dy, dx % 2 == 0 else { return nil }
        return Vec2(Double(dx/2),Double(dy/2))
    }
}

extension CompositeMaskGraph.Plan {
    /// The cumulative hard halo of the expanded expression, in authored
    /// canvas pixels. Parallel branches share the maximum, while an
    /// expanded mask of an already expanded source adds another pixel.
    func pupilExpansion() -> (depth:Int,passes:Int) {
        guard usesProjectedMattes,
              layers.values.contains(where:{ $0.maskStencils.contains { $0.expandPixel == true } })
        else { return (0,0) }
        var needs = [UUID:Int](), passes = 0
        func halo(_ row:Layer) -> Int {
            var n = 0
            for entry in row.maskStencils {
                let grow = entry.expandPixel == true ? 1 : 0
                // A raw vector starts a new branch. It contributes work
                // but cannot inherit a detached group's offscreen halo.
                let prior = entry.composited == true ? (needs[entry.source] ?? 0) : 0
                n = max(n,prior+grow)
                passes += grow
            }
            return n
        }
        for id in order {
            var n = 0
            for child in members[id] ?? [] {
                if let row = layers[child] { n = max(n,halo(row)) }
            }
            needs[id] = n
        }
        var depth = 0
        for row in layers.values { depth = max(depth,halo(row)) }
        return (depth,passes)
    }

    func projectedExpansionSupport(canvasPixelScale:Double) throws -> Int {
        let depth = pupilExpansion().depth
        guard depth > 0 else { return 0 }
        let px = ceil(Double(depth)*canvasPixelScale)
        guard canvasPixelScale > 0, let n = Int(exactly:px), (1...256).contains(n)
        else { throw SurfaceLimit() }
        return n
    }

    /// A detached matte must share the *current* eye's registration and
    /// scratch extent. Off-axis yaw/roll can move each eye to a different
    /// Z, so a margin computed for the center or previous eye isn't valid.
    func projectedMargin(depth:DepthPlanes, layout:DepthPlanes.Stack, eye:StereoSettings?,
                         pixelScale:Double, defocus:Bool = true) throws -> Int {
        try projectedMargin(depth:depth,layout:layout,eye:eye,pixelScale:pixelScale,
                            canvasPixelScale:pixelScale,defocus:defocus)
    }

    func projectedMargin(depth:DepthPlanes,layout:DepthPlanes.Stack,eye:StereoSettings?,
                         pixelScale:Double,canvasPixelScale:Double,defocus:Bool = true) throws -> Int {
        let lens = depth.resolvedLens
        guard usesProjectedMattes, lens.stereo == eye, pixelScale.isFinite,
              lens.camera3D?.enabled != true || depth.frame != nil else { throw CompositeMaskGraph.Problem.depth }
        // A finite-pupil ray has sigma zero by construction. The live
        // editor uses the existing post-clip preview proxy (same aperture,
        // NOT a claim of exact cross-plane pupil integration).
        if lens.photoDefocus?.iris != nil {
            let dilation = try projectedExpansionSupport(canvasPixelScale:canvasPixelScale)
            let blur = defocus && depth.iris != nil
                ? layout.sheets.map { depth.band($0,pixelScale:pixelScale) }
                    .filter { $0.sigma > 0 }.map(\.padding).max() ?? 0
                : 0
            let padding = blur+dilation
            return padding > 0 ? DepthOverscan.allocation(for:padding) : 0
        }
        guard lens.photoDefocus == nil, MultiplaneCamera.apertureRange.contains(lens.aperture),
              usesGaussianMatte || lens.aperture == 0 else { throw CompositeMaskGraph.Problem.depth }
        // Respect the pose-local aperture, not the authored base. A dial
        // can increase or cancel the base independently on every shutter ray.
        guard defocus && lens.aperture > 0 else { return 0 }
        let support = layout.sheets.map { depth.band($0,pixelScale:pixelScale).padding }.max() ?? 0
        return support > 0 ? DepthOverscan.allocation(for:support) : 0
    }

    struct SurfaceLimit: LocalizedError {
        var temporal = false
        var errorDescription:String? {
            if temporal {
                return "快门与合成蒙版表面超过预算：含扩边的边长上限 16,384，蒙版表面 192 MiB，合计单眼 384 MiB、立体 416 MiB。请降低导出尺寸或减少来源。"
            }
            return "合成蒙版表面超过 16,384 像素或 192 MiB。请降低导出分辨率或减少来源。"
        }
    }

    /// Stereo delivery is serial: budget one eye's atlas set and the
    /// scratch pair reused by its receiving sheets, not the packed image.
    func checkSurface(width:Int,height:Int,margin:Int) throws {
        try checkSurface(width:width,height:height,margin:margin,exposureBytes:0,stereo:false)
    }

    fileprivate func checkSurface(width:Int,height:Int,margin:Int,exposureBytes:Int,stereo:Bool) throws {
        guard (1...16_384).contains(width), (1...16_384).contains(height),
              (0...256).contains(margin), !order.isEmpty else { throw SurfaceLimit(temporal:exposureBytes > 0) }
        let w = width + 2*margin, h = height + 2*margin
        let surfaces = order.count + (particleLayers.isEmpty ? 0 : 1) + (margin > 0 ? 2 : 0)
        let atlasLimit = 192 * 1024 * 1024
        let combinedLimit = (stereo ? 416 : 384) * 1024 * 1024
        guard exposureBytes >= 0, exposureBytes < combinedLimit,
              w <= 16_384, h <= 16_384,
              w <= min(atlasLimit,combinedLimit - exposureBytes) / 4 / h / surfaces
        else { throw SurfaceLimit(temporal:exposureBytes > 0) }
    }
}

extension FilmExposure {
    /// Validate the authored project, before the integrator removes its recipe
    /// from raw rays. Reserve both formats' transient color readback buffers
    /// and the float4 accumulator when applicable; atlases themselves are
    /// never retained per ray. The bounded worst-case Gaussian extent avoids
    /// relying on a center-frame focus value at an animated cut.
    static func checkRenderSurface(in p:Project,width:Int,height:Int) throws {
        try checkRenderSurface(in:p,width:width,height:height,retainedEyeBytes:0)
    }

    static func checkRenderSurface(in p:Project,width:Int,height:Int,retainedEyeBytes:Int) throws {
        guard let recipe = p.camera.exposure, recipe.active else { return }
        try recipe.validate()
        guard (1...16_384).contains(width), (1...16_384).contains(height),
              width * height <= pixelLimit else { throw Problem.budget }
        guard p.camera.multiplane?.enabled == true,
              !CompositeMaskGraph.sources(in:p.layers).isEmpty else { return }
        let graph = try CompositeMaskGraph.plan(p)
        try ProjectedPupil.checkWork(in:p,width:width,height:height)
        let dilation = try graph.projectedExpansionSupport(canvasPixelScale:Double(width)/max(1,p.canvasWidth))
        let margin = graph.usesGaussianMatte ? DepthOverscan.maximumGaussianMargin
                    : (dilation == 0 ? 0 : DepthOverscan.allocation(for:dilation))
        let workingBytes = width * height * (recipe.angle > 0 ? 24 : 8)
        guard (0...FilmExposure.pixelLimit * 8).contains(retainedEyeBytes)
        else { throw CompositeMaskGraph.Plan.SurfaceLimit(temporal:true) }
        try graph.checkSurface(width:width,height:height,margin:margin,
            exposureBytes:workingBytes + retainedEyeBytes,stereo:p.camera.multiplane?.stereo != nil)
    }
}

/// Resolved for one pose, shared by the editor, Metal export and SVG playback.
public struct DepthPlanes {
    public struct Plane {
        public let distance: Double
        public let magnification: Double
        public let projection: AffineTransform
        let pinhole: PlaneHomography?
        public let sigma: Double
        let pupilSign: Double
    }
    private let byID: [UUID: Double]
    private let planes: [Double: Plane]
    private let originDistances: [UUID: Double]?
    private let overrides: [UUID: ChildPlaneOrder]
    private let moving: Set<UUID>
    // A moving sheet may cross a static one (or another moving sheet) after
    // frame 0. Reuse the rank stream used for non-static camera ordering.
    var customOrder: Bool { !moving.isEmpty || resolvedLens.trueDistanceSort == true || !overrides.isEmpty }
    var sortsPerPose: Bool { frame != nil || customOrder }

    func originDistance(_ id: UUID) -> Double? { originDistances?[id] }

    /// This key is only for painter order. Projection, near clipping, stereo
    /// registration and defocus must continue to use physical plane depth.
    func orderDistance(_ id: UUID, within group: UUID? = nil) -> Double {
        let mode = group.flatMap { overrides[$0] } ?? (resolvedLens.trueDistanceSort == true ? .distance : .depth)
        switch mode {
        case .authored: return 0 // Every sibling ties, preserving authored order.
        case .distance: if let metres = originDistances?[id] { return metres }
            fallthrough
        case .depth: return abs((byID[id] ?? MultiplaneCamera.reference) - (frame?.eyeZ ?? 0))
        }
    }
    /// Pre-integrated mesh sheets keep geometric depth for ordering and
    /// perspective, but cannot share a second blur pass with flat neighbors.
    private let integrated: Set<UUID>
    public let focus: Double
    let frame: Camera3DFrame?
    let iris: CineIris?

    /// Pose-local lens. Mesh resampling must see the same iris as 2D sheets.
    let resolvedLens: MultiplaneCamera

    init?(project: Project, center: Vec2, time: Double, smart: [SmartProperty:Double] = [:],
          worldTransforms: [UUID:AffineTransform] = [:], heldTime:Double? = nil) {
        guard var lens = project.camera.multiplane, lens.enabled else { return nil }
        for (property,delta) in smart { property.optic?.resolve(delta,at:time,into:&lens) }
        resolvedLens = lens
        let camera = lens.camera3D.flatMap { $0.enabled ? Camera3DFrame(rig: $0, center: center, width: project.canvasWidth, time: time, stereo: lens.stereo) : nil }
        frame = camera
        iris = lens.photoDefocus.flatMap { $0.valid ? $0.iris : nil }
        moving = Set(project.layers.lazy.filter { $0.planeTravel != nil }.map(\.id))
        let distances = project.planeDistances(at:time,heldTime:heldTime)
        byID = distances
        var modes = [UUID:ChildPlaneOrder]()
        for layer in project.layers where layer.isolatedGroup == true {
            modes[layer.id] = layer.childPlaneOrder
        }
        overrides = modes
        if lens.trueDistanceSort == true || modes.values.contains(.distance) {
            // Match the camera registration, not the current focal length or
            // screen zoom. A pan, orbit or stereo eye shift really moves the
            // eye; turning the camera in place does not.
            let units = camera?.metresPerPixel ?? Camera3DFrame.registration(width:project.canvasWidth)
            let eye = camera?.eyeXY ?? (center + Vec2((lens.stereo?.offsetM ?? 0) / units, 0))
            var origins = [UUID:Double]()
            origins.reserveCapacity(project.layers.count)
            for layer in project.layers {
                let origin = (worldTransforms[layer.id] ?? .identity).apply(layer.pivot)
                let delta = (origin - eye) * units
                let dz = (distances[layer.id] ?? MultiplaneCamera.reference) - (camera?.eyeZ ?? 0)
                let distance = hypot(hypot(delta.x,delta.y),dz)
                origins[layer.id] = distance.isFinite ? distance : abs(dz)
            }
            originDistances = origins
        } else {
            originDistances = nil
        }
        var baked = Set<UUID>()
        for layer in project.layers where layer.kind == .switchLayer && layer.meshStage?.projectPupil == true {
            baked.insert(layer.id)
        }
        if !baked.isEmpty {
            let parents = baked
            for l in project.layers where l.kind == .image && l.tags.contains("animuse:mesh-frame") {
                if let id = l.parentID, parents.contains(id) { baked.insert(l.id) }
            }
        }
        integrated = baked
        let focal = lens.focusDistance(at: time)
        focus = focal
        var table: [Double: Plane] = [:]
        for d in distances.values where table[d] == nil {
            let pinhole = camera?.plane(at: d)
            let k = pinhole == nil ? lens.magnification(at: d) : 1
            // Project about the animated world camera centre, not about the layer pivot.
            // Subtracting the common camera afterwards produces true depth-dependent pan.
            // A parallel lens borrows the 60° registration of a neutral 3D camera.
            // Perspective strength controls flat art magnification, not eye spacing.
            let dx = pinhole == nil ? (lens.stereo?.shift(width: project.canvasWidth, depth: d) ?? 0) : 0
            let projection = k == 1 && dx == 0 ? AffineTransform.identity :
                AffineTransform(a: k, b: 0, c: 0, d: k, tx: (1 - k) * center.x + dx, ty: (1 - k) * center.y)
            // Existing blur is per-sheet, not a per-pixel lens simulator.
            let focusDepth = pinhole.map { abs($0.signedDistance) } ?? d
            // Keep the inspector's rack-focus target attached to its stage sheet
            // even as the lens dollies; focus keys live in stage coordinates.
            let focalDepth = camera.map { abs(focal - $0.eyeZ) } ?? focal
            table[d] = Plane(distance: d, magnification: k, projection: projection, pinhole: pinhole,
                             sigma: lens.sigma(at:focusDepth,focusDistance:focalDepth,canvasWidth:project.canvasWidth,time:time),
                             pupilSign: focusDepth < focalDepth ? -1 : 1)
        }
        planes = table
    }

    /// Build sharp projective transforms for one equal-area pupil sample.
    /// The central photo optics and stage remain authored; the ray is not
    /// serialized, and does not use the preview's clamped blur sigma.
    func pupil(_ tap:Vec2, time:Double, canvasWidth:Double, zoom:Double,
               center:Vec2, worldOrigins:() -> [UUID:Vec2]) throws -> Self {
        guard let optics = resolvedLens.photoDefocus, optics.valid, optics.iris != nil,
              tap.x.isFinite, tap.y.isFinite, abs(tap.x) <= 1.5, abs(tap.y) <= 1.5,
              canvasWidth > 0, zoom > 0 else { throw ProjectedPupil.Problem.ray }
        let distance = frame?.focusOnAxis(stage:focus,stereo:resolvedLens.stereo) ?? focus
        let f = optics.focalMM, v = distance*1_000
        guard v > f, v.isFinite else { throw ProjectedPupil.Problem.ray }
        // h (in stage pixels) is the signed CoC coefficient:
        // offset = h * (1 - focusDepth / opticalDepth) * aperturePoint.
        let h = canvasWidth*f*f / (2 * optics.fNumber(at:time) * optics.sensorMM * (v-f))
        // Bound centre shifts and displaced camera centres independently
        // of output resolution. Homogeneous projections are still clipped.
        guard h.isFinite, h*max(abs(tap.x),abs(tap.y))*zoom <= canvasWidth
        else { throw ProjectedPupil.Problem.ray }
        var result = [Double:Plane]()
        for (z,plane) in planes {
            if let frame {
                guard let ray = frame.pupilPlane(at:z,tap:tap,focusDepth:distance,power:h)
                else { throw ProjectedPupil.Problem.ray }
                result[z] = Plane(distance:z,magnification:1,projection:.identity,
                                  pinhole:ray,sigma:0,pupilSign:1)
            } else {
                let delta = tap * (h*(1-distance/z))
                result[z] = Plane(distance:z,magnification:plane.magnification,
                    projection:AffineTransform.translation(delta)*plane.projection,
                    pinhole:nil,sigma:0,pupilSign:1)
            }
        }
        var orderedFromPupil:[UUID:Double]?
        if originDistances != nil {
            let units = frame?.metresPerPixel ?? Camera3DFrame.registration(width:canvasWidth)
            let eye:(position:Vec2,z:Double)
            if let frame {
                eye = frame.pupilEye(tap:tap,focusDepth:distance,power:h)
            } else {
                // Same neutral registration used by the parallel stereo
                // geometry. Off-centre focus shifts the principal point,
                // not the physical distance from this eye to each origin.
                let baseline = resolvedLens.stereo?.offsetM ?? 0
                let transverse = tap*(h*distance*units/MultiplaneCamera.reference)
                eye = (center+(Vec2(baseline,0)+transverse)/units,0)
            }
            orderedFromPupil = [:]
            for (id,point) in worldOrigins() {
                let z = byID[id] ?? MultiplaneCamera.reference
                let delta = (point-eye.position)*units
                let value = hypot(hypot(delta.x,delta.y),z-eye.z)
                guard value.isFinite else { throw ProjectedPupil.Problem.ray }
                orderedFromPupil?[id] = value
            }
            guard orderedFromPupil?.count == originDistances?.count else { throw ProjectedPupil.Problem.ray }
        }
        // Authored order never changes. Z ordering is also unchanged since
        // all supported pupil rays stay on the positive side of all sheets.
        return DepthPlanes(base:self,planes:result,originDistances:orderedFromPupil)
    }

    private init(base:DepthPlanes,planes:[Double:Plane],originDistances:[UUID:Double]?) {
        byID = base.byID; self.planes = planes; self.originDistances = originDistances
        moving = base.moving
        overrides = base.overrides; integrated = base.integrated
        focus = base.focus; frame = base.frame; iris = nil; resolvedLens = base.resolvedLens
    }

    public subscript(id: UUID) -> Plane? {
        guard let distance = byID[id], let plane = planes[distance] else { return nil }
        guard integrated.contains(id) else { return plane }
        return Plane(distance:distance,magnification:plane.magnification,projection:plane.projection,
                     pinhole:plane.pinhole,sigma:0,pupilSign:plane.pupilSign)
    }

    private func samePass(_ lhs: UUID,_ rhs: UUID) -> Bool {
        // Even coplanar siblings can exchange places during a pan. Keep
        // their identities stable across sampled frames and random seeks.
        // Split a travelling sheet even at a tie: the portable player caches
        // its pass layout at frame zero. Keep static rig members together.
        if resolvedLens.trueDistanceSort == true || !overrides.isEmpty ||
            moving.contains(lhs) || moving.contains(rhs) { return lhs == rhs }
        return byID[lhs] == byID[rhs] && integrated.contains(lhs) == integrated.contains(rhs)
    }

    struct Band {
        let range: Range<Int>
        /// Final render-target sigma, not multiplied again by layer transforms.
        let sigma: Double
        var iris: CineIris? = nil
        var pupilSign: Double = 1
        var padding: Int {
            if let iris { return Int(ceil(2*sigma*iris.footprint().support))+2 }
            return Int(ceil(3*sigma))
        }
    }

    /// Mixed folders are separate stacking contexts. Homogeneous folders
    /// stay *inside* a sheet so rig seams, blur and old projects are intact.
    /// No leaf is rendered twice or inherits a second blur from a folder.
    struct Stack {
        struct Part {
            let range: Range<Int>
            let group: Int?     // index into spans for a mixed folder
            let id: UUID        // anchor of the group or first leaf of sheet
            let parent: Int?    // nil for the root stacking context
        }
        let parts: [Part]
        let mixed: Set<Int>
        private let owners: [UUID]
        var sheets: [Part] { parts.filter { $0.group == nil } }

        init(depth:DepthPlanes, order:[Layer], spans:[GroupCompositeEdit.Span]) {
            var mixed = Set<Int>()
            // A child grouping can use a different anchor even if its
            // leaves happen to lie on the outer group's plane.
            for i in spans.indices.reversed() {
                let span = spans[i]
                if order[span.range].contains(where:{ !depth.samePass($0.id,span.layer.id) }) {
                    mixed.insert(i)
                }
                if mixed.contains(i), span.level > 0,
                   let p = spans[..<i].lastIndex(where:{ $0.level == span.level-1 && $0.range.contains(span.range.lowerBound) }) {
                    mixed.insert(p)
                }
            }
            var parts = [Part]()
            let starts = Dictionary(grouping:spans.indices.filter(mixed.contains), by:{ spans[$0].level })
            func append(_ range:Range<Int>, to owner:Int?) {
                var pos = range.lowerBound
                while pos < range.upperBound {
                    let id = order[pos].id
                    var end = pos + 1
                    while end < range.upperBound, depth.samePass(order[end].id,id) { end += 1 }
                    parts.append(Part(range:pos..<end, group:nil, id:id, parent:owner))
                    pos = end
                }
            }
            func collect(_ range:Range<Int>, level:Int, owner:Int?) {
                var pos = range.lowerBound
                for i in starts[level] ?? [] where range.contains(spans[i].range.lowerBound) {
                    let s = spans[i]
                    append(pos..<s.range.lowerBound, to:owner)
                    parts.append(Part(range:s.range, group:i, id:s.layer.id, parent:owner))
                    collect(s.range, level:level+1, owner:i)
                    pos = s.range.upperBound
                }
                append(pos..<range.upperBound, to:owner)
            }
            collect(order.indices, level:0, owner:nil)
            owners = spans.map { $0.layer.id }
            self.mixed = mixed; self.parts = parts
        }

        /// Per-part ranks can be shared by native scopes and the HTML
        /// compositor. The player applies them only among actual siblings.
        func ranked(_ indices: [Int], in depth: DepthPlanes) -> [Int] {
            guard depth.sortsPerPose else { return indices }
            func key(_ part: Part) -> Double {
                depth.orderDistance(part.id, within:part.parent.map { owners[$0] })
            }
            return indices.sorted {
                let a = key(parts[$0]), b = key(parts[$1])
                return a == b ? $0 < $1 : a > b
            }
        }

        func ordered(in depth:DepthPlanes, parent:Int?) -> [Part] {
            let local = parts.indices.filter { parts[$0].parent == parent }
            return ranked(local,in:depth).map { parts[$0] }
        }

        func flattened(in depth:DepthPlanes, parent:Int? = nil) -> [Range<Int>] {
            ordered(in:depth,parent:parent).flatMap { item -> [Range<Int>] in
                if let group = item.group { return flattened(in:depth,parent:group) }
                return [item.range]
            }
        }
    }

    func band(_ part:Stack.Part, pixelScale:Double) -> Band {
        let scale = pixelScale.isFinite ? abs(pixelScale) : 1
        let sigma = part.group != nil ? 0 : min(DepthOverscan.maximumGaussianSigma,scale * (self[part.id]?.sigma ?? 0))
        return Band(range:part.range,sigma:sigma < 0.25 ? 0 : sigma,
                    iris:iris,pupilSign:self[part.id]?.pupilSign ?? 1)
    }

    /// Skip hidden shot plates. Out-of-focus passes are bounded for very large zooms.
    func bands(in ordered: [Layer], pixelScale: Double, visible: (Layer) -> Bool) -> [Band] {
        let scale = pixelScale.isFinite ? abs(pixelScale) : 1
        var spans = ranges(in: ordered)
        // When the orbit crosses a sheet the back-facing rays see reverse Z
        // order. Opposite half-spaces cannot overlap along any positive ray.
        if sortsPerPose {
            spans.sort {
                let a = orderDistance(ordered[$0.lowerBound].id)
                let b = orderDistance(ordered[$1.lowerBound].id)
                return a == b ? $0.lowerBound < $1.lowerBound : a > b
            }
        }
        return spans.compactMap { range in
            guard ordered[range].contains(where: visible) else { return nil }
            let sigma = min(DepthOverscan.maximumGaussianSigma, scale * (self[ordered[range.lowerBound].id]?.sigma ?? 0))
            return Band(range: range, sigma: sigma < 0.25 ? 0 : sigma, iris: iris,
                        pupilSign: self[ordered[range.lowerBound].id]?.pupilSign ?? 1)
        }
    }

    /// A plane is composited as a single premultiplied image, not one blur per
    /// cutout: doing the latter would reveal seams at joints of a rig.
    func ranges(in ordered: [Layer]) -> [Range<Int>] {
        var ranges: [Range<Int>] = []
        var first = 0
        while first < ordered.count {
            let id = ordered[first].id
            var end = first + 1
            while end < ordered.count, samePass(ordered[end].id,id) { end += 1 }
            ranges.append(first..<end)
            first = end
        }
        return ranges
    }
}

extension Project {
    /// Nil inherits the closest explicitly placed ancestor. Never add the parent's
    /// distance twice. Malformed cycles and dangling parents fall back to the stage.
    func planeDistances(at time:Double = 0, heldTime:Double? = nil) -> [UUID: Double] {
        var index: [UUID: Int] = [:]
        for (i, layer) in layers.enumerated() where index[layer.id] == nil { index[layer.id] = i }
        var resolved: [UUID: Double] = [:]
        for layer in layers where resolved[layer.id] == nil {
            var id: UUID? = layer.id
            var seen = Set<UUID>()
            var distance = MultiplaneCamera.reference
            while let current = id, let i = index[current], seen.insert(current).inserted {
                if let known = resolved[current] { distance = known; break }
                let row = layers[i]
                let sample = row.holdLocalShutter == true ? (heldTime ?? time) : time
                if let value = row.planeTravel?.value(at:sample) ?? row.planeDistance {
                    distance = MultiplaneCamera.distance(value); break
                }
                id = layers[i].parentID
            }
            for member in seen { resolved[member] = distance }
        }
        return resolved
    }

    public func planeDistance(for id: UUID) -> Double {
        planeDistance(for:id,at:0)
    }

    public func planeDistance(for id:UUID, at time:Double) -> Double {
        planeDistances(at:time)[id] ?? MultiplaneCamera.reference
    }

    /// Artist stacking order remains editable and is the exact tiebreaker inside each plane.
    /// The default path does not even allocate a depth table.
    public var renderOrder: [Layer] {
        guard let sorted = try? MemberMask.resolve(sortedLayers) else { return [] }
        // Per-pose sorting starts with authored order, so ties between
        // origins at different Z coordinates never acquire a Z tiebreaker.
        guard let lens = camera.multiplane, lens.enabled, lens.trueDistanceSort != true,
              !sorted.contains(where: { $0.planeTravel != nil ||
                  ($0.isolatedGroup == true && $0.childPlaneOrder != nil) }) else {
            return GroupCompositeEdit.arranged(sorted)
        }
        let z = planeDistances()
        // Sort containers and leaves before expanding the hierarchy. A
        // folder competes with its own siblings at its anchor distance;
        // children compete with each other, never with outside siblings.
        let ordered = sorted.enumerated().sorted { lhs, rhs in
            let a = z[lhs.element.id] ?? MultiplaneCamera.reference
            let b = z[rhs.element.id] ?? MultiplaneCamera.reference
            return a == b ? lhs.offset < rhs.offset : a > b
        }.map { $0.element }
        return GroupCompositeEdit.arranged(ordered)
    }
}

/// A reversible, piecewise-linear parallel-sheet move. No new LayerProperty case:
/// these keys are a separate channel, never part of a transform/action paste.
/// In particular, removing the move restores inheritance, not a baked 10 m.
enum PlaneTravelEdit {
    static let limit = 32
    // The complete seconds + metres + evaluated sample arrays remain
    // inspectable together under the Agent's 2 KiB receipt limit.
    static let keyLimit = 16
    enum StopChange { case insert(Double), update(Double), remove }
    enum Problem: LocalizedError {
        case target, window, distance, existing, missing, disabled, invalid, mask
        case anchor, occupied, unknown, capacity, unchanged, minimum
        var errorDescription: String? {
            switch self {
            case .mask: return "图层纵深移动暂不与原始、组内或合成蒙版混用。请先移除纵深移动或蒙版。"
            case .target: return "纵深移动仅支持本机独立的顶层矢量、图片或文字。请先解除绑定、引用、蒙版或专用轨。"
            case .window: return "使用片内从 0 开始且严格递增的首尾帧号。"
            case .distance: return "终点须为 2–100 米，不能和起点相同。"
            case .existing: return "每层只保留一段纵深移动。请先移除原段，不会覆盖现有关键帧。"
            case .missing: return "该层没有可移除的纵深移动。"
            case .disabled: return "请先开启多平面，再写图层纵深。"
            case .invalid: return "纵深移动每层 2–16 个线性距离键，最多 32 层；至少要有一段移动。"
            case .anchor: return "首键保留原距离，只能在它之后编辑纵深键。"
            case .occupied: return "这里已有纵深键或太接近已有键，不会自动覆盖。"
            case .unknown: return "该帧上没有纵深键，不会改动相邻帧。"
            case .capacity: return "每层最多 16 个纵深键。"
            case .unchanged: return "纵深键距离未变化。"
            case .minimum: return "请保留至少两个纵深键，或明确移除整条纵深轨。"
            }
        }
    }

    static func canHost(_ row:Layer, in p:Project) -> Bool {
        guard row.parentID == nil, row.childIDs.isEmpty, row.boundBoneIDs.isEmpty,
              row.kind == .vector || row.kind == .image || row.kind == .text,
              row.stageLane == nil, row.mediaSamples == nil, row.sourceSample == nil,
              row.meshStage == nil, row.externalMedia == nil, row.psdBinding == nil, row.psdArchive == nil,
              row.jointPatch == nil, row.maskStencils.isEmpty, row.memberMask == nil,
              row.pathFollow == nil, row.warpCage == nil, row.curvers == nil,
              row.smartShapes == nil, row.smartChannels == nil, !row.hasPointRig,
              row.weightOverrides == nil, row.pinOverlayCount == nil, !row.hasPoseOffsets,
              p.localLayerReferences[row.id] == nil,
              !p.localLayerReferences.values.contains(where:{ $0.source == row.id }),
              !p.linkedSceneList.contains(where:{ $0.groupID == row.id || $0.layers.values.contains(row.id) })
        else { return false }
        return !p.layers.contains { other in
            other.parentID == row.id || other.jointPatch?.source == row.id ||
                other.maskStencils.contains(where:{ $0.source == row.id })
        }
    }

    static func validate(in p:Project) throws {
        var count = 0
        for row in p.layers {
            guard let track = row.planeTravel else { continue }
            if count == 0 && p.layers.contains(where: {
                !$0.maskStencils.isEmpty || $0.memberMask != nil || $0.jointPatch != nil
            }) { throw Problem.mask }
            count += 1
            guard count <= limit, (2...keyLimit).contains(track.keys.count),
                  Set(track.keys.map(\.id)).count == track.keys.count,
                  zip(track.keys,track.keys.dropFirst()).allSatisfy({ pair in
                      pair.1.time - pair.0.time > 1e-8
                  }),
                  !track.isDiscrete, !track.isMuted, track.modifier == nil, track.noiseClockOffset == nil,
                  let first = track.keys.first, let last = track.keys.last,
                  first.time >= 0, last.time < 1_000_000,
                  first.value == (row.planeDistance ?? MultiplaneCamera.reference),
                  first.value == track.defaultValue,
                  track.keys.contains(where:{ abs($0.value-first.value) > 1e-7 }),
                  track.keys.allSatisfy({ k in
                      MultiplaneCamera.range.contains(k.value) && k.easing == .linear &&
                          k.motion == nil && k.curveWindow == nil && k.cp1 == nil && k.cp2 == nil
                  }) else { throw Problem.invalid }
            guard canHost(row,in:p) else { throw Problem.target }
        }
    }

    /// Integer frame addresses are converted once, via the rational project
    /// clock. Temporal exposure rays interpolate *seconds*, not rounded frames.
    @discardableResult
    static func write(_ id:UUID, first:Int, last:Int, destination:Double, in p:inout Project) throws -> Track {
        guard p.camera.multiplane?.enabled == true else { throw Problem.disabled }
        guard let index = p.layerIndex(id), canHost(p.layers[index],in:p) else { throw Problem.target }
        guard p.layers[index].planeTravel == nil else { throw Problem.existing }
        let clock = p.frameClock
        guard let n = clock.count(seconds:p.duration), first >= 0, first < last, last < n else { throw Problem.window }
        let base = p.layers[index].planeDistance ?? MultiplaneCamera.reference
        guard MultiplaneCamera.range.contains(base), MultiplaneCamera.range.contains(destination),
              abs(base-destination) > 1e-7 else { throw Problem.distance }
        let stops = [Keyframe(time:clock.seconds(first),value:base,easing:.linear),
                     Keyframe(time:clock.seconds(last),value:destination,easing:.linear)]
        let track = Track(defaultValue:base,keys:stops)
        var draft = p
        draft.layers[index].planeTravel = track
        try GroupCompositeEdit.validate(draft)
        p = draft
        return track
    }

    /// No upsert: changing a value preserves the key's ID, and inserting
    /// never retargets an off-grid key left by a retime or rate change.
    @discardableResult
    static func edit(_ id:UUID, frame:Int, change:StopChange, in p:inout Project) throws -> Track {
        guard p.camera.multiplane?.enabled == true else { throw Problem.disabled }
        guard let i = p.layerIndex(id), var z = p.layers[i].planeTravel,
              let first = z.keys.first else { throw Problem.missing }
        guard let n = p.frameClock.count(seconds:p.duration), (0..<n).contains(frame) else { throw Problem.window }
        let t = p.frameClock.seconds(frame)
        guard t > first.time else { throw Problem.anchor }
        let index = z.keys.firstIndex { $0.time == t }
        switch change {
        case .insert(let value):
            guard MultiplaneCamera.range.contains(value) else { throw Problem.distance }
            guard z.keys.count < keyLimit else { throw Problem.capacity }
            guard !z.keys.contains(where:{ abs($0.time-t) <= 1e-8 }) else { throw Problem.occupied }
            let at = z.keys.firstIndex { $0.time > t } ?? z.keys.count
            z.keys.insert(Keyframe(time:t,value:value,easing:.linear),at:at)
        case .update(let value):
            guard MultiplaneCamera.range.contains(value) else { throw Problem.distance }
            guard let index else { throw Problem.unknown }
            guard abs(z.keys[index].value-value) > 1e-7 else { throw Problem.unchanged }
            z.keys[index].value = value
        case .remove:
            guard let index else { throw Problem.unknown }
            guard z.keys.count > 2 else { throw Problem.minimum }
            z.keys.remove(at:index)
        }
        var draft = p
        draft.layers[i].planeTravel = z
        try GroupCompositeEdit.validate(draft)
        p = draft
        return z
    }

    /// A variable-rate interval can introduce a bend within a depth
    /// segment. Split at both boundaries *in source time* before remapping.
    /// Keep each original key identity, including exact-boundary keys.
    static func splitForRetime(_ z:Track, from:Double, to:Double, map:(Double)->Double) -> Track? {
        guard let first = z.keys.first, let last = z.keys.last else { return nil }
        var result = z
        for t in [from,to] where first.time < t && t < last.time {
            guard !z.keys.contains(where:{ $0.time == t }) else { continue }
            guard result.keys.count < keyLimit, let at = result.keys.firstIndex(where:{ $0.time > t })
            else { return nil }
            result.keys.insert(Keyframe(time:t,value:z.value(at:t),easing:.linear),at:at)
        }
        var previous = -1.0
        for k in result.keys {
            let time = map(k.time)
            guard time >= 0, time < 1_000_000, time-previous > 1e-8 else { return nil }
            previous = time
        }
        return result
    }

    static func remove(_ id:UUID, in p:inout Project) throws {
        guard let i = p.layerIndex(id), p.layers[i].planeTravel != nil else { throw Problem.missing }
        guard canHost(p.layers[i],in:p) else { throw Problem.target }
        var draft = p
        draft.layers[i].planeTravel = nil
        try GroupCompositeEdit.validate(draft)
        p = draft
    }
}

/// Property-inspector commands are also testable without SwiftUI. No key is made by
/// a static adjustment; once the first diamond is set, later adjustments auto-key.
enum MultiplaneEdit {
    case enable(Bool)
    case sortByDistance(Bool)
    case sortChildren(UUID, ChildPlaneOrder?)
    case place(UUID, Double?)
    case aperture(Double)
    case perspective(Double)
    case focus(Double)
    case toggleKey
    case pull(UUID)

    static func key(in lens: MultiplaneCamera, at time: Double) -> Keyframe? {
        lens.focus.key(at: time, tolerance: 1e-7)
    }

    /// The ordinary slider edits the base. Targeted commands ("focus this
    /// sheet" and rack focus) promise a resolved stage distance instead.
    /// Solve that inverse BEFORE modifying keys; never clamp an unreachable
    /// target into a different, apparently successful focus distance.
    static func focusOffset(in p: Project, at t: Double, rotations: [UUID:Double]? = nil) -> Double {
        guard let tracks = p.camera.smartChannels, tracks.contains(where: { $0.property == .cameraFocus }) else { return 0 }
        let solved = rotations ?? Pose(project:p,time:t).dialRotations
        return SmartChannelTrack.sample(tracks,rotations:solved)[.cameraFocus] ?? 0
    }

    static func focusBase(_ target: Double, offset: Double) -> Double? {
        guard target.isFinite, offset.isFinite, MultiplaneCamera.range.contains(target) else { return nil }
        let value = MultiplaneCamera.distance(target-offset)
        return abs(MultiplaneCamera.distance(value+offset)-target) < 1e-7 ? value : nil
    }

    /// Never overwrite an upcoming editorial key. Leave one frame before it,
    /// or decline the shortcut if there is no room for a move.
    static func pullEnd(in project: Project, at time: Double, to distance: Double, layer id:UUID? = nil) -> Double? {
        guard let lens = project.camera.multiplane, lens.enabled,
              time.isFinite, time >= 0, time < project.duration,
              !lens.focus.isMuted, !lens.focus.isDiscrete, lens.focus.modifier == nil else { return nil }
        let current = MultiplaneCamera.distance(lens.focusDistance(at:time) + focusOffset(in:project,at:time))
        let frame = 1 / max(1,project.frameRate)
        var end = min(project.duration, time + 1)
        if let next = lens.focus.keys.first(where: { $0.time > time + 1e-7 }) {
            end = min(end, next.time - frame)
        }
        let target = id.map { project.planeDistance(for:$0,at:end) } ?? distance
        guard abs(current-target) > 1e-6, end-time >= 2 * frame - 1e-7,
              focusBase(target,offset:focusOffset(in:project,at:end)) != nil else { return nil }
        return end
    }

    func apply(to project: inout Project, at time: Double) {
        let old = project
        var lens = project.camera.multiplane ?? MultiplaneCamera()
        let t = min(max(0, time.isFinite ? time : 0), project.duration)
        func putKey(_ value: Double, time: Double, track: inout Track) {
            if let current = track.key(at: time, tolerance: 1e-7) {
                track.update(id: current.id, value: value)
            } else {
                let index = track.keys.firstIndex { $0.time > time } ?? track.keys.endIndex
                track.keys.insert(Keyframe(time: time, value: value), at: index)
            }
        }
        switch self {
        case .enable(let on):
            lens.enabled = on
        case .sortByDistance(let on):
            lens.trueDistanceSort = on ? true : nil
        case let .sortChildren(id, mode):
            guard let index = project.layerIndex(id),
                  ChildPlaneOrder.editable(project.layers[index], in:project) else { return }
            project.layers[index].childPlaneOrder = mode
        case .place(let id, let value):
            guard let i = project.layerIndex(id), project.layers[i].planeTravel == nil else { return }
            project.layers[i].planeDistance = value.map(MultiplaneCamera.distance)
        case .aperture(let value):
            lens.aperture = MultiplaneCamera.safeAperture(value)
        case .perspective(let value):
            lens.perspective = MultiplaneCamera.safePerspective(value)
        case .focus(let value):
            let d = MultiplaneCamera.distance(value)
            if lens.focus.isEmpty { lens.focus.defaultValue = d }
            else { putKey(d, time: t, track: &lens.focus) }
        case .toggleKey:
            if let key = Self.key(in: lens, at: t) {
                lens.focus.remove(id: key.id)
                if lens.focus.isEmpty { lens.focus.defaultValue = MultiplaneCamera.distance(key.value) }
            } else {
                let d = lens.focusDistance(at: t)
                putKey(d, time: t, track: &lens.focus)
            }
        case .pull(let id):
            guard project.layer(id) != nil else { return }
            let d = project.planeDistance(for:id,at:t)
            guard let end = Self.pullEnd(in:project,at:t,to:d,layer:id),
                  let target = Self.focusBase(project.planeDistance(for:id,at:end),
                                              offset:Self.focusOffset(in:project,at:end)) else { return }
            let current = lens.focusDistance(at: t)
            putKey(current, time: t, track: &lens.focus)
            putKey(target, time: end, track: &lens.focus)
        }
        project.camera.multiplane = lens
        if (try? GroupCompositeEdit.validate(project)) == nil { project = old }
    }
}


// MARK: - Off-axis world camera for parallel sheets
//
// All axes are in metres: X right, Y down, Z into the scene. Legacy registration is
// exactly one canvas width across a 60° lens at ten metres. Changing the FOV changes
// the focal length, not the units. The old screen-space zoom is applied afterwards.
struct Camera3D: Codable, Hashable {
    var enabled = true
    var yaw = Track(), pitch = Track(), roll = Track()
    var orbitYaw = Track(), orbitPitch = Track(), dolly = Track()
    var fov = Track(defaultValue: 60)

    typealias Channel = Camera3DEdit.Channel
    func track(_ channel: Channel) -> Track { self[keyPath: channel.path] }
    var animated: Bool { Channel.allCases.contains { !track($0).isEmpty } }
    mutating func editTracks(_ body: (inout Track) -> Void) {
        for c in Channel.allCases { body(&self[keyPath: c.path]) }
    }
    func sample(_ channel: Channel, at time: Double) -> Double {
        let v = track(channel).value(at: time)
        return v.isFinite ? max(channel.range.lowerBound, min(channel.range.upperBound, v)) : channel.initial
    }
    func validate() throws {
        var count = 0, seen = Set<UUID>()
        for channel in Channel.allCases {
            let t = track(channel)
            count += t.keys.count
            guard count <= 32_768, !t.isDiscrete, t.modifier == nil, channel.range.contains(t.defaultValue)
            else { throw Camera3DEdit.Problem.invalid }
            var last = -1.0
            for k in t.keys {
                guard k.time >= 0, k.time < 1_000_000, k.time > last + 1e-8, channel.range.contains(k.value),
                      seen.insert(k.id).inserted else { throw Camera3DEdit.Problem.invalid }
                for p in [k.cp1, k.cp2].compactMap({ $0 }) {
                    guard (0...1).contains(p.x), (-16...16).contains(p.y) else { throw Camera3DEdit.Problem.invalid }
                }
                if let w = k.curveWindow {
                    guard w.x >= 0, w.y <= 1, w.x < w.y else { throw Camera3DEdit.Problem.invalid }
                }
                last = k.time
            }
        }
    }
}

enum Camera3DEdit {
    enum Channel: String, CaseIterable, Identifiable {
        case yaw, pitch, roll, orbitYaw, orbitPitch, dolly, fov
        var id: String { rawValue }
        var title: String {
            switch self {
            case .yaw: return "偏航"
            case .pitch: return "俯仰"
            case .roll: return "滚转"
            case .orbitYaw: return "水平环绕"
            case .orbitPitch: return "垂直环绕"
            case .dolly: return "推轨"
            case .fov: return "水平视角"
            }
        }
        var range: ClosedRange<Double> {
            switch self {
            case .yaw: return -65...65
            case .pitch: return -60...60
            case .roll: return -720...720
            case .orbitYaw: return -70...70
            case .orbitPitch: return -55...55
            case .dolly: return -80...1.75
            case .fov: return 15...125
            }
        }
        var initial: Double { self == .fov ? 60 : 0 }
        var path: WritableKeyPath<Camera3D,Track> {
            switch self {
            case .yaw: return \.yaw
            case .pitch: return \.pitch
            case .roll: return \.roll
            case .orbitYaw: return \.orbitYaw
            case .orbitPitch: return \.orbitPitch
            case .dolly: return \.dolly
            case .fov: return \.fov
            }
        }
    }
    enum Problem: LocalizedError {
        case invalid, missing
        var errorDescription: String? {
            switch self {
            case .invalid: return "三维镜头参数、时间或关键帧不正确。"
            case .missing: return "当前没有可移除的镜头关键帧。"
            }
        }
    }
    case enable(Bool), key(Channel,Double), easing(Channel,Easing), remove(Channel), reset
    func apply(to p: inout Project, at time: Double) throws {
        guard time.isFinite, time >= 0, time <= p.duration, time < 1_000_000 else { throw Problem.invalid }
        var lens = p.camera.multiplane ?? MultiplaneCamera(enabled: true, aperture: 0, perspective: 0)
        var rig = lens.camera3D ?? Camera3D()
        func commit(_ value:MultiplaneCamera) throws {
            var draft = p
            draft.camera.multiplane = value
            try GroupCompositeEdit.validate(draft)
            p = draft
        }
        switch self {
        case .enable(let on):
            if !on, lens.camera3D == nil { return }
            if on { lens.enabled = true }
            rig.enabled = on
        case .key(let channel, let value):
            guard channel.range.contains(value) else { throw Problem.invalid }
            var t = rig.track(channel)
            if let k = t.key(at: time, tolerance: 1e-7) {
                t.update(id: k.id, value: value)
            } else {
                let slot = t.keys.firstIndex { $0.time > time } ?? t.keys.count
                t.keys.insert(Keyframe(time: time, value: value), at: slot)
            }
            rig[keyPath: channel.path] = t
            lens.enabled = true
            rig.enabled = true
        case .easing(let channel, let easing):
            guard let key = rig.track(channel).key(at: time, tolerance: 1e-7) else { throw Problem.missing }
            rig[keyPath: channel.path].update(id: key.id, easing: easing)
        case .remove(let channel):
            guard let key = rig.track(channel).key(at: time, tolerance: 1e-7) else { throw Problem.missing }
            rig[keyPath: channel.path].remove(id: key.id)
        case .reset:
            if lens.camera3D == nil { return }
            lens.camera3D = nil
            try commit(lens)
            return
        }
        try rig.validate()
        lens.camera3D = rig
        try commit(lens)
    }
}

// The matrix stores projected X, projected Y, and optical depth W (metres).
// Orthographic view and zoom multiply the first two homogeneous rows. Never
// divide vertices early: Metal clips against the near plane and interpolates UVs.
struct PlaneHomography: Hashable {
    static let near = 0.01
    let x, y, w: SIMD3<Double>
    let signedDistance: Double
    let eye: Vec2
    var edgeOn: Bool { abs(signedDistance) < Self.near }
    func screen(_ p: Vec2) -> Vec2? {
        let z = w.x * p.x + w.y * p.y + w.z
        guard !edgeOn, z >= Self.near else { return nil }
        return Vec2((x.x * p.x + x.y * p.y + x.z) / z,
                    (y.x * p.x + y.y * p.y + y.z) / z)
    }

    /// Recover a point on a specific depth plane from a projected canvas position.
    func unproject(_ p: Vec2) -> Vec2? {
        guard !edgeOn else { return nil }
        let a = x - w * p.x, b = y - w * p.y
        let den = a.x * b.y - a.y * b.x
        guard abs(den) > 1e-14 && den.isFinite else { return nil }
        let q = Vec2((a.y * b.z - a.z * b.y) / den, (a.z * b.x - a.x * b.z) / den)
        return screen(q) == nil ? nil : q
    }

    /// Ray-plane intersection between parallel sheets is itself affine. This
    /// keeps *moving masks at a different Z* aligned in both Metal and SVG.
    func onto(_ target: PlaneHomography) -> AffineTransform? {
        guard !edgeOn, !target.edgeOn, signedDistance * target.signedDistance > 0 else { return nil }
        let scale = target.signedDistance / signedDistance
        return AffineTransform(a: scale, b: 0, c: 0, d: scale,
                               tx: (1 - scale) * eye.x, ty: (1 - scale) * eye.y)
    }

    /// Homogeneous columns sent to Metal, kept portable for direct verification.
    /// clip.z = eyeDepth - near; clip.w = eyeDepth. Converted floats must not
    /// round clip.z past clip.w. The Z column is unused by the flat layer mesh.
    var columns: (SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>) {
        (SIMD4(Float(x.x),Float(y.x),Float(w.x),Float(w.x)),
         SIMD4(Float(x.y),Float(y.y),Float(w.y),Float(w.y)),
         SIMD4(0,0,1,0),
         SIMD4(Float(x.z),Float(y.z),Float(w.z-Self.near),Float(w.z)))
    }

    var html: [Double] { [x.x,y.x,w.x,x.y,y.y,w.y,x.z,y.z,w.z, signedDistance] }
}

struct Camera3DFrame {
    let eyeZ: Double
    let eyeXY: Vec2
    let center: Vec2
    let focalPixels: Double
    let pitch: Double
    let yaw: Double
    let metresPerPixel: Double
    private let right, down, forward: SIMD3<Double>
    private let principalShift: Double

    static func registration(width: Double) -> Double {
        2 * MultiplaneCamera.reference * tan(Double.pi / 6) / max(1, width)
    }

    init(rig: Camera3D, center: Vec2, width: Double, time: Double, stereo: StereoSettings? = nil) {
        let orbitX = rig.sample(.orbitYaw, at: time) * Angle.deg2rad
        let orbitY = rig.sample(.orbitPitch, at: time) * Angle.deg2rad
        let radius = MultiplaneCamera.reference - rig.sample(.dolly, at: time)
        let metres = Self.registration(width:width)
        self.metresPerPixel = metres
        self.center = center
        self.focalPixels = max(1, width) * 0.5 / tan(rig.sample(.fov, at: time) * Double.pi / 360)
        let a = orbitX + rig.sample(.yaw, at: time) * Angle.deg2rad
        let b = orbitY + rig.sample(.pitch, at: time) * Angle.deg2rad
        let roll = rig.sample(.roll, at: time) * Angle.deg2rad
        yaw = a; pitch = b
        let u = SIMD3(cos(a), 0, -sin(a))
        let v = SIMD3(-sin(a)*sin(b), cos(b), -cos(a)*sin(b))
        right = u * cos(roll) + v * sin(roll)
        down = v * cos(roll) - u * sin(roll)
        forward = SIMD3(sin(a)*cos(b),sin(b),cos(a)*cos(b))
        // Move along the *rolled optical right* vector, never the world X
        // axis. Off-axis frusta meet at convergenceM without toe-in or vertical
        // disparity. The eye position is also used to align cross-Z masks.
        let offset = stereo?.offsetM ?? 0
        let base = center - Vec2(sin(orbitX)*cos(orbitY), sin(orbitY)) * (radius / metres)
        self.eyeXY = base + Vec2(right.x, right.y) * (offset / metres)
        self.eyeZ = MultiplaneCamera.reference - radius * cos(orbitX) * cos(orbitY) + right.z * offset
        self.principalShift = offset == 0 ? 0 : offset * focalPixels / (stereo?.convergenceM ?? 10)
    }
    /// The focal plane is perpendicular to the optics and crosses the
    /// centre camera's axis at the requested stage Z. Both stereo eyes
    /// share it: moving in rolled right/down is transverse, not refocusing.
    func focusOnAxis(stage:Double,stereo:StereoSettings?) -> Double {
        (stage - (eyeZ - right.z*(stereo?.offsetM ?? 0))) / forward.z
    }

    func pupilEye(tap:Vec2,focusDepth:Double,power:Double) -> (position:Vec2,z:Double) {
        let shift = tap*(power*focusDepth/focalPixels)
        let world = right*shift.x + down*shift.y
        return (eyeXY+Vec2(world.x,world.y)/metresPerPixel,eyeZ+world.z)
    }

    func pupilPlane(at depth:Double,tap:Vec2,focusDepth:Double,power:Double) -> PlaneHomography? {
        let pin = plane(at:depth)
        let eye = pupilEye(tap:tap,focusDepth:focusDepth,power:power)
        let z = depth-eye.z
        // This first scope covers sheets on the forward side of every
        // sampled eye. Do not reuse centre ordering through a crossing.
        guard z > 2*PlaneHomography.near else { return nil }
        var x = pin.x + pin.w*(power*tap.x), y = pin.y + pin.w*(power*tap.y)
        x.z -= power*tap.x*focusDepth; y.z -= power*tap.y*focusDepth
        return PlaneHomography(x:x,y:y,w:pin.w,signedDistance:z,eye:eye.position)
    }

    func plane(at depth: Double) -> PlaneHomography {
        let z = depth - eyeZ
        func line(_ axis: SIMD3<Double>) -> SIMD3<Double> {
            let a = metresPerPixel * axis.x, b = metresPerPixel * axis.y
            return SIMD3(a, b, z * axis.z - a * eyeXY.x - b * eyeXY.y)
        }
        let w = line(forward)
        let x = line(right) * focalPixels + w * (center.x + principalShift)
        let y = line(down) * focalPixels + w * center.y
        return PlaneHomography(x: x, y: y, w: w, signedDistance: z, eye: eyeXY)
    }
}

extension Project {
    var isPerspectiveCamera: Bool {
        camera.multiplane?.enabled == true && camera.multiplane?.camera3D?.enabled == true
    }
}

extension Pose {
    /// A canvas tap chooses the foremost visible projected drawing by its posed
    /// rectangular bounds. Coordinates here have already undone editor zoom/pan.
    func perspectiveLayer(at point: Vec2, in project: Project) -> UUID? {
        guard let depth = depthPlanes, depth.frame != nil else { return nil }
        let ordered = project.renderOrder
        guard let spans = try? GroupCompositeEdit.spans(project,order:ordered) else { return nil }
        let stack = DepthPlanes.Stack(depth:depth,order:ordered,spans:spans)
        for range in stack.flattened(in:depth).reversed() {
            guard let pin = depth[ordered[range.lowerBound].id]?.pinhole,
                  let world = pin.unproject(point) else { continue }
            for index in range.reversed() {
                let layer = ordered[index]
                guard isVisible(layer) else { continue }
                let m = layerTransform[layer.id] ?? .identity
                let bounds = layer.posedDrawingBounds(self)
                guard abs(m.a * m.d - m.b * m.c) > 1e-12, bounds.contains(m.inverted.apply(world)) else { continue }
                let masked = [layer] + spans.filter { $0.range.contains(index) }.map(\.layer)
                let outside = masked.contains { item in
                    if !item.visible { return true }
                    guard item.maskLayerID != nil else { return false }
                    // A live isolated matte does not cover its whole bound.
                    // Use the Layers panel for such projected recipients
                    // until alpha-aware canvas picking is available.
                    if item.maskStencils.contains(where:{ $0.composited == true }) { return true }
                    // This is still bounds-based picking, not a GPU alpha readback.
                    let hit = MaskStencil.coverage(item.maskStencils,at:point,pixelStep:1/max(0.01,camera.zoom)) { id,sample in
                        guard let mask = layerAt(id), let q = depth[id]?.pinhole?.unproject(sample) else { return 0 }
                        var m = layerTransform[id] ?? .identity
                        if mask.kind == .image, let bone = mask.boundBoneIDs.first { m = m * skinMatrix(forBone: bone) }
                        return mask.posedDrawingBounds(self).contains(m.inverted.apply(q)) ? (stencilOpacity[id] ?? 1) : 0
                    }
                    return hit <= 0.001
                }
                if !outside { return layer.id }
            }
        }
        return nil
    }
}

// MARK: - Stereoscopic camera

enum StereoLayout: String, Codable, CaseIterable, Identifiable {
    case pair, sideBySide, topBottom, anaglyph, rows, columns, checker
    var id: String { rawValue }
    var title: String {
        switch self {
        case .pair: return "独立左右眼"
        case .sideBySide: return "左右并排"
        case .topBottom: return "上下排列"
        case .anaglyph: return "红青立体"
        case .rows: return "逐行交错"
        case .columns: return "逐列交错"
        case .checker: return "棋盘交错"
        }
    }
}

enum StereoEye: Int, Hashable { case left = -1, center = 0, right = 1 }

struct StereoSettings: Hashable, Codable {
    var baselineMM = 64.0
    var convergenceM = 10.0
    var layout: StereoLayout = .pair
    var swapEyes = false
    // A readback pass cannot accidentally leave the project in one eye.
    fileprivate var eye: StereoEye = .center
    enum CodingKeys: String, CodingKey { case baselineMM, convergenceM, layout, swapEyes }

    enum Problem: LocalizedError {
        case invalid, unavailable
        var errorDescription: String? {
            switch self {
            case .invalid: return "立体眼距应为 0–400 毫米，零视差距离应为 2–100 米。"
            case .unavailable: return "请先启用多平面并设置立体摄影机。"
            }
        }
    }

    func validate() throws {
        guard (0...400).contains(baselineMM), (2...100).contains(convergenceM) else { throw Problem.invalid }
    }

    var offsetM: Double {
        guard eye != .center, (0...400).contains(baselineMM), (2...100).contains(convergenceM) else { return 0 }
        return Double(eye.rawValue) * (swapEyes ? -1 : 1) * baselineMM / 2_000
    }

    func shift(width: Double, depth: Double) -> Double {
        guard offsetM != 0 else { return 0 }
        let focal = max(1, width) * 0.5 / tan(Double.pi / 6)
        return focal * offsetM * (1 / convergenceM - 1 / MultiplaneCamera.distance(depth))
    }

    var edit: StereoEdit { .set(baselineMM: baselineMM, convergenceM: convergenceM, layout: layout, swapEyes: swapEyes) }
}

enum StereoEdit {
    case set(baselineMM: Double, convergenceM: Double, layout: StereoLayout, swapEyes: Bool), clear

    func apply(to project: inout Project) throws {
        switch self {
        case let .set(b, c, layout, swap):
            let settings = StereoSettings(baselineMM: b, convergenceM: c, layout: layout, swapEyes: swap)
            try settings.validate()
            var lens = project.camera.multiplane ?? MultiplaneCamera(aperture: 0, perspective: 0)
            lens.enabled = true
            lens.stereo = settings
            // Legacy flat projects gain a lens here too. Validate on a copy
            // before installing it so incompatible mattes never disappear.
            if !CompositeMaskGraph.sources(in:project.layers).isEmpty {
                var draft = project
                draft.camera.multiplane = lens
                try GroupCompositeEdit.validate(draft)
            }
            project.camera.multiplane = lens
        case .clear:
            project.camera.multiplane?.stereo = nil
        }
    }
}

extension Project {
    func stereoView(_ eye: StereoEye) throws -> Project {
        guard let lens = camera.multiplane, lens.enabled, let settings = lens.stereo else {
            throw StereoSettings.Problem.unavailable
        }
        try settings.validate()
        var copy = self
        copy.camera.multiplane?.stereo?.eye = eye
        return copy
    }

    /// Inspection-only fourth view: discard the *copy's* pan/tilt rig,
    /// orbit independently around Z=10, and never key the authored scene.
    func stereoOrbit(yaw: Double, pitch: Double, dolly: Double = 0) throws -> Project {
        guard Camera3DEdit.Channel.orbitYaw.range.contains(yaw),
              Camera3DEdit.Channel.orbitPitch.range.contains(pitch),
              Camera3DEdit.Channel.dolly.range.contains(dolly) else { throw Camera3DEdit.Problem.invalid }
        var copy = try stereoView(.center)
        var rig = Camera3D()
        rig.orbitYaw.defaultValue = yaw
        rig.orbitPitch.defaultValue = pitch
        rig.dolly.defaultValue = dolly
        copy.camera.multiplane?.camera3D = rig
        // An inspection orbit replaces the authored camera. Preserve focus
        // controls, but do not add animation from the discarded 3D rig.
        if let tracks = copy.camera.smartChannels {
            let kept = tracks.filter { track in
                if case .stage? = track.property.optic { return false }
                return true
            }
            copy.camera.smartChannels = kept.isEmpty ? nil : kept
        }
        return copy
    }
}

// MARK: - Read-only stereo calibration

/// Physical positions in the X/Z plane (metres). A wedge is the horizontal
/// midline of the camera gate, including roll, not an estimate from image pixels.
struct StereoGate {
    let origin, left, right: Vec2
}

extension Camera3DFrame {
    fileprivate func axisSample(_ distance: Double) -> (xy: Vec2, z: Double) {
        (eyeXY + Vec2(forward.x, forward.y) * (distance / metresPerPixel),
         eyeZ + forward.z * distance)
    }

    func stereoGate(width: Double, zoom: Double) -> StereoGate {
        // Draw both cameras to the same optical depth. Coordinates are
        // relative to the centre of the stage, not each camera's pan.
        let d = MultiplaneCamera.reference
        let origin = Vec2((eyeXY.x - width / 2) * metresPerPixel, eyeZ)
        let mid = origin + Vec2(forward.x, forward.z) * d
        let radius = Vec2(right.x, right.z) * (d * width / (2 * focalPixels * zoom))
        return StereoGate(origin: origin, left: mid - radius, right: mid + radius)
    }
}

/// No exports, raster readbacks or external files. Test the active rig using
/// known optical-axis targets, not layer centroids (which break on mesh sheets,
/// masks and set rotations). This does not certify arbitrary scene visibility.
struct StereoProbe {
    struct Sample {
        let metres: Double
        let left, right: Vec2?
        var delta: Vec2? {
            guard let left, let right else { return nil }
            return left - right
        }
    }
    let seconds: Double
    let settings: StereoSettings
    let samples: [Sample]
    let gate: StereoGate?

    init(_ project: Project, at time: Double) throws {
        let width = project.canvasWidth
        guard time.isFinite, time >= 0, time <= project.duration,
              width.isFinite, width >= 1 else { throw Camera3DEdit.Problem.invalid }
        let central = try project.stereoView(.center)
        let pose = Pose(project: central, time: time)
        guard let planes = pose.depthPlanes, let config = planes.resolvedLens.stereo,
              pose.camera.zoom.isFinite, pose.camera.zoom > 0 else { throw StereoSettings.Problem.unavailable }
        let zoom = pose.camera.zoom, center = pose.camera.center
        let c = config.convergenceM
        let distances = Set([MultiplaneCamera.distance(c / 2), c, MultiplaneCamera.distance(c * 2)]).sorted()
        seconds = time
        settings = config
        gate = planes.frame?.stereoGate(width: width, zoom: zoom)

        func offsets(_ eye: StereoEye) -> [Vec2?] {
            var side = config
            side.eye = eye
            if let rig = planes.resolvedLens.camera3D, let frame = planes.frame {
                let camera = Camera3DFrame(rig: rig, center: center, width: width, time: time, stereo: side)
                return distances.map { depth in
                    let point = frame.axisSample(depth)
                    guard let screen = camera.plane(at: point.z).screen(point.xy) else { return nil }
                    let value = (screen - center) * zoom
                    return value.x.isFinite && value.y.isFinite ? value : nil
                }
            }
            return distances.map { Vec2(side.shift(width: width, depth: $0) * zoom, 0) }
        }
        let l = offsets(.left), r = offsets(.right)
        samples = distances.indices.map { Sample(metres: distances[$0], left: l[$0], right: r[$0]) }
    }

    var summary: String {
        func f(_ value: Double) -> String {
            String(format: "%.2f", locale: Locale(identifier: "en_US_POSIX"), abs(value) < 0.005 ? 0 : value)
        }
        var lines = [
            "双眼视差 · \(f(seconds)) s · \(settings.layout.title) · \(settings.swapEyes ? "交换眼序" : "正常眼序")",
            "眼距 \(f(settings.baselineMM)) mm · 会聚 \(f(settings.convergenceM)) m",
            "光轴标靶 · 单眼原画幅 px · 水平偏移 左 / 右 · 左减右"
        ]
        for sample in samples {
            let label = "\(f(sample.metres)) m"
            if let l = sample.left, let r = sample.right, let d = sample.delta {
                lines.append("\(label)  \(f(l.x)) / \(f(r.x))  ·  Δx \(f(d.x))  Δy \(f(d.y))")
            } else {
                lines.append("\(label)  标靶平面与某眼近乎平行或越过近裁面，无法投影。")
            }
        }
        if settings.baselineMM == 0 { lines.append("眼距为零，两眼机位重合。") }
        lines.append("只校准当前镜头，不检查素材遮挡、成片像素或导出成功与否。")
        return lines.joined(separator: "\n")
    }
}

/// Offline equal-area quadrature of correlated aperture rays. Pixel caps
/// apply per eye; each rendered matte atlas is reused, not retained per tap.
enum ProjectedPupil {
    enum Problem:LocalizedError {
        case limit, ray, shutterBackend
        var errorDescription:String? {
            switch self {
            case .limit: return "多平面组合蒙版的逐光圈输出超过单眼像素或取样预算，请降低导出分辨率。"
            case .shutterBackend: return "当前输出后端没有提供原始光圈光线，不能组合快门和逐光圈蒙版。请选择支持此配方的光栅输出。"
            case .ray: return "当前光圈取样穿过景深平面或超出镜头取样范围。请缩小光圈、降低放大倍率，或让镜头和焦点留在画稿正面。"
            }
        }
    }

    static func check(_ project:Project,width:Int,height:Int) throws {
        guard CompositeMaskGraph.usesSampledPupil(project) else { return }
        try checkWork(in:project,width:width,height:height)
        let graph = try CompositeMaskGraph.plan(project)
        let required = try graph.projectedExpansionSupport(canvasPixelScale:Double(width)/max(1,project.canvasWidth))
        try graph.checkSurface(width:width,height:height,margin:required == 0 ? 0 : DepthOverscan.allocation(for:required))
    }

    static func checkWork(in project:Project,width:Int,height:Int) throws {
        guard CompositeMaskGraph.usesSampledPupil(project) else { return }
        guard let iris = project.camera.multiplane?.photoDefocus?.iris, iris.valid,
              (1...16_384).contains(width), (1...16_384).contains(height), width*height <= 3_145_728
        else { throw Problem.limit }
        let taps = iris.footprint().taps.count
        guard (1...44).contains(taps), width*height <= 126_000_000/taps else { throw Problem.limit }
        var times = 1
        if let shutter = project.camera.exposure, shutter.angle > 0 {
            try shutter.validate()
            times = shutter.samples
            if height > 1, let scan = shutter.readout, scan != 0 {
                times += 2*((times+1)/2)
            }
            // Count the worst product before opening a render target. At
            // shot cuts actual time stamps may coalesce, never exceed it.
            guard width*height <= 201_326_592/taps/times else { throw Problem.limit }
        }
        // A grown stencil takes nine image reads rather than one. It also
        // needs a larger scratch atlas, accounted for separately above.
        if project.layers.contains(where:{ row in
            row.maskStencils.contains { $0.expandPixel == true } ||
            row.memberMask?.rules.contains(where:{ $0.expandPixel == true }) == true
        }) {
            guard width*height <= 96_000_000/taps/times else { throw Problem.limit }
        }
    }

}
