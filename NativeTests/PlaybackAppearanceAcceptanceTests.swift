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
}
