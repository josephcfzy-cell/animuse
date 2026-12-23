import Foundation
enum RevisionSuite {
    @MainActor static func run()async throws->Int {
        var count=0
        func expect(_ value:Bool,_ description:String)throws {guard value else {throw ArtStudio.Problem("retouch: "+description)};count+=1}
        func reject(_ operation:()throws->Void)throws {do {try operation()} catch {count+=1;return};throw ArtStudio.Problem("expected refusal")}
        func decode<T:Decodable>(_ type:T.Type,_ text:String)throws->T {try JSONDecoder().decode(type,from:Data(text.utf8))}
        let part=ArtStudio.Part(id:"gaze",name:"gaze",direction:"Near eye under front hair, cheek remains quiet.",x:48,y:33)
        let plan=ArtStudio.Plan(name:"Proof",look:"story-specific ink",palette:["#332233","#FEFDFC"],parts:[part])
        var source=try ArtStudio.Draft(kind:.actor,brief:"visible target eye",plan:plan,scope:UUID(),model:"fixture",review:false,staged:true)
        let raw=##"{"id":"gaze","name":"gaze","clip":"M 20 20 L 140 20 L 140 100 L 20 100 Z","marks":[{"path":"M 35 45 Q 60 32 85 45 Q 60 57 35 45 Z","fill":"#FEFDFC"},{"path":"M 58 41 Q 66 38 69 46 Q 62 57 55 47 Z","fill":"#332233"},{"path":"M 36 45 C 51 36 69 38 85 45","stroke":"#211222","width":5,"pathPressure":[[0],[0.6,1,0]]},{"brush":"freehand","stroke":"#FFFFFF","points":[[63,42],[64,43]],"width":2,"pressure":[0.7,0.1]},{"path":"M 80 90 L 92 96","stroke":"#999999","width":1}]}"##
        let old=try NativeArtMaster.decodeBlock(Data(raw.utf8));try source.accept(old,part:part,replacing:false);source.refinementCursor=2
        let choose=try decode(NativeArtMaster.Pick.self,##"{"id":"gaze","indexes":[2,3,4,5]}"##)
        let edits=try decode(NativeArtMaster.Retouch.self,##"{"id":"gaze","count":5,"changes":[{"index":2,"shift":[-3,1]},{"index":3,"shift":[-3,1]},{"index":4,"shift":[-3,1]},{"index":5,"replace":[]}]}"##)
        let reference=source.master,led=try reference.editLedger(old),details=try reference.selectedMarks(choose,in:old)
        try expect(led.contains("#5") && led.contains("freehand"),"native index ledger includes brush footprint")
        try expect(details.contains("pathPressure") && !details.contains("#1 "),"only the exact selected originals returned")
        var changed=reference;try changed.revise(edits,selected:choose,on:old)
        guard let revised=changed.block(for:old.id) else {throw ArtStudio.Problem("missing")}
        try expect(revised.marks.count==4 && revised.marks[0]==old.marks[0] && revised.marks[2].pathPressure==old.marks[2].pathPressure && revised.marks[3].pressure==old.marks[3].pressure && revised.marks[3].points==[[60,43],[61,44]],"move related iris/lid/glint, erase one spurious line; all other marks remain unchanged")
        try expect(revised.marks[2].path=="M 33 46 C 48 37 66 39 82 46","true Bézier translation")
        let origin=try reference.project(),after=try changed.project();try expect(origin.layers.map(\.id)==after.layers.map(\.id) && origin.layers[0]==after.layers[0] && origin.layers.last?.pivot==after.layers.last?.pivot,"stable IDs, clip and original pivot")
        try expect(try NativeArtMaster.reopen(changed.archive())==changed && source.master==reference,"retouched drawing reopens without touching original")
        try reject {try changed.revise(edits,selected:choose,on:old)}
        for json in [##"{"id":"gaze","count":5,"changes":[{"index":1,"replace":[]}]}"##,##"{"id":"gaze","count":5,"changes":[{"index":2,"shift":[88,21]}]}"##,##"{"id":"gaze","count":5,"changes":[{"index":5,"replace":[{"path":"M 0 0 L 900 0 L 900 1200 L 0 1200 Z","fill":"#121212"}]}]}"##,##"{"id":"gaze","count":5,"changes":[{"index":2,"replace":[]},{"index":2,"replace":[]}]}"##,##"{"id":"gaze","count":4,"changes":[{"index":2,"replace":[]}]}"##,##"{"id":"gaze","count":5,"changes":[{"index":2,"replace":[],"shift":[1,2]}]}"##] {
            var d=reference
            try reject {try d.revise(decode(NativeArtMaster.Retouch.self,json),selected:choose,on:old)}
            try expect(d==reference,"all-or-nothing")
        }
        let newMark=try decode(NativeArtMaster.Retouch.self,##"{"id":"gaze","count":5,"changes":[{"index":5,"replace":[{"path":"M 79 89 Q 84 92 92 94","stroke":"#776666","width":1.5}]}]}"##)
        var reopened=reference;try reopened.revise(newMark,selected:choose,on:old)
        try expect(reopened.block(for:"gaze")!.marks.prefix(4)==old.marks.prefix(4),"replace one mark in-place at painter depth")
        try expect(ArtStudio.Command.parse("原画修型：gaze：把虹膜移回眼白内") == .reshape("gaze","把虹膜移回眼白内"),"real chat route")
        try expect(ArtStudio.Command.parse("故事里的人物说原画修型：gaze：画") == nil && ArtStudio.Command.parse("原画修型：bad id：画") == .invalid,"story is not an edit command")
        var drawn=0,pixels=0,seen=0,saved=0
        func revision(_ d:ArtStudio.Draft,_ p:ArtStudio.Part,_ reason:String)async throws->ArtStudio.Draft {var n=d;try n.master.revise(edits,selected:choose,on:old);drawn+=1;return n}
        let final=try await ArtStudio.run(source,manual:("gaze","correct iris cluster"),visual:false,checked:{},paint:{_,_,_ in throw ArtStudio.Problem("unexpected redraw")},sculpt:true,sculptor:revision,preview:{_,_ in pixels+=1},inspect:{_,_ in seen+=1;return .init(approved:true)},checkpoint:{_ in saved+=1},status:{_ in})
        try expect(final.master==changed && pixels==1 && drawn==1 && seen==0 && saved==0 && source.master==reference,"text-only correction previews only corrected native project; no upload, no premature overwrite")
        var review=0
        let visual=try await ArtStudio.run(source,visual:true,checked:{},paint:{_,_,_ in throw ArtStudio.Problem("unexpected redraw")},sculptor:revision,preview:{_,_ in},inspect:{_,focus in review+=1;return review==1 ? .init(approved:false,target:"gaze",issue:.anatomy,x:48,y:31,observation:"Glint and iris leave the upper lid."):.init(approved:true)},checkpoint:{_ in},status:{_ in})
        try expect(visual.master==changed && review==2 && !visual.needsVisualPass,"authorized actual geometric retake route and required second review")
        return count
    }
}
extension RevisionSuite {
    static func proposals()throws->ArtStudio.RoughPair {
        func draw(_ id:String,_ shape:String,_ pitch:String)throws->ArtStudio.Rough {
            let block:[String:Any]=["id":id,"name":id,"marks":[["fill":"#344F76","path":shape]]]
            return .init(pitch:pitch,sketch:try NativeArtMaster.decodeBlock(JSONSerialization.data(withJSONObject:block)))
        }
        return .init(a:try draw("rough-a","M 120 240 Q 230 300 700 280 L 500 800 L 160 900 Z","A：近景仰视"),
                     b:try draw("rough-b","M 240 600 L 380 400 Q 470 600 900 570 L 870 754 Z","B：平视留出进站方向"))
    }
    @MainActor static func designs()async throws->Int {
        var n=0
        func req(_ yes:Bool)throws {guard yes else {throw ArtStudio.Problem("concept regression")};n+=1}
        func no(_ f:()throws->Void)throws {do{try f()}catch{n+=1;return};throw ArtStudio.Problem("unexpected concept acceptance")}
        let pair=try proposals(),scope=UUID(),task=UUID(),id=UUID(),doc="source"
        let source=ArtStudio.Ideas(id:id,scope:scope,model:"unit",document:doc,task:task,kind:.actor,brief:"A conductor hears the last service approach.",pair:pair)
        try source.checked(scope:scope,model:"unit",document:doc,task:task)
        let a=try pair.a.master(.actor,id:"rough-a").project(),b=try pair.b.master(.actor,id:"rough-b").project()
        try req(a.layers[0].art != b.layers[0].art && a.canvasWidth==1200 && b.canvasHeight==1600)
        try req(ArtStudio.Command.parse("环境比稿：进站前一刻") == .ideas(.environment,"进站前一刻") && ArtStudio.Command.parse("他提到人物比稿：静默") == nil)
        try req(ArtStudio.Command.parse("原画定稿：B："+id.uuidString) == .choose(.B,id) && ArtStudio.Command.parse("原画定稿：B") == .invalid)
        let selected=try source.chosen(.B,matching:id)
        try no {_=try source.chosen(.A,matching:UUID())}
        for match in [(scope,"unit",doc,UUID()),(UUID(),"unit",doc,task),(scope,"other",doc,task),(scope,"unit","other",task)] {try no {try source.checked(scope:match.0,model:match.1,document:match.2,task:match.3)}}
        let p=ArtStudio.Part(id:"coat",name:"coat",direction:"Follow sightline in selected design",x:29,y:40)
        var draft=try ArtStudio.Draft(kind:.actor,brief:source.brief,plan:.init(name:"Chosen",look:"time and place",palette:["#344F76","#FFEEDD"],parts:[p]),scope:scope,model:"unit",review:false,staged:true)
        draft.design=selected
        let reopened=try JSONDecoder().decode(ArtStudio.Draft.self,from:JSONEncoder().encode(draft));try reopened.validate(scope:scope,model:"unit")
        let guide=try reopened.drawingInput(p)
        try req(guide.contains("M 240 600") && guide.contains("平视") && !guide.contains("M 120 240") && !guide.contains("近景仰视"))
        try req(try reopened.master.project().layers.isEmpty && reopened.design?.set==id)
        return n
    }
}
