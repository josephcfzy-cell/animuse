import Foundation

// Mock model responses; the real policy, native art compiler, and checkpoint state machine are exercised.
@main struct Suite {
    @MainActor static func main() async throws {
        if Array(CommandLine.arguments.dropFirst())==["--face"] {
            print("Face construction, acting and optics: \(try await headCases()) checks passed")
            return
        }
        var checks=0
        func check(_ value:Bool,_ reason:String) throws { if !value { throw ArtStudio.Problem("FAIL: "+reason) };checks+=1 }
        enum Stop:Error { case dropped }
        func rejects(_ job:() async throws -> Void) async throws {
            do { try await job() } catch { checks+=1; return }
            throw ArtStudio.Problem("unexpected success")
        }
        checks += try portraitCases()
        checks += try await automaticPortraitCases()
        checks += try await ensemblePortraitCases()
        checks += try await fullFigureCases()
        checks += try await headCases()
        let scope=UUID()
        let parts=["back","face","hair"].enumerated().map{ ArtStudio.Part(id:$1,name:$1,direction:"Maintain landmarks at specified canvas coordinates",x:20+$0*25,y:50) }
        let plan=ArtStudio.Plan(name:"actor test",look:"lateral warm light",palette:["#080808","#EFEFEF"],parts:parts)
        func block(_ id:String,retake:Bool=false) throws -> NativeArtMaster.Block {
            try NativeArtMaster.decodeBlock(Data("{\"id\":\"\(id)\",\"name\":\"\(id)\",\"marks\":[{\"path\":\"M 240 120 L 900 120 L 900 800 L 240 800 Z\",\"fill\":\"\(retake ? "#802020" : "#256B40")\"}]}".utf8))
        }
        func start(_ kind:ArtStudio.Kind,_ visual:Bool=false) throws -> ArtStudio.Draft {
            try .init(kind:kind,brief:"Original test brief",plan:plan,scope:scope,model:"mock",review:visual)
        }
        try check(ArtStudio.Command.parse("人物原画：分层日漫人物")==(.start(.actor,"分层日漫人物")),"character route")
        try check(ArtStudio.Command.parse("环境原画:低机位街景")==(.start(.environment,"低机位街景")),"environment route")
        try check(ArtStudio.Command.parse("原画返修：face：重绘鼻梁")==(.repair("face","重绘鼻梁")),"manual repair route")
        try check(ArtStudio.Command.parse("故事里有：人物原画：一段话")==nil && ArtStudio.Command.parse("原画返修：../x：yes") == .invalid,"no implied/invalid route")
        var stages=[String](),previews=[String](),snapshots=[Data](),inspections=0
        func paint(_ d:ArtStudio.Draft,_ p:ArtStudio.Part,_ edit:String?) async throws -> NativeArtMaster.Block {
            stages.append(p.id)
            let prompt=try d.drawingInput(p,revision:edit)
            try check(prompt.contains("Original test brief") && prompt.contains("Art direction and layout:") && (edit==nil || prompt.contains("Current generated block:")),"generation context")
            if !d.master.partIDs.isEmpty { try check(prompt.contains("back bounds=[") && prompt.contains("#256B40"),"measured accepted-component registration") }
            return try block(p.id,retake:edit != nil)
        }
        func preview(_ d:ArtStudio.Draft,_ p:ArtStudio.Part) async throws { let project=try d.master.project();try check(!project.layers.isEmpty,"real editable layers");previews.append(p.id) }
        func save(_ d:ArtStudio.Draft) throws { snapshots.append(try JSONEncoder().encode(d)) }
        func neverReview(_ d:ArtStudio.Draft,_ p:[ArtStudio.Part]) async throws -> ArtStudio.Verdict { inspections+=1;throw Stop.dropped }
        let raw=try start(.actor)
        try await rejects { try ArtStudio.Verdict(approved:false,target:"face",issue:.line).check(raw) }
        // Interrupted third block: only confirmed native parts survive; no canvas document is published.
        try await rejects {
            _=try await ArtStudio.run(raw,visual:false,checked:{},paint:{ d,p,edit in
                if p.id=="hair" { throw Stop.dropped };return try await paint(d,p,edit)
            },preview:preview,inspect:neverReview,checkpoint:save,status:{_ in})
        }
        let recovered=try JSONDecoder().decode(ArtStudio.Draft.self,from:snapshots.last!)
        try recovered.validate(scope:scope,model:"mock")
        try check(recovered.master.partIDs==["back","face"],"checkpoint exact prefix")
        try await rejects { try recovered.validate(scope:UUID(),model:"mock") }
        stages=[]
        let plain=try await ArtStudio.run(recovered,visual:false,checked:{},paint:paint,preview:preview,inspect:neverReview,checkpoint:save,status:{_ in})
        try check(plain.complete && stages==["hair"] && inspections==0,"text-only resume no images")
        let firstProject=try plain.master.project(),original=plain.master
        var reviews=0,crops=[[String]]()
        let revised=try await ArtStudio.run(plain,manual:("face","sharpen nose"),visual:true,checked:{},paint:paint,preview:preview,inspect:{ d,targets in
            crops.append(targets.map(\.id));reviews+=1; if reviews==2 {try check(targets.first?.x==41 && targets.first?.y==33,"review crop targets measured defect")}
            return reviews==1 ? .init(approved:false,target:"face",issue:.line,x:41,y:33,observation:"Upper lid detaches at outer corner") : .init(approved:true)
        },checkpoint:{_ in throw Stop.dropped},status:{_ in})
        let newProject=try revised.master.project()
        try check(crops==[["face","hair"],["face"]] && reviews==2,"bounded recheck with target crop")
        try check(firstProject.layers.map(\.id)==newProject.layers.map(\.id) && newProject.layers[0]==firstProject.layers[0] && newProject.layers[2]==firstProject.layers[2] && newProject.layers[1] != firstProject.layers[1],"only named part changed, stable layer IDs")
        try check(plain.master==original && !revised.needsVisualPass,"previous artwork preserved")
        try await rejects {
            _=try await ArtStudio.run(plain,manual:("face","nose"),visual:true,checked:{},paint:paint,preview:preview,inspect:{_,_ in .init(approved:false,target:"back",issue:.material,x:10,y:20,observation:"Flat tone")},checkpoint:{_ in throw Stop.dropped},status:{_ in})
        }
        try await rejects {
            _=try await ArtStudio.run(plain,manual:("face","nose"),visual:false,checked:{},paint:{_,_,_ in try block("hair")},preview:preview,inspect:neverReview,checkpoint:{_ in},status:{_ in})
        }
        var count=0
        try await rejects {
            _=try await ArtStudio.run(plain,manual:("face","nose"),visual:true,checked:{},paint:paint,preview:preview,inspect:{_,_ in count+=1;return .init(approved:false,target:"face",issue:.line,x:41,y:33,observation:"Upper lid detaches at outer corner")},checkpoint:{_ in throw Stop.dropped},status:{_ in})
        }
        try check(count==2 && plain.master==original,"unresolved rejection not published")
        let pending=try start(.environment,true)
        try await rejects { _=try await ArtStudio.run(pending,visual:false,checked:{},paint:paint,preview:preview,inspect:neverReview,checkpoint:save,status:{_ in}) }
        var gatePasses=0
        snapshots=[]
        try await rejects { _=try await ArtStudio.run(pending,visual:true,checked:{gatePasses+=1;if gatePasses>2 {throw CancellationError()}},paint:paint,preview:preview,inspect:neverReview,checkpoint:save,status:{_ in}) }
        try check(snapshots.isEmpty,"cancel/stale guard after transport, before preview or publication")
        try await rejects { _=try await ArtStudio.run(pending,visual:true,checked:{},paint:paint,preview:preview,inspect:{_,_ in throw Stop.dropped},checkpoint:save,status:{_ in}) }
        let awaiting=try JSONDecoder().decode(ArtStudio.Draft.self,from:snapshots.last!)
        try check(awaiting.complete && awaiting.needsVisualPass && awaiting.master.width==1600 && awaiting.master.height==900,"landscape review checkpoint")
        try await rejects { _=try await ArtStudio.run(awaiting,visual:false,checked:{},paint:paint,preview:preview,inspect:neverReview,checkpoint:save,status:{_ in}) }
        let finished=try await ArtStudio.run(awaiting,visual:true,checked:{},paint:paint,preview:preview,inspect:{_,_ in .init(approved:true)},checkpoint:save,status:{_ in})
        try check(finished.complete && !finished.needsVisualPass,"reauthorization completes without repaint")
        var receipt=finished;receipt.publishedDocument="fixture-1234ABCD"
        let archived=try JSONDecoder().decode(ArtStudio.Draft.self,from:JSONEncoder().encode(receipt))
        try check(archived.publishedHandle=="fixture-1234ABCD" && raw.publishedHandle==nil,"idempotent source task publication receipt")
        try check(ArtStudio.Command.parse("精制环境原画：霓虹") == .staged(.environment,"霓虹") &&
                  ArtStudio.Command.parse("原画补笔：face：细线") == .append("face","细线"),"explicit opt-in commercial routes")
        let multi=try ArtStudio.Draft(kind:.actor,brief:"Original test brief",plan:plan,scope:scope,model:"mock",review:false,staged:true)
        var events=[String](),saved=[ArtStudio.Draft]()
        func delta(_ d:ArtStudio.Draft,_ p:ArtStudio.Part,_ pass:NativeArtMaster.Pass,_ intent:String?) throws -> NativeArtMaster.MarkPatch {
            let current=try XCT(d.master.block(for:p.id));let n=current.marks.count
            let text=try ArtStudio.patchInput(d,p,pass:pass,intent:intent)
            try check(text.contains("baseCount=\(n)") && text.contains("All accepted native marks") && text.contains("#256B40"),"patch reads actual immutable native geometry")
            let x=300+n*10
            let path="M \(x) 300 Q \(x+20) 307 \(x+50) 300"
            let payload:[String:Any]=["id":p.id,"pass":pass.rawValue,"baseCount":n,"marks":[["path":path,"stroke":"#242A38","width":2]]]
            return try JSONDecoder().decode(NativeArtMaster.MarkPatch.self,from:JSONSerialization.data(withJSONObject:payload))
        }
        func XCT<T>(_ v:T?)throws->T {guard let v else {throw Stop.dropped};return v}
        // The interrupted second pass saves only after native preview of each valid patch.
        try await rejects {
            _=try await ArtStudio.run(multi,visual:false,checked:{},paint:paint,patch:{ d,p,pass,intent in
                if pass == .lineColor && p.id=="face" {throw Stop.dropped}
                return try delta(d,p,pass,intent)
            },preview:preview,inspect:neverReview,checkpoint:{saved.append($0)},status:{events.append($0)})
        }
        let initialPass=try XCT(saved.first(where:{$0.baseComplete && $0.refinementCursor==0}))
        let checkpoint=try XCT(saved.last)
        try check(checkpoint.refinementCursor==1 && !checkpoint.complete,"only accepted stage saved")
        let state=try JSONDecoder().decode(ArtStudio.Draft.self,from:JSONEncoder().encode(checkpoint))
        try state.validate(scope:scope,model:"mock")
        var calls=[String]()
        let three=try await ArtStudio.run(state,visual:false,checked:{},paint:{_,_,_ in throw Stop.dropped},patch:{ d,p,pass,intent in
            calls.append(pass.rawValue+":"+p.id);return try delta(d,p,pass,intent)
        },preview:preview,inspect:neverReview,checkpoint:{saved.append($0)},status:{events.append($0)})
        try check(three.complete && three.refinementCursor==6 && calls==["lineColor:face","lineColor:hair","material:back","material:face","material:hair"],"resume never replays base or accepted delta")
        let low=try initialPass.master.project(),high=try three.master.project()
        try check(low.layers.map(\.id)==high.layers.map(\.id) && low.layers.map(\.pivot)==high.layers.map(\.pivot),"stable pivots and IDs")
        for i in 0..<3 {
            let before=try XCT(low.layers[i].art),after=try XCT(high.layers[i].art)
            try check(after.shapes.count==before.shapes.count+2 && Array(after.shapes.prefix(before.shapes.count))==before.shapes,"original native path untouched")
        }
        var changed=three.master
        let old=try XCT(changed.block(for:"face")),p=parts[1]
        let patch=try delta(three,p,.touchUp,"improve edge")
        try changed.append(patch,to:old,pass:.touchUp)
        let patched=changed
        try await rejects {try changed.append(patch,to:old,pass:.touchUp)}
        try check(changed==patched,"stale patch cannot reapply")
        func malformed(_ raw:[String:Any])throws -> NativeArtMaster.MarkPatch {
            try JSONDecoder().decode(NativeArtMaster.MarkPatch.self,from:JSONSerialization.data(withJSONObject:raw))
        }
        let shape:[String:Any]=["path":"M 270 170 L 300 190","stroke":"#223344","width":1]
        let good:[String:Any]=["id":"face","pass":"touchUp","baseCount":3,"marks":[shape]]
        for altered in [["clip":"M 0 0"] as [String:Any],["pivot":[0,0]],["name":"new name"],["remove":[0]]] {
            try await rejects {_=try malformed(good.merging(altered){_,b in b})}
        }
        for replacement in [["id":"back"] as [String:Any],["baseCount":1],["pass":"material"],["marks":[shape,shape]],["marks":[["path":"M 0 0 L 10 1","stroke":"#663322","width":2]]],
                            ["marks":[["path":"M 240 120 L 900 120 L 900 800 L 240 800 Z","fill":"#FFFFFF"]]]] {
            var safe=three.master
            try await rejects {try safe.append(malformed(good.merging(replacement){_,b in b}),to:old,pass:.touchUp)}
            try check(safe==three.master,"invalid delta is transactional")
        }
        let manualInk=try await ArtStudio.run(three,manual:("face","under-eye"),visual:false,checked:{},paint:{_,_,_ in throw Stop.dropped},
            additive:true,patch:{d,p,pass,intent in try delta(d,p,pass,intent)},preview:preview,inspect:neverReview,checkpoint:{_ in throw Stop.dropped},status:{_ in})
        try check(manualInk.master.block(for:"face")?.marks.count==4 && three.master==saved.last?.master && manualInk.master.block(for:"back")==three.master.block(for:"back"),"manual append leaves old draft plus every other part untouched")
        let one=ArtStudio.Plan(name:"Single detail",look:"ink",palette:["#000000","#FFFFFF"],parts:[p])
        try await rejects {try one.validate()};try one.validate(staged:true)
        let brown=##"{"id":"face","name":"Eye","clip":"M 230 120 L 920 120 L 920 820 L 230 820 Z","marks":[{"path":"M 240 120 L 900 120 L 900 800 L 240 800 Z","fill":"#256B40"}]}"##
        var masked=try NativeArtMaster(name:"Mask",width:1200,height:1600)
        let base=try NativeArtMaster.decodeBlock(Data(brown.utf8))
        try masked.apply(base,expectedID:"face",replacing:false)
        let origLayers=try masked.project().layers,deltaMask=try malformed(good.merging(["baseCount":1]){_,b in b})
        try masked.append(deltaMask,to:base,pass:.touchUp)
        let newLayers=try masked.project().layers
        try check(origLayers[0]==newLayers[0] && origLayers[1].maskLayerID==newLayers[1].maskLayerID && origLayers[1].pivot==newLayers[1].pivot,"editable mask and implicit pivot stay fixed")
        let fog=##"{"id":"mist","name":"雾","marks":[{"path":"M 0 0 L 256 0 L 256 256 L 0 256 Z","opacity":0.5,"gradient":{"kind":"linear","from":[0,0],"to":[1,0],"stops":[{"at":0,"color":"#AABBCC00"},{"at":0.5,"color":"#AABBCC80"},{"at":1,"color":"#AABBCCFF"}]}}]}"##
        var mist=try NativeArtMaster(name:"fog",width:256,height:256)
        try mist.apply(NativeArtMaster.decodeBlock(Data(fog.utf8)),expectedID:"mist",replacing:false)
        let art=try XCT(try NativeArtMaster.reopen(mist.archive()).project().layers[0].art)
        try check(art.shapes[0].gradient?.stops?.map(\.hex)==["#AABBCC00","#AABBCC80","#AABBCCFF"] && art.shapes[0].opacity==0.5 && HexColor.parse(art.shapes[0].fillHex).a==0,"transparent-leading stop, alpha ramp and mark opacity persist")
        var defs=[String](),n=0
        let svg=HTMExport.staticArt(art,fill:nil,defs:&defs,counter:&n)
        try check(defs.joined().contains("stop-opacity=\"0\"") && svg.contains("url(#") && svg.contains("opacity=\"0.5\""),"SVG contains visible ramp even with transparent leading fallback")
        if let path=ProcessInfo.processInfo.environment["ANIMUSE_ALPHA_TEST_SVG"] {
            try ("<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"256\" height=\"256\"><defs>"+defs.joined()+"</defs>"+svg+"</svg>").write(toFile:path,atomically:true,encoding:.utf8)
        }
        for hex in ["#AACCEE0Z","#ABCDEFFF00","#ACD","#1122334"] {
            try await rejects {try mist.apply(NativeArtMaster.decodeBlock(Data(fog.replacingOccurrences(of:"#AABBCC00",with:hex).utf8)),expectedID:"mist",replacing:true)}
        }
        try await rejects {try masked.apply(NativeArtMaster.decodeBlock(Data(brown.replacingOccurrences(of:"#256B40",with:"#256B4080").utf8)),expectedID:"face",replacing:true)}
        try check(inspections==0,"text-only workflows never request rendered frames")
        // New native study must use the actual three-pass state machine, not the ordinary final-review route.
        var guidedPlan=plan
        let chain=ArtStudio.StudyGuide(track:"reach",nodes:[
            .init(part:"back",ink:"#256B40",x:200,y:300),.init(part:"face",ink:"#256B40",x:440,y:550),.init(part:"hair",ink:"#256B40",x:700,y:300)])
        guidedPlan.proof=chain
        try chain.validate(.actor,parts)
        try await rejects {try chain.validate(.environment,parts)}
        let exact:[Vec2?]=[Vec2(120,240),Vec2(264,440),Vec2(420,240)]
        try check(chain.failures(exact,w:600,h:800).isEmpty && chain.failures([exact[0],nil,exact[2]],w:600,h:800)==[1],"visible or missing projected landmark")
        try check(chain.failures([exact[0],Vec2(264,180),exact[2]],w:600,h:800).contains(1),"bent elbow mirrored across baseline")
        var native=try ArtStudio.Draft(kind:.actor,brief:"Original test brief",plan:guidedPlan,scope:scope,model:"mock",review:true,staged:true)
        native.study = .init(style:"ink")
        var bits=[Int](),studySaves=[ArtStudio.Draft](),studyReviews=0,protected=0
        let hooks=ArtStudio.StudyHooks(observe:{d,_ in bits.append(d.study!.observed)},review:{_,_,prior in
            studyReviews+=1
            // First model verdict approves incorrectly. Real local failure takes precedence.
            return (.init(verdict:.init(approved:true),priorFixed:prior==nil ? nil:true),prior==nil ? [1]:[])
        },protect:{_,_,_ in protected+=1})
        try await rejects {_=try await ArtStudio.run(native,visual:true,checked:{},paint:paint,preview:preview,inspect:neverReview,checkpoint:save,status:{_ in})}
        let studied=try await ArtStudio.run(native,visual:true,studyHooks:hooks,checked:{},paint:paint,sculptor:{d,part,note in
            try check(part.id=="face" && note.contains("native rect"),"host selects only local defect and original window")
            var candidate=d;try candidate.accept(block(part.id,retake:true),part:part,replacing:true);return candidate
        },patch:{d,p,pass,intent in try delta(d,p,pass,intent)},preview:preview,inspect:neverReview,checkpoint:{studySaves.append($0)},status:{_ in})
        let originalStudy=try XCT(studySaves.first(where:{$0.complete}))
        try check(bits==[1,3,7] && studyReviews==2 && protected==1 && !studied.needsVisualPass && studied.study?.fixes==1,"three persisted observation stages, local veto then full recheck")
        try check(studySaves.filter{$0.complete}.allSatisfy{$0.master==originalStudy.master} && studied.master != originalStudy.master,"speculative candidate never checkpointed")
        let denied=ArtStudio.StudyHooks(observe:{_,_ in throw Stop.dropped},review:{_,_,_ in (.init(verdict:.init(approved:true),priorFixed:nil),[1])},protect:{_,_,_ in throw ArtStudio.Problem("pixel spill")})
        var stopped:ArtStudio.Draft?
        try await rejects {_=try await ArtStudio.run(originalStudy,visual:true,studyHooks:denied,checked:{},paint:paint,sculptor:{d,_,_ in d},preview:preview,inspect:neverReview,checkpoint:{stopped=$0},status:{_ in})}
        try check(stopped?.study?.blocked==true && stopped?.master==originalStudy.master,"spill blocks publication and retains the original")
        let at=try XCT(studySaves.first(where:{!$0.baseComplete && $0.study?.observed==1}))
        let disk=try JSONDecoder().decode(ArtStudio.Draft.self,from:JSONEncoder().encode(at))
        try disk.validate(scope:scope,model:"mock")
        let again=ArtStudio.StudyHooks(observe:{d,_ in bits.append(d.study!.observed)},review:{_,_,_ in (.init(verdict:.init(approved:true),priorFixed:nil),[])},protect:{_,_,_ in throw Stop.dropped})
        bits=[]
        _=try await ArtStudio.run(disk,visual:true,studyHooks:again,checked:{},paint:paint,patch:{d,p,pass,intent in try delta(d,p,pass,intent)},preview:preview,inspect:neverReview,checkpoint:{_ in},status:{_ in})
        try check(bits==[3,7],"disk resume never replays the charged drawing observation")
        let spot=ArtStudio.StudyWindow(focus:parts[1],width:400,height:400)
        let empty=[UInt8](repeating:0,count:400*400*4)
        var center=empty;center[((spot.y+1)*400+spot.x+1)*4]=8
        try spot.verify(empty,center,width:400,height:400)
        try await rejects {try spot.verify(empty,empty,width:400,height:400)}
        center[((spot.y+spot.h)*400+spot.x+1)*4]=8
        try await rejects {try spot.verify(empty,center,width:400,height:400)}
        checks += try streetCases()
        checks += try lakeCases()
        checks += try windCases()
        checks += try await lakeRepair()
        checks += try await lakeRepair(windy:true)
        checks += try TurnSuite.run()
        checks += try await RevisionSuite.run()
        checks += try await RevisionSuite.designs()
        print("Art Studio: \(checks) assertions passed (scripted model, real native project and pipeline; no network/Metal).")
    }
}

extension Suite {
    static func streetCases()throws->Int {
        typealias Art=ArtStudio;typealias SetPlan=Art.Street
        let street=try JSONDecoder().decode(SetPlan.self,from:Data(contentsOf:URL(fileURLWithPath:"ArtStudioTests/street-fixture.json")))
        let parts=["far","middle","near"].map{Art.Part(id:$0,name:$0,direction:"original material",x:50,y:50)}
        var plan=Art.Plan(name:"Market lane",look:"warm afternoon",palette:["#303030","#CACACA"],parts:parts)
        plan.street=street;plan.proof=street.route
        var n=0;func ok(_ v:Bool,_ message:String)throws {guard v else {throw Art.Problem("space: "+message)};n+=1}
        try street.validate(plan)
        try ok(Art.Command.parse("建筑空间原画：街") == .street("街") && Art.Command.parse("环境换机位：右移") == .shift(true),"explicit commands")
        let turn=try street.cameraPlan(from:plan,right:true),other=turn.street!
        try ok(other.near==street.near && other.middle==street.middle && other.camera.x==street.camera.x+8 && street.camera.x==0,"world immutable when camera moves")
        let dn=other.corners(other.near)[0]-street.corners(street.near)[0],dm=other.corners(other.middle)[0]-street.corners(street.middle)[0]
        try ok(dn.x<dm.x && dm.x<0 && abs(dn.y)+abs(dm.y)<0.001,"parallax is depth dependent and horizon stationary")
        let v=street.corners(street.near),a=v[2],b=v[4],vp=Vec2(Double(street.camera.vp),Double(street.camera.horizon))
        try ok(abs((b.x-a.x)*(vp.y-a.y)-(b.y-a.y)*(vp.x-a.x))<0.001,"receding eave passes through measured VP")
        try ok(street.probes.count==52 && street.finding(3)?.issue == .perspective && street.finding(23)?.issue == .material && street.finding(55)==nil,"diagnostics address actual part and window")
        let w=800,h=450,blank=[UInt8](repeating:0,count:w*h*4)
        func rgb(_ a:[Int],x:Int,y:Int,canvas:inout [UInt8]) {let i=(y*w+x)*4;for k in 0..<4 {canvas[i+k]=UInt8(a[k])}}
        let edge=SetPlan.Probe(part:"near",ink:"#E04020",label:"cornice",p:Vec2(400,300),normal:Vec2(0,1))
        var px=blank
        for x in 180...220 {rgb([32,64,224,255],x:x,y:150,canvas:&px)}
        try ok(SetPlan.evidence(edge,full:px,without:blank,w:w,h:h) != nil && SetPlan.evidence(edge,full:px,without:px,w:w,h:h)==nil,"real edge vs identical pigment in wrong owner")
        var dot=blank;rgb([32,64,224,255],x:200,y:150,canvas:&dot)
        try ok(SetPlan.evidence(edge,full:dot,without:blank,w:w,h:h)==nil,"isolated locator cannot pass")
        let panel=SetPlan.Probe(part:"near",ink:"#E04020",label:"wall",p:Vec2(400,300),normal:nil)
        for y in 148...152 {for x in 198...202 {rgb([32,64,224,255],x:x,y:y,canvas:&px)}}
        try ok(SetPlan.evidence(panel,full:px,without:blank,w:w,h:h)==SetPlan.RGB(r:224,g:64,b:32) && SetPlan.evidence(panel,full:dot,without:blank,w:w,h:h)==nil,"material requires an actual patch")
        var colors=[Int:SetPlan.RGB]()
        for base in [0,26] {for k in 0..<3 {colors[base+20+2*k] = .init(r:150,g:150,b:150);colors[base+21+2*k] = .init(r:76,g:76,b:76)}}
        try ok(street.materialFaults(colors,reference:colors).isEmpty,"same material and key light")
        var reversed=colors;reversed[21] = .init(r:175,g:175,b:175)
        try ok(street.materialFaults(reversed,reference:colors).contains(24),"reversed side light is rejected")
        var tinted=colors;tinted[20] = .init(r:190,g:150,b:150)
        try ok(street.materialFaults(tinted,reference:colors).contains(23),"source swatch drift even with same light direction")
        let lit=try JSONDecoder().decode(SetPlan.self,from:Data(contentsOf:URL(fileURLWithPath:"ArtStudioTests/lit-street-fixture.json")))
        var source=plan;source.street=lit;source.proof=lit.route;try lit.validate(source)
        func mustRefuse(_ work:()throws->Void)throws {
            do {try work()} catch {n+=1;return};throw Art.Problem("space: unsupported view or light accepted")
        }
        try mustRefuse {_=try lit.moved(right:false,angle:.high,plan:source)}
        var invalid=lit
        if let sun=lit.sun {invalid.sun = .init(drift:120,drop:sun.drop,near:sun.near,middle:sun.middle)}
        try mustRefuse {try invalid.validate(source)}
        var tooHigh=lit;tooHigh.camera.eye=35
        try mustRefuse {_=try tooHigh.moved(right:true,angle:.high,plan:source)}
        try ok(lit.referenceCount==24 && lit.lightProbes.count==18 && street.referenceCount==12 && street.lightProbes.isEmpty,"old mode does not claim shadow evidence")
        for a in [Art.StreetAngle.high,.low] {
            let moved=try lit.moved(right:a == .high,angle:a,plan:source)
            let world=moved.corners(moved.near)
            func aligned(_ a:Vec2,_ b:Vec2,_ q:Vec2?) -> Bool {guard let q else{return false};let p=a-q,r=b-q;return abs(p.x*r.y-p.y*r.x)<0.00001}
            try ok(aligned(world[0],world[1],moved.vanishing(1,0,0)) && aligned(world[2],world[3],moved.vanishing(0,1,0)) && aligned(world[2],world[4],moved.vanishing(0,0,1)),"three observed axes meet their respective finite vanishing points")
            try ok(moved.sun==lit.sun && moved.lightProbes[1].p != lit.lightProbes[1].p && moved.finding(56)?.issue == .light,"same sun, reprojected shade and targeted repair")
        }
        try ok(Art.Command.parse("光影建筑原画：有雨篷") == .litStreet("有雨篷") && Art.Command.parse("环境换机位：斜仰") == .oblique(.low),"explicit lit and angled commands")
        var sunlight=colors
        for k in 0..<6 {sunlight[53+k*3] = .init(r:70,g:70,b:70);sunlight[54+k*3] = .init(r:150,g:150,b:150)}
        try ok(lit.materialFaults(sunlight,reference:sunlight).isEmpty,"all paired cast shadows and materials agree")
        var inverted=sunlight;inverted[53]=sunlight[54]
        try ok(lit.materialFaults(inverted,reference:sunlight).contains(56),"flat or inverted measured first shadow rejected")
        return n
    }
}

extension Suite {
    static func lakeCases()throws->Int {
        typealias Study=ArtStudio;typealias Basin=Study.Lake
        let lake=try JSONDecoder().decode(Basin.self,from:Data(contentsOf:URL(fileURLWithPath:"ArtStudioTests/lake-fixture.json")))
        let parts=lake.sets.map{Study.Part(id:$0.part,name:$0.part,direction:"model-authored terrain",x:40,y:40)}
        var plan=Study.Plan(name:"Lake",look:"haze and rock planes",palette:[lake.haze,lake.water.color],parts:parts)
        plan.lake=lake;plan.proof=lake.route;try lake.validate(plan)
        var n=0;func ok(_ v:Bool,_ m:String)throws {guard v else {throw Study.Problem("lake: "+m)};n+=1}
        try ok(Study.Command.parse("湖山原画：山谷") == .lake("山谷") && Study.canStudy(.lake("山谷")),"real user command and separate study route")
        let ps=lake.probes
        try ok(ps.count==64 && Set(ps.map(\.key)).count==ps.count && Set(ps.map(\.part))==Set(parts.map(\.id)),"no extra owners or controls for lake")
        for a in [lake.far,lake.middle] {
            let s=lake.line(a),r=lake.line(a,true),shore=lake.project(0,0,a.z).y
            try ok(zip(s,r).allSatisfy{pair in abs(pair.0.x-pair.1.x)<0.00001 && abs(pair.0.y+pair.1.y-2*shore)<0.00001},"world height reflection, not flip about optical horizon")
        }
        var colors=[Int:Basin.RGB]()
        for (i,q) in ps.enumerated() where q.normal==nil {colors[i]=Basin.RGB.parse(q.ink)}
        try ok(lake.relations(colors,probes:ps).isEmpty,"original and water pigments agree with measured depth progression")
        let source=ps.firstIndex{$0.key=="1sp1"}!,target=ps.firstIndex{$0.key=="1mp1"}!
        var raw=colors;raw[target]=colors[source]
        try ok(lake.relations(raw,probes:ps).contains(target+3) && lake.finding(target+3)?.target==lake.bank.part,"wrong mirror colour targets water not original hill")
        let flatA=ps.firstIndex{$0.key=="2sp2"}!,flatB=ps.firstIndex{$0.key=="2sp3"}!
        raw=colors;raw[flatA]=colors[ps.firstIndex{$0.key=="2sp0"}!];raw[flatB]=raw[flatA]
        try ok(lake.relations(raw,probes:ps).contains(flatA+3),"flat bank cannot pass on pigment declarations")
        let data=try JSONEncoder().encode(lake)
        var json=try JSONSerialization.jsonObject(with:data) as! [String:Any],water=json["water"] as! [String:Any]
        water["near"]=145;json["water"]=water
        let shallow=try JSONDecoder().decode(Basin.self,from:JSONSerialization.data(withJSONObject:json))
        do {try shallow.validate(plan);throw NSError(domain:"bad fixture accepted",code:1)} catch is Study.Problem {n+=1}
        return n
    }
}

extension Suite {
    // Exercise the exact native study transaction with a local reflection fault and a falsely
    // approving scripted reviewer. Native rendered evidence is independently covered in hosted tests.
    @MainActor static func lakeRepair(windy:Bool=false)async throws->Int {
        typealias A=ArtStudio
        var lake=try JSONDecoder().decode(A.Lake.self,from:Data(contentsOf:URL(fileURLWithPath:"ArtStudioTests/lake-fixture.json")))
        if windy {lake.wind=try JSONDecoder().decode(A.Lake.Wind.self,from:Data(contentsOf:URL(fileURLWithPath:"ArtStudioTests/wind-fixture.json")))}
        let parts=lake.sets.map{A.Part(id:$0.part,name:$0.part,direction:"terrain",x:50,y:50)}
        var plan=A.Plan(name:"Lake",look:"haze",palette:[lake.haze,lake.water.color],parts:parts)
        plan.lake=lake;plan.proof=lake.route
        var base=try A.Draft(kind:.environment,brief:"lake",plan:plan,scope:UUID(),model:"mock",review:true,staged:true)
        func block(_ id:String,_ ink:String)throws->NativeArtMaster.Block {
            let obj:[String:Any]=["id":id,"name":id,"marks":[["path":"M 100 100 L 260 100 L 260 220 Z","fill":ink]]]
            return try NativeArtMaster.decodeBlock(JSONSerialization.data(withJSONObject:obj))
        }
        for p in parts {try base.accept(block(p.id,"#408080"),part:p,replacing:false)}
        base.refinementCursor=6;base.study = .init(style:"")
        let id=lake.probes.firstIndex{$0.key==(windy ? "gust012":"1mp1")}!+3
        var repairs=[String](),saved=[A.Draft](),protected=0
        let hooks=A.StudyHooks(observe:{_,_ in throw A.Problem("unexpected observed paint")},review:{_,_,prior in
            (.init(verdict:.init(approved:true),priorFixed:prior==nil ? nil:true),prior==nil ? [id]:[])
        },protect:{_,_,_ in protected+=1})
        let done=try await A.run(base,visual:true,studyHooks:hooks,checked:{},paint:{_,_,_ in throw A.Problem("unexpected base repaint")},sculptor:{d,p,_ in
            repairs.append(p.id);var next=d;try next.accept(block(p.id,"#506080"),part:p,replacing:true);return next
        },preview:{_,_ in},inspect:{_,_ in throw A.Problem("unexpected ordinary review")},checkpoint:{saved.append($0)},status:{_ in})
        guard repairs==[lake.bank.part],protected==1,done.study?.reviews==2,!done.needsVisualPass,saved.allSatisfy({$0.master==base.master}) else {throw A.Problem("Lake targeted retake or rollback regression")}
        return 1
    }
}

extension Suite {
    static func windCases()throws->Int {
        typealias A=ArtStudio;typealias Lake=A.Lake
        let input=try Data(contentsOf:URL(fileURLWithPath:"ArtStudioTests/lake-fixture.json"))
        var lake=try JSONDecoder().decode(Lake.self,from:input)
        let original=lake
        let w=try JSONDecoder().decode(Lake.Wind.self,from:Data(contentsOf:URL(fileURLWithPath:"ArtStudioTests/wind-fixture.json")))
        lake.wind=w
        let parts=lake.sets.map{A.Part(id:$0.part,name:$0.part,direction:"fixture",x:50,y:50)}
        var plan=A.Plan(name:"Wind",look:"windy",palette:[lake.haze,lake.water.color],parts:parts)
        plan.lake=lake;plan.proof=lake.route
        try lake.validate(plan)
        var n=0;func ok(_ v:Bool,_ why:String)throws {guard v else{throw A.Problem(why)};n+=1}
        try ok(A.Command.parse("风纹湖山原画：山谷微风") == .windLake("山谷微风") && A.canStudy(.windLake("山谷微风")),"wind entry")
        try ok(A.Command.parse("风纹湖山原画: ") == .invalid && A.Command.parse("故事中有风纹湖山原画：山谷")==nil,"bounded explicit entry")
        try ok(A.Command.windLake("test").acceptsLake(lake) && !A.Command.windLake("test").acceptsLake(original) && !A.Command.lake("test").acceptsLake(lake) && A.Command.lake("test").acceptsLake(original) && !A.Command.staged(.environment,"test").acceptsLake(lake),"no implicit wind certification or mode downgrade")
        try ok(original.probes.count==64 && lake.windProbes.count==48 && original.baseProbes.map(\.p)==lake.baseProbes.map(\.p),"ordinary lake contract unchanged")
        var colors=[Int:Lake.RGB]();let ps=lake.probes
        for (i,q) in ps.enumerated() where q.normal==nil {colors[i]=Lake.RGB.parse(q.ink)}
        try ok(lake.relations(colors,probes:ps).isEmpty,"valid complete palette")
        func index(_ k:String)->Int {ps.firstIndex{$0.key==k}!}
        let id=index("gust012"),wrong=index("1mp2")
        var bad=colors;bad[id]=colors[wrong]
        try ok(lake.windFaults(bad,probes:ps).contains(id+3) && lake.finding(id+3)?.target==lake.bank.part,"calm seam routed to water owner")
        var flat=colors;flat[index("crown12")]=flat[index("crown11")]
        try ok(lake.windFaults(flat,probes:ps).contains(index("crown12")+3),"flat crown halftone")
        var stripe=colors;stripe[index("rock11")]=stripe[index("rock10")]
        try ok(lake.windFaults(stripe,probes:ps).contains(index("rock11")+3),"flat rock")
        var crowded=lake;crowded.wind = .init(reach:w.reach,rock:w.rock,crown:.init(x:w.rock.x,y:w.rock.y,lit:w.crown.lit,shade:w.crown.shade))
        do {try crowded.validate(plan);throw NSError(domain:"overlapping bank accepted",code:1)}catch is A.Problem{n+=1}
        var source=try NativeArtMaster(name:"Colour #102040",width:1600,height:900)
        let block=try NativeArtMaster.decodeBlock(Data(##"{"id":"bank","name":"#102040","clip":"M 10 10 L 800 10 L 800 600 L 10 600 Z","pivot":[80,90],"marks":[{"path":"M 20 20 L 400 20 L 400 300 Z","fill":"#102040","opacity":0.75,"gradient":{"kind":"linear","from":[0,0],"to":[1,1],"stops":[{"at":0,"color":"#20305040"},{"at":1,"color":"#809060FF"}]}},{"path":"M 50 50 L 270 60","width":3,"stroke":"#483028","pathPressure":[[0.2],[1]]}]}"##.utf8))
        try source.apply(block,expectedID:"bank",replacing:false)
        let old=source
        for h in Lake.Hour.allCases {
            let variant=try h.variant(source),b=variant.block(for:"bank")!,r=b.marks[0],ink=b.marks[1]
            try ok(variant != old && source==old && b.name==block.name && b.clip==block.clip && b.pivot==block.pivot && b.marks.map(\.path)==block.marks.map(\.path),"local colour copy preserves source and native geometry")
            try ok(r.opacity==block.marks[0].opacity && r.gradient?.stops.first?.color.hasSuffix("40")==true && ink.pathPressure==block.marks[1].pathPressure,"ramps, alpha and pressure preserved")
            let a=try source.project(),c=try variant.project()
            try ok(a.layers.map(\.id)==c.layers.map(\.id) && a.layers.map(\.maskLayerID)==c.layers.map(\.maskLayerID),"layer and mask UUIDs stable")
        }
        return n
    }
}
