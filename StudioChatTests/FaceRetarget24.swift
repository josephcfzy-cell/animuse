import Foundation

/// Only Vision observations are fixtures. The engine reads the real embedded
/// PNG exposures; the controller, review, action, persistence and pose are real.
extension StudioChatTests {
    static let faceFixturePNG = "iVBORw0KGgoAAAANSUhEUgAAAIAAAACACAIAAABMXPacAAAARElEQVR4nO3BAQEAAACAkP6v7ggKAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAYwIAAAWMWdQAAAAAASUVORK5CYII="
    static func faceFixture(_ i:Int) -> VideoFace.Observation {
        let a = Double(i)*2 * Angle.deg2rad
        func rotate(_ p:Vec2) -> Vec2 { Vec2(64,44)+p.rotated(by:a) }
        func rect(_ x:Double,_ y:Double,_ w:Double,_ h:Double) -> [Vec2] {
            [Vec2(x-w/2,y-h/2),Vec2(x+w/2,y-h/2),Vec2(x+w/2,y+h/2),Vec2(x-w/2,y+h/2)].map(rotate)
        }
        let blink = [1,2].contains(i), jaw = [3,4,7].contains(i), smile = [5,6].contains(i)
        let offset = i == 7 ? 1.7 : 0
        return .init(width:128,height:128,leftEye:rect(20,0,16,blink ? 0.4 : 5),
            rightEye:rect(-20,0,16,blink ? 0.4 : 5),
            innerLips:rect(0,35,13,jaw ? 14 : 0.5),outerLips:rect(0,35,smile ? 35 : 25,jaw ? 17 : 6),
            leftPupil:rotate(Vec2(20+offset,0)),rightPupil:rotate(Vec2(-20+offset,0)))
    }
    static func faceTestProject() -> (Project,UUID,UUID) {
        var p = MannequinFixture.project()
        p.fps = 24; p.duration = 4
        let bounds = Rect(center:Vec2(240,200),size:Vec2(160,192))
        let art = VectorArt(shapes:[
            VectorShape(fillHex:"#AB90FC",commands:Shapes.rect(bounds)),
            VectorShape(fillHex:"#282640",commands:Shapes.ellipse(center:Vec2(216,188),rx:12,ry:9)),
            VectorShape(fillHex:"#282640",commands:Shapes.ellipse(center:Vec2(264,188),rx:12,ry:9)),
            VectorShape(fillHex:"#CF357A",commands:Shapes.ellipse(center:Vec2(240,244),rx:27,ry:10))
        ])
        let portrait = Layer(name:"绘本头像",kind:.vector,order:p.maxOrder+1,art:art,pivot:bounds.center,bounds:bounds)
        p.layers.append(portrait)
        let frames = (0..<9).map { ImageSequence.Frame(name:"表演帧 \($0)",pngBase64:faceFixturePNG,width:128,height:128) }
        let reference = ImageSequence.build(project:&p,frames:frames,fps:24,hold:1,name:"参考视频")!
        return (p,reference.id,portrait.id)
    }

