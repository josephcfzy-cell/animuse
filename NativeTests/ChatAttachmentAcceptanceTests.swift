import XCTest
import Combine
import CoreGraphics
import ImageIO
@preconcurrency import AVFoundation
@testable import Animuse

/// Exercise the actual iOS decoders and GPU. No provider, subscription or
/// prepopulated project is required. PhotosPicker itself needs a UI pass.
final class ChatAttachmentAcceptanceTests: XCTestCase {
    @MainActor func testNativePublicationRegistersOnceAndReopensFrozenLayerIdentity() throws {
        let task=UUID(),doc="studio-motion-fixture-"+UUID().uuidString
        let part=ArtStudio.Part(id:"coat",name:"Coat",direction:"flat colour",x:50,y:50)
        let plan=ArtStudio.Plan(name:"Native source",look:"colour",palette:["#445566","#FFFFFF"],parts:[part])
        var draft=try ArtStudio.Draft(kind:.actor,brief:"private scenario",plan:plan,scope:UUID(),model:"offline",review:false,staged:true)
        let block=try NativeArtMaster.decodeBlock(Data(##"{"id":"coat","name":"Coat","marks":[{"path":"M 80 80 L 200 80 L 200 200 Z","fill":"#445566"}]}"##.utf8))
        try draft.accept(block,part:part,replacing:false);draft.refinementCursor=2;draft.publishedDocument=doc
        var file=try ArtDraftFile(document:doc,task:task);try file.write(draft)
        defer { try? FileManager.default.removeItem(at:file.url) }
        let h=try StudioMotionShelf.register(document:doc,task:task)
        defer { try? StudioMotionShelf.remove(h.id) }
        let frozen=try StudioMotionShelf.read(h.id).0,twice=try StudioMotionShelf.register(document:doc,task:task)
        XCTAssertEqual(twice,h);XCTAssertEqual(frozen.header.role,.actor)
        XCTAssertEqual(frozen.project.layers.first(where:{$0.tags.contains("art-semantic:coat")})?.id,h.origin)
        XCTAssertEqual(try file.load().master,draft.master)
        XCTAssertThrowsError(try StudioMotionShelf.register(document:doc,task:UUID()))
    }
    @MainActor func testReviewedNativeGeometryChangesOnlyOneInstalledInstance() async throws {
        typealias A=StudioMotionAsset
        let box=Rect(minX:30,minY:30,maxX:160,maxY:160)
        var ink=DirectorStage.vector("coat",[.init(fillHex:"#884433",commands:Shapes.rect(box))],0)
        ink.tags=["art-master","art-part:coat"]
        var src=Project();src.canvasWidth=220;src.canvasHeight=220;src.transparentBackground=true;src.layers=[ink]
        func edition(_ p:Project)throws->A {
            try A.build(p,header:.init(id:UUID(),origin:ink.id,role:.actor,title:"native",document:"frozen",task:UUID()),semantic:[ink.id:"coat"])
        }
        let old=try edition(src);var revised=src
        var pts=PointEditing.points(in:ink.art!).map(\.position);pts[1]=pts[1]+Vec2(-14,8)
        revised.layers[0].art=ink.art!.replacingPositions(pts)
        let newer=try edition(revised)
        var host=Project();host.canvasWidth=220;host.canvasHeight=220;host.transparentBackground=true
        _=try old.paste(into:&host,name:"installed")
        let leaf=try XCTUnwrap(host.layers.first{$0.kind == .vector})
        let result=try await StudioMotionGeometryReview.local.review(newer,from:old,leaf:leaf.id,host:host,time:0)
        XCTAssertTrue((1...3).contains(result.frames));XCTAssertGreaterThan(result.pixels,1)
        XCTAssertEqual(result.change.project.layer(leaf.id)?.art,revised.layers[0].art)
        XCTAssertEqual(host.layer(leaf.id)?.art,ink.art)
        var hidden=host;let idx=try XCTUnwrap(hidden.layerIndex(leaf.id));hidden.layers[idx].visible=false
        do {_=try await StudioMotionGeometryReview.local.review(newer,from:old,leaf:leaf.id,host:hidden,time:0);XCTFail("invisible change")}
        catch A.GeometryFault.footprint {}
    }
    func testRegisteredLayeredArtMatchesNativeMaskPixelsAfterTransfer() throws {
        let b=Rect(minX:120,minY:90,maxX:230,maxY:270),canvas=Rect(minX:0,minY:0,maxX:400,maxY:300)
        var mask=DirectorStage.vector("matte",[.init(fillHex:"#FFFFFF",commands:Shapes.rect(b))],0);mask.visible=false
        var ink=DirectorStage.vector("graded ink",[.init(fillHex:"#D05B53",commands:Shapes.rect(canvas),opacity:0.75)],1)
        ink.maskLayerID=mask.id
        var src=Project();src.canvasWidth=400;src.canvasHeight=300;src.transparentBackground=true;src.layers=[mask,ink]
        let h=StudioMotionAsset.Header(id:UUID(),origin:ink.id,role:.background,title:"Fixture",document:"fixture",task:UUID())
        let a=try StudioMotionAsset.build(src,header:h,semantic:[ink.id:"stone"])
        var copy=Project();copy.canvasWidth=400;copy.canvasHeight=300;copy.transparentBackground=true
        _=try a.paste(into:&copy,name:"背景",background:true)
        let restored=try ProjectFile.decode(JSONEncoder().encode(copy))
        let renderer=try XCTUnwrap(Renderer.make())
        func pixels(_ p:Project)throws->[UInt8] {
            renderer.prepare(project:p)
            return try XCTUnwrap(renderer.renderBGRA(project:p,time:0,width:400,height:300))
        }
        let expected=try pixels(src),observed=try pixels(restored)
        XCTAssertEqual(expected,observed);XCTAssertTrue(restored.assets.isEmpty)
        XCTAssertEqual(observed[(10*400+10)*4+3],0)
        XCTAssertGreaterThan(observed[(150*400+150)*4+3],120)
    }
    func testMohoAttachmentCanStageAnEditableFilmActor() async throws {
        var source = Project(name:"Moho 角色")
        let root = Bone(name:"躯干",head:Vec2(400,300),length:80)
        source.bones = [root]
        var layer = DirectorStage.vector("角色",[
            .init(fillHex:"446688",commands:Shapes.ellipse(center:Vec2(400,350),rx:70,ry:120))
        ],0)
        layer.boundBoneIDs = [root.id]
        source.layers = [layer]
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString,isDirectory:true)
        try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:false)
        defer { try? FileManager.default.removeItem(at:folder) }
        let file = folder.appendingPathComponent("actor.moho")
        let bytes = try MohoExchange.encode(source).bytes
        try bytes.write(to:file)
        var item = try XCTUnwrap(ChatAttachment.read([file],sequence:false,remaining:MediaIdentity.byteLimit,available:6).first)
        XCTAssertTrue(item.opensDocument)
        item.role = .actor
        item.roleWasChosen = true
        let stage = try await ChatAttachmentImporter.apple.stage([item],project:Project(),time:0,
                                                                  filmSeconds:8,audioDirectory:folder)
        let id = try XCTUnwrap(stage.actorIDs.first)
        let members = Set(stage.project.descendants(ofLayer:id)+[id])
        XCTAssertTrue(stage.project.layers.contains { members.contains($0.id) && $0.art != nil && !$0.boundBoneIDs.isEmpty })
        XCTAssertEqual(try Data(contentsOf:file),bytes)
        XCTAssertNil(stage.project.audio)
    }

