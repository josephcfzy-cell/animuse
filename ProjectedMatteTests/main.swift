import Foundation

var checks = 0, projected = 0, verifiedPixels = 0
var geometryPeak = 0.0
func prove(_ predicate:Bool,_ detail:String) {
    precondition(predicate,detail); checks += 1
}
func reject(_ project:Project,_ note:String) throws {
    do { _ = try CompositeMaskGraph.plan(project); fatalError("Allowed \(note)") }
    catch CompositeMaskGraph.Problem.depth { prove(true,note) }
}
for pinhole in [false,true] {
    var s = try ProjectedMatteFixture.make(pinhole:pinhole)
    let freeze = s.project
    s.project = try ProjectFile.decode(JSONEncoder().encode(freeze))
    prove(s.project == freeze,"native projected scene reload")
    let plan = try CompositeMaskGraph.plan(s.project)
    prove(plan.usesProjectedMattes && plan.order == [s.a,s.b],"correct native graph")
    prove(GroupCompositeEdit.memberSourceIDs(in:s.project).isSuperset(of:[s.near,s.far,s.middle]),
          "hidden leaves remain resident")
    let order = s.project.renderOrder
    let spans = try GroupCompositeEdit.spans(s.project,order:order)
    var prior = [Double](), first = [Double]()
    for f in [0,6,12,0] {
        let pose = Pose(project:s.project,time:s.project.frameClock.seconds(f))
        let depth = pose.depthPlanes!
        let stack = DepthPlanes.Stack(depth:depth,order:order,spans:spans)
        prove((depth.frame != nil) == pinhole,"native optical path")
        prove([s.a,s.b].allSatisfy { id in stack.mixed.contains(spans.firstIndex(where:{ $0.layer.id == id })!) },
              "both hidden group scopes have genuinely mixed depth")
        for id in [s.near,s.far,s.raw,s.middle,s.cover] {
            let layer = pose.layerAt(id)!
            prove(depth[id]?.distance == layer.planeDistance && depth[id]?.sigma == 0,
                  "physical plane unrelated to group distance")
            if let h = depth[id]?.pinhole {
                for x in [62,83,115,154] {
                    for y in [38,60,84,103] {
                        let p = Vec2(Double(x),Double(y))
                        let math = h.screen(p)!
                        let (c0,c1,_,c3) = h.columns
                        let vertex = c0*Float(p.x) + c1*Float(p.y) + c3
                        let gpu = Vec2(Double(vertex.x / vertex.w),Double(vertex.y / vertex.w))
                        geometryPeak = max(geometryPeak,math.distance(to:gpu))
                        prove(vertex.z >= 0 && vertex.z < vertex.w && h.unproject(gpu)!.distance(to:p) < 0.002,
                              "actual GPU homogeneous columns and per-plane round trip")
                        projected += 1
                    }
                }
            } else {
                let mag = 1+0.72*(10/depth[id]!.distance-1)
                prove(abs(depth[id]!.magnification-mag) < 1e-9,"legacy parallel projection remains physical per layer")
                projected += 1
            }
        }
        var row = [Double]()
        for y in stride(from:4,to:ProjectedMatteFixture.height,by:4) {
            for x in stride(from:4,to:ProjectedMatteFixture.width,by:4) {
                if let a = ProjectedMatteFixture.expected(s,pose:pose,x:x,y:y,inverted:false),
                   let b = ProjectedMatteFixture.expected(s,pose:pose,x:x,y:y,inverted:true) {
                    prove(abs(a+b-0.675) < 1e-12 && (0...1).contains(a),"inversion AFTER projected group alpha")
                    verifiedPixels += 1
                    row.append(a)
                } else { row.append(-1) }
            }
        }
        prove(row.filter { $0 > 0.005 }.count > 20,"projected scene has authored silhouette")
        if f == 0 {
            if first.isEmpty { first = row }
            else { prove(first == row,"random seek recreates exact projected coverage") }
        } else { prove(prior != row,"optical movement displaces screen alpha") }
        prior = row
    }
    var highAperture = freeze
    highAperture.camera.multiplane?.aperture = 1
    let highPlan = try CompositeMaskGraph.plan(highAperture)
    prove(highPlan.usesGaussianMatte,"legacy Gaussian is accepted in mono")
    var withStereo = freeze
    try StereoEdit.set(baselineMM:380,convergenceM:9,layout:.pair,swapEyes:false).apply(to:&withStereo)
    let sourceOpacity = withStereo.layer(s.cover)?.anim.opacity
    let left = try withStereo.stereoView(.left), right = try withStereo.stereoView(.right)
    for (eye,offset) in [(left,-0.19),(right,0.19)] {
        let eyeGraph = try CompositeMaskGraph.plan(eye)
        let reopenedEye = try ProjectFile.decode(JSONEncoder().encode(eye))
        prove(eyeGraph.usesProjectedMattes && eyeGraph.order == plan.order, "sharp stereo keeps the full matte DAG")
        prove(eye.camera.multiplane?.stereo?.offsetM == offset && reopenedEye == withStereo,
              "opposing transient eyes never persist")
        prove(eye.layer(s.cover)?.anim.opacity == sourceOpacity,"stereo doesn't edit the mask receiver")
    }
    var stereoGaussian = highAperture
    try StereoEdit.set(baselineMM:380,convergenceM:9,layout:.pair,swapEyes:false).apply(to:&stereoGaussian)
    let graph = try CompositeMaskGraph.plan(stereoGaussian)
    prove(graph.usesGaussianMatte && graph.order == plan.order && stereoGaussian.layers == freeze.layers,
          "stereo authoring preserves the entire live Gaussian graph")
    var supports = [Double](), margins = [[Int]]()
    for side in [StereoEye.left,.right] {
        let eye = try stereoGaussian.stereoView(side)
        let restored = try ProjectFile.decode(JSONEncoder().encode(eye))
        prove(restored == stereoGaussian,"a Gaussian snapshot never persists its temporary side")
        let pose = Pose(project:eye,time:0.5), depth = pose.depthPlanes!
        let stack = DepthPlanes.Stack(depth:depth,order:order,spans:spans)
        supports.append(depth[s.cover]!.sigma)
        var row = [Int]()
        for n in 1...160 {
            let zoom = Double(n) / 4
            let margin = try graph.projectedMargin(depth:depth,layout:stack,eye:eye.camera.multiplane?.stereo,
                                                    pixelScale:zoom)
            let radius = stack.sheets.map { depth.band($0,pixelScale:zoom).padding }.max()!
            prove(margin == (radius > 0 ? DepthOverscan.allocation(for:radius) : 0),"padded to current eye and zoom")
            row.append(margin)
        }
        margins.append(row)
        let noBlur = try graph.projectedMargin(depth:depth,layout:stack,eye:eye.camera.multiplane?.stereo,
                                               pixelScale:2,defocus:false)
        prove(noBlur == 0,"an onion sample remains sharp")
        do {
            let wrong = try stereoGaussian.stereoView(side == .left ? .right : .left)
            _ = try graph.projectedMargin(depth:depth,layout:stack,eye:wrong.camera.multiplane?.stereo,pixelScale:2)
            fatalError("accepted another eye's resolved optical transform")
        } catch CompositeMaskGraph.Problem.depth { prove(true,"wrong eye fails closed") }
    }
    if pinhole {
        prove(abs(supports[0]-supports[1]) > 0.0001 && margins[0] != margins[1],
              "oblique eyes require distinct Gaussian kernels and can cross allocation thresholds")
    } else {
        prove(supports[0] == supports[1] && margins[0] == margins[1],"parallel optics use equal kernels, not equal projections")
    }
    try graph.checkSurface(width:3840,height:2160,margin:128)
    for (w,h,m) in [(16_384,96,8),(3840,3200,128),(1,1,-1),(Int.max,1,0)] {
        do {
            try graph.checkSurface(width:w,height:h,margin:m)
            fatalError("admitted unallocatable matte surfaces")
        } catch is CompositeMaskGraph.Plan.SurfaceLimit { prove(true,"oversized surface refuses before allocation") }
    }
    var photographic = stereoGaussian
    photographic.camera.multiplane?.photoDefocus = PhotographicDefocus(focalMM:50,fNumber:4,sensorMM:36)
    try reject(photographic,"photographic optics are not the legacy Gaussian")
    var shutter = stereoGaussian
    shutter.camera.exposure = FilmExposure(angle:90,samples:4,grain:0,seed:0,phase:0)
    let temporalGraph = try CompositeMaskGraph.plan(shutter)
    prove(temporalGraph.usesGaussianMatte && temporalGraph.order == graph.order,
          "supported stereo shutter preserves the optical graph")
    var withExpansion = freeze
    var entry = withExpansion.layer(s.cover)!.maskStencils[0]
    entry.expandPixel = true
    let copy = withExpansion
    do {
        try MaskStackEdit.apply(.set(target:s.cover,entries:[entry]),in:&withExpansion)
        fatalError("Allowed projected contour expansion")
    } catch CompositeMaskGraph.Problem.depth {
        prove(withExpansion == copy,"expansion refuses atomically")
    }
    MultiplaneEdit.aperture(6).apply(to:&s.project,at:0)
    let admitted = try CompositeMaskGraph.plan(s.project)
    prove(admitted.usesGaussianMatte,
          "compatible Gaussian setting remains in the document")
    let lensPose = Pose(project:s.project,time:0.5)
    if pinhole {
        prove(lensPose.perspectiveLayer(at:Vec2(96,64),in:s.project) != s.cover,
              "bounds-only picking cannot masquerade as composited alpha")
    }
}
print("PASS \(checks) real source checks: \(projected) projected-sheet coordinate samples, \(verifiedPixels) alpha-oracle samples, peak \(geometryPeak)px homogeneous precision. iOS Metal not run.")

