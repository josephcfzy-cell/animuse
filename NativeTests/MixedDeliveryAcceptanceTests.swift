import XCTest
import ImageIO
@preconcurrency import AVFoundation
@testable import Animuse

/// Only signed Apple runs count as native evidence. The desktop tests exercise
/// the same editor controller and archive, not Metal or AVFoundation.
final class MixedDeliveryAcceptanceTests: XCTestCase {
    @MainActor
    func testApprovedBatchRangeAndPortablePackage() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at:root,withIntermediateDirectories:false)
        defer { try? FileManager.default.removeItem(at:root) }
        let tone = ProjectStore.audioDirectory.appendingPathComponent(UUID().uuidString + ".wav")
        try AcceptanceFixture.writeCues(tone)
        defer { try? FileManager.default.removeItem(at:tone) }
        var p = AcceptanceFixture.scene()
        p.audio = AudioTrack(fileName:tone.lastPathComponent,displayName:"Pulse",duration:4)
        try p.setFrameRate(numerator:30000,denominator:1001)
        try p.masterInsert(source:0,start:21,count:3,at:0,scene:"Original")
        let vm = AppModel()
        vm.project = try ProjectFile.decode(JSONEncoder().encode(p))
        let action = try XCTUnwrap(StudioRenderPlan.localPlan("生成批渲染清单 2到37帧 有声")?.actions.first)
        _ = vm.presentStudioHandoff(action,inChat:false)
        guard let request = vm.pendingStudioHandoff, case .renderPlan(let plan) = request.kind else {
            return XCTFail("Missing review")
        }
        XCTAssertEqual(plan.range,2..<38)
        XCTAssertNil(vm.exportTask)
        let attempt = try vm.startMixedDelivery(plan)
        let work = try XCTUnwrap(vm.exportTask)
        XCTAssertTrue(vm.exportEpoch == attempt)
        XCTAssertThrowsError(try vm.startMixedDelivery(plan))
        await work.value
        XCTAssertEqual(vm.project,p)
        XCTAssertNil(vm.exportTask)
        let zip = try XCTUnwrap(vm.exportResult)
        defer { try? FileManager.default.removeItem(at:zip) }
        let entries = try ZipReader.read(Data(contentsOf:zip))
        XCTAssertEqual(entries.map(\.name),["Cut.mp4","First.jpg","Last.tiff","Jobs.json"])
        guard entries.count == 4 else { return XCTFail("Incomplete archive") }
        XCTAssertEqual(String(decoding:entries[3].data,as:UTF8.self),try plan.manifest())
        for i in [1,2] {
            let source = try XCTUnwrap(CGImageSourceCreateWithData(entries[i].data as CFData,nil))
            let image = try XCTUnwrap(CGImageSourceCreateImageAtIndex(source,0,nil))
            XCTAssertEqual(image.width,i == 1 ? 160 : 320)
            XCTAssertEqual(image.height,i == 1 ? 90 : 180)
        }
        let movie = root.appendingPathComponent("Cut.mp4")
        try entries[0].data.write(to:movie)
        let spec = BatchMovieSpec(width:320,height:180,fps:30,frames:36,hasAudio:true,frameRateDenominator:1001)
        try await NativeBatchReel.verify(BatchMovie(url:movie,spec:spec))
        let tracks = try await AVURLAsset(url:movie).loadTracks(withMediaType:.audio)
        let sound = try XCTUnwrap(tracks.first)
        let range = try await sound.load(.timeRange)
        XCTAssertEqual(range.start.seconds,0,accuracy:1.0/48000)
        XCTAssertEqual(range.duration.seconds,spec.seconds(36),accuracy:1.0/48000)
    }

    func testPortraitSwitchMetalResidency() throws {
        var project = Project(name:"Minute hand")
        project.canvasWidth = 128; project.canvasHeight = 256; project.duration = 2
        try project.setFrameRate(numerator:60000,denominator:1001)
        var selector = Layer(name:"Switch",kind:.switchLayer)
        var children = [Layer]()
        for index in 0..<12 {
            let bounds = Rect(minX:12,minY:Double(8+index*17),maxX:104,maxY:Double(23+index*17))
            let art = VectorArt(shapes:[VectorShape(fillHex:"#E13739",commands:Shapes.rect(bounds))])
            children.append(Layer(name:"Stripe \(index)",kind:.vector,parentID:selector.id,order:index+1,art:art,bounds:art.bounds))
            selector.anim.switchIndex.setKey(time:project.frameClock.seconds(index*4),value:Double(index))
        }
        selector.childIDs = children.map(\.id)
        project.layers = [selector] + children
        let p = try ProjectFile.decode(JSONEncoder().encode(project))
        let full = try XCTUnwrap(Renderer.make()), streaming = try XCTUnwrap(Renderer.make())
        full.prepare(project:p)
        streaming.prepare(project:p,streamingShotAssets:true)
        for index in [0,3,4,5,27,24,16,44,19,1] {
            let t = p.frameClock.seconds(index)
            let reference = try XCTUnwrap(full.renderBGRA(project:p,time:t,width:128,height:256))
            let result = try XCTUnwrap(streaming.renderBGRA(project:p,time:t,width:128,height:256))
            XCTAssertEqual(result,reference)
            XCTAssertEqual(streaming.cache.cachedCount,1)
            XCTAssertEqual(full.cache.cachedCount,12)
            let probe = (64 + (15 + (index/4)*17)*128) * 4
            XCTAssertGreaterThan(result[probe+2],180)
            XCTAssertLessThan(result[probe+1],100)
        }
    }
}
