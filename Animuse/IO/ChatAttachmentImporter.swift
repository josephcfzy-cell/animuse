import Foundation

/// No URL is supplied by a language model. Decoders see either owned bytes
/// or an app-generated file whose lifetime ends before the method returns.
struct ChatAttachmentImporter {
    typealias Frame = ImageSequence.Frame
    typealias Snapshot = PortableMediaFiles.Snapshot
    typealias Issue = ChatAttachment.Issue
    let still: (Data, String, Bool) throws -> Frame
    let movie: (URL, MovieRequest) async throws -> (frames:[Frame], duration:Double, truncated:Bool)
    let artwork: (ChatAttachment.Kind, Snapshot, Project, Double, String) throws -> (Project, UUID?, String)
    let audioLength: (URL) throws -> Double
    let voiceLevels: (URL, FrameClock, Double) throws -> [Int]
    let render: (AudioArrangement, Double) async throws -> (URL, AudioTrack)
    var profile: ((Frame) -> FilmReferenceRig.Plan?)? = nil

    /// The app-owned decoder measures the local track *before* extracting
    /// images. A short loop should not inherit the coarse sampling of a
    /// minute-long film. The shot allocation remains the director's job.
    struct MovieRequest {
        let clock: FrameClock
        let filmTicks: Int?
        private static let maximum = 90
        private let encodedBudget: Int

        init(clock:FrameClock, seconds:Int?, backgrounds:Int, remaining:Int = MediaIdentity.byteLimit) throws {
            guard (1...MediaIdentity.byteLimit).contains(remaining) else { throw Issue.decodedBudget }
            encodedBudget = remaining
            self.clock = clock
            guard let seconds else { filmTicks = nil; return }
            guard FilmAgentStory.storySeconds.contains(seconds),
                  clock == FrameClock(nominal:FilmAgentStory.frameRate) else { throw Issue.filmClock }
            guard (1...ChatAttachment.maximum).contains(backgrounds) else { throw Issue.plateCuts }
            filmTicks = (seconds * FilmAgentStory.frameRate + backgrounds - 1) / backgrounds
        }

        /// Also reject an over-budget cache during extraction, before
        /// allocating base64 for frames the basket cannot accept.
        func checkEncodedBytes(_ count:Int) throws {
            guard (1...encodedBudget).contains(count) else { throw Issue.decodedBudget }
        }

        func sampling(duration:Double) throws -> (hold:Int, limit:Int, loopTicks:Int?, cut:Bool) {
            guard let source = clock.count(seconds:duration) else { throw Issue.decode }
            // A direct canvas import (including a tracking plate) keeps its
            // existing two-tick hold and exact rational project rate.
            guard let filmTicks else { return (2,Self.maximum,nil,false) }
            let ticks = min(source,filmTicks)
            let hold = (ticks + Self.maximum - 1) / Self.maximum
            return (hold,(ticks + hold - 1) / hold,ticks,source > filmTicks)
        }
    }

    /// No external name is used in an assistant message or generated layer.
    private func name(_ stem: String, in p: Project) -> String {
        let taken = Set(p.layers.map(\.name))
        var i = 1
        while taken.contains(stem + " \(i)") { i += 1 }
        return stem + " \(i)"
    }

