import XCTest
import Metal
@testable import Animuse

final class PlaybackAppearanceAcceptanceTests:XCTestCase {
    func testActionCycleAndGuideDoesNotLeakIntoMetalFrames() throws {
        var p=Project(name:"Playback")
        p.canvasWidth=320;p.canvasHeight=180;p.duration=3;p.fps=24;p.transparentBackground=true
        let art=VectorArt(shapes:[VectorShape(fillHex:"#8C55DF",commands:Shapes.circle(center:Vec2(60,90),r:13))])
        let layer=Layer(name:"Marker",kind:.vector,art:art,bounds:art.bounds)
        p.layers=[layer]
        var track=LayerAnimation()
        track.x.setKey(time:0,value:0,easing:.linear)
        track.x.setKey(time:1,value:160,easing:.linear)
        let clip=ActionClip(name:"Across",duration:1,bones:[:],layers:[layer.id:track])
        try p.storeAction(clip)
        let clock=try p.linkAction(clipID:clip.id,name:"Cycle",start:0.5,duration:2)
        try ActionCycleEdit.apply(.set(id:clock,mode:.pingPong,rate:2,phase:0,reverse:false),in:&p)
        let r=try XCTUnwrap(Renderer.make())
        func frame(_ p:Project,_ t:Double)throws->[UInt8] {
            r.prepare(project:p)
            return try XCTUnwrap(r.renderBGRA(project:p,time:t,width:320,height:180))
        }
        let forward=try frame(p,0.75), reverse=try frame(p,1.25)
        XCTAssertEqual(forward,reverse)
        XCTAssertGreaterThan(forward[(90*320+140)*4+3],240)
        try TraceTintEdit.apply(.set(side:.future,color:"#C872ED",opacity:0.23),in:&p)
        try TraceTintEdit.apply(.set(side:.past,color:"#1AF27C",opacity:0.66),in:&p)
        let reopened=try ProjectFile.decode(JSONEncoder().encode(p))
        XCTAssertEqual(try frame(reopened,1.25),reverse)
        XCTAssertEqual(reopened.traceAppearance?.future?.color,"#C872ED")
    }
}

extension PlaybackAppearanceAcceptanceTests {
    @MainActor
    func testSingleFrameMirrorReviewReopenAndMetal() async throws {
        var base = Project(name:"R24 native")
        base.canvasWidth = 320; base.canvasHeight = 180; base.transparentBackground = true
        base.duration = 2
        try base.setFrameRate(numerator:24000,denominator:1001)
        let center = Bone(name:"胸",head:Vec2(160,90),length:24,restAngle:-90)
        let a = Bone(name:"支架甲",parentID:center.id,head:Vec2(10,-24),length:20,restAngle: -90)
        let b = Bone(name:"支架乙",parentID:center.id,head:Vec2(-12,42),length:21,restAngle:90)
        let left = Bone(name:"左腕",parentID:a.id,head:Vec2(20,0),length:26)
        let right = Bone(name:"右腕",parentID:b.id,head:Vec2(21,0),length:34)
        base.bones = [center,a,b,left,right]
        let bind = Pose(project:base,time:0)
        for (joint,hex) in [(left,"#FF7235"),(right,"#34AEA1")] {
            let art = VectorArt(shapes:[VectorShape(fillHex:hex,commands:Shapes.circle(center:bind.boneTail(joint),r:6))])
            var mark = Layer(name:joint.name+"标记",kind:.vector,art:art,bounds:art.bounds)
            mark.boundBoneIDs = [joint.id]; mark.bindingMode = .rigid
            base.layers.append(mark)
        }
        let vm = AppModel()
        vm.pause(); vm.autosaveWork?.cancel(); vm.documentHandle = nil
        vm.documentEpoch = UUID(); vm.documentName = base.name
        vm.project = base; vm.history = History(); vm.plannerKind = .builtin
        defer { vm.pause(); vm.autosaveWork?.cancel() }
        vm.scrub(to:0)
        await vm.sendChat("单帧姿态镜像 胸 第12帧 互换 左腕,右腕")
        let review = try XCTUnwrap(vm.pendingStudioReview)
        XCTAssertEqual(vm.project,base)
        XCTAssertEqual(review.initialTime,base.frameClock.seconds(12),accuracy:1e-9)
        vm.finishStudioReview(review,apply:true)
        XCTAssertEqual(vm.lastStudioReceipt?.tools,["pose_reflect"])
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString+".animuse-pack")
        defer { try? FileManager.default.removeItem(at:url) }
        try ProjectPack.save(vm.project,audioURL:nil,to:url)
        let reopened = try ProjectPack.load(Data(contentsOf:url)).0
        XCTAssertEqual(reopened,vm.project)
        let gpu = try XCTUnwrap(Renderer.make())
        func image(_ p: Project,_ frame: Int) throws -> [UInt8] {
            gpu.prepare(project:p)
            return try XCTUnwrap(gpu.renderBGRA(project:p,time:p.frameClock.seconds(frame),width:320,height:180))
        }
        for frame in [0,11,13,47] { XCTAssertEqual(try image(base,frame),try image(reopened,frame)) }
        let swap = try image(reopened,12)
        XCTAssertNotEqual(try image(base,12),swap)
        let oldTip = bind.boneTail(right)
        let idx = (Int(oldTip.y.rounded())*320 + Int((320-oldTip.x).rounded()))*4
        XCTAssertGreaterThan(swap[idx+3],240)
        XCTAssertGreaterThan(swap[idx+2],swap[idx+1])
        vm.undo()
        XCTAssertEqual(vm.project,base)
        vm.scrub(to:base.frameClock.seconds(12))
        vm.swapPoseSides()
        XCTAssertEqual(try image(vm.project,12),swap)
    }
}

