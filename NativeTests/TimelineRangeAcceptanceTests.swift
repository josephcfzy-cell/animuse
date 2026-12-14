import XCTest
@testable import Animuse

/// Requires an iOS app host; syntax validation cannot substitute for Metal,
/// CADisplayLink, or the real AppModel review lifecycle.
final class TimelineRangeAcceptanceTests: XCTestCase {
    @MainActor private func isolated(_ p:Project) -> AppModel {
        let vm = AppModel()
        vm.pause()
        vm.autosaveWork?.cancel()
        vm.documentHandle = nil   // Never autosave this fixture over the open document.
        vm.documentEpoch = UUID()
        vm.documentName = p.name
        vm.project = p
        vm.history = History()
        vm.plannerKind = .builtin
        vm.scrub(to:0)
        return vm
    }

    @MainActor
    func testFractionalPreviewRangeSurvivesSaveUndoAndReopen() throws {
        var base = Project(name:"Range fixture")
        try base.setFrameRate(numerator:24000,denominator:1001)
        base.duration = base.frameClock.seconds(1080)
        let vm = isolated(base)
        defer { vm.pause() }
        let area = Project.PreviewRange(first:1000,last:1011)
        vm.setTimelinePreview(area,loop:false)
        XCTAssertFalse(vm.project.loop)
        XCTAssertEqual(vm.currentTime,base.frameClock.seconds(1000))
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString+".animuse-pack")
        defer { try? FileManager.default.removeItem(at:url) }
        try ProjectPack.save(vm.project,audioURL:nil,to:url)
        let reopened = try ProjectPack.load(Data(contentsOf:url)).0
        XCTAssertEqual(reopened,vm.project)
        XCTAssertEqual(reopened.previewRange,area)
        let bounds = try XCTUnwrap(reopened.previewTimes)
        XCTAssertEqual(bounds.end,base.frameClock.seconds(1012))
        vm.undo()
        XCTAssertEqual(vm.project,base)
        vm.redo()
        XCTAssertEqual(vm.project,reopened)
        vm.scrub(to:0)
        vm.play()
        XCTAssertTrue(vm.isPlaying)
        XCTAssertEqual(vm.currentTime,bounds.start)
        vm.stepFrames(1)
        XCTAssertFalse(vm.isPlaying)
        XCTAssertEqual(vm.currentTime,base.frameClock.seconds(1001))
        let edge = PlaybackClock.advance(from:bounds.stop,by:base.frameClock.seconds(1),
                                         duration:base.duration,loop:vm.project.loop,area:bounds)
        XCTAssertTrue(edge.stopped)
        XCTAssertEqual(edge.time,bounds.stop)
    }

    @MainActor
    func testReviewedColumnMoveChangesPoseAndRejectsStaleCommit() async throws {
        var base = Project(name:"Column fixture")
        base.canvasWidth = 192; base.canvasHeight = 128
        base.duration = 2; base.transparentBackground = true
        try base.setFrameRate(numerator:24000,denominator:1001)
        let t = base.frameClock.seconds(12)
        for y in [40.0,88.0] {
            let art = VectorArt(shapes:[VectorShape(fillHex:"#23D194",commands:Shapes.circle(center:Vec2(30,y),r:6))])
            var layer = Layer(name:"Ball \(y)",kind:.vector,order:base.layers.count,art:art,bounds:art.bounds)
            layer.anim.x.keys = [.init(time:0,value:0,easing:.linear),.init(time:t,value:80)]
            base.layers.append(layer)
        }
        let vm = isolated(base)
        defer { vm.pause() }
        let command = "移动键列 全部图层 12帧起 1帧 到24帧"
        await vm.sendChat(command)
        let stale = try XCTUnwrap(vm.pendingStudioReview)
        XCTAssertEqual(vm.project,base)
        vm.mutate(label:"Intervening change",coalesce:0) { $0.loop.toggle() }
        let intervening = vm.project
        vm.finishStudioReview(stale,apply:true)
        XCTAssertEqual(vm.project,intervening)
        vm.undo()
        XCTAssertEqual(vm.project,base)
        await vm.sendChat(command)
        let accepted = try XCTUnwrap(vm.pendingStudioReview)
        vm.finishStudioReview(accepted,apply:true)
        XCTAssertEqual(vm.project,accepted.proposed)
        XCTAssertFalse(vm.isPlaying)
        XCTAssertEqual(vm.currentTime,base.frameClock.seconds(24))
        let reopened = try ProjectFile.decode(JSONEncoder().encode(vm.project))
        let renderer = try XCTUnwrap(Renderer.make())
        renderer.prepare(project:reopened)
        let pose = Pose(project:reopened,time:t)
        let pixels = try XCTUnwrap(renderer.renderBGRA(project:reopened,time:t,width:192,height:128))
        for (index,y) in [40,88].enumerated() {
            let layer = reopened.layers[index]
            XCTAssertEqual(layer.anim.x.keys.last?.id,base.layers[index].anim.x.keys.last?.id)
            let transform = try XCTUnwrap(pose.layerTransform[layer.id])
            XCTAssertEqual(transform.apply(Vec2(30,Double(y))).x,70,accuracy:1e-7)
            XCTAssertGreaterThan(pixels[(y*192+70)*4+3],230)
            XCTAssertLessThan(pixels[(y*192+110)*4+3],3)
        }
        vm.undo()
        XCTAssertEqual(vm.project,base)
        renderer.prepare(project:vm.project)
        let restored = try XCTUnwrap(renderer.renderBGRA(project:vm.project,time:t,width:192,height:128))
        XCTAssertGreaterThan(restored[(40*192+110)*4+3],230)
        XCTAssertLessThan(restored[(40*192+70)*4+3],3)
    }
}

