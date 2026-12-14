import Foundation

@main struct Checks {
    static var checks = 0
    static var folder: URL { ProjectStore.exportsDirectory }
    static func expect(_ value: Bool, _ line: Int = #line) {
        precondition(value, "Stereo check failed at \(line)")
        checks += 1
    }
    static func rejects(_ body: () throws -> Void, _ line: Int = #line) {
        do { try body(); fatalError("Expected rejection at \(line)") } catch { checks += 1 }
    }
    static func close(_ a: Double, _ b: Double, _ line: Int = #line) {
        expect(abs(a - b) < 1e-7, line)
    }
    static func scene() -> Project {
        var p = Project(name: "Stereo calibration")
        p.canvasWidth = 320; p.canvasHeight = 180; p.duration = 2; p.fps = 24
        func layer(_ name: String, _ color: String, _ x: Double, _ y: Double, _ z: Double, _ w: Double) -> Layer {
            let r = Rect(center: Vec2(x, y), size: Vec2(w, 24))
            let art = VectorArt(shapes: [VectorShape(fillHex: color, commands: Shapes.rect(r))])
            var l = Layer(name: name, kind: .vector, art: art, bounds: art.bounds)
            l.planeDistance = z
            return l
        }
        let parent = Layer(name: "parent", kind: .group)
        var red = layer("near", "#FF0000", 75, 36, 4, 26)
        red.anim.x.setKey(time:0, value:0, easing:.linear)
        red.anim.x.setKey(time:1, value:60)
        red.parentID = parent.id; red.planeDistance = nil
        let green = layer("zero", "#00FF00", 155, 77, 10, 26)
        let blue = layer("far", "#0000FF", 239, 118, 25, 26)
        let translucent = layer("alpha", "#E2721680", 84, 154, 10, 16)
        var matte = layer("matte", "#FFFFFF", 206, 154, 4, 14)
        matte.visible = false
        var subject = layer("masked", "#FF00FF", 206, 154, 25, 82)
        subject.maskLayerID = matte.id
        p.layers = [parent, red, green, blue, translucent, matte, subject]
        p.layers[0].planeDistance = 4; p.layers[0].childIDs = [red.id]
        return p
    }
    static func optics(_ p: Project) throws {
        var test = p
        for (axis, value) in [(Camera3DEdit.Channel.orbitYaw,24.0),(.orbitPitch,-17),(.yaw,-8),(.pitch,8),(.roll,21),(.fov,51),(.dolly,1)] {
            try Camera3DEdit.key(axis,axis.initial).apply(to:&test,at:0)
            try Camera3DEdit.key(axis,value).apply(to:&test,at:1)
        }
        let l = try test.stereoView(.left), r = try test.stereoView(.right)
        for i in 0...20 {
            let t = Double(i)/20
            let a = Pose(project:l,time:t).depthPlanes!.frame!
            let b = Pose(project:r,time:t).depthPlanes!.frame!
            let m = Pose(project:test,time:t).depthPlanes!.frame!
            let sample = try StereoProbe(test,at:t)
            expect(sample.samples.count == 3 && sample.gate != nil)
            close(sample.gate!.origin.y,m.eyeZ)
            close(sample.gate!.origin.x,(m.eyeXY.x-160)*m.metresPerPixel)
            for target in sample.samples {
                let dx = m.focalPixels * 0.24 * (1/target.metres - 0.1)
                close(target.left!.x,dx/2); close(target.right!.x,-dx/2)
                close(target.delta!.x,dx); close(target.delta!.y,0)
            }
            for z in [4.0,10,25] {
                let pa = a.plane(at:z), pb = b.plane(at:z), pm = m.plane(at:z)
                for v in [Vec2(74,51),Vec2(160,90),Vec2(249,143)] {
                    let x = pa.screen(v)!, y = pb.screen(v)!, center = pm.screen(v)!
                    let w = pm.w.x*v.x + pm.w.y*v.y + pm.w.z
                    close(x.y,y.y); close(y.y,center.y)
                    close((x.x+y.x)/2,center.x)
                    close(x.x-y.x,m.focalPixels*0.24*(1/w-0.1))
                    close(tryUnwrap(pa.unproject(x)).distance(to:v),0)
                    close(tryUnwrap(pb.unproject(y)).distance(to:v),0)
                    let mask = a.plane(at:16)
                    let source = pa.onto(mask)!.apply(v)
                    close(tryUnwrap(mask.screen(source)).distance(to:x),0)
                }
            }
        }
        expect(try test.stereoOrbit(yaw: 32,pitch: -11).camera != test.camera)
        rejects { _ = try test.stereoOrbit(yaw: 75,pitch: 0) }
        let original = test.camera.multiplane!.camera3D!
        try StereoEdit.clear.apply(to:&test)
        expect(test.camera.multiplane?.camera3D == original)
        rejects { _ = try test.stereoView(.right) }
    }

