import XCTest
@testable import Animuse

extension ProjectedMatteAcceptanceTests {
    func testPupilGroupInkSubtractsBeforeOuterExpansionInMetal() throws {
        let renderer = try XCTUnwrap(Renderer.make())
        let w = ProjectedPupilFixture.width, h = ProjectedPupilFixture.height
        let original = try PupilRoutedInkFixture.make(pinhole:true)
        var edited = original
        try PupilRoutedInkFixture.toggle(&edited,on:true)
        let project = try ProjectFile.decode(JSONEncoder().encode(edited))
        let time = project.frameClock.seconds(2)
        func pixels(_ p:Project,_ eye:StereoEye) throws -> [UInt8] {
            renderer.prepare(project:p,streamingShotAssets:true)
            return try renderer.renderStereoBGRA(project:p.stereoView(eye),time:time,width:w,height:h)
        }
        let left = try pixels(project,.left), right = try pixels(project,.right)
        XCTAssertNotEqual(left,right,"source plane resolves separately for the two eyes")
        let sharp = try pixels(original,.left)
        XCTAssertGreaterThan(stride(from:3,to:left.count,by:4).map { abs(Int(left[$0])-Int(sharp[$0])) }.max() ?? 0,12)
        XCTAssertEqual(try pixels(project,.left),left,"seeking back must not reuse the pre-edit or right-eye atlas")
    }
}
