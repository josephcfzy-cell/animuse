import XCTest
@testable import Animuse

/// This is an Apple-only gate; the Linux suite exercises the same draw slots
/// and two other renderers, not the native GPU or the application UI.
final class InkFlow21AcceptanceTests: XCTestCase {
    @MainActor func testAlternatingRevealAndMotionBoilReachMetal() throws {
        let tip = VectorShape(fillHex:"#00000000",strokeHex:"#CE833D",strokeWidth:10,commands:[
            .move(Vec2(20,24)),.line(Vec2(212,24)),
            .move(Vec2(20,76)),.line(Vec2(212,76))
        ])
        let art = VectorArt(shapes:[tip])
        var p = Project(name:"双线测试")
        p.canvasWidth = 256; p.canvasHeight = 128; p.duration = 1.5; p.fps = 24; p.transparentBackground = true
        p.layers = [Layer(name:"潮汐",kind:.vector,art:art,pivot:art.bounds.center,bounds:art.bounds)]
        let plan = try XCTUnwrap(StudioPhrases.plan("描边进度 潮汐 0 0到0 分笔交替；第1秒描边进度 潮汐 0 0到1 分笔交替"))
        XCTAssertEqual(plan.actions.count,2)
        for action in plan.actions {
            XCTAssertEqual(StudioSuite.apply(action,at:action.start,in:&p).status,"ok")
        }
        let gpu = try XCTUnwrap(Renderer.make())
        XCTAssertNil(gpu.setupError)
        let reloaded = try ProjectFile.decode(JSONEncoder().encode(p))
        gpu.prepare(project:reloaded)
        let mid = try XCTUnwrap(gpu.renderBGRA(project:reloaded,time:0.5,width:256,height:128))
        func alpha(_ x:Int,_ y:Int) -> UInt8 { mid[4*(y*256+x)+3] }
        XCTAssertGreaterThan(alpha(44,24),240); XCTAssertLessThan(alpha(188,24),8)
        XCTAssertGreaterThan(alpha(188,76),240); XCTAssertLessThan(alpha(44,76),8)
        try p.layers[0].clearInk(shape:0)
        try p.layers[0].setInkBrush(shape:0,jitter:3,widthNoise:0.3,colorNoise:0.5,seed:31,fps:0)
        try p.layers[0].setInkRedraw(shape:0,everyFrames:0)
        for (f,x) in [(0,0),(6,0),(12,12),(18,12),(24,0)] {
            p.layers[0].anim.x.setKey(time:Double(f)/24,value:Double(x),easing:.linear)
        }
        let moving = try ProjectFile.decode(JSONEncoder().encode(p))
        gpu.prepare(project:moving)
        func stripe(_ frame:Int,_ dx:Int) throws -> [UInt8] {
            let rgb = try XCTUnwrap(gpu.renderBGRA(project:moving,time:Double(frame)/24,width:256,height:128))
            let begin = (24*256+24+dx)*4
            return Array(rgb[begin..<(begin+180*4)])
        }
        let home = try stripe(0,0), away = try stripe(12,12)
        XCTAssertEqual(try stripe(18,12),away)
        XCTAssertEqual(try stripe(24,0),home)
        XCTAssertEqual(try stripe(6,0),home)
        XCTAssertNotEqual(home,away)
        XCTAssertGreaterThan(home.filter({ $0 > 0 }).count,180)
    }
}

extension InkFlow21AcceptanceTests {
    @MainActor func testReviewedArcKnotsAnimateOnMetal() async throws {
        let line = VectorShape(fillHex:"#00000000",strokeHex:"#303030",strokeWidth:2,
                               commands:Shapes.line(Vec2(20,64),Vec2(236,64)))
        let art = VectorArt(shapes:[line])
        var project = Project(name:"线稿")
        project.canvasWidth = 256; project.canvasHeight = 128; project.fps = 24
        project.duration = 2; project.transparentBackground = true
        project.layers = [Layer(name:"波纹",kind:.vector,art:art,bounds:art.bounds)]
        let vm = AppModel()
        vm.project = project
        for text in ["沿线笔压 波纹 0 布点 0,2,#FF0000 0.5,44,#00FF00 1,2,#FF0000",
                     "沿线笔压 波纹 0 布点@24 0,2,#FF0000 0.5,6,#0000FF 1,2,#FF0000"] {
            let old = vm.project
            await vm.sendChat(text)
            let review = try XCTUnwrap(vm.pendingStudioReview)
            XCTAssertEqual(vm.project,old)
            vm.finishStudioReview(review,apply:true)
            vm.pause()
        }
        let reopened = try ProjectFile.decode(JSONEncoder().encode(vm.project))
        XCTAssertEqual(reopened.layers.first?.art?.shapes.first?.ink?.stops.count,6)
        let gpu = try XCTUnwrap(Renderer.make())
        gpu.prepare(project:reopened)
        let first = try XCTUnwrap(gpu.renderBGRA(project:reopened,time:0,width:256,height:128))
        let last = try XCTUnwrap(gpu.renderBGRA(project:reopened,time:1,width:256,height:128))
        let edge = 4*(76*256+128), center = 4*(64*256+128)
        XCTAssertGreaterThan(first[edge+3],200)
        XCTAssertLessThan(last[edge+3],5)
        XCTAssertGreaterThan(first[center+1],200)
        XCTAssertGreaterThan(last[center],200)
        vm.undo(); vm.undo()
        XCTAssertEqual(vm.project,project)
    }
}
