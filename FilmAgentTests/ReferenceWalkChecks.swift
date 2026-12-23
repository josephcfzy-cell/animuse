import Foundation

extension FilmAgentTests {
    private static func referenceWalkFixture() throws -> (source:Project,front:Project,image:Layer,asset:Asset) {
        let repo = URL(fileURLWithPath:"FilmAgentTests/fixtures/reference-walk",isDirectory:true)
        let sample = try Data(contentsOf:repo.appendingPathComponent("profile.png"))
        let matte = try Data(contentsOf:repo.appendingPathComponent("profile.alpha"))
        let points:[FilmReferenceRig.Joint:(Double,Double)] = [
            .nose:(66,35),.leftEar:(45,33),.neck:(49,47),
            .leftShoulder:(48,52),.rightShoulder:(57,51),.leftElbow:(34,65),.rightElbow:(72,65),
            .leftWrist:(28,84),.rightWrist:(81,58),.leftHip:(49,87),.rightHip:(57,86),
            .leftKnee:(37,112),.rightKnee:(62,113),.leftAnkle:(30,139),.rightAnkle:(69,139)
        ]
        let mask = ImageMask(width:104,height:152,alpha:[UInt8](matte))
        let input = points.mapValues { FilmReferenceRig.Point(x:$0.0/104,y:$0.1/152,confidence:0.92) }
        guard let plan = FilmReferenceRig.plan(mask:mask,points:input,faceYaw:1.01) else {
            throw DirectionFailure("fixture failed detector contract")
        }
        check(plan.facing == 1 && FilmReferenceRig.plan(mask:mask,points:input,faceYaw:0.2) == nil,"profile yes; frontal image no")
        var source = Project(name:"local-reference")
        let asset = Asset(name:"secret-actor-photo.png",pngBase64:sample.base64EncodedString())
        source.assets = [asset]
        let rect = Rect(center:Vec2(390,360),size:Vec2(104,152)*2)
        let image = Layer(name:"本机试验素材",kind:.image,assetID:asset.id,pivot:rect.center,bounds:rect)
        source.layers = [image]
        let front = source
        try FilmReferenceRig.bind(plan,to:image.id,in:&source)
        return (source,front,image,asset)
    }

