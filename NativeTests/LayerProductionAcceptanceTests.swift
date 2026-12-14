import XCTest
@testable import Animuse

final class LayerProductionAcceptanceTests: XCTestCase {
    @MainActor
    func testMetadataSearchOneUndoAndNeverEntersPicture() throws {
        let art = VectorArt(shapes:[VectorShape(fillHex:"#3498EE",commands:Shapes.circle(center:Vec2(32,32),r:20))])
        var p = Project(name:"Layer metadata")
        p.canvasWidth = 64; p.canvasHeight = 64; p.duration = 1; p.fps = 12
        let layer = Layer(name:"Café", kind:.vector, art:art, bounds:art.bounds, tags:["engine:sample"])
        p.layers = [layer]
        let vm = AppModel()
        vm.project = p
        let epoch = vm.documentEpoch, revision = vm.revision
        let renderer = try XCTUnwrap(Renderer.make())
        renderer.prepare(project:p)
        let original = try XCTUnwrap(renderer.renderBGRA(project:p,time:0,width:64,height:64))
        XCTAssertEqual(try vm.editLayerProduction(.replace(ids:[layer.id],tags:["Décor"],note:"review me",color:.red),
                                                  epoch:epoch,revision:revision),1)
        let saved = try ProjectFile.decode(JSONEncoder().encode(vm.project))
        XCTAssertEqual(try LayerMetadataEdit.search(.init(text:"CAFE REVIEW",tags:["decor"],color:.red),in:saved).map(\.id),[layer.id])
        XCTAssertEqual(saved.layers[0].tags,["engine:sample"])
        XCTAssertEqual(original,try XCTUnwrap(renderer.renderBGRA(project:saved,time:0,width:64,height:64)))
        XCTAssertThrowsError(try vm.editLayerProduction(.clear(ids:[layer.id]),epoch:epoch,revision:revision))
        vm.undo()
        XCTAssertNil(vm.project.layers[0].production)
    }
}
