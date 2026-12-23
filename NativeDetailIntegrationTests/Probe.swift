import Foundation

/// Real disk/project/router code; only the model responses are replaced, with exact literals from fixtures/.
@main struct NativeDetailIntegrationProbe {
    typealias S = FreeSVGStudio
    struct Failed: Error, CustomStringConvertible { let description: String; init(_ s:String) { description=s } }
    @MainActor static func main() async throws {
        let args=CommandLine.arguments
        guard args.count==3 else { throw Failed("fixtures output") }
        let fixtures=URL(fileURLWithPath:args[1]),out=URL(fileURLWithPath:args[2])
        let enc=JSONEncoder();enc.outputFormatting=[.sortedKeys,.withoutEscapingSlashes]
        var checks=0
        func check(_ good:Bool,_ why:String)throws {guard good else {throw Failed(why)};checks+=1}
        func fixture(_ f:String)throws->Data {try Data(contentsOf:fixtures.appendingPathComponent(f+".json"))}
        func emit(_ p:Project,_ name:String)throws {try StandaloneSVG.encode(p,time:0).write(to:out.appendingPathComponent(name+".svg"),options:.withoutOverwriting)}
        guard case let .start(format?,brief)?=S.Command.parse("SVG环境原画：原生材质配方验收"),format == .landscape else {throw Failed("route")}
        let plan=try await S.plan(format,brief:brief) { req in
            try check(req.user.contains(brief),"request lost original prompt")
            return try JSONDecoder().decode(S.Plan.self,from:fixture("plan"))
        }
        let empty=S.Master(id:UUID(),brief:brief,plan:plan)
        let lib=DocumentLibrary(directory:out.appendingPathComponent("library"));let owner=DocumentLibrary.draft(name:"Existing")
        let old=try lib.save(Project(name:"Do not overwrite"),to:owner)
        let ctx=S.Context(scope:UUID(),model:"literal fixture",document:owner.id,task:UUID())
        func file(_ id:String)throws->SVGArtworkFile {try SVGArtworkFile(out.appendingPathComponent(id+".json"))}
        let working=try file(owner.id);var record=try working.read(ctx)
        let initJob=S.Job(master:empty,userEdit:nil,requiresReview:false)
        record.job=initJob;try working.save(record)
        var modelStages=[String](),previews=0
        let job=try await S.draw(initJob,visual:false,gate:{try working.check()},generate:{ m,part,revision in
            try check(revision==nil,"unexpected revision");let req=try S.groupRequest(m,part:part,revision:nil)
            try check(req.user.contains(part.id),"model prompt did not target group")
            modelStages.append(part.id);return try JSONDecoder().decode(S.Group.self,from:fixture(part.id))
        },preview:{p in previews+=1; try check(p.assets.isEmpty,"raster assets not permitted")},inspect:{_,_ in throw Failed("unexpected review request")},checkpoint:{j in record.job=j;try working.save(record)},status:{_ in})
        try check(modelStages==["plate","ink","river"] && previews>=3 && job.master.complete,"stages")
        let m=job.master,source=try m.source()
        let plate=try JSONDecoder().decode(S.Group.self,from:fixture("plate"))
        try check(source.contains(plate.svg),"legacy group bytes modified")
        try check(m.groups[1].svg=="<g id=\"ink\"></g>" && m.groups[2].svg=="<g id=\"river\"></g>","model root replaced with generated geometry")
        for id in ["wet-fringe","sloping-fold","collar-seam","woven-cuff","ferry-water","plank-grain","rain-lines"] {
            try check(source.contains("<g id=\""+id+"\">"),"missing named editable detail: "+id)
        }
        try check(try source == m.source(),"same master compiled to different SVG")
        let fork=m.fork()
        try check(try fork.source() == source,"changing master identity changes geometry")
        let recovered=try JSONDecoder().decode(S.Master.self,from:enc.encode(m))
        try check(try recovered.source() == source,"master recipe JSON was not persistent")
        let pureLegacyPlan=S.Plan(title:plan.title,format:plan.format,look:plan.look,defs:plan.defs,groups:[plan.groups[0]])
        var legacy=S.Master(id:UUID(),brief:brief,plan:pureLegacyPlan)
        try legacy.accept(plate,as:"plate",replacing:false)
        let expectedLegacy="<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"1600\" height=\"900\" viewBox=\"0 0 1600 900\">\n\n"+plate.svg+"\n</svg>"
        try check(try legacy.source()==expectedLegacy,"no-recipe legacy file changed byte-for-byte")
        try emit(legacy.project(),"legacy")
        let published=try working.publish(job,record:&record,library:lib,destination:file)
        let fetched=try lib.openSnapshot(id:published.handle.id),disk=try ProjectFile.decode(fetched.2)
        let reloaded=try file(published.handle.id).export(document:published.handle.id,task:ctx.task)
        try check(try reloaded.master.source() == source && fetched.2==published.bytes && disk==published.project,"real disk publication/reopen")
        try check(try lib.openSnapshot(id:owner.id).2==old,"source project changed")
        let drawings=disk.layers.filter{$0.kind == .vector && $0.art?.isEmpty==false}
        try check(drawings.count>=12 && disk.assets.isEmpty,"expected multiple editable native drawings")
        let recipeIDs=["wet-fringe","sloping-fold","collar-seam","woven-cuff","ferry-water","plank-grain","rain-lines"]
        for rid in recipeIDs {
            var isolated=disk
            for i in isolated.layers.indices where isolated.layers[i].kind == .group && isolated.layers[i].name != rid &&
                (recipeIDs.contains(isolated.layers[i].name) || isolated.layers[i].name=="plate") {
                isolated.layers[i].visible=false
            }
            try emit(try ProjectFile.decode(enc.encode(isolated)),"single-"+rid)
        }
        try emit(disk,"original");try emit(m.project(only:"ink"),"ink-only");try emit(m.project(only:"river"),"river-only")
        try Data(source.utf8).write(to:out.appendingPathComponent("expanded.svg"))
        try check(Set(disk.layers.map(\.id)).count==disk.layers.count,"duplicate layer IDs")
        guard let idx=disk.layers.firstIndex(where:{$0.name=="ferry-water" && $0.kind == .group}) else {throw Failed("individual recipe not independently editable")}
        var hidden=disk;hidden.layers[idx].visible=false
        let cold=try ProjectFile.decode(enc.encode(hidden));try emit(cold,"edit-hidden")
        try check(cold.layers[idx].id==disk.layers[idx].id && !cold.layers[idx].visible,"layer edit failed to persist")
        try check(cold.layers.enumerated().allSatisfy{ i,v in i==idx || v==disk.layers[i] },"group visibility edit changed unrelated layers")
        var restored=cold;restored.layers[idx].visible=true;try emit(try ProjectFile.decode(enc.encode(restored)),"edit-restored")
        guard case let .retouch(id,note)?=S.Command.parse("SVG修稿：river：只改反光冷暖") else {throw Failed("retouch route")}
        let repair=S.Repair(id:id,note:note),rev=S.Job(master:m.fork(),userEdit:repair,pending:repair,requiresReview:false)
        var calls=0
        let revised=try await S.draw(rev,visual:false,gate:{},generate:{ master,part,fix in
            calls+=1;try check(part.id=="river" && fix==note,"revision scoped incorrectly")
            let req=try S.groupRequest(master,part:part,revision:fix)
            try check(req.user.contains("ferry-water"),"retake prompt omitted previous native recipe")
            return try JSONDecoder().decode(S.Group.self,from:fixture("river-retake"))
        },preview:{_ in},inspect:{_,_ in throw Failed("unexpected review")},checkpoint:{_ in},status:{_ in})
        try check(calls==1 && revised.master.groups[0]==m.groups[0] && revised.master.groups[1]==m.groups[1],"retake changed other group bytes")
        try check(try revised.master.source(only:"ink")==m.source(only:"ink"),"unrelated compiled source changed")
        try check(try revised.master.source() != source && m.source() == source,"retake identical output or mutated master")
        try emit(try ProjectFile.decode(enc.encode(revised.master.project())),"retake")
        // Invalid public model fields only. Subsequent calls do not run any untrusted input code.
        let envText=String(decoding:try fixture("river"),as:UTF8.self)
        let inkText=String(decoding:try fixture("ink"),as:UTF8.self)
        func reject(_ text:String,_ asID:String)throws{
            var trial=m.fork();let before=trial
            do {let result=try JSONDecoder().decode(S.Group.self,from:Data(text.utf8));try trial.accept(result,as:asID,replacing:true)}
            catch {try check(trial==before,"rejection changed previous drawing");return}
            throw Failed("malformed "+asID+" recipe accepted")
        }
        for (oldValue,newValue) in [("reflectionRuns","unknown-kind"),("[800,120]","[-300,120]"),("[0.50,0.46,0.55]","[1.2,1.5]"),("#D08A56","#lighting"),("\"count\":28","\"count\":2000"),("\"seed\":17","\"seed\":-1"),("plank-grain","ferry-water"),("ferry-water","wet-fringe")] {
            try check(envText.contains(oldValue),"bad fixture needle");try reject(envText.replacingOccurrences(of:oldValue,with:newValue),"river")
        }
        for (oldValue,newValue) in [("hairLock","unlisted"),("[112,83,76,150]","[11,12,6,5]"),("[4,17,1]","[3,-1,0]"),("\"density\":7","\"density\":500"),("\"wet-fringe\"","\"bad id\""),("#263547","#blue"),("[155,138]","[9000,138]")] {
            try check(inkText.contains(oldValue),"bad fixture needle");try reject(inkText.replacingOccurrences(of:oldValue,with:newValue),"ink")
        }
        // Recipes use absolute canvas space. No inherited group transform, stroke or opacity
        // may move/pad/hide the native details; ordinary nested literal vector transforms remain legal.
        let blankRiver = try JSONSerialization.jsonObject(with:fixture("river")) as! [String:Any]
        func asText(_ dict:[String:Any])throws->String {String(decoding:try JSONSerialization.data(withJSONObject:dict),as:UTF8.self)}
        for attribute in ["transform=\"translate(20 15)\"","stroke=\"#ffffff\" stroke-width=\"16\"","style=\"opacity:0.3\""] {
            var g=blankRiver;g["svg"]="<g id=\"river\" "+attribute+"></g>";try reject(try asText(g),"river")
        }
        var idClash=blankRiver;idClash["svg"]="<g id=\"river\"><g id=\"ferry-water\"></g></g>";try reject(try asText(idClash),"river")
        var badField=blankRiver;badField["unknownRecipeCache"]="must not be accepted";try reject(try asText(badField),"river")
        try reject(envText.replacingOccurrences(of:"\"seed\":17",with:"\"unexpected\":7,\"seed\":17"),"river")
        try reject(inkText.replacingOccurrences(of:"\"seed\":23",with:"\"unexpected\":7,\"seed\":23"),"ink")
        var nested=blankRiver;nested["svg"]="<g id=\"river\"><g transform=\"translate(1 1)\"><rect x=\"80\" y=\"80\" width=\"10\" height=\"10\" fill=\"#101010\"/></g></g>"
        var withNested=m.fork();try withNested.accept(JSONDecoder().decode(S.Group.self,from:Data((try asText(nested)).utf8)),as:"river",replacing:true)
        try check(withNested.groups[0]==m.groups[0] && withNested.groups[1]==m.groups[1],"neutral wrapper with transformed ordinary child must remain usable")
        // Duplicated valid-size arrays still must be rejected without touching old disk documents.
        let envObject=try JSONSerialization.jsonObject(with:fixture("river")) as! [String:Any]
        let sample=(envObject["environmentDetails"] as! [[String:Any]])[0];var oversized=envObject
        oversized["environmentDetails"]=(0..<150).map{i in var obj=sample;obj["id"]="bounded-\(i)";return obj}
        try reject(String(decoding:try JSONSerialization.data(withJSONObject:oversized),as:UTF8.self),"river")
        try check(try file(published.handle.id).export(document:published.handle.id,task:ctx.task).master.source() == source,"rejected write changed publication")
        print("PASS \(checks) checks; \(drawings.count) editable vector drawings; 7 distinct recipe regions, 3 groups; real router, strict import, disk, retake, independent edit; fixture not user art")
    }
}
