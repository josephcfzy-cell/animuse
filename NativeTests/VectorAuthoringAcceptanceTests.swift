import XCTest
@testable import Animuse

final class VectorAuthoringAcceptanceTests:XCTestCase {
    func testOrderedRedrawKeepsSmoothWeightsInkAndHistoricalPoses() throws {
        var p = Project(name:"有权重的袖口")
        p.duration = 2
        let arm = Bone(name:"上臂",head:Vec2(30,80),length:60)
        let forearm = Bone(name:"前臂",head:Vec2(90,80),length:55)
        p.bones = [arm,forearm]
        var shape = VectorShape(fillHex:"#205580",strokeHex:"#202020",strokeWidth:4,
                                commands:Shapes.rect(Rect(minX:60,minY:72,maxX:132,maxY:101)))
        var ink = InkProfile()
        ink.stops = [.init(command:1,width:5,hex:"#202020"),
                     .init(command:2,width:8,hex:"#202020")]
        ink.hiddenEdges = [3]
        shape.ink = ink
        let art = VectorArt(shapes:[shape])
        var sleeve = Layer(name:"袖口",kind:.vector,art:art,bounds:art.bounds,
                           boundBoneIDs:[arm.id,forearm.id],bindingMode:.smooth)
        sleeve.weightOverrides = [1:[arm.id:0.4,forearm.id:0.6]]
        try sleeve.capturePointKey(at:0)
        let first = try XCTUnwrap(PointEditing.points(in:art).first)
        try sleeve.keyPoint(first.ref,to:first.position+Vec2(0,-4),at:1)
        let original = sleeve
        let redraw = VectorArt(shapes:[VectorShape(fillHex:"#F0EFEF",
            commands:Shapes.rect(Rect(minX:60,minY:72,maxX:146,maxY:108)))])
        let guide = Layer(name:"补画",kind:.vector,art:redraw,bounds:redraw.bounds)
        p.layers = [sleeve,guide]
        _ = try VectorAuthoring.apply(layerID:sleeve.id,shape:0,
            operation:.morph(reference:guide.id,shape:0,direction:.forward,seam:0),time:1.5,keyed:true,in:&p)
        let saved = try ProjectFile.decode(JSONEncoder().encode(p))
        let result = try XCTUnwrap(saved.layer(sleeve.id))
        XCTAssertEqual(result.art,original.art)
        XCTAssertEqual(result.art?.shapes[0].ink,ink)
        XCTAssertEqual(result.boundBoneIDs,original.boundBoneIDs)
        XCTAssertEqual(result.weightOverrides,original.weightOverrides)
        XCTAssertEqual(result.pointAnimation?.keys.map(\.time),[0,1,1.5])
        for time in [0.0,0.5,1] {
            XCTAssertEqual(result.vectorArt(at:time),original.vectorArt(at:time))
        }
        XCTAssertEqual(result.vectorArt(at:1.5)?.shapes[0].commands,redraw.shapes[0].commands)
        var invalid = p
        invalid.layers[1].art = VectorArt(shapes:[VectorShape(fillHex:"#FFFF00",
            commands:Shapes.polygon([Vec2(60,72),Vec2(132,72),Vec2(90,100)]))])
        let untouched = invalid
        XCTAssertThrowsError(try VectorAuthoring.apply(layerID:sleeve.id,shape:0,
            operation:.morph(reference:guide.id,shape:0,direction:.forward,seam:0),time:1.5,keyed:true,in:&invalid))
        XCTAssertEqual(invalid,untouched)
    }

