import Foundation

@main enum Checks {
    static var count=0
    static let contact=NativeArtSeam(id:"join",behind:"under",front:"over",x:64,y:64,radius:3)
    static let colors=["#111122","#ffddaa"]
    static func check(_ b:Bool,_ why:String)throws{guard b else{throw ArtRegistrationError("test: "+why)};count+=1}
    static func refuse(_ detail:String="",_ op:()throws->Void)throws{
        do{try op()}catch{
            try check(detail.isEmpty || error.localizedDescription.contains(detail),"unexpected refusal "+error.localizedDescription);return
        };throw ArtRegistrationError("expected refusal: "+detail)
    }
    static func plan(_ seams:[NativeArtSeam]?=[contact])->ArtStudio.Plan{.init(name:"Contact study",look:"cel",palette:colors,
        parts:["under","over","accent"].map{.init(id:$0,name:$0,direction:"stage geometry",x:50,y:50)},seams:seams)}
    static func draft(staged:Bool=false)throws->ArtStudio.Draft{try .init(kind:.actor,brief:"contact",plan:plan(),scope:UUID(),model:"offline",review:false,staged:staged)}
    static func paint(_ path:String,fill:String="#444488")->[String:Any]{["path":path,"fill":fill]}
    static let wide="M 20 20 L 100 20 L 100 100 L 20 100 Z"
    static func block(_ id:String,_ marks:[[String:Any]],_ xy:[Int]?=nil,_ clip:String?=nil,_ pivot:[Double]?=nil)throws->NativeArtMaster.Block{
        var b:[String:Any]=["id":id,"name":id,"marks":marks]
        if let xy{b["anchors"]=["join":xy]}
        if let clip{b["clip"]=clip};if let pivot{b["pivot"]=pivot}
        return try NativeArtMaster.decodeBlock(JSONSerialization.data(withJSONObject:b))
    }
    static func accept(_ b:NativeArtMaster.Block,in d:inout ArtStudio.Draft,replace:Bool=false)throws {
        try d.accept(b,part:d.plan.parts.first(where:{$0.id==b.id})!,replacing:replace)
    }
    static func main()throws{
        var d=try draft();let xy=[64,64],under=try block("under",[paint(wide)],xy,wide)
        let back0=try d.master.archive()
        try refuse("精确坐标"){try accept(block("under",[paint(wide)],[65,64],wide),in:&d)}
        try refuse("精确坐标"){try accept(block("under",[paint(wide)]),in:&d)}
        let tiny="M 62 62 L 66 62 L 66 66 L 62 66 Z"
        try refuse("后件"){try accept(block("under",[paint(tiny)],xy),in:&d)}
        let hole=wide+" M 52 52 L 52 75 L 75 75 L 75 52 Z"
        try refuse("后件"){try accept(block("under",[paint(hole)],xy),in:&d)}
        try refuse("后件"){try accept(block("under",[paint(wide)],xy,hole),in:&d)}
        var gradient=paint(wide);gradient["gradient"]=["kind":"linear","from":[0,0],"to":[1,0],"stops":[["at":0,"color":"#22224400"],["at":1,"color":"#222244FF"]]]
        try refuse("透明"){try accept(block("under",[gradient],xy),in:&d)}
        let narrow=["path":"M 20 64 L 100 64","stroke":"#889999","width":2] as [String:Any]
        try refuse("后件"){try accept(block("under",[narrow],xy),in:&d)}
        try check(try NativeArtMaster.reopen(back0)==d.master,"atomic failed first block")
        try accept(under,in:&d)
        try check(try d.drawingInput(d.plan.parts[1]).contains("under → over; accepted rear=true"),"model receives accepted contact")
        let curve="M 20 64 C 20 24 85 12 99 54 Q 112 102 62 102 Q 25 102 20 64 Z"
        try accept(block("over",[paint(curve)],xy),in:&d)
        let before=d.master
        try refuse("前件"){try accept(block("over",[paint(hole)],xy),in:&d,replace:true)}
        try refuse("轴心"){try accept(block("over",[paint(curve)],xy,nil,[0,0]),in:&d,replace:true)}
        try refuse("遮罩"){try accept(block("under",[paint(wide)],xy,hole),in:&d,replace:true)}
        try refuse("覆盖"){try accept(block("accent",[paint(tiny)]),in:&d)}
        try check(before==d.master,"all failed edits atomic")
        let away="M 140 140 L 150 140 L 150 150 Z"
        try accept(block("accent",[paint(away)]),in:&d)
        let old=try d.master.project()
        try accept(block("over",[paint(curve,fill:"#8899AA"),paint(away)],xy),in:&d,replace:true)
        let updated=try d.master.project()
        try check(old.layers.map(\.id)==updated.layers.map(\.id),"stable UUIDs")
        try check(old.layers.map(\.pivot)==updated.layers.map(\.pivot),"stable explicit and implicit pivots")
        try check(old.layers[0]==updated.layers[0] && old.layers[1]==updated.layers[1] && old.layers.last==updated.layers.last,"untouched layers and mask")
        let data=try d.master.archive()
        try check(try NativeArtMaster.reopen(data)==d.master,"registered master v2 exact roundtrip")
        let raw=try JSONSerialization.jsonObject(with:data) as! [String:Any]
        try check(raw["version"] as? Int==2,"not mislabeled v1")
        var tampered=raw;tampered["version"]=1
        try refuse{_=try NativeArtMaster.reopen(JSONSerialization.data(withJSONObject:tampered))}
        var dup=plan([contact,contact]);try refuse{try dup.validate()}
        dup=plan([.init(id:"bad",behind:"over",front:"under",x:64,y:64,radius:3)]);try refuse{try dup.validate()}
        try refuse{try plan([.init(id:"bad",behind:"under",front:"over",x:1600,y:64,radius:4)]).validate(canvas:(1200,1600))}
        let oldPlan=plan(nil);try oldPlan.validate()
        var legacy=try ArtStudio.Draft(kind:.actor,brief:"v1",plan:oldPlan,scope:UUID(),model:"raw",review:false)
        try accept(block("under",[paint(tiny)]),in:&legacy)
        try check(try NativeArtMaster.reopen(legacy.master.archive())==legacy.master,"old unregistered inputs")
        try refuse("未登记"){try accept(block("over",[paint(wide)],xy),in:&legacy)}
        let mismatched=ArtStudio.Plan(name:"Contact study",look:"cel",palette:colors,parts:oldPlan.parts,seams:[contact])
        var forged=try ArtStudio.Draft(kind:.actor,brief:"scope",plan:mismatched,scope:UUID(),model:"test",review:false)
        forged.master=legacy.master;try refuse{try forged.validate(scope:forged.scope,model:"test")}
        var staged=try draft(staged:true)
        try accept(under,in:&staged);try accept(block("over",[paint(curve)],xy),in:&staged)
        try accept(block("accent",[paint(away)]),in:&staged)
        let addition="{\"id\":\"under\",\"pass\":\"lineColor\",\"baseCount\":1,\"marks\":[{\"path\":\"M 33 34 L 40 44\",\"stroke\":\"#556688\",\"width\":1}]}"
        let patch=try JSONDecoder().decode(NativeArtMaster.MarkPatch.self,from:Data(addition.utf8))
        try staged.acceptPatch(patch,part:staged.plan.parts[0],pass:.lineColor,previous:under)
        try check(staged.refinementCursor==1 && staged.master.block(for:"under")?.anchors==under.anchors,"additive pass preserves registration")
        guard let composite=staged.master.block(for:"under") else {throw ArtRegistrationError("missing contact composite")}
        let holder=try JSONDecoder().decode(NativeArtMaster.Pick.self,from:Data(#"{"id":"under","indexes":[1,2]}"#.utf8))
        func edit(_ changes:String)throws->NativeArtMaster.Retouch {
            try JSONDecoder().decode(NativeArtMaster.Retouch.self,from:Data(("{\"id\":\"under\",\"count\":2,\"changes\":"+changes+"}").utf8))
        }
        let saved=staged.master
        try refuse {try staged.master.revise(edit(#"[{"index":1,"replace":[]}]"#),selected:holder,on:composite)}
        try check(saved==staged.master,"reject removing registered underpaint as a targeted edit")
        try staged.master.revise(edit(#"[{"index":2,"shift":[2,-1]}]"#),selected:holder,on:composite)
        try check(staged.master.block(for:"under")?.anchors==under.anchors && staged.master.block(for:"under")?.clip==under.clip,"localized cleanup preserves original anchor and clip")
        // Real, external original block input is optional and never vendored as a fixture.
        if CommandLine.arguments.count==3 {try art(folder:CommandLine.arguments[1],out:CommandLine.arguments[2])}
        print("PASS \(count) native seam checks")
    }
    static func art(folder:String,out:String)throws{
        let src=URL(fileURLWithPath:folder),outURL=URL(fileURLWithPath:out)
        let dec=JSONDecoder(),enc=JSONEncoder();enc.outputFormatting=[.sortedKeys]
        var p=try dec.decode(ArtStudio.Plan.self,from:Data(contentsOf:src.appendingPathComponent("plan.json")))
        let files=try FileManager.default.contentsOfDirectory(at:src.appendingPathComponent("blocks"),includingPropertiesForKeys:nil)
        let blocks=try files.filter{$0.pathExtension=="json"}.map{try NativeArtMaster.decodeBlock(Data(contentsOf:$0))}
        let seam=NativeArtSeam(id:"strap-grip",behind:"satchel",front:"sleeve-hand",x:572,y:540,radius:3)
        let scene=p; p.seams=[seam]
        var d=try ArtStudio.Draft(kind:.actor,brief:"tide",plan:p,scope:UUID(),model:"offline",review:false)
        var no=try ArtStudio.Draft(kind:.actor,brief:"tide",plan:scene,scope:UUID(),model:"offline",review:false)
        for part in p.parts {
            var b=blocks.first(where:{$0.id==part.id})!
            try no.accept(b,part:part,replacing:false)
            if b.id==seam.behind || b.id==seam.front{b.anchors=[seam.id:[seam.x,seam.y]]}
            try d.accept(b,part:part,replacing:false)
        }
        let project=try d.master.project(),plain=try no.master.project()
        try check(zip(project.layers,plain.layers).allSatisfy{$0.art==$1.art && $0.pivot==$1.pivot},"real art unchanged by registering")
        let master=d.master
        let substitute=try block("sleeve-hand",[paint("M 10 10 L 20 10 L 20 20 Z")])
        var wrong=substitute;wrong.anchors=[seam.id:[572,540]]
        try refuse("前件"){try d.accept(wrong,part:p.parts.first(where:{$0.id=="sleeve-hand"})!,replacing:true)}
        try check(d.master==master,"same-ID shifted real hand refuses atomically")
        let json="{\"id\":\"sleeve-hand\",\"pass\":\"touchUp\",\"baseCount\":"+String(d.master.block(for:"sleeve-hand")!.marks.count)+",\"marks\":[{\"path\":\"M 552 527 Q 556 525 558 531\",\"stroke\":\"#83D9D0\",\"width\":2.2}]}"
        let retouch=try dec.decode(NativeArtMaster.MarkPatch.self,from:Data(json.utf8))
        try d.acceptPatch(retouch,part:p.parts.first(where:{$0.id=="sleeve-hand"})!,pass:.touchUp,previous:master.block(for:"sleeve-hand")!)
        let revised=try d.master.project()
        try check(revised.layers.map(\.id)==project.layers.map(\.id),"real edit stable IDs")
        try check(zip(revised.layers,project.layers).allSatisfy{$1.tags.contains("art-part:sleeve-hand") || $0==$1},"real edit unrelated native layers unchanged")
        try FileManager.default.createDirectory(at:outURL,withIntermediateDirectories:true)
        let svg=try StandaloneSVG.encode(try ProjectFile.decode(enc.encode(project)),time:0)
        try svg.write(to:outURL.appendingPathComponent("registered.svg"))
        try StandaloneSVG.encode(plain,time:0).write(to:outURL.appendingPathComponent("baseline.svg"))
        try master.archive().write(to:outURL.appendingPathComponent("registered-master.json"))
        try StandaloneSVG.encode(try ProjectFile.decode(enc.encode(revised)),time:0).write(to:outURL.appendingPathComponent("retouch.svg"))
    }
}
