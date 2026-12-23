// Real private family store + portable production DocumentLibrary, with application
// directories redirected to one temporary test directory. No screenshot/model/Apple SDK.
import Foundation
enum ProjectStore {
    static let artTestRoot=FileManager.default.temporaryDirectory.appendingPathComponent("original-turn-store-"+UUID().uuidString,isDirectory:true)
    static let library=DocumentLibrary(directory:artTestRoot.appendingPathComponent("documents"))
}
@main struct DiskTest {
    @MainActor static func main()throws {
        defer {try? FileManager.default.removeItem(at:ProjectStore.artTestRoot)}
        var count=0
        func check(_ b:Bool,_ m:String)throws {guard b else {throw ArtStudio.Problem("turn store: "+m)};count+=1}
        func reject(_ f:()throws->Void)throws {do {try f()} catch {count+=1;return};throw ArtStudio.Problem("turn store: unexpected success")}
        let scope=UUID(),task=UUID(),key="test-provider"
        let parts=["head","coat","gaze"].map{ArtStudio.Part(id:$0,name:$0,direction:"Fixture formation",x:50,y:50)}
        var initial=try ArtStudio.Draft(kind:.actor,brief:"testing local journal",plan:.init(name:"Original",look:"warm",palette:["#EABB77","#224477"],parts:parts),scope:scope,model:key,review:false)
        func fill(_ d:inout ArtStudio.Draft)throws {
            for (i,p) in d.plan.parts.enumerated() {
                let x=20+10*i
                let json:[String:Any]=["name":p.name,"id":p.id,"marks":[["path":"M \(x) 40 L 180 40 L 180 140 L \(x) 140 Z","fill":i==0 ? "#EABB77":"#224477"]]]
                try d.accept(NativeArtMaster.decodeBlock(JSONSerialization.data(withJSONObject:json)),part:p,replacing:false)
            }
        }
        try fill(&initial)
        let handle=DocumentLibrary.draft(name:"Original")
        let originalBytes=try ProjectStore.library.save(initial.master.project(),to:handle)
        initial.publishedDocument=handle.id
        var base=try ArtDraftFile(document:handle.id,task:task);try base.write(initial)
        let ideaFile=try ArtIdeasFile(base:base),again=try ArtIdeasFile(base:base)
        let hm=initial.master.block(for:"head")!,cm=initial.master.block(for:"coat")!
        let diagram=ArtStudio.Rough(pitch:"one idea",sketch:.init(id:"rough-a",name:"a",marks:hm.marks,clip:nil,pivot:nil))
        let alternate=ArtStudio.Rough(pitch:"other idea",sketch:.init(id:"rough-b",name:"b",marks:cm.marks,clip:nil,pivot:nil))
        let examples=ArtStudio.Ideas(id:UUID(),scope:scope,model:key,document:handle.id,task:task,kind:.actor,brief:"private scratch I/O test",pair:.init(a:diagram,b:alternate))
        try ideaFile.install(examples)
        let stored=try ArtIdeasFile(base:base).load()
        try check(stored?.id==examples.id && stored?.pair.a.sketch==diagram.sketch,"exact private rough bytes can be reopened without calling a model")
        try reject {try again.install(examples)}
        let noIdeas=try ArtIdeasFile(base:ArtDraftFile(document:handle.id,task:UUID()))
        try check(try noIdeas.load()==nil,"a new task cannot read old rough proposals")
        let root=try ArtTurnStore(file:base,document:handle.id,task:task,scope:scope,model:key,from:.front,to:.profile)
        let layout=ArtTurn.Layout(head:"head",coat:"coat",rows:parts.map{.init(id:$0.id,x:50,y:50,direction:"Native layers")})
        var next=try ArtStudio.Draft(kind:.actor,brief:"new angle",plan:layout.plan(initial,target:.profile),scope:scope,model:key,review:false,staged:true)
        try root.start(next,layout:layout);try fill(&next);next.refinementCursor=2*next.plan.parts.count
        try root.checkpoint(next)
        let reservation=try root.reserve(next)
        try check(ProjectStore.library.list().map(\.id)==[handle.id],"reservation does not publish")
        let cold=try ArtTurnStore(file:base,document:handle.id,task:task,scope:scope,model:key,from:.front,to:.profile)
        try check(cold.entry?.reservation==reservation && cold.entry?.draft.master==next.master,"resume exact pending source draft")
        _=try ProjectStore.library.publish(reservation) // interrupted immediately AFTER atomic document insertion.
        let coldAgain=try ArtTurnStore(file:base,document:handle.id,task:task,scope:scope,model:key,from:.front,to:.profile)
        let pub=try coldAgain.publish(next,task:task)
        try check(!pub.inserted && pub.handle.id==reservation.id && ProjectStore.library.list().count==2,"idempotent after interrupted publication")
        try check(try ProjectStore.library.openSnapshot(id:handle.id).2==originalBytes,"source document byte-for-byte unchanged")
        let viewFile=try ArtDraftFile(document:pub.handle.id,task:task),delivered=try viewFile.load()
        try check(delivered.publishedHandle==pub.handle.id && delivered.master==next.master,"new view has own editable master for further touches")
        let fromVariant=try ArtTurnStore(file:viewFile,document:pub.handle.id,task:task,scope:scope,model:key,from:.profile,to:.front)
        try check(fromVariant.published==handle.id && fromVariant.original.master==initial.master,"new view opens original without generation")
        let duplicate=try ArtTurnStore(file:base,document:handle.id,task:task,scope:scope,model:key,from:.front,to:.profile)
        try check(duplicate.published==pub.handle.id,"source reopens existing completed target")
        try reject {_=try ArtTurnStore(file:viewFile,document:pub.handle.id,task:task,scope:scope,model:key,from:.back,to:.front)}
        try reject {_=try ArtTurnStore(file:viewFile,document:pub.handle.id,task:task,scope:UUID(),model:key,from:.profile,to:.front)}
        try reject {_=try ArtTurnStore(file:viewFile,document:pub.handle.id,task:task,scope:scope,model:"wrong",from:.profile,to:.front)}
        try reject {_=try ArtTurnStore(file:ArtDraftFile(document:pub.handle.id,task:UUID()),document:pub.handle.id,task:UUID(),scope:scope,model:key,from:.profile,to:.front)}
        try reject {try cold.checkpoint(next)}
        try ProjectStore.library.delete(id:pub.handle.id)
        try check(duplicate.published==reservation.id && ProjectStore.library.list().count==1,"deleted user document is not recreated")
        // Camera storage fixture only: mocked approved masters, real disk, no model/renderer.
        let street=try JSONDecoder().decode(ArtStudio.Street.self,from:Data(contentsOf:URL(fileURLWithPath:"ArtStudioTests/street-fixture.json")))
        let rows=["far","middle","near"].map{ArtStudio.Part(id:$0,name:$0,direction:"wall",x:50,y:50)}
        var layout0=ArtStudio.Plan(name:"Street",look:"warm",palette:["#FFFFFF","#223344"],parts:rows)
        layout0.proof=street.route;layout0.street=street
        var source=try ArtStudio.Draft(kind:.environment,brief:"storage",plan:layout0,scope:scope,model:key,review:false,staged:true)
        source.study = .init(style:"warm",reviews:1);try fill(&source);source.refinementCursor=6
        let rootHandle=DocumentLibrary.draft(name:"Street")
        _=try ProjectStore.library.save(source.master.project(),to:rootHandle)
        source.publishedDocument=rootHandle.id
        var home=try ArtDraftFile(document:rootHandle.id,task:task);try home.write(source)
        let sourceBytes=home.previous!,origin=ArtStudio.StreetOrigin(document:rootHandle.id,task:task,right:true,source:PortableMedia.fingerprint(sourceBytes).sha256)
        var variant=try ArtStudio.Draft(kind:.environment,brief:"storage",plan:street.cameraPlan(from:layout0,right:true),scope:scope,model:key,review:false,staged:true)
        variant.study = .init(style:"warm",reviews:1);variant.alternate=origin;try fill(&variant);variant.refinementCursor=6
        var slot=try ArtDraftFile(cameraOf:home,right:true),wrongSlot=try ArtDraftFile(cameraOf:home,right:false)
        try reject {_=try wrongSlot.publishCamera(variant,task:task)}
        try slot.write(variant)
        let pending=try ProjectStore.library.stagePublication(variant.master.project())
        try JSONEncoder().encode(pending).write(to:slot.url.appendingPathExtension("reservation"))
        _=try ProjectStore.library.publish(pending) // simulate interruption after insertion
        var reopened=try ArtDraftFile(cameraOf:home,right:true)
        let published=try reopened.publishCamera(variant,task:task),cached=try ArtDraftFile(cameraOf:home,right:true).load()
        try check(!published.inserted && published.handle.id==pending.id && cached.publishedHandle==pending.id,"camera reuses reservation after cold restart")
        try check(try ArtDraftFile.read(home.url)==sourceBytes && wrongSlot.previous==nil && cached.alternate==origin,"independent left/right camera tasks preserve original exact bytes")
        try reject {_=try reopened.publishCamera(variant,task:task)}
        var high=try ArtStudio.Draft(kind:.environment,brief:"storage",plan:street.cameraPlan(from:layout0,right:true,angle:.high),scope:scope,model:key,review:false,staged:true)
        var bound=origin;bound.angle = .high
        high.study = .init(style:"warm",reviews:1);high.alternate=bound;try fill(&high);high.refinementCursor=6
        var elevated=try ArtDraftFile(cameraOf:home,right:true,angle:.high),lower=try ArtDraftFile(cameraOf:home,right:false,angle:.low)
        try reject {_=try lower.publishCamera(high,task:task)}
        try check(Set([reopened.url,elevated.url,lower.url,wrongSlot.url]).count==4,"all four camera reservations have distinct slots")
        let extra=try elevated.publishCamera(high,task:task),read=try ArtDraftFile(cameraOf:home,right:true,angle:.high).load()
        try check(read.publishedHandle==extra.handle.id && read.alternate?.angle == .high && extra.handle.id != published.handle.id,"new oblique survives reopen without colliding with a legacy truck")
        try check(try ArtDraftFile.read(home.url)==sourceBytes && lower.previous==nil,"second camera does not touch source or another camera")
        print("PASS \(count) actual disk family/DocumentLibrary checks (cold resume, byte-preserved original, stale/mismatched contexts; no network).")
    }
}