    static func calibration(_ p: Project) throws {
        let original = p
        let plain = try StereoProbe(p,at:0)
        expect(plain.samples.map(\.metres) == [5,10,20] && plain.gate == nil)
        for target in plain.samples {
            close(target.delta!.x,160 * sqrt(3) * 0.24 * (1 / target.metres - 0.1))
            close(target.delta!.y,0)
        }
        var swapped = p
        swapped.camera.zoom.setKey(time:0, value:1.5)
        swapped.camera.multiplane?.stereo?.swapEyes = true
        let reversed = try StereoProbe(swapped,at:0)
        for (a,b) in zip(plain.samples,reversed.samples) {
            close(b.left!.x, a.right!.x * 1.5)
            close(b.right!.x, a.left!.x * 1.5)
        }
        expect(reversed.summary.contains("交换眼序"))
        var zero = swapped
        zero.camera.multiplane?.stereo?.baselineMM = 0
        for c in [2.0,10,100] {
            zero.camera.multiplane?.stereo?.convergenceM = c
            let result = try StereoProbe(zero,at:0)
            expect(result.samples.count == (c == 10 ? 3 : 2))
            expect(result.samples.allSatisfy { $0.delta == .zero })
            expect(result.summary.contains("眼距为零"))
        }
        for d in [-80.0,-12,0,1,1.75] {
            let orbit = try p.stereoOrbit(yaw:0,pitch:0,dolly:d)
            let view = try StereoProbe(orbit,at:0)
            let gate = view.gate!
            close(gate.origin.x,0); close(gate.origin.y,d)
            close(gate.left.x,-10/sqrt(3)); close(gate.right.x,10/sqrt(3))
            close(gate.left.y,d+10); close(gate.right.y,d+10)
            close(view.samples[0].delta!.x,plain.samples[0].delta!.x)
            expect(orbit.layers == original.layers && orbit.assets == original.assets)
        }
        for d in [-80.1,1.751,Double.infinity,Double.nan] {
            rejects { _ = try p.stereoOrbit(yaw:0,pitch:0,dolly:d) }
        }
        for t in [-0.1,p.duration+0.01,Double.infinity,Double.nan] {
            rejects { _ = try StereoProbe(p,at:t) }
        }
        rejects { _ = try StereoProbe(scene(),at:0) }
        var side = try p.stereoOrbit(yaw:45,pitch:0)
        side.camera.multiplane?.camera3D?.yaw.defaultValue = 45
        side.camera.multiplane?.stereo?.baselineMM = 0
        let edge = try StereoProbe(side,at:0)
        expect(edge.samples.allSatisfy { $0.delta == nil } && edge.summary.contains("无法投影"))
        expect(original == p && p.camera.multiplane?.camera3D == nil)
    }

    static func tryUnwrap(_ v: Vec2?) -> Vec2 { v! }