// Checked against an analytic screen rectangle, not a texture from the
// same sampler. CPU convolution exercises the support and placement; MPS
// kernel behavior is separately checked by the registered Apple fixture.
var blurChecks = 0, peakBlurError = 0.0, leastExteriorSpill = Double.infinity
for pinhole in [false,true] {
    let shot = try GaussianMatteFixture.make(pinhole:pinhole)
    let scene = try ProjectFile.decode(JSONEncoder().encode(shot.project))
    let plan = try CompositeMaskGraph.plan(scene)
    prove(plan.usesGaussianMatte && plan.order.count == 2,"Gaussian stages retained after reopen")
    let order = scene.renderOrder, spans = try GroupCompositeEdit.spans(scene,order:order)
    let width = GaussianMatteFixture.width, height = GaussianMatteFixture.height
    let nearSource = scene.layers.first(where:{ $0.name == "画面外的深度蒙版" })!
    let farSource = scene.layers.first(where:{ $0.name == "画面内的深度蒙版" })!
    let middle = scene.layers.first(where:{ $0.name == "中间接收层" })!
    let cover = scene.layer(shot.cover)!
    // Selection bounds have a deliberate one-world-pixel gutter.
    // The optical oracle must use the authored shape, not that UI gutter.
    let fillBounds = Dictionary(uniqueKeysWithValues:[nearSource,farSource,middle,cover].map { l in
        let commands = l.art!.shapes[0].commands
        let points = commands.compactMap { command -> Vec2? in
            switch command {
            case .move(let p), .line(let p): return p
            case .close: return nil
            default: fatalError("Gaussian fixture must remain a straight rectangle")
            }
        }
        precondition(points.count == 4)
        return (l.id,Rect.bounding(points:points))
    })
    var firstFrame = [Double]()
    for f in [0,12,6,0] {
        let t = scene.frameClock.seconds(f)
        let pose = Pose(project:scene,time:t), depth = pose.depthPlanes!
        let stack = DepthPlanes.Stack(depth:depth,order:order,spans:spans)
        let coverBand = depth.band(stack.sheets.first(where:{ $0.id == cover.id })!,pixelScale:1)
        let required = stack.sheets.map{ depth.band($0,pixelScale:1).padding }.max()!
        let pad = required > 0 ? DepthOverscan.allocation(for:required) : 0
        let aw = width+2*pad, ah = height+2*pad
        prove(pad >= coverBand.padding && DepthOverscan.offset(atlasWidth:aw,atlasHeight:ah,
            viewWidth:Double(width),viewHeight:Double(height)) == Vec2(Double(pad),Double(pad)),
            "same pixel center after padding, not a screen zoom")
        prove(DepthOverscan.offset(atlasWidth:aw,atlasHeight:ah,viewWidth:Double(aw),viewHeight:Double(ah)) == .zero,
              "padded Gaussian sheet uses the entire sharp atlas")
        prove(DepthOverscan.offset(atlasWidth:aw,atlasHeight:ah-1,viewWidth:Double(width),viewHeight:Double(height)) == nil,
              "mismatched or cropped surface must not sample")
        func inside(_ l:Layer,_ x:Int,_ y:Int) -> Bool {
            let screen = Vec2(Double(x)+0.5,Double(y)+0.5)
            let q:Vec2
            if let h = depth[l.id]?.pinhole {
                guard let w = h.unproject(screen) else { return false }
                q = w
            } else { q = screen }
            return fillBounds[l.id]!.contains(pose.layerTransform[l.id]!.inverted.apply(q))
        }
        let y = 64
        let atlas:(Int) -> Double = { index in
            let x = index-pad
            let parts:Double = inside(nearSource,x,y) || inside(farSource,x,y) ? 0.8 : 0
            return parts*0.75*(inside(middle,x,y) ? 0.7 : 0)*0.8*(inside(cover,x,y) ? 0.8 : 0)*0.9
        }
        let oracle:(Int) -> Double = { x in
            let p = Vec2(Double(x)+0.5,Double(y)+0.5)
            return GaussianMatteFixture.exterior.contains(p) || GaussianMatteFixture.interior.contains(p) ?
                GaussianMatteFixture.alpha : 0
        }
        let radius = coverBand.padding, sigma = coverBand.sigma
        let taps = (-radius...radius).map { d in sigma == 0 ? 1 : exp(-Double(d*d)/(2*sigma*sigma)) }
        let norm = taps.reduce(0,+)
        var signals = [Double]()
        for x in 0..<width {
            var expected = 0.0, observed = 0.0, cropped = 0.0
            for (i,w) in taps.enumerated() {
                let j = x+i-radius
                let sample = atlas(j+pad)
                expected += oracle(j)*w
                observed += sample*w
                if (0..<width).contains(j) { cropped += sample*w }
            }
            let error = abs(expected-observed)/norm
            peakBlurError = max(peakBlurError,error); blurChecks += 1
            precondition(error < 1e-12,"pinhole=\(pinhole) f=\(f) x=\(x) pad=\(pad) sigma=\(sigma) expected=\(expected/norm) actual=\(observed/norm); alpha=\(GaussianMatteFixture.alpha); expected interior=\(oracle(70)) actual interior=\(atlas(70+pad)); exterior=\(atlas(-10+pad)); cover plane=\(depth[cover.id]!.distance), near=\(depth[nearSource.id]!.distance), far=\(depth[farSource.id]!.distance), zoom=\(pose.camera.zoom), center=\(pose.camera.center)")
            signals.append(observed/norm)
            if x == 1 && f == 12 {
                let spill = (observed-cropped)/norm
                leastExteriorSpill = min(leastExteriorSpill,spill)
                prove(spill > 0.04,"offscreen treatment matters, not an accidental visual crop")
            }
        }
        if f == 0 {
            if firstFrame.isEmpty { firstFrame = signals }
            else { prove(signals == firstFrame,"focus seek restores exact initial padded sampling") }
            prove(signals[1] == 0,"no sharp source drawing bleeds inside")
        }
        if f == 12 {
            prove(sigma > 20 && signals[1] > 0.04,"focus rack executes native defocus math")
        }
    }
}
print("PASS \(checks) source state checks cumulative, \(blurChecks) Gaussian overscan pulse samples, max oracle error \(peakBlurError), smallest offscreen contribution \(leastExteriorSpill). MPS/Metal unrun.")


if let root = ProcessInfo.processInfo.environment["ANIMUSE_GAUSSIAN_EVIDENCE"] {
    let out = URL(fileURLWithPath:root,isDirectory:true)
    try FileManager.default.createDirectory(at:out,withIntermediateDirectories:true)
    for (label,pinhole) in [("parallel",false),("pinhole",true)] {
        let fixture = try GaussianMatteFixture.make(pinhole:pinhole)
        try ProjectPack.save(fixture.project,audioURL:nil,
            to:out.appendingPathComponent(label+".animuse-pack"))
        try StandaloneSVG.check(fixture.project)
        for exact in [false,true] {
            prove(HTMExport.encode(project:fixture.project,audio:nil,options:.init(everySourceFrame:exact)).isEmpty,
                  "HTML fails closed for unreproduced alpha overscan")
        }
        for (kind,project) in [("deep",fixture.project),("equiv",fixture.equivalent),("cropped",fixture.clipped)] {
            try StandaloneSVG.check(project)
            for frame in [0,6,12] {
                let time = project.frameClock.seconds(frame)
                let f = try StandaloneSVG.encode(project,time:time)
                try f.write(to:out.appendingPathComponent("\(label)-\(kind)-\(frame).svg"))
            }
        }
        let sequence = FrameDeliveryRecipe(format:.svg,sequence:true,from:0,through:12)
        let batch = out.appendingPathComponent(label+"-frames.zip")
        let exported = try sequence.write(project:fixture.project,playhead:0,to:batch,prepare:{ _ in
            fatalError("pure vectors unexpectedly prepared raster")
        },render:{ _,_,_,_ in fatalError("pure vectors unexpectedly rendered raster") },progress:{ _ in })
        prove(exported == 13 && FileManager.default.fileExists(atPath:batch.path),
              "deep Gaussian SVG frames publish as an exact source-clock archive")
    }
    print("PASS Gaussian still, sequence, editable pack and explicit HTML refusal")
}