    func testCrossTopologyRedrawKeepsPaintedSkinGridAndHistoricalKeys() throws {
        var p = Project(name:"袖口细化")
        p.duration = 2
        let upper = Bone(name:"上臂",head:Vec2(40,80),length:50)
        var lower = Bone(name:"前臂",head:Vec2(90,80),length:55)
        lower.anim.rotation.setKey(time:1,value:35,easing:.linear)
        p.bones = [upper,lower]
        let art = VectorArt(shapes:[VectorShape(fillHex:"#205580",commands:Shapes.rect(
            Rect(minX:65,minY:68,maxX:135,maxY:106)))])
        let redraw = VectorArt(shapes:[VectorShape(fillHex:"#F0EFEF",commands:Shapes.polygon([
            Vec2(65,68),Vec2(102,62),Vec2(147,68),Vec2(150,98),Vec2(128,116),Vec2(65,106)
        ]))])
        var sleeve = Layer(name:"袖口",kind:.vector,art:art,pivot:art.bounds.center,bounds:art.bounds,
                           boundBoneIDs:[upper.id,lower.id],bindingMode:.smooth)
        sleeve.weightOverrides = [1:[upper.id:0.4,lower.id:0.6]]
        try sleeve.capturePointKey(at:0)
        let first = try XCTUnwrap(PointEditing.points(in:art).first)
        try sleeve.keyPoint(first.ref,to:first.position+Vec2(0,-4),at:1)
        let guide = Layer(name:"近景补画",kind:.vector,art:redraw,bounds:redraw.bounds)
        p.layers = [sleeve,guide]
        _ = try VectorAuthoring.apply(layerID:sleeve.id,shape:0,operation:.split(command:1,t:0.5),time:0,keyed:false,in:&p)
        XCTAssertEqual(p.layers[0].pointAnimation?.keys.map(\.time),[0,1])
        _ = try VectorAuthoring.apply(layerID:sleeve.id,shape:0,
            operation:.morph(reference:guide.id,shape:0,direction:.forward,seam:0),time:1.5,keyed:true,in:&p)
        let saved = try ProjectFile.decode(JSONEncoder().encode(p))
        let result = try XCTUnwrap(saved.layer(sleeve.id))
        XCTAssertGreaterThan(try XCTUnwrap(result.art?.shapes[0].commands.count),art.shapes[0].commands.count)
        XCTAssertEqual(result.pointAnimation?.keys.map(\.time),[0,1,1.5])
        XCTAssertEqual(result.pivot,sleeve.pivot)
        XCTAssertEqual(result.boundBoneIDs,sleeve.boundBoneIDs)
        XCTAssertEqual(result.weightOverrides,sleeve.weightOverrides)
        XCTAssertEqual(result.meshSpec().bounds,sleeve.meshSpec().bounds)
        XCTAssertEqual(result.meshSpec().columns,sleeve.meshSpec().columns)
        for time in [0.0,0.5,1.0] {
            let old = try XCTUnwrap(sleeve.vectorArt(at:time))
            let new = try XCTUnwrap(result.vectorArt(at:time))
            XCTAssertEqual(new.shapes[0].commands.first?.endPoint,old.shapes[0].commands.first?.endPoint)
        }
        let pose = Pose(project:saved,time:1.5)
        XCTAssertNotNil(VectorPointPose(layer:result,pose:pose))
    }

