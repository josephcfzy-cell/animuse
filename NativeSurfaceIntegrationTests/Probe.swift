import Foundation

/// The fixture responses enter the real artwork route. No engine-generated paths or images are injected.
@main enum SurfaceIntegrationProbe {
    typealias S = FreeSVGStudio
    struct Failure:Error,CustomStringConvertible {let description:String;init(_ s:String){description=s}}
    @MainActor static func main() async throws {
        let args=CommandLine.arguments
        let input=URL(fileURLWithPath:args[1]), out=URL(fileURLWithPath:args[2])
        var checks=0
        func verify(_ condition:Bool,_ note:String)throws {guard condition else {throw Failure(note)};checks+=1}
        func bytes(_ name:String)throws->Data {try Data(contentsOf:input.appendingPathComponent(name+".json"))}
        func decode<T:Decodable>(_ type:T.Type,_ name:String)throws->T {try JSONDecoder().decode(type,from:bytes(name))}
        func group(_ d:[String:Any])throws->S.Group {try JSONDecoder().decode(S.Group.self,from:JSONSerialization.data(withJSONObject:d))}
        func object(_ name:String)throws->[String:Any] {try JSONSerialization.jsonObject(with:bytes(name)) as! [String:Any]}
        func put(_ text:String,_ name:String)throws {try Data(text.utf8).write(to:out.appendingPathComponent(name+".svg"),options:.withoutOverwriting)}
        func emit(_ p:Project,_ name:String)throws {try StandaloneSVG.encode(p,time:0).write(to:out.appendingPathComponent(name+".svg"),options:.withoutOverwriting)}
        guard case let .start(fmt?,brief)?=S.Command.parse("SVG环境原画：验收单独表面着色，近景遮盖后景") else {throw Failure("chat route")}
        let plan=try await S.plan(fmt,brief:brief){req in try verify(req.user.contains(brief),"missing brief");return try decode(S.Plan.self,"plan")}
        let lib=DocumentLibrary(directory:out.appendingPathComponent("library"))
        let owner=DocumentLibrary.draft(name:"old");let old=try lib.save(Project(name:"old"),to:owner)
        let ctx=S.Context(scope:UUID(),model:"literal test",document:owner.id,task:UUID())
        func storage(_ id:String)throws->SVGArtworkFile {try SVGArtworkFile(out.appendingPathComponent(id+".json"))}
        let scratch=try storage(owner.id);var record=try scratch.read(ctx)
        let start=S.Job(master:.init(id:UUID(),brief:brief,plan:plan),userEdit:nil,requiresReview:false)
        record.job=start;try scratch.save(record);var calls=[String](),previews=0
        let job=try await S.draw(start,visual:false,gate:{try scratch.check()},generate:{master,part,change in
            let req=try S.groupRequest(master,part:part,revision:change);try verify(req.user.contains(part.id) && change==nil,"wrong request")
            calls.append(part.id);return try decode(S.Group.self,part.id)
        },preview:{project in previews+=1;try verify(project.assets.isEmpty,"unexpected raster asset")},inspect:{_,_ in throw Failure("unexpected review")},checkpoint:{j in record.job=j;try scratch.save(record)},status:{_ in})
        try verify(calls==["back","sheet"] && previews>=2,"workflow stage count")
        let m=job.master,src=try m.source();try put(src,"expanded")
        let r=try storage(owner.id).read(ctx);try verify(try r.job?.master.source()==src,"cold source")
        let pub=try scratch.publish(job,record:&record,library:lib,destination:storage)
        let disk=try ProjectFile.decode(lib.openSnapshot(id:pub.handle.id).2)
        let saved=try storage(pub.handle.id).export(document:pub.handle.id,task:ctx.task)
        try verify(try saved.master.source()==src && disk==pub.project && lib.openSnapshot(id:owner.id).2==old,"disk publication/reopen")
        try emit(disk,"actual")
        let ids=["thread","fiber","relief"]
        var hidden=disk
        let enc=JSONEncoder()
        for id in ids {
            guard let i=disk.layers.firstIndex(where:{$0.name==id && $0.kind == .group}) else {throw Failure("missing independent native group "+id)}
            var edited=disk;edited.layers[i].visible=false;hidden.layers[i].visible=false
            let cold=try ProjectFile.decode(enc.encode(edited))
            try verify(cold.layers[i].id==disk.layers[i].id && !cold.layers[i].visible && cold.layers.indices.allSatisfy({$0==i || cold.layers[$0]==disk.layers[$0]}),"visibility isolation")
            try emit(cold,"hide-"+id)
        }
        try emit(try ProjectFile.decode(enc.encode(hidden)),"all-off")
        // No recipes: build only literal artwork using the PUBLIC job/master import. No generated mask enters this branch.
        let sheet=try object("sheet"), background=try decode(S.Group.self,"back")
        let plain:[String:Any]=["id":"sheet","svg":sheet["svg"]!]
        func reconstruct(_ g:[String:Any])throws->S.Master{
            var a=S.Master(id:UUID(),brief:brief,plan:plan)
            try a.accept(background,as:"back",replacing:false);try a.accept(group(g),as:"sheet",replacing:false);return a
        }
        let baseline=try reconstruct(plain)
        let literal=try baseline.source();try verify(literal.contains(background.svg) && literal.contains(sheet["svg"] as! String),"legacy bytes")
        try put(literal,"literal-source");try emit(baseline.project(),"literal-native")
        // Control: unbound material must visibly cross the silhouette and draw over the strap. Without this control
        // a test can falsely pass simply because the generated brush marks don't intersect the forbidden area.
        var unbound=sheet;unbound["surfaceBindings"]=[];unbound["surfaceLights"]=[]
        try emit(try reconstruct(unbound).project(),"unbound-control")
        guard case let .retouch(id,note)?=S.Command.parse("SVG修稿：sheet：光从另一边来，其他画层不变") else {throw Failure("retake route")}
        var revised=plain;var lights=sheet["surfaceLights"] as! [[String:Any]];lights[0]["key"]=[-0.72,0.69];revised["surfaceLights"]=lights
        let repair=S.Repair(id:id,note:note);var rc=0
        let retake=try await S.draw(S.Job(master:m.fork(),userEdit:repair,pending:repair,requiresReview:false),visual:false,gate:{},generate:{mm,p,fix in
            rc+=1;try verify(p.id=="sheet" && fix==note,"scope")
            let req=try S.groupRequest(mm,part:p,revision:fix);try verify(req.user.contains("jacket") && req.user.contains("relief"),"retake lost target or recipe")
            return try group(revised)
        },preview:{_ in},inspect:{_,_ in throw Failure("unexpected")},checkpoint:{_ in},status:{_ in})
        try verify(rc==1 && retake.master.groups[0]==m.groups[0] && retake.master.groups[1].svg==m.groups[1].svg,"retake original contours changed")
        try verify(try retake.master.source(only:"back")==m.source(only:"back") && m.source()==src,"unrelated group/old master changed")
        try emit(try ProjectFile.decode(enc.encode(retake.master.project())),"retake")
        var revisedUnlit=retake.master;var unlit=plain;unlit["surfaceLights"]=[]
        try revisedUnlit.accept(group(unlit),as:"sheet",replacing:true)
        try emit(revisedUnlit.project(),"retake-light-off")
        func reject(_ dict:[String:Any],_ reason:String)throws{
            var t=m.fork();let before=t
            do {try t.accept(group(dict),as:"sheet",replacing:true)}catch{try verify(t==before,"non-atomic rejection: "+reason);return}
            throw Failure("accepted invalid input: "+reason)
        }
        for (recipe,target) in [("thread","missing"),("thread","untouched"),("nowhere","jacket"),("thread","fiber")] {
            var x=plain;x["surfaceBindings"]=[["recipe":recipe,"target":target]];try reject(x,"invalid ref "+recipe+":"+target)
        }
        var x=plain;x["surfaceBindings"]=[["recipe":"thread","target":"jacket"],["recipe":"thread","target":"jacket"]];try reject(x,"duplicate binding")
        x=plain;x["svg"]=(sheet["svg"] as! String).replacingOccurrences(of:"id='jacket'",with:"id='replaced'");try reject(x,"stale target during edit")
        x=plain;x["characterDetails"]=[];try reject(x,"retained binding lost its recipe")
        var badLight=lights;badLight[0]["target"]="untouched";x=plain;x["surfaceLights"]=badLight;try reject(x,"light target belongs to a different group")
        x=plain;x["surfaceBindings"]=[["recipe":"thread","target":"jacket","proceduralCache":"never"]];try reject(x,"unrecognized binding key")
        try verify(try storage(pub.handle.id).export(document:pub.handle.id,task:ctx.task).master.source()==src,"rejected write touched disk product")
        print("PASS \(checks) source, workflow, isolation, disk and negative checks; literal fixtures, not model art")
    }
}
