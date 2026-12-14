import XCTest
import ImageIO
@testable import Animuse

/// App-host only. A Linux/Cairo proof cannot certify Metal readback or ImageIO.
final class PSDSequenceAcceptanceTests: XCTestCase {
    @MainActor
    func testReviewedNativeLayeredFrameRange() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at:root,withIntermediateDirectories:false)
        defer { try? FileManager.default.removeItem(at:root) }
        var p = Project(name:"交付")
        p.canvasWidth = 160; p.canvasHeight = 96
        try p.setFrameRate(numerator:24000,denominator:1001)
        p.duration = 2
        let art = VectorArt(shapes:[VectorShape(fillHex:"#FF0000",commands:
            Shapes.rect(Rect(minX:12,minY:20,maxX:44,maxY:48)))])
        let cover = VectorArt(shapes:[VectorShape(fillHex:"#0000FF",commands:
            Shapes.rect(Rect(minX:4,minY:12,maxX:122,maxY:64)))])
        var group = Layer(name:"底层",kind:.group,order:0)
        var red = Layer(name:"星 🪁",kind:.vector,parentID:group.id,order:0,art:art,bounds:art.bounds)
        group.childIDs = [red.id]
        red.anim.x.setKey(time:0,value:0,easing:.linear)
        red.anim.x.setKey(time:p.frameClock.seconds(6),value:48)
        red.anim.opacity.setKey(time:0,value:0.5)
        let blue = Layer(name:"前景",kind:.vector,order:1,art:cover,bounds:cover.bounds)
        p.layers = [group,red,blue]
        let pack = root.appendingPathComponent("Shot.animuse-pack")
        try ProjectPack.save(p,audioURL:nil,to:pack)
        let vm = AppModel()
        vm.project = try ProjectPack.load(Data(contentsOf:pack)).0
        vm.plannerKind = .builtin
        await vm.generateAnimation("导出分层 PSD 序列 2 到 5 帧 16位",inChat:false)
        let handoff = try XCTUnwrap(vm.pendingStudioHandoff)
        guard case .sequence(let reviewed,let passes) = handoff.kind else { return XCTFail("没有 PSD 确认页") }
        XCTAssertEqual(passes,1)
        XCTAssertEqual(reviewed.psdFrames,2..<6)
        XCTAssertTrue(reviewed.psd16 && reviewed.psdArchive)
        XCTAssertNil(vm.exportTask)
        vm.finishStudioHandoff(handoff,confirm:false)
        XCTAssertNil(vm.exportTask)
        XCTAssertEqual(vm.project,p)
        let output = try await Exporter().export(project:p,options:reviewed,workingDirectory:root,progress:{ _ in })
        XCTAssertEqual(output.frameCount,4)
        let entries = try ZipReader.read(Data(contentsOf:output.url))
        XCTAssertEqual(entries.map(\.name),(2...5).map { "frame_0000\($0).psd" })
        var ids = [UInt32?]()
        for (i,entry) in entries.enumerated() {
            let layers = try PSDParser.parse(entry.data)
            XCTAssertEqual(layers.map(\.name),["星 🪁","前景"])
            let layer = try XCTUnwrap(layers.first)
            XCTAssertEqual(layer.groupName,"底层")
            if ids.isEmpty { ids = layers.map(\.sourceID) }
            XCTAssertEqual(layers.map(\.sourceID),ids)
            XCTAssertEqual(Set(ids.compactMap { $0 }).count,2)
            // Red is completely occluded in the merged view; it must still
            // exist in its own plate with animated placement and straight RGB.
            let x = 28+8*(i+2)-layer.left, y = 32-layer.top
            guard x >= 0, x < layer.width, y >= 0, y < layer.height else { return XCTFail("错误的源帧位置") }
            let j = (y*layer.width+x)*4
            XCTAssertGreaterThan(layer.rgba[j],250)
            XCTAssertLessThan(layer.rgba[j+2],3)
            XCTAssertEqual(Int(layer.rgba[j+3]),128,accuracy:2)
            let source = try XCTUnwrap(CGImageSourceCreateWithData(entry.data as CFData,nil))
            let image = try XCTUnwrap(CGImageSourceCreateImageAtIndex(source,0,nil))
            XCTAssertEqual(image.width,160); XCTAssertEqual(image.height,96)
        }
    }
}