extension PlaybackAppearanceAcceptanceTests {
    /// Exercise real private Metal surfaces and the production completion
    /// barrier without assuming an XCTest window is attached to a display.
    @MainActor
    func testPreviewFrameCachePreservesBGRAAndIgnoresStaleCompletion() async throws {
        let vm = AppModel()
        let renderer = try XCTUnwrap(vm.renderer)
        let queue = try XCTUnwrap(renderer.device.makeCommandQueue())
        let frames = renderer.previewFrames
        var project = Project(name:"Preview")
        project.canvasWidth = 320; project.canvasHeight = 180
        project.duration = 2; project.transparentBackground = true
        try project.setFrameRate(numerator:30_000,denominator:1001)
        let art = VectorArt(shapes:[VectorShape(fillHex:"#8C55DF",commands:Shapes.circle(center:Vec2(60,90),r:13))])
        project.layers = [Layer(name:"Marker",kind:.vector,art:art,bounds:art.bounds)]
        vm.project = project
        vm.onionSkin = false
        vm.currentTime = project.frameClock.seconds(12) + 0.002
        vm.applyPreviewCache(.limit(2))
        XCTAssertNil(vm.previewFrame)
        vm.isPlaying = true
        defer { vm.isPlaying = false; frames.clear() }
        XCTAssertEqual(vm.previewFrame?.frame,12)
        XCTAssertEqual(vm.canvasPose.time,project.frameClock.seconds(12),accuracy:1e-10)
        XCTAssertEqual(vm.pose.time,vm.currentTime,accuracy:1e-10)

        let source = try XCTUnwrap(Renderer.make())
        source.prepare(project:project)
        let expected = try XCTUnwrap(source.renderBGRA(project:project,time:vm.canvasPose.time,width:320,height:180))
        XCTAssertGreaterThan(expected[(90*320+60)*4+3],240)
        XCTAssertEqual(expected[3],0)
        let desc = MTLTextureDescriptor.texture2DDescriptor(pixelFormat:.bgra8Unorm,width:320,height:180,mipmapped:false)
        desc.storageMode = .shared
        let target = try XCTUnwrap(renderer.device.makeTexture(descriptor:desc))
        let region = MTLRegionMake2D(0,0,320,180)
        expected.withUnsafeBytes { data in
            target.replace(region:region,mipmapLevel:0,withBytes:data.baseAddress!,bytesPerRow:320*4)
        }
        let scope = PreviewFrameScope(document:vm.documentEpoch,revision:vm.revision,clock:project.frameClock,
                                      width:320,height:180,zoom:1,center:nil,rotation:0)
        frames.prepare(scope)
        let capture = try XCTUnwrap(queue.makeCommandBuffer())
        XCTAssertTrue(renderer.encodePreviewBlit(frame:12,target:target,command:capture,capture:true))
        XCTAssertEqual(frames.saved,0)
        XCTAssertEqual(frames.pending,1)
        capture.commit()
        for _ in 0..<200 where frames.pending != 0 { try await Task.sleep(nanoseconds:10_000_000) }
        guard capture.status == .completed else { XCTFail("No completed Metal write"); return }
        XCTAssertEqual(frames.saved,1)
        XCTAssertGreaterThan(frames.allocatedBytes,0)
        var actual = [UInt8](repeating:0,count:expected.count)
        actual.withUnsafeBytes { data in
            target.replace(region:region,mipmapLevel:0,withBytes:data.baseAddress!,bytesPerRow:320*4)
        }
        let replay = try XCTUnwrap(queue.makeCommandBuffer())
        XCTAssertFalse(renderer.encodePreviewBlit(frame:13,target:target,command:replay,capture:false))
        XCTAssertTrue(renderer.encodePreviewBlit(frame:12,target:target,command:replay,capture:false))
        replay.commit()
        for _ in 0..<200 where frames.hits == 0 { try await Task.sleep(nanoseconds:10_000_000) }
        XCTAssertEqual(frames.hits,1)
        guard replay.status == .completed else { XCTFail("No completed Metal read"); return }
        actual.withUnsafeMutableBytes { data in
            target.getBytes(data.baseAddress!,bytesPerRow:320*4,from:region,mipmapLevel:0)
        }
        XCTAssertTrue(expected == actual,"replay must preserve every BGRA byte")

        let oldRevision = vm.revision
        let late = try XCTUnwrap(queue.makeCommandBuffer())
        XCTAssertTrue(renderer.encodePreviewBlit(frame:13,target:target,command:late,capture:true))
        vm.project.backgroundHex = "#3377CC" // before changed()/revision bump
        XCTAssertEqual(vm.revision,oldRevision)
        XCTAssertEqual(frames.saved,0)
        late.commit()
        for _ in 0..<200 where frames.allocatedBytes != 0 { try await Task.sleep(nanoseconds:10_000_000) }
        XCTAssertEqual(frames.saved,0)
        XCTAssertEqual(frames.allocatedBytes,0)
        XCTAssertEqual(frames.hits,0)
        vm.onionSkin = true
        XCTAssertNil(vm.previewFrame)
        XCTAssertEqual(vm.canvasPose.time,vm.currentTime,accuracy:1e-10)
    }

