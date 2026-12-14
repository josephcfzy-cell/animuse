import XCTest
@testable import Animuse

final class AdvancedRigAcceptanceTests:XCTestCase {
    func testOffsetCaptureAndHiddenControlsPreserveMetalPixels() throws {
        var project = Project(name:"Rig offset capture")
        project.canvasWidth = 300; project.canvasHeight = 180
        project.duration = 2; project.fps = 24; project.transparentBackground = true
        let art = VectorArt(shapes:[VectorShape(fillHex:"#E67745",commands:Shapes.circle(center:Vec2(146,92),r:13))])
        let layer = Layer(name:"Badge",kind:.vector,art:art,bounds:art.bounds)
        var b = Bone(name:"Arm",head:Vec2(80,80),length:60)
        b.anim.x.setKey(time:0,value:0); b.anim.x.setKey(time:1,value:35)
        b.anim.y.setKey(time:0,value:0); b.anim.y.setKey(time:1,value:20)
        b.anim.rotation.setKey(time:0,value:0); b.anim.rotation.setKey(time:1,value:27)
        project.bones = [b]; project.layers = [layer]
        let gpu = try XCTUnwrap(Renderer.make())
        func pixels(_ p:Project,_ t:Double) throws -> [UInt8] {
            gpu.prepare(project:p)
            return try XCTUnwrap(gpu.renderBGRA(project:p,time:t,width:300,height:180))
        }
        let before = try pixels(project,1)
        try RigidBindEdit.apply(.capture(layer:layer.id,bone:b.id,time:1),in:&project)
        let after = try pixels(project,1)
        let resident = (92*300+146)*4
        XCTAssertEqual(Array(before[resident..<resident+4]),Array(after[resident..<resident+4]))
        XCTAssertGreaterThan(after[resident+3],250)
        XCTAssertLessThan(zip(before,after).filter { abs(Int($0.0)-Int($0.1)) > 3 }.count,120)
        XCTAssertNotEqual(try pixels(project,0),after)
        try RigVisibility.apply(bones:[b.id],hidden:true,in:&project)
        XCTAssertEqual(try pixels(project,1),after)
        XCTAssertNil(Pose(project:project,time:1).hitBone(at:Vec2(115,100),tolerance:3))
    }

    func testRealtimeFKUpdatesNativePixelsWithoutBaking() throws {
        var p = Project(name:"Live FK")
        p.canvasWidth=300; p.canvasHeight=180; p.duration=3; p.fps=24; p.transparentBackground=true
        var src = Bone(name:"Driver",head:Vec2(40,75),length:52)
        src.anim.rotation.setKey(time:0,value:0,easing:.linear)
        src.anim.rotation.setKey(time:1,value:80,easing:.linear)
        let follower=Bone(name:"Follower",head:Vec2(140,90),length:58)
        p.bones=[src,follower]
        let vec=VectorArt(shapes:[VectorShape(fillHex:"#67D8BF",commands:Shapes.circle(center:Vec2(174,90),r:8))])
        p.layers=[Layer(name:"Follower witness",kind:.vector,art:vec,bounds:vec.bounds,boundBoneIDs:[follower.id],bindingMode:.rigid)]
        try FKFollowEdit.apply(.set(follower:follower.id,source:src.id,frames:6,mix:0.5),in:&p)
        let gpu=try XCTUnwrap(Renderer.make())
        func render(_ project:Project) throws -> [UInt8] {
            gpu.prepare(project:project)
            return try XCTUnwrap(gpu.renderBGRA(project:project,time:1,width:300,height:180))
        }
        let old=try render(p)
        p.bones[0].anim.rotation.setKey(time:1,value:160,easing:.linear)
        let changed=try render(p)
        XCTAssertNotEqual(old,changed)
        let first=(107*300+169)*4+3
        let later=(119*300+157)*4+3
        XCTAssertGreaterThan(old[first],250); XCTAssertLessThan(changed[first],128)
        XCTAssertGreaterThan(changed[later],250)
        XCTAssertTrue(try XCTUnwrap(p.bone(follower.id)).anim.rotation.keys.isEmpty)
        // A delayed XY offset and a leading scale must reach the Metal
        // renderer as well as static Pose. No follower key is authored.
        let keys=follower.anim
        p.bones[0].anim.x.setKey(time:0,value:0,easing:.linear)
        p.bones[0].anim.x.setKey(time:1,value:48,easing:.linear)
        p.bones[0].anim.y.setKey(time:0,value:0,easing:.linear)
        p.bones[0].anim.y.setKey(time:1,value:-24,easing:.linear)
        p.bones[0].anim.scaleX.setKey(time:1,value:1,easing:.linear)
        p.bones[0].anim.scaleX.setKey(time:1.25,value:1.5,easing:.linear)
        p.bones[0].anim.scaleY.setKey(time:1,value:1,easing:.linear)
        p.bones[0].anim.scaleY.setKey(time:1.25,value:0.8,easing:.linear)
        try FKFollowEdit.apply(.set(follower:follower.id,source:src.id,frames:6,mix:1,group:.position),in:&p)
        try FKFollowEdit.apply(.set(follower:follower.id,source:src.id,frames:-6,mix:1,group:.scale),in:&p)
        let composed=try render(p)
        let withXY=(116*300+201)*4+3, withoutXY=(134*300+165)*4+3
        XCTAssertGreaterThan(composed[withXY],250)
        XCTAssertLessThan(composed[withoutXY],128)
        try FKFollowEdit.apply(.clear(follower:follower.id,group:.position),in:&p)
        let released=try render(p)
        XCTAssertLessThan(released[withXY],128)
        XCTAssertGreaterThan(released[withoutXY],250)
        XCTAssertEqual(try XCTUnwrap(p.bone(follower.id)).anim,keys)
    }

}