// The production integrator must pass clean project copies, but it cannot
// use that stripping step to bypass an unsupported optical combination.
let beginTemporal = checks
for (label,pinhole) in [("parallel",false),("pinhole",true)] {
    let fixture = try TemporalGaussianMatteFixture.make(pinhole:pinhole)
    let master = fixture.project, reference = TemporalGaussianMatteFixture.reference
    var authored = master
    try reference.apply(to:&authored)
    try FilmExposure.setHeld([fixture.hold],in:&authored)
    let graph = try CompositeMaskGraph.plan(authored)
    prove(graph.usesProjectedMattes && graph.usesGaussianMatte && graph.order.count == 2,
          "native mono exposure accepts existing nested recipient/sources")
    prove(authored.layers.map(\.id) == master.layers.map(\.id) &&
          authored.camera.multiplane == master.camera.multiplane,"no artificial combined poster layer")
    let reopened = try ProjectFile.decode(JSONEncoder().encode(authored))
    prove(reopened == authored,"authored shutter + nested graph + local hold survives reopen")
    for f in [0,4,7,10,23] {
        let t = master.frameClock.seconds(f)
        let heldValue = authored.layer(fixture.hold)!.anim.x.value(at:t)
        let expected = try FilmExposureRenderer.times(project:authored,time:t,recipe:reference)
        var stamps = [Double]()
        _ = try FilmExposureRenderer.render(project:authored,time:t,width:1,height:1) { ray, sample,_,_ in
            let rays = try CompositeMaskGraph.plan(ray)
            prove(rays.order == graph.order && rays.usesGaussianMatte && ray.camera.exposure == nil,
                  "each ray resolves original editable graph without recursive exposure")
            prove(ray.camera.exposureFrameTime == t && sample >= 0 &&
                  sample < master.duration,"local hold uses the true output time")
            let pose = Pose(project:ray,time:sample)
            prove(pose.depthPlanes?.focus == ray.camera.multiplane?.focus.value(at:sample),
                  "focus clock is never the hold clock")
            let transform = pose.layerTransform[fixture.hold]!
            // Perspective/parallel factor is handled by the shader for this
            // neutral-pinhole/zero-perspective fixture, not this local track.
            prove(abs(transform.tx-heldValue) < 1e-8,"source local hold overlays only the intended clock")
            stamps.append(sample)
            return [44,70,103,129]
        }
        prove(stamps == Array(Set(expected)).sorted(),"all and only distinct rays are painted, including boundary coalescing")
        let cut = authored.frameClock.seconds(TemporalGaussianMatteFixture.cut)
        prove(stamps.allSatisfy({ (t >= cut) == ($0 >= cut) }),"no ray crosses the floor/ceiling of its shot")
    }
    try FilmExposure.checkRenderSurface(in:authored,width:3840,height:2160)
    for (w,h) in [(16_384,96),(4096,4096),(Int.max,1)] {
        do {
            _ = try FilmExposureRenderer.render(project:authored,time:0.5,width:w,height:h) { _,_,_,_ in
                fatalError("rendered oversized exposure")
            }
            fatalError("oversized preflight admitted")
        } catch FilmExposure.Problem.budget { prove(true,"time accumulation pixel budget") }
        catch let limit as CompositeMaskGraph.Plan.SurfaceLimit { prove(limit.temporal,"temporal overscan surface budget") }
    }
    do {
        _ = try StandaloneSVG.encode(authored,time:0.5); fatalError("SVG flattened the shutter")
    } catch ProjectedMatteOutput.Problem.temporalRaster { prove(true,"direct SVG denies temporal flattening") }
    do {
        _ = try StandaloneSVG.documentData(authored,time:0.5,projectedRasters:[:],rasterOverscan:true)
        fatalError("raw renderer stripped exposure rather than requiring the integrator")
    } catch ProjectedMatteOutput.Problem.temporalRaster { prove(true,"raw SVG backend must receive a genuine sample") }
    do {
        try HTMExport.checkMatteOutput(for:authored); fatalError("HTML flattened the shutter")
    } catch ProjectedMatteOutput.Problem.temporalRaster {
        prove(HTMExport.encode(project:authored,audio:nil).isEmpty &&
              HTMExport.encode(project:authored,audio:nil,options:.init(everySourceFrame:true)).isEmpty,
              "both HTML entry points preserve explicit raster-only admission")
    }
    var over = authored
    over.canvasWidth = 16_384; over.canvasHeight = 96
    let img = FrameDeliveryRecipe(format:.tiff)
    do {
        _ = try img.plan(project:over,playhead:0); fatalError("TIFF planner admitted unallocatable margin")
    } catch is CompositeMaskGraph.Plan.SurfaceLimit { prove(true,"bitmap output preflight fails before preparing assets") }
    let half = FrameDeliveryRecipe(format:.tiff,scale:0.5)
    prove(try half.plan(project:over,playhead:0).width == 8_192,"smaller output can fit native preflight")
    var doubleEye = master
    try StereoEdit.set(baselineMM:0,convergenceM:9,layout:.pair,swapEyes:false).apply(to:&doubleEye)
    let frozen = doubleEye
    try reference.apply(to:&doubleEye)
    prove(doubleEye.camera.multiplane == frozen.camera.multiplane && doubleEye.layers == frozen.layers,
          "stereo shutter accepted without changing its zero-baseline registration")
    var invalid = doubleEye
    invalid.camera.multiplane?.photoDefocus = PhotographicDefocus(focalMM:55,fNumber:4,sensorMM:35)
    do {
        _ = try FilmExposureRenderer.render(project:invalid,time:0.5,width:1,height:1) { _,_,_,_ in
            fatalError("invalid authored camera was hidden by the raw ray")
        }
        fatalError("direct integrator admitted photographic stereo")
    } catch CompositeMaskGraph.Problem.depth { prove(true,"direct renderer still refuses photographic stereo before ray 1") }
    var photo = master
    photo.camera.multiplane?.photoDefocus = PhotographicDefocus(focalMM:50,fNumber:2.8,sensorMM:36)
    let unsupported = photo
    do {
        try reference.apply(to:&photo); fatalError("accepted a photographic lens")
    } catch CompositeMaskGraph.Problem.depth { prove(photo == unsupported,"physical/aperture kernel still out of scope") }

    if let root = ProcessInfo.processInfo.environment["ANIMUSE_TEMPORAL_MATTE_EVIDENCE"] {
        let out = URL(fileURLWithPath:root,isDirectory:true)
        try FileManager.default.createDirectory(at:out,withIntermediateDirectories:true)
        func save(_ scene:Project,_ caption:String) throws {
            let pack = out.appendingPathComponent(label+"-"+caption+".animuse-pack")
            try ProjectPack.save(scene,audioURL:nil,to:pack)
            let copy = try ProjectPack.loadSources(Data(contentsOf:pack))
            prove(copy.project == scene,"fixture pack retains full editable optics")
        }
        try save(authored,"agent-target")
        try save(master,"instant")
        func variant(_ caption:String,recipe:FilmExposure,hold:Bool = false,edit:(inout Project) -> Void = { _ in }) throws {
            var copy = master
            try recipe.apply(to:&copy)
            if hold { try FilmExposure.setHeld([fixture.hold],in:&copy) }
            edit(&copy)
            try save(copy,caption)
        }
        try variant("box",recipe:.init(angle:360,samples:12,grain:0))
        try variant("sine",recipe:.init(angle:360,samples:12,grain:0,phase:0.5,profile:.sine))
        try variant("scan-down",recipe:.init(angle:360,samples:12,grain:0,phase:0.5,profile:.sine,readout:0.75))
        try variant("scan-up",recipe:.init(angle:360,samples:12,grain:0,phase:0.5,profile:.sine,readout:-0.75))
        try variant("grain",recipe:.init(angle:0,samples:8,grain:0.6))
        try variant("no-markers",recipe:reference,hold:true) { $0.markers = nil }
        try variant("no-exterior",recipe:reference,hold:true) { p in p.layers[p.layerIndex(fixture.hold)!].visible = false }
        try variant("sharp",recipe:reference,hold:true) { $0.camera.multiplane?.aperture = 0 }
    }
}
print("PASS \(checks - beginTemporal) mono nested matte exposure checks: sample-clock, hard cuts, authored local holds, project preflight and bounded raster delivery.")

// Actual delivery, with a backend that can only accept clean eye snapshots.
// A test backend without its own exposure support must still receive all rays.
let startStereoTemporal = checks
let envStereoTemporal = ProcessInfo.processInfo.environment["ANIMUSE_STEREO_TEMPORAL_EVIDENCE"]
let fm = FileManager.default
let outStereoTemporal = envStereoTemporal.map { URL(fileURLWithPath:$0,isDirectory:true) } ??
    fm.temporaryDirectory.appendingPathComponent("stereo-clock-" + UUID().uuidString,isDirectory:true)
