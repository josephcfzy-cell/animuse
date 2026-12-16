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
    try reject(shutter,"shutter cannot strip temporal samples and masquerade as Gaussian")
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