    func testIntentionalBlankExposuresDoNotInvalidateTheScene() async throws {
        var p = Project(name:"Blank exposure")
        p.canvasWidth = 160; p.canvasHeight = 96; p.duration = 1; p.fps = 24
        p.transparentBackground = true
        let plate = VectorArt(shapes:[VectorShape(fillHex:"#00FF00",
            commands:Shapes.circle(center:Vec2(24,48),r:10))])
        p.layers = [Layer(name:"Plate",kind:.vector,art:plate,bounds:plate.bounds),
                    Layer(name:"Erased",kind:.vector,art:VectorArt(shapes:[]))]
        let root = try CelExposure.create(name:"Blink",in:&p)
        let times = [0,1,2].map { p.frameClock.seconds($0) }
        let ink = VectorShape(fillHex:"#FF0000",commands:Shapes.circle(center:Vec2(108,48),r:12))
        try CelExposure.append(ink,rootID:root,at:times[1],in:&p)
        try CelExposure.stamp(rootID:root,at:times[2],mode:.blank,in:&p)
        let saved = try ProjectFile.decode(JSONEncoder().encode(p))
        let blank = try XCTUnwrap(CelExposure.active(rootID:root,at:0,in:saved))
        XCTAssertNil(blank.art)
        let pose = Pose(project:saved,time:0)
        XCTAssertTrue(pose.isVisible(blank) && pose.isBlankRenderDrawing(blank))
        XCTAssertTrue(pose.isBlankRenderDrawing(saved.layers[1]))
        XCTAssertFalse(pose.isBlankRenderDrawing(saved.layers[0]))
        let renderer = try XCTUnwrap(Renderer.make())
        renderer.prepare(project:saved,streamingShotAssets:true)
        let frames = try times.map { time in
            try XCTUnwrap(renderer.renderBGRA(project:saved,time:time,width:160,height:96))
        }
        let dot = (48*160+108)*4
        XCTAssertEqual(frames[0],frames[2])
        XCTAssertEqual(frames[0][dot+3],0)
        XCTAssertGreaterThan(frames[1][dot+2],245)
        for frame in frames { XCTAssertGreaterThan(frame[(48*160+24)*4+1],245) }
        let review = await ReviewPainter().image(saved,at:0)
        XCTAssertNotNil(review)
        let preview = try await DirectorPreviewBuilder().directorPreview(saved,times:times)
        XCTAssertEqual(preview.count,3)
        XCTAssertNotEqual(preview[0],preview[1])
    }