    @MainActor static func main() async throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let original = scene()
        let data = try JSONEncoder().encode(original)
        expect(!String(decoding: data,as:UTF8.self).contains("stereo"))
        expect(try ProjectFile.decode(data) == original)
        let vm = AppModel(); vm.project = original; vm.isPlaying = true
        let edit = StereoEdit.set(baselineMM:240, convergenceM:10, layout:.pair, swapEyes:false)
        try vm.saveStereo(edit)
        expect(vm.history == [original]); expect(!vm.isPlaying)
        try vm.saveStereo(edit)
        expect(vm.history.count == 1)
        let p = vm.project
        let config = p.camera.multiplane!.stereo!
        var left = try p.stereoView(.left)
        let right = try p.stereoView(.right)
        let l = Pose(project:left,time:0), r = Pose(project:right,time:0)
        let id = p.layers[1].id
        close(l.layerTransform[id]!.tx-r.layerTransform[id]!.tx,320 * sqrt(3)/2 * 0.24 * 0.15)
        close(l.layerTransform[p.layers[2].id]!.tx,0)
        expect(l.layerTransform[p.layers[3].id]!.tx < 0)
        expect(try ProjectFile.decode(JSONEncoder().encode(left)) == p)
        try ProjectPack.save(p, audioURL:nil, to:folder.appendingPathComponent("calibration.animuse-pack"))
        let reopened = try ProjectPack.load(Data(contentsOf:folder.appendingPathComponent("calibration.animuse-pack"))).0
        expect(reopened == p)
        try JSONEncoder().encode(p).write(to:folder.appendingPathComponent("calibration.animuse"))
        left.camera.multiplane?.stereo?.convergenceM = -1
        rejects { _ = try ProjectFile.decode(JSONEncoder().encode(left)) }
        for baseline in [-0.1,401,.infinity,.nan] {
            rejects { try vm.saveStereo(.set(baselineMM:baseline,convergenceM:10,layout:.pair,swapEyes:false)) }
        }
        expect(vm.project == p && vm.history.count == 1)
        try optics(p)
        try calibration(p)
        try await stereoMeshes()
        var job = StereoDelivery(settings:config, first:1, last:3, channels:true)
        vm.renderQueue.isRunning = true
        rejects { _ = try vm.startStereoDelivery(job) }
        vm.renderQueue.isRunning = false
        let export = try vm.startStereoDelivery(job)
        rejects { _ = try vm.startStereoDelivery(job) }
        await vm.exportTask?.value
        expect(vm.exportEpoch == export && vm.exportResult != nil && vm.exportTask == nil && vm.history.count == 1)
        let output = vm.exportResult!
        let entries = try ZipReader.read(Data(contentsOf:output))
        expect(entries.count == 31)
        try FileManager.default.moveItem(at: output, to: folder.appendingPathComponent("controller.zip"))
        try vm.saveStereo(.clear)
        expect(vm.project.camera.multiplane?.stereo == nil && vm.history.last == p)
        vm.project = p
        job.channels = false; job.output = .mov
        rejects { _ = try job.plan(p) }
        job.settings.layout = .sideBySide
        job.standard = .palI
        rejects { _ = try job.plan(p) }
        job.standard = .ntsc
        let rate = try job.plan(p)
        close(rate.seconds(30_000),1_001)
        expect(rate.width == 1440 && rate.height == 480 && rate.totalFrames == 60)
        job.standard = .project
        let movieID = try vm.startStereoDelivery(job)
        await vm.exportTask?.value
        expect(vm.exportEpoch == movieID && vm.exportResult != nil)
        try FileManager.default.moveItem(at: vm.exportResult!, to: folder.appendingPathComponent("controller.mov"))
        job.output = .tiff
        job.first = 23; job.last = 48
        rejects { _ = try job.plan(p) }
        job.first = nil; job.last = nil
        var huge = p; huge.duration = 100_000
        rejects { _ = try job.plan(huge) }
        let bad = folder.appendingPathComponent("bad.zip")
        rejects {
            _ = try job.write(p,to:bad,prepare:{ _ in },render:{ _,_,_,_ in [] },progress:{ _ in })
        }
        expect(!FileManager.default.fileExists(atPath: bad.path))
        let task = Task.detached {
            try job.write(p,to:bad,prepare:{ _ in },render:{ _,_,w,h in [UInt8](repeating: 0,count:4*w*h) },
                          progress: { _ in withUnsafeCurrentTask { $0?.cancel() } })
        }
        do { _ = try await task.value; fatalError("Expected cancellation") } catch is CancellationError { checks += 1 }
        expect(!FileManager.default.fileExists(atPath:bad.path))
        expect(try !FileManager.default.contentsOfDirectory(atPath:folder.path).contains(where: { $0.hasPrefix(".stereo-") }))
        try await soundtrack(p)
        try Daybreak.save(folder)
        print("PASS Stereo \(checks) checks · rolled off-axis optics, masks, calibration, controller ZIP & MOV, timing, cancellation, daybreak")
    }
}

