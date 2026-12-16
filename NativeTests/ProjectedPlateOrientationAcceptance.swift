import XCTest
@testable import Animuse

extension ProjectedMatteAcceptanceTests {
    func testFixedPlateTurnPreservesPupilPNGAlphaInMetal() throws {
        let renderer = try XCTUnwrap(Renderer.make())
        let width = ProjectedPupilFixture.width, height = ProjectedPupilFixture.height
        let original = try PupilPlateRegistrationFixture.base()
        let turned = PupilPlateRegistrationFixture.expected(original,angle:270,mirror:false)
        let time = original.frameClock.seconds(2)
        func render(_ p:Project,_ eye:StereoEye) throws -> [UInt8] {
            renderer.prepare(project:p,streamingShotAssets:true)
            return try renderer.renderStereoBGRA(project:p.stereoView(eye),time:time,width:width,height:height)
        }
        let actual = try render(turned,.left)
        XCTAssertNotEqual(actual,try render(turned,.right))
        XCTAssertNotEqual(actual,try render(original,.left))
        XCTAssertEqual(actual,try render(turned,.left),"seek back to the same eye and retain authored registration")
    }
}
