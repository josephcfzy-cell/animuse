import Foundation

/// Hand-authored wire fixtures, not prompts answered by an API model and not art samples.
func verifyArtMasterFixtures() throws {
    typealias Block = NativeArtMaster.Block
    typealias J = [String:Any]
    func block(_ id:String,_ name:String,_ marks:[J],_ extra:J=[:]) throws ->Block {
        var j:J=["id":id,"name":name,"marks":marks]; j.merge(extra){_,new in new}
        return try NativeArtMaster.decodeBlock(JSONSerialization.data(withJSONObject:j))
    }
    let plate="M 8 10 L 110 12 Q 120 70 92 109 L 13 110 Z"
    let crease="M 19 30 C 45 14 74 17 100 45"
    let clip="M 10 10 L 117 10 L 115 109 L 10 111 Z"
    let grad:J=["kind":"linear","from":[0,0],"to":[1,1],"stops":[["at":0,"color":"#2F3347"],["at":1,"color":"#B5B0A8"]]]
    func brush(_ style:String,_ seed:Int=6)->J { ["brush":style,"points":[[14,41],[19,44],[25,41],[30,46]],"pressure":[0.35,0.9,0.6,0.25],"seed":seed,"width":4,"stroke":"#433642"] }
    let examples:[(String,[J],[J])] = [
      ("cel", [["path":plate,"fill":"#E7C6B3"],["path":crease,"stroke":"#5A3742","width":1.4]], [brush("freehand")]),
      ("ink", [["path":plate,"fill":"#D8B37C"],["path":crease,"stroke":"#222232","width":3.5]], [brush("chisel"),["path":"M 19 30 L 28 23 M 24 35 L 33 28","width":1,"stroke":"#252433"]]),
      ("ink-wash", [["path":plate,"gradient":grad],brush("bristle")], [brush("chalk"),brush("bristle",19)])
    ]
    for (style,marks,accent) in examples {
        var m=try NativeArtMaster(name:"Wire fixture: "+style,width:128,height:128)
        try m.apply(block("base","基底",marks), expectedID:"base",replacing:false)
        try m.apply(block("detail","局部",accent,["clip":clip,"pivot":[31,41]]),expectedID:"detail",replacing:false)
        let arc=try m.archive(), original=try m.project()
        let frozen=try NativeArtMaster.reopen(arc)
        let beforeReopened=try frozen.project()
        try expect(m==frozen && m.partIDs==["base","detail"] && original.layers==beforeReopened.layers,"archive replay changed part geometry/identity/order")
        try expect(original.assets.isEmpty && original.canvasWidth==128 && original.canvasHeight==128 && original.transparentBackground,"fixture not a transparent editable document")
        guard let a=original.layers.first(where:{$0.tags.contains("art-part:base")}),let b=original.layers.first(where:{$0.tags.contains("art-part:detail")}),let mask=original.layers.first(where:{$0.tags.contains("art-mask")}) else {throw ArtPipelineProbeError.failed("native semantic layer or clip missing")}
        try expect(b.maskLayerID==mask.id && !mask.visible && b.pivot==Vec2(31,41) && a.order<b.order,"clip link, ordering or pivot lost")
        try expect(original.layers.allSatisfy{$0.kind == .vector && $0.art?.isEmpty==false},"mark converted to noneditable image or empty art")
        if style=="ink-wash" {try expect(a.art?.shapes.contains(where:{$0.gradient?.stops?.count==2})==true,"native ramp lost")}
        if style=="cel" {
            var constant=brush("freehand");constant["pressure"]=[0.4,0.4,0.4,0.4]
            var control=frozen
            try control.apply(block("detail","局部",[constant],["clip":clip,"pivot":[31,41]]),expectedID:"detail",replacing:true)
            let different=try control.project().layers.first(where:{$0.id==b.id})
            try expect(different?.art?.shapes.first != b.art?.shapes.first,"changing only pressure produced the same editable line")
        }
        // Change only the accent, keeping the mask geometry; reopening ordinary .animuse JSON
        // and editable master sidecar must agree on identities and untouched art.
        var edited=frozen
        let newMarks:[J]=[["path":crease,"stroke":"#F07061","width":4.4]]
        try edited.apply(block("detail","局部",newMarks,["clip":clip,"pivot":[31,41]]),expectedID:"detail",replacing:true)
        let replay=try NativeArtMaster.reopen(edited.archive()), revised=try replay.project()
        let saved=try ProjectFile.decode(JSONEncoder().encode(revised))
        try expect(revised==saved && frozen==m,"native reopen changed edit or changed old master")
        try expect(replay.partIDs==m.partIDs && revised.layers.map(\.id)==original.layers.map(\.id),"local edit changed layer IDs or painter order")
        try expect(revised.layers.first(where:{$0.id==a.id})==a && revised.layers.first(where:{$0.id==mask.id})==mask,"unrelated artwork or mask was changed")
        guard let updated=revised.layers.first(where:{$0.id==b.id}) else {throw ArtPipelineProbeError.failed("replacement lost original part")}
        try expect(updated.maskLayerID==b.maskLayerID && updated.pivot==b.pivot && updated.art != b.art && updated.art?.shapes.first?.strokeHex=="#F07061","replacement didn't alter the intended marks")
        let invalid=try block("detail","局部",[newMarks[0],["path":"M 0 0 L 4000 40","stroke":"#123455","width":2]])
        for (chunk,id,replace) in [(invalid,"detail",true),(invalid,"base",true),(invalid,"detail",false)] {
            let old=edited
            var refused=false
            do {try edited.apply(chunk,expectedID:id,replacing:replace)} catch {refused=true}
            try expect(refused && edited==old,"failed block made a partial change")
        }
        print("PASS structural fixture \(style): native marks, clip, scoped atomic edit, unchanged neighbor, sidecar + project reopen")
    }
}
