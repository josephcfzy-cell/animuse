import Foundation

/// Original, hand-constructed rig. No external artwork, program, path or key.
func railScene() throws -> Project {
    var p = Project(name:"星潮 · Helio")
    p.canvasWidth = 480; p.canvasHeight = 270; p.fps = 24; p.duration = 2
    p.transparentBackground = false; p.backgroundHex = "#10203C"
    func disk(_ center:Vec2, _ r:Double, _ color:String) -> VectorShape {
        VectorShape(fillHex:color,commands:Shapes.circle(center:center,r:r))
    }
    func layer(_ name:String, _ shapes:[VectorShape], _ order:Int, pivot:Vec2 = Vec2(240,135)) -> Layer {
        let art = VectorArt(shapes:shapes)
        return Layer(name:name,kind:.vector,order:order,art:art,pivot:pivot,bounds:art.bounds)
    }
    let center = Vec2(240,144)
    var sky = [disk(center,118,"#162B4A"),disk(center,103,"#1B3A56"),
               disk(center,94,"#275167"),disk(center,90,"#1A354F")]
    for i in 0..<43 {
        let q = Vec2(Double((37*i+3)%477),Double((73*i+6)%264))
        sky.append(disk(q,Double(i%4)*0.46+0.5,["#7499A0","#F5DDAA","#608095"][i%3]))
    }
    var background = layer("暮色",sky,0)
    background.production = .init(tags:["color board","sky"],note:"private draft 011",color:.purple)
    var sun = layer("双日",[disk(center,62,"#FF9B48"),disk(Vec2(411,56),15,"#FF9B48")],1)
    sun.production = .init(tags:["lighting"],note:"",color:nil)
    var sail = VectorShape(fillHex:"#00000000",strokeHex:"#68E4DA",strokeWidth:4,
                     commands:[.move(Vec2(33,211)),.cubic(c1:Vec2(96,65),c2:Vec2(369,241),to:Vec2(446,85)),
                               .line(Vec2(469,82)),.line(Vec2(465,57))])
    var pen = InkProfile()
    pen.stops = [.init(command:0,width:1,hex:"#68E4DA",time:nil),
                 .init(command:1,width:9,hex:"#68E4DA",time:nil),
                 .init(command:1,width:9,hex:"#68E4DA",time:0),
                 .init(command:1,width:2,hex:"#68E4DA",time:1),
                 .init(command:1,width:9,hex:"#68E4DA",time:47/24.0)]
    pen.hiddenEdges = [2]
    pen.keys = [.init(time:0,start:0,end:0.25,widthScale:1),
                .init(time:1,start:0,end:1,widthScale:1),
                .init(time:47/24.0,start:0.5,end:1,widthScale:1)]
    sail.ink = pen
    let ribbon = layer("光绘",[sail],2)
    let marker = Vec2(240,135)
    let flyer = layer("引航点",[disk(marker,11,"#FA5072"),disk(marker,6,"#FFF1CF"),
                             VectorShape(fillHex:"#FA5072",commands:Shapes.polygon([
                                Vec2(240,112),Vec2(236,127),Vec2(244,127)]))],3,pivot:marker)
    // Invisible, editable guide follows a moving cubic. The right-hand
    // endpoint is fixed; a tessellated polygon cannot pass the knot tests.
    let guidePath: (Double)->VectorArt = { y in
        VectorArt(shapes:[VectorShape(fillHex:"#00000000",commands:[.move(Vec2(36,172)),
            .cubic(c1:Vec2(114,y),c2:Vec2(355,y),to:Vec2(440,173))])])
    }
    var guide = layer("导线",guidePath(18).shapes,4)
    guide.visible = false
    for (n,y) in [(0,18.0),(24,69.0),(47,18.0)] {
        try guide.keyVectorArt(guidePath(y),at:Double(n)/24,easing:.linear)
    }
    p.layers = [background,sun,ribbon,flyer,guide]
    try p.setPathFollow(target:flyer.id,guide:guide.id,shape:0,orientation:true,offset:90,normal:0,
                        start:0,end:47/24.0,from:0,to:1,ease:.linear)
    try p.setPaintStyle(layerID:sun.id,shape:0,name:"夕照",gradient:MohoReader.uniformPaint("#FF9B48"))
    for (n,c) in [(0,"#FF9B48"),(24,"#FF6070"),(47,"#FF9B48")] {
        try p.setPaintStyle(layerID:sun.id,shape:0,name:"夕照",gradient:MohoReader.uniformPaint(c),time:Double(n)/24)
    }
    try p.linkPaintStyle(layerID:sun.id,shape:1,name:"夕照")
    try ProjectFile.validate(p)
    return p
}

