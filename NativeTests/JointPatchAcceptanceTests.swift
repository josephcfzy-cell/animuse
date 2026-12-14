import XCTest
@testable import Animuse

final class JointPatchAcceptanceTests: XCTestCase {
    func testMovingSeamRetainsClippedNativePixels() throws {
        var project = Project(name:"Clipped shoulder")
        project.fps = 24; project.duration = 2
        project.canvasWidth = 220; project.canvasHeight = 140; project.transparentBackground = true
        let pigment = "#F78C47"
        var wrist = Bone(name:"Shoulder",head:Vec2(92,70),length:55)
        wrist.anim.rotation.setKey(time: 0, value: 0)
        wrist.anim.rotation.setKey(time: 1, value: 30)
        project.bones = [wrist]
        let jacket = VectorArt(shapes:[VectorShape(fillHex:pigment,strokeHex:"#4A2A40",strokeWidth:4,
                              commands:Shapes.ellipse(center:Vec2(66,70),rx:44,ry:37))])
        let arm = VectorArt(shapes:[VectorShape(fillHex:pigment,strokeHex:"#4A2A40",strokeWidth:4,
                            commands:Shapes.rect(Rect(minX:92,minY:56,maxX:160,maxY:84)))])
        let body = Layer(name:"Jacket",kind:.vector,art:jacket,bounds:jacket.bounds)
        let sleeve = Layer(name:"Sleeve",kind:.vector,order:1,art:arm,bounds:arm.bounds,
                           boundBoneIDs:[wrist.id],bindingMode:.rigid)
        project.layers = [body,sleeve]
        let patch = try JointPatch.apply(.create(name:"Seam",source:body.id,bone:wrist.id,
                                                  offset:Vec2(6,0),radius:20,color:pigment),in:&project)
        project = try ProjectFile.decode(JSONEncoder().encode(project))
        XCTAssertEqual(project.layer(patch)?.jointPatch?.source, body.id)
        var base = project
        base.removeLayer(patch)
        let renderer = try XCTUnwrap(Renderer.make())
        func image(_ p: Project, _ t: Double) throws -> [UInt8] {
            renderer.prepare(project:p)
            return try XCTUnwrap(renderer.renderBGRA(project:p,time:t,width:220,height:140))
        }
        func pixel(_ pixels: [UInt8], _ x: Int, _ y: Int) -> [UInt8] {
            let i = (y*220+x)*4
            return Array(pixels[i..<i+4])
        }
        for t in [0.0,1.0] {
            let before = try image(base,t), after = try image(project,t)
            let seamBefore = pixel(before,92,70), seamAfter = pixel(after,92,70)
            XCTAssertGreaterThan(Int(seamAfter[2]), Int(seamBefore[2]) + 80)
            XCTAssertEqual(seamAfter[3],255)
            XCTAssertEqual(pixel(after,102,107),[0,0,0,0])
        }

        // The Metal plate must agree with the animated source alone across
        // the seam. Snapshotting the first colour fails the second key.
        func ramp(_ colour: String) -> Gradient {
            Gradient(stops:[GradientStop(offset:0,hex:"#20F0CE"),GradientStop(offset:1,hex:colour)],
                     start:.zero,end:Vec2(1,0.2))
        }
        try base.setPaintStyle(layerID:body.id,shape:0,name:"Coat",gradient:ramp("#FF164B"))
        try base.setPaintStyle(layerID:body.id,shape:0,name:"Coat",gradient:ramp("#103CFF"),time:1)
        var source = base
        source.layers.removeAll { $0.id != body.id }
        let linked = try JointPatch.apply(.create(name:"Window",source:body.id,bone:wrist.id,
                              offset:Vec2(5,0),radius:18,color:"",liveFill:true,above:sleeve.id),in:&base)
        let restored = try ProjectFile.decode(JSONEncoder().encode(base))
        XCTAssertEqual(restored.layer(linked)?.jointPatch?.liveFill,true)
        var samples = [[UInt8]]()
        for t in [0.0,0.5,1.0] {
            let expected = try image(source,t)
            let actual = try image(restored,t)
            for x in [91,92,97] {
                let result = pixel(actual,x,70)
                let reference = pixel(expected,x,70)
                for c in 0..<4 {
                    XCTAssertLessThanOrEqual(abs(Int(result[c])-Int(reference[c])),5)
                }
            }
            samples.append(pixel(actual,92,70))
            XCTAssertEqual(pixel(actual,102,107),[0,0,0,0])
        }
        XCTAssertNotEqual(samples.first,samples.last)
    }
}
