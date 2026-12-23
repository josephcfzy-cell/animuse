import Foundation
@main struct Checks {
    @MainActor static func main()async throws {
        typealias S=FreeSVGStudio
        var n=0
        func check(_ v:Bool,_ msg:String)throws {guard v else {throw S.Problem("regression: "+msg)};n+=1}
        func no(_ f:() throws->Void)throws {do {try f()}catch{n+=1;return};throw S.Problem("expected refusal")}
        func noAsync(_ f:() async throws->Void)async throws {do {try await f()}catch{n+=1;return};throw S.Problem("expected async refusal")}
        let plan=S.Plan(title:"Proof",format:.portrait,look:"light",defs:##"<defs><linearGradient id="coat-light"><stop offset="0" stop-color="#abcdef"/><stop offset="1" stop-color="#345678"/></linearGradient></defs>"##,groups:[.init(id:"coat",note:"midground"),.init(id:"eye",note:"gaze")])
        let coat=S.Group(id:"coat",svg:##"<g id="coat"><path d="M 12 20 Q 50 55 90 20 L 80 120 L 20 120 Z" fill="url(#coat-light)"/></g>"##)
        let eye=S.Group(id:"eye",svg:##"<g id="eye"><g id="eye-ink"><ellipse cx="65" cy="35" rx="8" ry="4" fill="#232637"/></g></g>"##)
        let eye2=S.Group(id:"eye",svg:eye.svg.replacingOccurrences(of:"65",with:"61"))
        try plan.check(.portrait);try S.probe(plan)
        try check(S.Command.parse("自由原画：人物") == .start(nil,"人物") && S.Command.parse("SVG修稿：eye：向内看") == .retouch("eye","向内看") && S.Command.parse("对白里说自由原画：天空")==nil,"literal route")
        var m=S.Master(id:UUID(),brief:"illustrated portrait",plan:plan);try m.accept(coat,as:"coat",replacing:false)
        let before=m
        for evil in [##"<g id="eye" onclick="noop"><path d="M0 0L5 4Z"/></g>"##,##"<g id="eye"><image href="https://example.org/a.png"/></g>"##,##"<g id="eye"><script>noop</script></g>"##,##"<g id="wrong"><path d="M0 0L5 4Z"/></g>"##,##"<g id="eye"/><g id="x"/>"##,##"<g id="eye"><foreignObject/></g>"##,##"<g id="eye"><use href="x.svg#head"/></g>"##,##"<g id="eye"><path d="M1 1L2 3Z" filter="url(#blur)"/></g>"##,##"<g id="eye"><animate attributeName="opacity" values="0;1"/></g>"##,##"<g id="eye"><path d="M0 0L5 6Z" fill="url(#missing)"/></g>"##,##"<g id="eye"><g id="coat"><path d="M3 3L4 4Z"/></g></g>"##] {
            try no {try m.accept(.init(id:"eye",svg:evil),as:"eye",replacing:false)}
            try check(m==before,"rejected markup cannot change raw source")
        }
        try m.accept(eye,as:"eye",replacing:false);let source=try m.source(),native=try m.project()
        try check(native.layers.contains(where:{$0.kind == .vector && $0.art?.shapes.first?.gradient != nil}) && native.bones.isEmpty && source.contains(eye.svg) && source.contains(coat.svg),"true native editable paint and exact fragments")
        try check(try ProjectFile.decode(JSONEncoder().encode(native)).layers==native.layers,"native project reopens")
        var updated=m.fork();try updated.accept(eye2,as:"eye",replacing:true)
        try check(updated.source().replacingOccurrences(of:eye2.svg,with:eye.svg)==source && updated.plan.defs==m.plan.defs,"same sibling bytes")
        var original=S.Job(master:S.Master(id:UUID(),brief:"brief",plan:plan),userEdit:nil,requiresReview:false)
        var seen=[String](),snapshots=[S.Job](),inspections=0
        try await noAsync {
            _=try await S.draw(original,visual:false,gate:{},generate:{_,p,_ in seen.append(p.id);if p.id=="eye"{throw S.Problem("time out")};return coat},preview:{_ in},inspect:{_,_ in inspections+=1;return .init(ready:true,group:nil,observed:nil)},checkpoint:{snapshots.append($0)},status:{_ in})
        }
        try check(snapshots.last?.master.groups==[coat] && inspections==0,"persist successful group, no image sent");original=snapshots.last!
        var rendered=0
        let complete=try await S.draw(original,visual:false,gate:{},generate:{_,p,_ in seen.append(p.id);return eye},preview:{p in rendered+=1;try check(p.layers.contains(where:{$0.kind == .vector}),"real native geometry at preview")},inspect:{_,_ in inspections+=1;return .init(ready:true,group:nil,observed:nil)},checkpoint:{_ in},status:{_ in})
        try check(complete.master.complete && seen==["coat","eye","eye"] && rendered>=1 && inspections==0,"resume missing group only")
        let fix=S.Repair(id:"eye",note:"narrow gaze");let repair=S.Job(master:m.fork(),userEdit:fix,pending:fix,requiresReview:true)
        try await noAsync {_=try await S.draw(repair,visual:false,gate:{},generate:{_,_,_ in throw S.Problem("unexpected")},preview:{_ in},inspect:{_,_ in throw S.Problem("unexpected")},checkpoint:{_ in},status:{_ in})}
        var isolation=[String?](),count=0
        let reviewed=try await S.draw(repair,visual:true,gate:{},generate:{_,_,_ in count+=1;return count==1 ? eye2:.init(id:"eye",svg:eye2.svg.replacingOccurrences(of:"61",with:"63"))},preview:{_ in},inspect:{ art,id in isolation.append(id);try check(!art.source(only:id).contains(coat.svg),"isolated review omits sibling");return isolation.count==1 ? .init(ready:false,group:"eye",observed:"corner too far from iris"): .init(ready:true,group:nil,observed:nil)},checkpoint:{_ in},status:{_ in})
        try check(reviewed.reviewed && isolation==["eye","eye"] && reviewed.master.groups.first==coat && m.source()==source,"single-group review, source preserved")
        let root=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString,isDirectory:true)
        try FileManager.default.createDirectory(at:root,withIntermediateDirectories:true);defer {try? FileManager.default.removeItem(at:root)}
        let lib=DocumentLibrary(directory:root.appendingPathComponent("lib")),owner=DocumentLibrary.draft(name:"source")
        let baseline=try lib.save(Project(name:"old"),to:owner),ctx=S.Context(scope:UUID(),model:"mock",document:owner.id,task:UUID())
        func file(_ id:String)throws->SVGArtworkFile {try SVGArtworkFile(root.appendingPathComponent(id).appendingPathExtension("json"))}
        let scratch=try file(owner.id);var record=try scratch.read(ctx);record.job=complete;try scratch.save(record)
        var pending=complete;pending.reserve=try lib.stagePublication(pending.master.project());record.job=pending;try scratch.save(record)
        _=try lib.publish(pending.reserve!)
        let cold=try file(owner.id);var resumed=try cold.read(ctx)
        let delivered=try cold.publish(resumed.job!,record:&resumed,library:lib,destination:file)
        let snap=try lib.openSnapshot(id:owner.id)
        try check(!delivered.inserted && lib.list().count==2 && snap.2==baseline,"idempotent publication, old project intact")
        let dest=try file(delivered.handle.id);let own=S.Context(scope:ctx.scope,model:"mock",document:delivered.handle.id,task:ctx.task)
        let arr=try dest.read(own);try check(try dest.export(document:own.document,task:own.task).master.source()==complete.master.source(),"source reopens")
        try no {_=try dest.read(.init(scope:UUID(),model:"other",document:own.document,task:own.task))}
        try no {_=try dest.export(document:own.document,task:UUID())}
        var next=arr;next.job=reviewed;try dest.save(next);_=try dest.publish(reviewed,record:&next,library:lib,destination:file)
        try check(try dest.export(document:own.document,task:own.task).master.source()==complete.master.source() && lib.list().count==3,"old master survives separate revision")
        try check(try Data(contentsOf:dest.sourceURL)==Data(complete.master.source().utf8),"actual raw UTF-8 SVG file exists at publication")
        try Data("changed".utf8).write(to:dest.sourceURL);try no {_=try dest.export(document:own.document,task:own.task)}
        if ProcessInfo.processInfo.environment["FREE_SVG_TEST_USE"]=="1" {
            let definitions=##"<defs><g id="leaf"><path d="M 0 0 Q 10 14 20 0 L 0 0 Z" fill="#459542"/></g><g id="berry"><circle cx="8" cy="8" r="2" fill="#AA1233"/></g></defs>"##
            let spec=S.Plan(title:"Shared motifs",format:.landscape,look:"Original fixture",defs:definitions,groups:[.init(id:"left",note:"first"),.init(id:"right",note:"second")]);try S.probe(spec)
            var shared=S.Master(id:UUID(),brief:"native reuse probe",plan:spec)
            let lhs=S.Group(id:"left",svg:##"<g id="left"><use href="#leaf" x="40" y="90"/></g>"##),rhs=S.Group(id:"right",svg:##"<g id="right"><use href="#berry" x="222" y="24"/></g>"##)
            try shared.accept(lhs,as:"left",replacing:false);try shared.accept(rhs,as:"right",replacing:false)
            try check(try shared.project().layers.filter{$0.kind == .vector}.count>=2 && shared.source().contains(definitions),"strict local reuse works with temporarily unused motifs and exact source")
            try check(try shared.project(only:"right").layers.filter{$0.kind == .vector}.count==1,"isolated retake excludes sibling's reusable geometry")
        }
        // Fictional small materials: validate the actual drawing request → draw → strict import →
        // disk publication route. No network/model/image claim; the geometry is real native output.
        let char=##"{"id":"fringe-brush","kind":"hairLock","guide":[[151,112],[155,138],[136,182],[141,207]],"widths":[4,17,1],"region":[112,83,76,150],"palette":["#263547","#566B78","#A6B8BE"],"density":7,"seed":23}"##
        let env=##"{"id":"river-light","kind":"reflectionRuns","quad":[[200,420],[700,420],[860,800],[80,800]],"guide":[0.50,0.46,0.55],"palette":["#284B59","#D08A56","#F6DDA0"],"count":12,"seed":17,"spread":0.55,"strength":0.8}"##
        func make(_ id:String,_ svg:String,_ c:String?=nil,_ e:String?=nil)throws->S.Group {
            var d:[String:Any]=["id":id,"svg":svg]
            for (k,v) in [("characterDetails",c),("environmentDetails",e)] {
                if let v {d[k]=try JSONSerialization.jsonObject(with:Data(v.utf8),options:[.fragmentsAllowed])}
            }
            return try JSONDecoder().decode(S.Group.self,from:JSONSerialization.data(withJSONObject:d))
        }
        let inert=S.Group(id:"coat",svg:coat.svg)
        let detail=try make("eye",##"<g id="eye"></g>"##,"["+char+"]","["+env+"]")
        let selfClosing=try make("eye",##"<g id="eye"/> "##,"["+char+"]","["+env+"]")
        let draft=S.Master(id:UUID(),brief:"wet fringe and water tests",plan:plan)
        let msg=try S.groupRequest(draft,part:plan.groups[1],revision:nil)
        try check(msg.system.contains(NativeCharacterDetails.instructions) && msg.system.contains(NativeEnvironmentDetails.instructions) && msg.system.contains("whole drawing"),"model receives both exact instructions, geometry limits and examples")
        try check(S.Command.parse("SVG人物原画：湿发")==S.Command.start(.portrait,"湿发") && S.Command.parse("SVG环境原画：夜水")==S.Command.start(.landscape,"夜水"),"chat starts both original entry points")
        var stored=S.Job(master:draft,userEdit:nil,requiresReview:false),progress=[String]()
        let drawn=try await S.draw(stored,visual:false,gate:{},generate:{_,p,_ in p.id=="coat" ? inert:detail},preview:{_ in},inspect:{_,_ in throw S.Problem("unexpected upload")},checkpoint:{stored=$0},status:{progress.append($0)})
        let expanded=try drawn.master.source(),portion=try drawn.master.source(only:"eye"),actual=try drawn.master.project(only:"eye")
        try check(progress.contains(where:{$0.contains("本机展开 2")}) && stored.master.groups[1].svg==detail.svg,"on-device processing reported, exact literal plate stored")
        try check(try stored.master.source()==expanded && expanded.contains(coat.svg) && portion.contains("fringe-brush") && portion.contains("river-light") && !portion.contains(coat.svg) && actual.layers.filter({$0.kind == .vector}).count>1,"native deterministic shape expansion and review isolation")
        var neutralized=drawn.master.fork();try neutralized.accept(selfClosing,as:"eye",replacing:true)
        try check(try neutralized.project(only:"eye").layers.filter{$0.kind == .vector}.count==actual.layers.filter{$0.kind == .vector}.count,"recipe-only self-closing outer group")
        let reread=try JSONDecoder().decode(S.Master.self,from:JSONEncoder().encode(drawn.master))
        try check(try reread==drawn.master && reread.source()==expanded,"cold resume exactly preserves literal recipes and exported bytes")
        let prev=try S.groupRequest(reread,part:plan.groups[1],revision:"increase water density")
        try check(prev.user.contains("Exact old native recipe parameters") && prev.user.contains("fringe-brush") && prev.user.contains("reflectionRuns") && !prev.user.contains("<g id=\"fringe-brush\">"),"revise from compact old recipes, not expanded path dump")
        let other=try make("eye",detail.svg,nil,"["+env.replacingOccurrences(of:"\"count\":12",with:"\"count\":18")+"]")
        var mutable=reread.fork()
        try mutable.accept(other,as:"eye",replacing:true)
        try check(try mutable.groups[0]==inert && mutable.groups[1].characterDetails==detail.characterDetails && mutable.source() != expanded && reread.source()==expanded,"scoped parameter retake preserves omitted material and sibling")
        let noWater=try make("eye",detail.svg,nil,"[]")
        try mutable.accept(noWater,as:"eye",replacing:true)
        try check(try mutable.groups[1].characterDetails==detail.characterDetails && !mutable.source().contains("<g id=\"river-light\">"),"explicit [] clears only chosen material")
        let snapshot=mutable
        for bad in [
            try make("eye",detail.svg,nil,"["+env.replacingOccurrences(of:"river-light",with:"fringe-brush")+"]"),
            try make("eye",detail.svg,nil,"["+env.replacingOccurrences(of:"river-light",with:"coat-light")+"]"),
            try make("eye",detail.svg,nil,"["+env.replacingOccurrences(of:"river-light",with:"coat")+"]"),
            try make("eye",detail.svg,nil,"["+env.replacingOccurrences(of:"\"count\":12",with:"\"count\":99")+"]"),
            try make("eye",##"<g id="eye" transform="translate(400,400)"></g>"##,"["+char+"]"),
            try make("eye",##"<g id="eye" opacity="0"></g>"##,"["+char+"]") ] {
            try no {try mutable.accept(bad,as:"eye",replacing:true)}
            try check(mutable==snapshot,"bad field bound / ID / root paint rolls back atomically")
        }
        try no {_=try make("eye",detail.svg,nil,"null")}
        try no {_=try make("eye",detail.svg,"["+Array(repeating:char,count:9).joined(separator:",")+"]")}
        try no {_=try make("eye",detail.svg,nil,"["+env.replacingOccurrences(of:"\"seed\":17",with:"\"seed\":17,\"expanded\":\"not a parameter\"")+"]")}
        try no {_=try make("eye",detail.svg,"["+char.replacingOccurrences(of:"\"seed\":23",with:"\"seed\":23,\"expanded\":\"not a parameter\"")+"]")}
        try no {_=try JSONDecoder().decode(S.Group.self,from:Data(##"{"id":"eye","svg":"<g/>","expanded":""}"##.utf8))}
        let untouched=DocumentLibrary.draft(name:"detail input"),base=try lib.save(Project(name:"untouched"),to:untouched)
        let materialCtx=S.Context(scope:UUID(),model:"fixture",document:untouched.id,task:UUID()),materialFile=try file(untouched.id)
        var materialRecord=try materialFile.read(materialCtx);materialRecord.job=drawn;try materialFile.save(materialRecord)
        var awaiting=drawn;awaiting.reserve=try lib.stagePublication(drawn.master.project());awaiting.reservedDetailSVG=Data(expanded.utf8)
        materialRecord.job=awaiting;try materialFile.save(materialRecord)
        let reopenBeforeDelivery=try file(untouched.id)
        materialRecord=try reopenBeforeDelivery.read(materialCtx)
        var wrong=materialRecord.job!;wrong.reservedDetailSVG=Data("changed".utf8)
        let oldCount=lib.list().count
        try no {_=try reopenBeforeDelivery.publish(wrong,record:&materialRecord,library:lib,destination:file)}
        try check(lib.list().count==oldCount,"staged native receipt mismatch denied before creating any document")
        let entry=try reopenBeforeDelivery.publish(awaiting,record:&materialRecord,library:lib,destination:file),publishedSide=try file(entry.handle.id)
        let saved=try publishedSide.export(document:entry.handle.id,task:materialCtx.task)
        try check(try saved.master==reread && Data(contentsOf:publishedSide.sourceURL)==Data(expanded.utf8) && lib.openSnapshot(id:untouched.id).2==base,"published independent usable static SVG matches reopened editable project; original remains untouched")
        n+=try await surfaceCases()
        n+=try await faceCases()
        n+=try await studyCases()
        print("PASS \(n) Free SVG Studio: real strict importer and disk publication, scripted model; no Metal or network.")
    }
}