func railChecks() throws {
    let p = try railScene()
    let source = try MohoExchange.encode(p)
    let privateNote = Data("private draft 011".utf8)
    check(source.bytes.range(of:privateNote) == nil,"private note was included")
    check(source.preview.project.layers.allSatisfy { $0.production == nil })
    check(!MohoPreflight.summary(p).contains("private draft"))
    check(source.preview.receipt?.findings.contains { $0.code == "production" && $0.count == 2 } == true)
    check(source.preview.receipt?.verifiedInDesktopMoho == false)
    let sharing = try MohoExchange.encode(p,includeProduction:true)
    check(sharing.bytes.range(of:privateNote) != nil)
    check(sharing.preview.project.layers[0].production?.tags == ["color board","sky"])
    check(sharing.preview.project.layers[0].production?.note == "private draft 011")
    check(sharing.preview.project.layers[0].production?.color == nil)
    let path = work.appendingPathComponent("Helio.moho")
    try source.bytes.write(to:path)
    let q = try MohoExchange.load(path).project
    check(q.paintUseCount("夕照") == 2)
    check(q.layers[3].pathFollow?.guide == q.layers[4].id && q.layers[3].pathFollow?.orientation == true)
    check(q.layers[4].art?.pointTopology == ["MC"])
    check(q.layers[4].pointAnimation?.keys.count == 3)
    let line = q.layers[2].art!.shapes[0]
    check(line.ink?.hiddenEdges == [2])
    near(line.ink!.stop(1,on:line,at:1).width,2)
    near(line.ink!.sample(at:1).end,1)
    for f in 0..<48 {
        let t = Double(f)/24
        let m = Pose(project:p,time:t).pathSamples[p.layers[3].id]!
        let n = Pose(project:q,time:t).pathSamples[q.layers[3].id]!
        near(m.position.distance(to:n.position),0)
        near(m.direction.distance(to:n.direction),0)
        let before = p.layers[1].vectorArt(at:t)!.shapes
        let after = q.layers[1].vectorArt(at:t)!.shapes
        check(before[0].gradient?.fromHex == after[0].gradient?.fromHex && before[0].gradient?.fromHex == after[1].gradient?.fromHex)
        let ink = p.layers[2].art!.shapes[0]
        near(ink.ink!.stop(1,on:ink,at:t).width,line.ink!.stop(1,on:line,at:t).width)
        near(ink.ink!.sample(at:t).start,line.ink!.sample(at:t).start)
    }
    let pack = work.appendingPathComponent("Helio.animuse-pack")
    try ProjectPack.save(q,audioURL:nil,to:pack)
    let reopened = try ProjectPack.load(Data(contentsOf:pack)).0
    check(q == reopened)
    try saveHTML(p,"HelioBefore")
    try saveHTML(reopened,"Helio")
    try JSONEncoder().encode(source.preview.receipt).write(to:work.appendingPathComponent("Helio.receipt.json"))
    var edited = reopened
    let id = edited.layers[1].id
    try edited.setPaintStyle(layerID:id,shape:1,name:"夕照",gradient:MohoReader.uniformPaint("#DDEEFF"),time:1)
    try edited.keyPathProgress(target:edited.layers[3].id,time:1,value:0.875,ease:.linear)
    try edited.layers[2].setInkStop(shape:0,command:1,width:13,hex:"#68E4DA",time:1)
    let next = try MohoExchange.encode(edited).preview.project
    check(next.layers[1].vectorArt(at:1)?.shapes[0].gradient?.fromHex == "#DDEEFF")
    near(next.layers[3].pathFollow!.progress.value(at:1),0.875)
    let contour = next.layers[2].art!.shapes[0]
    near(contour.ink!.stop(1,on:contour,at:1).width,13)
    print("PASS Helio: 48 editable live rail + animated cubic poses / paired RGBA stops / selective stroke visibility + pressure + exposure / private metadata opt-in / save, reopen, re-edit, second exchange")
}
