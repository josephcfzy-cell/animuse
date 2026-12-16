import Foundation

extension FilmAgentTests {
    static func referenceWalkChecks() async throws {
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
        let original = source

        func brief(_ side:String) -> String {
            "剧情成片：6秒，【暮色竹林】固定机位附图人物向\(side)侧身走。行走接切，附图人物继续向\(side)侧身走，镜头横移。固定机位附图人物回望。"
        }
        func run(_ story:String,source:Project,export:Bool = false) async throws -> AppModel {
            guard let input = DirectorRequest.agentFilmBrief("Agent："+story) else { throw DirectionFailure("missing Agent route") }
            let vm = AppModel()
            vm.plannerKind = FilmAgentStory.requiresOffline(input) ? .cloud : .builtin
            if export, let dir = ProcessInfo.processInfo.environment["ANIMUSE_REFERENCE_WALK_EXPORT"] {
                vm.outputFolder = URL(fileURLWithPath:dir,isDirectory:true)
            }
            FilmFixture.reset(); MiMoOfflineProtocol.reset()
            await vm.runConversationFilm(.init(brief:input),assets:.init(source:source,actorIDs:[image.id]),protocolClass:FilmFixture.self)
            check(FilmFixture.calls.isEmpty && MiMoOfflineProtocol.calls == 0,"the data/portrait never leave local Agent input")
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
