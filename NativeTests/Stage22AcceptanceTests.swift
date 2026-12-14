import XCTest
import UIKit
@testable import Animuse

final class Stage22AcceptanceTests: XCTestCase {
    @MainActor
    func testPaletteRenderAndUndo() async throws {
        var project = Project(name:"Stage22")
        project.canvasWidth = 128; project.canvasHeight = 96; project.duration = 2; project.fps = 24
        let rect = Rect(center:Vec2(64,48),size:Vec2(96,56))
        let art = VectorArt(shapes:[VectorShape(fillHex:"#123456",commands:Shapes.rect(rect))])
        let layer = Layer(name:"星",kind:.vector,art:art,pivot:rect.center,bounds:rect)
        project.layers = [layer]
        let vm = AppModel()
        vm.project = project; vm.plannerKind = .builtin
        let renderer = try XCTUnwrap(Renderer.make())
        func frame(_ p:Project) throws -> [UInt8] {
            renderer.prepare(project:p)
            return try XCTUnwrap(renderer.renderBGRA(project:p,time:1,width:128,height:96))
        }
        let before = try frame(project)
        let prompt = "新建色板 夜景 #102030 #FBA842；色板上色 星 0 填充 夜景 1"
        await vm.sendChat(prompt)
        let review = try XCTUnwrap(vm.pendingStudioReview)
        XCTAssertEqual(vm.project,project)
        vm.finishStudioReview(review,apply:true)
        let copy = try ProjectFile.decode(JSONEncoder().encode(vm.project))
        XCTAssertEqual(copy.swatchBook?.selected,"夜景")
        XCTAssertEqual(copy.layers.first?.art?.shapes.first?.fillHex,"#FBA842")
        let painted = try frame(copy)
        XCTAssertNotEqual(before,painted)
        let index = (48*128+64)*4
        XCTAssertGreaterThan(painted[index+2],painted[index])
        let bend = "第1秒横向弯曲 星 0:全部 48度"
        await vm.sendChat(bend)
        let keyed = try XCTUnwrap(vm.pendingStudioReview)
        vm.finishStudioReview(keyed,apply:true)
        let reopened = try ProjectFile.decode(JSONEncoder().encode(vm.project))
        XCTAssertNotNil(reopened.layers.first?.pointAnimation?.key(at:1))
        XCTAssertNotEqual(try frame(reopened),painted)
        vm.undo(); XCTAssertEqual(vm.project,copy)
        vm.undo(); XCTAssertEqual(vm.project,project)
    }

    @MainActor
    func testImagePaletteUsesOnlyEmbeddedPixels() throws {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1; format.opaque = false; format.preferredRange = .standard
        let png = UIGraphicsImageRenderer(size:CGSize(width:64,height:64),format:format).pngData { ctx in
            UIColor.red.setFill()
            ctx.fill(CGRect(x:0,y:0,width:40,height:64))
            UIColor.blue.setFill()
            ctx.fill(CGRect(x:40,y:0,width:12,height:64))
        }
        var project = Project(name:"Palette")
        let asset = Asset(name:"Reference",pngBase64:png.base64EncodedString())
        project.assets = [asset]
        var layer = Layer(name:"参考",kind:.image,bounds:Rect(center:Vec2(32,32),size:Vec2(64,64)))
        layer.assetID = asset.id; project.layers = [layer]
        try SwatchBook.apply(.collect("主色",layer.id),in:&project)
        XCTAssertEqual(project.swatchBook?.current?.colors,["#FF0000","#0000FF"])
        XCTAssertEqual(project.layers,[layer]); XCTAssertEqual(project.assets,[asset])
    }
}
