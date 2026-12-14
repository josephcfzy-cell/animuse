import XCTest
@testable import Animuse

final class Stage23AcceptanceTests:XCTestCase {
    @MainActor func testWorkflowCommitsBothEditsOrNeither() async throws {
        var p = Project(name:"预演")
        p.fps = 24; p.duration = 2; p.canvasWidth = 320; p.canvasHeight = 220
        let b = Rect(center:Vec2(160,110),size:Vec2(170,80))
        let art = VectorArt(shapes:[VectorShape(fillHex:"#112233",strokeHex:"#3377FF",strokeWidth:4,commands:Shapes.rect(b))])
        p.layers = [Layer(name:"星",kind:.vector,art:art,pivot:b.center,bounds:b)]
        let vm = AppModel()
        vm.project = p; vm.plannerKind = .builtin
        let gpu = try XCTUnwrap(Renderer.make())
        func image(_ project:Project) throws -> [UInt8] {
            gpu.prepare(project:project,streamingShotAssets:true)
            return try XCTUnwrap(gpu.renderBGRA(project:project,time:0,width:320,height:220))
        }
        let before = try image(p)
        let good = "制作流程：细分弯曲 星 0 横 25 6；沿线笔压 星 0 2,7,2 #2145C0 #EB6454"
        await vm.sendChat(good.replacingOccurrences(of:"沿线笔压 星",with:"沿线笔压 无此图层"))
        XCTAssertNil(vm.pendingStudioReview); XCTAssertEqual(vm.project,p)
        await vm.sendChat(good)
        let review = try XCTUnwrap(vm.pendingStudioReview)
        XCTAssertEqual(review.plan.actions.count,2)
        XCTAssertEqual(vm.project,p)
        vm.finishStudioReview(review,apply:true)
        let reopened = try ProjectFile.decode(JSONEncoder().encode(vm.project))
        XCTAssertEqual(reopened.layers[0].art?.shapes.first?.ink?.stops.count,24)
        XCTAssertNotEqual(before,try image(reopened))
        vm.undo()
        XCTAssertEqual(vm.project,p)
    }

    func testStereoSamplingPreservesAlphaAndBGRA() throws {
        let left:[UInt8] = [0,0,77,77], right:[UInt8] = [99,0,0,99]
        let a = Array(repeating:left,count:4).flatMap { $0 }, b = Array(repeating:right,count:4).flatMap { $0 }
        let expected:[StereoLayout:[[UInt8]]] = [.rows:[left,left,right,right],.columns:[left,right,left,right],.checker:[left,right,right,left]]
        for (layout,pixels) in expected {
            XCTAssertEqual(try StereoDelivery.combine(a,b,width:2,height:2,layout:layout),pixels.flatMap { $0 })
        }
    }

    func testMeshArchiveContainsAnimatedVerticesAndLocalMaterials() throws {
        var mesh = try MeshStage.make(shape:"cube",in:Project())
        mesh.frames = 3; mesh.spin = 50
        let data = try MeshPackage.build(mesh)
        let parts = try ZipReader.read(data)
        let map = Dictionary(uniqueKeysWithValues:parts.map { ($0.name,$0.data) })
        XCTAssertNotNil(map["sequence.json"])
        XCTAssertNotNil(map["materials.mtl"])
        func vertex(_ n:String) throws -> String {
            let s = String(decoding:try XCTUnwrap(map[n]),as:UTF8.self)
            XCTAssertTrue(s.contains("mtllib materials.mtl\n"))
            XCTAssertTrue(s.contains("usemtl mat_0\n"))
            return String(try XCTUnwrap(s.split(separator:"\n").first(where:{ $0.hasPrefix("v ") })))
        }
        XCTAssertNotEqual(try vertex("pose_0000.obj"),try vertex("pose_0002.obj"))
    }

    func testLegacyShutterAndNewProfileRoundTrip() throws {
        let json = #"{"angle":180,"samples":8,"grain":0,"seed":23,"phase":0}"#
        var recipe = try JSONDecoder().decode(FilmExposure.self,from:Data(json.utf8))
        XCTAssertNil(recipe.profile)
        var p = Project()
        p.duration = 2; p.fps = 24
        let box = try FilmExposureRenderer.times(project:p,time:1,recipe:recipe)
        for response in [FilmExposure.Profile.triangle,.sine] {
            recipe.profile = response
            try recipe.apply(to:&p)
            let reopened = try ProjectFile.decode(JSONEncoder().encode(p))
            XCTAssertEqual(reopened.camera.exposure?.profile,response)
            let times = try FilmExposureRenderer.times(project:p,time:1,recipe:recipe)
            XCTAssertGreaterThan(times[0],box[0]); XCTAssertLessThan(times[7],box[7])
            XCTAssertEqual(times[0]+times[7],2,accuracy:1e-9)
        }
    }
}
