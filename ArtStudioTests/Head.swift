import Foundation
extension Suite {
    @MainActor static func headCases()async throws->Int {
        typealias A=ArtStudio;typealias H=A.HeadChart;typealias D=A.HeadDrawing;typealias P=D.Pen
        var count=0;func ok(_ value:Bool,_ why:String)throws {guard value else {throw A.Problem(why)};count+=1}
        func head(_ yaw:Int=26,_ left:H.Lid = .open,_ right:H.Lid = .open,_ roll:Int=9)->H {
            .init(part:"head",cx:580,cy:490,width:245,height:290,yaw:yaw,pitch:6,roll:roll,eyeY:40,noseY:62,mouthY:75,gap:45,eyeWidth:20,mouthWidth:39,gazeX:31,gazeY:-12,left:left,right:right,planes:0)
        }
        func pen(_ v:[[Double]],_ c:String,_ w:Double?=nil)->P {.init(curve:v,color:c,width:w,pressure:nil)}
        let skin=pen([[50,0],[90,0,100,23,100,49],[100,75,77,96,54,99],[30,100,0,75,0,48],[0,18,18,1,50,0]],"#C89680")
        let brow=pen([[4,56],[23,29,65,25,94,53]],"#42323E",3)
        let eye=D.Eye(corners:[54,49],top:[27,13,68,12],bottom:[28,80,72,89],colors:["#DED4C8","#788074","#271F2E","#3A2D36"],radius:0.20,pupil:0.54,weight:2.1)
        let open=D.Side(brow:brow,open:eye,closed:nil),closed=D.Side(brow:brow,open:nil,closed:pen([[6,48],[40,72,72,62,94,43]],"#42323E",2))
        let nose=pen([[43,12],[42,46,66,69],[55,82,32,71]],"#835B58",2)
        let lip=pen([[5,47],[42,28,76,40,96,55],[69,82,29,82,5,47]],"#A46C71"),seam=pen([[8,49],[37,50,68,55,94,55]],"#563C49",2)
        func recipe(_ l:D.Side?,_ r:D.Side?)->D {.init(skin:skin,planes:[],left:l,right:r,nose:nose,lip:lip,seam:seam)}
        let parts=["head","coat"].map{A.Part(id:$0,name:$0,direction:"test",x:48,y:31)}
        let plan=A.Plan(name:"Head fixture",look:"rolled",palette:["#42323E","#C89680"],parts:parts)
        let c=head();try c.check(plan)
        try ok(c.axis("rightEye").1<c.axis("leftEye").1,"real projected far eye compression")
        try ok(head(-26).axis("leftEye").1<head(-26).axis("rightEye").1,"mirrored turn without mirroring style")
        var d=try A.Draft(kind:.actor,brief:"expressive face",plan:plan,scope:UUID(),model:"fixture",review:false,staged:true)
        d.standaloneHead=c
        let face=try recipe(open,open).block(c,plan:plan),profile=head(72,.open,.hidden)
        let profileBlock=try recipe(open,nil).block(profile,plan:plan)
        try ok(profileBlock.marks.count==profile.count && profile.count+5==c.count,"no far brow, eye, iris or pupil in profile")
        let blink=head(0,.closed,.open),wink=try recipe(closed,open).block(blink,plan:plan)
        try ok(wink.marks.count==face.marks.count-3,"closed lid is authored ink, not a white aperture")
        var rejected=false;do {_=try recipe(open,open).block(profile,plan:plan)} catch {rejected=true};try ok(rejected,"extra side rejected")
        var baseCalls=0,patches=[String](),states=[A.Draft]()
        let finished=try await A.run(d,visual:false,checked:{},paint:{_,p,_ in
            baseCalls+=1
            if p.id=="head" {return face}
            return try NativeArtMaster.decodeBlock(Data(##"{"id":"coat","name":"coat","marks":[{"path":"M 250 790 L 890 790 L 890 1380 L 250 1380 Z","fill":"#46515A"}]}"##.utf8))
        },patch:{src,p,pass,_ in
            patches.append(p.id);let x=pass == .material ? 481:475
            let mark=NativeArtMaster.Mark(path:"M \(x) 970 L \(x+4) 970 L \(x) 975 Z",fill:"#5D6770",stroke:nil,width:nil,opacity:nil,gradient:nil,brush:nil,points:nil,pressure:nil,spacing:nil,angle:nil,seed:nil)
            return .init(id:p.id,pass:pass,baseCount:src.master.block(for:p.id)!.marks.count,marks:[mark])
        },preview:{_,_ in},inspect:{_,_ in throw A.Problem("unexpected images")},checkpoint:{states.append($0)},status:{_ in})
        try ok(baseCalls==2 && patches==["coat","coat"] && finished.complete && finished.master.block(for:"head")==face,"first face built once; no generic double-eye passes")
        let reopen=try JSONDecoder().decode(A.Draft.self,from:JSONEncoder().encode(finished))
        try reopen.validate(scope:finished.scope,model:finished.model)
        let trim=A.HeadAdjustment(moves:[.init(role:"leftEye",dx:2,dy:1,sx:94,sy:105),.init(role:"leftBrow",dx:2,dy:1,sx:94,sy:105),.init(role:"mouth",dx:-1,dy:0,sx:102,sy:100)],observation:"Acting side against the nose.")
        let fixed=try trim.apply(reopen,focus:parts[0]),new=fixed.master.block(for:"head")!
        try ok(fixed.master.block(for:"coat")==finished.master.block(for:"coat") && new.marks[0]==face.marks[0] && new.clip==face.clip && new.pivot==face.pivot,"original silhouette and sibling unchanged")
        for b in c.bands {
            let selected=["leftEye","leftBrow","mouth"].contains(b.role)
            try ok(b.range.allSatisfy{i in (face.marks[i].path != new.marks[i].path)==selected &&
                face.marks[i].fill==new.marks[i].fill && face.marks[i].pathPressure==new.marks[i].pathPressure},"one edit carries every original curve in "+b.role)
        }
        var refused=false;do{_=try trim.apply(reopen,focus:.init(id:"head",name:"",direction:"",x:5,y:5))}catch{refused=true}
        try ok(refused,"cross-window original controls cannot be moved")
        var hits=[String:A.HeadHit]()
        for b in c.bands {let q=b.role=="head" ? Vec2(Double(c.cx),Double(c.cy)):c.axis(b.role).0;hits[b.role] = .init(n:40,x:q.x,y:q.y)
            if b.role.hasSuffix("Eye") {let a=c.point(b.role,50+Double(c.gazeX)*0.39,50);hits[b.role+"Pupil"] = .init(n:10,x:a.x,y:a.y)}}
        try ok(A.headFaults(c,hits:hits).isEmpty,"rolled relationships accepted without beauty scoring")
        hits["rightEyePupil"]=nil;try ok(!A.headFaults(c,hits:hits).isEmpty,"occlusion cannot masquerade as visible gaze")
        // Same public three-pass state machine and first registered paint call, not a manual effect.
        typealias Light=A.FaceLight;typealias Site=Light.Site
        let litPlan=A.Plan(name:"Individual light",look:"side light",palette:["#42303D","#ECD3AB","#C89680"],parts:[parts[0]])
        var lit=c;lit.relief=Light(finish:.soft,key:[-65,-42,62],light:1,shade:0,strength:57,sites:[.leftSocket,.bridge,.rightCheek])
        func surf(_ site:Site,_ normal:[Int],_ recess:Int)->A.FacePatch {
            .init(site:site,curve:[[8,44],[16,8,63,6,92,37],[83,61,52,92,16,74],[4,61,8,44]],normal:normal,shelter:recess)
        }
        var lightSheet=recipe(open,open);lightSheet.surfaces=[surf(.leftSocket,[28,35,53],62),surf(.bridge,[-83,-25,44],4),surf(.rightCheek,[73,36,50],12)]
        var staged=try A.Draft(kind:.actor,brief:"tri-quarter face in side light",plan:litPlan,scope:UUID(),model:"fixture",review:false,staged:true)
        staged.standaloneHead=lit;var draws=0
        let painting=try await A.run(staged,visual:false,checked:{},paint:{now,part,_ in
            guard let chart=now.headChart,chart.part==part.id else {throw A.Problem("detached chart")}
            draws+=1;return try lightSheet.block(chart,plan:now.plan)
        },preview:{_,_ in},inspect:{_,_ in throw A.Problem("unexpected visual request")},checkpoint:{_ in},status:{_ in})
        let original=painting.master.block(for:"head")!,encoded=try JSONEncoder().encode(painting)
        let reopened=try JSONDecoder().decode(A.Draft.self,from:encoded);try reopened.validate(scope:painting.scope,model:"fixture")
        try ok(draws==1 && painting.complete && reopened.master==painting.master,"actual first paint contains round-trippable light; no extra painting turn")
        try ok(original.marks[0].path==face.marks[0].path && original.marks[0].fill==face.marks[0].fill && original.marks[0].gradient?.stops.count==4,"base path/pigment preserved with editable opaque ramp")
        let offset=lit.relief!.sites.count
        try ok(Array(original.marks.dropFirst(1+offset))==Array(face.marks.dropFirst()),"every brow, eye, mouth and nose is authored exactly as before lighting")
        try ok(try Light.pigment("#000000","#FFFFFF",0.5)=="#BCBCBC","no muddy sRGB midpoint")
        let shift=A.HeadAdjustment(moves:[.init(role:"nose",dx:2,dy:-1,sx:102,sy:102)],observation:"Move whole nose slightly.")
        let shifted=try shift.apply(reopened,focus:parts[0]).master.block(for:"head")!,bi=lit.reliefStart+1
        try ok(shifted.marks[bi].path != original.marks[bi].path && shifted.marks[bi].gradient==original.marks[bi].gradient && shifted.marks[0]==original.marks[0],"bridge travels with nose while retaining light and original skull")
        var grade=A.HeadAdjustment(moves:[],observation:"Soften the actual near socket without moving the eye.")
        grade.tones=[.init(site:.leftSocket,gain:83,edge:-4)]
        let revised=try grade.apply(reopened,focus:parts[0]),regraded=revised.master.block(for:"head")!
        let verdict=A.Verdict(approved:false,target:lit.part,issue:.light,x:48,y:31,observation:"Socket too hard.")
        try A.preserveFaceActing(reopened,revised,after:verdict)
        try ok(regraded.marks[lit.reliefStart].opacity != original.marks[lit.reliefStart].opacity &&
               zip(regraded.marks,original.marks).allSatisfy{$0.0.path==$0.1.path},"tonal repair changes pigment envelope, not geometry")
        var geometryRejected=false;do {try A.preserveFaceActing(reopened,shift.apply(reopened,focus:parts[0]),after:verdict)}catch{geometryRejected=true}
        try ok(geometryRejected,"even a valid facial move is not authorized by a light verdict")
        var free=c;free.unlit="flat";free.acting="asDrawn";free.eyeStyle="asDrawn";try H.decision(free,nil,plan)
        let originalFlat=try recipe(open,open).block(free,plan:plan);try ok(originalFlat==face,"explicit flat style byte-identical, including asymmetry")
        var bad=false;do {_=try lightSheet.block(free,plan:plan)}catch{bad=true};try ok(bad,"flat plan cannot silently receive lighting paint")
        var dark=lit;dark.relief = .init(finish:.cel,key:[0,0,-90],light:1,shade:0,strength:48,sites:lit.relief!.sites)
        let rear=try lightSheet.block(dark,plan:litPlan)
        try ok(rear.marks[0].gradient?.kind=="radial" && rear.marks[0].gradient != original.marks[0].gradient,"backlight is not a left-facing preset")
        var prof=profile;prof.relief=lit.relief;bad=false;do{try prof.check(litPlan)}catch{bad=true};try ok(bad,"cannot require far cheek at profile")
        let lockPart=A.Part(id:"fringe",name:"one foreground lock",direction:"forehead",x:44,y:26)
        let actPlan=A.Plan(name:"Held breath",look:"asymmetric",palette:litPlan.palette,parts:[parts[0],lockPart])
        var performed=lit
        performed.beat = .init(left:.init(brow:54,lid:46,pull:58),right:.init(brow:-12,lid:8,pull:-24),intent:"Holds back a reply.")
        performed.fringe = .init(part:lockPart.id,reach:5,density:25);performed.rimCount=1
        performed.eyeStyle="asDrawn";try H.decision(performed,nil,actPlan)
        var actingSheet=lightSheet
        actingSheet.edges=[.init(start:24,end:44,color:"#523C44",width:4,forces:[0.05,0.68,1,0.08])]
        actingSheet.lock=pen([[16,1],[24,0,40,2,44,5],[43,14,36,30,29,32],[32,16,22,10,16,1]],"#42303D")
        let painted=try actingSheet.block(performed,plan:actPlan),witness=try actingSheet.source(performed,plan:actPlan)!
        let rest=witness.neutral!,foreground=witness.fringe!
        try ok(painted.clip==rest.clip && painted.marks[0]==rest.marks[0] && foreground.clip==foreground.marks.first?.path,"same actor and same solid foreground/shadow source")
        let pband=performed.bands.first{$0.role=="mouth"}!.range
        try ok(pband.allSatisfy{painted.marks[$0].path != rest.marks[$0].path},"lip fill and open seam bend together without a second mouth")
        let rim=painted.marks[performed.rimStart]
        try ok(rim.path?.contains(" C ")==true && rim.pathPressure?.first==[0.05] && rim==rest.marks[performed.rimStart],"original contour Béziers carry native pressure")
        let cast=performed.castStart
        try ok(painted.marks[cast].fill==actPlan.palette[0] && painted.marks[cast].path != foreground.clip && painted.marks[cast] != painted.marks[cast+1],"independent skin-side offsets from the same lock and palette")
        var act=try A.Draft(kind:.actor,brief:"one held beat",plan:actPlan,scope:UUID(),model:"offline",review:false,staged:true)
        act.standaloneHead=performed;var remoteBase=0,localBase=0
        let combined=try await A.run(act,visual:false,checked:{},paint:{src,part,_ in
            if let lock=src.faceSource?.fringe,lock.id==part.id {localBase+=1;return lock}
            remoteBase+=1;return painted
        },patch:{src,part,pass,_ in
            let m=NativeArtMaster.Mark(path:pass == .material ? "M 535 382 L 537 385":"M 534 382 L 537 386",fill:nil,stroke:"#64505A",width:1.2,opacity:1,gradient:nil,brush:nil,points:nil,pressure:nil,spacing:nil,angle:nil,seed:nil)
            return .init(id:part.id,pass:pass,baseCount:src.master.block(for:part.id)!.marks.count,marks:[m])
        },faceSource:{_,_,_ in witness},preview:{_,_ in},inspect:{_,_ in throw A.Problem("unexpected image")},checkpoint:{try $0.validateFaceSource()},status:{_ in})
        let loaded=try JSONDecoder().decode(A.Draft.self,from:JSONEncoder().encode(combined));try loaded.validate(scope:act.scope,model:"offline")
        try ok(loaded.complete && remoteBase==1 && localBase==1 && loaded.faceSource?.neutral==rest && loaded.master.block(for:lockPart.id)?.marks.first==foreground.marks.first,"one original face response also paints the real foreground and reopens with the same counterform")
        let replayed=try shift.apply(loaded,focus:parts[0])
        try ok(replayed.faceSource?.neutral?.marks[bi].path != rest.marks[bi].path && replayed.faceSource?.fringe==foreground,"later safe correction carries the reference; no stale neutral falsely proves acting")
        var lost=loaded;lost.faceSource=nil;bad=false;do{try lost.validateFaceSource()}catch{bad=true};try ok(bad,"missing original cannot silently lead to a fresh reference request")
        var flatAct=c;flatAct.unlit="flat";flatAct.acting="asDrawn"
        try ok(try recipe(open,open).block(flatAct,plan:plan)==face,"explicit as-drawn eye and curves are unchanged")
        // A locked bright window on the cornea, not a hardcoded star on top of every pupil.
        typealias Glass=A.OpticalPaint
        var glossy=performed;glossy.eyeStyle=nil
        glossy.optics = .init(left:.init(catchlight:true,tear:true),right:.init(catchlight:true,tear:false),lamp:nil,wings:1,lipTone:true)
        let ls=Glass.Iris(crown:[0.82,0.92,0.67,0.86,0.74],root:[0.71,0.89,0.78,0.92,0.82],collar:0.84,inner:"#77A08A",depth:59,tear:[14,78,8])
        let rs=Glass.Iris(crown:[0.69,0.80,0.92,0.77,0.86],root:[0.80,0.73,0.93,0.85,0.72],collar:0.83,inner:"#749883",depth:55,tear:nil)
        var optics=Glass(left:ls,right:rs,window:[[-76,-42],[80,-34],[68,61],[-72,48]],size:34,density:80,
                         alae:[.init(curve:[[41,67],[31,57,19,68,14,77]],color:"#774E51",width:2.1,pressure:[[0.08],[0.72,0.48,0.05]])],lip:[2,46,61])
        var lensSheet=actingSheet;lensSheet.glass=optics
        try H.decision(glossy,nil,actPlan)
        let resolved=try lensSheet.resolvedGlass(glossy,plan:actPlan),primary=try lensSheet.block(glossy,plan:actPlan),stored=try lensSheet.source(glossy,plan:actPlan)!
        try ok(stored.opticalMask==resolved.opticalMask && stored.neutral?.marks.count==primary.marks.count,"rest, posed and resumed eyes share resolved visible slots")
        let lr=resolved.bands.first{$0.role=="leftEye"}!,lg=lr.range.lowerBound,pr=resolved.pupilIndex(lr)!
        try ok(pr==lg+3 && primary.marks[pr].fill==eye.colors[2] && primary.marks[lg].gradient != nil && primary.marks[lg+2].gradient != nil && primary.marks[lg+1].path != primary.marks[lg+2].path,"actual volume, own collarette and original pupil colour")
        let mr=resolved.bands.first{$0.role=="mouth"}!,nr=resolved.bands.first{$0.role=="nose"}!
        try ok(primary.marks[mr.range.lowerBound].path==painted.marks[pband.lowerBound].path && primary.marks[mr.range.lowerBound].gradient != nil && nr.range.count==2,"actual lip shape/acting unchanged under pigment; original nose and bounded alar stroke")
        var gd=act;gd.standaloneHead=glossy
        let firstOptical=try await A.run(gd,visual:false,checked:{},paint:{src,part,_ in
            if let f=src.faceSource?.fringe,part.id==f.id{return f};return primary
        },patch:{src,part,pass,_ in
            let m=NativeArtMaster.Mark(path:pass == .material ? "M 532 378 L 535 381":"M 530 379 L 534 382",fill:nil,stroke:"#64505A",width:1,opacity:1,gradient:nil,brush:nil,points:nil,pressure:nil,spacing:nil,angle:nil,seed:nil)
            return .init(id:part.id,pass:pass,baseCount:src.master.block(for:part.id)!.marks.count,marks:[m])
        },faceSource:{_,_,_ in stored},preview:{_,_ in},inspect:{_,_ in throw A.Problem("unexpected upload")},checkpoint:{try $0.validateFaceSource()},status:{_ in})
        let again=try JSONDecoder().decode(A.Draft.self,from:JSONEncoder().encode(firstOptical))
        try again.validate(scope:gd.scope,model:gd.model)
        try ok(again.complete && again.headChart?.opticalMask==resolved.opticalMask && again.master==firstOptical.master,"real first pass, local lock and eye material reopen without a model")
        var tune=A.HeadAdjustment(moves:[],observation:"Less pronounced iris transition.")
        tune.optical=[.init(material:"leftEye:iris",gain:81)]
        let tuned=try tune.apply(again,focus:parts[0]),tm=tuned.master.block(for:"head")!
        try A.preserveFaceActing(again,tuned,after:verdict)
        try ok(tm.marks[pr]==primary.marks[pr] && tm.marks[lg+2].gradient?.stops != primary.marks[lg+2].gradient?.stops && zip(tm.marks,primary.marks).allSatisfy{$0.0.path==$0.1.path},"original eye geometry, catch and pupil protected during local chromatic adjustment")
        var rearChart=glossy;rearChart.relief=dark.relief;rearChart.fringe=nil
        var backSheet=lensSheet;backSheet.lock=nil
        let backMask=try backSheet.resolvedGlass(rearChart,plan:actPlan)
        try ok(backMask.opticalMask==0 && !backMask.opticalSlots.keys.contains("leftEye:catch"),"back light produces no fake frontal glint or transparent reserved mark")
        var winkChart=blink;winkChart.eyeStyle=nil;winkChart.unlit="flat";winkChart.optics = .init(left:nil,right:.init(catchlight:false,tear:false),lamp:.init(key:[-42,-20,80],light:1,shade:0),wings:0,lipTone:false)
        var winkSheet=recipe(closed,open);optics = .init(left:nil,right:rs);winkSheet.glass=optics
        let winkResolved=try winkSheet.resolvedGlass(winkChart,plan:litPlan),w=try winkSheet.block(winkChart,plan:litPlan)
        try ok(winkResolved.bands.first{$0.role=="leftEye"}?.range.count==1 && winkResolved.opticalSlots["leftEye:tear"]==nil && w.marks.count==winkResolved.count,"no iris, tears or catch inserted behind a closed lid")
        var nondrawing=c;nondrawing.eyeStyle="asDrawn";bad=false;do{_=try lensSheet.block(nondrawing,plan:plan)}catch{bad=true};try ok(bad,"legacy/as-drawn cannot receive glass extras")
        // A common focus, not two screen percent offsets. A distinct upper lid
        // and an acted cheek cannot move the optical target or the pupil centre.
        let leftFix=A.EyeFixation(resolved,"leftEye"),rightFix=A.EyeFixation(resolved,"rightEye")
        func endpoint(_ f:A.EyeFixation)->Vec2 {
            let k=(f.target.z-f.origin.z)/f.ray.z
            return Vec2(f.origin.x+k*f.ray.x,f.origin.y+k*f.ray.y)
        }
        try ok(endpoint(leftFix).distance(to:endpoint(rightFix))<0.0000001 && abs(leftFix.dx-rightFix.dx)>0.10,"both eye lines actually intersect one finite target")
        var close=resolved;close.gazeDepth=2
        let nearL=A.EyeFixation(close,"leftEye"),nearR=A.EyeFixation(close,"rightEye")
        try ok(nearL.ray.x-nearR.ray.x>leftFix.ray.x-rightFix.ray.x && endpoint(nearL).distance(to:endpoint(nearR))<0.0000001,"near target gives convergence without independent eyeball offsets")
        let nearOrb=try A.OpticalEye(resolved,"leftEye",eye,ls),farOrb=try A.OpticalEye(resolved,"rightEye",eye,rs)
        let farPhysical=farOrb.rx*farOrb.w,nearPhysical=nearOrb.rx*nearOrb.w
        try ok(farPhysical/nearPhysical>farOrb.w/nearOrb.w && farOrb.lid.top != eye.top,"far aperture covers a globe; its iris is not a scale copy of the slit")
        var noBeat=resolved;noBeat.beat=nil
        let unposed=try A.OpticalEye(noBeat,"leftEye",eye,ls)
        try ok(unposed.gx==nearOrb.gx && unposed.gy==nearOrb.gy && unposed.lid.top != nearOrb.lid.top,"lid expression cannot change the target")
        try ok(again.headChart?.gazeRevision==1 && tuned.headChart?.gazeRevision==1,"new optical basis survives first paint, reopen and material repair")
        var dishonest=glossy;dishonest.gazeRevision=1;bad=false
        do{try H.decision(dishonest,nil,actPlan)}catch{bad=true};try ok(bad,"model cannot provide its own native optical revision")
        var tooNear=glossy;tooNear.gazeDepth=1;bad=false;do{try tooNear.check(actPlan)}catch{bad=true};try ok(bad,"unsupported convergence rejected")
        let blended=primary.marks[0]
        try ok(blended.path==face.marks[0].path && blended.gradient?.kind=="radial" && primary.marks[resolved.reliefStart].gradient?.stops.last?.color.hasSuffix("00")==true,"whole soft turn on original skin; local paint falls to transparent")
        var celChart=lit;celChart.relief = .init(finish:.cel,key:lit.relief!.key,light:1,shade:0,strength:57,sites:lit.relief!.sites)
        let cel=try lightSheet.block(celChart,plan:litPlan)
        try ok(cel.marks[0].gradient?.kind=="linear" && cel.marks[celChart.reliefStart].gradient?.stops.last?.color.hasSuffix("73")==true,"original graphic side-lit cel contour and edge survive")
        let turnedSkin=pen([[51,0],[72,0,93,10,96,28],[100,38,98,50,95,58],[95,64,100,66,98,69],[95,75,90,85,80,90],[74,94,67,100,62,99],[53,98,44,95,37,91],[26,85,16,76,13,66],[4,64,0,55,2,48],[4,43,7,42,10,43],[7,27,14,5,38,1],[43,0,49,0,51,0]],"#E2B59B")
        var custom=recipe(open,open);custom.skin=turnedSkin
        var chart=head(31,.open,.open,-3)
        // End of cheek arc must be within the chin station limit.
        let join=try custom.joinedCheek([3,4],in:chart)
        try ok(join.curve.count==turnedSkin.curve.count-1 && join.curve.prefix(3)==turnedSkin.curve.prefix(3) && Array(join.curve.dropFirst(4))==Array(turnedSkin.curve.dropFirst(5)),"only selected outer arc changes")
        custom.cheekJoin=[3,4];let joined=try custom.block(chart,plan:plan);custom.cheekJoin=nil
        let untouched=try custom.block(chart,plan:plan)
        try ok(joined.clip != untouched.clip && joined.marks.dropFirst()==untouched.marks.dropFirst(),"optional join changes skin/mask, not eye, nose ink or mouth")
        chart=head(72,.open,.hidden);bad=false;do{_=try custom.joinedCheek([3,4],in:chart)}catch{bad=true};try ok(bad,"a real profile nose is never smoothed away")
        return count
    }
}
