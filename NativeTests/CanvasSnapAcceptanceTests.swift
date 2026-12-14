import XCTest
@testable import Animuse

final class CanvasSnapAcceptanceTests: XCTestCase {
    func testGridAlignmentReopensAndMovesNativePixels() throws {
        var p = Project(name:"Native grid")
        p.canvasWidth = 96; p.canvasHeight = 72; p.duration = 1; p.fps = 12
        p.transparentBackground = true
        let art = VectorArt(shapes:[VectorShape(fillHex:"#FA4030",commands:Shapes.circle(center:Vec2(21,27),r:2.5))])
        let layer = Layer(name:"Dot",kind:.vector,art:art,pivot:Vec2(21,27),bounds:art.bounds)
        p.layers = [layer]
        XCTAssertEqual(try CanvasSnap.alignLayers(ids:[layer.id],primary:layer.id,preset:.grid16,time:0,in:&p),1)
        let reopened = try ProjectFile.decode(JSONEncoder().encode(p))
        let pose = Pose(project:reopened,time:0)
        let m = try XCTUnwrap(pose.layerTransform[layer.id])
        XCTAssertEqual(m.apply(layer.pivot),Vec2(16,32))
        let renderer = try XCTUnwrap(Renderer.make())
        renderer.prepare(project:reopened)
        let pixels = try XCTUnwrap(renderer.renderBGRA(project:reopened,time:0,width:96,height:72))
        XCTAssertGreaterThan(pixels[(32*96+16)*4+3],230)
        XCTAssertLessThan(pixels[(27*96+21)*4+3],3)
    }
}

extension CanvasSnapAcceptanceTests {
    @MainActor
    func testProjectedKnotGestureIsOneUndoAndSurvivesMetalReadback() throws {
        let vm = AppModel()
        let oldPreset = vm.canvasSnap
        defer { vm.canvasSnap = oldPreset }
        var p = Project(name:"Native projected knot")
        p.canvasWidth = 320; p.canvasHeight = 192; p.duration = 2; p.fps = 24; p.transparentBackground = true
        let parent = Layer(name:"Folder",kind:.group)
        var bone = Bone(name:"Wing",head:Vec2(64,96),length:128)
        bone.anim.rotation.setKey(time:0,value:3)
        p.bones = [bone]
        let art = VectorArt(shapes:[VectorShape(fillHex:"#FFA038",commands:Shapes.polygon([
            Vec2(64,42),Vec2(185,87),Vec2(64,150)]))])
        var layer = Layer(name:"Kite",kind:.vector,parentID:parent.id,order:1,art:art,bounds:art.bounds,boundBoneIDs:[bone.id])
        layer.planeDistance = 10; p.layers = [parent,layer]
        try Camera3DEdit.key(.orbitYaw,12).apply(to:&p,at:0)
        vm.project = p; vm.changed(); vm.selection = .layer(layer.id)
        vm.tool = .points; vm.pointMode = .move; vm.canvasSnap = .grid16
        vm.currentTime = 1; vm.viewRotation = 0.35; vm.viewZoom = 1.25
        let size = CGSize(width:640,height:384)
        let view = vm.viewState(pose:vm.pose,size:size)
        let ref = PointRef(shape:0,command:1,role:.anchor)
        let world = try XCTUnwrap(vm.editablePoints().first { $0.ref == ref }?.position)
        vm.toolBegan(at:view.screen(fromWorld:world),size:size)
        vm.toolChanged(at:view.screen(fromWorld:Vec2(257,94)),size:size)
        XCTAssertEqual(vm.project,p)
        XCTAssertEqual(vm.pointSnapDrag?.hit.ref,ref)
        vm.toolEnded()
        let saved = try ProjectFile.decode(JSONEncoder().encode(vm.project))
        XCTAssertEqual(saved.layers[1].art,art)
        XCTAssertEqual(saved.layers[1].pointAnimation?.keys.map(\.time),[0,1])
        let renderer = try XCTUnwrap(Renderer.make())
        renderer.prepare(project:saved)
        let before = try XCTUnwrap(renderer.renderBGRA(project:saved,time:0,width:320,height:192))
        let after = try XCTUnwrap(renderer.renderBGRA(project:saved,time:1,width:320,height:192))
        let index = (96*320 + 228)*4+3
        XCTAssertLessThan(before[index],4)
        XCTAssertGreaterThan(after[index],230)
        vm.undo(); XCTAssertEqual(vm.project,p)
        vm.redo(); XCTAssertEqual(vm.project,saved)
    }
}
