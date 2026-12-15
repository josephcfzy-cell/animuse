import Foundation

extension ChatAttachmentChecks {
    @MainActor static func profile(_ root:URL) async throws -> Int {
        let profileVM = AppModel()
        func url(_ name:String) -> URL { root.appendingPathComponent(name) }
        var checks = 0
        func check(_ ok:Bool,_ message:String,line:Int = #line) {
            guard ok else {
                FileHandle.standardError.write(Data("Profile check \(line): \(message) · \(profileVM.note)\n".utf8))
                exit(1)
            }
            checks += 1
        }
        let profilePath = url("profile.png")
        let profileData = try Data(contentsOf:profilePath)
        let matte = try Data(contentsOf:url("profile.alpha"))
        let w = 104, h = 152
        let mask = ImageMask(width:w,height:h,alpha:[UInt8](matte))
        let coordinates:[FilmReferenceRig.Joint:(Int,Int)] = [
            .nose:(66,35),.leftEar:(45,33),.neck:(49,47),
            .leftShoulder:(48,52),.rightShoulder:(57,51),.leftElbow:(34,65),.rightElbow:(72,65),
            .leftWrist:(28,84),.rightWrist:(81,58),.leftHip:(49,87),.rightHip:(57,86),
            .leftKnee:(37,112),.rightKnee:(62,113),.leftAnkle:(30,139),.rightAnkle:(69,139)
        ]
        let points = coordinates.mapValues { FilmReferenceRig.Point(x:Double($0.0)/Double(w),y:Double($0.1)/Double(h),confidence:0.92) }
        guard let observed = FilmReferenceRig.plan(mask:mask,points:points,faceYaw:1.01) else {
            fatalError("synthetic proper profile refused")
        }
        check(observed.facing == 1 && observed.legs.count == 2 && observed.arms.count == 2,"profile admission is anatomical")
        check(FilmReferenceRig.plan(mask:mask,points:points,faceYaw:0.20) == nil,"frontal yaw fails closed")
        var kneesMissing = points
        kneesMissing[.rightKnee] = nil
        check(FilmReferenceRig.plan(mask:mask,points:kneesMissing,faceYaw:1.01) == nil,"missing knee is not manufactured")
        var low = points
        low[.leftAnkle] = .init(x:points[.leftAnkle]!.x,y:points[.leftAnkle]!.y,confidence:0.31)
        check(FilmReferenceRig.plan(mask:mask,points:low,faceYaw:1.01) == nil,"low-confidence ankle fails closed")
        let opaque = ImageMask(width:w,height:h,alpha:Array(repeating:255,count:w*h))
        check(FilmReferenceRig.plan(mask:opaque,points:points,faceYaw:1.01) == nil,"opaque scene is not a cut-out")
        var twoSubjects = mask.alpha
        for y in 17..<31 { for x in 4..<20 { twoSubjects[y*w+x] = 255 } }
        check(FilmReferenceRig.plan(mask:.init(width:w,height:h,alpha:twoSubjects),points:points,faceYaw:1.01) == nil,
              "multiple silhouettes are not silently cropped")
        var turned = points
        turned[.leftShoulder] = .init(x:31.0/Double(w),y:65.0/Double(h),confidence:0.92)
        turned[.rightShoulder] = .init(x:72.0/Double(w),y:65.0/Double(h),confidence:0.92)
        check(FilmReferenceRig.plan(mask:mask,points:turned,faceYaw:1.01) == nil,"turned head alone is not a sideways body")

        var importer = ChatAttachmentImporter.apple
        let exact = profileData.base64EncodedString()
        importer.profile = { frame in
            guard frame.pngBase64 == exact else { return nil }
            return FilmReferenceRig.plan(mask:mask,points:points,faceYaw:1.01)
        }
        let profileDraft = ChatAttachmentDraft(importer:importer)
        func pick(_ file:URL) async {
            profileDraft.files([file],sequence:false,epoch:profileVM.documentEpoch,vm:profileVM)
            while profileDraft.isBusy { await Task.yield() }
        }
        await pick(url("secret-hero.png"))
        let frontSource = profileVM.project
        let sideways = "制作一段6秒动画短片，让附图人物侧面向左走，静音"
        check(try ChatAttachment.filmInputs(profileDraft.items,prompt:sideways).first?.role == .actor,
              "a clear one-sentence reference request assigns the sole attached photo as actor")
        check(try ChatAttachment.filmInputs(profileDraft.items,prompt:"不要让附图人物侧面向左走").first?.role == .background,
              "do not assign a negated motion as a film actor")
        profileVM.chatDraft = sideways
        check(await profileDraft.submit(sideways,to:profileVM) && profileVM.project == frontSource &&
              profileVM.films.isEmpty && !profileDraft.isEmpty &&
              profileVM.note.contains("未生成假侧面走路"),
              "sideways request refuses to export a flat/front-facing fallback")
        profileDraft.reset()
        await pick(profilePath)
        profileVM.chatDraft = sideways
        check(await profileDraft.submit(sideways,to:profileVM) && profileDraft.isEmpty && profileVM.films.count == 1,
              "actual composer sends an accepted reference through local director")
        let rigged = profileVM.project
        guard let image = rigged.layers.first(where: { $0.kind == .image && $0.boundBoneIDs.count >= 11 }),
              let group = image.parentID.flatMap({ rigged.layer($0) }),
              let motion = FilmReferenceRig.Motion(image,in:rigged,pose:Pose(project:rigged,time:0)) else {
            fatalError("missing editable native reference")
        }
        check(rigged.assets.contains { $0.id == image.assetID && $0.pngBase64 == exact },
              "no repaint or angle conversion: saved asset is the uploaded image")
        check(image.weightOverrides?.count ?? 0 > 45 && image.bindingMode == .smooth && motion.arms.count == 2,
              "real weighted film character, not one rigid photo")
        check(group.anim.scaleX.value(at:0) < 0 && group.anim.x.value(at:1) < group.anim.x.value(at:0),
              "a confirmed right profile reflects to face actual leftward travel")
        let reopen = try ProjectFile.decode(JSONEncoder().encode(rigged))
        check(reopen == rigged,"profile rig, weights and timeline reopen exactly")
        let a = Pose(project:rigged,time:0.4), b = Pose(project:rigged,time:0.95)
        let meshA = try CurverImageGrid(layer:image,pose:a), meshB = try CurverImageGrid(layer:image,pose:b)
        check(meshA.source == meshB.source &&
              zip(meshA.vertices,meshB.vertices).filter { $0.distance(to:$1) > 4 }.count >= 35,
              "native texture mesh deforms across frames independently of layer translation")
        var ankleSamples = [[Vec2]]()
        for frame in 0..<41 {
            let time = rigged.frameClock.seconds(frame)
            let pose = Pose(project:rigged,time:time)
            guard let m = pose.layerTransform[image.id] else { fatalError("missing film transform") }
            let samples = motion.legs.map { m.apply(pose.boneHead(rigged.bones[$0.sole])) }
            ankleSamples.append(samples)
            check(abs((samples.map(\.y).max() ?? 0)-869) < 0.001,"real standing bone contact aligns to the stage at f\(frame)")
        }
        var groundedPairs = 0, worstSlide = 0.0, minLift = 0.0
        for frame in 8..<32 {
            for leg in 0..<2 {
                let first = ankleSamples[frame][leg], next = ankleSamples[frame+1][leg]
                if abs(first.y-869) < 0.001 && abs(next.y-869) < 0.001 {
                    let slide = abs(next.x-first.x)
                    // The sample spanning stance->swing may include the
                    // beginning of the next phase. Count perfect interior
                    // support separately from those transitions.
                    if slide < 0.2 { groundedPairs += 1 }
                    worstSlide = max(worstSlide, slide)
                }
                minLift = max(minLift,869-first.y)
            }
        }
        check(groundedPairs >= 15 && worstSlide < 0.25 && minLift > 7,"alternating planted feet in the interior travel loop")
        check(profileVM.chatMessages.allSatisfy { message in
            !message.text.contains("profile.png") && !message.text.contains(root.path) && !message.text.contains(exact)
        },"detector metadata and source bytes stay out of conversation")
        try HTMExport.encode(project:rigged,audio:nil,options:.init(fps:24))
            .write(to:url("Profile.html"),atomically:true,encoding:.utf8)
        try JSONEncoder().encode(rigged).write(to:url("Profile.json"))
        print("Profile \(checks) checks: \(rigged.bones.count) editable bones, \(groundedPairs) planted pairs, max \(worstSlide) px support drift, max \(minLift) px swing")
        return checks
    }
}