try fm.createDirectory(at:outStereoTemporal,withIntermediateDirectories:true)
do {
    defer { if envStereoTemporal == nil { try? fm.removeItem(at:outStereoTemporal) } }
    enum RayStop:Error { case expected }
    for (label,pin,oblique) in [("parallel",false,false),("pinhole",true,false),("oblique",true,true)] {
        let authored = try StereoTemporalMatteFixture.author(pinhole:pin,oblique:oblique)
        let p = try ProjectFile.decode(JSONEncoder().encode(authored))
        let lens = p.camera.multiplane!
        let graph = try CompositeMaskGraph.plan(p)
        let w = GaussianMatteFixture.width,h = GaussianMatteFixture.height
        let clip = p.frameClock.seconds(TemporalGaussianMatteFixture.cut)
        let settings = lens.stereo!
        prove(p == authored && settings.offsetM == 0 && graph.usesGaussianMatte && graph.order.count == 2,
              "master persists two source DAG and no chosen eye")
        for (standard,frame) in [(StereoStandard.project,4),(.pal,7),(.palI,7),(.ntsc,8),(.ntscI,8)] {
            let job = StereoDelivery(settings:settings,standard:standard,first:frame,last:frame,transparent:true)
            let plan = try job.plan(p)
            let dst = outStereoTemporal.appendingPathComponent(label+"-"+standard.rawValue+"-stamps.zip")
            var rays = [Double:[Double:[Double]]]()
            var eyes = [Double](), callbacks = 0
            let count = try job.write(p,to:dst,prepare:{ prepared in
                prove(prepared.camera.exposure == p.camera.exposure && prepared.camera.multiplane?.stereo == settings,
                      "GPU preparation gets the original center optics")
            },render:{ sample,t,rw,rh in
                let eye = sample.camera.multiplane!.stereo!.offsetM
                guard let held = sample.camera.exposureFrameTime else { fatalError("no output frame in raw ray") }
                prove(sample.camera.exposure == nil && (rw,rh) == (plan.inputWidth,plan.inputHeight) && abs(eye) == 0.19,
                      "actual writer callback receives one eye, one requested ray and no duplicate shutter")
                prove((held >= clip) == (t >= clip),"field ray cannot cross its hard cut")
                let pose = Pose(project:sample,time:t)
                let local = pose.depthPlanes!
                let z = oblique ? -sin(-Double.pi/30)*eye : 0
                let focus = sample.camera.multiplane!.focusDistance(at:t)
                let receiver = sample.layers.first(where:{ $0.name == "曝光接收层 1" })!.id
                let sigma = min(36,24*abs(10/(16-z)-10/(focus-z)))
                prove(abs(local[receiver]!.sigma-sigma) < 1e-11,
                      "each exposure ray uses that eye's optical distance, including oblique eye-Z separation")
                let order = sample.renderOrder, spans = try GroupCompositeEdit.spans(sample,order:order)
                let stack = DepthPlanes.Stack(depth:local,order:order,spans:spans)
                let margin = try graph.projectedMargin(depth:local,layout:stack,eye:sample.camera.multiplane?.stereo,
                        pixelScale:Double(rw)/p.canvasWidth*pose.camera.zoom)
                prove(margin > 0,"all temporal rays preserve each eye's active Gaussian overscan")
                rays[eye,default:[:]][held,default:[]].append(t)
                if eyes.last != eye { eyes.append(eye) }
                callbacks += 1
                return [UInt8](repeating:0,count:rw*rh*4)
            },progress:{ _ in })
            prove(eyes == [-0.19,0.19] && count == 2,"eyes are serial and never share an atlas")
            let time = plan.seconds(frame)
            let half = plan.seconds(frame,half:true)
            let shutter = p.camera.exposure!
            let times = try FilmExposureRenderer.times(project:p,time:time,recipe:shutter)
            for eye in eyes {
                prove(rays[eye]?[time] == Array(Set(times)).sorted(),"actual writer's eye follows exact shutter clock")
                if standard.interlaced {
                    let times2 = try FilmExposureRenderer.times(project:p,time:half,recipe:shutter)
                    prove(rays[eye]?.count == 2 && rays[eye]?[half] == Array(Set(times2)).sorted(),
                          "field weave receives the second half-frame's own set of rays per eye")
                } else {
                    prove(rays[eye]?.count == 1,"progressive output performs only one temporal integration per eye")
                }
            }
            prove(callbacks >= 2 && fm.fileExists(atPath:dst.path),"full synthesized probe archive was atomically delivered")
            try fm.removeItem(at:dst)
        }
        var ray = try p.stereoView(.left)
        ray.camera.exposure = nil
        let enlarged = try StandaloneSVG.documentData(ray,time:0,projectedRasters:[:],rasterOverscan:true,
                                                      bitmapSize:(768,512))
        prove(abs(enlarged.margin*4-Double(DepthOverscan.maximumGaussianMargin)) < 1e-8 &&
              (enlarged.minimumSigma ?? 0) <= 16,
              "reference clamps the Gaussian and its support in physical output pixels before writing SVG units")
        var big = p; big.canvasWidth = 3840; big.canvasHeight = 2160
        let testJob = StereoDelivery(settings:settings,first:0,last:0)
        let bigPlan = try testJob.plan(big)
        prove(bigPlan.inputWidth == 3840 && bigPlan.images == 2,
              "bounded UHD pair preflight can reserve the retained first eye and second accumulator")
        big.canvasWidth = 16_384; big.canvasHeight = 96
        let dst = outStereoTemporal.appendingPathComponent(label+"-should-not-exist.zip")
        do {
            _ = try testJob.write(big,to:dst,prepare:{ _ in fatalError("prepared oversized stereo") },
                render:{ _,_,_,_ in fatalError("painted oversized stereo") },progress:{ _ in })
            fatalError("oversized stereo chose a cropped matte")
        } catch let limit as CompositeMaskGraph.Plan.SurfaceLimit {
            prove(limit.temporal && !fm.fileExists(atPath:dst.path),"temporal peer reserve rejects before allocations or archive")
        }
        do {
            _ = try testJob.write(p,to:dst,prepare:{ _ in },render:{ ray,_,_,_ in
                if ray.camera.multiplane?.stereo?.offsetM == -0.19 {
                    return [UInt8](repeating:0,count:w*h*4)
                }
                throw RayStop.expected
            },progress:{ _ in })
            fatalError("published after failure in the right eye")
        } catch RayStop.expected {
            let entries = try fm.contentsOfDirectory(atPath:outStereoTemporal.path)
            prove(!fm.fileExists(atPath:dst.path) && entries.allSatisfy({ !$0.hasPrefix(".stereo-") }),
                  "right-eye error leaves no final or staging archive")
        }

        if envStereoTemporal != nil {
            func save(_ p:Project,_ name:String) throws {
                try ProjectPack.save(p,audioURL:nil,to:outStereoTemporal.appendingPathComponent(label+"-"+name+".animuse-pack"))
            }
            try save(p,"agent-target")
            var zero = p; zero.camera.multiplane?.stereo?.baselineMM = 0
            try save(zero,"zero")
            var instant = p; instant.camera.exposure = nil
            try save(instant,"instant")
            var noExterior = p
            let outside = noExterior.layers.firstIndex(where:{ $0.name == TemporalGaussianMatteFixture.moving })!
            noExterior.layers[outside].visible = false
            try save(noExterior,"no-exterior")
            var unclamped = p; unclamped.markers = nil
            try save(unclamped,"no-cuts")
            var variant = p
            try FilmExposure(angle:360,samples:12,grain:0,phase:0.5,profile:.sine,readout:0.75).apply(to:&variant)
            try save(variant,"scan")
            try FilmExposure(angle:0,samples:8,grain:0.66,seed:23).apply(to:&variant)
            try save(variant,"grain")
            var sharp = p; sharp.camera.multiplane?.aperture = 0
            try save(sharp,"sharp")
        }
    }
}
print("PASS \(checks-startStereoTemporal) stereo temporal native output checks: real writer drives independent raw rays, cut-safe field weave, bounded peer retention and no partial publication.")

let beforeDial = checks
for (label,pinhole) in [("parallel",false),("pinhole",true)] {
    let original = try DialMatteFixture.base(pinhole:pinhole)
    let fixedGraph = try CompositeMaskGraph.plan(original)
    prove(!fixedGraph.usesGaussianMatte,"a static sharp graph remains sharp")
    for closing in [false,true] {
        let source = try DialMatteFixture.project(pinhole:pinhole,closing:closing)
        let master = try ProjectFile.decode(JSONEncoder().encode(source))
        let graph = try CompositeMaskGraph.plan(master)
        prove(master == source && graph.usesGaussianMatte && graph.order.count == 2,"driver survives document reopen")
        prove(HTMExport.encode(project:master,audio:nil).isEmpty,"HTML cannot freeze a dial at its initially sharp base")
        let order = master.renderOrder, spans = try GroupCompositeEdit.spans(master,order:order)
        var margins = Set<Int>()
        for side in [StereoEye.left,.right] {
            let eye = try master.stereoView(side)
            for tick in [0,48,24,7,1,45,0] {
                let t = Double(tick)/96
                let gain = Double(closing ? 48-tick : tick)*0.5
                let depth = Pose(project:eye,time:t).depthPlanes!
                let stack = DepthPlanes.Stack(depth:depth,order:order,spans:spans)
                let margin = try graph.projectedMargin(depth:depth,layout:stack,eye:eye.camera.multiplane?.stereo,pixelScale:1)
                let sigma = depth[master.layers.first { $0.planeDistance == 16 }!.id]!.sigma
                prove(abs(depth.resolvedLens.aperture-gain) < 1e-9 && abs(sigma-gain*0.625) < 1e-9,
                      "per-eye gain and off-focus sigma follow authored dial at exact subframe")
                prove((gain == 0) == (margin == 0),"including resolution to zero from a positive base")
                margins.insert(margin)
                if gain > 0 {
                    do {
                        _ = try fixedGraph.projectedMargin(depth:depth,layout:stack,eye:eye.camera.multiplane?.stereo,pixelScale:1)
                        fatalError("a sharp-only plan accepted blurred artwork")
                    } catch CompositeMaskGraph.Problem.depth { prove(true,"stale sharp-only graph rejects defocus") }
                }
                let svg = String(decoding:try StandaloneSVG.encode(master,time:t),as:UTF8.self)
                prove(svg.contains("<feGaussianBlur") == (gain > 0),"SVG retains the resolved aperture, not only its authored value")
            }
        }
        prove(margins.count >= 3,"a moving aperture cannot reuse one fixed unpadded atlas")
        var broken = master
        broken.camera.smartChannels?[0].driver = UUID()
        do { _ = try CompositeMaskGraph.plan(broken); fatalError("orphan driver accepted") }
        catch SmartDialError.driver { prove(true,"invalid driver refuses even before rendering") }
        broken = master
        broken.camera.multiplane?.photoDefocus = PhotographicDefocus(focalMM:50,fNumber:4,sensorMM:36)
        try reject(broken,"no implicit replacement of photographic pupil by blur driver")
        var temporal = master
        temporal.camera.exposure = FilmExposure(angle:360,samples:8,grain:0,seed:0,phase:0)
        var gains = [Double]()
        _ = try FilmExposureRenderer.render(project:temporal,time:0.25,width:1,height:1) { ray,t,_,_ in
            let lens = Pose(project:ray,time:t).depthPlanes!.resolvedLens
            let expected = closing ? 24-48*t : 48*t
            prove(abs(lens.aperture-expected) < 1e-8,"each shutter ray evaluates the control bone at its own time")
            gains.append(lens.aperture)
            return [0,0,127,127]
        }
        prove(Set(gains).count == 8,"no fixed aperture during exposure")
        if let root = ProcessInfo.processInfo.environment["ANIMUSE_DIAL_MATTE_EVIDENCE"] {
            let out = URL(fileURLWithPath:root,isDirectory:true)
            try FileManager.default.createDirectory(at:out,withIntermediateDirectories:true)
            let stem = label + (closing ? "-close" : "-open")
            try ProjectPack.save(master,audioURL:nil,to:out.appendingPathComponent(stem+".animuse-pack"))
            try ProjectPack.save(temporal,audioURL:nil,to:out.appendingPathComponent(stem+"-shutter.animuse-pack"))
        }
    }
}
print("PASS \(checks-beforeDial) Smart Bone camera-blur matte checks: independent eye, open/close, sharp boundary, subframe, overscan, SVG and shutter.")