    static func referenceWalkChecks() async throws {
        let (source,front,image,asset) = try referenceWalkFixture()
        let original = source

        func brief(_ side:String) -> String {
            "剧情成片：6秒，【暮色竹林】固定机位附图人物向\(side)侧身走。行走接切，附图人物继续向\(side)侧身走，镜头横移。固定机位附图人物回望。"
        }
        func run(_ story:String,source:Project,export:Bool = false) async throws -> AppModel {
            guard let input = DirectorRequest.agentFilmBrief("Agent："+story) else { throw DirectionFailure("missing Agent route") }
            let vm = AppModel()
            // The on-device reference-walk route was removed upstream
            // (5c10e5e); the staged portrait is still never uploaded — only
            // the storyboard and scenery turns run through the interceptor.
            vm.plannerKind = .cloud
            vm.cloudBaseURL = "https://example.invalid/board-fixture/v1"
            let plan = try FilmAgentStory.VoicePlan.parse(input)
            FilmFixture.reset(boards:[try StockStory.script(StockStory.directedStory(plan),actorIDs:[image.id],hasBackdrop:false).board])
            MiMoOfflineProtocol.reset()
            if export, let dir = ProcessInfo.processInfo.environment["ANIMUSE_REFERENCE_WALK_EXPORT"] {
                vm.outputFolder = URL(fileURLWithPath:dir,isDirectory:true)
            }
            await vm.runConversationFilm(.init(brief:input),assets:.init(source:source,actorIDs:[image.id]),protocolClass:FilmFixture.self)
            // board + review + one scenery turn; the staged actor needs no
            // drawing. A portrait that cannot walk the cut is refused before
            // any turn.
            check((vm.commits == 1 ? FilmFixture.calls.count == 3 : [0,3].contains(FilmFixture.calls.count)) &&
                  MiMoOfflineProtocol.calls == 0 && FilmFixture.calls.allSatisfy { !$0.contains("secret") },
                  "the portrait never leaves local Agent input (commits \(vm.commits) calls \(FilmFixture.calls.count) failure \(String(describing: vm.filmAgent.failure))): \(vm.notes) \(vm.filmAgent.steps)")
            return vm
        }
        let right = try await run(brief("右"),source:source,export:true)
        let left = try await run(brief("左"),source:source)
        let plain = try await run(brief("右").replacingOccurrences(of:"行走接切，",with:""),source:source)
        check(source == original && plain.commits == 1,"the selected original project remains unchanged")
        var results = [[String:Double]]()
        for (j,vm) in [right,left].enumerated() {
            check(vm.commits == 1 && (vm.outputFolder == nil || vm.filmAgent.outputURL != nil && vm.filmAgent.failure == nil),
                  "actual Agent installs verified dual-sole avatar: \(vm.notes), \(vm.filmAgent.steps)")
            let saved = vm.project, home = ProjectStore.audioDirectory
            let pack = home.appendingPathComponent("reference-walk-\(j).animuse-pack")
            try ProjectPack.save(saved,audioURL:home.appendingPathComponent(saved.audio!.fileName),to:pack,sourceDirectory:home)
            let p = try ProjectPack.loadSources(Data(contentsOf:pack)).project
            let skin = p.layers.first { $0.kind == .image && $0.boundBoneIDs.count == 15 }!
            let actor = p.layer(skin.parentID!)!
            let motion = FilmReferenceRig.Motion(skin,in:p,pose:Pose(project:p,time:0))!
            func weights(_ l:Layer,_ owner:Project) -> [Int:[String:Double]] {
                (l.weightOverrides ?? [:]).mapValues { row in
                    Dictionary(uniqueKeysWithValues:row.map { (owner.bone($0.key)!.tags[0],$0.value) })
                }
            }
            check(p == saved && p.assets.filter { $0.id == skin.assetID }.first?.pngBase64 == asset.pngBase64 &&
                  weights(skin,p) == weights(source.layers[0],source) &&
                  p.layers.filter { $0.kind == .image }.count == 1 &&
                  p.bones.count == 15 && skin.bindingMode == .smooth,
                  "source pixels, original assigned skin weights, editable bones and archive all survive")
            let cut = Int((p.markersList[1].time*24).rounded())
            let stop = Int((p.markersList[2].time*24).rounded())
            var before = [Vec2](), textBefore = [Vec2](), support = [0,0], aerial = [0,0]
            var x = [Double](), feet = [[Vec2]](), maxSkin = 0.0, maxTextureDrift = 0.0, maxBoneDrift = 0.0
            let sign:Double = j == 0 ? 1 : -1
            for f in 0..<stop {
                let pose = Pose(project:p,time:p.frameClock.seconds(f))
                let m = pose.layerTransform[skin.id]!, h = p.bones[motion.head!]
                let neck = m.apply(pose.boneHead(h)), nose = m.apply(pose.boneTail(h))
                check(sign*(nose.x-neck.x) > 28,"actual original side profile faces correct way")
                x.append(pose.layerTransform[actor.id]!.apply(actor.pivot).x)
                let now = motion.legs.map { m.apply(pose.boneHead(p.bones[$0.sole])) }
                let grid = try CurverImageGrid(layer:skin,pose:pose)
                let tex = motion.legs.map { m.apply(texture($0.contact,grid)) }
                feet.append(tex)
                let ground = 869.0
                check(abs(now.map(\.y).max()!-ground) < 0.005,"both frame lattice and pose agree on support height")
                for i in now.indices {
                    let miss = now[i].distance(to:tex[i])
                    maxSkin = max(maxSkin,miss)
                    check(miss < 2.0,"real mesh samples close to sole marker: \(miss)")
                    if tex[i].y < ground-5 { aerial[i] += 1 }
                }
                if f > 0 {
                    check(sign*(x[f]-x[f-1]) > 0,"single continuous trajectory never resets")
                    var common = 0
                    for i in now.indices where abs(now[i].y-ground) < 1e-6 && abs(before[i].y-ground) < 1e-6 {
                        common += 1; support[i] += 1
                        let drift = now[i].distance(to:before[i]), textureDrift = tex[i].distance(to:textBefore[i])
                        maxBoneDrift = max(maxBoneDrift,drift); maxTextureDrift = max(maxTextureDrift,textureDrift)
                        check(drift < 1e-6 && textureDrift < 0.75,"native bone support AND real texture stay pinned: \(drift), \(textureDrift)")
                    }
                    if f == cut { check(common > 0 && abs(x[f]-x[f-1]) > 2,"both pose and visible texture move correctly over seam") }
                }
                before = now; textBefore = tex
            }
            check(support.allSatisfy { $0 > 20 } && aerial.allSatisfy { $0 > 12 },
                  "each deformed foot plants and lifts, not a rigid slide: \(support), \(aerial)")
            if j == 0, let folder = ProcessInfo.processInfo.environment["ANIMUSE_REFERENCE_WALK_EXPORT"] {
                let target = URL(fileURLWithPath:folder,isDirectory:true).appendingPathComponent("walk-witness.json")
                let result:[[String:Double]] = (cut-4...cut+4).flatMap { f in
                    let pose = Pose(project:p,time:p.frameClock.seconds(f)), m = pose.layerTransform[skin.id]!
                    let h = p.bones[motion.head!], neck = m.apply(pose.boneHead(h)), nose = m.apply(pose.boneTail(h))
                    return [0,1].map { l in
                        let leg = motion.legs[l]
                        let need = leg.contact - Vec2(0,8)
                        let mesh = try! CurverImageGrid(layer:skin,pose:pose)
                        let point = m.apply(texture(need,mesh))
                        let contact = m.apply(texture(leg.contact,mesh))
                        let b = skin.bounds
                        let eye = m.apply(texture(Vec2(b.minX+54*b.width/104,b.minY+27*b.height/152),mesh))
                        return ["frame":Double(f),"foot":Double(l),"x":point.x,"y":point.y,
                                "camX":pose.camera.center.x,"camY":pose.camera.center.y,"z":pose.camera.zoom,
                                "neckX":neck.x,"neckY":neck.y,"noseX":nose.x,"noseY":nose.y,
                                "eyeX":eye.x,"eyeY":eye.y,"soleX":contact.x,"soleY":contact.y]
                    }
                }
                try JSONEncoder().encode(result).write(to:target)
            }
            results.append(["cut":Double(cut),"skinMiss":maxSkin,"skinDrift":maxTextureDrift,"boneDrift":maxBoneDrift])
        }
        func equal(_ a:Track,_ b:Track) -> Bool {
            a.keys.map(\.time) == b.keys.map(\.time) && a.keys.map(\.value) == b.keys.map(\.value) &&
                a.keys.map(\.easing) == b.keys.map(\.easing)
        }
        let p = right.project, q = plain.project
        check(p.markersList.map(\.time) == q.markersList.map(\.time) && equal(p.camera.x,q.camera.x) &&
              equal(p.camera.y,q.camera.y) && equal(p.camera.zoom,q.camera.zoom),"picture cuts and authored lens unchanged")
        var changed = source
        changed.bones[3].anim.rotation.setKey(time:0.5,value:30)
        for rejected in [front,changed] {
            let vm = try await run(brief("右"),source:rejected)
            check(vm.commits == 0 && vm.filmAgent.failure?.contains("附件尚未确认") == true,
                  "raw/frontal and already-keyed branch fail without changing a source")
        }
        var fakeContact = source
        let pelvis = fakeContact.bones[0].id
        fakeContact.layers[0].weightOverrides = fakeContact.layers[0].weightOverrides!.mapValues { _ in [pelvis:1.0] }
        let brokenSkin = try await run(brief("右"),source:fakeContact)
        check(brokenSkin.commits == 0 && brokenSkin.filmAgent.failure?.contains("纹理未可靠绑定") == true,
              "perfect named bone positions are not accepted when original pixels no longer follow the sole")
        let dark = try await run(brief("右").replacingOccurrences(of:"镜头横移",with:"附图人物特写"),source:source)
        check(dark.commits == 0 && dark.filmAgent.failure?.contains("裁掉附件") == true,"unsafe authored lens refused, not widened")
        print("PASS verified uploaded profile walking · \(results)")
    }

