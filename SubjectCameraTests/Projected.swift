import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// A deliberately non-symmetric shot. The near card inherits its depth and
/// movement from its group. The other card has four times the subject depth.
/// Between 0.5s and 2.5s, the raw footage crops one or both subjects.
enum ProjectedShot {
    static let prompt = "主体跟拍 前景,远帆 0.5到2.5秒 构图 留边0.15 预判0.25 平滑0.125 过渡0"
    static let wire = #"[{"preset":"subject_camera","target":"camera","switchTo":"前景,远帆","from":0.5,"to":2.5,"shape":"frame","size":0.15,"x":0.25,"y":0.125,"value":0}]"#
    static func fixture() -> Project {
        var p = Project(name:"两层跟拍 · 远帆")
        p.canvasWidth = 320; p.canvasHeight = 180; p.fps = 24; p.duration = 3
        p.transparentBackground = false; p.backgroundHex = "#142738"
        p.camera.multiplane = MultiplaneCamera(enabled:true,aperture:0,perspective:1)
        p.camera.x.setKey(time:0,value:60,easing:.linear)
        p.camera.x.setKey(time:3,value:160,easing:.linear)
        p.camera.y.setKey(time:0,value:90)
        p.camera.zoom.setKey(time:0,value:1.25)
        func card(_ name: String, _ x: Double, _ y: Double, _ w: Double, _ h: Double, _ color: String) -> Layer {
            let r = Rect(center:Vec2(x,y),size:Vec2(w,h))
            let art = VectorArt(shapes:[VectorShape(fillHex:color,commands:Shapes.rect(r))])
            return Layer(name:name,kind:.vector,art:art,bounds:art.bounds)
        }
        var group = Layer(name:"前景",kind:.group,order:3)
        group.planeDistance = 5
        var amber = card("灯火",40,74,24,20,"#FC932B")
        amber.order = 2; amber.parentID = group.id
        var hidden = card("不参与取景",-810,400,90,65,"#FF00FF")
        hidden.visible = false; hidden.parentID = group.id
        var teal = card("远帆",360,118,52,40,"#48DBC9")
        teal.planeDistance = 20; teal.order = 1
        func move(_ l: inout Layer, _ dx: Double) {
            l.anim.x.setKey(time:0,value:0,easing:.linear)
            l.anim.x.setKey(time:3,value:dx,easing:.linear)
            l.anim.y.setKey(time:0,value:0,easing:.linear)
            l.anim.y.setKey(time:3,value:24,easing:.linear)
        }
        move(&group,180); move(&teal,120)
        p.layers = [group,amber,hidden,teal]
        return p
    }

    static func edit(_ p: Project, mode: SubjectCameraCue.Mode = .frame, look: Double = 0.25,
                     smooth: Double = 0.125, blend: Double = 0, motion: SubjectCameraCue.Motion? = nil) -> SubjectCameraEdit.Edit {
        .set(id:nil,targets:[p.layers[0].id,p.layers[3].id],start:0.5,end:2.5,mode:mode,
             margin:0.15,lookAhead:look,smooth:smooth,blend:blend,motion:motion)
    }
    static func camera(_ t: Double) -> CameraState {
        // Independent closed-form solution (including the vector stroke pad).
        let advance = 0.5*min(0.25,max(0,2.5-1.0/24-t)) - 0.3*min(0.125,t-0.5)
        let target = Vec2(99+56*(t+advance),78.2+8*(t+advance))
        let near = 2*(target.x-(40+60*t-13))
        let far = 0.5*(360+40*min(2.5-1.0/24,t+0.25)+27-target.x)
        return CameraState(zoom:112/max(near,far),center:target)
    }
    static func matches(_ p: Project) -> Bool {
        for frame in 12..<60 {
            let t = Double(frame)/24, expected = camera(t), actual = Pose(project:p,time:t).camera
            if abs(expected.zoom-actual.zoom) > 1e-7 || expected.center.distance(to:actual.center) > 1e-7 { return false }
        }
        return true
    }
    static func save(_ p: Project, _ dir: URL, _ name: String) throws -> Project {
        let pack = dir.appendingPathComponent(name+".animuse-pack")
        try ProjectPack.save(p,audioURL:nil,to:pack)
        let reopened = try ProjectPack.load(Data(contentsOf:pack)).0
        guard p == reopened else { throw CocoaError(.fileReadCorruptFile) }
        let html = HTMExport.encode(project:reopened,audio:nil,options:.init(fps:p.fps))
        guard html.contains("animuse-data") else { throw CocoaError(.fileWriteUnknown) }
        try Data(html.utf8).write(to:dir.appendingPathComponent(name+".html"))
        return reopened
    }
}

