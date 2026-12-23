import Foundation
extension Suite {
    static func portraitCases()throws->Int {
        var n=0;func yes(_ b:Bool,_ reason:String)throws {guard b else {throw ArtStudio.Problem(reason)};n+=1}
        func rejects(_ body:()throws->Void)throws {do {try body()} catch {n+=1;return};throw ArtStudio.Problem("Expected portrait rejection")}
        let part=ArtStudio.Part(id:"skin",name:"脸部",direction:"Three-quarter turn",x:50,y:35)
        let plan=ArtStudio.Plan(name:"portrait",look:"ink",palette:["#372D3B","#BF9388"],parts:[part])
        var base=try ArtStudio.Draft(kind:.actor,brief:"held expression",plan:plan,scope:UUID(),model:"offline",review:false,staged:true)
        let raw=##"{"id":"skin","name":"脸部","marks":[{"path":"M 350 300 L 900 300 L 900 1000 L 350 1000 Z","fill":"#C59888"},{"path":"M 940 1160 L 976 1160 L 966 1180 Z","fill":"#543219"}]}"##
        try base.accept(NativeArtMaster.decodeBlock(Data(raw.utf8)),part:part,replacing:false);base.refinementCursor=2
        let original=base.master
        let eye=##"{"part":"skin","feature":"eye","face":{"id":"near-eye","kind":"eyePlanes","target":"skin","guide":[[530,550],[548,533],[580,530],[603,548],[577,565],[545,564]],"palette":["#302537","#DAE0D8","#746B7D","#8B7584","#FFE9C8"],"inkWidth":2,"light":[-0.8,-0.6],"iris":[0.57,0.53,0.21,0.36]},"wash":{"path":"M 520 512 L 619 512 L 619 580 L 520 580 Z","opacity":0.4,"gradient":{"kind":"radial","from":[0.52,0.54],"to":[0.52,0.54],"radius":0.56,"stops":[{"at":0,"color":"#BD8D78B0"},{"at":1,"color":"#BD8D7800"}]}},"ink":[{"path":"M 531 530 Q 569 507 598 525","stroke":"#584856","width":4,"pathPressure":[[0.1],[0.62,1,0.12]]}]}"##
        func read(_ s:String)throws->ArtStudio.PortraitFinish {try JSONDecoder().decode(ArtStudio.PortraitFinish.self,from:Data(s.utf8))}
        try yes(ArtStudio.Command.parse("人物精描：skin：50,35：眉眼收锋") == .portraitFinish("skin",50,35,"眉眼收锋"),"route")
        try yes(ArtStudio.Command.parse("人物精描:skin:50，35:上眼睑:光") == .portraitFinish("skin",50,35,"上眼睑:光"),"mixed punctuation")
        try yes(ArtStudio.Command.parse("人物精描：skin：-1,35：越界") == .invalid && ArtStudio.Command.parse("人物精描：skin：眉眼") == .invalid,"no guessed window")
        let ledger=try base.master.portraitLedger(base.master.block(for:"skin")!,window:.init(minX:408,minY:368,maxX:792,maxY:752))
        try yes(ledger.contains("#C59888") && !ledger.contains("#543219"),"source-aware localized underpaint ledger")
        let result=try read(eye).candidate(base,focus:part),p=try result.full.master.project(),s=try result.shell.master.project()
        let a=p.layers.first{$0.tags.contains("art-part:skin")}!,old=(try original.project()).layers.first{$0.tags.contains("art-part:skin")}!
        try yes(base.master==original && a.id==old.id && a.pivot==old.pivot && a.art!.shapes.prefix(2).elementsEqual(old.art!.shapes),"frozen original marks and ID")
        try yes(a.art!.shapes.contains{$0.gradient?.radial==true} && a.art!.shapes.contains{$0.ink != nil},"editable original radial stops + pressure channels")
        try yes(a.art!.shapes.count>s.layers.first{$0.id==a.id}!.art!.shapes.count && result.patch.marks.count<=24,"native inner shape control")
        let reopened=try NativeArtMaster.reopen(result.full.master.archive());try yes(reopened==result.full.master,"editable after reopen")
        try rejects{_=try read(eye.replacingOccurrences(of:"\"target\":\"skin\"",with:"\"target\":\"other\"")).candidate(base,focus:part)}
        try rejects{_=try read(eye.replacingOccurrences(of:"BD8D7800",with:"BD8D7877")).candidate(base,focus:part)}
        try rejects{_=try read(eye.replacingOccurrences(of:"0.62,1,0.12",with:"0.62,1,0.9")).candidate(base,focus:part)}
        try rejects{_=try read(eye.replacingOccurrences(of:"\"feature\":",with:"\"imageURL\":\"x\",\"feature\":"))}
        try rejects{_=try read(eye).candidate(base,focus:.init(id:part.id,name:part.name,direction:part.direction,x:1,y:1))}
        let object=try JSONSerialization.jsonObject(with:Data(eye.utf8)) as! [String:Any]
        func special(_ mode:String,_ items:[String:Any])throws->ArtStudio.PortraitFinish {
            var spec=items;spec["part"]="skin";spec["feature"]=mode
            return try JSONDecoder().decode(ArtStudio.PortraitFinish.self,from:JSONSerialization.data(withJSONObject:spec))
        }
        let gestures=try special("gesture",["ink":object["ink"]!]).candidate(base,focus:part)
        try yes(gestures.patch.marks.count==1 && gestures.shell.master==base.master && gestures.full.master != base.master,"only the new pressure line, no substitute eye")
        let glaze=try special("glaze",["wash":object["wash"]!]).candidate(base,focus:part)
        let flat=glaze.shell.master.block(for:part.id)!.marks.last!
        try yes(glaze.patch.marks.count==1 && glaze.patch.marks[0].gradient != nil && flat.path==glaze.patch.marks[0].path && flat.gradient==nil,"continuous wash and matched flat-field control")
        try rejects{_=try special("gesture",["face":object["face"]!,"ink":object["ink"]!])}
        try rejects{_=try special("glaze",["wash":object["wash"]!,"ink":object["ink"]!]).candidate(base,focus:part)}
        let lip=##"{"part":"skin","feature":"lip","face":{"id":"turned-lip","kind":"lipPlanes","target":"skin","guide":[[530,550],[548,533],[580,530],[603,548],[577,565],[545,564]],"palette":["#56313C","#A65E70","#C98685","#7B5260","#DFAD97"],"inkWidth":1.3,"light":[-0.8,-0.6],"parting":[0.42,0.57,0.15]}}"##
        let mouth=try read(lip).candidate(base,focus:part)
        try yes(mouth.patch.marks.count>=5 && Set(mouth.patch.marks.compactMap(\.fill)).count>=4,"upper/lower planes, parting and directional shine")
        let fiber=##"{"part":"skin","feature":"hair","fiber":{"id":"fringe","kind":"hairLock","guide":[[535,484],[530,507],[547,538],[550,557]],"widths":[3,12,1],"region":[508,462,78,123],"palette":["#292838","#514C68","#9A8794"],"density":5,"seed":22,"lightSide":-1}}"##
        for text in [fiber,fiber.replacingOccurrences(of:"\"hair\"",with:"\"fold\"").replacingOccurrences(of:"hairLock",with:"clothFold")] {
            let out=try read(text).candidate(base,focus:part)
            try yes(out.patch.marks.count>3 && out.patch.marks.allSatisfy{$0.path?.contains("Q")==true && $0.fill != nil},"curved material bands compile to plain editable marks")
        }
        try rejects{_=try read(fiber.replacingOccurrences(of:"\"density\":5",with:"\"density\":16")).candidate(base,focus:part)}
        return n
    }
}

