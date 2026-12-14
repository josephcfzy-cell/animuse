import Foundation

extension Checks {
    @MainActor static func stereoMeshes() async throws {
        let before = checks
        let (base,id) = try StereoMeshFixture.stage()
        var p = base
        var settings = StereoSettings()
        settings.baselineMM = StereoMeshFixture.baseMM
        try settings.edit.apply(to:&p)
        let pristine = p
        let root = p.layer(id)!
        let firstChild = p.layer(root.childIDs[0])!
        let authored = p.assets.first { $0.id == firstChild.assetID }!
        let left = try p.stereoView(.left), right = try p.stereoView(.right)
        let a = try StereoMeshFrame(project:left,time:0)
        let b = try StereoMeshFrame(project:right,time:0)
        expect(a.plates.count == 1 && b.plates.count == 1)
        expect(a.plates[0].index == b.plates[0].index && a.plates[0].rgba != b.plates[0].rgba)
        let orbit = try p.stereoOrbit(yaw:30,pitch:-12)
        let orbitPlate = try StereoMeshFrame(project:orbit,time:0).plates
        expect(orbitPlate.count == 1 && orbitPlate[0].rgba != a.plates[0].rgba)
        let first = p.frameClock.seconds(2)
        let optical = try StereoMeshFrame(project:left,time:first)
        let field = try StereoMeshFrame(project:left,time:first+0.5/p.frameRate)
        expect(optical.plates[0].index == field.plates[0].index && optical.plates[0].rgba != field.plates[0].rgba)
        let late = try StereoMeshFrame(project:left,time:p.frameClock.seconds(19))
        expect(late.plates.count == 1 && p.layers[late.plates[0].index].id == root.childIDs[3])
        let authoredEncoder: (StereoMeshFrame.Plate) -> Data = {
            APNGEncoder.encode(frames:[.init(rgba:$0.rgba,width:$0.side,height:$0.side,delayNum:1,delayDen:1)])
        }
        let pass = try a.installing(authoredEncoder)
        expect(pass.1 == [firstChild.id] && pass.0.layer(firstChild.id)?.assetID != authored.id)
        expect(pass.0.assets.first { $0.id == authored.id } == authored && p == pristine)
        let blocked = try p.stereoView(.left)
        var tampered = blocked
        let index = tampered.layerIndex(firstChild.id)!
        tampered.layers[index].assetID = UUID()
        rejects { _ = try StereoMeshFrame(project:tampered,time:0) }
        tampered = blocked
        tampered.layers[index].anim.x.setKey(time:0,value:2)
        rejects { _ = try StereoMeshFrame(project:tampered,time:0) }
        tampered = blocked
        tampered.camera.multiplane?.camera3D?.enabled = false
        rejects { _ = try StereoMeshFrame(project:tampered,time:0) }
        tampered.layers[tampered.layerIndex(id)!].visible = false
        expect(try StereoMeshFrame(project:tampered,time:0).plates.isEmpty)
        var rebaked = p
        try MeshStage.change(id:id,channel:"projectcamera",value:StereoMeshFixture.radius,in:&rebaked)
        expect(rebaked.layer(id)?.childIDs == root.childIDs && rebaked.camera == p.camera)
        expect(rebaked.layer(id)?.meshStage?.checksums != root.meshStage?.checksums)

        let pack = folder.appendingPathComponent("stereo-mesh.animuse-pack")
        try ProjectPack.save(p,audioURL:nil,to:pack)
        let reopened = try ProjectPack.load(Data(contentsOf:pack)).0
        expect(reopened == p)
        try JSONEncoder().encode(p).write(to:folder.appendingPathComponent("stereo-mesh.animuse"))
        var job = StereoDelivery(settings:settings,first:0,last:3,transparent:true)
        let url = folder.appendingPathComponent("mesh-original.zip")
        let count = try job.write(p,to:url,prepare:StandaloneSVG.check,render:StereoHost.pixels,progress:{ _ in })
        expect(count == 8)
        let vm = AppModel(); vm.project = reopened
        let stamp = try vm.startStereoDelivery(job)
        await vm.exportTask?.value
        expect(vm.exportEpoch == stamp && vm.exportResult != nil && vm.history.isEmpty && vm.project == reopened)
        let controller = try Data(contentsOf:vm.exportResult!)
        expect(controller == (try Data(contentsOf:url)))
        try FileManager.default.moveItem(at:vm.exportResult!,to:folder.appendingPathComponent("mesh-reopened.zip"))
        job.settings.swapEyes = true
        _ = try job.write(p,to:folder.appendingPathComponent("mesh-swapped.zip"),prepare:StandaloneSVG.check,render:StereoHost.pixels,progress:{ _ in })
        job.settings.baselineMM = 0
        _ = try job.write(p,to:folder.appendingPathComponent("mesh-zero.zip"),prepare:StandaloneSVG.check,render:StereoHost.pixels,progress:{ _ in })
        job.settings = settings
        job.standard = .palI; job.first = 2; job.last = 2
        _ = try job.write(p,to:folder.appendingPathComponent("mesh-fields.zip"),prepare:StandaloneSVG.check,render:StereoHost.pixels,progress:{ _ in })
        job.standard = .project; job.first = 0; job.last = 0
        for (focus,tag) in [(8.55,"front"),(11.68,"back")] {
            var lens = p
            lens.camera.multiplane?.focus.defaultValue = focus
            lens.camera.multiplane?.photoDefocus = PhotographicDefocus(focalMM:185,fNumber:1.2,sensorMM:24,
                iris:CineIris(blades:6,angle:14,squeeze:1.25))
            try MeshStage.change(id:id,channel:"projectdof",value:1,in:&lens)
            let l = try StereoMeshFrame(project:lens.stereoView(.left),time:0)
            let r = try StereoMeshFrame(project:lens.stereoView(.right),time:0)
            expect(l.plates[0].rgba != r.plates[0].rgba && l.plates[0].rgba != a.plates[0].rgba)
            expect(l.pose.depthPlanes?[l.pose.project.layers[l.plates[0].index].id]?.sigma == 0)
            _ = try job.write(lens,to:folder.appendingPathComponent("mesh-focus-\(tag).zip"),
                              prepare:StandaloneSVG.check,render:StereoHost.pixels,progress:{ _ in })
        }
        var filmed = p
        filmed.camera.exposure = FilmExposure(angle:180,samples:4,grain:0,seed:9)
        var renderedTimes = [Double]()
        let out = try StereoMeshFrame.render(project:filmed.stereoView(.right),time:first,width:80,height:45) { _,t,w,h,plate in
            expect(plate?.plates.count == 1)
            renderedTimes.append(t)
            return [UInt8](repeating:255,count:w*h*4)
        }
        expect(out.count == 80*45*4 && renderedTimes.count == 4 && Set(renderedTimes).count == 4)
        job.first = 2; job.last = 2
        _ = try job.write(filmed,to:folder.appendingPathComponent("mesh-shutter.zip"),
                          prepare:StandaloneSVG.check,render:StereoHost.pixels,progress:{ _ in })
        print("PASS \(checks-before) stereo mesh controller, separate optical field, optics, rollback and immutable pack checks.")
    }
}
