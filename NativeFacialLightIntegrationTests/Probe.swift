import Foundation

/// All model responses in this engineering fixture are fixed literal JSON. They enter production code.
@main enum FacialLightIntegration {
    typealias S=FreeSVGStudio
    struct Failure: Error, CustomStringConvertible {let description:String;init(_ why:String){description=why}}
    @MainActor static func main() async throws {
        let args=CommandLine.arguments,input=URL(fileURLWithPath:args[1]),out=URL(fileURLWithPath:args[2])
        var n=0
        func expect(_ c:Bool,_ why:String)throws{if !c{throw Failure(why)};n+=1}
        func bytes(_ id:String)throws->Data{try Data(contentsOf:input.appendingPathComponent(id+".json"))}
        func obj(_ id:String)throws->[String:Any]{try JSONSerialization.jsonObject(with:bytes(id)) as! [String:Any]}
        func decode(_ d:[String:Any])throws->S.Group {try JSONDecoder().decode(S.Group.self,from:JSONSerialization.data(withJSONObject:d))}
        func native(_ p:Project,_ name:String)throws{try StandaloneSVG.encode(p,time:0).write(to:out.appendingPathComponent(name+".svg"))}
        func put(_ s:String,_ name:String)throws{try Data(s.utf8).write(to:out.appendingPathComponent(name+".svg"))}
        let enc=JSONEncoder(),dec=JSONDecoder()
        guard case let .start(f?,brief)?=S.Command.parse("SVG环境原画：测试脸部侧光、眼唇和轮廓编辑") else{throw Failure("chat command")}
        let plan=try await S.plan(f,brief:brief){req in try expect(req.user.contains(brief),"missing brief");return try dec.decode(S.Plan.self,from:bytes("plan"))}
        let owner=DocumentLibrary.draft(name:"original-owner"),lib=DocumentLibrary(directory:out.appendingPathComponent("library"))
        let old=try lib.save(Project(name:"previous"),to:owner)
        func file(_ id:String)throws->SVGArtworkFile{try SVGArtworkFile(out.appendingPathComponent(id+".json"))}
        let ctx=S.Context(scope:UUID(),model:"fixed offline fixture",document:owner.id,task:UUID())
        let working=try file(owner.id);var record=try working.read(ctx)
        let start=S.Job(master:.init(id:UUID(),brief:brief,plan:plan),userEdit:nil,requiresReview:false)
        record.job=start;try working.save(record);var issued=[String]()
        let job=try await S.draw(start,visual:false,gate:{try working.check()},generate:{m,part,fix in
            let request=try S.groupRequest(m,part:part,revision:fix);try expect(request.user.contains(part.id) && fix==nil,"wrong target")
            issued.append(part.id);return try decode(obj(part.id))
        },preview:{p in try expect(p.assets.isEmpty,"raster fallback")},inspect:{_,_ in throw Failure("unexpected review")},checkpoint:{j in record.job=j;try working.save(record)},status:{_ in})
        let m=job.master;try expect(issued==["back","sheet"] && m.complete,"stage order");try expect(try file(owner.id).read(ctx).job?.master.source()==m.source(),"checkpoint drift")
        let published=try working.publish(job,record:&record,library:lib,destination:file)
        let p=try ProjectFile.decode(lib.openSnapshot(id:published.handle.id).2)
        let approved=try file(published.handle.id).export(document:published.handle.id,task:ctx.task)
        try expect(try approved.master.source()==m.source() && published.project==p && lib.openSnapshot(id:owner.id).2==old,"disk publication")
        try put(try m.source(),"expanded");try native(p,"all")
        let names=["gaze","mouth","skin-key"]
        func hidden(_ doc:Project,_ ids:[String])throws->Project{var v=doc
            for name in ids{guard let i=v.layers.firstIndex(where:{$0.kind == .group && $0.name==name}) else{throw Failure("missing native group "+name)};v.layers[i].visible=false}
            return try ProjectFile.decode(enc.encode(v))}
        let sheet=try obj("sheet");let literal:[String:Any]=["id":"sheet","svg":sheet["svg"]!]
        var plain=S.Master(id:UUID(),brief:brief,plan:plan)
        try plain.accept(decode(obj("back")),as:"back",replacing:false);try plain.accept(decode(literal),as:"sheet",replacing:false)
        try native(plain.project(),"clean");try native(hidden(p,names),"off")
        for name in names{try native(hidden(p,[name]),"hide-"+name)}
        guard let fi=p.layers.firstIndex(where:{$0.kind == .vector && $0.name=="face"}), let art=p.layers[fi].art else{throw Failure("authored face")}
        let target=p.layers[fi].id, live=p.layers.filter{$0.followsMaterialSurface==true}
        try expect(!live.isEmpty && live.allSatisfy{$0.maskLayerID==target},"native material is not bound to the actual authored face")
        let ids=Set(live.map(\.id))
        // Exercise the same low-level point edit used by the editor, on the actual re-opened target.
        // Draw a narrower irregular silhouette by moving multiple source anchors, NOT the samples or stencils.
        var sut=p,edited=art;let pts=PointEditing.points(in:art).filter{$0.ref.role == .anchor}
        guard let minX=pts.map(\.position.x).min(),let maxX=pts.map(\.position.x).max(),maxX-minX>100 else {throw Failure("source point space")}
        for a in pts {
            let shift=(a.position.x-minX)*0.49
            PointEditing.move(a.ref,in:&edited,to:.init(a.position.x-shift,a.position.y),moveHandles:true)
        }
        sut.layers[fi].art=edited;sut.layers[fi].bounds=edited.bounds
        let yielded=DocumentLibrary.draft(name:"narrowed");_=try lib.save(sut,to:yielded)
        let after=try ProjectFile.decode(lib.openSnapshot(id:yielded.id).2)
        try expect(after.layers[fi].id==target && Set(after.layers.filter{$0.followsMaterialSurface==true}.map(\.id))==ids && after.layers.indices.allSatisfy{$0==fi || p.layers[$0]==after.layers[$0]},"edited anything except source contour")
        try native(after,"edited");try native(hidden(after,names),"edited-off")
        for name in names{try native(hidden(after,[name]),"edited-hide-"+name)}
        // Render only the edited/literal target with real native geometry to derive independent
        // expected support. This branch contains no model materials and no generated stencils.
        var targetProbe=try hidden(after,names)
        for i in targetProbe.layers.indices where targetProbe.layers[i].kind == .vector && targetProbe.layers[i].id != target {targetProbe.layers[i].visible=false}
        try native(targetProbe,"edited-silhouette")
        var cleared=after;cleared.removeLayer(target)
        try expect(cleared.layers.allSatisfy{!ids.contains($0.id)},"orphan material remains after deleting source")
        _=try ProjectFile.decode(enc.encode(cleared));try native(cleared,"deleted")
        var restored=after;restored.layers[fi]=p.layers[fi];try native(try ProjectFile.decode(enc.encode(restored)),"restored")
        // Real scoped retake: only change gaze direction. Keep lip and shading arrays and the authored face itself.
        var facial=sheet["facialDetails"] as! [[String:Any]];facial[0]["iris"]=[0.31,0.52,0.21,0.42]
        var rev=literal;rev["facialDetails"]=facial
        guard case let .retouch(part,note)?=S.Command.parse("SVG修稿：sheet：让瞳孔看向左下") else{throw Failure("retake route")}
        let fix=S.Repair(id:part,note:note);var changes=0
        let next=try await S.draw(.init(master:m.fork(),userEdit:fix,pending:fix,requiresReview:false),visual:false,gate:{},generate:{master,part,feedback in changes+=1;try expect(part.id=="sheet" && feedback==note,"retake isolation");let req=try S.groupRequest(master,part:part,revision:feedback);try expect(req.user.contains("gaze") && req.user.contains("skin-key"),"retake dropped old params");return try decode(rev)},preview:{_ in},inspect:{_,_ in throw Failure("unexpected")},checkpoint:{_ in},status:{_ in})
        try expect(changes==1 && next.master.groups[0]==m.groups[0] && next.master.groups[1].svg==m.groups[1].svg,"unrelated group or authored geometry changed")
        let again=try ProjectFile.decode(enc.encode(next.master.project()));try native(again,"retake");try native(hidden(again,["gaze"]),"retake-hide-gaze")
        func reject(_ edited:[String:Any],_ note:String)throws{var t=m.fork();let prior=t;do{try t.accept(decode(edited),as:"sheet",replacing:true)}catch{try expect(t==prior,"rejected input mutated state");return};throw Failure("accepted invalid "+note)}
        for mod in ["missing target","wrong kind","bad guide","bad iris","foreign field","duplicate id"] {
            var fac=sheet["facialDetails"] as! [[String:Any]]
            switch mod{case "missing target":fac[0]["target"]="foreign";case "wrong kind":fac[0]["kind"]="unrecognized";case "bad guide":fac[0]["guide"]=[[5,5],[5,5]];case "bad iris":fac[0]["iris"]=[11,0.52,0.21,0.42];case "foreign field":fac[0]["injectedCache"]="no";default:fac[1]["id"]="gaze"}
            var changed=literal;changed["facialDetails"]=fac;try reject(changed,mod)
        }
        try expect(try file(published.handle.id).export(document:published.handle.id,task:ctx.task).master.source()==m.source(),"bad input leaked to disk")
        print("PASS \(n) real Swift command, native source material linkage, editor point movement, save/reopen, deletion, gaze retake and rejects. Fixture, not user art.")
    }
}
