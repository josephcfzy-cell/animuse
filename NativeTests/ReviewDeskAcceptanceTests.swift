import XCTest
@testable import Animuse

final class ReviewDeskAcceptanceTests: XCTestCase {
    func testVerifiedReceiptUndoAndReopen() throws {
        var p = Project(name: "审片")
        p.fps = 24; p.duration = 2
        p.markers = [Marker(time: 0.5, name: "镜头入点")]
        let file = try ReviewReceipt.source(p)
        let json = """
        {"format":"animuse.review.v1","space":"reel","actor":"editor","rev":1,"seq":2,"fps":24,
         "frames":48,"status":"changes","sha256":"\(PortableMedia.fingerprint(file).sha256)",
         "events":[{"seq":1,"kind":"comment","frame":12,"actor":"reviewer","message":"脚底滑动"},
                   {"seq":2,"kind":"changes","actor":"reviewer"}]}
        """
        let epoch = UUID(), sheet = Data(json.utf8)
        let draft = try ReviewReceipt.inspect(sheet, project:p, epoch:epoch, edit:5, original:file)
        XCTAssertThrowsError(try draft.confirmed(current:p, epoch:UUID(), edit:5))
        XCTAssertThrowsError(try draft.confirmed(current:p, epoch:epoch, edit:6))
        let candidate = try draft.confirmed(current:p, epoch:epoch, edit:5)
        XCTAssertEqual(candidate.markersList.map(\.name), ["镜头入点","[审片] 脚底滑动"])
        var history = History()
        history.record(current:p, time:0.5, label:"导入审片意见", coalesce:0)
        XCTAssertEqual(history.undo(current:candidate, time:0.5)?.0, p)
        XCTAssertEqual(history.redo(current:p, time:0.5)?.0, candidate)
        XCTAssertEqual(try ProjectFile.decode(DocumentLibrary.encoded(candidate)), candidate)
        XCTAssertThrowsError(try ReviewReceipt.inspect(sheet, project:candidate, epoch:epoch, edit:5, original:file))
    }
}
