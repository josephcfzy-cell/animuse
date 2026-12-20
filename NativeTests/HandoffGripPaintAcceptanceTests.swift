import Foundation
import XCTest
@testable import Animuse

/// Pose-level vector-ink tests, not a claim of pixel coverage in arbitrary
/// renders. Each alternative is the same hand/prop location and scene; only
/// the actual contour, native stack, or inherited visibility changes.
final class HandoffGripPaintAcceptanceTests:XCTestCase {
    private static let grip=Vec2(320,480)

    private static func ring(_ radius:Double,reverse:Bool=false) -> [PathCommand] {
        let c=grip
        let a=c+Vec2(-radius,-radius),b=c+Vec2(radius,-radius)
        let d=c+Vec2(-radius,radius),e=c+Vec2(radius,radius)
        return reverse ? [.move(a),.line(d),.line(e),.line(b),.close]
                       : [.move(a),.line(b),.line(e),.line(d),.close]
    }

    private static func stage(hole:Bool,cuff:Bool,cuffInFront:Bool=true,reverseInner:Bool=true,
                              ink:String="#7E346C",cuffAlpha:Double=1,groupAlpha:Double=1) -> Project {
        var p=Project(name:"Grip visibility witness")
        var actor=Layer(name:"阿宁",kind:.group,order:10,tags:["director:drawn-rig"])
        if groupAlpha != 1 { actor.anim.opacity.setKey(time:0,value:groupAlpha) }
        let silhouette=ring(23)+(hole ? ring(12,reverse:reverseInner) : [])
        // An invisible positive centre dot would fool a tag or broad-bounds
        // comparison and should not fill the real winding hole.
        let arm=VectorArt(shapes:[VectorShape(fillHex:"#D3A781",commands:silhouette),
                                  VectorShape(fillHex:"#00000000",commands:ring(8))])
        let armLayer=Layer(name:"阿宁 · 近臂",kind:.vector,parentID:actor.id,order:10,art:arm,bounds:arm.bounds)
        actor.childIDs=[armLayer.id]
        p.layers=[actor,armLayer]
        if cuff {
            let shape=VectorArt(shapes:[VectorShape(fillHex:ink,commands:ring(18))])
            var cover=Layer(name:"阿宁 · 近袖口",kind:.vector,parentID:actor.id,order:cuffInFront ? 11 : 9,
                            art:shape,bounds:shape.bounds,tags:["director:detail-of:近臂"])
            if cuffAlpha != 1 { cover.anim.opacity.setKey(time:0,value:cuffAlpha) }
            p.layers[0].childIDs.append(cover.id)
            p.layers.append(cover)
        }
        let prop=VectorArt(shapes:[VectorShape(fillHex:"#FFC56C",commands:ring(26))])
        p.layers.append(Layer(name:"星星",kind:.vector,order:20,art:prop,pivot:grip,bounds:prop.bounds,
                              tags:["prop","film-prop:star"]))
        return p
    }

    func testPosePaintDistinguishesRealContactFromSleeveCoverAndWindingHole() throws {
        // Separate in front of the arm/cuff as in the ordinary exchange.
        // The prop remains painted and active in every trial.
        func check(_ project:Project,_ expected:DirectorStage.GripPaintState,
                   file:StaticString=#filePath,line:UInt=#line) throws {
            let p=try ProjectFile.decode(JSONEncoder().encode(project))
            let arm=try XCTUnwrap(p.layers.first { $0.name == "阿宁 · 近臂" },file:file,line:line)
            let prop=try XCTUnwrap(p.layers.first { $0.tags.contains("film-prop:star") },file:file,line:line)
            let pose=Pose(project:p,time:p.frameClock.seconds(5))
            XCTAssertTrue(pose.isVisible(arm),file:file,line:line)
            XCTAssertTrue(pose.isVisible(prop),file:file,line:line)
            XCTAssertEqual(DirectorStage.gripPaintState(arm:arm,prop:prop,grip:Self.grip,pose:pose,stack:p.renderOrder),
                           expected,file:file,line:line)
        }
        try check(Self.stage(hole:false,cuff:false),.paintedContact)
        try check(Self.stage(hole:true,cuff:false),.openGap)
        // A nested contour in the same direction is still filled by the
        // app's nonzero winding rule; a generic even-odd check would fail.
        try check(Self.stage(hole:true,cuff:false,reverseInner:false),.paintedContact)
        try check(Self.stage(hole:true,cuff:true),.sleeveCover)
        try check(Self.stage(hole:true,cuff:true,cuffInFront:false),.openGap)
        try check(Self.stage(hole:true,cuff:true,ink:"#00000000"),.openGap)
        var foreign=Self.stage(hole:true,cuff:true)
        let sleeve=try XCTUnwrap(foreign.layers.firstIndex { $0.name == "阿宁 · 近袖口" })
        foreign.layers[sleeve].name="阿宁 · 未授权前景"
        try check(foreign,.indeterminate)
        try check(Self.stage(hole:true,cuff:true,cuffAlpha:0.6),.indeterminate)
        try check(Self.stage(hole:false,cuff:false,groupAlpha:0.7),.indeterminate)
    }
}
