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
        try m.accept(eye,as:"eye",replacing:false);let source=m.source(),native=try m.project()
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
        print("PASS \(n) Free SVG Studio: real strict importer and disk publication, scripted model; no Metal or network.")
    }
}
