import XCTest
@testable import Animuse

/// Real three-level on-disk reference merge, package resume and Metal output.
/// Make a fresh shelf; never edit an actual project or operation preference.
final class NestedReferencesAcceptanceTests: XCTestCase {
    func testNestedRefreshRoundTripAndPixels() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("nested-" + UUID().uuidString)
        defer { try? FileManager.default.removeItem(at:dir) }
        let shelf = DocumentLibrary(directory:dir)
        func empty(_ name:String) -> Project {
            var p = Project(name:name)
            p.canvasWidth = 128; p.canvasHeight = 80; p.fps = 24; p.duration = 2
            p.transparentBackground = true
            return p
        }
        var leaf = empty("Glyph")
        let art = VectorArt(shapes:[VectorShape(fillHex:"#FF0000",commands:Shapes.rect(Rect(center:Vec2(35,32),size:Vec2(12,12))))])
        let glyph = Layer(name:"Glyph",kind:.vector,order:0,art:art,bounds:art.bounds)
        leaf.layers = [glyph]
        let a = DocumentLibrary.draft(name:leaf.name)
        try shelf.save(leaf,to:a)
        var shot = empty("Shot")
        let b = DocumentLibrary.draft(name:shot.name)
        shot = try ReferenceShelf.perform(.attach(a.id,nil),host:shot,hostID:b.id,library:shelf).project
        let shotRef = try XCTUnwrap(shot.linkedSceneList.first)
        let shotID = try XCTUnwrap(shotRef.layers[glyph.id])
        shot.layers[try XCTUnwrap(shot.layerIndex(shotID))].anim.x.setKey(time:0,value:18)
        let shotBytes = try shelf.save(shot,to:b)
        var host = empty("Reel")
        let c = DocumentLibrary.draft(name:host.name)
        host = try ReferenceShelf.perform(.attach(b.id,nil),host:host,hostID:c.id,library:shelf).project
        let outer = try XCTUnwrap(host.linkedSceneList.first)
        let hostID = try XCTUnwrap(outer.layers[shotID])
        let i = try XCTUnwrap(host.layerIndex(hostID))
        host.layers[i].anim.y.setKey(time:0,value:12)
        host.layers[i].anim.y.setKey(time:1,value:18)
        leaf.layers[0].art?.shapes[0].fillHex = "#00FF00"
        leaf.layers[0].anim.x.setKey(time:0,value:52)
        try shelf.save(leaf,to:a)
        let first = try ReferenceShelf.perform(.refreshDependencies([outer]),host:host,hostID:c.id,library:shelf).project
        let url = dir.appendingPathComponent("reel.animuse-pack")
        try ProjectPack.save(first,audioURL:nil,to:url)
        try shelf.delete(id:a.id)
        let reopened = try ProjectPack.load(Data(contentsOf:url)).0
        XCTAssertEqual(reopened,first)
        let layer = try XCTUnwrap(reopened.layer(hostID))
        XCTAssertEqual(layer.anim.x.value(at:0),18)
        XCTAssertEqual(layer.anim.y.value(at:1),18)
        let file = try XCTUnwrap(shelf.list().first(where:{ $0.id == b.id }))
        XCTAssertEqual(try Data(contentsOf:file.url),shotBytes)
        let renderer = try XCTUnwrap(Renderer.make())
        for (p,t,y,green) in [(host,0.0,44,false),(reopened,0.0,44,true),(reopened,1.0,50,true)] {
            renderer.prepare(project:p)
            let pixels = try XCTUnwrap(renderer.renderBGRA(project:p,time:t,width:128,height:80))
            let offset = 4*(y*128 + 53)
            XCTAssertGreaterThan(pixels[offset + (green ? 1 : 2)],245)
            XCTAssertLessThan(pixels[offset + (green ? 2 : 1)],10)
            XCTAssertEqual(pixels[4*(32*128 + 35)+3],0)
        }
    }
}

extension NestedReferencesAcceptanceTests {
    func testC09PlateRefreshAndKeyedLightMetal() throws {
        func blank(_ name: String) -> Project {
            var p = Project(name:name)
            p.canvasWidth = 128; p.canvasHeight = 80; p.duration = 3; p.fps = 24
            for (i,k) in ["景","光"].enumerated() {
                let size = i == 0 ? Vec2(128,80) : Vec2(48,48)
                let center = Vec2(64,40)
                let shape = VectorShape(fillHex:i == 0 ? "#001010":"#FFFFFF00",
                                        commands:Shapes.rect(Rect(center:center,size:size)))
                let art = VectorArt(shapes:[shape])
                p.layers.append(Layer(name:name+k,kind:.vector,order:i,art:art,pivot:center,bounds:art.bounds))
            }
            return p
        }
        var source = blank("甲")
        let lamp = source.layers[1].id
        for (time, color) in [(0.0,"#FF3300"),(2.0,"#0055FF")] {
            try LinkedScenes.Continuity.lightKey(lamp,at:time,center:Vec2(0.5,0.5),radius:0.5,rgb:color,gain:1,in:&source)
        }
        var scene = blank("乙")
        let ref = try LinkedScenes.attach(source:source,sourceID:"master",hostID:"shot",to:&scene)
        let link = try XCTUnwrap(scene.linkedSceneList.first)
        let ids = try source.layers.map { try XCTUnwrap(link.layers[$0.id]) }
        let local = scene.layers.prefix(2).map(\.id)
        scene.layers[try XCTUnwrap(scene.layerIndex(link.groupID))].visible = false
        try ReferenceShelf.PlateEdit.bind(ids[0],ids[1],local[0],local[1],0.5).apply(in:&scene)
        let renderer = try XCTUnwrap(Renderer.make())
        func verify(_ p: Project, green: Bool) throws {
            renderer.prepare(project:p)
            for (time, blue) in [(0.0,false),(0.5,false),(2.5,true)] {
                let bgra = try XCTUnwrap(renderer.renderBGRA(project:p,time:time,width:128,height:80))
                let k = (40*128+64)*4
                XCTAssertGreaterThan(bgra[k + (blue ? 0:2)],215)
                XCTAssertLessThan(bgra[k + (blue ? 2:0)],45)
                let outside = bgra[(20*128+14)*4+1]
                if green { XCTAssertGreaterThan(outside,200) }
                else { XCTAssertLessThan(outside,80) }
            }
        }
        try verify(scene,green:false)
        source.layers[0].art?.shapes[0].fillHex = "#00FF00"
        try LinkedScenes.refresh(ref,source:source,hostID:"shot",in:&scene)
        try verify(ProjectFile.decode(JSONEncoder().encode(scene)),green:true)
    }
}