    func testMissingActivePlateRefusesReadbackAndAtomicDelivery() throws {
        var p = Project(name:"Missing active plate")
        p.canvasWidth = 160; p.canvasHeight = 96; p.duration = 1; p.fps = 24
        p.transparentBackground = true
        let box = Rect(minX:16,minY:12,maxX:144,maxY:84)
        let art = VectorArt(shapes:[VectorShape(fillHex:"#FF0000",commands:Shapes.rect(box))])
        let base = Layer(name:"Underlying ink",kind:.vector,art:art,bounds:art.bounds)
        let bad = Asset(name:"Truncated PNG",pngBase64:Data([137,80,78,71,13,10,26,10]).base64EncodedString())
        let times = [0,1,2].map { p.frameClock.seconds($0) }
        var top = Layer(name:"Not a backdrop",kind:.image,order:1,assetID:bad.id,bounds:box)
        top.anim.opacity.isDiscrete = true
        for (index,time) in times.enumerated() {
            top.anim.opacity.setKey(time:time,value:index == 1 ? 1 : 0,easing:.linear)
        }
        p.layers = [base,top]; p.assets = [bad]
        let renderer = try XCTUnwrap(Renderer.make())
        for streaming in [false,true] {
            renderer.prepare(project:p,streamingShotAssets:streaming)
            let first = try XCTUnwrap(renderer.renderBGRA(project:p,time:0,width:160,height:96))
            XCTAssertGreaterThan(first[(48*160+80)*4+2],245)
            XCTAssertNil(renderer.renderBGRA(project:p,time:times[1],width:160,height:96))
            XCTAssertNil(renderer.renderPixels(project:p,time:times[1],width:160,height:96))
            let after = try XCTUnwrap(renderer.renderBGRA(project:p,time:times[2],width:160,height:96))
            XCTAssertEqual(first,after,"a failed frame cannot poison the next valid sample")
        }
        XCTAssertThrowsError(try BucketCanvas.capture(layerID:base.id,time:times[1],in:p))
        let fm = FileManager.default
        let folder = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try fm.createDirectory(at:folder,withIntermediateDirectories:true)
        defer { try? fm.removeItem(at:folder) }
        let url = folder.appendingPathComponent("incomplete.zip")
        let request = FrameDeliveryRecipe(format:.tiff,sequence:true,from:0,through:2)
        var attempted = [Double]()
        XCTAssertThrowsError(try request.write(project:p,playhead:0,to:url,prepare:{ pass in
            renderer.prepare(project:pass,streamingShotAssets:true)
        },render:{ pass,t,w,h in
            attempted.append(t)
            guard let result = renderer.renderBGRA(project:pass,time:t,width:w,height:h) else {
                throw FrameDeliveryProblem.pixels
            }
            return result
        },progress:{ _ in })) { error in
            guard case FrameDeliveryProblem.pixels = error else { return XCTFail("Unexpected failure: \(error)") }
        }
        XCTAssertEqual(attempted,Array(times.prefix(2)))
        XCTAssertEqual(try fm.contentsOfDirectory(atPath:folder.path),[])
        p.layers[1] = Layer(name:"Missing type",kind:.text,order:1,bounds:box)
        renderer.prepare(project:p)
        XCTAssertNil(renderer.renderBGRA(project:p,time:0,width:160,height:96))
    }

