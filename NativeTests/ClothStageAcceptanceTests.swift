import XCTest
@testable import Animuse

/// The center of the cloth must actually reveal transparency after the seam
/// opens. No host, raster fallback or mocked renderer in this Apple test.
final class ClothStageAcceptanceTests: XCTestCase {
    func testClothPromptPackAndMetal() async throws {
        var p = Project(name:"绯幕")
        p.canvasWidth = 320; p.canvasHeight = 180; p.fps = 24; p.duration = 2
        p.transparentBackground = true
        let bounds = Rect(center:Vec2(160,70),size:Vec2(80,80))
        let art = VectorArt(shapes:[VectorShape(fillHex:"#FF0000",commands:Shapes.rect(bounds))])
        p.layers = [Layer(name:"绸",kind:.vector,art:art,pivot:bounds.center,bounds:art.bounds)]
        let request = "布面烘焙 绸 0到24帧 4x4 钉0,4 缝2 定帧8 断5 风0 重力120 外拉60 刚度0.55 阻尼4 地面0"
        let plan = try XCTUnwrap(StudioPhrases.plan(request))
        XCTAssertEqual(plan.actions.map(\.preset),["cloth_bake"])
        let staged = await PreparedPlan.prepareForEditor(plan,project:p,at:0)
        let id = UUID()
        let review = try XCTUnwrap(StudioReview(staged,original:p,epoch:id,revision:2,request:request,
                                                at:0,inChat:true,wasPlaying:false))
        var history = History()
        XCTAssertNil(review.accept(current:p,time:0,epoch:id,revision:3,history:&history))
        XCTAssertFalse(history.canUndo)
        let accepted = try XCTUnwrap(review.accept(current:p,time:0,epoch:id,revision:2,history:&history))
        XCTAssertEqual(review.proposed,accepted)
        XCTAssertEqual(history.undo(current:accepted,time:0)?.0,p)
        XCTAssertEqual(history.redo(current:p,time:0)?.0,accepted)
        let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString+".animuse-pack")
        defer { try? FileManager.default.removeItem(at:file) }
        try ProjectPack.save(accepted,audioURL:nil,to:file)
        let result = try ProjectPack.load(Data(contentsOf:file)).0
        XCTAssertEqual(accepted,result)
        let renderer = try XCTUnwrap(Renderer.make())
        renderer.prepare(project:result)
        for f in [0,8,24,8,24] {
            let time = result.frameClock.seconds(f)
            let frame = try XCTUnwrap(renderer.renderBGRA(project:result,time:time,width:320,height:180))
            let cloth = try XCTUnwrap(ClothStage.read(result.layers[0],at:time))
            let k = (90*320+160)*4
            if f <= 8 {
                XCTAssertEqual(cloth.open,0)
                XCTAssertGreaterThan(frame[k+2],245)
                XCTAssertGreaterThan(frame[k+3],245)
            } else {
                XCTAssertEqual(cloth.open,5)
                XCTAssertGreaterThan(cloth.maxGap,5)
                XCTAssertLessThan(frame[k+3],8)
            }
            // A missing asset cannot pass by returning a transparent frame.
            let red = stride(from:0,to:frame.count,by:4).filter { frame[$0+2] > 220 && frame[$0+3] > 220 }.count
            XCTAssertGreaterThan(red,5400)
            XCTAssertLessThan(red,7200)
        }
    }
}
