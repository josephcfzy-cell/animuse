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
    func testPrivatePointKeysReadBackFromMetal() throws {
        var p = Project(name:"Private smile")
        p.canvasWidth = 240; p.canvasHeight = 80
        p.fps = 24; p.duration = 2; p.transparentBackground = true
        let root = Bone(name:"Root",head:Vec2(20,48),length:16)
        var source = Layer(name:"Speaker",kind:.group,order:1)
        let box = Rect(minX:10,minY:16,maxX:38,maxY:60)
        let art = VectorArt(shapes:[VectorShape(fillHex:"#FF0000",commands:Shapes.rect(box))])
        var patch = Layer(name:"Lip",kind:.vector,parentID:source.id,order:1,art:art,pivot:box.center,bounds:box)
        let point = PointRef(shape:0,command:1,role:.anchor)
        patch.boundBoneIDs = [root.id]; patch.bindingMode = .rigid
        try patch.capturePointKey(at:0,easing:.easeInOut)
        try patch.keyPoint(point,to:Vec2(42,16),at:1,easing:.linear)
        source.childIDs = [patch.id]
        p.bones = [root]; p.layers = [source,patch]
        let a = try p.makeRigReference(to:source.id)
        let b = try p.makeRigReference(to:source.id)
        for (wrapper,x) in [(a,80.0),(b,160.0)] {
            let i = try XCTUnwrap(p.layerIndex(wrapper))
            p.layers[i].anim.x.setKey(time:0,value:x,easing:.linear)
        }
        try p.editRigReferencePoint(a,sourceLayer:patch.id,edit:.key(point:point,frame:12,delta:Vec2(28,0)))
        try p.editRigReferencePoint(a,sourceLayer:patch.id,edit:.key(point:point,frame:24,delta:.zero))
        p = try ProjectFile.decode(JSONEncoder().encode(p))
        let renderer = try XCTUnwrap(Renderer.make())
        func frames(_ scene:Project) throws -> [[UInt8]] {
            renderer.prepare(project:scene,streamingShotAssets:true)
            return try [12,24,6,0,18,12].map { frame in
                let pixels = try XCTUnwrap(renderer.renderBGRA(project:scene,time:scene.frameClock.seconds(frame),width:240,height:80))
                for dx in [0,80,160] {
                    let outer = 4*(20*240 + dx + 53)
                    let inner = 4*(20*240 + dx + 20)
                    let expanded = dx == 80 && frame == 12
                    XCTAssertGreaterThan(pixels[inner+3],245)
                    XCTAssertEqual(Double(pixels[outer+3]),expanded ? 255 : 0,accuracy:3)
                    XCTAssertEqual(Double(pixels[outer+2]),expanded ? 255 : 0,accuracy:3)
                }
                return pixels
            }
        }
        let live = try frames(p)
        try p.unlinkRigReference(a)
        XCTAssertEqual(try frames(p),live,"detaching must retain keyed poses, not just frame zero")
        p.layers[try XCTUnwrap(p.layerIndex(patch.id))].art?.shapes[0].fillHex = "#00FF00"
        try p.refreshRigReferences()
        let refreshed = try frames(p)
        for frame in refreshed {
            for dx in [0,80,160] {
                let i = 4*(20*240 + dx + 20)
                XCTAssertGreaterThan(frame[i+(dx == 80 ? 2 : 1)],245)
            }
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

extension NestedReferencesAcceptanceTests {
    func testSavedRigPerformanceReopensWithoutShelfInMetal() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("saved-performer-" + UUID().uuidString)
        defer { try? FileManager.default.removeItem(at:dir) }
        let library = DocumentLibrary(directory:dir)
        var host = Project(name:"Take")
        host.canvasWidth = 160; host.canvasHeight = 80
        host.transparentBackground = true; host.fps = 24; host.duration = 1
        var source = host
        source.name = "Actor"
        let bone = Bone(name:"Finger",head:Vec2(12,24),length:16)
        let mark = VectorArt(shapes:[VectorShape(fillHex:"#FF0000",
            commands:Shapes.rect(Rect(minX:10,minY:18,maxX:26,maxY:30)))])
        var root = Layer(name:"Rig",kind:.group)
        let hand = Layer(name:"Hand",kind:.vector,parentID:root.id,order:1,
                         art:mark,bounds:mark.bounds,boundBoneIDs:[bone.id],bindingMode:.rigid)
        root.childIDs = [hand.id]; source.layers = [root,hand]; source.bones = [bone]
        let actor = DocumentLibrary.draft(name:source.name), shot = DocumentLibrary.draft(name:host.name)
        try library.save(source,to:actor)
        host = try ReferenceShelf.perform(.attach(actor.id,root.id),host:host,hostID:shot.id,library:library).project
        let shelf = try XCTUnwrap(host.fileLinkedSceneList.first)
        let cached = try XCTUnwrap(shelf.layers[hand.id])
        let index = try XCTUnwrap(host.layerIndex(shelf.groupID))
        host.layers[index].visible = false
        let first = try host.makeRigReference(to:shelf.groupID)
        let second = try host.makeRigReference(to:shelf.groupID)
        let firstIndex = try XCTUnwrap(host.layerIndex(first)), secondIndex = try XCTUnwrap(host.layerIndex(second))
        host.layers[firstIndex].anim.x.setKey(time:0,value:50)
        host.layers[secondIndex].anim.x.setKey(time:0,value:100)
        try host.editRigReferenceLayerChannel(first,sourceLayer:cached,channel:.y,edit:.key(frame:12,value:28))
        source.layers[1].art?.shapes[0].fillHex = "#00FF00"
        try library.save(source,to:actor)
        let refreshed = try ReferenceShelf.perform(.refresh(shelf.id,reset:false),host:host,hostID:shot.id,library:library).project
        let pack = dir.appendingPathComponent("TwoTakes.animuse-pack")
        try ProjectPack.save(refreshed,audioURL:nil,to:pack)
        try library.delete(id:actor.id)
        let reopened = try ProjectPack.load(Data(contentsOf:pack)).0
        XCTAssertEqual(refreshed,reopened)
        let renderer = try XCTUnwrap(Renderer.make())
        for (project,green) in [(host,false),(reopened,true)] {
            renderer.prepare(project:project,streamingShotAssets:true)
            for (t,y) in [(0.0,24),(0.5,52)] {
                let pixels = try XCTUnwrap(renderer.renderBGRA(project:project,time:t,width:160,height:80))
                for (x,h) in [(68,y),(118,24)] {
                    let k = 4*(h*160+x)
                    XCTAssertGreaterThan(pixels[k + (green ? 1:2)],245)
                    XCTAssertLessThan(pixels[k + (green ? 2:1)],10)
                }
                XCTAssertEqual(pixels[4*(24*160+18)+3],0,"Hidden cached rig must not leak onto stage")
                XCTAssertEqual(pixels[4*(52*160+118)+3],0,"The other performance cannot inherit the first one's move")
            }
        }
    }
}

extension NestedReferencesAcceptanceTests {
    func testPrivateBezierHandlesStayOnTheirSideInMetal() throws {
        var scene = Project(name:"Two sides of a smile")
        scene.canvasWidth = 480; scene.canvasHeight = 80
        scene.fps = 24; scene.duration = 2; scene.transparentBackground = true
        let bone = Bone(name:"Head",head:Vec2(20,48),length:16)
        var root = Layer(name:"Speaker",kind:.group,order:1)
        let cubic = VectorShape(fillHex:"#FF0000",commands:[
            .move(Vec2(8,36)),.cubic(c1:Vec2(30,36),c2:Vec2(52,36),to:Vec2(74,36)),
            .line(Vec2(74,70)),.line(Vec2(8,70)),.close
        ])
        let quad = VectorShape(fillHex:"#0000FF",commands:[
            .move(Vec2(88,36)),.quad(control:Vec2(120,36),to:Vec2(152,36)),
            .line(Vec2(152,70)),.line(Vec2(88,70)),.close
        ])
        let art = VectorArt(shapes:[cubic,quad])
        let mouth = Layer(name:"Expression",kind:.vector,parentID:root.id,order:1,art:art,
                          pivot:art.bounds.center,bounds:art.bounds,boundBoneIDs:[bone.id],bindingMode:.rigid)
        root.childIDs = [mouth.id]; scene.layers = [root,mouth]; scene.bones = [bone]
        let solo = try scene.makeRigReference(to:root.id)
        let other = try scene.makeRigReference(to:root.id)
        for (id,x) in [(solo,160.0),(other,320.0)] {
            let i = try XCTUnwrap(scene.layerIndex(id))
            scene.layers[i].anim.x.setKey(time:0,value:x)
        }
        let handles:[(PointRef,Double)] = [
            (.init(shape:0,command:1,role:.controlOut),-34),
            (.init(shape:0,command:1,role:.controlIn),34),
            (.init(shape:1,command:1,role:.controlIn),26)
        ]
        for (point,amount) in handles {
            for (frame,delta) in [(12,amount),(24,-amount),(36,0.0)] {
                try scene.editRigReferencePoint(solo,sourceLayer:mouth.id,edit:.key(point:point,frame:frame,delta:Vec2(0,delta)))
            }
        }
        let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".animuse-pack")
        defer { try? FileManager.default.removeItem(at:file) }
        try ProjectPack.save(scene,audioURL:nil,to:file)
        let reopened = try ProjectPack.load(Data(contentsOf:file)).0
        XCTAssertEqual(reopened,scene)
        let renderer = try XCTUnwrap(Renderer.make())
        func render(_ p:Project) throws -> [[UInt8]] {
            renderer.prepare(project:p,streamingShotAssets:true)
            return try [24,12,36,0,12].map { frame in
                let pixels = try XCTUnwrap(renderer.renderBGRA(project:p,time:p.frameClock.seconds(frame),width:480,height:80))
                for dx in [0,160,320] {
                    let raised = dx == 160 && frame == 12
                    let lowered = dx == 160 && frame == 24
                    func verify(_ x:Int,_ y:Int,_ component:Int,_ inside:Bool) {
                        let offset = 4*(480*y+dx+x)
                        XCTAssertEqual(Double(pixels[offset+3]),inside ? 255 : 0,accuracy:3)
                        XCTAssertEqual(Double(pixels[offset+component]),inside ? 255 : 0,accuracy:3)
                    }
                    // Cubic X is affine; at u=1/4 and 3/4 the two handles
                    // shift Y by ±9.56 px. At u=1/2 the quadratic shifts 13.
                    verify(24,31,2,raised); verify(24,40,2,!lowered)
                    verify(57,31,2,lowered); verify(57,40,2,!raised)
                    verify(120,30,0,lowered); verify(120,42,0,!raised)
                }
                return pixels
            }
        }
        let pixels = try render(reopened)
        var detached = reopened
        try detached.unlinkRigReference(solo)
        XCTAssertEqual(try render(detached),pixels)
    }
}

