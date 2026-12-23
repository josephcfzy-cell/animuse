import Foundation

/// Native CPU-side importer, save/reopen and still export. No network or user originals shipped.
enum ArtPipelineProbeError: Error { case failed(String) }
func expect(_ yes: Bool, _ message:String) throws { if !yes { throw ArtPipelineProbeError.failed(message) } }

@main enum ArtPipelineProbe {
    // art-pipeline-probe input output width height layer mode; input is a local file only.
    static func main() throws {
        let a=CommandLine.arguments
        #if ART_MASTER
        if a.count == 2 && a[1]=="--protocol" { try verifyArtMasterFixtures(); return }
        #endif
        guard (a.count == 7 || (a.count==8 && a[7]=="--move-instance")), let w=Int(a[3]), let h=Int(a[4]), (16...4096).contains(w), (16...4096).contains(h),
              ["accept","reject"].contains(a[6]) else { throw ArtPipelineProbeError.failed("expected: source.svg fresh-output width height edited-layer-name accept|reject") }
        let input=URL(fileURLWithPath:a[1]), out=URL(fileURLWithPath:a[2],isDirectory:true)
        let source=try String(contentsOf:input,encoding:.utf8)
        try expect((try? FileManager.default.contentsOfDirectory(atPath:out.path).isEmpty) == true,"output must already exist and be empty")
        var project=Project(name:"Editable artwork")
        project.canvasWidth=Double(w); project.canvasHeight=Double(h); project.transparentBackground=true; project.duration=2
        let before=project
        var options=SVGScene.Options()
        options.strictArtwork=true; options.makeRig=false; options.size=Double(max(w,h))
        options.center=Vec2(Double(w)/2,Double(h)/2)
        let imported=SVGScene.load(source,into:&project,options:options)
        if a[6]=="reject" {
            try expect(imported.layers==0 && project==before,"strict rejection must be atomic")
            print("PASS expected strict rejection, original project unmodified"); return
        }
        try expect(imported.layers>0 && !project.layers.isEmpty,"strict native import did not accept this file")
        let bytes=try JSONEncoder().encode(project)
        try bytes.write(to:out.appendingPathComponent("editable.animuse"),options:.withoutOverwriting)
        var reopened=try ProjectFile.decode(bytes)
        try expect(project==reopened,"save/reopen altered native project")
        let drawings=reopened.layers.filter{$0.art?.isEmpty==false && $0.kind == .vector}
        try expect(!drawings.isEmpty && reopened.assets.isEmpty,"expected editable vectors, not a raster substitute")
        try StandaloneSVG.encode(reopened,time:0).write(to:out.appendingPathComponent("reopened.svg"))
        guard let li=reopened.layers.firstIndex(where:{$0.name==a[5] && $0.kind == .group}) else {
            throw ArtPipelineProbeError.failed("named editable group did not survive import")
        }
        // Exercise only a local group. This deliberately tests reversible occlusion,
        // not a drawn eyelid or automatic acting.
        let untouched=reopened.layers.enumerated().filter{$0.offset != li}.map(\.element)
        for (time,alpha) in [(0.0,1.0),(0.5,0.0),(1.0,1.0)] {
            reopened.layers[li].anim.opacity.setKey(time:time,value:alpha,easing:.linear)
        }
        let editBytes=try JSONEncoder().encode(reopened)
        try editBytes.write(to:out.appendingPathComponent("edited.animuse"),options:.withoutOverwriting)
        let restored=try ProjectFile.decode(editBytes)
        try expect(restored.layers.enumerated().filter{$0.offset != li}.map(\.element)==untouched,"editing one group mutated unrelated layers")
        try expect(restored.layers[li].id==project.layers[li].id && restored.layers[li].anim.opacity.value(at:0.5)==0,"edit not persisted")
        try StandaloneSVG.encode(restored,time:0.5).write(to:out.appendingPathComponent("hidden.svg"))
        try StandaloneSVG.encode(restored,time:1).write(to:out.appendingPathComponent("restored.svg"))
        if a.count==8 {
            var moving=project
            let x=moving.layers[li].anim.x.value(at:0), y=moving.layers[li].anim.y.value(at:0)
            for (t,dx,dy) in [(0.0,0.0,0.0),(0.5,17.0,9.0),(1.0,0.0,0.0)] {
                moving.layers[li].anim.x.setKey(time:t,value:x+dx,easing:.linear)
                moving.layers[li].anim.y.setKey(time:t,value:y+dy,easing:.linear)
            }
            let moved=try ProjectFile.decode(JSONEncoder().encode(moving))
            try expect(moved.layers.enumerated().filter{$0.offset != li}.map(\.element)==untouched,"moving one instance altered another")
            try StandaloneSVG.encode(moved,time:0.5).write(to:out.appendingPathComponent("moved.svg"))
        }
        print("PASS native editable SVG save/reopen + local opacity keys; \(reopened.layers.count) layers, \(drawings.count) vector drawings, \(imported.gradients) applied gradients, \(imported.masks) masks")
    }
}
