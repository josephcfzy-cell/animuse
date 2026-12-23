import Foundation

/// Use the same strict import/persistence path as the generic artwork probe. For continuous
/// fills, also exercise an actual edit of one native gradient stop on a reopened native file.
@main enum NativeSurfaceGradientProbe {
    static func main()throws {
        let a=CommandLine.arguments
        guard a.count==3 && a[1]=="--edit-gradient" else {try ArtPipelineProbe.main();return}
        let path=URL(fileURLWithPath:a[2],isDirectory:true)
        let original=try ProjectFile.decode(Data(contentsOf:path.appendingPathComponent("editable.animuse")))
        var project=original
        let lit=project.layers.indices.filter{project.layers[$0].art?.shapes.contains(where:{$0.gradient != nil})==true}
        try expect(lit.count==3,"exactly three independently editable gradient drawings")
        let shapes=lit.compactMap{project.layers[$0].art?.shapes.first}
        try expect(shapes.allSatisfy{$0.commands.count==5 && $0.commands.last == .close},"only rectangle fill geometry, no subdivided tonal bands")
        let counts=shapes.compactMap{$0.gradient?.stops?.count}.sorted()
        try expect(counts==[13,13,17] && shapes.filter{$0.gradient?.isRadial==true}.count==2,"one linear and two radial native paints")
        guard let i=lit.first(where:{project.layers[$0].art?.shapes.first?.gradient?.isRadial==false}),
              var shape=project.layers[i].art?.shapes.first, var g=shape.gradient,var stops=g.stops else {
            throw ArtPipelineProbeError.failed("editable gradient missing")
        }
        // Only one interior native stop is recoloured; endpoints, path nodes, outer layer
        // and mask references remain unchanged. No SVG source regeneration for this edit.
        stops[3].hex="#22E9B0ED";g.stops=stops;try PaintStyle.check(g);shape.gradient=g
        project.layers[i].art!.shapes[0]=shape
        let bytes=try JSONEncoder().encode(project)
        try bytes.write(to:path.appendingPathComponent("stop-edited.animuse"),options:.withoutOverwriting)
        let reopened=try ProjectFile.decode(bytes)
        try expect(reopened==project && reopened.layers[i].id==original.layers[i].id,"native gradient stop failed to persist")
        var isolated=reopened;isolated.layers[i].art!.shapes[0].gradient=original.layers[i].art!.shapes[0].gradient
        try expect(isolated==original,"gradient edit changed some other document data")
        try StandaloneSVG.encode(reopened,time:0).write(to:path.appendingPathComponent("stop-edited.svg"))
        print("PASS native gradient stop edit -> save/reopen -> render; original IDs, other layers and silhouette mask unchanged.")
    }
}
