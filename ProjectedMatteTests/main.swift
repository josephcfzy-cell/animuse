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
    try reject(highAperture,"aperture rejected")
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
    var forbidden = highAperture
    do {
        try StereoEdit.set(baselineMM:380,convergenceM:9,layout:.pair,swapEyes:false).apply(to:&forbidden)
        fatalError("Stereo authoring allowed defocus with a projected matte")
    } catch CompositeMaskGraph.Problem.depth {
        prove(forbidden == highAperture,"combined defocus refuses stereo atomically")
    }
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
    prove(s.project == freeze,"unavailable camera edit cannot leave unsavable scene")
    let lensPose = Pose(project:s.project,time:0.5)
    if pinhole {
        prove(lensPose.perspectiveLayer(at:Vec2(96,64),in:s.project) != s.cover,
              "bounds-only picking cannot masquerade as composited alpha")
    }
}
print("PASS \(checks) real source checks: \(projected) projected-sheet coordinate samples, \(verifiedPixels) alpha-oracle samples, peak \(geometryPeak)px homogeneous precision. iOS Metal not run.")