extension NestedReferencesAcceptanceTests {
    @MainActor func testInteriorPointColoursFollowAnimatedVertexInMetal() throws {
        var base = Project(name:"Editable three-colour interior")
        base.canvasWidth = 156; base.canvasHeight = 146
        base.fps = 24; base.duration = 2; base.transparentBackground = true
        let triangle = VectorShape(fillHex:"#202020",strokeHex:"#FFFFFF",strokeWidth:2,
            commands:Shapes.polygon([Vec2(12,12),Vec2(132,12),Vec2(12,132)]))
        let art = VectorArt(shapes:[triangle])
        var source = Layer(name:"Painted triangle",kind:.vector,art:art,pivot:art.bounds.center,bounds:art.bounds)
        try source.capturePointKey(at:0,easing:.linear)
        try source.keyPoint(.init(shape:0,command:1,role:.anchor),to:Vec2(92,32),at:1,easing:.linear)
        base.layers = [source]
        let vm = AppModel()
        vm.project = base
        for (i,hex) in ["#FF0000","#00FF00","#0000FF"].enumerated() {
            let preview = try vm.previewPointColors(layer:source.id,shape:0,vertices:[i],
                pigment:.init(hex:hex,strength:1),epoch:vm.documentEpoch,revision:vm.revision)
            try vm.commitPointColors(preview)
        }
        let packed = try ProjectFile.decode(JSONEncoder().encode(vm.project))
        let renderer = try XCTUnwrap(Renderer.make())
        renderer.prepare(project:packed,streamingShotAssets:true)
        for t in [1.0,0,0.5,0.0] {
            let px = try XCTUnwrap(renderer.renderBGRA(project:packed,time:t,width:156,height:146))
            let red = (42*156+36)*4
            let u = 24.5/(120-40*t), v = (30.5-20*t*u)/120
            for (component,expected) in [(2,1-u-v),(1,u),(0,v)] {
                XCTAssertEqual(Double(px[red+component]),255*expected,accuracy:5)
            }
            XCTAssertEqual(px[red+3],255)
            XCTAssertEqual(px[4*(132*156+144)+3],0)
        }
        vm.undo(); vm.undo(); vm.undo()
        XCTAssertEqual(vm.project,base,"color edit restores original shape keys, not sampled geometry")
    }
}
