import XCTest
@testable import Animuse

final class VectorBrushAcceptanceTests: XCTestCase {
    func testEditablePressureAndErasureMetal() throws {
        var p = Project(name:"pressure brush")
        p.canvasWidth = 256; p.canvasHeight = 128; p.duration = 1; p.fps = 24
        p.transparentBackground = true
        let id = try VectorBrush.apply(layerID:nil,tip:.blob,points:[Vec2(28,64),Vec2(205,64)],
                                       pressure:[0.15,1],width:54,color:"#F5582D",in:&p)
        let renderer = try XCTUnwrap(Renderer.make())
        func pixels(_ p:Project) throws -> [UInt8] {
            renderer.prepare(project:p)
            return Array(try XCTUnwrap(renderer.renderBGRA(project:p,time:0,width:256,height:128)))
        }
        let before = try pixels(p)
        let start = 4*(78*256 + 36), ink = 4*(78*256 + 196), hole = 4*(64*256 + 126)
        XCTAssertLessThan(before[start+3],4)
        XCTAssertGreaterThan(before[ink+3],245)
        XCTAssertGreaterThan(before[hole+2],232)
        try VectorBrush.apply(layerID:id,tip:.eraser,points:[Vec2(126,64)],width:20,in:&p)
        let restored = try ProjectFile.decode(JSONEncoder().encode(p))
        let stroke = try XCTUnwrap(restored.layer(id)?.art)
        XCTAssertEqual(stroke.shapes.count,1)
        XCTAssertGreaterThan(PointEditing.points(in:stroke).count,10)
        let after = try pixels(restored)
        XCTAssertLessThan(after[hole+3],4)
        XCTAssertGreaterThan(after[ink+3],245)
        XCTAssertEqual(after[ink+2],before[ink+2])
    }
}

extension VectorBrushAcceptanceTests {
    @MainActor func testOrdinaryFreehandPressureReopensAndRendersMetal() throws {
        let app = AppModel()
        var p = Project(name:"Ordinary editable pressure")
        p.canvasWidth = 512; p.canvasHeight = 384; p.duration = 2; p.fps = 24; p.transparentBackground = true
        app.project = p; app.tool = .draw; app.useVectorBrush = false
        app.brushFill = false; app.brushWidth = 40; app.brushColor = "#457AFC"
        let points = [Vec2(40,110),Vec2(132,110),Vec2(226,110),Vec2(324,110),Vec2(420,110)]
        let powers = [0.2,0.2,1.0,0.35,0.35]
        let screen = CGSize(width:512,height:384)
        let state = app.viewState(pose:app.pose,size:screen)
        app.toolBegan(at:state.screen(fromWorld:points[0]),size:screen,force:powers[0])
        for i in 1..<points.count {
            app.toolChanged(at:state.screen(fromWorld:points[i]),size:screen,force:powers[i])
        }
        XCTAssertEqual(app.project,p)
        app.toolEnded()
        let reopen = try ProjectFile.decode(JSONEncoder().encode(app.project))
        XCTAssertEqual(reopen.layers.first?.art?.shapes.first?.ink?.stops.count,5)
        XCTAssertEqual(app.history.undoStack.count,1)
        let renderer = try XCTUnwrap(Renderer.make())
        renderer.prepare(project:reopen)
        let pixels = try XCTUnwrap(renderer.renderBGRA(project:reopen,time:0,width:512,height:384))
        XCTAssertLessThan(pixels[(122*512+132)*4+3],4)
        XCTAssertGreaterThan(pixels[(122*512+226)*4+3],230)
        app.undo(); XCTAssertEqual(app.project,p)
    }
}

