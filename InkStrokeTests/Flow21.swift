import Foundation

/// Two paths on a single editable layer. One answers to D18, the other to
/// D11; their clocks and settings must never bleed into one another.
enum InkFlowFixture {
    static let name = "潮汐"
    static let phrase = "描边进度 潮汐 0 0到0 分笔交替 错峰 0.5；第1秒描边进度 潮汐 0 0到1 分笔交替 错峰 0.5；笔刷噪声键 潮汐 1 抖动 0 粗细 0 色差 0；第1秒笔刷噪声键 潮汐 1 抖动 6 粗细 0.4 色差 0.25"
    static let wire = #"""
    {"actions":[
      {"preset":"ink_key","target":"潮汐","from":0,"x":0,"y":0,"scaleX":1,"shape":"alternate","value":0.5,"start":0},
      {"preset":"ink_key","target":"潮汐","from":0,"x":0,"y":1,"scaleX":1,"shape":"alternate","value":0.5,"start":1},
      {"preset":"ink_brush","target":"潮汐","from":1,"shape":"key","size":0,"x":0,"y":0,"start":0},
      {"preset":"ink_brush","target":"潮汐","from":1,"shape":"key","size":6,"x":0.4,"y":0.25,"start":1}
    ]}
    """#
    static let stills = Array(stride(from:0,through:24,by:3))
    static func initial() throws -> Project {
        let a = VectorShape(fillHex:"#00000000",strokeHex:"#0E96AE",strokeWidth:8,commands:[
            .move(Vec2(20,24)),.line(Vec2(212,24)),.move(Vec2(48,64)),.line(Vec2(192,64)),
            .move(Vec2(66,104)),.line(Vec2(162,104))
        ])
        let b = VectorShape(fillHex:"#00000000",strokeHex:"#AC794C",strokeWidth:16,
                            commands:[.move(Vec2(24,152)),.line(Vec2(232,152))])
        let art = VectorArt(shapes:[a,b])
        var l = Layer(name:name,kind:.vector,art:art,pivot:art.bounds.center,bounds:art.bounds)
        try l.setInkBrush(shape:1,seed:17,fps:0)
        var p = Project(name:"潮汐 · 书写与手绘强度")
        p.canvasWidth = 256; p.canvasHeight = 192; p.duration = 1.25; p.fps = 24
        p.transparentBackground = true; p.layers = [l]
        return p
    }

    static func edit(_ source: Project, flow: InkFlow = .alternate, stagger: Double = 0.5) throws -> Project {
        var p = source
        for t in [0.0,1.0] {
            try p.layers[0].setInkKey(shape:0,time:t,end:t,flow:flow,stagger:stagger)
            try p.layers[0].setInkBrushKey(shape:1,time:t,jitter:6*t,widthNoise:0.4*t,colorNoise:0.25*t)
        }
        return p
    }

    /// Never render the in-memory candidate. Exercise the actual pack writer
    /// and reader, and derive both independent export paths from that reload.
    @discardableResult
    static func save(_ p: Project, _ name: String, _ folder: URL) throws -> Project {
        try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true)
        let path = folder.appendingPathComponent(name+".animuse-pack")
        try ProjectPack.save(p,audioURL:nil,to:path)
        let saved = try ProjectPack.load(Data(contentsOf:path)).0
        guard saved == p else { throw InkError.path }
        let html = HTMExport.encode(project:saved,audio:nil,options:.init(fps:24))
        guard !html.isEmpty else { throw InkError.complexity }
        try html.write(to:folder.appendingPathComponent(name+".html"),atomically:true,encoding:.utf8)
        for f in stills {
            let svg = try StandaloneSVG.encode(saved,time:Double(f)/24)
            try svg.write(to:folder.appendingPathComponent("\(name)-\(f).svg"))
        }
        return saved
    }

    static func boiling(_ base:Project, every:Int?) throws -> Project {
        var p = base
        try p.layers[0].setInkBrush(shape:1,jitter:5,widthNoise:0.3,colorNoise:0.4,seed:79,fps:0)
        try p.layers[0].setInkRedraw(shape:1,everyFrames:every)
        if every == 0 {
            for (f,x) in [(0,0),(6,0),(12,12),(18,12),(24,0)] {
                p.layers[0].anim.x.setKey(time:Double(f)/24,value:Double(x),easing:.linear)
            }
        }
        return p
    }

    static func timeline(_ p:Project) throws {
        let rows = TimelineFinder.search(in:p,query:.init(family:.paint))
        precondition(rows.rows.contains { $0.name.contains("手绘") && $0.events.count == 2 })
        precondition(rows.rows.contains { $0.name.contains("笔画") && $0.events.count == 2 })
        var shifted = p
        try LayerSequencer.apply(.layer,layer:p.layers[0].id,frame:3,in:&shifted)
        let shiftedShapes = shifted.layers[0].art!.shapes
        precondition(shiftedShapes[0].ink!.keys.map(\.time) == [0.125,1.125])
        precondition(shiftedShapes[1].ink!.brushKeys!.map(\.time) == [0.125,1.125])
        var held = p
        try TimelineRipple.apply(atFrame:12,frames:6,in:&held)
        for f in 0...30 {
            let t = Double(f)/24
            let src = f <= 12 ? t : f < 18 ? 0.5 : t-0.25
            let shapes = held.layers[0].art!.shapes
            let trim = shapes[0].ink!.sample(at:t)
            precondition(trim.route == .alternate && abs(trim.end-src)<1e-8)
            let tone = shapes[1].ink!.brush(at:t)
            precondition(abs(tone.jitter-6*src)<1e-8 && abs(tone.colorNoise-0.25*src)<1e-8)
        }
        var active = try boiling(p,every:2)
        let snapshot = active, id = active.layers[0].id
        do { try LayerSequencer.apply(.layer,layer:id,frame:1,in:&active); fatalError("live random field shifted") }
        catch { precondition(active==snapshot) }
        do { try TimelineRipple.apply(atFrame:6,frames:2,in:&active); fatalError("live random field retimed") }
        catch { precondition(active==snapshot) }
        print("PASS D11/D18 TIMELINE: inspector rows, shifted layer, 31 inserted-frame samples, live-cadence retime refused.")
    }

    static func exercise(in folder: URL) throws {
        let base = try initial(), edited = try edit(base)
        for flow in InkFlow.allCases {
            let p = try edit(base,flow:flow,stagger:0)
            try save(p,flow.rawValue,folder)
        }
        try save(edited,"Native",folder)
        for r in [0,1,2,4] {
            let p = try boiling(base,every:r)
            try save(p,r == 0 ? "Motion" : "Frame"+String(r),folder)
            let l = p.layers[0]
            var authored = Set<VectorArt>()
            for frame in stride(from:24,through:0,by:-1) {
                let pose = Pose(project:p,time:Double(frame)/24)
                guard let art = RenderInputs.pointFrame(layer:l,pose:pose)?.art else { throw InkError.path }
                authored.insert(art)
            }
            precondition(authored.count == (r == 0 ? 7 : 1+24/r))
        }
        var skid = base
        try skid.layers[0].setInkKey(shape:0,time:0,start:0,end:0.25,widthScale:0.25,flow:.parallelReverse)
        try skid.layers[0].setInkKey(shape:0,time:1,start:0.75,end:1,widthScale:2,flow:.parallelReverse)
        try save(skid,"Nib",folder)
        try timeline(edited)
        let warnings = MohoPreflight.inspect(edited)
        precondition(warnings.findings.contains { $0.code == "inkFlow" && $0.level == .omitted })
        precondition(warnings.findings.contains { $0.code == "brush" && $0.level == .omitted })
        precondition(!warnings.verifiedInDesktopMoho)
        print("PASS D11 CLOCK: 0/motion and 1, 2, 4 frame cadences; 100 samples read backward; exchange omission identified.")
        let layer = edited.layers[0], original = base.layers[0]
        precondition(layer.art!.shapes.map(\.commands) == original.art!.shapes.map(\.commands))
        let authored = layer.art!.shapes
        let profile = authored[0].ink!, brush = authored[1].ink!
        precondition(profile.brushKeys == nil && brush.keys.isEmpty && brush.fps == 0 && brush.seed == 17)
        let legacy = try JSONDecoder().decode(InkKey.self,from:Data(#"{"time":0,"start":0,"end":0.6,"widthScale":1}"#.utf8))
        precondition(legacy.route == .serial && legacy.spacing == 0)
        let old = try JSONEncoder().encode(legacy)
        precondition(!String(decoding:old,as:UTF8.self).contains("flow") && !String(decoding:old,as:UTF8.self).contains("stagger"))
        var mutable = layer
        func rejected(_ mutate: (inout Layer) throws -> Void) {
            let snapshot = mutable
            do { try mutate(&mutable); fatalError("Invalid ink committed") }
            catch { precondition(mutable == snapshot) }
        }
        for bad in [Double.nan, -.infinity, -0.01, 0.951, 1.0, .infinity] {
            rejected { try $0.setInkKey(shape:0,time:0,flow:.parallel,stagger:bad) }
        }
        rejected { try $0.setInkKey(shape:0,time:0,flow:.reverse,stagger:0.1) }
        rejected { try $0.setInkBrushKey(shape:1,time:0,jitter:65,widthNoise:0,colorNoise:0) }
        rejected { try $0.setInkBrushKey(shape:1,time:0,jitter:0,widthNoise:1.1,colorNoise:0) }
        rejected { try $0.setInkBrushKey(shape:1,time:0,jitter:0,widthNoise:0,colorNoise:-0.01) }
        rejected { try $0.setInkBrushKey(shape:1,time:.nan,jitter:0,widthNoise:0,colorNoise:0) }
        rejected { try $0.removeInkBrushKey(shape:1,time:0.25) }
        rejected { try $0.setInkRedraw(shape:1,everyFrames:241) }
        rejected { try $0.setInkRedraw(shape:1,everyFrames:-1) }
        rejected { try $0.setLiquidShape(at:1,operation:.add) }
        var malformed = edited
        malformed.layers[0].art?.shapes[0].ink?.keys[0].stagger = 1
        let invalid = try JSONEncoder().encode(malformed)
        precondition((try? ProjectFile.decode(invalid)) == nil)
        malformed = edited
        malformed.layers[0].art?.shapes[1].ink?.brushKeys?[1].time = 0
        let duplicate = try JSONEncoder().encode(malformed)
        precondition((try? ProjectFile.decode(duplicate)) == nil)
        malformed = edited
        malformed.layers[0].art?.shapes[1].ink?.brushKeys?[1].jitter = 65
        let invalidBrush = try JSONEncoder().encode(malformed)
        precondition((try? ProjectFile.decode(invalidBrush)) == nil)
        try mutable.setInkKey(shape:0,time:1,end:1,flow:.reverse)
        precondition(mutable.art!.shapes[0].ink!.sample(at:0.995).route == .alternate)
        precondition(mutable.art!.shapes[0].ink!.sample(at:1).route == .reverse)
        precondition(mutable.art!.shapes[0].ink!.sample(at:0.995).spacing == 0.5)
        try mutable.setInkBrushKey(shape:1,time:1,jitter:1,widthNoise:0,colorNoise:0)
        precondition(mutable.art!.shapes[1].ink?.brushKeys?.count == 2)
        for t in [0.0,1.0] {
            try mutable.removeInkBrushKey(shape:1,time:t)
            try mutable.removeInkKey(shape:0,time:t)
        }
        precondition(mutable == original)
        var onlyBrush = base
        onlyBrush.layers[0].art?.shapes[1] = authored[1]
        precondition(AnimatedLayerIndex(onlyBrush).authored.contains(layer.id))
        let onion = TraceSettings(mode:.selectedKeys).samples(in:onlyBrush,at:0.5,count:2,layerID:layer.id)
        precondition(onion.map(\.time).sorted() == [0,1])
        var history = History()
        history.record(current:base,time:0,label:"潮汐")
        let undone = history.undo(current:edited,time:1)!.0
        let redone = history.redo(current:undone,time:0)!.0
        precondition(undone == base && redone == edited)
        print("PASS D18 EDIT: five held flow modes, stagger, source command fidelity, legacy fields and reversible edits.")
        print("PASS D11 EDIT: strength keys, unchanged base, key replacement, animation filter, onion and invalid input guards.")
        var count = 0
        for frame in stride(from:24,through:0,by:-1) {
            let t = Double(frame)/24
            let value = brush.brush(at:t)
            precondition(abs(value.jitter-6*t)<1e-10 && abs(value.widthNoise-0.4*t)<1e-10 && abs(value.colorNoise-0.25*t)<1e-10)
            let resolved = try layer.art!.resolvingInk(at:t)
            if frame == 24 { count = resolved.shapes.count }
            let render = RenderInputs.pointFrame(layer:layer,pose:Pose(project:edited,time:t))
            precondition(resolved.shapes.count == count && render?.art == resolved && resolved.hasInk == false)
        }
        var mask = edited
        let plate = VectorArt(shapes:[VectorShape(fillHex:"#FFFFFF",commands:Shapes.rect(Rect(minX:-100,minY:-100,maxX:400,maxY:400)))])
        var white = Layer(name:"白纸",kind:.vector,art:plate,pivot:plate.bounds.center,bounds:plate.bounds)
        white.maskLayerID = layer.id; white.order = 1; mask.layers[0].visible = false; mask.layers.append(white)
        try save(mask,"Mask",folder)
        // Two independent closed contours, each 80x40, plus a disconnected
        // liquid operand. The second path runs backwards, not through the gap.
        let closed = Shapes.rect(Rect(minX:20,minY:40,maxX:100,maxY:80)) + Shapes.rect(Rect(minX:144,minY:40,maxX:224,maxY:80))
        let left = VectorShape(fillHex:"#FFBB33",strokeHex:"#052B6C",strokeWidth:6,commands:closed)
        let right = VectorShape(fillHex:"#66AAEE",commands:Shapes.rect(Rect(minX:32,minY:120,maxX:208,maxY:152)))
        let art = VectorArt(shapes:[left,right])
        var liquid = base
        var l = Layer(name:"液态轮廓",kind:.vector,art:art,pivot:art.bounds.center,bounds:art.bounds)
        try l.setLiquidShape(at:1,operation:.add)
        for t in [0.0,1.0] { try l.setInkKey(shape:0,time:t,end:t,flow:.alternate) }
        liquid.layers = [l]
        try save(liquid,"Liquid",folder)
        print("PASS D18 REOPEN: five directions, alternate stagger, animated stencil and liquid package reloaded before HTML and SVG export.")
        print("PASS D11 REOPEN: sampled colour, jitter and width from all 25 reverse-order frames; stable path count and matching render inputs.")
    }
}
