import Foundation

extension Checks {
    @MainActor static func studyCases()async throws->Int {
        typealias S=FreeSVGStudio
        var n=0
        func test(_ ok:Bool,_ name:String)throws {guard ok else {throw S.Problem("study regression: "+name)};n+=1}
        func denied(_ f:()throws->Void)throws {do {try f()}catch {n+=1;return};throw S.Problem("expected rejection")}
        let box=S.Window(x:100,y:100,w:200,h:200)
        try test(S.canStudy("SVG人物原画：夜班") && S.canStudy("继续SVG原画") && !S.canStudy("SVG修稿：eye：改色"),"eligible explicit commands")
        try test(!S.Window(x:Int.max,y:0,w:Int.max,h:3).valid && !S.Window(x:0,y:0,w:1000,h:1000).local,"untrusted and nonlocal windows")
        let zero=[UInt8](repeating:0,count:10*10*4)
        var inBox=zero;inBox[(2*10+2)*4]=40
        try S.checkLocalPixels(zero,inBox,width:10,height:10,window:box)
        var spill=inBox;spill[0]=40
        try denied {try S.checkLocalPixels(zero,spill,width:10,height:10,window:box)}
        try denied {try S.checkLocalPixels(zero,zero,width:10,height:10,window:box)}
        try test((1...11).filter{S.StudyLedger.observe(after:$0,of:12)}==[1,6,11],"distributed observations, capped")
        let ids=["back","coat","eye"]
        var plan=S.Plan(title:"Study",format:.portrait,look:"test",defs:"",groups:ids.map{.init(id:$0,note:"paint "+$0,focus:box)})
        try denied {try plan.checkStudy()}
        plan.direction = .init(line:"broken ink",values:"three masses",space:"low horizon",identity:"red collar",light:"window")
        plan.pinnedStyle="quiet foreground"
        let base=S.Master(id:UUID(),brief:"an original still",plan:plan)
        let start=S.Job(master:base,userEdit:nil,requiresReview:true,study:S.StudyLedger())
        func block(_ id:String,_ tone:String)->S.Group {
            S.Group(id:id,svg:"<g id=\""+id+"\"><rect x=\"120\" y=\"220\" width=\"30\" height=\"30\" fill=\""+tone+"\"/></g>")
        }
        // Exercise the production state machine, using fixed paintings and no image service.
        var saved=start,seen=[String](),reviews=0,localChecks=0
        let output=try await S.studyDraw(start,authorized:true,gate:{},paint:{ master,part,intent,window in
            if window != nil {seen.append(part.id);try test(!master.groups.isEmpty && intent==nil,"observations use accepted original art")}
            let request=try S.groupRequest(master,part:part,revision:intent)
            try test(request.user.contains("broken ink") && request.user.contains("Target study window"),"locked direction at each group")
            return block(part.id,intent==nil ? "#234567":"#715468")
        },inspect:{ m,prior in
            reviews+=1
            if reviews==1 {return .init(ready:false,group:"coat",note:"correct edge",window:box)}
            try test(prior != nil,"review knows which flaw was targeted")
            if reviews==2 {return .init(ready:false,group:"eye",note:"correct light",window:box,resolvedPrevious:true)}
            return .init(ready:true,resolvedPrevious:true)
        },verifyLocal:{ old,next,w in
            localChecks+=1;try test(w==box && zip(old.groups,next.groups).filter{$0.0 != $0.1}.count==1,"one candidate group only")
        },preview:{ _ in },checkpoint:{ job in
            if !job.reviewed {try test(!job.master.groups.contains(where:{$0.svg.contains("#715468")}),"no speculative master persisted")}
            saved=job
        },status:{_ in})
        try test(seen==["coat","eye"] && reviews==3 && localChecks==2 && output.reviewed && saved.reviewed && output.master.groups[0]==block("back","#234567"),"two approved local repairs, preserved sibling")
        let reopened=try JSONDecoder().decode(S.Job.self,from:JSONEncoder().encode(output))
        try test(reopened.study?.inspections==3 && reopened.study?.fixes==2 && reopened.master.plan.pinnedStyle==plan.pinnedStyle,"ledger and look round-trip")
        var rawCalls=0
        do {
            _=try await S.studyDraw(start,authorized:false,gate:{},paint:{_,p,_,_ in rawCalls+=1;return block(p.id,"#222222")},inspect:{_,_ in rawCalls+=1;return .init(ready:true)},verifyLocal:{_,_,_ in},preview:{_ in},checkpoint:{_ in},status:{_ in})
            throw Failure.missing
        } catch is S.Problem {try test(rawCalls==0,"no fresh consent, no callbacks")}
        var rollback=start
        do {
            _=try await S.studyDraw(start,authorized:true,gate:{},paint:{_,p,intent,_ in block(p.id,intent==nil ? "#234567":"#FFFFFF")},inspect:{_,_ in .init(ready:false,group:"eye",note:"reduce glare",window:box)},verifyLocal:{_,_,_ in throw S.Problem("protected pixels changed")},preview:{_ in},checkpoint:{rollback=$0},status:{_ in})
            throw Failure.missing
        } catch is S.Problem {
            try test(rollback.blocked != nil && !rollback.reviewed && rollback.master.groups==ids.map{block($0,"#234567")},"spill rolls back and withholds publication")
        }
        var exhausted=rollback;exhausted.blocked=nil;exhausted.study?.inspections=3
        do {
            _=try await S.studyDraw(exhausted,authorized:true,gate:{},paint:{_,_,_,_ in throw Failure.missing},inspect:{_,_ in throw Failure.missing},verifyLocal:{_,_,_ in},preview:{_ in},checkpoint:{_ in},status:{_ in})
            throw Failure.missing
        } catch is S.Problem {n+=1}
        return n
    }
    private enum Failure:Error {case missing}
}