    func testFirstExposedFrameLoadsImageAndTextWithoutAnExtraTick() throws {
        var p = Project(name:"Hard cut")
        p.canvasWidth = 160; p.canvasHeight = 96; p.duration = 1; p.fps = 24
        p.transparentBackground = true
        let pixels = [UInt8](repeating:255,count:16*16*4)
        let png = try SequencePNG.encodeStraight(pixels,width:16,height:16,color:.linearSRGB)
        let asset = Asset(name:"White",pngBase64:png.base64EncodedString())
        let image = Layer(name:"Image",kind:.image,assetID:asset.id,
                          bounds:Rect(minX:8,minY:16,maxX:64,maxY:80))
        let title = Layer(name:"Title",kind:.text,order:1,bounds:Rect(minX:80,minY:16,maxX:152,maxY:80),
                          text:TextSpec(text:"HI",fontSize:36,colorHex:"#FFFFFF"))
        p.layers = [image,title]; p.assets = [asset]
        let times = [0,1,2].map { p.frameClock.seconds($0) }
        for i in p.layers.indices {
            p.layers[i].anim.opacity.isDiscrete = true
            for (index,t) in times.enumerated() {
                p.layers[i].anim.opacity.setKey(time:t,value:index == 1 ? 1 : 0)
            }
        }
        let renderer = try XCTUnwrap(Renderer.make())
        renderer.prepare(project:p,streamingShotAssets:true)
        for index in [0,1,2,1] {
            let bytes = try XCTUnwrap(renderer.renderBGRA(project:p,time:times[index],width:160,height:96))
            for layer in p.layers {
                XCTAssertEqual(renderer.cache.asset(for:layer.id) != nil,index == 1)
                XCTAssertFalse(renderer.cache.isPending(layer.id))
            }
            XCTAssertEqual(bytes[(48*160+32)*4+3],index == 1 ? 255 : 0)
            var titlePixels = 0
            for y in 0..<96 { for x in 80..<160 where bytes[(y*160+x)*4+3] > 128 { titlePixels += 1 } }
            XCTAssertEqual(titlePixels > 0,index == 1)
        }
    }

    func testReopenedSeamHidesOnlyPaintAndRecoversInMetal() throws {
        var p = Project(name:"Moving seam")
        p.canvasWidth = 160; p.canvasHeight = 96; p.duration = 1; p.fps = 24
        p.transparentBackground = true
        func rim(_ gap:Double) -> VectorArt {
            let path:[PathCommand] = [.move(Vec2(24,18)),.line(Vec2(136,18)),.line(Vec2(136,78)),
                                      .line(Vec2(24,78)),.line(Vec2(24,18+gap))]
            return VectorArt(shapes:[VectorShape(fillHex:"#00000000",strokeHex:"#0000FF",strokeWidth:4,
                                                commands:path)])
        }
        let closed = rim(2)
        var layer = Layer(name:"Rim",kind:.vector,art:closed,bounds:closed.bounds)
        let times = [0,1,2].map { p.frameClock.seconds($0) }
        try layer.keyVectorArt(closed,at:times[0],easing:.linear)
        try layer.keyVectorArt(rim(3),at:times[1],easing:.linear)
        try layer.keyVectorArt(closed,at:times[2],easing:.linear)
        p.layers = [layer]
        try VectorBucket.apply(layerID:layer.id,seed:Vec2(80,48),gap:0,color:"#FF0000",mode:.seam,in:&p)
        let saved = try ProjectFile.decode(JSONEncoder().encode(p))
        XCTAssertEqual(saved.layers[0].pointAnimation?.keys,layer.pointAnimation?.keys)
        XCTAssertTrue(saved.layers[0].art?.shapes.first?.commands.isEmpty == true)
        let renderer = try XCTUnwrap(Renderer.make())
        renderer.prepare(project:saved,streamingShotAssets:true)
        for index in [0,1,2,1,0] {
            let frame = try XCTUnwrap(renderer.renderBGRA(project:saved,time:times[index],width:160,height:96))
            let center = (48*160+80)*4
            XCTAssertEqual(frame[center+3],index == 1 ? 0 : 255)
            XCTAssertEqual(frame[center+2],index == 1 ? 0 : 255)
            XCTAssertGreaterThan(frame[(48*160+24)*4],240,"source line stays blue even when the seam opens")
        }
    }
}