extension Suite {
    @MainActor static func automaticPortraitCases()async throws->Int {
        typealias A=ArtStudio
        var n=0;func check(_ ok:Bool,_ reason:String)throws {guard ok else {throw A.Problem(reason)};n+=1}
        let face=A.Part(id:"face",name:"Face",direction:"native layout",x:50,y:35)
        let guide=A.StudyGuide(track:"face",nodes:[(350,290),(500,320),(650,290)].map{.init(part:"face",ink:"#B48978",x:$0.0,y:$0.1)})
        let plan=A.Plan(name:"Mock portrait",look:"quiet eyes",palette:["#B48978","#593C47"],parts:[face],proof:guide)
        var fresh=try A.Draft(kind:.actor,brief:"thoughtful",plan:plan,scope:UUID(),model:"offline",review:true,staged:true)
        fresh.study = .init(style:"quiet ink")
        fresh.automaticPortrait = .init(aim:.init(lead:"face",protectX:90,protectY:90,keep:"Keep the sleeve silhouette."))
        let safe=A.FocalTarget(part:"face",feature:"gesture",x:50,y:35,observed:"The brow tail loses its direction.",intent:"Taper only the end.")
        let shield=A.FocalTarget(part:"face",feature:"glaze",x:85,y:85,observed:"Quiet sleeve.",intent:"Add a sheen.")
        let choice=A.FocalChoice(options:[shield,safe])
        var basePaint=0,patches=0,views=0,receipts=[A.Draft]()
        let hooks=A.StudyHooks(observe:{_,_ in},review:{_,lead,_ in
            try check(lead.id==face.id,"original plan gave review its lead")
            views+=1;return (.init(verdict:.init(approved:true),priorFixed:nil,focus:choice),[])
        },protect:{_,_,_ in})
        func block(_ path:String,_ color:String)throws->NativeArtMaster.Block {
            let data=try JSONSerialization.data(withJSONObject:["id":"face","name":"Face","marks":[["path":path,"fill":color]]])
            return try NativeArtMaster.decodeBlock(data)
        }
        let selected=try await A.run(fresh,visual:true,studyHooks:hooks,checked:{},paint:{_,_,_ in
            basePaint+=1;return try block("M 280 280 L 920 280 L 920 1040 L 280 1040 Z","#B48978")
        },patch:{d,p,pass,_ in
            patches+=1;let x=290+20*patches
            let mark=try block("M \(x) 700 L \(x+10) 704 L \(x+4) 712 Z","#593C47").marks[0]
            return .init(id:p.id,pass:pass,baseCount:d.master.block(for:p.id)!.marks.count,marks:[mark])
        },preview:{_,_ in},inspect:{_,_ in throw A.Problem("unexpected ordinary review")},checkpoint:{receipts.append($0)},status:{_ in})
        try check(basePaint==1 && patches==2 && views==1 && selected.automaticPortrait?.phase == .selected,"empty to three passes and selected sound baseline")
        let gesture=try JSONDecoder().decode(A.PortraitFinish.self,from:Data(##"{"part":"face","feature":"gesture","ink":[{"path":"M 525 555 Q 551 533 585 546","stroke":"#593C47","width":5,"pathPressure":[[0.1],[0.7,1,0.1]]}]}"##.utf8))
        var designs=0,boards=0,approve=true,mismatch=false
        func perform(_ d:A.Draft,_ grant:Bool=true)async throws->A.Draft {
            try await A.autoFinish(d,authorized:grant,checked:{},checkpoint:{receipts.append($0)},visible:{_,qs in qs.map{_ in true}},design:{_,q,_ in
                try check(receipts.last?.automaticPortrait?.phase == .reserved,"charge checkpoint before contact")
                try check(q==safe,"skip quiet region; use second actionable ranked choice")
                designs+=1;return gesture
            },compare:{_,_,_ in
                boards+=1;if mismatch {throw A.Problem("real structure regressed")}
                return .init(choice:approve ? "revision":"base",improved:approve,identityKept:true,styleKept:true,reason:"The brow reads against the cheek.")
            })
        }
        let chosen=try await perform(selected),record=chosen.automaticPortrait!
        try check(designs==1 && boards==1 && record.phase == .applied && chosen.study?.fixes==1 && chosen.study?.reviews==2,"one focus and shared review charge")
        let restored=try chosen.master.restoringPortrait(record.original!)
        try check(restored==selected.master && chosen.master != restored,"exact original source and UUIDs recoverable")
        let reopened=try JSONDecoder().decode(A.Draft.self,from:JSONEncoder().encode(chosen))
        try reopened.validate(scope:chosen.scope,model:chosen.model)
        _=try await perform(reopened);try check(designs==1 && boards==1,"complete receipt no replay")
        let charged=receipts.first{$0.automaticPortrait?.phase == .reserved}!
        let interrupted=try await perform(try JSONDecoder().decode(A.Draft.self,from:JSONEncoder().encode(charged)))
        try check(interrupted.master==restored && interrupted.automaticPortrait?.phase == .kept && designs==1 && boards==1,"reserved interrupt falls back; no re-upload")
        var denied=false;do {_=try await perform(selected,false)}catch{denied=true}
        try check(denied && designs==1,"old consent never authorises boards")
        approve=false;let no=try await perform(selected);try check(no.master==restored && no.automaticPortrait?.phase == .kept,"art director chose original")
        mismatch=true;let fail=try await perform(selected);try check(fail.master==restored,"failed evidence keeps sound original")
        var spent=selected;spent.study!.reviews=3
        let pre=designs,exhausted=try await perform(spent);try check(exhausted.master==restored && designs==pre,"no new quota on structural exhaustion")
        var done=selected;done.automaticPortrait!.choice = .init(options:[])
        let untouched=try await perform(done);try check(untouched.master==restored && designs==pre,"deliberate empty choice")
        return n
    }
}