extension Checks {
    @MainActor static func soundtrack(_ p: Project) async throws {
        let vm = AppModel()
        var job = StereoDelivery(settings: p.camera.multiplane!.stereo!, output:.mov,
                                 first:1, last:3, includeAudio:true)
        job.settings.layout = .sideBySide
        vm.project = p
        rejects { _ = try vm.startStereoDelivery(job) }
        var samples = [Float]()
        for i in 0..<14_013 {
            samples.append(Float(i % 367 - 183)/200)
            samples.append(Float(i % 199 - 99)/125)
        }
        let source = try VoiceSamples.encodeWAV(samples, sampleRate:48_000, channels:2)
        let url = folder.appendingPathComponent("printed.wav")
        try source.write(to:url)
        var printProject = p
        printProject.audio = AudioTrack(fileName:"printed.wav", displayName:"Applied", duration:14_013.0/48_000)
        vm.project = printProject
        job.output = .tiff
        rejects { _ = try vm.startStereoDelivery(job) }
        job.output = .mov
        for (label, standard, first, last) in [
            ("source", StereoStandard.project, 1, 3), ("pal", .pal, 2, 4),
            ("ntsc-a", .ntsc, 1, 3), ("ntsc-b", .ntsc, 4, 6), ("padding", .project, 6, 8)
        ] {
            job.standard = standard; job.first = first; job.last = last
            let epoch = try vm.startStereoDelivery(job)
            await vm.exportTask?.value
            expect(vm.exportEpoch == epoch && vm.exportResult != nil && vm.exportTask == nil)
            expect(vm.project == printProject && vm.history.isEmpty)
            let output = folder.appendingPathComponent(label + ".mov")
            try FileManager.default.moveItem(at:vm.exportResult!,to:output)
        }
        expect(try Data(contentsOf:url) == source)
        job.first = 10; job.last = 10
        _ = try vm.startStereoDelivery(job)
        await vm.exportTask?.value
        expect(vm.exportResult == nil && vm.exportTask == nil && vm.exportMessage != nil)
        job.first = 1; job.last = 1
        vm.project.audio?.fileName = "broken.wav"
        let invalid = folder.appendingPathComponent("broken.wav")
        for bad in [Data(source.prefix(40)),Data(source.dropLast()),
                    try VoiceSamples.encodeWAV(samples,sampleRate:44_100,channels:2),
                    try VoiceSamples.encodeWAV(samples,sampleRate:48_000,channels:1)] {
            try bad.write(to:invalid)
            _ = try vm.startStereoDelivery(job)
            await vm.exportTask?.value
            expect(vm.exportResult == nil && vm.exportTask == nil && vm.exportMessage != nil)
        }
        expect(try !FileManager.default.contentsOfDirectory(atPath:folder.path).contains(where:{ $0.hasPrefix(".stereo-") }))
        print("PASS Stereo MOV controller: applied mix, 24/PAL/NTSC, split, padding, mute, malformed and missing")
    }
}
