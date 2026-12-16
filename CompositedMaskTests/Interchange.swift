import Foundation

@main enum Interchange {
    static func main() throws {
        let url = URL(fileURLWithPath:CommandLine.arguments[1])
        let project = try ProjectPack.load(Data(contentsOf:url)).0
        let graph = try CompositeMaskGraph.plan(project)
        precondition(graph.usesProjectedMattes && graph.order.count == 2)
        var p = project
        p.bones = [Bone(name:"Independent engine guide",head:Vec2(20,40),length:18)]
        let skeletonOnly = try GLBExport.encode(p)
        precondition(skeletonOnly.meshes == 1 && skeletonOnly.skeletons == 1)
        let fbxSkeleton = try FBXExport.encode(p)
        precondition(fbxSkeleton.meshes == 1 && fbxSkeleton.skeletons == 1)
        do {
            _ = try GLBExport.encode(p,raster:{ _ in fatalError("GLB requested unsupported matte art") })
            fatalError("GLB claimed projected artwork support")
        } catch GLBExport.Problem.projectedMattes {}
        do {
            _ = try FBXExport.encode(p,raster:{ _ in fatalError("FBX requested unsupported matte art") })
            fatalError("FBX claimed projected artwork support")
        } catch GLBExport.Problem.projectedMattes {}
        do {
            try PSDSequence.validate(project,range:0..<1,archive:false,depth:8)
            fatalError("PSD claimed independent projected plates")
        } catch PSDSequence.Problem.compositedMatte {}
        do {
            _ = try ExportOptions.layeredPSD(project:project,scope:"",playhead:0,deep:false)
            fatalError("legacy PSD planner claimed independent projected plates")
        } catch PSDSequence.Problem.compositedMatte {}
        var settings = StereoSettings()
        settings.baselineMM = 380; settings.convergenceM = 9
        let stereo = StereoDelivery(settings:settings,first:0,last:1)
        for lens in [project.camera.multiplane,nil] {
            p.camera.multiplane = lens
            let before = p
            let layout = try stereo.plan(p)
            let staged = try stereo.snapshot(p)
            let left = try staged.stereoView(.left), right = try staged.stereoView(.right)
            precondition(p == before && layout.images == 4)
            precondition(left.camera.multiplane?.stereo?.offsetM == -0.19)
            precondition(right.camera.multiplane?.stereo?.offsetM == 0.19)
            precondition(staged.camera.multiplane?.stereo?.offsetM == 0)
            for eye in [left,right] {
                let graph = try CompositeMaskGraph.plan(eye)
                precondition(graph.usesProjectedMattes)
                let reopened = try ProjectFile.decode(JSONEncoder().encode(eye))
                precondition(reopened == staged,"eye offset cannot be persisted in the master")
            }
        }

        // A flat document can legitimately store these settings. Only when
        // stereo implies a projected camera do the additional constraints
        // apply. A failed edit leaves both project and destination untouched.
        let output = url.deletingLastPathComponent().appendingPathComponent("unsupported-stereo.zip")
        var defocused = project
        defocused.camera.multiplane?.enabled = false
        defocused.camera.multiplane?.aperture = 8
        let accepted = try stereo.snapshot(defocused)
        let expanded = try CompositeMaskGraph.plan(accepted)
        precondition(expanded.usesGaussianMatte && accepted.camera.multiplane?.aperture == 8 &&
                     accepted.layers == project.layers && accepted.camera.multiplane?.stereo == settings)
        var oversized = defocused
        oversized.canvasWidth = 16_384; oversized.canvasHeight = 96
        do {
            _ = try stereo.write(oversized,to:output,prepare:{ _ in fatalError("prepared an oversized eye") },
                render:{ _,_,_,_ in fatalError("rendered an oversized eye") },progress:{ _ in })
            fatalError("stereo published an oversized padded atlas")
        } catch is CompositeMaskGraph.Plan.SurfaceLimit {
            precondition(!FileManager.default.fileExists(atPath:output.path))
        }
        var photographic = defocused
        photographic.camera.multiplane?.photoDefocus = PhotographicDefocus(focalMM:50,fNumber:4,sensorMM:36)
        var withShutter = project
        withShutter.camera.multiplane?.enabled = false
        try FilmExposure(angle:90,samples:4,grain:0,seed:0,phase:0).apply(to:&withShutter)
        let moving = try stereo.snapshot(withShutter)
        let movingJob = try stereo.plan(moving)
        precondition(moving.camera.exposure == withShutter.camera.exposure && movingJob.images == 4)
        var withPhotoAndShutter = photographic
        withPhotoAndShutter.camera.exposure = withShutter.camera.exposure
        for original in [photographic,withPhotoAndShutter] {
            try ProjectFile.validate(original)
            var draft = original
            do {
                try settings.edit.apply(to:&draft)
                fatalError("stereo editor admitted unsupported camera")
            } catch CompositeMaskGraph.Problem.depth {
                precondition(draft == original)
            }
            do {
                _ = try stereo.plan(draft)
                fatalError("stereo planner admitted unsupported camera")
            } catch CompositeMaskGraph.Problem.depth {}
            do {
                _ = try stereo.write(draft,to:output,prepare:{ _ in
                    fatalError("stereo prepared textures with unsupported camera")
                },render:{ _,_,_,_ in fatalError("stereo rendered an incorrect eye matte") },progress:{ _ in })
                fatalError("stereo published unsupported matte output")
            } catch CompositeMaskGraph.Problem.depth {}
            precondition(!FileManager.default.fileExists(atPath:output.path))
        }
        print("PASS projected interchange: both eye graphs, center-only persistence, Gaussian preflight, atomic refusal for oversized atlases, photographic defocus even with shutter; temporal stereo accepted; PSD and GLB/FBX art remain refused, guide rigs retained")
    }
}