    func testTransferPaintBetweenDifferentBindSpaceGrids() throws {
        var p = Project(name:"不同网格的袖口")
        let a = Bone(name:"肩",head:Vec2(0,10),length:20)
        let b = Bone(name:"肘",head:Vec2(20,10),length:30)
        p.bones = [a,b]
        let old = Rect(minX:0,minY:0,maxX:40,maxY:40)
        let new = Rect(minX:10,minY:0,maxX:70,maxY:40)
        let sourceArt = VectorArt(shapes:[VectorShape(fillHex:"#336699",commands:Shapes.rect(old))])
        let targetArt = VectorArt(shapes:[VectorShape(fillHex:"#993366",commands:Shapes.rect(new))])
        var source = Layer(name:"旧袖口",kind:.vector,art:sourceArt,bounds:old,
                           boundBoneIDs:[a.id,b.id],bindingMode:.smooth)
        source.weightOverrides = [0:[a.id:1],1:[b.id:1]]
        var target = Layer(name:"新袖口",kind:.vector,art:targetArt,bounds:new,
                           boundBoneIDs:[b.id,a.id],bindingMode:.smooth)
        target.weightOverrides = [3:[a.id:1]]
        p.layers = [source,target]
        XCTAssertNotEqual(source.meshSpec().columns,target.meshSpec().columns)
        let paint = try XCTUnwrap(MeshBuilder.transferPaint(from:source,to:target,in:p))
        XCTAssertEqual(try XCTUnwrap(paint[0]?[a.id]),0.5,accuracy:1e-8)
        XCTAssertEqual(try XCTUnwrap(paint[0]?[b.id]),0.5,accuracy:1e-8)
        XCTAssertEqual(paint[3],[a.id:1])
        XCTAssertNil(paint[7])
        target.weightOverrides = paint
        p.layers[1] = target
        let saved = try ProjectFile.decode(JSONEncoder().encode(p))
        XCTAssertEqual(saved.layers[1].weightOverrides,paint)
        XCTAssertEqual(saved.layers[0].weightOverrides,source.weightOverrides)
        let text = "迁移权重 从 旧袖口 到 新袖口"
        let plan = try XCTUnwrap(StudioPhrases.plan(text))
        XCTAssertEqual(StudioToolFinder.id("迁移权重"),"weight_transfer")
        XCTAssertEqual(plan.actions.first?.target,"新袖口")
        XCTAssertEqual(plan.actions.first?.switchTo,"旧袖口")
        var original = p
        original.layers[1].weightOverrides = [3:[a.id:1]]
        let review = PreparedPlan(plan,project:original,at:0)
        let candidate = try XCTUnwrap(review.editedProject)
        XCTAssertEqual(candidate.layers[1].weightOverrides,paint)
        XCTAssertEqual(candidate.layers[0],source)
        XCTAssertEqual(candidate.bones,original.bones)
        XCTAssertNil(PreparedPlan(plan,project:candidate,at:0).editedProject)
        var wrongDirection = plan
        wrongDirection.actions[0].target = "旧袖口"
        wrongDirection.actions[0].switchTo = "新袖口"
        XCTAssertTrue(StudioActions.checkedModelPlan(wrongDirection,prompt:text).actions.isEmpty)
        var unsupported = target
        unsupported.boundBoneIDs = [b.id]
        XCTAssertNil(MeshBuilder.transferPaint(from:source,to:unsupported,in:p))

        let newA = Bone(name:"新肩",head:a.head,length:a.length)
        let newB = Bone(name:"新肘",head:b.head,length:b.length)
        let extra = Bone(name:"新袖辅骨",head:Vec2(55,20),length:25)
        var mapped = original
        mapped.bones += [newA,newB,extra]
        mapped.layers[1].boundBoneIDs = [newA.id,extra.id,newB.id]
        mapped.layers[1].weightOverrides = nil
        let textForNewRig = "迁移权重 从 旧袖口 到 新袖口 骨骼映射 肩=新肩,肘=新肘"
        let mapPlan = try XCTUnwrap(StudioPhrases.plan(textForNewRig))
        let withMap = try XCTUnwrap(PreparedPlan(mapPlan,project:mapped,at:0).editedProject)
        XCTAssertEqual(withMap.layers[1].weightOverrides?[0],[newA.id:0.5,newB.id:0.5])
        XCTAssertNil(withMap.layers[1].weightOverrides?[3])
        XCTAssertNil(PreparedPlan(plan,project:mapped,at:0).editedProject)
        mapped.bones[2].head.x += 3
        XCTAssertNil(PreparedPlan(mapPlan,project:mapped,at:0).editedProject)

        // Rotate 90 degrees, double the size and translate. None of the
        // destination vertices overlap the original in canvas coordinates.
        mapped.bones[2].head = Vec2(180,100)
        mapped.bones[3].head = Vec2(180,140)
        for i in 2...3 {
            mapped.bones[i].length *= 2
            mapped.bones[i].restAngle = 90
        }
        let enlarged = Rect(minX:120,minY:100,maxX:200,maxY:180)
        mapped.layers[1].bounds = enlarged
        mapped.layers[1].art = VectorArt(shapes:[VectorShape(fillHex:"#993366",commands:Shapes.rect(enlarged))])
        mapped.layers[1].weightOverrides = [20:[extra.id:1]]
        let registered = try XCTUnwrap(PreparedPlan(mapPlan,project:mapped,at:0).editedProject)
        let rows = try XCTUnwrap(registered.layers[1].weightOverrides)
        XCTAssertEqual(try XCTUnwrap(rows[4]?[newA.id]),1,accuracy:1e-7)
        XCTAssertEqual(try XCTUnwrap(rows[9]?[newB.id]),0.5,accuracy:1e-7)
        XCTAssertEqual(rows[20],[extra.id:1])
        XCTAssertEqual(registered.bones,mapped.bones)
        XCTAssertEqual(registered.layers[0],source)
        mapped.bones[3].length += 1
        XCTAssertNil(PreparedPlan(mapPlan,project:mapped,at:0).editedProject)

        // The second bone now supplies an independent vertical direction.
        // Resize 2x horizontally, 1.5x vertically, then rotate 90 degrees.
        mapped.bones[1].restAngle = 90
        mapped.bones[2].head = Vec2(185,100)
        mapped.bones[3].head = Vec2(185,140)
        mapped.bones[3].restAngle = 180
        mapped.bones[3].length = 45
        let wider = Rect(minX:140,minY:100,maxX:200,maxY:180)
        mapped.layers[1].bounds = wider
        mapped.layers[1].art = VectorArt(shapes:[VectorShape(fillHex:"#993366",commands:Shapes.rect(wider))])
        mapped.layers[1].weightOverrides = [16:[extra.id:1]]
        let resized = try XCTUnwrap(PreparedPlan(mapPlan,project:mapped,at:0).editedProject)
        let field = try XCTUnwrap(resized.layers[1].weightOverrides)
        XCTAssertEqual(try XCTUnwrap(field[3]?[newA.id]),1,accuracy:1e-7)
        XCTAssertEqual(try XCTUnwrap(field[7]?[newB.id]),0.5,accuracy:1e-7)
        XCTAssertEqual(field[16],[extra.id:1])
        mapped.bones[3].restAngle = 172
        XCTAssertNil(PreparedPlan(mapPlan,project:mapped,at:0).editedProject)
        mapped.bones[3].restAngle = 0
        XCTAssertNil(PreparedPlan(mapPlan,project:mapped,at:0).editedProject)
    }