extension NestedReferencesAcceptanceTests {
    /// A rendered character must read its own hidden two-stage mask, not the
    /// original puppet or the neighboring instance's atlas tile.
    func testWholeRigMatteTracksSourceAndFreezesOnDetachInMetal() throws {
        var project = Project(name:"Puppet matte atlas")
        project.canvasWidth = 240
        project.canvasHeight = 80
        project.fps = 24
        project.duration = 1
        project.transparentBackground = true
        let bone = Bone(name:"Main",head:Vec2(44,36),length:16)
        project.bones = [bone]

        func rect(_ name:String,_ color:String,_ box:Rect,_ order:Int,_ parent:UUID) -> Layer {
            let art = VectorArt(shapes:[VectorShape(fillHex:color,commands:Shapes.rect(box))])
            return Layer(name:name,kind:.vector,parentID:parent,order:order,art:art,pivot:box.center,bounds:box)
        }

        var source = Layer(name:"Source puppet",kind:.group,order:10)
        var inner = Layer(name:"Hidden aperture",kind:.group,parentID:source.id,order:1,visible:false)
        inner.isolatedGroup = true
        let slit = rect("Slit","#FFFFFF",Rect(minX:36,minY:26,maxX:46,maxY:50),0,inner.id)
        inner.childIDs = [slit.id]
        var outer = Layer(name:"Hidden combined matte",kind:.group,parentID:source.id,order:2,visible:false)
        outer.isolatedGroup = true
        var silhouette = rect("Half alpha","#FFFFFF",Rect(minX:27,minY:20,maxX:67,maxY:57),0,outer.id)
        silhouette.anim.opacity.setKey(time:0,value:0.5)
        silhouette.installMaskStack([MaskStencil(source:inner.id,composited:true)])
        outer.childIDs = [silhouette.id]
        var body = rect("Body","#FF0000",Rect(minX:20,minY:16,maxX:70,maxY:65),3,source.id)
        body.boundBoneIDs = [bone.id]
        body.bindingMode = .rigid
        body.installMaskStack([MaskStencil(source:outer.id,composited:true)])
        source.childIDs = [inner.id,outer.id,body.id]
        project.layers = [source,inner,slit,outer,silhouette,body]
        try ProjectFile.validate(project)
        let a = try project.makeRigReference(to:source.id)
        let b = try project.makeRigReference(to:source.id)
        for (id,x) in [(a,76.0),(b,152.0)] {
            let index = try XCTUnwrap(project.layerIndex(id))
            project.layers[index].anim.x.setKey(time:0,value:x)
        }
        try project.refreshRigReferences()
        project = try ProjectFile.decode(JSONEncoder().encode(project))

        let renderer = try XCTUnwrap(Renderer.make())
        func frame(_ p:Project) throws -> [UInt8] {
            renderer.prepare(project:p,streamingShotAssets:true)
            return try XCTUnwrap(renderer.renderBGRA(project:p,time:0,width:240,height:80))
        }
        func check(_ pixels:[UInt8],_ x:Int,_ alpha:Double) {
            let i = 4*(36*240+x)
            XCTAssertEqual(pixels[i],0)
            XCTAssertEqual(pixels[i+1],0)
            XCTAssertEqual(Double(pixels[i+2]),alpha,accuracy:3,"red at \(x)")
            XCTAssertEqual(Double(pixels[i+3]),alpha,accuracy:3,"alpha at \(x)")
        }

        let before = try frame(project)
        for shift in [0,76,152] {
            check(before,41+shift,127.5)
            check(before,55+shift,0)
        }
        try project.editRigReferenceLayerChannel(a,sourceLayer:slit.id,channel:.x,edit:.key(frame:0,value:14))
        let privateCut = try frame(ProjectFile.decode(JSONEncoder().encode(project)))
        for shift in [0,152] {
            check(privateCut,41+shift,127.5)
            check(privateCut,55+shift,0)
        }
        check(privateCut,117,0)
        check(privateCut,131,127.5)
        try project.editRigReferenceLayerChannel(a,sourceLayer:slit.id,channel:.x,edit:.followSource)
        XCTAssertEqual(try frame(project),before,"Restoring just the private matte axis reuses the source")
        try project.unlinkRigReference(b)
        XCTAssertEqual(try frame(project),before,"Detaching a live rig preserves its evaluated matte")
        let i = try XCTUnwrap(project.layerIndex(slit.id))
        project.layers[i].anim.x.setKey(time:0,value:14)
        try project.refreshRigReferences()
        let after = try frame(project)
        for shift in [0,76] {
            check(after,41+shift,0)
            check(after,55+shift,127.5)
        }
        check(after,193,127.5)
        check(after,207,0)
        XCTAssertEqual(try frame(ProjectFile.decode(JSONEncoder().encode(project))),after)
    }
}
