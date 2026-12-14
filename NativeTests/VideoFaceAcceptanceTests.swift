import XCTest
@testable import Animuse

/// No camera access, no network. The positive path is opt-in and requires an
/// isolated, consented, embedded PNG/movie test scene; never use a user's open
/// document. The Linux detector fixture cannot satisfy this device gate.
final class VideoFaceAcceptanceTests: XCTestCase {
    func testVisionRefusesFeaturelessSource() async throws {
        let image = try XCTUnwrap(Data(base64Encoded:
            "iVBORw0KGgoAAAANSUhEUgAAAIAAAACACAIAAABMXPacAAAARElEQVR4nO3BAQEAAACAkP6v7ggKAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAYwIAAAWMWdQAAAAAASUVORK5CYII="))
        let count = try await Task.detached { try VideoFace.detect(image,index:0).count }.value
        XCTAssertEqual(count,0)
    }

    func testRealVisionToReviewedActionAndMetal() async throws {
        guard let input = ProcessInfo.processInfo.environment["ANIMUSE_VIDEO_FACE_QA_PACKAGE"],
              !input.isEmpty else { throw XCTSkip("Supply an isolated, consented face performance fixture (see VIDEO-FACE.md).") }
        let data = try Data(contentsOf:URL(fileURLWithPath:input))
        let p = try ProjectPack.load(data).0
        let video = try XCTUnwrap(p.layers.first { $0.name == "参考视频" && MotionTracking.isSequence($0) })
        let portrait = try XCTUnwrap(p.layers.first { $0.name == "绘本头像" && $0.visible })
        let line = "视频面捕 参考视频｜网格=绘本头像｜隐藏参考"
        let epoch = UUID()
        let request = try StudioVideoFace(line,in:p,at:0)
        let staged = try await request.prepare(p,at:0,detector:{ try VideoFace.detect($0,index:$1) })
        let review = try XCTUnwrap(StudioReview(staged,original:p,epoch:epoch,revision:1,request:line,at:0,inChat:true,wasPlaying:false))
        var history = History()
        let result = try XCTUnwrap(review.accept(current:p,time:0,epoch:epoch,revision:1,history:&history))
        XCTAssertEqual(result.layer(video.id)?.visible,false)
        XCTAssertEqual(result.layer(portrait.id)?.warpCage?.triangles.count,288)
        let take = try XCTUnwrap(result.actionList.last)
        XCTAssertEqual(take.bones.count,6)
        XCTAssertTrue(take.bones.values.flatMap { $0.rotation.keys }.contains { abs($0.value)>5 })
        let reopened = try ProjectFile.decode(JSONEncoder().encode(result))
        XCTAssertEqual(reopened,result)
        let renderer = try XCTUnwrap(Renderer.make())
        XCTAssertNil(renderer.setupError)
        renderer.prepare(project:reopened)
        var first: Data?
        var changed = false
        for sample in 0...12 {
            let bytes = try XCTUnwrap(renderer.renderBGRA(project:reopened,time:take.duration*Double(sample)/12,width:480,height:270))
            if let first { changed = changed || first != Data(bytes) }
            else { first = Data(bytes) }
        }
        XCTAssertTrue(changed, "Test portrait must visibly change; the reference is hidden")
        XCTAssertEqual(history.undo(current:result,time:0)?.0,p)
    }
}