extension TimelineRangeAcceptanceTests {
    @MainActor
    func testAutoFreezePoseKeysHoldAndMetalAfterReopen() async throws {
        var base = Project(name:"T05 two-stage pose")
        base.canvasWidth = 320; base.canvasHeight = 180
        base.fps = 24; base.duration = 2; base.transparentBackground = true
        let root = Bone(name:"演员",head:Vec2(145,88))
        let leg = Bone(name:"左腿",parentID:root.id,head:Vec2(-75,48))
        let hand = Bone(name:"左臂",parentID:root.id,head:Vec2(68,18))
        let spectator = Bone(name:"旁观者",head:Vec2(280,55))
        base.bones = [root,leg,hand,spectator]
        let arm = VectorArt(shapes:[VectorShape(fillHex:"#FF1515",commands:Shapes.circle(center:Vec2(213,106),r:10))])
        base.layers = [Layer(name:"手",kind:.vector,art:arm,bounds:arm.bounds,boundBoneIDs:[hand.id],bindingMode:.rigid)]
        let vm = isolated(base), clock = base.frameClock
        defer { vm.pause(); vm.autosaveWork?.cancel() }
        vm.setAutoFreezePoses(true)
        vm.scrub(to:clock.seconds(20))
        vm.setBoneValue(leg.id,.x,40)
        let f20 = vm.project
        XCTAssertEqual(f20.bones[2].anim.y.keys.map(\.time),[0,clock.seconds(20)])
        vm.scrub(to:0)
        let prompt = "姿势打键 左臂 第40帧 Y -60；区间定姿 左臂 24到33帧"
        await vm.sendChat(prompt)
        let proposal = try XCTUnwrap(vm.pendingStudioReview)
        XCTAssertEqual(vm.project,f20)
        vm.finishStudioReview(proposal,apply:true)
        XCTAssertEqual(vm.project,proposal.proposed)
        XCTAssertEqual(vm.project.bones[3],spectator)
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString+".animuse-pack")
        defer { try? FileManager.default.removeItem(at:url) }
        try ProjectPack.save(vm.project,audioURL:nil,to:url)
        let reopened = try ProjectPack.load(Data(contentsOf:url)).0
        XCTAssertEqual(reopened,vm.project)
        XCTAssertEqual(reopened.autoFreezePoses,true)
        vm.undo(); XCTAssertEqual(vm.project,f20)
        vm.redo(); XCTAssertEqual(vm.project,reopened)
        let renderer = try XCTUnwrap(Renderer.make())
        XCTAssertNil(renderer.setupError)
        renderer.prepare(project:reopened)
        for (frame,expected) in [(0,106.0),(20,106.0),(24,94.0),(33,94.0),(34,64.0),(40,46.0)] {
            let bgra = try XCTUnwrap(renderer.renderBGRA(project:reopened,time:clock.seconds(frame),width:320,height:180))
            XCTAssertEqual(bgra.count,320*180*4)
            var count = 0, y = 0.0
            for n in 0..<(bgra.count/4) {
                let i = 4*n
                guard bgra[i+2] > 190, bgra[i+1] < 90, bgra[i] < 90, bgra[i+3] > 240 else { continue }
                count += 1; y += Double(n/320) + 0.5
            }
            XCTAssertTrue((225...365).contains(count),"missing hand F\(frame)")
            XCTAssertEqual(y/Double(max(1,count)),expected,accuracy:1.5,"hand Y F\(frame)")
        }
    }
}