    @MainActor static func videoFaceController() async throws {
        let first = total, before = failures.count
        let (p,source,target) = faceTestProject()
        try ProjectFile.validate(p)
        let original = p
        let route = FacePerformance.Route.suggested(p)
        let fixture: VideoFace.Detector = { data,i in
            guard data.base64EncodedString() == faceFixturePNG else { throw VideoFace.Issue.source }
            return [faceFixture(i)]
        }
        func rejected(_ text:String,_ detector:@escaping VideoFace.Detector) async {
            let model = AppModel()
            model.project = p
            model.plannerKind = .cloud; model.cloudAPIKey = "fixture"
            model.videoFaceDetector = detector
            await model.sendChat(text)
            check(model.project == p && model.pendingStudioReview == nil && model.pendingStudioHandoff == nil &&
                  !model.history.canUndo && !model.chatBusy && model.lookupCount == 0 &&
                  model.chatMessages.last?.role == .assistant, "video face fails closed: " + text)
        }
        let line = "视频面捕 参考视频｜名称=独白｜平滑=0｜隐藏参考"
        await rejected(line,{ _,i in i == 2 ? [] : [faceFixture(i)] })
        await rejected(line,{ _,i in i == 3 ? [faceFixture(i),faceFixture(i)] : [faceFixture(i)] })
        await rejected(line,{ _,i in
            var sample = faceFixture(i)
            if i == 4 { sample.leftEye[1].y = .nan }
            return [sample]
        })
        await rejected(line,{ _,i in
            var sample = faceFixture(i)
            if i == 2 {
                sample.leftEye = sample.leftEye.map { $0+Vec2(32,0) }
                sample.rightEye = sample.rightEye.map { $0+Vec2(32,0) }
                sample.innerLips = sample.innerLips.map { $0+Vec2(32,0) }
                sample.outerLips = sample.outerLips.map { $0+Vec2(32,0) }
            }
            return [sample]
        })
        await rejected(line,{ _,_ in [faceFixture(1)] })
        await rejected(line,{ _,i in
            var sample = faceFixture(i)
            if i == 3 { sample.confidence = 0.04 }
            return [sample]
        })
        await rejected(line,{ _,i in
            var sample = faceFixture(i)
            if i == 6 { sample.rightEye[0].x = 129 }
            return [sample]
        })
        await rejected(line,{ _,i in
            var sample = faceFixture(i)
            if i == 5 { sample.width = 0 }
            return [sample]
        })
        await rejected(line,{ _,i in
            var sample = faceFixture(i)
            if i == 4 { sample.innerLips = [] }
            return [sample]
        })
        if let index = p.layerIndex(source) {
            var held = p
            let last = held.layers[index].anim.switchIndex.keys.count-1
            held.layers[index].anim.switchIndex.keys[last].time = 1.0
            do {
                _ = try VideoFace.recording(held,source:source,route:route,detector:fixture)
                check(false,"long gap cannot manufacture face data")
            } catch VideoFace.Issue.gap { check(true,"held exposure correctly rejected") }
        }
        let locked = try VideoFace.recording(p,source:source,route:route,detector:{ _,i in
            var sample = faceFixture(0)
            // Pure translation must not produce yaw, roll, eye or lip changes.
            let d = Vec2(Double(i)*2,-Double(i))
            sample.leftEye = sample.leftEye.map { $0+d }
            sample.rightEye = sample.rightEye.map { $0+d }
            sample.innerLips = sample.innerLips.map { $0+d }
            sample.outerLips = sample.outerLips.map { $0+d }
            sample.leftPupil = nil; sample.rightPupil = nil
            return [sample]
        })
        check(locked.samples.count == 9 && locked.samples.allSatisfy { $0.value == .init() },
              "no spurious expression from translation or unavailable pupils")
        var spec = ActionSpec()
        spec.preset = "video_face"; spec.target = "参考视频"
        var fake = PlanSpec(); fake.actions = [spec]
        let bypass = PreparedPlan.baked(fake, project: p, at: 0)
        check(bypass.editedProject == nil && bypass.effects.isEmpty && bypass.failure != nil,
              "provider-authored preset cannot access video frames")
        for bad in ["视频面捕","视频面捕 /etc/bad","视频面捕 参考视频｜头=不存在","视频面捕 参考视频｜网格=绘本头像｜头=head",
                    line+"｜镜像｜镜像",line+"｜灵敏=nan",line+"｜灵敏=9","视频面捕 参考视频；导出视频",
                    "视频面捕 缺少｜网格=绘本头像","视频转面捕 制作一段动画｜嘴=foo"] {
            await rejected(bad,fixture)
        }
        let model = AppModel()
        model.project = p; model.videoFaceDetector = fixture
        model.plannerKind = .cloud; model.cloudAPIKey = "fixture"
        model.currentTime = 0.5
        await model.sendChat("预演："+line)
        guard let review = model.pendingStudioReview else {
            check(false,"video face review not proposed: \(model.chatMessages.last?.text ?? "-")"); return
        }
        check(model.project == p && model.lookupCount == 0 && review.summary.joined().contains("视频面捕") &&
              review.proposed.layer(source)?.visible == false && review.plan.actions.first?.preset == "video_face",
              "in-app local video face staged; no network, no early write")
        model.finishStudioReview(review,apply:false)
        model.finishStudioReview(review,apply:true)
        check(!model.history.canUndo && model.project == p,"discard/replay blocked")
        await model.sendChat(line)
        guard let stale = model.pendingStudioReview else { check(false,"retry failed"); return }
        model.revision += 1
        model.finishStudioReview(stale,apply:true)
        check(model.project == p && !model.history.canUndo,"revision guard")
        await model.sendChat(line)
        guard let current = model.pendingStudioReview else { check(false,"new pass"); return }
        model.finishStudioReview(current,apply:true)
        let output = model.project
        let clip = output.actionList.last
        check(output == current.proposed && clip?.name == "独白" && output.actionInstanceList.last?.start == 0.5,
              "real action + placement committed")
        guard let h = route.head, let e = p.layer(route.eyes), let m = p.layer(route.mouth) else {
            check(false,"fixture needs normal robot rig"); return
        }
        for i in 0..<9 {
            let t = 0.5+p.frameClock.seconds(i), pose = Pose(project:output,time:t)
            let mouthIndex = [3,4,7].contains(i) ? route.mouthWide : [5,6].contains(i) ? route.mouthSmile : route.mouthClosed
            check(pose.activeChild[e.id] == e.childIDs[[1,2].contains(i) ? route.eyeClosed : route.eyeOpen],"face eyelid \(i)")
            check(pose.activeChild[m.id] == m.childIDs[mouthIndex],"face mouth \(i)")
            check(nearly(clip?.bones[h]?.rotation.value(at:p.frameClock.seconds(i)) ?? -100,Double(i)*2),"face roll \(i)")
        }
        check((clip?.layers[e.id]?.x.value(at:p.frameClock.seconds(7)) ?? 0) > 0,"measured horizontal gaze")
        let reopened = try ProjectFile.decode(JSONEncoder().encode(output))
        check(reopened == output && reopened.assets == original.assets,"reopen, no new source geometry on disk")
        model.undo()
        check(model.project == original && !model.history.canUndo,"single real undo")
        let manual = "视频转面捕：参考视频｜头=head｜平滑=0｜镜像"
        await model.generateAnimation(manual,inChat:false)
        guard let headOnly = model.pendingStudioReview else { check(false,"manual binding not staged"); return }
        check(headOnly.proposed.actionList.last?.bones[h]?.rotation.keys.count == 9 &&
              headOnly.proposed.actionList.last?.layers.isEmpty == true &&
              nearly(headOnly.proposed.actionList.last?.bones[h]?.rotation.keys.last?.value ?? 0,-16),"manual target and mirror")
        model.finishStudioReview(headOnly,apply:false)
        model.selection = .layer(source)
        let rig = "视频面捕｜网格=绘本头像｜隐藏参考｜平滑=0"
        await model.sendChat(rig)
        guard let proposed = model.pendingStudioReview, let mesh = proposed.proposed.layer(target)?.warpCage else {
            check(false,"portrait rig not proposed: \(model.chatMessages.last?.text ?? "-")"); return
        }
        model.finishStudioReview(proposed,apply:true)
        let attached = model.project
        check(mesh.rest.count == 63 && mesh.triangles.count == 96*3 && Set(mesh.bones.compactMap{$0}).count == 9,
              "template has 96 editable triangles and eight pin parents plus head")
        check(attached.bones.count == original.bones.count+14 &&
              attached.bones.filter{$0.tags.contains("face-rig:pin") && $0.smartChannels != nil}.count == 8 &&
              attached.actionList.last?.bones.count == 6,"all dials and pins are real project elements")
        let restored = try ProjectFile.decode(JSONEncoder().encode(attached))
        check(restored == attached,"reopen rig and take")
        for i in 0...16 {
            let t = 0.5 + Double(i)/48.0
            let pose = Pose(project:restored,time:t)
            let field = try WarpCageField(mesh,pose:pose)
            for v in [23,25,30,32,44,45,46,52] {
                let point = field.apply(mesh.rest[v])
                check((field.inverse(point)?.distance(to:mesh.rest[v]) ?? 1000) < 0.0001,"triangle forward/inverse \(v) at \(i)")
            }
            if i == 2 {
                check(field.apply(mesh.rest[23]).distance(to:field.apply(mesh.rest[30])) < 7,
                      "blink actually closes lid spacing")
            }
            if i == 8 {
                let jaw = field.apply(mesh.rest[45]), reference = field.apply(mesh.rest[38])
                check(jaw.distance(to:reference) > 35,"jaw actually opens mesh")
            }
        }
        if let evidence = ProcessInfo.processInfo.environment["VIDEO_FACE_EVIDENCE"] {
            let folder = URL(fileURLWithPath:evidence,isDirectory:true)
            try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true)
            try ProjectPack.save(restored,audioURL:nil,to:folder.appendingPathComponent("FaceRig.animuse-pack"))
            try HTMExport.encode(project:restored,audio:nil,options:.init(fps:24))
                .write(to:folder.appendingPathComponent("FaceRig.html"),atomically:true,encoding:.utf8)
        }
        model.undo()
        check(model.project == original && model.lookupCount == 0,"undo removes all generated rig components")
        let cancelled = Task.detached {
            try VideoFace.recording(p,source:source,route:route,detector:{ _,i in
                if i == 2 { withUnsafeCurrentTask { $0?.cancel() } }
                if i > 2 { throw VideoFace.Issue.source }
                return [faceFixture(i)]
            })
        }
        do { _ = try await cancelled.value; check(false,"cancelled analysis must not return") }
        catch { check(error is CancellationError,"cancelled video path") }
        let newFailures = failures.count-before
        print("VIDEO FACE \(total-first-newFailures)/\(total-first) · fixture detector only, real editor actions and mesh poses")
    }
}
