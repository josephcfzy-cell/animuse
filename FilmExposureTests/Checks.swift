import Foundation

@main
enum FilmExposureChecks {
    static func main() async throws {
        var n = 0
        func check(_ b: Bool, _ text: String = "", line: Int = #line) {
            precondition(b, "Exposure checks line \(line): \(text)")
            n += 1
        }
        func rejects(_ block: () throws -> Void, line: Int = #line) {
            do { try block(); fatalError("Expected rejection line \(line)") }
            catch { n += 1 }
        }
        let folder = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
        func store(_ project: Project, _ stem: String) throws {
            let encoded = try JSONEncoder().encode(project)
            check(try ProjectFile.decode(encoded) == project)
            try encoded.write(to: folder.appendingPathComponent(stem + ".animuse"))
        }
        let vm = AppModel()
        var p = Project(name: "Reference timing")
        p.canvasWidth = 320; p.canvasHeight = 96; p.transparentBackground = true
        p.fps = 24; p.duration = 1
        let art = VectorArt(shapes: [
            VectorShape(fillHex:"#FF8000",commands:Shapes.rect(Rect(minX:0,minY:8,maxX:32,maxY:40))),
            VectorShape(fillHex:"#0000FF80",commands:Shapes.rect(Rect(minX:0,minY:48,maxX:32,maxY:80)))
        ])
        var l = Layer(name:"Velocity", kind:.vector, art:art, bounds:art.bounds)
        l.anim.x.setKey(time:0, value:0, easing:.linear)
        l.anim.x.setKey(time:0.5, value:288)
        p.layers = [l]
        let text = String(decoding: try JSONEncoder().encode(p), as: UTF8.self)
        check(!text.contains("\"exposure\""))
        try store(p, "sharp")
        vm.project = p
        check(try vm.setFilmExposure(angle: 360, samples:12, grain:0, seed:23, phase:0))
        let exposed = vm.project
        try store(exposed, "shutter")
        check(try !vm.setFilmExposure(angle: 360, samples:12, grain:0, seed:23, phase:0))
        check(vm.history.undoStack.count == 1 && vm.pauses == 1 && vm.writes == 1)
        check(exposed.layers == p.layers && exposed.camera.exposure?.samples == 12)
        check(vm.history.undo(current:exposed,time:0)?.0 == p)
        check(vm.history.redo(current:p,time:0)?.0 == exposed)
        for bad in [FilmExposure(angle: -1), .init(angle: 360.01), .init(angle: .infinity),
                    .init(angle:.nan), .init(samples:1), .init(samples:17), .init(grain:-0.1),
                    .init(grain:1.01), .init(grain:.infinity), .init(seed:-1), .init(seed:Int.max),
                    .init(phase:-0.501), .init(phase:0.5001), .init(phase:.nan)] {
            rejects {
                try vm.setFilmExposure(angle:bad.angle, samples:bad.samples, grain:bad.grain,
                                       seed:bad.seed,phase:bad.phase)
            }
            check(vm.project == exposed && vm.writes == 1 && vm.pauses == 1)
        }
        var forged = exposed
        forged.camera.exposure?.samples = 1000
        rejects { try ProjectFile.validate(forged) }
        let corrupt = try JSONEncoder().encode(forged)
        rejects { _ = try ProjectFile.decode(corrupt) }
        check(try vm.setFilmExposure(angle:0,samples:2,grain:0,seed:1,phase:0))
        check(vm.project == p && vm.writes == 2 && vm.pauses == 2)
        let standard = FilmExposure(angle: 180, samples: 8, grain: 0, seed: 0, phase: 0)
        let times = try FilmExposureRenderer.times(project:p, time:0.5, recipe:standard)
        check(times.count == 8)
        for i in times.indices {
            let wanted = 0.5 + (Double(i) - 3.5) / (48 * 8)
            check(abs(times[i] - wanted) < 1e-14)
        }
        var test = p
        test.markers = [Marker(time:0.5,name:"02 · City"),Marker(time:0.25,name:"切镜：原野"),
                        Marker(time:0.75,name:"cut camera B"),Marker(time:0.85,name:"Other")]
        for t in [0.0, 0.25, 0.5, 0.75] {
            let e = try FilmExposureRenderer.times(project:test,time:t,recipe:standard)
            check(e.count == 8 && e.filter { $0 == t }.count == 4 && e.min() == t)
            if t > 0 {
                let before = try FilmExposureRenderer.times(project:test,time:t-0.001, recipe:standard)
                check(before.max()! < t)
            }
        }
        var agent = p
        agent.markers = [Marker(time:0.25,name:"2 · Agent cut"), Marker(time:0.5,name:"2026 · note"),
                         Marker(time:0.75,name:"2 ordinary note")]
        check(try FilmExposureRenderer.times(project:agent,time:0.25,recipe:standard).min()! == 0.25)
        check(try FilmExposureRenderer.times(project:agent,time:0.249999,recipe:standard).max()! < 0.25)
        for noteTime in [0.5,0.75] {
            let notes = try FilmExposureRenderer.times(project:agent,time:noteTime,recipe:standard)
            check(notes.min()! < noteTime && notes.max()! > noteTime)
        }
        let uncut = try FilmExposureRenderer.times(project:test,time:0.85,recipe:standard)
        check(uncut.first! < 0.85 && uncut.last! > 0.85)
        check(try FilmExposureRenderer.times(project:test,time:1,recipe:standard).max()! < 1)
        rejects { _ = try FilmExposureRenderer.times(project:p,time:.nan,recipe:standard) }
        rejects { _ = try FilmExposureRenderer.times(project:p,time:-0.1,recipe:standard) }
        rejects { _ = try FilmExposureRenderer.times(project:p,time:1.01,recipe:standard) }
        var sampled = [Double]()
        let source: [UInt8] = [3,57,113,126]
        let original = try FilmExposureRenderer.render(project:p,time:0.25,width:1,height:1) { _,t,_,_ in
            sampled.append(t); return source
        }
        check(original == source && sampled == [0.25])
        sampled.removeAll()
        let frozen = try FilmExposureRenderer.render(project:exposed,time:0,width:1,height:1) { proj,t,w,h in
            check(proj.camera.exposure == nil && w == 1 && h == 1)
            sampled.append(t); return source
        }
        check(frozen == source && sampled.count == 7, "coalesce six samples at frame zero")
        let bw = try FilmExposureRenderer.render(project:exposed,time:0.25,width:1,height:1) { _,t,_,_ in
            t < 0.25 ? [0,0,0,255] : [255,255,255,255]
        }
        check(bw == [188,188,188,255], "linear 50% grey, not gamma average")
        let fade = try FilmExposureRenderer.render(project:exposed,time:0.25,width:1,height:1) { _,t,_,_ in
            t < 0.25 ? [255,255,255,0] : [0,0,255,255]
        }
        check(fade == [0,0,128,128],"no hidden transparent colour bleed")
        let mixture = try FilmExposureRenderer.render(project:exposed,time:0.25,width:1,height:1) { _,t,_,_ in
            t < 0.25 ? [0,0,128,128] : [255,0,0,255]
        }
        check(mixture == [160,0,118,192], "alpha-weighted radiance, actual \(mixture)")
        rejects { _ = try FilmExposureRenderer.render(project:exposed,time:0,width:2,height:2) { _,_,_,_ in [1,2,3,4] } }
        for pair in [(0,100),(-1,10),(4_096,2_305),(Int.max,Int.max)] {
            rejects { _ = try FilmExposureRenderer.render(project:exposed,time:0,width:pair.0,height:pair.1) { _,_,_,_ in
                fatalError("expected rejection before any render")
            } }
        }
        var grain = p
        grain.camera.exposure = FilmExposure(angle:0,grain:0.65,seed:999,phase:0.5)
        try store(grain,"grain")
        let grey = [UInt8](repeating:128,count:64 * 64 * 4)
        var greyOpaque = grey
        for k in stride(from:3,to:greyOpaque.count,by:4) { greyOpaque[k] = 255 }
        func grained(_ frame: Int, _ seed: Int) throws -> [UInt8] {
            var variant = grain
            variant.camera.exposure?.seed = seed
            var calls = 0
            let bytes = try FilmExposureRenderer.render(project:variant,time:Double(frame)/24,width:64,height:64) { _,t,_,_ in
                calls += 1; check(t == Double(frame)/24); return greyOpaque
            }
            check(calls == 1)
            return bytes
        }
        let g = try grained(7,999)
        check(try g == grained(7,999))
        check(try g != grained(7,998))
        check(try g != grained(8,999))
        let levels = stride(from:0,to:g.count,by:4).map { Double(g[$0]) }
        let mean = levels.reduce(0,+) / Double(levels.count)
        check(abs(mean - 128) < 1.0 && Set(levels).count > 45)
        var monochrome = true
        for k in stride(from:0, to:g.count, by:4) {
            let blue = g[k], green = g[k + 1], red = g[k + 2], alpha = g[k + 3]
            if blue != green || blue != red || alpha != 255 { monochrome = false }
        }
        check(monochrome)
        rejects { _ = try FilmExposureRenderer.render(project:grain,time:0,width:1,height:1) { _,_,_,_ in [] } }
        let translucent = try FilmExposureRenderer.render(project:grain,time:0,width:2,height:1) { _,_,_,_ in
            [200,210,230,0,128,180,255,64]
        }
        check(translucent.prefix(4).allSatisfy { $0 == 0 })
        check(translucent[7] == 64 && translucent[4...6].allSatisfy { $0 <= 64 })
        // Complete 8-bit source domain: exactly preserve stationary valid
        // premultiplied pixels through a twelve-sample exposure.
        var sweep = [UInt8]()
        for a in 0...255 { for b in 0...a { sweep += [UInt8(b),UInt8(a-b),0,UInt8(a)] } }
        check(sweep.count == 128 * 257 * 4)
        let held = try FilmExposureRenderer.render(project:exposed,time:0.25,width:128,height:257) { _,_,_,_ in sweep }
        check(held == sweep)
        var shift = exposed
        shift.camera.exposure?.phase = 0.5
        try store(shift, "ahead")
        shift.camera.exposure?.phase = -0.5
        try store(shift, "behind")
        var cut = exposed
        cut.markers = [Marker(time:0.25,name:"CUT")]
        try store(cut,"cut")
        var camera = exposed
        camera.layers[0].anim.x = Track()
        camera.camera.useTrackCenter = true
        camera.camera.x.setKey(time:0,value:160,easing:.linear)
        camera.camera.x.setKey(time:0.5,value:-128)
        camera.camera.y.defaultValue = 48
        try store(camera,"camera")
        // Per-layer protection is local, not a frozen plate: the second
        // object, camera and ancestors continue to be sampled independently.
        var scene = exposed
        var upper = l
        upper.art = VectorArt(shapes: [art.shapes[0]])
        let lowerArt = VectorArt(shapes: [art.shapes[1]])
        let lower = Layer(name: "Lower", kind: .vector, order: 1, art: lowerArt, bounds: lowerArt.bounds, anim: l.anim)
        scene.layers = [upper,lower]
        let editor = AppModel()
        editor.project = scene
        check(try editor.setFilmExposure(angle: 360, samples: 12, grain: 0, seed: 23, phase: 0,
                                         readout: 1, heldLayers: [upper.id]))
        let protected = editor.project
        check(protected.layers[0].holdLocalShutter == true && protected.layers[1].holdLocalShutter == nil)
        check(protected.camera.exposure?.readout == 1 && protected.layers[0].anim == l.anim)
        check(try !editor.setFilmExposure(angle: 360, samples: 12, grain: 0, seed: 23, phase: 0,
                                          readout: 1, heldLayers: [upper.id]))
        check(editor.writes == 1 && editor.history.undo(current:protected,time:0)?.0 == scene)
        check(editor.history.redo(current:scene,time:0)?.0 == protected)
        try store(protected, "scan-local")
        let heldPack = folder.appendingPathComponent("scan-local.animuse-pack")
        try ProjectPack.save(protected, audioURL: nil, to: heldPack)
        check(try ProjectPack.load(Data(contentsOf:heldPack)).0 == protected)
        for scan in [1.001,-1.001,Double.nan,Double.infinity] {
            rejects { try editor.setFilmExposure(angle: 180, samples: 8, grain: 0, seed: 1, phase: 0,
                                                   readout: scan, heldLayers: []) }
        }
        rejects { try editor.setFilmExposure(angle: 0, samples: 8, grain: 1, seed: 1, phase: 0, readout: 1) }
        rejects { try editor.setFilmExposure(angle: 180, samples: 8, grain: 1, seed: 1, phase: 0, heldLayers: [UUID()]) }
        check(editor.project == protected && editor.writes == 1)
        var denied = protected
        denied.layers[1].sourceSample = 0
        rejects { try FilmExposure.setHeld([lower.id],in:&denied) }
        check(denied.layers[0].holdLocalShutter == true)
        denied = protected
        denied.camera.exposure?.readout = -2
        rejects { _ = try ProjectFile.decode(JSONEncoder().encode(denied)) }

        var scan = exposed
        scan.camera.exposure?.readout = 1
        try store(scan,"scan-down")
        scan.camera.exposure?.readout = -1
        try store(scan,"scan-up")
        scan.markers = [Marker(time:0.25,name:"2 · Agent")]
        try store(scan,"scan-cut")
        var movingCamera = camera
        movingCamera.camera.exposure?.readout = 1
        try FilmExposure.setHeld([l.id], in: &movingCamera)
        try store(movingCamera,"scan-camera")
        var parent = Layer(name:"Parent",kind:.group)
        parent.anim = l.anim
        var parented = exposed
        parented.layers[0].anim = LayerAnimation()
        parented.layers[0].parentID = parent.id
        parented.layers[0].holdLocalShutter = true
        parented.layers.append(parent)
        parented.camera.exposure?.readout = 1
        try store(parented, "scan-parent")
        var noProtection = protected
        try FilmExposure.setHeld([], in:&noProtection)
        check(noProtection.layers == scene.layers)
        check(try FilmExposureRenderer.render(project:protected,time:0.25,width:128,height:257) { shot, ray, _, _ in
            let pose = Pose(project:shot,time:ray)
            check(abs((pose.layerTransform[upper.id]?.apply(.zero).x ?? -1) - 144) < 1e-6)
            check(abs((pose.layerTransform[lower.id]?.apply(.zero).x ?? -1) - 576*ray) < 1e-6)
            check(shot.camera.exposure == nil && shot.camera.exposureFrameTime == 0.25)
            let encoded = try JSONEncoder().encode(shot.camera)
            check(!String(decoding:encoded,as:UTF8.self).contains("exposureFrameTime"))
            return sweep
        } == sweep)
        // Each row sees the same amount of light, with a signed midpoint
        // shift. Linear alpha is a time ruler independent of gamma encoding.
        for profile: FilmExposure.Profile? in [nil, .triangle, .sine] {
            for amount in [-1.0,0.45,1.0] {
                for count in [2,7,16] {
                    var trial = exposed
                    trial.camera.exposure = FilmExposure(angle:270,samples:count,grain:0,phase:0.125,
                                                         profile:profile,readout:amount)
                    var moments = [Double]()
                    let strips = try FilmExposureRenderer.render(project:trial,time:0.25,width:1,height:97) { _,seconds,_,h in
                        moments.append(seconds)
                        let alpha = UInt8((128+2400*(seconds-0.25)).rounded())
                        return [UInt8](repeating:alpha,count:h*4)
                    }
                    check(moments == Array(Set(moments)).sorted() && moments.count <= 2*count+1)
                    for y in 0..<97 {
                        let shift = (Double(y)+0.5)/97-0.5
                        let wanted = 128 + 100*(0.125 + amount*shift)
                        check(abs(Double(strips[4*y+3])-wanted) <= 1.00001)
                    }
                    trial.markers = [Marker(time:0.25,name:"2 · Agent")]
                    for instant in [0.0,0.24999,0.25,1] {
                        _ = try FilmExposureRenderer.render(project:trial,time:instant,width:1,height:2) { _,ray,_,_ in
                            check(ray >= 0 && ray < 1 && (ray < 0.25) == (instant < 0.25))
                            return [UInt8](repeating:0,count:8)
                        }
                    }
                }
            }
        }
        rejects { _ = try FilmExposureRenderer.render(project:scan,time:0.25,width:1,height:2) { _,_,_,_ in [] } }
        let hero = try ShutterStudy.make()
        try store(hero,"Nocturne")
        let pack = folder.appendingPathComponent("Nocturne.animuse-pack")
        try ProjectPack.save(hero,audioURL:nil,to:pack)
        check(try ProjectPack.load(Data(contentsOf:pack)).0 == hero)
        let result = await Task.detached {
            withUnsafeCurrentTask { $0?.cancel() }
            do {
                _ = try FilmExposureRenderer.render(project:exposed,time:0,width:2,height:2) { _,_,_,_ in
                    fatalError("cancelled job should not enter the rasterizer")
                }
            } catch is CancellationError { return true }
            catch { return false }
            return false
        }.value
        check(result)
        print("PASS FilmExposure: \(n) checks; all 32,896 valid 8-bit channel/alpha pairs stable; shutter, cuts, frame seed, history, pack.")
    }
}
