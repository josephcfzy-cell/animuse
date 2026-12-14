import Foundation

/// Five editable drawings, not repeated flattened frames. Geometry, shading
/// details and motion are independent of their shared fabric/pen channels.
enum StyleLibraryFixture {
    private static func balloon(center: Vec2, order: Int) -> Layer {
        func xy(_ x:Double,_ y:Double) -> Vec2 { center + Vec2(x,y) }
        let outline: [PathCommand] = [
            .move(xy(0,-51)), .cubic(c1:xy(30,-51),c2:xy(47,-30),to:xy(47,-5)),
            .cubic(c1:xy(47,21),c2:xy(20,42),to:xy(12,54)),.line(xy(-12,54)),
            .cubic(c1:xy(-20,42),c2:xy(-47,21),to:xy(-47,-5)),
            .cubic(c1:xy(-47,-30),c2:xy(-30,-51),to:xy(0,-51)),.close]
        var shapes = [VectorShape(fillHex:order == 3 ? "#f8a550FF" : "#F8A550",
                                  strokeHex:"#A44743",strokeWidth:3,commands:outline)]
        func flat(_ hex:String,_ path:[PathCommand]) { shapes.append(VectorShape(fillHex:hex,commands:path)) }
        func line(_ hex:String,_ width:Double,_ path:[PathCommand]) {
            shapes.append(VectorShape(fillHex:"#00000000",strokeHex:hex,strokeWidth:width,commands:path))
        }
        flat("#FFFFFF58",[.move(xy(-3,-47)),.cubic(c1:xy(-57,-29),c2:xy(-45,11),to:xy(-13,40)),
                          .cubic(c1:xy(-29,1),c2:xy(-25,-30),to:xy(-3,-47)),.close])
        flat("#4D224243",[.move(xy(7,-46)),.cubic(c1:xy(48,-30),c2:xy(54,4),to:xy(11,46)),
                          .cubic(c1:xy(26,0),c2:xy(25,-31),to:xy(7,-46)),.close])
        for side in [-1.0,1.0] {
            let x = 7*side
            line("#734635",[2.0,1.5][order%2],[.move(xy(x,54)),.line(xy(x-2*side,70))])
            line("#FFEDBB",1.7,[.move(xy(x*0.6,-46)),.quad(control:xy(x*4.2,-11),to:xy(x*0.8,49))])
        }
        line("#FFEDBB",2,[.move(xy(-37,8)),.quad(control:xy(-15,27),to:xy(0,9)),
                           .quad(control:xy(15,27),to:xy(37,8))])
        flat("#FFEDBB",Shapes.polygon([xy(-4,21),xy(0,15),xy(4,21),xy(0,27)]))
        flat("#553442",Shapes.roundedRect(Rect(center:xy(0,54),size:Vec2(23,8)),radius:3))
        flat("#874646",Shapes.polygon([xy(-9,67),xy(9,67),xy(7,79),xy(-7,79)]))
        flat("#FFE7A8",Shapes.roundedRect(Rect(center:xy(0,67),size:Vec2(21,4)),radius:1))
        let art = VectorArt(shapes:shapes)
        var layer = Layer(name:"风灯\(order)",kind:.vector,order:order,art:art,pivot:center,bounds:art.bounds)
        layer.anim.y.setKey(time:0,value:0)
        layer.anim.y.setKey(time:1,value:Double(-order*3),easing:.linear)
        return layer
    }
    static func make() -> Project {
        var p = Project(name:"五盏风灯")
        p.canvasWidth = 740; p.canvasHeight = 360; p.duration = 1.25; p.fps = 24
        var scenery = [VectorShape]()
        let gradient = Gradient(stops:[.init(offset:0,hex:"#173658"),.init(offset:0.55,hex:"#99C1C2"),
                                        .init(offset:1,hex:"#FFE0A4")],start:Vec2(0.5,0),end:Vec2(0.5,1))
        let sky = Shapes.rect(Rect(minX:0,minY:0,maxX:740,maxY:360))
        scenery.append(VectorShape(fillHex:"#9ABCB7",commands:sky,gradient:gradient))
        for i in 1...50 {
            let pos = Vec2(Double(i*113%736),Double(i*73%133))
            scenery.append(VectorShape(fillHex:"#FFF3D69A",commands:Shapes.circle(center:pos,r:0.7+Double(i%3)*0.4)))
        }
        for (r,c) in [(33.0,"#FFE5BE36"),(25.0,"#FFE5BE60"),(22.0,"#FFF4D2")] {
            scenery.append(VectorShape(fillHex:c,commands:Shapes.circle(center:Vec2(609,50),r:r)))
        }
        for i in 0..<3 {
            var mountain: [Vec2] = []
            for j in 0...36 {
                let x = 740.0 * Double(j) / 36
                let peak = 15*cos(Double(j*7+i*3)) + 39*sin(Double(j)*0.5 + Double(i))
                mountain.append(Vec2(x,224 + Double(i*41) + peak))
            }
            mountain += [Vec2(740,360), Vec2(0,360)]
            scenery.append(VectorShape(fillHex:["#648EA2","#34566F","#1D394E"][i],commands:Shapes.polygon(mountain)))
        }
        for i in 0..<18 {
            let x = Double(i*61 % 732)
            let pos = Vec2(x,295 + Double(i*53 % 60))
            let radius = Double(i%3+1)*1.25
            scenery.append(VectorShape(fillHex:"#FFDB8A",commands:Shapes.circle(center:pos,r:radius)))
        }
        let art = VectorArt(shapes:scenery)
        p.layers.append(Layer(name:"山影与月亮",kind:.vector,art:art,pivot:art.bounds.center,bounds:art.bounds))
        for (i,y) in [143.0,94,155,102,159].enumerated() {
            p.layers.append(balloon(center:Vec2(86+Double(i)*142,y),order:i+1))
        }
        return p
    }
    static func run(_ directory: URL) throws {
        var checks = 0
        func verify(_ condition: Bool,_ message:String = "",line:UInt = #line) {
            checks += 1
            precondition(condition,"D20 \(line): \(message)")
        }
        func denied(_ body:() throws -> Void,line:UInt = #line) {
            do { try body(); fatalError("Accepted invalid request at \(line)") } catch { checks += 1 }
        }
        func export(_ p:Project,_ name:String) throws {
            let path = directory.appendingPathComponent(name+".animuse-pack")
            try ProjectPack.save(p,audioURL:nil,to:path)
            let copy = try ProjectPack.load(Data(contentsOf:path)).0
            verify(copy == p)
            try emit(copy,name)
        }
        let channels = Set(StyleChannel.allCases), original = make()
        var master = original
        let a = master.layers[1].id
        let first = try StyleBook.apply(.capture(a,0,"黎明",channels,matching:true),in:&master)
        let id = master.sharedStyles[0].id
        verify(first.changed == 5 && first.layers == 5 && StyleBook.counts(in:master)[id] == 5)
        verify(master.layers[0] == original.layers[0])
        let beginning = master
        let v1 = try StylePack(styles:master.sharedStyles)
        let bytes = try v1.bytes()
        try bytes.write(to:directory.appendingPathComponent("Dawn.styles.json"))
        verify(!String(decoding:bytes,as:UTF8.self).contains("风灯"))
        try export(master,"Dawn")

        let epoch = UUID()
        let op = StyleBook.Edit.update(id,StyleValues(fill:"#57DBCC",stroke:"#125C78",width:9))
        let proposal = try StyleBook.Proposal(op,title:"调整共享样式",project:master,epoch:epoch,revision:2)
        denied { _ = try proposal.accepted(current:master,epoch:epoch,revision:3) }
        denied { _ = try proposal.accepted(current:master,epoch:UUID(),revision:2) }
        denied { _ = try proposal.accepted(current:original,epoch:epoch,revision:2) }
        verify(proposal.report.changed == 5 && proposal.report.layers == 5 && master == beginning)
        var undo = History()
        undo.record(current:master,time:0,label:"共享样式",coalesce:0)
        master = try proposal.accepted(current:master,epoch:epoch,revision:2)
        let reset = undo.undo(current:master,time:0)!.0
        verify(reset == beginning && undo.redo(current:reset,time:0)?.0 == master)
        for i in 1...5 {
            let before = original.layers[i], after = master.layers[i]
            verify(after.id == before.id && after.bounds.width == before.bounds.width+6 && after.pivot == before.pivot)
            verify(before.anim == after.anim && before.art!.shapes[0].commands == after.art!.shapes[0].commands)
            verify(after.art!.shapes[0].styleLinks?.channels(for:id) == channels)
            verify(after.art!.shapes.dropFirst() == before.art!.shapes.dropFirst())
            let inputs = RenderInputs(layer:after,images:[:],rest:[:],lengths:[:])
            verify(inputs.art?.shapes.first?.fillHex == "#57DBCC" && inputs.art?.shapes.first?.strokeWidth == 9)
        }
        try export(master,"Jade")
        try StyleBook.apply(.rename(id,"远山"),in:&master)
        verify(master.sharedStyles[0].id == id && master.sharedStyles[0].history.count == 2)
        let nextBytes = try StylePack(styles:master.sharedStyles).bytes()
        try nextBytes.write(to:directory.appendingPathComponent("Jade.styles.json"))
        var destination = make()
        destination.name = "第二镜"
        let pack = try StylePack.read(bytes)
        try StyleBook.apply(.install(pack,independent:false),in:&destination)
        verify(destination.sharedStyles == beginning.sharedStyles && destination.layers[1].id != a)
        for i in 1...5 {
            let layer = destination.layers[i].id
            try StyleBook.apply(.link(layer,0,id,channels),in:&destination)
        }
        // Existing authoring tools are local overrides, not global style writes.
        destination.layers[2].art?.shapes[0].fillHex = "#EE6452"
        let l4 = destination.layers[4].id
        try VectorOutlineEdit.apply(layer:l4,shape:0,colorHex:nil,strokeWidth:2,in:&destination)
        try StyleBook.apply(.detach(l4,0,[.stroke]),in:&destination)
        let sync = try StyleBook.apply(.install(StylePack.read(nextBytes),independent:false),in:&destination)
        verify(sync.updated == 1 && sync.changed == 5 && destination.sharedStyles == master.sharedStyles)
        let second = destination.layers[2].art!.shapes[0], fourth = destination.layers[4].art!.shapes[0]
        verify(second.styleLinks?.fill == nil && second.fillHex == "#EE6452" && second.strokeHex == "#125C78")
        verify(fourth.styleLinks?.width == nil && fourth.strokeWidth == 2 && fourth.strokeHex == "#A44743")
        verify(fourth.fillHex == "#57DBCC" && fourth.styleLinks?.fill == id)
        try export(destination,"Override")
        let synced = destination
        denied { try StyleBook.apply(.install(pack,independent:false),in:&destination) }
        denied { try StyleBook.apply(.install(StylePack.read(nextBytes),independent:false),in:&destination) }
        denied { try StyleBook.apply(.update(id,StyleValues(width:.infinity)),in:&destination) }
        denied { try StyleBook.apply(.update(id,StyleValues(stroke:"#GG2233")),in:&destination) }
        denied { try StyleBook.apply(.new("远山",StyleValues(width:2)),in:&destination) }
        denied { try StyleBook.apply(.new("../外部",StyleValues(width:2)),in:&destination) }
        denied { try StyleBook.apply(.link(destination.layers[0].id,0,id,[.fill]),in:&destination) }
        denied { try StyleBook.apply(.detach(l4,0,[.stroke,.width]),in:&destination) }
        denied { try StyleBook.apply(.link(l4,0,UUID(),[.fill]),in:&destination) }
        verify(destination == synced)
        var branch = beginning
        try StyleBook.apply(.update(id,StyleValues(fill:"#EE9999")),in:&branch)
        let other = try StylePack(styles:branch.sharedStyles)
        denied { try StyleBook.apply(.install(other,independent:false),in:&destination) }
        let sameName = try StylePack(styles:[SharedStyle(name:"远山",values:.init(fill:"#339977"))])
        denied { try StyleBook.apply(.install(sameName,independent:false),in:&destination) }
        verify(destination == synced)
        try StyleBook.apply(.install(sameName,independent:true),in:&destination)
        let independent = destination.sharedStyles[1]
        verify(independent.id != id && independent.id != sameName.styles[0].id && independent.name == "远山-2")
        try StyleBook.apply(.link(l4,0,independent.id,[.fill]),in:&destination)
        try StyleBook.apply(.update(id,StyleValues(fill:"#000000")),in:&destination)
        verify(destination.layers[4].art!.shapes[0].fillHex == "#339977")
        var broken = synced
        broken.styleLibrary = nil
        denied { _ = try ProjectFile.decode(JSONEncoder().encode(broken)) }
        broken = synced
        broken.layers[1].art?.shapes[0].styleLinks?.stroke = UUID()
        denied { _ = try ProjectFile.decode(JSONEncoder().encode(broken)) }
        broken = synced
        broken.styleLibrary?[0].values.fill = "#000000"
        denied { _ = try ProjectFile.decode(JSONEncoder().encode(broken)) }
        denied { _ = try StylePack(styles:[independent,independent]) }
        denied { _ = try StylePack.read(Data(repeating:32,count:StylePack.limit+1)) }
        denied { _ = try StylePack.read(Data("{}".utf8)) }
        let extra = String(decoding:bytes,as:UTF8.self).replacingOccurrences(of:"\"values\":{",with:"\"values\":{\"path\":\"file:///secret\",")
        denied { _ = try StylePack.read(Data(extra.utf8)) }
        denied { _ = try StylePack.read(Data(String(decoding:bytes,as:UTF8.self).replacingOccurrences(of:"styles.v1",with:"styles.v2").utf8)) }

        var brushed = master
        try brushed.layers[5].setInkKey(shape:0,time:0,end:0.4)
        try brushed.layers[5].setInkKey(shape:0,time:1,end:1)
        try brushed.layers[5].setInkStop(shape:0,command:1,width:3,hex:"#316483")
        let originalInk = brushed.layers[5].art!.shapes[0].ink!
        var noise = StyleBrush()
        noise.jitter = 1.6; noise.widthNoise = 0.18; noise.colorNoise = 0.08; noise.fps = 12; noise.seed = 23
        let report = try StyleBook.apply(.update(id,StyleValues(brush:noise)),in:&brushed)
        verify(report.changed == 5 && report.layers == 5)
        let ink = brushed.layers[5].art!.shapes[0].ink!
        verify(ink.keys == originalInk.keys && ink.stops == originalInk.stops && StyleBrush(ink) == noise)
        let brushPack = try StylePack(styles:brushed.sharedStyles).bytes()
        verify(try StylePack.read(brushPack).styles == brushed.sharedStyles)
        for i in 1...5 {
            let layer = brushed.layers[i]
            verify(layer.art!.hasAnimatedInk)
            for frame in 0...24 {
                let pose = Pose(project:brushed,time:Double(frame)/24)
                let output = RenderInputs.pointFrame(layer:layer,pose:pose)
                verify(output?.art?.shapes.isEmpty == false && output?.art?.shapes.first?.fillHex == "#57DBCC")
            }
        }
        try export(brushed,"Boil")
        var localBrush = brushed
        try localBrush.layers[1].setInkBrush(shape:0,jitter:4,widthNoise:0.2,colorNoise:0,seed:2,fps:24)
        verify(localBrush.layers[1].art!.shapes[0].styleLinks?.brush == nil)
        verify(localBrush.layers[1].art!.shapes[0].styleLinks?.stroke == id)
        let deletion = try StyleBook.apply(.delete(id),in:&brushed)
        verify(deletion.changed == 5 && brushed.styleLibrary == nil && brushed.layers[5].art!.shapes[0].ink == ink)
        try export(brushed,"Frozen")

        // No dangling IDs in foreign snapshots or clipboard transfers.
        let clip = Clipboard.copyLayer(a,from:master,includeBones:false)
        var local = master, foreign = Project(name:"另一个镜头")
        let pasted = Clipboard.paste(clip,into:&local).first!
        let moved = Clipboard.paste(clip,into:&foreign).first!
        verify(local.layer(pasted)?.art?.shapes.first?.styleLinks?.fill == id)
        verify(foreign.layer(moved)?.art?.shapes.first?.styleLinks == nil)
        verify(foreign.layer(moved)?.art?.shapes.first?.fillHex == "#57DBCC")
        try ProjectFile.validate(foreign)
        var host = original
        let link = try LinkedScenes.attach(source:master,sourceID:"master",hostID:"host",to:&host)
        let remote = host.linkedSceneList[0].layers[a]!
        verify(host.layer(remote)?.art?.shapes.first?.styleLinks == nil)
        let attached = host
        denied { try StyleBook.apply(.capture(remote,0,"外部",[.fill],matching:false),in:&host) }
        verify(host == attached)
        try StyleBook.apply(.capture(host.layers[1].id,0,"远山",channels,matching:true),in:&host)
        verify(host.layer(remote) == attached.layer(remote))
        try LinkedScenes.refresh(link,source:master,hostID:"host",in:&host)
        verify(LinkedScenes.unlink(link,in:&host))
        try ProjectFile.validate(host)
        verify(MohoPreflight.inspect(master).findings.contains(where:{ $0.code == "sharedStyles" }))
        print("PASS D20 · \(checks) verified assertions · 5 editable drawings / revision-bound review / one undo+redo / two independent projects / channel overrides / read-only reference+clipboard / brush and reveal preservation")
    }
}
