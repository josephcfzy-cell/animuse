import Foundation

// Mock model responses; the real policy, native art compiler, and checkpoint state machine are exercised.
@main struct Suite {
    @MainActor static func main() async throws {
        var checks=0
        func check(_ value:Bool,_ reason:String) throws { if !value { throw ArtStudio.Problem("FAIL: "+reason) };checks+=1 }
        enum Stop:Error { case dropped }
        func rejects(_ job:() async throws -> Void) async throws {
            do { try await job() } catch { checks+=1; return }
            throw ArtStudio.Problem("unexpected success")
        }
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
        print("Art Studio: \(checks) assertions passed (scripted model, real native project and pipeline; no network/Metal).")
    }
}