    func testCompatibleRedrawRetainsRigidBindingAndSmartCorrectives() throws {
        var p = Project(name:"袖口补画")
        p.duration = 2
        let bone = Bone(name:"袖骨",head:Vec2(40,80),length:80)
        let driver = Bone(name:"肘部拨杆",head:Vec2(20,30),length:24)
        p.bones = [bone,driver]
        let old = VectorArt(shapes:[VectorShape(fillHex:"205580",commands:Shapes.polygon([
            Vec2(40,72),Vec2(100,72),Vec2(100,95),Vec2(40,95)
        ]))])
        let new = VectorArt(shapes:[VectorShape(fillHex:"205580",commands:Shapes.polygon([
            Vec2(40,72),Vec2(78,71),Vec2(110,72),Vec2(105,98),Vec2(40,95)
        ]))])
        var sleeve = Layer(name:"袖口",kind:.vector,art:old,bounds:old.bounds,
                           boundBoneIDs:[bone.id],bindingMode:.rigid)
        try sleeve.capturePointKey(at:0)
        let corner = try XCTUnwrap(PointEditing.points(in:old).first)
        try sleeve.keyPoint(corner.ref,to:corner.position+Vec2(0,-6),at:1)
        let reference = Layer(name:"补画",kind:.vector,art:new,bounds:new.bounds)
        p.layers = [sleeve,reference]
        try p.setSmartShape(layerID:sleeve.id,driver:driver.id,angle:45,indices:[0],deltas:[Vec2(0,8)])
        _ = try VectorAuthoring.apply(layerID:sleeve.id,shape:0,
            operation:.morph(reference:reference.id,shape:0,direction:.auto,seam:0),time:1.5,keyed:true,in:&p)
        let reopened = try ProjectFile.decode(JSONEncoder().encode(p))
        let corrected = try XCTUnwrap(reopened.layer(sleeve.id))
        XCTAssertEqual(corrected.boundBoneIDs,[bone.id])
        XCTAssertEqual(corrected.pointAnimation?.keys.map(\.time),[0,1,1.5])
        XCTAssertEqual(corrected.smartShapes?.first?.driver,driver.id)
        XCTAssertEqual(corrected.smartShapes?.first?.topology,corrected.art?.pointTopology)
        XCTAssertTrue(corrected.smartShapes?.first?.stops.first?.deltas.contains(where:{ $0.length > 0 }) == true)
        XCTAssertEqual(corrected.vectorArt(at:0)?.bounds,old.bounds)
    }