extension VectorBrushAcceptanceTests {
    @MainActor func testChatImageBrushApprovalAndMetal() async throws {
        let app = AppModel()
        var p = Project(name:"原色印章")
        p.canvasWidth = 256; p.canvasHeight = 128; p.duration = 1; p.fps = 24
        p.transparentBackground = true
        let data = APNGEncoder.encode(frames:[.init(rgba:[255,0,0,255,0,0,255,128],width:2,height:1,delayNum:1,delayDen:24)])
        let image = Asset(name:"源",pngBase64:data.base64EncodedString())
        p.assets = [image]
        p.layers = [Layer(name:"画",kind:.vector),
                    Layer(name:"源",kind:.image,order:1,assetID:image.id,bounds:Rect(minX:0,minY:0,maxX:32,maxY:16))]
        app.project = p
        await app.sendChat("图像印章 画 源 color32 96,90,1.5 原色 128,64,1")
        let preview = try XCTUnwrap(app.pendingStudioReview)
        XCTAssertEqual(app.project,p)
        app.finishStudioReview(preview,apply:true)
        let saved = try ProjectFile.decode(JSONEncoder().encode(app.project))
        XCTAssertEqual(saved.layers[0].art?.shapes.count,2)
        let renderer = try XCTUnwrap(Renderer.make())
        renderer.prepare(project:saved)
        let bgra = try XCTUnwrap(renderer.renderBGRA(project:saved,time:0,width:256,height:128))
        let top = (40*256+128)*4, bottom = (88*256+128)*4
        XCTAssertGreaterThan(bgra[top+2],248)
        XCTAssertLessThan(bgra[top],5)
        XCTAssertGreaterThan(bgra[bottom],120)
        XCTAssertEqual(Int(bgra[bottom+3]),128,accuracy:3)
        XCTAssertLessThan(bgra[(64*256+96)*4+3],4)
        app.undo()
        XCTAssertEqual(app.project,p)
    }
}

final class LiquidClipInkAcceptanceTests: XCTestCase {
    @MainActor func testNativeClipInkReopensAndRendersMetal() throws {
        let app = AppModel()
        var project = Project(name:"Metal retained ink")
        project.canvasWidth = 128; project.canvasHeight = 96
        project.transparentBackground = true
        let base = VectorShape(fillHex:"#384252",commands:Shapes.rect(Rect(minX:18,minY:14,maxX:109,maxY:82)))
        let ink = VectorShape(fillHex:"#00000000",strokeHex:"#00CCEE",strokeWidth:12,
                              commands:[.move(Vec2(-8,50)),.line(Vec2(50,50)),.line(Vec2(138,50))])
        let art = VectorArt(shapes:[base,ink])
        var layer = Layer(name:"雨幕",kind:.vector,art:art,pivot:art.bounds.center,bounds:art.bounds)
        try layer.setInkStop(shape:1,command:0,width:10,hex:"#04B2E1")
        try layer.setInkStop(shape:1,command:1,width:27,hex:"#00E1C2")
        try layer.setInkStop(shape:1,command:2,width:13,hex:"#E3EE00")
        project.layers = [layer]; app.project = project
        try app.arrangeLiquidShape(layerID:layer.id,index:1,operation:.clipInk,rounding:0,hollow:false)
        let reopened = try ProjectFile.decode(JSONEncoder().encode(app.project))
        XCTAssertEqual(reopened.layers[0].art?.shapes[1].commands,ink.commands)
        XCTAssertEqual(reopened.layers[0].art?.shapes[1].ink,layer.art?.shapes[1].ink)
        let renderer = try XCTUnwrap(Renderer.make())
        renderer.prepare(project:reopened)
        let frame = Array(try XCTUnwrap(renderer.renderBGRA(project:reopened,time:0,width:128,height:96)))
        let inside = (50*128+50)*4, outside = (50*128+10)*4
        XCTAssertGreaterThan(frame[inside+1],160)
        XCTAssertEqual(frame[inside+3],255)
        XCTAssertLessThan(frame[outside+3],4)
        app.undo()
        XCTAssertEqual(app.project,project)
    }
}

