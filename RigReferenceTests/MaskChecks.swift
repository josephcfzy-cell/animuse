import Foundation

#if RIG_REF_COMPOSITE
extension RigReferenceChecks {
    /// Two project-local instances, each with its own two-node matte DAG
    /// inside the puppet scope. The image probe intentionally uses hidden
    /// composite sources, not raw eye visibility.
    static func compositeChecks(to dir:URL) throws {
        var (p,f) = try make()
        var crop = Layer(name:"Inner aperture",kind:.group,parentID:f.group,order:7,visible:false)
        crop.isolatedGroup = true
        let window = vector("Matte strip",Rect(minX:103,minY:117,maxX:113,maxY:135),"#000000",
                            parent:crop.id,order:1)
        crop.childIDs = [window.id]
        var outer = Layer(name:"Finished matte",kind:.group,parentID:f.group,order:8,visible:false)
        outer.isolatedGroup = true
        var nested = Layer(name:"Nested painted matte",kind:.group,parentID:outer.id,order:1)
        var shape = vector("Unclipped silhouette",Rect(minX:93,minY:112,maxX:138,maxY:139),"#000000",
                           parent:nested.id,order:1)
        let innerStencil = MaskStencil(source:crop.id,composited:true)
        shape.installMaskStack([innerStencil])
        nested.childIDs = [shape.id]
        outer.childIDs = [nested.id]
        p.layers += [crop,window,outer,nested,shape]
        p.layers[p.layerIndex(f.group)!].childIDs += [crop.id,outer.id]
        let outerStencil = MaskStencil(source:outer.id,expandPixel:true,composited:true)
        p.layers[p.layerIndex(f.arm)!].installMaskStack([outerStencil])
        try ProjectFile.validate(p)
        let a = try p.makeRigReference(to:f.group)
        let b = try p.makeRigReference(to:f.group)
        move(a,placeA,in:&p); move(b,placeB,in:&p)
        let links = p.liveRigReferences
        check(links.count == 2,"composed rig references retained both wrappers")
        let plan = try CompositeMaskGraph.plan(p)
        check(plan.order.count == 6,"three disjoint two-node matte DAGs")
        for link in links {
            for (target,original) in [(f.arm,outerStencil),(shape.id,innerStencil)] {
                var expected = original
                expected.source = link.layers[original.source]!
                let mapped = p.layer(link.layers[target]!)!
                check(mapped.maskLayerID == expected.source && mapped.maskStencils == [expected],
                      "UUID remap retained authored nested matte flags")
                check(mapped.maskStencils[0].source != original.source,"instance never samples original matte")
            }
            let clip = link.layers[crop.id]!, matte = link.layers[outer.id]!
            check(plan.order.firstIndex(of:clip)! < plan.order.firstIndex(of:matte)!,
                  "graph has the instance's own aperture evaluated before its finished matte")
            check(plan.members[matte]?.contains(link.layers[shape.id]!) == true,
                  "graph sees nested copied art")
            check(plan.members[matte]?.contains(shape.id) == false,"no original geometry in instance alpha graph")
        }
        func export(_ label:String) throws {
            let url = dir.appendingPathComponent(label,isDirectory:true)
            try FileManager.default.createDirectory(at:url,withIntermediateDirectories:true)
            let html = HTMExport.encode(project:p,audio:nil,options:.init(fps:p.fps,everySourceFrame:true))
            check(html.contains("MatteArt") && !html.contains(unrelatedPNG),"HTML uses resolved alpha definitions")
            try Data(html.utf8).write(to:url.appendingPathComponent("puppet.html"))
            let svg = try StandaloneSVG.encode(p,time:0)
            check(!svg.isEmpty,"native mask frame")
            try svg.write(to:url.appendingPathComponent("0.svg"))
        }

        let maskPack = dir.appendingPathComponent("Composited.animuse-pack")
        try ProjectPack.save(p,audioURL:nil,to:maskPack)
        let loaded = try ProjectPack.load(Data(contentsOf:maskPack)).0
        check(loaded == p,"archive preserves all authored opacity/expansion/reference flags")
        p = loaded
        try export("compositeBefore")
        try p.unlinkRigReference(b)
        try export("compositeDetached")
        p.layers[p.layerIndex(window.id)!].anim.x.setKey(time:0,value:10)
        try p.refreshRigReferences()
        check(p.layer(links.first(where:{$0.groupID == a})!.layers[window.id]!)?.anim.x.value(at:0) == 10,
              "live aperture updates immediately")
        check(p.layer(links.first(where:{$0.groupID == b})!.layers[window.id]!)?.anim.x.value(at:0) == 0,
              "detached aperture is not refreshed")
        try export("compositeAfter")
    }
}
#endif