let beforePupil = checks
for pinhole in [false,true] {
    for blades in [0,3] {
        let project = try ProjectedPupilFixture.master(pinhole:pinhole,blades:blades)
        let reopen = try ProjectFile.decode(JSONEncoder().encode(project))
        let graph = try CompositeMaskGraph.plan(reopen)
        prove(reopen == project && graph.usesProjectedMattes && !graph.usesGaussianMatte && graph.order.count == 2,
              "finite aperture survives editing and reopen without baked pixels")
        let size = ProjectedPupilFixture.width
        for eye in [StereoEye.left,.center,.right] {
            let pass = try reopen.stereoView(eye)
            for frame in [0,2,1] {
                let t = pass.frameClock.seconds(frame)
                let aperture = 1.3 + 6.7*Double(frame)/2
                var rays = 0
                let pixels = try ProjectedPupil.render(pass,time:t,width:1,height:1) { candidate in
                    guard let tap = candidate else { fatalError("lost pupil") }
                    let ray = try Pose.projectedPupil(project:pass,time:t,tap:tap)
                    let iris = ray.depthPlanes?.resolvedLens.photoDefocus
                    prove(abs((iris?.fNumber(at:t) ?? 0)-aperture) < 1e-8 &&
                          ray.depthPlanes?.iris == nil && ray.project == pass,"one sharp ray at the actual keyed optics")
                    for (i,name) in ["近处叶片","中间镂窗","远处红幕"].enumerated() {
                        let layer = pass.layers.first { $0.name == name }!
                        let z = ProjectedPupilFixture.referenceDepths[i]
                        let depth = ray.depthPlanes![layer.id]!
                        let q = ray.layerTransform[layer.id]!.apply(layer.bounds.center)
                        let measured = depth.pinhole?.screen(q) ?? q
                        let co = 200.0*200*Double(size)/(2*aperture*16*(5_000-200))
                        let parallax = sqrt(3.0)*Double(size)*0.5*Double(eye.rawValue)*0.19*(1.0/7-1/z)
                        let expected = ProjectedPupilFixture.rectangles[i].center + Vec2(parallax,0) + tap*(co*(1-5/z))
                        prove((measured-expected).length < 1e-8 && depth.sigma == 0,
                              "independent two-dimensional signed CoC and eye offset for each receiver/matte sheet")
                    }
                    rays += 1
                    return rays % 2 == 0 ? [0,0,255,255] : [255,0,0,255]
                }
                prove(rays == (blades == 0 ? 36 : 27) && pixels[0] > 178 && pixels[2] > 178 &&
                      pixels[1] == 0 && pixels[3] == 255,"one linear-light Ray average after sharp composition")
            }
        }
        do { try StandaloneSVG.check(reopen); fatalError("standalone SVG cannot integrate pupil rays") }
        catch ProjectedMatteOutput.Problem.pupilRaster { prove(true,"standalone SVG refuses without degrading") }
        do { _ = try HTMExport.exactFrameCount(for:reopen); fatalError("web cannot integrate pupil rays") }
        catch ProjectedMatteOutput.Problem.pupilRaster { prove(true,"web refuses without degrading") }
        do { try ProjectedPupil.check(reopen,width:4096,height:2160); fatalError("unbounded aperture budget") }
        catch ProjectedPupil.Problem.limit { prove(true,"oversized aperture preflight") }
        var bad = reopen
        do {
            try PhotographicDepthEdit.apply(.gaussian,in:&bad)
            fatalError("photo Gaussian must not substitute for aperture")
        } catch CompositeMaskGraph.Problem.depth { prove(bad == reopen,"native refusal is atomic") }
        bad.camera.exposure = FilmExposure(angle:270,samples:8,grain:0,seed:0,phase:0)
        do {
            _ = try ProjectedPupil.render(bad,time:0,width:1,height:1) { _ in fatalError("failure before raw ray 1") }
            fatalError("accepted a callback without a time-aware raw ray")
        } catch ProjectedPupil.Problem.shutterBackend { prove(true,"old callback cannot silently drop combined shutter") }
        if let out = ProcessInfo.processInfo.environment["ANIMUSE_PROJECTED_PUPIL_EVIDENCE"] {
            let dir = URL(fileURLWithPath:out,isDirectory:true)
            try FileManager.default.createDirectory(at:dir,withIntermediateDirectories:true)
            let name = (pinhole ? "pinhole" : "parallel")+"-"+String(blades)
            try JSONEncoder().encode(reopen).write(to:dir.appendingPathComponent(name+".animuse"))
        }
    }
}
print("PASS \(checks-beforePupil) deep matte finite-iris checks: calibrated two-axis rays, keyed f-stop, real per-eye matrices, light integration and fail-closed output.")

let beforeJointPupil = checks
for pinhole in [false,true] {
    for rolling in [false,true] {
        let original = try PupilShutterFixture.make(pinhole:pinhole,rolling:rolling,hold:rolling)
        let master = try ProjectFile.decode(JSONEncoder().encode(original))
        let recipe = master.camera.exposure!
        prove(original == master && recipe.active && CompositeMaskGraph.usesSampledPupil(master),
              "joint exposure is editable and round-trips")
        let cut = master.frameClock.seconds(2)
        let taps = master.camera.multiplane!.photoDefocus!.iris!.footprint().taps
        let id = master.layers.first { $0.name == "中间镂窗" }!.id
        for side in [StereoEye.left,.center,.right] {
            let current = try master.stereoView(side)
            for f in [0,2,1,3] {
                let t = master.frameClock.seconds(f)
                var captured:[Double] = [], addresses:[Double:[Vec2]] = [:]
                let buffer = try ProjectedPupil.renderTemporal(current,time:t,width:2,height:4) { raw,stamp,_,_,tap in
                    prove(raw.camera.exposure == nil &&
                          raw.camera.multiplane?.stereo == current.camera.multiplane?.stereo &&
                          (stamp >= cut) == (t >= cut),"raw tap keeps real eye and its own shot")
                    prove(raw.camera.exposureFrameTime == (rolling ? t : nil),"local hold only uses output frame time")
                    let pose = try Pose.projectedPupil(project:raw,time:stamp,tap:tap)
                    let keyTime = rolling ? t : stamp
                    let source = current.layer(id)!
                    let actual = pose.layerTransform[id]!.tx
                    let a = pose.depthPlanes?[id]?.projection.tx ?? 0
                    prove(abs(actual-a-source.anim.x.value(at:keyTime)) < 1e-8,"actual fold and optical camera run on separate clocks")
                    prove(abs((pose.depthPlanes?.resolvedLens.photoDefocus?.fNumber(at:stamp) ?? 0)
                              - (1.3+6.7*min(1,stamp*12))) < 1e-8,"every ray sees subframe f-stop")
                    if addresses[stamp] == nil { captured.append(stamp) }
                    addresses[stamp,default:[]].append(tap)
                    return Array(repeating:[0,0,129,129],count:8).flatMap{$0}
                }
                prove(buffer == Array(repeating:[0,0,129,129],count:8).flatMap{$0},
                      "every row and tap conserve flat premultiplied color and coverage")
                prove(captured == captured.sorted() && addresses.values.allSatisfy({ $0 == taps }),
                      "serial exactly one complete optical footprint per distinct time")
                if !rolling {
                    let expected = try FilmExposureRenderer.times(project:current,time:t,recipe:recipe)
                    prove(captured == Array(Set(expected)).sorted(),"global clock cut clamp and coalescing are exact")
                } else { prove(captured.count <= 8,"rolling 4-node shutter uses at most 8 virtual poses") }
            }
        }
        if let out = ProcessInfo.processInfo.environment["ANIMUSE_PUPIL_SHUTTER_EVIDENCE"] {
            let directory = URL(fileURLWithPath:out,isDirectory:true)
            try FileManager.default.createDirectory(at:directory,withIntermediateDirectories:true)
            let name = (pinhole ? "pinhole" : "parallel")+"-"+(rolling ? "rolling" : "global")
            try JSONEncoder().encode(master).write(to:directory.appendingPathComponent(name+".animuse"))
        }
    }
}