    func stage(_ items: [ChatAttachment], project: Project, time: Double,
               filmSeconds: Int?, audioDirectory: URL) async throws -> ChatAttachmentStage {
        try ChatAttachment.validate(items)
        try Task.checkCancellation()
        let film = filmSeconds != nil
        let state = ChatAttachmentStage(film ? Project(name:"对话素材") : project)
        if let seconds = filmSeconds {
            guard FilmAgentStory.storySeconds.contains(seconds) else { throw Issue.filmClock }
            guard items.filter({ $0.role == .actor }).count <= 3 else { throw Issue.roles }
            var source = state.project
            source.canvasWidth = 1920; source.canvasHeight = 1080
            source.fps = FilmAgentStory.frameRate; source.duration = Double(seconds)
            state.replace(source)
        }
        let count = items.filter { $0.role == .background }.count
        var budget = MediaIdentity.byteLimit
        var audio = [AudioTrack]()
        var speech: URL?
        if items.contains(where:{ $0.role == .voice }) {
            // Never overwrite a linked or ambiguous take. Energy levels
            // come from the explicitly chosen stem, not the whole mix.
            let mouths = project.layers.filter { $0.kind == .switchLayer && $0.tags.contains("mouth") }
            guard !film, mouths.count == 1, let mouth = mouths.first, mouth.mediaSamples == nil,
                  mouth.meshStage == nil, !project.linkedSceneList.contains(where:{ $0.layers.values.contains(mouth.id) })
            else { throw Issue.voice }
        }
        func account(_ size: Int) throws {
            guard size > 0 else { throw Issue.decode }
            guard size <= budget else { throw Issue.decodedBudget }
            budget -= size
        }
        for item in items {
            try Task.checkCancellation()
            let p = state.project
            if let art=item.studio {
                try account(item.byteCount);try state.stageArt(art,film:film,name:name("分层原画",in:p));continue
            }
            guard let input = item.inputs.first else { throw Issue.decode }
            let label = name("对话" + item.title,in:p)
            if item.opensDocument && film { throw Issue.document }
            switch item.kind {
            case .switchTable: throw Issue.switchTable
            case .project:
                // Decode metadata only. ChatAttachmentDraft requires explicit
                // consent before associating any local audio references.
                let copy = try ProjectFile.decode(input.bytes)
                if let master = copy.audio, !ProjectFile.isFileName(master.fileName) { throw Issue.audio }
                state.replace(copy)
            case .pack:
                let pack = try ProjectPack.stageAudio(input.bytes,in:audioDirectory)
                for url in pack.files { state.own(url) }
                if let master = pack.project.audio,
                   !pack.files.contains(where:{ $0.lastPathComponent == master.fileName }) { throw Issue.audio }
                state.replace(pack.project)
            case .audio:
                let file = audioDirectory.appendingPathComponent("input-" + UUID().uuidString + "." + input.suffix)
                try input.bytes.write(to:file,options:.withoutOverwriting)
                state.own(file)
                if item.role == .voice { speech = file }
                let duration = try audioLength(file)
                guard duration > 0, duration <= AudioArrangement.maximumSourceDuration else { throw Issue.audio }
                var track = AudioTrack(fileName:file.lastPathComponent, displayName:"对话音频 \(audio.count+1)",duration:duration)
                track.externalMedia = input.stamp
                audio.append(track)
            case .photo, .sequence:
                var frames = [Frame]()
                for (i,file) in item.inputs.enumerated() {
                    try Task.checkCancellation()
                    let image = try still(file.bytes,"图片 \(i+1)",item.role == .actor)
                    try account(image.pngBase64.utf8.count)
                    frames.append(image)
                }
                let stamps = item.role == .actor ? [] : item.inputs.map(\.stamp)
                let plate = ChatPlate(frames:frames,stamps:stamps,movie:false,hold:2)
                try state.stage(plate,film:film,role:item.role,name:label)
                if film, item.role == .actor, let id = state.focus, let image = frames.first {
                    try Task.checkCancellation()
                    state.prepareFilmActor(profile?(image),id:id)
                }
                #if canImport(UIKit) && !ANIMUSE_CONTROLLER_HOST
                if !film, item.role == .actor, let id = state.focus, let image = frames.first {
                    Self.bindSingleSubject(image,id:id,stage:state)
                }
                #endif
            case .movie:
                let cache = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + "." + input.suffix)
                try input.bytes.write(to:cache,options:.withoutOverwriting)
                defer { try? FileManager.default.removeItem(at:cache) }
                let request = try MovieRequest(clock:p.frameClock,seconds:filmSeconds,backgrounds:count,remaining:budget)
                let (frames,duration,truncated) = try await movie(cache,request)
                try Task.checkCancellation()
                let sample = try request.sampling(duration:duration)
                guard let first = frames.first, frames.count <= sample.limit,
                      !film || frames.count == sample.limit,
                      let width = Int(exactly:first.width), let height = Int(exactly:first.height),
                      (1...16384).contains(width), (1...16384).contains(height),
                      frames.allSatisfy({ $0.width == first.width && $0.height == first.height })
                else { throw Issue.decode }
                for frame in frames { try account(frame.pngBase64.utf8.count) }
                let plate = ChatPlate(frames:frames,stamps:[input.stamp],movie:true,hold:sample.hold,
                                      loopTicks:sample.loopTicks)
                try state.stage(plate,film:film,role:.background,name:label)
                let prefix = film ? "背景 \(state.backdropCount)" : "视频"
                let cadence = sample.hold == 1 ? "每个工程帧取 1 张" : "每 \(sample.hold) 个工程帧取 1 张"
                state.note("\(prefix) 为参考抽帧：\(width)×\(height)，\(cadence)，共 \(frames.count) 张，不含原声。"
                           + (truncated || sample.cut ? "仅取源视频前段。" : "")
                           + (film ? "每段最多 90 张，不足时按缓存循环。" : ""))
            case .psd, .svg, .obj, .moho, .exr:
                guard !(film && item.kind == .obj) else { throw Issue.combined }
                let (next,focus,note) = try artwork(item.kind,input,p,film ? 0 : time,label)
                if !note.isEmpty { state.note(note) }
                if item.kind == .moho, item.role == .actor {
                    let pose = Pose(project:next,time:0)
                    let roots = next.layers.filter { root in
                        guard root.parentID == nil else { return false }
                        let members = Set(next.descendants(ofLayer:root.id)+[root.id])
                        return next.layers.contains { members.contains($0.id) && pose.isVisible($0) }
                    }
                    guard roots.count == 1, let root = roots.first else {
                        throw DirectionFailure("Moho 角色附件首帧需要只有一个可见顶层角色组。请在 Moho 中将角色单独另存。")
                    }
                    var staged = p
                    let actor = try LayerTransfer(root.id,from:next).paste(into:&staged,as:label)
                    for asset in staged.assets.dropFirst(p.assets.count) { try account(asset.pngBase64.utf8.count) }
                    try ProjectFile.validate(staged)
                    state.replace(staged,focus:actor)
                    if film { try state.useActor(actor) }
                    state.note("已导入 Moho 角色中可转换的图层与骨骼；附件保留在本机。")
                    continue
                }
                for asset in next.assets.dropFirst(p.assets.count) { try account(asset.pngBase64.utf8.count) }
                if film && item.kind == .exr {
                    guard let id = focus, let layer = next.layer(id),
                          let asset = next.assets.first(where:{ $0.id == layer.assetID }) else { throw Issue.decode }
                    let frame = Frame(name:label,pngBase64:asset.pngBase64,width:layer.bounds.width,height:layer.bounds.height)
                    try state.stage(ChatPlate(frames:[frame],stamps:[],movie:false,hold:1),film:true,role:.background,name:label)
                } else if film {
                    var source = next
                    let roots = source.layers.indices.filter { $0 >= p.layers.count && source.layers[$0].parentID == nil }
                    guard let first = roots.first else { throw Issue.actorSource }
                    let actor: UUID
                    if roots.count == 1 { actor = source.layers[first].id }
                    else {
                        // A layered PSD often has independent top-level pieces.
                        // A neutral group keeps EVERY piece, not just the focus.
                        let b = Rect(minX:0,minY:0,maxX:p.canvasWidth,maxY:p.canvasHeight)
                        var root = Layer(name:label,kind:.group,order:source.maxOrder,pivot:b.center,bounds:b,
                                         tags:[LinkedScene.stackTag,"animuse:branch-transform"])
                        for i in roots {
                            root.childIDs.append(source.layers[i].id)
                            source.layers[i].parentID = root.id
                        }
                        source.layers.append(root)
                        actor = root.id
                    }
                    source.duration = p.duration
                    state.replace(source,focus:actor)
                    try state.useActor(actor)
                } else { state.replace(next,focus:focus) }
            }
        }
        if !audio.isEmpty {
            try Task.checkCancellation()
            var p = state.project
            if !film, let longest = audio.map(\.duration).max() {
                p.duration = max(p.duration,min(120,ceil(longest)))
            }
            guard p.duration > 0, p.duration <= 120 else { throw Issue.audio }
            var mix = p.audioArrangement ?? AudioArrangement()
            if let master = p.audio, !mix.containsCurrentMaster(master) {
                guard mix.clips.isEmpty else { throw AudioArrangement.Problem.unpublished }
                mix.clips.append(.init(source:master))
            }
            for a in audio { mix.clips.append(.init(source:a,length:min(a.duration,p.duration))) }
            mix.needsRender = true
            try mix.validate()
            let (file,track) = try await render(mix,p.duration)
            state.own(file)
            p.audioArrangement = mix
            try AudioMixEngine.publish(track,mix:mix,to:&p)
            if let speech {
                let levels = try voiceLevels(speech,p.frameClock,p.duration)
                guard MouthTrack.apply(levels:levels,clock:p.frameClock,to:&p,overlay:true) else { throw Issue.voice }
                state.note("已用所选人声在本机同步口型（\(levels.count) 帧）。")
            }
            state.replace(p)
            state.note("已加入 \(audio.count) 段音频，按画面时长混音，保留原音轨。")
        }
        try Task.checkCancellation()
        try ProjectFile.validate(state.project)
        return state
    }
}