extension VectorBrushAcceptanceTests {
    @MainActor func testPressureOpacityChatPreviewRetuneAndMetal() async throws {
        let vm = AppModel()
        var p = Project(name:"等宽压感透明")
        p.canvasWidth = 512; p.canvasHeight = 384; p.duration = 2; p.fps = 24; p.transparentBackground = true
        vm.project = p
        await vm.sendChat("新建矢量画笔 潮线 压感线 宽40 #457AFC 压感透明80 等宽 40,110,0.2 132,110,0.2 226,110,1 324,110,0.35 420,110,0.35")
        let first = try XCTUnwrap(vm.pendingStudioReview)
        XCTAssertEqual(vm.project,p)
        vm.finishStudioReview(first,apply:true)
        let original = try ProjectFile.decode(JSONEncoder().encode(vm.project))
        let renderer = try XCTUnwrap(Renderer.make())
        // Interior plateaux, not a single antialiased ribbon seam.
        func alpha(_ project:Project, _ x:Int, _ y:Int) throws -> Int {
            renderer.prepare(project:project)
            let pixels = try XCTUnwrap(renderer.renderBGRA(project:project,time:0,width:512,height:384))
            let samples = (x-10...x+10).map { Int(pixels[(y*512+$0)*4+3]) }
            return samples.sorted()[10]
        }
        XCTAssertEqual(try alpha(original,85,110),92,accuracy:6)
        XCTAssertEqual(try alpha(original,367,110),122,accuracy:6)
        XCTAssertGreaterThan(try alpha(original,226,110),220)
        XCTAssertGreaterThan(try alpha(original,85,124),75)
        XCTAssertLessThan(try alpha(original,85,136),6)
        await vm.sendChat("沿线笔压 潮线 0 压感透明 0")
        let retune = try XCTUnwrap(vm.pendingStudioReview)
        XCTAssertEqual(vm.project,original)
        vm.finishStudioReview(retune,apply:true)
        XCTAssertGreaterThan(try alpha(vm.project,85,110),248)
        XCTAssertLessThan(try alpha(vm.project,85,136),6)
        vm.undo(); XCTAssertEqual(vm.project,original)

        await vm.sendChat("沿线笔压 潮线 0 压感变色 120 -20 -30")
        let drift = try XCTUnwrap(vm.pendingStudioReview)
        XCTAssertEqual(vm.project,original)
        vm.finishStudioReview(drift,apply:true)
        let tinted = try ProjectFile.decode(JSONEncoder().encode(vm.project))
        XCTAssertEqual(tinted.layers[0].art?.shapes[0].ink?.stops[2].hex,"#B0536E")
        XCTAssertEqual(try alpha(tinted,85,110),try alpha(original,85,110),accuracy:1)
        XCTAssertEqual(try alpha(tinted,367,110),try alpha(original,367,110),accuracy:1)
        func redMinusBlue(_ project:Project) throws -> Int {
            renderer.prepare(project:project)
            let pixels = try XCTUnwrap(renderer.renderBGRA(project:project,time:0,width:512,height:384))
            var values = [Int]()
            for x in 221...231 {
                let offset = (110*512+x)*4
                values.append(Int(pixels[offset+2]) - Int(pixels[offset]))
            }
            return values.sorted()[5]
        }
        XCTAssertLessThan(try redMinusBlue(original),0)
        XCTAssertGreaterThan(try redMinusBlue(tinted),0)
        vm.undo(); XCTAssertEqual(vm.project,original)
        await vm.sendChat("沿线笔压 潮线 0 压感变色 满压色 #FF0000")
        let swatch = try XCTUnwrap(vm.pendingStudioReview)
        XCTAssertEqual(vm.project,original)
        vm.finishStudioReview(swatch,apply:true)
        let changed = try ProjectFile.decode(JSONEncoder().encode(vm.project))
        XCTAssertGreaterThan(try redMinusBlue(changed),0)
        XCTAssertEqual(try alpha(changed,85,110),try alpha(original,85,110),accuracy:1)
        XCTAssertEqual(changed.layers[0].art?.shapes[0].ink?.driftSummary?.fullRGB,"#FF0103")
        await vm.sendChat("沿线笔压 潮线 0 压感变色 主色 #FF0000")
        vm.finishStudioReview(try XCTUnwrap(vm.pendingStudioReview),apply:true)
        XCTAssertLessThan(try redMinusBlue(vm.project),0)
        XCTAssertEqual(try alpha(vm.project,367,110),try alpha(original,367,110),accuracy:1)
        vm.undo(); XCTAssertEqual(vm.project,changed)
        vm.undo(); XCTAssertEqual(vm.project,original)
        vm.undo(); XCTAssertEqual(vm.project,p)
    }
}