    func testMagnetDrivesReopenedMetalPixels() throws {
        var p = Project(name:"Magnet")
        p.canvasWidth = 192; p.canvasHeight = 128; p.duration = 2; p.fps = 24
        p.transparentBackground = false; p.backgroundHex = "#07102A"
        let id = try VectorAuthoring.draw(name:"Line",points:[Vec2(20,96),Vec2(96,40),Vec2(172,96)],
            smooth:false,tolerance:0,closed:true,fill:"#F05461",stroke:nil,width:0,appendTo:nil,in:&p)
        try VectorAuthoring.apply(layerID:id,shape:0,
            operation:.magnet(samples:[Vec2(96,40),Vec2(96,76)],radius:33,strength:1,restore:false),
            time:1,keyed:true,in:&p)
        try VectorAuthoring.apply(layerID:id,shape:0,
            operation:.magnet(samples:[Vec2(45,76),Vec2(147,76)],radius:18,strength:1,restore:true),
            time:2,keyed:true,in:&p)
        let reopened = try ProjectFile.decode(JSONEncoder().encode(p))
        XCTAssertEqual(reopened,p)
        let gpu = try XCTUnwrap(Renderer.make())
        gpu.prepare(project:reopened)
        for t in [0.0,1.0,2.0,0.0] {
            let pixels = try XCTUnwrap(gpu.renderBGRA(project:reopened,time:t,width:192,height:128))
            let r = pixels[(56*192+96)*4+2]
            if t == 1 { XCTAssertLessThan(r,50) } else { XCTAssertGreaterThan(r,180) }
            XCTAssertGreaterThan(pixels[(92*192+96)*4+2],180)
        }
    }

    func testSwitchChildMorphAndEndpointsInMetal() throws {
        var p = Project(name:"Vector Switch")
        p.canvasWidth = 192; p.canvasHeight = 128; p.duration = 2; p.fps = 24
        p.backgroundHex = "#FFFFFF"; p.transparentBackground = false
        var group = Layer(name:"Mouth",kind:.switchLayer,order:0)
        func put(_ x:Double,_ name:String,_ order:Int,_ color:String) -> Layer {
            let art = VectorArt(shapes:[VectorShape(fillHex:color,
                commands:Shapes.circle(center:Vec2(x,60),r:17))])
            return Layer(name:name,kind:.vector,parentID:group.id,order:order,art:art,bounds:art.bounds)
        }
        let left = put(52,"A",1,"#F05461"), right = put(140,"O",2,"#2446F0")
        group.childIDs = [left.id,right.id]
        group.anim.switchIndex.keys = [Keyframe(time:1,value:1)]
        p.layers = [group,left,right]
        let legacy = p
        try VectorSwitchInterpolation.set(group.id,enabled:true,in:&p)
        let reopened = try ProjectFile.decode(JSONEncoder().encode(p))
        let oldRenderer = try XCTUnwrap(Renderer.make()), gpu = try XCTUnwrap(Renderer.make())
        oldRenderer.prepare(project:legacy); gpu.prepare(project:reopened)
        func capture(_ renderer:Renderer,_ project:Project,_ t:Double) throws -> [UInt8] {
            try XCTUnwrap(renderer.renderBGRA(project:project,time:t,width:192,height:128))
        }
        func color(_ image:[UInt8],_ x:Int) -> [UInt8] {
            Array(image[(60*192+x)*4..<(60*192+x)*4+3])
        }
        let first = try capture(gpu,reopened,0)
        XCTAssertEqual(first,try capture(oldRenderer,legacy,0))
        let hold = try capture(oldRenderer,legacy,0.5)
        let mid = try capture(gpu,reopened,0.5)
        XCTAssertEqual(color(hold,96),[255,255,255])
        XCTAssertEqual(color(mid,52),[255,255,255])
        XCTAssertGreaterThan(Int(color(mid,96)[2])-Int(color(mid,96)[0]),100)
        XCTAssertEqual(try capture(gpu,reopened,1),try capture(oldRenderer,legacy,1))
        XCTAssertEqual(try capture(gpu,reopened,0),first)
        XCTAssertEqual(try capture(gpu,reopened,0.5),mid)
    }
}