let jointMaster = try PupilShutterFixture.make(pinhole:true,rolling:false,hold:false)
var tapIndex = 0
let precision = try ProjectedPupil.renderTemporal(jointMaster,time:1.0/24,width:1,height:1) { _,_,_,_,_ in
    defer { tapIndex += 1 }
    let alpha:UInt8 = (tapIndex/27 == 3 || tapIndex%27 < 13) ? 1 : 0
    return [alpha,alpha,alpha,alpha]
}
prove(tapIndex == 108 && precision == [1,1,1,1],"integrate 66 alpha contributions over 108 rays; rounding each pose first loses this pixel")
do {
    var slow = jointMaster
    slow.camera.exposure?.samples = 16
    _ = try ProjectedPupil.renderTemporal(slow,time:0,width:1920,height:1080) { _,_,_,_,_ in
        fatalError("oversized Cartesian product should never enter backend")
    }
    fatalError("unbounded shutter/iris")
} catch ProjectedPupil.Problem.limit { prove(true,"joint work is checked before any ray") }
do {
    _ = try FilmExposureRenderer.render(project:jointMaster,time:0,width:1,height:1) { _,_,_,_ in
        fatalError("legacy time-only sampler should fail before callback")
    }
    fatalError("unverified aperture rendered")
} catch ProjectedPupil.Problem.shutterBackend { prove(true,"legacy mono backend refuses combined optics") }
do {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString+".zip")
    var job = StereoDelivery(settings:jointMaster.camera.multiplane!.stereo!)
    job.first = 0; job.last = 0
    _ = try job.write(jointMaster,to:url,prepare:{_ in fatalError("fail before output creation")},
                      render:{_,_,_,_ in fatalError("unverified eye")},progress:{_ in})
    fatalError("legacy stereo backend falsely claims combined exposure")
} catch ProjectedPupil.Problem.shutterBackend { prove(true,"legacy stereo path fails before output") }
print("PASS \(checks-beforeJointPupil) joint shutter/pupil assertions: ocular/time Cartesian, cut/hold/rolling, no 8-bit intermediate and strict budget.")

let beginPupilOrder = checks
var reorderedSome = 0
for pinhole in [false,true] {
    for global in [false,true] {
        let original = try PupilOrderFixture.make(pinhole:pinhole,global:global,sort:true)
        let master = try ProjectFile.decode(JSONEncoder().encode(original))
        prove(master == original,"distance order persists with editable optics, masks and shutter")
        let owner = master.layers.first { $0.name == PupilOrderFixture.receiver }!
        let near = master.layers.first { $0.name == PupilOrderFixture.near }!
        let far = master.layers.first { $0.name == PupilOrderFixture.far }!
        prove(master.camera.multiplane!.trueDistanceSort == (global ? true : nil) &&
              owner.childPlaneOrder == (global ? nil : .distance),"both exact persisted ordering modes")
        let author = master.renderOrder
        let spans = try GroupCompositeEdit.spans(master,order:author)
        let slot = spans.firstIndex { $0.layer.id == owner.id }!
        let units = 2*10*tan(Double.pi/6)/master.canvasWidth
        for eye in [StereoEye.left,.center,.right] {
            let pass = try master.stereoView(eye)
            for n in [0,2,1,3] {
                let time = pass.frameClock.seconds(n)
                let centre = Pose(project:pass,time:time)
                let baselineDepth = centre.depthPlanes!
                let baselineLayout = DepthPlanes.Stack(depth:baselineDepth,order:author,spans:spans)
                let frozen = baselineLayout.ordered(in:baselineDepth,parent:slot).last!.id
                var winners = Set<UUID>()
                _ = try ProjectedPupil.renderTemporal(pass,time:time,width:2,height:3) { raw,t,_,_,tap in
                    let sample = try Pose.projectedPupil(project:raw,time:t,tap:tap)
                    guard let depth = sample.depthPlanes else { fatalError("missing ray") }
                    let fNumber = 1.3+6.7*min(1,t*12)
                    let power = raw.canvasWidth*200*200/(2*fNumber*16*(5000-200))
                    let dx = Double(eye.rawValue)*0.19 + tap.x*power*5*units/10
                    let dy = tap.y*power*5*units/10
                    let world = PupilOrderFixture.axis[0] + near.anim.x.value(at:t)*units
                    let dNear = hypot(hypot(world-dx,dy),8)
                    let dFar = hypot(hypot(PupilOrderFixture.axis[1]-dx,dy),9)
                    prove(abs((depth.originDistance(near.id) ?? 0)-dNear) < 1e-8 &&
                          abs((depth.originDistance(far.id) ?? 0)-dFar) < 1e-8,
                          "measure each art origin from the physical perturbed eye on the actual timeline")
                    let layout = DepthPlanes.Stack(depth:depth,order:author,spans:spans)
                    let children = layout.ordered(in:depth,parent:slot)
                    prove(children.count == 2 && Set(children.map(\.id)) == [near.id,far.id],
                          "mixed-depth slot keeps both siblings together and never absorbs another branch")
                    let winner = children.last!.id
                    prove(winner == (dNear < dFar ? near.id : far.id),
                          "painter order follows selected per-ray true distance, not raw Z or central eye")
                    if winner != frozen { reorderedSome += 1 }
                    winners.insert(winner)
                    return Array(repeating:UInt8(127),count:24)
                }
                if n == 0 {
                    prove(winners.count == 2,"a still pupil physically changes which sheet wins inside one exposure")
                }
            }
        }
        for mode in [ChildPlaneOrder.authored,.depth] {
            var edited = master
            MultiplaneEdit.sortChildren(owner.id,mode).apply(to:&edited,at:0)
            let controlOrder = edited.renderOrder
            let controlSpans = try GroupCompositeEdit.spans(edited,order:controlOrder)
            let idx = controlSpans.firstIndex(where:{ $0.layer.id == owner.id })!
            for tap in [Vec2(-0.7,-0.4),Vec2(0.7,0.4)] {
                let pose = try Pose.projectedPupil(project:edited,time:0,tap:tap)
                let depth = pose.depthPlanes!
                let arranged = DepthPlanes.Stack(depth:depth,order:controlOrder,spans:controlSpans)
                    .ordered(in:depth,parent:idx).map(\.id)
                let expect = mode == .authored ? controlOrder[controlSpans[idx].range].map(\.id) : [far.id,near.id]
                prove(arranged == expect,"local authored/Z override never leaks to the other scope")
            }
        }
        do { try StandaloneSVG.check(master); fatalError("standalone vector presented as a finite-pupil proof") }
        catch ProjectedMatteOutput.Problem.pupilRaster { prove(true,"static SVG still refuses correlated physical rays") }
        if let path = ProcessInfo.processInfo.environment["ANIMUSE_PUPIL_ORDER_EVIDENCE"] {
            let root = URL(fileURLWithPath:path,isDirectory:true)
            try FileManager.default.createDirectory(at:root,withIntermediateDirectories:true)
            let name = (pinhole ? "pinhole" : "parallel")+"-"+(global ? "global" : "group")
            try JSONEncoder().encode(master).write(to:root.appendingPathComponent(name+".animuse"))
        }
    }
}
prove(reorderedSome > 100,"a frozen centre/nominal ordering is observably wrong")
print("PASS \(checks-beginPupilOrder) mixed-plane painter checks; \(reorderedSome) rays disagree with frozen frame ranking.")

let beginPupilGrow = checks
for name in ["parallel","pinhole","outside"] {
    let scene = try PupilGrowFixture.make(name)
    let project = try ProjectFile.decode(JSONEncoder().encode(scene))
    let graph = try CompositeMaskGraph.plan(project)
    let exp = graph.pupilExpansion()
    prove(scene == project && exp.depth == 2 && exp.passes == 3,
          "authored flags survive and the cumulative margin counts two dependency hops, not three draws")
    for (ratio,expected) in [(0.5,1),(1.0,2),(3.0,6)] {
        let support = try graph.projectedExpansionSupport(canvasPixelScale:ratio)
        prove(support == expected,"canvas pixel expansion follows fit, not lens magnification")
    }
    let full = (ProjectedPupilFixture.width,ProjectedPupilFixture.height)
    try StandaloneSVG.checkRasterSize(project,width:full.0,height:full.1)
    do {
        try StandaloneSVG.checkRasterSize(project,width:full.0/2,height:full.1/2)
        fatalError("reference blinked rather than demanding an integer raw image")
    } catch ProjectedMatteOutput.Problem.expansionGrid { prove(true,"native and reference grid policies are not conflated") }
    do { try StandaloneSVG.check(project); fatalError("standalone SVG claimed pupil reference support") }
    catch ProjectedMatteOutput.Problem.pupilRaster { prove(true,"standalone result does not pretend to be a pupil rendering") }
    for eye in [StereoEye.left,.right] {
        let current = try project.stereoView(eye)
        _ = try ProjectedPupil.renderTemporal(current,time:0,width:1,height:1) { clean,t,_,_,tap in
            let pose = try Pose.projectedPupil(project:clean,time:t,tap:tap)
            let depth = pose.depthPlanes!
            let order = clean.renderOrder, spans = try GroupCompositeEdit.spans(clean,order:order)
            let plan = DepthPlanes.Stack(depth:depth,order:order,spans:spans)
            // Zoom and parallax change the content, not the one-pixel footprint.
            let margin = try graph.projectedMargin(depth:depth,layout:plan,eye:clean.camera.multiplane?.stereo,
                pixelScale:4.5,canvasPixelScale:1)
            prove(margin == 8 && clean.camera.exposure == nil &&
                  clean.layer(scene.layers.first{$0.name==PupilGrowFixture.growTarget}!.id)?.maskStencils.first?.expandPixel == true,
                  "every temporal pupil ray keeps overscanned sources and actual authored radius")
            return [0,0,51,51]
        }
    }
    if let path = ProcessInfo.processInfo.environment["ANIMUSE_PUPIL_GROW_EVIDENCE"] {
        let root = URL(fileURLWithPath:path,isDirectory:true)
        try FileManager.default.createDirectory(at:root,withIntermediateDirectories:true)
        try JSONEncoder().encode(project).write(to:root.appendingPathComponent(name+".animuse"))
    }
}
var unprojectableGrow = try PupilGrowFixture.make("parallel")
if let cover = unprojectableGrow.layers.first(where:{$0.name==PupilGrowFixture.growTarget}),
   let single = unprojectableGrow.layers.first(where:{$0.name=="近处叶片"}) {
    let unchanged = unprojectableGrow
    do {
        try MaskStackEdit.apply(.set(target:cover.id,entries:[.init(source:single.id,expandPixel:true)]),in:&unprojectableGrow)
        fatalError("raw projected grow is not enabled by composited scope")
    } catch CompositeMaskGraph.Problem.expandedPupil { prove(unprojectableGrow == unchanged,"unsupported raw expansion fails atomically") }
}
var expandedBudget = try PupilGrowFixture.make("parallel")
expandedBudget.camera.exposure?.samples = 4
do {
    try ProjectedPupil.check(expandedBudget,width:1280,height:960)
    fatalError("growth must reserve extra filtering work")
} catch ProjectedPupil.Problem.limit { prove(true,"bounded pupil x shutter x growth workload") }
print("PASS \(checks-beginPupilGrow) projected hard halo admission, scratch budget, nesting and raw optical checks.")

