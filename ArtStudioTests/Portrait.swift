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
