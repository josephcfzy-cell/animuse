import Foundation
import XCTest
@testable import Animuse

final class MohoOverlayAcceptanceTests: XCTestCase {
    /// Native acceptance, not a claim that the desktop app can open the file.
    @MainActor
    func testSourceReopenPatchAndNativePixels() throws {
        let art = VectorArt(shapes:[VectorShape(fillHex:"#EC6C45",
            commands:Shapes.polygon([Vec2(8,8),Vec2(32,8),Vec2(32,32),Vec2(8,32)]))])
        var p = Project(name:"Overlay")
        p.canvasWidth = 64; p.canvasHeight = 64; p.duration = 1; p.fps = 12
        p.layers = [Layer(name:"Tile",kind:.vector,art:art,pivot:Vec2(32,32),bounds:art.bounds)]
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString+".moho")
        defer { try? FileManager.default.removeItem(at:url) }
        let bytes = try MohoExchange.encode(p).bytes
        try bytes.write(to:url)
        var target = try MohoExchange.load(url).project
        XCTAssertEqual(target.mohoOrigin, PortableMedia.fingerprint(bytes))
        target.layers[0].anim.x = Track(keys:[
            .init(time:0,value:0,easing:.linear), .init(time:11.0/12,value:22,easing:.linear)])
        let saved = try ProjectFile.decode(JSONEncoder().encode(target))
        let patch = try MohoOverlay.preview(saved,original:url)
        XCTAssertEqual(patch.receipt.sampledFrames,12)
        XCTAssertEqual(patch.receipt.changedValues,3)
        XCTAssertEqual(try Data(contentsOf:url),bytes)
        let copy = try MohoExchange.decode(patch.output.bytes,name:"Loaded").project
        let renderer = try XCTUnwrap(Renderer.make())
        renderer.prepare(project:copy)
        var first: Data?
        for n in 0..<12 {
            let t = Double(n)/12
            let a = try XCTUnwrap(renderer.renderBGRA(project:saved,time:t,width:64,height:64))
            let b = try XCTUnwrap(renderer.renderBGRA(project:copy,time:t,width:64,height:64))
            XCTAssertEqual(a,b)
            if n == 0 { first = Data(a) }
            if n == 11 { XCTAssertNotEqual(first,Data(a)) }
        }
        try Data("wrong source".utf8).write(to:url)
        XCTAssertThrowsError(try MohoOverlay.preview(saved,original:url))
    }
    @MainActor
    func testSourceOutlinePreservesControlPointsAndNativePixels() throws {
        var p = Project(name:"Outline correction")
        p.canvasWidth = 64; p.canvasHeight = 64; p.duration = 1; p.fps = 24
        let rect = Shapes.rect(Rect(minX:16,minY:16,maxX:42,maxY:42))
        let art = VectorArt(shapes:[VectorShape(fillHex:"#D74866",strokeHex:"#102030",strokeWidth:2,commands:rect)])
        p.layers = [Layer(name:"Tile",kind:.vector,art:art,pivot:Vec2(29,29),bounds:art.bounds)]
        let original = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString+".moho")
        defer { try? FileManager.default.removeItem(at:original) }
        let bytes = try MohoExchange.encode(p).bytes
        try bytes.write(to:original)
        let unmodified = try MohoExchange.load(original).project
        var edited = unmodified
        try VectorOutlineEdit.apply(layer:edited.layers[0].id,shape:0,colorHex:"#58C5EE",strokeWidth:8,in:&edited)
        let patch = try MohoOverlay.preview(edited,original:original)
        let reopened = try MohoExchange.decode(patch.output.bytes,name:"Reviewed").project
        XCTAssertEqual(try Data(contentsOf:original),bytes)
        XCTAssertEqual(reopened.layers[0].art?.shapes[0].commands,unmodified.layers[0].art?.shapes[0].commands)
        XCTAssertEqual(reopened.layers[0].art?.shapes[0].strokeHex,"#58C5EE")
        XCTAssertEqual(reopened.layers[0].art?.shapes[0].strokeWidth,8)
        let renderer = try XCTUnwrap(Renderer.make())
        renderer.prepare(project:edited)
        let expected = try XCTUnwrap(renderer.renderBGRA(project:edited,time:0,width:64,height:64))
        renderer.prepare(project:reopened)
        let patched = try XCTUnwrap(renderer.renderBGRA(project:reopened,time:0,width:64,height:64))
        renderer.prepare(project:unmodified)
        let originalPicture = try XCTUnwrap(renderer.renderBGRA(project:unmodified,time:0,width:64,height:64))
        XCTAssertEqual(expected,patched)
        XCTAssertNotEqual(originalPicture,patched)
    }


    /// Real Metal/Apple gate; the portable chat suite cannot satisfy this.
    @MainActor
    func testReviewedPointBindingPreservesOriginalAndMetalPixels() async throws {
        var p = Project(name:"Rig witness")
        p.canvasWidth = 128; p.canvasHeight = 96; p.duration = 1; p.fps = 24
        p.transparentBackground = true
        var push = Bone(name:"Push",head:Vec2(32,32),length:20)
        let base = Bone(name:"Base",head:Vec2(16,32),length:40)
        push.anim.x.setKey(time:0,value:0,easing:.linear)
        push.anim.x.setKey(time:23.0/24,value:32,easing:.linear)
        p.bones = [base,push]
        let art = VectorArt(shapes:[VectorShape(fillHex:"#ED4762",commands:Shapes.polygon([
            Vec2(16,24),Vec2(48,24),Vec2(48,72),Vec2(16,72)
        ]))])
        p.layers = [Layer(name:"Flag",kind:.vector,art:art,bounds:art.bounds,boundBoneIDs:[base.id],bindingMode:.smooth)]
        let original = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString+".moho")
        defer { try? FileManager.default.removeItem(at:original) }
        let bytes = try MohoExchange.encode(p).bytes
        try bytes.write(to:original)
        let before = try MohoExchange.load(original).project
        let prompt = "逐点绑定 Flag 形状0 节点1,2 到 Push；逐点释放 Flag 形状0 节点3"
        let plan = try await BuiltInPlannerService().plan(prompt:prompt,context:PlannerContext(project:before))
        let draft = await PreparedPlan.prepareForEditor(plan,project:before,at:0)
        let epoch = UUID()
        var history = History()
        let review = try XCTUnwrap(StudioReview(draft,original:before,epoch:epoch,revision:1,
            request:prompt,at:0,inChat:true,wasPlaying:false))
        let accepted = try XCTUnwrap(review.accept(current:before,time:0,epoch:epoch,revision:1,history:&history))
        XCTAssertEqual(history.undo(current:accepted,time:0)?.0,before)
        let saved = try ProjectFile.decode(JSONEncoder().encode(accepted))
        let patch = try MohoOverlay.preview(saved,original:original)
        XCTAssertEqual(patch.receipt.changedValues,3)
        XCTAssertEqual(try Data(contentsOf:original),bytes)
        let reopened = try MohoExchange.decode(patch.output.bytes,name:"Copy").project
        let renderer = try XCTUnwrap(Renderer.make())
        func image(_ project: Project, _ f: Int) throws -> [UInt8] {
            renderer.prepare(project:project)
            return try XCTUnwrap(renderer.renderBGRA(project:project,time:Double(f)/24,width:128,height:96))
        }
        let probe = (48*128+63)*4+3
        XCTAssertLessThan(try image(before,23)[probe],8)
        XCTAssertGreaterThan(try image(reopened,23)[probe],245)
        for f in 0..<24 { XCTAssertEqual(try image(saved,f),try image(reopened,f)) }
    }

    @MainActor
    func testReviewedOrderAndLongerTailMatchNativeFrames() async throws {
        var p = Project(name:"Order witness")
        p.canvasWidth = 64; p.canvasHeight = 64; p.duration = 1; p.fps = 24
        func tile(_ name:String, _ fill:String, _ order:Int) -> Layer {
            let art = VectorArt(shapes:[VectorShape(fillHex:fill,commands:Shapes.rect(
                Rect(minX:16,minY:16,maxX:48,maxY:48)))])
            return Layer(name:name,kind:.vector,order:order,art:art,pivot:Vec2(32,32),bounds:art.bounds)
        }
        p.layers = [tile("红方","#FF0000",0),tile("蓝方","#0000FF",1)]
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString+".moho")
        defer { try? FileManager.default.removeItem(at:url) }
        let bytes = try MohoExchange.encode(p).bytes
        try bytes.write(to:url)
        let input = try ChatAttachment([PortableMediaFiles.snapshot(url)])
        let stage = try await ChatAttachmentImporter.apple.stage([input],project:Project(),time:0,
            filmSeconds:nil,audioDirectory:FileManager.default.temporaryDirectory)
        let source = stage.project
        XCTAssertEqual(source.mohoOrigin,PortableMedia.fingerprint(bytes))
        let request = "调整层序 红方 置顶；延长片长 36帧"
        let plan = try await BuiltInPlannerService().plan(prompt:request,context:PlannerContext(project:source))
        XCTAssertEqual(plan.actions.map(\.preset),["layer_order","extend_reel"])
        let proposal = await PreparedPlan.prepareForEditor(plan,project:source,at:0)
        let epoch = UUID()
        let review = try XCTUnwrap(StudioReview(proposal,original:source,epoch:epoch,revision:1,
            request:request,at:0,inChat:true,wasPlaying:false))
        var history = History()
        XCTAssertNil(review.accept(current:source,time:0,epoch:epoch,revision:2,history:&history))
        XCTAssertFalse(history.canUndo)
        let edited = try XCTUnwrap(review.accept(current:source,time:0,epoch:epoch,revision:1,history:&history))
        XCTAssertEqual(history.undo(current:edited,time:0)?.0,source)
        let preview = try MohoOverlay.preview(edited,original:url)
        let copy = try MohoExchange.decode(preview.output.bytes,name:"Copy").project
        XCTAssertEqual(preview.receipt.changedValues,2)
        XCTAssertEqual(copy.duration,1.5)
        XCTAssertEqual(copy.layers.map(\.id),[p.layers[1].id,p.layers[0].id])
        XCTAssertEqual(try Data(contentsOf:url),bytes)
        let renderer = try XCTUnwrap(Renderer.make())
        func frame(_ project:Project,_ index:Int) throws -> [UInt8] {
            renderer.prepare(project:project)
            return try XCTUnwrap(renderer.renderBGRA(project:project,time:Double(index)/24,width:64,height:64))
        }
        let pixel = (32*64+32)*4
        XCTAssertGreaterThan(try frame(source,0)[pixel],245)
        XCTAssertGreaterThan(try frame(copy,35)[pixel+2],245)
        for i in 0..<36 { XCTAssertEqual(try frame(copy,i),try frame(edited,i)) }
    }
}