    static func referenceFootstepChecks() async throws {
        let (source,unbound,image,asset) = try referenceWalkFixture()
        let target = ProcessInfo.processInfo.environment["ANIMUSE_REFERENCE_FOOTSTEP_EXPORT"].map {
            URL(fileURLWithPath:$0,isDirectory:true)
        }
        let home = ProjectStore.audioDirectory
        func plot(_ direction:String,foley:Bool) -> String {
            let option = foley ? "脚步拟音，" : ""
            return "剧情成片：8秒，\(option)对白优先混音，【暮色竹林】固定机位附图人物向\(direction)侧身走。行走接切，附图人物继续向\(direction)侧身走，镜头横移。固定机位附图人物回望。【灯塔湾】旁白说：“听见了”。"
        }
        func run(_ text:String,source:Project,ids:[UUID],output:URL? = nil) async throws -> AppModel {
            guard let brief = DirectorRequest.agentFilmBrief("Agent："+text) else { throw DirectionFailure("missing Agent route") }
            let vm = AppModel()
            vm.plannerKind = .cloud
            vm.cloudBaseURL = "https://example.invalid/board-fixture/v1"
            vm.outputFolder = output
            let plan = try FilmAgentStory.VoicePlan.parse(brief)
            FilmFixture.reset(boards:[try StockStory.script(StockStory.directedStory(plan),actorIDs:ids,hasBackdrop:false).board])
            MiMoOfflineProtocol.reset()
            await vm.runConversationFilm(.init(brief:brief),assets:.init(source:source,actorIDs:ids),protocolClass:FilmFixture.self)
            return vm
        }
        FilmFixture.reset(); MiMoOfflineProtocol.reset()
        let story = plot("右",foley:true)
        let right = try await run(story,source:source,ids:[image.id],output:target)
        guard right.commits == 1, let mix = right.project.audioArrangement, let master = right.project.audio else {
            throw DirectionFailure("reference Foley route failed: \(right.notes) \(right.filmAgent.steps)")
        }
        let control = try await run(plot("右",foley:false),source:source,ids:[image.id])
        let left = try await run(plot("左",foley:true),source:source,ids:[image.id])
        guard let ordinary = control.project.audioArrangement,
              let other = left.project.audioArrangement, let otherBus = other.busList.last,
              control.commits == 1, left.commits == 1 else {
            throw DirectionFailure("control or mirrored entry failed: \(control.notes) \(left.notes)")
        }
        // board + review + two scenery turns (暮色竹林, 灯塔湾); the staged
        // actor needs no drawing, and its photo never appears in a request.
        check(FilmFixture.calls.count == 4 && FilmFixture.calls.allSatisfy { !$0.contains("secret") } &&
              MiMoOfflineProtocol.calls == 0 &&
              (target == nil || (right.filmAgent.outputURL != nil && right.filmAgent.failure == nil)),
              "real Agent imports calibrated local portrait without sending it to a configured cloud (calls \(FilmFixture.calls.count)): \(right.filmAgent.steps)")
        let p = right.project
        let pack = home.appendingPathComponent("refstep-reopened.animuse-pack")
        try ProjectPack.save(p,audioURL:home.appendingPathComponent(master.fileName),to:pack,sourceDirectory:home)
        let reopened = try ProjectPack.loadSources(Data(contentsOf:pack))
        let imported = p.layers.first(where:{ $0.kind == .image && $0.boundBoneIDs.count == 15 })!
        let rig = FilmReferenceRig.Motion(imported,in:p,pose:Pose(project:p,time:0))!
        let bus = mix.busList.last!
        let foley = mix.fileClips.filter{ $0.busID == bus.id }
        func weightMap(_ skin:Layer,_ p:Project) -> [Int:[String:Double]] {
            (skin.weightOverrides ?? [:]).mapValues { weights in
                Dictionary(uniqueKeysWithValues:weights.map { (p.bone($0.key)!.tags[0],$0.value) })
            }
        }
        check(reopened.project == p && mix.isPublished(in:p) && mix.busList.map(\.name) == ["对白","配乐","环境","拟音"] &&
              reopened.sources.count == foley.count+1 && p.bones.count == 15 &&
              p.assets.first(where:{ $0.id == imported.assetID })?.pngBase64 == asset.pngBase64 &&
              weightMap(imported,p) == weightMap(source.layers[0],source) &&
              mix.busList.dropLast().map(\.automation) == ordinary.busList.map(\.automation),
              "same source PNG, exact mesh weights, approved camera/voice automation and independent footsteps reopen")
        let markers = p.markersList.map { Int(($0.time*24).rounded()) }
        let cut = markers[1], last = markers[2]-1
        let alternate = other.fileClips.filter { $0.busID == otherBus.id }
        check(foley.count >= 5 && alternate.count >= 5 &&
              Set(foley.map(\.pan)) != Set(alternate.map(\.pan)),
              "the alternate direction is independently staged, not copied stereo placement")
        let lp = left.project, ls = lp.layers.first(where:{ $0.kind == .image && $0.boundBoneIDs.count == 15 })!
        let lr = FilmReferenceRig.Motion(ls,in:lp,pose:Pose(project:lp,time:0))!
        for clip in alternate {
            let pose = Pose(project:lp,time:clip.start), m = pose.layerTransform[ls.id]!
            let mesh = try CurverImageGrid(layer:ls,pose:pose)
            let leg = clip.source.displayName.contains("脚一") ? 0 : 1
            let point = m.apply(texture(lr.legs[leg].contact,mesh))
            let head = lp.bones[lr.head!]
            let eyeLine = m.apply(pose.boneTail(head)).x - m.apply(pose.boneHead(head)).x
            let expectedPan = (point.x-pose.camera.center.x)*pose.camera.zoom/960*0.68
            check(eyeLine < -20 && abs(point.y-869) <= 1e-6 && abs(clip.pan-expectedPan) < 1e-11,
                  "left-facing textured portrait also uses every exact planted sole with final camera pan")
        }
        var pts = [[Vec2]](), bones = [[Vec2]](), insides = [[Vec2]]()
        for f in 0...(last+1) {
            let pose = Pose(project:p,time:p.frameClock.seconds(f)), m = pose.layerTransform[imported.id]!
            let mesh = try CurverImageGrid(layer:imported,pose:pose)
            bones.append(rig.legs.map { m.apply(pose.boneHead(p.bones[$0.sole])) })
            pts.append(rig.legs.map { m.apply(texture($0.contact,mesh)) })
            insides.append(rig.legs.map { m.apply(texture($0.contact-Vec2(0,8),mesh)) })
        }
        var expected = [Int:[Int]](), peak = 0.0, maximumDrift = 0.0
        for frame in 1...last {
            for leg in 0..<2 {
                let planted = pts[frame][leg]
                let difference = planted.distance(to:bones[frame][leg])
                peak = max(peak,difference)
                let drift = planted.distance(to:pts[frame+1][leg])
                guard abs(planted.y-869) <= 1e-6, drift <= 1e-6, pts[frame-1][leg].y < 869-1e-6 else { continue }
                var maxLift = 0.0, i = frame-1
                while i >= 0 && pts[i][leg].y < 869-1e-6 {
                    maxLift = max(maxLift,869-pts[i][leg].y)
                    i -= 1
                }
                if maxLift >= 4 {
                    expected[frame,default:[]].append(leg)
                    maximumDrift = max(maximumDrift,drift)
                }
            }
        }
        check(expected.values.map(\.count).reduce(0,+) == foley.count &&
              peak <= 1e-6 && foley.contains(where:{ $0.start < Double(cut)/24 }) &&
              foley.contains(where:{ $0.start > Double(cut)/24 }),
              "each clip measures a real moving image sole, distinct from merely finding a named bone")
        var witness = [[String:Any]]()
        for (i,clip) in foley.enumerated() {
            let frame = Int((clip.start*24).rounded()), leg = clip.source.displayName.contains("脚一") ? 0 : 1
            let pose = Pose(project:p,time:p.frameClock.seconds(frame))
            let foot = pts[frame][leg], pad = insides[frame][leg]
            let z = pose.camera.zoom, cam = pose.camera.center
            let expectedPan = (foot.x-cam.x)*z/960*0.68
            check(expected[frame]?.contains(leg) == true && abs(clip.pan-expectedPan) < 1e-11 &&
                  abs(foot.y-869) <= 1e-6 && pts[frame-1][leg].y < 869-1e-6 && clip.playbackFrames == 7680,
                  "exact post-skin contact/subsequent support, native clip start, final camera and 160ms tail")
            let file = "Strike\(i).wav", data = reopened.sources[clip.source.fileName]!
            if let target { try data.write(to:target.appendingPathComponent(file)) }
            let next = Pose(project:p,time:p.frameClock.seconds(frame+1)).camera, nextPad = insides[frame+1][leg]
            witness.append(["frame":frame,"foot":leg,"x":960+(pad.x-cam.x)*z,"y":540+(pad.y-cam.y)*z,
                            "padNextX":960+(nextPad.x-next.center.x)*next.zoom,
                            "padNextY":540+(nextPad.y-next.center.y)*next.zoom,
                            "camX":cam.x,"camY":cam.y,"z":z,"nextCamX":next.center.x,"nextCamY":next.center.y,"nextZ":next.zoom,
                            "soleX":foot.x,"soleY":foot.y,"previousY":pts[frame-1][leg].y,"nextX":pts[frame+1][leg].x,
                            "nextY":pts[frame+1][leg].y,"pan":clip.pan,"gain":clip.gain,"file":file])
        }
        func render(_ mix:AudioArrangement) throws -> AudioMixEngine.Output {
            try AudioMixEngine.render(mix,duration:p.duration) { source,window,append in
                let mono = VoiceSamples.readWAV(home.appendingPathComponent(source.fileName),sampleRate:48_000)!
                try append(mono[window].flatMap{ [$0,$0] })
            }
        }
        var muted = mix
        try muted.editBus(.update(bus.id,.muted(true)))
        let original = try render(ordinary), mutedRender = try render(muted)
        check(original.samples == mutedRender.samples && original.scale == 1 &&
              p.markersList.map(\.time) == control.project.markersList.map(\.time) &&
              [p.camera.x,p.camera.y,p.camera.zoom].map{ $0.keys.map(\.value) } ==
              [control.project.camera.x,control.project.camera.y,control.project.camera.zoom].map{ $0.keys.map(\.value) },
              "all pre-existing PCM and original picture/camera survive muting the Foley bus")
        if let target {
            try original.write(to:target.appendingPathComponent("OriginalMix.wav"))
            try JSONSerialization.data(withJSONObject:witness,options:[.prettyPrinted,.sortedKeys])
                .write(to:target.appendingPathComponent("reference-footstep-witness.json"))
        }
        let voice = try FilmAgentStory.VoicePlan.parse(story)
        let spec = FilmFoleyRequest(FilmDialogueMix.directive(voice.story).story)
        let board = voice.paced(try StockStory.script(spec.story,actorIDs:[image.id],hasBackdrop:false).board)
        var cropped = p
        cropped.camera.x.setKey(time:foley[0].start,value:-2100,easing:.segmentStep)
        check((try? FilmFootstepFoley.plan(board,brief:spec.story,seconds:8,in:cropped)) == nil,
              "recheck final lens, rather than reuse a pre-reframe stereo position")
        var counterfeit = p
        let i = counterfeit.layerIndex(imported.id)!, hip = p.bones.first{ $0.tags.contains(FilmReferenceRig.tag+"hips") }!.id
        let feet = Set(rig.legs.map { p.bones[$0.foot].id })
        counterfeit.layers[i].weightOverrides = imported.weightOverrides?.mapValues { row in
            guard row.count == 1, let id = row.keys.first, feet.contains(id) else { return row }
            return [id:0.999995,hip:0.000005]
        }
        let failure = Result { try FilmFootstepFoley.plan(board,brief:spec.story,seconds:8,in:counterfeit) }
        if case .failure(let issue) = failure {
            check((issue as? DirectionFailure)?.message.contains("纹理未与校准接点") == true,
                  "reject subpixel changed skin even though calibrated bones remain correctly named and positioned")
        } else { check(false,"fake texture was allowed to drive sound") }
        for (data,ids) in [(unbound,[image.id]),(source,[image.id,UUID()])] {
            let blocked = try await run(story,source:data,ids:ids)
            check(blocked.commits == 0 && blocked.filmAgent.failure != nil && FilmFixture.calls.isEmpty,
                  "unbound image or multiple attachments are not treated as measured dual soles (commits \(blocked.commits) calls \(FilmFixture.calls.count) failure \(String(describing: blocked.filmAgent.failure)))")
        }
        print("PASS reference footstep Foley · \(foley.count) image contacts around F\(cut), authored geometry drift \(maximumDrift) px, greatest mesh-to-sole discrepancy \(peak) px, \(original.frames) restored PCM samples")
    }

    /// Independently evaluate the textured triangle at the original opaque
    /// point; do not substitute the similarly named sole bone.
    private static func texture(_ point:Vec2,_ g:CurverImageGrid) -> Vec2 {
        let uf = (point.x-g.bounds.minX)/g.bounds.width*Double(g.columns)
        let vf = (point.y-g.bounds.minY)/g.bounds.height*Double(g.rows)
        let x = min(g.columns-1,max(0,Int(uf))), y = min(g.rows-1,max(0,Int(vf)))
        let u = uf-Double(x), v = vf-Double(y), stride = g.columns+1, i = y*stride+x
        if u+v <= 1 {
            return g.vertices[i]*(1-u-v)+g.vertices[i+1]*u+g.vertices[i+stride]*v
        }
        return g.vertices[i+1]*(1-v)+g.vertices[i+stride]*(1-u)+g.vertices[i+stride+1]*(u+v-1)
    }
}
