import XCTest
@testable import Animuse

extension ProjectedMatteAcceptanceTests {
    func testObliquePlateUsesSignedLocalAxesInMetal() throws {
        let renderer = try XCTUnwrap(Renderer.make())
        let original = try PupilPlateRegistrationFixture.base()
        let time = original.frameClock.seconds(2)
        func alpha(_ angle:Int,_ mirror:Bool,_ mirrorY:Bool,_ eye:StereoEye) throws -> [UInt8] {
            let p = PupilPlateRegistrationFixture.expected(original,angle:angle,mirror:mirror,mirrorY:mirrorY)
            let saved = try ProjectFile.decode(JSONEncoder().encode(p))
            renderer.prepare(project:saved,streamingShotAssets:true)
            let pixels = try renderer.renderStereoBGRA(project:saved.stereoView(eye),time:time,
                width:ProjectedPupilFixture.width,height:ProjectedPupilFixture.height)
            return stride(from:3,to:pixels.count,by:4).map { pixels[$0] }
        }
        let left = try alpha(37,true,false,.left)
        XCTAssertNotEqual(left,try alpha(37,true,false,.right))
        XCTAssertNotEqual(left,try alpha(37,false,true,.left))
        XCTAssertNotEqual(left,try alpha(37,false,false,.left))
        XCTAssertNotEqual(left,try alpha(0,true,false,.left))
        XCTAssertNotEqual(left,try alpha(323,true,false,.left),"mirroring after rotation would reverse the turn")
        // R(a+180)·diag(1,-1) and R(a)·diag(-1,1) represent the same local basis.
        let equivalent = try alpha(217,false,true,.left)
        XCTAssertEqual(equivalent.count,left.count)
        let peak = zip(left,equivalent).map { abs(Int($0.0)-Int($0.1)) }.max() ?? 255
        XCTAssertLessThanOrEqual(peak,1)
        XCTAssertEqual(left,try alpha(37,true,false,.left),"signed registration is stable across seeks")
    }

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