let compoundStart = checks
for pinhole in [false,true] {
    var p = try PupilStackFixture.base(pinhole:pinhole)
    try PupilStackFixture.apply(to:&p)
    let reopened = try ProjectFile.decode(JSONEncoder().encode(p))
    let graph = try CompositeMaskGraph.plan(reopened)
    let receiver = reopened.layers.first { $0.name == PupilGrowFixture.growTarget }!
    prove(p == reopened && receiver.maskStencils.count == 8,"full ordered mixed stack survives validation and reload")
    prove(graph.pupilExpansion().depth == 2 && graph.pupilExpansion().passes == 5,
          "raw siblings add work, never cumulative depth")
    if let path = ProcessInfo.processInfo.environment["ANIMUSE_PUPIL_GROW_EVIDENCE"] {
        let url = URL(fileURLWithPath:path,isDirectory:true).appendingPathComponent(pinhole ? "stack-pinhole.animuse" : "stack-parallel.animuse")
        try JSONEncoder().encode(reopened).write(to:url)
    }
    var rows = receiver.maskStencils
    let near = p.layers.first { $0.name == "近处叶片" }!
    rows[1].source = near.id
    do {
        try MaskStackEdit.apply(.set(target:receiver.id,entries:rows),in:&p)
        fatalError("a child stencil must not inherit free-vector growth")
    } catch CompositeMaskGraph.Problem.expandedPupil {
        prove(p == reopened,"invalid raw expansion leaves all prior rows untouched")
    }
}
print("PASS \(checks-compoundStart) projected mixed-stack validation, exact restoration and refusal.")

let routedStart = checks
for pinhole in [false,true] {
    let original = try PupilRoutedInkFixture.make(pinhole:pinhole)
    var next = original
    try PupilRoutedInkFixture.toggle(&next,on:true)
    let reopened = try ProjectFile.decode(JSONEncoder().encode(next))
    let graph = try CompositeMaskGraph.plan(reopened)
    let middle = reopened.layers.first { $0.name == PupilRoutedInkFixture.recipient }!
    let raw = reopened.layers.first { $0.name == PupilRoutedInkFixture.ink }!
    let resolved = graph.layers[middle.id]!.maskStencils
    prove(reopened == next && middle.maskStencils.isEmpty && resolved.count == 2 &&
          resolved[1].source == raw.id && resolved[1].expandPixel == true && resolved[1].excludeStrokes == true &&
          resolved[1].operation == .subtract, "planned ink subtraction must reach only the live recipient, not be baked into its authored stack")
    prove(graph.pupilExpansion().depth == 2 && graph.pupilExpansion().passes == 5,"nested ink and inner silhouette split the prior shutter budget")
    if let path = ProcessInfo.processInfo.environment["ANIMUSE_PUPIL_GROW_EVIDENCE"] {
        let url = URL(fileURLWithPath:path,isDirectory:true).appendingPathComponent(pinhole ? "routed-pinhole.animuse" : "routed-parallel.animuse")
        try JSONEncoder().encode(reopened).write(to:url)
    }
    try PupilRoutedInkFixture.toggle(&next,on:false)
    prove(next == original, "restoring the flag preserves all layer IDs, clocks, art and routing")
    let root = reopened.layers.first { $0.name == PupilGrowFixture.growTarget }!
    var bad = reopened
    do {
        try MaskStackEdit.apply(.set(target:root.id,entries:root.maskStencils+[resolved[1]]),in:&bad)
        fatalError("cross-folder raw source accepted")
    } catch CompositeMaskGraph.Problem.expandedPupil { prove(bad == reopened,"cross-folder sampling refuses without partial mutation") }
}
print("PASS \(checks-routedStart) routed ink growth, original unmodified, and cross-folder refusal.")

let pngStart = checks
for (name,swapped) in [("plate",false),("plate-rgb-swapped",true)] {
    var p = try PupilPNGFixture.base(swapped:swapped)
    try PupilPNGFixture.apply(to:&p)
    let reopened = try ProjectFile.decode(JSONEncoder().encode(p))
    let raw = reopened.layers.first { $0.name == PupilPNGFixture.name }!
    try StandaloneSVG.checkRaster(reopened)
    prove(reopened == p && CompositeMaskGraph.isPupilAlphaPNG(raw,in:reopened),
          "only embedded unbound 48x40 RGBA plate is admitted to native and reference optical output")
    do { try StandaloneSVG.check(reopened); fatalError("private ray escaped into user SVG") }
    catch ProjectedMatteOutput.Problem.pupilRaster { prove(true,"publish only native optical raster") }
    if let path = ProcessInfo.processInfo.environment["ANIMUSE_PUPIL_GROW_EVIDENCE"] {
        let root = URL(fileURLWithPath:path,isDirectory:true)
        try JSONEncoder().encode(reopened).write(to:root.appendingPathComponent(name+".animuse"))
    }
    for bad in 0..<5 {
        var edit = reopened
        let slot = edit.layerIndex(raw.id)!
        switch bad {
        case 0: edit.layers[slot].visible = true
        case 1: edit.layers[slot].anim.scaleX.keys = [Keyframe(time:0,value:1.1,easing:.linear)]
        case 2: edit.camera.multiplane?.camera3D = Camera3D()
        case 3: edit.assets[0].pngBase64 = "data:external"
        default: edit.camera.zoom.keys = [Keyframe(time:0,value:1.5,easing:.linear)]
        }
        do { _ = try CompositeMaskGraph.plan(edit); fatalError("unsupported raw PNG source accepted") }
        catch CompositeMaskGraph.Problem.expandedPupil { prove(true,"scope rejected without rendering a fallback") }
    }
}
print("PASS \(checks-pngStart) bounded embedded pupil PNG admission and refusals.")

let revisionStart = checks
for pinhole in [false,true] {
    let input = try MatteRevisionFixture.base(pinhole:pinhole)
    let target = input.layers.first { $0.name == MatteRevisionFixture.target }!
    let fold = input.layers.first { $0.name == "折痕" }!
    let frame = input.layers.first { $0.name == "窗框" }!
    let leaf = input.layers.first { $0.name == "隐藏叶组" }!
    var weighted = input, ordered = input
    try MaskStackEdit.revise(target:target.id,source:fold.id,.strength(0.24),in:&weighted)
    try MaskStackEdit.revise(target:target.id,source:frame.id,.before(leaf.id),in:&ordered)
    prove(weighted == MatteRevisionFixture.expected(input,sequence:false),"edit one strength scalar only")
    prove(ordered == MatteRevisionFixture.expected(input,sequence:true),"move one existing row across a page; keep flags")
    try StandaloneSVG.checkRaster(weighted)
    try StandaloneSVG.checkRaster(ordered)
    for (name,p) in [("mask-original",input),("mask-strength",weighted),("mask-order",ordered)] {
        let saved = try ProjectFile.decode(JSONEncoder().encode(p))
        prove(saved == p,"authored stack changes stay editable after reopen")
        if pinhole, let directory = ProcessInfo.processInfo.environment["ANIMUSE_PUPIL_GROW_EVIDENCE"] {
            let root = URL(fileURLWithPath:directory,isDirectory:true)
            try JSONEncoder().encode(saved).write(to:root.appendingPathComponent(name+".animuse"))
        }
    }
    var bad = input
    for op in [MaskStackEdit.Revision.strength(.nan),.after(frame.id),.before(UUID())] {
        do {
            try MaskStackEdit.revise(target:target.id,source:frame.id,op,in:&bad)
            fatalError("invalid named matte patch accepted")
        } catch MaskStackEdit.Problem.settings { prove(bad == input,"invalid range, ambiguous anchor and missing source are atomic") }
    }
}
print("PASS \(checks-revisionStart) exact single-row mask strength/order, reload and atomic refusal.")

