import Foundation
extension Checks {
    @MainActor static func faceCases() async throws -> Int {
        typealias S=FreeSVGStudio
        var n=0
        func verify(_ b:Bool,_ why:String)throws {guard b else {throw S.Problem(why)};n+=1}
        let eye:[String:Any]=["id":"gaze","kind":"eyePlanes","target":"skin","guide":[[225,300],[241,280],[269,278],[288,295],[273,310],[242,314]],"palette":["#312F45","#D8DFDC","#617C75","#899598","#FFEDBF"],"inkWidth":2.1,"light":[-0.8,-0.6],"iris":[0.55,0.52,0.21,0.42]]
        let mouth:[String:Any]=["id":"lips","kind":"lipPlanes","target":"skin","guide":[[231,371],[245,364],[260,361],[273,368],[263,384],[243,384]],"palette":["#532F3E","#AF6571","#C78181","#76464F","#F1AEA0"],"inkWidth":1.2,"light":[-0.8,-0.6],"parting":[0.48,0.52,0.12]]
        let glow:[String:Any]=["id":"key-light","kind":"continuousForm","target":"skin","region":[150,215,190,220],"key":[-0.8,-0.6],"palette":["#714D61","#B88B82","#E7BD9E"],"strength":0.65,"softness":0.8]
        let face=##"<g id="actor"><ellipse id="skin" cx="246" cy="321" rx="95" ry="111" fill="#CFA399"/><path id="fringe" d="M186 220 Q190 289 229 309 Q207 281 219 239Z" fill="#362B3C"/></g>"##
        func candidate(_ d:[String:Any],_ svg:String?=nil)throws->S.Group {
            var data=d;data["svg"]=svg ?? face;data["id"]="actor"
            return try JSONDecoder().decode(S.Group.self,from:JSONSerialization.data(withJSONObject:data))
        }
        let group=try candidate(["facialDetails":[eye,mouth],"surfaceLights":[glow]])
        let caption=S.Group(id:"foreground",svg:##"<g id="foreground"><path d="M24 135L45 112L36 142Z" fill="#886754"/></g>"##)
        let plan=S.Plan(title:"Facial field probe",format:.portrait,look:"three-quarter glance",defs:"",groups:[.init(id:"actor",note:"visible face with lid, lips"),.init(id:"foreground",note:"distant from face")])
        let blank=S.Master(id:UUID(),brief:"check actual structured pose",plan:plan),part=plan.groups[0]
        let prompt=try S.groupRequest(blank,part:part,revision:nil)
        try verify(prompt.system.contains(NativeFacialDetails.instructions) && prompt.system.contains(NativeSurfaceLight.instructions),"model-facing feature schema missing")
        var checkpoint:S.Job?
        let j=try await S.draw(S.Job(master:blank,userEdit:nil,requiresReview:false),visual:false,gate:{},generate:{_,p,_ in p.id=="actor" ? group:caption},preview:{_ in},inspect:{_,_ in throw S.Problem("unexpected")},checkpoint:{checkpoint=$0},status:{_ in})
        let full=try j.master.source(),disk=try ProjectFile.decode(JSONEncoder().encode(j.master.project()))
        try verify(j.master==checkpoint?.master && disk.layers.contains(where:{$0.followsMaterialSurface==true}),"structured face did not acquire native live target")
        let placed=["id=\"skin\"","id=\"key-light\"","id=\"gaze\"","id=\"lips\"","id=\"fringe\""].compactMap{full.range(of:$0)?.lowerBound}
        try verify(placed.count==5 && placed==placed.sorted() && full.components(separatedBy:"<clipPath ").count==2,"surface must have exactly one silhouette, paint illumination, eye/lip, then foreground")
        try verify(try !j.master.source(only:"foreground").contains("native-light-") && !j.master.source(only:"foreground").contains("clipPath"),"isolated frame leaked face gradient or clip")
        let reopened=try JSONDecoder().decode(S.Master.self,from:JSONEncoder().encode(j.master))
        try verify(try reopened.source()==full && reopened.groups[0].facialDetails?.count==2,"saved master lost face/gradient")
        try verify(try S.groupRequest(reopened,part:part,revision:"look to viewer right").user.contains("parting") && !S.groupRequest(reopened,part:part,revision:"move gaze").user.contains("<linearGradient"),"retake received raw generated geometry rather than parameters")
        var changed=eye;changed["iris"]=[0.72,0.50,0.21,0.42];var edited=reopened.fork()
        try edited.accept(candidate(["facialDetails":[changed,mouth]]),as:"actor",replacing:true)
        try verify(try edited.source() != full && edited.groups[1]==caption && edited.groups[0].surfaceLights==group.surfaceLights && edited.groups[0].svg==face,"gaze-only retake touched a preserved material or neighbour")
        let ref=edited
        func reject(_ d:[String:Any],_ svg:String?=nil)throws {
            do {try edited.accept(candidate(d,svg),as:"actor",replacing:true)}
            catch {try verify(edited==ref,"failed face retake mutated source");return};throw S.Problem("unexpectedly admitted incompatible feature")
        }
        var stale=eye;stale["target"]="actor";try reject(["facialDetails":[stale]])
        try reject(["facialDetails":[eye],"surfaceBindings":[["recipe":"gaze","target":"skin"]]])
        var wrong=mouth;wrong["iris"]=[0.5,0.5,0.15,0.4];try reject(["facialDetails":[wrong]])
        var clone=eye;clone["id"]="key-light";try reject(["facialDetails":[clone]])
        let generated=NativeSurfaceLight.definitionIDs(for:group.surfaceLights![0]).first ?? ""
        try verify(!generated.isEmpty,"no reserved gradient names")
        try reject([:],face.replacingOccurrences(of:"id=\"fringe\"",with:"id=\""+generated+"\""))
        try reject([:],face.replacingOccurrences(of:"fill=\"#362B3C\"",with:"fill=\"url(#"+generated+")\""))
        try edited.accept(candidate(["facialDetails":[]]),as:"actor",replacing:true)
        try verify(try !edited.source().contains("id=\"gaze\"") && edited.source().contains("native-light-"),"clearing features also cleared a persisted light")
        var old=try JSONSerialization.jsonObject(with:JSONEncoder().encode(j.master)) as! [String:Any]
        old.removeValue(forKey:"liveSurfaceVersion")
        let historical=try JSONDecoder().decode(S.Master.self,from:JSONSerialization.data(withJSONObject:old))
        try verify(try historical.source()==full && !historical.project().layers.contains(where:{$0.followsMaterialSurface==true}),"legacy source reopen changed link semantics")
        try verify(try historical.fork().project().layers.contains(where:{$0.followsMaterialSurface==true}),"new fork failed to register live target")
        return n
    }
}
