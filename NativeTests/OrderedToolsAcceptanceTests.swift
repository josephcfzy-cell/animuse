import XCTest
@testable import Animuse

final class OrderedToolsAcceptanceTests: XCTestCase {
    @MainActor func testToolFinderSearchIsLocalAndResolvesChineseLabel() async throws {
        let vm = AppModel()
        let p = Project(name:"Tool finder")
        vm.project = p; vm.plannerKind = .builtin
        await vm.sendChat("查找AI工具 样式")
        let lookup = try XCTUnwrap(vm.pendingStudioHandoff)
        guard case .inspection(let result) = lookup.kind else { XCTFail("Expected read-only search"); return }
        XCTAssertTrue(result.contains("style_link")); XCTAssertTrue(result.contains("下一页"))
        XCTAssertEqual(vm.project,p); XCTAssertFalse(vm.history.canUndo)
        vm.finishStudioHandoff(lookup,confirm:false)
        await vm.generateAnimation("检查AI工具 关联共享样式",inChat:false)
        let details = try XCTUnwrap(vm.pendingStudioHandoff)
        guard case .inspection(let contract) = details.kind else { XCTFail("Expected read-only contract"); return }
        XCTAssertTrue(contract.contains("style_link")); XCTAssertTrue(contract.contains("needs_shared_style"))
        XCTAssertEqual(vm.project,p); XCTAssertFalse(vm.history.canUndo)
        vm.finishStudioHandoff(details,confirm:false)
    }

    @MainActor func testOrderedPlanningRequiresReviewAndPaintsReopenedProject() async throws {
        let vm = AppModel()
        var p = Project(name:"Ordered studio edits")
        p.canvasWidth = 320; p.canvasHeight = 180; p.duration = 2
        p.transparentBackground = true
        let r = Rect(center:Vec2(100,85),size:Vec2(120,90))
        let art = VectorArt(shapes:[VectorShape(fillHex:"#23354C",commands:Shapes.rect(r))])
        p.layers = [Layer(name:"窗口",kind:.vector,art:art,pivot:r.center,bounds:art.bounds)]
        vm.project = p
        vm.plannerKind = .builtin
        let phrase = "：新建共享样式 黄昏 填色:#FA7534；关联共享样式 窗口 0 黄昏 填色"
        await vm.sendChat("仅用工具 style_link,style_new" + phrase)
        XCTAssertNil(vm.pendingStudioReview)
        XCTAssertEqual(vm.project,p)
        let valid = "仅用工具 style_new,style_link" + phrase
        await vm.generateAnimation(valid,inChat:false)
        let draft = try XCTUnwrap(vm.pendingStudioReview)
        XCTAssertEqual(vm.project,p)
        vm.finishStudioReview(draft,apply:false)
        XCTAssertEqual(vm.project,p)
        await vm.sendChat(valid)
        let next = try XCTUnwrap(vm.pendingStudioReview)
        vm.finishStudioReview(next,apply:true)
        XCTAssertEqual(vm.lastStudioReceipt?.tools,["style_new","style_link"])
        let reopened = try ProjectFile.decode(JSONEncoder().encode(vm.project))
        let renderer = try XCTUnwrap(Renderer.make())
        renderer.prepare(project:reopened)
        let pixels = Array(try XCTUnwrap(renderer.renderBGRA(project:reopened,time:0,width:320,height:180)))
        let index = 4 * (85 * 320 + 100)
        XCTAssertGreaterThanOrEqual(pixels.count,index+4)
        guard pixels.count >= index+4 else { return }
        XCTAssertLessThanOrEqual(abs(Int(pixels[index])-52),1)
        XCTAssertLessThanOrEqual(abs(Int(pixels[index+1])-117),1)
        XCTAssertLessThanOrEqual(abs(Int(pixels[index+2])-250),1)
        XCTAssertEqual(pixels[index+3],255)
        vm.undo()
        XCTAssertEqual(vm.project,p)
    }
}
