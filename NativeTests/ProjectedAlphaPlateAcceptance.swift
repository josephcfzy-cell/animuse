import XCTest
@testable import Animuse

extension ProjectedMatteAcceptanceTests {
    func testPupilPNGUsesDecodedAlphaNotPigmentInMetal() throws {
        let renderer = try XCTUnwrap(Renderer.make())
        let w = ProjectedPupilFixture.width, h = ProjectedPupilFixture.height
        var plain = try PupilPNGFixture.base()
        var opposite = try PupilPNGFixture.base(swapped:true)
        try PupilPNGFixture.apply(to:&plain)
        try PupilPNGFixture.apply(to:&opposite)
        let time = plain.frameClock.seconds(1)
        func image(_ p:Project,_ eye:StereoEye) throws -> [UInt8] {
            let doc = try ProjectFile.decode(JSONEncoder().encode(p))
            renderer.prepare(project:doc,streamingShotAssets:true)
            return try renderer.renderStereoBGRA(project:doc.stereoView(eye),time:time,width:w,height:h)
        }
        let left = try image(plain,.left), right = try image(plain,.right)
        XCTAssertNotEqual(left,right,"distinct eyes must reposition the bitmap on its own plane")
        XCTAssertEqual(left,try image(opposite,.left),"opposite pigment has the same alpha")
        XCTAssertEqual(right,try image(opposite,.right))
        XCTAssertNotEqual(left,try image(PupilPNGFixture.base(),.left),"the embedded bitmap must actually change the matte")
    }
}