    /// A real local Agent preview across both former cutoffs. Holding the
    /// *last* preview for each status avoids counting a stale previous image
    /// published during the transition to a new shot.
    @MainActor
    func testLongStoryPreviewMaintainsSelectedSetsInShotOrder() async throws {
        let vm = AppModel()
        try XCTSkipIf(vm.autoSyncCloud,"Use an isolated test project without iCloud.")
        vm.plannerKind = .builtin
        let original = vm.project, id = vm.docID
        let fm = FileManager.default
        let base = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString,isDirectory:true)
        try fm.createDirectory(at:base,withIntermediateDirectories:false)
        defer { try? fm.removeItem(at:base) }
        var files = [URL]()
        let colours:[[UInt8]] = [[255,0,220,255],[0,255,40,255]]
        for (i,colour) in colours.enumerated() {
            let pixels = Array(Array(repeating:colour,count:160*90).joined())
            let file = base.appendingPathComponent("set-\(i).png")
            try SequencePNG.encodeStraight(pixels,width:160,height:90,color:.linearSRGB).write(to:file)
            files.append(file)
        }
        let draft = ChatAttachmentDraft()
        draft.files(files,sequence:false,epoch:vm.documentEpoch,vm:vm)
        for _ in 0..<1000 where draft.isBusy { try await Task.sleep(nanoseconds:10_000_000) }
        XCTAssertEqual(draft.items.map(\.role),[.background,.background])
        let basket = draft.filmBasketID
        var previews = [Int:Data]()
        let observation = vm.$filmAgent.sink { state in
            guard state.isRunning, state.status.hasPrefix("预演 "), let image = state.preview,
                  let shot = Int(state.status.dropFirst("预演 ".count).prefix(while:{ $0.isNumber })) else { return }
            previews[shot] = image
        }
        defer { observation.cancel(); vm.pause() }
        let command = "预演：仅本机，Agent：剧情成片：31秒，" +
            (0..<13).map { $0.isMultiple(of:2) ? "【灯塔湾】空镜推进。" : "【森林】空镜横移。" }.joined()
        vm.chatDraft = command
        let handled = await draft.submit(command,to:vm)
        XCTAssertTrue(handled)
        XCTAssertNil(vm.filmAgent.failure)
        XCTAssertNil(vm.filmAgent.outputURL)
        XCTAssertEqual(vm.docID,id)
        XCTAssertEqual(vm.project,original)
        XCTAssertEqual(draft.filmBasketID,basket)
        XCTAssertEqual(previews.keys.sorted(),Array(1...13))
        for shot in 1...13 {
            let bytes = try XCTUnwrap(previews[shot])
            let source = try XCTUnwrap(CGImageSourceCreateWithData(bytes as CFData,nil))
            let image = try XCTUnwrap(CGImageSourceCreateImageAtIndex(source,0,nil))
            let ctx = try XCTUnwrap(CGContext(data:nil,width:8,height:8,bitsPerComponent:8,bytesPerRow:32,
                                              space:CGColorSpaceCreateDeviceRGB(),
                                              bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue))
            ctx.draw(image,in:CGRect(x:0,y:0,width:8,height:8))
            let px = try XCTUnwrap(ctx.data?.assumingMemoryBound(to:UInt8.self))
            let i = (4*8+4)*4
            if shot.isMultiple(of:2) {
                XCTAssertTrue(px[i] < 90 && px[i+1] > 160,"Expected the second attachment in shot \(shot)")
            } else {
                XCTAssertTrue(px[i] > 160 && px[i+1] < 90,"Expected the first attachment in shot \(shot)")
            }
        }
    }

    /// Real local export -> picker snapshot -> AVFoundation decode. A
    /// one-second moving reference in a minute must not become two stills.
    @MainActor
    func testShortMovieUsesSourceCadenceInLongFilm() async throws {
        let fs = FileManager.default
        let folder = fs.temporaryDirectory.appendingPathComponent(UUID().uuidString,isDirectory:true)
        try fs.createDirectory(at:folder,withIntermediateDirectories:false)
        defer { try? fs.removeItem(at:folder) }
        var input = AcceptanceFixture.scene()
        input.duration = 1
        input.layers[0].anim.x.keys[1].time = 1
        var options = ExportOptions()
        options.fps = 24; options.includeAudio = false
        let local = try await Exporter().export(project:input,options:options,workingDirectory:folder) { _ in }
        let items = try ChatAttachment.read([local.url],sequence:false,remaining:MediaIdentity.byteLimit,available:6)
        try fs.removeItem(at:local.url)
        let stage = try await ChatAttachmentImporter.apple.stage(items,project:Project(),time:0,
                                                                 filmSeconds:60,audioDirectory:folder)
        let plate = try XCTUnwrap(stage.backdrops.first)
        XCTAssertEqual(plate.hold,1)
        XCTAssertEqual(plate.loopTicks,24)
        XCTAssertEqual(plate.frames.count,24)
        XCTAssertEqual(Set(plate.frames.map(\.pngBase64)).count,24)
        XCTAssertTrue(stage.notes.contains { $0.contains("不含原声") && $0.contains("最多 90 张") })
        XCTAssertFalse(stage.notes.contains { $0.contains(local.url.lastPathComponent) || $0.contains(folder.path) })
        var film = stage.project
        for t in [0,20,40] { film.addMarker(time:Double(t),name:"镜头 \(t)") }
        let notes = try stage.decorate(&film)
        XCTAssertTrue(notes.contains { $0.contains("每 24 帧循环") })
        let copy = try ProjectFile.decode(JSONEncoder().encode(film))
        XCTAssertEqual(copy,film)
        XCTAssertEqual(copy.duration,60)
        XCTAssertNil(copy.audio)
        let layer = try XCTUnwrap(copy.layers.first { $0.mediaSamples != nil })
        XCTAssertEqual(layer.mediaSamples?.hold,1)
        XCTAssertEqual(layer.externalMedia,items.first?.inputs.first?.stamp)
        guard layer.childIDs.count == 24 else { return XCTFail("Expected one 24-picture cache") }
        for tick in [0,1,22,23,24,25,958,959,960,1439] {
            let pose = Pose(project:copy,time:copy.frameClock.seconds(tick))
            XCTAssertEqual(pose.activeSwitchChild(layer)?.id,layer.childIDs[tick % 24])
        }
    }

    @MainActor
    func testDraftOwnsPickedMediaBeforeRemovalAndUndo() async throws {
        let fs = FileManager.default
        let folder = fs.temporaryDirectory.appendingPathComponent(UUID().uuidString,isDirectory:true)
        try fs.createDirectory(at:folder,withIntermediateDirectories:false)
        defer { try? fs.removeItem(at:folder) }

        var options = ExportOptions()
        options.fps = 24; options.includeAudio = false
        let movie = try await Exporter().export(project:AcceptanceFixture.scene(),options:options,workingDirectory:folder) { _ in }
        let image = folder.appendingPathComponent("private-actor.png")
        let pixels = [UInt8](repeating:255,count:20*14*4)
        let bytes = try SequencePNG.encodeStraight(pixels,width:20,height:14,color:.linearSRGB)
        try bytes.write(to:image)

        let vm = AppModel()
        var source = Project(name:"Local media")
        source.canvasWidth = 640; source.canvasHeight = 360; source.fps = 24; source.duration = 2
        vm.project = source; vm.scrub(to:0)
        let draft = ChatAttachmentDraft()
        draft.files([image,movie.url],sequence:false,epoch:vm.documentEpoch,vm:vm)
        for _ in 0..<1000 where draft.isBusy { try await Task.sleep(nanoseconds:10_000_000) }
        XCTAssertFalse(draft.isBusy)
        XCTAssertEqual(draft.items.map(\.kind),[.photo,.movie])
        XCTAssertEqual(vm.project,source)

        // The picker/provider may revoke these URLs before Send.
        try fs.removeItem(at:image)
        try fs.removeItem(at:movie.url)
        let handled = await draft.submit("",to:vm)
        XCTAssertTrue(handled)
        XCTAssertTrue(draft.isEmpty)
        let project = vm.project
        let roots = project.layers.filter { $0.parentID == nil }
        XCTAssertEqual(roots.count,2)
        XCTAssertTrue(roots.contains { $0.kind == .image && $0.externalMedia != nil })
        let background = try XCTUnwrap(roots.first(where:{ $0.kind == .switchLayer }))
        XCTAssertGreaterThan(background.childIDs.count,8)
        XCTAssertTrue(vm.chatMessages.allSatisfy{ !$0.text.contains("private-actor") && !$0.text.contains(folder.path) })
        let gpu = try XCTUnwrap(Renderer.make())
        XCTAssertNil(gpu.setupError)
        gpu.prepare(project:project)
        let a = try XCTUnwrap(gpu.renderBGRA(project:project,time:0,width:640,height:360))
        let b = try XCTUnwrap(gpu.renderBGRA(project:project,time:0.75,width:640,height:360))
        XCTAssertFalse(a.elementsEqual(b))
        vm.undo(); XCTAssertEqual(vm.project,source)
        vm.redo(); XCTAssertEqual(vm.project,project)
    }

    @MainActor
    func testStagedAudioFailureAndCancellationNeverTouchOriginal() async throws {
        let fs = FileManager.default
        let folder = fs.temporaryDirectory.appendingPathComponent(UUID().uuidString,isDirectory:true)
        try fs.createDirectory(at:folder,withIntermediateDirectories:false)
        defer { try? fs.removeItem(at:folder) }
        let original = folder.appendingPathComponent("private-voice.wav")
        try AcceptanceFixture.writeCues(original)
        let originalBytes = try Data(contentsOf:original)
        let basket = try ChatAttachment.read([original],sequence:false,remaining:MediaIdentity.byteLimit,available:6)
        let stage = try await ChatAttachmentImporter.apple.stage(
            basket,project:Project(),time:0,filmSeconds:6,audioDirectory:ProjectStore.audioDirectory)
        let master = try XCTUnwrap(stage.project.audio)
        let clip = try XCTUnwrap(stage.project.audioArrangement?.fileClips.first)
        let copies = [master.fileName,clip.source.fileName].map { ProjectStore.audioDirectory.appendingPathComponent($0) }
        XCTAssertTrue(copies.allSatisfy { fs.fileExists(atPath:$0.path) })
        stage.finish(false)
        XCTAssertTrue(copies.allSatisfy { !fs.fileExists(atPath:$0.path) })
        XCTAssertEqual(try Data(contentsOf:original),originalBytes)
    }
    /// Same production draft used by the toolbar. The fixture enters through
    /// the local file chooser boundary; PhotosPicker UI requires its own pass.
    @MainActor
    func testReferenceFromComposerSurvivesInEditableFilmAndDecodedShots() async throws {
        let vm = AppModel()
        try XCTSkipIf(vm.autoSyncCloud, "Use an isolated test project without iCloud.")
        vm.plannerKind = .builtin
        let before = vm.project
        let beforeID = try XCTUnwrap(vm.docID)
        let file = FileManager.default.temporaryDirectory
            .appendingPathComponent("fixture-\(UUID().uuidString).png")
        defer { try? FileManager.default.removeItem(at:file) }
        var rgb = [UInt8]()
        for _ in 0..<(320*180) { rgb.append(contentsOf:[255,0,220,255]) }
        try SequencePNG.encodeStraight(rgb,width:320,height:180,color:.linearSRGB).write(to:file)
        let draft = ChatAttachmentDraft()
        draft.files([file],sequence:false,epoch:vm.documentEpoch,vm:vm)
        for _ in 0..<1000 where draft.isBusy { try await Task.sleep(nanoseconds:10_000_000) }
        XCTAssertEqual(draft.items.first?.role,.background)
        XCTAssertEqual(vm.project,before)
        let picked = try XCTUnwrap(draft.items.first)
        draft.remove(picked.id)
        XCTAssertTrue(draft.isEmpty)
        XCTAssertEqual(vm.project,before)
        draft.files([file],sequence:false,epoch:vm.documentEpoch,vm:vm)
        for _ in 0..<1000 where draft.isBusy { try await Task.sleep(nanoseconds:10_000_000) }
        XCTAssertFalse(draft.isEmpty)
        try FileManager.default.removeItem(at:file)

        var canvases = Set<Data>()
        let observation = vm.$filmAgent.sink { step in
            if step.isRunning, let preview = step.preview { canvases.insert(preview) }
        }
        defer { observation.cancel(); vm.pause() }
        let handled = await draft.submit("用这张图做一段 6 秒的动画短片，让小狐狸侧身走向一颗星星",to:vm)
        XCTAssertTrue(handled)
        XCTAssertTrue(draft.isEmpty)
        XCTAssertGreaterThanOrEqual(canvases.count,8)
        XCTAssertNil(vm.filmAgent.failure)
        let movie = try XCTUnwrap(vm.filmAgent.outputURL)
        let savedID = try XCTUnwrap(vm.docID)
        XCTAssertNotEqual(savedID,beforeID)
        let reopened = try ProjectStore.library.open(id:savedID).0
        XCTAssertEqual(reopened,vm.project)
        XCTAssertTrue(reopened.layers.contains { $0.kind == .image && $0.assetID != nil })
        XCTAssertTrue(reopened.layers.contains { $0.name == "小狐狸 · 近腿" })
        XCTAssertEqual(reopened.markersList.count,4)

        let asset = AVURLAsset(url:movie)
        let audio = try await asset.loadTracks(withMediaType:.audio)
        XCTAssertEqual(audio.count,1)
        let generator = AVAssetImageGenerator(asset:asset)
        generator.requestedTimeToleranceBefore = .zero
        generator.requestedTimeToleranceAfter = .zero
        for marker in reopened.markersList {
            let image = try await generator.image(at:CMTime(seconds:marker.time,preferredTimescale:600)).image
            XCTAssertEqual(image.width,1920)
            XCTAssertEqual(image.height,1080)
            let color = CGColorSpace(name:CGColorSpace.sRGB)!
            let ctx = try XCTUnwrap(CGContext(data:nil,width:40,height:24,bitsPerComponent:8,bytesPerRow:160,
                                             space:color,bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue))
            ctx.draw(image,in:CGRect(x:0,y:0,width:40,height:24))
            let px = try XCTUnwrap(ctx.data?.assumingMemoryBound(to:UInt8.self))
            let magenta = (0..<(40*24)).filter { pixel in
                let off = pixel*4
                return px[off] > 180 && px[off+1] < 70 && px[off+2] > 145
            }.count
            XCTAssertGreaterThan(magenta,480,"Decoded shot must contain the supplied background")
        }
        vm.openDocument(id:beforeID)
        XCTAssertEqual(vm.project,before)
        if vm.docID == beforeID, savedID != beforeID { vm.deleteDocument(id:savedID) }
    }

    /// Picker owns the original bytes before Send. DAT is an exact private
    /// timeline edit, never a film input, inference or source-file path.
    @MainActor
    func testDryVoiceSwitchTableFromComposer() async throws {
        let vm = AppModel()
        try XCTSkipIf(vm.autoSyncCloud,"Use an isolated test project without iCloud.")
        var p = Project(name:"Dry voice switch")
        p.duration = 1; p.canvasWidth = 96; p.canvasHeight = 96
        try p.setFrameRate(numerator:30_000,denominator:1001)
        var mouth = Layer(name:"口型",kind:.switchLayer,tags:["mouth"])
        let draws = ["rest","O"].enumerated().map { i,name in
            let shape = VectorShape(fillHex:i == 0 ? "#14141A" : "#073AFE",
                                    commands:Shapes.circle(center:Vec2(48,48),r:5+8*Double(i)))
            let art = VectorArt(shapes:[shape])
            return Layer(name:name,kind:.vector,parentID:mouth.id,order:i,art:art,bounds:art.bounds)
        }
        mouth.childIDs = draws.map(\.id); p.layers = [mouth]+draws
        let dry = AudioArrangement.Clip(source:.init(fileName:"no-speech-read.wav",displayName:"演员干声",duration:1))
        var mix = AudioArrangement(); mix.clips = [dry]; p.audioArrangement = mix
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("private-\(UUID().uuidString).dat")
        defer { try? FileManager.default.removeItem(at:file) }
        try Data("MohoSwitch1\n1 rest\n2 O\n5 O\n8 rest\n".utf8).write(to:file)
        vm.project = p; vm.scrub(to:0)
        let draft = ChatAttachmentDraft()
        draft.files([file],sequence:false,epoch:vm.documentEpoch,vm:vm)
        for _ in 0..<1000 where draft.isBusy { try await Task.sleep(nanoseconds:10_000_000) }
        XCTAssertEqual(draft.items.first?.kind,.switchTable)
        XCTAssertEqual(vm.project,p)
        try FileManager.default.removeItem(at:file)
        let consumed = await draft.submit(
            "Agent：导入口型切换表 口型｜片段 \(dry.id.uuidString)｜源帧率 30000/1001｜到干声末",to:vm)
        XCTAssertTrue(consumed); XCTAssertTrue(draft.isEmpty); XCTAssertEqual(vm.project,p)
        let review = try XCTUnwrap(vm.pendingStudioReview)
        XCTAssertTrue(review.summary.joined().contains("[1,4)"))
        XCTAssertFalse(vm.chatMessages.contains { $0.text.contains("MohoSwitch1") || $0.text.contains(file.lastPathComponent) })
        vm.finishStudioReview(review,apply:true)
        let reopened = try ProjectFile.decode(JSONEncoder().encode(vm.project))
        let track = try XCTUnwrap(reopened.layer(mouth.id)?.anim.switchIndex)
        XCTAssertEqual((0..<9).map { track.value(at:p.frameClock.seconds($0)) },[0,1,1,1,1,1,1,0,0])
        XCTAssertTrue(track.keys.contains { $0.time == p.frameClock.seconds(4) && $0.value == 1 })
        XCTAssertEqual(reopened.audioArrangement,mix)
        vm.undo()
        XCTAssertEqual(vm.project,p)
    }

}
