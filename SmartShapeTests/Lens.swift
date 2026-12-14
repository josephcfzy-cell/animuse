
func smartLensTests() throws {
    let initial = checks
    let all = Set(SmartProperty.allCases.filter { $0.optic != nil })
    let covered = Set(SmartLensFixture.allCases.flatMap { $0.rows.map { $0.0 } })
    check(all == covered && all.count == 13)
    for scene in SmartLensFixture.allCases {
        let base = scene.base(), driver = base.bones[0].id
        let model = AppModel()
        model.project = base
        try model.commitSmartDial("相机",epoch:model.documentEpoch,revision:model.revision) {
            try scene.record(&$0)
        }
        let edited = model.project
        check(edited.camera.multiplane == base.camera.multiplane && edited.layers == base.layers)
        check(edited.camera.smartChannels?.count == scene.rows.count)
        check(model.history.undo(current:edited,time:0)?.0 == base)
        check(model.history.redo(current:base,time:0)?.0 == edited)
        let opened = try scene.save(edited,route:"editor",dir:out)
        check(opened == edited)
        for i in Array(0...48) + [0,48,24,6,42,0] {
            let u = Double(i)/48, t = 2*u
            let pose = Pose(project:opened,time:t)
            let depth = pose.depthPlanes!, lens = depth.resolvedLens
            near(pose.dialRotations[driver]!,60*u)
            near(depth.focus, 7 + (scene == .orbit ? u : 8*u))
            switch scene {
            case .orbit:
                let rig = lens.camera3D!
                near(rig.sample(.orbitYaw,at:t),15*u)
                near(rig.sample(.orbitPitch,at:t),-4*u)
                near(rig.sample(.yaw,at:t),-3*u)
                near(rig.sample(.pitch,at:t),u)
                near(rig.sample(.roll,at:t),-1+7*u)
                near(rig.sample(.fov,at:t),61-5*u)
                near(rig.sample(.dolly,at:t),0.8*u)
                near(depth.frame!.focalPixels,320/tan((61-5*u)*Double.pi/360))
                near(depth.frame!.yaw,12*u*Angle.deg2rad)
                near(depth.frame!.pitch,-3*u*Angle.deg2rad)
                for layer in opened.layers {
                    let matrix = depth[layer.id]!.pinhole!
                    near(matrix.unproject(matrix.screen(layer.pivot)!)!,layer.pivot)
                }
            case .parallel:
                near(lens.perspective,0.1+0.8*u)
                near(lens.aperture,8+14*u)
                for layer in opened.layers {
                    let z = layer.planeDistance!
                    near(depth[layer.id]!.sigma,(8+14*u)*abs(10/z-10/(7+8*u)))
                    near(depth[layer.id]!.magnification,1+(0.1+0.8*u)*(10/z-1))
                }
            case .iris:
                let optical = lens.photoDefocus!
                let mm = 140+56*u, iris = 1.8+0.7*u, sensor = 44-20*u
                near(optical.fNumber(at:t),iris)
                near(optical.focalMM,mm); near(optical.sensorMM,sensor)
                let focus = (7+8*u)*1000
                for layer in opened.layers {
                    let z = layer.planeDistance!*1000
                    let mmDiameter = mm*mm*abs(z-focus)/(iris*z*(focus-mm))
                    near(depth[layer.id]!.sigma, mmDiameter*160/sensor)
                }
            }
        }
        for (key,delta) in scene.rows {
            let optical = key.optic!
            var p = opened
            reject { try p.setSmartChannel(target:nil,driver:driver,property:key,angle:45,delta:optical.span+0.1) }
            reject { try p.setSmartChannel(target:nil,driver:driver,property:key,angle:45,delta:.nan) }
            reject { try p.setSmartChannel(target:p.layers[0].id,driver:driver,property:key,angle:45,delta:delta) }
            check(p == opened)
            var damaged = p
            let slot = damaged.camera.smartChannels!.firstIndex(where: { $0.property == key })!
            damaged.camera.smartChannels![slot].stops[0].delta = optical.span+0.125
            reject { _ = try ProjectFile.decode(JSONEncoder().encode(damaged)) }
            try p.setSmartChannel(target:nil,driver:driver,property:key,angle:-45,delta:optical.span)
            try p.keySmartDriver(driver:driver,angle:-45,time:0)
            let upper = Pose(project:p,time:0).depthPlanes!.resolvedLens
            near(optical.value(in:upper,at:0)!,optical.range.upperBound)
            try p.setSmartChannel(target:nil,driver:driver,property:key,angle:-45,delta:-optical.span)
            let lower = Pose(project:p,time:0).depthPlanes!.resolvedLens
            near(optical.value(in:lower,at:0)!,optical.range.lowerBound)
            // A second controller cancels the first. Per-controller
            // saturation would be order-sensitive and miss the baseline.
            let other = Bone(name:"增益")
            p.bones.append(other)
            try p.setSmartChannel(target:nil,driver:other.id,property:key,angle:30,delta:optical.span)
            try p.keySmartDriver(driver:other.id,angle:30,time:0)
            let cancelled = Pose(project:p,time:0).depthPlanes!.resolvedLens
            near(optical.value(in:cancelled,at:0)!,optical.value(in:base.camera.multiplane!,at:0)!)
            p.removeBone(other.id)
            p.camera.multiplane?.enabled = false
            let paused = p
            reject { try p.setSmartChannel(target:nil,driver:driver,property:key,angle:-45,delta:delta) }
            check(p == paused && Pose(project:p,time:0).depthPlanes == nil)
            try p.removeSmartChannel(target:nil,driver:driver,property:key,angle:-45)
            p.camera.multiplane?.enabled = true
            check(p.camera.smartChannels == edited.camera.smartChannels)
            check(try ProjectFile.decode(JSONEncoder().encode(paused)) == paused)
        }
        // Incompatible optical models never apply a dormant value.
        let incompatible = all.filter { $0.optic!.issue(opened.camera.multiplane) != nil }
        for key in incompatible {
            var p = opened
            reject { try p.setSmartChannel(target:nil,driver:driver,property:key,angle:60,delta:0.1) }
            check(p == opened)
        }
        var clean = opened
        clean.removeBone(driver)
        check(clean.camera.smartChannels == nil)
    }

    // A target-based pull must land on the visible sheet, rather than
    // adding the active dial offset a second time at its destination.
    var rack = SmartLensFixture.parallel.base()
    try SmartLensFixture.parallel.record(&rack)
    let far = rack.layers[0].id
    let duration = MultiplaneEdit.pullEnd(in:rack,at:0,to:15)!
    near(duration,1)
    MultiplaneEdit.pull(far).apply(to:&rack,at:0)
    near(rack.camera.multiplane!.focusDistance(at:1),11.5)
    near(Pose(project:rack,time:1).depthPlanes!.focus,15)
    check(MultiplaneEdit.focusBase(3,offset:7) == nil)
    check(MultiplaneEdit.focusBase(100,offset:105) == 2)
    check(MultiplaneEdit.focusBase(2,offset:-105) == 100)
    let prior = rack
    MultiplaneEdit.pull(far).apply(to:&rack,at:1)
    check(prior == rack)
    // Compare the follow solver, lead/lag neighbours and both eyes against
    // independently keyed camera motion instead of a second smart track.
    var smart = SmartLensFixture.orbit.base()
    var plain = smart
    try SmartLensFixture.orbit.record(&smart)
    var rig = Camera3D()
    for (channel,a,b) in [(Camera3DEdit.Channel.roll,-1.0,6.0),(.fov,61,56),
                           (.orbitYaw,0,15),(.orbitPitch,0,-4),(.yaw,0,-3),(.pitch,0,1),(.dolly,0,0.8)] {
        rig[keyPath:channel.path].keys = [Keyframe(time:0,value:a,easing:.linear),Keyframe(time:2,value:b,easing:.linear)]
    }
    plain.camera.multiplane?.camera3D = rig
    let cue = SubjectCameraCue(id:UUID(),targets:[smart.layers[0].id,smart.layers[2].id],
                               start:0,end:2.25,mode:.frame,margin:0.12,lookAhead:0.25,smooth:0.2,blend:0.1,tracksDepth:true)
    smart.camera.subjectCues = [cue]; plain.camera.subjectCues = [cue]
    smart.camera.multiplane?.stereo = StereoSettings()
    plain.camera.multiplane?.stereo = StereoSettings()
    for eye in [StereoEye.left,.right] {
        let actual = try smart.stereoView(eye), expected = try plain.stereoView(eye)
        for i in 0...24 {
            let t = Double(i)/12
            let a = Pose(project:actual,time:t), b = Pose(project:expected,time:t)
            near(a.camera.center,b.camera.center); near(a.camera.zoom,b.camera.zoom)
            for layer in smart.layers {
                near(a.depthPlanes![layer.id]!.pinhole!.screen(layer.pivot)!,
                     b.depthPlanes![layer.id]!.pinhole!.screen(layer.pivot)!)
            }
        }
    }
    let inspection = try smart.stereoOrbit(yaw:4,pitch:2)
    near(Pose(project:inspection,time:2).depthPlanes!.frame!.yaw,4*Angle.deg2rad)
    check(smart.camera.smartChannels?.count == 7)
    print("PASS R13 EDIT: \(checks-initial) lens checks; 13 camera controls, both signs, multiple drivers, bad data, undo, stereo and subject framing.")
    print("PASS R13 REOPEN: 3 editor packs reopened, all source keys preserved; re-sampled 49 frames plus out-of-order seeks, removed stops and drivers.")
}
try smartLensTests()
