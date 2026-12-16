import XCTest
@testable import Animuse

extension ProjectedMatteAcceptanceTests {
    func testFixedPlateTurnPreservesPupilPNGAlphaInMetal() throws {
        let renderer = try XCTUnwrap(Renderer.make())
        let width = ProjectedPupilFixture.width, height = ProjectedPupilFixture.height
        let original = try PupilPlateRegistrationFixture.base()
        let turned = PupilPlateRegistrationFixture.expected(original,angle:270,mirror:false)
        let reflected = PupilPlateRegistrationFixture.expected(original,angle:0,mirror:true)
        let reflectedAndTurned = PupilPlateRegistrationFixture.expected(original,angle:270,mirror:true)
        let time = original.frameClock.seconds(1)
        func render(_ p:Project,_ eye:StereoEye) throws -> [UInt8] {
            renderer.prepare(project:p,streamingShotAssets:true)
            return try renderer.renderStereoBGRA(project:p.stereoView(eye),time:time,width:width,height:height)
        }
        let actual = try render(turned,.left)
        XCTAssertNotEqual(actual,try render(turned,.right))
        XCTAssertNotEqual(actual,try render(original,.left))
        let mirrored = try render(reflectedAndTurned,.left)
        XCTAssertNotEqual(mirrored,try render(reflectedAndTurned,.right))
        XCTAssertNotEqual(mirrored,try render(reflected,.left))
        XCTAssertNotEqual(mirrored,actual)
        XCTAssertEqual(mirrored,try render(reflectedAndTurned,.left),"seek back to the same eye and retain authored mirror")
        XCTAssertEqual(actual,try render(turned,.left),"seek back to the same eye and retain authored rotation")
        let vertical = PupilPlateRegistrationFixture.expected(original,angle:270,mirror:false,mirrorY:true)
        let dual = PupilPlateRegistrationFixture.expected(original,angle:270,mirror:true,mirrorY:true)
        let verticalLeft = try render(vertical,.left)
        let dualLeft = try render(dual,.left)
        XCTAssertNotEqual(verticalLeft,actual)
        XCTAssertNotEqual(dualLeft,mirrored)
        XCTAssertNotEqual(dualLeft,verticalLeft)
        XCTAssertNotEqual(dualLeft,try render(dual,.right))
        XCTAssertEqual(dualLeft,try render(dual,.left),"preserve independently toggled Y after seek")
        let quarter = PupilPlateRegistrationFixture.expected(original,angle:90,mirror:false)
        let half = PupilPlateRegistrationFixture.expected(original,angle:180,mirror:false)
        let quarterLeft = try render(quarter,.left), halfLeft = try render(half,.left)
        XCTAssertNotEqual(quarterLeft,actual)
        XCTAssertNotEqual(halfLeft,try render(original,.left))
        XCTAssertNotEqual(quarterLeft,try render(quarter,.right))
        XCTAssertNotEqual(halfLeft,try render(half,.right))
        XCTAssertEqual(halfLeft,try render(half,.left),"preserve half turn after changing eye")
        let (name,angle,mirror,mirrorY,delta) = PupilPlateOffsetFixture.variants[1]
        let authored = PupilPlateRegistrationFixture.expected(original,angle:angle,mirror:mirror,mirrorY:mirrorY)
        let moved = PupilPlateOffsetFixture.expected(authored,delta)
        let movedLeft = try render(moved,.left)
        XCTAssertNotEqual(movedLeft,try render(authored,.left),name)
        XCTAssertNotEqual(movedLeft,try render(moved,.right))
        XCTAssertEqual(movedLeft,try render(moved,.left),"fixed fractional placement survives a seek")
    }
}
