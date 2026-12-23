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
        try test(S.Command.parse("SVG人物结构原画：侧颜") == .figure("侧颜"),"explicit structure route")
        func mark(_ role:String,_ x:Int,_ y:Int)->S.FigureMark {.init(role:role,group:"face",pigment:"#FF0000",x:x,y:y,r:18)}
        let anchors=[mark("near-eye",320,320),mark("far-eye",500,325),mark("nose",450,420),mark("chin",410,520),mark("signature",550,700)]
        let guide=S.FigureGuide(frame:"face",view:"quarter",signature:"broken red collar stitch",marks:anchors)
        try guide.validate(parts:["face"],format:.portrait)
        try denied {try guide.validate(parts:["face"],format:.landscape)}
        try denied {try S.FigureGuide(frame:"full",view:"quarter",signature:"collar",marks:anchors).validate(parts:["face"],format:.portrait)}
        try denied {try S.FigureGuide(frame:"face",view:"front",signature:"collar",marks:anchors.filter{$0.role != "nose"}).validate(parts:["face"],format:.portrait)}
        let body=anchors+[mark("shoulder",200,600),mark("elbow",300,630),mark("wrist",400,600),mark("hand-contact",440,605),
                          mark("hip",400,690),mark("knee",360,810),mark("ankle",415,910),mark("toe",475,930)]
        let fullGuide=S.FigureGuide(frame:"full",view:"quarter",signature:"collar",marks:body)
        try fullGuide.validate(parts:["face"],format:.portrait)
        var fullHits=Dictionary(uniqueKeysWithValues:body.map{($0.role,S.FigureGuide.Hit(x:$0.x*600/1000,y:$0.y*800/1000))})
        try test(fullGuide.diagnose(fullHits,w:600,h:800)==nil,"authored foreshortened pose is valid")
        fullHits["elbow"] = .init(x:180,y:464)
        try test(fullGuide.diagnose(fullHits,w:600,h:800)?.target.role=="elbow","wrong-side projected elbow identified")
        let profile=S.FigureGuide(frame:"face",view:"profile",signature:"collar",marks:anchors.filter{$0.role != "far-eye"})
        try profile.validate(parts:["face"],format:.portrait)
        let noCoat=try output.master.source(omitting:"coat"),original=try output.master.source()
        try test(!noCoat.contains("id=\"coat\"") && noCoat.contains("id=\"eye\"") && original.contains("id=\"coat\""),"leave-one-group-out control cannot modify original")
        _=try output.master.project(omitting:"coat")
        let w=100,h=100,none=[UInt8](repeating:0,count:w*h*4)
        var paint=none,found=[String:S.FigureGuide.Hit]()
        for m in anchors {
            let x=m.x*w/1000,y=m.y*h/1000
            for yy in y...(y+1) {for xx in x...(x+1) {let i=(yy*w+xx)*4;paint[i+2]=255;paint[i+3]=255}}
        }
        for m in anchors {found[m.role]=try S.FigureGuide.locate(m,full:paint,without:none,w:w,h:h)}
        try test(guide.diagnose(found,w:w,h:h)==nil,"measured anchors match projected relations")
        try test(try S.FigureGuide.locate(anchors[0],full:paint,without:paint,w:w,h:h)==nil,"identical visible pigment owned by another group cannot pass")
        var solid=none
        for i in stride(from:0,to:solid.count,by:4) {solid[i+2]=255;solid[i+3]=255}
        try test(try S.FigureGuide.locate(anchors[0],full:solid,without:none,w:w,h:h)==nil,"a whole flat colour field does not certify a feature")
        found["nose"] = .init(x:10,y:90)
        try test(guide.diagnose(found,w:w,h:h)?.target.role=="nose","distorted eye-nose segment is localized")
        found["nose"]=nil
        let fault=guide.diagnose(found,w:w,h:h)
        let veto=S.Finding.enforcing(fault,on:.init(ready:true),previous:nil)
        try test(!veto.ready && veto.group=="face" && veto.window?.local==true && veto.structureRole=="nose","native evidence vetoes a false visual pass")
        let again=S.Finding.enforcing(fault,on:.init(ready:true,resolvedPrevious:true),previous:veto)
        try test(again.resolvedPrevious==false,"unfixed structural point cannot be approved in round two")
        let legacy=S.Finding.enforcing(nil,on:.init(ready:true,structureRole:"spoof"),previous:nil)
        try test(legacy.ready && legacy.structureRole==nil,"model cannot inject measured role")
        try test(S.Command.parse("SVG复杂姿势原画：俯视") == .complexPose("俯视") && S.canStudy("SVG复杂姿势原画：俯视"),"explicit bilateral entry")
        let markRole="other-wrist",under=S.FigureMark(role:markRole,group:"rear",pigment:"#FF0000",x:500,y:500,r:18)
        let cover=S.PoseProof.Cover(role:markRole,front:"coat",ink:"#0000FF")
        let extra=body.filter{["shoulder","elbow","wrist","hand-contact","hip","knee","ankle","toe"].contains($0.role)}.map { m in
            m.role=="wrist" ? under:S.FigureMark(role:"other-"+m.role,group:"rear",pigment:m.pigment,x:min(990,m.x+240),y:m.y,r:m.r)
        }
        var bilateral=S.FigureGuide(frame:"full",view:"quarter",signature:"collar",marks:body+extra)
        bilateral.pose = .init(side:"left",pitch:"level",overlaps:[cover])
        try bilateral.validate(parts:["rear","face","coat"],format:.portrait)
        try denied {try bilateral.validate(parts:["coat","face","rear"],format:.portrait)}
        var wrongSide=bilateral;wrongSide.pose = .init(side:"viewer-left",pitch:"level",overlaps:[cover])
        try denied {try wrongSide.validate(parts:["rear","face","coat"],format:.portrait)}
        var bBudget=bilateral
        let crowded=bilateral.marks.enumerated().map{ idx,m -> S.FigureMark in
            let group=idx<4 ? "different-"+String(idx):m.group
            return .init(role:m.role,group:group,pigment:m.pigment,x:m.x,y:m.y,r:m.r)
        }
        bBudget = .init(frame:"full",view:"quarter",signature:"collar",marks:crowded,pose:bilateral.pose)
        try denied {try bBudget.validate(parts:["rear","face","different-0","different-1","different-2","different-3","coat"],format:.portrait)}
        var hiddenRear=none,frontBlue=none
        for y in 49...51 {for x in 49...51 {let i=(y*w+x)*4;hiddenRear[i+2]=255;hiddenRear[i+3]=255}}
        for y in 43...57 {for x in 43...57 {let i=(y*w+x)*4;frontBlue[i]=255;frontBlue[i+3]=255}}
        func witness(_ full:[UInt8],_ minusRear:[UInt8],_ minusFront:[UInt8],_ both:[UInt8])throws->S.PoseProof.Contact {
            try S.PoseProof.witness(mark:under,cover:cover,full:full,minusRear:minusRear,minusFront:minusFront,minusBoth:both,w:w,h:h)
        }
        if case .proven=try witness(frontBlue,frontBlue,hiddenRear,none) {n+=1} else {throw S.Problem("genuine hidden paint not found")}
        if case .missingRear=try witness(frontBlue,frontBlue,none,none) {n+=1} else {throw S.Problem("absent hidden drawing passed")}
        if case .missingRear=try witness(frontBlue,frontBlue,hiddenRear,hiddenRear) {n+=1} else {throw S.Problem("unrelated red background passed")}
        if case .missingCover=try witness(hiddenRear,none,hiddenRear,none) {n+=1} else {throw S.Problem("visible rear misclassified as occluded")}
        // No difference in the outer composition is permitted only with a separate reveal proof.
        try S.checkLocalPixels(frontBlue,frontBlue,width:w,height:h,window:under.repairWindow,requireChange:false)
        try S.checkLocalPixels(none,hiddenRear,width:w,height:h,window:under.repairWindow)
        var escaped=hiddenRear;escaped[0]=50
        try denied {try S.checkLocalPixels(none,escaped,width:w,height:h,window:under.repairWindow)}
        let perspective=[mark("upper-a",200,400),mark("upper-b",320,400),mark("lower-a",205,780),mark("lower-b",275,780)]
        var pitched=S.FigureGuide(frame:"full",view:"quarter",signature:"collar",marks:bilateral.marks+perspective)
        pitched.pose = .init(side:"left",pitch:"high",overlaps:[cover]);try pitched.validate(parts:["rear","face","coat"],format:.portrait)
        pitched.pose = .init(side:"left",pitch:"low",overlaps:[cover]);try denied {try pitched.validate(parts:["rear","face","coat"],format:.portrait)}
        return n
    }
    private enum Failure:Error {case missing}
}
