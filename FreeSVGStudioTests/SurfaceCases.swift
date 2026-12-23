import Foundation

// Stateful compatibility/rollback tests, separate from optical pixel validation.
extension Checks {
    @MainActor static func surfaceCases() async throws -> Int {
        typealias S=FreeSVGStudio
        var n=0
        func expect(_ b:Bool,_ why:String)throws {guard b else {throw S.Problem(why)};n+=1}
        func group(_ svg:String,_ params:[String:Any]=[:])throws->S.Group {
            var d=params;d["id"]="coat";d["svg"]=svg
            return try JSONDecoder().decode(S.Group.self,from:JSONSerialization.data(withJSONObject:d))
        }
        let target=##"<g id="coat"><path id="coat-panel" d="M100 100 Q160 80 190 120 L165 240 L95 235Z" fill="#58677A"/><rect id="coat-belt" x="80" y="180" width="140" height="16" fill="#20232A"/></g>"##
        let plan=S.Plan(title:"Layer ordering",format:.portrait,look:"coat under brass belt",defs:"",groups:[.init(id:"coat",note:"first"),.init(id:"air",note:"behind nothing")])
        let draft=S.Master(id:UUID(),brief:"inspect coat materials",plan:plan)
        let seam:[String:Any]=["id":"thread","kind":"stitchedSeam","guide":[[110,125],[130,130],[137,165],[139,210]],"widths":[2,3,2],"region":[100,110,60,110],"palette":["#302C3A","#715447","#DFC5AD"],"density":4,"seed":6]
        let light:[String:Any]=["id":"key-light","kind":"celPlanes","target":"coat-panel","region":[92,90,106,165],"key":[-0.6,-0.8],"palette":["#302444","#8A6271","#E1BE99"],"strength":0.75,"softness":0.55]
        let b=[["recipe":"thread","target":"coat-panel"]]
        let coat=try group(target,["characterDetails":[seam],"surfaceLights":[light],"surfaceBindings":b])
        let air=S.Group(id:"air",svg:##"<g id="air"><circle id="air-drop" cx="20" cy="16" r="5" fill="#AADDDD"/></g>"##)
        try expect(try S.groupRequest(draft,part:plan.groups[0],revision:nil).system.contains(NativeSurfaceLight.instructions),"No live light schema in assistant request")
        var snapshots=[S.Job](),pings=[String]()
        let done=try await S.draw(S.Job(master:draft,userEdit:nil,requiresReview:false),visual:false,gate:{},generate:{_,p,_ in p.id=="coat" ? coat:air},preview:{_ in},inspect:{_,_ in throw S.Problem("unexpected review")},checkpoint:{snapshots.append($0)},status:{pings.append($0)})
        let m=done.master,raw=try m.source()
        try expect(snapshots.last?.master==m && pings.contains(where:{$0.contains("本机展开 2")}),"missing surface-job checkpoint")
        let ids=["id=\"coat-panel\"","id=\"key-light\"","id=\"thread\"","id=\"coat-belt\""]
        let places=ids.compactMap{raw.range(of:$0)?.lowerBound}
        try expect(places.count==ids.count && places==places.sorted() && raw.components(separatedBy:"<clipPath").count==2,"light/seam not inside one ordered target surface")
        let isolated=try m.source(only:"air")
        try expect(!isolated.contains("native-surface-") && !isolated.contains("key-light") && isolated.contains(air.svg),"isolated group leaked a non-owned generated definition")
        try expect(try JSONDecoder().decode(S.Master.self,from:JSONEncoder().encode(m)).source()==raw,"cold regeneration changed original source")
        let req=try S.groupRequest(m,part:plan.groups[0],revision:"change only cloth hue")
        try expect(req.user.contains("surfaceBindings") && req.user.contains("surfaceLights") && req.user.contains("key-light") && !req.user.contains("<clipPath"),"retouch must receive compact directions")
        var revision=m.fork()
        let altered=target.replacingOccurrences(of:"L165 240",with:"L175 245")
        try revision.accept(group(altered),as:"coat",replacing:true)
        try expect(try revision.source().components(separatedBy:"L175 245").count==3 && revision.groups[1]==air,"retouch did not rebuild clip from the revised shape")
        let accepted=revision
        func rejects(_ svg:String,_ params:[String:Any]=[:])throws {
            do {try revision.accept(group(svg,params),as:"coat",replacing:true)}
            catch {try expect(revision==accepted,"failed repair changed accepted artwork");return}
            throw S.Problem("failed to reject incompatible binding/light")
        }
        try rejects(altered.replacingOccurrences(of:"coat-panel",with:"renamed"))
        try rejects(altered,["characterDetails":[]])
        try rejects(altered,["surfaceBindings":[["recipe":"key-light","target":"coat-panel"]]])
        try rejects(altered,["surfaceBindings":[["recipe":"thread","target":"air-drop"]]])
        try rejects(altered,["surfaceBindings":b+b])
        try rejects(altered,["surfaceBindings":[["recipe":"thread","target":"coat-panel","expanded":"cache"]]])
        try rejects(altered,["surfaceLights":NSNull()])
        try rejects(altered,["surfaceBindings":NSNull()])
        var badLight=light;badLight["strength"]=1.1;try rejects(altered,["surfaceLights":[badLight]])
        try rejects(altered,["surfaceLights":Array(repeating:light,count:8)])
        try rejects(altered.replacingOccurrences(of:"id=\"coat-belt\"",with:"id=\"native-surface-coat-panel\""))
        try rejects(altered.replacingOccurrences(of:"id=\"coat-belt\"",with:"id=\"coat-belt\" clip-path=\"url(#native-surface-coat-panel)\""))
        try rejects(altered.replacingOccurrences(of:"id=\"coat-belt\"",with:"id=\"coat-belt\" style=\"clip-path:url(#native-surface-coat-panel)\""))
        try revision.accept(group(altered,["surfaceLights":[]]),as:"coat",replacing:true)
        try expect(try !revision.source().contains("key-light") && revision.source().contains("native-surface-coat-panel"),"clearing lights also cleared unrelated bound seam")
        try revision.accept(group(altered,["surfaceBindings":[]]),as:"coat",replacing:true)
        let floating=try revision.source()
        try expect(!floating.contains("<clipPath") && floating.range(of:"id=\"thread\"")!.lowerBound>floating.range(of:"id=\"coat-belt\"")!.lowerBound,"explicitly unbinding old recipe did not restore legacy stacking")
        let legacy=try group(target)
        let solely=S.Plan(title:"Legacy",format:.portrait,look:"legacy at bounds",defs:"",groups:[.init(id:"coat",note:"old")])
        var previous=S.Master(id:UUID(),brief:"old job",plan:solely);try previous.accept(legacy,as:"coat",replacing:false)
        let exact="<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"1200\" height=\"1600\" viewBox=\"0 0 1200 1600\">\n\n"+target+"\n</svg>"
        try expect(try previous.source()==exact,"plain historic master's bytes changed")
        func archival(_ value:S.Master)throws->S.Master {
            var json=try JSONSerialization.jsonObject(with:JSONEncoder().encode(value)) as! [String:Any]
            json.removeValue(forKey:"surfaceStackVersion")
            return try JSONDecoder().decode(S.Master.self,from:JSONSerialization.data(withJSONObject:json))
        }
        var old=try archival(previous)
        try expect(try old.surfaceStackVersion==nil && old.source()==exact && !old.project().layers.contains(where:{$0.tags.contains(Project.svgPainterStackTag)}),"old draft unexpectedly enabled new stacking")
        try old.accept(try group(target,["surfaceLights":[light]]),as:"coat",replacing:true)
        try expect(try old.surfaceStackVersion==1 && old.project().layers.contains(where:{$0.tags.contains(Project.svgPainterStackTag)}),"non-overlapping legacy stack did not migrate")
        try old.accept(try group(target,["surfaceLights":[]]),as:"coat",replacing:true)
        try expect(try old.source()==exact && old.project().layers.contains(where:{$0.tags.contains(Project.svgPainterStackTag)}),"removing the final binding toggled painter ordering")
        let nested=target.replacingOccurrences(of:"<rect id=",with:"<g><g><circle cx=\"137\" cy=\"184\" r=\"12\" fill=\"#EE8844\"/></g></g><rect id=")
        var historical=S.Master(id:UUID(),brief:"legacy hierarchy",plan:solely)
        try historical.accept(try group(nested),as:"coat",replacing:false)
        historical=try archival(historical);let archive=historical
        do {try historical.accept(try group(nested,["surfaceLights":[light]]),as:"coat",replacing:true);throw S.Problem("upgrade should have been refused")}
        catch let error as S.Problem {try expect(error.reason.contains("旧稿含顺序不同") && historical==archive,"unsafe archive migration touched sibling stack")}
        // Optionally check new code against actual historical native originals, without embedding
        // a user's artwork in the repository. Both environment paths are explicitly test-supplied.
        let env=ProcessInfo.processInfo.environment
        for pair in ["1","2"] {
            if let path=env["FREE_SVG_ARCHIVE_MASTER_"+pair],let pathSVG=env["FREE_SVG_ARCHIVE_SVG_"+pair] {
                let previous=try JSONDecoder().decode(S.Master.self,from:Data(contentsOf:URL(fileURLWithPath:path)))
                let data=try Data(contentsOf:URL(fileURLWithPath:pathSVG))
                try expect(try previous.surfaceStackVersion==nil && Data(previous.source().utf8)==data && !previous.project().layers.contains(where:{$0.tags.contains(Project.svgPainterStackTag)}),"historical authored material receipt diverged")
            }
        }
        return n
    }
}