#if ANIMUSE_CONTROLLER_HOST
extension StudioChatTests {
    static func projectedShotProof(session: URLSession, evidence: URL?) async throws {
        let base = ProjectedShot.fixture(), request = ProjectedShot.prompt, startFailures = failures.count
        let expected = try PlanParser.parse(ProjectedShot.wire)
        let local = try await builtin(request,base)
        let folder = evidence?.appendingPathComponent("C08")
        if let folder {
            try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true)
            _ = try ProjectedShot.save(base,folder,"Before")
        }
        for wire in [CloudProvider.openAI,.anthropic] {
            let endpoint = CloudPlanner(baseURL:"https://example.invalid/craft-depthlens/v1",apiKey:"fixture",
                                        model:"fixture",provider:wire,session:session)
            let remote = try await endpoint.plan(prompt:request,context:PlannerContext(project:base))
            check(local.actions == expected.actions && remote.actions == expected.actions,"C08 local and mocked JSON agree")
            for (index,plan) in [local,remote].enumerated() {
                let tx = await PreparedPlan.prepareForEditor(plan,project:base,at:1)
                let epoch = UUID()
                var history = History()
                guard let review = StudioReview(tx,original:base,epoch:epoch,revision:0,request:request,at:1,inChat:true,wasPlaying:false)
                else { check(false,"C08 projected review: \(tx.failure ?? "no preview")"); return }
                check(tx.effects.isEmpty && base.camera.subjectCues == nil && review.proposed.camera.subjectCues?.count == 1 &&
                      StudioReview.required(plan,explicit:false),"C08 edit only staged")
                check(review.accept(current:base,time:1,epoch:epoch,revision:1,history:&history) == nil && !history.canUndo,
                      "C08 stale approval rejected")
                guard let accepted = review.accept(current:base,time:1,epoch:epoch,revision:0,history:&history),
                      let receipt = StudioReceipt(review,result:accepted,revision:1)
                else { check(false,"C08 commit"); return }
                check(receipt.tools == ["subject_camera"] && accepted.camera.multiplane == base.camera.multiplane &&
                      accepted.layers == base.layers && ProjectedShot.matches(accepted),"C08 all 48 overlapping frames follow both depths")
                let read = try await builtin("检查跟拍时段",accepted)
                let label = read.actions.first.map { StudioDiscovery.answer($0,in:accepted) } ?? ""
                check(label.contains("multiplane") && label.contains("前景") && label.contains("远帆") && !label.contains("paused"),
                      "C08 reads committed active optics")
                let reopened = try ProjectFile.decode(JSONEncoder().encode(accepted))
                check(reopened == accepted && history.undo(current:reopened,time:1)?.0 == base && !history.canUndo &&
                      history.redo(current:base,time:1)?.0 == accepted,"C08 reopen, one undo and redo")
                if let folder, wire == .openAI, index == 1 {
                    let saved = try ProjectedShot.save(reopened,folder,"Follow")
                    check(ProjectedShot.matches(saved),"C08 reopened pack image path")
                    try Data(receipt.json.utf8).write(to:folder.appendingPathComponent("Receipt.json"))
                    try Data(request.utf8).write(to:folder.appendingPathComponent("Request.txt"))
                    try Data(ProjectedShot.wire.utf8).write(to:folder.appendingPathComponent("Proposal.json"))
                }
            }
        }
        var current = base
        for style in [SubjectCameraCue.Motion.handheld,.impact,.steady] {
            let words = request + " 机感 " + style.title
            let plan = try await builtin(words,current)
            let tx = await PreparedPlan.prepareForEditor(plan,project:current,at:1)
            let epoch = UUID()
            var history = History()
            guard let review = StudioReview(tx,original:current,epoch:epoch,revision:3,request:words,at:1,inChat:true,wasPlaying:false),
                  let shot = review.accept(current:current,time:1,epoch:epoch,revision:3,history:&history),
                  let saved = shot.camera.subjectCues?.first else { check(false,"C08 preset review: \(style.rawValue)"); return }
            check((saved.motion ?? .steady) == style && plan.actions.first?.hint == style.rawValue &&
                  shot.camera.subjectCues?.count == 1 && history.undo(current:shot,time:1)?.0 == current,
                  "C08 motion preset review and undo: \(style.rawValue)")
            if let folder, style != .steady {
                _ = try ProjectedShot.save(shot,folder,style.rawValue)
            }
            current = shot
        }
        var bad = expected
        bad.actions[0].hint = "unknown"
        check(PreparedPlan(bad,project:base,at:0).editedProject == nil,"C08 reject unsupported motion")
        check(ProjectedShot.matches(current),"C08 steady restores exact track")
        guard failures.count == startFailures else { return }
        print("PASS C08 AI: local + two mocked provider transports → preview / reject stale / accept / inspect / one undo and redo / handheld, impact, steady / 48 frames at 5m + 20m")
    }
}
#endif
