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
        let stereo = StereoDelivery(settings:.init(),first:0,last:1)
        let output = url.deletingLastPathComponent().appendingPathComponent("unsupported-stereo.zip")
        for lens in [project.camera.multiplane,nil] {
            p.camera.multiplane = lens
            do {
                _ = try stereo.plan(p)
                fatalError("stereo admitted a mono or flat projected matte")
            } catch StereoDelivery.Problem.compositedMatte {}
            do {
                _ = try stereo.write(p,to:output,prepare:{ _ in
                    fatalError("stereo prepared textures without both eye mattes")
                },render:{ _,_,_,_ in fatalError("stereo rendered incorrect eye matte") },progress:{ _ in })
                fatalError("stereo published unsupported layered alpha")
            } catch StereoDelivery.Problem.compositedMatte {}
            precondition(!FileManager.default.fileExists(atPath:output.path))
        }
        print("PASS projected-render interchange: native graph valid; GLB/FBX art and PSD/Stereo refused before writes; guide rigs preserved")
    }
}