#if canImport(UIKit) && !ANIMUSE_CONTROLLER_HOST
import ImageIO
import Vision
import CoreImage

extension ChatAttachmentImporter {
    static let apple = Self(still:{ data,name,actor in
        let png = try PortableMediaFiles.Decoder.apple.still(data)
        guard let source = CGImageSourceCreateWithData(png as CFData,nil),
              let image = CGImageSourceCreateImageAtIndex(source,0,nil) else { throw Issue.decode }
        if actor, !hasCutoutAlpha(image), let cutout = isolatedActor(image), let pixels = Exporter.pngData(cutout) {
            return Frame(name:name,pngBase64:pixels.base64EncodedString(),width:Double(cutout.width),height:Double(cutout.height))
        }
        return Frame(name:name,pngBase64:png.base64EncodedString(),width:Double(image.width),height:Double(image.height))
    }, movie:{ url,request in
        do {
            let result = try await StudioMedia.video(url,clock:request.clock,fps:request.clock.nominal,
                                                     measureTrack:request.filmTicks != nil,
                                                     checkEncodedBytes:request.checkEncodedBytes) { duration in
                let sample = try request.sampling(duration:duration)
                return .init(.video,sample.hold,sample.limit)
            }
            return (result.frames,result.duration,result.truncated)
        } catch StudioMedia.Issue.bounds { throw Issue.movieBudget }
    }, artwork:{ kind,input,project,time,name in
        var p = project
        switch kind {
        case .moho:
            let item = try MohoExchange.sourceDraft(input.bytes,name:"Moho 副本")
            let summary = MohoPreflight.sourceReview(item.project)?.summary ?? ""
            return (item.project,nil,"已按支持范围重建 Moho 副本，外链和脚本未加载。" + summary
                    + (item.notes.isEmpty ? "" : "有 \(item.notes.count) 项兼容性提示。"))
        case .psd:
            let (note,id) = try StudioMedia.importPSD(input.bytes,into:&p)
            return (p,id,note)
        case .svg:
            let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".svg")
            try input.bytes.write(to:url,options:.withoutOverwriting)
            defer { try? FileManager.default.removeItem(at:url) }
            let result: (project:Project,focus:UUID?,message:String)
            do { result = try StudioMedia.selectedSVG(.init(.svgArt),file:url,project:p,at:time) }
            catch StudioMedia.Issue.format { result = try StudioMedia.selectedSVG(.init(.svg),file:url,project:p,at:time) }
            return (result.project,result.focus,result.message)
        case .obj:
            let mesh = try MeshStage.obj(input.bytes)
            let id = try mesh.bake(name:name,in:&p)
            return (p,id,"已添加可编辑的三维网格。")
        case .exr:
            let data = try EXRImage.decode(input.bytes)
            let bytes = try SequencePNG.encodeStraight(data.rgba,width:data.width,height:data.height,color:.linearSRGB)
            let plate = EXRPlate(name:name,width:data.width,height:data.height,color:data.color,clipped:data.clipped,
                                 encoded:bytes.base64EncodedString())
            let result = try plate.adding(to:project)
            return (result.project,result.layer,data.clipped ? "已转为 8 位 sRGB，超范围颜色已裁切。" : "已转为 8 位 sRGB。")
        default: throw Issue.unsupported
        }
    }, audioLength:PortableMediaFiles.Decoder.apple.audio, voiceLevels:{ url,clock,duration in
        try LipSync.levels(url:url,fps:clock.rate,duration:duration)
    }, render:{ mix,duration in
        let result = try await AudioMixFiles.render(mix,duration:duration,preview:false)
        return (result.url,result.track)
    }, profile:measuredProfile)

    private static func analysisMask(_ image:CGImage) -> ImageMask {
        let scale = min(1,160/Double(max(image.width,image.height)))
        let w = max(1,Int(Double(image.width)*scale)), h = max(1,Int(Double(image.height)*scale))
        let rgba = VectorRasterizer.withRGBAContext(width:w,height:h) { context in
            context.interpolationQuality = .medium
            context.draw(image,in:CGRect(x:0,y:0,width:w,height:h))
        }
        return ImageMask.fromRGBA(rgba,width:w,height:h)
    }

    private static func hasCutoutAlpha(_ image:CGImage) -> Bool {
        guard image.alphaInfo != .none, image.alphaInfo != .noneSkipFirst, image.alphaInfo != .noneSkipLast else { return false }
        let alpha = analysisMask(image).alpha
        return alpha.filter { $0 < 35 }.count > alpha.count/8
    }

    /// Apple provides on-device body point confidence and face yaw. The
    /// CPU-side geometric/matte gate still has to pass on the exact frame
    /// that is saved. A lone face or a transparent nonperson is not enough.
    private static func measuredProfile(_ frame:Frame) -> FilmReferenceRig.Plan? {
        guard !Task.isCancelled, let bytes = Data(base64Encoded:frame.pngBase64),
              let source = CGImageSourceCreateWithData(bytes as CFData,nil),
              let image = CGImageSourceCreateImageAtIndex(source,0,nil),
              hasCutoutAlpha(image) else { return nil }
        let body = VNDetectHumanBodyPoseRequest()
        let face = VNDetectFaceRectanglesRequest()
        let handler = VNImageRequestHandler(cgImage:image,options:[:])
        guard (try? handler.perform([body,face])) != nil, !Task.isCancelled,
              let poses = body.results, poses.count == 1, let observation = poses.first,
              let faces = face.results, faces.count == 1, let yaw = faces.first?.yaw?.doubleValue else { return nil }
        let keys:[FilmReferenceRig.Joint:VNHumanBodyPoseObservation.JointName] = [
            .nose:.nose,.neck:.neck,.leftEar:.leftEar,.rightEar:.rightEar,
            .leftShoulder:.leftShoulder,.rightShoulder:.rightShoulder,.leftElbow:.leftElbow,.rightElbow:.rightElbow,
            .leftWrist:.leftWrist,.rightWrist:.rightWrist,
            .leftHip:.leftHip,.rightHip:.rightHip,.leftKnee:.leftKnee,.rightKnee:.rightKnee,
            .leftAnkle:.leftAnkle,.rightAnkle:.rightAnkle
        ]
        var points = [FilmReferenceRig.Joint:FilmReferenceRig.Point]()
        for (joint,name) in keys {
            if let hit = try? observation.recognizedPoint(name) {
                points[joint] = .init(x:Double(hit.location.x),y:1-Double(hit.location.y),confidence:Double(hit.confidence))
            }
        }
        return FilmReferenceRig.plan(mask:analysisMask(image),points:points,faceYaw:yaw)
    }

    /// A photo explicitly added as a character can use the existing
    /// single-image rig on a canvas. Keep the whole edit in one undo.
    private static func bindSingleSubject(_ frame: Frame, id: UUID, stage: ChatAttachmentStage) {
        var project = stage.project
        guard let actor = project.layer(id),
              let data = Data(base64Encoded:frame.pngBase64),
              let source = CGImageSourceCreateWithData(data as CFData,nil),
              let image = CGImageSourceCreateImageAtIndex(source,0,nil) else { return }
        let masks = MaskProvider.instanceMasks(image)
        guard masks.count == 1, let mask = masks.first,
              let plan = MaskAnalyzer.analyze(mask.downsampled(maxSide:128)), !plan.limbs.isEmpty else {
            stage.note("未识别出单一角色的四肢，已保留图片。"); return
        }
        let root = project.bones.isEmpty ? "hips" : "auto_\(project.bones.count)"
        let count = MaskAnalyzer.rig(plan,layer:actor,into:&project,rootName:root)
        stage.replace(project)
        stage.note("已为图片角色绑定 \(count) 根骨骼。")
    }

    /// Isolate a single subject on device only when the user selects
    /// “角色”. Never guess between multiple subjects or upload the pixels.
    private static func isolatedActor(_ image: CGImage) -> CGImage? {
        let request = VNGenerateForegroundInstanceMaskRequest()
        let handler = VNImageRequestHandler(cgImage:image,options:[:])
        guard (try? handler.perform([request])) != nil,
              let result = request.results?.first, result.allInstances.count == 1,
              let buffer = try? result.generateMaskedImage(ofInstances:result.allInstances,from:handler,croppedToInstancesExtent:true)
        else { return nil }
        let cut = CIImage(cvPixelBuffer:buffer)
        return CIContext().createCGImage(cut,from:cut.extent)
    }
}
#endif