let registrationStart = checks
let plateOriginal = try PupilPlateRegistrationFixture.base()
let plateSource = plateOriginal.layers.first { $0.name == PupilPlateRegistrationFixture.source }!
let plateReceiver = plateOriginal.layers.first { $0.name == PupilPlateRegistrationFixture.target }!
func plateBasis(_ degrees:Int,x:Double,y:Double) -> (Vec2,Vec2) {
    switch degrees {
    case 0: return (Vec2(x,0),Vec2(0,y))
    case 90: return (Vec2(0,x),Vec2(-y,0))
    case 180: return (Vec2(-x,0),Vec2(0,-y))
    case 270: return (Vec2(0,-x),Vec2(y,0))
    default:
        let angle = Double(degrees) * .pi / 180
        return (Vec2(x*cos(angle),x*sin(angle)),Vec2(-y*sin(angle),y*cos(angle)))
    }
}
func assertPlateBasis(_ matrix:AffineTransform,angle:Int,x:Double,y:Double,_ evidence:String) {
    let (u,v) = plateBasis(angle,x:x,y:y)
    prove((matrix.applyVector(Vec2(1,0))-u).length < 1e-10 &&
          (matrix.applyVector(Vec2(0,1))-v).length < 1e-10,evidence)
}
for degree in -1...360 {
    let value = MaskStackEdit.PupilPlateRegistration(degrees:degree,mirrored:true,mirroredY:true)
    prove((value != nil) == (0...359).contains(degree),"registration never rounds or wraps angles")
}
for (suffix,angle,mirror,mirrorY) in PupilPlateRegistrationFixture.variants {
    var p = plateOriginal
    if angle != 0 || mirror || mirrorY {
        let desired = MaskStackEdit.PupilPlateRegistration(degrees:angle,mirrored:mirror,mirroredY:mirrorY)!
        try MaskStackEdit.registerPupilPlate(target:plateReceiver.id,source:plateSource.id,desired,in:&p)
    }
    let saved = try ProjectFile.decode(JSONEncoder().encode(p))
    try StandaloneSVG.checkRaster(saved)
    prove(saved == PupilPlateRegistrationFixture.expected(plateOriginal,angle:angle,mirror:mirror,mirrorY:mirrorY),
          "rotation/reflection never writes XY, alpha source bytes, cutoff, or another layer")
    let registered = MaskStackEdit.pupilPlateRegistration(target:plateReceiver.id,source:plateSource.id,in:saved)
    prove(registered?.degrees == angle && registered?.mirrored == mirror && registered?.mirroredY == mirrorY,
          "eligibility after round-trip retains fixed registration and mirror independently")
    for t in [0.0,1.5/24,3.0/24] {
        let matrix = Pose(project:saved,time:t).layerTransform[plateSource.id]!
        let x = mirror ? -1.0 : 1.0
        let y = mirrorY ? -1.0 : 1.0
        assertPlateBasis(matrix,angle:angle,x:x,y:y,"sampled center basis preserves both signed axes")
        for eye in [StereoEye.left,.right] {
            for tap in [Vec2(-0.24,0.17),Vec2(0.32,-0.20)] {
                let ray = try Pose.projectedPupil(project:saved.stereoView(eye),time:t,tap:tap)
                let signed = ray.layerTransform[plateSource.id]!
                assertPlateBasis(signed,angle:angle,x:x,y:y,"each eye's sampled optical ray retains the source-local basis")
            }
        }
    }
    do { try StandaloneSVG.check(saved); fatalError("portable SVG claimed to reproduce optical PNG mirror") }
    catch ProjectedMatteOutput.Problem.pupilRaster { prove(true,"standalone file refuses unsupported pupil optics") }
    if mirror || mirrorY {
        var restored = saved
        try MaskStackEdit.registerPupilPlate(target:plateReceiver.id,source:plateSource.id,
            .init(degrees:0,mirrored:false)!,in:&restored)
        prove(restored == plateOriginal,"native reset restores original project byte fields")
        var disabled = saved
        disabled.camera.multiplane?.enabled = false
        let disabledBasis = Pose(project:disabled,time:0).layerTransform[plateSource.id]!
        assertPlateBasis(disabledBasis,angle:angle,x:1,y:1,
                         "disabled optics keep original empty-scale priority for both axes")
    }
    if let path = ProcessInfo.processInfo.environment["ANIMUSE_PUPIL_GROW_EVIDENCE"] {
        let url = URL(fileURLWithPath:path,isDirectory:true).appendingPathComponent("register-"+suffix+".animuse")
        try JSONEncoder().encode(saved).write(to:url)
    }
}
var sharedPlate = plateOriginal
var another = plateReceiver; another.id = UUID(); another.name = "另一个原始接收"; another.order += 100
sharedPlate.layers.append(another)
let unchangedPlate = sharedPlate
do {
    try MaskStackEdit.registerPupilPlate(target:plateReceiver.id,source:plateSource.id,
        .init(degrees:270,mirrored:false)!,in:&sharedPlate)
    fatalError("shared PNG geometry would move another receiver")
} catch MaskStackEdit.Problem.plateRegistration { prove(sharedPlate == unchangedPlate,"shared source refusal is atomic") }
var ordinary = plateOriginal
var unrelatedPNG = plateSource; unrelatedPNG.id = UUID(); unrelatedPNG.name = "普通图层"
unrelatedPNG.anim.scaleX = Track(defaultValue:-1); unrelatedPNG.anim.scaleY = Track(defaultValue:-1)
unrelatedPNG.visible = true; unrelatedPNG.order += 100
ordinary.layers.append(unrelatedPNG)
let oldOrdinary = Pose(project:ordinary,time:0).layerTransform[unrelatedPNG.id]!
prove(oldOrdinary.applyVector(Vec2(1,0)) == Vec2(1,0) &&
      oldOrdinary.applyVector(Vec2(0,1)) == Vec2(0,1),
      "unrelated visible images do not inherit a different empty-scale convention")
for (angle,sx,sy,keyRotation,keyY) in [
    (-1.0,1.0,1.0,false,false),(270.0,-1.2,1.0,false,false),(89.5,-1.0,1.0,false,false),
    (360.0,1.0,1.0,false,false),(-90.0,1.0,-1.0,false,false),
    (37.0,-1.0,1.0,true,false),(90.0,-1.0,1.0,true,false),(180.0,1.0,-1.2,false,false),(180.0,-1.0,-1.0,false,true)
] {
    var bad = plateOriginal
    let i = bad.layerIndex(plateSource.id)!
    bad.layers[i].anim.rotation.defaultValue = angle
    bad.layers[i].anim.scaleX.defaultValue = sx
    bad.layers[i].anim.scaleY.defaultValue = sy
    if keyRotation { bad.layers[i].anim.rotation.setKey(time:0,value:270,easing:.linear) }
    if keyY { bad.layers[i].anim.scaleY.setKey(time:0,value:-1,easing:.linear) }
    do { _ = try CompositeMaskGraph.plan(bad); fatalError("non-isometric or animated plate admitted") }
    catch CompositeMaskGraph.Problem.expandedPupil { prove(true,"reject non-isometric or animated bitmap without fallback") }
}
print("PASS \(checks-registrationStart) PNG whole-degree registration, exact source preservation and atomic refusal.")

let offsetStart = checks
let shift = Vec2(0.5,-0.75)
for (_,angle,mirror,mirrorY) in PupilPlateRegistrationFixture.variants {
    let original = PupilPlateRegistrationFixture.expected(plateOriginal,angle:angle,mirror:mirror,mirrorY:mirrorY)
    var edited = original
    try MaskStackEdit.offsetPupilPlate(target:plateReceiver.id,source:plateSource.id,shift,in:&edited)
    prove(edited == PupilPlateOffsetFixture.expected(original,shift),"only native image bounds and local pivot translate")
    let reopened = try ProjectFile.decode(JSONEncoder().encode(edited))
    let corner = Vec2(plateSource.bounds.minX,plateSource.bounds.minY)
    for t in [0.0,1.5/24,3.0/24] {
        for eye in [StereoEye.left,.right] {
            for tap in [Vec2(-0.24,0.17),Vec2(0.32,-0.20)] {
                let a = try Pose.projectedPupil(project:original.stereoView(eye),time:t,tap:tap)
                let b = try Pose.projectedPupil(project:reopened.stereoView(eye),time:t,tap:tap)
                let x = a.layerTransform[plateSource.id]!.apply(corner)
                let y = b.layerTransform[plateSource.id]!.apply(corner+shift)
                prove((y-x-shift).length < 1e-9,"offset is stage-aligned at every eye/tap, not rotated with source axes")
            }
        }
    }
    try MaskStackEdit.offsetPupilPlate(target:plateReceiver.id,source:plateSource.id,-shift,in:&edited)
    prove(edited == original,"subpixel move and exact reverse restore every field")
}
for (_,delta) in [("no-op",Vec2.zero),("stretch",Vec2(0.1,0.5)),("unbounded",Vec2(64.25,0)),("nonfinite",Vec2(.infinity,0))] {
    var attempt = plateOriginal
    do {
        try MaskStackEdit.offsetPupilPlate(target:plateReceiver.id,source:plateSource.id,delta,in:&attempt)
        fatalError("unsafe plate offset admitted")
    } catch MaskStackEdit.Problem.plateOffset { prove(attempt == plateOriginal,"offset validation atomic") }
}
do {
    try MaskStackEdit.offsetPupilPlate(target:plateReceiver.id,source:plateSource.id,shift,in:&sharedPlate)
    fatalError("shared plate offset moved another receiver")
} catch MaskStackEdit.Problem.plateOffset { prove(sharedPlate == unchangedPlate,"shared plate offset is atomic") }

for (suffix,angle,mirror,mirrorY,delta) in PupilPlateOffsetFixture.variants {
    let original = PupilPlateRegistrationFixture.expected(plateOriginal,angle:angle,mirror:mirror,mirrorY:mirrorY)
    var moved = original
    try MaskStackEdit.offsetPupilPlate(target:plateReceiver.id,source:plateSource.id,delta,in:&moved)
    try StandaloneSVG.checkRaster(moved)
    do { try StandaloneSVG.check(moved); fatalError("portable SVG cannot integrate the repositioned optical plate") }
    catch ProjectedMatteOutput.Problem.pupilRaster { prove(true,"offset does not enable unsafe portable mode") }
    if let directory = ProcessInfo.processInfo.environment["ANIMUSE_PUPIL_GROW_EVIDENCE"] {
        let root = URL(fileURLWithPath:directory,isDirectory:true)
        for (tag,project) in [(suffix,moved),(suffix+"-base",original)] {
            try JSONEncoder().encode(project).write(to:root.appendingPathComponent("register-"+tag+".animuse"))
        }
    }
}
print("PASS \(checks-offsetStart) static fractional offset checks, preserved keyed motion and independent signed rays.")
