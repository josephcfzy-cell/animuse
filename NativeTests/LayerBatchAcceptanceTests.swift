import XCTest
@testable import Animuse

final class LayerBatchAcceptanceTests: XCTestCase {
    func testGroupedMotionAndGapFillPreserveNativePixels() throws {
        var project = Project(name: "native group and bucket")
        project.fps = 24; project.duration = 2
        project.canvasWidth = 192; project.canvasHeight = 128
        project.transparentBackground = true
        let group = Layer(name:"Group",kind:.group)
        let outline = VectorShape(fillHex:"#00000000",strokeHex:"#47B4E2",strokeWidth:4,commands:[
            .move(Vec2(82,15)),.line(Vec2(109,15)),.line(Vec2(109,74)),.line(Vec2(18,74)),.line(Vec2(18,15)),.line(Vec2(72,15))])
        let hole = VectorShape(fillHex:"#00000000",strokeHex:"#47B4E2",strokeWidth:4,
                               commands:Shapes.circle(center:Vec2(74,49),r:14))
        let art = VectorArt(shapes:[outline,hole])
        let child = Layer(name:"Child",kind:.vector,parentID:group.id,art:art,pivot:art.bounds.center,bounds:art.bounds)
        let art2 = VectorArt(shapes:[VectorShape(fillHex:"#E12AC1",commands:Shapes.rect(Rect(minX:144,minY:70,maxX:166,maxY:94)))])
        let witness = Layer(name:"Second",kind:.vector,art:art2,pivot:art2.bounds.center,bounds:art2.bounds)
        project.layers = [group,child,witness]
        _ = try VectorBucket.apply(layerID:child.id,seed:Vec2(42,40),gap:12,color:"#FB912C",in:&project)
        XCTAssertEqual(project.layer(child.id)?.art?.shapes[1],outline)
        let count = try LayerBatch.apply(ids:[group.id,child.id,witness.id],primary:child.id,
                                         delta:Vec2(22,0),rotation:0,scale:1,time:1,in:&project)
        XCTAssertEqual(count,2)
        XCTAssertEqual(project.layer(child.id)?.anim.x.keys.count,0)
        project = try ProjectFile.decode(JSONEncoder().encode(project))
        let renderer = try XCTUnwrap(Renderer.make())
        renderer.prepare(project:project)
        func sample(_ t:Double,_ x:Int,_ y:Int) throws -> (UInt8, UInt8, UInt8, UInt8) {
            let bgra = try XCTUnwrap(renderer.renderBGRA(project:project,time:t,width:192,height:128))
            let i = (y*192+x)*4
            return (bgra[i],bgra[i+1],bgra[i+2],bgra[i+3])
        }
        let a = try sample(0,42,40)
        let b = try sample(1,64,40)
        XCTAssertGreaterThan(a.2,235)
        XCTAssertEqual(a.2,b.2); XCTAssertEqual(a.3,b.3)
        let clear0 = try sample(0,74,49)
        let clear1 = try sample(1,96,49)
        XCTAssertLessThan(clear0.3,4)
        XCTAssertLessThan(clear1.3,4)
        let absentAtOne = try sample(1,31,40)
        XCTAssertLessThan(absentAtOne.3,4)
    }
}

extension LayerBatchAcceptanceTests {
    /// Exercises the actual Metal readback rather than only the portable BGRA
    /// flood solver. A translated destination must store target-local geometry.
    func testBucketCompositedFrameAndEditableTrace() throws {
        var p = Project(name:"Current frame paint")
        p.canvasWidth = 240; p.canvasHeight = 160; p.duration = 1
        p.transparentBackground = true
        let edge = VectorShape(fillHex:"#00000000",strokeHex:"#328BD0",strokeWidth:5,
                               commands:Shapes.rect(Rect(minX:18,minY:14,maxX:220,maxY:140)))
        let island = VectorShape(fillHex:"#11CA63",commands:Shapes.circle(center:Vec2(158,80),r:17))
        let art = VectorArt(shapes:[edge,island])
        let reference = Layer(name:"Reference",kind:.vector,art:art,bounds:art.bounds)
        var target = Layer(name:"Paint",kind:.vector,order:1,art:VectorArt(shapes:[]))
        target.anim.x.keys = [Keyframe(time:0,value:10)]
        p.layers = [reference,target]
        let local = Vec2(38,65)
        let before = try BucketCanvas.capture(layerID:target.id,time:0,in:p)
        XCTAssertEqual(before.localToPixel.apply(local),Vec2(48,65))
        XCTAssertEqual(before.pixels[(65*240+48)*4+3],0)
        _ = try VectorBucket.apply(layerID:target.id,seed:local,gap:0,color:"#E24C38",mode:.canvas,time:0,in:&p)
        XCTAssertEqual(p.layers[0],reference)
        let patch = try XCTUnwrap(p.layers[1].art?.shapes.first)
        XCTAssertGreaterThanOrEqual(patch.commands.filter { $0 == .close }.count,2)
        XCTAssertTrue(p.assets.isEmpty)
        let restored = try ProjectFile.decode(JSONEncoder().encode(p))
        XCTAssertEqual(restored,p)
        let after = try BucketCanvas.capture(layerID:target.id,time:0,in:restored)
        let i = (65*240+48)*4
        XCTAssertGreaterThan(after.pixels[i+2],205)
        XCTAssertEqual(after.pixels[i+3],255)
        let center = (80*240+158)*4
        XCTAssertEqual(Array(before.pixels[center..<center+4]),Array(after.pixels[center..<center+4]))
        XCTAssertEqual(after.pixels[(10*240+9)*4+3],0)
    }
}
