import Foundation
private struct Wire:Decodable {
 struct Extra:Decodable {let base:NativeArtMaster.Block,line:[NativeArtMaster.Mark],mat:[NativeArtMaster.Mark]}
 let prompt:String,plan:ArtStudio.Plan,chart:ArtStudio.HeadChart,face:ArtStudio.HeadDrawing,layers:[String:Extra],fringeLine:[NativeArtMaster.Mark],fringeMat:[NativeArtMaster.Mark]
}
@main struct FaceReplay {
 @MainActor static func main()async {
 do {try await drive()} catch {print("FAIL:",String(describing:error),error.localizedDescription);exit(1)}
 }
 @MainActor static func drive()async throws {
 guard CommandLine.arguments.count==3 else {throw ArtStudio.Problem("Expected output directory and reply fixture.")}
 let out=URL(fileURLWithPath:CommandLine.arguments[1],isDirectory:true),w=try JSONDecoder().decode(Wire.self,from:Data(contentsOf:URL(fileURLWithPath:CommandLine.arguments[2])))
 guard case .staged(.actor,let brief)=ArtStudio.Command.parse(w.prompt) else {throw ArtStudio.Problem("wrong route")}
 try ArtStudio.HeadChart.decision(w.chart,nil,w.plan);var d=try ArtStudio.Draft(kind:.actor,brief:brief,plan:w.plan,scope:UUID(),model:"offline-model-replay",review:false,staged:true)
 d.standaloneHead=w.chart;var n=0,p=0
 let source=try w.face.source(w.chart,plan:w.plan)
 let r=try await ArtStudio.run(d,visual:false,checked:{},paint:{draft,part,_ in
  if part.id==w.chart.part,let h=draft.headChart {return try w.face.block(h,plan:draft.plan)}
  if part.id==w.chart.fringe?.part,let lock=draft.faceSource?.fringe{return lock}
  guard let ex=w.layers[part.id] else {throw ArtStudio.Problem("missing layer")};return ex.base
 },patch:{draft,part,pass,_ in
  let list:[NativeArtMaster.Mark]
  if part.id==w.chart.fringe?.part {list=pass == .material ? w.fringeMat:w.fringeLine}
  else {guard let e=w.layers[part.id] else {throw ArtStudio.Problem("missing delta")};list=pass == .material ? e.mat:e.line}
  p+=1;return .init(id:part.id,pass:pass,baseCount:draft.master.block(for:part.id)!.marks.count,marks:list)
 },faceSource:{_,_,_ in source},preview:{_,_ in},inspect:{_,_ in throw ArtStudio.Problem("no image upload")},checkpoint:{k in try k.validateFaceSource();n+=1},status:{print($0)})
 guard r.complete else {throw ArtStudio.Problem("incomplete")}
 let master=try NativeArtMaster.reopen(r.master.archive()),project=try master.project(),json=try JSONEncoder().encode(project)
 guard try ProjectFile.decode(json)==project else {throw ArtStudio.Problem("reopen mismatch")}
 try master.archive().write(to:out.appendingPathComponent("master.json"))
 try json.write(to:out.appendingPathComponent("drawing.animuse"))
 try StandaloneSVG.encode(project,time:0).write(to:out.appendingPathComponent("frame.svg"))
 print("COMPLETE",master.partIDs.map{($0,master.block(for:$0)!.marks.count)},n,p,source?.opticalMask ?? -1)
 }
}
